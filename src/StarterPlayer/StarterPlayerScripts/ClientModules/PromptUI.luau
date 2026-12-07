-- PromptUI: our own look for every ProximityPrompt (lobby and nights), in place of Roblox's default box.
-- A small dark box beside the thing: the key in a square, the action ("Open", "Take") in white with the
-- object's name small and grey above it. Holding fills the key square from the bottom. While its prompt
-- shows, the thing you can use gets a thin white outline (a Highlight that is never drawn through walls).
--
-- How: this client sets Style = Custom on every prompt it sees (only on this screen; the server's prompt
-- keeps its hold time, distance and Triggered exactly as before), then draws its own box on
-- ProximityPromptService.PromptShown and removes it on PromptHidden. Touch and mouse: pressing the box
-- holds the prompt (InputHoldBegin / InputHoldEnd), like Roblox's own box.
-- Kill switch: Config.UI.CustomPrompts = false keeps Roblox's default boxes; Config.UI.PromptOutline =
-- false keeps the boxes but drops the outline.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local player = Players.LocalPlayer

local PromptUI = {}

local ACTION_FONT, ACTION_SIZE = Enum.Font.GothamMedium, 17
local OBJECT_FONT, OBJECT_SIZE = Enum.Font.GothamMedium, 12
local KEY_FONT = Enum.Font.GothamBold
local KEY_BOX = 30
local BOX_HEIGHT = 46
local PAD = 8
local GAP = 10
local LONG_HOLD = 8 -- a hold longer than this (the lamp) shows the key pressed instead of a slow fill
local WHITE = Color3.fromRGB(242, 240, 236)
local GREY = Color3.fromRGB(168, 166, 160)
local BOX = Color3.fromRGB(10, 10, 12)

type Shown = {
	gui: BillboardGui,
	outline: Highlight?,
	conns: { RBXScriptConnection },
}

local shown: { [ProximityPrompt]: Shown } = {}

local function uiCfg(key: string, default: any): any
	local t = (Config :: any).UI
	if typeof(t) == "table" and t[key] ~= nil then
		return t[key]
	end
	return default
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

local function keyText(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType): string
	if inputType == Enum.ProximityPromptInputType.Touch then
		return "TAP"
	end
	local code = if inputType == Enum.ProximityPromptInputType.Gamepad then prompt.GamepadKeyCode else prompt.KeyboardKeyCode
	local text = UserInputService:GetStringForKeyCode(code)
	text = string.gsub(text, "^Button", "")
	if text == "" then
		text = code.Name
	end
	return string.upper(text)
end

-- The part or attachment the box floats beside.
local function anchorOf(prompt: ProximityPrompt): Instance?
	local parent = prompt.Parent
	if parent and (parent:IsA("BasePart") or parent:IsA("Attachment")) then
		return parent
	end
	if parent and parent:IsA("Model") then
		return parent.PrimaryPart or parent:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

-- The furniture is Blender props in Map.Dressing; the block a prompt sits on is still there but
-- unseen (tools/studio/dress-props.luau), so outlining the block shows nothing: the wall clock and
-- the fridge had no outline. This finds the prop that stands where an unseen part is: the model
-- whose box is nearest to the part's middle (within OutlinePropStuds), the smaller one on a tie.
local propAt: { [BasePart]: Model | boolean } = setmetatable({}, { __mode = "k" }) :: any

local function dressingProp(part: BasePart, maxSize: number): Model?
	local known = propAt[part]
	if known ~= nil then
		return if typeof(known) == "Instance" and known.Parent then known else nil
	end
	local map = workspace:FindFirstChild("Map")
	local dressing = map and map:FindFirstChild("Dressing")
	local best: Model? = nil
	local bestGap, bestVolume = uiCfg("OutlinePropStuds", 1.2), math.huge
	for _, model in if dressing then dressing:GetChildren() else {} do
		if model:IsA("Model") then
			local frame, size = model:GetBoundingBox()
			if size.Magnitude <= maxSize then
				-- how far the part's middle is outside the model's box (0 = inside it)
				local p = frame:PointToObjectSpace(part.Position)
				local gap = Vector3.new(
					math.max(math.abs(p.X) - size.X / 2, 0),
					math.max(math.abs(p.Y) - size.Y / 2, 0),
					math.max(math.abs(p.Z) - size.Z / 2, 0)
				).Magnitude
				local volume = size.X * size.Y * size.Z
				if gap < bestGap - 0.01 or (math.abs(gap - bestGap) <= 0.01 and volume < bestVolume) then
					best, bestGap, bestVolume = model, gap, volume
				end
			end
		end
	end
	if dressing then
		propAt[part] = best or false -- props do not move: look once (not before the map is there)
	end
	return best
end

