local folder = script.Parent:WaitForChild("TextureDataParts")

local chunks = {}
for i = 1, 4 do
	for _, entry in require(folder:WaitForChild("Part" .. i)) do
		local name = entry[1]
		if not chunks[name] then
			chunks[name] = {}
		end
		table.insert(chunks[name], entry[2])
	end
end

local data = {}
for name, list in chunks do
	data[name] = table.concat(list)
end

return data
