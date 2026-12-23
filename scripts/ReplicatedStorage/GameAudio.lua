-- GameAudio v2: plays a game's sound templates through a mixer on the new Audio API.
-- Installed as ReplicatedStorage.GameAudio; game code uses
-- `local GameAudio = require(ReplicatedStorage:WaitForChild("GameAudio", 10))`.
-- Reinstalling replaces this source, so call the API rather than editing it.
--
-- It keeps every promise GameAudio v1 made:
-- the same five calls, no setup call, no call yields, safe to require on a server
-- with no client, and `Sound` templates under GameAudio.Sounds keep playing.
-- What changes is the engine. Each client builds one mixer the first time the module
-- is required there:
--
--   SFX ───────┬─ highpass ─────────────┐
--   UI ────────┼─ highpass ─────────────┤
--   Character ─┼─ highpass ─────────────┤
--              └─> Sidechain (key only) ├─> Master ─> limiter ─> device output
--   Music ─ highpass ─ compressor <─────┤   (Music 5 dB under the rest)
--   Environmental ─ highpass ─ compressor   (Environmental 3 dB under the rest)
--
-- The settings are Sean Varah's, chosen by ear (2026-10-14, 2026-11-08, 2026-11-09 and 2026-11-21) and
-- asserted by scripts/test_game_audio_runtime.py, so a change is deliberate.
--
-- GameAudio and Sounds are filled in by whatever installs this file. VERSION is
-- an integer the installers compare: they write this source only over a lower one.
-- The test fails when this file changes and VERSION does not.
--
-- Source: services/creator-agents-service/lib/audio/game_audio.luau. lib/ holds the Luau
-- libraries Build installs into games, one folder per area; none is a skill or seen by
-- the model. Each installer embeds a byte-identical copy (scripts/test_game_audio_install.py
-- checks it), so change it here and copy it into each installer. Owner: Sean Varah.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local VERSION = 6

-- Buses and the duck (D-4, revision 5). SFX, UI and Character key the duck; Music and
-- Environmental dip. Character carries Roblox's own character sounds (jump, land, run...).
local BUSES = { "SFX", "UI", "Character", "Music", "Environmental" }
local KEYS = { SFX = true, UI = true, Character = true }
local DUCKED = { Music = true, Environmental = true }
local HIGHPASS_HZ = { SFX = 30, UI = 120, Character = 30, Music = 30, Environmental = 80 }
local DUCK = { Threshold = -20, Ratio = 3, Attack = 0.010, Release = 0.150, MakeupGain = 0 }
local LIMITER = { MaxLevel = -1, Release = 0.100 }
-- Music sits 5 dB under the other buses (0.5623 is -5 dB) and Environmental 3 dB (0.7079 is
-- -3 dB), so ambience stays about 2 dB over the music rather than 5; every other bus is 0 dB.
local BUS_GAIN = { Music = 0.5623, Environmental = 0.7079 }
-- A game's own level for a bus, in dB on top of BUS_GAIN: the GameAudio module's
-- Level_<bus> attribute (Level_Music = -3). It saves with the place and replicates.
local LEVEL_PREFIX = "Level_"

local DEFAULT_COOLDOWN = 0.05
-- 1 s for state changes and sudden breaks; game code passes {fade = 4} to mix a playlist.
local DEFAULT_FADE = 1
local LATE_TEMPLATE_WAIT = 5
local MAX_ONE_SHOT_SECONDS = 30

local RIG_NAME = "GameAudioMixer"
-- Sounds the server starts live here so every client can find and route them.
local LIVE_NAME = "GameAudioLive"
local GROUP_PREFIX = "GameAudio:"
-- Attributes on the live folder that carry the server's setEnabled state to clients.
local ENABLED_PREFIX = "Enabled_"
-- Roblox's character sounds (SoundService.CharacterSoundsUseNewApi, which the install
-- turns on) play through this emitter in each character. No listener hears LOCAL_GROUP.
local CHARACTER_EMITTER = "RbxCharacterSoundsEmitter"
local LOCAL_GROUP = GROUP_PREFIX .. "Local"

local GameAudio = { VERSION = VERSION }

