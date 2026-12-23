local ReplicatedFirst = game:GetService("ReplicatedFirst")
local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
player:SetAttribute("StormLoading", true)

local gui = Instance.new("ScreenGui")
gui.Name = "StormLoading"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ScreenInsets = Enum.ScreenInsets.None
gui.ClipToDeviceSafeArea = false
gui.DisplayOrder = 1000000

-- Three screens wide and tall, so notches, safe areas and late resizes never show the world. It also eats clicks.
local cover = Instance.new("TextButton")
cover.Text = ""
cover.AutoButtonColor = false
cover.Modal = true
cover.BorderSizePixel = 0
cover.BackgroundColor3 = Color3.new()
cover.Position = UDim2.fromScale(-1, -1)
cover.Size = UDim2.fromScale(3, 3)
cover.Parent = gui
gui.Parent = player:WaitForChild("PlayerGui")
ReplicatedFirst:RemoveDefaultLoadingScreen()

local function coreGui(enabled)
	pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.All, enabled)
end
coreGui(false)

local function picture(x, y, w, h, aspect)
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(x, y)
	label.Size = UDim2.fromScale(w, h)
	label.ZIndex = 2
	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = aspect
	ratio.Parent = label
	label.Parent = gui
	return label
end
local logo = picture(0.5, 0.43, 0.9, 0.68, 800 / 520)
local spinner = picture(0.5, 0.85, 0.2, 0.17, 1)

local images = {}
local spin
local ok, err = pcall(function()
	local Art = require(script.Parent:WaitForChild("LoadingArt"))
	local function show(label, art)
		local image = AssetService:CreateEditableImage({ Size = Vector2.new(art.w, art.h) })
		assert(image, "no EditableImage memory")
		image:WritePixelsBuffer(Vector2.zero, image.Size, art.data)
		label.ImageContent = Content.fromObject(image)
		table.insert(images, image)
		return image
	end
	show(logo, Art.logo())
	local wind = show(spinner, Art.wind(0))
	local last = 0
	spin = RunService.RenderStepped:Connect(function()
		local now = os.clock()
		if now - last >= 1 / 30 then
			last = now
			wind:WritePixelsBuffer(Vector2.zero, wind.Size, Art.wind(now).data)
		end
	end)
end)
if not ok then
	warn(`LoadingScreen: {err}`)
	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Size = UDim2.fromScale(1, 1)
	title.ZIndex = 2
	title.Font = Enum.Font.GothamBlack
	title.TextSize = 48
	title.TextColor3 = Color3.new(1, 1, 1)
	title.Text = "STORM CHASERS"
	title.Parent = logo
end

-- Wait for the game, the materials and the first funnel image. Give up after 90 s rather than trap anyone.
local started = os.clock()
local function ready()
	return game:IsLoaded() and workspace:GetAttribute("GameReady") and workspace:GetAttribute("StormReady")
		and workspace:GetAttribute("MaterialsReady")
end
while (not ready() or os.clock() - started < 3) and os.clock() - started < 90 do
	task.wait(0.1)
end
task.wait(0.5)

local info = TweenInfo.new(1.4, Enum.EasingStyle.Sine)
TweenService:Create(logo, info, { ImageTransparency = 1 }):Play()
TweenService:Create(spinner, info, { ImageTransparency = 1 }):Play()
for _, child in logo:GetChildren() do
	if child:IsA("TextLabel") then
		TweenService:Create(child, info, { TextTransparency = 1 }):Play()
	end
end
local fade = TweenService:Create(cover, info, { BackgroundTransparency = 1 })
fade:Play()
fade.Completed:Wait()
if spin then
	spin:Disconnect()
end
gui:Destroy()
for _, image in images do
	image:Destroy()
end
coreGui(true)
player:SetAttribute("StormLoading", false)
