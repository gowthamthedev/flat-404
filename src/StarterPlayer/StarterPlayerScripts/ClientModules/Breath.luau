-- Breath: shown when the ghost searches your hiding spot (BreathSearch).
-- Hold the round button (or Space / ButtonA) whenever her hand reaches in
-- (HandIn = true), and release between reaches so you don't run out of breath.
-- The search starts with Config.Breath.WarnSeconds of "GET READY" before the first reach; a key
-- that is already down when it starts counts. "Reduce flashes": her hand does not flicker.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local breathRemote = remotes:WaitForChild("Breath") :: RemoteEvent

local cfg = Config.Breath

local ACTION_NAME = "HoldBreath"
local HAND_COLOR = Color3.fromRGB(188, 194, 200)
local START_DIST = 4.5
local END_DIST = 1.6
local PULLBACK_SECONDS = 0.3
local DUCK_FACTOR = 0.6

local Breath = {}

local initialized = false

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(className)
	for key, value in props do
		(inst :: any)[key] = value
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local USE_CAMERA_HAND = false -- the old floating hand (kept in case we want it back)

local function makeHandModel(): (Model, { { part: Part, offset: CFrame, index: number } })
	local model = Instance.new("Model")
	model.Name = "ValliHand"

	local parts: { { part: Part, offset: CFrame, index: number } } = {}
	local function addPart(name: string, size: Vector3, offset: CFrame, index: number): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = HAND_COLOR
		p.Material = Enum.Material.SmoothPlastic
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Transparency = 0
		p.Parent = model
		table.insert(parts, { part = p, offset = offset, index = index })
		return p
	end

	local palm = addPart("Palm", Vector3.new(0.42, 0.44, 0.13), CFrame.new(), 0)
	model.PrimaryPart = palm

	local fingerSpecs = {
		{ x = -0.155, len = 0.48, splay = 18 },
		{ x = -0.052, len = 0.58, splay = 6 },
		{ x = 0.052, len = 0.54, splay = -6 },
		{ x = 0.155, len = 0.43, splay = -18 },
	}
	for i, spec in fingerSpecs do
		local knuckle = CFrame.new(spec.x, 0.2, -0.01)
			* CFrame.Angles(math.rad(-46), 0, math.rad(spec.splay))
			* CFrame.new(0, spec.len * 0.5, 0)
		addPart("Finger" .. tostring(i), Vector3.new(0.062, spec.len, 0.062), knuckle, i)
	end

	return model, parts
end