local isClient = RunService:IsClient()
local enabled = { SFX = true, UI = true, Character = true, Music = true, Environmental = true }
local lastPlayed = {}
local active = {}
local warned = {}
local bed = nil
-- Bumped by every music() and stop() call, so a bed whose template arrives late starts
-- only for the newest request, with that request's options.
local musicRequest = 0
local rig = nil

local function warnOnce(key, message)
	if warned[key] then
		return
	end
	warned[key] = true
	warn("[GameAudio] " .. message)
end

-- Every node this module creates is runtime-only. A mixer saved with the place
-- would come back on every client, next to the one it builds.
local function make(className, name, parent, props)
	local instance = Instance.new(className)
	instance.Name = name
	instance.Archivable = false
	for key, value in props or {} do
		instance[key] = value
	end
	instance.Parent = parent
	return instance
end

local function child(parent, className, name, props)
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA(className) then
		for key, value in props or {} do
			existing[key] = value
		end
		return existing
	end
	return make(className, name, parent, props)
end

local function wire(source, target, targetName, parent)
	local name = "To" .. target.Name .. (targetName or "")
	local host = parent or source
	local existing = host:FindFirstChild(name)
	if existing and existing:IsA("Wire") and existing.SourceInstance == source and existing.TargetInstance == target then
		return existing
	end
	local props = { SourceInstance = source, TargetInstance = target }
	if targetName then
		props.TargetName = targetName
	end
	return make("Wire", name, host, props)
end

-- A bus fader's volume: its setting plus the game's Level_<bus>, or 0 when it is off.
local function busVolume(bus)
	if not enabled[bus] then
		return 0
	end
	local module = ReplicatedStorage:FindFirstChild("GameAudio")
	local db = module and module:GetAttribute(LEVEL_PREFIX .. bus)
	return (BUS_GAIN[bus] or 1) * 10 ^ ((if type(db) == "number" then db else 0) / 20)
end

-- Finds or builds this client's mixer and resets every setting, so a re-require
-- after an update can't leave a stale value, such as a bypassed compressor.
local function buildRig()
	local folder = child(SoundService, "Folder", RIG_NAME)
	local master = child(folder, "AudioFader", "Master", { Volume = 1, Bypass = false })
	local limiter = child(folder, "AudioLimiter", "MasterLimiter", {
		MaxLevel = LIMITER.MaxLevel,
		Release = LIMITER.Release,
		Bypass = false,
	})
	local output = child(folder, "AudioDeviceOutput", "Output")
	wire(master, limiter)
	wire(limiter, output)
	local key = child(folder, "AudioFader", "Sidechain", { Volume = 1, Bypass = false })

	local faders = {}
	local compressors = {}
	for _, bus in BUSES do
		local fader = child(folder, "AudioFader", bus, { Volume = busVolume(bus), Bypass = false })
		local highpass = child(folder, "AudioFilter", bus .. "Highpass", {
			FilterType = Enum.AudioFilterType.Highpass12dB,
			Frequency = HIGHPASS_HZ[bus],
			Q = 0.707,
			Bypass = false,
		})
		wire(fader, highpass)
		local tail = highpass
		if DUCKED[bus] then
			local props = table.clone(DUCK)
			props.Bypass = false
			local compressor = child(folder, "AudioCompressor", bus .. "Duck", props)
			wire(highpass, compressor)
			wire(key, compressor, "Sidechain")
			compressors[bus] = compressor
			tail = compressor
		end
		if KEYS[bus] then
			wire(highpass, key)
		end
		wire(tail, master)
		faders[bus] = fader
	end
	return { folder = folder, faders = faders, compressors = compressors, listeners = {} }
end

-- Spatial sounds reach a bus through a listener on the camera that hears only
-- this module's emitters for that bus. Other audio (FourD vehicles, the default
-- listener) uses other interaction groups, so it is never routed twice.
local function listenerFor(bus)
	local listener = rig.listeners[bus]
	local camera = workspace.CurrentCamera
	if listener and listener.Parent then
		if camera and listener.Parent ~= camera then
			listener.Parent = camera
		end
		return listener
	end
	listener = make("AudioListener", RIG_NAME .. bus, camera or rig.folder, {
		AudioInteractionGroup = GROUP_PREFIX .. bus,
	})
	wire(listener, rig.faders[bus], nil, rig.folder)
	rig.listeners[bus] = listener
	return listener
