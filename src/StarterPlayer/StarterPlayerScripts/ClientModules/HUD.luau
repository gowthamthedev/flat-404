-- HUD: everything drawn on the player's screen.
-- Reads ReplicatedStorage.GameState attributes (written by the server)
-- and shows: clock, objectives, team items, messages, battery/stamina,
-- big title screens, and the "caught" / "hiding" overlays.
-- Also the "Reduce flashes" toggle under the clock (the server keeps the choice: Settings.luau)
-- and the LOBBY button under it (tap twice: back down to the lobby, Party.luau).

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local gameState = ReplicatedStorage:WaitForChild("GameState")

local HUD = {}

local gui: ScreenGui
local clockLabel: TextLabel
local objectiveLabel: TextLabel
local itemsLabel: TextLabel
local messageLabel: TextLabel
local titleLabel: TextLabel
local subtitleLabel: TextLabel
local titleBackdrop: Frame
local batteryFill: Frame
local batteryText: TextLabel
local staminaFill: Frame
local downedOverlay: Frame
local hiddenOverlay: Frame
local vignette: Frame
local flashButton: TextButton
local lobbyButton: TextButton

local tapeLabel: TextLabel
local clockOverride: string? = nil

local messageToken = 0
local messageTween: Tween? = nil

local PANEL_MARGIN, PANEL_GAP = 20, 8
local OBJECTIVES_WIDTH, MIN_SIDE_BY_SIDE_OBJECTIVES_WIDTH = 340, 250
local CLOCK_WIDTH, COMPACT_CLOCK_WIDTH, CLOCK_HEIGHT = 190, 172, 64
local BARS_WIDTH, BARS_HEIGHT = 240, 58
local HINT_WIDTH, MIN_HINT_COLUMN_WIDTH = 420, 180
local TOGGLE_HEIGHT = 40 -- tall enough to tap on a phone

local function gamepadButtonName(keyCode: Enum.KeyCode): string
	local name = UserInputService:GetStringForKeyCode(keyCode)
	return (string.gsub(name, "^Button", ""))
end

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

local function corner(parent: Instance, radius: number)
	make("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
end

function HUD.formatClock(minutes: number): string
	local h24 = math.floor(minutes / 60) % 24
	local m = minutes % 60
	local suffix = if h24 >= 12 then "PM" else "AM"
	local h12 = h24 % 12
	if h12 == 0 then
		h12 = 12
	end
	return string.format("%d:%02d %s", h12, m, suffix)
end

-- PUBLIC -----------------------------------------------------------------

-- While set, the clock shows this text instead of the real time (the clocks
-- run backwards before a hunt). nil = back to normal.
function HUD.setClockOverride(text: string?)
	clockOverride = text
	clockLabel.Text = text or HUD.formatClock(gameState:GetAttribute("Clock") or 0)
	clockLabel.TextColor3 = if text then Color3.fromRGB(255, 90, 90) else Color3.fromRGB(240, 240, 245)
end

function HUD.getGui(): ScreenGui
	return gui
end

function HUD.setBattery(fraction: number, active: boolean)
	batteryFill.Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1)
	if fraction <= 0.2 then
		batteryFill.BackgroundColor3 = Color3.fromRGB(220, 70, 70)
	elseif fraction <= 0.5 then
		batteryFill.BackgroundColor3 = Color3.fromRGB(235, 185, 70)
	else
		batteryFill.BackgroundColor3 = Color3.fromRGB(120, 215, 140)
	end
	batteryText.Text = string.format("PHONE %d%%%s", math.floor(fraction * 100 + 0.5), if active then "  ON" else "")
end

function HUD.setStamina(fraction: number)
	staminaFill.Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1)
end

-- Red/black edge vignette; 0 = none, 1 = strong (used when she is close)
function HUD.setFear(amount: number)
	local t = 1 - math.clamp(amount, 0, 1) * 0.9
	for _, edge in vignette:GetChildren() do
		if edge:IsA("Frame") then
			edge.BackgroundTransparency = t
		end
	end
end

