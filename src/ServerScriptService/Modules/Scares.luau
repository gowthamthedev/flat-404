-- Guided Night 1 scare director. The six-kind deck also supports the unguided rules and admin previews.
-- Door, Peek and Mirror can wait for the right position or view before firing.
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
-- Dark wet marks with a satin sheen. The toe points along the direction of travel.
local function makePrint(at: CFrame): { BasePart }
	local c = cfg.Footprints
	local parts = {}
	for _, piece in {
		{ size = Vector3.new(c.Width, 0.045, c.Length * 0.62), offset = -c.Length * 0.14 },
		{ size = Vector3.new(c.Width * 0.36, 0.045, c.Length * 0.24), offset = -c.Length * 0.47 },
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
		p.Material = Enum.Material.SmoothPlastic
		p.Reflectance = c.Reflectance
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

-- Move a positional jingle toward the actor, then cut it off at their back.
local function storyAnklets(actor: Player, beat)
	local root = rootOf(actor)
	if not root then
		return
	end
	local behind = -root.CFrame.LookVector
	local hit = workspace:Raycast(root.Position, behind * beat.Far, rayParams())
	local startDist = if hit then math.max(beat.Close, hit.Distance - 0.4) else beat.Far
	local from = root.Position + behind * startDist
	local to = root.Position + behind * math.min(beat.Close, startDist)
	local carrier = Instance.new("Attachment")
	carrier.Name = "AnkletBeat"
	carrier.Parent = workspace.Terrain
	carrier.WorldPosition = from
	local sound = SoundUtil.make(carrier, "Kolusu", {
		Looped = true, Volume = beat.Volume, PlaybackSpeed = beat.Speed, RollOffMaxDistance = Config.Story.CoopNearStuds,
	})
	if sound then
		sound:Play()
	end
	TweenService:Create(carrier, TweenInfo.new(beat.WalkSeconds), { Position = to }):Play()
	Debris:AddItem(carrier, beat.WalkSeconds)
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

local story = Config.Story
local nextBeat = 1
local storyViewHoldUntil = 0
local storyPending: { [Player]: { kind: string, deadline: number, showing: boolean? } } = {}

function Scares.tryStoryGap(player: Player?): boolean
	if not player or not cfg.Enabled or not Ghost.isHunting() or ghostBusy()
		or Scares.storyBeatRemaining() > 0 or not canScare(player) or random:NextNumber() >= story.GapScareChance then
		return false
	end
	State.Remotes.WorldScare:FireClient(player, "DistantCue", { sound = "DoorCreak", volume = story.CoopCueVolume })
	return true
end

local function mapPart(folderName: string, partName: string): BasePart?
	local group = map:FindFirstChild(folderName)
	local part = group and group:FindFirstChild(partName)
	return if part and part:IsA("BasePart") then part else nil
end

local function echo(player: Player, beat)
	State.Remotes.WorldScare:FireClient(player, "BeatEcho", { sound = beat.Cue, volume = story.CoopCueVolume })
end

local function corridorTube(root: BasePart): BasePart?
	local lights = map:FindFirstChild("Lights")
	local best, score = nil, math.huge
	for _, part in (if lights then lights:GetChildren() else {}) do
		if part:IsA("BasePart") and string.find(part.Name, "Corridor") then
			local delta = part.Position - root.Position
			local rank = math.abs(flat(delta).Magnitude - story.Beats.Arrival.Distance)
			if workspace:Raycast(root.Position, (delta - Vector3.yAxis * 3.5) * 0.95, rayParams()) then
				rank += 100
			end
			if rank < score then
				best, score = part, rank
			end
		end
	end
	return best
end

local function storyPrints(origin: Vector3, target: Player, beat): number
	local root = rootOf(target)
	local leading = root and flat(root.Position - origin) or Vector3.zAxis
	local direction = if leading.Magnitude > 0.05 then leading.Unit else Vector3.zAxis
	local destination = origin + direction * math.max(0, leading.Magnitude - 0.65)
	local path = destination - origin
	local obstacle = if path.Magnitude > 0.05 then workspace:Raycast(origin, path, rayParams()) else nil
	local last = if obstacle then obstacle.Position - direction * 0.3 else destination
	local round = running
	for i = 1, beat.PrintCount do
		local at = origin:Lerp(last, i / beat.PrintCount)
		task.delay((i - 1) * beat.PrintInterval, function()
			if round ~= running or State.get("Phase") ~= "Playing" then
				return
			end
			local floor = workspace:Raycast(at + Vector3.yAxis * 4, -Vector3.yAxis * 14, rayParams())
			local spot = Vector3.new(at.X, if floor then floor.Position.Y + 0.035 else 0.035, at.Z)
			local cf = CFrame.lookAt(spot, spot + direction) * CFrame.new(if i % 2 == 0 then 0.23 else -0.23, 0, 0)
			local printParts = makePrint(cf)
			SoundUtil.playOnce(printParts[1], "StepWet1", { Volume = 0.62, RollOffMaxDistance = story.CoopNearStuds })
			for _, part in printParts do
				Debris:AddItem(part, 12)
			end
		end)
	end
	return beat.PrintCount * beat.PrintInterval
end

local function milkPrints(root: BasePart, beat)
	local round = running
	local direction = flat(root.CFrame.LookVector).Unit
	local at = root.Position - direction * beat.Close
	local obstacle = workspace:Raycast(root.Position, at - root.Position, rayParams())
	if obstacle then
		at = obstacle.Position + direction * 0.45
	end
	task.delay(beat.WalkSeconds + beat.SilenceSeconds, function()
		if round ~= running or State.get("Phase") ~= "Playing" then
			return
		end
		local floor = workspace:Raycast(at + Vector3.yAxis * 2, -Vector3.yAxis * 10, rayParams())
		if not floor then
			return
		end
		local spot = floor.Position + Vector3.yAxis * 0.035
		local track = CFrame.lookAt(spot, spot + direction)
		for _, offset in { Vector3.new(-0.25, 0, 0.32), Vector3.new(0.25, 0, -0.32) } do
			for _, part in makePrint(track * CFrame.new(offset)) do
				Debris:AddItem(part, 18)
			end
		end
		local drip = Instance.new("Attachment")
		drip.Parent = workspace.Terrain
		drip.WorldPosition = spot + Vector3.yAxis * 5
		SoundUtil.playOnce(drip, beat.DripCue, { Volume = 0.55, RollOffMaxDistance = story.CoopNearStuds })
		Debris:AddItem(drip, 5)
	end)
end

function Scares.tryFiller(player: Player, allowPeek: boolean, untilTime: number, token: number)
	if not cfg.Enabled or not canScare(player) or ghostBusy() or Scares.storyBeatRemaining() > 0 then
		return
	end
	local pool = { "DoorwayCross", "LightningSilhouette", "TorchCorner" }
	if allowPeek then
		table.insert(pool, "Peek")
	end
	for i = #pool, 2, -1 do
		local j = random:NextInteger(1, i)
		pool[i], pool[j] = pool[j], pool[i]
	end
	State.Remotes.WorldScare:FireClient(player, "ChoreFiller", { pool = pool, token = token }, untilTime)
end

local function slamStoryDoors(beat, viewers: { Player }?)
	local round = running
	local selected = {}
	for _, name in beat.Doors do
		local part = mapPart("Doors", name)
		if part and (Doors.isOpen(name) or not Doors.isLocked(name))
			and not someoneNearDoor(part.Position, cfg.Door.KeepClear) then
			table.insert(selected, part)
			if not Doors.isOpen(name) and not Doors.isLocked(name) then
				Doors.setOpen(name, true, true, true, beat.LeadSeconds)
			end
			if viewers then
				SoundUtil.playOnce(part, "DoorCreak", { Volume = 0.12, RollOffMaxDistance = story.CoopNearStuds })
			end
			if not viewers and not beat.FlickerRadius then
				break
			end
		end
	end
	task.delay(beat.LeadSeconds, function()
		if running ~= round or State.get("Phase") ~= "Playing" then
			return
		end
		local played = false
		for _, part in selected do
			if Doors.isOpen(part.Name) and not someoneNearDoor(part.Position, cfg.Door.KeepClear) then
				Doors.setOpen(part.Name, false, true, true, beat.SlamSeconds)
				SoundUtil.playOnce(part, if SoundUtil.has("DoorSlam") then "DoorSlam" else "WindowBang", {
					Volume = beat.Volume,
					RollOffMaxDistance = story.CoopNearStuds,
				})
				played = true
			end
		end
		if viewers then
			State.set("BeatBlackoutUntil", workspace:GetServerTimeNow() + beat.BlackoutSeconds)
			local screamAt = mapPart("Doors", "Door_Front") or mapPart("Interact", "WallClock")
			if screamAt then
				SoundUtil.playOnce(screamAt, beat.Scream, { Volume = 0.33, RollOffMinDistance = 8, RollOffMaxDistance = 80 })
			end
			for _, viewer in viewers do
				State.Remotes.WorldScare:FireClient(viewer, "BeatDoor")
			end
		end
		if not played then
			local clock = mapPart("Interact", "WallClock")
			if clock then
				SoundUtil.playOnce(clock, "WindowBang", { Volume = beat.Volume, RollOffMaxDistance = story.CoopNearStuds })
			end
		end
	end)
end

local function armStoryView(kind: string, payload: any, viewers: { Player }, deadline: number, stepId: string)
	storyViewHoldUntil = deadline
	for _, viewer in viewers do
		storyPending[viewer] = { kind = kind, deadline = deadline }
		if payload then
			State.Remotes.WorldScare:FireClient(viewer, kind, payload, deadline, stepId)
		end
	end
	local round = running
	task.delay(math.max(0, deadline - workspace:GetServerTimeNow() - story.FallbackSeconds), function()
		if running ~= round or State.get("Phase") ~= "Playing" then
			return
		end
		for _, viewer in viewers do
			local pending = storyPending[viewer]
			if pending and pending.deadline == deadline and not pending.showing then
				storyPending[viewer] = nil
				if viewer.Parent then
					State.Remotes.WorldScare:FireClient(viewer, "BeatFallback", nil, deadline, stepId)
				end
			end
		end
	end)
end

-- The round advances each authored beat once. Optional co-op chores have no large scare.
function Scares.playStoryBeat(stepId: string, actor: Player?, pos: Vector3?, lookAt: Vector3?): boolean
	if not story.Guided then
		return false
	end
	-- Each beat plays once, in order. If an earlier beat never fired (a chore left out tonight, a skipped TV),
	-- jump ahead to this one instead of silencing every later scare.
	local beatIndex = table.find(story.BeatOrder, stepId)
	if not beatIndex or beatIndex < nextBeat then
		return false
	end
	local beat = story.Beats[stepId]
	local target = if actor and rootOf(actor) then actor else nil
	if not target then
		local distance = math.huge
		for _, player in Players:GetPlayers() do
			local root = rootOf(player)
			local d = if root then (if pos then (root.Position - pos).Magnitude else 0) else math.huge
			if d < distance then
				target, distance = player, d
			end
		end
	end
	local root = target and rootOf(target)
	local origin = pos or (root and root.Position)
	if not origin then
		return false
	end
	nextBeat = beatIndex + 1
	storyViewHoldUntil = 0
	table.clear(storyPending)
	local now = os.clock()
	local lead = if stepId == "Lamp" or stepId == "Milk" then 0
		else random:NextNumber(story.LeadSeconds[1], story.LeadSeconds[2])
	local duration = lead + beat.Seconds
	local deadline = workspace:GetServerTimeNow() + duration
	storyBeatBusyUntil = math.max(storyBeatBusyUntil, now + duration)
	lastGlobalWorldScareAt = now

	local round = running
	local function dispatch()
		if running ~= round or State.get("Phase") ~= "Playing" then
			return
		end
		local mirror = if stepId == "Oil" then (map:FindFirstChild(beat.Mirror, true)
			or map:FindFirstChild(beat.MapFallbackMirror, true)) else nil
		local nearOrigin = if mirror and mirror:IsA("BasePart") then mirror.Position else origin
		local nearPlayers = {}
		for _, player in Players:GetPlayers() do
			local other = rootOf(player)
			if player == target or (other and (other.Position - nearOrigin).Magnitude <= story.CoopNearStuds) then
				table.insert(nearPlayers, player)
				lastScareAt[player] = now
			else
				if stepId == "Lamp" then
					State.Remotes.WorldScare:FireClient(player, "DistantCue", { sound = beat.Cue, volume = story.CoopCueVolume })
				else
					echo(player, beat)
				end
			end
		end

		if stepId == "Arrival" or stepId == "Key" then
			if stepId == "Arrival" and not Ghost.getModel() then
				Ghost.spawn()
			end
			local currentRoot = target and rootOf(target)
			local tube = if stepId == "Arrival" and currentRoot then corridorTube(currentRoot) else nil
			local lift = if stepId == "Arrival" then mapPart("Interact", "LiftDoor") else nil
			local dressing = map:FindFirstChild("Dressing")
			local fridge = (dressing and dressing:FindFirstChild("Fridge")) or mapPart("Interact", "Fridge")
			local kitchenDoor = if stepId == "Key" then mapPart("Doors", "Door_Kitchen") else nil
			if kitchenDoor and not Doors.isOpen(kitchenDoor.Name) and not Doors.isLocked(kitchenDoor.Name) then
				Doors.setOpen(kitchenDoor.Name, true, true, true, 1.1)
			end
			armStoryView("BeatFigure", {
				tube = tube,
				origin = if lift then lift.Position else origin,
				fridge = if fridge and fridge:IsA("BasePart") then fridge.Position
					elseif fridge and fridge:IsA("Model") then fridge:GetPivot().Position else origin,
				door = kitchenDoor,
			}, nearPlayers, deadline, stepId)
		elseif stepId == "Milk" then
			local currentRoot = target and rootOf(target)
			if target and currentRoot then
				storyAnklets(target, beat)
				milkPrints(currentRoot, beat)
			end
		elseif stepId == "TV" then
			State.set("SofaScareDeadline", deadline)
			armStoryView("SofaView", nil, nearPlayers, deadline, stepId)
			Ghost.playSofaStalk(origin, lookAt or (root and root.Position) or origin)
		elseif stepId == "Clock" then
			slamStoryDoors(beat, nearPlayers)
		elseif stepId == "Washing" then
			local door: BasePart? = nil
			local nearest = math.huge
			for _, name in beat.Doors do
				local candidate = mapPart("Doors", name)
				if candidate and not Doors.isLocked(name) then
					local distance = (candidate.Position - origin).Magnitude
					if distance < nearest then
						door, nearest = candidate, distance
					end
				end
			end
			if door then
				if not Doors.isOpen(door.Name) then
					Doors.setOpen(door.Name, true, true, true, beat.OpenSeconds, beat.AjarDegrees)
				end
				Lights.flickerNear(door.Position, beat.FlickerRadius, true)
			end
			local closed = door and door:GetAttribute("ClosedCFrame")
			local at = if typeof(closed) == "CFrame" then closed.Position else origin
			local delay = if target then storyPrints(at, target, beat) else 0
			armStoryView("Peek", { door = door and door.Name, printDelay = delay }, nearPlayers, deadline, stepId)
		elseif stepId == "Oil" then
			armStoryView("Mirror", mirror, nearPlayers, deadline, stepId)
		elseif stepId == "Lamp" then
			if target then
				storyAnklets(target, beat)
			end
			slamStoryDoors(beat)
			Lights.flickerNear(origin, beat.FlickerRadius)
			Ghost.onLampHold(origin)
		end
	end
	if lead == 0 then
		dispatch()
	else
		task.delay(lead, dispatch)
	end
	-- The TV caller waits on a single snapshot. Let a sighting shorten that wait.
	if stepId == "TV" then
		while round == running and State.get("Phase") == "Playing" and Scares.storyBeatRemaining() > 0 do
			task.wait(0.1)
		end
	end
	return true
end

function Scares.lampBeatReady(): boolean
	-- The lamp waits only for a running beat (the mirror) to finish; a missed earlier beat never blocks the win.
	-- Once the Lamp beat itself has started, holding the lamp must stay ready.
	return not story.Guided or nextBeat > #story.BeatOrder or Scares.storyBeatRemaining() <= 0
end

function Scares.tryArrival(force: boolean?): boolean
	local lift = mapPart("Interact", "LiftDoor")
	if not lift or nextBeat ~= 1 then
		return false
	end
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		if root and (force or (root.Position - lift.Position).Magnitude <= story.Beats.Arrival.Radius) then
			return Scares.playStoryBeat("Arrival", player, lift.Position)
		end
	end
	return false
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
	nextBeat = 1
	table.clear(storyPending)
	State.set("SofaScareDeadline", 0)
	State.set("BeatBlackoutUntil", 0)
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

	State.Remotes.WorldScare.OnServerEvent:Connect(function(player, kind, status, deadline)
		if kind == "SofaLook" and typeof(status) == "number" then
			Ghost.dismissSofaStalk(player, status)
			return
		end
		if typeof(kind) ~= "string" or typeof(status) ~= "string" then
			return
		end
		local pending = storyPending[player]
		if pending and kind == pending.kind and deadline == pending.deadline then
			if status == "done" and (pending.showing or kind == "SofaView") then
				storyPending[player] = nil
				if next(storyPending) == nil and storyViewHoldUntil == deadline then
					if kind == "SofaView" then
						local ghost = Ghost.getModel()
						if ghost then
							ghost:SetAttribute("SofaBeat", nil) -- the stalk loop now returns her to the lair
						end
					end
					storyBeatBusyUntil = os.clock() + story.TextAfterHitSeconds
				end
			elseif status == "showing" then
				if not pending.showing then
					pending.showing = true
					storyBeatBusyUntil = math.max(storyBeatBusyUntil, os.clock() + story.RevealTailSeconds)
				end
			end
			return
		end
		if (kind == "Peek" or kind == "Mirror") and deadline ~= nil then
			return -- the story peek has already been handled or expired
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
		storyPending[player] = nil
		lastScareAt[player] = nil
	end)
end

return Scares
