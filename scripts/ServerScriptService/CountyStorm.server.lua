-- Builds the far part of the cloud deck once. The client animates and textures everything else.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local M = require(ReplicatedStorage:WaitForChild("TornadoMath"))
local Deck = require(ReplicatedStorage:WaitForChild("TornadoDeckMesh"))

-- 0 = rope, 0.55 = the source sandbox cone (default), 1 = full wedge. Set before pressing Play.
local growth = math.clamp(workspace:GetAttribute("TornadoGrowth") or 0.55, 0, 1)

-- The player is the storm: no avatar.
local Players = game:GetService("Players")
Players.CharacterAutoLoads = false
for _, player in Players:GetPlayers() do
	if player.Character then
		player.Character:Destroy()
	end
end

local old = workspace:FindFirstChild("CountyStorm")
if old then
	old:Destroy()
end
-- A persistent model, so StreamingEnabled never drops the far deck.
local folder = Instance.new("Model")
folder.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
folder.Name = "CountyStorm"
folder:SetAttribute("Growth", growth)
folder.Parent = workspace

local s = M.shape(growth)
M.update(s, 1 / 60, 0, 0)

local CELL = 450
local cells = {}
for i = Deck.SPLIT, M.RINGS - 1 do
	for j = 0, M.AROUND - 1 do
		local x, z = Deck.point(i + 0.5, j + 0.5)
		local key = `{math.floor(x / CELL + 0.5)},{math.floor(z / CELL + 0.5)}`
		cells[key] = cells[key] or {}
		table.insert(cells[key], { i, j })
	end
end

for _, quads in cells do
	local ok, err = pcall(function()
		local part, _, _, centre = Deck.build(quads, s, false)
		part:SetAttribute("Offset", centre)
		part.CFrame = CFrame.new(Vector3.new(s.x, s.height, -s.z) * M.STUDS + centre)
		part.Parent = folder
	end)
	if not ok then
		warn(`CountyStorm: deck piece failed. Turn on Allow Mesh & Image APIs. {err}`)
		break
	end
end
folder:SetAttribute("Ready", true)
