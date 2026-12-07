-- Ghost: "Mohini", the woman in the white saree.
--
-- Her body is an AI-made model: the rigged one (ReplicatedStorage.Assets.Props.MohiniRig, whose
-- bones every client poses in GhostPose.luau), else the older one with a separate head mesh
-- (Props.Mohini), else plain parts. She floats a little above the floor and moves with
-- PathfindingService.
--
-- You CAN always hear her kolusu (anklets) and see jasmine petals fall.
--
-- Brain (state machine), checked every Config.Ghost.ThinkInterval seconds:
--   Idle        -> not active yet (before the TV serial)
--   Wander      -> drifts between GhostWP_* waypoints
--   Investigate -> heard a noise, goes to look
--   Chase       -> sees a player, hunts them
--   Extract     -> saw you hide, comes to your hiding spot
--   Search      -> her hand is in a hiding spot (Hide.search): hold your breath
--   Vanished    -> just caught someone, gone for a few seconds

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
local lastSearchAt = 0 -- os.clock() of her last search, so noise searches stay rare
local approachReaches = 0 -- Approach state: how many reaches once she gets to the spot
local searchVictim: Player? = nil -- player attribute SearchIncoming is set on them while she comes and searches
local groundPos = Vector3.zero
local facing = Vector3.new(0, 0, -1)
local heartbeatConn: RBXScriptConnection? = nil
local generation = 0 -- bumps on every spawn/despawn so old threads stop
local searchToken = 0 -- bumps on every search start/cancel so old search threads cannot collide
local debugFrozen = false
local lastSpottedScare: { [Player]: number } = {}
local searchedThisNight: { [Player]: boolean } = {}
local struggledThisNight: { [Player]: boolean } = {}
local guaranteedTarget: Player? = nil
local finalePos: Vector3? = nil
local rushingLamp = false
local approachBackoffUntil = 0
local grabTarget: Player? = nil
local grabStarted = 0
local struggleTarget: Player? = nil
local struggleToken = 0
local struggleTaps = 0
local struggleLastTap = 0
local hunting = false -- false in early guided steps (stalks/appears only); true once HuntAfterStep finishes
-- Hunt rhythm (RoutineManager): a "hunt moment" after each story beat. During one she searches every hidden player once.
local momentActive = false
local momentSearched: { [Player]: boolean } = {}
local sofaStalkToken = 0
local BUSY_STATES = { SofaStalk = true, Chase = true, Extract = true, Approach = true, Search = true, Struggle = true }

local function getPhase(): { [string]: any }
	local idx = State.get("NightPhase") or 1
	return (Config.Phases and Config.Phases[idx]) or {}
end
-- Her head (the Mohini model's "Head" meshes): turned about the neck for sudden twitches.
type HeadRig = { neck: CFrame, parts: { { part: BasePart, offset: CFrame } } }
local headRig: HeadRig? = nil
local twitchRandom = Random.new()
local twitchAngles = Vector3.zero -- pitch, yaw, roll (radians) right now
local twitchTarget = Vector3.zero
local twitchHoldUntil = 0
local twitchNext = 0
local eyeHeight = ROOT_TO_FEET + 3.8 -- above her model's origin; addMeshBody takes it from the model
-- The rigged body: clients pose its bones from her model's attributes (GhostPose.luau), so the
-- server only sends Twitch/TwitchUntil and ReachAt.
local rigged = false
local lastReachSend = 0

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

-- BUILDING HER --------------------------------------------------------------

local SAREE = Color3.fromRGB(236, 233, 226)
local SKIN = Color3.fromRGB(188, 194, 200)
local HAIR = Color3.fromRGB(12, 10, 10)

local function addPart(parent: Model, name: string, props: { [string]: any }, offset: CFrame): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(part :: any)[key] = value
	end
	part:SetAttribute("Offset", offset) -- remembered so we can rebuild the pose
	part.CFrame = offset
	part.Parent = parent
	CollectionService:AddTag(part, "ValliBody")
	return part
end

-- Her body is the model ReplicatedStorage.Assets.Props.Mohini (prop batch 5): a textured model made
-- from a concept picture with image-to-3D (blender/ai/mohini, turned into a prop by
-- blender/ai_prop.py): torn, mud-stained saree, wet hair over a grey face, hollow eyes, open mouth,
-- bangles, kolusu. (blender/prop_ghost.py is the older scripted model of the same name; either works
-- here.) Its origin sits below the hem where her feet hang, ROOT_TO_FEET below the root's centre. Its meshes go straight into her model (clients look for "Manifest" on a part's
-- nearest Model). The jumpscare camera (Effects.luau) flies at the part named "Head": an invisible
-- marker at the centre of her head (the model's "head" anchor). The meshes named *_Head_* and that
-- marker make up headRig, turned about the "neck" anchor by twitchHead(). Returns false if the
-- model is not in the place.
-- Props.MohiniRig (blender/ai_rig.py, tools/studio/setup-rig.luau) is the same model as one skinned
-- mesh with bones; it wins when present. Its bones stay under their parts, and the model gets the
-- attribute Rigged so clients pose it; headRig stays nil (the Head bone twitches instead).
local function addMeshBody(m: Model): boolean
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	local rigPrefab = props and props:FindFirstChild("MohiniRig")
	local prefab = if rigPrefab and rigPrefab:IsA("Model") then rigPrefab else props and props:FindFirstChild("Mohini")
	if not prefab or not prefab:IsA("Model") then
		return false
	end
	rigged = prefab == rigPrefab
	local body = prefab:Clone()
	body:PivotTo(CFrame.new(0, -ROOT_TO_FEET, 0))
	local hem = Vector3.new(0, ROOT_TO_FEET, 0)
	local rig: HeadRig = { neck = CFrame.new(), parts = {} }
	for _, part in body:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.Massless = true
			CollectionService:AddTag(part, "ValliBody")
			part.Parent = m -- a rigged mesh's bones are its children and come along
			if not rigged and part.Name:find("_Head_", 1, true) then
				table.insert(rig.parts, { part = part, offset = part.CFrame }) -- the root is at the origin here
			end
		end
	end
	body:Destroy()
	local anchor = prefab:GetAttribute("Anchor_head")
	local headPos = if typeof(anchor) == "Vector3" then anchor - hem else Vector3.new(0, 3.3, 0)
	eyeHeight = headPos.Y + ROOT_TO_FEET
	local head = addPart(m, "Head", { Size = Vector3.new(1, 1, 1), Transparency = 1 }, CFrame.new(headPos))
	CollectionService:RemoveTag(head, "ValliBody")
	table.insert(rig.parts, { part = head, offset = head.CFrame })
	local neck = prefab:GetAttribute("Anchor_neck")
	if not rigged and typeof(neck) == "Vector3" and #rig.parts > 1 then
		rig.neck = CFrame.new(neck - hem)
		headRig = rig
	end
	m:SetAttribute("Rigged", rigged)
	return true
end

-- The old body made of plain parts, used only if the Mohini model is missing.
local function addPartsBody(m: Model)
	local vertical = CFrame.Angles(0, 0, math.rad(90)) -- cylinders point along X; this stands them up
	-- Saree skirt (y -3.9 .. 1.3)
	addPart(m, "Saree", {
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(5.2, 2.5, 2.5),
		Color = SAREE,
		Material = Enum.Material.Fabric,
	}, CFrame.new(0, -1.3, 0) * vertical)
	-- Red border at the hem
	addPart(m, "SareeBorder", {
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.35, 2.58, 2.58),
		Color = Color3.fromRGB(140, 15, 20),
		Material = Enum.Material.Fabric,
	}, CFrame.new(0, -3.7, 0) * vertical)
	-- Blouse / upper body
	addPart(m, "Torso", {
		Size = Vector3.new(1.6, 1.8, 0.9),
		Color = SAREE,
		Material = Enum.Material.Fabric,
	}, CFrame.new(0, 2.1, 0))
	-- Pallu (saree end over the shoulder)
	addPart(m, "Pallu", {
		Size = Vector3.new(0.5, 3.6, 1.05),
		Color = SAREE,
		Material = Enum.Material.Fabric,
	}, CFrame.new(0.35, 1.5, 0) * CFrame.Angles(0, 0, math.rad(-24)))
	-- Arms hanging slightly forward
	for _, side in { -1, 1 } do
		addPart(m, if side < 0 then "LeftArm" else "RightArm", {
			Size = Vector3.new(0.32, 3.1, 0.32),
			Color = SKIN,
			Material = Enum.Material.SmoothPlastic,
		}, CFrame.new(side * 1.0, 1.1, -0.25) * CFrame.Angles(math.rad(-14), 0, side * math.rad(4)))
	end
	-- Head (tilted a little, which looks wrong in a good way)
	addPart(m, "Head", {
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(1.45, 1.45, 1.45),
		Color = SKIN,
		Material = Enum.Material.SmoothPlastic,
	}, CFrame.new(0, 3.75, 0) * CFrame.Angles(0, 0, math.rad(12)))
	-- Hollow black eyes with a faint red glint
	for _, side in { -1, 1 } do
		addPart(m, "Eye", {
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.26, 0.26, 0.26),
			Color = Color3.new(0, 0, 0),
		}, CFrame.new(side * 0.28, 3.85, -0.62))
		addPart(m, "Glint", {
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.07, 0.07, 0.07),
			Color = Color3.fromRGB(255, 40, 40),
			Material = Enum.Material.Neon,
		}, CFrame.new(side * 0.28, 3.85, -0.74))
	end
	-- Long black hair: cap, back, and strands hanging over the face
	addPart(m, "HairCap", {
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(1.6, 1.6, 1.6),
		Color = HAIR,
	}, CFrame.new(0, 3.9, 0.15))
	addPart(m, "HairBack", {
		Size = Vector3.new(1.5, 4.4, 0.35),
		Color = HAIR,
	}, CFrame.new(0, 1.9, 0.6))
	for _, x in { -0.42, -0.12, 0.38 } do
		addPart(m, "HairStrand", {
			Size = Vector3.new(0.22, 2.2, 0.15),
			Color = HAIR,
		}, CFrame.new(x, 3.0, -0.72))
	end
	-- Jasmine (malli poo) string in her hair
	for i = 0, 5 do
		addPart(m, "Jasmine", {
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.24, 0.24, 0.24),
			Color = Color3.fromRGB(255, 255, 245),
			Material = Enum.Material.SmoothPlastic,
		}, CFrame.new(-0.4 + i * 0.16, 3.35 - math.abs(i - 2.5) * 0.08, 0.82))
	end
