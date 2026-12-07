-- LobbyUI: the lobby screen (lobby servers only; ClientMain starts it when ServerMode is "Lobby").
--   PLAY (bottom middle) or the lift's "Call the lift" prompt opens the panel:
--     home    CREATE ROOM / JOIN WITH CODE, and the open public rooms in this lobby
--     create  private (join by code) or public (listed here), 1-4 players; on a computer, what happens next
--     join    type a friend's code
--     room    the code, who is in, START (host) / LEAVE; the host can switch private/public, change
--             the size and remove someone
-- Everything goes through ReplicatedStorage.LobbyRemotes (Lobby.luau checks every request); the
-- server sends this player's view (their room and the public rooms) after every change.
-- Two layouts of the same panel: the computer one (640 x 500, one column) and the phone one (720 x 300,
-- landscape, two columns, nearly the whole screen). The phone one is used when the computer one would
-- shrink below Config.Lobby.PhoneLayoutBelowScale, which is every landscape phone. `adapt` gives each
-- element its two sets of sizes; applyLayout switches between them when the screen changes.
-- Mobile first: buttons at least 44 tall after scaling on a phone, small notes about 18 px or more.
-- Look (the HUD's and the morning report's): black, no rounded boxes, a typewriter title, handwriting
-- for small notes, thin rules; red filled square buttons for the main action, dark ones with a thin
-- cream edge for the rest.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local cfg = Config.Lobby

local player = Players.LocalPlayer

local LobbyUI = {}

-- colours
local INK = Color3.fromRGB(8, 8, 10)
local PANEL = Color3.fromRGB(6, 6, 8)
local CARD = Color3.fromRGB(16, 16, 20)
local RED = Color3.fromRGB(150, 24, 20)
local CREAM = Color3.fromRGB(240, 232, 214)
local WHITE = Color3.fromRGB(242, 240, 236)
local DIM = Color3.fromRGB(160, 154, 146)
local GOLD = Color3.fromRGB(236, 190, 90)
local TYPE_FONT = Enum.Font.SpecialElite -- typewriter: titles and headings
local HAND_FONT = Enum.Font.Kalam -- handwriting: small notes

local PANEL_W, PANEL_H = 640, 500 -- the computer panel
local PHONE_W, PHONE_H = 720, 300 -- the phone panel

local request: RemoteFunction
local gui: ScreenGui
local panel: Frame
local pages: { [string]: Frame } = {}
local playButton: TextButton
local toast: TextLabel -- messages while the panel is shut (above PLAY)
local partyBox: Frame -- public rooms open in this lobby, bottom right, one tap to join (panel shut)
local partyList: Frame
local panelToast: TextLabel -- messages while the panel is open (over its header)
local cover: Frame -- the "going up" screen while teleporting
local titleFrame: Frame

local view: any = { room = nil, rooms = {} }
local page = "home"
local busy = false
local createPrivate = true
local createMax = cfg.MaxRoomSize
local calledLift: number? = nil -- the lift whose button opened the panel: a room made now takes that lift
local toastToken = 0
local refresh: () -> () -- set in build()

local compact = false -- the phone layout is on
type Layout = { inst: Instance, wide: { [string]: any }, phone: { [string]: any } }
local layouts: { Layout } = {}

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

-- Gives `inst` one set of properties for the computer panel and one for the phone panel.
local function adapt(inst: Instance, wide: { [string]: any }, phone: { [string]: any })
	table.insert(layouts, { inst = inst, wide = wide, phone = phone })
	for key, value in (if compact then phone else wide) do
		(inst :: any)[key] = value
	end
end

local function corner(parent: Instance, radius: number)
	make("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
end

local function stroke(parent: Instance, color: Color3, thickness: number, transparency: number?)
	make("UIStroke", {
		Color = color,
		Thickness = thickness,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

local function label(props: { [string]: any }, parent: Instance): TextLabel
	local defaults = {
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextColor3 = CREAM,
		TextSize = 18,
		TextWrapped = true,
	}
	for k, v in props do
		defaults[k] = v
	end
	return make("TextLabel", defaults, parent)
end

-- A square button: RED = the main action (filled), CARD = the rest (dark, thin cream edge).
local function button(text: string, color: Color3, size: UDim2, parent: Instance, textSize: number?): TextButton
	local b = make("TextButton", {
		Size = size,
		BackgroundColor3 = color,
		BackgroundTransparency = if color == RED then 0.05 else 0.1,
		AutoButtonColor = true,
		Font = Enum.Font.GothamBold,
		Text = text,
		TextSize = textSize or 22,
		TextColor3 = WHITE,
		TextWrapped = true,
	}, parent)
	corner(b, 3)
	if color == RED then
		stroke(b, Color3.fromRGB(255, 200, 190), 1, 0.55)
	else
		stroke(b, CREAM, 1.5, 0.45)
	end
	return b
end

-- Button text with a small handwritten second line (the button needs RichText = true).
local function twoLines(main: string, note: string): string
	local size = if compact then 25 else 26
	return main .. '\n<font face="Kalam" size="' .. size .. '" color="#DCD4C4">' .. note .. "</font>"
end

-- A thin rule that fades out to the right (under a heading).
local function rule(parent: Instance, position: UDim2, width: UDim): Frame
	local r = make("Frame", {
		Name = "Rule",
		Position = position,
		Size = UDim2.new(width, UDim.new(0, 1)),
		BackgroundColor3 = CREAM,
		BorderSizePixel = 0,
	}, parent)
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.3),
			NumberSequenceKeypoint.new(0.7, 0.6),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, r)
	return r
end

local function showToast(text: string, style: string?)
	toastToken += 1
	local token = toastToken
	-- with the panel open the message takes the header's place (it used to land on the page's own
	-- buttons and boxes); with the panel shut it floats above PLAY
	local target = if panel.Visible then panelToast else toast
	local other = if target == toast then panelToast else toast
	other.Visible = false
	target.Text = text
	target.TextColor3 = if style == "warn" then GOLD else WHITE
	target.Visible = true
	target.TextTransparency = 0
	target.BackgroundTransparency = if target == toast then 0.3 else 0
	task.delay(3.5, function()
		if token == toastToken then
			local info = TweenInfo.new(0.6)
			TweenService:Create(target, info, { TextTransparency = 1, BackgroundTransparency = 1 }):Play()
		end
	end)
