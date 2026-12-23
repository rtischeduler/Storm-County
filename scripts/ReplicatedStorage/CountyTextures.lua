--!native
local Textures = {}

local FIELDS = {
	{ -318, -318, -205, -70, "corn", 1 }, { -108, -318, -14, -196, "wheat", 0 }, { -108, -150, -14, -14, "pasture", 0 },
	{ 14, -318, 318, -214, "wheat", 0 }, { -318, 14, -232, 120, "soy", 1 }, { -186, 14, -20, 78, "wheat", 0 },
	{ -318, 226, -150, 318, "corn", 0 }, { -140, 250, -24, 318, "plowed", 1 }, { 24, 14, 170, 78, "soy", 1 },
	{ 40, 276, 318, 318, "plowed", 0 }, { -318, -62, -205, -14, "plowed", 0 }, { 24, -84, 318, -14, "pasture", 0 },
}

local YARDS = {
	{ -196, -186, -116, -104, "lawn" }, { -172, -172, -126, -124, "dirt" }, { -232, 128, -156, 206, "lawn" }, { -222, 140, -176, 186, "dirt" },
	{ 14, -206, 254, -94, "lawn" }, { 140, 92, 312, 270, "gravel" }, { -136, 84, 136, 240, "lawn" }, { 8, 8, 44, 40, "gravel" },
}

local CROPS = {
	corn = { "#4f6330", "#3c4d26", 1.5 }, wheat = { "#a3884a", "#8d7440", 2.2 }, soy = { "#51662f", "#6a6b3c", 2 },
	plowed = { "#5b4a38", "#4b3c2d", 1.8 }, pasture = { "#6d7042", "#63693d", 9 },
}
local TONES = { gravel = "#77736a", dirt = "#6f5d45", lawn = "#606c3c" }

local function rgb(hex)
	return tonumber(string.sub(hex, 2, 3), 16), tonumber(string.sub(hex, 4, 5), 16), tonumber(string.sub(hex, 6, 7), 16)
end

local function hash(x, y, seed)
	local s = math.sin(x * 127.1 + y * 311.7 + (seed or 0) * 74.7) * 43758.5453
	return s - math.floor(s)
end

local function tileNoise(x, y, period, seed)
	local xi, yi = math.floor(x), math.floor(y)
	local fx, fy = x - xi, y - yi
	local ux = fx * fx * fx * (fx * (fx * 6 - 15) + 10)
	local uy = fy * fy * fy * (fy * (fy * 6 - 15) + 10)
	local x0, x1 = xi % period, (xi + 1) % period
	local y0, y1 = yi % period, (yi + 1) % period
	local a, b = hash(x0, y0, seed), hash(x0, y1, seed)
	local top = a + (hash(x1, y0, seed) - a) * ux
	local bottom = b + (hash(x1, y1, seed) - b) * ux
	return top + (bottom - top) * uy
end

local function tileFbm(u, v, period, octaves, seed)
	local sum, amp, total, p = 0, 0.5, 0, period
	for i = 0, octaves - 1 do
		sum += tileNoise(u * p, v * p, p, seed + i * 13) * amp
		total += amp
		amp *= 0.5
		p *= 2
	end
	return sum / total
end

local function put(pixels, i, r, g, b, a)
	buffer.writeu8(pixels, i * 4, math.clamp(math.floor(r), 0, 255))
	buffer.writeu8(pixels, i * 4 + 1, math.clamp(math.floor(g), 0, 255))
	buffer.writeu8(pixels, i * 4 + 2, math.clamp(math.floor(b), 0, 255))
	buffer.writeu8(pixels, i * 4 + 3, a or 255)
end

function Textures.solid(r, g, b)
	local pixels = buffer.create(64)
	for i = 0, 15 do
		put(pixels, i, r, g, b)
	end
	return { pixels = pixels, width = 4, height = 4 }
end

local function tile(size, strength, pixel, pause)
	local heights = table.create(size * size, 0)
	local color = buffer.create(size * size * 4)
	for y = 0, size - 1 do
		for x = 0, size - 1 do
			local h, r, g, b = pixel(x / size, y / size)
			heights[y * size + x + 1] = h
			put(color, y * size + x, r * 255, g * 255, b * 255)
		end
		if pause and y % 16 == 0 then
			pause()
		end
	end
	local normal = buffer.create(size * size * 4)
	local function at(x, y)
		return heights[(y % size) * size + (x % size) + 1]
	end
	for y = 0, size - 1 do
		for x = 0, size - 1 do
			local dx = (at(x - 1, y) - at(x + 1, y)) * strength
			local dy = (at(x, y - 1) - at(x, y + 1)) * strength
			local l = math.sqrt(dx * dx + dy * dy + 1)
			put(normal, y * size + x, dx / l * 127 + 128, -dy / l * 127 + 128, 1 / l * 127 + 128)
		end
	end
	return { pixels = color, width = size, height = size }, { pixels = normal, width = size, height = size }
