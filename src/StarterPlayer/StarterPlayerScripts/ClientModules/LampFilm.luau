-- LampFilm: the short film when the family's lamp catches (about 7.6 s), on this client only.
--
--   0.0 - 1.4  FLAME   a steep close-up of the brass lamp; a warm light swells at the wick
--                       "Arun and Meena lit the lamp." / "The wick takes the flame."
--   1.4 - 4.2  BEHIND  from the lamp toward the holder, Valli reaching over their shoulder.
--                       She shrieks, rises and burns away. Falls back to the old door shot.
--   4.2 - 6.8  LIGHTS  from the dining room toward the hall: the main switch, then every tube light
--                       comes back one by one from the lamp outward; the clock strikes
--                       "Light comes back to 404."
--   6.8 - 7.6  fade to black
--
-- The film's clock is the server's: t = serverNow - LampLitAt, so every screen is in step and a
-- late start skips ahead. Everything on screen is a function of t (camera, fades, captions, the
-- warm light and the tube lights), so it can be held still; only the sounds are one-off CUES.
-- Built on Cutscene.luau's pattern under its own names (Cutscene finishes its own film on a phase
-- change, and this one runs across the change to Ended).
-- While it runs: the camera is ours (a render step after every other script), the other screens
-- (HUD, touch controls, phone buttons) are hidden except Flat404Shaders and the morning report,
-- controls and prompts are off, the phone camera's grade is off, the characters are hidden in the
-- flame and doorway shots, and every tube light is held dark here (beating the server's setFlatPower(true)
-- at Ended and LightFlicker) until the wave hands it back. finish() puts every one of those back;
-- it runs at the end, on SKIP, on any error, and when LampFinale ends it at the next night.
-- Writes no Lighting or Atmosphere (Weather.luau owns those). Reduce flashes: the warm light swells
-- slower, and the tube lights fade up instead of blinking (their light's Color, from black).
-- A tube light's Brightness is never written here: LightFlicker's soft pulse dims it and puts it
-- back itself, and the server sets it only once, so a value read mid-pulse would stay for good.
-- Studio: workspace attribute LampFilmTest = "play" runs it now, a number holds it at that second
-- (for screenshots), "off" finishes it.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local CollectionService = game:GetService("CollectionService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local FinaleUI = require(script.Parent:WaitForChild("FinaleUI"))

local P = FinaleUI.PALETTE
local cfg = FinaleUI.cfg
local make = FinaleUI.make
local player = Players.LocalPlayer

local LampFilm = {}

-- THE EDIT ------------------------------------------------------------------------------------------

type Key = { pos: Vector3, look: Vector3, fov: number }
type Shot = { name: string, t0: number, t1: number, a: Key, b: Key, focus: boolean, hide: boolean }

local LENGTH = 7.6
local FLAME_END, DOOR_END, LIGHTS_END = 1.4, 4.2, 6.8
local BAR = 0.08
local WAVE_FROM, WAVE_LAST = 4.45, 6.45 -- the first and the latest a tube light comes back
local BLINK_SECONDS, FADE_SECONDS = 0.3, 0.8
local HANDHELD_DEGREES = 0.5

local CAPTIONS = {
	{ 0.15, FLAME_END - 0.05 }, -- text set at play time (who lit it)
	{ FLAME_END + 0.15, DOOR_END - 0.1, "She cannot bear the flame." },
	{ DOOR_END + 0.15, LIGHTS_END - 0.1, "Light comes back to 404." },
}

-- Sounds on this screen: { second, Config.Sounds key, volume }.
local CUES = {
	{ 1.75, "JumpscareScream", 0.5, "Behind" },
	{ 2.6, "KolusuSettle", 0.5, "Door" },
	{ 4.2, "FuseFit", 0.5 }, -- the main switch thrown
	{ 4.6, "ClockChime", 0.4 },
}

local RENDER_NAME = "Flat404LampFilm"
local SKIP_ACTION = "Flat404LampFilmSkip"
local PHONE_SINK_ACTION = "Flat404LampFilmPhone" -- Phone.luau's camera (C) and torch (F) keys, off during the film
local KEEP_SCREENS = { Flat404Shaders = true, Flat404LampFilm = true, Flat404Report = true }

-- STATE ---------------------------------------------------------------------------------------------

type Held = { part: BasePart, light: PointLight, release: number, done: boolean }

local gui: ScreenGui? = nil
local black: Frame
local flare: Frame
local barTop: Frame
local barBottom: Frame
local caption: TextLabel
local skipButton: TextButton

local playing = false
local litAt = 0
local heldAt: number? = nil
local onDone: (() -> ())? = nil
local shots: { Shot } = {}
local firstCaption = ""
local nextCue = 1
local lastShot: Shot? = nil
local hiddenGuis: { [ScreenGui]: boolean } = {}
local guiConn: RBXScriptConnection? = nil
local savedDepth: { [string]: number }? = nil
local savedPrompts = true
local savedGrade: boolean? = nil
local controls: any = nil
local warmPart: BasePart? = nil
local warmLight: PointLight? = nil
local held: { Held } = {}
local charactersHidden = false
local filmGhost: Model? = nil
local filmGhostAt: CFrame? = nil
local filmHolder: number? = nil
local revealScream: Sound? = nil
local liveBody: { [BasePart]: number } = {}
local burnParts: { [BasePart]: { alpha: number, color: Color3 } } = {}
local BURN_COLOR = Color3.fromRGB(255, 179, 91)

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

local function key(pos: Vector3, look: Vector3, fov: number): Key
	return { pos = pos, look = look, fov = fov }
end

-- THE SCREEN ----------------------------------------------------------------------------------------

local finish: () -> ()

local function ensureGui(): ScreenGui
	if gui and gui.Parent then
		return gui
	end
	local screen = make("ScreenGui", {
		Name = "Flat404LampFilm",
		DisplayOrder = cfg("FilmDisplayOrder", 58),
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Enabled = false,
	}, player:WaitForChild("PlayerGui"))
	black = make("Frame", { Name = "Black", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 1 }, screen)
	flare = make("Frame", {
		Name = "FlameWash", Size = UDim2.fromScale(1, 1), BackgroundColor3 = BURN_COLOR,
		BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 1,
	}, screen)
	barTop = make("Frame", { Name = "BarTop", Size = UDim2.fromScale(1, BAR), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 2 }, screen)
	barBottom = make("Frame", {
		Name = "BarBottom",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, BAR),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		ZIndex = 2,
	}, screen)
	caption = make("TextLabel", {
		Name = "Caption",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1 - BAR - 0.03),
		Size = UDim2.fromScale(0.84, 0.12),
		BackgroundTransparency = 1,
		Font = Enum.Font.SpecialElite,
		RichText = false, -- names go in here
		TextScaled = true,
		TextWrapped = true,
		TextColor3 = P.CREAM,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.35,
		Text = "",
		ZIndex = 3,
	}, screen)
	make("UITextSizeConstraint", { MinTextSize = 22, MaxTextSize = 34 }, caption)
	skipButton = FinaleUI.bigButton(nil, "SKIP  >>", 160)
	skipButton.Name = "Skip"
	skipButton.AnchorPoint = Vector2.new(1, 0)
	skipButton.Position = UDim2.new(1, -16, 0, 60)
	skipButton.Size = UDim2.fromOffset(160, 56)
	skipButton.BackgroundTransparency = 0.25
	skipButton.Visible = false
	skipButton.ZIndex = 5
	skipButton.Parent = screen
	skipButton.Activated:Connect(function()
		if playing then
			finish()
		end
	end)
	gui = screen
	return screen