end

-- Ask the server; shows its answer. Returns ok.
local function ask(action: string, arg: any?): boolean
	if busy then
		return false
	end
	busy = true
	local ok, result, message = pcall(function()
		return request:InvokeServer(action, arg)
	end)
	busy = false
	if not ok then
		showToast("No answer from the server. Try again.", "warn")
		return false
	end
	if message then
		showToast(message, if result then "info" else "warn")
	end
	return result == true
end

local function setPage(name: string)
	page = name
	for key, frame in pages do
		frame.Visible = key == name
	end
end

local function openPanel()
	panel.Visible = true
	playButton.Visible = false -- the panel covers it on small screens
	titleFrame.Visible = not compact -- the phone panel fills the screen; a sliver of title looks broken
	setPage(if view.room then "room" else "home")
	refresh()
end

local function closePanel()
	panel.Visible = false
	playButton.Visible = true
	titleFrame.Visible = true
	panelToast.Visible = false
	calledLift = nil
	refresh() -- the open parties corner comes back
end

-- BUILD -----------------------------------------------------------------------------

local function scaleWith(target: GuiObject, compute: (Vector2) -> number)
	local scale = make("UIScale", {}, target)
	local function update()
		local camera = workspace.CurrentCamera
		if camera then
			scale.Scale = compute(camera.ViewportSize)
		end
	end
	update()
	local conn: RBXScriptConnection? = nil
	local function watch()
		if conn then
			conn:Disconnect()
		end
		local camera = workspace.CurrentCamera
		if camera then
			conn = camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
		end
		update()
	end
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watch)
	watch()
end

local function pageFrame(name: string): Frame
	local f = make("Frame", {
		Name = name,
		BackgroundTransparency = 1,
		Visible = false,
	}, panel)
	-- computer: 600 x 424 under the header; phone: 688 x 238
	adapt(f, {
		Size = UDim2.new(1, -40, 1, -76),
		Position = UDim2.fromOffset(20, 64),
	}, {
		Size = UDim2.new(1, -32, 1, -62),
		Position = UDim2.fromOffset(16, 54),
	})
	pages[name] = f
	return f
end

