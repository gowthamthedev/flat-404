-- Cutscene: the opening film of a room's first night, on this client only.
--
--   black     "Chennai. 8:45 PM."                              rain
--   STREET    the gate and the name of the building, tilting up the wet face of it
--   ACROSS    the top floor's open corridor end, seen from across the lane: somebody stands
--             behind the grille. Lightning. Nobody stands behind the grille.
--   CORRIDOR  from that same grille, along the corridor to the door of 404 (lightning throws the
--             grille's shadow down it)
--   DOOR      the number plate
--   HALL      the dark hall, the TV wakes for a moment
--   title     FLAT 404
--
-- It starts when the night starts (GameState Phase becomes "Playing") the first time this client
-- sees that happen, and runs over the quiet first minute before the TV event: the server is not
-- asked for anything and does not wait, so each player can skip for themselves. While it runs the
-- camera is ours (set after every other script, each frame), the controls, prompts and other
-- screens are off, and the characters are hidden; all of it is put back at the end or on SKIP.
--
-- Everything on screen is a function of the film's time (SHOTS, FADES, CAPTIONS, the figure, the
-- extra lamps), so it can be held still for a screenshot; only lightning and sounds are one-off
-- events (CUES). "Reduce flashes": the lightning is Weather.luau's slow swell and the TV does not
-- flicker.
-- Studio: the workspace attribute CutsceneTest = "play" runs it now; a number holds it at that
-- second; nil lets go. Tunables: Config.Cutscene.

local ContextActionService = game:GetService("ContextActionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local Weather = require(script.Parent:WaitForChild("Weather"))

local player = Players.LocalPlayer
local cfg = Config.Cutscene

local Cutscene = {}

-- THE EDIT ----------------------------------------------------------------------------------------
-- Times in seconds from the start. A shot moves the camera from `a` to `b` (position, the point
-- it looks at, field of view) with an ease; `focus` = studs to what is sharp (nil = everything);
-- `haze` = the Atmosphere's Density for the shot (nil = the night's own: at that, anything 40
-- studs off is only a shape in the haze, which is right for the flat but hides a far subject).

type Key = { pos: Vector3, look: Vector3, fov: number }
type Shot = { name: string, t0: number, t1: number, a: Key, b: Key, focus: number?, haze: number? }

local function key(px, py, pz, lx, ly, lz, fov): Key
	return { pos = Vector3.new(px, py, pz), look = Vector3.new(lx, ly, lz), fov = fov }
end

-- The street is 177 studs under the flat since the building became thirteen floors (it was at
-- y = -80): the first shot's heights are measured up from it. The shot ends looking up the tower
-- (about four storeys of it and the lit windows above), so the building reads as tall.
local STREET = (Config.Storm and Config.Storm.StreetY) or -177.3
local SHOTS: { Shot } = {
	{ name = "Street", t0 = 2.0, t1 = 5.4, a = key(27, STREET + 2.6, 82, 6, STREET + 7.5, 41, 46), b = key(32, STREET + 3.4, 91, 3, STREET + 38, 41, 48), haze = 0.3 },
	{ name = "Across", t0 = 5.4, t1 = 9.7, a = key(-112, 9, -23, -60.5, 7.2, -34, 30), b = key(-98, 7.4, -29, -60.5, 7.0, -34, 23), focus = 44, haze = 0.22 },
	{ name = "Corridor", t0 = 10.0, t1 = 16.6, a = key(-57, 1.4, -35.4, -20, 3.2, -33.6, 62), b = key(-11, 4.7, -33.4, 2, 5.4, -28, 52) },
	{ name = "Door", t0 = 16.6, t1 = 19.7, a = key(-2.4, 5.2, -35.4, 0, 7.8, -27.6, 44), b = key(-0.9, 6.6, -31.8, 0, 8.9, -27.6, 34), focus = 5 },
	{ name = "Hall", t0 = 20.0, t1 = 24.4, a = key(11, 4.7, -8.6, -15, 4.2, -16, 50), b = key(4.5, 4.5, -10.6, -15, 4.1, -16, 40) },
}
local LENGTH = 28.6

