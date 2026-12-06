-- LampRing: the family's shared lamp ring, bottom centre of every screen, while the lamp is being lit.
-- The server (ServerScriptService/Modules/LampFinale.luau) owns the fill; this only draws the
-- GameState attribute LampMeter (JSON v1: p at server time `at`, rate per second, hands, need, ready,
-- missing, jobsLeft, parked, releaseAt), extrapolated each frame:
--     progress = clamp(p + rate * (serverNow - at), 0, 1)
-- It shows while a night is on, LampMode is "team", the flame has not caught (LampLitAt == 0), you
-- are not downed, struggling or holding your breath (those screens need the middle) and either
-- hands are on the lamp, the ring holds some fill, or the lamp prompt is shown on this screen.
-- Two layouts: TALL (the dial over the words) where it stays in the lower 55% of the screen, else
-- WIDE (a low strip, the dial left of the words: phones, 720p/768p laptops). Either one is moved
-- left when needed so its right edge clears the touch buttons (Sprint/Cam/Torch).
--   * 24 beads round a dial: a FULL bead is a bigger solid gold dot, an EMPTY one a small hollow ring
--     (shape and fill carry the meaning, not colour); seconds left (or %) in the middle
--   * "Hands on the lamp 2 / 3" with pips, and one plain line for what to do right now
--   * a steady ember glow at the wick and a slight dimming of the screen as the ring fills
--   * one near lightning strike the first time she is parked at the door in a night (Weather.luau
--     softens it with Reduce flashes)
-- RenderStepped runs only while the ring is up. Studio: workspace attribute LampRingTest = a number
-- 0-1 previews the ring at that fill, "near" previews the not-ready panel, nil = live.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local FinaleUI = require(script.Parent:WaitForChild("FinaleUI"))

local P = FinaleUI.PALETTE
local cfg = FinaleUI.cfg
local make = FinaleUI.make
local player = Players.LocalPlayer

local LampRing = {}

type Meter = {
	p: number,
	at: number,
	rate: number,
	hands: number,
	need: number,
	ready: boolean,
	missing: { string },
	jobsLeft: number,
	parked: boolean,
	releaseAt: number,
}

local BEADS = 24
local PIPS = 4
local PRESS_HINT_SECONDS = 0.6
local BOTTOM_OFFSET = 128 -- above the HUD's message box (bottom -64)
local RIGHT_CLEAR = 207 -- Movement's Sprint button starts 200 px from the right edge (Cam 180, Torch 110)

type Layout = { w: number, h: number, dial: number, radius: number, full: number, empty: number, centre: number }
local TALL: Layout = { w = 360, h = 240, dial = 132, radius = 56, full = 16, empty = 12, centre = 34 }
local WIDE: Layout = { w = 400, h = 92, dial = 84, radius = 32, full = 11, empty = 8, centre = 26 }

local gameState: Instance
local gui: ScreenGui? = nil
local root: Frame
local dial: Frame
local handsRow: Frame
local handsList: UIListLayout
local layout: Layout = TALL
local arranged = false
local beads: { Frame } = {}
local beadStrokes: { UIStroke } = {}
local centreLabel: TextLabel
local handsLabel: TextLabel
local pips: { Frame } = {}
local pipScales: { UIScale } = {}
local statusLabel: TextLabel

local meter: Meter? = nil
local testMeter: Meter? = nil
local promptShown = false
local pressingSince: number? = nil
local visible = false
local renderConn: RBXScriptConnection? = nil
local ember: BasePart? = nil
local emberLight: PointLight? = nil
local dim: ColorCorrectionEffect? = nil
local lastFilled, lastFrac = -1, -1
local lastHands = -1
local lastNeed = -1
local prevParked: boolean? = nil
local struckThisNight = false
local boundPrompt: ProximityPrompt? = nil
local promptConns: { RBXScriptConnection } = {}