end

function Textures.siding(pause)
	return tile(256, 3, function(u, v)
		local f = (v * 8) % 1
		local grain = tileFbm(u, v * 4, 8, 3, 2)
		local stain = tileFbm(u * 2, v, 3, 3, 8)
		local c = (f < 0.1 and 0.62 or 0.93) - grain * 0.06 - stain * 0.1
		return f * 0.9 + grain * 0.06, c, c, c
	end, pause)
end

function Textures.shingle(pause)
	return tile(256, 3, function(u, v)
		local row = math.floor(v * 8)
		local shifted = u * 6 + (row % 2) * 0.5
		local col = math.floor(shifted) % 6
		local fx, fy = shifted % 1, (v * 8) % 1
		local tone = 0.62 + hash(col, row, 4) * 0.3
		local gap = (fx < 0.05 or fy < 0.1) and 0.55 or 1
		local c = tone * gap - tileNoise(u * 128, v * 128, 128, 3) * 0.12
		return fy * 0.8 * gap + tileNoise(u * 64, v * 64, 64, 0) * 0.15, c, c, c
	end, pause)
end

function Textures.metal(pause)
	return tile(256, 5, function(u, v)
		local wave = math.sin(u * math.pi * 2 * 8) * 0.5 + 0.5
		local streak = tileFbm(u * 4, v * 0.5, 8, 3, 6)
		local seam = v % 0.5 < 0.012 and 0.6 or 1
		local worn = math.max(0, streak - 0.56) * 1.5
		return wave, (0.9 - worn * 0.25) * seam, (0.9 - worn * 0.6) * seam, (0.9 - worn * 0.85) * seam
	end, pause)
end

function Textures.concrete(pause)
	return tile(256, 1.2, function(u, v)
		local n = tileFbm(u, v, 6, 5, 11)
		local c = (0.72 + n * 0.28) * ((u < 0.008 or v < 0.008) and 0.75 or 1)
		return n, c, c, c
	end, pause)
end

function Textures.window(lit)
	local size = 64
	local pixels = buffer.create(size * size * 4)
	local mask = buffer.create(size * size * 4)
	for y = 0, size - 1 do
		for x = 0, size - 1 do
			local u, v = (x + 0.5) / size, (y + 0.5) / size
			local frame = u < 0.1 or u > 0.9 or v < 0.1 or v > 0.9 or math.abs(u - 0.5) < 0.035 or math.abs(v - 0.5) < 0.035
			local curtain = math.abs(u - 0.5) > 0.28
			local r, g, b
			if frame then
				r, g, b = 214, 212, 204
			elseif lit then
				if curtain then
					r, g, b = 235, 170, 92
				else
					r, g, b = 255, 208, 130
				end
			elseif curtain then
				r, g, b = 62, 72, 76
			else
				r, g, b = 26, 34, 38
			end
			put(pixels, y * size + x, r, g, b)
			local glow = 0.299 * r + 0.587 * g + 0.114 * b
			put(mask, y * size + x, glow, glow, glow)
		end
	end
	return { pixels = pixels, width = size, height = size }, { pixels = mask, width = size, height = size }
end

function Textures.scaled(image, factor)
	local out = buffer.create(buffer.len(image.pixels))
	for i = 0, image.width * image.height - 1 do
		put(out, i, buffer.readu8(image.pixels, i * 4) * factor, buffer.readu8(image.pixels, i * 4 + 1) * factor, buffer.readu8(image.pixels, i * 4 + 2) * factor)
	end
	return { pixels = out, width = image.width, height = image.height }
end

