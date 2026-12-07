-- HUD: everything drawn on the player's screen.
-- Reads ReplicatedStorage.GameState attributes (written by the server)
-- and shows: clock, objectives, team items, messages, battery/stamina,
-- big title screens, and the "caught" / "hiding" overlays.
-- Style (from the reference video): no panels, just quiet text on the dark scene. One handwritten
-- objective line top middle with a thin hand-drawn rule under it (J / tap for the full list); a finished
-- task gets a line drawn through it before the next one shows. Subtitles bottom middle on a soft dark
-- band, with who is speaking (or "TIP", or the hour) small above the line. A thin stamina line.
-- The phone's battery only shows while the torch is on or the battery runs low.
-- The menu button (three lines, top right) holds "Reduce flashes" (the server keeps the choice:
-- Settings.luau) and "Back to lobby" (tap twice: back down to the lobby, Party.luau).
-- Prompt boxes and the white outline on usable things are PromptUI.luau.

local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local player = Players.LocalPlayer
local gameState = ReplicatedStorage:WaitForChild("GameState")

local HUD = {}

local gui: ScreenGui
local clockLabel: TextLabel
local urgentObjectiveLabel: TextLabel
local objectiveLabel: TextLabel
local objectiveList: TextLabel
local objectiveRule: Frame
local strikeLine: Frame
local messageLabel: TextLabel
local speakerLabel: TextLabel
local messageShade: Frame
local messageBox: CanvasGroup
local phoneBars: Frame
local healthBars: Frame
local healthText: TextLabel
local healthFill: Frame
local leaveKey: Frame
local controlsHint: TextLabel
local titleLabel: TextLabel
local subtitleLabel: TextLabel
local titleBackdrop: Frame
local batteryFill: Frame
local batteryText: TextLabel
local staminaFill: Frame
local staminaBack: Frame
local downedOverlay: Frame
local reviveButton: TextButton
local reviveCountdownLabel: TextLabel
local hiddenOverlay: Frame
local hiddenHint: TextLabel
local struggleOverlay: Frame
local struggleHintLabel: TextLabel
local struggleBarFill: Frame
local struggleButton: TextButton
local vignette: Frame
local flashButton: TextButton
local lobbyButton: TextButton

local messageToken = 0
local messageTween: Tween? = nil

local PANEL_MARGIN, PANEL_GAP = 20, 8
local OBJECTIVE_WIDTH, MIN_OBJECTIVE_WIDTH = 560, 240
local CLOCK_WIDTH, CLOCK_HEIGHT = 170, 44
local BARS_WIDTH, BARS_HEIGHT = 200, 24
local HINT_WIDTH = 520
local MENU_WIDTH = 190
local TOGGLE_HEIGHT = 40 -- tall enough to tap on a phone
local HAND_FONT = Enum.Font.Kalam -- handwritten, like a note to yourself
local TYPE_FONT = Enum.Font.SpecialElite -- typewriter: the big words (titles, SHE TOOK YOU)
local MESSAGE_FONT, MESSAGE_TEXT_SIZE, MESSAGE_MAX_WIDTH = Enum.Font.GothamMedium, 18, 600
local SPEAKER_FONT, SPEAKER_TEXT_SIZE = Enum.Font.GothamBold, 12
local MENU_BUTTON = 36
local WHITE = Color3.fromRGB(242, 240, 236)
local LIST_KEY = Enum.KeyCode.J
local LIST_SHOW_SECONDS = 6
local HINT_SECONDS = 40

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

-- PUBLIC -----------------------------------------------------------------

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
		batteryFill.BackgroundColor3 = Color3.fromRGB(225, 225, 230)
	end
	batteryText.Text = string.format("%s  %d%%", if active then "TORCH" else "PHONE", math.floor(fraction * 100 + 0.5))
	batteryText.TextTransparency = if fraction <= 0.2 then 0 else 0.2
	-- a clean screen: only while the torch is on, or when the battery needs you to know
	phoneBars.Visible = active or fraction <= 0.5
end

-- Health (bottom left, over the phone battery). The game has no hit points: she either lets you go,
-- makes you struggle, or downs you. The bar shows where you stand in that: full until your one
-- struggle of the night is used, half after you broke free (her next grab downs you), empty when down.
function HUD.setHealth(fraction: number)
	healthFill.Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1)
	if fraction <= 0.01 then
		healthText.Text = "HEALTH  DOWN"
		healthText.TextColor3 = Color3.fromRGB(220, 70, 70)
	elseif fraction <= 0.5 then
		healthFill.BackgroundColor3 = Color3.fromRGB(235, 185, 70)
		healthText.Text = "HEALTH  WEAK" -- words too, not only the colour
		healthText.TextColor3 = Color3.fromRGB(235, 185, 70)
	else
		healthFill.BackgroundColor3 = Color3.fromRGB(225, 225, 230)
		healthText.Text = "HEALTH"
		healthText.TextColor3 = WHITE
	end
end

-- Stamina: a thin white line at the bottom middle, only while you are not fully rested.
function HUD.setStamina(fraction: number)
	staminaFill.Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1)
	staminaBack.Visible = fraction < 0.99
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

