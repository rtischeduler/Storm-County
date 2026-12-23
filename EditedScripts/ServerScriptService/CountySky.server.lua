--!native
local AssetService = game:GetService("AssetService")
local Lighting = game:GetService("Lighting")

local SkyMath = require(script.Parent:WaitForChild("SkyMath"))

local FACE = 512
local METRE = 1 / 0.28

local clock = os.clock()
local function pause()
	if os.clock() - clock > 0.01 then
		task.wait()
		clock = os.clock()
	end
end

local function rgb(r, g, b)
	return Color3.new(r, g, b)
end

local function set(instance, property, value)
	local ok, err = pcall(function()
		instance[property] = value
	end)
	if not ok then
		warn(`CountySky: could not set {property}: {err}`)
	end
end

local function aimSun()
	local target = Vector3.new(table.unpack(SkyMath.SUN_WORLD)).Unit
	local best, bestTime, bestLatitude = -2, 14, 0
	for latitude = -90, 90, 3 do
		Lighting.GeographicLatitude = latitude
		for hour = 0, 23.9, 0.2 do
			Lighting.ClockTime = hour
			local score = Lighting:GetSunDirection():Dot(target)
			if score > best then
				best, bestTime, bestLatitude = score, hour, latitude
			end
		end
	end
	Lighting.GeographicLatitude = bestLatitude
	Lighting.ClockTime = bestTime
end

local function light()
	for _, child in Lighting:GetChildren() do
		if child:IsA("Sky") or child:IsA("Atmosphere") or child:IsA("PostEffect") or child:IsA("ColorGradingEffect") then
			child:Destroy()
		end
	end
	aimSun()
	set(Lighting, "LightingStyle", Enum.LightingStyle.Realistic)
	set(Lighting, "PrioritizeLightingQuality", true)
	Lighting.Brightness = 2.9
	Lighting.ColorShift_Top = Color3.fromHex("#ffdf9e")
	Lighting.OutdoorAmbient = Color3.fromRGB(101, 115, 108)
	Lighting.Ambient = Color3.fromRGB(44, 44, 34)
	Lighting.EnvironmentDiffuseScale = 1
	Lighting.EnvironmentSpecularScale = 0.95
	Lighting.ExposureCompensation = 0
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.2
	Lighting.FogColor = rgb(SkyMath.grade(table.unpack(SkyMath.FOG)))
	Lighting.FogStart = 150 * METRE
	Lighting.FogEnd = 1400 * METRE

	local grading = Instance.new("ColorGradingEffect")
	set(grading, "TonemapperPreset", Enum.TonemapperPreset.Retro)
	grading.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Threshold = 0.95
	bloom.Intensity = 0.28
	bloom.Size = 24
	bloom.Parent = Lighting
end

local function bakeFace(direction)
	local pixels = buffer.create(FACE * FACE * 4)
	for y = 0, FACE - 1 do
		local row = (y + 0.5) / FACE * 2 - 1
		for x = 0, FACE - 1 do
			local r, g, b = SkyMath.color(direction((x + 0.5) / FACE * 2 - 1, row))
			local dither = ((x * 7 + y * 13) % 16) / 16
			local packed = math.floor(r * 255 + dither)
				+ math.floor(g * 255 + dither) * 256
				+ math.floor(b * 255 + dither) * 65536
				+ 4278190080
			buffer.writeu32(pixels, (y * FACE + x) * 4, packed)
		end
		pause()
	end
	local size = Vector2.new(FACE, FACE)
	local image = AssetService:CreateEditableImage({ Size = size })
	assert(image, "out of EditableImage memory")
	image:WritePixelsBuffer(Vector2.zero, size, pixels)
	local result, content = AssetService:CreateDataModelContentAsync(Content.fromObject(image))
	image:Destroy()
	assert(result == Enum.CreateContentResult.Success, `CreateDataModelContentAsync returned {result}`)
	return content
end

light()

local ok, err = pcall(function()
	SkyMath.prepare(pause)
	local sky = Instance.new("Sky")
	sky.Name = "StormSky"
	sky.CelestialBodiesShown = false
	sky.StarCount = 0
	for property, direction in SkyMath.FACES do
		sky[property] = bakeFace(direction)
	end
	sky.Parent = Lighting
end)
if not ok then
	warn(`CountySky: skybox failed: {err}`)
end
