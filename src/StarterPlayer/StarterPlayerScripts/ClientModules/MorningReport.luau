-- MorningReport: the card after a night, over the HUD's own title screen (the HUD is not disabled:
-- an opaque backdrop covers it). The look is a film's end screen, the HUD's style: a dark screen, no
-- box; a typewriter title, the time in handwriting, a tilted ink stamp (NEW BEST, FIRST LAMP!, TO-LET),
-- a thin rule, then the rows (dim name, bright value, a faint line under each) and square buttons. Built on show(report), destroyed on hide(); every connection is
-- kept and dropped. LampFinale (client) decides when: a win after the lamp film, a loss 2.5 s
-- after the HUD's MIDNIGHT / SHE TOOK EVERYONE title, closed when the next night starts.
--   win:  MORNING  NIGHT 1 / The lamp was lit. / at 11:03 PM / a stamp (NEW BEST, FIRST LAMP!, or
--         your best) / took, routines, hands on the lamp, taken and back
--   loss: NIGHT 1 / Midnight. or She took everyone. / why / a TO-LET stamp / routines, lamp items (a
--         mark AND a word), how far the ring got, how long you lasted, taken and back / one tip
-- Buttons: LOBBY (tap twice), Flashes ON/OFF (the Reduce flashes setting), HIDE (a SHOW REPORT
-- pill, or the R key, brings it back). The card's buttons are Modal (they free the locked
-- first-person mouse while the card is open); the pill is not, so a hidden card leaves mouse-look on. Footer: "Next night in N s" (GameState NextNightAt), or the latest server
-- message for 6 s. Names are TextLabels only, never RichText.
-- The report table is the one LampFinale.luau (client) has already checked (Report JSON v1).
-- Studio: workspace attribute LampCardTest = "win", "win_best", "midnight", "caught" shows a
-- sample card (your name + "Player2"); "off" hides it.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local SoundUtil = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SoundUtil"))
local FinaleUI = require(script.Parent:WaitForChild("FinaleUI"))

local P = FinaleUI.PALETTE
local cfg = FinaleUI.cfg
local make = FinaleUI.make
local label = FinaleUI.label
local player = Players.LocalPlayer

local MorningReport = {}

-- test override for the stamp: { kind = "new" | "best" | "none", prev = number?, best = number? }
type Stamp = { kind: string, prev: number?, best: number? }

