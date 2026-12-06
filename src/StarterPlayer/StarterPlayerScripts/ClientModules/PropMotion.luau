-- PropMotion: small movements of the Blender props in Map.Dressing.
-- Client only: every screen runs its own copy and the server never sees it. Nothing here
-- changes gameplay: the prop meshes do not collide, the invisible old blocks under them do.
--
--   * Oonjal (the hall swing) always sways a little, as if from a draught, and swings
--     harder when SHE is near it.
--   * Ceiling fan: the power is out, so it only drifts. It spins up when the flat's power
--     comes back (GameState attribute FlatPower, or PoweredWing when the fixed fuse feeds
--     the bedroom wing) and turns by itself when she is near.
--   * Pendulum clock: stopped at 1:30 (a story clue). When she comes near, the dead
--     clock's pendulum starts to swing. Once the team sets it (the clock routine, GameState
--     attribute ClockTicking) it ticks on its own.
--
-- "Near" uses the same rule as the heartbeat in Effects: her BrainState is not Idle or
-- Vanished. Every number lives in Config.PropMotion.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local cfg = Config.PropMotion

local PropMotion = {}

local TAU = 2 * math.pi

-- A set of parts that turn together around one world point and axis.
type Rotator = {
	parts: { BasePart },
	base: { CFrame },
	pivot: Vector3,
	axis: Vector3,
	angle: number,
}