end

-- THE SHOTS -----------------------------------------------------------------------------------------

local function mapFolders(): { Instance }
	local list = {}
	local map = workspace:FindFirstChild("Map")
	if map then
		for _, name in { "Structure", "Doors", "Decor" } do
			local f = map:FindFirstChild(name)
			if f then
				table.insert(list, f)
			end
		end
	end
	return list
end

-- Pull a camera position in toward what it looks at, so no wall or door stands in front of it.
-- (A far target, like the hall seen from the dining room, is not the start of the ray: a wall
-- between them would pull the camera into the hall. The ray then starts 6 studs in front of it.)
local function pullIn(pos: Vector3, target: Vector3, include: { Instance }): Vector3
	if #include == 0 then
		return pos
	end
	local look = target
	if (pos - target).Magnitude > 10 then
		look = pos + (target - pos).Unit * 6
	end
	local offset = pos - look
	local length = offset.Magnitude
	if length < 0.5 then
		return pos
	end
	local dir = offset.Unit
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = include
	params.IgnoreWater = true
	local from = look + dir * 0.3
	for _ = 1, 6 do
		local remaining = (pos - from).Magnitude
		if remaining < 0.05 then
			break
		end
		local hit = workspace:Raycast(from, dir * remaining, params)
		if not hit then
			break
		end
		if hit.Instance:IsA("BasePart") and hit.Instance.Transparency >= 0.99 then
			from = hit.Position + dir * 0.05 -- an unseen helper part: look past it
		else
			local back = (hit.Position - look).Magnitude - 0.6
			return look + dir * math.max(0.5, back)
		end
	end
	return pos
