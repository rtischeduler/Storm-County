-- game.ts + camera.ts + crops flattening: input, camera, HUD and applying the sim to the county's parts.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local GuiService = game:GetService("GuiService")
-- The default thumbstick and jump button would swallow our touches.
GuiService.TouchControlsEnabled = false

local Sim = require(ReplicatedStorage:WaitForChild("StormSim"))
local State = require(ReplicatedStorage:WaitForChild("StormState"))
local Sound = require(ReplicatedStorage:WaitForChild("StormSound"))
local T = Sim.T
local Menu = require(ReplicatedStorage:WaitForChild("StormMenu"))
local STUDS = 1 / 0.28
local START_X, START_Z = -184, -184

local gui = Instance.new("ScreenGui")
gui.Name = "StormHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 10
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
local function label(y, size, parent)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.AnchorPoint = Vector2.new(0.5, 0)
	l.Position = UDim2.fromScale(0.5, y)
	l.Size = UDim2.new(1, 0, 0, size + 8)
	l.Font = Enum.Font.GothamBold
	l.TextSize = size
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextStrokeTransparency = 0.4
	l.Text = ""
	l.Parent = parent or gui
	return l
end
local top, info, centre, help = label(0.03, 30), label(0.09, 18), label(0.3, 28), label(0.92, 16)
centre.Text = "Loading the county..."
local function button(text, x, y)
	local b = Instance.new("TextButton")
	b.AnchorPoint = Vector2.new(0.5, 0.5)
	b.Position = UDim2.fromScale(x, y)
	b.Size = UDim2.fromOffset(150, 46)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 20
	b.BackgroundColor3 = Color3.new()
	b.BorderSizePixel = 0
	b.AutoButtonColor = false
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Text = text
	b.Visible = false
	b.Parent = gui
	Menu.outline(b, 2, 7)
	return b
end
local startButton, surgeButton = button("Menu", 0.5, 0.62), button("Surge", 0.85, 0.82)

-- Top right: the hamburger while playing, the sound button on the other screens.
local pauseButton, soundButton = button("", 1, 0), button("Sound on", 1, 0)
for b, size in { [pauseButton] = Vector2.new(52, 52), [soundButton] = Vector2.new(110, 34) } do
	b.AnchorPoint = Vector2.new(1, 0)
	b.Position = UDim2.new(1, -16, 0, 16)
	b.Size = UDim2.fromOffset(size.X, size.Y)
end
soundButton.TextSize = 16
soundButton.Visible = true
for i = -1, 1 do
	local bar = Instance.new("Frame")
	bar.AnchorPoint = Vector2.new(0.5, 0.5)
	bar.Position = UDim2.new(0.5, 0, 0.5, i * 10)
	bar.Size = UDim2.fromOffset(28, 4)
	bar.BackgroundColor3 = Color3.new(1, 1, 1)
	bar.BorderSizePixel = 0
	bar.Parent = pauseButton
end

-- The county as sim structures
local county = workspace:WaitForChild("County")
while not county:GetAttribute("Ready") do
	county:GetAttributeChangedSignal("Ready"):Wait()
end
local folder = county:WaitForChild("Structures")
while #folder:GetChildren() < county:GetAttribute("StructureCount") do
	task.wait(0.2)
end