-- The black over the picture: { from second, to second, from black (0-1), to black }.
local FADES = {
	{ 0, 2.0, 1, 1 },
	{ 2.0, 2.9, 1, 0 },
	{ 9.5, 9.75, 0, 1 },
	{ 9.75, 10.0, 1, 1 },
	{ 10.0, 10.5, 1, 0 },
	{ 19.5, 19.75, 0, 1 },
	{ 19.75, 20.0, 1, 1 },
	{ 20.0, 20.5, 1, 0 },
	{ 24.4, 27.7, 1, 1 }, -- the title card
	{ 27.7, LENGTH, 1, 0 }, -- back to your own eyes
}

-- The lines at the bottom: { from, to, text }. They type themselves in.
local CAPTIONS = {
	{ 0.4, 1.9, "Chennai. 13 April, 8:45 PM. Amavasai. Three days of rain." },
	{ 2.8, 5.2, "Harrington Apartment." },
	{ 5.9, 9.3, "Flat 404 stood empty—nobody stayed past the first week." },
	{ 10.6, 15.8, "Flat 404. Furnished. Six thousand rent." },
	{ 20.5, 24.1, "The broker's note at the door: 'Light Paati's lamp before midnight.'" },
}
local TITLE = { 24.9, 27.5 } -- FLAT 404 shows from..to

-- Somebody at the corridor's west grille, until the second flash.
local FIGURE = { from = 5.4, to = 8.42, at = Vector3.new(-59.1, 0, -35.2), facing = Vector3.new(-1, 0, 0) }

-- One-off events. west = the bolt stands out past the corridor's west end, north = behind the building.
local WEST, NORTH = math.pi, -math.pi / 2
local CUES: { { t: number, run: () -> () } } = {}

-- EXTRA LAMPS ---------------------------------------------------------------------------------------
-- A game server leaves the ground floor dark (its lamps belong to the lobby server) and the flat
-- has no power, so the film brings its own light: { from, to, where it looks for parts, part name, light }.
local LAMPS = {
	{ 0, 5.6, "Lobby", "StreetLampHead", { class = "PointLight", Color = Color3.fromRGB(255, 170, 80), Brightness = 2.6, Range = 46, Shadows = true } },
	{ 0, 5.6, "Lobby", "TubeLight", { class = "SurfaceLight", Face = Enum.NormalId.Bottom, Color = Color3.fromRGB(225, 240, 255), Brightness = 1.6, Range = 22, Angle = 120, Shadows = false } },
	{ 0, 5.6, "Lobby", "CabinBulb", { class = "PointLight", Color = Color3.fromRGB(255, 200, 130), Brightness = 1.2, Range = 14, Shadows = false } },
}
-- ...and lamps of its own: one just inside the corridor's west grille, behind her (the tube lights
-- are too weak to show her from across the lane), and a soft one in the dark hall. The first two
-- stand in front of the tower's face, above the street lamp's reach: without them the storeys over
-- the third are black and the street shot's tilt shows no tower.
local TOWER_GLOW = Color3.fromRGB(150, 170, 215)
local FILLS = {
	{ from = 0, to = 5.6, at = Vector3.new(8, STREET + 52, 62), Color = TOWER_GLOW, Brightness = 1.0, Range = 60, Shadows = false },
	{ from = 0, to = 5.6, at = Vector3.new(8, STREET + 100, 62), Color = TOWER_GLOW, Brightness = 0.8, Range = 60, Shadows = false },
	{ from = 5.2, to = 9.9, at = Vector3.new(-53, 10.5, -34), Color = Color3.fromRGB(255, 232, 196), Brightness = 2.4, Range = 26, Shadows = true },
	{ from = 19.8, to = 24.6, at = Vector3.new(-2, 9.5, -13), Color = Color3.fromRGB(120, 140, 190), Brightness = 0.4, Range = 40, Shadows = false },
}
-- The TV wakes: its screen throws a cold light for a moment.
local TV_BLIP = { from = 22.5, to = 23.1 }

