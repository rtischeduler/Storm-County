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

local function field(s, px, py, pz)
	local h = clamp(py / s.height, 0, 1)
	local cx, cz = M.axis(s, h)
	local qx, qz = px - cx, pz - cz
	local r = sqrt(qx * qx + qz * qz)
	local R = M.radius(s, h)
	local a = atan2(qz, qx) * 0.1591549
	local v = py / max(s.baseR + s.topR, 3)
	local spin, time = s.spin, s.time
	local n1 = bilinear(RED[1], SIZE, a - spin, v * 0.9 + a - time * 0.05)
	local n2 = bilinear(RED[1], SIZE, a * 2 - spin * 2.3, v * 2.6 + a * 3 - time * 0.12)
	local n3 = bilinear(ALPHA[1], SIZE, a - spin * 1.25 + 0.3, v * 1.7 + a * 3 - time * 0.2)
	local n = clamp((n1 * 0.4 + n2 * 0.35 + n3 * 0.25 - 0.5) * 1.55 + 0.5, 0, 1)
	local edge = R * (0.55 + 0.7 * n)
	local d = 1 - smooth(edge * 0.7, edge, r)
	d += 0.2 * (1 - smooth(R * 0.85, R * 1.75, r)) * smooth(0.52, 0.8, n2 * 0.55 + n3 * 0.45)
	d *= 1 - 0.45 * (1 - smooth(0, 0.1, h)) * (1 - s.growth)
	local hd = py / s.dustH
	local ring = r / s.dustR
	local nd = bilinear(RED[1], SIZE, a * 2 - spin * 1.6 + ring * 0.5, hd * 0.3 + ring * 0.6 - time * 0.16)
	local nf = bilinear(ALPHA[1], SIZE, a - spin * 1.2 + ring * 0.3, hd * 0.35 + ring * 0.5 - time * 0.2)
	local nm = clamp((nd * 0.6 + nf * 0.4 - 0.5) * 1.6 + 0.5, 0, 1)
	local rd = s.dustR * (0.6 + 0.3 * hd) * (0.5 + 0.9 * nm)
	local dust = (1 - smooth(rd * 0.3, rd, r)) * exp(-hd * hd * (1.1 + 1.4 * ring)) * (0.12 + 1.5 * nm * nm)
	local inv = 1 / max(r, 0.001)
	return d, dust, n, r / max(R, 0.1), qx * inv, qz * inv
end

-- One ray. d must be a unit vector. Returns premultiplied linear r, g, b and alpha.
function M.march(s, ex, ey, ez, dx, dy, dz, reach, jitter)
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
	local ty0, ty1 = -ey / dy, (s.height - ey) / dy
	t0, t1 = max(t0, min(ty0, ty1)), min(t1, max(ty0, ty1))
	if t1 <= t0 then
		return 0, 0, 0, 0
	end
	local g = s.growth
	local t, trans, inside, first = t0, 1, false, -1
	local cr, cg, cb = 0, 0, 0
	local lr, lg, lb = 0.36 - 0.16 * g, 0.385 - 0.185 * g, 0.35 - 0.17 * g
	local kr, kg, kb = 0.06 - 0.04 * g, 0.072 - 0.047 * g, 0.066 - 0.042 * g
	local stepShare = 3.9 / M.STEPS
	for i = 0, M.MAX_STEPS - 1 do
		if i >= M.STEPS then
			break
		end
		local px, py, pz = ex + dx * t, ey + dy * t, ez + dz * t
		local h = clamp(py / s.height, 0, 1)
		local R = M.radius(s, h)
		local outer = max(R * 1.5, py < s.dustH * 2 and s.dustR * 1.35 or 0)
		local ax, az = M.axis(s, h)
		local r = sqrt((px - ax) ^ 2 + (pz - az) ^ 2)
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
			local d, dust, n, rel, nx, nz = field(s, px, py, pz)
			local topFade = 1 - smooth(0.86, 1, h)
			local sigma = d * s.density * 6.5 / max(R, 1.5) * (0.35 + 0.65 * topFade)
				+ dust * (2.6 + g) / max(s.dustR * 0.45, 2)
			if sigma > 0.0005 then
				local a = 1 - exp(-sigma * step)
				local lam = (nx * SX + nz * SZ) * 0.5 + 0.5
				local rim = clamp(rel, 0, 1.2)
				local lum = (0.12 + 0.88 * lam * lam) * (0.16 + 1.25 * n) * (0.62 + 0.38 * rim)
				local m = clamp(lum * 1.25, 0, 1)
				local warm = lam * lam * lam * rim * n
				local fade = 0.6 + 0.4 * topFade
				local r1 = (kr + (lr - kr) * m + 0.36 * warm) * fade
				local g1 = (kg + (lg - kg) * m + 0.27 * warm) * fade
				local b1 = (kb + (lb - kb) * m + 0.13 * warm) * fade
				local dirt = clamp(dust * (2.6 + g) / max(d * s.density * 3 + dust, 0.001), 0, 1)
				dirt = min(max(dirt, (0.25 + 0.5 * g) * exp(-h * (7 - 3.5 * g))), 0.92)
				local du = 0.3 + lum + 0.25 * n
				r1 += (0.25 * du - r1) * dirt
				g1 += (0.195 * du - g1) * dirt
				b1 += (0.125 * du - b1) * dirt
				cr += r1 * a * trans
				cg += g1 * a * trans
				cb += b1 * a * trans
				trans *= 1 - a
				if first < 0 then
					first = t
				end
				if trans < 0.03 then
					trans = 0
					break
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

function M.reach(s)
	return max(s.topR + s.flareR, s.baseR, s.dustR * 0.9) * 1.5 + sqrt(s.leanX ^ 2 + s.leanZ ^ 2) * 0.5 + s.wobble * 1.2
end

return M
