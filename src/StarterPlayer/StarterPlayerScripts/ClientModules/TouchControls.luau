-- TouchControls: the phone's own RUN, CROUCH and TORCH buttons, in an arc round Roblox's jump button.
--
-- They were ContextActionService touch buttons before. On a phone (Galaxy A06 in the Device
-- Simulator, 2026-12-06) those came out wherever ContextActionGui put them: RUN on top of the jump
-- button and TORCH half off the screen, which is what the playtesters meant by "fix mobile
-- controls". These are placed from the real jump button's place and size, so they keep clear of it
-- on phones and tablets, and they are big enough for a thumb (Config.UI.TouchButtonMin).
--
-- Touch devices only, game mode only. The keyboard and gamepad bindings stay where they are
-- (Movement.luau, Phone.luau); this module only calls what they expose.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local player = Players.LocalPlayer

local TouchControls = {}

local WHITE = Color3.fromRGB(242, 240, 236)
local INK = Color3.fromRGB(8, 8, 10)
local ON = Color3.fromRGB(150, 24, 20) -- the game's red: a button that is switched on

local function ui(key: string, default: number): number
	local t = (Config :: any).UI
	if typeof(t) == "table" and typeof(t[key]) == "number" then
		return t[key]
	end
	return default
end

type Button = { frame: TextButton, angle: number, lit: () -> boolean, shown: () -> boolean }

-- movement, phone: the modules' tables (Movement.setSprint / toggleCrouch / isCrouching,
-- Phone.toggleTorch / isTorchOn). A missing function leaves that button out.
function TouchControls.init(movement: any, phone: any)
	if not UserInputService.TouchEnabled then
		return
	end
	local playerGui = player:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "Flat404Touch"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 3
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	local buttons: { Button } = {}
	local function add(text: string, angle: number, lit: () -> boolean, shown: () -> boolean): TextButton
		local b = Instance.new("TextButton")
		b.Name = text
		b.AnchorPoint = Vector2.new(0.5, 0.5)
		b.BackgroundColor3 = INK
		b.BackgroundTransparency = 0.45
		b.AutoButtonColor = false
		b.Font = Enum.Font.GothamBold
		b.Text = text
		b.TextColor3 = WHITE
		b.TextScaled = true
		b.Visible = false
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0.14, 0)
		pad.PaddingRight = UDim.new(0.14, 0)
		pad.Parent = b
		local limit = Instance.new("UITextSizeConstraint")
		limit.MinTextSize = 8
		limit.MaxTextSize = 15
		limit.Parent = b
		local round = Instance.new("UICorner")
		round.CornerRadius = UDim.new(0.5, 0)
		round.Parent = b
		local edge = Instance.new("UIStroke")
		edge.Color = WHITE
		edge.Transparency = 0.55
		edge.Thickness = 1.5
		edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		edge.Parent = b
		b.Parent = gui
		table.insert(buttons, { frame = b, angle = angle, lit = lit, shown = shown })
		return b
	end

	local function onFeet(): boolean
		return player:GetAttribute("Downed") ~= true and player:GetAttribute("Hidden") ~= true
	end

	-- RUN: held (left of the jump button)
	if typeof(movement) == "table" and typeof(movement.setSprint) == "function" then
		local held = false
		local run = add("RUN", 180, function()
			return held
		end, onFeet)
		run.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				held = true
				movement.setSprint(true)
			end
		end)
		run.InputEnded:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				held = false
				movement.setSprint(false)
			end
		end)
	end
	-- CROUCH: a tap goes down, a tap comes up (up and left of the jump button)
	if typeof(movement) == "table" and typeof(movement.toggleCrouch) == "function" then
		local crouch = add("CROUCH", 228, function()
			return typeof(movement.isCrouching) == "function" and movement.isCrouching() == true
		end, onFeet)
		crouch.Activated:Connect(function()
			movement.toggleCrouch()
		end)
	end
	-- TORCH: a tap (above the jump button)
	if typeof(phone) == "table" and typeof(phone.toggleTorch) == "function" then
		local torch = add("TORCH", 276, function()
			return typeof(phone.isTorchOn) == "function" and phone.isTorchOn() == true
		end, function()
			return player:GetAttribute("Downed") ~= true
		end)
		torch.Activated:Connect(function()
			phone.toggleTorch()
		end)
	end

	-- Where Roblox's jump button is (centre and size, in this gui's pixels), or a guess from the
	-- screen when there is none (a custom touch layout).
	local function jump(): (Vector2, number)
		local touchGui = playerGui:FindFirstChild("TouchGui")
		local frame = touchGui and touchGui:FindFirstChild("TouchControlFrame")
		local button = frame and frame:FindFirstChild("JumpButton")
		if button and button:IsA("GuiObject") and button.AbsoluteSize.X > 0 then
			-- (AbsolutePosition is one space for every gui, whatever its inset setting: taking this
			-- gui's own away is all the conversion there is. Adding the inset as well put the
			-- buttons 25 pixels low, on top of each other.)
			local topLeft = button.AbsolutePosition - gui.AbsolutePosition
			return topLeft + button.AbsoluteSize / 2, button.AbsoluteSize.X
		end
		local size = gui.AbsoluteSize
		local j = if math.min(size.X, size.Y) <= 500 then 70 else 120
		return Vector2.new(size.X - j * 0.86, size.Y - j * 1.1), j
	end

	local function layout()
		local centre, j = jump()
		local size = math.max(ui("TouchButtonMin", 48), j * ui("TouchButtonJumpShare", 0.72))
		local radius = j / 2 + size / 2 + ui("TouchButtonGap", 10)
		local screen = gui.AbsoluteSize
		for _, b in buttons do
			local a = math.rad(b.angle)
			local x = centre.X + math.cos(a) * radius
			local y = centre.Y + math.sin(a) * radius -- (screen y runs down: 270 degrees is up)
			-- never off the screen
			x = math.clamp(x, size / 2 + 4, screen.X - size / 2 - 4)
			y = math.clamp(y, size / 2 + 4, screen.Y - size / 2 - 4)
			b.frame.Size = UDim2.fromOffset(size, size)
			b.frame.Position = UDim2.fromOffset(x, y)
		end
	end

	-- Shown while Roblox's own touch controls are (they hide in menus and while the film plays),
	-- lit while switched on. Checked a few times a second: nothing here needs a frame's precision.
	local accumulated = 0
	RunService.Heartbeat:Connect(function(dt)
		accumulated += dt
		if accumulated < 0.12 then
			return
		end
		accumulated = 0
		local touchGui = playerGui:FindFirstChild("TouchGui")
		local controlsUp = touchGui ~= nil and touchGui:IsA("ScreenGui") and touchGui.Enabled
		layout()
		for _, b in buttons do
			b.frame.Visible = controlsUp and b.shown()
			local lit = b.lit()
			b.frame.BackgroundColor3 = if lit then ON else INK
			b.frame.BackgroundTransparency = if lit then 0.15 else 0.45
		end
	end)
end

return TouchControls