local structures, byId = {}, {}
local foliage = { tree = true, pine = true, bush = true }
for _, model in folder:GetChildren() do
	while #model:GetChildren() < model:GetAttribute("Pieces") do
		task.wait()
	end
	local s = {
		kind = model:GetAttribute("Kind"), x = model:GetAttribute("X"), z = model:GetAttribute("Z"), radius = model:GetAttribute("Radius"),
		heft = model:GetAttribute("Heft"), name = model.Name, pieces = {}, total = 0, lost = 0, down = false, checkAt = 0,
		wireId = model:GetAttribute("Wire"), wired = false,
	}
	byId[model:GetAttribute("Id")] = s
	table.insert(structures, s)
	local parts = model:GetChildren()
	table.sort(parts, function(a, b)
		return a:GetAttribute("Index") < b:GetAttribute("Index")
	end)
	for _, part in parts do
		local frame = part:GetAttribute("Frame")
		local half = part:GetAttribute("Half")
		local axis, angle = frame:ToAxisAngle()
		local k = math.sin(angle / 2)
		local x, y, z = frame.X / STUDS, frame.Y / STUDS, -frame.Z / STUDS
		local qx, qy, qz, qw = -axis.X * k, -axis.Y * k, axis.Z * k, math.cos(angle / 2)
		local p = {
			part = part, shape = part.Name, offset = frame:ToObjectSpace(part.CFrame), transparency = part.Transparency, s = s,
			x = x, y = y, z = z, qx = qx, qy = qy, qz = qz, qw = qw, home = { x, y, z, qx, qy, qz, qw },
			hx = half.X, hy = half.Y, hz = half.Z, foliage = foliage[part.Name] == true,
			hold = part:GetAttribute("Hold"), tier = part:GetAttribute("Tier"), weight = part:GetAttribute("Weight"), value = part:GetAttribute("Value"),
			state = Sim.STANDING, health = 1, vx = 0, vy = 0, vz = 0, wx = 0, wy = 0, wz = 0, t = 0,
		}
		part.CanCollide = false
		table.insert(s.pieces, p)
		if p.hold < 90 then
			s.total += 1
		end
	end
end
for _, s in structures do
	if s.kind == "pole" and s.wireId then
		s.wired = true
		s.wire = byId[s.wireId] or { pieces = {} }
	end
end

local dirty = {}
local shake = 0
local camPos = Vector3.zero
local function kick(amount)
	shake = math.min(1.6, shake + amount)
end
local activity, ready, titleClock, nextBolt, shownStars = 0, false, 0, 3, 0
local function near(p)
	return math.max(1, (Vector3.new(p.x, p.y, -p.z) * STUDS - camPos).Magnitude / STUDS)
end
local function loudness(p)
	return math.min(1, 75 / near(p)) * (0.5 + math.min(0.5, p.weight * 0.2))
end
local game_
game_ = Sim.new(structures, {
	moved = function(p)
		dirty[p] = true
	end,
	hidden = function(p)
		p.part.Transparency = 1
	end,
	torn = function(p)
		activity = math.min(1.4, activity + 0.05 + p.weight * 0.02)
		local b = p.shape
		local group = if b == "window" or b == "windowLit" then "glass"
			elseif b == "brick" or b == "concrete" then "brick"
			elseif b == "metal" or b == "cyl" or b == "sedan" or b == "pickup" or b == "tractor" then "metal"
			else "wood"
		Sound.play(group, loudness(p))
	end,
	spark = function(x, _, z)
		local t = game_.tornado.shape
		Sound.play("zap", 60 / math.max(60, math.sqrt((x - t.x) ^ 2 + (z - t.z) ^ 2)))
	end,
	thrown = function(p)
		if p.weight > 0.8 and near(p) < 120 then
			Sound.play("whoosh", loudness(p), 1.3 / (0.8 + p.weight * 0.2))
		end
	end,
	landed = function(p, speed)
		if p.weight > 1.2 and speed > 9 then
			game_.impact(p, speed)
			if near(p) < 190 then
				Sound.play(if p.weight > 2 or p.s.kind == "vehicle" then "crash" else "thud", loudness(p))
			end
			if p.weight > 2 then
				kick(math.min(0.35, p.weight * 4 / near(p)))
			end
		elseif speed > 12 and near(p) < 90 then
			Sound.play("thud", loudness(p) * 0.5)
		end
	end,
	down = function(s)
		if s.kind == "building" then
			Sound.play(if s.heft > 90 then "huge" else "collapse", 0.9)
			kick(s.heft / 260)
		end
	end,
})
local tornado = game_.tornado
local shape = tornado.shape

local function flush()
	local parts, frames = {}, {}
	for p in dirty do
		if p.state ~= Sim.GONE then
			if p.state == Sim.STANDING then
				p.part.Transparency = p.transparency
			end
			table.insert(parts, p.part)
			table.insert(frames, CFrame.new(p.x * STUDS, p.y * STUDS, -p.z * STUDS, -p.qx, -p.qy, p.qz, p.qw) * p.offset)
		end
	end
	table.clear(dirty)
	workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