end

local function templateFolder()
	-- Found by path, not through `script`: Rebar's playtest harness runs modules
	-- with a stand-in `script` that answers every index with another stand-in.
	local module = ReplicatedStorage:FindFirstChild("GameAudio")
	return module and module:FindFirstChild("Sounds")
end

local function isTemplate(instance)
	return typeof(instance) == "Instance" and (instance:IsA("Sound") or instance:IsA("AudioPlayer"))
end

local function template(name)
	if isTemplate(name) then
		return name
	end
	if type(name) ~= "string" then
		return nil
	end
	local folder = templateFolder()
	local found = folder and folder:FindFirstChild(name)
	return if isTemplate(found) then found else nil
end

local function kindOf(source)
	return if source:GetAttribute("Kind") == "music" then "music" else "sfx"
end

local function busFor(source, kind, opts)
	local named = opts.bus or source:GetAttribute("Bus")
	if type(named) == "string" and enabled[named] ~= nil then
		return named
	end
	return if kind == "music" then "Music" else "SFX"
end

-- A legacy Sound has no audio pins, so it can't be wired into the mixer. A
-- Sound template plays as an AudioPlayer of the same clip, at the same level.
local function newPlayer(source, parent)
	local player
	if source:IsA("AudioPlayer") then
		player = source:Clone()
		player.Archivable = false
	else
		player = make("AudioPlayer", source.Name, nil, {
			Asset = source.SoundId,
			Volume = source.Volume,
			PlaybackSpeed = source.PlaybackSpeed,
			Looping = source.Looped,
		})
	end
	-- StartMs skips the clip's leading silence, measured with its level (curated cards).
	local startMs = source:GetAttribute("StartMs")
	if type(startMs) == "number" and startMs > 0 then
		player.TimePosition = startMs / 1000
		-- A looping clip wraps to its loop start, so start the loop past the silence too.
		-- LoopRegion is a range, so it needs an end too. The clip's length isn't known yet (it loads after this), so use 3600 s, longer than any Roblox audio clip; the loop then ends where the clip does.
		player.LoopRegion = NumberRange.new(startMs / 1000, 3600)
	end
	player.Parent = parent
	return player
end

local function anchorFor(at)
	local kind = typeof(at)
	if kind == "Instance" then
		if at:IsA("BasePart") or at:IsA("Attachment") then
			return at, nil
		end
		if at:IsA("Model") then
			local part = at.PrimaryPart or at:FindFirstChildWhichIsA("BasePart", true)
			if part then
				return part, nil
			end
		end
		return nil, nil
	end
	local position = if kind == "Vector3" then at elseif kind == "CFrame" then at.Position else nil
	local terrain = workspace:FindFirstChildOfClass("Terrain")
	if not position or not terrain then
		return nil, nil
	end
	local anchor = make("Attachment", "GameAudioAt", terrain)
	anchor.WorldPosition = position
	return anchor, anchor
end

local function liveFolder()
	return child(workspace, "Folder", LIVE_NAME)
end

-- Connects a player to its bus. On a client, straight into the bus or through an
-- emitter this client's listener hears. On the server there is no mixer and no
-- output: every client routes the sound into its own buses, so it is mixed and
-- ducked like a client sound and heard once. Every client has a mixer
-- because the install seeds a LocalScript that requires this module.
local function route(player, bus, anchor)
	local emitter = nil
	if anchor then
		-- The old Sound API's fall-off (Inverse, full volume to 10 studs). Left unset, the
		-- engine's default curve fades from about 4 studs: 7.5 to 10 dB quieter past 10.
		emitter = make("AudioEmitter", "GameAudioEmitter", anchor, {
			AudioInteractionGroup = GROUP_PREFIX .. bus,
			DistanceAttenuationMode = Enum.DistanceAttenuationMode.Inverse,
			DistanceAttenuationBounds = NumberRange.new(10, 10000),
		})
		wire(player, emitter)
		if isClient then
			listenerFor(bus)
		end
	elseif isClient then
		wire(player, rig.faders[bus])
	end
	return emitter
