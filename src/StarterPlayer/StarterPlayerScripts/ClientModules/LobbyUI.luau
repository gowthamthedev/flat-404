-- LobbyUI: the lobby screen (lobby servers only; ClientMain starts it when ServerMode is "Lobby").
--   PLAY (bottom middle) or the lift's "Call the lift" prompt opens the panel:
--     home    CREATE ROOM / JOIN WITH CODE, and the open public rooms in this lobby
--     create  private (join by code) or public (listed here), 1-4 players
--     join    type a friend's code
--     room    the code, who is in, START (host) / LEAVE; the host can switch private/public, change
--             the size and remove someone
-- Everything goes through ReplicatedStorage.LobbyRemotes (Lobby.luau checks every request); the
-- server sends this player's view (their room and the public rooms) after every change.
-- Mobile first: one UIScale per block, buttons at least 48 tall, text 16 or more before scaling.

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
local INK = Color3.fromRGB(14, 14, 18)
local PANEL = Color3.fromRGB(22, 22, 28)
local CARD = Color3.fromRGB(34, 34, 42)
local RED = Color3.fromRGB(186, 34, 34)
local RED_DARK = Color3.fromRGB(110, 18, 18)
local CREAM = Color3.fromRGB(240, 232, 214)
local DIM = Color3.fromRGB(150, 146, 140)
local GOLD = Color3.fromRGB(236, 190, 90)

local PANEL_W, PANEL_H = 640, 500

local request: RemoteFunction
local gui: ScreenGui
local panel: Frame
local pages: { [string]: Frame } = {}
local playButton: TextButton
local toast: TextLabel
local cover: Frame -- the "going up" screen while teleporting

local view: any = { room = nil, rooms = {} }
local page = "home"
local busy = false
local createPrivate = true
local createMax = cfg.MaxRoomSize
local toastToken = 0
local refresh: () -> () -- set in build()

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

-- A chunky button: filled colour, darker stroke, pressed look.
local function button(text: string, color: Color3, size: UDim2, parent: Instance, textSize: number?): TextButton
	local b = make("TextButton", {
		Size = size,
		BackgroundColor3 = color,
		AutoButtonColor = true,
		Font = Enum.Font.GothamBlack,
		Text = text,
		TextSize = textSize or 22,
		TextColor3 = CREAM,
		TextWrapped = true,
	}, parent)
	corner(b, 12)
	stroke(b, if color == RED then RED_DARK else Color3.fromRGB(70, 70, 82), 2)
	return b
end

local function showToast(text: string, style: string?)
	toastToken += 1
	local token = toastToken
	toast.Text = text
	toast.TextColor3 = if style == "warn" then GOLD else CREAM
	toast.Visible = true
	toast.TextTransparency = 0
	toast.BackgroundTransparency = 0.25
	task.delay(3.5, function()
		if token == toastToken then
			local info = TweenInfo.new(0.6)
			TweenService:Create(toast, info, { TextTransparency = 1, BackgroundTransparency = 1 }):Play()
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
	setPage(if view.room then "room" else "home")
	refresh()
end

local function closePanel()
	panel.Visible = false
	playButton.Visible = true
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
		Size = UDim2.new(1, -40, 1, -76),
		Position = UDim2.fromOffset(20, 64),
		BackgroundTransparency = 1,
		Visible = false,
	}, panel)
	pages[name] = f
	return f
end

local function stepper(parent: Instance, y: number, caption: string, onChange: (number) -> ()): TextLabel
	label({
		Size = UDim2.fromOffset(240, 48),
		Position = UDim2.fromOffset(0, y),
		Text = caption,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 20,
	}, parent)
	local minus = button("-", CARD, UDim2.fromOffset(56, 48), parent, 26)
	minus.Position = UDim2.new(1, -196, 0, y)
	local value = label({
		Size = UDim2.fromOffset(72, 48),
		Position = UDim2.new(1, -134, 0, y),
		Font = Enum.Font.GothamBlack,
		TextSize = 28,
		Text = "4",
	}, parent)
	local plus = button("+", CARD, UDim2.fromOffset(56, 48), parent, 26)
	plus.Position = UDim2.new(1, -56, 0, y)
	minus.Activated:Connect(function()
		onChange(-1)
	end)
	plus.Activated:Connect(function()
		onChange(1)
	end)
	return value
end

