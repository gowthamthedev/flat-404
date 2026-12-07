-- Effects: the scary bits that only happen on YOUR screen.
--   * Her kolusu (anklets) is quieter under the rain (GameState Raining) and near her song on
--     the radio (GameState RadioAt): the washing and radio routines.
--   * Heartbeat + red vignette + glitch bars + shake when she is close; a breathing presence
--     (StalkBed) as she comes near, music (HuntMusic) while she chases someone near you, and her
--     bare feet (GhostStep) while you can see her walk. Tunables: Config.Audio.
--   * Intense strobe/lunge jumpscare when she catches you.
--   * Micro-scares & phantom hallucinations (when spotted, TV ends, in the dark).
--   * Background drone.
-- "Reduce flashes" (player attribute ReduceFlashes, HUD toggle): no strobing frames, glitch
-- bars, blinking phantom or zoom strobe. Scares become one slow tint, a steady word and a
-- steady face; the camera still moves.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local SoundService = game:GetService("SoundService")
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local gameState = ReplicatedStorage:WaitForChild("GameState")

local Weather = require(script.Parent:WaitForChild("Weather"))

local Effects = {}

local jumpscareUntil = 0
local shakeUntil = 0
local shakePower = 0
local glitchUntil = 0
local scareToken = 0

local sofaDismissed: number? = nil

function Effects.isSofaDismissed(token: number): boolean
	return sofaDismissed == token
end

function Effects.isJumpscareActive(): boolean
	return os.clock() < jumpscareUntil
end

local flashFrame: Frame
local scareWord: TextLabel
local glitchBars: { Frame } = {}

local SCARE_WORDS = { "1:30 AM", "NOBODY OPENED", "403", "VALLI", "TURN AROUND" }

local audio = Config.Audio :: any

-- a sting under a scare
function Effects.playStinger(scale: number?)
	SoundUtil.playOnce(SoundService, "ScareStingers", { Volume = (audio.StingerVolume or 0.8) * (scale or 1) })
end

local function reduced(): boolean
	return player:GetAttribute("ReduceFlashes") == true
end

local function getGhost(): Model?
	local list = CollectionService:GetTagged("Ghost")
	return list[1] :: Model?
end

local function myRoot(): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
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

-- The tearing bars of a scare. The playtesters found them "so annoying" (2026-12-07): they were up
-- to a whole screen wide, a twentieth of it high, nearly solid, and also flickered the whole time
-- she was near. Now: a few thin, faint slivers, only for the moment of a scare
-- (Config.Glitch; Proximity = true brings the near-her flicker back).
local function updateGlitchBars(visible: boolean, redBias: boolean?)
	local g = (Config :: any).Glitch or {}
	local count = g.Bars or 5
	local minWidth, maxWidth = g.MinWidth or 0.15, g.MaxWidth or 0.5
	local minHeight, maxHeight = g.MinHeight or 0.003, g.MaxHeight or 0.012
	local minClear, maxClear = g.MinTransparency or 0.55, g.MaxTransparency or 0.85
	for i, bar in glitchBars do
		if not visible or i > count or math.random() < 0.25 then
			bar.Visible = false
		else
			bar.Visible = true
			local width = minWidth + math.random() * (maxWidth - minWidth)
			bar.Size = UDim2.fromScale(width, minHeight + math.random() * (maxHeight - minHeight))
			bar.Position = UDim2.fromScale(math.random() * (1 - width), math.random(0, 96) / 100)
			if redBias and math.random() < 0.55 then
				bar.BackgroundColor3 = Color3.fromRGB(math.random(140, 240), 15, 20)
			else
				local v = math.random(15, 220)
				bar.BackgroundColor3 = Color3.fromRGB(v, v, v)
			end
			bar.BackgroundTransparency = minClear + math.random() * (maxClear - minClear)
		end
	end
end

-- Reduce flashes: one soft tint that fades in and out, and the word held still.
local function softSubliminal(token: number, duration: number, word: string?, flashColor: Color3?)
	scareWord.Visible = word ~= nil
	scareWord.Position = UDim2.fromScale(0.05, 0.36)
	flashFrame.BackgroundColor3 = flashColor or Color3.fromRGB(110, 0, 8)
	flashFrame.BackgroundTransparency = 1
	local fadeIn = TweenService:Create(flashFrame, TweenInfo.new(math.min(0.25, duration / 2)), { BackgroundTransparency = 0.72 })
	fadeIn:Play()
	task.delay(duration, function()
		if token ~= scareToken then
			return
		end
		scareWord.Visible = false
		TweenService:Create(flashFrame, TweenInfo.new(0.5), { BackgroundTransparency = 1 }):Play()
	end)