function HUD.notify(text: string, style: string?)
	messageToken += 1
	local token = messageToken
	if messageTween then
		messageTween:Cancel()
		messageTween = nil
	end
	messageLabel.Text = text
	messageLabel.TextColor3 = if style == "scare"
		then Color3.fromRGB(255, 90, 90)
		elseif style == "warn" then Color3.fromRGB(255, 210, 120)
		else Color3.fromRGB(235, 235, 240)
	messageLabel.TextTransparency = 0
	messageLabel.TextStrokeTransparency = 0.4
	task.delay(4.5, function()
		if token == messageToken then
			local info = TweenInfo.new(0.8)
			messageTween = TweenService:Create(messageLabel, info, { TextTransparency = 1, TextStrokeTransparency = 1 })
			messageTween:Play()
		end
	end)
end

-- BUILD --------------------------------------------------------------------

local function build()
	gui = make("ScreenGui", {
		Name = "Flat404HUD",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, player:WaitForChild("PlayerGui"))

	-- Fear vignette: four dark-red edges that fade toward the centre.
	vignette = make("Frame", {
		Name = "Vignette",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 1,
	}, gui)
	local edges = {
		{ size = UDim2.fromScale(1, 0.35), pos = UDim2.fromScale(0, 0), rot = 90 },
		{ size = UDim2.fromScale(1, 0.35), pos = UDim2.fromScale(0, 0.65), rot = -90 },
		{ size = UDim2.fromScale(0.3, 1), pos = UDim2.fromScale(0, 0), rot = 0 },
		{ size = UDim2.fromScale(0.3, 1), pos = UDim2.fromScale(0.7, 0), rot = 180 },
	}
	for _, e in edges do
		local edge = make("Frame", {
			Size = e.size,
			Position = e.pos,
			BackgroundColor3 = Color3.fromRGB(50, 0, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
		}, vignette)
		make("UIGradient", {
			Rotation = e.rot,
			Transparency = NumberSequence.new(0, 1),
		}, edge)
	end

	-- Position the panels in the core UI safe area while the overlays fill the HUD.
	local panelArea: Frame = make("Frame", {
		Name = "PanelArea",
		BackgroundTransparency = 1,
	}, gui)

	-- Clock (top right)
	local clockBox = make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		BackgroundColor3 = Color3.fromRGB(10, 10, 14),
		BackgroundTransparency = 0.35,
	}, panelArea)
	corner(clockBox, 8)
	clockLabel = make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		Font = Enum.Font.SpecialElite,
		TextSize = 30,
		TextColor3 = Color3.fromRGB(240, 240, 245),
		Text = "8:45 PM",
	}, clockBox)
	tapeLabel = make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.fromOffset(0, 40),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = Color3.fromRGB(200, 80, 80),
		Text = "TAPE 1 - HER EVENING",
	}, clockBox)

	-- Reduce flashes toggle (under the clock). Parented to the ScreenGui itself, above the title
	-- screen, so it can be changed before a night starts; layoutPanels() places it.
	flashButton = make("TextButton", {
		Name = "ReduceFlashesToggle",
		AnchorPoint = Vector2.new(1, 0),
		BackgroundColor3 = Color3.fromRGB(10, 10, 14),
		BackgroundTransparency = 0.35,
		AutoButtonColor = true,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = Color3.fromRGB(235, 235, 240),
		Text = "Reduce flashes: OFF",
		ZIndex = 10,
	}, gui)
	corner(flashButton, 8)
	lobbyButton = make("TextButton", {
		Name = "LobbyButton",
		AnchorPoint = Vector2.new(1, 0),
		BackgroundColor3 = Color3.fromRGB(10, 10, 14),
		BackgroundTransparency = 0.35,
		AutoButtonColor = true,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = Color3.fromRGB(235, 235, 240),
		Text = "LOBBY",
		ZIndex = 10,
	}, gui)
	corner(lobbyButton, 8)

	-- Objectives (top left)
	local objBox = make("Frame", {
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Color3.fromRGB(10, 10, 14),
		BackgroundTransparency = 0.35,
	}, panelArea)
	corner(objBox, 8)
	make("UIPadding", {
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 4),
	}, objBox)
	make("UIListLayout", {
		Padding = UDim.new(0, 2),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, objBox)
	make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 22),
		LayoutOrder = 1,
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBlack,
		TextSize = 14,
		TextColor3 = Color3.fromRGB(200, 80, 80),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "OBJECTIVES",
	}, objBox)
	objectiveLabel = make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 112),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 2,
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		TextSize = 14,
		TextColor3 = Color3.fromRGB(230, 230, 235),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		Text = "",
	}, objBox)
	itemsLabel = make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 20),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 3,
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = Color3.fromRGB(235, 200, 110),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		Text = "",
	}, objBox)

	-- Battery + stamina (bottom left)
	local bars = make("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.fromRGB(10, 10, 14),
		BackgroundTransparency = 0.35,
	}, panelArea)
	corner(bars, 8)
	batteryText = make("TextLabel", {
		Size = UDim2.new(1, -20, 0, 16),
		Position = UDim2.fromOffset(10, 6),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = Color3.fromRGB(230, 230, 235),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "PHONE 100%",
	}, bars)
	local batteryBack = make("Frame", {
		Size = UDim2.new(1, -20, 0, 8),
		Position = UDim2.fromOffset(10, 24),
		BackgroundColor3 = Color3.fromRGB(45, 45, 52),
		BorderSizePixel = 0,
	}, bars)
	batteryFill = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(120, 215, 140),
		BorderSizePixel = 0,
	}, batteryBack)
	local staminaBack = make("Frame", {
		Size = UDim2.new(1, -20, 0, 5),
		Position = UDim2.fromOffset(10, 42),
		BackgroundColor3 = Color3.fromRGB(45, 45, 52),
		BorderSizePixel = 0,
	}, bars)
	staminaFill = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(140, 170, 235),
		BorderSizePixel = 0,
	}, staminaBack)

	-- Controls hint (bottom right)
	local controlsHint: TextLabel = make("TextLabel", {
		AnchorPoint = Vector2.new(1, 1),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		TextSize = 14,
		TextColor3 = Color3.fromRGB(170, 170, 180),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextWrapped = true,
		Text = "",
	}, panelArea)

	-- Centre message
	messageLabel = make("TextLabel", {
		Size = UDim2.new(0.7, 0, 0, 60),
		Position = UDim2.new(0.15, 0, 0.68, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 20,
		TextWrapped = true,
		TextColor3 = Color3.fromRGB(235, 235, 240),
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
		Text = "",
		ZIndex = 5,
	}, gui)

	-- Big title screen (intermission / end of night)
	titleBackdrop = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.25,
		Visible = false,
		ZIndex = 8,
	}, gui)
	titleLabel = make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 110),
		Position = UDim2.fromScale(0, 0.3),
		BackgroundTransparency = 1,
		Font = Enum.Font.Creepster,
		TextSize = 96,
		TextColor3 = Color3.fromRGB(200, 20, 20),
		Text = "",
		ZIndex = 9,
	}, titleBackdrop)
	subtitleLabel = make("TextLabel", {
		Size = UDim2.new(0.8, 0, 0, 120),
		Position = UDim2.new(0.1, 0, 0.3, 120),
		BackgroundTransparency = 1,
		Font = Enum.Font.SpecialElite,
		TextSize = 24,
		TextWrapped = true,
		TextColor3 = Color3.fromRGB(230, 230, 230),
		Text = "",
		ZIndex = 9,
	}, titleBackdrop)

	make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.new(0.8, 0, 0, 30),
		Position = UDim2.new(0.5, 0, 1, -24),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 16,
		TextWrapped = true,
		TextColor3 = Color3.fromRGB(200, 200, 205),
		Text = "Sensitive to flashing light? Turn on \"Reduce flashes\" at the top right.",
		ZIndex = 9,
	}, titleBackdrop)

	-- Taken overlay: a banner only, the pour minigame (Pour.luau) needs the screen
	downedOverlay = make("Frame", {
		Size = UDim2.new(1, 0, 0, 70),
		Position = UDim2.fromScale(0, 0.12),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 6,
	}, gui)
	make("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = Enum.Font.SpecialElite,
		TextSize = 24,
		TextColor3 = Color3.fromRGB(235, 235, 235),
		Text = "You are inside the tape.\nA friend can REWIND you at the Hall TV.",
		ZIndex = 7,
	}, downedOverlay)

	-- Hiding overlay
	hiddenOverlay = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.3,
		Visible = false,
		ZIndex = 6,
	}, gui)
	make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 60),
		Position = UDim2.fromScale(0, 0.8),
		BackgroundTransparency = 1,
		Font = Enum.Font.SpecialElite,
		TextSize = 22,
		TextColor3 = Color3.fromRGB(210, 210, 215),
		Text = "Hiding. If her hand comes in, HOLD YOUR BREATH.\nPress E to come out.",
		ZIndex = 7,
	}, hiddenOverlay)

	local function layoutPanels()
		-- Both rectangles share an origin, so subtracting them accounts for device insets once.
		local hudRect = GuiService:GetInsetArea(gui.ScreenInsets)
		local safeRect = GuiService:GetInsetArea(Enum.ScreenInsets.CoreUISafeInsets)
		local topLeft = safeRect.Min - hudRect.Min
		local width = math.max(0, safeRect.Width - 2 * PANEL_MARGIN)
		local height = math.max(0, safeRect.Height - PANEL_GAP - PANEL_MARGIN)
		panelArea.Position = UDim2.fromOffset(topLeft.X + PANEL_MARGIN, topLeft.Y + PANEL_GAP)
		panelArea.Size = UDim2.fromOffset(width, height)

		local clockWidth = if width >= OBJECTIVES_WIDTH + CLOCK_WIDTH + PANEL_GAP
			then CLOCK_WIDTH
			else COMPACT_CLOCK_WIDTH
		local stacked = width < MIN_SIDE_BY_SIDE_OBJECTIVES_WIDTH + clockWidth + PANEL_GAP
		local objectivesWidth = if stacked then width else width - clockWidth - PANEL_GAP
		clockBox.Size = UDim2.fromOffset(math.min(clockWidth, width), CLOCK_HEIGHT)
		local toggleTop = CLOCK_HEIGHT + PANEL_GAP
		flashButton.Size = UDim2.fromOffset(math.min(clockWidth, width), TOGGLE_HEIGHT)
		flashButton.Position = UDim2.fromOffset(topLeft.X + PANEL_MARGIN + width, topLeft.Y + PANEL_GAP + toggleTop)
		local lobbyTop = toggleTop + TOGGLE_HEIGHT + PANEL_GAP
		lobbyButton.Size = UDim2.fromOffset(math.min(clockWidth, width), TOGGLE_HEIGHT)
		lobbyButton.Position = UDim2.fromOffset(topLeft.X + PANEL_MARGIN + width, topLeft.Y + PANEL_GAP + lobbyTop)
		objBox.Size = UDim2.fromOffset(math.min(OBJECTIVES_WIDTH, objectivesWidth), 0)
		objBox.Position = UDim2.fromOffset(0, if stacked then lobbyTop + TOGGLE_HEIGHT + PANEL_GAP else 0)

		bars.Size = UDim2.fromOffset(math.min(BARS_WIDTH, width), BARS_HEIGHT)
		local hintColumnWidth = width - BARS_WIDTH - PANEL_GAP
		local hintsBesideBars = hintColumnWidth >= MIN_HINT_COLUMN_WIDTH
		local hintWidth = if hintsBesideBars then hintColumnWidth else width
		controlsHint.Size = UDim2.fromOffset(math.min(HINT_WIDTH, hintWidth), 20)
		controlsHint.Position = UDim2.new(1, 0, 1, if hintsBesideBars then 6 else -BARS_HEIGHT - PANEL_GAP)
	end

	local function updateControlsHint(inputType: Enum.UserInputType)
		local inputName = inputType.Name
		if inputType == Enum.UserInputType.Touch then
			controlsHint.Visible = false
		elseif string.sub(inputName, 1, 7) == "Gamepad"
			or (UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled and not UserInputService.TouchEnabled)
		then
			controlsHint.Text = string.format(
				"%s torch   %s phone camera   %s run   %s interact   %s hold breath",
				gamepadButtonName(Enum.KeyCode.ButtonY),
				gamepadButtonName(Enum.KeyCode.ButtonL2),
				gamepadButtonName(Enum.KeyCode.ButtonL3),
				gamepadButtonName(Enum.KeyCode.ButtonX),
				gamepadButtonName(Enum.KeyCode.ButtonA)
			)
			controlsHint.Visible = true
		else
			controlsHint.Text = "F torch   C phone camera   Shift run   E interact   Space hold breath"
			controlsHint.Visible = UserInputService.KeyboardEnabled or not UserInputService.TouchEnabled
				or string.sub(inputName, 1, 5) == "Mouse"
		end
	end

	local viewportConnection: RBXScriptConnection? = nil
	local function watchCamera()
		if viewportConnection then
			viewportConnection:Disconnect()
			viewportConnection = nil
		end
		local camera = workspace.CurrentCamera
		if camera then
			viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(layoutPanels)
		end
		layoutPanels()
	end

	local cameraConnection = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera)
	local insetConnection = GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(layoutPanels)
	local inputConnection = UserInputService.LastInputTypeChanged:Connect(updateControlsHint)
	gui.Destroying:Once(function()
		cameraConnection:Disconnect()
		insetConnection:Disconnect()
		inputConnection:Disconnect()
		if viewportConnection then
			viewportConnection:Disconnect()
		end
	end)
	watchCamera()
	updateControlsHint(UserInputService:GetLastInputType())
