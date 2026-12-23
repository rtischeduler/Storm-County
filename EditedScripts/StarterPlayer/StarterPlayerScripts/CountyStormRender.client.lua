--!native
--!optimize 2
-- Runs the source game's funnel and cloud deck shaders on the CPU, into EditableImages.
-- The same script is the controller and, cloned under an Actor, a parallel worker.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local M = require(ReplicatedStorage:WaitForChild("TornadoMath"))
local State = require(ReplicatedStorage:WaitForChild("StormState"))

local WORKERS = 6
local DECK_W, DECK_H = 384, 168
local DECK_ROWS = 12 -- deck rows shaded per job
local MAX_W, MAX_H = 320, 256
local CLEAR_R, CLEAR_G, CLEAR_B = M.grade(0.186, 0.217, 0.167)

local function pack(r, g, b, a)
	return math.floor(r * 255 + 0.5) + math.floor(g * 255 + 0.5) * 256 + math.floor(b * 255 + 0.5) * 65536
		+ math.floor(a * 255 + 0.5) * 16777216
end

local CLEAR = pack(CLEAR_R, CLEAR_G, CLEAR_B, 0)

local actor = script:GetActor()
if actor then
	local result = actor:WaitForChild("Result")
	local index = actor:GetAttribute("Index")
	local clock = os.clock()
	M.prepare(function()
		if os.clock() - clock > 0.008 then
			task.wait()
			clock = os.clock()
		end
	end)

	-- Work in short slices. Without this every frame waits for the whole image.
	local budget, sliceStart = 0.003, 0
	local function pause()
		if os.clock() - sliceStart > budget then
			task.wait()
			task.desynchronize()
			sliceStart = os.clock()
		end
	end

	actor:BindToMessageParallel("job", function(job)
		local W, H = job.w, job.h
		budget, sliceStart = job.budget, os.clock()
		local lut = M.lut(job.s)
		local funnel = buffer.create(math.ceil(H / WORKERS) * W * 4)
		local row = 0
		for y = index, H - 1, WORKERS do
			M.row(job, lut, y, funnel, row * W * 4, CLEAR, pause)
			row += 1
		end

		local d = job.deck
		local ds = d.s
		local shapeX = (ds.topR + ds.flareR) * 2.1
		local deck = buffer.create(math.ceil(DECK_ROWS / WORKERS) * DECK_W * 4)
		row = 0
		for y = d.row + index, math.min(d.row + DECK_ROWS, DECK_H) - 1, WORKERS do
			local radius = ((y + 0.5) / DECK_H) ^ 2.4 * M.REACH
			for x = 0, DECK_W - 1 do
				local angle = (x + 0.5) / DECK_W * math.pi * 2
				local px, pz = math.cos(angle) * radius, math.sin(angle) * radius
				local wy = ds.height + M.deckY(px, pz, shapeX, ds.height, ds.time)
				local r, g, b, a = M.deckColor(px, pz, ds.x + ds.leanX + px, wy, ds.z + ds.leanZ + pz,
					d.ex, d.ey, d.ez, shapeX, ds.growth, ds.time)
				r, g, b = M.grade(r, g, b)
				buffer.writeu32(deck, (row * DECK_W + x) * 4, pack(r, g, b, a))
				if x % 32 == 31 then
					pause()
				end
			end
			row += 1
		end

		task.synchronize()
		result:Fire(index, funnel, deck)
	end)
	actor:SetAttribute("Ready", true)
	return
end

---------------------------------------------------------------- controller

local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Deck = require(ReplicatedStorage:WaitForChild("TornadoDeckMesh"))

local folder = workspace:WaitForChild("CountyStorm")
while not folder:GetAttribute("Ready") do
	folder:GetAttributeChangedSignal("Ready"):Wait()
end

local s = M.shape(folder:GetAttribute("Growth"))
M.update(s, 1 / 60, 0, 0)
local STUDS = M.STUDS
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

local function image(w, h)
	local made = AssetService:CreateEditableImage({ Size = Vector2.new(w, h) })
	assert(made, "CountyStorm: out of EditableImage memory")
	return made
end

local funnelImage = image(MAX_W, MAX_H)
local deckImage = image(DECK_W, DECK_H)