-- What gets the white outline: a small model the part belongs to, else the part itself.
-- Huge things (a whole wall, a room) and fully see-through trigger parts get none.
local function outlineTarget(prompt: ProximityPrompt): Instance?
	local maxSize = uiCfg("OutlineMaxStuds", 24)
	local parent = prompt.Parent
	if parent and parent:IsA("Attachment") then
		parent = parent.Parent
	end
	if parent and parent:IsA("BasePart") then
		local model = parent.Parent
		if model and model:IsA("Model") and model ~= workspace then
			local ok, size = pcall(function()
				return (model :: Model):GetExtentsSize()
			end)
			if ok and size.Magnitude <= maxSize then
				return model
			end
		end
		if parent.Size.Magnitude > maxSize then
			return nil
		end
		if parent.Transparency >= 0.95 then
			-- an unseen part dressed by a prop welded inside it (a door and its DoorSkin), or by a
			-- prop standing in its place in Map.Dressing (the clock, the fridge, the cot): outline that
			local skin = parent:FindFirstChildWhichIsA("Model")
			return skin or dressingProp(parent, maxSize)
		end
		return parent
	elseif parent and parent:IsA("Model") then
		local ok, size = pcall(function()
			return (parent :: Model):GetExtentsSize()
		end)
		if ok and size.Magnitude <= maxSize then
			return parent
		end
	end
	return nil
end

local function textWidth(text: string, font: Enum.Font, size: number): number
	if text == "" then
		return 0
	end
	return TextService:GetTextSize(text, size, font, Vector2.new(1000, 100)).X
end

local function hide(prompt: ProximityPrompt)
	local s = shown[prompt]
	if not s then
		return
	end
	shown[prompt] = nil
	for _, conn in s.conns do
		conn:Disconnect()
	end
	s.gui:Destroy()
	if s.outline then
		s.outline:Destroy()
	end
end

