-- LampHoldCam: the climax scene WHILE the family holds the lamp (this client only).
--
-- While this player is a hand on the pooja lamp (player attribute LampHand, set by the server's
-- LampFinale), the camera cuts like a film between:
--   A  over the shoulder: you at the lamp, the wick in frame
--   B  out in the hall, behind her: Valli at the pooja door, hammering (the server parks her there)
--   C  inside the pooja room, looking at the door as it shudders on each bang
--   D  close on the wick
-- Cuts come faster as the meter fills. From DoorPanic the cuts stay on her and the door (she is
-- getting in). From FinalHold (the server stops the bangs at Config.LampFinale.HammerStopAt) it
-- holds tight on the wick and pushes in slowly, with one last cut to her at the door. The moment
-- the lamp catches (GameState LampLitAt) the camera is handed back and LampFilm plays her
-- shriek and fade. Letting go, the meter draining, Downed or Struggling also hands the camera back.
--
-- It only moves the camera: the prompt hold keeps working (the prompt box rides on its part).
-- CameraType, CameraSubject and FieldOfView are put back exactly as they were.
-- Tunables: CFG below, overridable from Config.LampFinale.HoldCam (same keys).
-- Studio test: workspace attribute LampHoldCamTest = "play" runs it with a fake meter
-- (0 -> 1 over TestSeconds), "off" stops it.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local player = Players.LocalPlayer

local CFG = {
	Enabled = true,
	StartDelay = 0.6, -- seconds of holding before the first cut (a quick tap does nothing)
	ShotSlow = 2.4, -- shot length at an empty meter
	ShotFast = 1.1, -- shot length near DoorPanic
	DoorPanic = 0.75, -- from here only her and the door
	FinalHold = 0.9, -- from here: silence, tight on the wick (match Config.LampFinale.HammerStopAt)
	FinalGlimpseAt = 0.95, -- one last cut to her at the door for GlimpseSeconds
	GlimpseSeconds = 0.5,
	FovWide = 62,
	FovClose = 38,
	FovFinalEnd = 26,
	BangShake = 0.9, -- degrees of camera kick per bang (0 with Reduce flashes)
	BangShakeSeconds = 0.3,
	TestSeconds = 10,
}
do
	local stopAt = Config.LampFinale and tonumber((Config.LampFinale :: any).HammerStopAt)
	if stopAt then
		CFG.FinalHold = stopAt -- the bangs stop here: the camera goes quiet with them
	end
	local over = Config.LampFinale and (Config.LampFinale :: any).HoldCam
	if type(over) == "table" then
		for k, v in over do
			if CFG[k] ~= nil and typeof(v) == typeof(CFG[k]) then
				CFG[k] = v
			end
		end
	end
end

local LampHoldCam = {}

local active = false
local saved: { cameraType: Enum.CameraType, subject: Instance?, fov: number }? = nil
local shotIndex = 0
local shotStartedAt = 0
local shotLength = 0
local currentShot = "A"
local glimpseDone = false
local kickUntil = 0
local kickAxis = Vector3.zero
local holdSince: number? = nil
local testStartedAt: number? = nil
local doorConn: RBXScriptConnection? = nil
local watchedDoor: Instance? = nil

local CYCLE = { "A", "B", "D", "C", "B", "D" }
local PANIC = { "B", "C" }

local function gameState(): Instance?
	return ReplicatedStorage:FindFirstChild("GameState")
end

local function getAttr(name: string): any
	local gs = gameState()
	return gs and gs:GetAttribute(name)
end

local function mapPart(folder: string, name: string): BasePart?
	local map = workspace:FindFirstChild("Map")
	local f = map and map:FindFirstChild(folder)
	local p = f and f:FindFirstChild(name)
	if p and p:IsA("Model") then
		p = p.PrimaryPart or p:FindFirstChildWhichIsA("BasePart", true)
	end
	return if p and p:IsA("BasePart") then p else nil
end

local function ghost(): Model?
	return CollectionService:GetTagged("Ghost")[1] :: Model?
end

local function myRoot(): BasePart?
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- The meter's progress now: p + rate * (serverNow - at), or the fake test meter.
local function progress(): (number, boolean)
	if testStartedAt then
		return math.clamp((os.clock() - testStartedAt) / CFG.TestSeconds, 0, 1), true
	end
	local raw = getAttr("LampMeter")
	if type(raw) ~= "string" or raw == "" then
		return 0, false
	end
	local ok, m = pcall(HttpService.JSONDecode, HttpService, raw)
	if not ok or type(m) ~= "table" then
		return 0, false
	end
	local p = tonumber(m.p) or 0
	local rate = tonumber(m.rate) or 0
	local at = tonumber(m.at) or 0
	local now = workspace:GetServerTimeNow()
	return math.clamp(p + rate * (now - at), 0, 1), (tonumber(m.hands) or 0) > 0