end

local function buildModel(): Model
	local m = Instance.new("Model")
	m.Name = "Mohini"

	local r = addPart(m, "Root", { Size = Vector3.new(2, 8, 2), Transparency = 1 }, CFrame.new())
	CollectionService:RemoveTag(r, "ValliBody")
	m.PrimaryPart = r

	if not addMeshBody(m) then
		addPartsBody(m)
	end

	-- Falling jasmine petals: a clue everybody can see.
	local petals = Instance.new("ParticleEmitter")
	petals.Name = "Petals"
	petals.Rate = 3
	petals.Lifetime = NumberRange.new(2.5, 4)
	petals.Speed = NumberRange.new(0.3, 0.8)
	petals.SpreadAngle = Vector2.new(40, 40)
	petals.Acceleration = Vector3.new(0, -1.5, 0)
	petals.Size = NumberSequence.new(0.14)
	petals.Color = ColorSequence.new(Color3.fromRGB(255, 255, 240))
	petals.LightEmission = 0.4
	petals.Rotation = NumberRange.new(0, 360)
	petals.RotSpeed = NumberRange.new(-60, 60)
	petals.Parent = r

	CollectionService:AddTag(m, "Ghost")
	m:SetAttribute("Manifest", false)
	m:SetAttribute("BrainState", "Idle")
	return m
end

-- HELPERS ----------------------------------------------------------------

local function setBrain(newState: string)
	if brainState == "Search" and newState ~= "Search" then
		searchToken += 1
	end
	if newState ~= "Investigate" then
		rushingLamp = false
	end
	if newState ~= "Investigate" and newState ~= "Approach" and newState ~= "Search" then
		guaranteedTarget = nil
	end
	-- Leaving her walk-up / search: the hidden player stops seeing her body
	if searchVictim and newState ~= "Approach" and newState ~= "Extract" and newState ~= "Search" then
		searchVictim:SetAttribute("SearchIncoming", nil)
		searchVictim = nil
	end
	brainState = newState
	if model then
		model:SetAttribute("BrainState", newState)
		model:SetAttribute("Manifest", hunting and newState ~= "Idle" and newState ~= "Vanished")
	end
	if kolusu then
		SoundUtil.setSpeed(
			kolusu,
			if newState == "Chase" then 1.5
				elseif newState == "Investigate" then 1.15
				elseif newState == "Approach" then 0.8 -- slow, heavy steps up to your hiding spot
				elseif newState == "SofaStalk" then 0.75
				else 1
		)
		if not hunting or newState == "Vanished" or newState == "Idle" or newState == "SofaStalk" then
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
	if player:GetAttribute("AdminGod") == true then
		return false
	end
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

local function canGrab(player: Player): boolean
	if State.get("TVDone") ~= true or State.get("CutsceneBuffer") == true then
		return false
	end
	if not canTarget(player) then
		return false
	end
	if player:GetAttribute("Struggling") == true then
		return false
	end
	local now = workspace:GetServerTimeNow()
	if (player:GetAttribute("StunUntil") or 0) > now or (player:GetAttribute("LampGraceUntil") or 0) > now then
		return false
	end
	return true
end

local function eyePos(): Vector3
	return groundPos + Vector3.new(0, cfg.HoverHeight + eyeHeight, 0)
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

