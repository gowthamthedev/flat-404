-- Pour: minigame shown while taken inside the 1998 kitchen tape.
-- Hold POUR (or Space / E / ButtonA) to fill the steel tumbler between
-- LineMin and LineMax %. Over 100% spills and brings her closer.

local ContextActionService = game:GetService("ContextActionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local pourRemote = remotes:WaitForChild("Pour") :: RemoteEvent

local cfg = Config.Taken

local ACTION_NAME = "TapePour"
local RESULT_COOLDOWN = 1.1
local SHAKE_DURATION = 0.38
local NUM_TRACKING_LINES = 6

local Pour = {}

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

function Pour.init()
	if initialized then
		return
	end
	initialized = true

	local playerGui = player:WaitForChild("PlayerGui")
	local gui: ScreenGui = make("ScreenGui", {
		Name = "Flat404Pour",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 24,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)

	-- VHS black-and-white overlay (active while taken)
	local overlay: Frame = make("Frame", {
		Name = "TapeOverlay",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Visible = false,
		ZIndex = 1,
	}, gui)

	-- Subtle dark vignette border for VHS look
	local recContainer: Frame = make("Frame", {
		Name = "RecBadge",
		Position = UDim2.fromOffset(36, 42),
		Size = UDim2.fromOffset(130, 32),
		BackgroundTransparency = 1,
		ZIndex = 3,
	}, overlay)

	local recDot: Frame = make("Frame", {
		Name = "RecDot",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = Color3.fromRGB(225, 35, 35),
		BorderSizePixel = 0,
		ZIndex = 3,
	}, recContainer)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, recDot)

	local recText: TextLabel = make("TextLabel", {
		Name = "RecText",
		Position = UDim2.fromOffset(24, 0),
		Size = UDim2.fromOffset(90, 32),
		BackgroundTransparency = 1,
		Font = Enum.Font.RobotoMono,
		TextSize = 24,
		TextColor3 = Color3.fromRGB(238, 238, 238),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "REC",
		ZIndex = 3,
	}, recContainer)
	local _ = recText

	local yearLabel: TextLabel = make("TextLabel", {
		Name = "YearStamp",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -36, 1, -36),
		Size = UDim2.fromOffset(140, 32),
		BackgroundTransparency = 1,
		Font = Enum.Font.RobotoMono,
		TextSize = 24,
		TextColor3 = Color3.fromRGB(235, 235, 235),
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "1998",
		ZIndex = 3,
	}, overlay)
	local _ = yearLabel

	type LineInfo = { frame: Frame, y: number, speed: number }
	local trackingLines: { LineInfo } = {}
	for i = 1, NUM_TRACKING_LINES do
		local height = if i % 2 == 0 then 2 else 1
		local line: Frame = make("Frame", {
			Name = "TrackingLine" .. tostring(i),
			Size = UDim2.new(1, 0, 0, height),
			Position = UDim2.fromScale(0, (i - 1) / NUM_TRACKING_LINES),
			BackgroundColor3 = Color3.fromRGB(235, 235, 235),
			BackgroundTransparency = 0.72 + (i % 3) * 0.08,
			BorderSizePixel = 0,
			ZIndex = 2,
		}, overlay)
		table.insert(trackingLines, {
			frame = line,
			y = (i - 1) / NUM_TRACKING_LINES,
			speed = 0.14 + (i % 4) * 0.06,
		})
	end

	-- Helper text above the panel
	local helperLabel: TextLabel = make("TextLabel", {
		Name = "HelperText",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -270),
		Size = UDim2.new(0.9, 0, 0, 34),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 20,
		TextColor3 = Color3.fromRGB(235, 235, 235),
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.2,
		Text = "Pour her milk. Don't look behind you.",
		Visible = false,
		ZIndex = 4,
	}, overlay)

	-- Ready message shown once chore is done
	local readyPanel: Frame = make("Frame", {
		Name = "ReadyPanel",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -40),
		Size = UDim2.new(0.86, 0, 0, 88),
		BackgroundColor3 = Color3.fromRGB(16, 16, 18),
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 4,
	}, overlay)
	make("UISizeConstraint", { MaxSize = Vector2.new(460, 110) }, readyPanel)
	make("UICorner", { CornerRadius = UDim.new(0, 10) }, readyPanel)
	make("UIStroke", { Color = Color3.fromRGB(190, 190, 195), Thickness = 1.5 }, readyPanel)

	local readyText: TextLabel = make("TextLabel", {
		Name = "ReadyLabel",
		Size = UDim2.new(1, -24, 1, -16),
		Position = UDim2.fromOffset(12, 8),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 18,
		TextWrapped = true,
		TextColor3 = Color3.fromRGB(238, 238, 238),
		Text = "Done. Wait at the counter. Your friends can rewind you at the TV.",
		ZIndex = 5,
	}, readyPanel)
	local _ = readyText

	-- Bottom-centre minigame panel
	local panelBasePos = UDim2.new(0.5, 0, 1, -24)
	local panel: Frame = make("Frame", {
		Name = "PourPanel",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = panelBasePos,
		Size = UDim2.fromOffset(316, 238),
		BackgroundColor3 = Color3.fromRGB(18, 18, 20),
		BackgroundTransparency = 0.16,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 4,
	}, overlay)
	make("UICorner", { CornerRadius = UDim.new(0, 12) }, panel)
	make("UIStroke", { Color = Color3.fromRGB(150, 150, 155), Thickness = 2 }, panel)

	local cupsLabel: TextLabel = make("TextLabel", {
		Name = "CupsLabel",
		Position = UDim2.fromOffset(18, 10),
		Size = UDim2.fromOffset(130, 26),
		BackgroundTransparency = 1,
		Font = Enum.Font.RobotoMono,
		TextSize = 18,
		TextColor3 = Color3.fromRGB(235, 235, 235),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Cups 0/" .. tostring(cfg.CupsNeeded),
		ZIndex = 5,
	}, panel)

	-- Tall steel tumbler (outer steel frame + inner dark hollow)
	local tumblerOuter: Frame = make("Frame", {
		Name = "SteelTumbler",
		Position = UDim2.fromOffset(32, 46),
		Size = UDim2.fromOffset(88, 168),
		BackgroundColor3 = Color3.fromRGB(168, 170, 174),
		BorderSizePixel = 0,
		ZIndex = 5,
	}, panel)
	make("UICorner", { CornerRadius = UDim.new(0, 6) }, tumblerOuter)
	make("UIStroke", { Color = Color3.fromRGB(220, 222, 226), Thickness = 2 }, tumblerOuter)

	-- Steel rim flare at top
	make("Frame", {
		Name = "TumblerRim",
		Position = UDim2.fromOffset(-4, 0),
		Size = UDim2.new(1, 8, 0, 8),
		BackgroundColor3 = Color3.fromRGB(210, 212, 216),
		BorderSizePixel = 0,
		ZIndex = 8,
	}, tumblerOuter)

	local tumblerInner: Frame = make("Frame", {
		Name = "TumblerHollow",
		Position = UDim2.fromOffset(6, 8),
		Size = UDim2.new(1, -12, 1, -14),
		BackgroundColor3 = Color3.fromRGB(30, 30, 32),
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 6,
	}, tumblerOuter)

	-- Subtle metallic vertical sheen
	make("Frame", {
		Name = "SteelSheen",
		Position = UDim2.fromScale(0.14, 0),
		Size = UDim2.fromScale(0.12, 1),
		BackgroundColor3 = Color3.fromRGB(230, 232, 236),
		BackgroundTransparency = 0.85,
		BorderSizePixel = 0,
		ZIndex = 8,
	}, tumblerInner)

	-- Milk filling from the bottom
	local milkFill: Frame = make("Frame", {
		Name = "MilkFill",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = Color3.fromRGB(242, 242, 238),
		BorderSizePixel = 0,
		ZIndex = 7,
	}, tumblerInner)

	-- Pour stream visible while actively pouring
	local pourStream: Frame = make("Frame", {
		Name = "PourStream",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.new(0, 8, 1, 0),
		BackgroundColor3 = Color3.fromRGB(244, 244, 240),
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 7,
	}, tumblerInner)

	-- Target band and marks at LineMin and LineMax %
	local minFrac = math.clamp(cfg.LineMin / 100, 0, 1)
	local maxFrac = math.clamp(cfg.LineMax / 100, 0, 1)
	local bandHeight = math.max(0.01, maxFrac - minFrac)

	make("Frame", {
		Name = "TargetBand",
		Position = UDim2.fromScale(0, 1 - maxFrac),
		Size = UDim2.fromScale(1, bandHeight),
		BackgroundColor3 = Color3.fromRGB(165, 225, 165),
		BackgroundTransparency = 0.78,
		BorderSizePixel = 0,
		ZIndex = 8,
	}, tumblerInner)

	make("Frame", {
		Name = "LineMinMark",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 1 - minFrac),
		Size = UDim2.new(1, 0, 0, 3),
		BackgroundColor3 = Color3.fromRGB(210, 250, 210),
		BorderSizePixel = 0,
		ZIndex = 9,
	}, tumblerInner)

	make("Frame", {
		Name = "LineMaxMark",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 1 - maxFrac),
		Size = UDim2.new(1, 0, 0, 3),
		BackgroundColor3 = Color3.fromRGB(255, 195, 195),
		BorderSizePixel = 0,
		ZIndex = 9,
	}, tumblerInner)

	-- Milk splash frames around the tumbler when spilled
	local splashGroup: Frame = make("Frame", {
		Name = "MilkSplash",
		Position = tumblerOuter.Position,
		Size = tumblerOuter.Size,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 10,
	}, panel)
	local splashDefs = {
		{ pos = UDim2.fromOffset(-14, -8), size = UDim2.fromOffset(24, 12), rot = -22 },
		{ pos = UDim2.fromOffset(74, -10), size = UDim2.fromOffset(26, 12), rot = 24 },
		{ pos = UDim2.fromOffset(18, -14), size = UDim2.fromOffset(48, 10), rot = -4 },
		{ pos = UDim2.fromOffset(-10, 18), size = UDim2.fromOffset(10, 36), rot = 8 },
		{ pos = UDim2.fromOffset(88, 14), size = UDim2.fromOffset(10, 44), rot = -6 },
		{ pos = UDim2.fromOffset(-6, 152), size = UDim2.fromOffset(100, 14), rot = 0 },
	}
	for i, s in splashDefs do
		local drop: Frame = make("Frame", {
			Name = "Drop" .. tostring(i),
			Position = s.pos,
			Size = s.size,
			Rotation = s.rot,
			BackgroundColor3 = Color3.fromRGB(245, 245, 242),
			BorderSizePixel = 0,
			ZIndex = 10,
		}, splashGroup)
		make("UICorner", { CornerRadius = UDim.new(1, 0) }, drop)
	end

	-- Right side controls: feedback label + big thumb-friendly POUR button
	local statusLabel: TextLabel = make("TextLabel", {
		Name = "StatusLabel",
		Position = UDim2.fromOffset(148, 22),
		Size = UDim2.fromOffset(150, 36),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBlack,
		TextSize = 24,
		TextColor3 = Color3.fromRGB(240, 240, 240),
		Text = "",
		ZIndex = 5,
	}, panel)

	local pourButton: TextButton = make("TextButton", {
		Name = "PourButton",
		Position = UDim2.fromOffset(150, 78),
		Size = UDim2.fromOffset(146, 102),
		BackgroundColor3 = Color3.fromRGB(215, 215, 215),
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBlack,
		TextSize = 24,
		TextColor3 = Color3.fromRGB(18, 18, 20),
		Text = "POUR",
		ZIndex = 5,
	}, panel)
	make("UICorner", { CornerRadius = UDim.new(0, 12) }, pourButton)
	local pourBtnStroke: UIStroke = make("UIStroke", {
		Color = Color3.fromRGB(250, 250, 250),
		Thickness = 2,
	}, pourButton)

	local keyHint: TextLabel = make("TextLabel", {
		Name = "KeyHint",
		Position = UDim2.fromOffset(150, 188),
		Size = UDim2.fromOffset(146, 22),
		BackgroundTransparency = 1,
		Font = Enum.Font.RobotoMono,
		TextSize = 13,
		TextColor3 = Color3.fromRGB(185, 185, 190),
		Text = "[SPACE / E] HOLD",
		ZIndex = 5,
	}, panel)
	local _ = keyHint

	-- Runtime state
	local taken = false
	local actionBound = false
	local tapeGrade: ColorCorrectionEffect? = nil
	local milkSound: Sound? = nil

	local buttonHeld = false
	local keyHeld = false
	local activeTouchInput: InputObject? = nil
	local fillPct = 0
	local cooldownUntil = 0
	local shakeUntil = 0
	local wasPouring = false

	local function isTaken(): boolean
		return player:GetAttribute("Downed") == true and typeof(player:GetAttribute("TapeStation")) == "number"
	end

	local function ensureTapeGrade()
		if tapeGrade and tapeGrade.Parent == Lighting then
			return
		end
		local existing = Lighting:FindFirstChild("TapeGrade")
		if existing and existing:IsA("ColorCorrectionEffect") then
			existing:Destroy()
		end
		local cc = Instance.new("ColorCorrectionEffect")
		cc.Name = "TapeGrade"
		cc.Saturation = -1
		cc.Contrast = 0.2
		cc.Brightness = 0.04
		cc.Enabled = true
		cc.Parent = Lighting
		tapeGrade = cc
	end

	local function removeTapeGrade()
		if tapeGrade then
			tapeGrade:Destroy()
			tapeGrade = nil
		end
		local leftover = Lighting:FindFirstChild("TapeGrade")
		if leftover and leftover:IsA("ColorCorrectionEffect") then
			leftover:Destroy()
		end
	end

	local function setMilkSoundPlaying(playing: boolean)
		if playing then
			if not milkSound or not milkSound.Parent then
				milkSound = SoundUtil.make(SoundService, "MilkPour", { Looped = true, Volume = 0.75 })
			end
			if milkSound and not milkSound.IsPlaying then
				milkSound:Play()
			end
		else
			if milkSound and milkSound.IsPlaying then
				milkSound:Stop()
			end
		end
	end

	local function destroyMilkSound()
		if milkSound then
			milkSound:Stop()
			milkSound:Destroy()
			milkSound = nil
		end
	end

	local function refreshTumblerVisuals()
		local frac = math.clamp(fillPct / 100, 0, 1)
		milkFill.Size = UDim2.fromScale(1, frac)
	end

	local function resetCup()
		fillPct = 0
		splashGroup.Visible = false
		statusLabel.Text = ""
		refreshTumblerVisuals()
	end

	local function updateCupsAndReady()
		local cups = player:GetAttribute("TapeCups")
		local count = if type(cups) == "number" then cups else 0
		cupsLabel.Text = string.format("Cups %d/%d", count, cfg.CupsNeeded)

		local ready = player:GetAttribute("TapeReady") == true
		if taken then
			panel.Visible = not ready
			helperLabel.Visible = not ready
			readyPanel.Visible = ready
			if ready then
				buttonHeld = false
				keyHeld = false
				activeTouchInput = nil
				setMilkSoundPlaying(false)
			end
		end
	end

	local function finishPour(result: "ok" | "spill")
		buttonHeld = false
		keyHeld = false
		activeTouchInput = nil
		wasPouring = false
		pourStream.Visible = false
		setMilkSoundPlaying(false)

		cooldownUntil = os.clock() + RESULT_COOLDOWN
		pourRemote:FireServer(result)

		if result == "ok" then
			statusLabel.Text = "Good."
			statusLabel.TextColor3 = Color3.fromRGB(220, 245, 220)
			splashGroup.Visible = false
		else
			statusLabel.Text = "Spilled!"
			statusLabel.TextColor3 = Color3.fromRGB(255, 165, 165)
			splashGroup.Visible = true
			shakeUntil = os.clock() + SHAKE_DURATION
		end
	end

	local function onReleasePour()
		if not taken or player:GetAttribute("TapeReady") == true then
			return
		end
		if os.clock() < cooldownUntil then
			return
		end
		if buttonHeld or keyHeld then
			return
		end
		if fillPct >= cfg.LineMin and fillPct <= cfg.LineMax then
			finishPour("ok")
		end
	end

	local function onPourAction(_actionName: string, inputState: Enum.UserInputState): Enum.ContextActionResult
		if not taken or player:GetAttribute("TapeReady") == true then
			return Enum.ContextActionResult.Pass
		end
		if inputState == Enum.UserInputState.Begin then
			if os.clock() >= cooldownUntil then
				keyHeld = true
			end
		elseif inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel then
			keyHeld = false
			onReleasePour()
		end
		return Enum.ContextActionResult.Sink
	end

	local function bindPourAction()
		if not actionBound then
			actionBound = true
			ContextActionService:BindAction(
				ACTION_NAME,
				onPourAction,
				false,
				Enum.KeyCode.Space,
				Enum.KeyCode.E,
				Enum.KeyCode.ButtonA
			)
		end
	end

	local function unbindPourAction()
		if actionBound then
			actionBound = false
			ContextActionService:UnbindAction(ACTION_NAME)
		end
	end

	local function refreshTakenState()
		local nowTaken = isTaken()
		if nowTaken == taken then
			return
		end
		taken = nowTaken
		if taken then
			buttonHeld = false
			keyHeld = false
			activeTouchInput = nil
			cooldownUntil = 0
			shakeUntil = 0
			wasPouring = false
			resetCup()
			ensureTapeGrade()
			overlay.Visible = true
			bindPourAction()
			updateCupsAndReady()
		else
			buttonHeld = false
			keyHeld = false
			activeTouchInput = nil
			wasPouring = false
			pourStream.Visible = false
			unbindPourAction()
			setMilkSoundPlaying(false)
			destroyMilkSound()
			removeTapeGrade()
			overlay.Visible = false
			panel.Visible = false
			helperLabel.Visible = false
			readyPanel.Visible = false
			panel.Position = panelBasePos
			resetCup()
		end
	end

	local conns: { RBXScriptConnection } = {}

	table.insert(conns, pourButton.InputBegan:Connect(function(input)
		if not taken or player:GetAttribute("TapeReady") == true then
			return
		end
		if os.clock() < cooldownUntil then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			activeTouchInput = input
			buttonHeld = true
		end
	end))

	table.insert(conns, pourButton.InputEnded:Connect(function(input)
		if input == activeTouchInput or input.UserInputType == Enum.UserInputType.MouseButton1 then
			activeTouchInput = nil
			buttonHeld = false
			onReleasePour()
		end
	end))

	table.insert(conns, UserInputService.InputEnded:Connect(function(input)
		if not buttonHeld then
			return
		end
		if input == activeTouchInput or input.UserInputType == Enum.UserInputType.MouseButton1 then
			activeTouchInput = nil
			buttonHeld = false
			onReleasePour()
		end
	end))

	table.insert(conns, player:GetAttributeChangedSignal("Downed"):Connect(refreshTakenState))
	table.insert(conns, player:GetAttributeChangedSignal("TapeStation"):Connect(refreshTakenState))
	table.insert(conns, player:GetAttributeChangedSignal("TapeCups"):Connect(updateCupsAndReady))
	table.insert(conns, player:GetAttributeChangedSignal("TapeReady"):Connect(updateCupsAndReady))

	local wasInCooldown = false
	table.insert(conns, RunService.RenderStepped:Connect(function(dt)
		if not taken then
			return
		end

		local now = os.clock()
		recDot.Visible = (now % 1) < 0.6

		for _, line in trackingLines do
			line.y = (line.y + line.speed * dt) % 1.04
			line.frame.Position = UDim2.fromScale(0, line.y - 0.02)
		end

		if player:GetAttribute("TapeReady") == true then
			return
		end

		-- Reset tumbler once the 1.1s server cooldown finishes
		local inCooldown = now < cooldownUntil
		if wasInCooldown and not inCooldown then
			resetCup()
		end
		wasInCooldown = inCooldown

		-- Panel shake after a spill
		if now < shakeUntil then
			local sx = math.floor((math.random() - 0.5) * 14)
			local sy = math.floor((math.random() - 0.5) * 10)
			panel.Position = UDim2.new(0.5, sx, 1, -24 + sy)
		else
			panel.Position = panelBasePos
		end

		local pouring = (buttonHeld or keyHeld) and not inCooldown
		if pouring then
			local wobble = math.sin(now * 16) * 4.5 + (math.random() - 0.5) * 6
			local rate = math.max(8, cfg.PourPerSecond + wobble)
			fillPct += rate * dt
			refreshTumblerVisuals()
			if fillPct > 100 then
				finishPour("spill")
				pouring = false
			end
		end

		if pouring ~= wasPouring then
			wasPouring = pouring
			pourStream.Visible = pouring
			setMilkSoundPlaying(pouring)
		end

		if pouring then
			pourButton.BackgroundColor3 = Color3.fromRGB(245, 245, 245)
			pourBtnStroke.Thickness = 3
		elseif inCooldown then
			pourButton.BackgroundColor3 = Color3.fromRGB(130, 130, 134)
			pourBtnStroke.Thickness = 2
		else
			pourButton.BackgroundColor3 = Color3.fromRGB(215, 215, 215)
			pourBtnStroke.Thickness = 2
		end
	end))

	gui.Destroying:Once(function()
		for _, conn in conns do
			conn:Disconnect()
		end
		table.clear(conns)
		unbindPourAction()
		destroyMilkSound()
		removeTapeGrade()
	end)

	refreshTakenState()
end

return Pour