end

local function lampLit(): boolean
	return (tonumber(getAttr("LampLitAt")) or 0) > 0
end

local function shouldRun(): boolean
	if testStartedAt then
		return true
	end
	if not CFG.Enabled or getAttr("LampMode") ~= "team" or getAttr("Phase") ~= "Playing" or lampLit() then
		return false
	end
	if player:GetAttribute("LampHand") ~= true or player:GetAttribute("Downed") or player:GetAttribute("Struggling") then
		return false
	end
	return myRoot() ~= nil
end

-- Geometry of the scene: the lamp's wick, the door's centre and the way out of the pooja room.
local function scene(): (Vector3?, Vector3?, Vector3?, Vector3?)
	local lamp = mapPart("Interact", "PoojaLamp")
	local door = mapPart("Doors", "Door_Pooja")
	if not lamp or not door then
		return nil, nil, nil, nil
	end
	local closed = door:GetAttribute("ClosedCFrame")
	local doorCF: CFrame = if typeof(closed) == "CFrame" then closed else door.CFrame
	local wick = lamp.Position + Vector3.new(0, lamp.Size.Y / 2 + 0.15, 0)
	local out = flat(doorCF.Position - lamp.Position)
	if out.Magnitude < 0.1 then
		out = flat(doorCF.LookVector)
	end
	out = out.Unit
	local right = out:Cross(Vector3.yAxis).Unit
	return wick, doorCF.Position, out, right
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

-- Pull a camera point back toward `from` so it never sits inside a wall.
local function clampTo(from: Vector3, to: Vector3): Vector3
	local list = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(list, p.Character)
		end
	end
	local g = ghost()
	if g then
		table.insert(list, g)
	end
	local body = workspace:FindFirstChild("ValliBody", true)
	if body then
		table.insert(list, body)
	end
	rayParams.FilterDescendantsInstances = list
	local d = to - from
	local hit = workspace:Raycast(from, d, rayParams)
	if hit then
		return from + d.Unit * math.max(0.3, hit.Distance - 0.6)
	end
	return to
end

local function shotCFrame(shot: string, t: number): (CFrame?, number)
	local wick, doorPos, out, right = scene()
	if not wick or not doorPos or not out or not right then
		return nil, CFG.FovWide
	end
	local doorMid = Vector3.new(doorPos.X, math.max(doorPos.Y, 3), doorPos.Z)
	if shot == "A" then
		local root = myRoot()
		if not root then
			return nil, CFG.FovWide
		end
		-- Avoid root.CFrame: LockFirstPerson turns the character toward the camera, which would orbit Shot A.
		local back = flat(root.Position - wick)
		back = if back.Magnitude > 0.2 then back.Unit else out
		local side = back:Cross(Vector3.yAxis).Unit
		local eye = clampTo(root.Position + Vector3.new(0, 1.5, 0), root.Position + back * 3.0 + side * 1.4 + Vector3.new(0, 2.1, 0))
		return CFrame.lookAt(eye, wick:Lerp(doorMid, 0.15)), CFG.FovWide
	elseif shot == "B" then
		-- the hall, behind her: she is parked a few studs outside the door
		local g = ghost()
		local her = if g then g:GetPivot().Position else doorPos + out * 3
		local from = flat(her) + Vector3.new(0, 3.2, 0)
		local eye = clampTo(from, from + out * 4.5 + right * 1.4 + Vector3.new(0, 1.2, 0))
		local drift = right * (0.25 * math.sin(t * 0.8))
		return CFrame.lookAt(eye + drift, doorMid + Vector3.new(0, 0.4, 0)), CFG.FovClose + 8
	elseif shot == "C" then
		-- inside the pooja room, low beside/behind the lamp, looking past it at the shuddering door
		-- so the lamp stays in frame and the ProximityPrompt hold never breaks
		local base = wick - Vector3.new(0, 0.5, 0)
		local eye = clampTo(base, base - out * 1.1 - right * 0.6)
		return CFrame.lookAt(eye, doorMid:Lerp(wick, 0.5)), CFG.FovWide
	else
		-- D: the wick, close, a slow push-in (aim slightly below the tip so the lamp stays in frame)
		local target = wick - Vector3.new(0, 0.6, 0)
		local push = math.clamp(t / 6, 0, 1)
		local dist = 2.6 - 0.5 * push
		local eye = clampTo(wick, target + (right * 0.8 + out * 0.6).Unit * dist + Vector3.new(0, 0.4, 0))
		return CFrame.lookAt(eye, target), CFG.FovClose
	end
end

local function reduceFlashes(): boolean
	return player:GetAttribute("ReduceFlashes") == true
end