-- METER -----------------------------------------------------------------------------------------

local function num(value: any, default: number): number
	if typeof(value) == "number" and value == value then
		return value
	end
	return default
end

local function parseMeter(raw: any): Meter?
	local t = FinaleUI.decode(raw)
	if not t then
		return nil
	end
	local missing = {}
	if typeof(t.missing) == "table" then
		for _, name in t.missing do
			if typeof(name) == "string" and #missing < 6 then
				table.insert(missing, string.upper(FinaleUI.cut(name, 16)))
			end
		end
	end
	return {
		p = math.clamp(num(t.p, 0), 0, 1),
		at = num(t.at, FinaleUI.serverNow()),
		rate = num(t.rate, 0),
		hands = math.max(0, math.floor(num(t.hands, 0))),
		need = math.max(1, math.floor(num(t.need, 1))),
		ready = t.ready == true,
		missing = missing,
		jobsLeft = math.max(0, math.floor(num(t.jobsLeft, 0))),
		parked = t.parked == true,
		releaseAt = num(t.releaseAt, 0),
	}
end

local function progress(m: Meter): number
	return math.clamp(m.p + m.rate * (FinaleUI.serverNow() - m.at), 0, 1)
end

local function activeMeter(): Meter?
	return testMeter or meter
end

local function shouldShow(): boolean
	if testMeter then
		return true
	end
	if gameState:GetAttribute("Phase") ~= "Playing" or gameState:GetAttribute("LampMode") ~= "team" then
		return false
	end
	local litAt = gameState:GetAttribute("LampLitAt")
	if typeof(litAt) == "number" and litAt > 0 then
		return false
	end
	-- the struggle and hold-breath screens need the middle of the screen, and so does the HUD's
	-- downed screen (its REVIVE button and words sit right under the ring)
	if player:GetAttribute("Struggling") == true or player:GetAttribute("BreathSearch") == true
		or player:GetAttribute("Downed") == true
	then
		return false
	end
	local m = meter
	if not m then
		return false
	end
	return m.hands > 0 or progress(m) > 0.002 or promptShown
end

-- THE SCREEN ------------------------------------------------------------------------------------