local BASE_W, BASE_H = 660, 470
local PAD = 18
local LABEL_W = 236
local ROW_H = 34
local TYPE_FONT = Enum.Font.SpecialElite -- typewriter (the HUD's titles)
local HAND_FONT = Enum.Font.Kalam -- handwriting (the HUD's objective)
local FOOTER_H = 28
local BUTTON_GAP = 12
local BUTTON_WIDTHS = { 190, 200, 130 } -- LOBBY, Flashes, HIDE
local ITEM_NAMES = { { "Key", "Key" }, { "Oil", "Oil" }, { "Matches", "Matches" } }
local SHOW_ACTION = "Flat404ShowReport"
local SHOW_KEY = Enum.KeyCode.R -- reopens a hidden card (the pill is not Modal, so the mouse stays locked)

local gui: ScreenGui? = nil
local conns: { RBXScriptConnection } = {}
local stops: { () -> () } = {}
local token = 0

local function remote(name: string): RemoteEvent?
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	local r = folder and folder:FindFirstChild(name)
	if r and r:IsA("RemoteEvent") then
		return r
	end
	return nil
end

function MorningReport.isOpen(): boolean
	return gui ~= nil
end

function MorningReport.hide()
	token += 1
	for _, conn in conns do
		conn:Disconnect()
	end
	table.clear(conns)
	for _, stop in stops do
		pcall(stop)
	end
	table.clear(stops)
	if gui then
		gui:Destroy()
		gui = nil
	end
end

-- ROWS ----------------------------------------------------------------------------------------------

local function row(parent: Instance, order: number, name: string, value: string, tall: boolean?): Frame
	local frame = make("Frame", {
		Name = "Row",
		LayoutOrder = order,
		Size = UDim2.new(1, -8, 0, if tall then ROW_H * 2 else ROW_H),
		BackgroundTransparency = 1,
	}, parent)
	label(frame, {
		Name = "Label",
		Position = UDim2.fromOffset(0, 4),
		Size = UDim2.new(0, LABEL_W, 0, ROW_H - 4),
		TextColor3 = P.DIM,
		TextSize = 24,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = name,
	})
	label(frame, {
		Name = "Value",
		Position = UDim2.fromOffset(LABEL_W + 10, 3),
		Size = UDim2.new(1, -(LABEL_W + 10), 1, -3),
		Font = Enum.Font.GothamBold,
		TextColor3 = P.CREAM,
		TextSize = 26,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = tall == true,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = value,
	})
	make("Frame", {
		Name = "Rule",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = P.CREAM,
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
	}, frame)
	return frame
end

local function line(parent: Instance, order: number, text: string, color: Color3?, wrapped: boolean?): TextLabel
	return label(parent, {
		Name = "Line",
		LayoutOrder = order,
		Size = UDim2.new(1, -8, 0, if wrapped then 0 else ROW_H),
		AutomaticSize = if wrapped then Enum.AutomaticSize.Y else Enum.AutomaticSize.None,
		TextColor3 = color or P.CREAM,
		TextSize = 24,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = wrapped == true,
		TextTruncate = if wrapped then Enum.TextTruncate.None else Enum.TextTruncate.AtEnd,
		Text = text,
	})
end

local function takenRows(body: Instance, order: number, report: any): number
	if report.taken <= 0 then
		line(body, order, "Nobody was caught!", P.GOLD)
		return order + 1
	end
	row(body, order, "Taken by her", tostring(report.taken))
	row(body, order + 1, "Back on their feet", tostring(report.back))
	return order + 2
end

-- THE STAMP -----------------------------------------------------------------------------------------

local function readStamp(report: any, override: Stamp?): Stamp
	if override then
		return override
	end
	local newId = player:GetAttribute("LampNewBestId")
	if report.result == "win" and typeof(newId) == "number" and newId == report.id then
		local prev = player:GetAttribute("LampBestPrev")
		return { kind = "new", prev = if typeof(prev) == "number" then prev else 0 }
	end
	local best = player:GetAttribute("LampBest")
	if typeof(best) == "number" and best > 0 then
		return { kind = "best", best = best }
	end
	return { kind = "none" }
end

-- An ink stamp, tilted: red letters in a red double frame on nothing (the dark shows through).
local function inkStamp(parent: Instance, words: string, small: string?, rotation: number): Frame
	local frame = make("Frame", {
		Name = "Stamp",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -4, 0, 6),
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		BackgroundColor3 = P.RED,
		BackgroundTransparency = 0.9,
		BorderSizePixel = 0,
		Rotation = rotation,
	}, parent)
	make("UICorner", { CornerRadius = UDim.new(0, 3) }, frame)
	make("UIStroke", { Color = P.RED, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, frame)
	make("UIPadding", {
		PaddingLeft = UDim.new(0, 14),
		PaddingRight = UDim.new(0, 14),
		PaddingTop = UDim.new(0, 4),
		PaddingBottom = UDim.new(0, 6),
	}, frame)
	make("UIListLayout", {
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, frame)
	make("TextLabel", {
		Name = "Words",
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 40),
		BackgroundTransparency = 1,
		Font = TYPE_FONT,
		TextSize = 34,
		TextColor3 = Color3.fromRGB(226, 64, 52),
		RichText = false,
		Text = words,
	}, frame)
	if small then
		make("TextLabel", {
			Name = "Was",
			LayoutOrder = 2,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 26),
			BackgroundTransparency = 1,
			Font = TYPE_FONT,
			TextSize = 24,
			TextColor3 = Color3.fromRGB(226, 64, 52),
			RichText = false,
			Text = small,
		}, frame)
	end
	return frame
end

local function drawStamp(holder: Frame, stamp: Stamp, celebrate: boolean)
	holder:ClearAllChildren()
	if stamp.kind == "new" then
		local first = (stamp.prev or 0) <= 0
		local frame = inkStamp(
			holder,
			if first then "FIRST LAMP!" else "NEW BEST",
			if first then nil else "was " .. FinaleUI.formatClock(stamp.prev or 0),
			-8
		)
		if celebrate then
			SoundUtil.playOnce(SoundService, "WindowBang", { Volume = 0.35 })
			if not FinaleUI.reduced() then
				local pop = make("UIScale", { Scale = 1.6 }, frame)
				TweenService:Create(pop, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
			end
		end
	elseif stamp.kind == "best" and stamp.best then
		label(holder, {
			Name = "BestWord",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -4, 0, 10),
			Size = UDim2.fromOffset(220, 28),
			TextColor3 = P.DIM,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextWrapped = false,
			Text = "Your best",
		})
		label(holder, {
			Name = "Best",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -4, 0, 40),
			Size = UDim2.fromOffset(220, 36),
			Font = HAND_FONT,
			TextSize = 32,
			TextColor3 = P.CREAM,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextWrapped = false,
			Text = FinaleUI.formatClock(stamp.best),
		})
	end