local function onBang()
	if not active or reduceFlashes() then
		return
	end
	kickUntil = os.clock() + CFG.BangShakeSeconds
	kickAxis = Vector3.new(math.random() - 0.5, math.random() - 0.5, 0) * 2
	-- a bang can also cut to her (the film is cut on the hits)
	local p = progress()
	if p < CFG.FinalHold and os.clock() - shotStartedAt > 0.6 then
		shotLength = 0
	end
end

local function watchDoor()
	local door = mapPart("Doors", "Door_Pooja")
	if door == watchedDoor then
		return
	end
	if doorConn then
		doorConn:Disconnect()
		doorConn = nil
	end
	watchedDoor = door
	if door then
		-- the server's hammer plays a WindowBang Sound on the door part
		doorConn = door.DescendantAdded:Connect(function(d)
			if d:IsA("Sound") and d.Name == "WindowBang" then -- SoundUtil names a sound by its key
				onBang()
			end
		end)
	end
end

local function nextShot(p: number)
	shotIndex += 1
	if p >= CFG.DoorPanic then
		currentShot = PANIC[(shotIndex - 1) % #PANIC + 1]
	else
		currentShot = CYCLE[(shotIndex - 1) % #CYCLE + 1]
	end
	shotStartedAt = os.clock()
	local f = math.clamp(p / CFG.DoorPanic, 0, 1)
	shotLength = CFG.ShotSlow + (CFG.ShotFast - CFG.ShotSlow) * f
end

local function start()
	if active then
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	active = true
	saved = { cameraType = camera.CameraType, subject = camera.CameraSubject, fov = camera.FieldOfView }
	shotIndex = 0
	glimpseDone = false
	watchDoor()
	nextShot(0)
	camera.CameraType = Enum.CameraType.Scriptable
end

local function stop()
	if not active then
		return
	end
	active = false
	local camera = workspace.CurrentCamera
	local s = saved
	saved = nil
	if camera and s then
		camera.CameraType = s.cameraType
		if s.subject and s.subject.Parent then
			camera.CameraSubject = s.subject
		end
		camera.FieldOfView = s.fov
	end
end

function LampHoldCam.isActive(): boolean
	return active
end

local function step()
	local run = shouldRun()
	if not run then
		holdSince = nil
		stop()
		return
	end
	local p, holding = progress()
	if not testStartedAt and not holding and p <= 0.01 then
		holdSince = nil
		stop()
		return
	end
	if not active then
		holdSince = holdSince or os.clock()
		if os.clock() - holdSince < CFG.StartDelay then
			return
		end
		start()
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end

	local now = os.clock()
	local shot = currentShot
	if p >= CFG.FinalHold then
		-- silence: tight on the wick, one last glimpse of her at the door
		if not glimpseDone and p >= CFG.FinalGlimpseAt then
			glimpseDone = true
			currentShot = "B"
			shotStartedAt = now
		end
		if currentShot == "B" and glimpseDone and now - shotStartedAt < CFG.GlimpseSeconds then
			shot = "B"
		else
			if currentShot ~= "D" then
				currentShot = "D"
				shotStartedAt = now
			end
			shot = "D"
		end
	elseif now - shotStartedAt >= shotLength then
		nextShot(p)
		shot = currentShot
	end

	local t = now - shotStartedAt
	local cf, fov = shotCFrame(shot, t)
	if not cf then
		stop()
		return
	end
	if shot == "D" and p >= CFG.FinalHold then
		local k = math.clamp((p - CFG.FinalHold) / math.max(0.01, 1 - CFG.FinalHold), 0, 1)
		fov = fov + (CFG.FovFinalEnd - fov) * k
	end
	if now < kickUntil and not reduceFlashes() then
		local a = math.rad(CFG.BangShake) * ((kickUntil - now) / CFG.BangShakeSeconds)
		cf = cf * CFrame.Angles(kickAxis.X * a, kickAxis.Y * a, 0)
	end
	camera.CFrame = cf
	camera.FieldOfView = fov
end

function LampHoldCam.init()
	RunService:BindToRenderStep("Flat404LampHoldCam", Enum.RenderPriority.Camera.Value + 2, function()
		local ok, err = pcall(step)
		if not ok then
			warn("[LampHoldCam] " .. tostring(err))
			stop()
		end
	end)
	workspace:GetAttributeChangedSignal("LampHoldCamTest"):Connect(function()
		local v = workspace:GetAttribute("LampHoldCamTest")
		if v == "play" then
			testStartedAt = os.clock()
		else
			testStartedAt = nil
			stop()
		end
	end)
	-- a test run ends by itself shortly after its fake meter fills
	task.spawn(function()
		while true do
			task.wait(0.5)
			if testStartedAt and os.clock() - testStartedAt > CFG.TestSeconds + 1.5 then
				testStartedAt = nil
				stop()
			end
		end
	end)
end

return LampHoldCam
