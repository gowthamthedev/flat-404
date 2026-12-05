-- Effects: the scary bits that only happen on YOUR screen.
--   * "CameraOnly" things (the ghost, wall writing) are hidden unless your
--     phone camera is up, or the ghost is "Manifest"ing.
--   * Heartbeat + red vignette + glitch bars + shake when she is close.
--   * Intense strobe/lunge jumpscare when she catches you.
--   * Micro-scares & phantom hallucinations (when spotted, TV ends, in the dark).
--   * Background drone.
--   * Before a hunt (GameState "HuntWarningUntil"): every clock runs
--     BACKWARDS for 5 s: the wall clock's hands, the HUD clock, a "REW" sign.
--   * Stare rule: holding the phone camera on her face tears the picture;
--     after Config.Stare.Seconds we tell the server (Remotes.Stared).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local SoundService = game:GetService("SoundService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local gameState = ReplicatedStorage:WaitForChild("GameState")
local staredRemote = remotes:WaitForChild("Stared") :: RemoteEvent

local Effects = {}

local jumpscareUntil = 0
local shakeUntil = 0
local shakePower = 0
local glitchUntil = 0
local scareToken = 0
local phoneRef: any = nil

local flashFrame: Frame
local scareWord: TextLabel
local glitchBars: { Frame } = {}

local SCARE_WORDS = { "1:30 AM", "DON'T BLINK", "LOOK AT ME", "STAY IN 404", "TURN AROUND" }

-- Rewind warning + stare state
local hudRef: any = nil
local rewLabel: TextLabel
local warningSoundFor = 0 -- the HuntWarningUntil value we already played the sound for
local clockHands: { BasePart } = {}
local stareTime = 0
local lastStareSent = 0

local function isManifest(inst: Instance): boolean
	local model = inst:FindFirstAncestorOfClass("Model")
	return model ~= nil and model:GetAttribute("Manifest") == true
end

local function getGhost(): Model?
	local list = CollectionService:GetTagged("Ghost")
	return list[1] :: Model?
end

local function myRoot(): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function targetBaseFOV(): number
	if phoneRef and phoneRef.isCameraUp() then
		return Config.Phone.CameraFOV
	end
	return 70
end

local function buildScareUI(gui: ScreenGui)
	local layer = Instance.new("Frame")
	layer.Name = "ScareLayer"
	layer.Size = UDim2.fromScale(1, 1)
	layer.BackgroundTransparency = 1
	layer.ZIndex = 7
	layer.Parent = gui

	flashFrame = Instance.new("Frame")
	flashFrame.Size = UDim2.fromScale(1, 1)
	flashFrame.BackgroundColor3 = Color3.new(0, 0, 0)
	flashFrame.BackgroundTransparency = 1
	flashFrame.BorderSizePixel = 0
	flashFrame.ZIndex = 7
	flashFrame.Parent = layer

	for _ = 1, 12 do
		local bar = Instance.new("Frame")
		bar.BorderSizePixel = 0
		bar.Visible = false
		bar.ZIndex = 8
		bar.Parent = layer
		table.insert(glitchBars, bar)
	end

	-- "<< REW" in the corner while the clocks run backwards
	rewLabel = Instance.new("TextLabel")
	rewLabel.Size = UDim2.fromOffset(260, 48)
	rewLabel.Position = UDim2.new(0.5, -130, 0, 24)
	rewLabel.BackgroundTransparency = 1
	rewLabel.Font = Enum.Font.RobotoMono
	rewLabel.TextSize = 40
	rewLabel.TextColor3 = Color3.fromRGB(240, 240, 240)
	rewLabel.TextStrokeTransparency = 0.2
	rewLabel.Text = "<< REW"
	rewLabel.Visible = false
	rewLabel.ZIndex = 9
	rewLabel.Parent = layer

	scareWord = Instance.new("TextLabel")
	scareWord.Size = UDim2.fromScale(0.9, 0.28)
	scareWord.Position = UDim2.fromScale(0.05, 0.36)
	scareWord.BackgroundTransparency = 1
	scareWord.Font = Enum.Font.Creepster
	scareWord.TextScaled = true
	scareWord.TextColor3 = Color3.fromRGB(235, 25, 30)
	scareWord.TextStrokeColor3 = Color3.new(0, 0, 0)
	scareWord.TextStrokeTransparency = 0
	scareWord.Visible = false
	scareWord.ZIndex = 9
	scareWord.Parent = layer
end

local function updateGlitchBars(visible: boolean, redBias: boolean?)
	for _, bar in glitchBars do
		if not visible or math.random() < 0.25 then
			bar.Visible = false
		else
			bar.Visible = true
			bar.Size = UDim2.fromScale(math.random(35, 100) / 100, math.random(1, 5) / 100)
			bar.Position = UDim2.fromScale((math.random(-15, 15)) / 100, math.random(0, 96) / 100)
			if redBias and math.random() < 0.55 then
				bar.BackgroundColor3 = Color3.fromRGB(math.random(140, 240), 15, 20)
			else
				local v = math.random(15, 220)
				bar.BackgroundColor3 = Color3.fromRGB(v, v, v)
			end
			bar.BackgroundTransparency = math.random(15, 65) / 100
		end
	end
end

local function flashSubliminal(duration: number, word: string?, flashColor: Color3?)
	scareToken += 1
	local token = scareToken
	glitchUntil = math.max(glitchUntil, os.clock() + duration)
	if word then
		scareWord.Text = word
	end
	local stopAt = os.clock() + duration
	task.spawn(function()
		local step = 0
		while os.clock() < stopAt and token == scareToken do
			step += 1
			local on = step % 2 == 1
			flashFrame.BackgroundColor3 = if on
				then (flashColor or (if step % 4 == 1 then Color3.fromRGB(220, 220, 230) else Color3.fromRGB(145, 0, 10)))
				else Color3.new(0, 0, 0)
			flashFrame.BackgroundTransparency = if on then 0.55 else 0.82
			scareWord.Visible = word ~= nil and (step % 3 ~= 0)
			scareWord.Position = UDim2.fromScale(0.05 + (math.random() - 0.5) * 0.04, 0.36 + (math.random() - 0.5) * 0.05)
			task.wait(0.045)
		end
		if token == scareToken then
			flashFrame.BackgroundTransparency = 1
			scareWord.Visible = false
			updateGlitchBars(false)
		end
	end)
end

-- Client-only ghostly face that flashes right in front of your camera
local function spawnPhantomFace(duration: number)
	local phantom = Instance.new("Model")
	phantom.Name = "PhantomScare"

	local function part(name: string, size: Vector3, color: Color3, offset: CFrame, neon: boolean?, ball: boolean?)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Size = size
		p.Color = color
		p.Material = if neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
		if ball then
			p.Shape = Enum.PartType.Ball
		end
		p:SetAttribute("Offset", offset)
		p.Parent = phantom
		return p
	end

	local head = part("Head", Vector3.new(1.5, 1.5, 1.5), Color3.fromRGB(190, 196, 204), CFrame.new(), false, true)
	phantom.PrimaryPart = head
	for _, side in { -1, 1 } do
		part("Eye", Vector3.new(0.28, 0.28, 0.28), Color3.new(0, 0, 0), CFrame.new(side * 0.28, 0.1, -0.62), false, true)
		part("Glint", Vector3.new(0.08, 0.08, 0.08), Color3.fromRGB(255, 25, 25), CFrame.new(side * 0.28, 0.1, -0.75), true, true)
	end
	for _, x in { -0.45, -0.15, 0.36 } do
		part("Hair", Vector3.new(0.22, 2.3, 0.16), Color3.fromRGB(10, 8, 8), CFrame.new(x, -0.7, -0.72), false, false)
	end
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 180, 180)
	light.Brightness = 3.5
	light.Range = 9
	light.Parent = head

	phantom.Parent = workspace
	Debris:AddItem(phantom, duration + 0.3)

	local startTime = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - startTime
		local camera = workspace.CurrentCamera
		if t >= duration or not camera or not phantom.Parent then
			conn:Disconnect()
			if phantom.Parent then
				phantom:Destroy()
			end
			return
		end
		local dist = math.max(1.85, 3.6 - t * 4.2)
		local jitter = Vector3.new((math.random() - 0.5) * 0.14, (math.random() - 0.5) * 0.14, 0)
		local pos = camera.CFrame.Position + camera.CFrame.LookVector * dist + jitter
		local faceCF = CFrame.lookAt(pos, camera.CFrame.Position)
		local visible = math.floor(t * 26) % 2 == 0
		for _, child in phantom:GetChildren() do
			if child:IsA("BasePart") then
				local off = child:GetAttribute("Offset") :: CFrame
				child.CFrame = faceCF * off
				child.Transparency = if visible then 0 else 0.85
			end
		end
	end)