-- STATE ---------------------------------------------------------------------------------------------

local gui: ScreenGui
local barTop: Frame
local barBottom: Frame
local black: Frame
local caption: TextLabel
local title: TextLabel
local subtitle: TextLabel
local skipButton: TextButton

local playing = false
local startedAt = 0
local heldAt: number? = nil -- Studio: the film stands still at this second
local nextCue = 1
local seen = false -- this client has seen a night start
local figure: Model? = nil
local lamps: { { from: number, to: number, light: Light } } = {}
local tvLight: SurfaceLight? = nil
local savedHaze: number? = nil -- the Atmosphere's own Density, put back at the end
local localParts: { Instance } = {}
local hiddenGuis: { [ScreenGui]: boolean } = {}
local guiConn: RBXScriptConnection? = nil
local savedDepth: { [string]: any }? = nil
local controls: any = nil

local RENDER_NAME = "Flat404Cutscene"
local SKIP_ACTION = "Flat404CutsceneSkip"

local function reduced(): boolean
	return player:GetAttribute("ReduceFlashes") == true
end

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(className)
	for name, value in props do
		(inst :: any)[name] = value
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- THE SCREEN ----------------------------------------------------------------------------------------

local function buildGui()
	gui = make("ScreenGui", {
		Name = "Flat404Cutscene",
		DisplayOrder = 60, -- over the HUD and every other screen
		IgnoreGuiInset = true,
		ScreenInsets = Enum.ScreenInsets.None, -- the black bars reach every edge, even past a phone's camera hole
		ResetOnSpawn = false,
		Enabled = false,
	}, player:WaitForChild("PlayerGui"))
	black = make("Frame", { Name = "Black", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 1 }, gui)
	barTop = make("Frame", { Name = "BarTop", Size = UDim2.fromScale(1, cfg.BarHeight), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 2 }, gui)
	barBottom = make("Frame", {
		Name = "BarBottom",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, cfg.BarHeight),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		ZIndex = 2,
	}, gui)
	caption = make("TextLabel", {
		Name = "Caption",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1 - cfg.BarHeight - 0.03),
		Size = UDim2.fromScale(0.84, 0.11),
		BackgroundTransparency = 1,
		Font = Enum.Font.SpecialElite,
		TextScaled = true,
		TextWrapped = true,
		TextColor3 = Color3.fromRGB(232, 226, 210),
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.35,
		Text = "",
		ZIndex = 3,
	}, gui)
	make("UITextSizeConstraint", { MinTextSize = 14, MaxTextSize = 30 }, caption)
	title = make("TextLabel", {
		Name = "Title",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.46),
		Size = UDim2.fromScale(0.8, 0.24),
		BackgroundTransparency = 1,
		Font = Enum.Font.SpecialElite,
		TextScaled = true,
		TextColor3 = Color3.fromRGB(196, 32, 30),
		Text = "FLAT 404",
		TextTransparency = 1,
		ZIndex = 3,
	}, gui)
	make("UITextSizeConstraint", { MinTextSize = 30, MaxTextSize = 120 }, title)
	subtitle = make("TextLabel", {
		Name = "Subtitle",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.6),
		Size = UDim2.fromScale(0.8, 0.07),
		BackgroundTransparency = 1,
		Font = Enum.Font.SpecialElite,
		TextScaled = true,
		TextColor3 = Color3.fromRGB(214, 206, 190),
		Text = "Light Paati's lamp before midnight.",
		TextTransparency = 1,
		ZIndex = 3,
	}, gui)
	make("UITextSizeConstraint", { MinTextSize = 12, MaxTextSize = 26 }, subtitle)
	-- a thumb-sized SKIP in the bottom bar's corner
	skipButton = make("TextButton", {
		Name = "Skip",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -52, 1, -14), -- clear of a phone's rounded corner
		Size = UDim2.fromOffset(132, 46),
		BackgroundColor3 = Color3.fromRGB(14, 14, 18),
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Font = Enum.Font.GothamBold,
		TextSize = 18,
		TextColor3 = Color3.fromRGB(235, 230, 220),
		Text = "SKIP  >>",
		Visible = false,
		ZIndex = 5,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(0, 3) }, skipButton)
	make("UIStroke", { Color = Color3.fromRGB(240, 232, 214), Thickness = 1.5, Transparency = 0.45 }, skipButton)