-- "Arun: hello" -> ("ARUN", "hello"); "Tip: ..." -> ("TIP", ...); "10:00 PM — ..." -> ("10:00 PM", ...).
-- Only a short name of at most three words counts, so a sentence with a colon stays whole.
local function splitSpeaker(text: string): (string?, string)
	local hour, rest = string.match(text, "^(%d%d?:%d%d [AP]M) — (.+)$")
	if hour then
		return hour, rest
	end
	local who, line = string.match(text, "^([^:\n]+): (.+)$")
	if who and #who <= 24 and not string.find(who, "[%.!?,]") then
		local _, spaces = string.gsub(who, " ", "")
		if spaces <= 2 then
			return string.upper(who), (string.gsub(line, "^%l", string.upper))
		end
	end
	return nil, text
end

-- Messages show like film subtitles: white text on a soft dark band, bottom middle, with the speaker
-- (or TIP, or the hour) small above. Scare and warn lines get a tinted speaker and text.
function HUD.notify(text: string, style: string?)
	messageToken += 1
	local token = messageToken
	if messageTween then
		messageTween:Cancel()
		messageTween = nil
	end
	local speaker, line = splitSpeaker(text)
	local maxWidth = math.min(MESSAGE_MAX_WIDTH, math.max(200, gui.AbsoluteSize.X - 80))
	local size = TextService:GetTextSize(line, MESSAGE_TEXT_SIZE, MESSAGE_FONT, Vector2.new(maxWidth, 400))
	local speakerHeight = 0
	local width = size.X
	if speaker then
		speakerHeight = 17
		width = math.max(width, TextService:GetTextSize(speaker, SPEAKER_TEXT_SIZE, SPEAKER_FONT, Vector2.new(1000, 40)).X)
	end
	messageBox.Size = UDim2.fromOffset(width + 140, size.Y + speakerHeight + 20)
	speakerLabel.Visible = speaker ~= nil
	speakerLabel.Text = speaker or ""
	-- the label keeps the measured width, so it wraps exactly where it was measured
	messageLabel.AnchorPoint = Vector2.new(0.5, 0)
	messageLabel.Position = UDim2.new(0.5, 0, 0, 10 + speakerHeight)
	messageLabel.Size = UDim2.fromOffset(size.X + 4, size.Y)
	messageLabel.Text = line
	if style == "scare" then
		speakerLabel.TextColor3 = Color3.fromRGB(255, 100, 90)
		messageLabel.TextColor3 = Color3.fromRGB(255, 196, 190)
	elseif style == "warn" then
		speakerLabel.TextColor3 = Color3.fromRGB(255, 200, 120)
		messageLabel.TextColor3 = Color3.fromRGB(255, 236, 200)
	else
		speakerLabel.TextColor3 = Color3.fromRGB(176, 174, 168)
		messageLabel.TextColor3 = WHITE
	end
	messageBox.GroupTransparency = 1
	messageBox.Visible = true
	TweenService:Create(messageBox, TweenInfo.new(0.18), { GroupTransparency = 0 }):Play()
	task.delay(4.5, function()
		if token == messageToken then
			messageTween = TweenService:Create(messageBox, TweenInfo.new(0.8), { GroupTransparency = 1 })
			messageTween:Play()
		end
	end)
end

-- OBJECTIVES -------------------------------------------------------------------
-- The server sends one text: "[x] done task", "[  ] task to do", and plain note lines.
-- On screen: only the task you should do next, one handwritten line at the top middle
-- (like a note to yourself). The whole list shows for a few seconds when it changes,
-- and while you hold J (or tap the line on a phone).

