--!native
--!optimize 2
-- Luau port of weather/noise.ts, state.ts, sky-shaders.ts (deck) and funnel-shader.ts.
-- Everything here is in the source game's space: metres, left handed (Roblox z is negated).
-- From oryn-dev/babylonjs-tornado-simulator, MIT License, Copyright (c) 2026 Brombach Technologies GmbH.
local M = {}

local floor, sin, cos, sqrt, atan2, exp, log, max, min, abs, pi =
	math.floor, math.sin, math.cos, math.sqrt, math.atan2, math.exp, math.log, math.max, math.min, math.abs, math.pi

M.STUDS = 1 / 0.28
M.REACH = 1500
M.RINGS, M.AROUND = 56, 96
M.STEPS = 56
M.MAX_STEPS = 96
M.FOG_DENSITY = 0.0012

local sunLength = sqrt(0.8 * 0.8 + 0.42 * 0.42 + 0.42 * 0.42)
local SUNX, SUNZ = -0.8 / sunLength, 0.42 / sunLength
local sunFlat = sqrt(SUNX * SUNX + SUNZ * SUNZ)
local SX, SZ = SUNX / sunFlat, SUNZ / sunFlat

local function clamp(v, a, b)
	return v < a and a or (v > b and b or v)
end
local function smooth(a, b, v)
	local t = clamp((v - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end
M.smooth = smooth

local function hash(x, y, seed)
	local s = sin(x * 127.1 + y * 311.7 + (seed or 0) * 74.7) * 43758.5453
	return s - floor(s)
end
M.hash = hash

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

local function cells(u, v, period)
	local x, y = u * period, v * period
	local best = 2
	for j = -1, 1 do
		for i = -1, 1 do
			local cx, cy = floor(x) + i, floor(y) + j
			local wx, wy = cx % period, cy % period
			local dx, dy = cx + hash(wx, wy, 5) - x, cy + hash(wx, wy, 9) - y
			best = min(best, sqrt(dx * dx + dy * dy))
		end
	end
	return min(1, best)
end

-- Mip chains: R and B for the deck, R and A for the funnel.
local RED, BLUE, ALPHA
local SIZE = 256

local function mips(base)
	local chain = { base }
	local size = SIZE
	for level = 1, 5 do
		local from, half = chain[level], size // 2
		local to = table.create(half * half, 0)
		for y = 0, half - 1 do
			for x = 0, half - 1 do
				local at = y * 2 * size + x * 2 + 1
				to[y * half + x + 1] = (from[at] + from[at + 1] + from[at + size] + from[at + size + 1]) / 4
			end
		end
		chain[level + 1] = to
		size = half
	end
	return chain
end

local function stretch(v)
	return clamp((v - 0.5) * 1.7 + 0.5, 0, 1)
end

-- The march samples noise millions of times, so bilinear filtering is done once, into a 4x finer grid
-- that a ray step can read with a single buffer access.
local FINE = 1024
local fineRed, fineAlpha

function M.prepare(pause)
	if RED then
		return
	end
	local r, b, a = table.create(SIZE * SIZE, 0), table.create(SIZE * SIZE, 0), table.create(SIZE * SIZE, 0)
	for y = 0, SIZE - 1 do
		for x = 0, SIZE - 1 do
			local u, v = x / SIZE, y / SIZE
			local at = y * SIZE + x + 1
			r[at] = floor(stretch(tileFbm(u, v, 4, 5, 1)) * 255) / 255
			b[at] = floor((1 - cells(u, v, 8)) * 255) / 255
			a[at] = floor(stretch(tileFbm(u, v, 16, 3, 7)) * 255) / 255
		end
		if pause then
			pause()
		end
	end
	RED, BLUE, ALPHA = mips(r), mips(b), mips(a)
	M.prepareFunnel(pause)
end

local function bilinear(channel, size, u, v)
	local x, y = u * size - 0.5, v * size - 0.5
	local xi, yi = floor(x), floor(y)
	local fx, fy = x - xi, y - yi
	local x0, x1 = xi % size, (xi + 1) % size
	local y0, y1 = (yi % size) * size, ((yi + 1) % size) * size
	local a, b = channel[y0 + x0 + 1], channel[y0 + x1 + 1]
	local c, d = channel[y1 + x0 + 1], channel[y1 + x1 + 1]
	local top = a + (b - a) * fx
	return top + (c + (d - c) * fx - top) * fy
end

local function trilinear(chain, u, v, lod)
	local level = floor(lod)
	local f = lod - level
	local value = bilinear(chain[level + 1], SIZE // (2 ^ level), u, v)
	if f > 0 then
		value += (bilinear(chain[level + 2], SIZE // (2 ^ (level + 1)), u, v) - value) * f
	end
	return value
end

-- tornado.ts shapeUp with game/tuning.json, for a storm held at one size (the sandbox cone).
function M.shape(growth)
	local height = 48 + (135 - 48) * growth
	-- The source sandbox holds its cone at a radius of 14 m.
	local baseR = growth == 0.55 and 14 or max(1.2, 2.6 + (30 - 2.6) * growth ^ 1.25)
	return {
		x = -184, z = -184, height = height, time = 0, growth = growth, spin = 0,
		baseR = baseR, wide = baseR, topR = 0, power = 1.35, flareR = 0, leanX = 0, leanZ = 0,
		wobble = 0, dustR = 0, dustH = 0, density = 0, vx = 0, vz = 0, turns = 0,
	}
end

function M.update(s, dt, ax, az)
	local g = s.growth
	local speed = 16 + (21 - 16) * g
	local k = 1 - exp(-1.7 * dt)
	s.vx += (ax * speed - s.vx) * k
	s.vz += (az * speed - s.vz) * k
	s.x += s.vx * dt
	s.z += s.vz * dt
	local pulse = 1 + sin(s.time * 1.7) * 0.05 + sin(s.time * 3.1) * 0.03
	local rope, wedge = max(0, 1 - g * 2.6), max(0, (g - 0.55) / 0.45)
	s.time += dt
	s.baseR = max(1.2, s.wide * pulse)
	s.topR = s.baseR * (2.6 - 0.9 * rope - 1.15 * wedge) + s.height * (0.07 * (1 - rope) + 0.02 * rope + 0.04 * wedge)
	s.power = 1.35 - 0.2 * rope - 0.35 * wedge
	s.flareR = s.height * (0.13 + 0.06 * rope)
	s.wobble = s.height * (0.015 + 0.055 * rope) + s.baseR * 0.06
	s.dustR = s.baseR * (3.1 - 1.1 * wedge) + 6
	s.dustH = s.height * (0.11 + 0.12 * g) + 3
	s.density = min(1, 0.55 + 0.5 * g)
	local lean = min(1, dt * 0.9)
	s.leanX += (-s.vx * (0.75 + rope * 0.5) - s.leanX) * lean
	s.leanZ += (-s.vz * (0.75 + rope * 0.5) - s.leanZ) * lean
	s.turns += dt * (0.62 - 0.34 * g)
	s.spin = s.turns % 512
end

function M.radius(s, h)
	local f = smooth(0.7, 1, h)
	return s.baseR + (s.topR - s.baseR) * max(h, 0.0001) ^ s.power + s.flareR * f * f
end

function M.axis(s, h)
	local b = s.wobble * h * (1 - h) * 4
	return s.x + s.leanX * h + sin(h * 4.5 + s.time * 0.9) * b, s.z + s.leanZ * h + sin(h * 3.7 - s.time * 0.7 + 1.3) * b
end

-- The same grade the baked skybox uses (ACES at exposure 1.5, contrast, saturation).
local function fit(v)
	return (v * (v + 0.0245786) - 0.000090537) / (v * (0.983729 * v + 0.4329510) + 0.238081)
end
local function tone(v)
	v = clamp(v, 0, 1) ^ (1 / 2.2)
	return v + (v * v * (3 - 2 * v) - v) * 0.22
end
function M.grade(r, g, b)
	r, g, b = r * 1.5, g * 1.5, b * 1.5
	local ir = fit(0.59719 * r + 0.35458 * g + 0.04823 * b)
	local ig = fit(0.07600 * r + 0.90834 * g + 0.01566 * b)
	local ib = fit(0.02840 * r + 0.13383 * g + 0.83777 * b)
	r = tone(1.60475 * ir - 0.53108 * ig - 0.07367 * ib)
	g = tone(-0.10208 * ir + 1.10813 * ig - 0.00605 * ib)
	b = tone(-0.00327 * ir - 0.07276 * ig + 1.07602 * ib)
	local luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
	return clamp(luma + (r - luma) * 1.08, 0, 1), clamp(luma + (g - luma) * 1.08, 0, 1), clamp(luma + (b - luma) * 1.08, 0, 1)
end

---------------------------------------------------------------- cloud deck

-- shapeX = wall cloud radius: (topR + flareR) * 2.1
function M.deckY(px, pz, shapeX, height, time)
	local r = sqrt(px * px + pz * pz)
	local ca = atan2(pz, px)
	local lobe = sin(ca * 13 - time * 0.5) * 0.018 + sin(ca * 3 + time * 0.25) * 0.06 + sin(ca * 7 + time * 0.4) * 0.03
	local y = 42 * smooth(0, 1, r / (shapeX * 12))
	y -= height * 0.09 * (1 - smooth(0.3, 2.3, r / shapeX + lobe)) + height * 0.03 * exp(-(r / shapeX * 0.45) ^ 2)
	y += (sin(px * 0.085 + time * 0.2) * sin(pz * 0.1 - time * 0.17) + 0.6 * sin(px * 0.21 - time * 0.3) * sin(pz * 0.18 + 1))
		* height * 0.008 * exp(-r / (shapeX * 2.2))
	return y
end

local function cloud(px, pz, r, phase, lod, shapeX, time)
	local a = -(phase * 1.5 + 0.5) * exp(-r / (shapeX * 3.2)) - time * 0.012 - 150 / (r + 220)
	local c, s = cos(a), sin(a)
	local qx, qz = px * c - pz * s, px * s + pz * c
	local big = trilinear(RED, qx / 620, qz / 620, max(lod - 2, 0))
	local l1 = max(lod - 1, 0)
	local puff = trilinear(BLUE, qx / 360 + big * 0.12, qz / 360 + big * 0.12, l1)
	local lump = trilinear(BLUE, qx / 150 + 0.37 + big * 0.2, qz / 150 + 0.37 + big * 0.2, lod)
	return clamp(big * 0.5 + puff * 0.34 + lump * 0.2 + trilinear(RED, qx / 70, qz / 70, lod) * 0.1 - 0.12, 0, 1)
end

local function clouds(px, pz, r, lod, shapeX, time)
	local t = time * 0.11
	local a, b = t % 1, (t + 0.5) % 1
	local one = cloud(px, pz, r, a, lod, shapeX, time)
	local two = cloud(px + 91, pz + 91, r, b, lod, shapeX, time)
	return one + (two - one) * abs(a * 2 - 1)
end

-- p = deck-local position, w = world position, e = eye. Returns linear r, g, b and alpha.
function M.deckColor(px, pz, wx, wy, wz, ex, ey, ez, shapeX, growth, time)
	local r = sqrt(px * px + pz * pz)
	local dx, dz = wx - ex, wz - ez
	local dist = sqrt(dx * dx + dz * dz)
	local lod = clamp(log(max(dist, 1) / 32, 2), 0, 5)
	local n = clouds(px, pz, r, lod, shapeX, time)
	local rim = (wy - ey) / max(dist, 1) + (n - 0.5) * 0.16
	local alpha = (1 - smooth(430, 1150, dist - n * 260)) * smooth(0.02, 0.2, rim)
	local lit = clouds(px + SX * 22, pz + SZ * 22, r, lod, shapeX, time)
	local inv = dist > 1e-6 and 1 / dist or 0
	local toSun = (dx * inv * SX + dz * inv * SZ) * 0.5 + 0.5
	local core = 1 - smooth(0.2, 1, r / shapeX)
	local ang = atan2(pz, px)
	local bands = sin(ang * 2 + log(r + 12) * 5.5 - time * 0.22 + n * 3) * 0.5 + 0.5
	local relief = clamp(0.5 + (n - lit) * 3.2, 0, 1)
	local lum = relief * (0.35 + 0.65 * n) * (1 + (0.65 + 0.5 * bands - 1) * exp(-r / 420))
	local light = 0.55 + 0.75 * toSun
	local cr = 0.032 + (0.3 * light - 0.032) * lum
	local cg = 0.045 + (0.33 * light - 0.045) * lum
	local cb = 0.044 + (0.3 * light - 0.044) * lum
	local edge = exp(-((r - shapeX * 1.75) / (shapeX * 0.5)) ^ 2) * 0.22 * n
	local shade = 1 - (0.5 + 0.25 * growth) * core
	cr, cg, cb = (cr + 0.3 * edge) * shade, (cg + 0.33 * edge) * shade, (cb + 0.3 * edge) * shade
	local far = smooth(140, 720, dist) * 0.85
	local slot = 0.1 + 0.9 * toSun * toSun
	local tint = 0.62 + 0.38 * n
	cr += ((0.105 + (0.62 * 0.8 - 0.105) * slot) * tint - cr) * far
	cg += ((0.15 + (0.57 * 0.8 - 0.15) * slot) * tint - cg) * far
	cb += ((0.145 + (0.33 * 0.8 - 0.145) * slot) * tint - cb) * far
	return cr, cg, cb, alpha
end

---------------------------------------------------------------- funnel

function M.prepareFunnel(pause)
	local function upsample(channel)
		local out = buffer.create(FINE * FINE)
		for y = 0, FINE - 1 do
			for x = 0, FINE - 1 do
				local value = bilinear(channel, SIZE, (x + 0.5) / FINE, (y + 0.5) / FINE)
				buffer.writeu8(out, y * FINE + x, floor(value * 255 + 0.5))
			end
			if pause and y % 16 == 0 then
				pause()
			end
		end
		return out
	end
	fineRed, fineAlpha = upsample(RED[1]), upsample(ALPHA[1])
end

local band, readu8 = bit32.band, buffer.readu8
local function noise(map, u, v)
	return readu8(map, band(floor(v * FINE), FINE - 1) * FINE + band(floor(u * FINE), FINE - 1)) / 255
end

-- Everything that depends only on height, computed once per image instead of twice per step.
local HEIGHTS = 1024
function M.lut(s)
	local l = { R = table.create(HEIGHTS), x = table.create(HEIGHTS), z = table.create(HEIGHTS),
		fade = table.create(HEIGHTS), dirt = table.create(HEIGHTS), low = table.create(HEIGHTS) }
	local g = s.growth
	for i = 1, HEIGHTS do
		local h = (i - 1) / (HEIGHTS - 1)
		l.R[i] = M.radius(s, h)
		l.x[i], l.z[i] = M.axis(s, h)
		l.fade[i] = 1 - smooth(0.86, 1, h)
		l.dirt[i] = (0.25 + 0.5 * g) * exp(-h * (7 - 3.5 * g))
		l.low[i] = 1 - 0.45 * (1 - smooth(0, 0.1, h)) * (1 - g)
	end
	return l
end

-- One ray. d must be a unit vector. Returns premultiplied linear r, g, b and alpha.
function M.march(s, lut, ex, ey, ez, dx, dy, dz, reach, jitter)
	local bx, bz = s.x + s.leanX / 2, s.z + s.leanZ / 2
	local ox, oz = ex - bx, ez - bz
	local A = dx * dx + dz * dz
	local B = ox * dx + oz * dz
	local C = ox * ox + oz * oz - reach * reach
	local disc = B * B - A * C
	if disc <= 0 then
		return 0, 0, 0, 0
	end
	local sq = sqrt(disc)
	local t0, t1 = max((-B - sq) / A, 0), (-B + sq) / A
	local height = s.height
	local ty0, ty1 = -ey / dy, (height - ey) / dy
	t0, t1 = max(t0, min(ty0, ty1)), min(t1, max(ty0, ty1))
	if t1 <= t0 then
		return 0, 0, 0, 0
	end
	local radius, axisX, axisZ, fades, dirts, lows = lut.R, lut.x, lut.z, lut.fade, lut.dirt, lut.low
	local red, alphaMap = fineRed, fineAlpha
	local g, density, dustR, dustH = s.growth, s.density, s.dustR, s.dustH
	local spin, time = s.spin, s.time
	local vScale = 1 / max(s.baseR + s.topR, 3)
	local dustLimit, dustTop, dustReach = dustH * 2, dustH * 2.7, dustR * 1.35
	local dustWeight = (2.6 + g) / max(dustR * 0.45, 2)
	local lr, lg, lb = 0.36 - 0.16 * g, 0.385 - 0.185 * g, 0.35 - 0.17 * g
	local kr, kg, kb = 0.06 - 0.04 * g, 0.072 - 0.047 * g, 0.066 - 0.042 * g
	local stepShare = 3.9 / M.STEPS
	local t, trans, inside, first = t0, 1, false, -1
	local cr, cg, cb = 0, 0, 0
	for _ = 1, M.STEPS do
		local px, py, pz = ex + dx * t, ey + dy * t, ez + dz * t
		local h = py / height
		h = h < 0 and 0 or (h > 1 and 1 or h)
		local k = floor(h * (HEIGHTS - 1) + 1.5)
		local R = radius[k]
		local outer = R * 1.5
		if py < dustLimit and dustReach > outer then
			outer = dustReach
		end
		local qx, qz = px - axisX[k], pz - axisZ[k]
		local r = sqrt(qx * qx + qz * qz)
		local step = max(outer * stepShare, (r - outer) * 0.62)
		if t > t1 then
			break
		end
		if r < outer * 1.1 and not inside then
			inside = true
			t += step * jitter
			continue
		end
		if inside then
			-- Noise is only read where it can change the pixel: near the wall, or inside the dust skirt.
			local wall = r < R * 1.75
			local skirt = py < dustTop and r < dustR * (0.84 + 0.42 * py / dustH)
			if wall or skirt then
				local a = atan2(qz, qx) * 0.1591549
				local dust = 0
				if skirt then
					local hd = py / dustH
					local ring = r / dustR
					local nd = noise(red, a * 2 - spin * 1.6 + ring * 0.5, hd * 0.3 + ring * 0.6 - time * 0.16)
					local nf = noise(alphaMap, a - spin * 1.2 + ring * 0.3, hd * 0.35 + ring * 0.5 - time * 0.2)
					local nm = (nd * 0.6 + nf * 0.4 - 0.5) * 1.6 + 0.5
					nm = nm < 0 and 0 or (nm > 1 and 1 or nm)
					local rd = dustR * (0.6 + 0.3 * hd) * (0.5 + 0.9 * nm)
					if r < rd then
						local m = (rd - r) / (rd * 0.7)
						m = m > 1 and 1 or m
						dust = m * m * (3 - 2 * m) * exp(-hd * hd * (1.1 + 1.4 * ring)) * (0.12 + 1.5 * nm * nm)
					end
				end
				if wall or dust > 0 then
					local v = py * vScale
					local n1 = noise(red, a - spin, v * 0.9 + a - time * 0.05)
					local n2 = noise(red, a * 2 - spin * 2.3, v * 2.6 + a * 3 - time * 0.12)
					local n3 = noise(alphaMap, a - spin * 1.25 + 0.3, v * 1.7 + a * 3 - time * 0.2)
					local n = (n1 * 0.4 + n2 * 0.35 + n3 * 0.25 - 0.5) * 1.55 + 0.5
					n = n < 0 and 0 or (n > 1 and 1 or n)
					local d = 0
					if wall then
						local edge = R * (0.55 + 0.7 * n)
						if r < edge then
							local m = (edge - r) / (edge * 0.3)
							m = m > 1 and 1 or m
							d = m * m * (3 - 2 * m)
						end
						local m = (R * 1.75 - r) / (R * 0.9)
						local w = (n2 * 0.55 + n3 * 0.45 - 0.52) / 0.28
						if w > 0 then
							m = m > 1 and 1 or m
							w = w > 1 and 1 or w
							d += 0.2 * m * m * (3 - 2 * m) * w * w * (3 - 2 * w)
						end
						d *= lows[k]
					end
					local topFade = fades[k]
					local sigma = d * density * 6.5 / max(R, 1.5) * (0.35 + 0.65 * topFade) + dust * dustWeight
					if sigma > 0.0005 then
						local alpha = 1 - exp(-sigma * step)
						local inv = 1 / max(r, 0.001)
						local lam = (qx * SX + qz * SZ) * inv * 0.5 + 0.5
						local rim = r / max(R, 0.1)
						rim = rim > 1.2 and 1.2 or rim
						local lum = (0.12 + 0.88 * lam * lam) * (0.16 + 1.25 * n) * (0.62 + 0.38 * rim)
						local m = lum * 1.25
						m = m > 1 and 1 or m
						local warm = lam * lam * lam * rim * n
						local fade = 0.6 + 0.4 * topFade
						local r1 = (kr + (lr - kr) * m + 0.36 * warm) * fade
						local g1 = (kg + (lg - kg) * m + 0.27 * warm) * fade
						local b1 = (kb + (lb - kb) * m + 0.13 * warm) * fade
						local dirt = 0
						if dust > 0 then
							dirt = dust * (2.6 + g) / max(d * density * 3 + dust, 0.001)
							dirt = dirt > 1 and 1 or dirt
						end
						dirt = max(dirt, dirts[k])
						dirt = dirt > 0.92 and 0.92 or dirt
						local du = 0.3 + lum + 0.25 * n
						local weight = alpha * trans
						cr += (r1 + (0.25 * du - r1) * dirt) * weight
						cg += (g1 + (0.195 * du - g1) * dirt) * weight
						cb += (b1 + (0.125 * du - b1) * dirt) * weight
						trans *= 1 - alpha
						if first < 0 then
							first = t
						end
						if trans < 0.03 then
							trans = 0
							break
						end
					end
				end
			end
		end
		t += step
	end
	local alpha = 1 - trans
	if alpha < 0.003 then
		return 0, 0, 0, 0
	end
	local fog = 1 - exp(-(max(first, 0) * M.FOG_DENSITY) ^ 2)
	cr += (0.186 * alpha - cr) * fog
	cg += (0.217 * alpha - cg) * fog
	cb += (0.167 * alpha - cb) * fog
	return cr, cg, cb, alpha
end

-- The grade's tone curve as a table (indexed by square root, so the dark end stays precise).
local TONE = buffer.create(4096 * 4)
for i = 0, 4095 do
	buffer.writef32(TONE, i * 4, tone((i / 4095) ^ 2))
end
local function toned(v)
	if v <= 0 then
		return 0
	end
	return buffer.readf32(TONE, v >= 1 and 16380 or floor(sqrt(v) * 4095 + 0.5) * 4)
end

local function packPixel(r, g, b, a)
	-- r, g, b are premultiplied linear; the image wants graded straight alpha.
	local inv = 1.5 / a
	r, g, b = r * inv, g * inv, b * inv
	local ir = fit(0.59719 * r + 0.35458 * g + 0.04823 * b)
	local ig = fit(0.07600 * r + 0.90834 * g + 0.01566 * b)
	local ib = fit(0.02840 * r + 0.13383 * g + 0.83777 * b)
	r = toned(1.60475 * ir - 0.53108 * ig - 0.07367 * ib)
	g = toned(-0.10208 * ir + 1.10813 * ig - 0.00605 * ib)
	b = toned(-0.00327 * ir - 0.07276 * ig + 1.07602 * ib)
	local luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
	r, g, b = luma + (r - luma) * 1.08, luma + (g - luma) * 1.08, luma + (b - luma) * 1.08
	return floor(clamp(r, 0, 1) * 255 + 0.5) + floor(clamp(g, 0, 1) * 255 + 0.5) * 256
		+ floor(clamp(b, 0, 1) * 255 + 0.5) * 65536 + floor(a * 255 + 0.5) * 16777216
end

local rowR, rowG, rowB, rowA = {}, {}, {}, {}

-- Shades one image row. Every other ray is marched; the ones between are interpolated
-- where their two neighbours already agree, and marched where they do not (edges, detail).
function M.row(job, lut, y, out, offset, clear, pause)
	local s, W, H = job.s, job.w, job.h
	local ex, ey, ez, reach, seed = job.ex, job.ey, job.ez, job.reach, job.seed
	local v = job.v1 - (y + 0.5) / H * (job.v1 - job.v0)
	local ox, oy, oz = job.cx + job.ux * v - ex, job.cy + job.uy * v - ey, job.cz + job.uz * v - ez
	local function trace(x)
		local u = job.u0 + (x + 0.5) / W * (job.u1 - job.u0)
		local dx, dy, dz = ox + job.rx * u, oy + job.ry * u, oz + job.rz * u
		local inv = 1 / sqrt(dx * dx + dy * dy + dz * dz)
		local j = sin((x + 0.5) * 12.9898 + (y + 0.5) * 78.233 + seed) * 43758.5453
		rowR[x], rowG[x], rowB[x], rowA[x] = M.march(s, lut, ex, ey, ez, dx * inv, dy * inv, dz * inv, reach, j - floor(j))
	end
	for x = 0, W - 1, 2 do
		trace(x)
		if pause and x % 16 == 0 then
			pause()
		end
	end
	for x = 1, W - 1, 2 do
		local l, n = x - 1, x + 1
		if n < W and abs(rowA[l] - rowA[n]) < 0.07 and abs(rowR[l] - rowR[n]) + abs(rowG[l] - rowG[n]) + abs(rowB[l] - rowB[n]) < 0.06 then
			rowR[x], rowG[x] = (rowR[l] + rowR[n]) / 2, (rowG[l] + rowG[n]) / 2
			rowB[x], rowA[x] = (rowB[l] + rowB[n]) / 2, (rowA[l] + rowA[n]) / 2
		else
			trace(x)
			if pause and x % 16 == 1 then
				pause()
			end
		end
	end
	for x = 0, W - 1 do
		local a = rowA[x]
		buffer.writeu32(out, offset + x * 4, a > 0.003 and packPixel(rowR[x], rowG[x], rowB[x], a) or clear)
	end
end

function M.reach(s)
	return max(s.topR + s.flareR, s.baseR, s.dustR * 0.9) * 1.5 + sqrt(s.leanX ^ 2 + s.leanZ ^ 2) * 0.5 + s.wobble * 1.2
end

return M