end

-- THE CARD -----------------------------------------------------------------------------------------

local function nightWord(report: any): string
	local n = tonumber(report.night)
	return if n and n >= 1 then string.format("NIGHT %d", math.floor(n)) else "TONIGHT"
end

-- The left side of the header: a small kicker, the big typewriter line, the handwritten line.
local function headerWords(header: Frame, kicker: string, title: string, under: string, underColor: Color3, rightRoom: number)
	local words = make("Frame", {
		Name = "Words",
		Size = UDim2.new(1, -rightRoom, 1, 0),
		BackgroundTransparency = 1,
	}, header)
	label(words, {
		Name = "Kicker",
		Size = UDim2.new(1, 0, 0, 28),
		Font = TYPE_FONT,
		TextColor3 = P.DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = false,
		Text = kicker,
	})
	local big = label(words, {
		Name = "Title",
		Position = UDim2.fromOffset(0, 30),
		Size = UDim2.new(1, 0, 0, 52),
		Font = TYPE_FONT,
		TextSize = 46,
		TextScaled = true,
		TextWrapped = false,
		TextColor3 = P.WHITE,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = title,
	})
	make("UITextSizeConstraint", { MinTextSize = 26, MaxTextSize = 46 }, big)
	label(words, {
		Name = "Under",
		Position = UDim2.fromOffset(0, 82),
		Size = UDim2.new(1, 0, 0, 44),
		Font = HAND_FONT,
		TextSize = 36,
		TextColor3 = underColor,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = under,
	})
	return words
end

local function headerWin(header: Frame, report: any, override: Stamp?)
	headerWords(
		header,
		"MORNING  \u{00B7}  " .. nightWord(report),
		"The lamp was lit.",
		if report.litClock then "at " .. FinaleUI.formatClock(report.litClock) else "before midnight",
		P.GOLD,
		230
	)
	local holder = make("Frame", {
		Name = "StampHolder",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, 230, 1, 0),
		BackgroundTransparency = 1,
	}, header)
	local shown = readStamp(report, override)
	drawStamp(holder, shown, shown.kind == "new")
	if override then
		return
	end
	-- the best time can land a moment after the card (a DataStore reply)
	local function restamp()
		local now = readStamp(report, nil)
		if now.kind ~= shown.kind or now.prev ~= shown.prev or now.best ~= shown.best then
			local celebrate = now.kind == "new" and shown.kind ~= "new"
			shown = now
			drawStamp(holder, now, celebrate)
		end
	end
	for _, name in { "LampNewBestId", "LampBestPrev", "LampBest" } do
		table.insert(conns, player:GetAttributeChangedSignal(name):Connect(restamp))
	end
end

-- Returns the TO-LET stamp (layout() hides it on a narrow card).
local function headerLoss(header: Frame, report: any): Frame
	local caught = report.result == "caught"
	headerWords(
		header,
		"MORNING  \u{00B7}  " .. nightWord(report),
		if caught then "She took everyone." else "Midnight.",
		if caught then "Nobody was left to light the lamp." else "The wick stayed cold.",
		P.DIM,
		200
	)
	local holder = make("Frame", {
		Name = "ToLetHolder",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, 200, 1, 0),
		BackgroundTransparency = 1,
	}, header)
	inkStamp(holder, "TO-LET", "FLAT 404", 6)
	return holder
end

local function bodyWin(body: Instance, report: any)
	row(body, 1, "Took", FinaleUI.formatDuration(report.realSeconds))
	row(body, 2, "Routines", string.format("%d / %d", report.routinesDone, report.routinesTotal))
	local names = {}
	for _, hand in report.hands do
		table.insert(names, hand.n)
	end
	local who = if report.source == "family" and #names > 0 then table.concat(names, ", ") else "The family"
	row(body, 3, "Hands on the lamp", who, utf8.len(who) ~= nil and (utf8.len(who) :: number) > 24)
	local order = takenRows(body, 4, report)
	-- (a family lamp is not counted when admin tools were used in a live game; an admin win never is)
	if report.record == false and (report.source == "family" or report.source == "admin") then
		line(body, order, "Admin tools were used tonight: no record kept.", P.DIM, true)
	end