end

-- REACT TO STATE -------------------------------------------------------------

local function refreshAll()
	if not clockOverride then
		clockLabel.Text = HUD.formatClock(gameState:GetAttribute("Clock") or 0)
	end
	local tape = gameState:GetAttribute("Tape") or 1
	local names = { "HER EVENING", "THE NEIGHBOURS", "LAST TAPE" }
	tapeLabel.Text = "TAPE " .. tape .. " - " .. (names[tape] or "")
	objectiveLabel.Text = gameState:GetAttribute("Objective") or ""
	local items = gameState:GetAttribute("Items") or ""
	itemsLabel.Text = if items ~= "" then "TEAM ITEMS: " .. items else ""
	local phase = gameState:GetAttribute("Phase")
	local title = gameState:GetAttribute("Title") or ""
	titleBackdrop.Visible = title ~= "" and phase ~= "Playing"
	titleLabel.Text = title
	subtitleLabel.Text = gameState:GetAttribute("Subtitle") or ""
	downedOverlay.Visible = player:GetAttribute("Downed") == true and phase == "Playing"
	hiddenOverlay.Visible = player:GetAttribute("Hidden") == true
	flashButton.Text = if player:GetAttribute("ReduceFlashes") == true then "Reduce flashes: ON" else "Reduce flashes: OFF"
end

function HUD.init()
	build()
	gameState.AttributeChanged:Connect(refreshAll)
	player.AttributeChanged:Connect(refreshAll)
	refreshAll()

	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	remotes:WaitForChild("Notify").OnClientEvent:Connect(function(text, style)
		HUD.notify(text, style)
	end)
	local setSetting = remotes:WaitForChild("SetSetting") :: RemoteEvent
	flashButton.Activated:Connect(function()
		-- the server checks it and sets the attribute; refreshAll() updates the text
		setSetting:FireServer("ReduceFlashes", player:GetAttribute("ReduceFlashes") ~= true)
	end)
	-- the first tap asks, a second tap within 3 seconds leaves
	local backToLobby = remotes:WaitForChild("BackToLobby") :: RemoteEvent
	local armedUntil = 0
	lobbyButton.Activated:Connect(function()
		local now = os.clock()
		if now < armedUntil then
			armedUntil = 0
			lobbyButton.Text = "LOBBY"
			backToLobby:FireServer()
			return
		end
		armedUntil = now + 3
		lobbyButton.Text = "Tap again to leave"
		task.delay(3, function()
			if os.clock() >= armedUntil then
				lobbyButton.Text = "LOBBY"
			end
		end)
	end)
end

return HUD