local function hollow(frame: Frame, size: number, color: Color3): UIStroke
	frame.Size = UDim2.fromOffset(size, size)
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = 1
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, frame)
	return make("UIStroke", { Color = P.CREAM, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, frame)
end

local function arrange(L: Layout)
	layout = L
	arranged = true
	root.Size = UDim2.fromOffset(L.w, L.h)
	dial.Size = UDim2.fromOffset(L.dial, L.dial)
	for i, bead in beads do
		local angle = -math.pi / 2 + (i - 1) / BEADS * 2 * math.pi
		bead.Position = UDim2.fromOffset(L.dial / 2 + math.cos(angle) * L.radius, L.dial / 2 + math.sin(angle) * L.radius)
	end
	centreLabel.TextSize = L.centre
	if L == WIDE then
		local left = 6 + L.dial + 10
		dial.AnchorPoint = Vector2.new(0, 0.5)
		dial.Position = UDim2.new(0, 6, 0.5, 0)
		centreLabel.Size = UDim2.fromOffset(60, 30)
		handsRow.Position = UDim2.fromOffset(left, 6)
		handsRow.Size = UDim2.new(1, -(left + 8), 0, 28)
		handsList.HorizontalAlignment = Enum.HorizontalAlignment.Left
		statusLabel.AnchorPoint = Vector2.new(0, 0)
		statusLabel.Position = UDim2.fromOffset(left, 36)
		statusLabel.Size = UDim2.new(1, -(left + 8), 0, 50) -- 2 lines: every status line fits in 284 wide
		statusLabel.TextXAlignment = Enum.TextXAlignment.Left
	else
		dial.AnchorPoint = Vector2.new(0.5, 0)
		dial.Position = UDim2.new(0.5, 0, 0, 6)
		centreLabel.Size = UDim2.fromOffset(84, 44)
		handsRow.Position = UDim2.fromOffset(0, L.dial + 10)
		handsRow.Size = UDim2.new(1, 0, 0, 30)
		handsList.HorizontalAlignment = Enum.HorizontalAlignment.Center
		statusLabel.AnchorPoint = Vector2.new(0.5, 0)
		statusLabel.Position = UDim2.new(0.5, 0, 0, L.dial + 44)
		statusLabel.Size = UDim2.new(1, -20, 0, 58)
		statusLabel.TextXAlignment = Enum.TextXAlignment.Center
	end
	lastFilled, lastFrac, lastHands, lastNeed = -1, -1, -1, -1 -- redraw beads and hands at the new sizes
end

-- scaleWith's callback: picks the layout and the root's x for this screen, returns the scale.
-- At 667x375 (scale 0.85) WIDE is 340x78 px, y 169-247, x 120-460: clear of Sprint (x 467) and Cam.
local function applyLayout(vp: Vector2): number
	local lo = cfg("UIMinScale", 0.85)
	local s = math.min(vp.X / 900, vp.Y / 560)
	s = math.clamp(if s == s then s else 1, lo, math.max(lo, cfg("UIMaxScale", 1.3)))
	local want = if vp.Y - BOTTOM_OFFSET - TALL.h * s >= 0.45 * vp.Y then TALL else WIDE
	if want ~= layout or not arranged then
		arrange(want)
	end
	local half = want.w * s / 2
	local x = math.max(half + 8, math.min(vp.X / 2, vp.X - RIGHT_CLEAR - half))
	root.Position = UDim2.new(0, x, 1, -BOTTOM_OFFSET)
	return s
end

local function build()
	local playerGui = player:WaitForChild("PlayerGui")
	gui = make("ScreenGui", {
		Name = "Flat404LampRing",
		DisplayOrder = cfg("RingDisplayOrder", 30),
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Enabled = false,
	}, playerGui)
	-- (the root's Visible is the truth: a film or cutscene that re-enables this screen shows nothing)
	-- (sizes and positions of the root and its parts are set by arrange(), from applyLayout())
	root = make("Frame", {
		Name = "Ring",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -BOTTOM_OFFSET),
		Size = UDim2.fromOffset(TALL.w, TALL.h),
		BackgroundColor3 = P.PANEL,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(0, 4) }, root) -- the HUD's square dark boxes
	make("UIStroke", { Color = P.CREAM, Transparency = 0.82, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, root)

	dial = make("Frame", {
		Name = "Dial",
		BackgroundTransparency = 1,
	}, root)
	for i = 1, BEADS do
		local bead = make("Frame", {
			Name = "Bead" .. i,
			AnchorPoint = Vector2.new(0.5, 0.5),
			BorderSizePixel = 0,
		}, dial)
		beadStrokes[i] = hollow(bead, TALL.empty, P.GOLD)
		beads[i] = bead
	end
	centreLabel = FinaleUI.label(dial, {
		Name = "Centre",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Font = Enum.Font.GothamBlack,
		TextSize = TALL.centre,
		TextColor3 = P.WHITE,
		TextWrapped = false,
	})

	handsRow = make("Frame", {
		Name = "Hands",
		BackgroundTransparency = 1,
	}, root)
	handsList = make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 6),
	}, handsRow)
	handsLabel = FinaleUI.label(handsRow, {
		Name = "Count",
		LayoutOrder = 0,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 30),
		Font = Enum.Font.GothamBold,
		TextSize = 24,
		TextWrapped = false,
		Text = "Hands on the lamp 0 / 1",
	})
	for i = 1, PIPS do
		local pip = make("Frame", { Name = "Pip" .. i, LayoutOrder = i, BorderSizePixel = 0 }, handsRow)
		hollow(pip, 14, P.GOLD)
		pipScales[i] = make("UIScale", {}, pip)
		pips[i] = pip
	end

	statusLabel = FinaleUI.label(root, {
		Name = "Status",
		Font = Enum.Font.GothamMedium,
		TextSize = 24,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextYAlignment = Enum.TextYAlignment.Top,
	})

	-- last: the layout callback arranges everything above
	FinaleUI.scaleWith(root, applyLayout)
