-- Footsteps (client, lobby and game servers): footstep sounds for EVERY character in the server, yours
-- and your teammates', played on this screen only, as 3D sounds at each character's feet.
--
--   Cadence  follows the character's real speed along the floor, measured from how far its
--            HumanoidRootPart moved each frame (so other players' characters work the same way):
--            about 2 steps a second at the walk (WalkSpeed 10), faster and louder when running,
--            softer when creeping (carrying the pot). No steps when standing, in the
--            air, sitting, anchored, hiding (player attribute Hidden) or down (Downed). A move the
--            server makes is not walking either: a move further than anyone could run in one frame
--            (a respawn), and anything in the first moment after being held in place (anchored,
--            hidden, down), when the server lets go by putting the character at a hiding spot's exit
--            or in the hall on a revive. So climbing out from under a cot stays silent.
--   Surface  one ray straight down from the HumanoidRootPart at each step (characters and parts that
--            do not collide are skipped):
--              wet       the corridor's two open ends, where the rain blows in (any floor within 6
--                        studs of x = -60.5 / 60.5, z -40..-28: WetZones), or a part named WetFloor
--                        or Puddle under the feet. Those parts do not collide and rays pass through
--                        them, so this module also keeps a list of them and checks their outlines
--                        (a brass pot spilled by the BrassPot routine leaves a new Puddle anywhere).
--              concrete  Concrete, Pavement, Asphalt, Slate, Basalt, Ground, Brick, Cobblestone, Rock
--                        (store room, wash area, balcony; ConcreteMaterials).
--              tile      everything else (the marble, mosaic and red-oxide rooms, the granite corridor).
--            In the lobby (the ground-floor parking) every step is concrete.
--   Sounds   Config.Sounds StepTile1..5, StepConcrete1..5, StepWet1..5. Missing keys are skipped. A
--            surface with none uses the tile ones (or, without those, any surface's). With none at
--            all this module does nothing and Roblox's own footsteps stay as they are. The same
--            variation never plays twice in a row for one character; pitch and volume vary a little.
--   Default  Roblox's character sound script puts a "Running" sound (its footsteps) under every
--            HumanoidRootPart. It is muted here, on this client only, so steps are never doubled.
--
-- Tunables: DEFAULTS below; Config.Footsteps, if it exists, overrides them key by key.
-- Each character gets one Attachment at its feet holding at most one Sound per variation (made the
-- first time that variation plays there); all of it goes when the character does. One Heartbeat
-- connection serves every character, and nothing is searched per frame. Nothing here is visual, so
-- Reduce flashes has nothing to change.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")

local Shared = ReplicatedStorage:WaitForChild("Shared")
-- any: this module reads keys (Config.Footsteps, the Step sounds) that Config may not have yet
local Config = require(Shared:WaitForChild("Config")) :: any
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local Footsteps = {}

local noiseCfg = Config.Noise or {}
local playerCfg = Config.Player or {}
local lobbyCfg = Config.Lobby or {}

local DEFAULTS = {
	Volume = 0.5, -- a walking step
	SprintVolume = 0.8, -- a running step
	SlowVolumeScale = 0.6, -- creeping (carrying the pot: 6) is quieter, down to this share of Volume
	SprintSpeed = noiseCfg.SprintSpeedThreshold or 13, -- faster than this (studs/s) = running, as the ghost hears it
	WalkSpeed = playerCfg.WalkSpeed or 10, -- the normal walk (studs/s)
	RunSpeed = playerCfg.SprintSpeed or 17, -- a full run (studs/s)
	StepsPerStudWalk = 0.2, -- at WalkSpeed: 10 * 0.2 = 2 steps a second
	StepsPerStudSprint = 0.175, -- at RunSpeed the strides are longer: 17 * 0.175 = about 3 steps a second
	MinSpeed = 1.5, -- slower than this (studs/s) counts as standing still
	FirstStep = 0.6, -- setting off, the first step comes after (1 - this) of a stride, not a whole one
	SpeedSmoothing = 0.15, -- seconds; other players' positions arrive in small jumps
	-- put somewhere, not walking: moved further in one frame than TeleportSpeedFactor times a full run
	-- would take you in that frame, with that distance kept between TeleportMinStuds (other players'
	-- positions arrive in small jumps, about 1 stud at a full run) and TeleportStuds (a long hitch)
	TeleportSpeedFactor = 3,
	TeleportMinStuds = 2,
	TeleportStuds = 8,
	-- after being held in place (anchored, Hidden, Downed, dead) or put somewhere, moves count as
	-- walking again only this many seconds later: the server lets go of a hiding player by moving
	-- them to the spot's exit (2.75 to 10 studs) in the same frame, and revives in the hall the same way
	SettleTime = 0.3,
	GroundReach = 1.2, -- no floor within this many studs under the feet = in the air: no step
	RollOffMin = 6, -- full volume up to this many studs from the listener
	RollOffMax = 40, -- silent from here on
	PitchJitter = 0.08, -- each step's pitch is 1 +- this
	VolumeJitter = 0.1, -- and its volume 1 +- this share
	-- floors that sound like concrete (Enum.Material names); every other material sounds like tile
	ConcreteMaterials = { "Concrete", "Pavement", "Asphalt", "Slate", "Basalt", "Ground", "Brick", "Cobblestone", "Rock" },
	-- wet floor, as boxes { xMin, xMax, zMin, zMax } on the flat's floor level: the rain blows in 6 studs
	-- past the corridor's two open ends (the grilles at x = -60.5 and 60.5, between its walls at z -40..-28)
	WetZones = {
		{ -66.5, -54.5, -40, -28 },
		{ 54.5, 66.5, -40, -28 },
	},
	WetFloorY = 0, -- the zones are on this floor level, give or take WetFloorYRange (not the lobby under it)
	WetFloorYRange = 3,
}

-- DEFAULTS with Config.Footsteps on top (only keys we know, with the same kind of value)
local cfg = table.clone(DEFAULTS)
do
	local custom = Config.Footsteps
	if type(custom) == "table" then
		for key, value in custom do
			local default = (DEFAULTS :: any)[key]
			if default ~= nil and type(value) == type(default) then
				(cfg :: any)[key] = value
			end
		end
	end
end

local SURFACES = { "tile", "concrete", "wet" }
local SOUND_KEYS: { [string]: { string } } = {
	tile = { "StepTile1", "StepTile2", "StepTile3", "StepTile4", "StepTile5" },
	concrete = { "StepConcrete1", "StepConcrete2", "StepConcrete3", "StepConcrete4", "StepConcrete5" },
	wet = { "StepWet1", "StepWet2", "StepWet3", "StepWet4", "StepWet5" },
}

-- cfg.ConcreteMaterials as a set (a misspelt name in Config.Footsteps is skipped with a warning)
local CONCRETE: { [Enum.Material]: boolean } = {}
for _, name in cfg.ConcreteMaterials do
	local ok, material = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	if ok and typeof(material) == "EnumItem" then
		CONCRETE[material] = true
	else
		warn("[Footsteps] not a material:", name)
	end
end

-- cfg.WetZones, checked: only boxes of four numbers are kept
type Zone = { xMin: number, xMax: number, zMin: number, zMax: number }
local WET_ZONES: { Zone } = {}
for _, box in cfg.WetZones do
	if type(box) == "table" and type(box[1]) == "number" and type(box[2]) == "number"
		and type(box[3]) == "number" and type(box[4]) == "number"
	then
		table.insert(WET_ZONES, {
			xMin = math.min(box[1], box[2]),
			xMax = math.max(box[1], box[2]),
			zMin = math.min(box[3], box[4]),
			zMax = math.max(box[3], box[4]),
		})
	end
end

-- Humanoid states with no footsteps (falling, jumping, sitting, lying, climbing, swimming, dead)
local SILENT_STATES: { [Enum.HumanoidStateType]: boolean } = {
	[Enum.HumanoidStateType.Freefall] = true,
	[Enum.HumanoidStateType.Jumping] = true,
	[Enum.HumanoidStateType.FallingDown] = true,
	[Enum.HumanoidStateType.Flying] = true,
	[Enum.HumanoidStateType.Seated] = true,
	[Enum.HumanoidStateType.PlatformStanding] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Climbing] = true,
	[Enum.HumanoidStateType.Swimming] = true,
	[Enum.HumanoidStateType.Dead] = true,
}