end

-- A client routes a sound the server started. Its children can replicate after
-- it, in any order, so each one is handled as it arrives. Deciding once, when the
-- player appears, misses a late Wire and plays a spatial sound twice.
local function adopt(player)
	if not player:IsA("AudioPlayer") then
		return
	end
	local function take(node)
		if not node:IsA("Wire") then
			return
		end
		-- The emitter sits under a part elsewhere in Workspace and can replicate after
		-- the Wire (StreamingEnabled), so the Wire's target can arrive later.
		local function check()
			local bus = player:GetAttribute("Bus")
			if bus and rig.faders[bus] and node.TargetInstance and node.TargetInstance:IsA("AudioEmitter") then
				listenerFor(bus)
			end
		end
		check()
		if not node.TargetInstance then
			node:GetPropertyChangedSignal("TargetInstance"):Connect(check)
		end
	end
	local function claim()
		local bus = player:GetAttribute("Bus")
		if not bus or not rig.faders[bus] then
			return
		end
		for _, node in player:GetChildren() do
			take(node)
		end
		if player:GetAttribute("Spatial") ~= true then
			-- A client-made Wire under a replicated player stays on this client.
			wire(player, rig.faders[bus])
		end
	end
	player.ChildAdded:Connect(take)
	player:GetAttributeChangedSignal("Bus"):Connect(claim)
	claim()
end

-- Sets a bus on or off, at its level, on this client: Music fades over 0.2 s, the rest switch at once.
local function applyEnabled(bus, on)
	enabled[bus] = on
	if rig then
		TweenService:Create(rig.faders[bus], TweenInfo.new(if bus == "Music" then 0.2 else 0), {
			Volume = busVolume(bus),
		}):Play()
	end
end

local function watchLive()
	local function watch(folder)
		for _, player in folder:GetChildren() do
			adopt(player)
		end
		folder.ChildAdded:Connect(adopt)
		-- setEnabled on the server reaches every client through these attributes,
		-- as v1's replicated SoundGroups did.
		for _, bus in BUSES do
			local function follow()
				local on = folder:GetAttribute(ENABLED_PREFIX .. bus)
				if type(on) == "boolean" then
					applyEnabled(bus, on)
				end
			end
			follow()
			folder:GetAttributeChangedSignal(ENABLED_PREFIX .. bus):Connect(follow)
		end
	end
	local folder = workspace:FindFirstChild(LIVE_NAME)
	if folder then
		watch(folder)
		return
	end
	local connection
	connection = workspace.ChildAdded:Connect(function(added)
		if added.Name == LIVE_NAME and added:IsA("Folder") then
			connection:Disconnect()
			watch(added)
		end
	end)
end

-- Another character's sounds reach Character through the camera listener, from where it
-- stands. The local character's emitter goes to a group nothing hears and each of its
-- players is wired straight into Character, so it is heard once and at full level (from the
-- camera it would sit under the duck's threshold). Other clients hear it as another
-- character. Each Wire lives under its player, so a respawn takes it away.
local function takeCharacterNode(node, own)
	if node:IsA("AudioEmitter") and node.Name == CHARACTER_EMITTER then
		node.AudioInteractionGroup = if own then LOCAL_GROUP else GROUP_PREFIX .. "Character"
		if not own then
			listenerFor("Character")
		end
	elseif own and node:IsA("Wire") then
		local function flat()
			local source, target = node.SourceInstance, node.TargetInstance
			if source and source:IsA("AudioPlayer") and target and target:IsA("AudioEmitter")
				and target.Name == CHARACTER_EMITTER then
				wire(source, rig.faders.Character)
			end
		end
		flat()
		node:GetPropertyChangedSignal("TargetInstance"):Connect(flat)
	end
end

local function watchCharacter(character, own)
	for _, node in character:GetDescendants() do
		takeCharacterNode(node, own)
	end
	character.DescendantAdded:Connect(function(node)
		takeCharacterNode(node, own)
	end)
end

local function watchPlayer(player)
	local own = player == Players.LocalPlayer
	if player.Character then
		watchCharacter(player.Character, own)
	end
	player.CharacterAdded:Connect(function(character)
		watchCharacter(character, own)
	end)
end

local function ensureRig()
	if rig or not isClient then
		return
	end
	rig = buildRig()
	watchLive()
	local module = ReplicatedStorage:FindFirstChild("GameAudio")
	if module then
		for _, bus in BUSES do
			module:GetAttributeChangedSignal(LEVEL_PREFIX .. bus):Connect(function()
				applyEnabled(bus, enabled[bus])
			end)
		end
	end
	-- Listeners live on the camera; a game that replaces it moves them along, and a
	-- listener lost with a destroyed camera is rebuilt on the new one.
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		local buses = {}
		for bus in rig.listeners do
			table.insert(buses, bus)
		end
		for _, bus in buses do
			local listener = rig.listeners[bus]
			if listener.Parent then
				if workspace.CurrentCamera then
					listener.Parent = workspace.CurrentCamera
				end
			else
				rig.listeners[bus] = nil
				listenerFor(bus)
			end
		end
	end)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	Players.PlayerAdded:Connect(watchPlayer)