end

local function flashSubliminal(duration: number, word: string?, flashColor: Color3?)
	scareToken += 1
	local token = scareToken
	if word then
		scareWord.Text = word
	end
	if reduced() then
		softSubliminal(token, duration, word, flashColor)
		return
	end
	glitchUntil = math.max(glitchUntil, os.clock() + duration)
	local stopAt = os.clock() + duration
	local g = (Config :: any).Glitch or {}
	task.spawn(function()
		local step = 0
		while os.clock() < stopAt and token == scareToken do
			step += 1
			local on = step % 2 == 1
			flashFrame.BackgroundColor3 = if on
				then (flashColor or (if step % 4 == 1 then Color3.fromRGB(220, 220, 230) else Color3.fromRGB(145, 0, 10)))
				else Color3.new(0, 0, 0)
			flashFrame.BackgroundTransparency = if on then (g.FlashOn or 0.7) else (g.FlashOff or 0.9)
			scareWord.Visible = word ~= nil and (step % 3 ~= 0)
			scareWord.Position = UDim2.fromScale(0.05 + (math.random() - 0.5) * 0.04, 0.36 + (math.random() - 0.5) * 0.05)
			task.wait(g.FlashStepSeconds or 0.07)
		end
		if token == scareToken then
			flashFrame.BackgroundTransparency = 1
			scareWord.Visible = false
			updateGlitchBars(false)
		end
	end)
end

-- A light a little in front of a face (a light inside the head would not reach its front).
local function lightFace(part: BasePart, brightness: number, range: number, color: Color3, forward: number): PointLight
	local at = Instance.new("Attachment")
	at.Name = "FaceLight"
	at.CFrame = CFrame.new(0, 0.2, -forward) -- the face looks along the part's -Z
	at.Parent = part
	local light = Instance.new("PointLight")
	light.Color = color
	light.Brightness = brightness
	light.Range = range
	light.Parent = at
	return light
end

-- Her real face for the phantom scare: copies of the head meshes of the Mohini model
-- (ReplicatedStorage.Assets.Props.Mohini), placed around its "head" anchor. Nil if it is missing.
local function addModelFace(phantom: Model): BasePart?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	local prefab = props and props:FindFirstChild("Mohini")
	local anchor = prefab and prefab:GetAttribute("Anchor_head")
	if not prefab or typeof(anchor) ~= "Vector3" then
		return nil
	end
	local centre = CFrame.new(anchor) -- the prefab is pivoted at the origin, facing -Z
	local main: BasePart? = nil
	for _, source in prefab:GetDescendants() do
		if source:IsA("BasePart") and source.Name:find("_Head_", 1, true) then
			local p = source:Clone()
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.CastShadow = false
			p:SetAttribute("Offset", centre:ToObjectSpace(source.CFrame))
			p.Parent = phantom
			main = main or p
		end
	end
	return main
end