-- One character we play steps for. humanoid/root/feet stay nil until its parts have arrived.
type Record = {
	player: Player,
	character: Model,
	humanoid: Humanoid?,
	root: BasePart?,
	feet: Attachment?, -- under the root, at floor level: the steps play from here
	sounds: { [string]: Sound }, -- Config.Sounds key -> its Sound at these feet (the pool)
	rootConns: { RBXScriptConnection }, -- connections on the current root part and its "Running" sound
	conns: { RBXScriptConnection }, -- connections on the character
	lastKey: string?, -- the variation played last, never played twice in a row
	lastPos: Vector3?,
	speed: number, -- smoothed speed along the floor, studs/s
	phase: number, -- 0..1 through the current stride; a step plays at 1
	settleUntil: number, -- os.clock(): moves before this are the server's, not steps (see SettleTime)
}

local rng = Random.new()
local mode = "Game"
local sprintAt = cfg.SprintSpeed
local variants: { [string]: { string } } = {} -- surface -> the Config.Sounds keys it plays (fallbacks applied)
local records: { [Player]: Record } = {}
local playerConns: { [Player]: { RBXScriptConnection } } = {}
local wetParts: { [BasePart]: boolean } = {} -- every WetFloor / Puddle part in the workspace
local started = false

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true -- skip parts you walk through (zone boxes, grille bars, decals laid on the floor)