end

local function ghostModel(): Model?
	for _, inst in CollectionService:GetTagged("Ghost") do
		if inst:IsA("Model") and inst:IsDescendantOf(workspace) then
			return inst
		end
	end
	return nil
end

-- Stage a local copy so the reveal has the exact catch position even after the server
-- starts banishing Valli. Stripping tags keeps the normal ghost effects on the live model.
local function stageGhost(source: Model, at: CFrame, handAt: Vector3): boolean
	local copy = source:Clone()
	if not copy or not copy.PrimaryPart then
		if copy then
			copy:Destroy()
		end
		return false
	end
	filmGhost, filmGhostAt = copy, at
	copy:PivotTo(at)
	for _, tag in copy:GetTags() do
		copy:RemoveTag(tag)
	end
	for _, d in copy:GetDescendants() do
		for _, tag in d:GetTags() do
			d:RemoveTag(tag)
		end
		if d:IsA("BasePart") then
			burnParts[d] = { alpha = d.Transparency, color = d.Color }
			d.LocalTransparencyModifier = 0
		elseif d:IsA("Bone") then
			d.Transform = CFrame.identity
		elseif d:IsA("Sound") or d:IsA("Light") or d:IsA("ParticleEmitter") then
			d:Destroy()
		end
	end
	for _, d in source:GetDescendants() do
		if d:IsA("BasePart") then
			liveBody[d] = d.LocalTransparencyModifier
		end
	end

	-- Each rig has a shoulder pivot. Aim the reaching arm in that pivot's local space.
	local upper = copy:FindFirstChild("UpperArm_R", true)
	local elbow = copy:FindFirstChild("Forearm_R", true)
	local shoulder = handAt + Vector3.yAxis * 1.1 + at.RightVector * 0.55
	if upper and upper:IsA("Bone") and elbow and elbow:IsA("Bone") then
		local base = upper.WorldCFrame
		local rest = base:PointToObjectSpace(elbow.WorldPosition)
		local reach = base:PointToObjectSpace(shoulder)
		if rest.Magnitude > 0.01 and reach.Magnitude > 0.01 then
			upper.Transform = CFrame.fromRotationBetweenVectors(rest.Unit, reach.Unit)
		end
	else
		local arm = copy:FindFirstChild("RightArm")
		if arm and arm:IsA("BasePart") then
			local pivot = (arm.CFrame * CFrame.new(0, arm.Size.Y / 2, 0)).Position
			local toward = shoulder - pivot
			if toward.Magnitude > 0.01 then
				local length = math.min(arm.Size.Y, toward.Magnitude)
				arm.Size = Vector3.new(arm.Size.X, length, arm.Size.Z)
				arm.CFrame = CFrame.lookAt(pivot, shoulder) * CFrame.Angles(math.pi / 2, 0, 0)
					* CFrame.new(0, -length / 2, 0)
			end
		end
	end
	return true
end

