-- Ghost: Valli, the woman in the cream saree.
--
-- Her body is built by ValliModel.luau (no model file needed); she floats a
-- little above the floor and moves with PathfindingService.
--
-- Her eyes can't be seen by yours: every part is tagged "CameraOnly", so
-- clients only draw her through the phone camera, or when the model's
-- "Manifest" attribute is true (jumpscares, banishing).
-- You CAN always hear her kolusu (anklets) and see jasmine petals fall.
--
-- Brain (state machine), checked every Config.Ghost.ThinkInterval seconds:
--   Idle        -> not active yet (before the TV serial)
--   Wander      -> drifts between GhostWP_* waypoints
--   Investigate -> heard a noise, goes to look
--   Chase       -> sees a player, hunts them
--   Extract     -> saw you hide, comes to search your spot
--   Search      -> her hand is in a hiding spot (see Hide.search): hold your breath
--   Hunt        -> the tape skipped: everyone sees her, she knows where her
--                  target is (the Hall TV shows who) for Config.Hunt.DurationSeconds
--   Vanished    -> "off air": just took someone or a hunt ended
--
-- Hunts: a director starts one every so often. Five seconds before, every
-- clock in the flat ticks backwards (GameState "HuntWarningUntil").
-- Staring at her through the phone camera (Ghost.onStared) starts one too.

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local State = require(script.Parent:WaitForChild("State"))
local Noise = require(script.Parent:WaitForChild("Noise"))
local Doors = require(script.Parent:WaitForChild("Doors"))
local Lights = require(script.Parent:WaitForChild("Lights"))
local Hide = require(script.Parent:WaitForChild("Hide"))
local PlayerService = require(script.Parent:WaitForChild("PlayerService"))
local ValliModel = require(script.Parent:WaitForChild("ValliModel"))

local cfg = Config.Ghost
local ROOT_TO_FEET = 3.9 -- distance from the model's centre down to her hem

local Ghost = {}

-- Runtime state -----------------------------------------------------------
local model: Model? = nil
local root: BasePart? = nil
local kolusu: Sound? = nil
local active = false
local brainState = "Idle"
local target: Player? = nil
local goal: Vector3? = nil -- ground position she is heading to
local waypoints: { Vector3 } = {}
local waypointIndex = 1
local lastRepath = 0
local lastSeen = 0
local lastSeenPos: Vector3? = nil
local lastNoiseCheck = 0
local lingerUntil = 0
local groundPos = Vector3.zero
local facing = Vector3.new(0, 0, -1)
local heartbeatConn: RBXScriptConnection? = nil
local generation = 0 -- bumps on every spawn/despawn so old threads stop
local lastSpottedScare: { [Player]: number } = {}
local huntUntil = 0 -- os.clock() when the current hunt ends (0 = no hunt)
local nextHuntAt = math.huge -- os.clock() when the director starts the next hunt
local warningPending = false
local spared: { [Player]: boolean } = {} -- searched and not found during this hunt
local lastSearchAt = 0

local markers: Instance
local wanderPoints: { Vector3 } = {}
local lairPos = Vector3.zero

-- She is a ghost with no collision, so the agent can be slimmer than her
-- body. A radius of 1.8 did not fit the 5-stud doorways: she never left
-- the store room. 1.0 x 5 reaches every waypoint.
local path = PathfindingService:CreatePath({
	AgentRadius = 1.0,
	AgentHeight = 5,
	AgentCanJump = false,
	AgentCanClimb = false,
	WaypointSpacing = 4,
})

-- HELPERS ----------------------------------------------------------------

local function setBrain(newState: string)
	local wasHunt = brainState == "Hunt"
	brainState = newState
	if model then
		model:SetAttribute("BrainState", newState)
		-- During a hunt the tape skips and everyone can see her
		if newState == "Hunt" then
			model:SetAttribute("Manifest", true)
		elseif wasHunt then
			model:SetAttribute("Manifest", false)
		end
	end
	State.set("Hunting", newState == "Hunt" or newState == "Search" and huntUntil > os.clock())
	if kolusu then
		kolusu.PlaybackSpeed = if newState == "Hunt"
			then 1.65
			elseif newState == "Chase" then 1.5
			elseif newState == "Investigate" then 1.15
			else 1
		if newState == "Vanished" or newState == "Idle" then
			kolusu:Stop()
		elseif not kolusu.IsPlaying then
			kolusu:Play()
		end
	end
