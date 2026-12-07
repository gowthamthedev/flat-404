-- Scares (client): the two world scares only YOU get (the server picks them, see ServerScriptService/Modules/Scares).
--   Mirror  : the server names a mirror near you. When you look into it she is standing behind you, in
--             the glass only: turn round and nobody is there (a working mirror, Mirrors.luau). A glass
--             that is not a working mirror shows her face in it for a moment, as before.
--   Whisper : a whisper right behind your head.
--   Peek    : walking toward an open doorway, she slowly leans out from behind the wall beside it, head
--             tilted, and looks at you. Look back, or come close, and she snaps back out of sight.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local player = Players.LocalPlayer
local gameState = ReplicatedStorage:WaitForChild("GameState")
local cfg = Config.WorldScares

local Scares = {}

local mirrorBusy = false
local peekBusy = false
local cancelAmbientPeek = false
local flinchActive = false
local Effects = require(script.Parent:WaitForChild("Effects"))
local TVDisplay = require(script.Parent:WaitForChild("TVDisplay"))
local Weather = require(script.Parent:WaitForChild("Weather"))
local Cutscene = require(script.Parent:WaitForChild("Cutscene"))
local Mirrors = require(script.Parent:WaitForChild("Mirrors"))
local remote: RemoteEvent? = nil

local BUSY_GHOST_STATES = { Chase = true, Extract = true, Approach = true, Search = true, Struggle = true }

local function ghostIsBusy(): boolean
	for _, g in CollectionService:GetTagged("Ghost") do
		local state = g:GetAttribute("BrainState")
		if typeof(state) == "string" and BUSY_GHOST_STATES[state] then
			return true
		end
	end
	return false
end

local function canShowScare(storyBeat: string?): boolean
	if gameState:GetAttribute("Phase") ~= "Playing" then
		return false
	end
	if player:GetAttribute("Downed") == true
		or player:GetAttribute("Hidden") == true
		or player:GetAttribute("BreathSearch") == true
		or player:GetAttribute("SearchIncoming") == true
		or player:GetAttribute("Struggling") == true
	then
		return false
	end
	if not storyBeat and ghostIsBusy() then
		return false
	end
	return true
end

local focusActive = false
local lampHoldCam: any = nil

local function cameraAvailable(camera: Camera?): boolean
	if not camera or camera.CameraType ~= Enum.CameraType.Custom or not canShowScare("Camera")
		or TVDisplay.isNudgeActive() or Effects.isJumpscareActive() or Cutscene.isPlaying()
		or player:GetAttribute("TapeStation") ~= nil
		or (gameState:GetAttribute("LampLitAt") or 0) > 0 then
		return false
	end
	if not lampHoldCam then
		local module = script.Parent:FindFirstChild("LampHoldCam")
		if module and module:IsA("ModuleScript") then
			local ok, result = pcall(require, module)
			if ok then
				lampHoldCam = result
			end
		end
	end
	return not lampHoldCam or not lampHoldCam.isActive()
end

type FocusOptions = {
	soft: boolean?,
	sting: boolean?,
	seconds: number?,
	valid: (() -> boolean)?,
}

-- Layer the look after the normal player camera. CameraType and CameraSubject stay with their owner.
local function focusOn(target: BasePart | Vector3, opts: FocusOptions?): boolean
	local camera = workspace.CurrentCamera
	if focusActive or flinchActive or not camera or not cameraAvailable(camera) then
		return false
	end
	local options: FocusOptions = opts or {}
	local a = cfg.Attention
	local soft = options.soft == true
	local reduced = player:GetAttribute("ReduceFlashes") == true
	local turn = if soft then a.SoftTurnSeconds else a.FocusTurnSeconds
	local duration = options.seconds or (turn + a.FocusHoldSeconds)
	local originalFov = camera.FieldOfView
	local originalLook = CFrame.lookAt(Vector3.zero, camera.CFrame.LookVector)
	local subject = camera.CameraSubject
	local punch = if soft then 0 else a.FocusFovPunch * (if reduced then a.ReducedFovScale else 1)
	local shake = if reduced or soft then 0 else math.rad(a.FocusShake)
	local started = os.clock()
	local active = true
	local appliedFov: number? = nil
	local name = "Flat404StoryFocus"
	focusActive = true
	if options.sting ~= false then
		Effects.playStinger(if soft then a.SoftStingScale else 1)
	end
	RunService:BindToRenderStep(name, Enum.RenderPriority.Camera.Value + 1, function()
		local elapsed = os.clock() - started
		if elapsed >= duration or workspace.CurrentCamera ~= camera or camera.CameraSubject ~= subject
			or not cameraAvailable(camera) or (options.valid and not options.valid())
			or (typeof(target) == "Instance" and not target.Parent) then
			active = false
			return
		end
		local point = if typeof(target) == "Vector3" then target else target.Position
		local pos = camera.CFrame.Position
		local delta = point - pos
		if delta.Magnitude > 0.05 then
			local t = math.clamp(elapsed / turn, 0, 1)
			local aim = originalLook:Lerp(CFrame.lookAt(Vector3.zero, delta.Unit), 1 - (1 - t) ^ 3)
			local amount = shake * math.exp(-elapsed * 6)
			camera.CFrame = CFrame.new(pos) * aim * CFrame.Angles(math.sin(elapsed * 65) * amount, math.cos(elapsed * 48) * amount, 0)
		end
		if punch > 0 then
			local zoom = if elapsed < a.FocusFovInSeconds then elapsed / a.FocusFovInSeconds
				else 1 - math.clamp((elapsed - a.FocusFovInSeconds) / a.FocusFovOutSeconds, 0, 1)
			appliedFov = math.max(1, originalFov - punch * zoom)
			camera.FieldOfView = appliedFov
		end
	end)
	while active and os.clock() < started + duration + 0.3 do
		task.wait()
	end
	RunService:UnbindFromRenderStep(name)
	if appliedFov and math.abs(camera.FieldOfView - appliedFov) < 0.01 then
		camera.FieldOfView = originalFov
	end
	focusActive = false
	return true
end

-- ATTENTION: a hidden story scare first gives you a reason to look (a sound where she will be). Look, and she
-- shows. If you don't, the sound comes again, closer; then you flinch toward it. See Config.WorldScares.Attention.
local function cueAt(point: Vector3, sound: string, volume: number)
	local spot = Instance.new("Attachment")
	spot.Name = "ScareCue"
	spot.Parent = workspace.Terrain
	spot.WorldPosition = point
	SoundUtil.playOnce(spot, sound, { Volume = volume, RollOffMinDistance = 6, RollOffMaxDistance = 60 })
	Debris:AddItem(spot, 8)
end

local function attentionCue(point: Vector3, take: number, sound: string, volume: number)
	local camera = workspace.CurrentCamera
	if take == 2 and camera then
		local listener = camera.CFrame.Position - point
		if listener.Magnitude > 0.1 then
			point += listener.Unit * math.min(cfg.Attention.CloserCueStuds, listener.Magnitude * 0.6)
		end
	end
	cueAt(point, sound, volume)
end

local function isLookingAt(point: Vector3, dot: number): boolean
	local camera = workspace.CurrentCamera
	if not camera then
		return false
	end
	local d = point - camera.CFrame.Position
	return d.Magnitude < 0.1 or camera.CFrame.LookVector:Dot(d.Unit) >= dot
end