local function escape(text: string): string
	return (string.gsub(string.gsub(string.gsub(text, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"))
end

type Task = { label: string, done: boolean }

local function parseObjective(text: string): ({ Task }, { string })
	local tasks: { Task } = {}
	local notes: { string } = {}
	for _, line in string.split(text, "\n") do
		local doneLabel = string.match(line, "^%[[xX]%]%s*(.+)$")
		local todoLabel = string.match(line, "^%[%s*%]%s*(.+)$")
		if doneLabel then
			table.insert(tasks, { label = doneLabel, done = true })
		elseif todoLabel then
			table.insert(tasks, { label = todoLabel, done = false })
		elseif string.match(line, "%S") then
			table.insert(notes, line)
		end
	end
	return tasks, notes
end

local lastObjectiveText = ""
local lastUrgentText = ""
local lastMainLabel: string? = nil
local strikeToken = 0
local listShownUntil = 0
local listHeld = false
local listShown = false

local function setListShown(shown: boolean)
	if shown == listShown then
		return
	end
	listShown = shown
	local goal = if shown then 0 else 1
	TweenService:Create(objectiveList, TweenInfo.new(if shown then 0.25 else 0.6), {
		TextTransparency = goal,
		TextStrokeTransparency = if shown then 0.6 else 1,
	}):Play()
end

local function refreshObjective()
	local text = gameState:GetAttribute("Objective") or ""
	local urgent = gameState:GetAttribute("UrgentObjective") or ""
	if text == lastObjectiveText and urgent == lastUrgentText then
		return
	end
	lastObjectiveText = text
	lastUrgentText = urgent

	local urgentRows = {}
	for _, line in string.split(urgent, "\n") do
		if string.match(line, "%S") then
			table.insert(urgentRows, "URGENT: " .. escape(line))
		end
	end
	urgentObjectiveLabel.Text = table.concat(urgentRows, "\n")
	urgentObjectiveLabel.Visible = #urgentRows > 0

	local tasks, notes = parseObjective(text)

	local doneCount, nextTask = 0, nil
	for _, t in tasks do
		if t.done then
			doneCount += 1
		elseif not nextTask then
			nextTask = t
		end
	end

	local main: string
	if nextTask then
		main = escape(nextTask.label)
	elseif #tasks > 0 then
		main = "Everything is done. Get through the night."
	else
		main = escape(notes[1] or "")
	end
	local counter = if #tasks > 1
		then string.format('<font color="#9b9ba3" size="19">  (%d/%d)</font>', doneCount, #tasks)
		else ""

	-- the task you just finished gets a line drawn through it, then fades into the next one
	local finished = false
	if lastMainLabel then
		for _, t in tasks do
			if t.done and t.label == lastMainLabel then
				finished = true
			end
		end
	end
	strikeToken += 1
	local token = strikeToken
	local nextText = main .. counter
	if finished and lastMainLabel then
		local old = escape(lastMainLabel)
		task.spawn(function()
			strikeLine.Visible = false
			strikeLine.BackgroundTransparency = 0.05
			objectiveLabel.TextTransparency = 0
			objectiveLabel.TextStrokeTransparency = 0.55
			objectiveLabel.Text = old
			task.wait() -- TextBounds follow the new text on the next frame
			if token ~= strikeToken then
				return
			end
			local bounds = objectiveLabel.TextBounds
			if bounds.Y > objectiveLabel.TextSize * 1.6 then
				objectiveLabel.Text = "<s>" .. old .. "</s>" -- two lines: one drawn line would miss one
			else
				strikeLine.Position = UDim2.new(0.5, -bounds.X / 2 - 4, 0.5, 2)
				strikeLine.Size = UDim2.fromOffset(0, 2)
				strikeLine.Visible = true
				TweenService:Create(strikeLine, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Size = UDim2.fromOffset(bounds.X + 8, 2),
				}):Play()
			end
			task.wait(1.3)
			if token ~= strikeToken then
				return
			end
			local fade = TweenInfo.new(0.25)
			TweenService:Create(objectiveLabel, fade, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
			TweenService:Create(strikeLine, fade, { BackgroundTransparency = 1 }):Play()
			task.wait(0.3)
			if token ~= strikeToken then
				return
			end
			strikeLine.Visible = false
			objectiveLabel.Text = nextText
			TweenService:Create(objectiveLabel, TweenInfo.new(0.35), { TextTransparency = 0, TextStrokeTransparency = 0.55 }):Play()
		end)
	else
		strikeLine.Visible = false
		objectiveLabel.TextTransparency = 0
		objectiveLabel.TextStrokeTransparency = 0.55
		objectiveLabel.Text = nextText
	end
	lastMainLabel = if nextTask then nextTask.label else nil

	local rows = {}
	for _, t in tasks do
		if t.done then
			table.insert(rows, '<font color="#85858d"><s>' .. escape(t.label) .. "</s></font>")
		elseif t ~= nextTask then -- the next task is already the big line above
			table.insert(rows, escape(t.label))
		end
	end
	for _, n in notes do
		if not (#tasks == 0 and n == notes[1]) then
			table.insert(rows, '<font color="#b4b4bc" size="19">' .. escape(n) .. "</font>")
		end
	end
	objectiveList.Text = table.concat(rows, "\n")
	if text ~= "" then
		listShownUntil = os.clock() + LIST_SHOW_SECONDS
	end
end

-- BUILD --------------------------------------------------------------------

local function build()
	gui = make("ScreenGui", {
		Name = "Flat404HUD",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		-- above the phone's Run/Torch buttons (0) so the open menu covers them; below the mirror scare (3)
		DisplayOrder = 2,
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

	-- Everything sits inside the core UI safe area (layoutPanels() below). No boxes or panels:
	-- just text with a soft shadow on the dark scene, like a film.
	local panelArea: Frame = make("Frame", {
		Name = "PanelArea",
		BackgroundTransparency = 1,
	}, gui)

	-- Objective (top middle): the next task, handwritten. Tap it (or hold J) for the whole list.
	local objFrame = make("TextButton", {
		Name = "Objective",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		Selectable = false,
	}, panelArea)
	make("UIListLayout", {
		Padding = UDim.new(0, 4),
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, objFrame)
	urgentObjectiveLabel = make("TextLabel", {
		Name = "Urgent",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 0,
		BackgroundTransparency = 1,
		Font = HAND_FONT,
		TextSize = 23,
		RichText = true,
		TextWrapped = true,
		TextColor3 = Color3.fromRGB(255, 155, 100),
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.45,
		Visible = false,
		Text = "",
	}, objFrame)
	objectiveLabel = make("TextLabel", {
		Name = "Next",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 1,
		BackgroundTransparency = 1,
		Font = HAND_FONT,
		TextSize = 26,
		RichText = true,
		TextWrapped = true,
		TextColor3 = WHITE,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.55,
		Text = "",
	}, objFrame)
	-- the line drawn through a finished task (refreshObjective animates it)
	strikeLine = make("Frame", {
		Name = "Strike",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(0, 2),
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Rotation = -1,
		Visible = false,
		ZIndex = 2,
	}, objectiveLabel)
	-- a thin hand-drawn rule under the next task, as wide as its words
	objectiveRule = make("Frame", {
		Name = "Rule",
		LayoutOrder = 2,
		Size = UDim2.fromOffset(120, 2),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		Rotation = -0.6,
		Visible = false,
	}, objFrame)
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.12, 0.25),
			NumberSequenceKeypoint.new(0.88, 0.25),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, objectiveRule)
	objectiveLabel:GetPropertyChangedSignal("TextBounds"):Connect(function()
		local bounds = objectiveLabel.TextBounds
		objectiveRule.Size = UDim2.fromOffset(math.max(60, bounds.X + 28), 2)
		objectiveRule.Visible = objectiveLabel.Text ~= ""
	end)
	objectiveList = make("TextLabel", {
		Name = "List",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 3,
		BackgroundTransparency = 1,
		Font = HAND_FONT,
		TextSize = 21,
		RichText = true,
		TextWrapped = true,
		LineHeight = 1.05,
		TextColor3 = Color3.fromRGB(225, 225, 230),
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 1,
		TextTransparency = 1,
		Text = "",
	}, objFrame)
	objFrame.Activated:Connect(function()
		listShownUntil = if listShown then 0 else os.clock() + LIST_SHOW_SECONDS
	end)

	-- Clock (top right): just the time, quiet, no box
	local clockBox = make("Frame", {
		Name = "Clock",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(CLOCK_WIDTH, CLOCK_HEIGHT),
		BackgroundTransparency = 1,
	}, panelArea)
	clockLabel = make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 26),
		BackgroundTransparency = 1,
		Font = Enum.Font.SpecialElite,
		TextSize = 24,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color3.fromRGB(235, 235, 240),
		TextTransparency = 0.1,
		TextStrokeTransparency = 0.6,
		Text = "8:45 PM",
	}, clockBox)
	make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 14),
		Position = UDim2.fromOffset(0, 27),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color3.fromRGB(205, 95, 95),
		TextStrokeTransparency = 0.7,
		Text = (Config.Story and Config.Story.DateLine) or "13 APRIL  ·  AMAVASAI",
	}, clockBox)
	-- (what the team carries is in the objective list and the lamp ring: no "carrying:" line here)

	-- Menu (top right, under the clock): three thin lines; Reduce flashes + LOBBY live in here.
	-- Parented to the ScreenGui itself, above the title screen, so it works before a night starts.
	local menuButton = make("TextButton", {
		Name = "MenuButton",
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.fromOffset(MENU_BUTTON, MENU_BUTTON),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.6,
		AutoButtonColor = true,
		Text = "",
		ZIndex = 10,
	}, gui)
	corner(menuButton, 4)
	local menuLines: { Frame } = {}
	for i = 1, 3 do
		menuLines[i] = make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.5, (i - 2) * 6),
			Size = UDim2.fromOffset(16, 2),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 0.1,
			BorderSizePixel = 0,
			ZIndex = 11,
		}, menuButton)
	end
	local menuFrame = make("Frame", {
		Name = "Menu",
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.fromOffset(MENU_WIDTH, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Color3.fromRGB(10, 10, 12),
		BackgroundTransparency = 0.2,
		Visible = false,
		ZIndex = 10,
	}, gui)
	corner(menuFrame, 4)
	make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = WHITE,
		Transparency = 0.82,
		Thickness = 1,
	}, menuFrame)
	make("UIPadding", {
		PaddingLeft = UDim.new(0, 6),
		PaddingRight = UDim.new(0, 6),
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
	}, menuFrame)
	make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, menuFrame)
	local function menuItem(name: string, text: string, order: number): TextButton
		local b = make("TextButton", {
			Name = name,
			Size = UDim2.new(1, 0, 0, TOGGLE_HEIGHT),
			LayoutOrder = order,
			BackgroundColor3 = Color3.fromRGB(255, 255, 255),
			BackgroundTransparency = 0.95,
			AutoButtonColor = true,
			Font = Enum.Font.GothamMedium,
			TextSize = 15,
			TextColor3 = WHITE,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = text,
			ZIndex = 11,
		}, menuFrame)
		corner(b, 3)
		make("UIPadding", { PaddingLeft = UDim.new(0, 12) }, b)
		return b
	end
	flashButton = menuItem("ReduceFlashesToggle", "Reduce flashes: OFF", 1)
	lobbyButton = menuItem("LobbyButton", "Back to lobby", 2)
	menuButton.Activated:Connect(function()
		menuFrame.Visible = not menuFrame.Visible
		-- open: the outer lines turn into a cross
		local open = menuFrame.Visible
		menuLines[1].Rotation = if open then 45 else 0
		menuLines[3].Rotation = if open then -45 else 0
		menuLines[1].Position = UDim2.new(0.5, 0, 0.5, if open then 0 else -6)
		menuLines[3].Position = UDim2.new(0.5, 0, 0.5, if open then 0 else 6)
		menuLines[2].Visible = not open
	end)

	-- Phone battery (bottom left): only while the torch is on or the battery runs low (setBattery)
	phoneBars = make("Frame", {
		Name = "Phone",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromOffset(BARS_WIDTH, BARS_HEIGHT),
		BackgroundTransparency = 1,
		Visible = false,
	}, panelArea)
	batteryText = make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = WHITE,
		TextStrokeTransparency = 0.6,
		TextTransparency = 0.2,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "PHONE  100%",
	}, phoneBars)
	local batteryBack = make("Frame", {
		Size = UDim2.new(0, 120, 0, 2),
		Position = UDim2.fromOffset(0, 19),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
	}, phoneBars)
	batteryFill = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(225, 225, 230),
		BorderSizePixel = 0,
	}, batteryBack)

	-- Health (bottom left, above the battery): see HUD.setHealth
	healthBars = make("Frame", {
		Name = "Health",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -(BARS_HEIGHT + 10)),
		Size = UDim2.fromOffset(BARS_WIDTH, BARS_HEIGHT),
		BackgroundTransparency = 1,
		Visible = false,
	}, panelArea)
	healthText = make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = WHITE,
		TextStrokeTransparency = 0.6,
		TextTransparency = 0.2,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "HEALTH",
	}, healthBars)
	local healthBack = make("Frame", {
		Size = UDim2.new(0, 120, 0, 4),
		Position = UDim2.fromOffset(0, 18),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
	}, healthBars)
	healthFill = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(225, 225, 230),
		BorderSizePixel = 0,
	}, healthBack)
	make("Frame", { -- the notch between the two halves
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.new(0, 2, 1, 0),
		BackgroundColor3 = Color3.fromRGB(0, 0, 0),
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, healthBack)

	-- On a phone the bottom left belongs to the thumbstick (the bars sat on top of it): the two
	-- bars go to the top left instead, under Roblox's own buttons.
	if UserInputService.TouchEnabled then
		healthBars.AnchorPoint = Vector2.new(0, 0)
		healthBars.Position = UDim2.fromOffset(0, 44)
		phoneBars.AnchorPoint = Vector2.new(0, 0)
		phoneBars.Position = UDim2.fromOffset(0, 44 + BARS_HEIGHT + 6)
	end

	-- Stamina (bottom middle): a thin white line, only while you are out of breath from running
	staminaBack = make("Frame", {
		Name = "Stamina",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -24),
		Size = UDim2.fromOffset(220, 3),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 2,
	}, gui)
	corner(staminaBack, 2)
	staminaFill = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(240, 240, 244),
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
	}, staminaBack)
	corner(staminaFill, 2)

	-- Controls hint (bottom right): shows at the start of the night, then fades away
	controlsHint = make("TextLabel", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(1, 1),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		TextColor3 = Color3.fromRGB(200, 200, 208),
		TextStrokeTransparency = 0.7,
		TextTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextWrapped = true,
		Text = "",
	}, panelArea)

	-- Messages: subtitles at the bottom middle (HUD.notify) on a soft band that fades out at both ends
	messageBox = make("CanvasGroup", {
		Name = "Subtitle",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -64),
		BackgroundTransparency = 1,
		GroupTransparency = 1,
		Visible = false,
		ZIndex = 5,
	}, gui)
	messageShade = make("Frame", {
		Name = "Shade",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, messageBox)
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.22, 0.45),
			NumberSequenceKeypoint.new(0.78, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, messageShade)
	speakerLabel = make("TextLabel", {
		Name = "Speaker",
		Position = UDim2.fromOffset(0, 8),
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		Font = SPEAKER_FONT,
		TextSize = SPEAKER_TEXT_SIZE,
		TextColor3 = Color3.fromRGB(176, 174, 168),
		Text = "",
		Visible = false,
		ZIndex = 6,
	}, messageBox)
	messageLabel = make("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = MESSAGE_FONT,
		TextSize = MESSAGE_TEXT_SIZE,
		TextWrapped = true,
		TextColor3 = WHITE,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.7,
		Text = "",
		ZIndex = 6,
	}, messageBox)

	-- Big title screen (intermission / end of night)
	titleBackdrop = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.15,
		Visible = false,
		ZIndex = 8,
	}, gui)
	-- typewriter title, a thin rule, then the handwritten line under it
	titleLabel = make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 80),
		Position = UDim2.fromScale(0, 0.32),
		BackgroundTransparency = 1,
		Font = TYPE_FONT,
		TextSize = 60,
		TextScaled = false,
		TextWrapped = true,
		TextColor3 = WHITE,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.6,
		Text = "",
		ZIndex = 9,
	}, titleBackdrop)
	local titleRule = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.32, 90),
		Size = UDim2.fromOffset(220, 1),
		BackgroundColor3 = Color3.fromRGB(205, 70, 60),
		BorderSizePixel = 0,
		ZIndex = 9,
	}, titleBackdrop)
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, titleRule)
	subtitleLabel = make("TextLabel", {
		Size = UDim2.new(0.8, 0, 0, 120),
		Position = UDim2.new(0.1, 0, 0.32, 104),
		BackgroundTransparency = 1,
		Font = HAND_FONT,
		TextSize = 26,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = Color3.fromRGB(214, 210, 202),
		Text = "",
		ZIndex = 9,
	}, titleBackdrop)

	make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.new(0.8, 0, 0, 30),
		Position = UDim2.new(0.5, 0, 1, -24),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextWrapped = true,
		TextColor3 = Color3.fromRGB(150, 148, 142),
		Text = "Sensitive to flashing light? Open the menu (top right) and turn on \"Reduce flashes\".",
		ZIndex = 9,
	}, titleBackdrop)

	-- Caught overlay
	downedOverlay = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(26, 2, 2),
		BackgroundTransparency = 0.3,
		Visible = false,
		ZIndex = 6,
	}, gui)
	make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.new(0.9, 0, 0, 70),
		Position = UDim2.new(0.5, 0, 0.3, 0),
		BackgroundTransparency = 1,
		Font = TYPE_FONT,
		TextSize = 56,
		TextColor3 = WHITE,
		TextStrokeColor3 = Color3.fromRGB(60, 0, 0),
		TextStrokeTransparency = 0.4,
		Text = "SHE TOOK YOU",
		ZIndex = 7,
	}, downedOverlay)
	make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.new(0.9, 0, 0, 26),
		Position = UDim2.new(0.5, 0, 0.3, 78),
		BackgroundTransparency = 1,
		Font = HAND_FONT,
		TextSize = 22,
		TextWrapped = true,
		TextColor3 = Color3.fromRGB(230, 205, 200),
		Text = "You are dead. Press REVIVE to come back.",
		ZIndex = 7,
	}, downedOverlay)
	reviveButton = make("TextButton", {
		Name = "ReviveButton",
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.fromOffset(200, 46),
		Position = UDim2.new(0.5, 0, 0.3, 124),
		BackgroundColor3 = Color3.fromRGB(150, 24, 20),
		BackgroundTransparency = 0.05,
		AutoButtonColor = true,
		Modal = true,
		Font = Enum.Font.GothamBold,
		TextSize = 17,
		TextColor3 = WHITE,
		Text = "REVIVE",
		ZIndex = 8,
	}, downedOverlay)
	corner(reviveButton, 4)
	make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = Color3.fromRGB(255, 200, 190),
		Transparency = 0.55,
		Thickness = 1,
	}, reviveButton)
	reviveCountdownLabel = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.new(0.9, 0, 0, 24),
		Position = UDim2.new(0.5, 0, 0.3, 184),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 15,
		TextWrapped = true,
		TextColor3 = Color3.fromRGB(255, 190, 190),
		Text = "",
		ZIndex = 7,
	}, downedOverlay)

	-- Hiding overlay: darker view, a quiet line and a small "[E] Come out" chip
	hiddenOverlay = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.55, -- light enough to see her feet when she comes
		Visible = false,
		ZIndex = 6,
	}, gui)
	hiddenHint = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.new(1, 0, 0, 30),
		Position = UDim2.new(0.5, 0, 1, -112),
		BackgroundTransparency = 1,
		Font = HAND_FONT,
		TextSize = 24,
		TextColor3 = Color3.fromRGB(225, 225, 230),
		TextStrokeTransparency = 0.5,
		Text = "Hiding. Stay quiet.",
		ZIndex = 7,
	}, hiddenOverlay)
	-- the same small dark box as a prompt (PromptUI): the key in a square, then the action
	local leaveButton = make("TextButton", {
		Name = "LeaveHideButton",
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.fromOffset(150, 44),
		Position = UDim2.new(0.5, 0, 1, -64),
		BackgroundColor3 = Color3.fromRGB(10, 10, 12),
		BackgroundTransparency = 0.28,
		Modal = true,
		Text = "",
		ZIndex = 8,
	}, hiddenOverlay)
	corner(leaveButton, 4)
	make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = WHITE,
		Transparency = 0.82,
		Thickness = 1,
	}, leaveButton)
	leaveKey = make("Frame", {
		Name = "Key",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 8, 0.5, 0),
		Size = UDim2.fromOffset(28, 28),
		BackgroundTransparency = 1,
		ZIndex = 9,
	}, leaveButton)
	corner(leaveKey, 3)
	make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = WHITE,
		Transparency = 0.1,
		Thickness = 1.5,
	}, leaveKey)
	make("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 15,
		TextColor3 = WHITE,
		Text = "E",
		ZIndex = 9,
	}, leaveKey)
	make("TextLabel", {
		Name = "Action",
		Position = UDim2.fromOffset(46, 0),
		Size = UDim2.new(1, -52, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 17,
		TextColor3 = WHITE,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Come out",
		ZIndex = 9,
	}, leaveButton)
	-- COME OUT button, or E anywhere while hidden (the Leave prompt only shows while you look at the spot)
	local leaveHide = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("LeaveHide") :: RemoteEvent
	leaveButton.Activated:Connect(function()
		leaveHide:FireServer()
	end)
	UserInputService.InputBegan:Connect(function(input, processed)
		if player:GetAttribute("Struggling") == true and not UserInputService:GetFocusedTextBox() then
			if input.KeyCode == Enum.KeyCode.E or input.KeyCode == Enum.KeyCode.ButtonX then
				local remotes = ReplicatedStorage:FindFirstChild("Remotes")
				local tap = remotes and remotes:FindFirstChild("StruggleTap")
				if tap and tap:IsA("RemoteEvent") then
					tap:FireServer()
				end
				return
			end
		end
		if not processed and input.KeyCode == Enum.KeyCode.E and player:GetAttribute("Hidden") == true then
			leaveHide:FireServer()
		end
		if not processed and input.KeyCode == LIST_KEY then
			listHeld = true
		end
	end)

	-- Struggle overlay: first grab from 10 PM (mash E or tap the big mobile button to break free)
	struggleOverlay = make("Frame", {
		Name = "StruggleOverlay",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(55, 0, 0),
		BackgroundTransparency = 0.65,
		Visible = false,
		ZIndex = 6,
	}, gui)
	make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.new(0.9, 0, 0, 62),
		Position = UDim2.new(0.5, 0, 1, -206),
		BackgroundTransparency = 1,
		Font = TYPE_FONT,
		TextSize = 52,
		TextColor3 = WHITE,
		TextStrokeColor3 = Color3.fromRGB(70, 0, 0),
		TextStrokeTransparency = 0.25,
		Text = "BREAK FREE!",
		ZIndex = 7,
	}, struggleOverlay)
	struggleHintLabel = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.new(0.9, 0, 0, 24),
		Position = UDim2.new(0.5, 0, 1, -180),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 16,
		TextColor3 = Color3.fromRGB(255, 200, 160),
		TextStrokeTransparency = 0.4,
		Text = "MASH [E]!",
		ZIndex = 7,
	}, struggleOverlay)
	local struggleBarBg = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -156),
		Size = UDim2.fromOffset(260, 10),
		BackgroundColor3 = Color3.fromRGB(16, 12, 14),
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		ZIndex = 7,
	}, struggleOverlay)
	corner(struggleBarBg, 2)
	make("UIStroke", { Color = Color3.fromRGB(220, 150, 150), Thickness = 1.5, Transparency = 0.4 }, struggleBarBg)
	struggleBarFill = make("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.fromRGB(240, 85, 85),
		BorderSizePixel = 0,
		ZIndex = 8,
	}, struggleBarBg)
	corner(struggleBarFill, 2)
	struggleButton = make("TextButton", {
		Name = "StruggleButton",
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.fromOffset(200, 76),
		Position = UDim2.new(0.5, 0, 1, -56),
		BackgroundColor3 = Color3.fromRGB(165, 28, 28),
		BackgroundTransparency = 0.1,
		AutoButtonColor = true,
		Modal = true,
		Font = Enum.Font.GothamBold,
		TextSize = 20,
		TextColor3 = Color3.fromRGB(255, 244, 244),
		Text = "TAP / [E]",
		ZIndex = 8,
	}, struggleOverlay)
	corner(struggleButton, 6)
	make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = Color3.fromRGB(255, 215, 215),
		Transparency = 0.3,
		Thickness = 2,
	}, struggleButton)
	UserInputService.InputEnded:Connect(function(input)
		if input.KeyCode == LIST_KEY then
			listHeld = false
		end
	end)

	local function layoutPanels()
		-- Both rectangles share an origin, so subtracting them accounts for device insets once.
		local hudRect = GuiService:GetInsetArea(gui.ScreenInsets)
		local safeRect = GuiService:GetInsetArea(Enum.ScreenInsets.CoreUISafeInsets)
		local topLeft = safeRect.Min - hudRect.Min
		local width = math.max(0, safeRect.Width - 2 * PANEL_MARGIN)
		local height = math.max(0, safeRect.Height - PANEL_GAP - PANEL_MARGIN)
		panelArea.Position = UDim2.fromOffset(topLeft.X + PANEL_MARGIN, topLeft.Y + PANEL_GAP)
		panelArea.Size = UDim2.fromOffset(width, height)

		-- the objective stays clear of the clock on the right (and of the same space on the left)
		local objWidth = math.max(MIN_OBJECTIVE_WIDTH, math.min(OBJECTIVE_WIDTH, width - 2 * (CLOCK_WIDTH + PANEL_GAP)))
		objFrame.Size = UDim2.fromOffset(objWidth, 0)

		local right = topLeft.X + PANEL_MARGIN + width
		local menuTop = topLeft.Y + PANEL_GAP + CLOCK_HEIGHT
		menuButton.Position = UDim2.fromOffset(right, menuTop)
		menuFrame.Position = UDim2.fromOffset(right, menuTop + MENU_BUTTON + 6)

		controlsHint.Size = UDim2.fromOffset(math.min(HINT_WIDTH, math.max(0, width - BARS_WIDTH - PANEL_GAP)), 16)
	end

	local function updateControlsHint(inputType: Enum.UserInputType)
		local inputName = inputType.Name
		leaveKey.Visible = inputType ~= Enum.UserInputType.Touch and string.sub(inputName, 1, 7) ~= "Gamepad"
		if inputType == Enum.UserInputType.Touch then
			controlsHint.Visible = false
		elseif string.sub(inputName, 1, 7) == "Gamepad"
			or (UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled and not UserInputService.TouchEnabled)
		then
			controlsHint.Text = string.format(
				"%s torch    %s run    %s interact",
				gamepadButtonName(Enum.KeyCode.ButtonY),
				gamepadButtonName(Enum.KeyCode.ButtonL3),
				gamepadButtonName(Enum.KeyCode.ButtonX)
			)
			controlsHint.Visible = true
		else
			controlsHint.Text = "F torch    Shift run    E interact    J objectives"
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

