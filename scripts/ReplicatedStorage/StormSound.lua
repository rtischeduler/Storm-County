-- Port of game/sound.ts (MIT, Brombach Technologies GmbH): wind beds, one-shots and two music loops.
local SoundService = game:GetService("SoundService")
local ids = require(script.Parent:WaitForChild("AudioIds"))

local WIND_VOLUME, MUSIC_VOLUME, MASTER = 0.75, 0.34, 0.8
local BEDS = { "wind-small", "wind-medium", "wind-huge", "debris-swirl", "rain" }
local function shot(files, gain, gap)
	return { files = files, gain = gain, gap = gap }
end
local SHOTS = {
	wood = shot({ "wood-1", "wood-2", "wood-3", "wood-4" }, 0.5, 0.07),
	metal = shot({ "metal-1", "metal-2", "metal-3", "metal-4" }, 0.42, 0.1),
	glass = shot({ "glass-1", "glass-2" }, 0.45, 0.12),
	brick = shot({ "brick-1", "collapse-1" }, 0.5, 0.12),
	collapse = shot({ "collapse-1", "collapse-2" }, 0.9, 0.3),
	huge = shot({ "collapse-huge" }, 1, 0.6),
	thud = shot({ "thud-1", "thud-3" }, 0.4, 0.12),
	crash = shot({ "thud-2" }, 0.55, 0.2),
	whoosh = shot({ "whoosh-1", "whoosh-2" }, 0.35, 0.16),
	zap = shot({ "zap" }, 0.55, 0.15),
	thunder = shot({ "thunder-1", "thunder-3" }, 0.7, 0.5),
	crack = shot({ "thunder-2" }, 0.8, 0.5),
	siren = shot({ "siren" }, 0.2, 5),
	surge = shot({ "surge" }, 0.95, 0.5),
	ready = shot({ "surge-ready" }, 0.5, 0.5),
	grow = shot({ "grow" }, 0.8, 0.5),
	tap = shot({ "ui-tap" }, 0.5, 0.04),
	star = shot({ "star" }, 0.5, 0.05),
	["end"] = shot({ "end" }, 0.8, 1),
}

local group = Instance.new("SoundGroup")
group.Name = "Storm"
group.Volume = MASTER
group.Parent = SoundService

local function make(path, looped)
	local id = ids[path]
	if not id then
		return nil
	end
	local s = Instance.new("Sound")
	s.Name = path
	s.SoundId = "rbxassetid://" .. id
	s.Looped = looped
	s.Volume = if looped then 0 else 1
	s.SoundGroup = group
	s.Parent = group
	return s
end

local Sound = {}
local beds, music, voices = {}, {}, {}
for _, name in BEDS do
	beds[name] = make("sfx/" .. name, true)
end
for _, name in { "menu", "chase" } do
	music[name] = make("music/" .. name, true)
end
for _, list in { beds, music } do
	for _, s in list do
		s:Play()
	end
end
-- Three instances of each one-shot, the oldest restarted first.
for _, info in SHOTS do
	for _, file in info.files do
		if not voices[file] then
			local pool = { next = 1 }
			for i = 1, 3 do
				pool[i] = make("sfx/" .. file, false)
			end
			voices[file] = pool
		end
	end
end

local clock, since, surging, playing = 0, 0, false, ""
local last = {}

function Sound.play(name, volume, rate)
	local info = SHOTS[name]
	if clock - (last[name] or -9) < info.gap then
		return
	end
	last[name] = clock
	local pool = voices[info.files[math.random(#info.files)]]
	local s = pool[pool.next]
	if not s then
		return
	end
	pool.next = pool.next % 3 + 1
	s.PlaybackSpeed = (rate or 1) * (0.92 + math.random() * 0.16)
	s.Volume = math.min(1, info.gain * (volume or 1))
	s.TimePosition = 0
	s:Play()
end

function Sound.track(name)
	playing = name
end

function Sound.toggle()
	group.Volume = if group.Volume > 0 then 0 else MASTER
	return group.Volume > 0
end

local function fade(s, target, k)
	if s then
		s.Volume += (target - s.Volume) * k
	end
end

function Sound.update(dt, growth, activity, surge, loud)
	clock += dt
	since += dt
	if since < 0.12 then
		return
	end
	local k = 1 - math.exp(-since * 2.2)
	since = 0
	local g = growth + (if surge then 0.25 else 0)
	local v = WIND_VOLUME * loud
	local function bell(c, w)
		return math.max(0, 1 - math.abs(g - c) / w)
	end
	fade(beds["wind-small"], v * (0.5 * bell(0, 0.5) + 0.12), k)
	fade(beds["wind-medium"], v * (0.2 + 0.6 * bell(0.4, 0.5)), k)
	fade(beds["wind-huge"], v * math.min(1, math.max(0.08, (g - 0.15) * 1.25)), k)
	fade(beds["debris-swirl"], v * 0.6 * math.min(1, activity), k)
	fade(beds.rain, v * 0.16, k)
	for name, s in music do
		fade(s, if name == playing then MUSIC_VOLUME else 0, k * 0.6)
	end
	if surge ~= surging then
		surging = surge
		for _, name in { "wind-small", "wind-medium", "wind-huge" } do
			if beds[name] then
				beds[name].PlaybackSpeed = if surge then 1.14 else 1
			end
		end
	end
end

return Sound
