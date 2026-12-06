-- Scares: scripted director + repeat pool for small creepy things around the flat.
-- They never hurt anyone. Per-player tracking ensures each player experiences all six kinds
-- (Door, Whisper, Anklets, Footprints, Peek, Mirror) once per night before repeats, with
-- condition helpers (leaving a nearby door ajar before Door/Peek, choosing Mirror near a
-- mirror, retrying instead of burning slots) and phase-scaled pacing.
-- Door, Footprints and Anklets happen in the world; Mirror, Whisper and Peek are sent to that
-- player via the "WorldScare" remote (and client reports showing/done/missed back).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local Modules = script.Parent
local State = require(Modules:WaitForChild("State"))
local Doors = require(Modules:WaitForChild("Doors"))
local Ghost = require(Modules:WaitForChild("Ghost"))
local Lights = require(Modules:WaitForChild("Lights"))
local StoreShift = require(Modules:WaitForChild("StoreShift"))

local Scares = {}

local cfg = Config.WorldScares
local map: Instance
local folder: Folder -- footprints and anklet sounds live here, cleared at the end of a night
local running = 0 -- bumped on start/stop so an old loop knows to quit
local lastKind: string? = nil -- used only by manual Scares.trigger()
local random = Random.new()
local externalBusyCheck: ((Player) -> boolean)? = nil

type PlayerState = {
	deck: { string },
	seen: { [string]: boolean },
	lastKind: string?,
	nextAt: number,
	pendingKind: string?,
	pendingUntil: number,
	showing: boolean,
	helpingDoor: boolean,
}

local playerStates: { [Player]: PlayerState } = {}
local lastScareAt: { [Player]: number } = {} -- last WorldScare or phantom scare per player
local lastGlobalWorldScareAt = 0
local storyBeatBusyUntil = 0 -- keeps random scares away while a scripted step beat plays

local DEFAULT_DECK = { "Door", "Whisper", "Anklets", "Footprints", "Peek", "Mirror" }
local CLIENT_WAITED = { Mirror = true, Peek = true }
local FORWARD_ANGLES = { 0, 25, -25, 50, -50, 80, -80 }
local ALL_ANGLES = { 0, 25, -25, 50, -50, 80, -80, 120, -120, 180 }

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root then
		return nil
	end
	return root :: BasePart
end

-- Can this player get a scare right now? (alive, standing, not hiding, not post-revive grace)
local function canScare(player: Player): boolean
	return rootOf(player) ~= nil
		and player:GetAttribute("Downed") ~= true
		and player:GetAttribute("Hidden") ~= true
		and player:GetAttribute("BreathSearch") ~= true
		and player:GetAttribute("SearchIncoming") ~= true
		and (player:GetAttribute("GraceUntil") or 0) <= workspace:GetServerTimeNow()
end

local function ghostBusy(): boolean
	return Ghost.isBusy()
end

local function isExternalBusy(player: Player): boolean
	return externalBusyCheck ~= nil and externalBusyCheck(player)
end

local function phaseGap(): number
	local idx = State.get("NightPhase") or 1
	local phase = Config.Phases and Config.Phases[idx]
	local minGap = (phase and phase.WorldScareMinGap) or cfg.MinGap
	local maxGap = (phase and phase.WorldScareMaxGap) or cfg.MaxGap
	return random:NextNumber(minGap, math.max(minGap, maxGap))
end

local function isPending(st: PlayerState): boolean
	if st.pendingKind == nil then
		return false
	end
	if os.clock() >= st.pendingUntil then
		local wasShowing = st.showing
		st.pendingKind = nil
		st.showing = false
		st.helpingDoor = false
		st.pendingUntil = 0
		st.nextAt = os.clock() + if wasShowing then phaseGap() else cfg.RetrySeconds
		return false
	end
	return true
end

local function makePlayerState(delaySeconds: number): PlayerState
	local deck = table.clone(cfg.Deck or DEFAULT_DECK)
	return {
		deck = deck,
		seen = {},
		lastKind = nil,
		nextAt = os.clock() + delaySeconds,
		pendingKind = nil,
		pendingUntil = 0,
		showing = false,
		helpingDoor = false,
	}
end

local function markDelivered(player: Player, st: PlayerState, kind: string)
	st.seen[kind] = true
	local idx = table.find(st.deck, kind)
	if idx then
		table.remove(st.deck, idx)
	end
	st.lastKind = kind
	lastScareAt[player] = os.clock()