-- A startled turn of the head toward `point`: a gasp, a fast turn that lands softly. Control stays yours.
local function flinchToward(point: Vector3, valid: () -> boolean, scale: number?): boolean
	local a = cfg.Attention
	local camera = workspace.CurrentCamera
	local waitUntil = os.clock() + 1.5
	while valid() and (flinchActive or focusActive or not cameraAvailable(camera)) and os.clock() < waitUntil do
		task.wait(0.05)
		camera = workspace.CurrentCamera
	end
	if not valid() or flinchActive or focusActive or not camera or not cameraAvailable(camera) then
		return false
	end
	flinchActive = true
	local share = scale or 1
	SoundUtil.playOnce(SoundService, "Gasp", { Volume = a.GaspVolume * share })
	local from = CFrame.lookAt(Vector3.zero, camera.CFrame.LookVector)
	local started = os.clock()
	local finished = false
	local completed = false
	local name = "Flat404ScareFlinch"
	RunService:BindToRenderStep(name, Enum.RenderPriority.Camera.Value + 1, function()
		if not valid() or workspace.CurrentCamera ~= camera or not cameraAvailable(camera) then
			finished = true
			return
		end
		local t = math.min(1, (os.clock() - started) / a.TurnSeconds)
		local eased = (1 - (1 - t) ^ 3) * share
		local pos = camera.CFrame.Position
		local toPoint = point - pos
		if toPoint.Magnitude > 0.1 then
			local look = from:Lerp(CFrame.lookAt(Vector3.zero, toPoint.Unit), eased).LookVector
			camera.CFrame = CFrame.lookAt(pos, pos + look)
		end
		completed = t >= 1
		finished = completed
	end)
	while not finished and os.clock() - started < a.TurnSeconds + 0.5 do
		task.wait()
	end
	RunService:UnbindFromRenderStep(name)
	flinchActive = false
	return completed and valid() and workspace.CurrentCamera == camera and cameraAvailable(camera)
end

-- Plays cue(1), waits for you to look at `point`; then cue(2), waits again; then the flinch.
-- Returns true once you are looking (false if `still()` stops being true or time runs out).
local function drawEye(point: Vector3, cue: (number) -> (), untilTime: number, still: () -> boolean, ready: (() -> boolean)?): boolean
	local a = cfg.Attention
	for i = 1, 2 do
		if not still() or os.clock() >= untilTime then
			return false
		end
		cue(i)
		local waitUntil = math.min(untilTime, os.clock() + (if i == 1 then a.FirstWait else a.SecondWait))
		while os.clock() < waitUntil do
			if not still() then
				return false
			end
			if (if ready then ready() else isLookingAt(point, a.LookDot)) then
				return true
			end
			task.wait(0.05)
		end
		if os.clock() >= untilTime then
			return false
		end
	end
	local turned = flinchToward(point, function()
		return still() and os.clock() < untilTime
	end)
	return turned and (not ready or ready())
end

-- The side of the mirror's glass that faces the camera (the glass is the part's thinnest side).
local function faceTowardCamera(mirror: BasePart, cameraPos: Vector3): (Enum.NormalId, Vector2)
	local s = mirror.Size
	local toCamera = mirror.CFrame:PointToObjectSpace(cameraPos)
	if s.X <= s.Y and s.X <= s.Z then
		return (if toCamera.X >= 0 then Enum.NormalId.Right else Enum.NormalId.Left), Vector2.new(s.Z, s.Y)
	elseif s.Z <= s.Y then
		return (if toCamera.Z >= 0 then Enum.NormalId.Back else Enum.NormalId.Front), Vector2.new(s.X, s.Y)
	end
	return (if toCamera.Y >= 0 then Enum.NormalId.Top else Enum.NormalId.Bottom), Vector2.new(s.X, s.Z)
end

-- Is the player really looking into this mirror? (close, near the middle of the screen, nothing in between)
local function lookingAt(mirror: BasePart, storyBeat: string?, anyDirection: boolean?): boolean
	local camera = workspace.CurrentCamera
	local camPos = camera.CFrame.Position
	local toMirror = mirror.Position - camPos
	if toMirror.Magnitude > (if storyBeat then Config.Story.Beats.Oil.SeeDistance else cfg.Mirror.SeeDistance) then
		return false
	end
	if not anyDirection and camera.CFrame.LookVector:Dot(toMirror.Unit) < cfg.Mirror.LookDot then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Instance }
	local hit = workspace:Raycast(camPos, toMirror, params)
	return hit == nil or hit.Instance == mirror or (mirror.Position - hit.Position).Magnitude < 0.6
end

local function showFace(mirror: BasePart, storyBeat: string?): boolean
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	local prefab = props and props:FindFirstChild("Mohini")
	local anchor = prefab and prefab:GetAttribute("Anchor_head")
	if storyBeat and (not prefab or typeof(anchor) ~= "Vector3") then
		prefab = CollectionService:GetTagged("Ghost")[1]
		local head = prefab and prefab:FindFirstChild("Head")
		anchor = if head and head:IsA("BasePart") then head.Position else nil
	end
	if not prefab or typeof(anchor) ~= "Vector3" then
		return false
	end
	local c = cfg.Mirror
	local face, size = faceTowardCamera(mirror, workspace.CurrentCamera.CFrame.Position)

	-- Project the glass onto the screen so the reflection is visible even when the
	-- wardrobe's interaction plate sits directly on top of the physical mirror.
	local gui = Instance.new("ScreenGui")
	gui.Name = "MirrorScare"
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 3

	local normal = Vector3.FromNormalId(face)
	local horizontal = if normal.X ~= 0 then Vector3.zAxis else Vector3.xAxis
	local vertical = if normal.Y ~= 0 then Vector3.zAxis else Vector3.yAxis
	local faceCentre = Vector3.new(normal.X * mirror.Size.X, normal.Y * mirror.Size.Y, normal.Z * mirror.Size.Z) * 0.5

	local view = Instance.new("ViewportFrame")
	view.Visible = false
	view.BackgroundTransparency = 1
	view.ImageTransparency = 1
	view.Ambient = if storyBeat then Color3.fromRGB(136, 124, 120) else Color3.fromRGB(70, 62, 62)
	view.LightColor = Color3.fromRGB(255, 215, 210)
	view.LightDirection = Vector3.new(0, 0.35, 1) -- lit from below, from your side
	view.Parent = gui

	local world = Instance.new("WorldModel")
	world.Parent = view
	-- Valli leans in over one shoulder of the player's reflection.
	local shift = if storyBeat then CFrame.new(-anchor + Vector3.new(size.X * 0.19, 0, 0)) else CFrame.new(-anchor)
	for _, source in prefab:GetDescendants() do
		if source:IsA("BasePart") then
			local p = source:Clone()
			p.Anchored = true
			p.LocalTransparencyModifier = 0
			for _, child in p:GetDescendants() do
				if child:IsA("Sound") or child:IsA("Light") then
					child:Destroy()
				end
			end
			p.CFrame = shift * source.CFrame
			p.Parent = world
		end
	end
	local character = storyBeat and player.Character
	local head = character and character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		for _, name in { "Head", "UpperTorso", "Torso" } do
			local source = character:FindFirstChild(name)
			if source and source:IsA("BasePart") then
				local part = source:Clone()
				part:ClearAllChildren()
				part.Anchored = true
				part.LocalTransparencyModifier = 0
				part.CFrame = CFrame.new(-size.X * 0.52, -0.14, -0.8) * head.CFrame:ToObjectSpace(source.CFrame)
				part.Parent = world
			end
		end
	end

	-- life size: the camera sees as much as the glass is tall (a bit less = she is closer)
	local camera = Instance.new("Camera")
	local function place(distance: number)
		camera.FieldOfView = math.deg(2 * math.atan(size.Y / c.FaceScale / 2 / distance))
		camera.CFrame = CFrame.lookAt(Vector3.new(0, -0.15, -distance), Vector3.new(0, -0.15, 0))
	end
	place(c.StartDistance)
	camera.Parent = view
	view.CurrentCamera = camera
	gui.Parent = player:WaitForChild("PlayerGui")

	SoundUtil.playOnce(mirror, "Whisper", { Volume = c.Volume, RollOffMinDistance = 4 })
	TweenService:Create(view, TweenInfo.new(0.12), { ImageTransparency = c.Transparency }):Play()
	local started = os.clock()
	local displayed = false
	local function update()
		local gameCamera = workspace.CurrentCamera
		if not gameCamera or not mirror.Parent or not canShowScare(storyBeat) or not lookingAt(mirror, storyBeat) then
			view.Visible = false
			return
		end
		local function screen(x: number, y: number): Vector3
			local corner = faceCentre + horizontal * (x * size.X / 2) + vertical * (y * size.Y / 2)
			return gameCamera:WorldToViewportPoint(mirror.CFrame:PointToWorldSpace(corner))
		end
		local a, b, d, e = screen(-1, 1), screen(1, 1), screen(-1, -1), screen(1, -1)
		-- Use the inner bounds so a steep view angle keeps the apparition inside the glass.
		local left = math.max(math.min(a.X, b.X), math.min(d.X, e.X))
		local right = math.min(math.max(a.X, b.X), math.max(d.X, e.X))
		local top = math.min(a.Y, b.Y, d.Y, e.Y)
		local bottom = math.max(a.Y, b.Y, d.Y, e.Y)
		view.Visible = math.min(a.Z, b.Z, d.Z, e.Z) > 0 and right > left and bottom > top
			and right > 0 and left < gameCamera.ViewportSize.X and bottom > 0 and top < gameCamera.ViewportSize.Y
		displayed = displayed or (view.Visible and view.ImageTransparency < 1)
		view.Position = UDim2.fromOffset(left, top)
		view.Size = UDim2.fromOffset(math.max(0, right - left), bottom - top)
		local progress = math.min(1, (os.clock() - started) / c.ShowSeconds)
		place(c.StartDistance + (c.EndDistance - c.StartDistance) * progress)
	end
	update()
	if storyBeat then
		task.spawn(focusOn, mirror.CFrame:PointToWorldSpace(faceCentre), nil)
	end
	local conn = RunService.RenderStepped:Connect(update)
	task.wait(c.ShowSeconds)
	conn:Disconnect()
	gui:Destroy() -- gone in a blink
	return displayed