local function buildShots(litBy: string)
	local include = mapFolders()
	local lamp = FinaleUI.lampPart()
	local lampTop = if lamp then lamp.Position + Vector3.new(0, 0.3, 0) else Vector3.new(-4.5, 4.4, 28)

	-- A: steep, so the top of the frame stays under the pictures on the wall behind the lamp
	local aA = key(lampTop + Vector3.new(-1.1, 4.0, -2.8), lampTop, 32)
	local aB = key(lampTop + Vector3.new(-0.7, 3.6, -2.3), lampTop, 28)

	-- B: her at the door, side-on, or the open pooja door
	local bA, bB
	local behind = false
	local spot, out = FinaleUI.parkSpot()
	local ghost = ghostModel()
	local pivot = ghost and ghost:GetPivot().Position
	local state = FinaleUI.gameState()
	local ghostAt, handAt = state:GetAttribute("LampGhostAt"), state:GetAttribute("LampHolderAt")
	if ghost and typeof(ghostAt) == "CFrame" and typeof(handAt) == "Vector3" and stageGhost(ghost, ghostAt, handAt) then
		behind = true
		local holderId = state:GetAttribute("LampHolderId")
		filmHolder = if typeof(holderId) == "number" then holderId else nil
		local front = ghostAt.LookVector
		local side = ghostAt.RightVector
		local look = handAt:Lerp(ghostAt.Position, 0.5) + Vector3.yAxis * 1.45
		-- The lamp-side angle is offset enough to reveal her face over the holder's shoulder.
		local pos = handAt + front * 3.65 + side * 3.55 + Vector3.yAxis * 1.55
		bA = key(pos, look, 64)
		bB = key(pos + side * 0.45 - front * 0.25, look + Vector3.yAxis * 0.35, 61)
	elseif pivot and spot and Vector3.new(pivot.X - spot.X, 0, pivot.Z - spot.Z).Magnitude <= 14 then
		local away = out or Vector3.new(0, 0, -1)
		local side = away:Cross(Vector3.yAxis)
		local look = pivot + Vector3.new(0, 2.5, 0)
		local pos = pivot + side * 5.5 + Vector3.new(0, 4.5, 0) + away * 4
		bA = key(pos, look, 50)
		bB = key(pos + (look - pos).Unit * 0.6, look, 44)
	else
		bA = key(Vector3.new(-4.5, 5, 6), Vector3.new(-4.5, 4, 14), 50)
		bB = key(Vector3.new(-4.5, 4.9, 6.6), Vector3.new(-4.5, 4, 14), 46)
	end

	-- C: from the dining room toward the hall
	local cA = key(Vector3.new(-6, 5.5, 12.5), Vector3.new(2, 4.5, -10), 55)
	local cB = key(Vector3.new(-5.4, 5.3, 11.8), Vector3.new(2, 4.5, -10), 52)

	for _, k in { aA, aB, bA, bB, cA, cB } do
		k.pos = pullIn(k.pos, k.look, include)
	end
	shots = {
		{ name = "Flame", t0 = 0, t1 = FLAME_END, a = aA, b = aB, focus = true, hide = true },
		{ name = if behind then "Behind" else "Door", t0 = FLAME_END, t1 = DOOR_END, a = bA, b = bB, focus = true, hide = not behind },
		{ name = "Lights", t0 = DOOR_END, t1 = LENGTH, a = cA, b = cB, focus = false, hide = false },
	}
	firstCaption = if litBy ~= "" then litBy .. " lit the lamp." else "The wick takes the flame."
end

