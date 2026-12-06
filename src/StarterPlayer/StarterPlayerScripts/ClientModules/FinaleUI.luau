-- FinaleUI: small shared helpers for the lamp finale's client modules (LampFinale, LampRing,
-- LampFilm, MorningReport). Nothing here talks to the server or changes the world.
-- Tunables come from Config.LampFinale through cfg(key, default): only a missing (nil) key, or one
-- of the wrong type, falls back to the default, so `false` works.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local player = Players.LocalPlayer

local FinaleUI = {}

function FinaleUI.cfg(key: string, default: any): any
	local section = (Config :: any).LampFinale
	if typeof(section) ~= "table" then
		return default
	end
	local value = section[key]
	if value == nil or (default ~= nil and typeof(value) ~= typeof(default)) then
		return default
	end
	return value
end

FinaleUI.PALETTE = {
	INK = Color3.fromRGB(14, 12, 16),
	PANEL = Color3.fromRGB(22, 22, 28),
	CARD = Color3.fromRGB(34, 34, 42),
	RED = Color3.fromRGB(186, 34, 34),
	CREAM = Color3.fromRGB(240, 232, 214),
	DIM = Color3.fromRGB(170, 160, 150),
	GOLD = Color3.fromRGB(236, 190, 90),
	WHITE = Color3.fromRGB(240, 240, 244),
}
local P = FinaleUI.PALETTE

function FinaleUI.make(className: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(className)
	for name, value in props do
		(inst :: any)[name] = value
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end
local make = FinaleUI.make

function FinaleUI.reduced(): boolean
	return player:GetAttribute("ReduceFlashes") == true
end

function FinaleUI.serverNow(): number
	return workspace:GetServerTimeNow()
end

function FinaleUI.isStudio(): boolean
	return RunService:IsStudio()
end

function FinaleUI.gameState(): Instance
	return ReplicatedStorage:WaitForChild("GameState")
end

-- JSON from a GameState attribute: a table, or nil for anything else.
function FinaleUI.decode(raw: any): { [any]: any }?
	if typeof(raw) ~= "string" or raw == "" then
		return nil
	end
	local ok, result = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	if ok and typeof(result) == "table" then
		return result
	end
	return nil
end

-- The smallest UIScale for a screen: UIMinScale, or UIMinScaleShort on a short (landscape phone) screen.
function FinaleUI.minScale(vp: Vector2): number
	if vp.Y < FinaleUI.cfg("ShortScreenHeight", 430) then
		return FinaleUI.cfg("UIMinScaleShort", 0.72)
	end
	return FinaleUI.cfg("UIMinScale", 0.85)
end

-- A UIScale on `target` that follows the screen size, clamped to [UIMinScale, UIMaxScale].
-- (LobbyUI.scaleWith, with the clamp and a way to stop it.) Returns the function that stops it.
-- `shortFloor`: on a short screen the floor is UIMinScaleShort instead (the morning report uses it).
function FinaleUI.scaleWith(target: GuiObject, compute: (Vector2) -> number, shortFloor: boolean?): () -> ()
	local scale = make("UIScale", {}, target)
	local camConn: RBXScriptConnection? = nil
	local function update()
		local camera = workspace.CurrentCamera
		if camera and scale.Parent then
			local vp = camera.ViewportSize
			local lo = if shortFloor then FinaleUI.minScale(vp) else FinaleUI.cfg("UIMinScale", 0.85)
			local hi = math.max(lo, FinaleUI.cfg("UIMaxScale", 1.3))
			local s = compute(vp)
			scale.Scale = math.clamp(if s == s then s else 1, lo, hi)
		end
	end
	local function watch()
		if camConn then
			camConn:Disconnect()
			camConn = nil
		end
		local camera = workspace.CurrentCamera
		if camera then
			camConn = camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
		end
		update()
	end
	local wsConn = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watch)
	watch()
	return function()
		wsConn:Disconnect()
		if camConn then
			camConn:Disconnect()
			camConn = nil
		end
	end
end

-- Game minutes since 00:00 (fractional) -> "11:03 PM". Floors first: HUD's formula uses %d.
function FinaleUI.formatClock(minutes: number): string
	local whole = math.floor(minutes)
	local h24 = math.floor(whole / 60) % 24
	local m = whole % 60
	local suffix = if h24 >= 12 then "PM" else "AM"
	local h12 = h24 % 12
	if h12 == 0 then
		h12 = 12
	end
	return string.format("%d:%02d %s", h12, m, suffix)
end

-- Seconds -> "9 min 41 s" / "41 s".
function FinaleUI.formatDuration(seconds: number): string
	local s = math.max(0, math.floor(seconds + 0.5))
	if s < 60 then
		return string.format("%d s", s)
	end
	return string.format("%d min %d s", math.floor(s / 60), s % 60)
end

-- A plain text label: never RichText (player names go in here), wrapped, a soft black outline,
-- and at least 24 px at scale 1 (the UIScale floor of 0.85 keeps it above 20 px on a phone).
function FinaleUI.label(parent: Instance?, props: { [string]: any }): TextLabel
	local lbl = make("TextLabel", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamMedium,
		TextSize = 24,
		TextColor3 = P.CREAM,
		TextWrapped = true,
		Text = "",
	})
	for name, value in props do
		(lbl :: any)[name] = value
	end
	lbl.RichText = false
	lbl.TextSize = math.max(lbl.TextSize, 24)
	make("UIStroke", { Color = Color3.new(0, 0, 0), Transparency = 0.5, Thickness = 1 }, lbl)
	if parent then
		lbl.Parent = parent
	end
	return lbl
