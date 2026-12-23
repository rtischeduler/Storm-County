local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local process = require("@lune/process")

local inputPath = process.args[1]
local outputPath = process.args[2]
local reportPath = process.args[3]
local editedDir = process.args[4]
local manifestPath = process.args[5]

local game = roblox.deserializePlace(fs.readFile(inputPath))

local function sanitize(name)
	local s = name:gsub('[<>:"/\\|?*%c]', "_")
	s = s:gsub("^%s+", ""):gsub("%s+$", "")
	if s == "" or s == "." or s == ".." then
		s = "_"
	end
	return s
end

local function isScript(i)
	local c = i.ClassName
	return c == "Script" or c == "LocalScript" or c == "ModuleScript"
end

local function hasScripts(i)
	if isScript(i) then
		return true
	end
	for _, d in i:GetDescendants() do
		if isScript(d) then
			return true
		end
	end
	return false
end

local function findChild(parent, wanted)
	local taken = {}
	for _, child in parent:GetChildren() do
		if not hasScripts(child) then
			continue
		end
		local base = sanitize(child.Name)
		local name, n = base, 1
		while taken[name:lower()] do
			n += 1
			name = base .. " (" .. n .. ")"
		end
		taken[name:lower()] = true
		if name == wanted then
			return child
		end
	end
	return parent:FindFirstChild(wanted)
end

local function parseFile(file)
	local stem = file:match("^(.*)%.server%.lua$")
	if stem then
		return stem, "Script"
	end
	stem = file:match("^(.*)%.client%.lua$")
	if stem then
		return stem, "LocalScript"
	end
	return file:match("^(.*)%.lua$"), "ModuleScript"
end

local report = { "## Edited scripts", "" }
local changed = 0

for line in fs.readFile(manifestPath):gmatch("[^\r\n]+") do
	local parts = line:split("/")
	assert(#parts >= 2, "Script must sit inside a service folder: " .. line)
	local file = table.remove(parts)
	local stem, className = parseFile(file)
	local parent = game:GetService(table.remove(parts, 1))
	for _, segment in parts do
		local child = findChild(parent, segment)
		if not child then
			child = roblox.Instance.new("Folder")
			child.Name = segment
			child.Parent = parent
		end
		parent = child
	end
	local target
	if stem == "init" then
		target = parent
		assert(isScript(target), "No script to receive " .. line)
	else
		target = findChild(parent, stem)
		if target and target.ClassName == "Folder" then
			target = nil
		end
	end
	local source = fs.readFile(editedDir .. "/" .. line)
	local status
	if not target then
		target = roblox.Instance.new(className)
		target.Name = stem
		target.Source = source
		target.Parent = parent
		status = "created"
	else
		assert(isScript(target), "Not a script: " .. line)
		if target.Source ~= source then
			target.Source = source
			status = "updated"
		end
	end
	if status then
		changed += 1
		table.insert(report, "- " .. status .. " `" .. line .. "`")
	else
		table.insert(report, "- unchanged `" .. line .. "`")
	end
end

fs.writeFile(outputPath, roblox.serializePlace(game))
fs.writeFile(reportPath, table.concat(report, "\n") .. "\n")
fs.writeFile(reportPath .. ".result", "changed=" .. changed .. "\n")