local function makeRotator(model: Model, filter: (BasePart) -> boolean, pivotLocal: Vector3, axisLocal: Vector3): Rotator?
	local frame = model:GetPivot()
	local parts, base = {}, {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and filter(d) then
			table.insert(parts, d)
			table.insert(base, d.CFrame)
		end
	end
	if #parts == 0 then
		return nil
	end
	return {
		parts = parts,
		base = base,
		pivot = frame:PointToWorldSpace(pivotLocal),
		axis = frame:VectorToWorldSpace(axisLocal).Unit,
		angle = 0,
	}
end

local function turn(r: Rotator, angle: number)
	if math.abs(angle - r.angle) < 1e-4 then
		return
	end
	r.angle = angle
	local spin = CFrame.new(r.pivot) * CFrame.fromAxisAngle(r.axis, angle) * CFrame.new(-r.pivot)
	local cframes = table.create(#r.parts)
	for i, cf in r.base do
		cframes[i] = spin * cf
	end
	workspace:BulkMoveTo(r.parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
end

local function anchor(model: Model, name: string, fallback: Vector3): Vector3
	local value = model:GetAttribute("Anchor_" .. name)
	return if typeof(value) == "Vector3" then value else fallback
end

-- Moves `current` towards `target`, about 63% of the way every `seconds`.
local function approach(current: number, target: number, dt: number, seconds: number): number
	return target + (current - target) * math.exp(-dt / seconds)
end

local function ghostPosition(): Vector3?
	local ghost = CollectionService:GetTagged("Ghost")[1]
	if not ghost or not ghost:IsA("Model") or not ghost.PrimaryPart then
		return nil
	end
	local brain = ghost:GetAttribute("BrainState")
	if brain == "Idle" or brain == "Vanished" then
		return nil
	end
	return ghost.PrimaryPart.Position
end

-- 1 when she is within GhostNear studs (measured flat on the floor), 0 beyond GhostFar.
local function nearness(ghostPos: Vector3?, at: Vector3): number
	if not ghostPos then
		return 0
	end
	local d = Vector3.new(ghostPos.X - at.X, 0, ghostPos.Z - at.Z).Magnitude
	return math.clamp((cfg.GhostFar - d) / (cfg.GhostFar - cfg.GhostNear), 0, 1)
end

-- Cloth panels are anchored for gameplay. Clients swing the visible panels around the line.
local function animateWashing()
	local washing = Config.Routines.Washing
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed < 1 / 24 then
			return
		end
		elapsed = 0
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		local time = workspace:GetServerTimeNow() * TAU * washing.ClothSwayHz
		for _, panel in CollectionService:GetTagged("WashingCloth") do
			local top = panel:GetAttribute("ClothTop")
			local rest = panel:GetAttribute("ClothRest")
			if typeof(top) == "CFrame" and typeof(rest) == "CFrame"
				and (top.Position - camera.CFrame.Position).Magnitude <= washing.ClothViewDistance then
				local angle = math.rad(washing.ClothSwayDegrees) * math.sin(time + top.X * 0.47)
				panel.CFrame = top * CFrame.Angles(angle, 0, angle * 0.13) * rest
			end
		end
	end)
end

function PropMotion.init()
	animateWashing()
	local map = workspace:WaitForChild("Map")
	-- Places built by tools/build_place.py have no Blender props: then there is nothing to move.
	local dressing = map:WaitForChild("Dressing", 15)
	if not dressing then
		return
	end
	local gameState = ReplicatedStorage:WaitForChild("GameState")

	local steps: { (dt: number, now: number, ghostPos: Vector3?) -> () } = {}

	local swingModel = dressing:FindFirstChild("Oonjal")
	if swingModel and swingModel:IsA("Model") then
		-- The whole swing turns around the line through its two ceiling hooks.
		local left = anchor(swingModel, "hook_left", Vector3.new(-2.7, 12, 0))
		local right = anchor(swingModel, "hook_right", Vector3.new(2.7, 12, 0))
		local rotator = makeRotator(swingModel, function()
			return true
		end, left, right - left)
		local at = swingModel:GetPivot().Position
		local amplitude = cfg.Swing.IdleDegrees
		if rotator then
			table.insert(steps, function(dt, now, ghostPos)
				local target = cfg.Swing.IdleDegrees
					+ (cfg.Swing.NearDegrees - cfg.Swing.IdleDegrees) * nearness(ghostPos, at)
				amplitude = approach(amplitude, target, dt, cfg.Swing.EaseSeconds)
				-- Server time keeps every player's swing in step.
				turn(rotator, math.rad(amplitude) * math.sin(now * TAU / cfg.Swing.PeriodSeconds))
			end)
		end
	end

	local fanModel = dressing:FindFirstChild("CeilingFan")
	if fanModel and fanModel:IsA("Model") then
		local hub = anchor(fanModel, "hub", Vector3.new(0, -1.5, 0))
		local rotator = makeRotator(fanModel, function(part)
			return part.Name:find("_Blades_", 1, true) ~= nil
		end, hub, Vector3.yAxis)
		local at = fanModel:GetPivot().Position
		local speed, angle = 0, 0
		if rotator then
			table.insert(steps, function(dt, _, ghostPos)
				local target
				-- powered: the whole flat after a win, or its wing's fuse was fixed (Fuse.luau)
				local wing = gameState:GetAttribute("PoweredWing")
				local wingDef = if typeof(wing) == "string" then Config.Fuse.Wings[wing] else nil
				if gameState:GetAttribute("FlatPower") == true or (wingDef ~= nil and wingDef.Fan == true) then
					target = cfg.Fan.PowerTurnsPerSecond
				else
					target = cfg.Fan.IdleTurnsPerSecond
						+ (cfg.Fan.NearTurnsPerSecond - cfg.Fan.IdleTurnsPerSecond) * nearness(ghostPos, at)
				end
				speed = approach(speed, target, dt, cfg.Fan.SpinUpSeconds)
				-- Negative: anticlockwise seen from below, like fans here.
				angle = (angle - speed * TAU * dt) % TAU
				turn(rotator, angle)
			end)
		end
	end

	local clockModel = dressing:FindFirstChild("PendulumClock")
	if clockModel and clockModel:IsA("Model") then
		local pivot = anchor(clockModel, "pendulum_pivot", Vector3.new(0, 1.88, -0.2))
		local rotator = makeRotator(clockModel, function(part)
			return part.Name:find("_Pendulum_", 1, true) ~= nil
		end, pivot, Vector3.zAxis)
		local at = clockModel:GetPivot().Position
		local amplitude = cfg.Clock.IdleSwingDegrees
		if rotator then
			table.insert(steps, function(dt, now, ghostPos)
				local idle = if gameState:GetAttribute("ClockTicking") == true
					then cfg.Clock.TickingSwingDegrees
					else cfg.Clock.IdleSwingDegrees
				local target = idle + math.max(0, cfg.Clock.NearSwingDegrees - idle) * nearness(ghostPos, at)
				amplitude = approach(amplitude, target, dt, cfg.Clock.EaseSeconds)
				if amplitude < 0.02 then
					amplitude = 0
				end
				turn(rotator, math.rad(amplitude) * math.sin(now * TAU / cfg.Clock.PeriodSeconds))
			end)
		end
	end

	if #steps == 0 then
		return
	end
	RunService.Heartbeat:Connect(function(dt)
		local now = workspace:GetServerTimeNow()
		local ghostPos = ghostPosition()
		for _, step in steps do
			step(dt, now, ghostPos)
		end
	end)
end

return PropMotion
