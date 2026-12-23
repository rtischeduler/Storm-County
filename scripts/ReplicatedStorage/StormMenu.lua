-- The title menu: two black slabs floating in front of the camera, drawn with SurfaceGuis.
local BLACK, WHITE = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
local FONT = Font.new("rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy)
local CANVAS = Vector2.new(600, 882)
local ASPECT = CANVAS.X / CANVAS.Y
local DEPTH, THICK, TURN = 8, 0.16, math.rad(14)
local FLIP_SECONDS = 0.7

local Menu = {}

local function make(class, props)
	local object = Instance.new(class)
	for key, value in props do
		if key ~= "Parent" then
			object[key] = value
		end
	end
	object.Parent = props.Parent
	return object
end

local function slab(color, material)
	return make("Part", {
		Anchored = true, CanCollide = false, CanTouch = false, CastShadow = false,
		Color = color, Material = material,
		TopSurface = Enum.SurfaceType.Smooth, BottomSurface = Enum.SurfaceType.Smooth,
	})
end

local function surface(part, canvas, playerGui)
	return make("SurfaceGui", {
		Name = "StormMenu", Adornee = part, Face = Enum.NormalId.Front,
		SizingMode = Enum.SurfaceGuiSizingMode.FixedSize, CanvasSize = canvas,
		LightInfluence = 0, ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Enabled = false, Parent = playerGui,
	})
end

-- A sharp white outline with a small white square on each corner.
local function outline(parent, line, square)
	local edge = make("Frame", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(line, line),
		Size = UDim2.new(1, -line * 2, 1, -line * 2), Parent = parent,
	})
	make("UIStroke", { Color = WHITE, Thickness = line, LineJoinMode = Enum.LineJoinMode.Miter, Parent = edge })
	for _, x in { 0, 1 } do
		for _, y in { 0, 1 } do
			make("Frame", {
				AnchorPoint = Vector2.new(x, y), Position = UDim2.fromScale(x, y),
				Size = UDim2.fromOffset(square, square), BackgroundColor3 = WHITE,
				BorderSizePixel = 0, ZIndex = 5, Parent = parent,
			})
		end
	end
end
Menu.outline = outline

local function text(parent, value, x, y, w, h, align)
	return make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
		FontFace = FONT, Text = value, TextColor3 = WHITE, TextScaled = true,
		TextXAlignment = align or Enum.TextXAlignment.Center, Parent = parent,
	})
end

