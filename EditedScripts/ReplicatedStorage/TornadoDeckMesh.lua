-- The cloud deck disc from weather/sky.ts, as an EditableMesh. UVs are polar: u = angle, v = ring.
local AssetService = game:GetService("AssetService")
local M = require(script.Parent:WaitForChild("TornadoMath"))

local D = {}
D.SPLIT = 28 -- rings inside this stay one live mesh (under 2048 studs across)

function D.point(i, j)
	local r = (i / M.RINGS) ^ 2.4 * M.REACH
	local a = j / M.AROUND * math.pi * 2
	return math.cos(a) * r, math.sin(a) * r
end

function D.position(i, j, s, time)
	local px, pz = D.point(i, j)
	local y = M.deckY(px, pz, (s.topR + s.flareR) * 2.1, s.height, time)
	return Vector3.new(px, y, -pz) * M.STUDS
end

-- cells: list of {i, j} quads. Returns the MeshPart, the mesh, vertex ids by grid key and the bbox centre.
function D.build(quads, s, link)
	local mesh = AssetService:CreateEditableMesh()
	local normal = mesh:AddNormal(Vector3.yAxis)
	local ids, uvs, positions = {}, {}, {}
	local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
	local function vertex(i, j)
		local key = i * 1000 + j
		if not ids[key] then
			local p = D.position(i, j, s, 0)
			ids[key] = mesh:AddVertex(p)
			uvs[key] = mesh:AddUV(Vector2.new(j / M.AROUND, i / M.RINGS))
			positions[key] = p
			lo, hi = lo:Min(p), hi:Max(p)
		end
		return key
	end
	local function triangle(a, b, c)
		local face = (positions[b] - positions[a]):Cross(positions[c] - positions[a])
		if face.Magnitude < 1e-4 then
			return
		end
		if face.Y > 0 then
			b, c = c, b
		end
		local id = mesh:AddTriangle(ids[a], ids[b], ids[c])
		mesh:SetFaceUVs(id, { uvs[a], uvs[b], uvs[c] })
		mesh:SetFaceNormals(id, { normal, normal, normal })
	end
	for _, quad in quads do
		local i, j = quad[1], quad[2]
		local a, b = vertex(i, j), vertex(i, j + 1)
		local c, d = vertex(i + 1, j), vertex(i + 1, j + 1)
		triangle(a, b, c)
		triangle(b, d, c)
	end
	local content = Content.fromObject(mesh)
	if not link then
		local result, baked = AssetService:CreateDataModelContentAsync(content)
		mesh:Destroy()
		assert(result == Enum.CreateContentResult.Success, `CreateDataModelContentAsync returned {result}`)
		content = baked
	end
	local part = AssetService:CreateMeshPartAsync(content, { CollisionFidelity = Enum.CollisionFidelity.Box })
	part.Name = "Deck"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = Color3.new(1, 1, 1)
	part.Transparency = 1 -- the client shows it once its texture exists
	return part, mesh, ids, (lo + hi) / 2
end

return D