end

local function rayParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { folder }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	local model = Ghost.getModel()
	if model then
		table.insert(ignore, model)
	end
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	return params
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function someoneNearDoor(doorPos: Vector3, keepClear: number): boolean
	for _, p in Players:GetPlayers() do
		local r = rootOf(p)
		if r and flat(r.Position - doorPos).Magnitude < keepClear then
			return true
		end
	end
	return false
end

------------------------------------------------------------------ Door & Peek helpers
local function findOpenDoorNames(player: Player, minDist: number, maxDist: number, keepClear: number): { string }
	local root = rootOf(player)
	local doorsFolder = map:FindFirstChild("Doors")
	if not root or not doorsFolder then
		return {}
	end
	local options = {}
	for _, door in doorsFolder:GetChildren() do
		if door:IsA("BasePart") and Doors.isOpen(door.Name) then
			local d = flat(door.Position - root.Position).Magnitude
			if d >= minDist and d <= maxDist and not someoneNearDoor(door.Position, keepClear) then
				table.insert(options, door.Name)
			end
		end
	end
	return options
end

-- Find a closed, unlocked interior door near `player` that the director can crack open ajar.
local function findClosedUnlockedDoor(player: Player, minDist: number, maxDist: number, preferAhead: boolean): string?
	local root = rootOf(player)
	local doorsFolder = map:FindFirstChild("Doors")
	if not root or not doorsFolder then
		return nil
	end
	local look = flat(root.CFrame.LookVector)
	look = if look.Magnitude > 0.01 then look.Unit else Vector3.new(0, 0, -1)
	local bestName: string? = nil
	local bestScore = -math.huge
	for _, door in doorsFolder:GetChildren() do
		if
			door:IsA("BasePart")
			and door.Name ~= "Door_Front"
			and door.Name ~= "Door_Pooja"
			and not Doors.isOpen(door.Name)
			and not Doors.isLocked(door.Name)
		then
			local delta = flat(door.Position - root.Position)
			local d = delta.Magnitude
			if d >= minDist and d <= maxDist and not someoneNearDoor(door.Position, cfg.Door.KeepClear) then
				local dot = if d > 0.01 then look:Dot(delta / d) else 0
				local score = (if preferAhead then dot * 10 else 0) - d * 0.1
				if score > bestScore then
					bestScore = score
					bestName = door.Name
				end
			end
		end
	end
	return bestName
end

