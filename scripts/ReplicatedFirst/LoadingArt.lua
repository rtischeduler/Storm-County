--!native
-- Pixel art for the loading screen, drawn into RGBA buffers. Pure Luau, no Roblox types.
local Art = {}
local floor, ceil, sqrt, sin, cos, min, max, pi = math.floor, math.ceil, math.sqrt, math.sin, math.cos, math.min, math.max, math.pi

local function canvas(w, h)
	return { w = w, h = h, data = buffer.create(w * h * 4) }
end

local function blend(c, x, y, r, g, b, a)
	if x < 0 or y < 0 or x >= c.w or y >= c.h or a <= 0 then
		return
	end
	local d, i = c.data, (y * c.w + x) * 4
	a = min(a, 1)
	local under = buffer.readu8(d, i + 3) / 255 * (1 - a)
	local out = a + under
	buffer.writeu8(d, i, floor((r * a + buffer.readu8(d, i) * under) / out + 0.5))
	buffer.writeu8(d, i + 1, floor((g * a + buffer.readu8(d, i + 1) * under) / out + 0.5))
	buffer.writeu8(d, i + 2, floor((b * a + buffer.readu8(d, i + 2) * under) / out + 0.5))
	buffer.writeu8(d, i + 3, floor(out * 255 + 0.5))
end

local function noise(x, y)
	local n = sin(x * 12.9898 + y * 78.233) * 43758.5453
	return n - floor(n)
end

-- An anti-aliased line with round ends. color(y) returns r, g, b.
local function line(c, x1, y1, x2, y2, radius, color, alpha)
	local dx, dy = x2 - x1, y2 - y1
	local len = max(dx * dx + dy * dy, 0.0001)
	for y = floor(min(y1, y2) - radius - 1), ceil(max(y1, y2) + radius + 1) do
		local r, g, b = color(y)
		for x = floor(min(x1, x2) - radius - 1), ceil(max(x1, x2) + radius + 1) do
			local t = max(0, min(1, ((x - x1) * dx + (y - y1) * dy) / len))
			local ex, ey = x - x1 - dx * t, y - y1 - dy * t
			blend(c, x, y, r, g, b, min(1, radius + 0.5 - sqrt(ex * ex + ey * ey)) * alpha)
		end
	end
end
local function solid(r, g, b)
	return function()
		return r, g, b
	end
end

-- Letters as strokes on a 4 x 6 grid.
local GLYPHS = {
	S = { { 4, 1, 3, 0, 1, 0, 0, 1, 0, 2, 1, 3, 3, 3, 4, 4, 4, 5, 3, 6, 1, 6, 0, 5 } },
	T = { { 0, 0, 4, 0 }, { 2, 0, 2, 6 } },
	O = { { 1, 0, 3, 0, 4, 1, 4, 5, 3, 6, 1, 6, 0, 5, 0, 1, 1, 0 } },
	R = { { 0, 6, 0, 0, 3, 0, 4, 1, 4, 2, 3, 3, 0, 3 }, { 2, 3, 4, 6 } },
	M = { { 0, 6, 0, 0, 2, 3, 4, 0, 4, 6 } },
	C = { { 4, 1, 3, 0, 1, 0, 0, 1, 0, 5, 1, 6, 3, 6, 4, 5 } },
	H = { { 0, 0, 0, 6 }, { 4, 0, 4, 6 }, { 0, 3, 4, 3 } },
	A = { { 0, 6, 0, 2, 2, 0, 4, 2, 4, 6 }, { 0, 4, 4, 4 } },
	E = { { 4, 0, 0, 0, 0, 6, 4, 6 }, { 0, 3, 3, 3 } },
}

