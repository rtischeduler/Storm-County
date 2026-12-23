local AssetService = game:GetService("AssetService")
local CollectionService = game:GetService("CollectionService")

local STUDS = 1 / 0.28
local BUILD_CROPS = true
local CROP_THIN = 1
local CROP_TILE = 96
local HALF = 330
local PI = math.pi

local function hash(x, y, seed)
	local s = math.sin(x * 127.1 + y * 311.7 + (seed or 0) * 74.7) * 43758.5453
	return s - math.floor(s)
end

local function pick(list, i)
	return list[math.abs(math.floor(i)) % #list + 1]
end

local FIELDS = {
	{ r = { -318, -318, -205, -70 }, crop = "corn" },
	{ r = { -108, -318, -14, -196 }, crop = "wheat" },
	{ r = { -108, -150, -14, -14 }, crop = "pasture" },
	{ r = { 14, -318, 318, -214 }, crop = "wheat" },
	{ r = { -318, 14, -232, 120 }, crop = "soy" },
	{ r = { -186, 14, -20, 78 }, crop = "wheat" },
	{ r = { -318, 226, -150, 318 }, crop = "corn" },
	{ r = { -140, 250, -24, 318 }, crop = "plowed" },
	{ r = { 24, 14, 170, 78 }, crop = "soy" },
	{ r = { 40, 276, 318, 318 }, crop = "plowed" },
	{ r = { -318, -62, -205, -14 }, crop = "plowed" },
	{ r = { 24, -84, 318, -14 }, crop = "pasture" },
}

local ROADS = {
	{ a = { -1400, 0 }, b = { 1400, 0 }, width = 10, kind = "highway" },
	{ a = { 0, -1400 }, b = { 0, 1400 }, width = 10, kind = "highway" },
	{ a = { -128, 112 }, b = { 128, 112 }, width = 7, kind = "street" },
	{ a = { -128, 196 }, b = { 312, 196 }, width = 7, kind = "street" },
	{ a = { -128, 112 }, b = { -128, 196 }, width = 7, kind = "street" },
	{ a = { 5, -110 }, b = { 262, -110 }, width = 6, kind = "street" },
	{ a = { 5, -190 }, b = { 262, -190 }, width = 6, kind = "street" },
	{ a = { 262, -113 }, b = { 262, -187 }, width = 6, kind = "street" },
	{ a = { 214, 5 }, b = { 214, 268 }, width = 8, kind = "street" },
	{ a = { -156, -5 }, b = { -156, -176 }, width = 4.5, kind = "dirt" },
	{ a = { -156, -160 }, b = { -118, -160 }, width = 4.5, kind = "dirt" },
	{ a = { -210, 5 }, b = { -210, 180 }, width = 4.5, kind = "dirt" },
}

local YARDS = {
	{ r = { -196, -186, -116, -104 }, tone = "lawn" },
	{ r = { -172, -172, -126, -124 }, tone = "dirt" },
	{ r = { -232, 128, -156, 206 }, tone = "lawn" },
	{ r = { -222, 140, -176, 186 }, tone = "dirt" },
	{ r = { 14, -206, 254, -94 }, tone = "lawn" },
	{ r = { 140, 92, 312, 270 }, tone = "gravel" },
	{ r = { -136, 84, 136, 240 }, tone = "lawn" },
	{ r = { 8, 8, 44, 40 }, tone = "gravel" },
}

local function sub(a, b)
	return { a[1] - b[1], a[2] - b[2], a[3] - b[3] }
end

local function cross(a, b)
	return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
end

local function dot(a, b)
	return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
end

local WHITE = { 1, 1, 1 }
local GLASS = { 0.018, 0.024, 0.028 }
local TYRE = { 0.012, 0.012, 0.012 }
local DARK = { 0.03, 0.03, 0.03 }

local function quad(s, a, b, c, d, color, inside)
	inside = inside or { 0, 0, 0 }
	local n1 = cross(sub(b, a), sub(d, a))
	local n2 = cross(sub(c, b), sub(d, b))
	local n = { n1[1] + n2[1], n1[2] + n2[2], n1[3] + n2[3] }
	local mid = {}
	for i = 1, 3 do
		mid[i] = (a[i] + b[i] + c[i] + d[i]) / 4 - inside[i]
	end
	if dot(n, mid) < 0 then
		n = { -n[1], -n[2], -n[3] }
	end
	local entry = { a, b, c, d, color = color, normal = n }
	table.insert(s, entry)
	return entry
end

local function box(s, c, size, color, tx, tz)
	tx = tx or 1
	tz = tz or 1
	local w, h, d = size[1] / 2, size[2] / 2, size[3] / 2
	local function p(sx, sy, sz)
		return { c[1] + sx * w * (sy > 0 and tx or 1), c[2] + sy * h, c[3] + sz * d * (sy > 0 and tz or 1) }
	end
	quad(s, p(-1, 1, -1), p(1, 1, -1), p(1, 1, 1), p(-1, 1, 1), color, c)
	quad(s, p(-1, -1, -1), p(1, -1, -1), p(1, -1, 1), p(-1, -1, 1), color, c)
	quad(s, p(-1, -1, -1), p(1, -1, -1), p(1, 1, -1), p(-1, 1, -1), color, c)
	quad(s, p(-1, -1, 1), p(1, -1, 1), p(1, 1, 1), p(-1, 1, 1), color, c)
	quad(s, p(-1, -1, -1), p(-1, -1, 1), p(-1, 1, 1), p(-1, 1, -1), color, c)
	quad(s, p(1, -1, -1), p(1, -1, 1), p(1, 1, 1), p(1, 1, -1), color, c)
end

local function drum(s, c, radius, width, color, cap, sides)
	cap = cap or color
	sides = sides or 12
	local function ring(i, x)
		local a = i / sides * PI * 2
		return { c[1] + x, c[2] + math.cos(a) * radius, c[3] + math.sin(a) * radius }
	end
	for i = 0, sides - 1 do
		quad(s, ring(i, -width / 2), ring(i + 1, -width / 2), ring(i + 1, width / 2), ring(i, width / 2), color, c)
		for _, side in { -1, 1 } do
			local x = side * width / 2
			local hub = { c[1] + x, c[2], c[3] }
			quad(s, hub, ring(i, x), ring(i + 1, x), hub, cap, c)
		end
	end
end

local function gableShape()
	local s = {}
	local function a(z)
		return { -0.5, -0.5, z }
	end
	local function b(z)
		return { 0.5, -0.5, z }
	end
	local function c(z)
		return { 0, 0.5, z }
	end
	local inside = { 0, -0.2, 0 }
	for _, z in { -0.5, 0.5 } do
		quad(s, a(z), b(z), c(z), c(z), WHITE, inside)
	end
	quad(s, a(-0.5), b(-0.5), b(0.5), a(0.5), WHITE, inside)
	quad(s, a(-0.5), c(-0.5), c(0.5), a(0.5), WHITE, inside)
	quad(s, b(-0.5), c(-0.5), c(0.5), b(0.5), WHITE, inside)
	return s
end

local function coneShape()
	local s = {}
	local function ring(i, r, y)
		local a = i / 20 * PI * 2
		return { math.cos(a) * r, y, math.sin(a) * r }
	end
	for i = 0, 19 do
		quad(s, ring(i, 0.5, -0.5), ring(i + 1, 0.5, -0.5), ring(i + 1, 0.02, 0.5), ring(i, 0.02, 0.5), WHITE)
		for _, cap in { { 0.5, -0.5 }, { 0.02, 0.5 } } do
			local hub = { 0, cap[2], 0 }
			quad(s, hub, ring(i, cap[1], cap[2]), ring(i + 1, cap[1], cap[2]), hub, WHITE)
		end
	end
	return s
end

local function carBody(s, stations)
	local function ring(k)
		return {
			{ -k.w * 0.9, k.low, k.z }, { -k.w, k.low + 0.22, k.z }, { -k.w * 0.97, k.belt, k.z }, { -k.roofW, k.roof, k.z },
			{ k.roofW, k.roof, k.z }, { k.w * 0.97, k.belt, k.z }, { k.w, k.low + 0.22, k.z }, { k.w * 0.9, k.low, k.z },
		}
	end
	for i = 1, #stations - 1 do
		local a, b = stations[i], stations[i + 1]
		local ra, rb = ring(a), ring(b)
		local inside = { 0, (a.low + a.belt) / 2, (a.z + b.z) / 2 }
		for j = 0, 7 do
			local k = (j + 1) % 8
			local side = j == 2 or j == 4
			local glass = (side and a.cabin and b.cabin) or (j == 3 and math.abs(b.roof - a.roof) > 0.25)
			quad(s, ra[j + 1], ra[k + 1], rb[k + 1], rb[j + 1], glass and GLASS or (j == 7 and DARK or WHITE), inside)
		end
	end
	for _, k in { stations[1], stations[#stations] } do
		local r = ring(k)
		local inside = { 0, (k.low + k.belt) / 2, 0 }
		quad(s, r[1], r[2], r[7], r[8], WHITE, inside)
		quad(s, r[2], r[3], r[6], r[7], WHITE, inside)
		quad(s, r[3], r[4], r[5], r[6], WHITE, inside)
	end
end

local function wheels(s, x, front, rear, r, y)
	for _, sx in { -1, 1 } do
		for _, z in { front, rear } do
			drum(s, { sx * x, y, z }, r, 0.24, TYRE, { 0.22, 0.22, 0.23 })
		end
	end
end

local function stationMaker(y)
	return function(z, w, low, belt, roof, roofW, cabin)
		return { z = z, w = w, low = low + y, belt = belt + y, roof = roof + y, roofW = roofW, cabin = cabin }
	end
end

local function sedanShape()
	local s = {}
	local y = -0.72
	local st = stationMaker(y)
	carBody(s, {
		st(-2.25, 0.78, 0.36, 0.86, 0.92, 0.66), st(-2.1, 0.86, 0.28, 0.92, 0.98, 0.72), st(-1.45, 0.9, 0.24, 0.94, 1.02, 0.74, true), st(-0.75, 0.9, 0.22, 0.93, 1.42, 0.6, true),
		st(0.05, 0.9, 0.22, 0.91, 1.44, 0.61, true), st(0.95, 0.9, 0.24, 0.9, 0.98, 0.74, true), st(1.9, 0.87, 0.26, 0.82, 0.86, 0.7), st(2.25, 0.74, 0.34, 0.66, 0.7, 0.6),
	})
	wheels(s, 0.82, 1.4, -1.4, 0.33, 0.33 + y)
	for _, x in { -0.58, 0.58 } do
		box(s, { x, 0.62 + y, 2.2 }, { 0.34, 0.14, 0.14 }, { 1.6, 1.55, 1.4 })
		box(s, { x, 0.78 + y, -2.2 }, { 0.36, 0.14, 0.1 }, { 0.5, 0.015, 0.012 })
	end
	return s
end

local function pickupShape()
	local s = {}
	local y = -0.92
	local st = stationMaker(y)
	carBody(s, {
		st(-0.85, 0.98, 0.44, 1.14, 1.2, 0.9, true), st(-0.6, 0.98, 0.42, 1.14, 1.82, 0.74, true), st(0.55, 0.98, 0.42, 1.12, 1.84, 0.74, true),
		st(1.15, 0.98, 0.44, 1.12, 1.2, 0.88, true), st(2.35, 0.95, 0.46, 1.06, 1.12, 0.84), st(2.6, 0.9, 0.5, 0.94, 0.98, 0.78),
	})
	box(s, { 0, 0.66 + y, -1.75 }, { 1.9, 0.5, 1.9 }, WHITE)
	for _, x in { -0.92, 0.92 } do
		box(s, { x, 1.02 + y, -1.75 }, { 0.1, 0.36, 1.9 }, WHITE)
	end
	box(s, { 0, 1.02 + y, -2.66 }, { 1.9, 0.36, 0.1 }, WHITE)
	box(s, { 0, 0.92 + y, -1.75 }, { 1.72, 0.03, 1.8 }, DARK)
	wheels(s, 0.9, 1.6, -1.75, 0.42, 0.42 + y)
	for _, x in { -0.66, 0.66 } do
		box(s, { x, 0.84 + y, 2.58 }, { 0.36, 0.2, 0.12 }, { 1.6, 1.55, 1.4 })
		box(s, { x * 1.3, 0.9 + y, -2.7 }, { 0.14, 0.3, 0.06 }, { 0.5, 0.015, 0.012 })
	end
	return s
end

local function tractorShape()
	local s = {}
	local y = -1.3
	box(s, { 0, 1.15 + y, 0.9 }, { 0.8, 0.7, 2 }, WHITE, 0.92, 1)
	box(s, { 0, 0.85 + y, -0.6 }, { 1, 0.8, 1.2 }, WHITE)
	box(s, { 0, 1.75 + y, -0.55 }, { 1.15, 1.0, 1.15 }, GLASS, 0.9, 0.9)
	box(s, { 0, 2.34 + y, -0.55 }, { 1.3, 0.14, 1.35 }, WHITE)
	box(s, { 0.28, 1.8 + y, 1.2 }, { 0.09, 0.7, 0.09 }, DARK)
	for _, x in { -0.86, 0.86 } do
		drum(s, { x, 0.85 + y, -0.75 }, 0.85, 0.42, TYRE, { 0.75, 0.55, 0.06 }, 14)
		drum(s, { x * 0.86, 0.5 + y, 1.45 }, 0.5, 0.28, TYRE, { 0.75, 0.55, 0.06 })
	end
	return s
end

local function baleShape()
	local s = {}
	for _, ring in { { 0.72, 1.16, { 1, 1, 1 } }, { 0.75, 0.3, { 0.85, 0.85, 0.85 } }, { 0.6, 1.2, { 0.8, 0.78, 0.74 } }, { 0.4, 1.23, { 0.66, 0.63, 0.58 } }, { 0.2, 1.25, { 0.9, 0.88, 0.82 } } } do
		drum(s, { 0, 0, 0 }, ring[1], ring[2], ring[3], ring[3], 16)
	end
	return s
end

local function treeShape(kind)
	local s = {}
	local trunkH = kind == "tree" and 0.42 or (kind == "pine" and 0.22 or 0.05)
	local bark = { 0.16, 0.12, 0.09 }
	local function ring(i, r, y)
		local a = i / 6 * PI * 2
		return { math.cos(a) * r, y, math.sin(a) * r }
	end
	if kind ~= "bush" then
		for i = 0, 5 do
			local trunk = quad(s, ring(i, 0.035, 0), ring(i + 1, 0.035, 0), ring(i + 1, 0.018, trunkH + 0.3), ring(i, 0.018, trunkH + 0.3), bark, { 0, 0.3, 0 })
			trunk.uv = { { 0.96, 0.5 }, { 0.99, 0.5 }, { 0.99, 0.55 }, { 0.96, 0.55 } }
		end
	end
	local cards = kind == "bush" and 12 or (kind == "pine" and 30 or 36)
	for i = 0, cards - 1 do
		local f = (i + 0.5) / cards
		local a = i * 2.399963
		local y, r, size
		if kind == "pine" then
			y = 0.14 + f * 0.8
			r = 0.21 * (1 - f) + 0.01
			size = 0.3 * (1 - f * 0.65)
		else
			local up = 1 - 2 * f
			local spread = math.sqrt(1 - up * up)
			local jitter = 0.75 + hash(i, 3) * 0.4
			y = (kind == "bush" and 0.28 or 0.66) + up * (kind == "bush" and 0.2 or 0.25) * jitter
			r = spread * (kind == "bush" and 0.42 or 0.3) * jitter
			size = kind == "bush" and 0.5 or 0.34
		end
		local c = { math.cos(a) * r, y, math.sin(a) * r }
		local tilt = hash(i, 7) * 6.28
		local right = { math.cos(a + tilt), hash(i, 5) - 0.5, math.sin(a + tilt) }
		local up = kind == "pine" and { math.cos(a) * 0.5, 0.75, math.sin(a) * 0.5 } or { -math.sin(tilt) * 0.6, 0.85, math.cos(tilt) * 0.6 }
		local function corner(x, v)
			local out = {}
			for k = 1, 3 do
				out[k] = c[k] + (right[k] * x + up[k] * v) * size * 0.55
			end
			return out
		end
		local tone = 0.62 + 0.38 * math.min(1, math.max(0, (c[2] - 0.2) / 0.7)) * (0.8 + hash(i, 11) * 0.3)
		local mid = { 0, kind == "pine" and y - 0.15 or (kind == "bush" and 0.1 or 0.58), 0 }
		local n = { c[1] - mid[1], c[2] - mid[2] + 0.1, c[3] - mid[3] }
		local length = math.sqrt(dot(n, n))
		local card = quad(s, corner(-1, -1), corner(1, -1), corner(1, 1), corner(-1, 1), { tone, tone, tone }, { 0, 0.5, 0 })
		card.soft = { n[1] / length, n[2] / length, n[3] / length }
		if kind == "pine" then
			card.uv = { { 0.5, 0 }, { 0.94, 0 }, { 0.94, 1 }, { 0.5, 1 } }
		else
			card.uv = { { 0, 0 }, { 0.48, 0 }, { 0.48, 1 }, { 0, 1 } }
		end
	end
	return s
end

local shapeData = {
	gable = gableShape(),
	cone = coneShape(),
	sedan = sedanShape(),
	pickup = pickupShape(),
	tractor = tractorShape(),
	bale = baleShape(),
	tree = treeShape("tree"),
	pine = treeShape("pine"),
	bush = treeShape("bush"),
}

local bounds = {}
for name, quads in shapeData do
	local lo, hi = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
	for _, q in quads do
		for i = 1, 4 do
			for k = 1, 3 do
				lo[k] = math.min(lo[k], q[i][k])
				hi[k] = math.max(hi[k], q[i][k])
			end
		end
	end
	bounds[name] = {
		size = { hi[1] - lo[1], hi[2] - lo[2], hi[3] - lo[3] },
		center = { (hi[1] + lo[1]) / 2, (hi[2] + lo[2]) / 2, (hi[3] + lo[3]) / 2 },
	}
end

local function halfOf(shape)
	local mesh = shape
	if shape == "gableWood" or shape == "gableMetal" then
		mesh = "gable"
	end
	local b = bounds[mesh]
	if b then
		return b.size[1] / 2, b.size[2] / 2, b.size[3] / 2
	end
	return 0.5, 0.5, 0.5
end

local DENSITY = { concrete = 1.6, brick = 1.4, metal = 0.5, cyl = 0.7, shingle = 0.8, wood = 0.8, siding = 0.8, window = 0.8, windowLit = 0.8, paint = 0.8, dome = 0.5 }

local function yawPitchRoll(yaw, pitch, roll)
	local sy, cy = math.sin(yaw / 2), math.cos(yaw / 2)
	local sp, cp = math.sin(pitch / 2), math.cos(pitch / 2)
	local sr, cr = math.sin(roll / 2), math.cos(roll / 2)
	return cy * sp * cr + sy * cp * sr, sy * cp * cr - cy * sp * sr, cy * cp * sr - sy * sp * cr, cy * cp * cr + sy * sp * sr
end

local structures = {}
local current, currentYaw, currentHold

local function begin(name, kind, x, z, yaw, hold, value, heft)
	current = { name = name, kind = kind, x = x, z = z, radius = 0, pieces = {}, value = value, heft = heft }
	currentYaw = yaw
	currentHold = hold
	table.insert(structures, current)
end

local function part(shape, x, y, z, w, h, d, o)
	o = o or {}
	local s = current
	local cos, sin = math.cos(currentYaw), math.sin(currentYaw)
	local wx = s.x + x * cos + z * sin
	local wz = s.z - x * sin + z * cos
	local qx, qy, qz, qw = yawPitchRoll(o.ry or 0, o.rx or 0, o.rz or 0)
	local ay, aw = math.sin(currentYaw / 2), math.cos(currentYaw / 2)
	qx, qy, qz, qw = aw * qx + ay * qz, aw * qy + ay * qw, aw * qz - ay * qx, aw * qw - ay * qy
	local halfX, halfY, halfZ = halfOf(shape)
	local hold = (o.hold or 0) >= 90 and 99 or currentHold + (o.hold or 0)
	local volume = w * h * d * halfX * halfY * halfZ * 8
	local weight = o.weight or math.min(9, math.max(0.15, volume ^ (1 / 3) * (DENSITY[shape] or 0.8)))
	table.insert(s.pieces, {
		shape = shape, color = o.c, x = wx, y = y, z = wz, qx = qx, qy = qy, qz = qz, qw = qw,
		sx = w, sy = h, sz = d, hold = hold, tier = o.tier or 0, weight = weight, value = 0,
	})
	s.radius = math.max(s.radius, math.sqrt((wx - s.x) ^ 2 + (wz - s.z) ^ 2) + math.max(halfX * w, halfZ * d))
end

local function finish()
	local sum = 0
	for _, p in current.pieces do
		if p.hold < 90 then
			sum += p.weight
		end
	end
	if sum == 0 then
		sum = 1
	end
	for _, p in current.pieces do
		if p.hold < 90 then
			p.value = current.value * p.weight / sum
		end
	end
end

local WALLS = { "#e9e6dc", "#c9d3cf", "#d9c9a3", "#9fb0b5", "#e3d7c3", "#b7a98f", "#8fa08e", "#c7b3a0" }
local ROOFS = { "#4c4a4a", "#5a4438", "#3b4248", "#6a4b40", "#54524c" }

local function wall(shape, x, z, len, h, along, o)
	local n = math.max(1, math.floor(len / (o.step or 2.7) + 0.5))
	local w = len / n
	local thick = o.thick or 0.22
	local y0 = o.y or 0.2
	local hold = o.hold or 0
	local tier = o.tier or 0
	for i = 0, n - 1 do
		local at = -len / 2 + w * (i + 0.5)
		local px = along == "x" and x + at or x
		local pz = along == "x" and z or z + at
		local sx, sz = w, thick
		if along ~= "x" then
			sx, sz = thick, w
		end
		part(shape, px, y0 + h / 2, pz, sx, h, sz, { c = o.c, hold = hold, tier = tier })
		local mark = o.openings and string.sub(o.openings, i + 1, i + 1) or ""
		local function face(shapeName, fy, ww, hh, dd, opts)
			if along == "x" then
				part(shapeName, px, fy, pz, ww, hh, dd, opts)
			else
				part(shapeName, px, fy, pz, dd, hh, ww, opts)
			end
		end
		if mark == "w" then
			local lit = math.fmod(i + math.floor(x * 3 + z + 0.5), 3) == (o.lit or 0)
			face(lit and "windowLit" or "window", y0 + h * 0.56, math.min(1.25, w * 0.55), 1.25, thick + 0.12, { hold = hold - 0.25, tier = tier })
		end
		if mark == "d" then
			face("paint", y0 + 1.05, 1, 2.1, thick + 0.1, { c = "#6d2f26", hold = hold - 0.2, tier = tier })
		end
		if mark == "g" then
			face("paint", y0 + 1.2, w * 0.86, 2.3, thick + 0.1, { c = "#d5d3cb", hold = hold - 0.2, tier = tier })
		end
	end
end

local function with(base, extra)
	local out = table.clone(base)
	for k, v in extra do
		out[k] = v
	end
	return out
end

local function gableRoof(shape, len, depth, y, rise, strips, c, tier, hold, over)
	over = over or 0.45
	local slope = math.atan2(rise, depth / 2)
	local width = math.sqrt(rise ^ 2 + (depth / 2) ^ 2) + over
	local step = (len + over * 2) / strips
	for _, side in { -1, 1 } do
		for i = 0, strips - 1 do
			local x = -len / 2 - over + step * (i + 0.5)
			local out = width / 2 * math.cos(slope)
			part(shape, x, y + rise - width / 2 * math.sin(slope) + 0.08, side * out, step, 0.16, width, { c = c, rx = side * slope, tier = tier, hold = hold + (i % 2) * 0.08 })
		end
	end
end

local function house(x, z, yaw, seed)
	local two = seed % 3 == 1
	local w = 10 + seed % 3
	local d = 7.5 + seed % 2
	local h = two and 5.4 or 3
	local c = pick(WALLS, seed * 3 + 1)
	local roof = pick(ROOFS, seed * 7 + 2)
	local rise = 2 + (seed % 2) * 0.5
	begin(two and "Two-storey house" or "House", "building", x, z, yaw, 2.1, two and 310000 or 210000, two and 60 or 50)
	part("concrete", 0, 0.1, 0, w + 0.5, 0.24, d + 0.5, { c = "#8d8b85", hold = 99 })
	part("wood", 0, 0.24, 0, w - 0.3, 0.05, d - 0.3, { c = "#9a7a55", hold = 99 })
	for s = 0, (two and 1 or 0) do
		local o = { c = c, y = 0.2 + s * 2.7, hold = 0.45 - s * 0.35, tier = s, lit = seed % 3 }
		local wh = two and 2.7 or 3
		wall("siding", 0, -d / 2, w, wh, "x", with(o, { openings = s > 0 and "wwww" or "wdww" }))
		wall("siding", 0, d / 2, w, wh, "x", with(o, { openings = "wwww" }))
		wall("siding", -w / 2, 0, d, wh, "z", with(o, { openings = "w w" }))
		wall("siding", w / 2, 0, d, wh, "z", with(o, { openings = " w " }))
	end
	if two then
		part("wood", 0, 2.9, 0, w - 0.4, 0.16, d - 0.4, { c = "#8d7654", hold = 0.3, tier = 1 })
	end
	local top = 0.2 + h
	for _, s in { -1, 1 } do
		part("gable", s * (w / 2 - 0.1), top + rise / 2, 0, d, rise, 0.2, { c = c, ry = PI / 2, tier = 2, hold = -0.1 })
	end
	gableRoof("shingle", w, d, top, rise, 4, roof, 3, -0.4)
	part("brick", w * 0.28, top + rise * 0.85, d * 0.2, 0.8, rise + 1, 0.8, { c = "#b9b0a8", tier = 3, hold = -0.2 })
	part("wood", 0, 0.35, -d / 2 - 1, w * 0.6, 0.3, 2, { c = "#a39684", hold = 0.2 })
	for _, s in { -1, 0, 1 } do
		part("pipe", s * w * 0.27, 1.5, -d / 2 - 1.8, 0.16, 2.3, 0.16, { c = "#e8e6de", hold = -0.4 })
	end
	part("shingle", 0, 2.75, -d / 2 - 1, w * 0.62, 0.12, 2.3, { c = roof, rx = -0.16, tier = 1, hold = -0.7 })
	part("paint", -w * 0.28, 0.6, d * 0.15, 2, 0.7, 0.9, { c = "#7a4a3a", hold = -0.9 })
	part("paint", w * 0.25, 0.55, -d * 0.18, 1.5, 0.5, 2, { c = "#c8cbd0", hold = -0.9 })
	part("paint", w * 0.36, 1.1, d * 0.3, 0.8, 1.7, 0.7, { c = "#dfe1e2", hold = -0.8 })
	finish()
end

local function barn(x, z, yaw, red)
	local w, d, h = 16, 11, 4.6
	local c = red and "#b8402c" or "#c9c4b6"
	begin("Barn", "building", x, z, yaw, 1.55, 160000, 70)
	part("concrete", 0, 0.08, 0, w + 0.4, 0.2, d + 0.4, { c = "#7c766b", hold = 99 })
	local o = { c = c, hold = 0.45, step = 2.0 }
	wall("wood", 0, -d / 2, w, h, "x", with(o, { openings = "  w  w " }))
	wall("wood", 0, d / 2, w, h, "x", with(o, { openings = "  w  w " }))
	wall("wood", -w / 2, 0, d, h, "z", o)
	wall("wood", w / 2, 0, d, h, "z", o)
	for _, s in { -1, 1 } do
		for _, k in { -1, 1 } do
			part("wood", s * (w / 2 + 0.16), 1.95, k * 1.5, 0.12, 3.5, 2.8, { c = red and "#a23522" or "#a9a394", hold = 0.1 })
			part("paint", s * (w / 2 + 0.25), 1.95, k * 1.5, 0.08, 0.2, 4.3, { c = "#ece9df", rx = 0.88 * k, hold = 0 })
			part("paint", s * (w / 2 + 0.25), 1.95, k * 1.5, 0.08, 0.2, 4.3, { c = "#ece9df", rx = -0.88 * k, hold = 0 })
			part("paint", s * (w / 2 + 0.25), 3.7, k * 1.5, 0.08, 0.22, 2.9, { c = "#ece9df", hold = 0 })
		end
	end
	for _, s in { -1, 1 } do
		part("gableWood", s * (w / 2 - 0.1), h + 0.2 + 1.9, 0, d, 3.8, 0.2, { c = c, ry = PI / 2, tier = 1, hold = 0 })
		part("window", s * (w / 2 + 0.06), h + 1.6, 0, 0.2, 1.3, 1.3, { tier = 1, hold = -0.2 })
	end
	for i = 0, 3 do
		part("wood", -w / 2 + 2.6 + i * 3.6, h, 0, 0.26, 0.26, d, { c = "#6b5138", tier = 1, hold = 0.1 })
	end
	gableRoof("metal", w, d, h + 0.2, 3.8, 6, red and "#8f9698" or "#6f4034", 2, -0.35, 0.6)
	for i = 0, 6 do
		part("bale", -5 + (i % 4) * 3, 0.9 + (i // 4) * 1.3, -2.6, 1.1, 1.1, 1.1, { c = "#c9a253", hold = -1.2 })
	end
	finish()
end

local function shed(x, z, yaw, c)
	begin("Shed", "building", x, z, yaw, 0.75, 14000, 18)
	local o = { c = c or "#8a7f6d", hold = 0.2, step = 1.6, y = 0.1 }
	wall("wood", 0, -1.7, 4.4, 2.3, "x", with(o, { openings = " d " }))
	wall("wood", 0, 1.7, 4.4, 2.3, "x", o)
	wall("wood", -2.2, 0, 3.4, 2.3, "z", o)
	wall("wood", 2.2, 0, 3.4, 2.3, "z", o)
	for i = 0, 2 do
		part("metal", -1.7 + i * 1.7, 2.58, 0, 1.75, 0.08, 4.4, { c = "#a3a7a6", rx = 0.12, tier = 1, hold = -0.2 })
	end
	finish()
end

local function trailer(x, z, yaw, seed)
	local w, d, h = 14, 4.2, 2.6
	local c = pick({ "#dcd8cb", "#b9c5c4", "#cfc3a5", "#a9b6a2", "#d3b9a5" }, seed)
	local trim = pick({ "#5d7a86", "#8a4a3a", "#6a7a4a", "#7d6a52" }, seed * 3)
	begin("Mobile home", "building", x, z, yaw, 1.15, 72000, 42)
	for _, s in { -1, 0, 1 } do
		part("concrete", s * 5, 0.25, 0, 0.8, 0.5, d - 0.6, { c = "#8b877e", hold = 99 })
	end
	part("metal", 0, 0.65, 0, w, 0.3, d, { c = "#5b5d5c", hold = 0.75 })
	local o = { c = c, hold = 0.3, step = 2.4, y = 0.8, lit = seed % 3 }
	wall("siding", 0, -d / 2, w, h, "x", with(o, { openings = "w wdww" }))
	wall("siding", 0, d / 2, w, h, "x", with(o, { openings = "ww w w" }))
	wall("siding", -w / 2, 0, d, h, "z", with(o, { openings = "w" }))
	wall("siding", w / 2, 0, d, h, "z", with(o, { openings = " w" }))
	for _, s in { -1, 1 } do
		part("paint", 0, 0.45, s * (d / 2 - 0.02), w, 0.7, 0.08, { c = trim, hold = -0.2 })
	end
	for i = 0, 5 do
		part("metal", -w / 2 + (i + 0.5) * (w / 6), 3.5, 0, w / 6, 0.14, d + 0.4, { c = "#c4c8c6", tier = 1, hold = -0.15 })
	end
	part("wood", 0.8, 0.5, -d / 2 - 1.1, 2.6, 0.2, 2, { c = "#8e7c63", hold = -0.1 })
	part("metal", 0.8, 2.9, -d / 2 - 1.1, 3, 0.07, 2.2, { c = trim, hold = -0.35 })
	for _, s in { -1, 1 } do
		part("pipe", 0.8 + s * 1.3, 1.7, -d / 2 - 2, 0.08, 2.4, 0.08, { c = "#dddddd", hold = -0.4 })
	end
	part("paint", w / 2 + 0.9, 0.75, 0, 1.3, 1, 0.8, { c = "#e0dfd9", hold = -0.5 })
	finish()
end

local function church(x, z, yaw)
	local w, d, h = 18, 10, 5.2
	local c = "#eceae2"
	begin("Church", "building", x, z, yaw, 2.5, 780000, 95)
	part("concrete", 0, 0.1, 0, w + 0.6, 0.3, d + 0.6, { c = "#8d8b85", hold = 99 })
	local o = { c = c, hold = 0.5, step = 2.6, lit = 1 }
	wall("siding", 0, -d / 2, w, h, "x", with(o, { openings = " w w w " }))
	wall("siding", 0, d / 2, w, h, "x", with(o, { openings = " w w w " }))
	wall("siding", -w / 2, 0, d, h, "z", o)
	wall("siding", w / 2, 0, d, h, "z", with(o, { openings = " d " }))
	for _, s in { -1, 1 } do
		part("gable", s * (w / 2 - 0.1), h + 0.2 + 2, 0, d, 4, 0.2, { c = c, ry = PI / 2, tier = 1, hold = 0 })
	end
	gableRoof("shingle", w, d, h + 0.2, 4, 6, "#494b4e", 2, -0.4)
	local tx = w / 2 + 1.2
	for _, s in { -1, 1 } do
		part("siding", tx, 4.6, s * 1.5, 3.2, 9, 0.22, { c = c, hold = 0.4 })
		part("siding", tx + s * 1.5, 4.6, 0, 0.22, 9, 3, { c = c, hold = 0.4 })
		part("windowLit", tx, 7.4, s * 1.5, 1, 1.4, 0.36, { hold = 0 })
	end
	part("paint", tx, 9.3, 0, 3.7, 0.4, 3.7, { c = "#d5d3ca", tier = 1, hold = 0.1 })
	part("cone", tx, 12, 0, 3.4, 5, 3.4, { c = "#4a4d50", tier = 2, hold = -0.2 })
	part("paint", tx, 15.2, 0, 0.16, 1.6, 0.16, { c = "#f4efe0", tier = 3, hold = -0.6 })
	part("paint", tx, 15.4, 0, 0.16, 0.16, 0.9, { c = "#f4efe0", tier = 3, hold = -0.6 })
	finish()
end

local SIGNS = { "#2f5d73", "#8c2f2a", "#3f6145", "#b07a2a", "#4b4264", "#7b5233" }
local BRICKS = { "#b98270", "#a6938a", "#c2a58c", "#8f7468", "#ad9d90" }

local function shop(x, z, yaw, seed)
	local w, d, two = 10 + (seed % 3) * 1.5, 12, seed % 2 == 0
	local h = two and 6.6 or 4.2
	local c = pick(BRICKS, seed * 2 + 1)
	local sign = pick(SIGNS, seed)
	begin(pick({ "Diner", "Hardware store", "Pharmacy", "Grocery", "Bank", "Cinema", "Laundromat" }, seed), "building", x, z, yaw, 2.75, two and 460000 or 320000, two and 85 or 75)
	part("concrete", 0, 0.1, 0, w + 0.2, 0.24, d + 0.2, { c = "#8d8b85", hold = 99 })
	local o = { c = c, hold = 0.55, step = 2.6 }
	wall("brick", 0, d / 2, w, h, "x", with(o, { openings = " w  w " }))
	wall("brick", -w / 2, 0, d, h, "z", o)
	wall("brick", w / 2, 0, d, h, "z", o)
	if two then
		wall("brick", 0, -d / 2, w, 3, "x", with(o, { y = 3.8, openings = "wwwww", tier = 1, hold = 0.1, lit = seed % 3 }))
	else
		wall("brick", 0, -d / 2, w, 0.9, "x", with(o, { y = 3.5, tier = 1, hold = 0.1 }))
	end
	for _, s in { -1, 1 } do
		part("brick", s * (w / 2 - 0.4), 1.9, -d / 2, 0.8, 3.4, 0.5, { c = c, hold = 0.5 })
	end
	for _, s in { -1, 1 } do
		part("windowLit", s * w * 0.27, 1.9, -d / 2, w * 0.36, 2.6, 0.16, { hold = -0.8 })
	end
	part("paint", 0, 1.4, -d / 2, 1.3, 2.5, 0.14, { c = sign, hold = -0.4 })
	part("paint", 0, 3.4, -d / 2 - 0.3, w * 0.92, 0.75, 0.24, { c = sign, hold = -0.9, tier = 1 })
	for i = 0, 2 do
		part("paint", -w * 0.3 + i * w * 0.3, 2.95, -d / 2 - 1, w * 0.3, 0.07, 1.8, { c = i % 2 == 1 and "#e6e1d3" or sign, rx = -0.28, hold = -1.3 })
	end
	for i = 0, 3 do
		part("concrete", -w / 2 + (i + 0.5) * (w / 4), h + 0.15, 0, w / 4, 0.2, d, { c = "#6f706d", tier = 2, hold = -0.35 })
	end
	for _, s in { -1, 1 } do
		part("brick", 0, h + 0.6, s * d / 2, w, 0.8, 0.3, { c = c, tier = 3, hold = -0.2 })
	end
	part("metal", w * 0.2, h + 0.85, 2, 2, 1.2, 1.6, { c = "#b7bbbb", tier = 3, hold = -0.5 })
	finish()
end

local function gasStation(x, z, yaw)
	begin("Gas station", "building", x, z, yaw, 2.2, 560000, 78)
	part("concrete", 0, 0.05, 0, 30, 0.1, 22, { c = "#7a7b79", hold = 99 })
	local o = { c = "#d9dad4", hold = 0.4, step = 2.5 }
	wall("concrete", 0, 9, 12, 3.6, "x", o)
	wall("concrete", -6, 6, 6, 3.6, "z", o)
	wall("concrete", 6, 6, 6, 3.6, "z", o)
	for _, s in { -1, 0, 1 } do
		part("windowLit", s * 3.6, 1.9, 3, 3.2, 3, 0.16, { hold = -0.6 })
	end
	for i = 0, 3 do
		part("concrete", -4.5 + i * 3, 3.9, 6, 3, 0.3, 6.8, { c = "#a8392f", tier = 1, hold = -0.3 })
	end
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			part("pipe", sx * 5, 2.5, -4 + sz * 2.2, 0.36, 5, 0.36, { c = "#e6e6e2", hold = 0.3 })
		end
	end
	for i = 0, 3 do
		part("paint", -5.4 + i * 3.6, 5.3, -4, 3.6, 0.5, 8, { c = "#f0efea", tier = 1, hold = -0.45 })
		part("paint", -5.4 + i * 3.6, 5.3, -8.04, 3.6, 0.5, 0.1, { c = "#b03a2e", tier = 1, hold = -0.6 })
	end
	for _, s in { -1, 1 } do
		for _, k in { -1, 1 } do
			part("paint", s * 3.2, 0.95, -4 + k * 1.8, 0.7, 1.7, 0.5, { c = "#b03a2e", hold = -0.5 })
		end
	end
	part("pipe", 12, 4, -9, 0.4, 8, 0.4, { c = "#8c8f90", hold = 0.2 })
	part("paint", 12, 8.6, -9, 3.6, 2.2, 0.5, { c = "#b03a2e", hold = -0.5, tier = 1 })
	part("windowLit", 12, 8.6, -9, 2.6, 1.2, 0.56, { hold = -0.6, tier = 1 })
	finish()
end

local function warehouse(x, z, yaw, seed)
	local w, d, h = 34, 20, 7.5
	local c = pick({ "#8fa0a4", "#a99f88", "#7d8f86", "#9c8f8a" }, seed)
	begin("Warehouse", "building", x, z, yaw, 2.95, 980000, 120)
	part("concrete", 0, 0.08, 0, w + 1, 0.2, d + 1, { c = "#868681", hold = 99 })
	local o = { c = c, hold = 0.5, step = 3.6 }
	wall("metal", 0, -d / 2, w, h, "x", with(o, { openings = "  g  g  " }))
	wall("metal", 0, d / 2, w, h, "x", o)
	wall("metal", -w / 2, 0, d, h, "z", with(o, { openings = " g  g" }))
	wall("metal", w / 2, 0, d, h, "z", o)
	for _, s in { -1, 1 } do
		part("gableMetal", s * (w / 2 - 0.1), h + 0.2 + 1.2, 0, d, 2.4, 0.2, { c = c, ry = PI / 2, tier = 1, hold = 0 })
	end
	for i = 0, 5 do
		part("paint", -w / 2 + 3 + i * 5.6, h, 0, 0.35, 0.5, d, { c = "#7b4a3c", tier = 1, hold = 0.35 })
	end
	gableRoof("metal", w, d, h + 0.2, 2.4, 8, pick({ "#9aa0a0", "#74808a", "#8a857a" }, seed), 2, -0.4, 0.5)
	for i = 0, 7 do
		part("wood", -12 + (i % 4) * 7, 0.9 + (i // 4) * 1.5, 4, 1.6, 1.4, 1.6, { c = "#b08d5c", hold = -2 })
	end
	finish()
end

local function silo(x, z, size)
	size = size or 1
	local r, rings = 4.2 * size, math.floor(5 * size + 0.5)
	begin("Grain silo", "building", x, z, 0, 3.35, 240000 * size, 105 * size)
	part("concrete", 0, 0.2, 0, r * 2.2, 0.5, r * 2.2, { c = "#8a8780", hold = 99 })
	for i = 0, rings - 1 do
		part("cyl", 0, 0.4 + 2.4 * (i + 0.5), 0, r * 2, 2.4, r * 2, { c = "#c3c8c8", hold = 0.5 - i * 0.09, tier = i, weight = 4 })
	end
	part("cone", 0, 0.4 + rings * 2.4 + 1.2, 0, r * 2.15, 2.4, r * 2.15, { c = "#b4babb", hold = -0.25, tier = rings, weight = 2.4 })
	part("pipe", 0, 0.4 + rings * 2.4 + 2.7, 0, 0.9, 0.8, 0.9, { c = "#8d9394", hold = -0.4, tier = rings + 1 })
	for i = 0, 2 do
		part("pipe", r + 0.35, 2 + i * 3.2, 0, 0.2, 3.2, 0.2, { c = "#7d8283", hold = -0.6 })
	end
	finish()
end

local function farmBin(x, z)
	begin("Grain bin", "building", x, z, 0, 1.7, 46000, 46)
	for i = 0, 2 do
		part("cyl", 0, 1 + i * 1.9, 0, 5, 1.9, 5, { c = "#c9cecd", hold = 0.3 - i * 0.12, tier = i, weight = 2.6 })
	end
	part("cone", 0, 6.7, 0, 5.3, 1.7, 5.3, { c = "#b7bdbd", hold = -0.2, tier = 3, weight = 1.6 })
	finish()
end

local function tank(x, z, r, h, c)
	begin("Storage tank", "building", x, z, 0, 3.7, 420000, 115)
	local n = math.max(2, math.floor(h / 3 + 0.5))
	for i = 0, n - 1 do
		part("cyl", 0, h / n * (i + 0.5), 0, r * 2, h / n, r * 2, { c = c or "#d8d8d2", hold = 0.3 - i * 0.1, tier = i, weight = 5 })
	end
	part("cone", 0, h + 0.6, 0, r * 2.02, 1.2, r * 2.02, { c = "#c4c4be", hold = -0.2, tier = n, weight = 3 })
	finish()
end

local function waterTower(x, z)
	begin("Water tower", "building", x, z, 0.4, 4.15, 1600000, 200)
	for i = 0, 5 do
		local a = i / 6 * PI * 2
		part("concrete", math.cos(a) * 5.2, 0.3, math.sin(a) * 5.2, 1.6, 0.6, 1.6, { c = "#8a8780", hold = 99 })
		for k = 0, 1 do
			part("pipe", math.cos(a) * (5 - k * 0.7), 6 + k * 11, math.sin(a) * (5 - k * 0.7), 0.6, 11.2, 0.6, { c = "#dfe3e2", hold = 0.35 - k * 0.2, tier = k, rx = math.sin(a) * 0.06, rz = -math.cos(a) * 0.06 })
		end
	end
	part("pipe", 0, 11.5, 0, 1.6, 23, 1.6, { c = "#d3d8d7", hold = 0.3, weight = 4 })
	for i = 0, 5 do
		local a = (i + 0.5) / 6 * PI * 2
		part("pipe", math.cos(a) * 4.1, 11.5, math.sin(a) * 4.1, 0.18, 5, 0.18, { c = "#dfe3e2", ry = -a, rx = PI / 2, hold = 0.1, tier = 1 })
	end
	part("cyl", 0, 23.2, 0, 13, 0.5, 13, { c = "#c9cfcf", hold = 0.1, tier = 2, weight = 4 })
	part("dome", 0, 25.6, 0, 12, 8, 12, { c = "#dfe5e4", hold = 0, tier = 3, weight = 8 })
	part("cyl", 0, 27.4, 0, 12, 3.6, 12, { c = "#e4e9e8", hold = -0.05, tier = 3, weight = 8 })
	part("cone", 0, 30.9, 0, 12.4, 3.4, 12.4, { c = "#58717a", hold = -0.3, tier = 4, weight = 4 })
	finish()
end

local function container(x, z, yaw, seed, y)
	y = y or 0
	begin("Shipping container", "vehicle", x, z, yaw, 2.55 - y * 0.1, 22000, 58)
	part("metal", 0, y + 1.35, 0, 12, 2.6, 2.5, { c = pick({ "#9c4a35", "#3f6079", "#6d7a4e", "#b58a3c", "#7c7f80" }, seed), weight = 3.4 })
	finish()
end

local function substation(x, z)
	begin("Substation", "building", x, z, 0, 2.3, 900000, 88)
	part("concrete", 0, 0.06, 0, 22, 0.14, 16, { c = "#82817b", hold = 99 })
	for _, sx in { -1, 0, 1 } do
		for _, sz in { -1, 1 } do
			part("metal", sx * 6.5, 1.5, sz * 3.6, 2.6, 2.6, 2, { c = "#7f8a80", hold = 0.2, weight = 2.4 })
			for _, k in { -1, 0, 1 } do
				part("pipe", sx * 6.5 + k * 0.7, 3.5, sz * 3.6, 0.22, 1.4, 0.22, { c = "#5c3b2c", hold = -0.4, tier = 1 })
			end
		end
	end
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			part("pipe", sx * 9.5, 4, sz * 6, 0.3, 8, 0.3, { c = "#9aa0a0", hold = 0.1 })
		end
		part("metal", sx * 9.5, 8, 0, 0.5, 0.5, 13, { c = "#9aa0a0", hold = -0.1, tier = 1 })
	end
	finish()
end

local CARS = { "#8f2b24", "#d8d9d6", "#2d4a63", "#3a3d40", "#9aa1a4", "#5f6f4b", "#b7923f", "#16191c", "#e7e4da" }

local function tree(x, z, size, kind)
	kind = kind or "tree"
	local r = hash(x, z, 3)
	local c = kind == "pine" and pick({ "#3d5a3c", "#34513a", "#476143" }, r * 9) or pick({ "#566f3c", "#637a42", "#4d693c", "#76804a", "#5d7548" }, r * 11)
	local bush = kind == "bush"
	begin(bush and "Bush" or (size > 9 and "Big tree" or "Tree"), "tree", x, z, r * 6.28, bush and 0.35 or 0.75 + size * 0.07, bush and 200 or 900 + size * 120, bush and 4 or 12 + size * 1.6)
	local w = kind == "pine" and size * 0.85 or size * (0.9 + r * 0.2)
	part(kind, 0, 0, 0, w, size, w, { c = c, weight = bush and 0.5 or 0.9 + size * 0.09 })
	finish()
end

local function car(x, z, yaw, seed, kind)
	kind = kind or (seed % 3 == 0 and "pickup" or "sedan")
	local sedan = kind == "sedan"
	begin(sedan and "Car" or "Pickup truck", "vehicle", x, z, yaw, sedan and 1.3 or 1.5, sedan and 24000 or 36000, sedan and 32 or 35)
	part(kind, 0, sedan and 0.72 or 0.92, 0, 1, 1, 1, { c = pick(CARS, seed * 5 + 3), weight = sedan and 1.5 or 1.8 })
	finish()
end

local function tractor(x, z, yaw)
	begin("Tractor", "vehicle", x, z, yaw, 1.75, 90000, 40)
	part("tractor", 0, 1.3, 0, 1.1, 1.1, 1.1, { c = "#2f6b34", weight = 2.1 })
	finish()
end

local function truck(x, z, yaw, seed)
	begin("Semi truck", "vehicle", x, z, yaw, 2.25, 140000, 64)
	local cab = { "#8f2b24", "#2d4a63", "#3f6145" }
	part("metal", 0, 2.3, -2.4, 2.5, 2.8, 11, { c = pick({ "#e6e6e2", "#b8bcbd", "#6f8794" }, seed), weight = 3, hold = 0 })
	part("paint", 0, 0.75, -2.4, 1.2, 0.5, 11, { c = "#2c2e30", hold = 0.2 })
	part("paint", 0, 1.9, 5.2, 2.4, 2.7, 2.3, { c = pick(cab, seed), weight = 2.2, hold = 0.1 })
	part("window", 0, 2.5, 6.36, 2.1, 1, 0.12, { hold = -0.2 })
	part("paint", 0, 1.1, 6.9, 2.2, 1.2, 1.4, { c = pick(cab, seed), weight = 1.6, hold = 0.1 })
	for _, s in { -1, 1 } do
		for _, z2 in { -7, -5.8, 3.4, 6.6 } do
			part("pipe", s * 1.1, 0.5, z2, 1, 0.35, 1, { c = "#141414", rz = PI / 2, hold = 0.2 })
		end
	end
	finish()
end

local function bale(x, z)
	begin("Hay bale", "loose", x, z, hash(x, z) * 6.28, 0.2, 90, 6)
	part("bale", 0, 0.78, 0, 1.05, 1.05, 1.05, { c = "#cda652", weight = 0.5 })
	finish()
end

local function mailbox(x, z, yaw)
	begin("Mailbox", "loose", x, z, yaw, 0.3, 120, 3)
	part("wood", 0, 0.55, 0, 0.12, 1.1, 0.12, { c = "#8a7557", hold = 0.1 })
	part("paint", 0, 1.2, 0, 0.28, 0.3, 0.55, { c = pick({ "#39424a", "#8f2b24", "#d9d7cf" }, x * 3 + z), weight = 0.2 })
	finish()
end

local function trash(x, z, c)
	begin("Trash bin", "loose", x, z, hash(x, z) * 6, 0.25, 90, 4)
	part("paint", 0, 0.5, 0, 0.6, 1, 0.65, { c = c or "#39503f", weight = 0.25 })
	finish()
end

local function fence(x0, z0, x1, z1, style)
	style = style or "rail"
	local len = math.sqrt((x1 - x0) ^ 2 + (z1 - z0) ^ 2)
	local n = math.max(1, math.floor(len / 3.2 + 0.5))
	local yaw = math.atan2(-(z1 - z0), x1 - x0)
	local c = style == "board" and "#e4e1d7" or "#8c7a5f"
	for i = 0, n - 1 do
		local f = (i + 0.5) / n
		local step = len / n
		begin("Fence", "fence", x0 + (x1 - x0) * f, z0 + (z1 - z0) * f, yaw, 0.1 + hash(x0 + i, z0) * 0.25, 260, 5)
		part("wood", -step / 2, 0.6, 0, 0.14, 1.2, 0.14, { c = c, hold = 0.15, weight = 0.3 })
		if style == "rail" then
			for _, y in { 0.42, 0.95 } do
				part("wood", 0, y, 0, step, 0.13, 0.07, { c = c, weight = 0.28 })
			end
		else
			for k = 0, 3 do
				part("wood", -step / 2 + (k + 0.5) * (step / 4), 0.6, 0.06, step / 4 - 0.12, 1.1, 0.04, { c = c, weight = 0.2, hold = (k % 2) * 0.1 })
			end
		end
		finish()
	end
end

local function pole(x, z, yaw)
	begin("Power pole", "pole", x, z, yaw, 1.2, 5200, 26)
	part("pipe", 0, 4.5, 0, 0.3, 9, 0.3, { c = "#5d4936", weight = 1.3, hold = 0.1 })
	part("wood", 0, 8.3, 0, 2.6, 0.18, 0.16, { c = "#7b6146", hold = 0, tier = 1, weight = 0.4 })
	for _, s in { -1, 1 } do
		part("pipe", s * 1.1, 8.5, 0, 0.1, 0.3, 0.1, { c = "#a9c2b8", hold = 0.05, tier = 1 })
	end
	if hash(x, z, 8) > 0.6 then
		part("pipe", 0.35, 7.2, 0, 0.5, 0.9, 0.5, { c = "#8d9494", hold = 0, tier = 1, weight = 0.8 })
	end
	finish()
end

local function lamp(x, z, yaw)
	begin("Street lamp", "pole", x, z, yaw, 1.35, 3800, 20)
	part("pipe", 0, 2.8, 0, 0.16, 5.6, 0.16, { c = "#3d4245", weight = 0.9 })
	part("paint", 0, 5.6, -0.7, 0.12, 0.1, 1.5, { c = "#3d4245", weight = 0.4, tier = 1 })
	part("windowLit", 0, 5.5, -1.4, 0.34, 0.12, 0.6, { tier = 1, hold = -0.1 })
	finish()
end

local function billboard(x, z, yaw, seed)
	begin("Billboard", "pole", x, z, yaw, 1.25, 18000, 34)
	for _, s in { -1, 1 } do
		part("pipe", s * 2.6, 2.6, 0, 0.35, 5.2, 0.35, { c = "#4d5052", hold = 0.3 })
	end
	for i = 0, 2 do
		part("paint", -2.8 + i * 2.8, 6.6, 0, 2.78, 3.4, 0.2, { c = pick({ "#d9c27a", "#4f7f94", "#b5563d" }, seed), tier = 1, hold = i * 0.07 })
	end
	part("paint", -1, 6.9, -0.14, 4.6, 0.5, 0.06, { c = "#f2efe4", tier = 1, hold = -0.2 })
	part("paint", -1.6, 6.1, -0.14, 3.2, 0.3, 0.06, { c = "#f2efe4", tier = 1, hold = -0.2 })
	finish()
end

local function windpump(x, z)
	begin("Wind pump", "pole", x, z, 0.4, 0.95, 9000, 28)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			part("pipe", sx * 0.8, 4, sz * 0.8, 0.12, 8.2, 0.12, { c = "#9ba09e", hold = 0.2, rx = -sz * 0.09, rz = sx * 0.09 })
		end
	end
	for _, y in { 2, 4, 6 } do
		part("pipe", 0, y, 0, 0.07, 1.9, 0.07, { c = "#9ba09e", rx = PI / 2, hold = 0.1 })
	end
	for i = 0, 9 do
		local a = i / 10 * PI * 2
		part("paint", math.cos(a) * 0.9, 8.4 + math.sin(a) * 0.9, -0.6, 0.9, 0.34, 0.04, { c = "#c9cdc9", rz = a, rx = 0.2, hold = -0.2, tier = 1 })
	end
	part("paint", 0, 8.4, 0.9, 0.05, 0.8, 1.4, { c = "#a33c2c", hold = -0.1, tier = 1 })
	finish()
end

local function sign(x, z, yaw, c)
	begin("Road sign", "pole", x, z, yaw, 0.55, 650, 8)
	part("pipe", 0, 1.2, 0, 0.08, 2.4, 0.08, { c = "#9aa0a0", hold = 0.2 })
	part("paint", 0, 2.4, -0.06, 1.2, 0.8, 0.05, { c = c or "#2f6b45", tier = 1 })
	finish()
end

local function playset(x, z, yaw)
	begin("Swing set", "loose", x, z, yaw, 0.5, 900, 10)
	for _, s in { -1, 1 } do
		for _, k in { -1, 1 } do
			part("pipe", s * 1.6, 1.1, k * 0.5, 0.09, 2.4, 0.09, { c = "#a8443a", rx = -k * 0.42, hold = 0.1 })
		end
	end
	part("pipe", 0, 2.2, 0, 0.09, 3.4, 0.09, { c = "#a8443a", rz = PI / 2, tier = 1 })
	for _, s in { -1, 1 } do
		part("paint", s * 0.7, 0.7, 0, 0.5, 0.06, 0.25, { c = "#3d6aa0", hold = -0.2 })
	end
	finish()
end

local function picnic(x, z, yaw)
	begin("Picnic table", "loose", x, z, yaw, 0.4, 350, 7)
	part("wood", 0, 0.75, 0, 1.8, 0.08, 0.8, { c = "#a5875c" })
	for _, s in { -1, 1 } do
		part("wood", 0, 0.45, s * 0.75, 1.8, 0.07, 0.3, { c = "#a5875c" })
	end
	for _, s in { -1, 1 } do
		part("wood", s * 0.6, 0.38, 0, 0.1, 0.75, 1.3, { c = "#8d7250" })
	end
	finish()
end

local function farmA()
	barn(-142, -138, PI / 2, true)
	house(-126, -172, PI / 2 + 0.05, 4)
	farmBin(-164, -126)
	farmBin(-171, -126)
	shed(-168, -150, 0.2, "#93816a")
	shed(-116, -146, PI / 2, "#7d8577")
	windpump(-178, -138)
	tractor(-152, -158, 0.8)
	car(-137, -165, 0.4, 3, "pickup")
	car(-133, -158, 1.9, 4, "sedan")
	for i = 0, 15 do
		bale(-196 + (i % 8) * 4.6 + hash(i, 1) * 1.4, -196 - (i // 8) * 6 - hash(i, 2) * 2)
	end
	for i = 0, 6 do
		bale(-186 + hash(i, 4) * 16, -174 + hash(i, 5) * 12)
	end
	fence(-200, -188, -118, -188)
	fence(-200, -188, -200, -108)
	fence(-200, -108, -162, -108)
	fence(-182, -166, -182, -144)
	fence(-112, -186, -112, -156, "board")
	fence(-112, -186, -138, -186, "board")
	mailbox(-150, -10, 0)
	picnic(-134, -180, 0.5)
	playset(-120, -182, 1.1)
	trash(-121, -160)
	trash(-122, -161.5, "#3c4a5a")
	for _, t in { { -112, -176, 11 }, { -136, -190, 9 }, { -180, -112, 10 }, { -116, -128, 8 }, { -190, -160, 9 } } do
		tree(t[1], t[2], t[3])
	end
end

local function farmB()
	barn(-186, 160, 0, false)
	house(-218, 150, PI / 2, 7)
	silo(-196, 178, 0.8)
	farmBin(-176, 182)
	shed(-222, 170, 0.1)
	tractor(-200, 146, 2.2)
	car(-212, 162, 1, 9, "pickup")
	for i = 0, 9 do
		bale(-176 + (i % 5) * 4, 198 + (i // 5) * 4)
	end
	fence(-234, 126, -160, 126, "board")
	fence(-160, 126, -160, 208)
	fence(-234, 126, -234, 208)
	windpump(-168, 140)
	mailbox(-205, 8, 0)
	for _, t in { { -228, 140, 10 }, { -230, 190, 12 }, { -164, 200, 9 } } do
		tree(t[1], t[2], t[3])
	end
end

local function trailerPark()
	local n = 0
	for _, row in { { -110, 1 }, { -110, -1 }, { -190, 1 }, { -190, -1 } } do
		local z, side = row[1], row[2]
		for x = 34, 245, 24 do
			local depth = side * 12.5
			if z == -190 and side < 0 and n % 5 == 2 then
				n += 1
				continue
			end
			trailer(x + hash(x, z) * 3, z + depth, PI / 2 + (side > 0 and 0 or PI) + (hash(x, z, 2) - 0.5) * 0.14 + PI / 2, n)
			mailbox(x - 8, z + side * 4, 0)
			if n % 2 == 0 then
				car(x + 10.5, z + side * 9, hash(n, 3) > 0.5 and 0 or PI, n + 2)
			end
			if n % 3 == 0 then
				trash(x - 9, z + side * 5)
			end
			if n % 4 == 1 then
				picnic(x + 10, z + side * 16, n)
			end
			if n % 5 == 0 then
				shed(x + 11, z + side * 19, 0, "#a3a69c")
			end
			if n % 3 == 1 then
				tree(x - 11, z + side * 18, 7 + hash(n, 1) * 3)
			end
			n += 1
		end
	end
	playset(150, -150, 0.3)
	playset(158, -147, 1.3)
	for i = 0, 3 do
		picnic(120 + i * 7, -150 + (i % 2) * 5, i)
	end
	fence(18, -208, 256, -208)
	fence(272, -206, 272, -94)
	sign(12, -104, 0, "#3a5f7d")
end

local function town()
	local n = 0
	for _, side in { -1, 1 } do
		for z = 100, 245, 16 do
			if math.abs(z - 112) < 10 or math.abs(z - 196) < 10 then
				continue
			end
			shop(side * 18.5, z, side > 0 and PI / 2 or -PI / 2, n)
			n += 1
		end
	end
	for z = 94, 247, 22 do
		for _, side in { -1, 1 } do
			lamp(side * 7.4, z + side * 4, side * -PI / 2)
		end
	end
	local i = 0
	local z = 96
	while z < 244 do
		if not (math.abs(z - 112) < 9 or math.abs(z - 196) < 9) then
			if hash(z, 1) > 0.3 then
				car(-5.2, z, PI, i)
			end
			if hash(z, 2) > 0.4 then
				car(5.2, z + 3, 0, i + 4)
			end
			if hash(z, 3) > 0.6 then
				trash(8.6, z + 2, "#4a4d4f")
			end
		end
		z += 9.5
		i += 1
	end
	n = 0
	for _, street in { 112, 196 } do
		for _, side in { -1, 1 } do
			for x = -116, 116, 22 do
				if math.abs(x) < 36 then
					continue
				end
				if x > 60 and street == 196 and side > 0 then
					continue
				end
				if x > 92 and street == 112 and side > 0 then
					continue
				end
				local hx = x + hash(x, street) * 3
				house(hx, street + side * 17, side > 0 and 0 or PI, n)
				if n % 2 == 0 then
					car(hx + 8, street + side * 9, side > 0 and 0 or PI, n + 1)
				end
				mailbox(hx - 4, street + side * 4.4, 0)
				if n % 3 == 0 then
					fence(hx - 9, street + side * 27, hx + 9, street + side * 27, "board")
				end
				tree(hx - 8.5, street + side * 8.5, 6.5 + hash(n, 5) * 3.5)
				if n % 2 == 1 then
					tree(hx + 7, street + side * 25, 8 + hash(n, 6) * 4)
				end
				if n % 4 == 1 then
					playset(hx - 4, street + side * 26, n)
				end
				if n % 4 == 2 then
					trash(hx + 5, street + side * 6)
				end
				for k = 0, 2 do
					tree(hx - 4 + k * 4.2, street + side * 11.4, 1.1 + hash(k, n) * 0.4, "bush")
				end
				n += 1
			end
		end
	end
	church(96, 214, PI)
	waterTower(60, 228)
	gasStation(26, 24, 0)
	car(18, 18, PI / 2, 5)
	car(32, 22, PI / 2, 8, "pickup")
	truck(46, 18, PI / 2 + 0.2, 1)
end

local function industry()
	warehouse(184, 130, 0, 0)
	warehouse(184, 164, PI, 1)
	warehouse(256, 120, PI / 2, 2)
	warehouse(186, 232, 0, 3)
	silo(246, 176, 1.15)
	silo(258, 176, 1.15)
	silo(270, 176, 1.15)
	silo(252, 166, 0.9)
	tank(290, 120, 6, 9)
	tank(290, 138, 6, 9)
	tank(290, 102, 4.4, 7, "#b9c4c6")
	substation(262, 226)
	for i = 0, 11 do
		container(234 + (i % 3) * 14, 244 + ((i % 6) // 3) * 5, (hash(i, 2) - 0.5) * 0.1 + PI / 2 - PI / 2, i, i >= 6 and 2.65 or 0)
	end
	for i = 0, 3 do
		container(152, 108 + i * 9, PI / 2, i + 3)
	end
	truck(207, 148, 0, 0)
	truck(226, 138, PI, 2)
	truck(200, 214, 0.2, 1)
	for i = 0, 7 do
		car(222 + i * 3.4, 206, i % 2 == 1 and 0 or PI, i + 11)
	end
	fence(140, 94, 208, 94)
	fence(220, 94, 310, 94)
	fence(310, 94, 310, 190)
	for i = 0, 5 do
		trash(170 + i * 5, 147, "#2f5d73")
	end
end

local function poleRun(points, yaw)
	local last
	for i, point in points do
		local x, z = point[1], point[2]
		local nextPoint = points[i + 1]
		pole(x, z, yaw)
		current.wired, current.wire, last = true, last, current
		if nextPoint then
			local dx, dz = nextPoint[1] - x, nextPoint[2] - z
			local span = math.sqrt(dx * dx + dz * dz)
			local along = math.atan2(dx, dz) - yaw
			for _, side in { -1, 1 } do
				for k = 0, 2 do
					local f = (k + 0.5) / 3
					local drop = ({ 0.45, 0.85, 0.45 })[k + 1]
					local tilt = ({ 0.09, 0, -0.09 })[k + 1]
					local lx = side * 1.1 + math.sin(along) * span * f
					local lz = math.cos(along) * span * f
					part("pipe", lx, 8.55 - drop, lz, 0.05, span / 3 + 0.1, 0.05, { c = "#151718", ry = along, rx = PI / 2 + tilt, weight = 0, hold = -0.15 })
				end
			end
			finish()
		end
	end
end

local function line(from, to, step, make)
	local out = {}
	for i = 0, math.floor((to - from) / step) do
		local point = make(from + i * step)
		if point then
			table.insert(out, point)
		end
	end
	return out
end

local function roadside()
	poleRun(line(-312, 312, 39, function(x)
		return { x, 9.5 }
	end), PI / 2)
	poleRun(line(-312, -24, 36, function(z)
		return { 9.5, z }
	end), 0)
	poleRun(line(-144, 120, 33, function(x)
		return math.abs(x) > 20 and { x, 118 } or nil
	end), PI / 2)
	poleRun(line(30, 248, 36, function(x)
		return { x, -150 }
	end), PI / 2)
	poleRun(line(24, 270, 41, function(z)
		return { 220.5, z }
	end), 0)
	for _, v in { { -90, 13, 0.2, 0 }, { 120, 13, -0.15, 1 }, { -260, 14, 0.1, 2 }, { 13, -240, PI / 2, 1 }, { 250, -12, PI, 0 } } do
		billboard(v[1], v[2], v[3], v[4])
	end
	for _, x in { -290, -230, -120, -60, 70, 160, 290 } do
		sign(x, -7.5, PI, x % 4 ~= 0 and "#2f6b45" or "#b7923f")
	end
	for _, z in { -280, -220, -60, 60, 290 } do
		sign(7.5, z, PI / 2, "#b7923f")
	end
	for i, v in { { -250, 2.4 }, { -180, -2.4 }, { -70, 2.4 }, { 90, -2.4 }, { 150, 2.4 }, { 280, -2.4 } } do
		car(v[1], v[2], v[2] > 0 and -PI / 2 or PI / 2, i - 1)
	end
	for i, v in { { -2.4, -90 }, { 2.4, -160 }, { -2.4, -260 }, { 2.4, 60 } } do
		car(v[1], v[2], v[1] > 0 and 0 or PI, i - 1 + 6)
	end
	truck(-36, 2.4, -PI / 2, 2)
	truck(200, -2.4, PI / 2, 0)
	fence(-108, -14, -14, -14)
	fence(-108, -14, -108, -150)
	fence(24, -14, 318, -14)
	fence(-318, -14, -166, -14)
end

local function distanceToRoad(x, z, r)
	local dx, dz = r.b[1] - r.a[1], r.b[2] - r.a[2]
	local f = math.min(1, math.max(0, ((x - r.a[1]) * dx + (z - r.a[2]) * dz) / (dx * dx + dz * dz)))
	return math.sqrt((x - r.a[1] - dx * f) ^ 2 + (z - r.a[2] - dz * f) ^ 2)
end

local function woods()
	local function clear(x, z)
		for _, r in ROADS do
			if distanceToRoad(x, z, r) <= r.width / 2 + 3 then
				return false
			end
		end
		for _, s in structures do
			if math.sqrt((s.x - x) ^ 2 + (s.z - z) ^ 2) <= s.radius + 3 then
				return false
			end
		end
		return true
	end
	local function row(x0, z0, x1, z1, step, kind)
		local len = math.sqrt((x1 - x0) ^ 2 + (z1 - z0) ^ 2)
		local d = 0
		while d < len do
			local f = d / len
			local x = x0 + (x1 - x0) * f + (hash(d, x0) - 0.5) * 5
			local z = z0 + (z1 - z0) * f + (hash(d, z0, 4) - 0.5) * 5
			if clear(x, z) then
				tree(x, z, 7 + hash(x, z) * 5, kind)
			end
			d += step
		end
	end
	row(-203, -318, -203, -70, 11, "tree")
	row(-111, -318, -111, -196, 12, "tree")
	row(-318, 124, -240, 124, 10, "pine")
	row(-318, 222, -150, 222, 11, "tree")
	row(-140, 246, -24, 246, 12, "tree")
	row(24, 82, 136, 82, 12, "tree")
	row(24, -210, 318, -210, 14, "tree")
	row(140, 274, 318, 274, 11, "pine")
	row(-190, 82, -20, 82, 13, "tree")
	row(278, -206, 278, -20, 12, "pine")
	for i = 0, 69 do
		local x = (hash(i, 21) - 0.5) * HALF * 1.9
		local z = (hash(i, 22) - 0.5) * HALF * 1.9
		local inField = false
		for _, field in FIELDS do
			local r = field.r
			if field.crop ~= "pasture" and x > r[1] and x < r[3] and z > r[2] and z < r[4] then
				inField = true
				break
			end
		end
		if not inField and clear(x, z) then
			tree(x, z, 6 + hash(i, 23) * 5, hash(i, 24) > 0.75 and "pine" or "tree")
		end
	end
end

farmA()
farmB()
trailerPark()
town()
industry()
roadside()
woods()

local function srgb(c, tint)
	local function channel(v)
		return math.clamp(v, 0, 1) ^ (1 / 2.2)
	end
	local out = Color3.new(channel(c[1]), channel(c[2]), channel(c[3]))
	if tint then
		out = Color3.new(out.R * tint, out.G * tint, out.B * tint)
	end
	return out
end

local function newMeshBuilder()
	local mesh = AssetService:CreateEditableMesh()
	local colors = {}
	local builder = { mesh = mesh, origin = Vector3.zero }
	function builder.color(c)
		local key = `{c.R},{c.G},{c.B}`
		if not colors[key] then
			colors[key] = mesh:AddColor(c, 1)
		end
		return colors[key]
	end
	function builder.quad(points, normal, colorId, uv, soft)
		local ids, uvIds = {}, {}
		local softId = soft and mesh:AddNormal(Vector3.new(soft[1], soft[2], -soft[3]))
		for i = 1, 4 do
			ids[i] = mesh:AddVertex(Vector3.new(points[i][1], points[i][2], -points[i][3]) - builder.origin)
			if uv then
				uvIds[i] = mesh:AddUV(Vector2.new(uv[i][1], 1 - uv[i][2]))
			end
		end
		local facing = soft or normal
		local n = Vector3.new(facing[1], facing[2], -facing[3])
		for _, tri in { { 1, 2, 3 }, { 1, 3, 4 } } do
			local a, b, c = tri[1], tri[2], tri[3]
			local pa, pb, pc = mesh:GetPosition(ids[a]), mesh:GetPosition(ids[b]), mesh:GetPosition(ids[c])
			local face = (pb - pa):Cross(pc - pa)
			if face.Magnitude > 1e-7 then
				if face:Dot(n) < 0 then
					b, c = c, b
				end
				local faceId = mesh:AddTriangle(ids[a], ids[b], ids[c])
				mesh:SetFaceColors(faceId, { colorId, colorId, colorId })
				if uv then
					mesh:SetFaceUVs(faceId, { uvIds[a], uvIds[b], uvIds[c] })
				end
				if softId then
					mesh:SetFaceNormals(faceId, { softId, softId, softId })
				end
			end
		end
	end
	return builder
end

local function bake(mesh, fidelity)
	local result, content = AssetService:CreateDataModelContentAsync(Content.fromObject(mesh))
	mesh:Destroy()
	if result ~= Enum.CreateContentResult.Success then
		error(`CreateDataModelContentAsync returned {result}`)
	end
	return AssetService:CreateMeshPartAsync(content, { CollisionFidelity = fidelity })
end

local templates = {}
local meshNames = { "sedan", "pickup", "tractor", "bale", "tree", "pine", "bush" }
local foliage = { tree = true, pine = true, bush = true }

for _, name in meshNames do
	local ok, result = pcall(function()
		local builder = newMeshBuilder()
		local middle = bounds[name].center
		builder.origin = Vector3.new(middle[1], middle[2], -middle[3])
		for _, q in shapeData[name] do
			builder.quad(q, q.normal, builder.color(srgb(q.color)), q.uv, q.soft)
		end
		local fidelity = Enum.CollisionFidelity.Box
		return bake(builder.mesh, fidelity)
	end)
	if ok then
		templates[name] = result
	else
		warn(`Framework: mesh "{name}" failed, using blocks. Turn on Allow Mesh & Image APIs in Game Settings > Security. {result}`)
	end
end

local LEAF_W, LEAF_H = 512, 256
local SAMPLES = 4

local function paintFoliage()
	local red = table.create(LEAF_W * LEAF_H, 0)
	local green = table.create(LEAF_W * LEAF_H, 0)
	local blue = table.create(LEAF_W * LEAF_H, 0)
	local alpha = table.create(LEAF_W * LEAF_H, 0)
	local seed = 3
	local function rnd()
		seed = (seed * 16807) % 2147483647
		return seed / 2147483647
	end
	local function blend(x0, y0, x1, y1, r, g, b, inside)
		for y = math.max(0, math.floor(y0)), math.min(LEAF_H - 1, math.ceil(y1)) do
			for x = math.max(0, math.floor(x0)), math.min(LEAF_W - 1, math.ceil(x1)) do
				local hits = 0
				for sy = 0, SAMPLES - 1 do
					for sx = 0, SAMPLES - 1 do
						if inside(x + (sx + 0.5) / SAMPLES, y + (sy + 0.5) / SAMPLES) then
							hits += 1
						end
					end
				end
				if hits > 0 then
					local i = y * LEAF_W + x + 1
					local a = hits / (SAMPLES * SAMPLES)
					local under = alpha[i] * (1 - a)
					local total = a + under
					red[i] = (r * a + red[i] * under) / total
					green[i] = (g * a + green[i] * under) / total
					blue[i] = (b * a + blue[i] * under) / total
					alpha[i] = total
				end
			end
		end
	end
	for n = 1, 950 do
		local a = rnd() * 6.283
		local r = math.sqrt(rnd()) * 108
		local v = 165 + rnd() * 90
		local cx, cy = 122 + math.cos(a) * r, 128 + math.sin(a) * r
		local turn = rnd() * 6.283
		local cos, sin = math.cos(turn), math.sin(turn)
		blend(cx - 8, cy - 8, cx + 8, cy + 8, v * 0.96, v, v * 0.88, function(px, py)
			local dx, dy = px - cx, py - cy
			local u = (dx * cos + dy * sin) / 7.5
			local w = (dy * cos - dx * sin) / 3.6
			return u * u + w * w <= 1
		end)
		if n % 100 == 0 then
			task.wait()
		end
	end
	for n = 1, 260 do
		local y = rnd()
		local v = 120 + rnd() * 110
		local x = 368 + (rnd() - 0.5) * 24
		local py = 12 + y * 220
		local reach = (0.35 + y * 0.65) * 100
		local ex = x + (rnd() - 0.5) * 2 * reach
		local ey = py + 14 + rnd() * 18
		local dx, dy = ex - x, ey - py
		local len = math.sqrt(dx * dx + dy * dy)
		blend(math.min(x, ex) - 2, math.min(py, ey) - 2, math.max(x, ex) + 2, math.max(py, ey) + 2, v * 0.92, v, v * 0.92, function(sx, sy)
			local along = ((sx - x) * dx + (sy - py) * dy) / len
			local across = ((sy - py) * dx - (sx - x) * dy) / len
			return along >= 0 and along <= len and math.abs(across) <= 1.5
		end)
		if n % 50 == 0 then
			task.wait()
		end
	end
	blend(486, 0, 511, LEAF_H - 1, 255, 255, 255, function(px)
		return px >= 486
	end)
	return { red = red, green = green, blue = blue, alpha = alpha }
end

local foliageSheet
local leafTextures = {}

local function leafTexture(color)
	local key = color:ToHex()
	if leafTextures[key] ~= nil then
		return leafTextures[key]
	end
	local ok, result = pcall(function()
		foliageSheet = foliageSheet or paintFoliage()
		local sheet = foliageSheet
		local tintR = color.R * 1.45 ^ (1 / 2.2)
		local tintG = color.G * 1.35 ^ (1 / 2.2)
		local tintB = color.B * 1.35 ^ (1 / 2.2)
		local pixels = buffer.create(LEAF_W * LEAF_H * 4)
		for i = 1, LEAF_W * LEAF_H do
			local at = (i - 1) * 4
			local empty = sheet.alpha[i] == 0
			buffer.writeu8(pixels, at, math.clamp(math.floor((empty and 200 or sheet.red[i]) * tintR + 0.5), 0, 255))
			buffer.writeu8(pixels, at + 1, math.clamp(math.floor((empty and 208 or sheet.green[i]) * tintG + 0.5), 0, 255))
			buffer.writeu8(pixels, at + 2, math.clamp(math.floor((empty and 184 or sheet.blue[i]) * tintB + 0.5), 0, 255))
			buffer.writeu8(pixels, at + 3, sheet.alpha[i] >= 0.45 and 255 or 0)
		end
		local size = Vector2.new(LEAF_W, LEAF_H)
		local image = AssetService:CreateEditableImage({ Size = size })
		image:WritePixelsBuffer(Vector2.zero, size, pixels)
		local status, content = AssetService:CreateDataModelContentAsync(Content.fromObject(image))
		image:Destroy()
		if status ~= Enum.CreateContentResult.Success then
			error(`CreateDataModelContentAsync returned {status}`)
		end
		return content
	end)
	if not ok then
		warn(`Framework: leaf texture failed: {result}`)
	end
	leafTextures[key] = ok and result or false
	return leafTextures[key]
end

local old = workspace:FindFirstChild("County")
if old then
	old:Destroy()
end

local county = Instance.new("Folder")
county.Name = "County"

local function folder(name)
	-- Persistent, so StreamingEnabled never drops pieces the client simulates.
	local f = Instance.new("Model")
	f.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	f.Name = name
	f.Parent = county
	return f
end

local ground = folder("Ground")
local roadFolder = folder("Roads")
local structureFolder = folder("Structures")
local cropFolder = folder("Crops")
county.Parent = workspace

local made = 0
local function breathe()
	made += 1
	if made % 300 == 0 then
		task.wait()
	end
end

local function basePart(color, size, cf, parent, shape)
	local p = Instance.new("Part")
	p.Anchored = true
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		p.Shape = shape
	end
	p.Color = color
	p.Size = size
	p.CFrame = cf
	p.Parent = parent
	breathe()
	return p
end

local function slab(x0, z0, x1, z1, top, thickness, color, parent, collide)
	local nx = math.max(1, math.ceil((x1 - x0) * STUDS / 2000))
	local nz = math.max(1, math.ceil((z1 - z0) * STUDS / 2000))
	local w, d = (x1 - x0) / nx, (z1 - z0) / nz
	for i = 0, nx - 1 do
		for j = 0, nz - 1 do
			local cf = CFrame.new((x0 + w * (i + 0.5)) * STUDS, (top - thickness / 2) * STUDS, -(z0 + d * (j + 0.5)) * STUDS)
			local p = basePart(color, Vector3.new(w * STUDS, thickness * STUDS, d * STUDS), cf, parent)
			p.CanCollide = collide ~= false
		end
	end
end

local function hex(value)
	return Color3.fromHex(value)
end

local function mark(part, material, tint)
	part:SetAttribute("Mat", material)
	part:SetAttribute("Tint", tint)
	CollectionService:AddTag(part, "CountyMaterial")
end

local CROP_GROUND = { corn = "#4f6330", wheat = "#a3884a", soy = "#51662f", plowed = "#5b4a38", pasture = "#6d7042" }
local TONES = { gravel = "#77736a", dirt = "#6f5d45", lawn = "#606c3c" }

slab(-1600, -1600, 1600, 1600, -0.35, 2, hex("#6a6d42"), ground)
slab(-350, -350, 350, 350, 0, 0.6, hex("#6a6d42"), ground)

local farCrops = { "corn", "wheat", "soy", "plowed", "pasture", "wheat" }
for i = -10, 9 do
	for j = -10, 9 do
		local r = { i * 160 + 8, j * 160 + 8, (i + 1) * 160 - 8, (j + 1) * 160 - 8 }
		if r[3] > -350 and r[1] < 350 and r[4] > -350 and r[2] < 350 then
			continue
		end
		local crop = farCrops[math.floor(hash(i, j, 9) * 6) + 1]
		slab(r[1], r[2], r[3], r[4], -0.32, 0.1, hex(CROP_GROUND[crop]), ground, false)
	end
end

for _, field in FIELDS do
	local r = field.r
	slab(r[1], r[2], r[3], r[4], 0.004, 0.05, hex(CROP_GROUND[field.crop]), ground, false)
end

for i, yard in YARDS do
	local r = yard.r
	slab(r[1], r[2], r[3], r[4], 0.006 + i * 0.0025, 0.05, hex(TONES[yard.tone]), ground, false)
end

local roadStyle = { highway = { y = 0.07, color = "#3a3b3c" }, street = { y = 0.05, color = "#3a3b3c" }, dirt = { y = 0.03, color = "#6b5842" } }
local kindCount = {}
for _, r in ROADS do
	local style = roadStyle[r.kind]
	local index = kindCount[r.kind] or 0
	kindCount[r.kind] = index + 1
	local top = style.y + index * 0.004
	local half = r.width / 2
	if r.a[2] == r.b[2] then
		slab(math.min(r.a[1], r.b[1]), r.a[2] - half, math.max(r.a[1], r.b[1]), r.a[2] + half, top, 0.5, hex(style.color), roadFolder)
	else
		slab(r.a[1] - half, math.min(r.a[2], r.b[2]), r.a[1] + half, math.max(r.a[2], r.b[2]), top, 0.5, hex(style.color), roadFolder)
	end
end

local baseplate = workspace:FindFirstChild("Baseplate")
if baseplate then
	baseplate:Destroy()
end

local spawnPoint = workspace:FindFirstChildOfClass("SpawnLocation")
if spawnPoint then
	spawnPoint.Anchored = true
	spawnPoint.CFrame = CFrame.new(0, 0.09 * STUDS + spawnPoint.Size.Y / 2, 30 * STUDS)
end

local DEFAULT_COLORS = { window = "#33414a", windowLit = "#f0cd84" }
local SHADE = { siding = 0.74, shingle = 0.95, metal = 0.74, brick = 0.74, concrete = 0.8, wood = 0.74, paint = 0.85, window = 1, windowLit = 1, cyl = 0.8, pipe = 0.85 }
local PER_METRE = { siding = 0.6, shingle = 0.45, metal = 0.5, brick = 0.5, concrete = 0.22, wood = 0.6, gable = 0.6, gableWood = 0.6, gableMetal = 0.5 }
local GABLE_MATERIAL = { gable = "siding", gableWood = "wood", gableMetal = "metal" }

local function newShapeMesh()
	local mesh = AssetService:CreateEditableMesh()
	local colorIds = {}
	local kit = { mesh = mesh }
	local function shade(v)
		local key = math.floor(v * 1000)
		if not colorIds[key] then
			local c = math.clamp(v, 0, 1) ^ (1 / 2.2)
			colorIds[key] = mesh:AddColor(Color3.new(c, c, c), 1)
		end
		return colorIds[key]
	end
	function kit.face(points, uvs, normals, low)
		local ids, uvIds, normalIds, flip = {}, {}, {}, {}
		for i, p in points do
			ids[i] = mesh:AddVertex(Vector3.new(p[1], p[2], -p[3]))
			uvIds[i] = mesh:AddUV(Vector2.new(uvs[i][1], uvs[i][2]))
			local n = normals[i]
			flip[i] = Vector3.new(n[1], n[2], -n[3])
			normalIds[i] = mesh:AddNormal(flip[i].Unit)
		end
		for i = 2, #points - 1 do
			local a, b, c = 1, i, i + 1
			local pa, pb, pc = mesh:GetPosition(ids[a]), mesh:GetPosition(ids[b]), mesh:GetPosition(ids[c])
			local cross3 = (pb - pa):Cross(pc - pa)
			if cross3.Magnitude > 1e-7 then
				if cross3:Dot(flip[a] + flip[b] + flip[c]) < 0 then
					b, c = c, b
				end
				local id = mesh:AddTriangle(ids[a], ids[b], ids[c])
				mesh:SetFaceUVs(id, { uvIds[a], uvIds[b], uvIds[c] })
				mesh:SetFaceNormals(id, { normalIds[a], normalIds[b], normalIds[c] })
				mesh:SetFaceColors(id, {
					shade(points[a][2] < 0 and low or 1),
					shade(points[b][2] < 0 and low or 1),
					shade(points[c][2] < 0 and low or 1),
				})
			end
		end
	end
	return kit
end

local function metreUv(shape, point, normal, sx, sy, sz)
	local per = PER_METRE[shape]
	local x, y, z = point[1] * sx * per, point[2] * sy * per, point[3] * sz * per
	local nx, ny, nz = math.abs(normal[1]), math.abs(normal[2]), math.abs(normal[3])
	local u, v
	if ny > nx and ny > nz then
		u, v = x, z
	elseif nx > nz then
		u, v = z, y
	else
		u, v = x, y
	end
	if shape == "brick" or shape == "wood" or shape == "gableWood" then
		v = 1 - v
	end
	return { u, v }
end

local function boxGeometry(kit, shape, sx, sy, sz)
	local faces = {
		{ { 0, 0, -1 }, { -1, -1, -1 }, { 1, -1, -1 }, { 1, 1, -1 }, { -1, 1, -1 } },
		{ { 0, 0, 1 }, { 1, -1, 1 }, { -1, -1, 1 }, { -1, 1, 1 }, { 1, 1, 1 } },
		{ { -1, 0, 0 }, { -1, -1, 1 }, { -1, -1, -1 }, { -1, 1, -1 }, { -1, 1, 1 } },
		{ { 1, 0, 0 }, { 1, -1, -1 }, { 1, -1, 1 }, { 1, 1, 1 }, { 1, 1, -1 } },
		{ { 0, 1, 0 }, { -1, 1, -1 }, { 1, 1, -1 }, { 1, 1, 1 }, { -1, 1, 1 } },
		{ { 0, -1, 0 }, { -1, -1, 1 }, { 1, -1, 1 }, { 1, -1, -1 }, { -1, -1, -1 } },
	}
	local unit = { { 0, 1 }, { 1, 1 }, { 1, 0 }, { 0, 0 } }
	for _, face in faces do
		local points, uvs, normals = {}, {}, {}
		for i = 1, 4 do
			local c = face[i + 1]
			points[i] = { c[1] / 2, c[2] / 2, c[3] / 2 }
			normals[i] = face[1]
			uvs[i] = PER_METRE[shape] and metreUv(shape, points[i], face[1], sx, sy, sz) or unit[i]
		end
		kit.face(points, uvs, normals, SHADE[shape] or 1)
	end
end

local function gableGeometry(kit, shape, sx, sy, sz)
	local function face(points, normal)
		local uvs, normals = {}, {}
		for i, p in points do
			uvs[i] = metreUv(shape, p, normal, sx, sy, sz)
			normals[i] = normal
		end
		kit.face(points, uvs, normals, 1)
	end
	for _, z in { -0.5, 0.5 } do
		face({ { -0.5, -0.5, z }, { 0.5, -0.5, z }, { 0, 0.5, z } }, { 0, 0, z * 2 })
	end
	face({ { -0.5, -0.5, -0.5 }, { 0.5, -0.5, -0.5 }, { 0.5, -0.5, 0.5 }, { -0.5, -0.5, 0.5 } }, { 0, -1, 0 })
	for _, side in { -1, 1 } do
		face({ { side * 0.5, -0.5, -0.5 }, { 0, 0.5, -0.5 }, { 0, 0.5, 0.5 }, { side * 0.5, -0.5, 0.5 } }, { side * 0.894, 0.447, 0 })
	end
end

local function roundGeometry(kit, shape, sides, top)
	local low = SHADE[shape] or 1
	local function uv(u, v)
		if shape == "cyl" then
			return { 2 * v, 3 * u }
		end
		return { u, v }
	end
	for i = 0, sides - 1 do
		local a0, a1 = i / sides * PI * 2, (i + 1) / sides * PI * 2
		local function at(a, r, y)
			return { math.cos(a) * r, y, math.sin(a) * r }
		end
		local function out(a)
			return { math.cos(a), 0.5 - top, math.sin(a) }
		end
		kit.face(
			{ at(a0, 0.5, -0.5), at(a1, 0.5, -0.5), at(a1, top, 0.5), at(a0, top, 0.5) },
			{ uv(i / sides, 0), uv((i + 1) / sides, 0), uv((i + 1) / sides, 1), uv(i / sides, 1) },
			{ out(a0), out(a1), out(a1), out(a0) },
			low
		)
		for _, cap in { { 0.5, -0.5, -1 }, { top, 0.5, 1 } } do
			local r, y, up = cap[1], cap[2], cap[3]
			local points = { { 0, y, 0 }, at(a0, r, y), at(a1, r, y) }
			local uvs, normals = {}, {}
			for k, p in points do
				uvs[k] = uv(p[1] + 0.5, p[3] + 0.5)
				normals[k] = { 0, up, 0 }
			end
			kit.face(points, uvs, normals, low)
		end
	end
end

local function domeGeometry(kit)
	local rings, around = 12, 24
	local function at(i, j)
		local lat, lon = i / rings * PI, j / around * PI * 2
		return { math.sin(lat) * math.cos(lon) / 2, math.cos(lat) / 2, math.sin(lat) * math.sin(lon) / 2 }
	end
	for i = 0, rings - 1 do
		for j = 0, around - 1 do
			local points = { at(i, j), at(i, j + 1), at(i + 1, j + 1), at(i + 1, j) }
			local uvs = { { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 1 } }
			kit.face(points, uvs, points, 1)
		end
	end
end

local shapeCache = {}
local meshFailed = false

local function shapeTemplate(shape, sx, sy, sz)
	local key = shape
	if PER_METRE[shape] then
		sx, sy, sz = math.floor(sx * 20 + 0.5) / 20, math.floor(sy * 20 + 0.5) / 20, math.floor(sz * 20 + 0.5) / 20
		key = `{shape}:{sx},{sy},{sz}`
	end
	if shapeCache[key] ~= nil then
		return shapeCache[key]
	end
	local ok, result = pcall(function()
		local kit = newShapeMesh()
		local fidelity = Enum.CollisionFidelity.Box
		if GABLE_MATERIAL[shape] then
			gableGeometry(kit, shape, sx, sy, sz)
			fidelity = Enum.CollisionFidelity.Hull
		elseif shape == "cyl" or shape == "pipe" or shape == "cone" then
			roundGeometry(kit, shape, shape == "pipe" and 8 or 20, shape == "cone" and 0.02 or 0.5)
			fidelity = Enum.CollisionFidelity.Hull
		elseif shape == "dome" then
			domeGeometry(kit)
			fidelity = Enum.CollisionFidelity.Hull
		else
			boxGeometry(kit, shape, sx, sy, sz)
		end
		return bake(kit.mesh, fidelity)
	end)
	if not ok and not meshFailed then
		meshFailed = true
		warn(`Framework: textured meshes failed, using blocks. {result}`)
	end
	shapeCache[key] = ok and result or false
	return shapeCache[key]
end

local function pieceFrame(p)
	return CFrame.new(p.x * STUDS, p.y * STUDS, -p.z * STUDS) * CFrame.new(0, 0, 0, -p.qx, -p.qy, p.qz, p.qw)
end

local function meshFrom(template, color, size, cf, parent)
	local instance = template:Clone()
	instance.Anchored = true
	instance.Material = Enum.Material.SmoothPlastic
	instance.Color = color
	instance.Size = size
	instance.CFrame = cf
	instance.Parent = parent
	breathe()
	return instance
end

local function buildPiece(p, parent)
	local cf = pieceFrame(p)
	local color = hex(p.color or DEFAULT_COLORS[p.shape] or "#ffffff")
	local size = Vector3.new(p.sx, p.sy, p.sz) * STUDS
	local tint = hex(p.color or "#ffffff")
	local instance
	if templates[p.shape] or foliage[p.shape] or p.shape == "tractor" or p.shape == "sedan" or p.shape == "pickup" or p.shape == "bale" then
		local b = bounds[p.shape]
		local offset = Vector3.new(b.center[1] * p.sx, b.center[2] * p.sy, -b.center[3] * p.sz) * STUDS
		local meshSize = Vector3.new(b.size[1] * p.sx, b.size[2] * p.sy, b.size[3] * p.sz) * STUDS
		if templates[p.shape] then
			instance = meshFrom(templates[p.shape], color, meshSize, cf * CFrame.new(offset), parent)
			instance.DoubleSided = foliage[p.shape] == true
			if foliage[p.shape] then
				local texture = leafTexture(color)
				if texture then
					instance.Color = Color3.new(1, 1, 1)
					instance.TextureContent = texture
					instance.Transparency = 0.02
				end
			end
		else
			instance = basePart(color, meshSize, cf * CFrame.new(offset), parent)
		end
		instance.CanCollide = not foliage[p.shape]
	else
		local template = shapeTemplate(p.shape, p.sx, p.sy, p.sz)
		if template then
			instance = meshFrom(template, color, size, cf, parent)
			mark(instance, GABLE_MATERIAL[p.shape] or p.shape, tint)
		elseif p.shape == "cyl" or p.shape == "pipe" then
			instance = basePart(color, Vector3.new(size.Y, size.X, size.Z), cf * CFrame.Angles(0, 0, PI / 2), parent, Enum.PartType.Cylinder)
		else
			instance = basePart(color, size, cf, parent)
		end
	end
	instance.Name = p.shape
	instance:SetAttribute("Hold", p.hold)
	instance:SetAttribute("Tier", p.tier)
	instance:SetAttribute("Weight", p.weight)
	instance:SetAttribute("Value", p.value)
	local halfX, halfY, halfZ = halfOf(p.shape)
	instance:SetAttribute("Frame", cf)
	instance:SetAttribute("Half", Vector3.new(halfX * p.sx, halfY * p.sy, halfZ * p.sz))
	return instance
end

local function sheet(points, uvs, material, parent)
	local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, p in points do
		local v = Vector3.new(p[1], p[2], -p[3]) * STUDS
		lo, hi = lo:Min(v), hi:Max(v)
	end
	local center = (lo + hi) / 2
	local ok, result = pcall(function()
		local kit = newShapeMesh()
		local lx, lz = hi.X - lo.X, hi.Z - lo.Z
		local local_ = {}
		for i, p in points do
			local_[i] = { (p[1] * STUDS - center.X) / lx, 0, (p[3] * STUDS + center.Z) / lz }
		end
		local up = { 0, 1, 0 }
		kit.face(local_, uvs, { up, up, up, up }, 1)
		return bake(kit.mesh, Enum.CollisionFidelity.Box)
	end)
	if not ok then
		warn(`Framework: {material or "ground"} overlay failed: {result}`)
		return nil
	end
	result.Anchored = true
	result.CanCollide = false
	result.CanTouch = false
	result.CanQuery = false
	result.CastShadow = false
	result.Material = Enum.Material.SmoothPlastic
	result.Size = Vector3.new(hi.X - lo.X, 0.05, hi.Z - lo.Z)
	result.CFrame = CFrame.new(center)
	result.Transparency = 1
	result:SetAttribute("Overlay", true)
	result.Parent = parent
	if material then
		mark(result, material, Color3.new(1, 1, 1))
	end
	breathe()
	return result
end

local function buildRoadSheets()
	local order = {}
	for _, r in ROADS do
		local index = order[r.kind] or 0
		order[r.kind] = index + 1
		local y = roadStyle[r.kind].y + index * 0.004 + 0.012
		local dx, dz = r.b[1] - r.a[1], r.b[2] - r.a[2]
		local len = math.sqrt(dx * dx + dz * dz)
		local ux, uz = dx / len, dz / len
		local sideX, sideZ = -uz * r.width / 2, ux * r.width / 2
		local parts = math.ceil(len / 120)
		for k = 0, parts - 1 do
			local function at(f, w)
				return { r.a[1] + ux * len * f + sideX * w, y, r.a[2] + uz * len * f + sideZ * w }
			end
			local f0, f1 = k / parts, (k + 1) / parts
			local v0 = 1 - f0 * len / 12
			local v1 = v0 - len / parts / 12
			sheet({ at(f0, -1), at(f0, 1), at(f1, 1), at(f1, -1) }, { { 0, v0 }, { 1, v0 }, { 1, v1 }, { 0, v1 } }, r.kind, roadFolder)
		end
	end
end

local function buildGroundSheets()
	local holder = Instance.new("Model")
	holder.Name = "GroundTiles"
	holder.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	holder.Parent = county
	local function region(name, size, tiles, y)
		local step = size / tiles
		for column = 0, tiles - 1 do
			for row = 0, tiles - 1 do
				local x0 = -size / 2 + column * step
				local z1 = size / 2 - row * step
				local x1, z0 = x0 + step, z1 - step
				if name == "country" and x0 >= -350 and x1 <= 350 and z0 >= -350 and z1 <= 350 then
					continue
				end
				local part = sheet({ { x0, y, z1 }, { x1, y, z1 }, { x1, y, z0 }, { x0, y, z0 } }, { { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 1 } }, nil, holder)
				if part then
					part:SetAttribute("Region", name)
					part:SetAttribute("Column", column)
					part:SetAttribute("Row", row)
					part:SetAttribute("GroundTile", true)
				end
			end
		end
	end
	region("county", 700, 4, 0.024)
	region("country", 3200, 8, -0.3)
end

local function buildSidewalks()
	local color = srgb({ 0.36, 0.36, 0.34 })
	for _, side in { -1, 1 } do
		for _, span in { { 86, 107 }, { 117, 191 }, { 201, 250 } } do
			local length = span[2] - span[1]
			local cf = CFrame.new(side * 9.3 * STUDS, 0.06 * STUDS, -(span[1] + length / 2) * STUDS)
			local size = Vector3.new(3.4, 0.16, length) * STUDS
			local template = shapeTemplate("sidewalk", 3.4, 0.16, length)
			if template then
				mark(meshFrom(template, color, size, cf, roadFolder), "sidewalk", color)
			else
				basePart(color, size, cf, roadFolder)
			end
		end
	end
end

buildSidewalks()
buildRoadSheets()
buildGroundSheets()

local footprints = {}
for _, s in structures do
	table.insert(footprints, string.format("%s,%.2f,%.2f,%.2f", s.kind, s.x, s.z, s.radius))
end
county:SetAttribute("Footprints", table.concat(footprints, ";"))

for id, s in structures do
	s.id = id
end
county:SetAttribute("StructureCount", #structures)

for _, s in structures do
	local model = Instance.new("Model")
	model.Name = s.name
	model:SetAttribute("Kind", s.kind)
	model:SetAttribute("Value", s.value)
	model:SetAttribute("Heft", s.heft)
	model:SetAttribute("Id", s.id)
	model:SetAttribute("X", s.x)
	model:SetAttribute("Z", s.z)
	model:SetAttribute("Radius", s.radius)
	model:SetAttribute("Pieces", #s.pieces)
	if s.wired then
		model:SetAttribute("Wire", if s.wire then s.wire.id else 0)
	end
	for index, p in s.pieces do
		buildPiece(p, model):SetAttribute("Index", index)
	end
	model.Parent = structureFolder
end

local CROPS = {
	corn = { h = 2.3, step = 2.5, color = "#708642", w = 2.6 },
	wheat = { h = 1, step = 3, color = "#f2d694", w = 3.2 },
	soy = { h = 0.8, step = 3.2, color = "#667d3a", w = 3 },
}

local function cropQuads(px, pz, w, h, a)
	local function place(x, y, z)
		return {
			(x * math.cos(a) * w + z * math.sin(a) * w + px) * STUDS,
			y * h * STUDS,
			(-x * math.sin(a) * w + z * math.cos(a) * w + pz) * STUDS,
		}
	end
	local quads = {}
	for _, turn in { 0, PI / 2 } do
		local c, d = math.cos(turn) / 2, math.sin(turn) / 2
		table.insert(quads, { place(-c, 0, -d), place(c, 0, d), place(c, 1, d), place(-c, 1, -d), normal = { -d, 0, c }, tone = 1, uv = { { 0, 0 }, { 0.49, 0 }, { 0.49, 1 }, { 0, 1 } } })
	end
	table.insert(quads, { place(-0.62, 0.7, -0.62), place(0.62, 0.62, -0.62), place(0.62, 0.74, 0.62), place(-0.62, 0.66, 0.62), normal = { 0, 1, 0 }, tone = 0.9, uv = { { 0.51, 0 }, { 1, 0 }, { 1, 1 }, { 0.51, 1 } } })
	return quads
end

local function buildCropChunk(clumps, base)
	local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
	local shapes = {}
	for _, clump in clumps do
		for _, q in cropQuads(clump.x, clump.z, clump.w, clump.h, clump.a) do
			q.color = clump.color
			table.insert(shapes, q)
			for i = 1, 4 do
				local v = Vector3.new(q[i][1], q[i][2], -q[i][3])
				lo, hi = lo:Min(v), hi:Max(v)
			end
		end
	end
	local builder = newMeshBuilder()
	builder.origin = (lo + hi) / 2
	for _, q in shapes do
		local tinted = Color3.new(q.color.R * q.tone, q.color.G * q.tone, q.color.B * q.tone)
		builder.quad(q, q.normal, builder.color(tinted), q.uv)
	end
	local p = bake(builder.mesh, Enum.CollisionFidelity.Box)
	p.Name = "CropChunk"
	local list = table.create(#clumps)
	for _, c in clumps do
		table.insert(list, string.format("%.1f,%.1f,%.1f", c.x, c.z, c.w))
	end
	p:SetAttribute("Clumps", table.concat(list, ";"))
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.DoubleSided = true
	p.Material = Enum.Material.SmoothPlastic
	p.Color = Color3.new(1, 1, 1)
	p.Size = hi - lo
	p.CFrame = CFrame.new((lo + hi) / 2)
	mark(p, "crops", base)
	p.Parent = cropFolder
	task.wait()
end

local function buildCrops()
	for _, field in FIELDS do
		local kind = CROPS[field.crop]
		if not kind then
			continue
		end
		local r = field.r
		local step = kind.step * CROP_THIN
		local base = hex(kind.color)
		local chunks, order = {}, {}
		local x = r[1] + 2
		while x < r[3] - 2 do
			local z = r[2] + 2
			while z < r[4] - 2 do
				local px = x + (hash(x, z) - 0.5) * step * 0.5
				local pz = z + (hash(z, x) - 0.5) * step * 0.5
				local tone = 0.78 + hash(px, pz, 6) * 0.4
				local level = math.floor(tone * 10 + 0.5) / 10
				local key = `{(x - r[1]) // CROP_TILE},{(z - r[2]) // CROP_TILE}`
				if not chunks[key] then
					chunks[key] = {}
					table.insert(order, key)
				end
				table.insert(chunks[key], {
					x = px,
					z = pz,
					a = hash(px, pz, 3) * 6.28,
					w = kind.w * (0.85 + hash(px, pz, 4) * 0.3) * math.sqrt(CROP_THIN),
					h = kind.h * (0.8 + hash(px, pz, 5) * 0.35),
					color = Color3.new(math.min(1, base.R * level), math.min(1, base.G * level), math.min(1, base.B * level)),
				})
				z += step
			end
			x += step
		end
		for _, key in order do
			buildCropChunk(chunks[key], base)
		end
	end
end

if BUILD_CROPS then
	local ok, err = pcall(buildCrops)
	if not ok then
		warn(`Framework: crops failed: {err}`)
	end
end

county:SetAttribute("Ready", true)