end

local function parentFor()
	return if isClient then rig.folder else liveFolder()
end

-- play(name, {at?, volume?, pitch?, cooldown?, bus?}) -> AudioPlayer?
function GameAudio.play(name, opts, extra)
	if name == GameAudio then
		name, opts = opts, extra
	end
	opts = if type(opts) == "table" then opts else {}
	ensureRig()
	local source = template(name)
	if not source then
		warnOnce("missing:" .. tostring(name), `no sound named "{tostring(name)}"; add it with the game-audio install script`)
		return nil
	end
	local kind = kindOf(source)
	local bus = busFor(source, kind, opts)
	if not enabled[bus] then
		return nil
	end
	local key = if type(name) == "string" then name else source
	local now = os.clock()
	local cooldown = if type(opts.cooldown) == "number" then opts.cooldown else DEFAULT_COOLDOWN
	local last = lastPlayed[key]
	if last and now - last < cooldown then
		return nil
	end
	lastPlayed[key] = now

	local player = newPlayer(source, nil)
	if type(opts.volume) == "number" then
		-- AudioPlayer and Sound both take 0-10 and cap anything else without an error.
		player.Volume = math.clamp(opts.volume, 0, 10)
	end
	if type(opts.pitch) == "number" and opts.pitch > 0 then
		player.PlaybackSpeed = opts.pitch
	end
	local anchor, ownedAnchor = nil, nil
	if opts.at ~= nil then
		anchor, ownedAnchor = anchorFor(opts.at)
	end
	-- Set before parenting, so they replicate with the player.
	player:SetAttribute("Bus", bus)
	player:SetAttribute("Spatial", anchor ~= nil)
	player.Parent = parentFor()
	local emitter = route(player, bus, anchor)

	local finished = false
	local function forget()
		if finished then
			return
		end
		finished = true
		active[player] = nil
		if emitter then
			emitter:Destroy()
		end
		if ownedAnchor then
			ownedAnchor:Destroy()
		end
	end
	local function cleanup()
		if not finished then
			forget()
			player:Destroy()
		end
	end
	player.Destroying:Once(forget)
	-- A spatial sound goes with the part it plays at, as v1's Sound under its anchor did.
	if emitter then
		emitter.Destroying:Once(cleanup)
	end
	-- A looped player lives until game code destroys it. Stopping it is a pause,
	-- and Play resumes it on the same route.
	if not player.Looping then
		player.Ended:Once(cleanup)
		local length = player.TimeLength
		local lifetime = if length > 0 then length / player.PlaybackSpeed + 1 else MAX_ONE_SHOT_SECONDS
		task.delay(lifetime, cleanup)
	end

	active[player] = true
	-- Starts by itself once the clip loads, without yielding.
	player:Play()
	return player
end

