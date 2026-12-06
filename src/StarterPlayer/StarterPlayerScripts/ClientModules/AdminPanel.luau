-- AdminPanel: developer testing UI (client-side).
-- Only builds if the server sets player attribute "IsAdmin" = true.
-- Toggle with F2 or the small "ADMIN" button at the top-left.

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local gameState = ReplicatedStorage:WaitForChild("GameState")
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local adminRemote = remotes:WaitForChild("AdminCommand") :: RemoteEvent

local AdminPanel = {}

local initialized = false
local built = false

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

local function formatClock(minutes: number): string
	local h24 = math.floor(minutes / 60) % 24
	local m = minutes % 60
	local suffix = if h24 >= 12 then "PM" else "AM"
	local h12 = h24 % 12
	if h12 == 0 then
		h12 = 12
	end
	return string.format("%d:%02d %s", h12, m, suffix)
end

local function getGhostState(): string
	local tagged = CollectionService:GetTagged("Ghost")
	local ghost = tagged[1]
	if not ghost then
		return "None"
	end
	local state = ghost:GetAttribute("BrainState")
	return if typeof(state) == "string" and state ~= "" then state else "Unknown"
end

local function collectTeleportSpots(): { { label: string, marker: string } }
	local choices: { { label: string, marker: string } } = {}
	local map = workspace:WaitForChild("Map", 10)
	local markers = map and map:WaitForChild("Markers", 10)
	if not markers then
		return choices
	end
	if markers:FindFirstChild("Spawn_Hall") then
		table.insert(choices, { label = "Spawn_Hall", marker = "Spawn_Hall" })
	end
	local hideChoices: { { label: string, marker: string } } = {}
	for _, child in markers:GetChildren() do
		if child:IsA("BasePart") and string.sub(child.Name, 1, 5) == "Hide_" then
			local spotName = string.sub(child.Name, 6)
			local exitName = "HideExit_" .. spotName
			if markers:FindFirstChild(exitName) then
				table.insert(hideChoices, { label = spotName, marker = exitName })
			end
		end
	end
	table.sort(hideChoices, function(a, b)
		return a.label < b.label
	end)
	for _, item in hideChoices do
		table.insert(choices, item)
	end
	return choices
end