end

-- Crops: clumps in a grid; a chunk turns editable the first time something in it is cut.
local CELL = 8
local grid, chunks = {}, {}
for _, part in county:WaitForChild("Crops"):GetChildren() do
	local chunk = { part = part, home = {} }
	table.insert(chunks, chunk)
	for x, z, w in string.gmatch(part:GetAttribute("Clumps") or "", "([^,;]+),([^,;]+),([^;]+)") do
		local c = { x = tonumber(x), z = tonumber(z), w = tonumber(w), chunk = chunk, cut = false }
		local key = math.floor(c.x / CELL) * 4096 + math.floor(c.z / CELL)
		grid[key] = grid[key] or {}
		table.insert(grid[key], c)
	end
end
local pending = {}
local function editable(chunk)
	if chunk.mesh ~= nil then
		return chunk.mesh
	end
	chunk.mesh = false
	local ok, err = pcall(function()
		local part = chunk.part
		local mesh = AssetService:CreateEditableMeshAsync(part.MeshContent)
		local copy = AssetService:CreateMeshPartAsync(Content.fromObject(mesh))
		local texture, size = part.TextureContent, part.Size
		part:ApplyMesh(copy)
		part.TextureContent, part.Size = texture, size
		-- Give each vertex to its nearest clump, once.
		local origin = part.Position
		for _, id in mesh:GetVertices() do
			local home = mesh:GetPosition(id)
			chunk.home[id] = home
			local x, z = (origin.X + home.X) / STUDS, -(origin.Z + home.Z) / STUDS
			local nearest, bestD = nil, math.huge
			for i = -1, 1 do
				for j = -1, 1 do
					for _, c in grid[math.floor(x / CELL + i) * 4096 + math.floor(z / CELL + j)] or {} do
						local d = (c.x - x) ^ 2 + (c.z - z) ^ 2
						if c.chunk == chunk and d < bestD then
							nearest, bestD = c, d
						end
					end
				end
			end
			if nearest then
				nearest.verts = nearest.verts or {}
				table.insert(nearest.verts, id)
			end
		end
		chunk.mesh = mesh
	end)
	if not ok then
		warn(`CountyGame: crops cannot be flattened here: {err}`)
	end
	return chunk.mesh
end
local function flattenClump(c)
	local mesh = c.chunk.mesh
	if not mesh then
		return
	end
	local y = c.chunk.part.Position.Y
	local factor = 0.1 + math.random() * 0.12
	for _, id in c.verts or {} do
		local home = c.chunk.home[id]
		mesh:SetPosition(id, Vector3.new(home.X, (y + home.Y) * factor - y, home.Z))
	end
end
-- A few clumps a frame are rewritten, so a big storm does not stall.
task.spawn(function()
	while true do
		local c = table.remove(pending)
		if c then
			if c.cut and editable(c.chunk) then
				flattenClump(c)
			end
		end
		if not c or #pending % 6 == 0 then
			task.wait()
		end
	end
end)
local function flatten(x, z, radius)
	local n = 0
	local reach = math.ceil(radius / CELL)
	for i = -reach, reach do
		for j = -reach, reach do
			for _, c in grid[math.floor(x / CELL + i) * 4096 + math.floor(z / CELL + j)] or {} do
				if not c.cut and math.sqrt((c.x - x) ^ 2 + (c.z - z) ^ 2) <= radius * (0.75 + math.noise(c.x * 0.37, c.z * 0.37) * 0.2 + 0.2) then
					c.cut = true
					n += 1
					table.insert(pending, c)
				end
			end
		end
	end
	return n
end
local function resetCrops()
	table.clear(pending)
	for _, list in grid do
		for _, c in list do
			c.cut = false
		end
	end
	for _, chunk in chunks do
		if chunk.mesh then
			for id, home in chunk.home do
				chunk.mesh:SetPosition(id, home)
			end
		end
	end
end

