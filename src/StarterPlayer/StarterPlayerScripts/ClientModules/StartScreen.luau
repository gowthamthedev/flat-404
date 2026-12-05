-- StartScreen: shown once per session when the player joins.
-- Lets them adjust brightness to suit their room and warns about scares/audio.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer

local MIN_BRIGHTNESS = -0.15
local MAX_BRIGHTNESS = 0.35
local DEFAULT_BRIGHTNESS = 0.05

local StartScreen = {}

local open = false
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

local function getBrightnessEffect(): ColorCorrectionEffect
	local existing = Lighting:FindFirstChild("PlayerBrightness")
	if existing and existing:IsA("ColorCorrectionEffect") then
		return existing
	end
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "PlayerBrightness"
	cc.Brightness = DEFAULT_BRIGHTNESS
	cc.Enabled = true
	cc.Parent = Lighting
	return cc
end

function StartScreen.isOpen(): boolean
	return open
end

function StartScreen.init()
	if initialized then
		return
	end
	initialized = true
	open = true

	local brightnessEffect = getBrightnessEffect()
	local currentBrightness = DEFAULT_BRIGHTNESS
	brightnessEffect.Brightness = currentBrightness

	local playerGui = player:WaitForChild("PlayerGui")
	local gui: ScreenGui = make("ScreenGui", {
		Name = "Flat404StartScreen",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 50,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)

	local backdrop: Frame = make("Frame", {
		Name = "Backdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		Active = true,
	}, gui)

	local container: Frame = make("Frame", {
		Name = "Content",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0.9, 0, 0.92, 0),
		BackgroundTransparency = 1,
	}, backdrop)
	make("UISizeConstraint", {
		MaxSize = Vector2.new(540, 620),
	}, container)

	local layout: UIListLayout = make("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 14),
	}, container)
	local _ = layout

	local titleLabel: TextLabel = make("TextLabel", {
		Name = "Title",
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 86),
		BackgroundTransparency = 1,
		Font = Enum.Font.Creepster,
		TextSize = 78,
		TextColor3 = Color3.fromRGB(165, 18, 22),
		Text = "FLAT 404",
	}, container)

	local audioLine: TextLabel = make("TextLabel", {
		Name = "AudioHint",
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 26),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 18,
		TextColor3 = Color3.fromRGB(220, 220, 226),
		Text = "🎧 Headphones recommended",
	}, container)

	local warningLabel: TextLabel = make("TextLabel", {
		Name = "ContentWarning",
		LayoutOrder = 3,
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		TextSize = 15,
		TextColor3 = Color3.fromRGB(165, 165, 172),
		Text = "Jump scares, loud sounds,\nflashing lights, dark scenes.",
	}, container)

	-- Brightness preview: dark square with a faint warm lamp flame inside
	local previewBox: Frame = make("Frame", {
		Name = "LampPreview",
		LayoutOrder = 4,
		Size = UDim2.fromOffset(118, 118),
		BackgroundColor3 = Color3.fromRGB(7, 7, 9),
		BorderSizePixel = 0,
	}, container)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, previewBox)
	local previewStroke: UIStroke = make("UIStroke", {
		Color = Color3.fromRGB(36, 36, 42),
		Thickness = 1,
	}, previewBox)

	local glowFrame: Frame = make("Frame", {
		Name = "FlameGlow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.44),
		Size = UDim2.fromOffset(48, 48),
		BackgroundColor3 = Color3.fromRGB(255, 145, 45),
		BackgroundTransparency = 0.85,
		BorderSizePixel = 0,
	}, previewBox)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, glowFrame)

	local flameOuter: Frame = make("Frame", {
		Name = "FlameOuter",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromOffset(14, 14),
		Rotation = 45,
		BackgroundColor3 = Color3.fromRGB(255, 165, 60),
		BorderSizePixel = 0,
	}, previewBox)
	make("UICorner", { CornerRadius = UDim.new(0, 4) }, flameOuter)

	local flameCore: Frame = make("Frame", {
		Name = "FlameCore",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.47),
		Size = UDim2.fromOffset(7, 9),
		BackgroundColor3 = Color3.fromRGB(255, 225, 150),
		BorderSizePixel = 0,
	}, previewBox)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, flameCore)

	local lampCup: Frame = make("Frame", {
		Name = "LampBase",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.61),
		Size = UDim2.fromOffset(26, 10),
		BackgroundColor3 = Color3.fromRGB(110, 78, 38),
		BorderSizePixel = 0,
	}, previewBox)
	make("UICorner", { CornerRadius = UDim.new(0, 4) }, lampCup)

	local sliderPrompt: TextLabel = make("TextLabel", {
		Name = "SliderPrompt",
		LayoutOrder = 5,
		Size = UDim2.new(1, 0, 0, 42),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 15,
		TextColor3 = Color3.fromRGB(210, 210, 216),
		Text = "Move the slider until the lamp\nis barely visible.",
	}, container)

	-- Slider hit area (tall enough for easy mouse & touch drag)
	local sliderArea: Frame = make("Frame", {
		Name = "SliderArea",
		LayoutOrder = 6,
		Size = UDim2.new(0.85, 0, 0, 44),
		BackgroundTransparency = 1,
		Active = true,
	}, container)

	local track: Frame = make("Frame", {
		Name = "Track",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, 6),
		BackgroundColor3 = Color3.fromRGB(48, 48, 56),
		BorderSizePixel = 0,
	}, sliderArea)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, track)

	local fill: Frame = make("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0.4, 1),
		BackgroundColor3 = Color3.fromRGB(185, 45, 45),
		BorderSizePixel = 0,
	}, track)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)

	local knob: Frame = make("Frame", {
		Name = "Knob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.4, 0.5),
		Size = UDim2.fromOffset(22, 22),
		BackgroundColor3 = Color3.fromRGB(235, 235, 240),
		BorderSizePixel = 0,
	}, sliderArea)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)

	local playButton: TextButton = make("TextButton", {
		Name = "PlayButton",
		LayoutOrder = 7,
		Size = UDim2.new(0, 260, 0, 68),
		BackgroundColor3 = Color3.fromRGB(145, 20, 24),
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Font = Enum.Font.GothamBlack,
		TextSize = 24,
		TextColor3 = Color3.fromRGB(245, 245, 248),
		Text = "PLAY",
	}, container)
	make("UICorner", { CornerRadius = UDim.new(0, 10) }, playButton)

	local function applyBrightness(alpha: number)
		local clamped = math.clamp(alpha, 0, 1)
		currentBrightness = MIN_BRIGHTNESS + (MAX_BRIGHTNESS - MIN_BRIGHTNESS) * clamped
		brightnessEffect.Brightness = currentBrightness

		fill.Size = UDim2.fromScale(clamped, 1)
		knob.Position = UDim2.fromScale(clamped, 0.5)

		local curve = clamped ^ 1.2
		flameOuter.BackgroundTransparency = math.clamp(0.97 - curve * 0.72, 0.2, 0.98)
		flameCore.BackgroundTransparency = math.clamp(0.96 - curve * 0.78, 0.12, 0.98)
		glowFrame.BackgroundTransparency = math.clamp(0.98 - curve * 0.45, 0.5, 0.99)
		lampCup.BackgroundTransparency = math.clamp(0.95 - curve * 0.48, 0.42, 0.97)
	end

	local defaultAlpha = (DEFAULT_BRIGHTNESS - MIN_BRIGHTNESS) / (MAX_BRIGHTNESS - MIN_BRIGHTNESS)
	applyBrightness(defaultAlpha)

	local function updateFromX(posX: number)
		local absPos = track.AbsolutePosition.X
		local absWidth = track.AbsoluteSize.X
		if absWidth > 0 then
			applyBrightness((posX - absPos) / absWidth)
		end
	end

	local dragging = false
	local dismissed = false

	local conns: { RBXScriptConnection } = {}
	table.insert(conns, sliderArea.InputBegan:Connect(function(input)
		if dismissed then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			updateFromX(input.Position.X)
		end
	end))

	table.insert(conns, sliderArea.InputChanged:Connect(function(input)
		if dragging and not dismissed then
			if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
				updateFromX(input.Position.X)
			end
		end
	end))

	table.insert(conns, UserInputService.InputChanged:Connect(function(input)
		if dragging and not dismissed then
			if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
				updateFromX(input.Position.X)
			end
		end
	end))

	table.insert(conns, UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end))

	local function cleanupConnections()
		for _, conn in conns do
			conn:Disconnect()
		end
		table.clear(conns)
	end

	gui.Destroying:Once(function()
		open = false
		cleanupConnections()
	end)

	playButton.Activated:Connect(function()
		if dismissed then
			return
		end
		dismissed = true
		dragging = false
		playButton.Active = false
		cleanupConnections()

		local fadeInfo = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		local labels: { TextLabel | TextButton } = { titleLabel, audioLine, warningLabel, sliderPrompt, playButton }
		for _, lbl in labels do
			TweenService:Create(lbl, fadeInfo, { TextTransparency = 1 }):Play()
		end
		local frames: { Frame } = { backdrop, previewBox, glowFrame, flameOuter, flameCore, lampCup, track, fill, knob }
		for _, frame in frames do
			TweenService:Create(frame, fadeInfo, { BackgroundTransparency = 1 }):Play()
		end
		TweenService:Create(previewStroke, fadeInfo, { Transparency = 1 }):Play()
		TweenService:Create(playButton, fadeInfo, { BackgroundTransparency = 1 }):Play()

		task.delay(0.48, function()
			open = false
			if gui.Parent then
				gui:Destroy()
			end
		end)
	end)
end

return StartScreen
