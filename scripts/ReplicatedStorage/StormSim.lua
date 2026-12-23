-- Port of sim/tornado.ts, damage.ts, debris.ts, guide.ts (MIT, Brombach Technologies GmbH).
-- Pure Luau in the source's space: metres, left handed. No Roblox types.
local Sim = {}
local sin, cos, sqrt, floor, min, max, abs, exp, pi = math.sin, math.cos, math.sqrt, math.floor, math.min, math.max, math.abs, math.exp, math.pi
local random = math.random

local STANDING, LOOSE, ORBIT, THROWN, REST, GONE = 0, 1, 2, 3, 4, 5
Sim.STANDING, Sim.LOOSE, Sim.ORBIT, Sim.THROWN, Sim.REST, Sim.GONE = 0, 1, 2, 3, 4, 5

-- game/tuning.json
local T = {
	run_seconds = 180, move_speed_small = 16, move_speed_big = 21, move_response = 1.7, turn_rate = 0.62,
	radius_small = 2.6, radius_big = 30, height_small = 48, height_big = 135, power_start = 0.85, power_full = 4.4,
	growth_energy = 16000, growth_curve = 0.365, reach = 1.55, tear_rate = 1.3, surge_seconds = 4, surge_power = 1,
	surge_width = 1.45, surge_energy = 170, surge_idle = 0.018, orbit_seconds = 5.5, orbit_speed = 26, throw_force = 1,
	gravity = 14, debris_limit = 700, camera_distance = 54, camera_distance_big = 225, camera_height = 0.36,
	guide_after = 5, guide_pull = 1.25, guide_lean = 0.25, shake = 1,
}
Sim.T = T
Sim.STARS = { 800000, 2300000, 9000000, 18000000, 29000000 }
local HALF, EDGE = 330, 48

local function smooth(a, b, v)
	local t = min(1, max(0, (v - a) / (b - a)))
	return t * t * (3 - 2 * t)
end
local function hypot(x, z)
	return sqrt(x * x + z * z)
end
local function sign(v)
	return if v > 0 then 1 elseif v < 0 then -1 else 0
end
local function radiusAt(s, h)
	local f = smooth(0.7, 1, h)
	return s.baseR + (s.topR - s.baseR) * max(h, 0.0001) ^ s.power + s.flareR * f * f
end
local function axisAt(s, h)
	local b = s.wobble * h * (1 - h) * 4
	return s.x + s.leanX * h + sin(h * 4.5 + s.time * 0.9) * b, s.z + s.leanZ * h + sin(h * 3.7 - s.time * 0.7 + 1.3) * b
end