local function build()
	if built then
		return
	end
	built = true

	local playerGui = player:WaitForChild("PlayerGui")
	local gui: ScreenGui = make("ScreenGui", {
		Name = "Flat404Admin",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 50,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)

	-- Small top-left toggle button under the objectives HUD (works on mobile too).
	local toggleButton: TextButton = make("TextButton", {
		Name = "AdminToggleButton",
		Size = UDim2.fromOffset(84, 34),
		BackgroundColor3 = Color3.fromRGB(20, 22, 30),
		BackgroundTransparency = 0.2,
		AutoButtonColor = true,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextColor3 = Color3.fromRGB(240, 200, 120),
		Text = "ADMIN",
		ZIndex = 10,
	}, gui)
	corner(toggleButton, 8)
	make("UIStroke", {
		Color = Color3.fromRGB(160, 115, 55),
		Thickness = 1,
	}, toggleButton)

	-- Main panel frame (starts closed).
	local panel: Frame = make("Frame", {
		Name = "AdminFrame",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(350, 480),
		BackgroundColor3 = Color3.fromRGB(14, 15, 20),
		BackgroundTransparency = 0.12,
		Visible = false,
		ZIndex = 20,
	}, gui)
	corner(panel, 10)
	make("UIStroke", {
		Color = Color3.fromRGB(80, 84, 102),
		Thickness = 1.5,
	}, panel)

	-- Invisible modal button inside the panel so the mouse unlocks in first person while open.
	make("TextButton", {
		Name = "ModalUnlock",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		Active = false,
		Selectable = false,
		Modal = true,
		ZIndex = 20,
	}, panel)

	-- Header
	local header: Frame = make("Frame", {
		Size = UDim2.new(1, -20, 0, 34),
		Position = UDim2.fromOffset(10, 8),
		BackgroundTransparency = 1,
		ZIndex = 22,
	}, panel)
	make("TextLabel", {
		Size = UDim2.new(1, -40, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.SpecialElite,
		TextSize = 20,
		TextColor3 = Color3.fromRGB(240, 205, 130),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "ADMIN (testing)",
		ZIndex = 22,
	}, header)
	local closeButton: TextButton = make("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(32, 30),
		BackgroundColor3 = Color3.fromRGB(48, 30, 34),
		AutoButtonColor = true,
		Modal = true,
		Font = Enum.Font.GothamMedium,
		TextSize = 15,
		TextColor3 = Color3.fromRGB(240, 220, 220),
		Text = "X",
		ZIndex = 22,
	}, header)
	corner(closeButton, 6)

	-- Live status line
	local statusLabel: TextLabel = make("TextLabel", {
		Size = UDim2.new(1, -20, 0, 22),
		Position = UDim2.fromOffset(10, 44),
		BackgroundColor3 = Color3.fromRGB(24, 26, 34),
		BackgroundTransparency = 0.25,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		TextColor3 = Color3.fromRGB(210, 220, 235),
		Text = "",
		ZIndex = 22,
	}, panel)
	corner(statusLabel, 6)

	-- Scrollable button list
	local scroll: ScrollingFrame = make("ScrollingFrame", {
		Size = UDim2.new(1, -20, 1, -80),
		Position = UDim2.fromOffset(10, 72),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ZIndex = 22,
	}, panel)
	make("UIPadding", {
		PaddingRight = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 6),
	}, scroll)
	make("UIListLayout", {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, scroll)

	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end

	local function addHeader(title: string)
		make("TextLabel", {
			Size = UDim2.new(1, 0, 0, 20),
			LayoutOrder = nextOrder(),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			TextSize = 12,
			TextColor3 = Color3.fromRGB(190, 120, 110),
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = title,
			ZIndex = 22,
		}, scroll)
	end

	local function addButton(label: string, onClick: (TextButton) -> ()): TextButton
		local btn: TextButton = make("TextButton", {
			Size = UDim2.new(1, 0, 0, 32),
			LayoutOrder = nextOrder(),
			BackgroundColor3 = Color3.fromRGB(34, 37, 48),
			AutoButtonColor = true,
			Font = Enum.Font.GothamMedium,
			TextSize = 14,
			TextColor3 = Color3.fromRGB(235, 238, 245),
			Text = label,
			ZIndex = 22,
		}, scroll)
		corner(btn, 6)
		btn.Activated:Connect(function()
			onClick(btn)
		end)
		return btn
	end

	local function fire(cmd: string, arg: any?)
		adminRemote:FireServer(cmd, arg)
	end

	-- TIME
	addHeader("TIME")
	addButton("+10 min", function()
		fire("addMinutes", 10)
	end)
	addButton("+30 min", function()
		fire("addMinutes", 30)
	end)
	addButton("+60 min", function()
		fire("addMinutes", 60)
	end)
	addButton("Skip TV serial", function()
		fire("skipTV")
	end)

	-- GHOST
	addHeader("GHOST")
	addButton("Come to me", function()
		fire("ghostToMe")
	end)
	addButton("Search my spot now", function()
		fire("ghostSearchNow")
	end)
	addButton("Send her away", function()
		fire("ghostAway")
	end)
	addButton("She's coming (hunt moment)", function()
		fire("huntNow")
	end)
	local freezeButton = addButton("Freeze ghost: OFF", function()
		local current = gameState:GetAttribute("DebugGhostFrozen") == true
		fire("ghostFreeze", not current)
	end)
	local godButton = addButton("God mode: OFF", function()
		local current = player:GetAttribute("AdminGod") == true
		fire("godMode", not current)
	end)

	-- SCARES (the small world scares, on you, right now)
	addHeader("SCARES")
	for _, kind in { "Door", "Footprints", "Anklets", "Mirror", "Whisper", "Peek" } do
		addButton(kind, function()
			fire("scareNow", kind)
		end)
	end

	-- TEAM
	addHeader("TEAM")
	addButton("Give lamp items", function()
		fire("giveItems")
	end)
	addButton("Finish all routines", function()
		fire("completeRoutines")
	end)

	-- ME
	addHeader("ME")
	addButton("Kill me", function()
		fire("kill")
	end)
	addButton("Revive me", function()
		fire("revive")
	end)

	-- TELEPORT
	addHeader("TELEPORT")
	for _, spot in collectTeleportSpots() do
		addButton(spot.label, function()
			fire("teleport", spot.marker)
		end)
	end

	-- NIGHT
	addHeader("NIGHT")
	addButton("Win night", function()
		fire("win")
	end)
	addButton("Lose night", function()
		fire("lose")
	end)

	local function refreshToggles()
		local frozen = gameState:GetAttribute("DebugGhostFrozen") == true
		freezeButton.Text = if frozen then "Freeze ghost: ON" else "Freeze ghost: OFF"
		freezeButton.BackgroundColor3 = if frozen then Color3.fromRGB(52, 74, 58) else Color3.fromRGB(34, 37, 48)

		local god = player:GetAttribute("AdminGod") == true
		godButton.Text = if god then "God mode: ON" else "God mode: OFF"
		godButton.BackgroundColor3 = if god then Color3.fromRGB(52, 74, 58) else Color3.fromRGB(34, 37, 48)
	end

	local function refreshStatus()
		local clock = gameState:GetAttribute("Clock")
		local clockText = if typeof(clock) == "number" then formatClock(clock) else "--:--"
		local brain = getGhostState()
		local hiddenText = if player:GetAttribute("Hidden") == true then "Yes" else "No"
		local downedText = if player:GetAttribute("Downed") == true then "Yes" else "No"
		statusLabel.Text = string.format("%s  |  Ghost: %s  |  Hidden: %s  Downed: %s", clockText, brain, hiddenText, downedText)
	end

	local function layout()
		local hudRect = GuiService:GetInsetArea(gui.ScreenInsets)
		local safeRect = GuiService:GetInsetArea(Enum.ScreenInsets.CoreUISafeInsets)
		local topLeft = safeRect.Min - hudRect.Min
		-- Place below the top-left HUD area, but stay above the bottom-left bars on short screens.
		local maxY = math.max(topLeft.Y + 8, safeRect.Max.Y - hudRect.Min.Y - 122)
		local toggleY = math.min(topLeft.Y + 216, maxY)
		toggleButton.Position = UDim2.fromOffset(topLeft.X + 20, toggleY)

		local camera = workspace.CurrentCamera
		local viewport = if camera then camera.ViewportSize else Vector2.new(1280, 720)
		local panelW = math.min(350, math.max(260, viewport.X - 24))
		local panelH = math.min(480, math.max(240, viewport.Y - 40))
		panel.Size = UDim2.fromOffset(panelW, panelH)
	end

	local function setOpen(open: boolean)
		panel.Visible = open
		toggleButton.Text = if open then "ADMIN *" else "ADMIN"
		if open then
			refreshToggles()
			refreshStatus()
		end
	end

	toggleButton.Activated:Connect(function()
		setOpen(not panel.Visible)
	end)
	closeButton.Activated:Connect(function()
		setOpen(false)
	end)

	local conns: { RBXScriptConnection } = {}
	table.insert(conns, UserInputService.InputBegan:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.F2 and UserInputService:GetFocusedTextBox() == nil then
			setOpen(not panel.Visible)
		end
	end))
	table.insert(conns, gameState:GetAttributeChangedSignal("DebugGhostFrozen"):Connect(refreshToggles))
	table.insert(conns, player:GetAttributeChangedSignal("AdminGod"):Connect(refreshToggles))
	table.insert(conns, gameState:GetAttributeChangedSignal("Clock"):Connect(refreshStatus))
	table.insert(conns, player:GetAttributeChangedSignal("Hidden"):Connect(refreshStatus))
	table.insert(conns, player:GetAttributeChangedSignal("Downed"):Connect(refreshStatus))
	table.insert(conns, GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(layout))

	local viewportConn: RBXScriptConnection? = nil
	local function watchCamera()
		if viewportConn then
			viewportConn:Disconnect()
			viewportConn = nil
		end
		local camera = workspace.CurrentCamera
		if camera then
			viewportConn = camera:GetPropertyChangedSignal("ViewportSize"):Connect(layout)
		end
		layout()
	end
	table.insert(conns, workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera))
	watchCamera()

	-- Keep the ghost BrainState fresh while the panel is visible.
	task.spawn(function()
		while gui.Parent do
			if panel.Visible then
				refreshStatus()
			end
			task.wait(0.25)
		end
	end)

	gui.Destroying:Once(function()
		for _, conn in conns do
			conn:Disconnect()
		end
		table.clear(conns)
		if viewportConn then
			viewportConn:Disconnect()
		end
	end)

	refreshToggles()
	refreshStatus()
end

function AdminPanel.init()
	if initialized then
		return
	end
	initialized = true

	if player:GetAttribute("IsAdmin") == true then
		build()
		return
	end
	local conn: RBXScriptConnection
	conn = player:GetAttributeChangedSignal("IsAdmin"):Connect(function()
		if player:GetAttribute("IsAdmin") == true then
			conn:Disconnect()
			build()
		end
	end)
end

return AdminPanel