local function refreshReviveCountdown()
	local untilTime = gameState:GetAttribute("ReviveUntil")
	local now = workspace:GetServerTimeNow()
	if typeof(untilTime) == "number" and untilTime > now then
		local secondsLeft = math.ceil(untilTime - now)
		reviveCountdownLabel.Text = string.format("Everyone is gone. Revive in %d s or the night is lost.", secondsLeft)
	else
		reviveCountdownLabel.Text = ""
	end
end

local lastPhase: string? = nil
local hintUntil = 0

local function refreshAll()
	clockLabel.Text = formatClock(gameState:GetAttribute("Clock") or 0)
	refreshObjective()
	local phase = gameState:GetAttribute("Phase")
	if phase ~= lastPhase then
		lastPhase = phase
		if phase == "Playing" then
			hintUntil = os.clock() + HINT_SECONDS
		end
	end
	local title = gameState:GetAttribute("Title") or ""
	titleBackdrop.Visible = title ~= "" and phase ~= "Playing"
	titleLabel.Text = title
	subtitleLabel.Text = gameState:GetAttribute("Subtitle") or ""
	downedOverlay.Visible = player:GetAttribute("Downed") == true and phase == "Playing"
	healthBars.Visible = phase == "Playing"
	HUD.setHealth(
		if player:GetAttribute("Downed") == true then 0 elseif player:GetAttribute("StruggleUsed") == true then 0.5 else 1
	)
	refreshReviveCountdown()
	local struggling = player:GetAttribute("Struggling") == true and phase == "Playing" and player:GetAttribute("Downed") ~= true
	struggleOverlay.Visible = struggling
	if struggling then
		local prog = math.clamp(tonumber(player:GetAttribute("StruggleProgress")) or 0, 0, 1)
		struggleBarFill.Size = UDim2.fromScale(prog, 1)
		local lastInput = UserInputService:GetLastInputType()
		if lastInput == Enum.UserInputType.Touch then
			struggleHintLabel.Text = "TAP FAST!"
			struggleButton.Text = "TAP!"
		elseif string.find(lastInput.Name, "Gamepad") then
			struggleHintLabel.Text = string.format("MASH (%s)!", gamepadButtonName(Enum.KeyCode.ButtonX))
			struggleButton.Text = string.format("MASH (%s)", gamepadButtonName(Enum.KeyCode.ButtonX))
		else
			struggleHintLabel.Text = "MASH [E]!"
			struggleButton.Text = "MASH [E]"
		end
	end
	hiddenOverlay.Visible = player:GetAttribute("Hidden") == true
	-- COME OUT hides while she searches your spot (it would cover the HOLD BREATH button)
	local leaveBtn = hiddenOverlay:FindFirstChild("LeaveHideButton") :: GuiObject?
	if leaveBtn then
		leaveBtn.Visible = player:GetAttribute("BreathSearch") ~= true
	end
	-- while she searches the spot, the hold-breath screen (Breath.luau) stands where the hint is
	hiddenHint.Visible = player:GetAttribute("BreathSearch") ~= true
	-- ...and messages move up above its HOLD word or struggle button so nothing covers them
	messageBox.Position = if player:GetAttribute("BreathSearch") == true or struggling
		then UDim2.new(0.5, 0, 1, -246)
		else UDim2.new(0.5, 0, 1, -64)
	flashButton.Text = if player:GetAttribute("ReduceFlashes") == true then "Reduce flashes: ON" else "Reduce flashes: OFF"
