local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")

local WIDTH, HEIGHT = 256, 144
local TAN = math.tan(0.4)

local pixels = buffer.create(WIDTH * HEIGHT * 4)
for y = 0, HEIGHT - 1 do
	local v = ((y + 0.5) / HEIGHT * 2 - 1) * TAN
	for x = 0, WIDTH - 1 do
		local u = ((x + 0.5) / WIDTH * 2 - 1) * TAN * WIDTH / HEIGHT
		local factor = (1 + u * u + v * v) ^ -1.12
		local alpha = math.floor((1 - factor ^ (1 / 2.2)) * 255 + 0.5)
		buffer.writeu32(pixels, (y * WIDTH + x) * 4, alpha * 16777216)
	end
end

local size = Vector2.new(WIDTH, HEIGHT)
local image = AssetService:CreateEditableImage({ Size = size })
if not image then
	warn("CountyVignette: out of EditableImage memory")
	return
end
image:WritePixelsBuffer(Vector2.zero, size, pixels)

local gui = Instance.new("ScreenGui")
gui.Name = "CountyVignette"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.None
gui.DisplayOrder = -10

local label = Instance.new("ImageLabel")
label.BackgroundTransparency = 1
label.Size = UDim2.fromScale(1, 1)
label.ImageContent = Content.fromObject(image)
label.Parent = gui
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