-- Which keys each surface plays. Returns every key that has an id (none = no footsteps at all).
local function buildVariants(): { string }
	local found: { [string]: { string } } = {}
	local all: { string } = {}
	for _, surface in SURFACES do
		local keys: { string } = {}
		for _, key in SOUND_KEYS[surface] do
			if SoundUtil.has(key) then
				table.insert(keys, key)
				table.insert(all, key)
			end
		end
		found[surface] = keys
	end
	for _, surface in SURFACES do
		local keys = found[surface]
		if #keys == 0 then
			keys = found.tile -- a surface without its own sounds uses the tile ones ...
			if #keys == 0 then
				for _, other in SURFACES do -- ... or, without those, the first surface that has some
					if #found[other] > 0 then
						keys = found[other]
						break
					end
				end
			end
		end
		variants[surface] = keys
	end
	return all
end

-- One silent, never-played Sound per footstep id stays in SoundService all game: a Sound whose id is
-- not loaded starts about 0.5 s late (see SoundUtil.preloadAll, which the lobby does not run).
local function keepLoaded(keys: { string })
	local folder = Instance.new("Folder")
	folder.Name = "FootstepSounds"
	local sounds: { Instance } = {}
	for _, key in keys do
		for _, take in SoundUtil.takes(key) do
			local sound = Instance.new("Sound")
			sound.Name = key
			sound.SoundId = take.id
			sound.Volume = 0
			sound.Parent = folder
			table.insert(sounds, sound)
		end
	end
	folder.Parent = SoundService
	task.spawn(function()
		local ok, err = pcall(function()
			ContentProvider:PreloadAsync(sounds)
		end)
		if not ok then
			warn("[Footsteps] preload failed:", err)
		end
	end)
end

-- The step ray never stops on a character (your own legs, a teammate in front of you).
local function refreshFilter()
	local list: { Instance } = {}
	for _, rec in records do
		table.insert(list, rec.character)
	end
	rayParams.FilterDescendantsInstances = list
end

-- Roblox's own footsteps: the "Running" sound the default character sound script makes under the
-- root part (a Sound, or an AudioPlayer with the new audio API). Muted here and kept muted.
local function muteDefault(rec: Record, child: Instance)
	if child.Name ~= "Running" or not (child:IsA("Sound") or child:IsA("AudioPlayer")) then
		return
	end
	local sound = child :: any
	sound.Volume = 0
	table.insert(
		rec.rootConns,
		child:GetPropertyChangedSignal("Volume"):Connect(function()
			if sound.Volume ~= 0 then
				sound.Volume = 0
			end
		end)
	)
end