end

local function bodyLoss(body: Instance, report: any)
	row(body, 1, "Routines", string.format("%d / %d", report.routinesDone, report.routinesTotal))
	local order = 2
	for _, pair in ITEM_NAMES do
		local item = report.items[pair[1]]
		local text
		if item and item.found then
			text = "\u{2713} " .. pair[2] .. (if item.by ~= "" then " - found by " .. item.by else " - found")
		else
			text = "\u{00D7} " .. pair[2] .. " - not found" -- U+2717 has no glyph in the card's font
		end
		line(body, order, text, if item and item.found then P.CREAM else P.DIM)
		order += 1
	end
	if report.peak > 0 then
		line(body, order, string.format("The lamp ring reached %d%%", report.peak), P.GOLD)
		order += 1
	end
	row(body, order, "You lasted", FinaleUI.formatDuration(report.realSeconds))
	order = takenRows(body, order + 1, report)
	if report.tip ~= "" then
		local box = make("Frame", {
			Name = "Tip",
			LayoutOrder = order,
			Size = UDim2.new(1, -8, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
		}, body)
		make("Frame", {
			Name = "Bar",
			Size = UDim2.new(0, 3, 1, 0),
			BackgroundColor3 = P.GOLD,
			BorderSizePixel = 0,
		}, box)
		make("UIPadding", {
			PaddingLeft = UDim.new(0, 14),
			PaddingTop = UDim.new(0, 6),
			PaddingBottom = UDim.new(0, 6),
		}, box)
		label(box, {
			Name = "Text",
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Font = HAND_FONT,
			TextSize = 28,
			TextColor3 = P.GOLD,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = report.tip,
		})
	end
end

-- report = a checked Report v1 table; stampOverride is for the Studio test only.
function MorningReport.show(report: any, stampOverride: Stamp?)
	MorningReport.hide()
	local myToken = token
	local isWin = report.result == "win"

	local screen = make("ScreenGui", {
		Name = "Flat404Report",
		DisplayOrder = cfg("CardDisplayOrder", 45), -- above the HUD (0) and Breath (25), below Admin (50)
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	-- a plain black screen, like the end of a film
	local backdrop = make("Frame", {
		Name = "Backdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(6, 6, 8),
		BorderSizePixel = 0,
		Active = true, -- covers the HUD's title screen and its buttons
	}, screen)

	local card = make("Frame", {
		Name = "Card",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(BASE_W, BASE_H),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, screen)

	local HEADER_H = 128
	local header = make("Frame", {
		Name = "Header",
		Position = UDim2.fromOffset(PAD, PAD - 4),
		Size = UDim2.new(1, -2 * PAD, 0, HEADER_H),
		BackgroundTransparency = 1,
	}, card)
	local board: Frame? = nil
	if isWin then
		headerWin(header, report, stampOverride)
	else
		board = headerLoss(header, report)
	end

	local rule = make("Frame", {
		Name = "Rule",
		Position = UDim2.fromOffset(PAD, PAD - 4 + HEADER_H + 2),
		Size = UDim2.new(1, -2 * PAD, 0, 1),
		BackgroundColor3 = P.CREAM,
		BorderSizePixel = 0,
	}, card)
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.3),
			NumberSequenceKeypoint.new(0.7, 0.6),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, rule)

	local body = make("ScrollingFrame", {
		Name = "Rows",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = P.DIM,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, card)
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, body)
	if isWin then
		bodyWin(body, report)
	else
		bodyLoss(body, report)
	end

	local buttons = make("Frame", {
		Name = "Buttons",
		BackgroundTransparency = 1,
	}, card)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, BUTTON_GAP),
		Wraps = true,
	}, buttons)
	-- Modal: the game camera is LockFirstPerson, so a desktop mouse sits locked in the middle of the
	-- screen; a visible Modal button frees it, exactly while the card is open
	local lobby = FinaleUI.bigButton(buttons, "LOBBY", BUTTON_WIDTHS[1])
	lobby.LayoutOrder = 1
	lobby.Modal = true
	local flashes = FinaleUI.bigButton(buttons, "Flashes: ON", BUTTON_WIDTHS[2])
	flashes.LayoutOrder = 2
	flashes.Modal = true
	local hideButton = FinaleUI.bigButton(buttons, "HIDE", BUTTON_WIDTHS[3])
	hideButton.LayoutOrder = 3
	hideButton.Modal = true

	local footer = label(card, {
		Name = "Footer",
		Font = HAND_FONT,
		TextColor3 = P.DIM,
		TextSize = 26,
		TextWrapped = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = "",
	})

	-- (the pill sits in its own holder: the button already has a UIScale for its press squash)
	local pillHolder = make("Frame", {
		Name = "ShowReportHolder",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -24),
		Size = UDim2.fromOffset(240, 58),
		BackgroundTransparency = 1,
		Visible = false,
	}, screen)
	local pill = FinaleUI.bigButton(pillHolder, if UserInputService.KeyboardEnabled then "SHOW REPORT (R)" else "SHOW REPORT", 240)
	pill.Name = "ShowReport"

	-- fit the card to the screen: scale first (text never under ~20 px), then the card's own size
	local rowWidth = BUTTON_WIDTHS[1] + BUTTON_WIDTHS[2] + BUTTON_WIDTHS[3] + 2 * BUTTON_GAP
	local function layout(vp: Vector2): number
		local lo = FinaleUI.minScale(vp) -- smaller on a landscape phone, so more rows fit
		local hi = cfg("UIMaxScale", 1.3)
		local s = math.clamp(math.min(0.94 * vp.X / BASE_W, 0.9 * vp.Y / BASE_H), lo, math.max(lo, hi))
		local w = math.min(BASE_W, 0.96 * vp.X / s)
		local h = math.min(BASE_H, 0.94 * vp.Y / s)
		card.Size = UDim2.fromOffset(w, h)
		local inner = w - 2 * PAD
		local buttonsH = if inner >= rowWidth then 58 else 58 * 2 + BUTTON_GAP
		buttons.Position = UDim2.new(0, PAD, 1, -(PAD + FOOTER_H + 6 + buttonsH))
		buttons.Size = UDim2.new(1, -2 * PAD, 0, buttonsH)
		footer.Position = UDim2.new(0, PAD, 1, -(PAD + FOOTER_H))
		footer.Size = UDim2.new(1, -2 * PAD, 0, FOOTER_H)
		local top = PAD - 4 + HEADER_H + 12
		body.Position = UDim2.fromOffset(PAD, top)
		body.Size = UDim2.new(1, -2 * PAD, 1, -(top + 8 + buttonsH + 6 + FOOTER_H + PAD))
		-- a narrow card has no room for the TO-LET stamp beside the words
		if board then
			board.Visible = inner >= 470
			local words = header:FindFirstChild("Words")
			if words and words:IsA("Frame") then
				words.Size = UDim2.new(1, if board.Visible then -200 else 0, 1, 0)
			end
		end
		return s
	end
	table.insert(stops, FinaleUI.scaleWith(card, layout, true))
	table.insert(stops, FinaleUI.scaleWith(pillHolder, function(vp: Vector2): number
		return math.min(vp.X / 900, vp.Y / 560)
	end))

	-- LOBBY: the first tap asks, a second tap within LobbyConfirmSeconds leaves
	local confirmSeconds = cfg("LobbyConfirmSeconds", 3)
	local armedUntil, leavingUntil = 0, 0
	table.insert(conns, lobby.Activated:Connect(function()
		local now = os.clock()
		if now < leavingUntil then
			return
		end
		if now < armedUntil then
			armedUntil = 0
			leavingUntil = now + 6
			lobby.Text = "LEAVING..."
			lobby.AutoButtonColor = false
			local backToLobby = remote("BackToLobby")
			if backToLobby then
				backToLobby:FireServer()
			end
			task.delay(6, function()
				if token == myToken and lobby.Parent then
					lobby.Text = "LOBBY"
					lobby.AutoButtonColor = true
				end
			end)
			return
		end
		armedUntil = now + confirmSeconds
		lobby.Text = "TAP AGAIN TO LEAVE"
		task.delay(confirmSeconds, function()
			if token == myToken and lobby.Parent and os.clock() >= armedUntil and os.clock() >= leavingUntil then
				lobby.Text = "LOBBY"
			end
		end)
	end))

	-- Flashes: ON = normal, OFF = Reduce flashes (the server keeps the choice: Settings.luau)
	local function flashText()
		flashes.Text = if FinaleUI.reduced() then "Flashes: OFF" else "Flashes: ON"
	end
	flashText()
	table.insert(conns, player:GetAttributeChangedSignal("ReduceFlashes"):Connect(flashText))
	table.insert(conns, flashes.Activated:Connect(function()
		local setSetting = remote("SetSetting")
		if setSetting then
			setSetting:FireServer("ReduceFlashes", not FinaleUI.reduced())
		end
	end))

	-- HIDE / SHOW REPORT
	local function collapse(hidden: boolean)
		backdrop.Visible = not hidden
		card.Visible = not hidden
		pillHolder.Visible = hidden
	end
	table.insert(conns, hideButton.Activated:Connect(function()
		collapse(true)
	end))
	table.insert(conns, pill.Activated:Connect(function()
		collapse(false)
	end))
	-- a desktop mouse cannot reach the pill (it stays locked while the card is hidden): the R key
	ContextActionService:BindAction(SHOW_ACTION, function(_, state)
		if state == Enum.UserInputState.Begin and token == myToken and pillHolder.Visible then
			collapse(false)
			return Enum.ContextActionResult.Sink
		end
		return Enum.ContextActionResult.Pass
	end, false, SHOW_KEY)
	table.insert(stops, function()
		ContextActionService:UnbindAction(SHOW_ACTION)
	end)

	-- footer: the countdown, or the latest server message for a few seconds
	local notifyText, notifyUntil = "", 0
	local notify = remote("Notify")
	if notify then
		table.insert(conns, notify.OnClientEvent:Connect(function(text: any)
			if typeof(text) == "string" and text ~= "" then
				notifyText = FinaleUI.cut(text, 160)
				notifyUntil = os.clock() + 6
			end
		end))
	end
	local gameState = FinaleUI.gameState()
	task.spawn(function()
		while token == myToken and footer.Parent do
			local text = ""
			if os.clock() < notifyUntil then
				text = notifyText
			else
				local nextAt = gameState:GetAttribute("NextNightAt")
				if typeof(nextAt) == "number" and nextAt > 0 then
					local left = math.ceil(nextAt - FinaleUI.serverNow())
					text = if left > 0 then string.format("Next night in %d s", left) else "Next night is starting..."
				end
			end
			if footer.Text ~= text then
				footer.Text = text
			end
			task.wait(0.25)
		end
	end)

	screen.Parent = player:WaitForChild("PlayerGui")
	gui = screen