function Menu.create(playerGui, actions)
	local folder = make("Folder", { Name = "StormMenu3D" })
	local panels, buttons = {}, {}

	local function panel(side)
		local part = slab(BLACK, Enum.Material.Neon)
		part.Parent = folder
		local gui = surface(part, CANVAS, playerGui)
		local back = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = BLACK, BorderSizePixel = 0, Parent = gui })
		outline(back, 6, 30)
		-- Real cubes on the corners, standing proud of the slab.
		local corners = {}
		for _, x in { -0.5, 0.5 } do
			for _, y in { -0.5, 0.5 } do
				local cube = slab(WHITE, Enum.Material.Neon)
				cube.Parent = folder
				table.insert(corners, { part = cube, x = x, y = y })
			end
		end
		local p = { side = side, part = part, gui = gui, back = back, corners = corners }
		table.insert(panels, p)
		return p
	end

	local left, right = panel(-1), panel(1)

	local top = text(left.back, "STORM", 60, 80, 480, 130)
	local bottom = text(left.back, "COUNTY", 60, 210, 480, 130)
	make("Frame", { Position = UDim2.fromOffset(60, 376), Size = UDim2.fromOffset(480, 6), BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = left.back })

	-- Each button belongs to the title menu or the pause menu.
	local function button(mode, label, centre, action)
		local part = slab(BLACK, Enum.Material.Neon)
		local gui = surface(part, Vector2.new(468, 93), playerGui)
		local hit = make("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = BLACK, BorderSizePixel = 0, AutoButtonColor = false, Text = "", Parent = gui })
		outline(hit, 5, 16)
		local title = text(hit, label, 40, 22, 388, 49)
		local b = { mode = mode, part = part, gui = gui, title = title, centre = centre, lift = 0, hover = false }
		local function show(on)
			b.hover = on
			hit.BackgroundColor3 = if on then WHITE else BLACK
			title.TextColor3 = if on then BLACK else WHITE
		end
		b.reset = function()
			show(false)
			b.lift = 0
		end
		hit.MouseEnter:Connect(function()
			show(true)
		end)
		hit.MouseLeave:Connect(function()
			show(false)
		end)
		hit.Activated:Connect(function()
			if b.live() then
				action()
			end
		end)
		table.insert(buttons, b)
		return b
	end
	button("title", "START", 0.56, actions.start)
	button("title", "SANDBOX", 0.71, actions.sandbox)
	button("pause", "RESUME", 0.52, actions.resume)
	button("pause", "RESTART", 0.645, actions.restart)
	local soundToggle = button("pause", "SOUND ON", 0.77, actions.sound)
	button("pause", "MAIN MENU", 0.895, actions.title)

	text(right.back, "STATS", 60, 70, 480, 110)
	make("Frame", { Position = UDim2.fromOffset(60, 208), Size = UDim2.fromOffset(480, 6), BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = right.back })
	local values = {}
	for i, row in { { "best", "BEST DAMAGE" }, { "stars", "BEST STARS" }, { "runs", "RUNS PLAYED" }, { "destroyed", "STRUCTURES DESTROYED" }, { "lifted", "BIGGEST LIFTED" } } do
		local box = make("Frame", { Position = UDim2.fromOffset(48, 244 + (i - 1) * 120), Size = UDim2.fromOffset(504, 104), BackgroundColor3 = BLACK, BorderSizePixel = 0, Parent = right.back })
		outline(box, 3, 12)
		text(box, row[2], 24, 14, 456, 26, Enum.TextXAlignment.Left)
		values[row[1]] = text(box, "", 24, 46, 456, 44, Enum.TextXAlignment.Left)
	end

	local menu = {}
	local shown = false
	local mode = "title"
	local away = 1 -- 0 in place, 1 flipped off the sides and invisible

	for _, b in buttons do
		b.live = function()
			return shown and b.mode == mode
		end
	end

	-- Every transparency the menu starts with, so fading can return to it.
	local faded = {}
	local function track(object, property)
		table.insert(faded, { object = object, property = property, base = object[property] })
	end
	for _, list in { panels, buttons } do
		for _, item in list do
			track(item.part, "Transparency")
			for _, object in item.gui:GetDescendants() do
				if object:IsA("GuiObject") then
					track(object, "BackgroundTransparency")
					if object:IsA("TextLabel") or object:IsA("TextButton") then
						track(object, "TextTransparency")
					end
				elseif object:IsA("UIStroke") then
					track(object, "Transparency")
				end
			end
		end
	end
	for _, p in panels do
		for _, corner in p.corners do
			track(corner.part, "Transparency")
		end
	end

	local function visible(on)
		folder.Parent = if on then workspace.CurrentCamera else nil
		for _, p in panels do
			p.gui.Enabled = on
		end
		for _, b in buttons do
			local used = on and b.mode == mode
			b.gui.Enabled = used
			b.part.Parent = if used then folder else nil
		end
		-- Bloom would smear the white edges.
		local bloom = game:GetService("Lighting"):FindFirstChildOfClass("BloomEffect")
		if bloom then
			bloom.Enabled = not on
		end
	end

	-- next_ is "title", "pause" or false.
	function menu.show(next_)
		if not next_ then
			shown = false
			return
		end
		if shown and mode == next_ then
			return
		end
		if mode ~= next_ then
			away = 1 -- different contents flip in from the sides
		end
		mode, shown = next_, true
		top.Text = if mode == "pause" then "GAME" else "STORM"
		bottom.Text = if mode == "pause" then "PAUSED" else "COUNTY"
		for _, button in buttons do
			button.reset()
		end
		visible(true)
	end

	function menu.sound(on)
		soundToggle.title.Text = if on then "SOUND ON" else "SOUND OFF"
	end

	function menu.stats(stats)
		for key, label in values do
			label.Text = tostring(stats[key])
		end
	end

	-- Call after the camera has moved.
	function menu.update(camera, dt)
		local goal = if shown then 0 else 1
		if not shown and away >= 1 then
			return
		end
		away = if goal > away then math.min(goal, away + dt / FLIP_SECONDS) else math.max(goal, away - dt / FLIP_SECONDS)
		if away >= 1 and not shown then
			visible(false)
			return
		end
		local eased = away * away * (3 - 2 * away)
		for _, f in faded do
			f.object[f.property] = f.base + (1 - f.base) * eased
		end
		local view = camera.ViewportSize
		local aspect = view.X / math.max(1, view.Y)
		local tall = 2 * DEPTH * math.tan(math.rad(camera.FieldOfView) / 2)
		local wide = tall * aspect
		local portrait = aspect < 1
		local w = math.min(wide * (if portrait then 0.45 else 0.29), tall * 0.76 * ASPECT)
		local h = w / ASPECT
		local x = wide * (if portrait then 0.25 else 0.31)
		for _, p in panels do
			local frame = camera.CFrame * CFrame.new(p.side * x, 0, -DEPTH) * CFrame.Angles(0, -p.side * TURN, 0) * CFrame.Angles(0, math.pi, 0)
			-- Swing about the outer edge like a door, sliding off that side of the screen.
			local hinge = CFrame.new(-p.side * w / 2, 0, 0)
			frame = frame * hinge * CFrame.Angles(0, -p.side * eased * math.rad(100), 0) * hinge:Inverse()
			frame = camera.CFrame * CFrame.new(p.side * eased * w * 1.3, 0, 0) * camera.CFrame:ToObjectSpace(frame)
			p.frame = frame
			p.part.Size = Vector3.new(w, h, THICK)
			p.part.CFrame = frame
			local s = w * 0.045
			for _, corner in p.corners do
				corner.part.Size = Vector3.new(s, s, THICK * 2)
				corner.part.CFrame = frame * CFrame.new(corner.x * w, corner.y * h, -THICK / 2)
			end
		end
		for _, b in buttons do
			b.lift += ((if b.hover then 1 else 0) - b.lift) * (1 - math.exp(-dt * 14))
			b.part.Size = Vector3.new(w * 0.78, h * 0.105, THICK)
			-- Panel fractions are measured from the top; the slab's middle is zero.
			b.part.CFrame = left.frame * CFrame.new(0, (0.5 - b.centre) * h, -THICK - b.lift * w * 0.05)
		end
	end

	return menu
end

return Menu