-- Her head jerks to a new angle now and then, holds it, and slowly comes back: sudden twitches
-- visible as she moves. More often while she hunts. Runs inside placeModel (Heartbeat).
-- On the rigged body the server only picks the angle and the hold (attributes Twitch and
-- TwitchUntil); every client turns the Head bone and eases it back (GhostPose.luau).
local function twitchHead(dt: number)
	local rig = headRig
	if not model or not (rig or rigged) then
		return
	end
	local tc = cfg.Twitch
	local now = os.clock()
	if now >= twitchNext then
		local function deg(limit: number): number
			return math.rad(twitchRandom:NextNumber(-limit, limit))
		end
		twitchTarget = Vector3.new(deg(tc.MaxPitch), deg(tc.MaxYaw), deg(tc.MaxRoll))
		twitchAngles = twitchTarget -- a jerk, not a turn
		twitchHoldUntil = now + twitchRandom:NextNumber(tc.HoldMin, tc.HoldMax)
		local hunting = brainState == "Chase" or brainState == "Extract"
		twitchNext = twitchHoldUntil + twitchRandom:NextNumber(tc.MinGap, tc.MaxGap) * (if hunting then tc.HuntGapScale else 1)
		if rigged then
			model:SetAttribute("Twitch", twitchTarget)
			model:SetAttribute("TwitchUntil", workspace:GetServerTimeNow() + (twitchHoldUntil - now))
		end
	elseif now >= twitchHoldUntil then
		twitchAngles = twitchAngles:Lerp(Vector3.zero, math.min(1, dt * tc.ReturnSpeed))
	end
	if not rig or twitchAngles.Magnitude < 0.002 then
		return -- rigged (clients turn the bone), or at rest: PivotTo already put the head where it belongs
	end
	local neck = model:GetPivot() * rig.neck
	local turn = neck * CFrame.Angles(twitchAngles.X, twitchAngles.Y, twitchAngles.Z) * rig.neck:Inverse()
	for _, entry in rig.parts do
		entry.part.CFrame = turn * entry.offset
	end
end

-- While she chases someone close enough, her rigged body reaches for them: the point goes to
-- clients as the attribute ReachAt, a few times a second (GhostPose.luau smooths it). catch()
-- sets it to her victim for the lunge.
local function updateReach()
	if not rigged or not model or brainState == "Vanished" then
		return
	end
	local now = os.clock()
	local rc = cfg.Pose.Reach
	if now - lastReachSend < rc.UpdateInterval then
		return
	end
	lastReachSend = now
	local point: Vector3? = nil
	if grabTarget and grabTarget.Parent then
		local gr = getRoot(grabTarget)
		if gr then
			point = gr.Position + Vector3.new(0, 0.8, 0)
		end
	elseif brainState == "Struggle" and struggleTarget and struggleTarget.Parent then
		local sr = getRoot(struggleTarget)
		if sr then
			point = sr.Position
		end
	else
		local r = if brainState == "Chase" and target and canTarget(target) then getRoot(target) else nil
		if r and now - lastSeen < 1 and (r.Position - eyePos()).Magnitude <= rc.Distance then
			point = r.Position + Vector3.new(0, 0.8, 0) -- chest height
		end
		-- Searching a hiding spot: her real arm reaches in while her hand is "in" (Hide.search sets HandIn)
		if brainState == "Search" and target and target:GetAttribute("HandIn") == true then
			local tr = getRoot(target)
			if tr then
				point = tr.Position
			end
		end
	end
	if model:GetAttribute("ReachAt") ~= point then
		model:SetAttribute("ReachAt", point)
	end
end