local function fadeOutBed(fade)
	local old = bed
	bed = nil
	if not old then
		return
	end
	local player = old.player
	if fade <= 0 or not player.Parent then
		player:Destroy()
		return
	end
	local tween = TweenService:Create(player, TweenInfo.new(fade), { Volume = 0 })
	tween.Completed:Once(function()
		player:Destroy()
	end)
	tween:Play()
end

local function startBed(name, source, fade, loop)
	local player = newPlayer(source, nil)
	-- A bed loops even when its template doesn't, so a clip inserted unlooped still loops.
	-- A playlist plays each track with {loop = false} and starts the next on Ended.
	player.Looping = loop
	local bus = busFor(source, "music", {})
	player:SetAttribute("Bus", bus)
	player:SetAttribute("Spatial", false)
	local target = player.Volume
	player.Volume = if fade > 0 then 0 else target
	player.Parent = parentFor()
	route(player, bus, nil)
	player:Play()
	if fade > 0 then
		TweenService:Create(player, TweenInfo.new(fade), { Volume = target }):Play()
	end
	bed = { name = name, player = player }
	return player
end

-- music(name?, {fade?, loop?}) -> AudioPlayer?; one bed at a time, crossfaded, looping
-- unless loop is false. music(nil) fades it out.
function GameAudio.music(name, opts, extra)
	if name == GameAudio then
		name, opts = opts, extra
	end
	opts = if type(opts) == "table" then opts else {}
	ensureRig()
	local fade = if type(opts.fade) == "number" and opts.fade >= 0 then opts.fade else DEFAULT_FADE
	local loop = opts.loop ~= false
	if bed and bed.name == name and bed.player.Parent and (bed.player.Looping or bed.player.IsPlaying) then
		-- Same bed: keep it playing, but take this call's loop setting.
		bed.player.Looping = loop
		return bed.player
	end
	musicRequest += 1
	local request = musicRequest
	fadeOutBed(fade)
	if name == nil then
		return nil
	end
	local source = template(name)
	if source then
		return startBed(name, source, fade, loop)
	end
	-- A client can start before the templates replicate; pick the bed up when
	-- it arrives, in the background and for a bounded time.
	task.spawn(function()
		local deadline = os.clock() + LATE_TEMPLATE_WAIT
		while os.clock() < deadline and musicRequest == request and bed == nil do
			task.wait(0.25)
			local late = template(name)
			if late and musicRequest == request and bed == nil then
				startBed(name, late, fade, loop)
				return
			end
		end
		if musicRequest == request and bed == nil then
			warnOnce("missing:" .. tostring(name), `no sound named "{tostring(name)}"; add it with the game-audio install script`)
		end
	end)
	return nil
end

-- stop({fade?}): the bed and every playing sound from play().
function GameAudio.stop(opts, extra)
	if opts == GameAudio then
		opts = extra
	end
	opts = if type(opts) == "table" then opts else {}
	musicRequest += 1
	fadeOutBed(if type(opts.fade) == "number" then opts.fade else 0)
	local playing = {}
	for player in active do
		table.insert(playing, player)
	end
	for _, player in playing do
		player:Destroy()
	end
end

-- setEnabled("music" | "sfx" | bus name, on). "sfx" covers every bus but Music, as
-- v1's SFX group covered every sound that wasn't music; that now includes Roblox's
-- character sounds.
function GameAudio.setEnabled(kind, on, extra)
	if kind == GameAudio then
		kind, on = on, extra
	end
	local buses = if kind == "music"
		then { "Music" }
		elseif kind == "sfx" then { "SFX", "UI", "Character", "Environmental" }
		elseif type(kind) == "string" and enabled[kind] ~= nil then { kind }
		else nil
	if not buses then
		warnOnce("kind:" .. tostring(kind), `setEnabled expects "music", "sfx" or a bus name, got {tostring(kind)}`)
		return
	end
	ensureRig()
	for _, bus in buses do
		applyEnabled(bus, on ~= false)
		if not isClient then
			liveFolder():SetAttribute(ENABLED_PREFIX .. bus, on ~= false)
		end
	end
end

-- The client's mixer is built here, on first require, so game code that only plays
-- from the server still has a client to route its sounds.
if isClient and RunService:IsRunning() and Players.LocalPlayer then
	ensureRig()
end

return GameAudio