end

-- THE WORLD'S EXTRAS --------------------------------------------------------------------------------

-- Her, standing at the grille: the ghost's own model if the place has it, else a plain shape.
local function buildFigure(): Model
	local model: Model
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	local prefab = props and props:FindFirstChild("Mohini")
	if prefab and prefab:IsA("Model") then
		model = prefab:Clone()
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
				d.CanCollide = false
				d.CanQuery = false
				d.CanTouch = false
			elseif d:IsA("LuaSourceContainer") or d:IsA("Sound") then
				d:Destroy()
			end
		end
	else
		model = Instance.new("Model")
		local function block(name: string, size: Vector3, offset: Vector3, color: Color3)
			make("Part", { Name = name, Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Size = size, Position = offset, Color = color, Material = Enum.Material.Fabric }, model)
		end
		block("Saree", Vector3.new(1.7, 4.6, 1.1), Vector3.new(0, 2.3, 0), Color3.fromRGB(226, 222, 212))
		block("Head", Vector3.new(1.1, 1.2, 1.1), Vector3.new(0, 5.3, 0), Color3.fromRGB(176, 182, 188))
		block("Hair", Vector3.new(1.4, 3.2, 0.5), Vector3.new(0, 4.4, 0.45), Color3.fromRGB(12, 10, 10))
		model.PrimaryPart = model:FindFirstChild("Saree") :: BasePart
	end
	model.Name = "CutsceneFigure"
	-- her model's origin is Config.Ghost.HoverHeight above the floor she floats over
	local at = FIGURE.at + Vector3.new(0, Config.Ghost.HoverHeight, 0)
	if prefab then
		model:PivotTo(CFrame.lookAt(at, at + FIGURE.facing))
	else
		model:PivotTo(CFrame.lookAt(FIGURE.at + Vector3.new(0, 2.3, 0), FIGURE.at + Vector3.new(0, 2.3, 0) + FIGURE.facing))
	end
	return model
end

local function setFigureShown(shown: boolean)
	local model = figure
	if not model then
		return
	end
	local parent = if shown then workspace else nil
	if model.Parent ~= parent then
		model.Parent = parent
	end
end

local function buildExtras()
	local map = workspace:FindFirstChild("Map")
	for _, spec in LAMPS do
		local root = map and map:FindFirstChild(spec[3])
		for _, part in if root then root:GetDescendants() else {} do
			if part:IsA("BasePart") and part.Name == spec[4] then
				local props = table.clone(spec[5])
				local class = props.class
				props.class = nil
				props.Name = "CutsceneLamp"
				props.Enabled = false
				local light = make(class, props, part)
				table.insert(lamps, { from = spec[1], to = spec[2], light = light })
				table.insert(localParts, light)
			end
		end
	end
	for _, fill in FILLS do
		local holder = make("Part", {
			Name = "CutsceneFill",
			Anchored = true,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
			Transparency = 1,
			Size = Vector3.new(0.4, 0.4, 0.4),
			Position = fill.at,
		}, workspace)
		table.insert(localParts, holder)
		local light = make("PointLight", { Color = fill.Color, Brightness = fill.Brightness, Range = fill.Range, Shadows = fill.Shadows, Enabled = false }, holder)
		table.insert(lamps, { from = fill.from, to = fill.to, light = light })
	end
	local screen = map and map:FindFirstChild("Interact") and map.Interact:FindFirstChild("TVScreen")
	if screen and screen:IsA("BasePart") then
		tvLight = make("SurfaceLight", {
			Name = "CutsceneTV",
			Face = Enum.NormalId.Front,
			Color = Color3.fromRGB(170, 200, 255),
			Brightness = 0,
			Range = 30,
			Angle = 140,
			Shadows = true,
			Enabled = false,
		}, screen)
		table.insert(localParts, tvLight :: SurfaceLight)
	end
	figure = buildFigure()