-- Puts the feet attachment (and with it the sound pool) on this root part, dropping the old one.
local function bindRoot(rec: Record, root: BasePart)
	for _, conn in rec.rootConns do
		conn:Disconnect()
	end
	table.clear(rec.rootConns)
	if rec.feet then
		rec.feet:Destroy() -- its Sounds go with it
	end
	table.clear(rec.sounds)
	rec.root = root
	rec.lastPos = nil
	rec.speed = 0
	rec.phase = cfg.FirstStep

	local feet = Instance.new("Attachment")
	feet.Name = "Footsteps"
	feet.Position = Vector3.new(0, -3, 0) -- a standard character's floor; step() keeps it right
	feet.Parent = root
	rec.feet = feet

	for _, child in root:GetChildren() do
		muteDefault(rec, child)
	end
	table.insert(
		rec.rootConns,
		root.ChildAdded:Connect(function(child)
			muteDefault(rec, child)
		end)
	)
end

-- (Re)finds the character's Humanoid and HumanoidRootPart. Only called while one is missing: the
-- parts can arrive after the model, and a root part can be streamed out and back.
local function rebind(rec: Record): boolean
	local character = rec.character
	local humanoid = rec.humanoid
	if not humanoid or not humanoid.Parent then
		rec.humanoid = character:FindFirstChildOfClass("Humanoid")
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	if root ~= rec.root then
		bindRoot(rec, root :: BasePart)
	end
	return rec.humanoid ~= nil
end

local function drop(player: Player)
	local rec = records[player]
	if not rec then
		return
	end
	records[player] = nil
	for _, conn in rec.rootConns do
		conn:Disconnect()
	end
	for _, conn in rec.conns do
		conn:Disconnect()
	end
	table.clear(rec.rootConns)
	table.clear(rec.conns)
	if rec.feet then
		rec.feet:Destroy()
		rec.feet = nil
	end
	table.clear(rec.sounds)
	refreshFilter()
end

local function attach(player: Player, character: Model)
	drop(player)
	local rec: Record = {
		player = player,
		character = character,
		humanoid = nil,
		root = nil,
		feet = nil,
		sounds = {},
		rootConns = {},
		conns = {},
		lastKey = nil,
		lastPos = nil,
		speed = 0,
		phase = cfg.FirstStep,
		settleUntil = 0,
	}
	records[player] = rec
	refreshFilter()
	-- A character taken away without CharacterRemoving (a script destroyed it or set player.Character
	-- to something else) is dropped too. Not one that is only away for a while: with StreamingEnabled
	-- a far teammate's model is parented to nil and the SAME model comes back later, with no new
	-- CharacterAdded, so it is kept while it is still player.Character. Away, it does not move, so it
	-- makes no steps; back somewhere else, the jump counts as being put there, not as a step.
	table.insert(
		rec.conns,
		character.AncestryChanged:Connect(function()
			if not character:IsDescendantOf(game) and records[player] == rec and player.Character ~= character then
				drop(player)
			end
		end)
	)
	rebind(rec) -- the parts may not be here yet: the Heartbeat keeps looking for them
end

local function track(player: Player)
	if playerConns[player] then
		return
	end
	playerConns[player] = {
		player.CharacterAdded:Connect(function(character)
			attach(player, character)
		end),
		player.CharacterRemoving:Connect(function(character)
			local rec = records[player]
			if rec and rec.character == character then
				drop(player)
			end
		end),
	}
	if player.Character then
		attach(player, player.Character)
	end
end

local function untrack(player: Player)
	drop(player)
	local conns = playerConns[player]
	if conns then
		for _, conn in conns do
			conn:Disconnect()
		end
	end
	playerConns[player] = nil
end

-- WET FLOORS ------------------------------------------------------------

local function isWetName(name: string): boolean
	return name == "WetFloor" or name == "Puddle"
end

local function noteWet(inst: Instance)
	if isWetName(inst.Name) and inst:IsA("BasePart") then
		wetParts[inst :: BasePart] = true
	end
end

-- Is this floor point on a WetFloor / Puddle part? They are flat, so their thinnest side is "up":
-- the point must be inside the outline and no further than GroundReach above or below it.
local function onWetPatch(point: Vector3): boolean
	for part in wetParts do
		if not part.Parent then
			wetParts[part] = nil
			continue
		end
		local p = part.CFrame:PointToObjectSpace(point)
		local half = part.Size / 2
		local x, y, z = math.abs(p.X), math.abs(p.Y), math.abs(p.Z)
		local inside
		if half.X <= half.Y and half.X <= half.Z then
			-- lying on its X side, like the Puddle cylinders (a round outline)
			local round = part:IsA("Part") and (part :: Part).Shape == Enum.PartType.Cylinder
			local radius = math.min(half.Y, half.Z)
			inside = x <= half.X + cfg.GroundReach
				and (if round then p.Y * p.Y + p.Z * p.Z <= radius * radius else y <= half.Y and z <= half.Z)
		elseif half.Y <= half.Z then
			inside = y <= half.Y + cfg.GroundReach and x <= half.X and z <= half.Z
		else
			inside = z <= half.Z + cfg.GroundReach and x <= half.X and y <= half.Y
		end
		if inside then
			return true
		end
	end
	return false