end

local function drawBeads(p: number)
	local exact = p * BEADS
	local filled = math.floor(exact + 1e-6)
	local frac = math.floor((exact - filled) * 10) / 10 -- redraw in tenths of a bead only
	if filled == lastFilled and frac == lastFrac then
		return
	end
	lastFilled, lastFrac = filled, frac
	for i, bead in beads do
		local stroke = beadStrokes[i]
		if i <= filled then
			bead.Size = UDim2.fromOffset(layout.full, layout.full)
			bead.BackgroundTransparency = 0
			stroke.Enabled = false
		elseif i == filled + 1 and frac > 0 then
			local size = layout.empty + (layout.full - layout.empty) * frac
			bead.Size = UDim2.fromOffset(size, size)
			bead.BackgroundTransparency = 1 - frac
			stroke.Enabled = true
		else
			bead.Size = UDim2.fromOffset(layout.empty, layout.empty)
			bead.BackgroundTransparency = 1
			stroke.Enabled = true
		end
	end
end

local function drawHands(m: Meter)
	if m.hands == lastHands and m.need == lastNeed then
		return
	end
	local joined = lastHands >= 0 and m.hands > lastHands
	lastHands, lastNeed = m.hands, m.need
	handsLabel.Text = string.format(if layout == WIDE then "Hands %d / %d" else "Hands on the lamp %d / %d", m.hands, m.need)
	local shown = math.min(PIPS, m.need)
	for i, pip in pips do
		pip.Visible = i <= shown
		local full = i <= m.hands
		pip.BackgroundTransparency = if full then 0 else 1
		local stroke = pip:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Enabled = not full
		end
		if joined and i == math.min(m.hands, PIPS) and not FinaleUI.reduced() then
			pipScales[i].Scale = 1.5
			TweenService:Create(pipScales[i], TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
	end
end

local function readinessLine(m: Meter): string
	if m.jobsLeft > 0 then
		return string.format("Finish her evening first (%d %s left)", m.jobsLeft, if m.jobsLeft == 1 then "job" else "jobs")
	end
	if #m.missing > 0 then
		return "Still needed: " .. table.concat(m.missing, ", ")
	end
	return "The lamp is not ready yet."
end

local function statusLine(m: Meter, p: number, now: number): string
	if player:GetAttribute("LampHand") == true then
		return "Your hand is on the lamp. KEEP HOLDING!"
	end
	local myRoot = FinaleUI.localRoot()
	local inside = myRoot ~= nil and FinaleUI.inPooja(myRoot.Position)
	if pressingSince and os.clock() - pressingSince > PRESS_HINT_SECONDS then
		if player:GetAttribute("Carrying") then
			return "Put the brass pot down first."
		elseif not inside then
			return "Step inside the pooja room."
		elseif not m.ready then
			return readinessLine(m)
		end
	end
	if not m.ready then
		return readinessLine(m)
	end
	if m.rate < 0 then
		if m.releaseAt > now then
			return string.format("Nobody is holding! She comes in in %d...", math.max(1, math.ceil(m.releaseAt - now)))
		end
		return "The flame is fading. Hold the lamp!"
	end
	if m.rate > 0 and p >= cfg("HammerStopAt", 0.9) then
		return "She has gone quiet..."
	end
	if m.parked then
		return "She is at the door. She can't get in while you hold."
	end
	if player:GetAttribute("Downed") == true then
		return "Your family is lighting the lamp."
	end
	if not inside then
		return "Go to the POOJA ROOM and add your hand!"
	end
	return "Hold together. More hands = faster!"
end

-- THE GLOW ----------------------------------------------------------------------------------------

local function makeGlow()
	if not ember then
		local at = FinaleUI.wickPosition()
		if at then
			local part = make("Part", {
				Name = "Flat404LampEmber",
				Anchored = true,
				CanCollide = false,
				CanQuery = false,
				CanTouch = false,
				CastShadow = false,
				Transparency = 1,
				Size = Vector3.new(0.2, 0.2, 0.2),
				Position = at,
			})
			emberLight = make("PointLight", {
				Color = Color3.fromRGB(255, 160, 70),
				Brightness = 0,
				Range = 6,
				Shadows = false,
			}, part)
			part.Parent = workspace
			ember = part
		end
	end
	if not dim then
		local camera = workspace.CurrentCamera
		if camera then
			dim = make("ColorCorrectionEffect", { Name = "Flat404LampDim", Brightness = 0, Saturation = 0 }, camera)
		end
	end
end

local function clearGlow()
	if ember then
		ember:Destroy()
		ember = nil
	end
	emberLight = nil
	if dim then
		dim:Destroy()
		dim = nil
	end
end

local function drawGlow(p: number)
	local light = emberLight
	if light then
		light.Brightness = cfg("EmberMaxBrightness", 1.4) * p
		light.Range = 6 + 10 * p
	end
	local grade = dim
	if grade then
		if grade.Parent ~= workspace.CurrentCamera then
			grade.Parent = workspace.CurrentCamera
		end
		grade.Brightness = cfg("DimBrightness", -0.08) * p
		grade.Saturation = cfg("DimSaturation", -0.3) * p
	end
end

-- SHOW / HIDE ------------------------------------------------------------------------------------

local setVisible: (boolean) -> ()

local function step()
	if not shouldShow() then
		setVisible(false)
		return
	end
	local m = activeMeter()
	if not m then
		return
	end
	local now = FinaleUI.serverNow()
	local p = if testMeter then m.p else progress(m)
	drawBeads(p)
	local centre = if m.rate > 0
		then tostring(math.max(0, math.ceil((1 - p) / m.rate))) .. " s"
		else tostring(math.floor(p * 100 + 1e-6)) .. "%"
	if centreLabel.Text ~= centre then
		centreLabel.Text = centre
	end
	drawHands(m)
	local line = statusLine(m, p, now)
	if statusLabel.Text ~= line then
		statusLabel.Text = line
	end
	drawGlow(p)
end

setVisible = function(on: boolean)
	if on == visible then
		return
	end
	visible = on
	local screen = gui
	if not screen then
		return
	end
	root.Visible = on
	screen.Enabled = on
	if on then
		lastFilled, lastFrac, lastHands, lastNeed = -1, -1, -1, -1
		makeGlow()
		if not renderConn then
			renderConn = RunService.RenderStepped:Connect(function()
				local ok, err = pcall(step)
				if not ok then
					warn("[LampRing] " .. tostring(err))
					setVisible(false)
				end
			end)
		end
		pcall(step)
	else
		if renderConn then
			renderConn:Disconnect()
			renderConn = nil
		end
		clearGlow()
	end
end

local function refresh()
	setVisible(shouldShow())
end

-- The first time in a night that she is parked at the door: one near strike (Weather.luau applies
-- Reduce flashes itself).
local function strikeOnce()
	if struckThisNight or cfg("FillLightning", true) == false then
		return
	end
	struckThisNight = true
	local module = script.Parent:FindFirstChild("Weather")
	if not module then
		return
	end
	local ok, err = pcall(function()
		(require(module) :: any).strikeNow("Near")
	end)
	if not ok then
		warn("[LampRing] lightning: " .. tostring(err))
	end
end

local function onMeter()
	meter = parseMeter(gameState:GetAttribute("LampMeter"))
	local parked = meter ~= nil and (meter :: Meter).parked
	if parked and prevParked == false and gameState:GetAttribute("Phase") == "Playing" then
		strikeOnce()
	end
	prevParked = parked
	refresh()
end

-- THE PROMPT ON THIS SCREEN ------------------------------------------------------------------------

local function bindPrompt()
	local prompt = FinaleUI.lampPrompt()
	if prompt == boundPrompt then
		return
	end
	for _, conn in promptConns do
		conn:Disconnect()
	end
	table.clear(promptConns)
	boundPrompt = prompt
	pressingSince = nil
	promptShown = false
	if prompt then
		table.insert(promptConns, prompt.PromptButtonHoldBegan:Connect(function(who: Player)
			if who == player then
				pressingSince = os.clock()
				refresh()
			end
		end))
		table.insert(promptConns, prompt.PromptButtonHoldEnded:Connect(function(who: Player)
			if who == player then
				pressingSince = nil
			end
		end))
	end
	refresh()
end

local function watchLamp()
	local map = workspace:WaitForChild("Map", 30)
	local interact = map and map:WaitForChild("Interact", 30)
	local lamp = interact and interact:WaitForChild("PoojaLamp", 30)
	if not lamp then
		warn("[LampRing] no Map.Interact.PoojaLamp: the ring only follows the meter")
		return
	end
	lamp.ChildAdded:Connect(function(child)
		if child:IsA("ProximityPrompt") then
			bindPrompt()
		end
	end)
	lamp.ChildRemoved:Connect(function(child)
		if child == boundPrompt then
			bindPrompt()
		end
	end)
	bindPrompt()
end

-- START -----------------------------------------------------------------------------------------

local function testValue(value: any): Meter?
	if typeof(value) == "number" then
		return {
			p = math.clamp(value, 0, 1),
			at = FinaleUI.serverNow(),
			rate = 0,
			hands = 1,
			need = 2,
			ready = true,
			missing = {},
			jobsLeft = 0,
			parked = true,
			releaseAt = 0,
		}
	elseif value == "near" then
		return {
			p = 0,
			at = FinaleUI.serverNow(),
			rate = 0,
			hands = 0,
			need = 2,
			ready = false,
			missing = { "OIL", "MATCHBOX" },
			jobsLeft = 0,
			parked = false,
			releaseAt = 0,
		}
	end
	return nil
end

function LampRing.init()
	gameState = FinaleUI.gameState()
	build()

	gameState:GetAttributeChangedSignal("LampMeter"):Connect(onMeter)
	for _, name in { "Phase", "LampMode", "LampLitAt" } do
		gameState:GetAttributeChangedSignal(name):Connect(function()
			if name == "Phase" and gameState:GetAttribute("Phase") == "Playing" then
				struckThisNight = false
			end
			refresh()
		end)
	end
	for _, name in { "Struggling", "BreathSearch", "LampHand", "Downed" } do
		player:GetAttributeChangedSignal(name):Connect(refresh)
	end

	ProximityPromptService.PromptShown:Connect(function(prompt)
		if prompt ~= boundPrompt then
			bindPrompt()
		end
		if prompt == boundPrompt and prompt ~= nil then
			promptShown = true
			refresh()
		end
	end)
	ProximityPromptService.PromptHidden:Connect(function(prompt)
		if prompt == boundPrompt then
			promptShown = false
			pressingSince = nil
			refresh()
		end
	end)
	task.spawn(watchLamp)

	if FinaleUI.isStudio() then
		workspace:GetAttributeChangedSignal("LampRingTest"):Connect(function()
			testMeter = testValue(workspace:GetAttribute("LampRingTest"))
			lastFilled, lastFrac, lastHands, lastNeed = -1, -1, -1, -1
			refresh()
		end)
		testMeter = testValue(workspace:GetAttribute("LampRingTest"))
	end

	onMeter()
end

return LampRing