end

local function clearExtras()
	for _, inst in localParts do
		inst:Destroy()
	end
	table.clear(localParts)
	table.clear(lamps)
	tvLight = nil
	if figure then
		figure:Destroy()
		figure = nil
	end
end

-- Nobody's body stands in the picture.
local function hideCharacters(hide: boolean)
	local amount = if hide then 1 else 0
	for _, other in Players:GetPlayers() do
		local character = other.Character
		if character then
			for _, d in character:GetDescendants() do
				if d:IsA("BasePart") or d:IsA("Decal") then
					d.LocalTransparencyModifier = amount
				end
			end
		end
	end
end

-- THE FILM AT ONE MOMENT ------------------------------------------------------------------------------

local function shotAt(t: number): Shot?
	for _, shot in SHOTS do
		if t >= shot.t0 and t < shot.t1 then
			return shot
		end
	end
	return nil
end

local function blackAt(t: number): number
	for _, fade in FADES do
		if t >= fade[1] and t < fade[2] then
			return fade[3] + (fade[4] - fade[3]) * smooth((t - fade[1]) / (fade[2] - fade[1]))
		end
	end
	return 0
end

local lastShot: Shot? = nil

local function apply(t: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	-- camera: ours, after every other script this frame
	local shot = shotAt(t)
	if shot then
		local u = smooth((t - shot.t0) / (shot.t1 - shot.t0))
		local pos = shot.a.pos:Lerp(shot.b.pos, u)
		local look = shot.a.look:Lerp(shot.b.look, u)
		-- a held camera is never quite still
		local sway = cfg.HandheldDegrees
		local wobble = CFrame.Angles(math.rad(math.noise(t * 0.5, 3.1) * sway), math.rad(math.noise(t * 0.4, 9.7) * sway), 0)
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = CFrame.lookAt(pos, look) * wobble
		camera.FieldOfView = shot.a.fov + (shot.b.fov - shot.a.fov) * u
		if shot ~= lastShot then
			lastShot = shot
			Weather.refresh() -- the cut moved the camera a long way: rain for where it is now
			local depth = camera:FindFirstChild("ShaderDepth") -- Shaders.luau's depth of field
			if depth and depth:IsA("DepthOfFieldEffect") and savedDepth then
				if shot.focus then
					depth.FocusDistance = shot.focus
					depth.InFocusRadius = math.max(4, shot.focus * 0.5)
					depth.FarIntensity = 0.55
				else
					depth.FocusDistance = savedDepth.FocusDistance
					depth.InFocusRadius = savedDepth.InFocusRadius
					depth.FarIntensity = savedDepth.FarIntensity
				end
			end
		end
	elseif t >= LENGTH - 0.9 then
		-- the last fade is back in your own eyes
		if camera.CameraType == Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Custom
			camera.FieldOfView = 70
			lastShot = nil
		end
	end

	-- the haze of the shot (not in the middle of a flash: Weather.luau is thinning it itself then)
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere and savedHaze and not Weather.isFlashing() then
		local want = if shot and shot.haze then shot.haze else savedHaze
		if atmosphere.Density ~= want then
			atmosphere.Density = want
		end
	end

	black.BackgroundTransparency = 1 - blackAt(t)
	local barsIn = smooth(t / 0.6) * (1 - smooth((t - (LENGTH - 0.9)) / 0.9))
	barTop.Position = UDim2.fromScale(0, -cfg.BarHeight * (1 - barsIn))
	barBottom.Position = UDim2.fromScale(0, 1 + cfg.BarHeight * (1 - barsIn))

	-- captions type themselves in and fade out
	local text, shown, alpha = "", 0, 1
	for _, line in CAPTIONS do
		if t >= line[1] and t < line[2] then
			text = line[3]
			shown = math.floor((t - line[1]) * cfg.TypeLettersPerSecond)
			alpha = 1 - smooth((t - (line[2] - 0.4)) / 0.4)
		end
	end
	if caption.Text ~= text then
		caption.Text = text
	end
	caption.MaxVisibleGraphemes = shown
	caption.TextTransparency = 1 - alpha
	caption.TextStrokeTransparency = 1 - alpha * 0.65

	local titleAlpha = smooth((t - TITLE[1]) / 0.8) * (1 - smooth((t - (TITLE[2] - 0.6)) / 0.6))
	title.TextTransparency = 1 - titleAlpha
	subtitle.TextTransparency = 1 - titleAlpha * smooth((t - TITLE[1] - 0.8) / 0.8)

	-- the film's own lamps, her, the TV
	for _, lamp in lamps do
		lamp.light.Enabled = t >= lamp.from and t < lamp.to
	end
	setFigureShown(t >= FIGURE.from and t < FIGURE.to)
	if tvLight then
		local on = t >= TV_BLIP.from and t < TV_BLIP.to
		tvLight.Enabled = on
		if on then
			local u = (t - TV_BLIP.from) / (TV_BLIP.to - TV_BLIP.from)
			-- a tube warming up: it stutters (with Reduce flashes: one soft swell)
			tvLight.Brightness = if reduced() then 1.4 * math.sin(math.pi * u) else (if math.noise(t * 24, 1.7) > -0.1 then 2.6 else 0.3) * (1 - u * 0.5)
		end
	end
	hideCharacters(true)
	skipButton.Visible = t >= cfg.SkipAfterSeconds and t < LENGTH - 1
end

-- START AND STOP --------------------------------------------------------------------------------------

local function sound(key: string, volume: number, seconds: number?)
	local s = SoundUtil.playOnce(SoundService, key, { Volume = volume })
	if s and seconds then
		-- (a looping asset played once: fade it out after `seconds`)
		task.delay(seconds, function()
			if s.Parent then
				TweenService:Create(s, TweenInfo.new(0.8), { Volume = 0 }):Play()
			end
		end)
	end
end

CUES = {
	{ t = 7.0, run = function() Weather.strikeNow("Near", WEST + 0.5) end },
	{ t = 8.3, run = function() Weather.strikeNow("Mid", WEST - 0.4) end },
	{ t = 12.0, run = function() Weather.strikeNow("Near", WEST) end },
	{ t = 18.3, run = function() sound("Kolusu", 0.4, 1.4) end }, -- anklets, somewhere behind the door
	{ t = 22.5, run = function() sound("TVOn", 0.7) end },
	{ t = 24.4, run = function() Weather.strikeNow("Mid", NORTH) end }, -- thunder under the title
	{ t = 25.2, run = function() sound("Whisper", 0.5) end },
}

local function hideOtherScreens()
	local playerGui = player:WaitForChild("PlayerGui")
	local function hide(child: Instance)
		-- (the loading screen, ReplicatedFirst/Loading.client.luau, takes itself away)
		if child:IsA("ScreenGui") and child ~= gui and child.Name ~= "Flat404Shaders" and child.Name ~= "Flat404Loading" and child.Enabled then
			hiddenGuis[child] = true
			child.Enabled = false
		end
	end
	for _, child in playerGui:GetChildren() do
		hide(child)
	end
	guiConn = playerGui.ChildAdded:Connect(hide)
end

local function finish()
	if not playing then
		return
	end
	playing = false
	heldAt = nil
	RunService:UnbindFromRenderStep(RENDER_NAME)
	ContextActionService:UnbindAction(SKIP_ACTION)
	if guiConn then
		guiConn:Disconnect()
		guiConn = nil
	end
	for screen in hiddenGuis do
		if screen.Parent then
			screen.Enabled = true
		end
	end
	table.clear(hiddenGuis)
	gui.Enabled = false
	clearExtras()
	hideCharacters(false) -- (the camera scripts hide your own body again in first person)
	ProximityPromptService.Enabled = true
	if controls then
		controls:Enable()
	end
	local camera = workspace.CurrentCamera
	if camera then
		camera.CameraType = Enum.CameraType.Custom
		camera.FieldOfView = 70
		local depth = camera:FindFirstChild("ShaderDepth")
		if depth and depth:IsA("DepthOfFieldEffect") and savedDepth then
			depth.FocusDistance = savedDepth.FocusDistance
			depth.InFocusRadius = savedDepth.InFocusRadius
			depth.FarIntensity = savedDepth.FarIntensity
		end
	end
	savedDepth = nil
	lastShot = nil
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere and savedHaze then
		atmosphere.Density = savedHaze
	end
	savedHaze = nil
	Weather.refresh()
end

local function play(holdAt: number?)
	if playing then
		finish()
	end
	playing = true
	heldAt = holdAt
	startedAt = os.clock()
	nextCue = 1
	lastShot = nil
	local camera = workspace.CurrentCamera
	local depth = camera and camera:FindFirstChild("ShaderDepth")
	if depth and depth:IsA("DepthOfFieldEffect") then
		savedDepth = { FocusDistance = depth.FocusDistance, InFocusRadius = depth.InFocusRadius, FarIntensity = depth.FarIntensity }
	end
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	savedHaze = atmosphere and atmosphere.Density
	buildExtras()
	hideOtherScreens()
	gui.Enabled = true
	ProximityPromptService.Enabled = false
	if controls == nil then
		local ok, result = pcall(function()
			return (require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule")) :: any):GetControls()
		end)
		controls = if ok then result else false
	end
	if controls then
		controls:Disable()
	end
	ContextActionService:BindAction(SKIP_ACTION, function(_, state)
		if state == Enum.UserInputState.Begin and playing and os.clock() - startedAt >= cfg.SkipAfterSeconds then
			finish()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.Return, Enum.KeyCode.ButtonB, Enum.KeyCode.ButtonStart)

	RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Last.Value + 1, function()
		local t = heldAt or (os.clock() - startedAt)
		if not heldAt then
			while CUES[nextCue] and t >= CUES[nextCue].t do
				local cue = CUES[nextCue]
				nextCue += 1
				task.spawn(cue.run)
			end
			if t >= LENGTH then
				finish()
				return
			end
		end
		apply(t)
	end)
end

function Cutscene.isPlaying(): boolean
	return playing
end

-- mode = the ReplicatedStorage attribute ServerMode: the film belongs to a room's night ("Game").
function Cutscene.init(mode: string)
	if mode ~= "Game" then
		return
	end
	buildGui()
	skipButton.Activated:Connect(finish)

	local gameState = ReplicatedStorage:WaitForChild("GameState")
	local function onPhase()
		local phase = gameState:GetAttribute("Phase")
		if phase == "Playing" and not seen then
			seen = true
			-- only at a night's very start: not for someone who joins a night that is under way
			if cfg.Enabled and gameState:GetAttribute("LockedIn") ~= true then
				if player:GetAttribute("Flat404Loading") == true then
					-- the loading screen is still up: the film waits for it, then plays if this is
					-- still the night's start
					task.spawn(function()
						while player:GetAttribute("Flat404Loading") == true do
							task.wait(0.1)
						end
						if gameState:GetAttribute("Phase") == "Playing" and not playing and gameState:GetAttribute("LockedIn") ~= true then
							play(nil)
						end
					end)
				else
					play(nil)
				end
			end
		elseif phase ~= "Playing" and playing and not heldAt then
			finish() -- the night ended under the film (everybody left, a test restart)
		end
	end
	-- a night already under way when this client arrives is not a start
	if gameState:GetAttribute("Phase") == "Playing" then
		seen = true
	end
	gameState:GetAttributeChangedSignal("Phase"):Connect(onPhase)

	if RunService:IsStudio() then
		workspace:GetAttributeChangedSignal("CutsceneTest"):Connect(function()
			local value = workspace:GetAttribute("CutsceneTest")
			if typeof(value) == "number" then
				play(value)
			elseif value == "play" then
				play(nil)
			elseif playing then
				finish()
			end
		end)
	end
end

return Cutscene