end

-- A working mirror (Mirrors.luau draws a real reflection in it): she stands behind you, a little
-- to one side so your own reflection does not cover her, and only the glass shows her. The
-- playtesters asked for this ("when we see in the mirror the ghost should stand near us",
-- 2026-12-07); the face in the glass (showFace) was made before the mirrors reflected anything.
-- She is a copy of her body that this client alone puts in the room, hidden from the room's own
-- picture (LocalTransparencyModifier) and tagged for the mirrors. She goes the moment you look
-- away from the glass, or after Config.WorldScares.Mirror.BehindSeconds.
local function showBehind(mirror: BasePart, storyBeat: string?): boolean
	local plane = Mirrors.planeOf(mirror)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	local prefab = props and props:FindFirstChild("Mohini")
	if not plane or not root or not root:IsA("BasePart") or not prefab or not prefab:IsA("Model") then
		return false
	end
	local c = cfg.Mirror
	local out = Vector3.new(plane.LookVector.X, 0, plane.LookVector.Z)
	if out.Magnitude < 0.05 then
		return false -- (a mirror lying flat: there is no "behind you" in it)
	end
	out = out.Unit
	local side = out:Cross(Vector3.yAxis)

	-- the floor you stand on, and the shoulder with free room behind it
	local walls = RaycastParams.new()
	walls.FilterType = Enum.RaycastFilterType.Include
	walls.FilterDescendantsInstances = { workspace:WaitForChild("Map"):WaitForChild("Structure") }
	local floor = workspace:Raycast(root.Position, Vector3.new(0, -8, 0), walls)
	local floorY = if floor then floor.Position.Y else root.Position.Y - 3
	local behind, shoulder = c.BehindStuds or 2.2, c.ShoulderStuds or 1.5
	local spot: Vector3? = nil
	for _, sign in (if math.random() < 0.5 then { 1, -1 } else { -1, 1 }) do
		local at = root.Position + out * behind + side * (shoulder * sign)
		if not workspace:Raycast(root.Position, at - root.Position, walls) then
			spot = at
			break
		end
	end
	if not spot then
		return false -- your back is to a wall: the face in the glass instead
	end

	local figure = prefab:Clone()
	figure.Name = "MirrorApparition"
	for _, d in figure:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			d.LocalTransparencyModifier = 1 -- not in the room: only in the glass
		elseif d:IsA("Decal") then
			d.LocalTransparencyModifier = 1
		end
	end
	local feet = Vector3.new(spot.X, floorY, spot.Z)
	figure:PivotTo(CFrame.lookAt(feet, feet - out)) -- facing the glass, so the glass shows her face
	figure:AddTag(Mirrors.OnlyTag)
	figure.Parent = workspace

	SoundUtil.playOnce(mirror, "Whisper", { Volume = c.Volume, RollOffMinDistance = 4 })
	if storyBeat then
		local camera = workspace.CurrentCamera
		local head = prefab:GetAttribute("Anchor_head")
		local focus = mirror.Position
		if camera and typeof(head) == "Vector3" then
			local worldHead = figure:GetPivot():PointToWorldSpace(head)
			local reflection = worldHead - plane.LookVector * (2 * (worldHead - plane.Position):Dot(plane.LookVector))
			local ray = reflection - camera.CFrame.Position
			local dot = ray:Dot(plane.LookVector)
			if math.abs(dot) > 0.01 then
				focus = camera.CFrame.Position + ray * ((plane.Position - camera.CFrame.Position):Dot(plane.LookVector) / dot)
			end
		end
		task.spawn(focusOn, focus, nil)
	end
	local displayed = false
	local untilTime = os.clock() + (c.BehindSeconds or 1.6)
	while os.clock() < untilTime and mirror.Parent and canShowScare(storyBeat) do
		if Mirrors.planeOf(mirror) then
			displayed = true
		end
		-- you turned to look for her: she is not there, and not in the glass any more
		if displayed and not lookingAt(mirror, storyBeat, false) then
			break
		end
		task.wait()
	end
	figure:Destroy()
	return displayed
end

local whisperScare: (any) -> ()

local function mirrorScare(mirror: Instance, deadline: number?, storyBeat: string?)
	if mirrorBusy then
		if remote then
			remote:FireServer("Mirror", "missed", deadline)
		end
		return
	end
	if typeof(mirror) ~= "Instance" or not mirror:IsA("BasePart") then
		if remote then
			remote:FireServer("Mirror", "missed", deadline)
		end
		return
	end
	mirrorBusy = true
	local shown = false
	local c = cfg.Mirror
	local fallback = if storyBeat then Config.Story.Beats.Oil.FallbackSeconds else 0
	local waitTime = if deadline then math.min(c.WaitSeconds, deadline - workspace:GetServerTimeNow() - c.Delay - math.max(c.ShowSeconds, c.BehindSeconds) - fallback) else c.WaitSeconds
	local untilTime = os.clock() + waitTime
	local drawn = false
	while os.clock() < untilTime and mirror.Parent do
		-- the story mirror: something knocks inside the beero, so you look into its glass
		if storyBeat and not drawn and canShowScare(storyBeat) and lookingAt(mirror, storyBeat, true) then
			local a = cfg.Attention
			local at = mirror.Position
			drawn = drawEye(at, function(i)
				attentionCue(at, i, a.MirrorCues[i], a.MirrorVolumes[i])
			end, untilTime, function()
				return mirror.Parent ~= nil and canShowScare(storyBeat)
			end, function()
				return lookingAt(mirror, storyBeat)
			end)
		end
		if os.clock() < untilTime and canShowScare(storyBeat) and lookingAt(mirror, storyBeat) then
			task.wait(cfg.Mirror.Delay) -- let you look for a moment first
			if mirror.Parent and canShowScare(storyBeat) and lookingAt(mirror, storyBeat) then
				local ok, err = pcall(function(): boolean
					return showBehind(mirror, storyBeat) or showFace(mirror, storyBeat)
				end)
				shown = ok and err == true
				if shown and storyBeat then
					task.spawn(function()
						local stop = os.clock() + 4
						while os.clock() < stop and canShowScare(storyBeat) do
							if not lookingAt(mirror, storyBeat, false) then
								whisperScare(nil)
								break
							end
							task.wait(0.05)
						end
					end)
				end
				if shown and remote then
					remote:FireServer("Mirror", "showing", deadline)
				end
				if not ok then
					warn("Mirror scare failed: " .. tostring(err))
					local playerGui = player:FindFirstChild("PlayerGui")
					local stale = playerGui and playerGui:FindFirstChild("MirrorScare")
					if stale then
						stale:Destroy()
					end
				end
				break
			end
		end
		task.wait(0.1)
	end
	mirrorBusy = false
	if remote then
		remote:FireServer("Mirror", if shown then "done" else "missed", deadline)
	end