local function build()
	local remotes = ReplicatedStorage:WaitForChild("LobbyRemotes")
	request = remotes:WaitForChild("Request") :: RemoteFunction

	gui = make("ScreenGui", {
		Name = "Flat404Lobby",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, player:WaitForChild("PlayerGui"))

	-- title card (top left)
	local title = make("Frame", {
		Position = UDim2.fromOffset(16, 12),
		Size = UDim2.fromOffset(400, 92),
		BackgroundColor3 = INK,
		BackgroundTransparency = 0.3,
	}, gui)
	corner(title, 12)
	label({
		Size = UDim2.new(1, -24, 0, 50),
		Position = UDim2.fromOffset(12, 6),
		Font = Enum.Font.Creepster,
		TextSize = 46,
		TextColor3 = Color3.fromRGB(220, 60, 60),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "FLAT 404",
	}, title)
	label({
		Size = UDim2.new(1, -24, 0, 26),
		Position = UDim2.fromOffset(12, 56),
		Font = Enum.Font.SpecialElite,
		TextSize = 18,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Thendral Apartments - ground floor",
	}, title)
	scaleWith(title, function(vp)
		return math.clamp(math.min(vp.X / 1300, vp.Y / 720), 0.6, 1.1)
	end)

	-- PLAY (bottom middle)
	playButton = button("PLAY", RED, UDim2.fromOffset(300, 82), gui, 38)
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
		TextSize = 20,
		Text = "",
		Visible = false,
		ZIndex = 20,
	}, gui)
	corner(toast, 10)
	scaleWith(toast, function(vp)
		return math.clamp(math.min(vp.X / 700, vp.Y / 640), 0.65, 1.2)
	end)

	-- the panel
	panel = make("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.46),
		Size = UDim2.fromOffset(PANEL_W, PANEL_H),
		BackgroundColor3 = PANEL,
		BackgroundTransparency = 0.04,
		Visible = false,
		ZIndex = 5,
	}, gui)
	corner(panel, 18)
	stroke(panel, Color3.fromRGB(120, 30, 30), 3)
	scaleWith(panel, function(vp)
		return math.min(0.8 * vp.Y / PANEL_H, 0.94 * vp.X / PANEL_W, 1.25)
	end)
	local header = label({
		Size = UDim2.new(1, -100, 0, 56),
		Position = UDim2.fromOffset(24, 6),
		Font = Enum.Font.GothamBlack,
		TextSize = 26,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "TAKE THE LIFT TO FLOOR 4",
	}, panel)
	local close = button("X", CARD, UDim2.fromOffset(52, 48), panel, 24)
	close.Position = UDim2.new(1, -66, 0, 10)
	close.Activated:Connect(closePanel)

	-- HOME -----------------------------------------------------------------------
	local home = pageFrame("home")
	local createCard = button("CREATE ROOM", RED, UDim2.new(0.5, -8, 0, 118), home, 26)
	label({
		Size = UDim2.new(1, -20, 0, 24),
		Position = UDim2.new(0, 10, 1, -32),
		TextSize = 16,
		TextColor3 = Color3.fromRGB(255, 210, 200),
		Text = "With friends or on your own",
	}, createCard)
	local joinCard = button("JOIN WITH CODE", CARD, UDim2.new(0.5, -8, 0, 118), home, 26)
	joinCard.Position = UDim2.new(0.5, 8, 0, 0)
	label({
		Size = UDim2.new(1, -20, 0, 24),
		Position = UDim2.new(0, 10, 1, -32),
		TextSize = 16,
		TextColor3 = DIM,
		Text = "A friend gave you a code?",
	}, joinCard)
	label({
		Size = UDim2.new(1, 0, 0, 30),
		Position = UDim2.fromOffset(0, 134),
		Font = Enum.Font.GothamBlack,
		TextSize = 18,
		TextColor3 = Color3.fromRGB(210, 80, 80),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "OPEN ROOMS IN THIS LOBBY",
	}, home)
	local list = make("ScrollingFrame", {
		Size = UDim2.new(1, 0, 1, -172),
		Position = UDim2.fromOffset(0, 168),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, home)
	make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	local emptyText = label({
		Size = UDim2.new(1, 0, 0, 56),
		TextColor3 = DIM,
		Font = Enum.Font.Gotham,
		Text = "No open rooms right now. Make one!",
	}, list)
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
	local privBtn = button("PRIVATE\nfriends join with a code", CARD, UDim2.new(0.5, -8, 0, 96), create, 20)
	local pubBtn = button("PUBLIC\nanyone in this lobby", CARD, UDim2.new(0.5, -8, 0, 96), create, 20)
	pubBtn.Position = UDim2.new(0.5, 8, 0, 0)
	local maxValue = stepper(create, 116, "Players", function(d)
		createMax = math.clamp(createMax + d, 1, cfg.MaxRoomSize)
		refresh()
	end)
	local makeBtn = button("CREATE", RED, UDim2.new(0.62, -8, 0, 72), create, 28)
	makeBtn.Position = UDim2.new(0.38, 8, 1, -76)
	local backCreate = button("BACK", CARD, UDim2.new(0.38, -8, 0, 72), create, 22)
	backCreate.Position = UDim2.new(0, 0, 1, -76)
	privBtn.Activated:Connect(function()
		createPrivate = true
		refresh()
	end)
	pubBtn.Activated:Connect(function()
		createPrivate = false
		refresh()
	end)
	makeBtn.Activated:Connect(function()
		if ask("create", { private = createPrivate, max = createMax }) then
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
	label({
		Size = UDim2.new(1, 0, 0, 30),
		Text = "Type the room code your friend sees on their screen:",
		TextColor3 = DIM,
		Font = Enum.Font.Gotham,
	}, join)
	local codeBox = make("TextBox", {
		Size = UDim2.new(1, 0, 0, 96),
		Position = UDim2.fromOffset(0, 44),
		BackgroundColor3 = INK,
		Font = Enum.Font.GothamBlack,
		TextSize = 52,
		TextColor3 = CREAM,
		PlaceholderText = "CODE",
		PlaceholderColor3 = Color3.fromRGB(80, 78, 76),
		Text = "",
		ClearTextOnFocus = false,
	}, join)
	corner(codeBox, 12)
	stroke(codeBox, Color3.fromRGB(90, 40, 40), 2)
	codeBox:GetPropertyChangedSignal("Text"):Connect(function()
		local clean = string.upper((string.gsub(codeBox.Text, "[^%w]", "")))
		clean = string.sub(clean, 1, cfg.CodeLength)
		if clean ~= codeBox.Text then
			codeBox.Text = clean
		end
	end)
	local joinBtn = button("JOIN", RED, UDim2.new(0.62, -8, 0, 72), join, 28)
	joinBtn.Position = UDim2.new(0.38, 8, 1, -76)
	local backJoin = button("BACK", CARD, UDim2.new(0.38, -8, 0, 72), join, 22)
	backJoin.Position = UDim2.new(0, 0, 1, -76)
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
	local room = pageFrame("room")
	local codeCard = make("Frame", {
		Size = UDim2.new(1, 0, 0, 92),
		BackgroundColor3 = INK,
	}, room)
	corner(codeCard, 12)
	label({
		Size = UDim2.fromOffset(160, 24),
		Position = UDim2.fromOffset(16, 8),
		TextSize = 16,
		TextColor3 = Color3.fromRGB(210, 80, 80),
		Font = Enum.Font.GothamBlack,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "ROOM CODE",
	}, codeCard)
	-- a read-only TextBox, so on a computer the code can be selected and copied
	local codeText = make("TextBox", {
		Size = UDim2.new(1, -200, 0, 56),
		Position = UDim2.fromOffset(16, 30),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBlack,
		TextSize = 48,
		TextColor3 = CREAM,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextEditable = false,
		ClearTextOnFocus = false,
		Text = "",
	}, codeCard)
	local privacyBtn = button("", CARD, UDim2.fromOffset(170, 64), codeCard, 16)
	privacyBtn.AnchorPoint = Vector2.new(1, 0.5)
	privacyBtn.Position = UDim2.new(1, -14, 0.5, 0)

	local slots = make("Frame", {
		Size = UDim2.new(1, 0, 0, 140),
		Position = UDim2.fromOffset(0, 104),
		BackgroundTransparency = 1,
	}, room)
	make("UIGridLayout", {
		CellSize = UDim2.new(0.5, -6, 0, 64),
		CellPadding = UDim2.fromOffset(12, 12),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, slots)
	local sizeValue = stepper(room, 256, "Room size", function(d)
		local r = view.room
		if r then
			ask("setMax", math.clamp(r.max + d, 1, cfg.MaxRoomSize))
		end
	end)
	local sizeRow = { sizeValue }
	for _, child in room:GetChildren() do
		if child:IsA("GuiObject") and child.Position.Y.Offset == 256 then
			table.insert(sizeRow, child)
		end
	end
	local startBtn = button("START", RED, UDim2.new(0.62, -8, 0, 72), room, 30)
	startBtn.Position = UDim2.new(0.38, 8, 1, -76)
	local waitText = label({
		Size = UDim2.new(0.62, -8, 0, 72),
		Position = UDim2.new(0.38, 8, 1, -76),
		TextColor3 = DIM,
		Text = "Waiting for the host to press START...",
	}, room)
	local leaveBtn = button("LEAVE", CARD, UDim2.new(0.38, -8, 0, 72), room, 22)
	leaveBtn.Position = UDim2.new(0, 0, 1, -76)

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
		Text = "Going up to floor 4...",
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
		header.Text = if page == "room" then "YOUR ROOM" elseif page == "create" then "NEW ROOM"
			elseif page == "join" then "JOIN A ROOM" else "TAKE THE LIFT TO FLOOR 4"

		-- home: public rooms
		for _, row in rows do
			row:Destroy()
		end
		table.clear(rows)
		emptyText.Visible = #view.rooms == 0
		for i, info in view.rooms do
			local row = make("Frame", {
				Size = UDim2.new(1, -10, 0, 60),
				BackgroundColor3 = CARD,
				LayoutOrder = i,
			}, list)
			corner(row, 10)
			label({
				Size = UDim2.new(1, -150, 1, 0),
				Position = UDim2.fromOffset(16, 0),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextSize = 20,
				Text = string.format("%s's room   %d/%d", info.host, info.count, info.max),
			}, row)
			local b = button("JOIN", RED, UDim2.fromOffset(110, 48), row, 20)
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

		-- create
		privBtn.BackgroundColor3 = if createPrivate then RED else CARD
		pubBtn.BackgroundColor3 = if createPrivate then CARD else RED
		maxValue.Text = tostring(createMax)

		-- room
		if r then
			codeText.Text = r.code
			privacyBtn.Text = if r.private then "PRIVATE\n(tap: make public)" else "PUBLIC\n(tap: make private)"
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
			for i = 1, r.max do
				local m = r.members[i]
				local slot = make("Frame", {
					BackgroundColor3 = if m then CARD else INK,
					LayoutOrder = i,
				}, slots)
				corner(slot, 10)
				if m then
					local face = make("ImageLabel", {
						Size = UDim2.fromOffset(52, 52),
						Position = UDim2.fromOffset(6, 6),
						BackgroundColor3 = INK,
						Image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", m.userId),
					}, slot)
					corner(face, 26)
					label({
						Size = UDim2.new(1, -140, 0, 30),
						Position = UDim2.fromOffset(66, 6),
						TextXAlignment = Enum.TextXAlignment.Left,
						TextTruncate = Enum.TextTruncate.AtEnd,
						TextWrapped = false,
						Text = m.name,
					}, slot)
					if m.userId == r.hostId then
						label({
							Size = UDim2.fromOffset(60, 22),
							Position = UDim2.fromOffset(66, 36),
							TextXAlignment = Enum.TextXAlignment.Left,
							TextSize = 15,
							Font = Enum.Font.GothamBlack,
							TextColor3 = GOLD,
							Text = "HOST",
						}, slot)
					elseif mine and r.state == "open" then
						local kick = button("REMOVE", CARD, UDim2.fromOffset(76, 40), slot, 13)
						kick.AnchorPoint = Vector2.new(1, 0.5)
						kick.Position = UDim2.new(1, -8, 0.5, 0)
						local id = m.userId
						kick.Activated:Connect(function()
							ask("kick", id)
						end)
					end
				else
					label({
						Size = UDim2.fromScale(1, 1),
						TextColor3 = Color3.fromRGB(90, 88, 86),
						Font = Enum.Font.Gotham,
						Text = "Empty spot",
					}, slot)
				end
			end
			sizeValue.Text = tostring(r.max)
			for _, item in sizeRow do
				(item :: GuiObject).Visible = mine
			end
			startBtn.Visible = mine
			waitText.Visible = not mine
			if r.state == "starting" then
				local left = math.max(0, math.ceil((r.startsAt or 0) - workspace:GetServerTimeNow()))
				startBtn.Text = string.format("CANCEL (%d)", left)
				waitText.Text = string.format("The lift is coming... %d", left)
			elseif r.state == "teleporting" then
				startBtn.Text = "GOING UP..."
				waitText.Text = "Going up to floor 4..."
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
	-- the lift's call button
	ProximityPromptService.PromptTriggered:Connect(function(prompt)
		if prompt.Name == "LiftPrompt" then
			openPanel()
		end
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
			Text = "Floor 4...",
		}, f)
		TeleportService:SetTeleportGui(teleportGui)
	end)
end

return LobbyUI