local function scareDoor(player: Player): boolean
	local c = cfg.Door
	local options = findOpenDoorNames(player, c.MinDistance, c.MaxDistance, c.KeepClear)
	if #options == 0 then
		return false
	end
	-- byGhost = true: it creaks, but the ghost does not come to check the sound
	Doors.setOpen(options[random:NextInteger(1, #options)], false, false, true, c.CloseSeconds)
	return true
end

------------------------------------------------------------------ Footprints
-- One bare wet foot: the ball of the foot and the heel, two flat ovals (`at` faces the way she walks).
local function makePrint(at: CFrame): { BasePart }
	local c = cfg.Footprints
	local parts = {}
	for _, piece in {
		{ size = Vector3.new(c.Width, 0.04, c.Length * 0.58), offset = -c.Length * 0.2 }, -- ball of the foot (front)
		{ size = Vector3.new(c.Width * 0.72, 0.04, c.Length * 0.36), offset = c.Length * 0.32 }, -- heel (back)
	} do
		local p = Instance.new("Part")
		p.Name = "WetFootprint"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Size = piece.size
		p.Color = c.Color
		p.Material = Enum.Material.Glass
		p.Reflectance = 0.35
		p.Transparency = 1
		p.CFrame = at * CFrame.new(0, 0, piece.offset)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere -- a flat oval
		mesh.Parent = p
		p.Parent = folder
		TweenService:Create(p, TweenInfo.new(0.25), { Transparency = c.Transparency }):Play()
		table.insert(parts, p)
	end
	return parts
end

local function scareFootprints(player: Player, forwardOnly: boolean?): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	local c = cfg.Footprints
	local params = rayParams()
	local look = flat(root.CFrame.LookVector)
	look = if look.Magnitude > 0.01 then look.Unit else Vector3.new(0, 0, -1)
	local waist = root.Position
	-- find a clear line on the floor leading to you, in front of you if we can (so you watch them come)
	local needed = c.Steps * c.Stride + c.StopShort
	local best: Vector3? = nil
	local bestLength = 0
	local angles = if forwardOnly then FORWARD_ANGLES else ALL_ANGLES
	for _, degrees in angles do
		local dir = CFrame.Angles(0, math.rad(degrees), 0):VectorToWorldSpace(look)
		local hit = workspace:Raycast(waist, dir * needed, params)
		local length = if hit then (hit.Position - waist).Magnitude - 1 else needed
		if length >= needed - 0.01 then
			best, bestLength = dir, length
			break
		elseif length > bestLength then
			best, bestLength = dir, length
		end
	end
	local steps = if best then math.min(c.Steps, math.floor((bestLength - c.StopShort) / c.Stride)) else 0
	if not best or steps < c.MinSteps then
		return false
	end
	local dir = best :: Vector3
	local walk = -dir -- the feet walk toward you
	task.spawn(function()
		local prints = {}
		for i = steps, 1, -1 do -- far ones first
			local spot = waist + dir * (c.StopShort + (i - 1) * c.Stride)
			local side = walk:Cross(Vector3.yAxis).Unit * (if i % 2 == 0 then c.Gap else -c.Gap)
			spot += side
			local down = workspace:Raycast(spot + Vector3.new(0, 1, 0), Vector3.new(0, -8, 0), params)
			if down then
				local floor = down.Position + Vector3.new(0, 0.03, 0)
				local turn = math.rad(random:NextNumber(-8, 8))
				local cf = CFrame.lookAt(floor, floor + walk) * CFrame.Angles(0, turn, 0)
				table.insert(prints, makePrint(cf))
			end
			task.wait(c.StepSeconds)
		end
		task.wait(c.HoldSeconds)
		for _, foot in prints do -- they dry away, the oldest first
			for _, p in foot do
				if p.Parent then
					TweenService:Create(p, TweenInfo.new(c.FadeSeconds), { Transparency = 1 }):Play()
					Debris:AddItem(p, c.FadeSeconds + 0.5)
				end
			end
			task.wait(0.3)
		end
	end)
	return true
end

------------------------------------------------------------------ Anklets
local function scareAnklets(player: Player): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	local c = cfg.Anklets
	local angle = random:NextNumber(0, math.pi * 2)
	local away = Vector3.new(math.cos(angle), 0, math.sin(angle))
	local across = away:Cross(Vector3.yAxis)
	local middle = root.Position + away * random:NextNumber(c.MinDistance, c.MaxDistance)
	local from = middle - across * c.Travel / 2
	local to = middle + across * c.Travel / 2
	local carrier = Instance.new("Part")
	carrier.Name = "AnkletSound"
	carrier.Anchored = true
	carrier.CanCollide = false
	carrier.CanQuery = false
	carrier.CanTouch = false
	carrier.Transparency = 1
	carrier.Size = Vector3.new(0.2, 0.2, 0.2)
	carrier.Position = Vector3.new(from.X, 0.5, from.Z) -- at her feet
	carrier.Parent = folder
	local sound = SoundUtil.make(carrier, "Kolusu", { Looped = true, Volume = c.Volume, RollOffMaxDistance = 45 })
	if not sound then
		carrier:Destroy()
		return false
	end
	sound:Play()
	TweenService:Create(carrier, TweenInfo.new(c.Seconds, Enum.EasingStyle.Linear), { Position = Vector3.new(to.X, 0.5, to.Z) }):Play()
	task.delay(c.Seconds, function()
		-- the steps stop... then the jingle fades out where she stood
		TweenService:Create(sound, TweenInfo.new(0.8), { Volume = 0 }):Play()
		Debris:AddItem(carrier, 1)
	end)
	return true
end

------------------------------------------------------------------ Mirror / Whisper / Peek (client side)
local mirrors: { BasePart } = {}

local function findNearbyMirrors(player: Player): { BasePart }
	local root = rootOf(player)
	if not root then
		return {}
	end
	local options = {}
	for _, mirror in mirrors do
		if mirror.Parent and (mirror.Position - root.Position).Magnitude <= cfg.Mirror.MaxDistance then
			table.insert(options, mirror)
		end
	end
	return options
end

local function scareMirror(player: Player, deadline: number?): boolean
	local options = findNearbyMirrors(player)
	if #options == 0 then
		return false
	end
	State.Remotes.WorldScare:FireClient(player, "Mirror", options[random:NextInteger(1, #options)], deadline)
	return true
end

local function scareWhisper(player: Player, subtitle: string?): boolean
	State.Remotes.WorldScare:FireClient(player, "Whisper", subtitle)
	return true
end

local function scarePeek(player: Player): boolean
	State.Remotes.WorldScare:FireClient(player, "Peek")
	return true
end

-- Directed wet bare footprints from `fromPos` toward `toPos` (e.g. from the balcony saree into the flat).
local function scareFootprintsTrail(fromPos: Vector3, toPos: Vector3): boolean
	local c = cfg.Footprints
	local params = rayParams()
	local delta = flat(toPos - fromPos)
	local dist = delta.Magnitude
	if dist < 2 then
		return false
	end
	local dir = delta.Unit
	local steps = math.clamp(math.ceil(dist / c.Stride) + 1, c.MinSteps, 12)
	local round = running
	task.spawn(function()
		local prints = {}
		local playedStep = false
		for i = 1, steps do
			if round ~= running then
				return
			end
			local spot = fromPos + dir * (dist * (i - 1) / (steps - 1))
			local side = dir:Cross(Vector3.yAxis).Unit * (if i % 2 == 0 then c.Gap else -c.Gap)
			spot += side
			local down = workspace:Raycast(Vector3.new(spot.X, 4, spot.Z), Vector3.new(0, -10, 0), params)
			if down then
				local floor = down.Position + Vector3.new(0, 0.03, 0)
				local turn = math.rad(random:NextNumber(-6, 6))
				local cf = CFrame.lookAt(floor, floor + dir) * CFrame.Angles(0, turn, 0)
				local made = makePrint(cf)
				table.insert(prints, made)
				if not playedStep and made[1] then
					playedStep = true
					SoundUtil.playOnce(made[1], "StepWet1", { Volume = 0.55, RollOffMaxDistance = 40 })
				end
			end
			task.wait(0.32)
		end
		task.wait(c.HoldSeconds + 3)
		for _, foot in prints do
			for _, p in foot do
				if p.Parent then
					TweenService:Create(p, TweenInfo.new(c.FadeSeconds), { Transparency = 1 }):Play()
					Debris:AddItem(p, c.FadeSeconds + 0.5)
				end
			end
			task.wait(0.25)
		end
	end)
	return true
end

-- Her single silver kolusu walks slowly up behind `player` and stops right behind their neck.
local function scareAnkletsBehind(player: Player, whisperLine: string?): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	local look = flat(root.CFrame.LookVector)
	look = if look.Magnitude > 0.01 then look.Unit else Vector3.new(0, 0, -1)
	local behindDir = -look
	local params = rayParams()
	local hit = workspace:Raycast(root.Position, behindDir * 12, params)
	local startDist = if hit then math.max(4, hit.Distance - 1.2) else 11
	local fromPos = root.Position + behindDir * startDist
	local toPos = root.Position + behindDir * 2.2

	local carrier = Instance.new("Part")
	carrier.Name = "AnkletBeat"
	carrier.Anchored = true
	carrier.CanCollide = false
	carrier.CanQuery = false
	carrier.CanTouch = false
	carrier.Transparency = 1
	carrier.Size = Vector3.new(0.2, 0.2, 0.2)
	carrier.Position = Vector3.new(fromPos.X, 0.5, fromPos.Z)
	carrier.Parent = folder

	local sound = SoundUtil.make(carrier, "Kolusu", { Looped = true, Volume = 0.7, PlaybackSpeed = 0.85, RollOffMaxDistance = 45 })
	if sound then
		sound:Play()
	end
	TweenService:Create(carrier, TweenInfo.new(3.4, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), {
		Position = Vector3.new(toPos.X, 0.5, toPos.Z),
	}):Play()
	task.delay(3.4, function()
		if sound then
			sound:Stop()
		end
		if carrier.Parent then
			SoundUtil.playOnce(carrier, "KolusuSettle", { Volume = 0.85, RollOffMaxDistance = 40 })
		end
		task.delay(0.45, function()
			if player.Parent and canScare(player) then
				scareWhisper(player, whisperLine)
			end
		end)
		Debris:AddItem(carrier, 3.5)
	end)
	return true
end

local KINDS: { [string]: (Player, boolean?) -> boolean } = {
	Door = scareDoor,
	Footprints = scareFootprints,
	Anklets = scareAnklets,
	Mirror = scareMirror,
	Whisper = scareWhisper,
	Peek = scarePeek,
}

------------------------------------------------------------------ Director helpers

-- Try to fire `kind` immediately (without opening a door ajar). Returns true if sent/started.
local function fireKind(player: Player, st: PlayerState, kind: string): boolean
	local fn = KINDS[kind]
	if not fn then
		return false
	end
	local ok: boolean
	if kind == "Footprints" and not st.seen.Footprints then
		ok = scareFootprints(player, true)
	elseif kind == "Peek" then
		-- Peek only fires directly if there is already an open door in Peek range
		local openDoors = findOpenDoorNames(player, cfg.Peek.MinDistance, cfg.Peek.MaxDistance, 1.5)
		if #openDoors == 0 then
			return false
		end
		ok = scarePeek(player)
	else
		ok = fn(player)
	end
	if not ok then
		return false
	end

	lastGlobalWorldScareAt = os.clock()
	if CLIENT_WAITED[kind] then
		local waitLimit = if kind == "Mirror" then cfg.Mirror.WaitSeconds else cfg.Peek.WaitSeconds
		st.pendingKind = kind
		st.showing = false
		st.pendingUntil = os.clock() + waitLimit + 6
	else
		markDelivered(player, st, kind)
		st.nextAt = os.clock() + phaseGap()
	end
	return true
end

-- Help Door or Peek happen by cracking a closed unlocked door ajar, then triggering after AjarLeadSeconds.
local function helpDoorOrPeek(player: Player, st: PlayerState, kind: string, myRun: number): boolean
	local minD = if kind == "Peek" then cfg.Peek.MinDistance else cfg.Door.MinDistance
	local maxD = if kind == "Peek" then cfg.Peek.MaxDistance else cfg.Door.MaxDistance
	local doorName = findClosedUnlockedDoor(player, minD, maxD, kind == "Peek")
	if not doorName then
		return false
	end
	local lead = cfg.AjarLeadSeconds or 3.5
	st.helpingDoor = true
	st.pendingKind = kind
	st.pendingUntil = os.clock() + lead + 2
	lastGlobalWorldScareAt = os.clock()
	Doors.setOpen(doorName, true, false, true)
	task.delay(lead, function()
		st.helpingDoor = false
		if st.pendingKind == kind then
			st.pendingKind = nil
			st.pendingUntil = 0
		end
		if running ~= myRun or State.get("Phase") ~= "Playing" or not player.Parent then
			return
		end
		if playerStates[player] ~= st then
			return
		end
		if not canScare(player) or ghostBusy() or isExternalBusy(player) then
			st.nextAt = os.clock() + cfg.RetrySeconds
			return
		end
		if not fireKind(player, st, kind) then
			st.nextAt = os.clock() + cfg.RetrySeconds
		end
	end)
	return true
end

local function runDirectorFor(player: Player, st: PlayerState, myRun: number)
	local now = os.clock()
	if now < storyBeatBusyUntil then
		st.nextAt = storyBeatBusyUntil + 2
		return
	end
	if isPending(st) then
		return
	end
	if not canScare(player) or ghostBusy() or isExternalBusy(player) then
		st.nextAt = now + cfg.RetrySeconds
		return
	end
	local minAnyGap = Config.Scares.MinAnyScareGap or 15
	if now - (lastScareAt[player] or 0) < minAnyGap then
		st.nextAt = now + math.max(2, minAnyGap - (now - (lastScareAt[player] or 0)))
		return
	end
	local globalGap = cfg.GlobalMinGap or 8
	if now - lastGlobalWorldScareAt < globalGap then
		st.nextAt = now + 3
		return
	end

	-- 1) Scripted deck phase: deliver every unseen kind once per player.
	if #st.deck > 0 then
		-- Opportunistic Mirror: when near a mirror and Mirror is still unseen, trigger it right now.
		if table.find(st.deck, "Mirror") and st.lastKind ~= "Mirror" and #findNearbyMirrors(player) > 0 then
			if fireKind(player, st, "Mirror") then
				return
			end
		end
		-- Walk the deck in emotional-arc order; skip any kind whose condition isn't met yet (retry later).
		for _, kind in st.deck do
			if kind == "Mirror" then
				if #findNearbyMirrors(player) > 0 and fireKind(player, st, "Mirror") then
					return
				end
			elseif kind == "Door" or kind == "Peek" then
				if fireKind(player, st, kind) then
					return
				end
				if helpDoorOrPeek(player, st, kind, myRun) then
					return
				end
			else
				if fireKind(player, st, kind) then
					return
				end
			end
		end
		st.nextAt = now + cfg.RetrySeconds
		return
	end

	-- 2) Weighted random repeat pool once this player has seen all 6 kinds.
	local pool = {}
	for name, weight in cfg.Weights do
		if name ~= st.lastKind and KINDS[name] and weight > 0 then
			table.insert(pool, { name = name, weight = weight })
		end
	end
	while #pool > 0 do
		local total = 0
		for _, entry in pool do
			total += entry.weight
		end
		local roll = random:NextNumber(0, total)
		local index = #pool
		for i, entry in pool do
			roll -= entry.weight
			if roll <= 0 then
				index = i
				break
			end
		end
		local name = pool[index].name
		table.remove(pool, index)
		if fireKind(player, st, name) then
			return
		end
		if (name == "Door" or name == "Peek") and helpDoorOrPeek(player, st, name, myRun) then
			return
		end
	end
	st.nextAt = now + cfg.RetrySeconds
end

-- PUBLIC API -----------------------------------------------------------------

-- External busy predicate (set by GameManager: RoutineManager.isPlayerBusy or holding lamp).
function Scares.setExternalBusyCheck(fn: (Player) -> boolean)
	externalBusyCheck = fn
end

-- True if `player` currently has an armed or active Peek/Mirror (or door being opened for one).
function Scares.hasPendingScare(player: Player): boolean
	local st = playerStates[player]
	return st ~= nil and isPending(st)
end

-- Busy guard shared with Config.Scares (phantom).
function Scares.canFirePhantom(player: Player): boolean
	if os.clock() < storyBeatBusyUntil then
		return false
	end
	if not canScare(player) or ghostBusy() or isExternalBusy(player) then
		return false
	end
	if Scares.hasPendingScare(player) then
		return false
	end
	local minAnyGap = Config.Scares.MinAnyScareGap or 15
	if os.clock() - (lastScareAt[player] or 0) < minAnyGap then
		return false
	end
	return true
end

function Scares.recordPhantomScare(player: Player)
	lastScareAt[player] = os.clock()
end

function Scares.storyBeatRemaining(): number
	return math.max(0, storyBeatBusyUntil - os.clock())
end

function Scares.tryStoryGap(player: Player?): boolean
	return player ~= nil and cfg.Enabled and Ghost.isHunting() and not ghostBusy()
		and canScare(player) and random:NextNumber() < Config.Story.GapScareChance and scareDoor(player)
end

function Scares.playSofaBeat(position: Vector3, target: Vector3)
	storyBeatBusyUntil = os.clock() + Config.Story.SofaStalkSeconds
	Ghost.playSofaStalk(position, target)
end

-- Scripted story beat per Night 1 step: runs through the scare director (busy guard,
-- one big scare at a time). Actor + nearby players share the beat; far players get a sound cue.
function Scares.playStoryBeat(stepId: string, actor: Player?, pos: Vector3?)
	local storyCfg = Config.Story or {}
	local busy = storyCfg.BeatBusySeconds or 6
	local nearStuds = storyCfg.CoopNearStuds or 28
	local now = os.clock()
	local deadline = workspace:GetServerTimeNow() + busy
	storyBeatBusyUntil = math.max(storyBeatBusyUntil, now + busy)
	lastGlobalWorldScareAt = now

	local allPlayers = Players:GetPlayers()
	local target: Player? = if actor and actor.Parent and rootOf(actor) then actor else nil
	local origin = pos or (if target and rootOf(target) then (rootOf(target) :: BasePart).Position else nil)
	if not target and origin then
		local bestDist = math.huge
		for _, p in allPlayers do
			local r = rootOf(p)
			if r and canScare(p) then
				local d = (r.Position - origin).Magnitude
				if d < bestDist then
					bestDist = d
					target = p
				end
			end
		end
	end
	if not origin and target and rootOf(target) then
		origin = (rootOf(target) :: BasePart).Position
	end

	local nearPlayers: { Player } = {}
	local farPlayers: { Player } = {}
	for _, p in allPlayers do
		local r = rootOf(p)
		if r and origin and (r.Position - origin).Magnitude <= nearStuds then
			table.insert(nearPlayers, p)
		elseif p ~= target then
			table.insert(farPlayers, p)
		end
	end
	if target and not table.find(nearPlayers, target) then
		table.insert(nearPlayers, target)
	end

	for _, p in nearPlayers do
		lastScareAt[p] = now
		local st = playerStates[p]
		if st then
			st.nextAt = math.max(st.nextAt, now + busy + 10)
		end
	end

	local function sendFarCue(soundKey: string, volume: number, subtitle: string)
		for _, p in farPlayers do
			State.Remotes.WorldScare:FireClient(p, "DistantCue", { sound = soundKey, volume = volume })
			State.notify(p, subtitle, "scare")
		end
	end

	if origin then
		Lights.flickerNear(origin, 24)
	end

	if stepId == "Key" then
		if target then
			if not scareDoor(target) then
				local doorName = findClosedUnlockedDoor(target, 4, 24, false)
				if doorName then
					Doors.setOpen(doorName, true, false, true)
				end
			end
			for _, p in nearPlayers do
				scareWhisper(p, "\"...why is it so cold...\"")
			end
		end
		sendFarCue("DoorCreak", 0.35, "A door creaks shut near the kitchen...")
	elseif stepId == "Milk" then
		if target then
			scareAnkletsBehind(target, "\"...watch the milk...\"")
			if origin then
				local r = rootOf(target)
				if r then
					local offset = r.CFrame.LookVector * -3
					local hit = workspace:Raycast(r.Position, offset, rayParams())
					if not hit then
						Ghost.showMoment(r.Position + offset, r.Position, 3.5)
					end
				end
			end
		end
		sendFarCue("KolusuSettle", 0.35, "Silver anklets walk through the kitchen... and stop.")
	elseif stepId == "Clock" then
		local interact = map and map:FindFirstChild("Interact")
		local clockPart = interact and interact:FindFirstChild("WallClock")
		if clockPart and clockPart:IsA("BasePart") then
			SoundUtil.playOnce(clockPart, "ClockChime", { Volume = 0.75, RollOffMaxDistance = 55 })
		end
		for _, p in nearPlayers do
			scareWhisper(p, storyCfg.ClockWhisperWord or "\"...OPEN...\"")
		end
		sendFarCue("ClockChime", 0.35, "The hall clock chimes once. Something whispers in the hall...")
	elseif stepId == "Homework" then
		if Doors.isOpen("Door_Study") == false and not Doors.isLocked("Door_Study") then
			Doors.setOpen("Door_Study", true, false, true)
		end
		for _, p in nearPlayers do
			State.Remotes.WorldScare:FireClient(p, "Peek", "Door_Study", deadline)
			scareWhisper(p, "Valli Miss… class is over.")
		end
		sendFarCue("DoorCreak", 0.3, "A door shifts in the study. Someone is watching the desk...")
	elseif stepId == "TVPicture" then
		for _, p in nearPlayers do
			scareWhisper(p, "\"...the screen remembers...\"")
		end
		if origin then
			Ghost.showMoment(origin + Vector3.new(4, 0, 0), origin, 3.0)
		end
		sendFarCue("TVOn", 0.3, "Static clears in the hall... and something breathes by the TV.")
	elseif stepId == "Washing" then
		local markers = map and map:FindFirstChild("Markers")
		local washMarker = markers and markers:FindFirstChild("Routine_Washing") :: BasePart?
		local doors = map and map:FindFirstChild("Doors")
		local balDoor = doors and doors:FindFirstChild("Door_Balcony") :: BasePart?
		if washMarker and balDoor then
			local doorway = balDoor:GetAttribute("ClosedCFrame")
			local pivot = if typeof(doorway) == "CFrame" then doorway.Position else balDoor.Position
			local towardFlat = flat(pivot - washMarker.Position).Unit
			scareFootprintsTrail(origin or washMarker.Position, pivot + towardFlat * 3)
		elseif target then
			scareFootprints(target, true)
		end
		sendFarCue("Thunder", 0.35, "Wet footsteps cross from the balcony into the flat.")
		for _, p in nearPlayers do
			State.notify(p, "Cold saree, bare footprints. Valli knocked at 403, but nobody opened.", "scare")
		end
	elseif stepId == "Garland" then
		local armedMirror = false
		if target and canScare(target) and #findNearbyMirrors(target) > 0 then
			armedMirror = scareMirror(target, deadline)
		end
		for _, p in nearPlayers do
			scareWhisper(p, "\"...never leave the lamp unlit...\"")
		end
		if not armedMirror and origin then
			Ghost.showMoment(origin + Vector3.new(0, 0, -5), origin, 3.0)
		end
		sendFarCue("Whisper", 0.3, "A cold whisper drifts out of Paati's bedroom...")
	elseif stepId == "Fuse" then
		if target then
			StoreShift.triggerFor(target)
		end
		for _, p in nearPlayers do
			scareWhisper(p, "\"...1:30 AM...\"")
		end
		sendFarCue("ShelfScrape", 0.35, "Something scrapes behind the racks in the store room...")
	elseif stepId == "Oil" then
		if target then
			StoreShift.triggerFor(target)
			scareDoor(target)
			scareWhisper(target, "\"...find the fire...\"")
		end
		sendFarCue("ShelfScrape", 0.3, "A carton scrapes in the dark near the store room...")
	end
end

-- Immediate manual trigger (used by Admin panel SCARES buttons).
-- Returns the kind that happened, or nil if none could (no open door nearby, no mirror nearby...).
function Scares.trigger(player: Player, kind: string?): string?
	if kind then
		local fn = KINDS[kind]
		if fn and fn(player) then
			lastKind = kind
			return kind
		end
		return nil
	end
	local pool = {}
	for name, weight in cfg.Weights do
		if name ~= lastKind and KINDS[name] and weight > 0 then
			table.insert(pool, { name = name, weight = weight })
		end
	end
	while #pool > 0 do
		local total = 0
		for _, entry in pool do
			total += entry.weight
		end
		local roll = random:NextNumber(0, total)
		local index = #pool
		for i, entry in pool do
			roll -= entry.weight
			if roll <= 0 then
				index = i
				break
			end
		end
		local name = pool[index].name
		table.remove(pool, index)
		if KINDS[name](player) then
			lastKind = name
			return name
		end
	end
	return nil
end

-- The night's scare loop: starts after the TV serial, stops when the night ends.
function Scares.start()
	if not cfg.Enabled or Config.Story.Guided then
		return
	end
	running += 1
	local myRun = running
	table.clear(playerStates)
	table.clear(lastScareAt)
	lastGlobalWorldScareAt = 0

	local stagger = cfg.PlayerStaggerSeconds or 8
	for i, player in Players:GetPlayers() do
		playerStates[player] = makePlayerState(cfg.FirstAfterSeconds + (i - 1) * stagger)
	end

	task.spawn(function()
		while running == myRun and State.get("Phase") == "Playing" do
			task.wait(1)
			if running ~= myRun or State.get("Phase") ~= "Playing" then
				return
			end
			local now = os.clock()
			for _, player in Players:GetPlayers() do
				local st = playerStates[player]
				if not st then
					st = makePlayerState(cfg.FirstAfterSeconds)
					playerStates[player] = st
				end
				if not isPending(st) and now >= st.nextAt then
					runDirectorFor(player, st, myRun)
				end
			end
		end
	end)
end

function Scares.stop()
	running += 1
	storyBeatBusyUntil = 0
	table.clear(playerStates)
	table.clear(lastScareAt)
	folder:ClearAllChildren()
end

function Scares.init(theMap: Instance)
	map = theMap
	folder = Instance.new("Folder")
	folder.Name = "WorldScares"
	folder.Parent = workspace
	for _, d in map:GetDescendants() do
		if d:IsA("BasePart") and table.find(cfg.MirrorNames, d.Name) and d.Transparency < 0.5 then
			table.insert(mirrors, d)
		end
	end

	State.Remotes.WorldScare.OnServerEvent:Connect(function(player, kind, status)
		if typeof(kind) ~= "string" or typeof(status) ~= "string" then
			return
		end
		local st = playerStates[player]
		if not st or st.pendingKind ~= kind then
			return
		end
		if status == "showing" then
			st.showing = true
			markDelivered(player, st, kind)
			st.pendingUntil = os.clock() + 12
		elseif status == "done" then
			st.pendingKind = nil
			st.showing = false
			st.pendingUntil = 0
			st.nextAt = os.clock() + phaseGap()
		elseif status == "missed" then
			-- Timed out without firing: keep `kind` in st.deck and retry soon instead of burning the slot.
			st.pendingKind = nil
			st.showing = false
			st.pendingUntil = 0
			st.nextAt = os.clock() + cfg.RetrySeconds
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		playerStates[player] = nil
		lastScareAt[player] = nil
	end)
end

return Scares
