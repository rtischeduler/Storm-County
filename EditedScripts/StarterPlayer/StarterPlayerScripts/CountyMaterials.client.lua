local AssetService = game:GetService("AssetService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local STUDS = 1 / 0.28
local TAG = "CountyMaterial"
local COUNTY_SIZE, COUNTY_PX, COUNTY_TILES = 700, 2048, 4
local COUNTRY_SIZE, COUNTRY_PX, COUNTRY_TILES = 3200, 1024, 8

local TextureData = require(ReplicatedStorage:WaitForChild("TextureData"))
local decode = require(ReplicatedStorage:WaitForChild("JpegDecoder"))
local Textures = require(ReplicatedStorage:WaitForChild("CountyTextures"))

local clock = os.clock()
local function pause()
	if os.clock() - clock > 0.008 then
		task.wait()
		clock = os.clock()
	end
end

local function cached(make)
	local store = {}
	return function(key)
		if store[key] == nil then
			store[key] = table.pack(make(key))
		end
		return table.unpack(store[key], 1, store[key].n)
	end
end

local photo = cached(function(name)
	local pixels, width, height = decode(TextureData[name], pause)
	return { pixels = pixels, width = width, height = height }
end)

local function editable(image)
	local size = Vector2.new(image.width, image.height)
	local out = AssetService:CreateEditableImage({ Size = size })
	assert(out, "out of EditableImage memory")
	out:WritePixelsBuffer(Vector2.zero, size, image.pixels)
	return Content.fromObject(out)
end

local value = cached(function(number)
	local byte = math.floor(number * 255 + 0.5)
	return editable(Textures.solid(byte, byte, byte))
end)

local white = cached(function()
	return editable(Textures.solid(255, 255, 255))
end)

local tiled = cached(function(name)
	local color, normal = Textures[name](pause)
	return editable(color), editable(normal)
end)

local photoMaps = cached(function(name)
	local gain = name == "planks" and 2.6 or 1.6
	return editable(Textures.scaled(photo(name), gain ^ (1 / 2.2))), editable(photo(name .. "-n"))
end)

local function surface(color, normal, rough, metal)
	return { ColorMap = color, NormalMap = normal, RoughnessMap = value(rough), MetalnessMap = value(metal or 0) }
end

local function fromTile(name, rough, metal)
	return function()
		local color, normal = tiled(name)
		return surface(color, normal, rough, metal)
	end
end

local function fromPhoto(name, rough)
	return function()
		local color, normal = photoMaps(name)
		return surface(color, normal, rough)
	end
end

local function plain(rough, metal)
	return function()
		return surface(white(1), nil, rough, metal)
	end
end

local function window(lit, rough)
	return function()
		local color, mask = Textures.window(lit)
		local maps = surface(editable(color), nil, rough)
		if lit then
			maps.EmissiveMask = editable(mask)
		end
		return maps
	end
end

local function road(kind, rough)
	return function()
		local color, normal = Textures.road(kind, photo("mud-n"), pause)
		return surface(editable(color), editable(normal), rough)
	end
end

local MATERIALS = {
	siding = fromTile("siding", 0.75),
	shingle = fromTile("shingle", 0.9),
	metal = fromTile("metal", 0.45, 0.25),
	brick = fromPhoto("brick", 0.85),
	concrete = fromTile("concrete", 0.8),
	wood = fromPhoto("planks", 0.82),
	paint = plain(0.4),
	window = window(false, 0.14),
	windowLit = window(true, 0.2),
	cyl = fromTile("metal", 0.42, 0.35),
	pipe = plain(0.55, 0.15),
	cone = function()
		local color = tiled("metal")
		return surface(color, nil, 0.4, 0.35)
	end,
	dome = plain(0.35),
	car = plain(0.22, 0.1),
	tractor = plain(0.4),
	bale = plain(0.95),
	sidewalk = plain(0.5),
	highway = road("highway", 0.6),
	street = road("street", 0.62),
	dirt = road("dirt", 0.8),
	crops = function()
		return surface(editable(Textures.crop(pause)), nil, 0.9)
	end,
}

local function create(maps)
	local mask = maps.EmissiveMask
	local ok, result = pcall(function()
		return AssetService:CreateSurfaceAppearanceAsync(maps)
	end)
	if not ok and mask then
		maps.EmissiveMask = nil
		ok, result = pcall(function()
			return AssetService:CreateSurfaceAppearanceAsync(maps)
		end)
		mask = nil
	end
	assert(ok, result)
	if mask then
		pcall(function()
			result.EmissiveTint = Color3.new(0.9, 0.75, 0.5)
			result.EmissiveStrength = 1
		end)
	end
	return result
end

local base = cached(function(name)
	local ok, result = pcall(function()
		local appearance = create(MATERIALS[name]())
		if name == "crops" then
			appearance.AlphaMode = Enum.AlphaMode.Transparency
		end
		return appearance
	end)
	if not ok then
		warn(`CountyMaterials: "{name}" failed: {result}`)
		return false
	end
	return result
end)

local tints = {}

local function appearanceFor(name, tint)
	local template = base(name)
	if not template then
		return nil
	end
	local key = name .. tint:ToHex()
	if not tints[key] then
		local copy = template:Clone()
		copy.Color = tint
		tints[key] = copy
	end
	return tints[key]:Clone()
end

local queue = {}

local function enqueue(part)
	table.insert(queue, part)
end

local function dress(part)
	if not part.Parent or part:FindFirstChildOfClass("SurfaceAppearance") then
		return
	end
	local name = part:GetAttribute("Mat")
	if not MATERIALS[name] then
		return
	end
	local appearance = appearanceFor(name, part:GetAttribute("Tint") or Color3.new(1, 1, 1))
	if not appearance then
		return
	end
	appearance.Parent = part
	if part:GetAttribute("Overlay") then
		part.Transparency = 0
	end
end

local function hide(folder)
	if not folder then
		return
	end
	local function one(item)
		if item:IsA("BasePart") and not item:HasTag(TAG) and not item:GetAttribute("GroundTile") then
			item.LocalTransparencyModifier = 1
		end
	end
	for _, item in folder:GetDescendants() do
		one(item)
	end
	folder.DescendantAdded:Connect(one)
end

local function ground(county)
	local holder = county:WaitForChild("GroundTiles", 30)
	if not holder then
		return
	end
	local structures = {}
	for kind, x, z, radius in string.gmatch(county:GetAttribute("Footprints") or "", "(%a+),([%-%.%d]+),([%-%.%d]+),([%-%.%d]+)") do
		table.insert(structures, { kind = kind, x = tonumber(x), z = tonumber(z), radius = tonumber(radius) })
	end
	local detail, grass = Textures.grassDetail(photo("grass"))
	local detailContent = editable(detail)
	local rough = 0.93
	local complete = true

	local function build(part)
		local county_ = part:GetAttribute("Region") == "county"
		local size = county_ and COUNTY_SIZE or COUNTRY_SIZE
		local px = county_ and COUNTY_PX or COUNTRY_PX
		local tilePx = px // (county_ and COUNTY_TILES or COUNTRY_TILES)
		local ok, err = pcall(function()
			local image = Textures.ground(size, px, tilePx, part:GetAttribute("Column"), part:GetAttribute("Row"), county_ and structures or {}, grass, pause)
			local appearance = create(surface(editable(image), nil, rough))
			appearance.Parent = part
		end)
		if not ok then
			complete = false
			warn(`CountyMaterials: ground tile failed: {err}`)
			return
		end
		part.Transparency = 0
		if county_ then
			local texture = Instance.new("Texture")
			texture.Face = Enum.NormalId.Top
			texture.TextureContent = detailContent
			texture.StudsPerTileU = STUDS / 0.21
			texture.StudsPerTileV = STUDS / 0.21
			texture.Parent = part
		end
	end

	local tiles = holder:GetChildren()
	table.sort(tiles, function(a, b)
		return a:GetAttribute("Region") == "county" and b:GetAttribute("Region") ~= "county"
	end)
	for _, part in tiles do
		build(part)
		pause()
	end
	if complete and #tiles > 0 then
		hide(county:FindFirstChild("Ground"))
	end
end

local county = workspace:WaitForChild("County")
if not county:GetAttribute("Ready") then
	county:GetAttributeChangedSignal("Ready"):Wait()
end

CollectionService:GetInstanceAddedSignal(TAG):Connect(enqueue)
for _, part in CollectionService:GetTagged(TAG) do
	enqueue(part)
end

local groundDone = false
task.spawn(function()
	ground(county)
	groundDone = true
end)

local roadsHidden = false
local index = 1
while true do
	while index <= #queue do
		local part = queue[index]
		queue[index] = false
		index += 1
		local ok, err = pcall(dress, part)
		if not ok then
			warn(`CountyMaterials: {err}`)
		end
		pause()
	end
	table.clear(queue)
	index = 1
	local sheets = county:FindFirstChild("Roads")
	if not roadsHidden and sheets and sheets:FindFirstChild("MeshPart") and base("street") and base("highway") and base("dirt") then
		roadsHidden = true
		hide(county:FindFirstChild("Roads"))
	end
	if groundDone and #queue == 0 then
		workspace:SetAttribute("MaterialsReady", true)
	end
	task.wait(0.25)
end
