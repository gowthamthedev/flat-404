-- Scares (client): the two world scares only YOU get (the server picks them, see ServerScriptService/Modules/Scares).
--   Mirror  : the server names a mirror near you. When you look into it, her face is in the glass for a moment.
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
local function lookingAt(mirror: BasePart, storyBeat: string?): boolean
	local camera = workspace.CurrentCamera
	local camPos = camera.CFrame.Position
	local toMirror = mirror.Position - camPos
	if toMirror.Magnitude > (if storyBeat then Config.Story.Beats.Oil.SeeDistance else cfg.Mirror.SeeDistance) then
		return false
	end
	if camera.CFrame.LookVector:Dot(toMirror.Unit) < cfg.Mirror.LookDot then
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
	local function update()
		local gameCamera = workspace.CurrentCamera
		if not gameCamera or not mirror.Parent or not lookingAt(mirror, storyBeat) then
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
		view.Visible = math.min(a.Z, b.Z, d.Z, e.Z) > 0 and right > left
		view.Position = UDim2.fromOffset(left, top)
		view.Size = UDim2.fromOffset(math.max(0, right - left), bottom - top)
		local progress = math.min(1, (os.clock() - started) / c.ShowSeconds)
		place(c.StartDistance + (c.EndDistance - c.StartDistance) * progress)
	end
	update()
	local conn = RunService.RenderStepped:Connect(update)
	task.wait(c.ShowSeconds)
	conn:Disconnect()
	gui:Destroy() -- gone in a blink
	return true
end

local function mirrorScare(mirror: Instance, deadline: number?, storyBeat: string?)
	if mirrorBusy then
		if remote then
			remote:FireServer("Mirror", "missed")
		end
		return
	end
	if typeof(mirror) ~= "Instance" or not mirror:IsA("BasePart") then
		if remote then
			remote:FireServer("Mirror", "missed")
		end
		return
	end
	mirrorBusy = true
	local shown = false
	local c = cfg.Mirror
	local fallback = if storyBeat then Config.Story.Beats.Oil.FallbackSeconds else 0
	local waitTime = if deadline then math.min(c.WaitSeconds, deadline - workspace:GetServerTimeNow() - c.Delay - c.ShowSeconds - fallback) else c.WaitSeconds
	local untilTime = os.clock() + waitTime
	while os.clock() < untilTime and mirror.Parent do
		if canShowScare(storyBeat) and lookingAt(mirror, storyBeat) then
			task.wait(cfg.Mirror.Delay) -- let you look for a moment first
			if mirror.Parent and canShowScare(storyBeat) and lookingAt(mirror, storyBeat) then
				local ok, err = pcall(showFace, mirror, storyBeat)
				shown = ok and err == true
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

local function whisperScare(storyBeat: any)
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

local function runPeek(doorName: string?, deadline: number?, storyBeat: string?): boolean
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	local prefab = props and props:FindFirstChild("Mohini")
	local anchor = prefab and prefab:GetAttribute("Anchor_head")
	local neckAnchor = prefab and prefab:GetAttribute("Anchor_neck")
	local doors = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("Doors")
	if not prefab or not prefab:IsA("Model") or typeof(anchor) ~= "Vector3" or not doors then
		return false
	end
	local neck = CFrame.new(if typeof(neckAnchor) == "Vector3" then neckAnchor else anchor - Vector3.new(0, 0.7, 0))
	local c = cfg.Peek

	-- wait until you walk toward an open doorway she can peek through
	local plan: PeekPlan? = nil
	local fallback = if storyBeat then Config.Story.Beats.Washing.FallbackSeconds else 0
	local waitTime = if deadline then math.min(c.WaitSeconds, deadline - workspace:GetServerTimeNow() - c.LeanInSeconds - c.HoldSeconds - c.PullBackSeconds - fallback) else c.WaitSeconds
	local untilTime = os.clock() + waitTime
	while not plan and os.clock() < untilTime do
		task.wait(0.25)
		if canShowScare(storyBeat) and os.clock() < untilTime then
			local authoredDoor = doorName and doors:FindFirstChild(doorName)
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
	if not plan or not canShowScare(storyBeat) then
		return false
	end
	if remote then
		remote:FireServer("Peek", "showing", deadline)
	end
	local p = plan :: PeekPlan

	local her = prefab:Clone()
	her.Name = "Peek"
	peekModel = her
	local pivot = her:GetPivot()
	local pieces = {}
	for _, d in her:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			table.insert(pieces, { part = d, offset = pivot:ToObjectSpace(d.CFrame), head = d.Name:find("_Head_", 1, true) ~= nil })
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
		local a = (os.clock() - started) / c.LeanInSeconds
		pose(0.5 - math.cos(a * math.pi) / 2)
		RunService.RenderStepped:Wait()
	end
	pose(1)

	-- ...and looks at you, until you look back, come close, or she has seen enough
	local held = os.clock()
	local lookedFor, hiddenFor = 0, 0
	local last = os.clock()
	while true do
		RunService.RenderStepped:Wait()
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
		if lookedFor >= c.LookSeconds or near or hiddenFor > 0.5 or now - held > c.HoldSeconds
			or not canShowScare(storyBeat) then
			break
		end
	end

	-- she snaps back behind the wall
	started = os.clock()
	while os.clock() - started < c.PullBackSeconds do
		pose(1 - (os.clock() - started) / c.PullBackSeconds)
		RunService.RenderStepped:Wait()
	end
	return true
end

local function peekScare(doorName: string?, deadline: number?, storyBeat: string?)
	if peekBusy then
		if remote then
			remote:FireServer("Peek", "missed")
		end
		return
	end
	peekBusy = true
	local ok, result = pcall(runPeek, doorName, deadline, storyBeat)
	if not ok then
		warn("Peek scare failed: " .. tostring(result))
	end
	if peekModel then -- always gone afterwards, even if something went wrong
		peekModel:Destroy()
		peekModel = nil
	end
	peekBusy = false
	if remote then
		remote:FireServer("Peek", if ok and result == true then "done" else "missed")
	end
end

function Scares.init()
	local r = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("WorldScare") :: RemoteEvent
	remote = r
	r.OnClientEvent:Connect(function(kind: string, payload: any, deadline: number?, storyBeat: string?)
		if kind == "Mirror" then
			task.spawn(mirrorScare, payload, deadline, storyBeat)
		elseif kind == "Whisper" then
			whisperScare(payload)
		elseif kind == "Peek" then
			task.spawn(peekScare, payload, deadline, storyBeat)
		elseif kind == "DistantCue" then
			distantCue(payload)
		end
	end)
end

return Scares