-- camera.ts
local yaw, pitch, distance, camX, camZ, clock, idle = math.pi / 4, 0, 50, 0, 0, 0, true
local BLEND_SECONDS = 1.8
local blendFrom, blendTime = nil, 0
local function wantedDistance()
	local width = math.min(1.35, shape.baseR / T.radius_big)
	return T.camera_distance + (T.camera_distance_big - T.camera_distance) * width ^ 0.8
end
local function updateCamera(dt, steer, lookX, lookY)
	local camera = workspace.CurrentCamera
	clock += dt
	yaw += (if idle then 0.045 else steer * T.turn_rate) * dt + lookX * 0.004
	if not idle and tornado.edge > 0.2 then
		local home = math.atan2(-shape.x, -shape.z) - yaw
		yaw += math.atan2(math.sin(home), math.cos(home)) * math.min(1, dt * 1.1 * tornado.edge)
	end
	pitch = math.clamp(pitch + lookY * 0.003, -0.22, 0.5)
	if lookX == 0 and lookY == 0 then
		pitch *= math.exp(-dt * 0.35)
	end
	local k = 1 - math.exp(-dt * 4.2)
	camX += (shape.x - camX) * k
	camZ += (shape.z - camZ) * k
	local view = camera.ViewportSize
	local portrait = view.X < view.Y
	distance += (wantedDistance() * (if idle then 1.25 else 1) * (if portrait then 1.12 else 1) - distance) * (1 - math.exp(-dt * 1.6))
	local tilt = (if idle then 0.3 else T.camera_height) + pitch
	local height = math.max(3, math.min(distance * math.sin(tilt), shape.height * 0.62))
	local flat = distance * math.cos(tilt)
	local rumble = T.shake * (0.05 + tornado.growth * 0.35 + (if tornado.surge > 0 then 0.45 else 0) + shake)
	shake *= math.exp(-dt * 3.2)
	local sx = (math.sin(clock * 31) + math.sin(clock * 47.3)) * 0.22 * rumble
	local sy = (math.sin(clock * 37.7) + math.sin(clock * 53.1)) * 0.2 * rumble
	camPos = Vector3.new(camX - math.sin(yaw) * flat + sx, height + sy, -(camZ - math.cos(yaw) * flat)) * STUDS
	local target = Vector3.new(camX + sx * 0.4, math.min(shape.height * 0.34, distance * (if idle then 0.3 else 0.28)) + sy * 0.3, -camZ) * STUDS
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = math.deg(if portrait then 1.12 else 0.86)
	local goal = CFrame.lookAt(camPos, target)
	if blendFrom then
		blendTime += dt
		local a = math.min(1, blendTime / BLEND_SECONDS)
		goal = blendFrom:Lerp(goal, a * a * a * (a * (a * 6 - 15) + 10))
		if a >= 1 then
			blendFrom = nil
		end
	end
	camera.CFrame = goal
	camera.Focus = CFrame.new(target)
end

-- input.ts: keys, mouse drag, gamepad sticks, touch (left half steers, right half looks)
local lookX, lookY = 0, 0
local drags = {}
local stick = Vector2.zero
local surgeAsked = false
local screen, paused, timeLeft, best = "title", false, 0, 0
local begin
local toggleSoundKey
local menu
local record = { best = 0, stars = 0, runs = 0, destroyed = 0, lifted = "Nothing", heft = 0 }
local function setPaused(on)
	paused, surgeAsked = on, false
	stick, lookX, lookY = Vector2.zero, 0, 0
	table.clear(drags)
	menu.show(if on then "pause" else false)
	surgeButton.Visible, pauseButton.Visible = not on, not on
	top.Visible, info.Visible, help.Visible = not on, not on, not on