-- Funnel: an unlit, depth tested surface covering the march cylinder as seen from the camera.
local card = Instance.new("Part")
card.Name = "FunnelCard"
card.Anchored = true
card.CanCollide = false
card.CanQuery = false
card.CanTouch = false
card.CastShadow = false
card.Transparency = 1
card.Parent = folder

local gui = Instance.new("SurfaceGui")
gui.Name = "Funnel"
gui.ResetOnSpawn = false
gui.Adornee = card
gui.Face = Enum.NormalId.Front
gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
gui.LightInfluence = 0
gui.Brightness = 1
gui.MaxDistance = 100000
local label = Instance.new("ImageLabel")
label.BackgroundTransparency = 1
label.Size = UDim2.fromScale(1, 1)
label.ImageContent = Content.fromObject(funnelImage)
label.Visible = false
label.Parent = gui
gui.Parent = playerGui

-- Deck: live centre mesh plus the server's outer pieces, all sharing one texture.
local quads = {}
for i = 0, Deck.SPLIT - 1 do
	for j = 0, M.AROUND - 1 do
		table.insert(quads, { i, j })
	end
end
local centre, centreMesh, centreIds, centreOffset = Deck.build(quads, s, true)
centre:SetAttribute("Offset", centreOffset)
centre.Parent = folder

local deckParts = {}
local function addDeck(part)
	if part:IsA("MeshPart") and part.Name == "Deck" then
		part.TextureContent = Content.fromObject(deckImage)
		table.insert(deckParts, part)
	end
end
for _, child in folder:GetChildren() do
	addDeck(child)
end
folder.ChildAdded:Connect(addDeck)