end

local function playJumpscare(ghost: Model?)
	jumpscareUntil = os.clock() + 1.75
	SoundUtil.playOnce(SoundService, "Jumpscare", { Volume = 1 })
	SoundUtil.playOnce(SoundService, "Whisper", { Volume = 0.85 })
	flashSubliminal(1.1, SCARE_WORDS[math.random(1, #SCARE_WORDS)])

	local camera = workspace.CurrentCamera
	local head = ghost and (ghost:FindFirstChild("Head", true) or ghost.PrimaryPart) :: BasePart?
	if not head then
		shakeUntil = os.clock() + 1.2
		shakePower = 0.25
		return
	end

	-- Eerie light on her face so you always see her clearly even in pitch black
	local faceLight = Instance.new("PointLight")
	faceLight.Color = Color3.fromRGB(255, 220, 220)
	faceLight.Brightness = 4.2
	faceLight.Range = 12
	faceLight.Parent = head
	Debris:AddItem(faceLight, 1.8)

	camera.CameraType = Enum.CameraType.Scriptable
	local startTime = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - startTime
		if t > 1.7 or not head.Parent then
			conn:Disconnect()
			camera.CameraType = Enum.CameraType.Custom
			camera.FieldOfView = targetBaseFOV()
			return
		end
		-- Camera slams straight into her face and violently shakes/rolls
		local face = head.CFrame
		local distance = math.max(1.18, 4.8 - t * 28) + math.sin(t * 32) * 0.12
		local shake = Vector3.new(math.random() - 0.5, math.random() - 0.5, 0) * 0.42
		local eye = face.Position + face.LookVector * distance + shake
		local roll = (math.random() - 0.5) * 0.36
		camera.CFrame = CFrame.lookAt(eye, face.Position) * CFrame.Angles(0, 0, roll)
		camera.FieldOfView = if math.floor(t * 20) % 2 == 0 then 44 else 76
	end)
end

local function playScare(kind: string)
	if os.clock() < jumpscareUntil then
		return
	end
	if kind == "phantom" then
		SoundUtil.playOnce(SoundService, "Whisper", { Volume = 0.9 })
		SoundUtil.playOnce(SoundService, "Jumpscare", { Volume = 0.55 })
		spawnPhantomFace(0.46)
		flashSubliminal(0.46, SCARE_WORDS[math.random(1, #SCARE_WORDS)], Color3.fromRGB(170, 15, 20))
		shakeUntil = os.clock() + 0.46
		shakePower = 0.1
	elseif kind == "tv_end" then
		SoundUtil.playOnce(SoundService, "TVOn", { Volume = 0.8 })
		SoundUtil.playOnce(SoundService, "Whisper", { Volume = 0.85 })
		flashSubliminal(0.55, "TURN AROUND", Color3.fromRGB(160, 0, 15))
		shakeUntil = os.clock() + 0.55
		shakePower = 0.09
	elseif kind == "spotted" then
		SoundUtil.playOnce(SoundService, "Whisper", { Volume = 0.9 })
		flashSubliminal(0.36, "SHE SEES YOU", Color3.fromRGB(150, 0, 10))
		shakeUntil = os.clock() + 0.36
		shakePower = 0.07
	elseif kind == "extract" then
		SoundUtil.playOnce(SoundService, "Whisper", { Volume = 1 })
		flashSubliminal(0.6, "SHE SAW YOU HIDE", Color3.fromRGB(185, 0, 15))
		shakeUntil = os.clock() + 0.65
		shakePower = 0.11
	elseif kind == "hunt" then
		-- The tape skips: she is pushed into the room for everyone
		SoundUtil.playOnce(SoundService, "TVOn", { Volume = 0.9 })
		flashSubliminal(0.7, nil, Color3.fromRGB(200, 200, 210))
		shakeUntil = os.clock() + 0.5
		shakePower = 0.09
	elseif kind == "stared" then
		SoundUtil.playOnce(SoundService, "Whisper", { Volume = 1 })
		flashSubliminal(0.5, "SHE SEES YOU", Color3.fromRGB(150, 0, 10))
		shakeUntil = os.clock() + 0.5
		shakePower = 0.08
	elseif kind == "tape_touch" then
		SoundUtil.playOnce(SoundService, "Jumpscare", { Volume = 0.8 })
		spawnPhantomFace(0.5)
		flashSubliminal(0.5, nil, Color3.fromRGB(220, 220, 220))
		shakeUntil = os.clock() + 0.5
		shakePower = 0.12
	elseif kind == "pickup_all" then
		SoundUtil.playOnce(SoundService, "Whisper", { Volume = 0.85 })
		flashSubliminal(0.45, "LIGHT THE LAMP", Color3.fromRGB(140, 0, 10))
		shakeUntil = os.clock() + 0.4
		shakePower = 0.06
	end
end

-- WALL CLOCK HANDS (client-only parts on Map.Interact.WallClock) -------------

local CLOCK_HOUR = 1.5 -- the clock is stopped at 1:30 (story)

local function buildClockHands()
	local map = workspace:FindFirstChild("Map")
	local interact = map and map:FindFirstChild("Interact")
	local clock = interact and interact:FindFirstChild("WallClock") :: BasePart?
	if not clock then
		return
	end
	for i, size in { Vector3.new(0.06, 0.5, 0.08), Vector3.new(0.06, 0.75, 0.05) } do
		local hand = Instance.new("Part")
		hand.Name = if i == 1 then "HourHand" else "MinuteHand"
		hand.Anchored = true
		hand.CanCollide = false
		hand.CanQuery = false
		hand.CanTouch = false
		hand.CastShadow = false
		hand.Size = size
		hand.Color = Color3.fromRGB(20, 20, 20)
		hand:SetAttribute("Length", size.Y)
		hand.Parent = clock
		table.insert(clockHands, hand)
	end
end

-- Point the hands at `hours` (12-hour clock, fractional).
local function setClockHands(hours: number)
	local clock = clockHands[1] and clockHands[1].Parent :: BasePart?
	if not clock then
		return
	end
	-- The clock hangs on the hall's west wall; its face points east (+X).
	local face = clock.CFrame.Position + Vector3.new(clock.Size.X / 2 + 0.05, 0, 0)
	local angles = { (hours % 12) / 12 * math.pi * 2, (hours % 1) * math.pi * 2 }
	for i, hand in clockHands do
		local a = angles[i]
		local length = hand:GetAttribute("Length") :: number
		-- Rotate about the X axis; 12 o'clock = up (+Y), clockwise as seen from +X = toward -Z
		local dir = Vector3.new(0, math.cos(a), -math.sin(a))
		local centre = face + dir * (length / 2) + Vector3.new(0.02 * i, 0, 0)
		hand.CFrame = CFrame.lookAt(centre, centre + Vector3.new(1, 0, 0), dir)
	end
end

-- STARE ----------------------------------------------------------------------------

local function updateStare(dt: number, phone: any, ghost: Model?): number
	local s = Config.Stare
	local looking = false
	if ghost and phone.isCameraUp() and not player:GetAttribute("Downed") then
		local brain = ghost:GetAttribute("BrainState")
		local head = ghost:FindFirstChild("Head") :: BasePart?
		if head and brain ~= "Hunt" and brain ~= "Search" and brain ~= "Vanished" and brain ~= "Idle" then
			local camera = workspace.CurrentCamera
			local toHead = head.Position - camera.CFrame.Position
			local dist = toHead.Magnitude
			if dist < s.MaxDistance and dist > 0.1 then
				local dot = camera.CFrame.LookVector:Dot(toHead.Unit)
				if dot > math.cos(math.rad(s.ConeDegrees)) then
					local params = RaycastParams.new()
					params.FilterType = Enum.RaycastFilterType.Exclude
					params.FilterDescendantsInstances = { ghost, player.Character :: Instance }
					looking = workspace:Raycast(camera.CFrame.Position, toHead, params) == nil
				end
			end
		end
	end
	if looking then
		stareTime += dt
		if stareTime >= s.Seconds and os.clock() - lastStareSent > s.CooldownSeconds then
			lastStareSent = os.clock()
			stareTime = 0
			staredRemote:FireServer()
		end
	else
		stareTime = math.max(0, stareTime - dt * 2)
	end
	return math.clamp(stareTime / s.Seconds, 0, 1)
end

function Effects.init(hud: any, phone: any)
	phoneRef = phone
	hudRef = hud
	task.spawn(function()
		workspace:WaitForChild("Map"):WaitForChild("Interact"):WaitForChild("WallClock")
		buildClockHands()
		setClockHands(CLOCK_HOUR)
	end)
	buildScareUI(hud.getGui())

	-- Background drone (2D, local only)
	local ambient = SoundUtil.make(SoundService, "Ambient", { Looped = true, Volume = 0.35 })
	if ambient then
		ambient:Play()
	end
	local heartbeat = SoundUtil.make(SoundService, "Heartbeat", { Looped = true, Volume = 0 })
	if heartbeat then
		heartbeat:Play()
	end

	remotes:WaitForChild("Caught").OnClientEvent:Connect(function(ghost)
		playJumpscare(ghost)
	end)
	remotes:WaitForChild("Scare").OnClientEvent:Connect(function(kind)
		playScare(kind)
	end)
	remotes:WaitForChild("Revived").OnClientEvent:Connect(function()
		hud.notify("You can breathe again. Move!", "warn")
	end)

	RunService.RenderStepped:Connect(function(dt)
		local now = os.clock()

		-- Rewind warning: clocks run backwards, then she hunts
		local warnUntil = gameState:GetAttribute("HuntWarningUntil") or 0
		local serverNow = workspace:GetServerTimeNow()
		local rewinding = warnUntil > serverNow
		if rewinding then
			local elapsed = Config.Hunt.WarningSeconds - (warnUntil - serverNow)
			if warningSoundFor ~= warnUntil then
				warningSoundFor = warnUntil
				SoundUtil.playOnce(SoundService, "TapeRewind", { Volume = 0.9 })
			end
			setClockHands(CLOCK_HOUR - elapsed * elapsed * 0.6) -- spins backwards, faster and faster
			local minutes = (gameState:GetAttribute("Clock") or 0) - math.floor(elapsed * elapsed * 12)
			hudRef.setClockOverride(hudRef.formatClock(minutes))
			rewLabel.Visible = (now % 0.8) < 0.55
			if math.random() < 0.3 then
				glitchUntil = math.max(glitchUntil, now + 0.05)
			end
		elseif rewLabel.Visible or warningSoundFor ~= 0 then
			rewLabel.Visible = false
			warningSoundFor = 0
			setClockHands(CLOCK_HOUR)
			hudRef.setClockOverride(nil)
		end
		local seeAll = phone.isCameraUp() or now < jumpscareUntil

		-- Show / hide camera-only things on this screen only
		for _, inst in CollectionService:GetTagged("CameraOnly") do
			local visible = seeAll or isManifest(inst)
			if inst:IsA("BasePart") then
				inst.LocalTransparencyModifier = if visible then 0 else 1
			elseif inst:IsA("SurfaceGui") or inst:IsA("BillboardGui") then
				inst.Enabled = visible
			end
		end

		-- How close is she?
		local ghost = getGhost()
		local root = myRoot()
		local fear = 0
		if ghost and root and ghost.PrimaryPart then
			local brain = ghost:GetAttribute("BrainState")
			if brain ~= "Idle" and brain ~= "Vanished" then
				local d = (ghost.PrimaryPart.Position - root.Position).Magnitude
				fear = math.clamp(1 - (d - 6) / 34, 0, 1)
				if brain == "Chase" then
					fear = math.max(fear, 0.35)
				elseif brain == "Hunt" then
					fear = math.max(fear, 0.45)
				end
			end
		end
		hud.setFear(fear)
		if heartbeat then
			heartbeat.Volume = fear * 0.9
			heartbeat.PlaybackSpeed = 0.9 + fear * 0.6
		end

		-- Staring at her through the camera tears the picture
		local tear = updateStare(dt, phone, ghost)

		-- Glitch bars during scares, extreme proximity, or a stare
		if tear > 0.05 and math.random() < tear then
			updateGlitchBars(true, tear > 0.6)
		elseif now < glitchUntil then
			updateGlitchBars(true, true)
		elseif fear > 0.72 and math.random() < 0.35 then
			updateGlitchBars(true, phone.isCameraUp())
		else
			updateGlitchBars(false)
		end

		-- Camera shake when she is close or during a micro-scare
		if now > jumpscareUntil then
			local camera = workspace.CurrentCamera
			local s = if fear > 0.6 then (fear - 0.6) * 0.06 else 0
			if now < shakeUntil then
				s = math.max(s, shakePower)
			end
			if s > 0 then
				camera.CFrame = camera.CFrame * CFrame.Angles((math.random() - 0.5) * s, (math.random() - 0.5) * s, (math.random() - 0.5) * s * 0.5)
			end
		end
	end)
end

return Effects