end

local function getRoot(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function canTarget(player: Player): boolean
	if player:GetAttribute("Downed") or player:GetAttribute("Hidden") then
		return false
	end
	if (player:GetAttribute("GraceUntil") or 0) > workspace:GetServerTimeNow() then
		return false
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0 and getRoot(player) ~= nil
end

local function eyePos(): Vector3
	return groundPos + Vector3.new(0, ROOT_TO_FEET + cfg.HoverHeight + 3.8, 0)
end

local function hasLineOfSight(from: Vector3, to: Vector3): boolean
	local ignore: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	if model then
		table.insert(ignore, model)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	return workspace:Raycast(from, to - from, params) == nil
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function toGround(pos: Vector3): Vector3
	-- All rooms are on one floor (y = 0); keep this simple on purpose.
	return Vector3.new(pos.X, 0, pos.Z)
end

local function placeModel(dt: number)
	if not model then
		return
	end
	local bob = math.sin(os.clock() * 1.7) * 0.18
	local centre = groundPos + Vector3.new(0, cfg.HoverHeight + ROOT_TO_FEET + bob, 0)
	local look = if facing.Magnitude > 0.01 then facing.Unit else Vector3.new(0, 0, -1)
	model:PivotTo(CFrame.lookAt(centre, centre + look))
end

local function teleportTo(pos: Vector3)
	groundPos = toGround(pos)
	waypoints = {}
	goal = nil
	placeModel(0)
end

-- PATHFINDING --------------------------------------------------------------

local function computePath(dest: Vector3): boolean
	local myGeneration, myState = generation, brainState
	local ok = pcall(function()
		path:ComputeAsync(groundPos + Vector3.new(0, 2, 0), dest + Vector3.new(0, 2, 0))
	end)
	-- ComputeAsync waits; if she was caught/despawned meanwhile, drop this result
	if generation ~= myGeneration or brainState ~= myState then
		return false
	end
	if ok and path.Status == Enum.PathStatus.Success then
		waypoints = {}
		for _, wp in path:GetWaypoints() do
			table.insert(waypoints, toGround(wp.Position))
		end
		waypointIndex = math.min(2, #waypoints)
		return true
	end
	-- No path: if it's close, just float straight there (she's a ghost).
	if (flat(dest) - flat(groundPos)).Magnitude < 12 then
		waypoints = { toGround(dest) }
		waypointIndex = 1
		return true
	end
	waypoints = {}
	return false
end

local function goTo(dest: Vector3, force: boolean?)
	local now = os.clock()
	if force or now - lastRepath >= cfg.RepathInterval or #waypoints == 0 then
		lastRepath = now
		goal = toGround(dest)
		computePath(goal)
	end
end

local function reachedGoal(radius: number): boolean
	return goal ~= nil and (flat(goal) - flat(groundPos)).Magnitude <= radius
end

local function pickWander()
	if #wanderPoints == 0 then
		return
	end
	for _ = 1, 4 do
		local p = wanderPoints[math.random(1, #wanderPoints)]
		if (flat(p) - flat(groundPos)).Magnitude > 10 then
			goTo(p, true)
			return
		end
	end
	goTo(wanderPoints[math.random(1, #wanderPoints)], true)
end

local function speedForState(): number
	if brainState == "Hunt" then
		return Config.Hunt.Speed
	elseif brainState == "Search" then
		return 0
	elseif brainState == "Chase" or brainState == "Extract" then
		return cfg.ChaseSpeed
	elseif brainState == "Investigate" then
		return cfg.InvestigateSpeed
	end
	return cfg.WanderSpeed
end

-- HUNT HELPERS ----------------------------------------------------------------

local function huntGap(): number
	local h = Config.Hunt
	local extra = math.max(0, #Players:GetPlayers() - 1)
	return math.max(25, math.random(h.MinGapSeconds, h.MaxGapSeconds) + h.GapPerExtraPlayer * extra)
end

-- Can she hunt this player? (Hidden players count: during a hunt she KNOWS.)
local function canHunt(player: Player): boolean
	if player:GetAttribute("Downed") then
		return false
	end
	if (player:GetAttribute("GraceUntil") or 0) > workspace:GetServerTimeNow() then
		return false
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0 and getRoot(player) ~= nil
end

local function pickHuntTarget(): Player?
	local best, bestDist = nil, math.huge
	for _, player in Players:GetPlayers() do
		if canHunt(player) and not spared[player] then
			local d = ((getRoot(player) :: BasePart).Position - groundPos).Magnitude
			if d < bestDist then
				best, bestDist = player, d
			end
		end
	end
	return best
end

local function setHuntTarget(player: Player?)
	target = player
	State.set("HuntTarget", if player then player.DisplayName else "")
end

-- Go "off air": vanish to a spot far from `awayFrom`, come back after `seconds`.
local function goOffAir(seconds: number, awayFrom: Vector3?)
	local myGeneration = generation
	setBrain("Vanished")
	target = nil
	waypoints = {}
	if model then
		model:SetAttribute("Manifest", false)
	end
	local best, bestDist = lairPos, -1
	for _ = 1, 6 do
		local p = wanderPoints[math.random(1, math.max(1, #wanderPoints))] or lairPos
		local d = if awayFrom then (flat(p) - flat(awayFrom)).Magnitude else 0
		if d > bestDist then
			best, bestDist = p, d
		end
	end
	teleportTo(best)
	task.delay(seconds, function()
		if generation == myGeneration and active and brainState == "Vanished" then
			setBrain("Wander")
			pickWander()
		end
	end)
end

local function endHunt()
	huntUntil = 0
	table.clear(spared)
	setHuntTarget(nil)
	nextHuntAt = os.clock() + Config.Hunt.RestSeconds + huntGap()
end

-- CATCHING -------------------------------------------------------------------

local function catch(player: Player)
	if brainState == "Vanished" or not model then
		return
	end
	if huntUntil > 0 then
		-- Taking someone ends the hunt: the team gets a breather.
		endHunt()
	end
	local myGeneration = generation
	setBrain("Vanished")
	target = nil
	waypoints = {}
	-- Snap to face the victim so the jumpscare camera is always dead-on
	local victimRoot = getRoot(player)
	local victimPos = if victimRoot then victimRoot.Position else nil
	if victimRoot then
		local look = flat(victimRoot.Position) - flat(groundPos)
		if look.Magnitude > 0.05 then
			facing = look.Unit
		end
	end
	model:SetAttribute("Manifest", true)
	placeModel(0)
	PlayerService.down(player, model)

	task.delay(1.8, function()
		if generation ~= myGeneration or not model or brainState ~= "Vanished" then
			return
		end
		goOffAir(math.max(0, cfg.CatchCooldownSeconds - 1.8), victimPos)
	end)
end

-- SEARCHING A HIDING SPOT ----------------------------------------------------------

-- She stands at `victim`'s hiding spot and reaches in (Hide.search).
-- noAbort = true: she SAW you hide, a noise elsewhere won't distract her.
local function startSearch(victim: Player, reaches: number, noAbort: boolean)
	local spotPos = Hide.getSpotPosition(victim)
	if not spotPos then
		return
	end
	setBrain("Search")
	target = victim
	waypoints = {}
	goal = nil
	lastSearchAt = os.clock()
	local look = flat(spotPos) - flat(groundPos)
	if look.Magnitude > 0.05 then
		facing = look.Unit
	end
	local myGeneration = generation
	local since = os.clock()
	task.spawn(function()
		local found = Hide.search(victim, reaches, function()
			return not noAbort and Noise.heardBy(groundPos, since) ~= nil
		end)
		if generation ~= myGeneration or not active or brainState ~= "Search" then
			return
		end
		if found then
			Hide.leave(victim)
			catch(victim)
			return
		end
		spared[victim] = true
		target = nil
		if huntUntil > os.clock() then
			setBrain("Hunt")
		else
			-- Something else caught her attention, or she gave up
			local heard = Noise.heardBy(groundPos, since)
			setBrain("Investigate")
			lingerUntil = 0
			goTo(heard or groundPos, true)
		end
	end)
end

-- BRAIN (runs every ThinkInterval) ------------------------------------------

local function spookySideEffects()
	if not active or brainState == "Vanished" or brainState == "Search" then
		return
	end
	Doors.openNear(groundPos, 6)
	if brainState == "Chase" or brainState == "Extract" or brainState == "Hunt" or math.random() < 0.15 then
		Lights.flickerNear(groundPos, cfg.LightFlickerRadius)
	end
end

local function thinkHunt(now: number)
	if now > huntUntil then
		endHunt()
		goOffAir(Config.Hunt.RestSeconds, groundPos)
		return
	end
	if not target or not target.Parent or not canHunt(target) or spared[target] then
		setHuntTarget(pickHuntTarget())
		if not target then
			endHunt()
			goOffAir(Config.Hunt.RestSeconds, groundPos)
			return
		end
	end
	local victim = target :: Player
	if victim:GetAttribute("Hidden") then
		local exitPos = Hide.getExitPosition(victim)
		if exitPos then
			if (flat(exitPos) - flat(groundPos)).Magnitude <= 4 then
				startSearch(victim, Config.Breath.Reaches, false)
				return
			end
			goTo(exitPos)
		end
	else
		local r = getRoot(victim)
		if r then
			goTo(r.Position)
		end
	end
	spookySideEffects()
end

local function think()
	if not active or brainState == "Vanished" or not model then
		return
	end
	local now = os.clock()

	-- The director: time for a hunt?
	if now >= nextHuntAt and not warningPending and brainState ~= "Hunt" and brainState ~= "Search" then
		Ghost.startHunt(nil)
	end
	if brainState == "Search" then
		return -- Hide.search is running; she just stands there, reaching in
	end
	if brainState == "Hunt" then
		thinkHunt(now)
		return
	end

	local eye = eyePos()

	-- 1) Can she SEE anyone?
	local seen: Player? = nil
	local seenDist = math.huge
	for _, player in Players:GetPlayers() do
		if canTarget(player) then
			local r = getRoot(player) :: BasePart
			local d = (r.Position - eye).Magnitude
			local range = if player:GetAttribute("TorchOn") then cfg.TorchSightRange else cfg.SightRange
			-- Chasing someone? Prefer to keep chasing them.
			if player == target then
				d -= 6
			end
			if d < range and d < seenDist and hasLineOfSight(eye, r.Position) then
				seen, seenDist = player, d
			end
		end
	end

	if seen then
		if target ~= seen or brainState ~= "Chase" then
			SoundUtil.playOnce(root :: BasePart, "Whisper", { Volume = 0.9 })
			if now - (lastSpottedScare[seen] or 0) >= Config.Scares.SpottedCooldownSeconds then
				lastSpottedScare[seen] = now
				State.scare(seen, "spotted", model)
			end
		end
		target = seen
		lastSeen = now
		lastSeenPos = (getRoot(seen) :: BasePart).Position
		setBrain("Chase")
	elseif brainState == "Chase" and target then
		-- Lost sight. Did they just hide right in front of her?
		if target:GetAttribute("Hidden") then
			local exitPos = Hide.getExitPosition(target)
			if exitPos and lastSeenPos and (flat(lastSeenPos) - flat(groundPos)).Magnitude <= cfg.ExtractDistance and now - lastSeen < 1.5 then
				setBrain("Extract")
				State.scare(target, "extract", model)
				State.notify(target, "She saw you hide. Hold your breath!", "scare")
				goTo(exitPos, true)
			else
				setBrain("Investigate")
				goTo(lastSeenPos or groundPos, true)
			end
		elseif now - lastSeen > cfg.LoseTargetSeconds or not canTarget(target) then
			setBrain("Investigate")
			goTo(lastSeenPos or groundPos, true)
			target = nil
		end
	end

	-- 2) Can she HEAR anything? (only if she isn't busy hunting)
	if brainState ~= "Chase" and brainState ~= "Extract" then
		local heard = Noise.heardBy(groundPos, lastNoiseCheck)
		if heard then
			setBrain("Investigate")
			goTo(heard, true)
			lingerUntil = 0
		end
	end
	lastNoiseCheck = now

	-- 3) Act on the current state
	if brainState == "Chase" and target then
		-- Track them live only while she can see them; after that she heads
		-- for where she last saw them, so breaking line of sight matters.
		local r = getRoot(target)
		if seen == target and r then
			goTo(r.Position)
		elseif lastSeenPos then
			goTo(lastSeenPos)
		end
	elseif brainState == "Extract" and target then
		if not target.Parent then
			target = nil -- they left the game
			setBrain("Wander")
		elseif not target:GetAttribute("Hidden") then
			setBrain("Chase") -- they came out on their own
		elseif reachedGoal(4) then
			startSearch(target, Config.Breath.ExtractReaches, true)
			return
		elseif #waypoints == 0 then
			target = nil -- can't reach the hiding spot; give up
			setBrain("Investigate")
		end
	elseif brainState == "Investigate" then
		if reachedGoal(3) or #waypoints == 0 then
			if lingerUntil == 0 then
				lingerUntil = now + 2.5 -- look around for a moment
				-- Someone hiding right here? Maybe she checks.
				local hidden = Hide.occupantNear(groundPos, 9)
				if hidden and now - lastSearchAt > 15 and math.random() < Config.Breath.SearchChance then
					local exitPos = Hide.getExitPosition(hidden)
					if exitPos then
						teleportTo(exitPos) -- she is a ghost: one step to the spot
						startSearch(hidden, Config.Breath.Reaches, false)
						return
					end
				end
			elseif now > lingerUntil then
				lingerUntil = 0
				setBrain("Wander")
				pickWander()
			end
		end
	elseif brainState == "Wander" then
		if reachedGoal(3) or #waypoints == 0 then
			pickWander()
		end
		if math.random() < 0.01 then
			SoundUtil.playOnce(root :: BasePart, "Whisper", { Volume = 0.6 })
		end
	end

	-- 4) Spooky side effects (skip if she vanished while we were pathing)
	spookySideEffects()
end

-- MOVEMENT (every frame) ------------------------------------------------------

local function step(dt: number)
	if not active or not model then
		return
	end
	if brainState ~= "Vanished" and brainState ~= "Idle" then
		local nextPoint = waypoints[waypointIndex]
		if nextPoint then
			local toPoint = flat(nextPoint) - flat(groundPos)
			local dist = toPoint.Magnitude
			local move = speedForState() * dt
			if dist <= move or dist < 0.5 then
				groundPos = Vector3.new(nextPoint.X, groundPos.Y, nextPoint.Z)
				waypointIndex += 1
			else
				groundPos += toPoint.Unit * move
				facing = facing:Lerp(toPoint.Unit, math.min(1, dt * 6))
			end
		end

		-- Touching her = caught (unless hidden / downed / just revived)
		for _, player in Players:GetPlayers() do
			if canTarget(player) then
				local r = getRoot(player) :: BasePart
				local d = (flat(r.Position) - flat(groundPos)).Magnitude
				-- (no catching through walls: she must be able to "touch" you)
				if
					d <= cfg.CatchDistance
					and math.abs(r.Position.Y - groundPos.Y) < 8
					and hasLineOfSight(groundPos + Vector3.new(0, 3, 0), r.Position)
				then
					catch(player)
					break
				end
			end
		end
	end
	placeModel(dt)
end

-- PUBLIC API --------------------------------------------------------------

function Ghost.init(map: Instance)
	markers = map:WaitForChild("Markers")
	for _, child in markers:GetChildren() do
		if child:IsA("BasePart") and string.sub(child.Name, 1, 8) == "GhostWP_" then
			table.insert(wanderPoints, toGround(child.Position))
		end
	end
	local lair = markers:FindFirstChild("GhostLair") :: BasePart?
	lairPos = if lair then toGround(lair.Position) else Vector3.zero
end

-- Create her (hidden in her lair, not active yet).
function Ghost.spawn()
	Ghost.despawn()
	generation += 1
	model = ValliModel.build(true)
	root = (model :: Model).PrimaryPart
	kolusu = SoundUtil.make(root :: BasePart, "Kolusu", {
		Looped = true,
		Volume = 1,
		RollOffMinDistance = 8,
		RollOffMaxDistance = 75,
	})
	teleportTo(lairPos)
	setBrain("Idle")
	;(model :: Model).Parent = workspace
	heartbeatConn = RunService.Heartbeat:Connect(step)

	local myGeneration = generation
	task.spawn(function()
		while generation == myGeneration do
			local ok, err = pcall(think)
			if not ok then
				warn("[Ghost] think error:", err)
			end
			task.wait(cfg.ThinkInterval)
		end
	end)
end

-- She wakes up (end of the TV serial).
function Ghost.activate()
	if not model then
		Ghost.spawn()
	end
	active = true
	lastNoiseCheck = os.clock()
	nextHuntAt = os.clock() + Config.Hunt.FirstAfterSeconds
	setBrain("Wander") -- the think loop picks her first destination
end

-- Five seconds of clocks ticking backwards, then the tape skips and she
-- hunts. `forTarget` = hunt this player first (nil = the nearest one).
function Ghost.startHunt(forTarget: Player?)
	if not active or warningPending or brainState == "Hunt" then
		return
	end
	warningPending = true
	nextHuntAt = math.huge
	local myGeneration = generation
	local h = Config.Hunt
	State.set("HuntWarningUntil", workspace:GetServerTimeNow() + h.WarningSeconds)
	task.delay(h.WarningSeconds, function()
		if generation ~= myGeneration then
			return
		end
		warningPending = false
		if not active then
			return
		end
		if brainState == "Vanished" or brainState == "Idle" then
			nextHuntAt = os.clock() + 10 -- she is off air; try again soon
			return
		end
		huntUntil = os.clock() + h.DurationSeconds
		table.clear(spared)
		setHuntTarget(if forTarget and forTarget.Parent and canHunt(forTarget) then forTarget else pickHuntTarget())
		if brainState ~= "Search" then -- a search in progress finishes first
			setBrain("Hunt")
			waypoints = {}
		end
		SoundUtil.playOnce(root :: BasePart, "Whisper", { Volume = 1, RollOffMaxDistance = 120 })
		State.scareAll("hunt")
	end)
end

-- A player held the phone camera on her face for Config.Stare.Seconds.
-- The client measures it; the server checks it was possible.
function Ghost.onStared(player: Player)
	if not active or not model or brainState == "Hunt" or brainState == "Search" or brainState == "Vanished" then
		return
	end
	if player:GetAttribute("Downed") or player:GetAttribute("Hidden") or warningPending then
		return
	end
	local r = getRoot(player)
	if not r then
		return
	end
	local eye = eyePos()
	if (r.Position - eye).Magnitude > Config.Stare.MaxDistance + 6 or not hasLineOfSight(eye, r.Position) then
		return
	end
	-- She turns her head to you... and the tape starts to rewind.
	local look = flat(r.Position) - flat(groundPos)
	if look.Magnitude > 0.05 then
		facing = look.Unit
	end
	waypoints = {}
	lingerUntil = os.clock() + 5
	setBrain("Investigate")
	goal = groundPos
	State.scare(player, "stared", model)
	Ghost.startHunt(player)
end

-- Where she is standing (on the floor), or nil if she isn't spawned.
function Ghost.getGroundPos(): Vector3?
	return if model then groundPos else nil
end

function Ghost.getModel(): Model?
	return model
end

-- Win: she screams, rises and fades away.
function Ghost.banish()
	if not model then
		return
	end
	active = false
	local m = model :: Model
	setBrain("Idle")
	m:SetAttribute("Manifest", true)
	SoundUtil.playOnce(root :: BasePart, "Banish", { Volume = 1, RollOffMaxDistance = 200 })
	local info = TweenInfo.new(2.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	for _, part in m:GetDescendants() do
		if part:IsA("BasePart") and part.Name ~= "Root" then
			TweenService:Create(part, info, { Transparency = 1 }):Play()
		elseif part:IsA("ParticleEmitter") then
			part.Enabled = false
		end
	end
	local startPos = groundPos
	local myGeneration = generation
	task.spawn(function()
		local t = 0
		while t < 2.6 and generation == myGeneration and model do
			t += task.wait()
			groundPos = startPos + Vector3.new(0, t * 1.5, 0)
			placeModel(0)
		end
		if generation == myGeneration then
			Ghost.despawn()
		end
	end)
end

-- Round over (not a win): stop thinking, moving and catching, and cancel
-- pending catch callbacks, but leave her standing for the ending screen.
function Ghost.freeze()
	generation += 1
	huntUntil = 0
	nextHuntAt = math.huge
	warningPending = false
	table.clear(spared)
	State.set("HuntWarningUntil", 0)
	State.set("Hunting", false)
	State.set("HuntTarget", "")
	active = false
	target = nil
	waypoints = {}
	goal = nil
	if heartbeatConn then
		heartbeatConn:Disconnect()
		heartbeatConn = nil
	end
end

function Ghost.despawn()
	generation += 1
	huntUntil = 0
	nextHuntAt = math.huge
	warningPending = false
	table.clear(spared)
	State.set("HuntWarningUntil", 0)
	State.set("Hunting", false)
	State.set("HuntTarget", "")
	active = false
	target = nil
	waypoints = {}
	goal = nil
	brainState = "Idle"
	table.clear(lastSpottedScare)
	if heartbeatConn then
		heartbeatConn:Disconnect()
		heartbeatConn = nil
	end
	if model then
		model:Destroy()
	end
	model = nil
	root = nil
	kolusu = nil
	Noise.clear()
end

return Ghost