end

-- In one of the wet zones (by default: the corridor, within 6 studs of either open end)?
local function inWetZone(point: Vector3): boolean
	if math.abs(point.Y - cfg.WetFloorY) > cfg.WetFloorYRange then
		return false
	end
	for _, zone in WET_ZONES do
		if point.X >= zone.xMin and point.X <= zone.xMax and point.Z >= zone.zMin and point.Z <= zone.zMax then
			return true
		end
	end
	return false
end

local function surfaceAt(hit: RaycastResult): string
	if mode == "Lobby" then
		return "concrete" -- the ground-floor parking
	end
	local point = hit.Position
	if isWetName(hit.Instance.Name) or inWetZone(point) or onWetPatch(point) then
		return "wet"
	end
	return if CONCRETE[hit.Material] then "concrete" else "tile"
end

-- STEPS -----------------------------------------------------------------

-- A random variation, never the one played last (when there is another to choose).
local function pick(keys: { string }, last: string?): string
	local count = #keys
	local lastIndex = if last then table.find(keys, last) else nil
	if count > 1 and lastIndex then
		local i = rng:NextInteger(1, count - 1)
		if i >= lastIndex then
			i += 1
		end
		return keys[i]
	end
	return keys[rng:NextInteger(1, count)]
end

-- This character's Sound for one variation, made the first time it is needed (the pool).
local function soundFor(rec: Record, feet: Attachment, key: string): Sound?
	local sound = rec.sounds[key]
	if not sound then
		sound = SoundUtil.make(feet, key, {
			Volume = 0,
			RollOffMode = Enum.RollOffMode.InverseTapered,
			RollOffMinDistance = cfg.RollOffMin,
			RollOffMaxDistance = cfg.RollOffMax,
		})
		if sound then
			rec.sounds[key] = sound
		end
	end
	return sound
end

-- How far the floor is below the bottom of the root part.
local function legLength(humanoid: Humanoid): number
	if humanoid.RigType == Enum.HumanoidRigType.R15 then
		return humanoid.HipHeight
	end
	return 2 + humanoid.HipHeight -- R6: the legs hang 2 studs below the torso
end

-- One footfall. Returns false when there is no floor under the feet (in the air): nothing plays.
local function step(rec: Record, root: BasePart, humanoid: Humanoid, feet: Attachment, speed: number): boolean
	local down = root.Size.Y / 2 + legLength(humanoid)
	local hit = workspace:Raycast(root.Position, Vector3.new(0, -(down + cfg.GroundReach), 0), rayParams)
	if not hit then
		return false
	end
	local camera = workspace.CurrentCamera
	if camera and (camera.CFrame.Position - hit.Position).Magnitude > cfg.RollOffMax then
		return true -- too far away to hear: the step counts, nothing needs to play
	end
	local key = pick(variants[surfaceAt(hit)], rec.lastKey)
	rec.lastKey = key
	local sound = soundFor(rec, feet, key)
	if not sound then
		return true
	end
	feet.Position = Vector3.new(0, -down, 0)
	local volume = if speed >= sprintAt
		then cfg.SprintVolume
		else cfg.Volume * math.max(cfg.SlowVolumeScale, math.min(speed / cfg.WalkSpeed, 1))
	if rec.player and rec.player:GetAttribute("Crouching") == true then
		volume *= cfg.CrouchVolumeScale or 0.4 -- creeping
	end
	SoundUtil.setVolume(sound, volume * (1 + rng:NextNumber(-1, 1) * cfg.VolumeJitter))
	SoundUtil.setSpeed(sound, 1 + rng:NextNumber(-1, 1) * cfg.PitchJitter)
	sound.TimePosition = 0
	sound:Play()
	return true
end