local function canvas(width, height)
	local data = buffer.create(width * height * 4)
	local self = { pixels = data, width = width, height = height }
	function self.blend(x, y, r, g, b, a)
		if a <= 0 or x < 0 or y < 0 or x >= width or y >= height then
			return
		end
		local o = (y * width + x) * 4
		local under = buffer.readu8(data, o + 3) / 255 * (1 - a)
		local total = a + under
		buffer.writeu8(data, o, math.floor((r * a + buffer.readu8(data, o) * under) / total + 0.5))
		buffer.writeu8(data, o + 1, math.floor((g * a + buffer.readu8(data, o + 1) * under) / total + 0.5))
		buffer.writeu8(data, o + 2, math.floor((b * a + buffer.readu8(data, o + 2) * under) / total + 0.5))
		buffer.writeu8(data, o + 3, math.floor(total * 255 + 0.5))
	end
	function self.rect(x, y, w, h, r, g, b, a)
		for py = math.max(0, math.floor(y)), math.min(height - 1, math.ceil(y + h) - 1) do
			local cy = math.min(py + 1, y + h) - math.max(py, y)
			for px = math.max(0, math.floor(x)), math.min(width - 1, math.ceil(x + w) - 1) do
				local cx = math.min(px + 1, x + w) - math.max(px, x)
				self.blend(px, py, r, g, b, a * cx * cy)
			end
		end
	end
	function self.shape(x0, y0, x1, y1, r, g, b, a, inside)
		for py = math.max(0, math.floor(y0)), math.min(height - 1, math.ceil(y1)) do
			for px = math.max(0, math.floor(x0)), math.min(width - 1, math.ceil(x1)) do
				local hits = 0
				for sy = 0, 2 do
					for sx = 0, 2 do
						if inside(px + (sx + 0.5) / 3, py + (sy + 0.5) / 3) then
							hits += 1
						end
					end
				end
				if hits > 0 then
					self.blend(px, py, r, g, b, a * hits / 9)
				end
			end
		end
	end
	function self.stroke(points, lineWidth, r, g, b, a)
		for i = 1, #points - 1 do
			local ax, ay = points[i][1], points[i][2]
			local dx, dy = points[i + 1][1] - ax, points[i + 1][2] - ay
			local len = math.sqrt(dx * dx + dy * dy)
			if len > 0 then
				local half = lineWidth / 2
				self.shape(math.min(ax, ax + dx) - half, math.min(ay, ay + dy) - half, math.max(ax, ax + dx) + half, math.max(ay, ay + dy) + half, r, g, b, a, function(px, py)
					local along = ((px - ax) * dx + (py - ay) * dy) / len
					local across = ((py - ay) * dx - (px - ax) * dy) / len
					return along >= 0 and along <= len and math.abs(across) <= half
				end)
			end
		end
	end
	function self.ellipse(cx, cy, rx, ry, turn, r, g, b)
		local cos, sin = math.cos(turn), math.sin(turn)
		local reach = math.max(rx, ry)
		self.shape(cx - reach, cy - reach, cx + reach, cy + reach, r, g, b, 1, function(px, py)
			local dx, dy = px - cx, py - cy
			local u = (dx * cos + dy * sin) / rx
			local v = (dy * cos - dx * sin) / ry
			return u * u + v * v <= 1
		end)
	end
	function self.polygon(points, r, g, b)
		local lx, ly, hx, hy = math.huge, math.huge, -math.huge, -math.huge
		for _, p in points do
			lx, ly, hx, hy = math.min(lx, p[1]), math.min(ly, p[2]), math.max(hx, p[1]), math.max(hy, p[2])
		end
		self.shape(lx, ly, hx, hy, r, g, b, 1, function(px, py)
			local inside = false
			local j = #points
			for i = 1, #points do
				local a, c = points[i], points[j]
				if (a[2] > py) ~= (c[2] > py) and px < (c[1] - a[1]) * (py - a[2]) / (c[2] - a[2]) + a[1] then
					inside = not inside
				end
				j = i
			end
			return inside
		end)
	end
	return self
end

local function random(seed)
	return function()
		seed = (seed * 16807) % 2147483647
		return seed / 2147483647
	end
end

