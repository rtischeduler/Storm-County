local ReplicatedFirst = game:GetService("ReplicatedFirst")
local Players = game:GetService("Players")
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
cover.BackgroundColor3 = Color3.fromRGB(10, 11, 13)
cover.Position = UDim2.fromScale(-1, -1)
cover.Size = UDim2.fromScale(3, 3)
cover.Parent = gui
gui.Parent = player:WaitForChild("PlayerGui")
ReplicatedFirst:RemoveDefaultLoadingScreen()

local function coreGui(enabled)
	pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.All, enabled)
end
coreGui(false)

local logo = Instance.new("TextLabel")
logo.Name = "Logo"
logo.BackgroundTransparency = 1
logo.AnchorPoint = Vector2.new(0.5, 1)
logo.Position = UDim2.fromScale(0.5, 0.5)
logo.Size = UDim2.fromScale(0.86, 0.16)
logo.ZIndex = 2
logo.FontFace = Font.new("rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy)
logo.Text = "STORM COUNTY"
logo.TextColor3 = Color3.new(1, 1, 1)
logo.TextScaled = true
local limit = Instance.new("UITextSizeConstraint")
limit.MaxTextSize = 96
limit.Parent = logo
logo.Parent = gui

local function rounded(name, color, parent)
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = color
	frame.BorderSizePixel = 0
	frame.ZIndex = 2
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = frame
	frame.Parent = parent
	return frame
end

local track = rounded("Bar", Color3.fromRGB(34, 36, 41), gui)
track.AnchorPoint = Vector2.new(0.5, 0)
track.Position = UDim2.new(0.5, 0, 0.5, 24)
track.Size = UDim2.new(0.44, 0, 0, 4)
local width = Instance.new("UISizeConstraint")
width.MaxSize = Vector2.new(480, 4)
width.Parent = track

local fill = rounded("Fill", Color3.new(1, 1, 1), track)
fill.Size = UDim2.fromScale(0, 1)

local function progress(amount, seconds)
	TweenService:Create(fill, TweenInfo.new(seconds, Enum.EasingStyle.Quad), { Size = UDim2.fromScale(amount, 1) }):Play()
end

-- The bar follows the real loading stages. Give up after 90 s rather than trap anyone.
local started = os.clock()
local stages = {
	function()
		return game:IsLoaded()
	end,
	function()
		return workspace:GetAttribute("GameReady")
	end,
	function()
		return workspace:GetAttribute("StormReady")
	end,
	function()
		return workspace:GetAttribute("MaterialsReady")
	end,
}
local shown = -1
while true do
	local done = 0
	for _, stage in stages do
		if stage() then
			done += 1
		end
	end
	if done ~= shown then
		shown = done
		progress(done / #stages, 0.6)
	end
	local elapsed = os.clock() - started
	if (done == #stages and elapsed >= 3) or elapsed >= 90 then
		break
	end
	task.wait(0.1)
end
progress(1, 0.3)
task.wait(0.5)

local info = TweenInfo.new(1.4, Enum.EasingStyle.Sine)
TweenService:Create(logo, info, { TextTransparency = 1 }):Play()
TweenService:Create(track, info, { BackgroundTransparency = 1 }):Play()
TweenService:Create(fill, info, { BackgroundTransparency = 1 }):Play()
local fade = TweenService:Create(cover, info, { BackgroundTransparency = 1 })
fade:Play()
fade.Completed:Wait()
gui:Destroy()
coreGui(true)
player:SetAttribute("StormLoading", false)