local function word(c, text, cx, top, height, color)
	local unit = height / 6
	local advance = unit * 6
	local left = cx - (advance * #text - unit * 2) / 2 - height * 0.11
	local function pass(radius, paint, ox, oy)
		for n = 1, #text do
			for _, s in GLYPHS[string.sub(text, n, n)] do
				for i = 1, #s - 3, 2 do
					local y1, y2 = top + s[i + 1] * unit, top + s[i + 3] * unit
					-- Sheared forward, as if leaning into the wind.
					local x1 = left + (n - 1) * advance + s[i] * unit + (top + height - y1) * 0.22
					local x2 = left + (n - 1) * advance + s[i + 2] * unit + (top + height - y2) * 0.22
					line(c, x1 + ox, y1 + oy, x2 + ox, y2 + oy, radius, paint, 1)
				end
			end
		end
	end
	pass(unit * 0.8, solid(0, 0, 0), 5, 7)
	pass(unit * 0.8, solid(14, 18, 22), 0, 0)
	pass(unit * 0.48, color, 0, 0)
end

local function tornado(c)
	local top, bottom = 14, 262
	for i = 0, 230 do
		local f = i / 230
		local y = top + (bottom - top) * f
		local width = 10 + 178 * (1 - f) ^ 1.8
		local x = c.w / 2 + sin(f * 5.2) * 26 * f - 8 * f
		local tilt = width * 0.13
		local start = noise(i, 1) * 2 * pi
		local sweep = 1.6 + noise(i, 2) * 3.4
		local shade = 70 + noise(i, 3) * 120
		local px, py
		for k = 0, 22 do
			local a = start + sweep * k / 22
			local qx, qy = x + cos(a) * width, y + sin(a) * tilt
			if px then
				-- The near side of each ring is brighter than the far side.
				local light = shade * (0.65 + 0.35 * sin(a))
				line(c, px, py, qx, qy, 0.7 + noise(i, 4) * 1.6, solid(light, light + 8, light + 12), 0.55 * sin(pi * (k - 0.5) / 22))
			end
			px, py = qx, qy
		end
	end
	for i = 1, 90 do
		local x = c.w / 2 - 10 + (noise(i, 5) - 0.5) * 190
		local y = bottom - noise(i, 6) ^ 2 * 46
		line(c, x, y, x + 3 + noise(i, 7) * 9, y - 1 - noise(i, 8) * 4, 1 + noise(i, 9) * 1.5, solid(150, 122, 88), 0.8)
	end
end

local function road(c)
	local top, bottom = 402, 506
	local function fade(x)
		return min(1, min(x - 10, c.w - 10 - x) / 150)
	end
	for y = top, bottom do
		for x = 0, c.w - 1 do
			local a = fade(x)
			if a > 0 then
				local v = 50 + noise(x, y) * 16
				if y < top + 4 or y > bottom - 4 then
					v = 170 + noise(x, y) * 40
				end
				blend(c, x, y, v, v + 2, v + 5, a)
			end
		end
	end
	for x = 40, c.w - 80, 78 do
		line(c, x, 454, x + 38, 454, 3, solid(232, 176, 46), max(0, fade(x + 19)))
	end
	-- Two tyre tracks swerving from the left, heaviest where the car braked.
	for _, offset in { -15, 19 } do
		for x = 40, 730 do
			local f = (x - 40) / 690
			local y = 458 + offset + sin(f * 9) * 27 * f
			local strength = min(1, f * 2.4) * min(1, (1 - f) * 7) * fade(x)
			for k = -6, 6 do
				local groove = if k % 4 == 0 then 0.35 else 1
				blend(c, x, floor(y + k), 4, 4, 5, strength * groove * (0.65 + noise(x // 3, k + offset) * 0.35))
			end
		end
	end
end

function Art.logo()
	local c = canvas(800, 520)
	tornado(c)
	road(c)
	word(c, "STORM", 400, 168, 92, function(y)
		local f = max(0, min(1, (y - 168) / 92))
		return 255 - 20 * f, 255 - 18 * f, 255 - 10 * f
	end)
	word(c, "CHASERS", 400, 290, 82, function(y)
		local f = max(0, min(1, (y - 290) / 82))
		return 255, 214 - 110 * f, 70 - 45 * f
	end)
	return c
end

local spinner = canvas(160, 160)
-- Gusts circling at their own speeds, each curling inwards with a fading tail.
function Art.wind(t)
	local c = spinner
	buffer.fill(c.data, 0, 0)
	for n = 0, 5 do
		local radius = 28 + (n * 17) % 42
		local head = t * (3.2 + n % 3 * 0.9) + n * 2.4
		local sweep = 2.1 + sin(t * 1.7 + n) * 0.5
		local px, py
		for k = 0, 30 do
			local f = k / 30
			local a = head - sweep * (1 - f)
			local r = radius + sin(f * 5 + t * 4 + n) * 3 - 9 * max(0, f - 0.75) * 4
			local x, y = 80 + cos(a) * r, 80 + sin(a) * r
			if px then
				line(c, px, py, x, y, 0.4 + 2.4 * f, solid(215, 232, 240), f ^ 1.5 * 0.75)
			end
			px, py = x, y
		end
	end
	return c
end

return Art
