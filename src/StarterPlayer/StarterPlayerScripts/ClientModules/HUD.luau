-- HUD: everything drawn on the player's screen.
-- Reads ReplicatedStorage.GameState attributes (written by the server)
-- and shows: clock, objectives, team items, messages, battery/stamina,
-- big title screens, and the "caught" / "hiding" overlays.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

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

local tapeLabel: TextLabel
local clockOverride: string? = nil

local messageToken = 0
local messageTween: Tween? = nil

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

	-- Clock (top right)
	local clockBox = make("Frame", {
		Size = UDim2.fromOffset(190, 64),
		Position = UDim2.new(1, -210, 0, 50),
		BackgroundColor3 = Color3.fromRGB(10, 10, 14),
		BackgroundTransparency = 0.35,
	}, gui)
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
		TextSize = 12,
		TextColor3 = Color3.fromRGB(200, 80, 80),
		Text = "TAPE 1 - HER EVENING",
	}, clockBox)

	-- Objectives (top left)
	local objBox = make("Frame", {
		Size = UDim2.fromOffset(340, 215),
		Position = UDim2.fromOffset(20, 50),
		BackgroundColor3 = Color3.fromRGB(10, 10, 14),
		BackgroundTransparency = 0.35,
	}, gui)
	corner(objBox, 8)
	make("UIPadding", {
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
		PaddingTop = UDim.new(0, 8),
	}, objBox)
	make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 22),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBlack,
		TextSize = 14,
		TextColor3 = Color3.fromRGB(200, 80, 80),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "OBJECTIVES",
	}, objBox)
	objectiveLabel = make("TextLabel", {
		Size = UDim2.new(1, 0, 1, -50),
		Position = UDim2.fromOffset(0, 24),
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
		Position = UDim2.new(0, 0, 1, -26),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextColor3 = Color3.fromRGB(235, 200, 110),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	}, objBox)

	-- Battery + stamina (bottom left)
	local bars = make("Frame", {
		Size = UDim2.fromOffset(240, 58),
		Position = UDim2.new(0, 20, 1, -78),
		BackgroundColor3 = Color3.fromRGB(10, 10, 14),
		BackgroundTransparency = 0.35,
	}, gui)
	corner(bars, 8)
	batteryText = make("TextLabel", {
		Size = UDim2.new(1, -20, 0, 16),
		Position = UDim2.fromOffset(10, 6),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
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
	make("TextLabel", {
		Size = UDim2.fromOffset(420, 20),
		Position = UDim2.new(1, -440, 1, -34),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		TextSize = 13,
		TextColor3 = Color3.fromRGB(170, 170, 180),
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "F torch   C phone camera   Shift run   E interact   Space hold breath",
	}, gui)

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
end

return HUD