end

function HUD.init()
	build()
	gameState.AttributeChanged:Connect(refreshAll)
	player.AttributeChanged:Connect(refreshAll)
	refreshAll()

	task.spawn(function()
		while gui.Parent do
			if downedOverlay.Visible then
				refreshReviveCountdown()
			end
			if not gui.Enabled then
				-- the intro cutscene hides the HUD: start these timers when it shows again
				if lastPhase == "Playing" then
					hintUntil = os.clock() + HINT_SECONDS
				end
				if listShownUntil > os.clock() then
					listShownUntil = os.clock() + LIST_SHOW_SECONDS
				end
			end
			-- the full objectives list: for a few seconds after it changes, or while J is held
			setListShown(listHeld or os.clock() < listShownUntil)
			-- the controls line fades away a while after the night starts
			local hintGoal = if lastPhase == "Playing" and os.clock() < hintUntil then 0.3 else 1
			controlsHint.TextTransparency += (hintGoal - controlsHint.TextTransparency) * 0.15
			controlsHint.TextStrokeTransparency = math.max(0.7, controlsHint.TextTransparency)
			task.wait(0.1)
		end
	end)

	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local struggleTap = remotes:WaitForChild("StruggleTap") :: RemoteEvent
	struggleButton.Activated:Connect(function()
		if player:GetAttribute("Struggling") == true then
			struggleTap:FireServer()
		end
	end)
	remotes:WaitForChild("Notify").OnClientEvent:Connect(function(text, style)
		HUD.notify(text, style)
	end)
	local reviveRequest = remotes:WaitForChild("ReviveRequest") :: RemoteEvent
	reviveButton.Activated:Connect(function()
		reviveRequest:FireServer()
	end)
	local reviveProductId = Config.Player.ReviveProductId
	if reviveProductId ~= 0 then
		task.spawn(function()
			local ok, info = pcall(function()
				return MarketplaceService:GetProductInfo(reviveProductId, Enum.InfoType.Product)
			end)
			if ok and typeof(info) == "table" and typeof(info.PriceInRobux) == "number" then
				reviveButton.Text = string.format("REVIVE  R$ %d", info.PriceInRobux)
			else
				reviveButton.Text = "REVIVE"
			end
		end)
	end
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
			lobbyButton.Text = "Back to lobby"
			backToLobby:FireServer()
			return
		end
		armedUntil = now + 3
		lobbyButton.Text = "Tap again to leave"
		task.delay(3, function()
			if os.clock() >= armedUntil then
				lobbyButton.Text = "Back to lobby"
			end
		end)
	end)
end

return HUD
