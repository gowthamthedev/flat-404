-- Ghost: "Mohini", the woman in the white saree.
--
-- She is built from parts by this script (no model file needed), floats a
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
--   Extract     -> saw you hide, comes to drag you out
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
local groundPos = Vector3.zero
local facing = Vector3.new(0, 0, -1)
local heartbeatConn: RBXScriptConnection? = nil
local generation = 0 -- bumps on every spawn/despawn so old threads stop

local markers: Instance
local wanderPoints: { Vector3 } = {}
local lairPos = Vector3.zero

local path = PathfindingService:CreatePath({
	AgentRadius = 1.8,
	AgentHeight = 7,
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

local function buildModel(): Model
	local m = Instance.new("Model")
	m.Name = "Mohini"

	local r = addPart(m, "Root", { Size = Vector3.new(2, 8, 2), Transparency = 1 }, CFrame.new())
	CollectionService:RemoveTag(r, "CameraOnly")
	m.PrimaryPart = r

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
	brainState = newState
	if model then
		model:SetAttribute("BrainState", newState)
	end
	if kolusu then
		kolusu.PlaybackSpeed = if newState == "Chase" then 1.5 elseif newState == "Investigate" then 1.15 else 1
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
	if brainState == "Chase" or brainState == "Extract" then
		return cfg.ChaseSpeed
	elseif brainState == "Investigate" then
		return cfg.InvestigateSpeed
	end
	return cfg.WanderSpeed
end

-- CATCHING -------------------------------------------------------------------

local function catch(player: Player)
	if brainState == "Vanished" or not model then
		return
	end
	local myGeneration = generation
	setBrain("Vanished")
	target = nil
	waypoints = {}
	model:SetAttribute("Manifest", true)
	PlayerService.down(player, model)

	task.delay(1.8, function()
		if generation ~= myGeneration or not model or brainState ~= "Vanished" then
			return
		end
		model:SetAttribute("Manifest", false)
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

-- BRAIN (runs every ThinkInterval) ------------------------------------------

local function think()
	if not active or brainState == "Vanished" or not model then
		return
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
		local r = getRoot(target)
		if r then
			goTo(r.Position)
		end
	elseif brainState == "Extract" and target then
		if not target.Parent then
			target = nil -- they left the game
			setBrain("Wander")
		elseif not target:GetAttribute("Hidden") then
			setBrain("Chase") -- they came out on their own
		elseif reachedGoal(4) then
			local victim = target
			Hide.leave(victim)
			catch(victim)
		elseif #waypoints == 0 then
			target = nil -- can't reach the hiding spot; give up
			setBrain("Investigate")
		end
	elseif brainState == "Investigate" then
		if reachedGoal(3) or #waypoints == 0 then
			if lingerUntil == 0 then
				lingerUntil = now + 2.5 -- look around for a moment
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
	if not active or brainState == "Vanished" then
		return
	end
	Doors.openNear(groundPos, 6)
	if brainState == "Chase" or math.random() < 0.15 then
		Lights.flickerNear(groundPos, cfg.LightFlickerRadius)
	end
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
					and (d < 2 or hasLineOfSight(groundPos + Vector3.new(0, 3, 0), r.Position))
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

function Ghost.despawn()
	generation += 1
	active = false
	target = nil
	waypoints = {}
	goal = nil
	brainState = "Idle"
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