end

-- A thumb-sized button (58 tall): a dark square box with a thin cream edge (the HUD's look).
-- A small press squash, none with Reduce flashes.
function FinaleUI.bigButton(parent: Instance?, text: string, width: number): TextButton
	local button = make("TextButton", {
		Size = UDim2.fromOffset(width, 58),
		BackgroundColor3 = Color3.fromRGB(14, 14, 18),
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Font = Enum.Font.GothamBold,
		TextSize = 24,
		TextColor3 = P.CREAM,
		TextWrapped = true,
		RichText = false,
		Text = text,
	})
	make("UICorner", { CornerRadius = UDim.new(0, 3) }, button)
	make("UIStroke", { Color = P.CREAM, Thickness = 1.5, Transparency = 0.45, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, button)
	make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, button)
	local squash = make("UIScale", { Name = "Press" }, button)
	local function press(down: boolean)
		if FinaleUI.reduced() then
			squash.Scale = 1
			return
		end
		TweenService:Create(squash, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = if down then 0.94 else 1 }):Play()
	end
	button.MouseButton1Down:Connect(function()
		press(true)
	end)
	button.MouseButton1Up:Connect(function()
		press(false)
	end)
	button.MouseLeave:Connect(function()
		press(false)
	end)
	if parent then
		button.Parent = parent
	end
	return button
end

-- MAP ---------------------------------------------------------------------------------------------

local function mapChild(folder: string, name: string): Instance?
	local map = workspace:FindFirstChild("Map")
	local f = map and map:FindFirstChild(folder)
	return f and f:FindFirstChild(name)
end

function FinaleUI.lampPart(): BasePart?
	local lamp = mapChild("Interact", "PoojaLamp")
	if lamp and lamp:IsA("BasePart") then
		return lamp
	end
	return nil
end

-- GameManager's lamp prompt: the first ProximityPrompt on PoojaLamp that is not a FlavourPrompt.
function FinaleUI.lampPrompt(): ProximityPrompt?
	local lamp = FinaleUI.lampPart()
	if not lamp then
		return nil
	end
	for _, child in lamp:GetChildren() do
		if child:IsA("ProximityPrompt") and child.Name ~= "FlavourPrompt" then
			return child
		end
	end
	return nil
end

-- Where the flame sits: the dressed lamp's LampFlame / Wick attachments, else just above the part.
function FinaleUI.wickPosition(): Vector3?
	local lamp = FinaleUI.lampPart()
	if not lamp then
		return nil
	end
	local glow = lamp:FindFirstChild("LampFlame")
	if glow and glow:IsA("Attachment") then
		return glow.WorldPosition
	end
	for _, child in lamp:GetChildren() do
		if child:IsA("Attachment") and string.match(child.Name, "^Wick%d") then
			return child.WorldPosition
		end
	end
	return lamp.Position + Vector3.new(0, 0.85, 0)
end

-- True if a point is over Floor_Pooja (GameManager's inPoojaRoom footprint test).
function FinaleUI.inPooja(pos: Vector3): boolean
	local floor = mapChild("Structure", "Floor_Pooja")
	if not floor or not floor:IsA("BasePart") then
		return false
	end
	local localPos = floor.CFrame:PointToObjectSpace(pos)
	return math.abs(localPos.X) <= floor.Size.X / 2 and math.abs(localPos.Z) <= floor.Size.Z / 2
end

-- Where the server parks her: ParkStudsFromDoor outside Door_Pooja, away from Floor_Pooja.
-- Returns the spot (y = 0) and the flat direction out of the pooja room, or nil.
function FinaleUI.parkSpot(): (Vector3?, Vector3?)
	local door = mapChild("Doors", "Door_Pooja")
	local floor = mapChild("Structure", "Floor_Pooja")
	if not door or not door:IsA("BasePart") or not floor or not floor:IsA("BasePart") then
		return nil, nil
	end
	local closed = door:GetAttribute("ClosedCFrame")
	local doorPos = if typeof(closed) == "CFrame" then closed.Position else door.Position
	local away = Vector3.new(doorPos.X - floor.Position.X, 0, doorPos.Z - floor.Position.Z)
	if away.Magnitude < 0.05 then
		return nil, nil
	end
	local dir = away.Unit
	local spot = Vector3.new(doorPos.X, 0, doorPos.Z) + dir * FinaleUI.cfg("ParkStudsFromDoor", 3)
	return spot, dir
end

function FinaleUI.localRoot(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

-- Cut a string to at most n characters (UTF-8 safe), "" for anything that is not a string.
function FinaleUI.cut(value: any, n: number): string
	if typeof(value) ~= "string" then
		return ""
	end
	local len = utf8.len(value)
	if len == nil then
		-- not valid UTF-8: keep plain ASCII only
		return string.sub((string.gsub(value, "[\128-\255]", "")), 1, n)
	end
	if len <= n then
		return value
	end
	local stop = utf8.offset(value, n + 1)
	return if stop then string.sub(value, 1, stop - 1) else value
end

return FinaleUI