end

whisperScare = function(storyBeat: any)
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if not head then
		return
	end
	local side = if math.random() < 0.5 then -1 else 1
	local spot = Instance.new("Attachment")
	spot.Name = "WhisperSpot"
	spot.Position = Vector3.new(side * 0.7, 0.2, 1.3)
	spot.Parent = head
	SoundUtil.playOnce(spot, "Whisper", { Volume = cfg.Whisper.Volume, RollOffMinDistance = 1.5, RollOffMaxDistance = 12 })
	Debris:AddItem(spot, 12)
	if storyBeat == "Key" then
		local beat = Config.Story.Beats.Key
		local audio = Instance.new("Folder")
		audio.Name = "KeyWhisper"
		audio.Parent = spot
		local voice = Instance.new("AudioTextToSpeech")
		voice.Text = beat.Word
		voice.VoiceId = beat.Voice
		voice.Pitch = beat.VoicePitch
		voice.Speed = beat.VoiceSpeed
		voice.Volume = beat.VoiceVolume
		voice.Parent = audio
		local output = Instance.new("AudioDeviceOutput")
		output.Player = player
		output.Parent = audio
		local wire = Instance.new("Wire")
		wire.SourceInstance = voice
		wire.TargetInstance = output
		wire.Parent = audio
		task.delay(beat.BreathLead, function()
			if voice.Parent then
				voice:Play()
			end
		end)
	end
end

local function distantCue(payload: any)
	if typeof(payload) ~= "table" or typeof(payload.sound) ~= "string" then
		return
	end
	SoundUtil.playOnce(SoundService, payload.sound, { Volume = tonumber(payload.volume) or 0.3 })
end

-- Can the camera see this point? (nothing solid in between, ignoring what is in `ignore`)
local viewParams = RaycastParams.new()
viewParams.FilterType = Enum.RaycastFilterType.Exclude
viewParams.RespectCanCollide = true
local function clearView(from: Vector3, to: Vector3, ignore: { Instance }): boolean
	viewParams.FilterDescendantsInstances = ignore
	return workspace:Raycast(from, to - from, viewParams) == nil
end

local peekOverlap = OverlapParams.new()
peekOverlap.FilterType = Enum.RaycastFilterType.Exclude
peekOverlap.RespectCanCollide = true

-- you (your character, whichever one you have right now) and anything else to see through
local function seeThrough(extra: Instance?): { Instance }
	local list: { Instance } = {}
	if player.Character then
		table.insert(list, player.Character)
	end
	if extra then
		table.insert(list, extra)
	end
	return list
end