end

-- STUDIO -------------------------------------------------------------------------------------------

local function sample(kind: string): (any, Stamp?)
	local me = FinaleUI.cut(player.DisplayName, 40)
	local now = FinaleUI.serverNow()
	local win = kind == "win" or kind == "win_best"
	local report = {
		v = 1,
		id = -1,
		night = 1,
		result = if win then "win" else kind,
		source = if win then "family" else "",
		litClock = if win then 23 * 60 + 3.4 else nil,
		endClock = if win then 23 * 60 + 4 else (if kind == "midnight" then 1440 else 22 * 60 + 41),
		realSeconds = if win then 581 else 1025,
		routinesDone = if win then 6 else 4,
		routinesTotal = 6,
		items = {
			Key = { found = true, by = me },
			Oil = { found = win, by = if win then "Player2" else "" },
			Matches = { found = win, by = if win then me else "" },
		},
		hands = if win then { { n = me, s = 4 }, { n = "Player2", s = 2 } } else {},
		taken = if kind == "caught" then 2 else 1,
		back = if kind == "caught" then 0 else 1,
		peak = if win then 100 else 63,
		record = win,
		tip = if win then "" else "Tip: find the MATCHBOX before you go to the lamp.",
		endedAt = now,
	}
	local stamp: Stamp? = nil
	if kind == "win_best" then
		stamp = { kind = "new", prev = 23 * 60 + 10.2 }
	elseif kind == "win" then
		stamp = { kind = "best", best = 22 * 60 + 52.5 }
	end
	return report, stamp
end

-- Studio only: LampCardTest.
function MorningReport.init()
	if not FinaleUI.isStudio() then
		return
	end
	workspace:GetAttributeChangedSignal("LampCardTest"):Connect(function()
		local value = workspace:GetAttribute("LampCardTest")
		if value == "win" or value == "win_best" or value == "midnight" or value == "caught" then
			local report, stamp = sample(value)
			MorningReport.show(report, stamp)
		else
			MorningReport.hide()
		end
	end)
end

return MorningReport