function Breath.init()
	if initialized then
		return
	end
	initialized = true

	local playerGui = player:WaitForChild("PlayerGui")
	local gui: ScreenGui = make("ScreenGui", {
		Name = "Flat404Breath",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 25,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)

	-- Edge darkening while holding breath
	local vignetteLayer: Frame = make("Frame", {
		Name = "BreathVignette",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 1,
	}, gui)

	local edgeFrames: { Frame } = {}
	local edgeSpecs = {
		{ name = "Top", size = UDim2.new(1, 0, 0.28, 0), pos = UDim2.fromScale(0, 0), rot = 90 },
		{ name = "Bottom", size = UDim2.new(1, 0, 0.28, 0), pos = UDim2.fromScale(0, 0.72), rot = -90 },
		{ name = "Left", size = UDim2.new(0.24, 0, 1, 0), pos = UDim2.fromScale(0, 0), rot = 0 },
		{ name = "Right", size = UDim2.new(0.24, 0, 1, 0), pos = UDim2.fromScale(0.76, 0), rot = 180 },
	}
	for _, spec in edgeSpecs do
		local edge: Frame = make("Frame", {
			Name = spec.name,
			Size = spec.size,
			Position = spec.pos,
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 1,
		}, vignetteLayer)
		make("UIGradient", {
			Rotation = spec.rot,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, edge)
		table.insert(edgeFrames, edge)
	end

	local rootFrame: Frame = make("Frame", {
		Name = "SearchUI",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2,
	}, gui)

	local promptLabel: TextLabel = make("TextLabel", {
		Name = "BreathPrompt",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -150),
		Size = UDim2.fromOffset(360, 64),
		BackgroundTransparency = 1,
		Font = Enum.Font.Creepster, -- the big scary word, like the reference's "NO PEEKING"
		TextSize = 44,
		TextColor3 = Color3.fromRGB(205, 228, 245),
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.25,
		Text = "BREATHE",
		ZIndex = 3,
	}, rootFrame)

	-- Breath meter bar above the round button
	local barBg: Frame = make("Frame", {
		Name = "BreathBarBg",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -138),
		Size = UDim2.fromOffset(260, 4), -- a thin line
		BackgroundColor3 = Color3.fromRGB(16, 18, 24),
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, rootFrame)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, barBg)
	local barStroke: UIStroke = make("UIStroke", {
		Color = Color3.fromRGB(95, 110, 125),
		Thickness = 1.5,
	}, barBg)

	local barFill: Frame = make("Frame", {
		Name = "BreathBarFill",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(200, 228, 245),
		BorderSizePixel = 0,
		ZIndex = 4,
	}, barBg)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, barFill)

	-- Round HOLD BREATH button: slim and see-through to match the quiet HUD, still thumb-sized (80-92 px)
	local holdButton: TextButton = make("TextButton", {
		Name = "HoldBreathButton",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -32),
		Size = UDim2.fromScale(0.3, 0.3), -- of the screen's height (see the constraints below)
		BackgroundColor3 = Color3.fromRGB(10, 12, 16),
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		TextColor3 = Color3.fromRGB(230, 235, 240),
		Text = "HOLD\nBREATH",
		ZIndex = 4,
	}, rootFrame)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, holdButton)
	-- round, as big as a thumb needs, but never so big that it covers a phone's screen
	make("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Height }, holdButton)
	make("UISizeConstraint", { MinSize = Vector2.new(80, 80), MaxSize = Vector2.new(92, 92) }, holdButton)
	local buttonStroke: UIStroke = make("UIStroke", {
		Color = Color3.fromRGB(185, 205, 225),
		Thickness = 1.5,
		Transparency = 0.35,
	}, holdButton)

	local keyHint: TextLabel = make("TextLabel", {
		Name = "KeyHint",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -8),
		Size = UDim2.fromOffset(220, 20),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		TextColor3 = Color3.fromRGB(185, 192, 205),
		Text = "[SPACE] HOLD",
		ZIndex = 3,
	}, rootFrame)
	-- the hint names the key of whatever the player is using; on a touch screen the button says it all
	local function refreshKeyHint()
		local last = UserInputService:GetLastInputType()
		if last == Enum.UserInputType.Touch then
			keyHint.Text = ""
		elseif string.find(last.Name, "Gamepad") then
			keyHint.Text = "(A) HOLD"
		else
			keyHint.Text = "[SPACE] HOLD"
		end
	end
	refreshKeyHint()
	UserInputService.LastInputTypeChanged:Connect(refreshKeyHint)

	local function reduced(): boolean
		return player:GetAttribute("ReduceFlashes") == true
	end

	-- State
	local searching = false
	local reachesSeen = 0 -- her hand has come in this many times in this search
	local buttonHeld = false
	local keyHeld = false
	local activeTouchInput: InputObject? = nil
	local lastSentHolding = false
	local actionBound = false

	-- Audio ducking state
	local audioDucked = false
	local savedVolumes: { [Instance]: number } = {}

	-- Hand state
	local handModel: Model? = nil
	local handParts: { { part: Part, offset: CFrame, index: number } } = {}
	local handState: "idle" | "in" | "pullback" = "idle"
	local reachElapsed = 0
	local pullElapsed = 0
	local currentDist = START_DIST
	local pullStartDist = START_DIST
	local vignetteAlpha = 0

	local function setAudioDucked(ducked: boolean)
		if ducked == audioDucked then
			return
		end
		audioDucked = ducked
		if ducked then
			table.clear(savedVolumes)
			for _, child in SoundService:GetChildren() do
				if child:IsA("Sound") or child:IsA("SoundGroup") then
					savedVolumes[child] = child.Volume
					child.Volume = child.Volume * DUCK_FACTOR
				end
			end
		else
			for inst, orig in savedVolumes do
				if inst.Parent then
					(inst :: any).Volume = orig
				end
			end
			table.clear(savedVolumes)
		end
	end

	local function isCurrentlyHolding(): boolean
		return searching and (buttonHeld or keyHeld)
	end

	local function syncHoldingRemote(forceFalse: boolean?)
		local wantHold = isCurrentlyHolding()
		if forceFalse then
			wantHold = false
		end
		if wantHold ~= lastSentHolding then
			lastSentHolding = wantHold
			breathRemote:FireServer(wantHold)
		end
		setAudioDucked(wantHold)
	end

	local function destroyHand()
		if handModel then
			handModel:Destroy()
			handModel = nil
		end
		table.clear(handParts)
		handState = "idle"
		currentDist = START_DIST
	end

	local function ensureHand()
		-- Her real arm reaches in now (Ghost.luau ReachAt + GhostPose.luau), so no extra hand in the camera.
		if not USE_CAMERA_HAND then
			return
		end
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		if not handModel or not handModel.Parent then
			destroyHand()
			local model, parts = makeHandModel()
			handModel = model
			handParts = parts
			model.Parent = camera
		elseif handModel.Parent ~= camera then
			handModel.Parent = camera
		end
	end

	local function updateBreathVisuals()
		local breath = player:GetAttribute("Breath")
		local frac = if type(breath) == "number" then math.clamp(breath, 0, 1) else 1
		barFill.Size = UDim2.fromScale(frac, 1)
		local low = frac < 0.3
		barFill.BackgroundColor3 = if low then Color3.fromRGB(220, 45, 45) else Color3.fromRGB(205, 232, 248)
		barStroke.Color = if low then Color3.fromRGB(220, 75, 75) else Color3.fromRGB(95, 110, 125)

		if isCurrentlyHolding() then
			holdButton.BackgroundColor3 = Color3.fromRGB(40, 60, 78)
			buttonStroke.Color = if low then Color3.fromRGB(235, 70, 70) else Color3.fromRGB(130, 220, 255)
		else
			holdButton.BackgroundColor3 = Color3.fromRGB(10, 12, 16)
			buttonStroke.Color = if low then Color3.fromRGB(210, 65, 65) else Color3.fromRGB(185, 205, 225)
		end
	end

	local function onHoldAction(_actionName: string, inputState: Enum.UserInputState): Enum.ContextActionResult
		if not searching then
			return Enum.ContextActionResult.Pass
		end
		if inputState == Enum.UserInputState.Begin then
			keyHeld = true
			syncHoldingRemote()
		elseif inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel then
			keyHeld = false
			syncHoldingRemote()
		end
		return Enum.ContextActionResult.Sink
	end

	local function bindAction()
		if not actionBound then
			actionBound = true
			ContextActionService:BindAction(ACTION_NAME, onHoldAction, false, Enum.KeyCode.Space, Enum.KeyCode.ButtonA)
			-- already holding Space when the search began? count it (the key went down before this bind)
			if UserInputService:IsKeyDown(Enum.KeyCode.Space) then
				keyHeld = true
				syncHoldingRemote()
			end
		end
	end

	local function unbindAction()
		if actionBound then
			actionBound = false
			ContextActionService:UnbindAction(ACTION_NAME)
		end
	end

	local function onHandInChanged()
		if not searching then
			return
		end
		local handIn = player:GetAttribute("HandIn") == true
		if handIn then
			reachesSeen += 1
			ensureHand()
			handState = "in"
			reachElapsed = 0
			currentDist = START_DIST
		else
			if handModel then
				handState = "pullback"
				pullElapsed = 0
				pullStartDist = currentDist
			else
				handState = "idle"
			end
		end
	end

	local function onSearchChanged()
		local nowSearching = player:GetAttribute("BreathSearch") == true
		if nowSearching == searching then
			return
		end
		searching = nowSearching
		if searching then
			buttonHeld = false
			-- a key that is already down counts: binding it now sends no "pressed" for it
			keyHeld = UserInputService:IsKeyDown(Enum.KeyCode.Space)
				or UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonA)
			activeTouchInput = nil
			lastSentHolding = false
			reachesSeen = 0
			rootFrame.Visible = true
			vignetteLayer.Visible = true
			bindAction()
			syncHoldingRemote()
			updateBreathVisuals()
			onHandInChanged()
		else
			buttonHeld = false
			keyHeld = false
			activeTouchInput = nil
			unbindAction()
			if lastSentHolding then
				syncHoldingRemote(true)
			else
				-- Always confirm false when BreathSearch ends so server clears holding state
				breathRemote:FireServer(false)
			end
			setAudioDucked(false)
			rootFrame.Visible = false
			destroyHand()
		end
	end

	-- Button input handling (mouse & touch)
	local conns: { RBXScriptConnection } = {}

	table.insert(conns, holdButton.InputBegan:Connect(function(input)
		if not searching then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			activeTouchInput = input
			buttonHeld = true
			syncHoldingRemote()
		end
	end))

	table.insert(conns, holdButton.InputEnded:Connect(function(input)
		if input == activeTouchInput or input.UserInputType == Enum.UserInputType.MouseButton1 then
			activeTouchInput = nil
			buttonHeld = false
			syncHoldingRemote()
		end
	end))

	table.insert(conns, UserInputService.InputEnded:Connect(function(input)
		if not buttonHeld then
			return
		end
		if input == activeTouchInput or input.UserInputType == Enum.UserInputType.MouseButton1 then
			activeTouchInput = nil
			buttonHeld = false
			syncHoldingRemote()
		end
	end))

	table.insert(conns, player:GetAttributeChangedSignal("BreathSearch"):Connect(onSearchChanged))
	table.insert(conns, player:GetAttributeChangedSignal("HandIn"):Connect(onHandInChanged))
	table.insert(conns, player:GetAttributeChangedSignal("Breath"):Connect(updateBreathVisuals))

	table.insert(conns, RunService.RenderStepped:Connect(function(dt)
		-- Smooth edge darkening while holding
		local targetVignette = if isCurrentlyHolding() then 1 else 0
		vignetteAlpha += (targetVignette - vignetteAlpha) * math.min(1, dt * 10)
		if vignetteAlpha > 0.01 then
			vignetteLayer.Visible = true
			local bgTransp = 1 - vignetteAlpha * 0.72
			for _, edge in edgeFrames do
				edge.BackgroundTransparency = bgTransp
			end
		elseif not searching then
			vignetteLayer.Visible = false
		else
			for _, edge in edgeFrames do
				edge.BackgroundTransparency = 1
			end
		end

		if not searching then
			return
		end

		updateBreathVisuals()

		local now = os.clock()
		local handIn = player:GetAttribute("HandIn") == true
		if handIn then
			local pulse = if reduced() then 0.5 else 0.5 + 0.5 * math.sin(now * 10)
			promptLabel.Text = "HOLD"
			promptLabel.TextSize = math.floor(52 + pulse * 8)
			promptLabel.TextColor3 = Color3.fromRGB(255, math.floor(245 - pulse * 150), math.floor(240 - pulse * 160))
			promptLabel.TextTransparency = pulse * 0.15
		else
			-- before her hand first comes in: she is standing right there
			promptLabel.Text = if reachesSeen == 0 then "GET READY" else "BREATHE"
			promptLabel.TextSize = 40
			promptLabel.TextColor3 = Color3.fromRGB(225, 230, 236)
			promptLabel.TextTransparency = 0.05
		end

		-- Animate her reaching hand in camera space
		local camera = workspace.CurrentCamera
		if handModel and camera then
			if handModel.Parent ~= camera then
				handModel.Parent = camera
			end

			local alpha = 0
			local baseTransp = 0
			if handState == "in" then
				reachElapsed += dt
				local reachSecs = math.max(0.1, cfg.ReachSeconds)
				alpha = math.clamp(reachElapsed / reachSecs, 0, 1)
				currentDist = START_DIST + (END_DIST - START_DIST) * alpha
				-- Glitch flicker between 0 and 0.6 a few times a second (steady with Reduce flashes)
				local phase = math.floor(now * 9)
				if reduced() then
					baseTransp = 0.15
				elseif phase % 3 == 1 or math.random() < 0.12 then
					baseTransp = 0.6
				else
					baseTransp = 0
				end
			elseif handState == "pullback" then
				pullElapsed += dt
				local pAlpha = math.clamp(pullElapsed / PULLBACK_SECONDS, 0, 1)
				currentDist = pullStartDist + (4.8 - pullStartDist) * pAlpha
				alpha = math.clamp(1 - (currentDist - END_DIST) / (START_DIST - END_DIST), 0, 1)
				baseTransp = pAlpha
				if pAlpha >= 1 then
					handState = "idle"
					baseTransp = 1
				end
			else
				baseTransp = 1
			end

			local xOff = -1.25 + 1.02 * alpha
			local yOff = -0.95 + 0.76 * alpha
			local shake = if reduced() then 0 else 0.04
			local jitter = Vector3.new((math.random() - 0.5) * shake, (math.random() - 0.5) * shake, 0)
			local handPos = (camera.CFrame * CFrame.new(xOff, yOff, -currentDist)).Position + jitter
			local baseCF = CFrame.lookAt(handPos, camera.CFrame.Position)
				* CFrame.Angles(math.rad(-14), math.rad(12), math.rad(-16))

			for _, entry in handParts do
				local extra = CFrame.identity
				if entry.index > 0 then
					local twitch = math.sin(now * 6 + entry.index * 1.4) * math.rad(5)
					extra = CFrame.Angles(twitch, 0, 0)
				end
				entry.part.CFrame = baseCF * entry.offset * extra
				entry.part.Transparency = baseTransp
			end
		end
	end))

	gui.Destroying:Once(function()
		for _, conn in conns do
			conn:Disconnect()
		end
		table.clear(conns)
		unbindAction()
		setAudioDucked(false)
		destroyHand()
	end)

	onSearchChanged()
end

return Breath