end
UIS.InputBegan:Connect(function(input, taken)
	if taken or Players.LocalPlayer:GetAttribute("StormLoading") then
		return
	end
	local kind, key = input.UserInputType, input.KeyCode
	if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.MouseButton2 then
		drags.mouse = { last = input.Position }
	elseif kind == Enum.UserInputType.Touch then
		local left = input.Position.X < workspace.CurrentCamera.ViewportSize.X / 2
		drags[input] = { last = input.Position, start = input.Position, steer = left }
	elseif key == Enum.KeyCode.Space or key == Enum.KeyCode.ButtonA then
		if screen == "title" or screen == "end" then
			begin("run")
		else
			surgeAsked = true
		end
	elseif (key == Enum.KeyCode.P or key == Enum.KeyCode.ButtonStart) and (screen == "run" or screen == "sandbox") then
		setPaused(not paused)
	elseif key == Enum.KeyCode.R and screen ~= "title" then
		begin(if screen == "sandbox" then "sandbox" else "run")
	elseif key == Enum.KeyCode.N then
		toggleSoundKey()
	elseif key == Enum.KeyCode.M then
		begin("title")
	end
end)
UIS.InputChanged:Connect(function(input)
	local mouse = input.UserInputType == Enum.UserInputType.MouseMovement
	local d = drags[if mouse then "mouse" else input]
	if not d then
		return
	end
	local delta = input.Position - d.last
	d.last = input.Position
	if d.steer then
		local v = (input.Position - d.start) / 60
		stick = Vector2.new(v.X, -v.Y)
		if stick.Magnitude > 1 then
			stick = stick.Unit
		end
	else
		local scale = if mouse then 1 else 1.4
		lookX += delta.X * scale
		lookY += delta.Y * scale
	end
end)
UIS.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.MouseButton2 then
		drags.mouse = nil
	elseif drags[input] then
		if drags[input].steer then
			stick = Vector2.zero
		end
		drags[input] = nil
	end
end)
local function down(a, b)
	return if not UIS:GetFocusedTextBox() and (UIS:IsKeyDown(a) or UIS:IsKeyDown(b)) then 1 else 0
end
local function axes(dt)
	local K = Enum.KeyCode
	local x = down(K.D, K.Right) - down(K.A, K.Left) + stick.X
	local y = down(K.W, K.Up) - down(K.S, K.Down) + stick.Y
	for _, state in UIS:GetGamepadState(Enum.UserInputType.Gamepad1) do
		local p = state.Position
		if state.KeyCode == K.Thumbstick1 and p.Magnitude > 0.18 then
			x += p.X
			y += p.Y
		elseif state.KeyCode == K.Thumbstick2 and p.Magnitude > 0.18 then
			lookX += p.X * 14 * dt * 60
			lookY -= p.Y * 14 * dt * 60
		end
	end
	local l = math.max(1, math.sqrt(x * x + y * y))
	return x / l, y / l
end

local function money(v)
	local s = tostring(math.floor(v + 0.5))
	return "$" .. s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
end
local function stars()
	local n = 0
	for _, need in Sim.STARS do
		if game_.dollars >= need then
			n += 1
		end
	end
	return n
end

function begin(next_)
	-- Ease from wherever the camera is now into the new view.
	local camera = workspace.CurrentCamera
	if camera.CameraType == Enum.CameraType.Scriptable then
		blendFrom, blendTime = camera.CFrame, 0
	end
	game_.reset()
	resetCrops()
	flush()
	tornado.sandbox = if next_ == "sandbox" then { radius = 14, wind = 0.55 } else nil
	tornado.reset(START_X, START_Z)
	yaw, pitch, shake, idle = math.pi / 4, 0, 0, next_ == "title"
	camX, camZ, distance = shape.x, shape.z, wantedDistance()
	screen, paused, timeLeft, surgeAsked = next_, false, T.run_seconds, false
	startButton.Visible = false
	menu.stats({
		best = money(record.best),
		stars = `{record.stars}/5`,
		runs = record.runs,
		destroyed = record.destroyed,
		lifted = record.lifted,
	})
	menu.show(if next_ == "title" then "title" else false)
	local playing = next_ ~= "title"
	surgeButton.Visible, pauseButton.Visible, soundButton.Visible = playing, playing, not playing
	top.Visible, info.Visible, help.Visible = true, true, true
	-- The player list would cover the top-right button.
	if playing then
		pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.PlayerList, false)
	end
	top.Text, info.Text = "", ""
	centre.Text = ""
	centre.Size = UDim2.new(1, 0, 0, 36)
	shownStars = 0
	ready = false
	Sound.track(if next_ == "title" then "menu" else "chase")
	if next_ ~= "title" then
		Sound.play("siren")
	end
	help.Text = if next_ == "title" then ""
		elseif UIS.TouchEnabled and not UIS.KeyboardEnabled then "Drag left side to steer · drag right side to look"
		else "WASD steer · drag to look · Space surge · P pause · R restart · M menu · N sound"