local function placeModel(dt: number)
	if not model then
		return
	end
	local bob = math.sin(os.clock() * 1.7) * 0.18
	local centre = groundPos + Vector3.new(0, cfg.HoverHeight + ROOT_TO_FEET + bob, 0)
	local look = if facing.Magnitude > 0.01 then facing.Unit else Vector3.new(0, 0, -1)
	model:PivotTo(CFrame.lookAt(centre, centre + look))
	twitchHead(dt)
	updateReach()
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
	-- No path: if it's close and nothing is in the way, float straight there.
	-- (The ray stops her drifting through walls or locked doors.)
	local up = Vector3.new(0, 3, 0)
	if (flat(dest) - flat(groundPos)).Magnitude < 12 and hasLineOfSight(groundPos + up, toGround(dest) + up) then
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
	local pool = wanderPoints
	if finalePos then
		local radius = Config.Lamp.FinalePatrolRadius or 42
		local near = {}
		for _, p in wanderPoints do
			if (flat(p) - flat(finalePos)).Magnitude <= radius then
				table.insert(near, p)
			end
		end
		if #near > 0 then
			pool = near
		end
	end
	for _ = 1, 4 do
		local p = pool[math.random(1, #pool)]
		if (flat(p) - flat(groundPos)).Magnitude > 10 then
			goTo(p, true)
			return
		end
	end
	goTo(pool[math.random(1, #pool)], true)
end

local function speedForState(): number
	local p = getPhase()
	if brainState == "Chase" or brainState == "Extract" then
		return p.ChaseSpeed or cfg.ChaseSpeed
	elseif brainState == "Investigate" then
		if rushingLamp then
			return Config.Lamp.RushSpeed or p.ChaseSpeed or cfg.ChaseSpeed
		end
		return p.InvestigateSpeed or cfg.InvestigateSpeed
	end
	return p.WanderSpeed or cfg.WanderSpeed
end

-- CATCHING -------------------------------------------------------------------

local function clearStruggleState(player: Player?)
	if not player or not player.Parent then
		return
	end
	player:SetAttribute("Struggling", nil)
	player:SetAttribute("StruggleProgress", nil)
	player:SetAttribute("StruggleUntil", nil)
	local r = getRoot(player)
	if r and r.Anchored and not player:GetAttribute("Downed") and not player:GetAttribute("Hidden") then
		r.Anchored = false
	end
end

local function shovePlayer(player: Player, fromPos: Vector3, distance: number)
	local victimRoot = getRoot(player)
	if not victimRoot then
		return
	end
	if victimRoot.Anchored and not player:GetAttribute("Downed") and not player:GetAttribute("Hidden") then
		victimRoot.Anchored = false
	end
	local delta = flat(victimRoot.Position) - flat(fromPos)
	local dir = if delta.Magnitude > 0.05 then delta.Unit else -facing
	if dir.Magnitude < 0.05 then
		dir = Vector3.new(0, 0, -1)
	end
	local ignore: { Instance } = {}
	if player.Character then
		table.insert(ignore, player.Character)
	end
	if model then
		table.insert(ignore, model)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	local hit = workspace:Raycast(victimRoot.Position, dir * distance, params)
	local travel = if hit then math.max(0, hit.Distance - 2) else distance
	local dest = victimRoot.Position + dir * travel
	victimRoot.AssemblyLinearVelocity = Vector3.zero
	victimRoot.CFrame = CFrame.new(dest) * victimRoot.CFrame.Rotation
end

local function vanish(player: Player?, manifestSeconds: number?)
	if not model then
		return
	end
	searchToken += 1
	grabTarget = nil
	local myGeneration = generation
	setBrain("Vanished")
	target = nil
	waypoints = {}
	local victimRoot = if player then getRoot(player) else nil
	if victimRoot then
		local look = flat(victimRoot.Position) - flat(groundPos)
		if look.Magnitude > 0.05 then
			facing = look.Unit
		end
	end
	model:SetAttribute("Manifest", true)
	if rigged and victimRoot then
		model:SetAttribute("ReachAt", victimRoot.Position) -- clients throw both arms at her victim
	end
	placeModel(0)

	task.delay(manifestSeconds or 1.8, function()
		if generation ~= myGeneration or not model or brainState ~= "Vanished" then
			return
		end
		model:SetAttribute("Manifest", false)
		model:SetAttribute("ReachAt", nil)
		-- Vanish to a random spot far from her victim
		local best, bestDist = lairPos, -1
		local vr = if player then getRoot(player) else nil
		for _ = 1, 6 do
			local p = wanderPoints[math.random(1, math.max(1, #wanderPoints))] or lairPos
			local d = if vr then (flat(p) - flat(vr.Position)).Magnitude else 0
			if d > bestDist then
				best, bestDist = p, d
			end
		end
		teleportTo(best)
	end)
	task.delay(cfg.CatchCooldownSeconds, function()
		if generation == myGeneration and active and brainState == "Vanished" then
			setBrain("Wander")
			pickWander()
		end
	end)
end

local function catch(player: Player)
	if player:GetAttribute("AdminGod") == true then
		return
	end
	if brainState == "Vanished" or not model then
		return
	end
	clearStruggleState(player)
	vanish(player, 1.8)
	PlayerService.down(player, model)
end

local function handleGrab(player: Player)
	if player:GetAttribute("AdminGod") == true then
		return
	end
	if PlayerService.isDowned(player) or brainState == "Vanished" or brainState == "Struggle" or not model or not active then
		return
	end
	if State.get("TVDone") ~= true or State.get("CutsceneBuffer") == true then
		return
	end
	local catchCfg = Config.Catch or {}
	local clock = State.get("Clock") or 0
	local graceSeconds = catchCfg.GraceSeconds or 5

	-- Before 10:00 PM: never downs; warning flash + shove + short stun + vanish.
	if clock < 22 * 60 then
		State.scare(player, "warning_grab", model)
		shovePlayer(player, groundPos, catchCfg.ShoveDistance or 8)
		local serverNow = workspace:GetServerTimeNow()
		player:SetAttribute("StunUntil", serverNow + (catchCfg.StunSeconds or 1.5))
		player:SetAttribute("GraceUntil", serverNow + graceSeconds)
		vanish(player, 0.9)
		return
	end

	-- From 10:00 PM: each player's first grab of the night is a mash struggle.
	if not struggledThisNight[player] then
		struggledThisNight[player] = true
		player:SetAttribute("StruggleUsed", true) -- the HUD's health bar drops to half: the next grab downs
		struggleToken += 1
		local myStruggle = struggleToken
		local myGeneration = generation
		struggleTarget = player
		struggleTaps = 0
		struggleLastTap = 0
		grabTarget = nil
		searchToken += 1
		setBrain("Struggle")
		target = nil
		waypoints = {}
		local victimRoot = getRoot(player)
		if victimRoot then
			local look = flat(victimRoot.Position) - flat(groundPos)
			if look.Magnitude > 0.05 then
				facing = look.Unit
			end
			victimRoot.AssemblyLinearVelocity = Vector3.zero
			victimRoot.Anchored = true
		end
		model:SetAttribute("Manifest", true)
		if rigged and victimRoot then
			model:SetAttribute("ReachAt", victimRoot.Position)
		end
		placeModel(0)
		if root then
			SoundUtil.playOnce(root, "JumpscareScream", { Volume = 0.9, RollOffMinDistance = 12, RollOffMaxDistance = 70 })
		end
		local duration = catchCfg.StruggleSeconds or 2.5
		player:SetAttribute("Struggling", true)
		player:SetAttribute("StruggleProgress", 0)
		player:SetAttribute("StruggleUntil", workspace:GetServerTimeNow() + duration)
		State.notify(player, "She has you! Mash E (or tap) to break free!", "scare")
		task.delay(duration, function()
			if generation == myGeneration and struggleToken == myStruggle and struggleTarget == player and brainState == "Struggle" then
				struggleTarget = nil
				clearStruggleState(player)
				if player.Parent and State.get("Phase") == "Playing" and player:GetAttribute("AdminGod") ~= true then
					catch(player)
				else
					vanish(nil, 0.5)
				end
			end
		end)
		return
	end

	catch(player)
end

-- SEARCHING A HIDING SPOT -----------------------------------------------------

-- She stands at `victim`'s hiding spot and reaches in (Hide.search, which yields).
-- noAbort = true: she SAW you hide, so a noise somewhere else won't distract her.
local function startSearch(victim: Player, reaches: number, noAbort: boolean): boolean
	if victim:GetAttribute("Hidden") ~= true then
		return false
	end
	local spotPos = Hide.getSpotPosition(victim)
	if not spotPos then
		return false
	end
	searchToken += 1
	local mySearch = searchToken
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
		local function searchStillActive(): boolean
			return generation == myGeneration and searchToken == mySearch and active and brainState == "Search"
		end

		local ok, found = pcall(function(): boolean
			-- She stands right outside first: the hidden player sees her feet and hears her kolusu stop
			local standUntil = os.clock() + (Config.Breath.StandSeconds or 1.6)
			while os.clock() < standUntil do
				if not searchStillActive() or not victim.Parent or not victim:GetAttribute("Hidden") then
					return false
				end
				task.wait(0.1)
			end
			if not searchStillActive() or not victim.Parent or not victim:GetAttribute("Hidden") then
				return false
			end
			searchedThisNight[victim] = true
			momentSearched[victim] = true
			return Hide.search(victim, reaches, function()
				return not noAbort and Noise.heardBy(groundPos, since) ~= nil
			end, function()
				-- she caught somebody who walked into her meanwhile, or the night ended: her hand is gone
				return not searchStillActive()
			end)
		end)

		if not ok then
			warn("[Ghost] search error:", found)
			Hide.abortSearch(victim)
			if searchStillActive() then
				target = nil
				setBrain("Investigate")
				lingerUntil = 0
				lastSearchAt = os.clock()
			end
			return
		end

		if not searchStillActive() then
			return -- the night ended, she vanished, or another command took over meanwhile
		end

		lastSearchAt = os.clock()
		if not victim.Parent or not victim:GetAttribute("Hidden") then
			target = nil
			setBrain("Investigate")
			lingerUntil = 0
			return
		end
		if found then
			if victim:GetAttribute("AdminGod") == true then
				State.notify(victim, "Valli found you (God Mode ON).", "info")
				target = nil
				setBrain("Investigate")
				lingerUntil = 0
				return
			end
			Hide.leave(victim)
			handleGrab(victim)
			return
		end
		-- You held on. She goes to whatever she heard, or looks around here.
		target = nil
		setBrain("Investigate")
		lingerUntil = 0
		goTo(Noise.heardBy(groundPos, since) or groundPos, true)
	end)
	return true
end

-- BRAIN (runs every ThinkInterval) ------------------------------------------

local function guaranteedSearchExit(player: Player, now: number, serverNow: number): Vector3?
	local alreadySearched = if momentActive then momentSearched[player] else searchedThisNight[player]
	local entered = Hide.getEnteredAt(player)
	if not alreadySearched and not player:GetAttribute("Downed") and player:GetAttribute("AdminGod") ~= true
		and (player:GetAttribute("GraceUntil") or 0) <= serverNow
		and entered and now - entered >= (Config.Breath.GuaranteedHideGraceSeconds or 4) then
		return Hide.getExitPosition(player)
	end
	return nil
end

local function think()
	if debugFrozen or not active or brainState == "Vanished" or brainState == "Idle" or brainState == "Struggle" or not model then
		return
	end
	if State.get("TVDone") ~= true or State.get("CutsceneBuffer") == true then
		return
	end
	if brainState == "Search" or brainState == "SofaStalk" then
		return -- Hide.search or TV sofa reveal is running: she stands still right there
	end
	local myGeneration, mySearch = generation, searchToken
	local function thinkInterrupted(): boolean
		return debugFrozen
			or not active
			or not model
			or generation ~= myGeneration
			or searchToken ~= mySearch
			or brainState == "Vanished"
			or brainState == "Search"
			or brainState == "Struggle"
			or brainState == "Idle"
	end
	local now = os.clock()
	local eye = eyePos()
	local phase = getPhase()

	-- Early guided steps (before HuntAfterStep): she only stalks and flickers lights; no chasing or searching.
	if hunting then
		-- 1) Can she SEE anyone?
		local seen: Player? = nil
		local seenDist = math.huge
		local baseSight = phase.SightRange or cfg.SightRange
		local torchSight = phase.TorchSightRange or cfg.TorchSightRange
		for _, player in Players:GetPlayers() do
			if canTarget(player) then
				local r = getRoot(player) :: BasePart
				local d = (r.Position - eye).Magnitude
				local range = if player:GetAttribute("TorchOn") then torchSight else baseSight
				if player:GetAttribute("Crouching") == true then
					range *= cfg.CrouchSightFactor or 0.65 -- keeping low: she has to be nearer to see you
				end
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
				if not Config.Story.Guided and now - (lastSpottedScare[seen] or 0) >= Config.Scares.SpottedCooldownSeconds then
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
					searchVictim = target
					target:SetAttribute("SearchIncoming", true)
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

		if thinkInterrupted() then
			return
		end

		-- 2) Can she HEAR anything? (only if she isn't busy hunting or walking to guaranteed search)
		if brainState ~= "Chase" and brainState ~= "Extract" and brainState ~= "Approach" and not guaranteedTarget then
			local heard = Noise.heardBy(groundPos, lastNoiseCheck, phase.HearingScale)
			if heard then
				rushingLamp = finalePos ~= nil and (flat(heard) - flat(finalePos :: Vector3)).Magnitude <= 10
				setBrain("Investigate")
				goTo(heard, true)
				lingerUntil = 0
			end
		end
		lastNoiseCheck = now

		if thinkInterrupted() then
			return
		end

		-- 2b) Guaranteed hold-breath search once per player per night when they hide after GuaranteedClockMinutes
		if guaranteedTarget and (not guaranteedTarget.Parent or not Hide.isHidden(guaranteedTarget)) then
			guaranteedTarget = nil
		end
		if
			(brainState == "Wander" or (brainState == "Investigate" and not rushingLamp and not guaranteedTarget))
			and State.get("TVDone") == true
			and (momentActive or (State.get("Clock") or 0) >= (Config.Breath.GuaranteedClockMinutes or 1280))
			and now - lastSearchAt >= (Config.Breath.SearchCooldownSeconds or 15)
		then
			local serverNow = workspace:GetServerTimeNow()
			local searchRadius = Config.Breath.SearchRadius or 12
			for _, hp in Hide.getHiddenPlayers() do
				local exitPos = guaranteedSearchExit(hp, now, serverNow)
				if exitPos then
					if (flat(exitPos) - flat(groundPos)).Magnitude <= searchRadius and now >= approachBackoffUntil then
						setBrain("Approach")
						target = hp
						approachReaches = Config.Breath.Reaches or 2
						searchVictim = hp
						hp:SetAttribute("SearchIncoming", true)
						goTo(exitPos, true)
						return
					elseif (flat(exitPos) - flat(groundPos)).Magnitude > searchRadius then
						guaranteedTarget = hp
						setBrain("Investigate")
						lingerUntil = 0
						goTo(exitPos, true)
						return
					end
				end
			end
		end

		-- 3) Act on the current state
		if brainState == "Chase" and target then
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
				if not startSearch(target, Config.Breath.ExtractReaches or 3, true) then
					target = nil
					setBrain("Investigate")
					lingerUntil = 0
				end
				return
			elseif #waypoints == 0 then
				target = nil -- can't reach the hiding spot; give up
				setBrain("Investigate")
			end
		elseif brainState == "Approach" and target then
			-- Walking slowly up to an occupied hiding spot she found while looking around
			if not target.Parent or not target:GetAttribute("Hidden") then
				target = nil
				setBrain("Investigate")
				lingerUntil = 0
			elseif reachedGoal(3) then
				if not startSearch(target, approachReaches, false) then
					target = nil
					setBrain("Investigate")
					lingerUntil = 0
				end
				return
			elseif #waypoints == 0 then
				target = nil -- can't reach the spot; give up briefly so Investigate doesn't ping-pong
				approachBackoffUntil = now + 5
				setBrain("Investigate")
				lingerUntil = 0
			end
		elseif brainState == "Investigate" then
			if reachedGoal(3) or #waypoints == 0 then
				rushingLamp = false
				guaranteedTarget = nil
				if lingerUntil == 0 then
					lingerUntil = now + 2.5 -- look around for a moment
					-- Someone hiding right here? Guaranteed on their first search of the night, else phase SearchChance.
					local hidden = Hide.occupantNear(groundPos, Config.Breath.SearchRadius or 12)
					local searchChance = if hidden and not searchedThisNight[hidden]
						then 1
						else (phase.SearchChance or Config.Breath.SearchChance or 0.5)
					if
						hidden
						and hidden:GetAttribute("AdminGod") ~= true
						and (hidden:GetAttribute("GraceUntil") or 0) <= workspace:GetServerTimeNow()
						and now >= approachBackoffUntil
						and now - lastSearchAt > (Config.Breath.SearchCooldownSeconds or 15)
						and math.random() < searchChance
					then
						local exitPos = Hide.getExitPosition(hidden)
						if exitPos then
							-- She walks up slowly (no teleport) so the hidden player watches her come
							setBrain("Approach")
							target = hidden
							approachReaches = Config.Breath.Reaches or 2
							searchVictim = hidden
							hidden:SetAttribute("SearchIncoming", true)
							goTo(exitPos, true)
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
	else
		-- Stalking only: keep her patrolling quietly without chasing or hunting
		lastNoiseCheck = now
		if brainState ~= "Wander" then
			setBrain("Wander")
		end
		if reachedGoal(3) or #waypoints == 0 then
			pickWander()
		end
		if math.random() < 0.008 then
			SoundUtil.playOnce(root :: BasePart, "Whisper", { Volume = 0.45 })
		end
	end

	-- 4) Spooky side effects (skip if she vanished or started searching while we were pathing)
	if thinkInterrupted() then
		return
	end
	Doors.openNear(groundPos, 6)
	local flickerChance = phase.FlickerChance or 0.15
	if brainState == "Chase" or brainState == "Extract" or math.random() < flickerChance then
		Lights.flickerNear(groundPos, cfg.LightFlickerRadius)
	end
end

-- MOVEMENT (every frame) ------------------------------------------------------

local function step(dt: number)
	if not active or not model then
		return
	end
	if not debugFrozen and brainState == "Struggle" then
		if struggleTarget and struggleTarget.Parent then
			local sr = getRoot(struggleTarget)
			if sr then
				local look = flat(sr.Position) - flat(groundPos)
				if look.Magnitude > 0.05 then
					facing = look.Unit
				end
			end
		end
		placeModel(dt)
		return
	end
	if not debugFrozen and brainState ~= "Vanished" and brainState ~= "Idle" and brainState ~= "SofaStalk" then
		local catchCfg = Config.Catch or {}
		local windupSeconds = catchCfg.WindupSeconds or 0.7
		local escapeRange = cfg.CatchDistance + (catchCfg.WindupEscapeMargin or 1.0)

		-- Active wind-up tell: she reaches and slows briefly; run or dodge out of range to break it.
		if grabTarget then
			local gr = if grabTarget.Parent and canGrab(grabTarget) then getRoot(grabTarget) else nil
			local inRange = false
			if gr then
				local d = (flat(gr.Position) - flat(groundPos)).Magnitude
				inRange = d <= escapeRange
					and math.abs(gr.Position.Y - groundPos.Y) < 8
					and hasLineOfSight(groundPos + Vector3.new(0, 3, 0), gr.Position)
			end
			if not inRange or not gr then
				grabTarget = nil
				model:SetAttribute("ReachAt", nil)
			else
				local look = flat(gr.Position) - flat(groundPos)
				if look.Magnitude > 0.05 then
					facing = facing:Lerp(look.Unit, math.min(1, dt * 10))
				end
				if os.clock() - grabStarted >= windupSeconds then
					local victim = grabTarget
					grabTarget = nil
					handleGrab(victim)
					placeModel(dt)
					return
				end
			end
		end

		local nextPoint = waypoints[waypointIndex]
		if nextPoint and not grabTarget then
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

		-- Entering grab range starts a short wind-up tell instead of an instant kill (only when hunting!)
		if hunting and not grabTarget and brainState ~= "Search" then
			for _, player in Players:GetPlayers() do
				if canGrab(player) then
					local r = getRoot(player) :: BasePart
					local d = (flat(r.Position) - flat(groundPos)).Magnitude
					-- (no catching through walls: she must be able to "touch" you)
					if
						d <= cfg.CatchDistance
						and math.abs(r.Position.Y - groundPos.Y) < 8
						and hasLineOfSight(groundPos + Vector3.new(0, 3, 0), r.Position)
					then
						grabTarget = player
						grabStarted = os.clock()
						local look = flat(r.Position) - flat(groundPos)
						if look.Magnitude > 0.05 then
							facing = look.Unit
						end
						if rigged then
							model:SetAttribute("ReachAt", r.Position + Vector3.new(0, 0.8, 0))
						end
						if root then
							SoundUtil.playOnce(root, "JumpscareScream", { Volume = 0.85, RollOffMinDistance = 10, RollOffMaxDistance = 70 })
						end
						break
					end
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
	Players.PlayerRemoving:Connect(function(player)
		lastSpottedScare[player] = nil
		searchedThisNight[player] = nil
		struggledThisNight[player] = nil
		if grabTarget == player then
			grabTarget = nil
			if model then
				model:SetAttribute("ReachAt", nil)
			end
		end
		if struggleTarget == player then
			struggleToken += 1
			struggleTarget = nil
			if active and model and brainState == "Struggle" then
				vanish(nil, 0.5)
			end
		end
		if guaranteedTarget == player then
			guaranteedTarget = nil
		end
	end)

	State.Remotes.StruggleTap.OnServerEvent:Connect(function(player)
		if player ~= struggleTarget or brainState ~= "Struggle" or not active or State.get("Phase") ~= "Playing" then
			return
		end
		local now = os.clock()
		if now - struggleLastTap < 0.03 then
			return
		end
		struggleLastTap = now
		local catchCfg = Config.Catch or {}
		local needed = catchCfg.StruggleTaps or 8
		struggleTaps += 1
		player:SetAttribute("StruggleProgress", math.clamp(struggleTaps / needed, 0, 1))
		if struggleTaps >= needed then
			struggleToken += 1
			struggleTarget = nil
			clearStruggleState(player)
			shovePlayer(player, groundPos, catchCfg.ShoveDistance or 8)
			player:SetAttribute("GraceUntil", workspace:GetServerTimeNow() + (catchCfg.GraceSeconds or 5))
			State.notify(player, "You broke free! Run!", "info")
			vanish(player, 0.8)
		end
	end)
end

-- Create her (hidden in her lair, not active yet).
function Ghost.spawn()
	Ghost.despawn()
	generation += 1
	headRig = nil
	rigged = false
	twitchAngles = Vector3.zero
	twitchNext = 0
	table.clear(searchedThisNight)
	table.clear(struggledThisNight)
	for _, p in Players:GetPlayers() do
		p:SetAttribute("StruggleUsed", nil)
	end
	momentActive = false
	table.clear(momentSearched)
	guaranteedTarget = nil
	finalePos = nil
	rushingLamp = false
	approachBackoffUntil = 0
	hunting = false
	sofaStalkToken += 1
	grabTarget = nil
	struggleTarget = nil
	hunting = not (Config.Story and Config.Story.Guided == true)
	sofaStalkToken += 1
	model = buildModel()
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
	if brainState ~= "SofaStalk" then
		setBrain("Wander") -- the think loop picks her first destination
	end
end

function Ghost.setHunting(on: boolean)
	hunting = on == true
	if hunting and model and brainState ~= "Vanished" and brainState ~= "Idle" and brainState ~= "SofaStalk" then
		setBrain(brainState)
	end
	if not hunting then
		grabTarget = nil
		target = nil
		if active and model and brainState ~= "Idle" and brainState ~= "Vanished" and brainState ~= "SofaStalk" then
			setBrain("Wander")
			pickWander()
		end
	end
end

function Ghost.isHunting(): boolean
	return hunting
end

-- HUNT RHYTHM (driven by RoutineManager) ---------------------------------------

-- Is she in the middle of something that should not be cut off (chasing, grabbing, searching, struggling)?
function Ghost.huntBusy(): boolean
	if momentActive then
		local now, serverNow = os.clock(), workspace:GetServerTimeNow()
		for _, player in Hide.getHiddenPlayers() do
			if guaranteedSearchExit(player, now, serverNow) then
				return true
			end
		end
	end
	return grabTarget ~= nil
		or brainState == "Chase"
		or brainState == "Extract"
		or brainState == "Approach"
		or brainState == "Search"
		or brainState == "Struggle"
end

-- "She's coming": she enters from the far side of the flat, hunting, and searches each hidden player once.
function Ghost.beginHuntMoment()
	momentActive = true
	table.clear(momentSearched)
	lastSearchAt = 0
	if not active or not model or brainState == "Search" or brainState == "Struggle" then
		hunting = true
		return
	end
	Ghost.debugSendAway() -- start far from everyone, so they hear her coming
	hunting = true
	-- head for the nearest player out in the open; hidden players are found by the search check in think()
	local best: Vector3? = nil
	local bestDist = math.huge
	for _, p in Players:GetPlayers() do
		local r = getRoot(p)
		if r and canTarget(p) and p:GetAttribute("Hidden") ~= true then
			local d = (flat(r.Position) - flat(groundPos)).Magnitude
			if d < bestDist then
				best, bestDist = r.Position, d
			end
		end
	end
	setBrain("Investigate")
	lingerUntil = 0
	goTo(best or lairPos, true)
end

-- She has seen enough: she leaves (stays hunting only if `keepHunting`, e.g. after 10 PM).
function Ghost.endHuntMoment(keepHunting: boolean)
	momentActive = false
	if keepHunting then
		return
	end
	if brainState == "Struggle" then
		hunting = false -- the struggle finishes on its own; she does not chase afterwards
		return
	end
	Ghost.setHunting(false)
	if active and model and brainState ~= "Idle" and brainState ~= "Vanished" and brainState ~= "SofaStalk" then
		Ghost.debugSendAway()
	end
end

-- Let any existing search or struggle finish without starting another hunt interaction.
function Ghost.holdForBeat(): boolean
	if not hunting then
		return false
	end
	if brainState == "Search" or brainState == "Struggle" then
		hunting = false
		grabTarget = nil
		return true
	end
	searchToken += 1 -- invalidate any hunt think paused in pathfinding
	Ghost.setHunting(false)
	return true
end

function Ghost.beatBlocked(): boolean
	return brainState == "Search" or brainState == "Struggle"
		or (brainState == "Vanished" and model ~= nil and model:GetAttribute("Manifest") == true)
end

-- Each viewer dismisses Valli locally when they look directly at the sofa figure.
function Ghost.playSofaStalk(sofaPos: Vector3, lookAtPos: Vector3, onFinish: (() -> ())?)
	if not model then
		Ghost.spawn()
	end
	active = true
	sofaStalkToken += 1
	local myToken = sofaStalkToken
	local myGeneration = generation
	local storyCfg = Config.Story or {}
	local stalkSeconds = storyCfg.Beats.TV.Seconds - storyCfg.QuietLeadSeconds

	setBrain("SofaStalk")
	teleportTo(sofaPos)
	local dir = flat(lookAtPos) - flat(groundPos)
	if dir.Magnitude > 0.05 then
		facing = dir.Unit
	end
	placeModel(0)
	Lights.flickerNear(sofaPos, Config.Story.Beats.TV.FlickerRadius, true)
	if model then
		local head = model:FindFirstChild("Head")
		-- her chest, not her face: a player looking level at her body counts as seeing her
		model:SetAttribute("SofaFocus", if head and head:IsA("BasePart") then head.Position - Vector3.yAxis * 1.2 else groundPos + Vector3.yAxis * Config.Story.SofaLookHeight)
		model:SetAttribute("SofaBeat", myToken)
		model:SetAttribute("Manifest", true)
	end

	task.spawn(function()
		local deadline = os.clock() + stalkSeconds
		while generation == myGeneration and sofaStalkToken == myToken and active and model and brainState == "SofaStalk"
			and model:GetAttribute("SofaBeat") == myToken and os.clock() < deadline do
			task.wait(0.05)
		end
		if generation == myGeneration and sofaStalkToken == myToken and model and brainState == "SofaStalk" then
			model:SetAttribute("SofaBeat", nil)
			model:SetAttribute("SofaFocus", nil)
			model:SetAttribute("Manifest", false)
			teleportTo(lairPos)
			setBrain("Wander")
			pickWander()
			if onFinish then
				onFinish()
			end
		end
	end)
end

-- The client checks the camera angle. The server checks the current appearance and sightline.
function Ghost.dismissSofaStalk(player: Player, token: number)
	if not model or brainState ~= "SofaStalk" or model:GetAttribute("SofaBeat") ~= token
		or player:GetAttribute("Downed") or player:GetAttribute("Hidden") then
		return
	end
	local head = player.Character and player.Character:FindFirstChild("Head")
	local focus = model:GetAttribute("SofaFocus")
	local target = if typeof(focus) == "Vector3" then focus else groundPos + Vector3.yAxis * Config.Story.SofaLookHeight
	if not head or not head:IsA("BasePart") or (head.Position - target).Magnitude > Config.Story.SofaLookRange
		or not hasLineOfSight(head.Position, target) then
		return
	end
	Lights.flickerNear(groundPos, Config.Story.Beats.TV.FlickerRadius, true)
	State.Remotes.WorldScare:FireClient(player, "SofaDismiss", token)
end

-- Briefly place her nearby for a story beat when she isn't actively chasing/searching.
function Ghost.showMoment(pos: Vector3, lookAtPos: Vector3, seconds: number, manifestSeconds: number?)
	if not active or not model or debugFrozen then
		return
	end
	if brainState ~= "Wander" and brainState ~= "Investigate" then
		return
	end
	local myGeneration = generation
	local prevPos = groundPos
	setBrain("SofaStalk")
	teleportTo(pos)
	local dir = flat(lookAtPos) - flat(groundPos)
	if dir.Magnitude > 0.05 then
		facing = dir.Unit
	end
	placeModel(0)
	model:SetAttribute("Manifest", true)
	if manifestSeconds and manifestSeconds > 0 then
		model:SetAttribute("Manifest", true)
		task.delay(manifestSeconds, function()
			if generation == myGeneration and model and brainState == "SofaStalk" then
				model:SetAttribute("Manifest", false)
			end
		end)
	end
	task.delay(seconds, function()
		if generation == myGeneration and active and model and brainState == "SofaStalk" then
			model:SetAttribute("Manifest", false)
			teleportTo(prevPos)
			setBrain("Wander")
			pickWander()
		end
	end)
end

function Ghost.getModel(): Model?
	return model
end

function Ghost.isBusy(): boolean
	return model ~= nil and BUSY_STATES[brainState] == true
end

-- Finale climax (Proposal 9): once Pooja is unlocked and all items are collected, she patrols near the lamp.
function Ghost.setFinale(pos: Vector3)
	finalePos = toGround(pos)
	if not active or not model or debugFrozen then
		return
	end
	if brainState == "Wander" or brainState == "Investigate" then
		setBrain("Investigate")
		lingerUntil = 0
		goTo(pos, true)
	end
end

-- Someone started lighting the pooja lamp: rush there if patrolling/investigating (keep post-catch Vanished cooldown intact).
function Ghost.onLampHold(pos: Vector3)
	finalePos = toGround(pos)
	if not active or not model or debugFrozen then
		return
	end
	if brainState == "Wander" or brainState == "Investigate" then
		rushingLamp = true
		setBrain("Investigate")
		lingerUntil = 0
		goTo(pos, true)
	end
end

-- LAMP FINALE (Modules/LampFinale.luau): hold her outside the pooja door while hands are on the lamp.
-- Reuses the "SofaStalk" brain, which think() and step() already skip: she neither moves nor grabs.
local heldGeneration: number? = nil

function Ghost.holdAt(pos: Vector3, lookAtPos: Vector3): boolean
	if not active or not model or debugFrozen then
		return false
	end
	if heldGeneration == generation and brainState == "SofaStalk" then
		groundPos = toGround(pos)
		local dir = flat(lookAtPos) - flat(groundPos)
		if dir.Magnitude > 0.05 then
			facing = dir.Unit
		end
		placeModel(0)
		return true
	end
	if brainState ~= "Wander" and brainState ~= "Investigate" and brainState ~= "Chase" then
		return false -- Search / Extract / Approach / Struggle / Vanished / a story beat: LampFinale retries
	end
	grabTarget = nil
	target = nil
	model:SetAttribute("ReachAt", nil)
	searchToken += 1 -- a think() paused in goTo/ComputeAsync stops at its next thinkInterrupted()
	setBrain("SofaStalk")
	teleportTo(pos)
	local dir = flat(lookAtPos) - flat(groundPos)
	if dir.Magnitude > 0.05 then
		facing = dir.Unit
	end
	placeModel(0)
	heldGeneration = generation
	return true
end

-- rushTo: she bursts toward it at the lamp-rush speed; nil: back to wandering.
function Ghost.releaseHold(rushTo: Vector3?)
	local wasHeld = heldGeneration == generation
	heldGeneration = nil
	if not wasHeld or not active or not model or brainState ~= "SofaStalk" then
		return
	end
	if rushTo then
		finalePos = toGround(rushTo)
		setBrain("Investigate")
		rushingLamp = true
		lingerUntil = 0
		goTo(rushTo, true)
	else
		setBrain("Wander")
		pickWander()
	end
end

function Ghost.isHeld(): boolean
	return heldGeneration == generation and model ~= nil and brainState == "SofaStalk"
end

-- Win: brief moment of relief at the pooja lamp wick, then she rises and fades away.
function Ghost.banish()
	if not model then
		return
	end
	active = false
	sofaStalkToken += 1
	local m = model :: Model
	setBrain("Idle")
	if finalePos then
		local dir = flat(finalePos) - flat(groundPos)
		if dir.Magnitude > 0.05 then
			facing = dir.Unit
		end
	end
	m:SetAttribute("ReachAt", nil)
	m:SetAttribute("Manifest", true)
	placeModel(0)
	if root then
		local warm = Instance.new("PointLight")
		warm.Name = "BanishWarmth"
		warm.Color = Color3.fromRGB(255, 205, 120)
		warm.Brightness = 2.0
		warm.Range = 16
		warm.Parent = root
	end
	local startPos = groundPos
	local myGeneration = generation
	task.spawn(function()
		task.wait(0.6)
		if generation ~= myGeneration or not model then
			return
		end
		if root then
			SoundUtil.playOnce(root, "Banish", { Volume = 0.85, RollOffMaxDistance = 200 })
		end
		local info = TweenInfo.new(2.0, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		for _, part in m:GetDescendants() do
			if part:IsA("BasePart") and part.Name ~= "Root" then
				TweenService:Create(part, info, { Transparency = 1 }):Play()
			elseif part:IsA("ParticleEmitter") then
				part.Enabled = false
			end
		end
		local t = 0
		while t < 2.0 and generation == myGeneration and model do
			t += task.wait()
			groundPos = startPos + Vector3.new(0, t * 1.4, 0)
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
	if searchVictim then
		searchVictim:SetAttribute("SearchIncoming", nil)
		searchVictim = nil
	end
	if struggleTarget then
		clearStruggleState(struggleTarget)
		struggleTarget = nil
	end
	grabTarget = nil
	generation += 1
	searchToken += 1
	struggleToken += 1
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
	if searchVictim then
		searchVictim:SetAttribute("SearchIncoming", nil)
		searchVictim = nil
	end
	if struggleTarget then
		clearStruggleState(struggleTarget)
		struggleTarget = nil
	end
	grabTarget = nil
	generation += 1
	searchToken += 1
	struggleToken += 1
	active = false
	target = nil
	waypoints = {}
	goal = nil
	brainState = "Idle"
	table.clear(lastSpottedScare)
	table.clear(searchedThisNight)
	table.clear(struggledThisNight)
	for _, p in Players:GetPlayers() do
		p:SetAttribute("StruggleUsed", nil)
	end
	momentActive = false
	table.clear(momentSearched)
	guaranteedTarget = nil
	finalePos = nil
	rushingLamp = false
	approachBackoffUntil = 0
	hunting = false
	sofaStalkToken += 1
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
	headRig = nil
	rigged = false
	Noise.clear()
end

-- Testing helpers (used by Admin.luau) --------------------------------------

function Ghost.debugComeTo(player: Player): (boolean, string)
	if not active or not model then
		return false, "She is not awake yet. Use Skip TV first."
	end
	hunting = true
	sofaStalkToken += 1
	if debugFrozen then
		return false, "Valli is frozen. Unfreeze her first."
	end
	if brainState == "Vanished" then
		return false, "She is vanished right now. Try again in a moment."
	end
	if brainState == "Search" then
		return false, "She is already searching right now."
	end
	if brainState == "Struggle" then
		return false, "She is grabbing someone right now."
	end
	if player:GetAttribute("Hidden") == true then
		local exitPos = Hide.getExitPosition(player)
		if not exitPos or not Hide.getSpotPosition(player) then
			return false, "Could not find your hiding spot exit."
		end
		if searchVictim and searchVictim ~= player then
			searchVictim:SetAttribute("SearchIncoming", nil)
		end
		setBrain("Approach")
		target = player
		approachReaches = Config.Breath.Reaches or 2
		searchVictim = player
		player:SetAttribute("SearchIncoming", true)
		lingerUntil = 0
		goTo(exitPos, true)
		return true, "Valli is walking slowly to your hiding spot."
	end
	local playerRoot = getRoot(player)
	if not playerRoot then
		return false, "No character found."
	end
	target = nil
	setBrain("Investigate")
	lingerUntil = 0
	goTo(playerRoot.Position, true)
	return true, "Valli is coming to your position."
end

function Ghost.debugSearchNow(player: Player): (boolean, string)
	if player:GetAttribute("Hidden") ~= true then
		return false, "Hide first"
	end
	if not active or not model then
		return false, "She is not awake yet. Use Skip TV first."
	end
	hunting = true
	sofaStalkToken += 1
	if brainState == "Vanished" then
		return false, "She is vanished right now. Try again in a moment."
	end
	if brainState == "Search" then
		return false, "She is already searching right now."
	end
	if brainState == "Struggle" then
		return false, "She is grabbing someone right now."
	end
	local exitPos = Hide.getExitPosition(player)
	if not exitPos or not Hide.getSpotPosition(player) then
		return false, "Hide first"
	end
	teleportTo(exitPos)
	lingerUntil = 0
	lastSeen = 0
	lastSeenPos = nil
	if searchVictim and searchVictim ~= player then
		searchVictim:SetAttribute("SearchIncoming", nil)
	end
	searchVictim = player
	player:SetAttribute("SearchIncoming", true)
	startSearch(player, Config.Breath.Reaches or 2, true)
	return true, "Valli is searching your hiding spot now."
end

function Ghost.debugSendAway(): (boolean, string)
	if not active or not model then
		return false, "She is not awake yet. Use Skip TV first."
	end
	local points = if #wanderPoints > 0 then wanderPoints else { lairPos }
	local best = points[1]
	local bestMinDist = -1
	for _, wp in points do
		local minDist = math.huge
		local anyPlayer = false
		for _, p in Players:GetPlayers() do
			local r = getRoot(p)
			if r then
				anyPlayer = true
				local d = (flat(wp) - flat(r.Position)).Magnitude
				if d < minDist then
					minDist = d
				end
			end
		end
		if not anyPlayer then
			minDist = 0
		end
		if minDist > bestMinDist then
			bestMinDist = minDist
			best = wp
		end
	end
	searchToken += 1
	struggleToken += 1
	if struggleTarget then
		clearStruggleState(struggleTarget)
		struggleTarget = nil
	end
	grabTarget = nil
	target = nil
	lingerUntil = 0
	lastSeen = 0
	lastSeenPos = nil
	lastNoiseCheck = os.clock()
	if model then
		model:SetAttribute("ReachAt", nil)
	end
	setBrain("Wander")
	teleportTo(best)
	return true, "Sent Valli to the farthest waypoint."
end

function Ghost.debugSetFrozen(on: boolean): boolean
	debugFrozen = on == true
	State.set("DebugGhostFrozen", debugFrozen)
	return debugFrozen
end

return Ghost
