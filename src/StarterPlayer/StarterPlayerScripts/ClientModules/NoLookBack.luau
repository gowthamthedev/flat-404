-- NoLookBack: for the Tape 3 run ("DON'T LOOK BACK").
-- Watches GameState attribute "RunDir" (a Vector3; nil = off). If you turn
-- your camera further away than Config.NoLookBack.MaxAngleDegrees for too
-- long, static creeps in and she takes you.
--
-- How to test in Roblox Studio:
--   While playing, switch to Server view and run in the Command Bar:
--     game.ReplicatedStorage.GameState:SetAttribute("RunDir", Vector3.new(0, 0, 1))
--   And to stop:
--     game.ReplicatedStorage.GameState:SetAttribute("RunDir", nil)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local player = Players.LocalPlayer
local gameState = ReplicatedStorage:WaitForChild("GameState")
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local lookedBackRemote = remotes:WaitForChild("LookedBack") :: RemoteEvent

local cfg = Config.NoLookBack

local COLS, ROWS = 24, 16
local STATIC_INTERVAL = 1 / 14
local MIN_SHADE, MAX_SHADE = 20, 230
local FADE_OUT_SPEED = 5

local shades: { Color3 } = {}
for value = MIN_SHADE, MAX_SHADE do
	shades[value] = Color3.fromRGB(value, value, value)
end

local NoLookBack = {}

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

function NoLookBack.init()
	if initialized then
		return
	end
	initialized = true

	local playerGui = player:WaitForChild("PlayerGui")
	local gui: ScreenGui = make("ScreenGui", {
		Name = "Flat404NoLookBack",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 26,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)

	-- Full-screen static grid (matching TVDisplay style)
	local staticFrame: Frame = make("Frame", {
		Name = "StaticOverlay",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 1,
	}, gui)

	local cells: { Frame } = {}
	for y = 0, ROWS - 1 do
		for x = 0, COLS - 1 do
			local cell: Frame = make("Frame", {
				BorderSizePixel = 0,
				Size = UDim2.fromScale(1 / COLS, 1 / ROWS),
				Position = UDim2.fromScale(x / COLS, y / ROWS),
				BackgroundColor3 = shades[math.random(MIN_SHADE, MAX_SHADE)],
				BackgroundTransparency = 1,
				ZIndex = 1,
			}, staticFrame)
			table.insert(cells, cell)
		end
	end

	-- Small top reminder while RunDir is active
	local reminderLabel: TextLabel = make("TextLabel", {
		Name = "Reminder",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 56),
		Size = UDim2.fromOffset(320, 32),
		BackgroundColor3 = Color3.fromRGB(16, 4, 6),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBlack,
		TextSize = 16,
		TextColor3 = Color3.fromRGB(245, 75, 75),
		Text = "DON'T LOOK BACK",
		Visible = false,
		ZIndex = 3,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(0, 6) }, reminderLabel)

	local stoppedUntilChange = false
	local graceElapsed = 0
	local lookBackElapsed = 0
	local lookingBack = false
	local staticAlpha = 0
	local staticTick = 0

	local function getFlatRunDir(): Vector3?
		local runDir = gameState:GetAttribute("RunDir")
		if typeof(runDir) ~= "Vector3" then
			return nil
		end
		local flat = Vector3.new(runDir.X, 0, runDir.Z)
		if flat.Magnitude < 1e-4 then
			return nil
		end
		return flat.Unit
	end

	local function isActive(): boolean
		if stoppedUntilChange then
			return false
		end
		if player:GetAttribute("Downed") == true then
			return false
		end
		return getFlatRunDir() ~= nil
	end

	local function resetEpisode()
		graceElapsed = 0
		lookBackElapsed = 0
		lookingBack = false
	end

	local function refreshActive()
		local active = isActive()
		reminderLabel.Visible = active
		if not active then
			resetEpisode()
		end
	end

	local function applyStaticVisuals(dt: number)
		if staticAlpha <= 0.005 then
			staticFrame.Visible = false
			return
		end
		staticFrame.Visible = true
		local cellTransp = 1 - 0.9 * math.clamp(staticAlpha, 0, 1)

		staticTick += dt
		local reshuffle = staticTick >= STATIC_INTERVAL
		if reshuffle then
			staticTick = 0
		end
		for _, cell in cells do
			cell.BackgroundTransparency = cellTransp
			if reshuffle then
				cell.BackgroundColor3 = shades[math.random(MIN_SHADE, MAX_SHADE)]
			end
		end
	end

	local conns: { RBXScriptConnection } = {}

	table.insert(conns, gameState:GetAttributeChangedSignal("RunDir"):Connect(function()
		stoppedUntilChange = false
		resetEpisode()
		refreshActive()
	end))

	table.insert(conns, player:GetAttributeChangedSignal("Downed"):Connect(function()
		refreshActive()
	end))

	table.insert(conns, RunService.RenderStepped:Connect(function(dt)
		local active = isActive()
		reminderLabel.Visible = active

		local flatRun = if active then getFlatRunDir() else nil
		local camera = workspace.CurrentCamera
		if active and flatRun and camera then
			local camLook = camera.CFrame.LookVector
			local flatLook = Vector3.new(camLook.X, 0, camLook.Z)
			local isTurningBack = false
			if flatLook.Magnitude > 1e-4 then
				local dot = math.clamp(flatLook.Unit:Dot(flatRun), -1, 1)
				local angleDeg = math.deg(math.acos(dot))
				isTurningBack = angleDeg > cfg.MaxAngleDegrees
			end

			if isTurningBack then
				graceElapsed += dt
				if graceElapsed > cfg.GraceSeconds then
					if not lookingBack then
						lookingBack = true
						SoundUtil.playOnce(SoundService, "Whisper", { Volume = 0.85 })
					end
					lookBackElapsed += dt
					staticAlpha = math.clamp(lookBackElapsed / math.max(0.05, cfg.TakeSeconds), 0, 1)
					if lookBackElapsed >= cfg.TakeSeconds then
						stoppedUntilChange = true
						resetEpisode()
						reminderLabel.Visible = false
						lookedBackRemote:FireServer()
					end
				end
			else
				resetEpisode()
				staticAlpha = math.max(0, staticAlpha - dt * FADE_OUT_SPEED)
			end
		else
			staticAlpha = math.max(0, staticAlpha - dt * FADE_OUT_SPEED)
		end

		applyStaticVisuals(dt)
	end))

	gui.Destroying:Once(function()
		for _, conn in conns do
			conn:Disconnect()
		end
		table.clear(conns)
	end)

	refreshActive()
end

return NoLookBack