end
local function toggleSound()
	local on = Sound.toggle()
	soundButton.Text = if on then "Sound on" else "Sound off"
	menu.sound(on)
end
toggleSoundKey = toggleSound
soundButton.Activated:Connect(function()
	Sound.play("tap")
	toggleSound()
end)
startButton.Activated:Connect(function()
	Sound.play("tap")
	begin("title")
end)
local function tapped(action)
	return function()
		Sound.play("tap")
		action()
	end
end
menu = Menu.create(Players.LocalPlayer.PlayerGui, {
	start = tapped(function()
		begin("run")
	end),
	sandbox = tapped(function()
		begin("sandbox")
	end),
	resume = tapped(function()
		setPaused(false)
	end),
	restart = tapped(function()
		begin(screen)
	end),
	title = tapped(function()
		begin("title")
	end),
	sound = tapped(toggleSound),
})
pauseButton.Activated:Connect(tapped(function()
	if screen == "run" or screen == "sandbox" then
		setPaused(true)
	end
end))

-- The button is its own meter: it fills as the surge charges and stays grey until ready.
surgeButton.Text = ""
local surgeFill = Instance.new("Frame")
surgeFill.AnchorPoint = Vector2.new(0, 1)
surgeFill.Position = UDim2.fromScale(0, 1)
surgeFill.BorderSizePixel = 0
surgeFill.ZIndex = 0 -- under the outline
surgeFill.Parent = surgeButton
local surgeText = Instance.new("TextLabel")
surgeText.BackgroundTransparency = 1
surgeText.Size = UDim2.fromScale(1, 1)
surgeText.ZIndex = 3
surgeText.Font = Enum.Font.GothamBold
surgeText.TextSize = 20
surgeText.Text = "SURGE"
surgeText.Parent = surgeButton
local GREY, DARK_GREY = Color3.fromRGB(125, 125, 125), Color3.fromRGB(55, 55, 55)
local surgeLevel = 0
local function updateSurge(dt)
	local active = tornado.surge > 0
	local canSurge = not active and tornado.charge >= 1
	-- While surging the fill drains away.
	local wanted = if active then tornado.surge / T.surge_seconds else math.clamp(tornado.charge, 0, 1)
	surgeLevel += (wanted - surgeLevel) * (1 - math.exp(-dt * 10))
	surgeFill.Size = UDim2.fromScale(1, surgeLevel)
	local lit = canSurge or active
	surgeFill.BackgroundColor3 = if lit then Color3.new(1, 1, 1) else DARK_GREY
	surgeText.TextColor3 = if canSurge then Color3.new() elseif active then Color3.new(1, 1, 1) else GREY
	surgeText.TextStrokeTransparency = if active then 0 else 1
	for _, object in surgeButton:GetDescendants() do
		if object:IsA("UIStroke") then
			object.Color = if lit then Color3.new(1, 1, 1) else GREY
		elseif object:IsA("Frame") and object.ZIndex == 5 then
			object.BackgroundColor3 = if lit then Color3.new(1, 1, 1) else GREY
		end
	end
end

surgeButton.Activated:Connect(function()
	surgeAsked = true
end)

-- weather/effects.ts lightning: thunder arrives after the flash, later the further off it struck.
local flash = Instance.new("ColorCorrectionEffect")
flash.Name = "StormFlash"
flash.Parent = game:GetService("Lighting")
local function lightning(dt)
	flash.Brightness *= math.exp(-dt * 7)
	nextBolt -= dt
	if nextBolt <= 0 then
		nextBolt = 8 * (0.5 + math.random()) * (1 - 0.35 * shape.growth)
		local d = 420 + math.random() * 420
		flash.Brightness = 0.12
		task.delay(d * 1.6 / 1000, Sound.play, if d < 520 then "crack" else "thunder", 1.2 - d / 1100)
	end