-- Her lean: a sideways tilt about her hips (`height` above her model's origin). Her upper body leans
-- out past the door frame; her hips stay put behind the wall (her legs swing the other way, out of sight).
local function leanAt(height: number, angle: number): CFrame
	return CFrame.new(0, height, 0) * CFrame.Angles(0, 0, angle) * CFrame.new(0, -height, 0)
end

type PeekPlan = { base: CFrame, lean: number, head: Vector3, door: BasePart, centre: Vector3 }

-- Could she peek at you through this doorway right now? She stands behind the wall beside the
-- opening, on the far side from you, facing your side, and leans sideways until her head comes past
-- the door frame. (Server Doors.luau puts each door's closed place in its "ClosedCFrame" attribute:
-- X = the doorway's width, the hinge on the -X side, and the door swings open to its -Z side.)
local function planPeek(door: BasePart, anchor: Vector3, ignore: { Instance }, storyBeat: string?): PeekPlan?
	local c = cfg.Peek
	local closed = door:GetAttribute("ClosedCFrame")
	if typeof(closed) ~= "CFrame" then
		return nil
	end
	if door.CFrame.LookVector:Dot(closed.LookVector) > 0.7 then
		return nil -- the door is shut (or nearly): no one can peek through it
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local camPos = camera.CFrame.Position
	local camLocal = closed:PointToObjectSpace(camPos)
	if math.abs(camLocal.Z) < 1.5 then
		return nil -- you are in the doorway already
	end
	local centre = Vector3.new(closed.Position.X, anchor.Y * 0.6, closed.Position.Z)
	local toDoor = centre - camPos
	local flatDistance = Vector3.new(toDoor.X, 0, toDoor.Z).Magnitude
	local distanceCfg = if storyBeat then Config.Story.Beats.Washing else c
	if flatDistance < distanceCfg.MinDistance or flatDistance > distanceCfg.MaxDistance or camera.CFrame.LookVector:Dot(toDoor.Unit) < c.MinDot then
		return nil
	end
	local far = if camLocal.Z > 0 then -1 else 1 -- her side of the wall (local Z sign)
	-- the open door lies along the wall on its hinge side (-X), on its -Z side: peek from the other edge there
	local sides = if far < 0 and not storyBeat then { 1 } elseif math.random() < 0.5 then { 1, -1 } else { -1, 1 }
	local half = door.Size.X / 2
	peekOverlap.FilterDescendantsInstances = seeThrough(door)
	for _, side in sides do
		local spot = closed:PointToWorldSpace(Vector3.new(side * (half + c.BehindWall), 0, far * c.Depth))
		local root = Vector3.new(spot.X, c.Hover, spot.Z)
		local facing = closed:VectorToWorldSpace(Vector3.new(0, 0, -far)) -- toward your side of the wall
		local base = CFrame.lookAt(root, root + Vector3.new(facing.X, 0, facing.Z))
		-- lean (bending at her hips) the way that brings her head toward the middle of the doorway
		local lean = math.rad(c.LeanDegrees)
		local headA = (base * leanAt(c.HipHeight, lean)):PointToWorldSpace(anchor)
		local headB = (base * leanAt(c.HipHeight, -lean)):PointToWorldSpace(anchor)
		if math.abs(closed:PointToObjectSpace(headB).X) < math.abs(closed:PointToObjectSpace(headA).X) then
			lean, headA = -lean, headB
		end
		local bodyMiddle = root + Vector3.new(0, c.HipHeight, 0) -- her hips stay put, behind the wall
		local towardOpening = closed:VectorToWorldSpace(Vector3.new(-side, 0, 0))
		local bodyInner = bodyMiddle + towardOpening * c.BodyHalfWidth -- the edge of her body nearest the opening
		local box = base.Rotation + bodyMiddle -- turned with her: 1.2 wide, 0.8 deep
		local roomForHer = #workspace:GetPartBoundsInBox(box, Vector3.new(1.2, anchor.Y * 0.6, 0.8), peekOverlap) == 0
		if (roomForHer or storyBeat ~= nil)
			and clearView(camPos, headA, ignore) -- you will see her head when she leans out
			and not clearView(camPos, bodyMiddle, ignore) -- the wall hides her body
			and (storyBeat ~= nil or not clearView(camPos, bodyInner, ignore)) then
			return { base = base, lean = lean, head = headA, door = door, centre = centre }
		end
	end
	return nil
end

-- She peeks around a door frame at you: her body stays hidden behind the wall, she slowly bends out
-- from the hips until her head and a shoulder show, head tilted, and looks at you. Look at her, come close, or wait,
-- and she snaps back behind the wall and is gone. Nothing else happens.
local peekModel: Model? = nil -- her model while she is out, so it is always cleaned up

local function runPeek(doorName: string?, deadline: number?, storyBeat: string?, slot: number?): boolean
	local function cancelled(): boolean
		return not storyBeat and (cancelAmbientPeek or (slot ~= nil and (
			gameState:GetAttribute("ChoreFillerToken") ~= slot or not canShowScare(nil)
			or (deadline ~= nil and workspace:GetServerTimeNow() >= deadline)
		)))
	end
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	local prefab = props and props:FindFirstChild("Mohini")
	local anchor = prefab and prefab:GetAttribute("Anchor_head")
	local neckAnchor = prefab and prefab:GetAttribute("Anchor_neck")
	local poseOrigin: CFrame? = nil
	if storyBeat and (not prefab or typeof(anchor) ~= "Vector3") then
		local ghost = CollectionService:GetTagged("Ghost")[1]
		local head = ghost and ghost:FindFirstChild("Head")
		if ghost and ghost:IsA("Model") and head and head:IsA("BasePart") then
			local pivot = ghost:GetPivot()
			local bounds, size = ghost:GetBoundingBox()
			poseOrigin = pivot + Vector3.yAxis * (bounds.Position.Y - size.Y / 2 - pivot.Position.Y)
			anchor = poseOrigin:PointToObjectSpace(head.Position)
			prefab = ghost
		end
	end
	local doors = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("Doors")
	if not prefab or not prefab:IsA("Model") or typeof(anchor) ~= "Vector3" or not doors then
		return false
	end
	local neck = CFrame.new(if typeof(neckAnchor) == "Vector3" then neckAnchor else anchor - Vector3.new(0, 0.7, 0))
	local c = cfg.Peek

	-- wait until you walk toward an open doorway she can peek through
	local plan: PeekPlan? = nil
	local fallback = if storyBeat then Config.Story.Beats.Washing.FallbackSeconds else 0
	local waitTime = if deadline then math.min(c.WaitSeconds, deadline - workspace:GetServerTimeNow() - c.LeanInSeconds - cfg.Attention.FocusHoldSeconds - cfg.Attention.FocusTurnSeconds
			- (if storyBeat then c.LookSeconds else c.HoldSeconds) - c.PullBackSeconds - fallback) else c.WaitSeconds
	local untilTime = os.clock() + waitTime
	local drawn = false
	while not plan and os.clock() < untilTime do
		task.wait(0.25)
		if cancelled() then
			return false
		end
		if canShowScare(storyBeat) and os.clock() < untilTime then
			local authoredDoor = doorName and doors:FindFirstChild(doorName)
			-- the story peek: a wet step in that doorway first, so you are already watching it when she leans out
			local closedAt = authoredDoor and authoredDoor:GetAttribute("ClosedCFrame")
			local camera = workspace.CurrentCamera
			if storyBeat and not drawn and typeof(closedAt) == "CFrame" and camera then
				local at = closedAt.Position + Vector3.new(0, 1, 0)
				local beatCfg = Config.Story.Beats.Washing
				local flatDist = Vector3.new(at.X - camera.CFrame.Position.X, 0, at.Z - camera.CFrame.Position.Z).Magnitude
				if flatDist >= beatCfg.MinDistance and flatDist <= beatCfg.MaxDistance
					and clearView(camera.CFrame.Position, at, seeThrough(authoredDoor)) then
					local a = cfg.Attention
					drawn = drawEye(at, function(i)
						attentionCue(at, i, a.PeekCues[i], a.PeekVolumes[i])
					end, untilTime, function()
						return canShowScare(storyBeat)
					end)
				end
			end
			local list = if doorName then (if authoredDoor then { authoredDoor } else {}) else doors:GetChildren()
			for i = #list, 2, -1 do -- shuffled, so it is not always the same door
				local j = math.random(1, i)
				list[i], list[j] = list[j], list[i]
			end
			for _, door in list do
				if door:IsA("BasePart") then
					plan = planPeek(door, anchor, seeThrough(), storyBeat)
					if plan then
						break
					end
				end
			end
		end
	end
	if cancelled() or not plan or os.clock() >= untilTime or not canShowScare(storyBeat) then
		return false
	end
	if remote then
		remote:FireServer("Peek", "showing", deadline)
	end
	local p = plan :: PeekPlan

	local her = prefab:Clone()
	her.Name = "Peek"
	her:RemoveTag("Ghost")
	peekModel = her
	local pivot = poseOrigin or her:GetPivot()
	local pieces = {}
	for _, d in her:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			d.LocalTransparencyModifier = 0
			table.insert(pieces, {
				part = d,
				offset = pivot:ToObjectSpace(d.CFrame),
				head = d.Name == "Head" or d.Name:find("_Head_", 1, true) ~= nil,
			})
		elseif poseOrigin and (d:IsA("Sound") or d:IsA("Light") or d:IsA("Highlight")) then
			d:Destroy()
		end
	end
	local tiltSign = if p.lean > 0 then 1 else -1
	local function pose(amount: number) -- 0 = upright behind the wall, 1 = leaning out
		local body = p.base * leanAt(c.HipHeight, p.lean * amount)
		local headTurn = neck * CFrame.Angles(0, 0, tiltSign * math.rad(c.HeadTiltDegrees) * amount) * neck:Inverse()
		for _, piece in pieces do
			piece.part.CFrame = if piece.head then body * headTurn * piece.offset else body * piece.offset
		end
	end
	pose(0)
	-- a faint cold light on her face, so she is only just visible in the dark
	local headPart = nil
	for _, piece in pieces do
		if piece.head then
			headPart = piece.part
			break
		end
	end
	if headPart then
		local glow = Instance.new("Attachment")
		glow.Parent = headPart
		glow.WorldPosition = p.base:PointToWorldSpace(anchor + Vector3.new(0, 0, -1.2))
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(170, 190, 255)
		light.Brightness = c.LightBrightness
		light.Range = c.LightRange
		light.Shadows = false
		light.Parent = glow
	end
	her.Parent = workspace.CurrentCamera -- only you see her

	-- she leans out, slowly
	local started = os.clock()
	while os.clock() - started < c.LeanInSeconds do
		if cancelled() then
			return false
		end
		local a = (os.clock() - started) / c.LeanInSeconds
		pose(0.5 - math.cos(a * math.pi) / 2)
		RunService.RenderStepped:Wait()
	end
	pose(1)
	focusOn(p.head, { soft = not storyBeat, valid = function() return not cancelled() and canShowScare(storyBeat) end })

	-- ...and looks at you, until you look back, come close, or she has seen enough
	local held = os.clock()
	local lookedFor, hiddenFor = 0, 0
	local last = os.clock()
	while true do
		RunService.RenderStepped:Wait()
		if cancelled() then
			return false
		end
		local now = os.clock()
		local dt = now - last
		last = now
		local camera = workspace.CurrentCamera
		if not camera then
			break
		end
		local cp = camera.CFrame.Position
		local near = Vector3.new(p.centre.X - cp.X, 0, p.centre.Z - cp.Z).Magnitude < c.VanishDistance
		if not near and camera.CFrame.LookVector:Dot((p.head - cp).Unit) >= c.LookDot then
			lookedFor += dt
		end
		hiddenFor = if clearView(cp, p.head, seeThrough(her)) then 0 else hiddenFor + dt
		if lookedFor >= c.LookSeconds or near or hiddenFor > 0.5 or now - held > (if storyBeat then c.LookSeconds else c.HoldSeconds)
			or not canShowScare(storyBeat) then
			break
		end
	end

	-- she snaps back behind the wall
	started = os.clock()
	while os.clock() - started < c.PullBackSeconds do
		if cancelled() then
			return false
		end
		pose(1 - (os.clock() - started) / c.PullBackSeconds)
		RunService.RenderStepped:Wait()
	end
	return true
end

local function peekScare(doorName: string?, deadline: number?, storyBeat: string?, slot: number?)
	if storyBeat and peekBusy then
		cancelAmbientPeek = true
		while peekBusy and deadline and workspace:GetServerTimeNow() < deadline do
			task.wait()
		end
		cancelAmbientPeek = false
	end
	if peekBusy then
		if remote then
			remote:FireServer("Peek", "missed", deadline)
		end
		return
	end
	peekBusy = true
	local ok, result = pcall(runPeek, doorName, deadline, storyBeat, slot)
	if not ok then
		warn("Peek scare failed: " .. tostring(result))
	end
	if peekModel then -- always gone afterwards, even if something went wrong
		peekModel:Destroy()
		peekModel = nil
	end
	peekBusy = false
	if remote then
		remote:FireServer("Peek", if ok and result == true then "done" else "missed", deadline)
	end
end

-- The TV said "behind the sofa". When the serial cuts to static, her anklets settle right there, so you check.
local function watchSofa(ghost: Instance)
	local lastToken: number? = nil
	local function onSofaBeat()
		local token = ghost:GetAttribute("SofaBeat")
		local focus = ghost:GetAttribute("SofaFocus")
		if typeof(token) ~= "number" or typeof(focus) ~= "Vector3" or lastToken == token then
			return
		end
		lastToken = token
		local untilTime = os.clock() + Config.Story.Beats.TV.Seconds - Config.Story.QuietLeadSeconds
		task.spawn(function()
			local a = cfg.Attention
			local function active(): boolean
				return ghost.Parent ~= nil and ghost:GetAttribute("SofaBeat") == token
					and not Effects.isSofaDismissed(token)
			end
			task.wait(a.SofaLead)
			while active() and os.clock() < untilTime do
				local camera = workspace.CurrentCamera
				if camera and (focus - camera.CFrame.Position).Magnitude > Config.Story.CoopNearStuds then
					return
				end
				if cameraAvailable(camera) and drawEye(focus, function(i)
					attentionCue(focus, i, a.SofaCue, a.SofaVolumes[i])
				end, untilTime, function()
					return active() and canShowScare("TV")
				end, function()
					local camera = workspace.CurrentCamera
					return camera ~= nil and (focus - camera.CFrame.Position).Magnitude <= Config.Story.SofaLookRange
						and isLookingAt(focus, Config.Story.SofaLookDot)
						and clearView(camera.CFrame.Position, focus, seeThrough(ghost))
				end) then
					focusOn(focus, { soft = true, valid = active })
					if active() and remote then
						remote:FireServer("SofaLook", token)
					end
					return
				end
				task.wait(0.1)
			end
		end)
	end
	ghost:GetAttributeChangedSignal("SofaBeat"):Connect(onSofaBeat)
	onSofaBeat()
end

local function rootOf(subject: Player): BasePart?
	local character = subject.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function lightParts(): { Instance }
	local map = workspace:FindFirstChild("Map")
	local lights = map and map:FindFirstChild("Lights")
	return if lights then lights:GetChildren() else {}
end

-- Use On for restoration so a concurrent power/fuse change survives.
local lampOwners: { [BasePart]: { brightness: number } } = {}

local function lampEffect(parts: { Instance }, seconds: number, off: boolean)
	local tubes: { [BasePart]: PointLight } = {}
	local owners: { [BasePart]: { brightness: number } } = {}
	for _, part in parts do
		if part:IsA("BasePart") then
			local light = part:FindFirstChildOfClass("PointLight")
			if light then
				tubes[part] = light
				local prior = lampOwners[part]
				owners[part] = { brightness = if prior then prior.brightness else light.Brightness }
				lampOwners[part] = owners[part]
			end
		end
	end
	local started = os.clock()
	local reduced = player:GetAttribute("ReduceFlashes") == true
	local conn = RunService.PreRender:Connect(function()
		local t = os.clock() - started
		for tube, light in tubes do
			local owner = owners[tube]
			if lampOwners[tube] == owner then
				local steady = tube:GetAttribute("On") == true
				local on = if off then false elseif reduced then true else steady ~= (math.floor(t * 10) % 2 == 0)
				light.Enabled = on
				if reduced and not off then
					local pulse = math.sin(math.pi * math.clamp(t / seconds, 0, 1))
					light.Brightness = owner.brightness * (if steady then 1 - 0.45 * pulse else 0.3 * pulse)
					on = steady
				end
				tube.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
				tube.Color = if on then Config.Lights.OnColor else Config.Lights.OffColor
			end
		end
	end)
	task.delay(seconds, function()
		conn:Disconnect()
		for tube, light in tubes do
			if lampOwners[tube] == owners[tube] then
				light.Brightness = owners[tube].brightness
				lampOwners[tube] = nil
				if not tube.Parent or not light.Parent then
					continue
				end
				local on = tube:GetAttribute("On") == true
				light.Enabled = on
				tube.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
				tube.Color = if on then Config.Lights.OnColor else Config.Lights.OffColor
			end
		end
	end)
end

local function blinkNearest(point: Vector3)
	local nearest, distance = nil, math.huge
	for _, tube in lightParts() do
		if tube:IsA("BasePart") then
			local d = (tube.Position - point).Magnitude
			if d < distance then
				nearest, distance = tube, d
			end
		end
	end
	if nearest then
		lampEffect({ nearest }, 0.38, false)
	end
end

local function groundAt(point: Vector3): Vector3
	viewParams.FilterDescendantsInstances = seeThrough()
	local hit = workspace:Raycast(point + Vector3.yAxis, -Vector3.yAxis * 13, viewParams)
	return Vector3.new(point.X, if hit then hit.Position.Y else 0, point.Z)
end

local function behind(root: BasePart, distance: number): Vector3
	local direction = -root.CFrame.LookVector
	-- A shoulder angle keeps the reveal inside the room if the player backs up to a wall.
	local best, bestDistance = direction, 0
	for _, angle in { 0, 50, -50, 100, -100, 180 } do
		local dir = CFrame.fromAxisAngle(Vector3.yAxis, math.rad(angle)):VectorToWorldSpace(direction)
		viewParams.FilterDescendantsInstances = seeThrough(root.Parent)
		local hit = workspace:Raycast(root.Position, dir * distance, viewParams)
		local room = if hit then math.max(0, hit.Distance - 0.35) else distance
		if room > bestDistance then
			best, bestDistance = dir, room
		end
		if room >= distance - 0.1 then
			break
		end
	end
	return groundAt(root.Position + best * bestDistance)
end

local function frost(seconds: number)
	local gui = Instance.new("ScreenGui")
	gui.Name = "ColdBreath"
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 3
	gui.Parent = player:FindFirstChildOfClass("PlayerGui")
	for i = 1, 4 do
		local edge = Instance.new("Frame")
		edge.BorderSizePixel = 0
		edge.BackgroundColor3 = Color3.fromRGB(175, 217, 240)
		edge.BackgroundTransparency = 0.5
		edge.Size = if i <= 2 then UDim2.fromScale(1, 0.29) else UDim2.fromScale(0.25, 1)
		edge.Position = if i == 2 then UDim2.fromScale(0, 0.71) elseif i == 4 then UDim2.fromScale(0.75, 0) else UDim2.fromScale(0, 0)
		edge.Parent = gui
		local gradient = Instance.new("UIGradient")
		gradient.Rotation = ({ 90, -90, 0, 180 })[i]
		gradient.Transparency = NumberSequence.new(0, 1)
		gradient.Parent = edge
		TweenService:Create(edge, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { BackgroundTransparency = 1 }):Play()
	end
	Debris:AddItem(gui, seconds)
end

local function apparition(feet: Vector3, face: Vector3, lighting: string?): (Model?, BasePart?)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	local prefab = props and props:FindFirstChild("Mohini")
	local fallback = false
	if not prefab or not prefab:IsA("Model") then
		local ghosts = CollectionService:GetTagged("Ghost")
		prefab = ghosts[1]
		fallback = true
	end
	if not prefab or not prefab:IsA("Model") then
		return nil, nil
	end
	local figure = prefab:Clone()
	figure.Name = "ValliApparition"
	figure:RemoveTag("Ghost")
	for _, part in figure:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.LocalTransparencyModifier = 0
			if lighting == "Lightning" then
				part.Color = Color3.fromRGB(17, 17, 24)
			end
		elseif fallback and (part:IsA("Sound") or part:IsA("Light") or part:IsA("Highlight")) then
			part:Destroy()
		end
	end
	local heading = Vector3.new(face.X - feet.X, 0, face.Z - feet.Z)
	local at = CFrame.lookAt(feet, feet + (if heading.Magnitude > 0.01 then heading else Vector3.zAxis))
	local existingHead = figure:FindFirstChild("Head")
	local anchor = prefab:GetAttribute("Anchor_head")
	local headOffset = if fallback and existingHead and existingHead:IsA("BasePart")
		then figure:GetPivot():PointToObjectSpace(existingHead.Position) else nil
	if fallback then
		local box, size = figure:GetBoundingBox()
		at += Vector3.yAxis * (figure:GetPivot().Position.Y - (box.Position.Y - size.Y / 2))
	end
	figure:PivotTo(at)

	local head = Instance.new("Part")
	head.Name = "ScareFocus"
	head.Size = Vector3.one * 0.05
	head.Anchored = true
	head.CanCollide = false
	head.CanTouch = false
	head.CanQuery = false
	head.Transparency = 1
	head.CFrame = at * CFrame.new(headOffset or (if typeof(anchor) == "Vector3" then anchor else Vector3.yAxis * 3.3))
	head.Parent = figure
	if lighting == "Underlight" or lighting == "Feet" then
		local glow = Instance.new("Attachment")
		glow.CFrame = head.CFrame:ToObjectSpace(at * CFrame.new(0, 0.12, -0.85))
		glow.Parent = head
		local lamp = Instance.new("PointLight")
		lamp.Brightness = 1.6
		lamp.Range = 7
		lamp.Color = Color3.fromRGB(173, 209, 223)
		lamp.Parent = glow
	end
	if lighting == "Feet" then
		local feetFrame = at - Vector3.yAxis * (at.Position.Y - feet.Y)
		local function detail(name: string, colour: Color3, size: Vector3, transform: CFrame, metal: boolean)
			local part = Instance.new("Part")
			part.Name = name
			part.Shape = Enum.PartType.Ball
			part.Size = size
			part.CFrame = feetFrame * transform
			part.Color = colour
			part.Material = if metal then Enum.Material.Metal else Enum.Material.SmoothPlastic
			part.Reflectance = if metal then 0.22 else 0.06
			part.Anchored = true
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.Parent = figure
		end
		local skin = Color3.fromRGB(130, 103, 91)
		local silver = Color3.fromRGB(159, 169, 176)
		for _, x in { -0.27, 0.27 } do
			detail("WetFoot", skin, Vector3.new(0.39, 0.19, 0.69), CFrame.new(x, 0.1, -0.54), false)
			detail("Ankle", skin, Vector3.new(0.27, 0.49, 0.3), CFrame.new(x, 0.31, -0.36), false)
			for bell = 0, 7 do
				local angle = bell * math.pi / 4
				local atBell = CFrame.new(x + math.cos(angle) * 0.13, 0.27, -0.36 + math.sin(angle) * 0.14)
				detail("KolusuBell", silver, Vector3.one * 0.075, atBell, true)
			end
		end
	end
	figure.Parent = workspace
	return figure, head
end

local function beatEcho(payload: any)
	local root = rootOf(player)
	if not root or not canShowScare("Echo") then
		return
	end
	local point = root.Position - root.CFrame.LookVector * Config.Story.EchoDistance
	cueAt(point, payload.sound, payload.volume)
	task.wait(0.32)
	blinkNearest(root.Position)
	flinchToward(point, function() return canShowScare("Echo") end, Config.Story.EchoTurnShare)
end

local function beatFigure(payload: any, deadline: number, step: string)
	local actorRoot = rootOf(payload.actor)
	if not actorRoot then
		return
	end
	local beat = Config.Story.Beats[step]
	local tube = payload.tube
	local function valid(): boolean
		return workspace:GetServerTimeNow() < deadline and canShowScare(step)
	end
	if step == "Arrival" then
		cueAt(payload.origin, beat.Cue, beat.Volume)
		task.wait(0.65)
	elseif step == "Milk" then
		task.wait(beat.WalkSeconds + beat.SilenceSeconds)
	elseif not valid() then
		return
	end
	if not valid() then
		return
	end
	local feet = if step == "Arrival" and tube and tube.Parent then groundAt(tube.Position - Vector3.yAxis * 3)
		else behind(actorRoot, beat.Close or beat.Distance)
	local eye = feet + Vector3.yAxis * (if step == "Milk" then 0.16 else 3.3)
	if step == "Key" then
		cueAt(feet + Vector3.yAxis * 2.6, beat.Cue, 0.45)
		task.wait(0.38)
		whisperScare("Key")
		frost(beat.FrostSeconds)
	elseif step == "Milk" then
		cueAt(feet, beat.DripCue, 0.75)
	else
		cueAt(eye, beat.Cue, beat.Volume)
	end
	local flinchPoint = if step == "Milk" then eye + Vector3.yAxis * 1.05 else eye
	flinchToward(flinchPoint, valid, if step == "Arrival" then 0.6 else nil)
	if not valid() then
		return
	end
	local figure, head = apparition(feet, actorRoot.Position, if step == "Milk" then "Feet" elseif step == "Key" then "Underlight" else nil)
	if not figure or not head then
		return
	end
	if tube then
		lampEffect({ tube }, beat.RevealSeconds, false)
	end
	focusOn(if step == "Milk" then eye else head, { soft = step == "Arrival", seconds = beat.RevealSeconds, valid = valid })
	figure:Destroy()
	if tube then
		lampEffect({ tube }, 0.55, true)
	else
		blinkNearest(feet)
	end
end

local function beatFallback(payload: any, deadline: number, step: string)
	local root = rootOf(player)
	if not root or not canShowScare(step) or focusActive then
		return
	end
	local point = payload.origin
	local camera = workspace.CurrentCamera
	if not camera or (camera.CFrame.Position - point).Magnitude > Config.Story.CoopNearStuds then
		beatEcho({ sound = payload.sound, volume = Config.Story.CoopCueVolume })
		return
	end
	if not clearView(camera.CFrame.Position, point, seeThrough()) then
		point = behind(root, Config.Story.Beats[step].FallbackDistance or Config.Story.Beats.Key.Close)
	end
	local feet = groundAt(point)
	local figure, head = apparition(feet, root.Position, "Underlight")
	if figure and head then
		blinkNearest(point)
		cueAt(head.Position, payload.sound, Config.Story.Beats[step].FallbackVolume)
		focusOn(head, { seconds = math.max(0.25, deadline - workspace:GetServerTimeNow()) })
		figure:Destroy()
		if step == "Oil" then
			whisperScare(nil)
		end
	end
end

local function filler(payload: any, deadline: number)
	local hr = Config.HuntRhythm
	local function valid(): boolean
		return workspace:GetServerTimeNow() < deadline and canShowScare(nil)
			and gameState:GetAttribute("ChoreFillerToken") == payload.token
			and (gameState:GetAttribute("BeatQuietUntil") or 0) <= workspace:GetServerTimeNow()
	end
	local map = workspace:FindFirstChild("Map")
	local doors = map and map:FindFirstChild("Doors")
	if not map or not doors then
		return
	end
	-- Cache the panes for this short slot; Weather.isFlashing is driven by the shared StormClock.
	local panes = {}
	for _, part in map:GetDescendants() do
		if part:IsA("BasePart") and part.Material == Enum.Material.Glass
			and not table.find(cfg.MirrorNames, part.Name)
			and (part.Name:lower():find("window") or part.Name:lower():find("glass")
				or part.Name:lower():find("balcony") or part.Name:lower():find("pane")) then
			table.insert(panes, part)
		end
	end
	local function ahead(parts: { Instance }, minRange: number): BasePart?
		local camera = workspace.CurrentCamera
		if not camera then
			return nil
		end
		local nearest, distance = nil, hr.FillerRange
		for _, part in parts do
			if part:IsA("BasePart") then
				local d = (part.Position - camera.CFrame.Position).Magnitude
				if d >= minRange and d < distance and isLookingAt(part.Position, hr.FillerLookDot)
					and clearView(camera.CFrame.Position, part.Position, seeThrough(part)) then
					nearest, distance = part, d
				end
			end
		end
		return nearest
	end
	while valid() do
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		for _, kind in payload.pool do
			local feet, travel, targetDoor = nil, nil, nil
			local point = camera.CFrame.Position
			if kind == "LightningSilhouette" and Weather.isFlashing() then
				local glass = ahead(panes, 4)
				if glass then
					local normal = if glass.Size.X < glass.Size.Z then glass.CFrame.RightVector else glass.CFrame.LookVector
					local flatNormal = Vector3.new(normal.X, 0, normal.Z)
					if flatNormal.Magnitude > 0.1 then
						local outside = flatNormal.Unit * (if (glass.Position - point):Dot(flatNormal) > 0 then 1 else -1)
						local at = glass.Position + outside * 2
						if clearView(point, at, seeThrough(glass)) then
							feet = groundAt(at)
						end
					end
				end
			elseif kind == "TorchCorner" and player:GetAttribute("TorchOn") then
				local beam = Config.Phone
				local aim = camera.CFrame * CFrame.Angles(0, math.rad(beam.TorchAngle * 0.42), 0)
				viewParams.FilterDescendantsInstances = seeThrough()
				local wall = workspace:Raycast(point, aim.LookVector * math.min(beam.TorchRange, hr.FillerRange), viewParams)
				if wall and wall.Distance > 6 then
					local at = wall.Position - aim.LookVector
					local lit = false
					for _, tube in lightParts() do
						if tube:IsA("BasePart") and not string.find(tube.Name, "Corridor") and tube:GetAttribute("On")
							and (tube.Position - at).Magnitude < 14 then
							lit = true
							break
						end
					end
					if not lit then
						feet = groundAt(at)
					end
				end
			elseif kind == "DoorwayCross" or kind == "Peek" then
				local door = ahead(doors:GetChildren(), 9)
				local closed = door and door:GetAttribute("ClosedCFrame")
				if door and typeof(closed) == "CFrame" and (closed.Position - door.Position).Magnitude > 0.4
					and clearView(point, closed.Position, seeThrough()) then
					if kind == "Peek" then
						targetDoor = door
					else
						local direction = if math.random() < 0.5 then -1 else 1
						travel = closed.RightVector * door.Size.X * direction
						local farSide = if closed:PointToObjectSpace(point).Z > 0 then 1 else -1
						feet = groundAt(closed.Position - travel * 0.5 + closed.LookVector * farSide * 0.75)
					end
				end
			end
			if targetDoor then
				peekScare(targetDoor.Name, deadline, nil, payload.token)
				return
			end
			if feet then
				local face = if travel then feet + travel else point
				local figure, head = apparition(feet, face, if kind == "LightningSilhouette" then "Lightning" else nil)
				if figure and head then
					local start = figure:GetPivot()
					local began = os.clock()
					if kind == "DoorwayCross" and travel then
						task.spawn(focusOn, head, { soft = true, seconds = hr.CrossSeconds, valid = valid })
						local lastStep = -1
						while valid() and os.clock() - began < hr.CrossSeconds do
							local progress = (os.clock() - began) / hr.CrossSeconds
							local stride = progress * 3
							local bob = math.abs(math.sin(stride * math.pi)) * 0.07
							figure:PivotTo((start + travel * progress + Vector3.yAxis * bob)
								* CFrame.Angles(0, 0, math.sin(stride * math.pi) * 0.04))
							local step = math.floor(stride)
							if step > lastStep then
								cueAt(feet + travel * progress, "GhostStep", 0.13)
								lastStep = step
							end
							RunService.RenderStepped:Wait()
						end
					elseif kind == "LightningSilhouette" then
						local function flashValid(): boolean return valid() and Weather.isFlashing() end
						task.spawn(focusOn, head, { soft = true, valid = flashValid })
						while flashValid() do
							RunService.RenderStepped:Wait()
						end
					else
						task.spawn(focusOn, head, { soft = true, seconds = cfg.Attention.SoftTurnSeconds, valid = valid })
						while valid() and os.clock() - began < 2 and not isLookingAt(head.Position, 0.99) do
							RunService.RenderStepped:Wait()
						end
						if valid() and isLookingAt(head.Position, 0.99) then
							blinkNearest(feet)
						end
					end
					figure:Destroy()
					return
				end
			end
		end
		task.wait(0.15)
	end
end

function Scares.init()
	for _, ghost in CollectionService:GetTagged("Ghost") do
		watchSofa(ghost)
	end
	CollectionService:GetInstanceAddedSignal("Ghost"):Connect(watchSofa)
	local r = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("WorldScare") :: RemoteEvent
	remote = r
	gameState:GetAttributeChangedSignal("BeatBlackoutUntil"):Connect(function()
		local remaining = (gameState:GetAttribute("BeatBlackoutUntil") or 0) - workspace:GetServerTimeNow()
		if remaining > 0 then
			local flatLights = {}
			for _, part in lightParts() do
				if not string.find(part.Name, "Corridor") then
					table.insert(flatLights, part)
				end
			end
			lampEffect(flatLights, remaining, true)
		end
	end)
	r.OnClientEvent:Connect(function(kind: string, payload: any, deadline: number?, storyBeat: string?)
		if kind == "Mirror" then
			task.spawn(mirrorScare, payload, deadline, storyBeat)
		elseif kind == "Whisper" then
			whisperScare(payload)
		elseif kind == "Peek" then
			if storyBeat and typeof(payload) == "table" then
				task.delay(payload.printDelay, function()
					if deadline and workspace:GetServerTimeNow() < deadline then
						focusOn(payload.printPoint, { soft = true, sting = false, seconds = 0.65 })
						peekScare(payload.door, deadline, storyBeat)
					end
				end)
			else
				task.spawn(peekScare, payload, deadline, storyBeat)
			end
		elseif kind == "BeatEcho" then
			task.spawn(beatEcho, payload)
		elseif kind == "BeatFigure" and deadline and storyBeat then
			task.spawn(beatFigure, payload, deadline, storyBeat)
		elseif kind == "BeatFallback" and deadline and storyBeat then
			task.spawn(beatFallback, payload, deadline, storyBeat)
		elseif kind == "BeatDoor" then
			task.spawn(focusOn, payload, nil)
		elseif kind == "ChoreFiller" and deadline then
			task.spawn(filler, payload, deadline)
		elseif kind == "DistantCue" then
			distantCue(payload)
		end
	end)
end

return Scares