function Textures.road(kind, mud, pause)
	local w, h = 256, 512
	local g = canvas(w, h)
	local rnd = random(11)
	local dirt = kind == "dirt"
	local r0, g0, b0 = rgb(dirt and "#6b5842" or "#3a3b3c")
	g.rect(0, 0, w, h, r0, g0, b0, 1)
	for _ = 1, 9000 do
		local v = dirt and 70 + rnd() * 50 or 44 + rnd() * 36
		local r, gg, b = v, v, v
		if dirt then
			r, gg, b = v + 30, v + 10, v - 14
		end
		local x = rnd() * w
		local y = rnd() * h
		g.rect(x, y, 2, 2, r, gg, b, dirt and 0.35 or 0.5)
	end
	local tr, tg, tb = rgb(dirt and "#3c2f22" or "#1d1e1f")
	for _, u in { 0.22, 0.36, 0.64, 0.78 } do
		g.rect(u * w - 9, 0, 18, h, tr, tg, tb, 0.28)
	end
	if not dirt then
		for _ = 1, 7 do
			local x = rnd() * w
			local y = rnd() * h
			local points = { { x, y } }
			for _ = 1, 6 do
				x += (rnd() - 0.5) * 34
				y += rnd() * 16
				table.insert(points, { x, y })
			end
			g.stroke(points, 1, 20, 20, 20, 0.8)
		end
		if kind == "highway" then
			g.rect(w / 2 - 7, 0, 4, h, 201, 162, 58, 1)
			g.rect(w / 2 + 3, 0, 4, h * 0.5, 201, 162, 58, 1)
			g.rect(12, 0, 4, h, 201, 200, 192, 1)
			g.rect(w - 16, 0, 4, h, 201, 200, 192, 1)
		else
			g.rect(w / 2 - 2, 0, 4, h * 0.4, 201, 162, 58, 1)
		end
	else
		for _ = 1, 900 do
			local x = w / 2 + (rnd() - 0.5) * 46
			local y = rnd() * h
			g.rect(x, y, 3, 5, 96, 104, 58, 0.5)
		end
		for _ = 1, 1400 do
			local x = rnd() < 0.5 and rnd() * 22 or w - rnd() * 22
			local y = rnd() * h
			g.rect(x, y, 4, 6, 96, 104, 58, 0.5)
		end
	end
	if pause then
		pause()
	end
	local level = dirt and 0.5 or 0.12
	local normal = buffer.create(w * h * 4)
	for y = 0, h - 1 do
		local my = (y * 3 * mud.height // h) % mud.height
		for x = 0, w - 1 do
			local mx = (x * 2 * mud.width // w) % mud.width
			local o = (my * mud.width + mx) * 4
			put(normal, y * w + x, (buffer.readu8(mud.pixels, o) - 128) * level + 128, (buffer.readu8(mud.pixels, o + 1) - 128) * level + 128, buffer.readu8(mud.pixels, o + 2))
		end
	end
	return g, { pixels = normal, width = w, height = h }
end

function Textures.crop(pause)
	local w = 256
	local g = canvas(w * 2, 256)
	local rnd = random(5)
	local function curve(points, x0, y0, cx, cy, x1, y1)
		for i = 1, 8 do
			local t = i / 8
			local s = 1 - t
			table.insert(points, { s * s * x0 + 2 * s * t * cx + t * t * x1, s * s * y0 + 2 * s * t * cy + t * t * y1 })
		end
	end
	for _ = 1, 46 do
		local x = 8 + rnd() * (w - 16)
		local h = 120 + rnd() * 120
		local v = 130 + rnd() * 110
		g.stroke({ { x, 256 }, { x + (rnd() - 0.5) * 18, 256 - h } }, 3, v, v, v * 0.92, 1)
		for k = 0, 3 do
			local y = 256 - h * (0.25 + k * 0.2)
			local dir = rnd() > 0.5 and 1 or -1
			local reach = dir * (26 + rnd() * 12)
			local points = { { x, y } }
			curve(points, x, y, x + dir * 14, y - 22, x + reach, y + 6)
			curve(points, x + reach, y + 6, x + dir * 12, y - 10, x, y + 6)
			g.polygon(points, v, v, v * 0.92)
		end
		g.ellipse(x, 256 - h, 4, 13, 0, v, v, v * 0.92)
		if pause then
			pause()
		end
	end
	for _ = 1, 90 do
		local v = 110 + rnd() * 130
		local x = w + 34 + rnd() * (w - 68)
		local y = 34 + rnd() * 188
		g.ellipse(x, y, 26, 5.5, rnd() * 6.283, v, v, v * 0.92)
	end
	local gain = { 1.5 ^ (1 / 2.2), 1.45 ^ (1 / 2.2), 1.35 ^ (1 / 2.2) }
	for i = 0, w * 2 * 256 - 1 do
		local o = i * 4
		local alpha = buffer.readu8(g.pixels, o + 3)
		local base = alpha == 0 and 190 or nil
		put(g.pixels, i, (base or buffer.readu8(g.pixels, o)) * gain[1], (base or buffer.readu8(g.pixels, o + 1)) * gain[2], (base or buffer.readu8(g.pixels, o + 2)) * gain[3], alpha >= 0.4 * 255 and 255 or 0)
	end
	return g
end

local function paint(g, size, px, ox, oy, structures)
	local k = px / size
	local function X(x)
		return (x + size / 2) * k - ox
	end
	local function Y(z)
		return (size / 2 - z) * k - oy
	end
	local function fill(x0, z0, x1, z1, color)
		local r, gg, b = rgb(color)
		g.rect(X(x0), Y(z1), (x1 - x0) * k, (z1 - z0) * k, r, gg, b, 1)
	end
	local function blot(x, z, radius, color, alpha)
		local cx, cy, rr = X(x), Y(z), radius * k
		if cx + rr < 0 or cy + rr < 0 or cx - rr >= g.width or cy - rr >= g.height then
			return
		end
		local r, gg, b = rgb(color)
		for py = math.max(0, math.floor(cy - rr)), math.min(g.height - 1, math.ceil(cy + rr)) do
			for qx = math.max(0, math.floor(cx - rr)), math.min(g.width - 1, math.ceil(cx + rr)) do
				local d = math.sqrt((qx + 0.5 - cx) ^ 2 + (py + 0.5 - cy) ^ 2)
				if d < rr then
					g.blend(qx, py, r, gg, b, alpha * (1 - d / rr))
				end
			end
		end
	end
	local function field(x0, z0, x1, z1, crop, angle)
		if X(x1) < 0 or X(x0) >= g.width or Y(z0) < 0 or Y(z1) >= g.height then
			return
		end
		local a, b, step = table.unpack(CROPS[crop])
		fill(x0, z0, x1, z1, a)
		local w = math.max(1, step * k * 0.45)
		local r, gg, bb = rgb(b)
		if step * k > 1.5 then
			if angle ~= 0 then
				local x = x0
				while x < x1 do
					g.rect(X(x), Y(z1), w, (z1 - z0) * k, r, gg, bb, 1)
					x += step
				end
			else
				local z = z0
				while z < z1 do
					g.rect(X(x0), Y(z), (x1 - x0) * k, w, r, gg, bb, 1)
					z += step
				end
			end
		end
		for n = 0, 25 do
			local x = x0 + hash(n, x0) * (x1 - x0)
			local z = z0 + hash(n, z0, 2) * (z1 - z0)
			blot(x, z, 4 + hash(n, x1) * 14, hash(n, 5) > 0.5 and "#46502a" or "#a89a5e", 0.22)
		end
	end

	local br, bg, bb = rgb("#6a6d42")
	g.rect(0, 0, g.width, g.height, br, bg, bb, 1)
	local list = { "corn", "wheat", "soy", "plowed", "pasture", "wheat" }
	for i = -10, 9 do
		for j = -10, 9 do
			local x0, z0, x1, z1 = i * 160 + 8, j * 160 + 8, (i + 1) * 160 - 8, (j + 1) * 160 - 8
			if x1 > -330 and x0 < 330 and z1 > -330 and z0 < 330 then
				continue
			end
			field(x0, z0, x1, z1, list[math.floor(hash(i, j, 9) * 6) + 1], hash(j, i, 4) > 0.5 and 1 or 0)
		end
	end
	for _, f in FIELDS do
		field(table.unpack(f))
	end
	for _, y in YARDS do
		local x0, z0, x1, z1, tone = table.unpack(y)
		fill(x0, z0, x1, z1, TONES[tone])
		for n = 0, 89 do
			local color = if tone == "lawn" then (n % 2 == 1 and "#55672f" or "#768246") else (n % 2 == 1 and "#5c564b" or "#89826f")
			blot(x0 + hash(n, x0) * (x1 - x0), z0 + hash(n, z0, 3) * (z1 - z0), 2 + hash(n, 8) * 9, color, 0.5)
		end
	end
	for _, s in structures do
		if s.kind == "building" then
			blot(s.x, s.z, s.radius * 1.5, "#6e614b", 0.5)
		end
		if s.kind == "building" or s.kind == "vehicle" then
			blot(s.x, s.z, s.radius * 1.15, "#1b1b16", s.kind == "building" and 0.75 or 0.5)
		elseif s.kind == "tree" then
			blot(s.x, s.z, s.radius * 1.2, "#232815", 0.5)
		end
	end
end

local NOISE = 128
local noiseMap

local function noise(u, v)
	local x, y = (u % 1) * NOISE, (v % 1) * NOISE
	local x0, y0 = math.floor(x), math.floor(y)
	local tx, ty = x - x0, y - y0
	local x1, y1 = (x0 + 1) % NOISE, (y0 + 1) % NOISE
	local top = noiseMap[y0 * NOISE + x0 + 1] * (1 - tx) + noiseMap[y0 * NOISE + x1 + 1] * tx
	local bottom = noiseMap[y1 * NOISE + x0 + 1] * (1 - tx) + noiseMap[y1 * NOISE + x1 + 1] * tx
	return top * (1 - ty) + bottom * ty
end

function Textures.grassDetail(grass)
	local size = 32
	local small = table.create(size * size, 0)
	local mean = 0
	local step = grass.width // size
	for y = 0, size - 1 do
		for x = 0, size - 1 do
			local sum = 0
			for j = 0, step - 1 do
				for i = 0, step - 1 do
					sum += buffer.readu8(grass.pixels, ((y * step + j) * grass.width + x * step + i) * 4)
				end
			end
			local value = sum / (step * step) / 255
			small[y * size + x + 1] = value
			mean += value / (size * size)
		end
	end
	local out = 256
	local pixels = buffer.create(out * out * 4)
	local half = grass.width // out
	local broad = mean * 0.45
	for y = 0, out - 1 do
		for x = 0, out - 1 do
			local value = buffer.readu8(grass.pixels, (y * half * grass.width + x * half) * 4) / 255
			local ratio = ((0.32 + value * 1.15 + broad) / (0.32 + mean * 1.15 + broad)) ^ (1 / 2.2)
			if ratio < 1 then
				put(pixels, y * out + x, 0, 0, 0, math.floor((1 - ratio) * 255))
			else
				put(pixels, y * out + x, 255, 255, 255, math.floor(math.min(1, (ratio - 1) * 0.67) * 255))
			end
		end
	end
	return { pixels = pixels, width = out, height = out }, { small = small, size = size, mean = mean }
end

function Textures.ground(size, px, tilePx, column, row, structures, grass, pause)
	if not noiseMap then
		noiseMap = table.create(NOISE * NOISE, 0)
		for y = 0, NOISE - 1 do
			for x = 0, NOISE - 1 do
				noiseMap[y * NOISE + x + 1] = math.clamp((tileFbm(x / NOISE, y / NOISE, 4, 5, 1) - 0.5) * 1.7 + 0.5, 0, 1)
			end
			if pause and y % 8 == 0 then
				pause()
			end
		end
	end
	local ox, oy = column * tilePx, row * tilePx
	local g = canvas(tilePx, tilePx)
	paint(g, size, px, ox, oy, structures)
	if pause then
		pause()
	end
	local k = px / size
	local power = 1 / 2.2
	for y = 0, tilePx - 1 do
		local z = size / 2 - (oy + y + 0.5) / k
		for x = 0, tilePx - 1 do
			local wx = (ox + x + 0.5) / k - size / 2
			local gu, gv = wx * 0.047 + 0.3, z * 0.047 + 0.7
			local g2 = grass.small[math.floor(((1 - gv) % 1) * grass.size) * grass.size + math.floor((gu % 1) * grass.size) + 1]
			local broad = (0.32 + grass.mean * 1.15 + g2 * 0.45) * (0.72 + 0.56 * noise(wx * 0.0071, z * 0.0071))
			local cool = noise(wx * 0.0143 + 0.7, z * 0.0143 + 0.2)
			local t = math.clamp((noise(wx * 0.021 + 0.4, z * 0.021 + 0.1) * 0.7 + g2 * 0.3 - 0.6) / 0.18, 0, 1)
			local dry = broad * (1 - 0.22 * t * t * (3 - 2 * t) * 0.7)
			local i = y * tilePx + x
			local o = i * 4
			put(g.pixels, i,
				buffer.readu8(g.pixels, o) * (dry * (1.1 - 0.2 * cool)) ^ power,
				buffer.readu8(g.pixels, o + 1) * dry ^ power,
				buffer.readu8(g.pixels, o + 2) * (dry * (0.86 + 0.06 * cool)) ^ power)
		end
		if pause and y % 32 == 0 then
			pause()
		end
	end
	return g
end

return Textures