local function shotAt(t: number): Shot
	for _, shot in shots do
		if t < shot.t1 then
			return shot
		end
	end
	return shots[#shots]
end

-- THE WORLD'S EXTRAS ------------------------------------------------------------------------------

local function buildWarmLight()
	local at = FinaleUI.wickPosition()
	if not at then
		return
	end
	local part = make("Part", {
		Name = "Flat404LampFilmLight",
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Transparency = 1,
		Size = Vector3.new(0.2, 0.2, 0.2),
		Position = at + Vector3.new(0, 0.3, 0),
	})
	warmLight = make("PointLight", { Color = Color3.fromRGB(255, 170, 80), Brightness = 0, Range = 8, Shadows = true }, part)
	part.Parent = workspace
	warmPart = part
end

-- Every tube light, held dark here until its turn in the wave (nearest the lamp first).
local function collectLights()
	table.clear(held)
	local map = workspace:FindFirstChild("Map")
	local lights = map and map:FindFirstChild("Lights")
	if not lights then
		return
	end
	local origin = FinaleUI.wickPosition() or Vector3.new(-4.5, 4.4, 28)
	local list = {}
	for _, part in lights:GetChildren() do
		if part:IsA("BasePart") then
			local light = part:FindFirstChildOfClass("PointLight")
			if light then
				table.insert(list, { part = part, light = light, d = (part.Position - origin).Magnitude })
			end
		end
	end
	table.sort(list, function(x, y)
		return x.d < y.d
	end)
	-- LightWaveStepSeconds apart, squeezed so the last one is back before the fade
	local stepSeconds = cfg("LightWaveStepSeconds", 0.25)
	if #list > 1 then
		stepSeconds = math.min(stepSeconds, (WAVE_LAST - WAVE_FROM) / (#list - 1))
	end
	for i, entry in list do
		table.insert(held, { part = entry.part, light = entry.light, release = WAVE_FROM + (i - 1) * stepSeconds, done = false })
	end
end

-- The same writes as the server's setLampVisual (plus the light's Color, which only the soft fade
-- changes; Lights.init gives every tube light OnColor). Never Brightness (see the top).
local function lampLook(h: Held, on: boolean)
	h.light.Enabled = on
	h.light.Color = Config.Lights.OnColor
	h.part.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
	h.part.Color = if on then Config.Lights.OnColor else Config.Lights.OffColor
end

-- Back to the server's state (the On attribute), and stop writing.
local function handBack(h: Held)
	h.done = true
	if h.part.Parent then
		lampLook(h, h.part:GetAttribute("On") == true)
	end
end

local function holdLights(t: number)
	local soft = FinaleUI.reduced()
	for _, h in held do
		if h.done and not heldAt then
			continue
		end
		if not h.part.Parent then
			h.done = true
			continue
		end
		local u = t - h.release
		local serverOn = h.part:GetAttribute("On") == true
		if u < 0 then
			lampLook(h, false)
		elseif not serverOn then
			if heldAt then
				lampLook(h, false)
			else
				handBack(h)
			end
		elseif soft then
			if u < FADE_SECONDS then
				local k = smooth(u / FADE_SECONDS)
				h.light.Enabled = true
				h.light.Color = Color3.new(0, 0, 0):Lerp(Config.Lights.OnColor, k)
				h.part.Material = if k > 0.5 then Enum.Material.Neon else Enum.Material.SmoothPlastic
				h.part.Color = Config.Lights.OffColor:Lerp(Config.Lights.OnColor, k)
			elseif heldAt then
				lampLook(h, true)
			else
				handBack(h)
			end
		else
			if u < BLINK_SECONDS then
				-- off / on / off / on, then home
				local beat = math.floor(u / (BLINK_SECONDS / 4))
				lampLook(h, beat % 2 == 1)
			elseif heldAt then
				lampLook(h, true)
			else
				handBack(h)
			end
		end
	end
end

local function hideCharacters(hide: boolean, showHolder: number?)
	for _, other in Players:GetPlayers() do
		local amount = if hide and other.UserId ~= showHolder then 1 else 0
		local character = other.Character
		if character then
			for _, d in character:GetDescendants() do
				if d:IsA("BasePart") or d:IsA("Decal") then
					d.LocalTransparencyModifier = amount
				end
			end
		end
	end
	charactersHidden = hide
end

local function phoneGrade(): ColorCorrectionEffect?
	local camera = workspace.CurrentCamera
	local grade = camera and camera:FindFirstChild("PhoneCameraGrade")
	if grade and grade:IsA("ColorCorrectionEffect") then
		return grade
	end
	return nil
end

-- Is the phone camera up? (Phone.luau's overlay in the HUD shows exactly while it is.)
local function phoneUp(): boolean?
	local playerGui = player:FindFirstChild("PlayerGui")
	local hud = playerGui and playerGui:FindFirstChild("Flat404HUD")
	local overlay = hud and hud:FindFirstChild("PhoneCamera", true)
	if overlay and overlay:IsA("GuiObject") then
		return overlay.Visible
	end
	return nil
end

-- THE FILM AT ONE MOMENT ------------------------------------------------------------------------------

local function burnAway(t: number, behind: boolean): number
	local ghost, at = filmGhost, filmGhostAt
	if not ghost or not at then
		return 0
	end
	-- Hide the live banish through the cut to the hall, where it could still be in frame.
	for part, alpha in liveBody do
		if part.Parent then
			part.LocalTransparencyModifier = if t >= FLAME_END then 1 else alpha
		end
	end
	if not behind then
		ghost.Parent = nil
		return 0
	end
	local elapsed = t - FLAME_END
	local reduced = FinaleUI.reduced()
	local flareIn = smooth((elapsed - 0.14) / (if reduced then 0.68 else 0.35))
	local heat = flareIn * (1 - smooth((elapsed - 0.7) / 1.5))
	local fade = smooth((elapsed - 0.55) / 1.95)
	ghost:PivotTo(at + Vector3.yAxis * (2.4 * fade))
	for part, base in burnParts do
		part.Transparency = base.alpha + (1 - base.alpha) * fade
		part.Color = base.color:Lerp(BURN_COLOR, heat * 0.8)
	end
	ghost.Parent = workspace
	return heat
end

local function apply(t: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local shot = shotAt(t)
	local u = smooth((t - shot.t0) / (shot.t1 - shot.t0))
	local pos = shot.a.pos:Lerp(shot.b.pos, u)
	local look = shot.a.look:Lerp(shot.b.look, u)
	local wobble = CFrame.Angles(
		math.rad(math.noise(t * 0.5, 3.1) * HANDHELD_DEGREES),
		math.rad(math.noise(t * 0.4, 9.7) * HANDHELD_DEGREES),
		0
	)
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = CFrame.lookAt(pos, look) * wobble
	camera.FieldOfView = shot.a.fov + (shot.b.fov - shot.a.fov) * u
	if shot ~= lastShot then
		lastShot = shot
		local depth = camera:FindFirstChild("ShaderDepth") -- Shaders.luau's depth of field
		if depth and depth:IsA("DepthOfFieldEffect") and savedDepth then
			if shot.focus then
				local distance = (shot.a.pos - shot.a.look).Magnitude
				depth.FocusDistance = distance
				depth.InFocusRadius = math.max(2, distance * 0.4)
				depth.FarIntensity = 0.5
			else
				depth.FocusDistance = savedDepth.FocusDistance
				depth.InFocusRadius = savedDepth.InFocusRadius
				depth.FarIntensity = savedDepth.FarIntensity
			end
		end
		if not shot.hide and charactersHidden then
			hideCharacters(false)
		end
	end
	if shot.hide then
		hideCharacters(true)
	elseif shot.name == "Behind" then
		-- Keep the chosen holder visible even when their usual view is first-person.
		hideCharacters(filmHolder ~= nil, filmHolder)
	end
	local heat = burnAway(t, shot.name == "Behind")
	flare.BackgroundTransparency = 1 - heat * (if FinaleUI.reduced() then 0.13 else 0.28)
	local grade = phoneGrade()
	if grade and grade.Enabled then
		grade.Enabled = false
	end

	-- black: in from it at the start, out to it at the end
	local dark = math.max(1 - smooth(t / 0.25), smooth((t - LIGHTS_END) / (LENGTH - LIGHTS_END)))
	black.BackgroundTransparency = 1 - dark
	local barsIn = smooth(t / 0.4)
	barTop.Position = UDim2.fromScale(0, -BAR * (1 - barsIn))
	barBottom.Position = UDim2.fromScale(0, 1 + BAR * (1 - barsIn))

	local text, alpha = "", 0
	for i, line in CAPTIONS do
		if t >= line[1] and t < line[2] then
			text = if i == 1 then firstCaption else line[3]
			alpha = smooth((t - line[1]) / 0.25) * (1 - smooth((t - (line[2] - 0.3)) / 0.3))
		end
	end
	if caption.Text ~= text then
		caption.Text = text
	end
	caption.TextTransparency = 1 - alpha
	caption.TextStrokeTransparency = 1 - alpha * 0.65

	-- the warm light at the wick swells (slower with Reduce flashes) and stays
	local light = warmLight
	if light then
		local ramp = if FinaleUI.reduced() then 1.8 else 1.0
		local k = smooth(t / ramp)
		light.Brightness = 2.4 * k + 5 * heat
		light.Range = 8 + 14 * k
	end

	holdLights(t)
	skipButton.Visible = not heldAt and t >= cfg("FilmSkipAfterSeconds", 1.0) and t < LENGTH - 0.6
end

-- START AND STOP --------------------------------------------------------------------------------------

local function hideOtherScreens()
	local playerGui = player:WaitForChild("PlayerGui")
	local function hide(child: Instance)
		if child:IsA("ScreenGui") and child ~= gui and not KEEP_SCREENS[child.Name] and child.Enabled then
			hiddenGuis[child] = true
			child.Enabled = false
		end
	end
	for _, child in playerGui:GetChildren() do
		hide(child)
	end
	guiConn = playerGui.ChildAdded:Connect(hide)
end

finish = function()
	if not playing then
		return
	end
	playing = false
	heldAt = nil
	-- 1. stop
	RunService:UnbindFromRenderStep(RENDER_NAME)
	ContextActionService:UnbindAction(SKIP_ACTION)
	ContextActionService:UnbindAction(PHONE_SINK_ACTION)
	if guiConn then
		guiConn:Disconnect()
		guiConn = nil
	end
	-- 2. the tube lights go back to the server's state
	for _, h in held do
		if not h.done then
			pcall(handBack, h)
		end
	end
	table.clear(held)
	-- 3. the card first, so it is up before the screens under it come back
	local done = onDone
	onDone = nil
	if done then
		local ok, err = pcall(done)
		if not ok then
			warn("[LampFilm] onDone: " .. tostring(err))
		end
	end
	-- 4. the screens this film hid
	for screen in hiddenGuis do
		if screen.Parent then
			screen.Enabled = true
		end
	end
	table.clear(hiddenGuis)
	-- 5. prompts, controls, camera, depth of field, phone grade, characters
	ProximityPromptService.Enabled = savedPrompts
	if controls then
		pcall(function()
			controls:Enable()
		end)
	end
	local camera = workspace.CurrentCamera
	if camera then
		camera.CameraType = Enum.CameraType.Custom
		-- the steady FOV for the phone's state now (Effects.targetBaseFOV's rule), never a value
		-- read at the start, which can be mid phone tween or mid jumpscare
		local phoneCfg = (Config :: any).Phone
		local cameraFov = if typeof(phoneCfg) == "table" and typeof(phoneCfg.CameraFOV) == "number" then phoneCfg.CameraFOV else 52
		camera.FieldOfView = if phoneUp() == true then cameraFov else 70
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			camera.CameraSubject = humanoid
		end
		local depth = camera:FindFirstChild("ShaderDepth")
		if depth and depth:IsA("DepthOfFieldEffect") and savedDepth then
			depth.FocusDistance = savedDepth.FocusDistance
			depth.InFocusRadius = savedDepth.InFocusRadius
			depth.FarIntensity = savedDepth.FarIntensity
		end
	end
	local grade = phoneGrade()
	if grade then
		local up = phoneUp()
		if up ~= nil then
			grade.Enabled = up
		elseif savedGrade ~= nil then
			grade.Enabled = savedGrade
		end
	end
	savedDepth, savedGrade = nil, nil
	lastShot = nil
	filmHolder = nil
	hideCharacters(false) -- (the camera scripts hide your own body again in first person)
	-- 6. the film's own things
	if revealScream then
		revealScream:Destroy()
		revealScream = nil
	end
	for part, alpha in liveBody do
		if part.Parent then
			part.LocalTransparencyModifier = alpha
		end
	end
	table.clear(liveBody)
	table.clear(burnParts)
	if filmGhost then
		filmGhost:Destroy()
		filmGhost, filmGhostAt = nil, nil
	end
	if warmPart then
		warmPart:Destroy()
		warmPart = nil
	end
	warmLight = nil
	if gui then
		gui.Enabled = false
		caption.Text = ""
		skipButton.Visible = false
	end
end

local function start(at: number, litBy: string, done: (() -> ())?, holdAt: number?): boolean
	local screen = ensureGui()
	playing = true
	litAt = at
	heldAt = holdAt
	onDone = done
	lastShot = nil
	charactersHidden = false
	local t0 = holdAt or (FinaleUI.serverNow() - at)
	-- cues already well past are skipped (a late start)
	nextCue = 1
	while CUES[nextCue] and CUES[nextCue][1] < t0 - 0.3 do
		nextCue += 1
	end

	local camera = workspace.CurrentCamera
	local depth = camera and camera:FindFirstChild("ShaderDepth")
	if depth and depth:IsA("DepthOfFieldEffect") then
		savedDepth = { FocusDistance = depth.FocusDistance, InFocusRadius = depth.InFocusRadius, FarIntensity = depth.FarIntensity }
	end
	local grade = phoneGrade()
	savedGrade = grade and grade.Enabled
	if grade then
		grade.Enabled = false
	end

	buildShots(litBy)
	buildWarmLight()
	collectLights()
	hideOtherScreens()
	screen.Enabled = true
	savedPrompts = ProximityPromptService.Enabled
	ProximityPromptService.Enabled = false
	if controls == nil then
		local ok, result = pcall(function()
			return (require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule")) :: any):GetControls()
		end)
		controls = if ok and result then result else false
	end
	if controls then
		pcall(function()
			controls:Disable()
		end)
	end
	ContextActionService:BindAction(SKIP_ACTION, function(_, state)
		if state == Enum.UserInputState.Begin and playing and not heldAt
			and FinaleUI.serverNow() - litAt >= cfg("FilmSkipAfterSeconds", 1.0)
		then
			finish()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.Return, Enum.KeyCode.ButtonB, Enum.KeyCode.ButtonStart)
	-- above Phone.luau's own bindings: raising the phone now would save the film's FOV as its normal one
	ContextActionService:BindActionAtPriority(PHONE_SINK_ACTION, function()
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.C, Enum.KeyCode.ButtonL2, Enum.KeyCode.F, Enum.KeyCode.ButtonY)

	RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Last.Value + 1, function()
		if not playing then
			return
		end
		local t = heldAt or (FinaleUI.serverNow() - litAt)
		if not heldAt then
			while CUES[nextCue] and t >= CUES[nextCue][1] do
				local cue = CUES[nextCue]
				nextCue += 1
				if not cue[4] or shots[2].name == cue[4] then
					local sound = SoundUtil.playOnce(SoundService, cue[2], { Volume = cue[3] })
					if cue[4] == "Behind" then
						revealScream = sound
					end
				end
			end
			if t >= LENGTH then
				finish()
				return
			end
		end
		local ok, err = pcall(apply, math.clamp(t, 0, LENGTH))
		if not ok then
			warn("[LampFilm] " .. tostring(err))
			finish()
		end
	end)
	return true
end

-- Play the film for a flame that caught at server time `at`. onDone runs once, when it ends or is
-- skipped, before the hidden screens come back. Returns false when it does not play.
function LampFilm.play(at: number, litBy: string?, done: (() -> ())?): boolean
	if playing then
		return false
	end
	local cutscene = script.Parent:FindFirstChild("Cutscene")
	if cutscene then
		local ok, busy = pcall(function()
			return (require(cutscene) :: any).isPlaying()
		end)
		if ok and busy == true then
			return false
		end
	end
	if FinaleUI.serverNow() - at >= LENGTH then
		return false
	end
	local ok, result = pcall(start, at, FinaleUI.cut(litBy, 200), done, nil)
	if not ok then
		warn("[LampFilm] could not start: " .. tostring(result))
		finish() -- puts back whatever it had already taken (and calls done)
		return false
	end
	return result == true
end

function LampFilm.finish()
	finish()
end

function LampFilm.isPlaying(): boolean
	return playing
end

-- Studio only: LampFilmTest.
function LampFilm.init()
	if not FinaleUI.isStudio() then
		return
	end
	workspace:GetAttributeChangedSignal("LampFilmTest"):Connect(function()
		local value = workspace:GetAttribute("LampFilmTest")
		local by = FinaleUI.gameState():GetAttribute("LampLitBy")
		local litBy = if typeof(by) == "string" then by else ""
		if typeof(value) == "number" then
			finish()
			local ok, err = pcall(start, FinaleUI.serverNow() - value, litBy, nil, math.clamp(value, 0, LENGTH))
			if not ok then
				warn("[LampFilm] test: " .. tostring(err))
				finish()
			end
		elseif value == "play" then
			finish()
			LampFilm.play(FinaleUI.serverNow(), litBy, nil)
		else
			finish()
		end
	end)
end

return LampFilm