end

local function step(dt)
	dt = math.min(dt, 1 / 20)
	local x, y = axes(dt)
	if screen == "run" or screen == "sandbox" then
		if paused then
			Sound.update(dt, tornado.growth, activity, tornado.surge > 0, 0.25)
			activity *= math.exp(-dt * 0.9)
			centre.Text = ""
			menu.update(workspace.CurrentCamera, dt)
			lookX, lookY = 0, 0
			return
		end
		centre.Text = ""
		local c, s = math.cos(yaw), math.sin(yaw)
		local gx, gz = x * c + y * s, -x * s + y * c
		if screen == "run" and (x ~= 0 or y ~= 0) then
			gx, gz = game_.guide(dt, gx, gz)
		else
			game_.quiet += dt
		end
		if surgeAsked and tornado.trySurge() then
			kick(0.7)
			Sound.play("surge")
		end
		surgeAsked = false
		local ef = tornado.ef()
		tornado.update(dt, gx, gz)
		game_.updateDamage(dt)
		local cut = flatten(shape.x, shape.z, tornado.reach() * 1.15)
		if cut > 0 then
			game_.dollars += cut * 22
			tornado.feed(cut * 0.02)
			activity = math.min(1.2, activity + cut * 0.004)
		end
		if tornado.ef() > ef then
			if screen == "run" then
				kick(0.4)
				Sound.play("grow")
			end
		end
		if tornado.charge >= 1 and not ready then
			Sound.play("ready")
		end
		ready = tornado.charge >= 1
		if stars() > shownStars then
			Sound.play("star")
		end
		shownStars = stars()
		if screen == "run" then
			timeLeft -= dt
		end
		top.Text = money(game_.dollars)
		updateSurge(dt)
		info.Text = `EF{tornado.ef()} · {tornado.mph()} mph · {stars()}/5 stars`
			.. (if screen == "run" then ` · {math.ceil(math.max(0, timeLeft))}s` else "")
		updateCamera(dt, x, lookX, lookY)
		if screen == "run" and timeLeft <= 0 then
			screen, idle = "end", true
			best = math.max(best, game_.dollars)
			record.best = best
			record.stars = math.max(record.stars, stars())
			record.runs += 1
			record.destroyed += game_.destroyed
			if game_.lifted and game_.lifted.heft > record.heft then
				record.lifted, record.heft = game_.lifted.name, game_.lifted.heft
			end
			startButton.Visible = true
			surgeButton.Visible, pauseButton.Visible, soundButton.Visible = false, false, true
			Sound.play("end")
			Sound.track("menu")
			for i = 1, stars() do
				task.delay(0.72 + (i - 1) * 0.28, Sound.play, "star")
			end
			startButton.Text = "Menu"
			centre.Text = `{money(game_.dollars)} · {stars()}/5 stars · EF{tornado.ef()}\nBiggest lifted: {if game_.lifted then game_.lifted.name else "Nothing"}\nDestroyed: {game_.destroyed} · Best: {money(best)}`
			centre.Size = UDim2.new(1, 0, 0, 120)
		end
	else
		titleClock += dt
		local f = if screen == "title" then { 0.5, 0.37, 0.16 } else { 0.3, 0.3, 0.2 }
		tornado.update(dt, math.sin(titleClock * f[1]) * f[3], math.cos(titleClock * f[2]) * f[3])
		game_.updateDamage(dt * 0.5)
		updateCamera(dt, 0, 0, 0)
	end
	menu.update(workspace.CurrentCamera, dt)
	lookX, lookY = 0, 0
	game_.updateDebris(dt)
	flush()
	lightning(dt)
	Sound.update(dt, tornado.growth, activity, tornado.surge > 0, if screen == "title" then 0.6 else 1)
	activity *= math.exp(-dt * 0.9)
end

begin("title")
workspace:SetAttribute("GameReady", true)
State.shape = shape
RunService:BindToRenderStep("StormGame", Enum.RenderPriority.Camera.Value, step)