-- Client-only ghostly face that flashes right in front of your camera
local function spawnPhantomFace(duration: number)
	local phantom = Instance.new("Model")
	phantom.Name = "PhantomScare"
	local calm = reduced()
	local modelFace = addModelFace(phantom)
	if modelFace then
		phantom.PrimaryPart = modelFace
		lightFace(modelFace, if calm then 1.2 else 3.5, 9, Color3.fromRGB(255, 180, 180), 1.4)
	end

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

	if not modelFace then -- the old face made of parts, if the model is missing
		local head = part("Head", Vector3.new(1.5, 1.5, 1.5), Color3.fromRGB(190, 196, 204), CFrame.new(), false, true)
		phantom.PrimaryPart = head
		for _, side in { -1, 1 } do
			part("Eye", Vector3.new(0.28, 0.28, 0.28), Color3.new(0, 0, 0), CFrame.new(side * 0.28, 0.1, -0.62), false, true)
			part("Glint", Vector3.new(0.08, 0.08, 0.08), Color3.fromRGB(255, 25, 25), CFrame.new(side * 0.28, 0.1, -0.75), true, true)
		end
		for _, x in { -0.45, -0.15, 0.36 } do
			part("Hair", Vector3.new(0.22, 2.3, 0.16), Color3.fromRGB(10, 8, 8), CFrame.new(x, -0.7, -0.72), false, false)
		end
		lightFace(head, if calm then 1.2 else 3.5, 9, Color3.fromRGB(255, 180, 180), 1.4)
	end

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
		local visible = calm or math.floor(t * 26) % 2 == 0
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
	SoundUtil.playOnce(SoundService, "JumpscareScream", { Volume = 1 })
	SoundUtil.playOnce(SoundService, "Jumpscare", { Volume = 0.35 }) -- the old screech adds a hit under her scream
	SoundUtil.playOnce(SoundService, "Whisper", { Volume = 0.85 })
	flashSubliminal(1.1, SCARE_WORDS[math.random(1, #SCARE_WORDS)])

	local camera = workspace.CurrentCamera
	-- her "Head" marker part (a direct child; the rigged body also has a Bone named Head deeper down)
	local marker = ghost and ghost:FindFirstChild("Head")
	local head = if marker and marker:IsA("BasePart") then marker else ghost and ghost.PrimaryPart
	if not head then
		shakeUntil = os.clock() + 1.2
		shakePower = 0.25
		return
	end

	-- Eerie light on her face so you always see her clearly even in pitch black
	local faceLight = lightFace(head, if reduced() then 1.5 else 4.2, 12, Color3.fromRGB(255, 220, 220), 1.6)
	Debris:AddItem(faceLight.Parent :: Instance, 1.8)

	camera.CameraType = Enum.CameraType.Scriptable
	local startTime = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - startTime
		if t > 1.7 or not head.Parent then
			conn:Disconnect()
			camera.CameraType = Enum.CameraType.Custom
			camera.FieldOfView = 70
			return
		end
		-- Camera slams straight into her face and violently shakes/rolls
		local face = head.CFrame
		local distance = math.max(1.18, 4.8 - t * 28) + math.sin(t * 32) * 0.12
		local shake = Vector3.new(math.random() - 0.5, math.random() - 0.5, 0) * 0.42
		local eye = face.Position + face.LookVector * distance + shake
		local roll = (math.random() - 0.5) * 0.36
		camera.CFrame = CFrame.lookAt(eye, face.Position) * CFrame.Angles(0, 0, roll)
		camera.FieldOfView = if reduced() then 70 - 18 * math.min(1, t * 3) -- one smooth push in
			elseif math.floor(t * 20) % 2 == 0 then 44
			else 76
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
		Effects.playStinger()
		SoundUtil.playOnce(SoundService, "TVOn", { Volume = 0.8 })
		SoundUtil.playOnce(SoundService, "Whisper", { Volume = 0.85 })
		shakeUntil = os.clock() + 0.55
		shakePower = 0.09
	elseif kind == "spotted" then
		Effects.playStinger()
		SoundUtil.playOnce(SoundService, "Whisper", { Volume = 0.9 })
		flashSubliminal(0.36, "SHE SEES YOU", Color3.fromRGB(150, 0, 10))
		shakeUntil = os.clock() + 0.36
		shakePower = 0.07
	elseif kind == "extract" then
		Effects.playStinger()
		SoundUtil.playOnce(SoundService, "Whisper", { Volume = 1 })
		flashSubliminal(0.6, "SHE SAW YOU HIDE", Color3.fromRGB(185, 0, 15))
		shakeUntil = os.clock() + 0.65
		shakePower = 0.11
	elseif kind == "pickup_all" then
		SoundUtil.playOnce(SoundService, "Whisper", { Volume = 0.85 })
		flashSubliminal(0.45, "LIGHT THE LAMP", Color3.fromRGB(140, 0, 10))
		shakeUntil = os.clock() + 0.4
		shakePower = 0.06
	elseif kind == "warning_grab" then
		Effects.playStinger()
		SoundUtil.playOnce(SoundService, "JumpscareScream", { Volume = 0.9 })
		SoundUtil.playOnce(SoundService, "Jumpscare", { Volume = 0.4 })
		spawnPhantomFace(0.85)
		flashSubliminal(0.85, "NOT YET", Color3.fromRGB(170, 15, 20))
		shakeUntil = os.clock() + 0.85
		shakePower = 0.2
	end
end

local BEAT_BEDS = {
	Ambient = true, Heartbeat = true, StalkBed = true, HuntMusic = true,
	CityNight = true, Wind = true, RainOnWindow = true, FridgeHum = true,
	HouseCreaks = true, DistantDogs = true, Rain = true,
}

local function setupBeatMix(hud: any)
	local group = Instance.new("SoundGroup")
	group.Name = "StoryAmbience"
	group.Parent = SoundService
	local function route(sound: Instance)
		if not sound:IsA("Sound") or not BEAT_BEDS[sound.Name] then
			return
		end
		local current = sound.SoundGroup
		if not current then
			sound.SoundGroup = group
		elseif current.Name == "StormMuffled" then
			current.Parent = group -- preserve the roof rain's existing equalizer
		end
	end
	for _, sound in SoundService:GetChildren() do
		route(sound)
	end
	SoundService.ChildAdded:Connect(route)
	workspace.DescendantAdded:Connect(route)

	local gui = hud.getGui()
	local objective = gui:FindFirstChild("Objective", true)
	local subtitle = gui:FindFirstChild("Subtitle")
	local subtitleScale = Instance.new("UIScale")
	subtitleScale.Parent = subtitle
	local textWasHidden = false
	local objectiveWasVisible = false
	RunService:BindToRenderStep("Flat404BeatMix", Enum.RenderPriority.Last.Value, function(dt)
		local now = workspace:GetServerTimeNow()
		local playing = gameState:GetAttribute("Phase") == "Playing"
		local story = Config.Story
		local target = if playing and now < (gameState:GetAttribute("BeatQuietUntil") or 0) then story.QuietVolume else 1
		group.Volume += (target - group.Volume) * (1 - math.exp(-3 * dt / story.QuietFadeSeconds))

		local hideText = playing and now < (gameState:GetAttribute("BeatTextUntil") or 0)
		if objective and objective:IsA("GuiObject") then
			if hideText and not textWasHidden then
				objectiveWasVisible = objective.Visible
				objective.Visible = false
			elseif not hideText and textWasHidden then
				objective.Visible = objectiveWasVisible
			end
		end
		-- Let HUD finish or replace its own subtitle tween while it is out of view.
		subtitleScale.Scale = if hideText then 0.001 else 1
		textWasHidden = hideText
	end)
end

function Effects.init(hud: any)
	setupBeatMix(hud)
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
	-- her layers: each fades toward a target level (0-1) and only plays while it is above 0
	type Layer = { sound: Sound?, full: number, level: number }
	local stalk: Layer = { sound = SoundUtil.make(SoundService, "StalkBed", { Looped = true, Volume = 0 }), full = audio.StalkVolume or 0.7, level = 0 }
	local hunt: Layer = { sound = SoundUtil.make(SoundService, "HuntMusic", { Looped = true, Volume = 0 }), full = audio.HuntMusicVolume or 0.8, level = 0 }
	local function fadeLayer(layer: Layer, target: number, dt: number)
		local sound = layer.sound
		if not sound then
			return
		end
		if target > layer.level then
			layer.level = math.min(target, layer.level + dt / (audio.LayerFadeInSeconds or 1.2))
		else
			layer.level = math.max(target, layer.level - dt / (audio.LayerFadeOutSeconds or 3.5))
		end
		if layer.level > 0 and not sound.IsPlaying then
			sound.TimePosition = 0
			sound:Play()
		elseif layer.level <= 0 and sound.IsPlaying then
			sound:Stop()
		end
		SoundUtil.setVolume(sound, layer.level * layer.full)
	end
	local huntUntil = 0
	local lastGhostPos: Vector3? = nil
	local stepTravel = 0
	local lastStepAt = 0
	-- her kolusu plays through this group (on this screen only) while something covers it
	local maskGroup = Instance.new("SoundGroup")
	maskGroup.Name = "KolusuMasked"
	maskGroup.Volume = Config.Routines.MaskedKolusuVolume
	maskGroup.Parent = SoundService

	remotes:WaitForChild("Caught").OnClientEvent:Connect(function(ghost)
		playJumpscare(ghost)
	end)
	remotes:WaitForChild("Scare").OnClientEvent:Connect(function(kind)
		playScare(kind)
	end)
	remotes:WaitForChild("Revived").OnClientEvent:Connect(function()
		hud.notify("You can breathe again. Move!", "warn")
	end)

	local sofaRemote = remotes:WaitForChild("WorldScare") :: RemoteEvent
	sofaRemote.OnClientEvent:Connect(function(kind, token)
		if kind == "SofaDismiss" and typeof(token) == "number" then
			sofaDismissed = token
			local g = getGhost()
			local r = g and g.PrimaryPart
			if r then
				SoundUtil.playOnce(r, "Whisper", { Volume = 0.7 }) -- gone the moment you look, with a breath
			end
		end
	end)
	local sofaParams = RaycastParams.new()
	sofaParams.RespectCanCollide = true
	local searchTurnStart: number? = nil -- when your view started turning to her at your hiding spot
	RunService.RenderStepped:Connect(function(dt: number)
		local now = os.clock()

		-- While she walks up to / searches YOUR hiding spot you see her (her feet outside the gap).
		local searchGhost = if player:GetAttribute("SearchIncoming") or player:GetAttribute("BreathSearch") then getGhost() else nil
		-- ...lit by a faint cold glow on THIS screen only, so you see her in the dark without a torch
		local glowGhost = searchGhost or getGhost()
		local token = glowGhost and glowGhost:GetAttribute("SofaBeat")
		local manifested = glowGhost and glowGhost:GetAttribute("Manifest") == true
		if glowGhost and typeof(token) == "number" then
			local root = myRoot()
			local position = glowGhost:GetPivot().Position
			manifested = manifested and not Effects.isSofaDismissed(token)
				and root ~= nil and (root.Position - position).Magnitude <= Config.Story.CoopNearStuds
		end
		local camera = workspace.CurrentCamera
		local glowRoot = glowGhost and glowGhost.PrimaryPart
		if glowRoot then
			local glow = glowRoot:FindFirstChild("SearchGlow") :: PointLight?
			if not glow then
				local light = Instance.new("PointLight")
				light.Name = "SearchGlow"
				light.Color = Color3.fromRGB(165, 185, 215)
				light.Brightness = 1.4
				light.Range = 11
				light.Shadows = false
				light.Parent = glowRoot
				glow = light
			end
			local sofaLit = typeof(token) == "number" and manifested
			glow.Brightness = if sofaLit then Config.Story.Beats.TV.LightBrightness else 1.4
			glow.Range = if sofaLit then Config.Story.Beats.TV.LightRange else 11
			glow.Enabled = searchGhost ~= nil or sofaLit
		end
		-- When she stops at YOUR spot, your view turns to her once, so you watch her bend over and reach in
		if searchGhost and searchGhost:GetAttribute("BrainState") == "Search" and player:GetAttribute("Hidden") == true then
			if searchTurnStart == nil then
				searchTurnStart = now
			end
			local k = (now - (searchTurnStart :: number)) / 0.6
			local cam = workspace.CurrentCamera
			if k <= 1 and cam then
				local focus = searchGhost:GetPivot().Position - Vector3.new(0, 1.5, 0)
				cam.CFrame = cam.CFrame:Lerp(CFrame.lookAt(cam.CFrame.Position, focus), math.min(1, k * k + 0.08))
			end
		elseif not searchGhost then
			searchTurnStart = nil
		end
		if glowGhost then
			local hidden = not manifested and searchGhost == nil and now >= jumpscareUntil
			for _, part in CollectionService:GetTagged("ValliBody") do
				if part:IsA("BasePart") and part:IsDescendantOf(glowGhost) then
					part.LocalTransparencyModifier = if hidden then 1 else 0
				end
			end
		end
		if camera then
			local character = player.Character
			local head = character and character:FindFirstChild("Head")
			local torch = head and head:FindFirstChild("PhoneLight")
			local flashing = Weather.isFlashing()
			local params = sofaParams
			params.FilterDescendantsInstances = if character then { character } else {}
			for _, gui in CollectionService:GetTagged("WallWriting") do
				local plate = gui.Parent
				local lit = flashing
				if not lit and plate and plate:IsA("BasePart") and torch and torch:IsA("Attachment")
					and player:GetAttribute("TorchOn") == true then
					local toWriting = plate.Position - torch.WorldPosition
					local distance = toWriting.Magnitude
					local cosine = math.cos(math.rad(Config.Phone.TorchAngle / 2))
					if distance > 0.01 and distance <= Config.Phone.TorchRange and torch.WorldCFrame.LookVector:Dot(toWriting.Unit) >= cosine then
						local hit = workspace:Raycast(torch.WorldPosition, toWriting, params)
						lit = not hit or hit.Instance == plate
					end
				end
				gui.Enabled = lit
			end
		end

		-- How close is she?
		local ghost = getGhost()
		local root = myRoot()
		local fear = 0
		local chasingNear = false
		if ghost and root and ghost.PrimaryPart then
			local brain = ghost:GetAttribute("BrainState")
			if brain ~= "Idle" and brain ~= "Vanished" then
				local d = (ghost.PrimaryPart.Position - root.Position).Magnitude
				fear = math.clamp(1 - (d - 6) / 34, 0, 1)
				if brain == "Chase" then
					chasingNear = fear > 0
					fear = math.max(fear, 0.35)
				end
			end
		end
		hud.setFear(fear)

		-- music while she chases someone near you; the breathing presence as she comes near otherwise
		if chasingNear then
			huntUntil = now + (audio.HuntHoldSeconds or 4)
		end
		local scaring = now < jumpscareUntil
		local hunting = now < huntUntil and not scaring
		fadeLayer(hunt, if hunting then 1 else 0, dt)
		local stalkStart = audio.StalkFearStart or 0.15
		fadeLayer(stalk, if hunting or scaring then 0 else math.clamp((fear - stalkStart) / (1 - stalkStart), 0, 1), dt)

		-- her bare feet while you can see her walk
		local ghostRoot = ghost and ghost.PrimaryPart
		if ghostRoot and root and ghost:GetAttribute("Manifest") == true then
			local pos = ghostRoot.Position
			if lastGhostPos then
				local moved = Vector3.new(pos.X - lastGhostPos.X, 0, pos.Z - lastGhostPos.Z).Magnitude
				if moved < 5 then -- a bigger jump is her appearing somewhere else, not walking
					stepTravel += moved
				end
			end
			lastGhostPos = pos
			if stepTravel >= (audio.GhostStepStuds or 4.5) and now - lastStepAt >= (audio.GhostStepMinSeconds or 0.3) then
				stepTravel = 0
				lastStepAt = now
				local range = audio.GhostStepRange or 30
				if (pos - root.Position).Magnitude <= range then
					SoundUtil.playOnce(ghostRoot, "GhostStep", {
						Volume = audio.GhostStepVolume or 0.7,
						RollOffMinDistance = 4,
						RollOffMaxDistance = range,
					})
				end
			end
		else
			lastGhostPos = nil
			stepTravel = 0
		end

		-- rain, or her song on the radio nearby, covers her anklets
		local kolusu = ghost and ghost.PrimaryPart and ghost.PrimaryPart:FindFirstChild("Kolusu")
		if kolusu and kolusu:IsA("Sound") then
			local masked = gameState:GetAttribute("Raining") == true
			local radioAt = gameState:GetAttribute("RadioAt")
			if not masked and typeof(radioAt) == "Vector3" and root then
				masked = (root.Position - radioAt).Magnitude <= Config.Routines.Radio.MaskStuds
			end
			local group = if masked then maskGroup else nil
			if kolusu.SoundGroup ~= group then
				kolusu.SoundGroup = group
			end
		end
		if heartbeat then
			SoundUtil.setVolume(heartbeat, fear * 0.9)
			SoundUtil.setSpeed(heartbeat, 0.9 + fear * 0.6)
		end

		-- Glitch bars during scares or extreme proximity (never with Reduce flashes)
		if reduced() then
			updateGlitchBars(false)
		elseif now < glitchUntil then
			updateGlitchBars(true, true)
		elseif ((Config :: any).Glitch or {}).Proximity == true and fear > 0.72 and math.random() < 0.35 then
			updateGlitchBars(true, false)
		else
			updateGlitchBars(false)
		end

		-- Camera shake when she is close or during a micro-scare
		if camera and not reduced() and now > jumpscareUntil
			and workspace:GetServerTimeNow() >= (gameState:GetAttribute("BeatQuietUntil") or 0) then
			local s = if fear > 0.6 then (fear - 0.6) * (((Config :: any).Glitch or {}).ProximityShake or 0.03) else 0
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
