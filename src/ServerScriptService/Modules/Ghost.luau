-- Ghost: "Mohini", the woman in the white saree.
--
-- Her body is an AI-made model: the rigged one (ReplicatedStorage.Assets.Props.MohiniRig, whose
-- bones every client poses in GhostPose.luau), else the older one with a separate head mesh
-- (Props.Mohini), else plain parts. She floats a little above the floor and moves with
-- PathfindingService.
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
	CollectionService:AddTag(part, "CameraOnly")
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
			CollectionService:AddTag(part, "CameraOnly")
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
	CollectionService:RemoveTag(head, "CameraOnly")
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
	CollectionService:RemoveTag(r, "CameraOnly")
	m.PrimaryPart = r

	if not addMeshBody(m) then
		addPartsBody(m)
	end

	-- Falling jasmine petals: a clue everybody can see, even without the camera.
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
	-- Leaving her walk-up / search: the hidden player stops seeing her body
	if searchVictim and newState ~= "Approach" and newState ~= "Extract" and newState ~= "Search" then
		searchVictim:SetAttribute("SearchIncoming", nil)
		searchVictim = nil
	end
	brainState = newState
	if model then
		model:SetAttribute("BrainState", newState)
	end
	if kolusu then
		kolusu.PlaybackSpeed = if newState == "Chase" then 1.5
			elseif newState == "Investigate" then 1.15
			elseif newState == "Approach" then 0.8 -- slow, heavy steps up to your hiding spot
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
-- seen through the phone camera. More often while she hunts. Runs inside placeModel (Heartbeat).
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
	if brainState == "Chase" or brainState == "Extract" then
		return cfg.ChaseSpeed
	elseif brainState == "Investigate" then
		return cfg.InvestigateSpeed
	end
	return cfg.WanderSpeed
end

-- CATCHING -------------------------------------------------------------------

local function catch(player: Player)
	if player:GetAttribute("AdminGod") == true then
		return
	end
	if brainState == "Vanished" or not model then
		return
	end
	searchToken += 1
	local myGeneration = generation
	setBrain("Vanished")
	target = nil
	waypoints = {}
	-- Snap to face the victim so the jumpscare camera is always dead-on
	local victimRoot = getRoot(player)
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
	PlayerService.down(player, model)

	task.delay(1.8, function()
		if generation ~= myGeneration or not model or brainState ~= "Vanished" then
			return
		end
		model:SetAttribute("Manifest", false)
		model:SetAttribute("ReachAt", nil)
		-- Vanish to a random spot far from her victim
		local best, bestDist = lairPos, -1
		local victimRoot = getRoot(player)
		for _ = 1, 6 do
			local p = wanderPoints[math.random(1, math.max(1, #wanderPoints))] or lairPos
			local d = if victimRoot then (flat(p) - flat(victimRoot.Position)).Magnitude else 0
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
			task.wait(Config.Breath.StandSeconds or 1.6)
			if not searchStillActive() or not victim.Parent or not victim:GetAttribute("Hidden") then
				return false
			end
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
			catch(victim)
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

local function think()
	if debugFrozen or not active or brainState == "Vanished" or brainState == "Idle" or not model then
		return
	end
	if brainState == "Search" then
		return -- Hide.search is running: she just stands there, reaching in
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
			or brainState == "Idle"
	end
	local now = os.clock()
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

	-- 2) Can she HEAR anything? (only if she isn't busy hunting)
	if brainState ~= "Chase" and brainState ~= "Extract" and brainState ~= "Approach" then
		local heard = Noise.heardBy(groundPos, lastNoiseCheck)
		if heard then
			setBrain("Investigate")
			goTo(heard, true)
			lingerUntil = 0
		end
	end
	lastNoiseCheck = now

	if thinkInterrupted() then
		return
	end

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
			target = nil -- can't reach the spot; give up
			setBrain("Investigate")
			lingerUntil = 0
		end
	elseif brainState == "Investigate" then
		if reachedGoal(3) or #waypoints == 0 then
			if lingerUntil == 0 then
				lingerUntil = now + 2.5 -- look around for a moment
				-- Someone hiding right here? Sometimes she checks.
				local hidden = Hide.occupantNear(groundPos, Config.Breath.SearchRadius or 9)
				if
					hidden
					and hidden:GetAttribute("AdminGod") ~= true
					and now - lastSearchAt > (Config.Breath.SearchCooldownSeconds or 15)
					and math.random() < (Config.Breath.SearchChance or 0.5)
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

	-- 4) Spooky side effects (skip if she vanished or started searching while we were pathing)
	if thinkInterrupted() then
		return
	end
	Doors.openNear(groundPos, 6)
	if brainState == "Chase" or brainState == "Extract" or math.random() < 0.15 then
		Lights.flickerNear(groundPos, cfg.LightFlickerRadius)
	end
end

-- MOVEMENT (every frame) ------------------------------------------------------

local function step(dt: number)
	if not active or not model then
		return
	end
	if not debugFrozen and brainState ~= "Vanished" and brainState ~= "Idle" then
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
	headRig = nil
	rigged = false
	twitchAngles = Vector3.zero
	twitchNext = 0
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
	setBrain("Wander") -- the think loop picks her first destination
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
	if searchVictim then
		searchVictim:SetAttribute("SearchIncoming", nil)
		searchVictim = nil
	end
	generation += 1
	searchToken += 1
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
	generation += 1
	searchToken += 1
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
	headRig = nil
	rigged = false
	Noise.clear()
end

-- Testing helpers (used by Admin.luau) --------------------------------------

function Ghost.debugComeTo(player: Player): (boolean, string)
	if not active or not model then
		return false, "She is not awake yet. Use Skip TV first."
	end
	if debugFrozen then
		return false, "Valli is frozen. Unfreeze her first."
	end
	if brainState == "Vanished" then
		return false, "She is vanished right now. Try again in a moment."
	end
	if brainState == "Search" then
		return false, "She is already searching right now."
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
	if brainState == "Vanished" then
		return false, "She is vanished right now. Try again in a moment."
	end
	if brainState == "Search" then
		return false, "She is already searching right now."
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