-- hooks: torn(p), down(structure), spark(x, y, z), landed(p, speed), thrown(p), moved(p), hidden(p)
function Sim.new(structures, hooks)
	local shape = {
		x = 0, z = 0, height = 70, time = 0, baseR = 2.5, topR = 9, power = 1.2, flareR = 12, leanX = 0, leanZ = 0,
		wobble = 3, spin = 0, dustR = 8, dustH = 10, density = 0.6, growth = 0,
	}
	local t = { shape = shape, vx = 0, vz = 0, growth = 0, energy = 0, surge = 0, charge = 0.35, edge = 0, spin = 0, surgeEase = 0, wide = 0, sandbox = nil }
	local active = {}
	local game = { tornado = t, active = active, dollars = 0, destroyed = 0, lifted = nil, quiet = 0, target = nil }
	local clock, guideClock, guideCell = 0, 0, nil

	function t.power()
		return T.power_start + (T.power_full - T.power_start) * t.growth + (if t.surge > 0 then T.surge_power else 0)
	end
	function t.reach()
		return shape.baseR * T.reach + 3.5
	end
	function t.ef()
		return min(5, floor(t.growth * 5.0001))
	end
	function t.mph()
		return floor(72 + 190 * t.growth + (if t.surge > 0 then 35 else 0) + 0.5)
	end
	function t.feed(energy)
		t.energy += energy
		if not t.sandbox then
			t.growth = min(1, (t.energy / T.growth_energy) ^ T.growth_curve)
		end
		if t.surge <= 0 then
			t.charge = min(1, t.charge + energy / (T.surge_energy * (0.22 + 0.78 * t.growth)))
		end
	end
	function t.trySurge()
		if t.charge < 1 or t.surge > 0 then
			return false
		end
		t.surge, t.charge = T.surge_seconds, 0
		return true
	end

	local function shapeUp(dt)
		local s, g = shape, t.growth
		t.surgeEase += ((if t.surge > 0 then 1 else 0) - t.surgeEase) * min(1, dt * 5)
		local boost = 1 + (T.surge_width - 1) * t.surgeEase
		local grown = T.radius_small + (T.radius_big - T.radius_small) * g ^ 1.25
		local radius = (if t.sandbox then t.sandbox.radius else grown) * boost
		t.wide += (radius - t.wide) * min(1, dt * 2.2)
		local pulse = 1 + sin(s.time * 1.7) * 0.05 + sin(s.time * 3.1) * 0.03
		-- The sandbox holds the cone silhouette.
		local rope = if t.sandbox then 0 else max(0, 1 - g * 2.6)
		local wedge = if t.sandbox then 0 else max(0, (g - 0.55) / 0.45)
		s.time += dt
		s.growth = g
		s.height = T.height_small + (T.height_big - T.height_small) * g
		s.baseR = max(1.2, t.wide * pulse)
		s.topR = s.baseR * (2.6 - 0.9 * rope - 1.15 * wedge) + s.height * (0.07 * (1 - rope) + 0.02 * rope + 0.04 * wedge)
		s.power = 1.35 - 0.2 * rope - 0.35 * wedge
		s.flareR = s.height * (0.13 + 0.06 * rope)
		s.wobble = s.height * (0.015 + 0.055 * rope) + s.baseR * 0.06
		s.dustR = s.baseR * (3.1 - 1.1 * wedge) + 6
		s.dustH = s.height * (0.11 + 0.12 * g) + 3
		s.density = min(1, 0.55 + 0.5 * g + 0.2 * t.surgeEase)
		local lean = min(1, dt * 0.9)
		s.leanX += (-t.vx * (0.75 + rope * 0.5) - s.leanX) * lean
		s.leanZ += (-t.vz * (0.75 + rope * 0.5) - s.leanZ) * lean
		t.spin += dt * (0.62 - 0.34 * g) * (1 + 0.5 * t.surgeEase)
		s.spin = t.spin % 512
	end

	function t.reset(x, z)
		t.vx, t.vz, t.energy, t.growth, t.surge, t.surgeEase, t.wide = 0, 0, 0, 0, 0, 0, 0
		t.charge = 0.35
		shape.x, shape.z, shape.leanX, shape.leanZ = x, z, 0, 0
		shapeUp(1)
	end

	function t.update(dt, ax, az)
		local s = shape
		if t.sandbox then
			t.growth += (t.sandbox.wind - t.growth) * min(1, dt * 2)
		end
		local speed = T.move_speed_small + (T.move_speed_big - T.move_speed_small) * t.growth
		local k = 1 - exp(-T.move_response * dt)
		local rim = HALF - 18
		local function soft(v)
			return min(1, max(0, (abs(v) - rim + EDGE) / EDGE))
		end
		local tx, tz = soft(s.x), soft(s.z)
		local outX, outZ = s.x * ax > 0, s.z * az > 0
		t.edge = max(if outX then tx else 0, if outZ then tz else 0)
		ax = ax * (if outX then 1 - tx else 1) - sign(s.x) * 0.9 * tx * tx
		az = az * (if outZ then 1 - tz else 1) - sign(s.z) * 0.9 * tz * tz
		t.vx += (ax * speed - t.vx) * k
		t.vz += (az * speed - t.vz) * k
		s.x += t.vx * dt
		s.z += t.vz * dt
		if abs(s.x) > rim then
			s.x, t.vx = sign(s.x) * rim, 0
		end
		if abs(s.z) > rim then
			s.z, t.vz = sign(s.z) * rim, 0
		end
		if t.surge > 0 then
			t.surge = max(0, t.surge - dt)
		else
			t.charge = min(1, t.charge + T.surge_idle * dt)
		end
		shapeUp(dt)
	end

	-- debris.ts
	local function release(p, pull)
		if p.state ~= STANDING and p.state ~= REST then
			return
		end
		p.state = if pull then LOOSE else THROWN
		p.t = 0
		p.phase = random() * 6.283
		p.orbit = 0.72 + random() * random() * 1.15
		p.climb = (0.35 + random() * 0.65) / (0.6 + p.weight * 0.16)
		p.life = T.orbit_seconds * (0.55 + random() * 0.8) / (0.75 + p.weight * 0.07)
		local spin = 5 / (0.5 + p.weight)
		p.wx, p.wy, p.wz = (random() - 0.5) * spin, (random() - 0.5) * spin, (random() - 0.5) * spin
		if pull then
			p.vy += 1.5 + random() * 2
		end
		table.insert(active, p)
	end

	local function spinPiece(p, dt)
		local gain = if p.state == ORBIT then 1.5 else 1
		local ax, ay, az = p.wx * dt * 0.5 * gain, p.wy * dt * 0.5 * gain, p.wz * dt * 0.5 * gain
		local qx, qy, qz, qw = p.qx, p.qy, p.qz, p.qw
		local x = qx + ax * qw + ay * qz - az * qy
		local y = qy + ay * qw + az * qx - ax * qz
		local z = qz + az * qw + ax * qy - ay * qx
		local w = qw - ax * qx - ay * qy - az * qz
		local l = 1 / sqrt(x * x + y * y + z * z + w * w)
		p.qx, p.qy, p.qz, p.qw = x * l, y * l, z * l, w * l
	end

	-- Tips a lying piece onto its broad side.
	local function settle(p, dt)
		local qx, qy, qz, qw = p.qx, p.qy, p.qz, p.qw
		local ax, ay, az
		if p.hx <= p.hy and p.hx <= p.hz then
			ax, ay, az = 1 - 2 * (qy * qy + qz * qz), 2 * (qx * qy + qw * qz), 2 * (qx * qz - qw * qy)
		elseif p.hy <= p.hz then
			ax, ay, az = 2 * (qx * qy - qw * qz), 1 - 2 * (qx * qx + qz * qz), 2 * (qy * qz + qw * qx)
		else
			ax, ay, az = 2 * (qx * qz + qw * qy), 2 * (qy * qz - qw * qx), 1 - 2 * (qx * qx + qy * qy)
		end
		local s = if ay >= 0 then 1 else -1
		p.wx += -az * s * 14 * dt
		p.wz += ax * s * 14 * dt
	end

	local function ground(p, dt)
		local qx, qy, qz, qw = p.qx, p.qy, p.qz, p.qw
		-- Reach of the turned box below its centre.
		local low = abs(2 * (qx * qy + qw * qz)) * p.hx + abs(1 - 2 * (qx * qx + qz * qz)) * p.hy + abs(2 * (qy * qz - qw * qx)) * p.hz
		local floorY = if p.foliage then 0.4 else low
		if p.y >= floorY or p.vy > 0.2 then
			return
		end
		local impact = -p.vy
		p.y = max(p.y, floorY)
		if impact > 4 then
			hooks.landed(p, impact + hypot(p.vx, p.vz) * 0.3)
		end
		p.vy = if impact > 3 then impact * 0.22 else 0
		local rub = if p.state == THROWN then exp(-3.4 * dt) * (if impact > 3 then 0.72 else 1) else exp(-0.5 * dt)
		p.vx *= rub
		p.vz *= rub
		if p.state ~= THROWN then
			return
		end
		p.wx *= 0.9
		p.wy *= 0.94
		p.wz *= 0.9
		settle(p, dt)
		if p.vx * p.vx + p.vz * p.vz < 0.6 and impact < 1.5 then
			p.state = REST
			p.vx, p.vy, p.vz, p.wx, p.wy, p.wz = 0, 0, 0, 0, 0, 0
		end
	end

	function game.updateDebris(dt)
		local s = shape
		for i = #active, 1, -1 do
			local p = active[i]
			p.t += dt
			local h = min(1, max(0, p.y / s.height))
			local cx, cz = axisAt(s, h)
			local dx, dz = p.x - cx, p.z - cz
			local r = hypot(dx, dz)
			if r == 0 then
				r = 0.01
			end
			local R = radiusAt(s, h)
			local nx, nz = dx / r, dz / r
			local power = t.power()
			if p.state == LOOSE then
				local near = min(1.4, (t.reach() * 1.2) / r)
				local grip = (2.6 * near) / (0.6 + p.weight * 0.35)
				local speed = (7 + power * 4.6) * near
				p.vx += ((-nx * 0.72 - nz * 0.85) * speed - p.vx) * min(1, grip * dt)
				p.vz += ((-nz * 0.72 + nx * 0.85) * speed - p.vz) * min(1, grip * dt)
				p.vy += ((near * power * 2.6) / (0.5 + p.weight * 0.32) - T.gravity * 0.72) * dt
				if r < R * 1.35 + 2 then
					p.state = if #active > T.debris_limit then THROWN else ORBIT
					p.t = 0
				elseif p.t > 4.5 and r > t.reach() * 1.6 then
					p.state = THROWN
				end
			elseif p.state == ORBIT then
				local big = min(1, R / 22)
				local target = R * p.orbit + 1 + sin(p.t * 1.3 + p.phase) * R * 0.12
				local turn = min(T.orbit_speed * (0.55 + 0.2 * power) * (0.75 + 0.35 / (0.6 + p.weight * 0.2)), target * 3.4 + 4)
				local radial = max(-26, min(22, (target - r) * 2.6))
				local top = s.height * (0.16 + 0.6 * p.climb * (0.55 + 0.45 * big))
				local lift = (top * (0.6 + 0.4 * sin(p.t * 0.8 + p.phase)) - p.y) * 0.75
				local grip = min(1, (3.4 / (0.75 + p.weight * 0.1)) * dt)
				p.vx += (-nz * turn + nx * radial + t.vx * 0.9 - p.vx) * grip
				p.vz += (nx * turn + nz * radial + t.vz * 0.9 - p.vz) * grip
				p.vy += (min(20, max(-6, lift)) - p.vy) * grip
				local w = turn / max(target, 2)
				p.vx -= nx * turn * w * dt
				p.vz -= nz * turn * w * dt
				if p.t > p.life then
					local force = T.throw_force
					p.state = THROWN
					p.t = 0
					p.vx += nx * (6 + random() * 12) * force
					p.vz += nz * (6 + random() * 12) * force
					p.vx *= 1.1
					p.vz *= 1.1
					p.vy = max(p.vy, 2) + (3 + random() * 9) * force
					hooks.thrown(p)
				end
			else
				p.vy -= T.gravity * dt
				local drag = exp((-0.22 * dt) / (0.4 + p.weight))
				p.vx *= drag
				p.vz *= drag
			end
			p.x += p.vx * dt
			p.y += p.vy * dt
			p.z += p.vz * dt
			spinPiece(p, dt)
			ground(p, dt)
			if p.state == REST then
				active[i] = active[#active]
				active[#active] = nil
			end
			hooks.moved(p)
		end
	end

	-- damage.ts
	local tear
	local function dropWires(s)
		for _, owner in { s, s.wire } do
			for _, p in owner.pieces do
				if p.weight == 0 and p.state ~= GONE then
					tear(p, false)
				end
			end
		end
		local top = s.pieces[2]
		hooks.spark(top.home[1], top.home[2], top.home[3])
	end

	function tear(p, pull)
		local s = p.s
		if p.weight == 0 then
			p.state = GONE
			hooks.hidden(p)
			s.lost += 1
			if random() < 0.3 then
				hooks.spark(p.x, p.y, p.z)
			end
			return
		end
		release(p, pull)
		s.lost += 1
		game.dollars += p.value
		t.feed(0.6 + p.weight * (0.35 + max(0, p.hold)))
		if s.kind ~= "fence" and s.kind ~= "pole" then
			game.quiet = 0
		end
		hooks.torn(p)
		if s.kind == "pole" and s.wired then
			dropWires(s)
		end
		if not s.down and s.lost >= s.total * 0.6 then
			s.down = true
			game.destroyed += 1
			if not game.lifted or s.heft > game.lifted.heft then
				game.lifted = s
			end
			hooks.down(s)
		end
	end

	local function strain(p, power, reach, dt)
		local r = hypot(p.x - shape.x, p.z - shape.z)
		local fall = if r < reach then 1 else max(0, 1 - (r - reach) / (reach * 0.85))
		local over = power * (0.3 + 0.7 * fall) * (if fall > 0 then 1 else 0) - p.hold
		if over <= -0.35 then
			return
		end
		if over > 0 then
			p.health -= over * T.tear_rate * dt * (0.7 + random() * 0.6) + dt * 0.25
		end
		if p.health <= 0 then
			return tear(p, true)
		end
		local a = min(1, (over + 0.35) * 0.8) * 0.07 * (1.6 - p.health)
		p.x = p.home[1] + (random() - 0.5) * a * 2
		p.y = p.home[2] + random() * a
		p.z = p.home[3] + (random() - 0.5) * a * 2
		hooks.moved(p)
	end

	-- Upper pieces without anything standing below them come down.
	local function support(s)
		s.checkAt = clock + 0.25
		for _, p in s.pieces do
			if p.state ~= STANDING or p.tier == 0 or p.hold >= 90 then
				continue
			end
			local span = if s.kind == "building" then 5.2 else 3
			local held = 0
			for _, o in s.pieces do
				if o.state ~= STANDING or o.tier >= p.tier or o.hold >= 90 then
					continue
				end
				if abs(o.home[1] - p.home[1]) < span + p.hx * 0.5 and abs(o.home[3] - p.home[3]) < span + p.hz * 0.5 then
					held += 1
					if held >= 2 then
						break
					end
				end
			end
			if held < (if s.kind == "building" then 2 else 1) then
				tear(p, t.power() > p.hold * 0.6)
			end
		end
	end

	function game.updateDamage(dt)
		local x, z = shape.x, shape.z
		local reach, power = t.reach(), t.power()
		clock += dt
		for _, s in structures do
			local near = reach * 1.9 + s.radius
			local dx, dz = s.x - x, s.z - z
			if dx * dx + dz * dz > near * near then
				continue
			end
			for _, p in s.pieces do
				if p.state == STANDING then
					if p.hold < 90 then
						strain(p, power, reach, dt)
					end
				elseif p.state == REST then
					if hypot(p.x - shape.x, p.z - shape.z) < reach and power > 0.35 + p.weight * 0.42 + random() * 3 then
						release(p, true)
					end
				end
			end
			if s.lost > 0 and clock >= s.checkAt then
				support(s)
			end
		end
	end

	-- A heavy piece came down on something.
	function game.impact(p, speed)
		local blow = (p.weight * speed) / 60
		if blow < 0.35 then
			return
		end
		for _, s in structures do
			if s == p.s or hypot(s.x - p.x, s.z - p.z) > s.radius + 3 then
				continue
			end
			for _, q in s.pieces do
				if q.state ~= STANDING or q.hold >= 90 or hypot(q.x - p.x, q.z - p.z) > 3.5 then
					continue
				end
				q.health -= (blow * 1.6) / (0.5 + q.hold * 0.6)
				if q.health <= 0 then
					tear(q, false)
				end
			end
		end
	end

	-- guide.ts
	local function search()
		local power = t.power()
		local cells = {}
		for _, s in structures do
			if s.kind == "fence" or s.kind == "pole" then
				continue
			end
			local worth = 0
			for _, p in s.pieces do
				if p.state == STANDING and p.hold < power then
					worth += p.value
				end
			end
			if worth < 2000 then
				continue
			end
			local key = floor(s.x / 44) * 1000 + floor(s.z / 44)
			local c = cells[key] or { sum = 0, x = 0, z = 0 }
			c.sum += worth
			c.x += s.x * worth
			c.z += s.z * worth
			cells[key] = c
		end
		local last, score = guideCell, 0
		game.target = nil
		for key, c in cells do
			local x, z = c.x / c.sum, c.z / c.sum
			local distance = hypot(x - shape.x, z - shape.z)
			local ahead = ((x - shape.x) * t.vx + (z - shape.z) * t.vz) / max(1, distance * hypot(t.vx, t.vz))
			local v = (sqrt(c.sum) / (distance + 30) ^ 1.6) * (1 + 0.6 * ahead) * (if key == last then 1.8 else 1)
			if v > score then
				score, guideCell = v, key
				game.target = { x = x, z = z }
			end
		end
	end

	-- The drift that helps a lost player, from game.ts.
	function game.guide(dt, gx, gz)
		game.quiet += dt
		guideClock -= dt
		if guideClock <= 0 then
			guideClock = 0.5
			search()
		end
		local target = game.target
		if not target then
			return gx, gz
		end
		local distance = hypot(target.x - shape.x, target.z - shape.z)
		local lost = max(0, game.quiet - T.guide_after / 2)
		local pull = max(T.guide_lean * (1 - t.growth) * max(0, 1 - distance / 90), min(T.guide_pull, lost * (0.28 - 0.16 * t.growth))) / max(4, distance)
		gx += (target.x - shape.x) * pull
		gz += (target.z - shape.z) * pull
		local l = max(1, hypot(gx, gz))
		return gx / l, gz / l
	end

	function game.reset()
		table.clear(active)
		for _, s in structures do
			s.lost, s.down = 0, false
			for _, p in s.pieces do
				if p.state ~= STANDING or p.health ~= 1 then
					p.x, p.y, p.z, p.qx, p.qy, p.qz, p.qw = table.unpack(p.home)
					p.state, p.health = STANDING, 1
					p.vx, p.vy, p.vz, p.wx, p.wy, p.wz, p.t = 0, 0, 0, 0, 0, 0, 0
					hooks.moved(p)
				end
			end
		end
		game.dollars, game.destroyed, game.lifted, game.quiet, game.target = 0, 0, nil, 0, nil
		guideClock, guideCell = 0, nil
	end

	return game
end

return Sim