-- weather/flecks.ts
local TONES = { "#4b4034", "#2d2b28", "#6b5a43", "#57604a", "#8a8375", "#39332c" }
local flecks, fleckFrames = {}, {}
for i = 1, 420 do
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	p.Color = Color3.fromHex(TONES[(i - 1) % #TONES + 1])
	p.Parent = folder
	flecks[i] = p
end

local function updateFlecks()
	local t, hash = s.time, M.hash
	for n, part in flecks do
		local i = n - 1
		local a0 = hash(i, 1)
		local rise = 0.09 + hash(i, 2) * 0.16
		local life = (t * rise * (0.6 + 0.4 * a0) + hash(i, 3)) % 1
		local h = life * (0.12 + hash(i, 4) ^ 2 * 0.7)
		local ax, az = M.axis(s, h)
		local low = 1 - math.min(1, h * 9)
		local R = M.radius(s, h) * (0.85 + hash(i, 5) * 0.85) + low * s.dustR * 0.35 * hash(i, 6)
		local v = 13 + 12 * hash(i, 7) + 10 * s.growth
		local a = a0 * 6.283 + t * math.min(v / math.max(R, 2.5), 4.4)
		local size = (if i < 420 * (0.22 + 0.78 * s.growth) then 1 else 0) * (0.22 + hash(i, 8) ^ 3 * (0.9 + 1.4 * s.growth)) * math.min(1, life * 8) * math.min(1, (1 - life) * 6)
		local sp = t * (3 + hash(i, 9) * 6) + i
		local cs, sn = math.cos(sp), math.sin(sp)
		local ca, sa = math.cos(a + i), math.sin(a + i)
		part.Size = Vector3.new(size, 0.08 * size, 0.42 * size) * STUDS
		fleckFrames[n] = CFrame.fromMatrix(
			Vector3.new(ax + math.cos(a) * R, 0.5 + h * s.height, -(az + math.sin(a) * R)) * STUDS,
			Vector3.new(ca * cs, sn, sa * cs),
			Vector3.new(-ca * sn, cs, -sa * sn)
		)
	end
	workspace:BulkMoveTo(flecks, fleckFrames, Enum.BulkMoveMode.FireCFrameChanged)
end

local actors = {}
local holder = Instance.new("Folder")
holder.Name = "StormWorkers"
local done = Instance.new("BindableEvent")
for k = 0, WORKERS - 1 do
	local a = Instance.new("Actor")
	a:SetAttribute("Index", k)
	local result = Instance.new("BindableEvent")
	result.Name = "Result"
	result.Parent = a
	result.Event:Connect(function(...)
		done:Fire(...)
	end)
	script:Clone().Parent = a
	a.Parent = holder
	actors[k + 1] = a
end
holder.Parent = script.Parent

local function snapshot()
	return table.clone(s)
end

local function eyeOf(camera)
	local p = camera.CFrame.Position / STUDS
	return p.X, p.Y, -p.Z
end

local height = 128
local shown = nil -- the pose the visible funnel image was rendered for
local send
local frame = 0
local job, waiting, started = nil, 0, 0
local deckPass, deckRow = nil, 0
local deckPixels = buffer.create(DECK_W * DECK_H * 4)

-- The image arrives a few frames late, so every frame the card is carried along with the storm and turned
-- to face wherever the camera is now.
local function follow()
	if not shown then
		return
	end
	local camera = workspace.CurrentCamera.CFrame
	if shown.screen then
		card.CFrame = camera * shown.view:ToObjectSpace(shown.cf)
		return
	end
	local axis = Vector3.new(s.x + s.leanX / 2, 0, -(s.z + s.leanZ / 2)) * STUDS
	local was, now = shown.eye - shown.axis, camera.Position - axis
	local turn = math.atan2(now.X, now.Z) - math.atan2(was.X, was.Z)
	card.CFrame = CFrame.new(axis) * CFrame.Angles(0, turn, 0) * CFrame.new(-shown.axis) * shown.cf
end

-- The rectangle the march cylinder covers, on a plane just in front of the dust skirt.
local function plane(camera, ex, ey, ez)
	local reach = M.reach(s)
	local ax, az = s.x + s.leanX / 2, s.z + s.leanZ / 2
	local fx, fz = ax - ex, az - ez
	local distance = math.sqrt(fx * fx + fz * fz)
	if distance > reach * 1.1 then
		fx, fz = fx / distance, fz / distance
		local back = math.min(s.dustR, distance * 0.5)
		local cx, cz = ax - fx * back, az - fz * back
		local rx, rz = fz, -fx
		local depth = distance - back
		local u0, u1, v0, v1 = math.huge, -math.huge, math.huge, -math.huge
		local good = true
		for k = 0, 23 do
			local a = k / 24 * math.pi * 2
			local qx, qz = ax + math.cos(a) * reach * 1.02 - ex, az + math.sin(a) * reach * 1.02 - ez
			local along = qx * fx + qz * fz
			if along <= 1 then
				good = false
				break
			end
			local t = depth / along
			local u = (ex + qx * t - cx) * rx + (ez + qz * t - cz) * rz
			u0, u1 = math.min(u0, u), math.max(u1, u)
			for _, y in { 0, s.height } do
				local v = ey + (y - ey) * t
				v0, v1 = math.min(v0, v), math.max(v1, v)
			end
		end
		v0 = math.max(v0, 0)
		if good and v1 > v0 and u1 - u0 < 570 and v1 - v0 < 570 then
			return { cx = cx, cy = 0, cz = cz, rx = rx, ry = 0, rz = rz, ux = 0, uy = 1, uz = 0,
				u0 = u0, u1 = u1, v0 = v0, v1 = v1, reach = reach }
		end
	end
	-- Inside or right beside the funnel: fill the view instead.
	local cf = camera.CFrame
	local look, right, up = cf.LookVector, cf.RightVector, cf.UpVector
	local hv = 1.5 * math.tan(math.rad(camera.FieldOfView) / 2)
	local hu = hv * camera.ViewportSize.X / camera.ViewportSize.Y
	return { screen = true, view = cf, cx = ex + look.X * 1.5, cy = ey + look.Y * 1.5, cz = ez - look.Z * 1.5,
		rx = right.X, ry = right.Y, rz = -right.Z, ux = up.X, uy = up.Y, uz = -up.Z,
		u0 = -hu, u1 = hu, v0 = -hv, v1 = hv, reach = reach }
end

function send()
	local camera = workspace.CurrentCamera
	local ex, ey, ez = eyeOf(camera)
	if deckRow == 0 then
		deckPass = { s = snapshot(), ex = ex, ey = ey, ez = ez }
	end
	job = plane(camera, ex, ey, ez)
	job.ex, job.ey, job.ez = ex, ey, ez
	job.s = snapshot()
	job.h = height
	job.w = math.clamp(math.floor(height * (job.u1 - job.u0) / (job.v1 - job.v0)), 32, MAX_W)
	job.seed = (frame % 32) * 0.618
	-- Milliseconds each worker may spend per frame; raise it for a faster-moving funnel.
	job.budget = math.clamp(workspace:GetAttribute("StormBudgetMs") or 5, 0.5, 12) / 1000
	job.deck = { s = deckPass.s, ex = deckPass.ex, ey = deckPass.ey, ez = deckPass.ez, row = deckRow }
	job.pixels = buffer.create(job.w * job.h * 4)
	local message = table.clone(job)
	message.pixels = nil
	frame += 1
	waiting = WORKERS
	started = os.clock()
	for _, a in actors do
		a:SendMessage("job", message)
	end
end

local function present()
	local W, H = job.w, job.h
	local size = Vector2.new(W, H)
	funnelImage:WritePixelsBuffer(Vector2.zero, size, job.pixels)
	local u, v = (job.u0 + job.u1) / 2, (job.v0 + job.v1) / 2
	local centreAt = Vector3.new(
		job.cx + job.rx * u + job.ux * v,
		job.cy + job.ry * u + job.uy * v,
		-(job.cz + job.rz * u + job.uz * v)
	) * STUDS
	local right = Vector3.new(job.rx, job.ry, -job.rz)
	local up = Vector3.new(job.ux, job.uy, -job.uz)
	card.Size = Vector3.new((job.u1 - job.u0) * STUDS, (job.v1 - job.v0) * STUDS, 0.05)
	-- The front face looks back at the viewer, so the part's right is the viewer's left.
	shown = {
		cf = CFrame.fromMatrix(centreAt, -right, up),
		screen = job.screen,
		view = job.view,
		axis = Vector3.new(job.s.x + job.s.leanX / 2, 0, -(job.s.z + job.s.leanZ / 2)) * STUDS,
		eye = Vector3.new(job.ex, 0, -job.ez) * STUDS,
	}
	gui.CanvasSize = size
	label.ImageRectSize = size
	label.Visible = true
	workspace:SetAttribute("StormReady", true)

	deckRow += DECK_ROWS
	if deckRow >= DECK_H then
		deckRow = 0
		deckImage:WritePixelsBuffer(Vector2.zero, Vector2.new(DECK_W, DECK_H), deckPixels)
		local ds = deckPass.s
		local brightness = math.clamp(workspace:GetAttribute("DeckBrightness") or 1, 0, 1)
		for i = 1, Deck.SPLIT - 1 do
			for j = 0, M.AROUND do
				centreMesh:SetPosition(centreIds[i * 1000 + j], Deck.position(i, j, ds, ds.time))
			end
		end
		for _, part in deckParts do
			part.Color = Color3.new(brightness, brightness, brightness)
			part.Transparency = 0.02
		end
	end

	-- Trade funnel resolution for frame rate.
	local took = os.clock() - started
	if took > 0.07 then
		height = math.max(80, height - 12)
	elseif took < 0.045 then
		height = math.min(MAX_H, height + 8)
	end
	job = nil
end

done.Event:Connect(function(index, funnel, deck)
	if not job then
		return
	end
	local W, H = job.w, job.h
	local row = 0
	for y = index, H - 1, WORKERS do
		buffer.copy(job.pixels, y * W * 4, funnel, row * W * 4, W * 4)
		row += 1
	end
	row = 0
	for y = deckRow + index, math.min(deckRow + DECK_ROWS, DECK_H) - 1, WORKERS do
		buffer.copy(deckPixels, y * DECK_W * 4, deck, row * DECK_W * 4, DECK_W * 4)
		row += 1
	end
	waiting -= 1
	if waiting == 0 then
		present()
		-- Start the next image now instead of waiting for the next frame.
		send()
		follow()
	end
end)

for _, a in actors do
	while not a:GetAttribute("Ready") do
		a:GetAttributeChangedSignal("Ready"):Wait()
	end
end

local clock = 0
RunService.RenderStepped:Connect(function(dt)
	dt = math.min(dt, 1 / 20)
	clock += dt
	-- CountyGame drives the storm; drift like the title screen until it has loaded.
	if State.shape then
		for key, value in State.shape do
			s[key] = value
		end
	else
		M.update(s, dt, math.sin(clock * 0.5) * 0.16, math.cos(clock * 0.37) * 0.16)
	end
	local origin = Vector3.new(s.x + s.leanX, s.height, -(s.z + s.leanZ)) * STUDS
	for _, part in deckParts do
		part.CFrame = CFrame.new(origin + part:GetAttribute("Offset"))
	end
	updateFlecks()
	follow()
	if not job then
		send()
	end
end)
