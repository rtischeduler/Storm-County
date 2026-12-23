--!native
local SkyMath = {}

local NOISE = 256
local SUN = { -0.8, 0.42, 0.42 }
local HORIZON_BRIGHT = { 0.62, 0.57, 0.33 }
local HORIZON_DARK = { 0.105, 0.15, 0.145 }
local ZENITH = { 0.03, 0.05, 0.05 }
local CLOUD_LIGHT = { 0.3, 0.33, 0.3 }
local CLOUD_DARK = { 0.032, 0.045, 0.044 }
SkyMath.FOG = { 0.186, 0.217, 0.167 }
SkyMath.SUN_WORLD = { -0.8, 0.42, -0.42 }

local floor, sin, sqrt, atan2, max, min, abs = math.floor, math.sin, math.sqrt, math.atan2, math.max, math.min, math.abs

local function clamp01(v)
	return max(0, min(1, v))
end

local function smooth(a, b, v)
	local t = clamp01((v - a) / (b - a))
	return t * t * (3 - 2 * t)
end

local function hash(x, y, seed)
	local s = sin(x * 127.1 + y * 311.7 + seed * 74.7) * 43758.5453
	return s - floor(s)
end

local function tileNoise(x, y, period, seed)
	local xi, yi = floor(x), floor(y)
	local fx, fy = x - xi, y - yi
	local ux = fx * fx * fx * (fx * (fx * 6 - 15) + 10)
	local uy = fy * fy * fy * (fy * (fy * 6 - 15) + 10)
	local x0, x1 = xi % period, (xi + 1) % period
	local y0, y1 = yi % period, (yi + 1) % period
	local a, b = hash(x0, y0, seed), hash(x1, y0, seed)
	local c, d = hash(x0, y1, seed), hash(x1, y1, seed)
	local top = a + (b - a) * ux
	return top + (c + (d - c) * ux - top) * uy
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

local red, green

function SkyMath.prepare(pause)
	if red then
		return
	end
	local r, g = table.create(NOISE * NOISE, 0), table.create(NOISE * NOISE, 0)
	for y = 0, NOISE - 1 do
		for x = 0, NOISE - 1 do
			local u, v = x / NOISE, y / NOISE
			local at = y * NOISE + x + 1
			local broad = tileFbm(u, v, 4, 5, 1)
			local billow = tileFbm(u, v, 5, 4, 3)
			r[at] = floor(clamp01((broad - 0.5) * 1.7 + 0.5) * 255) / 255
			g[at] = floor(max(0, 1 - abs(billow * 2 - 1) * 1.6) * 255) / 255
		end
		if pause then
			pause()
		end
	end
	red, green = r, g
end

local function sample(channel, u, v)
	local x, y = u * NOISE - 0.5, v * NOISE - 0.5
	local xi, yi = floor(x), floor(y)
	local fx, fy = x - xi, y - yi
	local x0, x1 = xi % NOISE, (xi + 1) % NOISE
	local y0, y1 = (yi % NOISE) * NOISE, ((yi + 1) % NOISE) * NOISE
	local top = channel[y0 + x0 + 1] * (1 - fx) + channel[y0 + x1 + 1] * fx
	local bottom = channel[y1 + x0 + 1] * (1 - fx) + channel[y1 + x1 + 1] * fx
	return top * (1 - fy) + bottom * fy
end

local function aces(r, g, b)
	local ir = 0.59719 * r + 0.35458 * g + 0.04823 * b
	local ig = 0.07600 * r + 0.90834 * g + 0.01566 * b
	local ib = 0.02840 * r + 0.13383 * g + 0.83777 * b
	local function fit(v)
		return (v * (v + 0.0245786) - 0.000090537) / (v * (0.983729 * v + 0.4329510) + 0.238081)
	end
	ir, ig, ib = fit(ir), fit(ig), fit(ib)
	return 1.60475 * ir - 0.53108 * ig - 0.07367 * ib,
		-0.10208 * ir + 1.10813 * ig - 0.00605 * ib,
		-0.00327 * ir - 0.07276 * ig + 1.07602 * ib
end

function SkyMath.grade(r, g, b)
	r, g, b = aces(r * 1.5, g * 1.5, b * 1.5)
	local function tone(v)
		v = clamp01(v) ^ (1 / 2.2)
		return v + (v * v * (3 - 2 * v) - v) * 0.22
	end
	r, g, b = tone(r), tone(g), tone(b)
	local luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
	return clamp01(luma + (r - luma) * 1.08), clamp01(luma + (g - luma) * 1.08), clamp01(luma + (b - luma) * 1.08)
end

function SkyMath.color(x, y, z)
	local length = sqrt(x * x + y * y + z * z)
	x, y, z = x / length, y / length, -z / length
	local flat = sqrt((x + 1e-5) ^ 2 + (z + 1e-5) ^ 2)
	local ax, az = (x + 1e-5) / flat, (z + 1e-5) / flat
	local sunFlat = sqrt(SUN[1] ^ 2 + SUN[3] ^ 2)
	local toSun = (ax * SUN[1] + az * SUN[3]) / sunFlat * 0.5 + 0.5
	local slot = 0.16 + 0.84 * toSun * toSun
	local ang = atan2(az, ax) * 0.1591549
	local n = sample(red, ang * 4, y * 1.6)
	local n2 = sample(green, ang * 9, y * 4.2 + 0.3)
	local base = n * 0.65 + n2 * 0.35
	local lift = clamp01(y * 5.2 + (base - 0.5) * 0.42)
	local cover = smooth(0.16, 0.62, lift)
	local high = smooth(0.35, 0.9, y)
	local shaft = sample(red, ang * 5 + y * 0.12, y * 0.05) * sample(red, ang * 2 + 0.4, 0.7)
	local dark = 0.8 * smooth(0.1, 0.62, shaft) * (1 - smooth(0.02, 0.26, y)) * (1 - 0.75 * slot)
	local above = smooth(-0.01, 0.085, y)
	local out = table.create(3, 0)
	for i = 1, 3 do
		local low = HORIZON_DARK[i] + (HORIZON_BRIGHT[i] - HORIZON_DARK[i]) * slot
		local cloud = CLOUD_DARK[i] * 2.2 + (CLOUD_LIGHT[i] * 0.85 - CLOUD_DARK[i] * 2.2) * base * base
		local c = low + (cloud * (0.55 + 0.6 * slot) - low) * cover
		c += (ZENITH[i] - c) * high
		c += (HORIZON_DARK[i] * 0.75 - c) * dark
		out[i] = SkyMath.FOG[i] + (c - SkyMath.FOG[i]) * above
	end
	return SkyMath.grade(out[1], out[2], out[3])
end

SkyMath.FACES = {
	SkyboxFrontContent = function(c, r)
		return c, -r, -1
	end,
	SkyboxBackContent = function(c, r)
		return -c, -r, 1
	end,
	SkyboxLeftContent = function(c, r)
		return 1, -r, c
	end,
	SkyboxRightContent = function(c, r)
		return -1, -r, -c
	end,
	SkyboxUpContent = function(c, r)
		return -r, 1, -c
	end,
	SkyboxDownContent = function(c, r)
		return r, -1, -c
	end,
}

return SkyMath