local function show(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType)
	hide(prompt)
	local anchor = anchorOf(prompt)
	if not anchor then
		return
	end
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return
	end

	local gui: BillboardGui = make("BillboardGui", {
		Name = "Flat404Prompt",
		Adornee = anchor,
		AlwaysOnTop = true,
		Active = true,
		LightInfluence = 0,
		ResetOnSpawn = false,
		ClipsDescendants = false,
		Size = UDim2.fromOffset(160, BOX_HEIGHT),
		SizeOffset = Vector2.new(0.62, 0), -- beside the thing, not over it (first person looks right at it)
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	local scale = make("UIScale", { Scale = 0.92 }, gui)

	local box = make("Frame", {
		Name = "Box",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = BOX,
		BackgroundTransparency = 0.28,
		BorderSizePixel = 0,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(0, 4) }, box)
	make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = WHITE,
		Transparency = 0.82,
		Thickness = 1,
	}, box)

	local key = make("Frame", {
		Name = "Key",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, PAD, 0.5, 0),
		Size = UDim2.fromOffset(KEY_BOX, KEY_BOX),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
	}, box)
	make("UICorner", { CornerRadius = UDim.new(0, 3) }, key)
	make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = WHITE,
		Transparency = 0.1,
		Thickness = 1.5,
	}, key)
	local fill = make("Frame", {
		Name = "Fill",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
	}, key)
	local keyLabel = make("TextLabel", {
		Name = "Label",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = KEY_FONT,
		TextSize = 15,
		TextColor3 = WHITE,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.35,
		ZIndex = 2,
		Text = "",
	}, key)

	local objectLabel = make("TextLabel", {
		Name = "Object",
		BackgroundTransparency = 1,
		Font = OBJECT_FONT,
		TextSize = OBJECT_SIZE,
		TextColor3 = GREY,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	}, box)
	local actionLabel = make("TextLabel", {
		Name = "Action",
		BackgroundTransparency = 1,
		Font = ACTION_FONT,
		TextSize = ACTION_SIZE,
		TextColor3 = WHITE,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	}, box)

	local function layout()
		local keyName = keyText(prompt, inputType)
		keyLabel.Text = keyName
		keyLabel.TextSize = if #keyName > 2 then 10 else 15
		local object = string.upper(prompt.ObjectText)
		local action = prompt.ActionText
		objectLabel.Text = object
		actionLabel.Text = action
		local left = PAD + KEY_BOX + GAP
		local width = math.max(textWidth(object, OBJECT_FONT, OBJECT_SIZE), textWidth(action, ACTION_FONT, ACTION_SIZE))
		gui.Size = UDim2.fromOffset(math.ceil(left + width + PAD + 6), BOX_HEIGHT)
		local textW = UDim2.new(1, -left, 0, 0)
		if object ~= "" then
			objectLabel.Visible = true
			objectLabel.Position = UDim2.fromOffset(left, 7)
			objectLabel.Size = textW + UDim2.fromOffset(0, 13)
			actionLabel.Position = UDim2.fromOffset(left, 21)
			actionLabel.Size = textW + UDim2.fromOffset(0, 18)
		else
			objectLabel.Visible = false
			actionLabel.Position = UDim2.new(0, left, 0.5, -9)
			actionLabel.Size = textW + UDim2.fromOffset(0, 18)
		end
	end
	layout()

	local fillTween: Tween? = nil
	local function setFill(goal: number, seconds: number)
		if fillTween then
			fillTween:Cancel()
		end
		if seconds <= 0 then
			fill.Size = UDim2.fromScale(1, goal)
			return
		end
		fillTween = TweenService:Create(fill, TweenInfo.new(seconds, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(1, goal) })
		fillTween:Play()
	end

	local conns: { RBXScriptConnection } = {}
	for _, prop in { "ActionText", "ObjectText", "KeyboardKeyCode", "GamepadKeyCode" } do
		table.insert(conns, prompt:GetPropertyChangedSignal(prop):Connect(layout))
	end
	table.insert(conns, prompt.PromptButtonHoldBegan:Connect(function()
		local hold = prompt.HoldDuration
		if hold <= 0 then
			return
		end
		if hold > LONG_HOLD then
			setFill(1, 0.12)
		else
			setFill(1, hold)
		end
	end))
	table.insert(conns, prompt.PromptButtonHoldEnded:Connect(function()
		setFill(0, 0.15)
	end))
	table.insert(conns, prompt.Destroying:Connect(function()
		hide(prompt)
	end))
	table.insert(conns, prompt.Triggered:Connect(function()
		setFill(0, 0.2)
		scale.Scale = 1.08
		TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end))

	-- touch and mouse: pressing the box holds the prompt
	if inputType == Enum.ProximityPromptInputType.Touch or prompt.ClickablePrompt then
		local button = make("TextButton", {
			Name = "Press",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Text = "",
			ZIndex = 5,
		}, gui)
		local holding = false
		table.insert(conns, button.InputBegan:Connect(function(input)
			-- a click only counts with a free mouse: with the mouse locked to the middle (first person)
			-- any click would land on the box
			local press = input.UserInputType == Enum.UserInputType.Touch
				or (input.UserInputType == Enum.UserInputType.MouseButton1
					and UserInputService.MouseBehavior == Enum.MouseBehavior.Default)
			if press and input.UserInputState ~= Enum.UserInputState.Change then
				holding = true
				prompt:InputHoldBegin()
			end
		end))
		table.insert(conns, button.InputEnded:Connect(function(input)
			if holding and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1) then
				holding = false
				prompt:InputHoldEnd()
			end
		end))
		table.insert(conns, gui.Destroying:Connect(function()
			if holding then
				holding = false
				pcall(function()
					prompt:InputHoldEnd()
				end)
			end
		end))
	end

	local outline: Highlight? = nil
	if uiCfg("PromptOutline", true) then
		local target = outlineTarget(prompt)
		local camera = workspace.CurrentCamera
		if target and camera then
			outline = make("Highlight", {
				Name = "Flat404PromptOutline",
				Adornee = target,
				DepthMode = Enum.HighlightDepthMode.Occluded,
				FillTransparency = 1,
				OutlineColor = WHITE,
				OutlineTransparency = 1,
			}, camera)
			TweenService:Create(outline :: Highlight, TweenInfo.new(0.2), {
				OutlineTransparency = uiCfg("OutlineTransparency", 0.3),
			}):Play()
		end
	end

	gui.Parent = playerGui
	TweenService:Create(scale, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	shown[prompt] = { gui = gui, outline = outline, conns = conns }
end

local function claim(inst: Instance)
	if not inst:IsA("ProximityPrompt") then
		return
	end
	local prompt = inst :: ProximityPrompt
	if prompt.Style ~= Enum.ProximityPromptStyle.Custom then
		prompt.Style = Enum.ProximityPromptStyle.Custom
	end
	-- a server write of Style replicates back over ours: take it again
	prompt:GetPropertyChangedSignal("Style"):Connect(function()
		if prompt.Style ~= Enum.ProximityPromptStyle.Custom then
			prompt.Style = Enum.ProximityPromptStyle.Custom
		end
	end)
end

function PromptUI.init()
	if uiCfg("CustomPrompts", true) == false then
		return
	end
	ProximityPromptService.PromptShown:Connect(function(prompt, inputType)
		if prompt.Style == Enum.ProximityPromptStyle.Custom then
			local ok, err = pcall(show, prompt, inputType)
			if not ok then
				warn("[PromptUI] " .. tostring(err))
			end
		end
	end)
	ProximityPromptService.PromptHidden:Connect(hide)
	workspace.DescendantAdded:Connect(claim)
	for _, inst in workspace:GetDescendants() do
		claim(inst)
	end
end

return PromptUI