-- A caption and [-] value [+] in one row. Returns the row (to place, show or hide) and the value.
local function stepper(parent: Instance, caption: string, onChange: (number) -> ()): (Frame, TextLabel)
	local row = make("Frame", { Name = "Stepper", BackgroundTransparency = 1 }, parent)
	local text = label({
		Text = caption,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)
	adapt(text, { Size = UDim2.new(1, -200, 1, 0), TextSize = 24 }, { Size = UDim2.new(1, -156, 1, 0), TextSize = 21 })
	local minus = button("-", CARD, UDim2.fromOffset(56, 48), row, 26)
	adapt(minus, {
		Size = UDim2.new(0, 56, 1, 0),
		Position = UDim2.new(1, -196, 0, 0),
	}, {
		Size = UDim2.new(0, 48, 1, 0),
		Position = UDim2.new(1, -150, 0, 0),
	})
	local value = label({
		Font = Enum.Font.GothamBold,
		TextSize = 28,
		TextColor3 = WHITE,
		Text = "4",
	}, row)
	adapt(value, {
		Size = UDim2.new(0, 72, 1, 0),
		Position = UDim2.new(1, -134, 0, 0),
	}, {
		Size = UDim2.new(0, 54, 1, 0),
		Position = UDim2.new(1, -102, 0, 0),
	})
	local plus = button("+", CARD, UDim2.fromOffset(56, 48), row, 26)
	adapt(plus, {
		Size = UDim2.new(0, 56, 1, 0),
		Position = UDim2.new(1, -56, 0, 0),
	}, {
		Size = UDim2.new(0, 48, 1, 0),
		Position = UDim2.new(1, -48, 0, 0),
	})
	minus.Activated:Connect(function()
		onChange(-1)
	end)
	plus.Activated:Connect(function()
		onChange(1)
	end)
	return row, value
end

-- The two bottom buttons of a page: BACK/LEAVE (left) and the main action (right).
local function bottomPair(back: GuiObject, main: GuiObject)
	adapt(back, {
		Size = UDim2.new(0.38, -8, 0, 72),
		Position = UDim2.new(0, 0, 1, -76),
	}, {
		Size = UDim2.new(0.38, -6, 0, 58),
		Position = UDim2.new(0, 0, 1, -58),
	})
	adapt(main, {
		Size = UDim2.new(0.62, -8, 0, 72),
		Position = UDim2.new(0.38, 8, 1, -76),
	}, {
		Size = UDim2.new(0.62, -6, 0, 58),
		Position = UDim2.new(0.38, 6, 1, -58),
	})
end

local function build()
	local remotes = ReplicatedStorage:WaitForChild("LobbyRemotes")
	request = remotes:WaitForChild("Request") :: RemoteFunction

	gui = make("ScreenGui", {
		Name = "Flat404Lobby",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets, -- clear of the top bar and of a phone's notch
		DisplayOrder = 2, -- over the phone's thumbstick and jump button, so the open panel covers them
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, player:WaitForChild("PlayerGui"))

	-- title (top left): no box, just words on the scene like the HUD
	local title = make("Frame", {
		Name = "Title",
		Position = UDim2.fromOffset(16, 12),
		Size = UDim2.fromOffset(400, 100),
		BackgroundTransparency = 1,
	}, gui)
	label({
		Size = UDim2.new(1, -24, 0, 54),
		Position = UDim2.fromOffset(12, 4),
		Font = TYPE_FONT,
		TextSize = 52,
		TextColor3 = WHITE,
		TextStrokeTransparency = 0.5,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "FLAT 404",
	}, title)
	rule(title, UDim2.fromOffset(12, 62), UDim.new(0, 230))
	label({
		Size = UDim2.new(1, -24, 0, 34),
		Position = UDim2.fromOffset(12, 66),
		Font = HAND_FONT,
		TextSize = 28,
		TextColor3 = DIM,
		TextStrokeTransparency = 0.6,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Harrington Apartment - ground floor",
	}, title)
	scaleWith(title, function(vp)
		return math.clamp(math.min(vp.X / 1300, vp.Y / 720), 0.6, 1.1)
	end)
	titleFrame = title

	-- PLAY (bottom middle)
	playButton = button("PLAY", RED, UDim2.fromOffset(280, 76), gui, 34)
	playButton.AnchorPoint = Vector2.new(0.5, 1)
	playButton.Position = UDim2.new(0.5, 0, 1, -24)
	scaleWith(playButton, function(vp)
		return math.clamp(vp.Y / 640, 0.7, 1.2)
	end)
	playButton.Activated:Connect(function()
		if panel.Visible then
			closePanel()
		else
			openPanel()
		end
	end)

	-- toast (above PLAY)
	toast = label({
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -128),
		Size = UDim2.fromOffset(560, 48),
		BackgroundColor3 = INK,
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 20,
		Text = "",
		Visible = false,
		ZIndex = 20,
	}, gui)
	corner(toast, 3)

	-- open parties (bottom right): asked for by playtesters, who did not find the list inside the
	-- panel. Shown while the panel is shut and you are in no room; on a phone it sits above the
	-- jump button.
	partyBox = make("Frame", {
		Name = "OpenParties",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -16, 1, if game:GetService("UserInputService").TouchEnabled then -150 else -24),
		Size = UDim2.fromOffset(340, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = INK,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	corner(partyBox, 3)
	stroke(partyBox, CREAM, 1, 0.82)
	make("UIPadding", {
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 8),
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 10),
	}, partyBox)
	make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, partyBox)
	label({
		Size = UDim2.new(1, 0, 0, 24),
		Font = TYPE_FONT,
		TextSize = 20,
		TextColor3 = CREAM,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "OPEN PARTIES",
		LayoutOrder = 0,
	}, partyBox)
	partyList = make("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	}, partyBox)
	make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, partyList)
	scaleWith(partyBox, function(vp)
		return math.clamp(math.min(vp.X / 1300, vp.Y / 640), 0.75, 1.1)
	end)
	scaleWith(toast, function(vp)
		return math.clamp(math.min(vp.X / 700, vp.Y / 640), 0.65, 1.2)
	end)

	-- the panel (its size and UIScale are set by applyLayout)
	panel = make("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(PANEL_W, PANEL_H),
		BackgroundColor3 = PANEL,
		BackgroundTransparency = 0.03,
		Active = true, -- a thumb on the panel does not also walk the character
		Visible = false,
		ZIndex = 5,
	}, gui)
	corner(panel, 4)
	stroke(panel, CREAM, 1, 0.82)
	local panelScale = make("UIScale", {}, panel)
	local header = label({
		Font = TYPE_FONT,
		TextSize = 32,
		TextColor3 = WHITE,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = false,
		TextScaled = true,
		Text = "TAKE THE LIFT TO FLOOR 13",
	}, panel)
	adapt(header, {
		Size = UDim2.new(1, -100, 0, 52),
		Position = UDim2.fromOffset(22, 6),
	}, {
		Size = UDim2.new(1, -96, 0, 40),
		Position = UDim2.fromOffset(16, 4),
	})
	local headerSize = make("UITextSizeConstraint", { MinTextSize = 18 }, header)
	adapt(headerSize, { MaxTextSize = 32 }, { MaxTextSize = 30 })
	-- a server message covers the header for a few seconds (solid, so the title does not show through)
	panelToast = label({
		BackgroundColor3 = PANEL,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamMedium,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
		Visible = false,
		ZIndex = 2,
	}, panel)
	make("UITextSizeConstraint", { MinTextSize = 14, MaxTextSize = 22 }, panelToast)
	adapt(panelToast, {
		Size = UDim2.new(1, -100, 0, 52),
		Position = UDim2.fromOffset(22, 6),
	}, {
		Size = UDim2.new(1, -96, 0, 40),
		Position = UDim2.fromOffset(16, 4),
	})
	local headerRule = rule(panel, UDim2.fromOffset(20, 58), UDim.new(1, -40))
	adapt(headerRule, {
		Position = UDim2.fromOffset(20, 58),
		Size = UDim2.new(1, -40, 0, 1),
	}, {
		Position = UDim2.fromOffset(16, 46),
		Size = UDim2.new(1, -32, 0, 1),
	})
	local close = button("X", CARD, UDim2.fromOffset(64, 54), panel, 26)
	adapt(close, {
		Size = UDim2.fromOffset(64, 54),
		Position = UDim2.new(1, -72, 0, 4),
		TextSize = 26,
	}, {
		Size = UDim2.fromOffset(64, 40),
		Position = UDim2.new(1, -72, 0, 3),
		TextSize = 22,
	})
	close.Activated:Connect(closePanel)

	-- HOME -----------------------------------------------------------------------
	-- computer: the two cards side by side, the open rooms under them
	-- phone: the two cards stacked on the left, the open rooms on the right
	local home = pageFrame("home")
	local createCard = button("CREATE ROOM", RED, UDim2.new(0.5, -8, 0, 118), home, 26)
	adapt(createCard, {
		Size = UDim2.new(0.5, -8, 0, 118),
		Position = UDim2.new(0, 0, 0, 0),
		TextSize = 26,
	}, {
		Size = UDim2.new(0.4, -6, 0, 112),
		Position = UDim2.new(0, 0, 0, 0),
		TextSize = 24,
	})
	local createNote = label({
		Font = HAND_FONT,
		TextColor3 = Color3.fromRGB(255, 214, 204),
		Text = "With friends or on your own",
	}, createCard)
	local joinCard = button("JOIN WITH CODE", CARD, UDim2.new(0.5, -8, 0, 118), home, 26)
	adapt(joinCard, {
		Size = UDim2.new(0.5, -8, 0, 118),
		Position = UDim2.new(0.5, 8, 0, 0),
		TextSize = 26,
	}, {
		Size = UDim2.new(0.4, -6, 0, 112),
		Position = UDim2.new(0, 0, 1, -112),
		TextSize = 24,
	})
	local joinNote = label({
		Font = HAND_FONT,
		TextColor3 = DIM,
		Text = "A friend gave you a code?",
	}, joinCard)
	for _, note in { createNote, joinNote } do
		adapt(note, {
			Size = UDim2.new(1, -20, 0, 34),
			Position = UDim2.new(0, 10, 1, -42),
			TextSize = 26,
		}, {
			Size = UDim2.new(1, -12, 0, 30),
			Position = UDim2.new(0, 6, 1, -38),
			TextSize = 24,
		})
	end
	local roomsHeading = label({
		Font = TYPE_FONT,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "OPEN ROOMS IN THIS LOBBY",
	}, home)
	adapt(roomsHeading, {
		Size = UDim2.new(1, 0, 0, 30),
		Position = UDim2.fromOffset(0, 134),
		TextSize = 24,
	}, {
		Size = UDim2.new(0.6, -10, 0, 26),
		Position = UDim2.new(0.4, 10, 0, 0),
		TextSize = 21,
	})
	local list = make("ScrollingFrame", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, home)
	adapt(list, {
		Size = UDim2.new(1, 0, 1, -172),
		Position = UDim2.fromOffset(0, 168),
	}, {
		Size = UDim2.new(0.6, -10, 1, -34),
		Position = UDim2.new(0.4, 10, 0, 34),
	})
	make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	local emptyText = label({
		Size = UDim2.new(1, 0, 0, 56),
		TextColor3 = DIM,
		Font = HAND_FONT,
		Text = "No open rooms right now. Make one!",
	}, list)
	adapt(emptyText, { TextSize = 28 }, { TextSize = 27 })
	createCard.Activated:Connect(function()
		setPage("create")
		refresh()
	end)
	joinCard.Activated:Connect(function()
		setPage("join")
		refresh()
	end)

	-- CREATE -----------------------------------------------------------------------
	local create = pageFrame("create")
	local privBtn = button("", CARD, UDim2.new(0.5, -8, 0, 96), create, 22)
	local pubBtn = button("", CARD, UDim2.new(0.5, -8, 0, 96), create, 22)
	privBtn.RichText = true
	pubBtn.RichText = true
	adapt(privBtn, {
		Size = UDim2.new(0.5, -8, 0, 96),
		Position = UDim2.new(0, 0, 0, 0),
		TextSize = 22,
	}, {
		Size = UDim2.new(0.5, -6, 0, 84),
		Position = UDim2.new(0, 0, 0, 0),
		TextSize = 21,
	})
	adapt(pubBtn, {
		Size = UDim2.new(0.5, -8, 0, 96),
		Position = UDim2.new(0.5, 8, 0, 0),
		TextSize = 22,
	}, {
		Size = UDim2.new(0.5, -6, 0, 84),
		Position = UDim2.new(0.5, 6, 0, 0),
		TextSize = 21,
	})
	local createRow, maxValue = stepper(create, "Players", function(d)
		createMax = math.clamp(createMax + d, 1, cfg.MaxRoomSize)
		refresh()
	end)
	adapt(createRow, {
		Size = UDim2.new(1, 0, 0, 48),
		Position = UDim2.fromOffset(0, 116),
	}, {
		Size = UDim2.new(1, 0, 0, 48),
		Position = UDim2.fromOffset(0, 96),
	})
	-- computer only: what happens after CREATE (refresh fills the steps; the phone panel has no room)
	local nextBox = make("Frame", { Name = "Next", BackgroundTransparency = 1 }, create)
	adapt(nextBox, {
		Visible = true,
		Size = UDim2.new(1, 0, 0, 150),
		Position = UDim2.fromOffset(0, 182),
	}, { Visible = false })
	rule(nextBox, UDim2.fromOffset(0, 0), UDim.new(1, 0))
	label({
		Size = UDim2.new(1, 0, 0, 30),
		Position = UDim2.fromOffset(0, 10),
		Font = TYPE_FONT,
		TextSize = 24,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "WHAT HAPPENS NEXT",
	}, nextBox)
	local nextSteps: { TextLabel } = {}
	for i = 1, 3 do
		local y = 46 + (i - 1) * 34
		label({
			Size = UDim2.fromOffset(30, 32),
			Position = UDim2.fromOffset(2, y),
			Font = TYPE_FONT,
			TextSize = 24,
			TextColor3 = DIM,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = i .. ".",
		}, nextBox)
		table.insert(nextSteps, label({
			Size = UDim2.new(1, -36, 0, 32),
			Position = UDim2.fromOffset(36, y),
			Font = HAND_FONT,
			TextSize = 26,
			TextColor3 = Color3.fromRGB(220, 212, 196),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextWrapped = false,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, nextBox))
	end
	local makeBtn = button("CREATE", RED, UDim2.new(0.62, -8, 0, 72), create, 28)
	local backCreate = button("BACK", CARD, UDim2.new(0.38, -8, 0, 72), create, 22)
	bottomPair(backCreate, makeBtn)
	privBtn.Activated:Connect(function()
		createPrivate = true
		refresh()
	end)
	pubBtn.Activated:Connect(function()
		createPrivate = false
		refresh()
	end)
	makeBtn.Activated:Connect(function()
		if ask("create", { private = createPrivate, max = createMax, lift = calledLift }) then
			setPage("room")
		end
		refresh()
	end)
	backCreate.Activated:Connect(function()
		setPage("home")
		refresh()
	end)

	-- JOIN -----------------------------------------------------------------------
	local join = pageFrame("join")
	local joinHint = label({
		Text = "Type the room code your friend sees on their screen:",
		TextColor3 = DIM,
		Font = HAND_FONT,
	}, join)
	adapt(joinHint, { Size = UDim2.new(1, 0, 0, 30), TextSize = 28 }, { Size = UDim2.new(1, 0, 0, 30), TextSize = 28 })
	local codeBox = make("TextBox", {
		BackgroundColor3 = INK,
		Font = Enum.Font.GothamBold,
		TextColor3 = WHITE,
		PlaceholderText = "CODE",
		PlaceholderColor3 = Color3.fromRGB(80, 78, 76),
		Text = "",
		ClearTextOnFocus = false,
	}, join)
	-- phone: the box sits high, above where the on-screen keyboard opens
	adapt(codeBox, {
		Size = UDim2.new(1, 0, 0, 96),
		Position = UDim2.fromOffset(0, 44),
		TextSize = 52,
	}, {
		Size = UDim2.new(1, 0, 0, 92),
		Position = UDim2.fromOffset(0, 38),
		TextSize = 50,
	})
	corner(codeBox, 3)
	stroke(codeBox, CREAM, 1.5, 0.5)
	codeBox:GetPropertyChangedSignal("Text"):Connect(function()
		local clean = string.upper((string.gsub(codeBox.Text, "[^%w]", "")))
		clean = string.sub(clean, 1, cfg.CodeLength)
		if clean ~= codeBox.Text then
			codeBox.Text = clean
		end
	end)
	local joinBtn = button("JOIN", RED, UDim2.new(0.62, -8, 0, 72), join, 28)
	local backJoin = button("BACK", CARD, UDim2.new(0.38, -8, 0, 72), join, 22)
	bottomPair(backJoin, joinBtn)
	local function doJoin()
		if ask("joinCode", codeBox.Text) and view.room then
			setPage("room")
		end
		refresh()
	end
	joinBtn.Activated:Connect(doJoin)
	codeBox.FocusLost:Connect(function(enter)
		if enter then
			doJoin()
		end
	end)
	backJoin.Activated:Connect(function()
		setPage("home")
		refresh()
	end)

	-- ROOM -----------------------------------------------------------------------
	-- computer: code (with the privacy switch beside it), the players, the size, then the buttons
	-- phone: left column = code, privacy switch, size; right column = the players, then the buttons
	local room = pageFrame("room")
	local codeCard = make("Frame", { BackgroundTransparency = 1 }, room)
	adapt(codeCard, {
		Size = UDim2.new(1, 0, 0, 92),
		Position = UDim2.fromOffset(0, 0),
	}, {
		Size = UDim2.new(0.42, -8, 0, 82),
		Position = UDim2.fromOffset(0, 0),
	})
	rule(codeCard, UDim2.new(0, 0, 1, -1), UDim.new(1, 0))
	local codeLabel = label({
		Size = UDim2.fromOffset(240, 26),
		Position = UDim2.fromOffset(0, 4),
		TextColor3 = DIM,
		Font = TYPE_FONT,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "ROOM CODE",
	}, codeCard)
	adapt(codeLabel, { TextSize = 24 }, { TextSize = 21 })
	-- a read-only TextBox, so on a computer the code can be selected and copied
	local codeText = make("TextBox", {
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextColor3 = WHITE,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextEditable = false,
		ClearTextOnFocus = false,
		Text = "",
	}, codeCard)
	adapt(codeText, {
		Size = UDim2.new(1, -200, 0, 56),
		Position = UDim2.fromOffset(0, 30),
		TextSize = 48,
	}, {
		Size = UDim2.new(1, 0, 0, 50),
		Position = UDim2.fromOffset(0, 28),
		TextSize = 44,
	})
	local privacyBtn = button("", CARD, UDim2.fromOffset(190, 72), codeCard, 20)
	privacyBtn.RichText = true
	adapt(privacyBtn, {
		Size = UDim2.fromOffset(190, 72),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		TextSize = 20,
	}, {
		Size = UDim2.new(1, 0, 0, 58),
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.new(0, 0, 1, 10),
		TextSize = 19,
	})

	local slots = make("Frame", { BackgroundTransparency = 1 }, room)
	adapt(slots, {
		Size = UDim2.new(1, 0, 0, 140),
		Position = UDim2.fromOffset(0, 104),
	}, {
		Size = UDim2.new(0.58, -8, 0, 116),
		Position = UDim2.new(0.42, 8, 0, 0),
	})
	local grid = make("UIGridLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, slots)
	adapt(grid, {
		CellSize = UDim2.new(0.5, -6, 0, 64),
		CellPadding = UDim2.fromOffset(12, 12),
	}, {
		CellSize = UDim2.new(0.5, -4, 0, 54),
		CellPadding = UDim2.fromOffset(8, 8),
	})
	local sizeRow, sizeValue = stepper(room, "Room size", function(d)
		local r = view.room
		if r then
			ask("setMax", math.clamp(r.max + d, 1, cfg.MaxRoomSize))
		end
	end)
	adapt(sizeRow, {
		Size = UDim2.new(1, 0, 0, 48),
		Position = UDim2.fromOffset(0, 256),
	}, {
		Size = UDim2.new(0.42, -8, 0, 48),
		Position = UDim2.new(0, 0, 1, -48),
	})
	local startBtn = button("START", RED, UDim2.new(0.62, -8, 0, 72), room, 30)
	local waitText = label({
		TextColor3 = DIM,
		Font = HAND_FONT,
		Text = "Waiting for the host to press START...",
	}, room)
	local leaveBtn = button("LEAVE", CARD, UDim2.new(0.38, -8, 0, 72), room, 22)
	local wideMain = { Size = UDim2.new(0.62, -8, 0, 72), Position = UDim2.new(0.38, 8, 1, -76) }
	local phoneMain = { Size = UDim2.new(0.38, -6, 0, 58), Position = UDim2.new(0.62, 6, 1, -58) }
	adapt(startBtn, {
		Size = wideMain.Size,
		Position = wideMain.Position,
		TextSize = 30,
	}, {
		Size = phoneMain.Size,
		Position = phoneMain.Position,
		TextSize = 24,
	})
	adapt(waitText, {
		Size = wideMain.Size,
		Position = wideMain.Position,
		TextSize = 28,
	}, {
		Size = phoneMain.Size,
		Position = phoneMain.Position,
		TextSize = 24,
	})
	adapt(leaveBtn, {
		Size = UDim2.new(0.38, -8, 0, 72),
		Position = UDim2.new(0, 0, 1, -76),
	}, {
		Size = UDim2.new(0.2, -8, 0, 58),
		Position = UDim2.new(0.42, 8, 1, -58),
	})

	privacyBtn.Activated:Connect(function()
		local r = view.room
		if r then
			ask("setPrivate", not r.private)
		end
	end)
	startBtn.Activated:Connect(function()
		local r = view.room
		if r and r.state == "starting" then
			ask("cancel")
		else
			ask("start")
		end
	end)
	leaveBtn.Activated:Connect(function()
		if ask("leave") then
			setPage("home")
		end
		refresh()
	end)

	-- the "going up" cover (also shown during the teleport's own loading)
	cover = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		Visible = false,
		ZIndex = 50,
	}, gui)
	label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(600, 80),
		Font = Enum.Font.SpecialElite,
		TextSize = 34,
		Text = "Going up to floor 13...",
		ZIndex = 51,
	}, cover)

	-- REFRESH ---------------------------------------------------------------------
	local rows: { Instance } = {}
	refresh = function()
		local r = view.room
		local mine = r ~= nil and r.hostId == player.UserId
		playButton.Text = if r then string.format("MY ROOM  %d/%d", #r.members, r.max) else "PLAY"
		playButton.TextSize = if r then 30 else 38
		if r and (page == "home" or page == "create" or page == "join") and panel.Visible then
			setPage("room")
		elseif not r and page == "room" then
			setPage("home")
		end
		local yourRoom = if r and typeof(r.lift) == "number" then string.format("YOUR ROOM  -  LIFT %d", r.lift) else "YOUR ROOM"
		header.Text = if page == "room" then yourRoom elseif page == "create" then "NEW ROOM"
			elseif page == "join" then "JOIN A ROOM" else "TAKE THE LIFT TO FLOOR 13"

		-- home: public rooms
		for _, row in rows do
			row:Destroy()
		end
		table.clear(rows)
		emptyText.Visible = #view.rooms == 0
		for i, info in view.rooms do
			local row = make("Frame", {
				Size = UDim2.new(1, -10, 0, if compact then 52 else 60),
				BackgroundTransparency = 1,
				LayoutOrder = i,
			}, list)
			make("Frame", {
				Name = "Rule",
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromScale(0, 1),
				Size = UDim2.new(1, 0, 0, 1),
				BackgroundColor3 = CREAM,
				BackgroundTransparency = 0.88,
				BorderSizePixel = 0,
			}, row)
			label({
				Size = UDim2.new(1, if compact then -112 else -150, 1, 0),
				Position = UDim2.fromOffset(4, 0),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextWrapped = false,
				Font = Enum.Font.GothamMedium,
				TextSize = if compact then 21 else 24,
				Text = if typeof(info.lift) == "number"
					then string.format("Lift %d   %s's room   %d/%d", info.lift, info.host, info.count, info.max)
					else string.format("%s's room   %d/%d", info.host, info.count, info.max),
			}, row)
			local b = if compact
				then button("JOIN", RED, UDim2.fromOffset(100, 44), row, 21)
				else button("JOIN", RED, UDim2.fromOffset(120, 52), row, 24)
			b.AnchorPoint = Vector2.new(1, 0.5)
			b.Position = UDim2.new(1, -6, 0.5, 0)
			b.Activated:Connect(function()
				if ask("joinRoom", info.id) then
					setPage("room")
				end
				refresh()
			end)
			table.insert(rows, row)
		end

		-- the same rooms, bottom right, while the panel is shut (at most three: it is a corner)
		for _, child in partyList:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		partyBox.Visible = r == nil and not panel.Visible and #view.rooms > 0
		for i, info in view.rooms do
			if i > 3 then
				break
			end
			local row = make("Frame", {
				Size = UDim2.new(1, 0, 0, 48),
				BackgroundTransparency = 1,
				LayoutOrder = i,
			}, partyList)
			label({
				Size = UDim2.new(1, -104, 1, 0),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextWrapped = false,
				Font = Enum.Font.GothamMedium,
				TextSize = 20,
				Text = if typeof(info.lift) == "number"
					then string.format("Lift %d  %s   %d/%d", info.lift, info.host, info.count, info.max)
					else string.format("%s   %d/%d", info.host, info.count, info.max),
			}, row)
			local b = button("JOIN", RED, UDim2.fromOffset(96, 44), row, 20)
			b.AnchorPoint = Vector2.new(1, 0.5)
			b.Position = UDim2.new(1, 0, 0.5, 0)
			b.Activated:Connect(function()
				if ask("joinRoom", info.id) then
					openPanel()
					setPage("room")
				end
				refresh()
			end)
		end

		-- create
		privBtn.Text = twoLines("PRIVATE", "friends join with a code")
		pubBtn.Text = twoLines("PUBLIC", "anyone in this lobby")
		privBtn.BackgroundColor3 = if createPrivate then RED else CARD
		pubBtn.BackgroundColor3 = if createPrivate then CARD else RED
		maxValue.Text = tostring(createMax)
		local steps = if createMax <= 1
			then {
				"A room just for you. Nobody else can join.",
				"Want friends with you? Press + for more spots.",
				"Press START when you are ready.",
			}
			elseif createPrivate then {
				"You get a room code.",
				"Send it to your friends. They press JOIN WITH CODE.",
				"Press START when everyone is in.",
			}
			else {
				"Your room shows in the list in this lobby.",
				"Anyone here can press JOIN on it.",
				"Press START when everyone is in.",
			}
		for i, step in nextSteps do
			step.Text = steps[i]
		end

		-- room
		if r then
			codeText.Text = r.code
			privacyBtn.Text = if r.private
				then twoLines("PRIVATE", "tap to make public")
				else twoLines("PUBLIC", "tap to make private")
			privacyBtn.AutoButtonColor = mine
			privacyBtn.Active = mine
			if not mine then
				privacyBtn.Text = if r.private then "PRIVATE" else "PUBLIC"
			end
			for _, child in slots:GetChildren() do
				if child:IsA("Frame") then
					child:Destroy()
				end
			end
			local face = if compact then 42 else 52
			local textX = face + 14
			for i = 1, r.max do
				local m = r.members[i]
				local slot = make("Frame", {
					BackgroundColor3 = CARD,
					BackgroundTransparency = if m then 0.1 else 0.6,
					LayoutOrder = i,
				}, slots)
				corner(slot, 3)
				stroke(slot, CREAM, 1, if m then 0.75 else 0.9)
				if m then
					local faceImage = make("ImageLabel", {
						Size = UDim2.fromOffset(face, face),
						Position = UDim2.fromOffset(6, 6),
						BackgroundColor3 = INK,
						Image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", m.userId),
					}, slot)
					corner(faceImage, 3)
					local kickable = m.userId ~= r.hostId and mine and r.state == "open"
					label({
						Size = UDim2.new(1, -(textX + (if kickable then (if compact then 92 else 108) else 6)), 0, if compact then 24 else 30),
						Position = UDim2.fromOffset(textX, if compact then 4 else 6),
						TextXAlignment = Enum.TextXAlignment.Left,
						TextTruncate = Enum.TextTruncate.AtEnd,
						TextWrapped = false,
						TextSize = if compact then 20 else 22,
						Text = m.name,
					}, slot)
					if m.userId == r.hostId then
						label({
							Size = UDim2.fromOffset(90, 22),
							Position = UDim2.fromOffset(textX, if compact then 28 else 36),
							TextXAlignment = Enum.TextXAlignment.Left,
							TextSize = if compact then 19 else 21,
							Font = TYPE_FONT,
							TextColor3 = GOLD,
							Text = "HOST",
						}, slot)
					elseif kickable then
						local kick = if compact
							then button("REMOVE", CARD, UDim2.fromOffset(84, 42), slot, 15)
							else button("REMOVE", CARD, UDim2.fromOffset(96, 48), slot, 16)
						kick.AnchorPoint = Vector2.new(1, 0.5)
						kick.Position = UDim2.new(1, -6, 0.5, 0)
						local id = m.userId
						kick.Activated:Connect(function()
							ask("kick", id)
						end)
					end
				else
					label({
						Size = UDim2.fromScale(1, 1),
						TextColor3 = Color3.fromRGB(110, 106, 100),
						Font = HAND_FONT,
						TextSize = if compact then 25 else 26,
						Text = "Empty spot",
					}, slot)
				end
			end
			sizeValue.Text = tostring(r.max)
			sizeRow.Visible = mine
			startBtn.Visible = mine
			waitText.Visible = not mine
			if r.state == "starting" then
				local left = math.max(0, math.ceil((r.startsAt or 0) - workspace:GetServerTimeNow()))
				startBtn.Text = string.format("CANCEL (%d)", left)
				waitText.Text = string.format("The lift is coming... %d", left)
			elseif r.state == "teleporting" then
				startBtn.Text = "GOING UP..."
				waitText.Text = "Going up to floor 13..."
			else
				startBtn.Text = if #r.members == 1 then "START SOLO" else "START"
				waitText.Text = "Waiting for the host to press START..."
			end
			leaveBtn.Visible = r.state ~= "teleporting"
			cover.Visible = r.state == "teleporting"
		else
			cover.Visible = false
		end
	end

	-- LAYOUT ----------------------------------------------------------------------
	-- Measured on the usable screen (under the top bar, inside the phone's safe area). The computer
	-- panel keeps its look down to PhoneLayoutBelowScale; below that the phone panel takes over.
	local laidOut = false
	local function applyLayout()
		local area = gui.AbsoluteSize
		if area.X < 1 or area.Y < 1 then
			return
		end
		local wideScale = math.min(0.88 * area.Y / PANEL_H, 0.94 * area.X / PANEL_W, 1.25)
		local phone = wideScale < (cfg.PhoneLayoutBelowScale or 0.75)
		panelScale.Scale = if phone
			then math.min(0.96 * area.Y / PHONE_H, 0.97 * area.X / PHONE_W, 1.3)
			else wideScale
		if laidOut and phone == compact then
			return
		end
		laidOut = true
		compact = phone
		panel.Size = if compact then UDim2.fromOffset(PHONE_W, PHONE_H) else UDim2.fromOffset(PANEL_W, PANEL_H)
		titleFrame.Visible = not (compact and panel.Visible)
		for _, l in layouts do
			for key, value in (if compact then l.phone else l.wide) do
				(l.inst :: any)[key] = value
			end
		end
		refresh()
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyLayout)
	applyLayout()
	refresh()
end

-- INIT ------------------------------------------------------------------------------

function LobbyUI.init()
	build()
	local remotes = ReplicatedStorage:WaitForChild("LobbyRemotes")
	remotes:WaitForChild("View").OnClientEvent:Connect(function(newView)
		if typeof(newView) ~= "table" then
			return
		end
		local had = view.room ~= nil
		view = { room = newView.room, rooms = newView.rooms or {} }
		if view.room and not had then
			openPanel() -- just joined a room (also after arriving from another lobby with a code)
		end
		refresh()
	end)
	remotes:WaitForChild("Notice").OnClientEvent:Connect(function(text, style)
		if typeof(text) == "string" then
			showToast(text, style)
		end
	end)
	-- a lift's call button: the panel opens. If the lift already has a public room with a place free
	-- (the server keeps its id on the button) and you are in no room, you join that one; otherwise a
	-- room you make now takes this lift.
	ProximityPromptService.PromptTriggered:Connect(function(prompt)
		if prompt.Name ~= "LiftPrompt" then
			return
		end
		local button = prompt.Parent
		local number = button and button:GetAttribute("Lift")
		local roomId = button and button:GetAttribute("RoomId")
		if typeof(roomId) == "string" and not view.room then
			ask("joinRoom", roomId) -- (the answer's toast says why not, if not)
		end
		openPanel()
		calledLift = if typeof(number) == "number" then number else nil
	end)
	-- the countdown ticks on this screen between server updates
	task.spawn(function()
		while gui.Parent do
			if view.room and view.room.state == "starting" then
				refresh()
			end
			task.wait(0.25)
		end
	end)
	-- keep the black "going up" screen through the teleport's loading
	pcall(function()
		local teleportGui = make("ScreenGui", { Name = "Flat404Teleport", IgnoreGuiInset = true })
		local f = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0) }, teleportGui)
		label({
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(600, 80),
			Font = Enum.Font.SpecialElite,
			TextSize = 34,
			Text = "Floor 13...",
		}, f)
		TeleportService:SetTeleportGui(teleportGui)
	end)
end

return LobbyUI