-- Held in place by the server (hiding, down, dead): no steps, and the server moves the character
-- when it lets go.
local function held(rec: Record, root: BasePart, humanoid: Humanoid): boolean
	return root.Anchored
		or humanoid.Health <= 0
		or rec.player:GetAttribute("Hidden") == true
		or rec.player:GetAttribute("Downed") == true
end

-- Off the floor or not on its feet (jumping, falling, sitting, climbing, swimming...): no steps.
local function silent(humanoid: Humanoid): boolean
	return humanoid.Sit or SILENT_STATES[humanoid:GetState()] == true
end

-- Every frame, every character: how far it moved along the floor, and a step each stride.
local function update(dt: number)
	local now = os.clock()
	for _, rec in records do
		local current = rec.root
		local currentHumanoid = rec.humanoid
		if not (current and current.Parent and currentHumanoid and currentHumanoid.Parent) and not rebind(rec) then
			continue -- still loading, or streamed out
		end
		local root = rec.root :: BasePart
		local humanoid = rec.humanoid :: Humanoid
		local feet = rec.feet :: Attachment

		local pos = root.Position
		local last = rec.lastPos
		rec.lastPos = pos
		if not last or dt <= 0 then
			continue
		end
		local dx, dz = pos.X - last.X, pos.Z - last.Z
		local moved = math.sqrt(dx * dx + dz * dz)
		-- further than anyone runs in this frame's time = put somewhere (respawn, a pull into the hall)
		local farthest =
			math.min(cfg.TeleportStuds, math.max(cfg.TeleportMinStuds, cfg.RunSpeed * cfg.TeleportSpeedFactor * dt))
		if moved > farthest or held(rec, root, humanoid) then
			-- the server's moves come now or in the next moment (leaving a hiding spot: unanchored,
			-- moved to its exit and Hidden cleared in one frame), so they are not counted either
			rec.settleUntil = now + cfg.SettleTime
		end
		if now < rec.settleUntil then
			rec.speed = 0
			rec.phase = cfg.FirstStep
			continue
		end
		rec.speed += (moved / dt - rec.speed) * math.min(1, dt / cfg.SpeedSmoothing)
		local speed = rec.speed
		if speed < cfg.MinSpeed or silent(humanoid) then
			rec.phase = cfg.FirstStep
			continue
		end
		-- steps per stud slides from the walk's to the run's as the speed goes up
		local run = math.clamp((speed - cfg.WalkSpeed) / math.max(cfg.RunSpeed - cfg.WalkSpeed, 0.01), 0, 1)
		rec.phase += moved * (cfg.StepsPerStudWalk + (cfg.StepsPerStudSprint - cfg.StepsPerStudWalk) * run)
		if rec.phase >= 1 then
			rec.phase = math.min(rec.phase - 1, 0.5) -- after a hitch: one step, not a burst
			if not step(rec, root, humanoid, feet, speed) then
				rec.phase = cfg.FirstStep -- in the air: try again soon, so the landing is heard
			end
		end
	end
end

-- mode: "Lobby" or "Game" (ReplicatedStorage attribute ServerMode)
function Footsteps.init(serverMode: string)
	if started then
		return
	end
	started = true
	mode = if serverMode == "Lobby" then "Lobby" else "Game"

	local keys = buildVariants()
	if #keys == 0 then
		return -- no footstep sounds in Config.Sounds yet: leave Roblox's own footsteps alone
	end
	keepLoaded(keys)

	if mode == "Lobby" then
		-- nobody runs in the lobby, and everybody walks at Config.Lobby.WalkSpeed (16), which is above
		-- the game's running speed: keep that the walking volume
		sprintAt = math.max(cfg.SprintSpeed, (lobbyCfg.WalkSpeed or 16) + 2)
	else
		-- the wet floors: found once now, then kept up to date (a spilled brass pot leaves a new Puddle)
		for _, inst in workspace:GetDescendants() do
			noteWet(inst)
		end
		workspace.DescendantAdded:Connect(noteWet)
		workspace.DescendantRemoving:Connect(function(inst)
			if wetParts[inst :: any] then
				wetParts[inst :: any] = nil
			end
		end)
	end

	for _, player in Players:GetPlayers() do
		track(player)
	end
	Players.PlayerAdded:Connect(track)
	Players.PlayerRemoving:Connect(untrack)
	RunService.Heartbeat:Connect(update)
end

return Footsteps
