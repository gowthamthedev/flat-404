-- TitleCard: VHS tape title card shown when ReplicatedStorage.GameState's
-- "TapeCard" attribute is set (e.g. "TAPE 1|HER EVENING").

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local player = Players.LocalPlayer
local gameState = ReplicatedStorage:WaitForChild("GameState")

local VHS_BLUE = Color3.fromRGB(10, 20, 120)
local TEXT_WHITE = Color3.fromRGB(242, 245, 255)
local NUM_BARS = 8

local TitleCard = {}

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

local function splitCardText(raw: string): (string, string)
	local sep = string.find(raw, "|", 1, true)
	if not sep then
		return raw, ""
	end
	return string.sub(raw, 1, sep - 1), string.sub(raw, sep + 1)
end

function TitleCard.init()
	if initialized then
		return
	end
	initialized = true

	local playerGui = player:WaitForChild("PlayerGui")
	local gui: ScreenGui = make("ScreenGui", {
		Name = "Flat404TitleCard",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 40,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)

	local vhsFrame: Frame = make("Frame", {
		Name = "VHSCard",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = VHS_BLUE,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Visible = false,
		ZIndex = 1,
	}, gui)

	local playLabel: TextLabel = make("TextLabel", {
		Name = "PlayOSD",
		Size = UDim2.fromOffset(220, 36),
		Position = UDim2.fromOffset(42, 48),
		BackgroundTransparency = 1,
		Font = Enum.Font.RobotoMono,
		TextSize = 28,
		TextColor3 = TEXT_WHITE,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "▶ PLAY",
		ZIndex = 3,
	}, vhsFrame)

	local part1Label: TextLabel = make("TextLabel", {
		Name = "TapeNumber",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.new(0.86, 0, 0.16, 0),
		Position = UDim2.fromScale(0.5, 0.45),
		BackgroundTransparency = 1,
		Font = Enum.Font.RobotoMono,
		TextScaled = true,
		TextColor3 = TEXT_WHITE,
		Text = "",
		ZIndex = 3,
	}, vhsFrame)
	make("UITextSizeConstraint", { MaxTextSize = 96, MinTextSize = 28 }, part1Label)

	local part2Label: TextLabel = make("TextLabel", {
		Name = "TapeSubtitle",
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.new(0.86, 0, 0.08, 0),
		Position = UDim2.new(0.5, 0, 0.54, 6),
		BackgroundTransparency = 1,
		Font = Enum.Font.RobotoMono,
		TextScaled = true,
		TextColor3 = Color3.fromRGB(220, 228, 255),
		Text = "",
		ZIndex = 3,
	}, vhsFrame)
	make("UITextSizeConstraint", { MaxTextSize = 36, MinTextSize = 16 }, part2Label)

	local spLabel: TextLabel = make("TextLabel", {
		Name = "SpeedStamp",
		Size = UDim2.fromOffset(220, 34),
		Position = UDim2.new(1, -262, 1, -74),
		BackgroundTransparency = 1,
		Font = Enum.Font.RobotoMono,
		TextSize = 26,
		TextColor3 = TEXT_WHITE,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "SP  20:45",
		ZIndex = 3,
	}, vhsFrame)

	-- Tracking-noise bars that drift down the screen
	type BarInfo = { frame: Frame, y: number, speed: number }
	local bars: { BarInfo } = {}
	for i = 1, NUM_BARS do
		local height = if i % 3 == 0 then 0.012 else 0.005
		local bar: Frame = make("Frame", {
			Name = "TrackingBar" .. tostring(i),
			Size = UDim2.fromScale(1.1, height),
			Position = UDim2.fromScale(-0.05, (i - 1) / NUM_BARS),
			BackgroundColor3 = if i % 2 == 0 then Color3.fromRGB(215, 225, 255) else Color3.fromRGB(140, 165, 255),
			BackgroundTransparency = 0.65 + (i % 3) * 0.1,
			BorderSizePixel = 0,
			ZIndex = 2,
		}, vhsFrame)
		table.insert(bars, {
			frame = bar,
			y = (i - 1) / NUM_BARS,
			speed = 0.22 + (i % 4) * 0.07,
		})
	end

	-- Full-screen black cut frame used for the 0.15s black cut + 0.6s fade-out
	local blackCut: Frame = make("Frame", {
		Name = "BlackCut",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 10,
	}, gui)

	local token = 0
	local showing = false
	local fadeTween: Tween? = nil
	local stepConn: RBXScriptConnection? = nil

	local function stopStep()
		if stepConn then
			stepConn:Disconnect()
			stepConn = nil
		end
	end

	local function resetTextPositions(jitterX: number)
		playLabel.Position = UDim2.fromOffset(42 + jitterX, 48)
		part1Label.Position = UDim2.new(0.5, jitterX, 0.45, 0)
		part2Label.Position = UDim2.new(0.5, jitterX * 0.8, 0.54, 6)
		spLabel.Position = UDim2.new(1, -262 + jitterX, 1, -74)
	end

	local function showCard(cardText: string)
		token += 1
		local myToken = token
		showing = true

		if fadeTween then
			fadeTween:Cancel()
			fadeTween = nil
		end
		blackCut.Visible = false
		blackCut.BackgroundTransparency = 1

		local title, subtitle = splitCardText(cardText)
		part1Label.Text = title
		part2Label.Text = subtitle
		vhsFrame.Visible = true
		resetTextPositions(0)

		SoundUtil.playOnce(SoundService, "TapeInsert", { Volume = 0.8 })

		-- Flicker the VHS blue card in over ~0.24s
		task.spawn(function()
			local flickerSteps = { 0.85, 0.15, 0.72, 0.05, 0.45, 0 }
			for _, transp in flickerSteps do
				if token ~= myToken then
					return
				end
				vhsFrame.BackgroundTransparency = transp
				local textTransp = transp * 0.9
				playLabel.TextTransparency = textTransp
				part1Label.TextTransparency = textTransp
				part2Label.TextTransparency = textTransp
				spLabel.TextTransparency = textTransp
				task.wait(0.04)
			end
		end)

		stopStep()
		local elapsed = 0
		stepConn = RunService.RenderStepped:Connect(function(dt)
			if token ~= myToken then
				stopStep()
				return
			end
			elapsed += dt
			for _, b in bars do
				b.y = (b.y + b.speed * dt) % 1.05
				b.frame.Position = UDim2.fromScale(-0.05, b.y - 0.03)
			end
			-- Subtle horizontal VHS jitter on the OSD and title text
			local jitter = math.sin(elapsed * 47) * 1.4
			if math.random() < 0.08 then
				jitter += (math.random() - 0.5) * 6
			end
			resetTextPositions(jitter)
		end)
	end

	local function hideCard()
		if not showing then
			return
		end
		showing = false
		token += 1
		local myToken = token
		stopStep()

		-- Cut to black for 0.15s, then fade out over 0.6s
		blackCut.BackgroundTransparency = 0
		blackCut.Visible = true
		vhsFrame.Visible = false

		task.delay(0.15, function()
			if token ~= myToken then
				return
			end
			local tween = TweenService:Create(
				blackCut,
				TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ BackgroundTransparency = 1 }
			)
			fadeTween = tween
			tween.Completed:Once(function()
				if token == myToken then
					blackCut.Visible = false
					fadeTween = nil
				end
			end)
			tween:Play()
		end)
	end

	local function onTapeCardChanged()
		local value = gameState:GetAttribute("TapeCard")
		if type(value) == "string" and value ~= "" then
			showCard(value)
		else
			hideCard()
		end
	end

	local attrConn = gameState:GetAttributeChangedSignal("TapeCard"):Connect(onTapeCardChanged)
	gui.Destroying:Once(function()
		attrConn:Disconnect()
		stopStep()
	end)

	onTapeCardChanged()
end

return TitleCard
