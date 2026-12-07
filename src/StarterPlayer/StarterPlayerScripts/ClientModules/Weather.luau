-- Weather: the storm, drawn on this client only (lobby and game).
-- The map says where the weather shows: every part in workspace.Map.Weather is an unseen box whose
-- NAME is its kind (tools/stormmap.py):
--   Rain_Near / Rain_Far  rain falls through the box, from its top to its bottom
--   Drip                  heavy drops fall from the box's top (water running off an edge)
--   Splash                a thin plate on a wet surface: rings and small drops
--   Mist                  spray drifting in the box
--   RainSound             the rain is heard from here
--   Flash                 lightning shines in from the plate's Front face
-- Only the boxes near the camera are switched on (Config.Storm.*ViewDistance), and only the ones
-- of the level the CAMERA is on: the street and the lobby's ground floor, or the flat up at the
-- top (so a cutscene camera down in the street gets the street's rain in a game server too).
-- Lightning: Shared/StormClock.luau says when. A flash lifts the outdoor light, the haze and the
-- clouds for a moment, lights the Flash plates and the rain, and draws a bolt; the thunder
-- follows after the strike's delay. Lighting changed here is local: other players' is their own.
-- "Reduce flashes": one slow swell of light instead of the flicker, and no bolt.
-- A player who has been taken into the tape (player attribute TapeStation, Modules/Tape.luau) is
-- somewhere else: no lightning, thunder or rain on the roof for them until they are back.
-- Tunables: Config.Storm.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local StormClock = require(Shared:WaitForChild("StormClock"))

local player = Players.LocalPlayer
local cfg = Config.Storm

local Weather = {}

type Strike = any -- StormClock.Strike
type Zone = {
	part: BasePart,
	ground: boolean, -- a box of the street level (under Config.Storm.GroundLevelY), not of the flat
	distance: number, -- switched off further than this from the camera
	on: boolean,
	emitters: { ParticleEmitter },
	sound: Sound?,
}

local localFolder: Folder
local zones: { Zone } = {}
local rainEmitters: { ParticleEmitter } = {} -- they glow in a flash
local flashLights: { SurfaceLight } = {}

local function reduced(): boolean
	return player:GetAttribute("ReduceFlashes") == true
end

local function inTape(): boolean
	return player:GetAttribute("TapeStation") ~= nil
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

-- An unseen plate for an emitter to fall from.
local function plate(cframe: CFrame, size: Vector3): BasePart
	return make("Part", {
		Name = "WeatherPlate",
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Transparency = 1,
		Size = size,
		CFrame = cframe,
	}, localFolder)
end

local function isGround(position: Vector3): boolean
	return position.Y < cfg.GroundLevelY
end

local function addZone(part: BasePart, distance: number, emitters: { ParticleEmitter }, sound: Sound?)
	table.insert(zones, {
		part = part,
		ground = isGround(part.Position),
		distance = distance,
		on = false,
		emitters = emitters,
		sound = sound,
	})
end

-- BUILDING THE BOXES' EFFECTS -------------------------------------------------------------------

local function fade(level: number, inAt: number, outAt: number): NumberSequence
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(inAt, level),
		NumberSequenceKeypoint.new(outAt, level),
		NumberSequenceKeypoint.new(1, 1),
	})
end

local function buildRain(part: BasePart, kind: any, image: string, distance: number)
	local size = part.Size
	local wind = math.rad(cfg.WindDegrees)
	-- the plate is the box's top, tipped so "down" leans with the wind (towards +Z)
	local top = plate(part.CFrame * CFrame.new(0, size.Y / 2, 0) * CFrame.Angles(-wind, 0, 0), Vector3.new(size.X, 0.2, size.Z))
	local slowest = kind.Speed * 0.97
	local life = size.Y / math.cos(wind) / slowest -- even the slowest streak reaches the bottom
	local alive = kind.Density * size.X * size.Y * size.Z / 1000
	local emitter = make("ParticleEmitter", {
		Name = "Rain",
		Enabled = false,
		Texture = image,
		FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
		FlipbookMode = Enum.ParticleFlipbookMode.Loop,
		FlipbookFramerate = NumberRange.new(0), -- with StartRandom: each particle keeps one random frame
		FlipbookStartRandom = true,
		EmissionDirection = Enum.NormalId.Bottom,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Rotation = NumberRange.new(cfg.StreakRotation),
		Rate = math.min(kind.MaxRate, alive / life),
		Lifetime = NumberRange.new(life),
		Speed = NumberRange.new(slowest, kind.Speed * 1.03),
		SpreadAngle = Vector2.new(1.5, 1.5),
		Size = NumberSequence.new(kind.Size),
		Color = ColorSequence.new(cfg.RainColor),
		Transparency = fade(kind.Transparency, 0.05, 0.96),
		LightInfluence = cfg.RainLightInfluence,
		LightEmission = cfg.RainLightEmission,
	}, top)
	table.insert(rainEmitters, emitter)
	addZone(part, distance, { emitter })
end

local function buildDrip(part: BasePart)
	local size = part.Size
	local d = cfg.Drip
	local top = plate(part.CFrame * CFrame.new(0, size.Y / 2, 0), Vector3.new(size.X, 0.1, size.Z))
	local v0 = 5
	local life = (-v0 + math.sqrt(v0 * v0 + 2 * d.Gravity * size.Y)) / d.Gravity -- the fall to the bottom
	local emitter = make("ParticleEmitter", {
		Name = "Drip",
		Enabled = false,
		Texture = cfg.RainNearImage,
		FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2,
		FlipbookMode = Enum.ParticleFlipbookMode.Loop,
		FlipbookFramerate = NumberRange.new(0),
		FlipbookStartRandom = true,
		EmissionDirection = Enum.NormalId.Bottom,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Rotation = NumberRange.new(cfg.StreakRotation),
		Rate = math.min(d.MaxRate, d.PerStud * math.max(size.X, size.Z)),
		Lifetime = NumberRange.new(life * 0.92, life),
		Speed = NumberRange.new(v0 - 2, v0 + 2),
		Acceleration = Vector3.new(0, -d.Gravity, 0),
		Size = NumberSequence.new(d.Size),
		Color = ColorSequence.new(cfg.RainColor),
		Transparency = fade(d.Transparency, 0.1, 0.94),
		LightInfluence = cfg.RainLightInfluence,
		LightEmission = cfg.RainLightEmission,
	}, top)
	table.insert(rainEmitters, emitter)
	addZone(part, cfg.NearViewDistance, { emitter })
end

local function buildSplash(part: BasePart)
	local s = cfg.Splash
	local rate = math.min(s.MaxRate, s.PerArea * part.Size.X * part.Size.Z)
	-- a ring lying on the surface, growing and fading
	local rings = make("ParticleEmitter", {
		Name = "Rings",
		Enabled = false,
		Texture = cfg.RippleImage,
		EmissionDirection = Enum.NormalId.Top,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Rate = rate,
		Lifetime = NumberRange.new(0.3, 0.5),
		Speed = NumberRange.new(0.02),
		Size = NumberSequence.new(0.15, s.RingSize),
		Color = ColorSequence.new(cfg.RainColor),
		Transparency = NumberSequence.new(s.RingTransparency, 1),
		LightInfluence = 1,
		LightEmission = 0.15,
	}, part)
	-- the drops thrown up
	local droplets = make("ParticleEmitter", {
		Name = "Droplets",
		Enabled = false,
		Texture = cfg.DropletImage,
		EmissionDirection = Enum.NormalId.Top,
		Rate = rate * 0.7,
		Lifetime = NumberRange.new(0.18, 0.3),
		Speed = NumberRange.new(5, 10),
		SpreadAngle = Vector2.new(40, 40),
		Acceleration = Vector3.new(0, -55, 0),
		Size = NumberSequence.new(s.DropletSize, s.DropletSize * 0.4),
		Color = ColorSequence.new(cfg.RainColor),
		Transparency = NumberSequence.new(0.35, 1),
		LightInfluence = 1,
		LightEmission = 0.15,
	}, part)
	addZone(part, cfg.NearViewDistance, { rings, droplets })
end

local function buildMist(part: BasePart)
	local m = cfg.Mist
	local size = part.Size
	local emitter = make("ParticleEmitter", {
		Name = "Mist",
		Enabled = false,
		Texture = cfg.MistImage,
		EmissionDirection = Enum.NormalId.Top,
		Rate = math.clamp(m.PerVolume * size.X * size.Y * size.Z, m.MinRate, m.MaxRate),
		Lifetime = NumberRange.new(3.5, 5),
		Speed = NumberRange.new(0.5, 2),
		SpreadAngle = Vector2.new(180, 180),
		Acceleration = Vector3.new(0, 0, 0.6), -- with the wind
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-8, 8),
		Size = NumberSequence.new(m.Size * 0.6, m.Size),
		Color = ColorSequence.new(m.Color),
		Transparency = fade(m.Transparency, 0.3, 0.7),
		LightInfluence = 1,
	}, part)
	addZone(part, cfg.NearViewDistance, { emitter })
end

local function buildSound(part: BasePart)
	local sound = SoundUtil.make(part, "Rain", {
		Looped = true,
		Volume = cfg.RainVolume,
		RollOffMinDistance = cfg.RainRollOffMin,
		RollOffMaxDistance = cfg.RainRollOffMax,
	})
	if sound then
		addZone(part, cfg.RainRollOffMax + 15, {}, sound)
	end
end

local function buildFlash(part: BasePart)
	table.insert(flashLights, make("SurfaceLight", {
		Name = "Lightning",
		Face = Enum.NormalId.Front,
		Color = cfg.Flash.LightColor,
		Range = cfg.Flash.LightRange,
		Angle = cfg.Flash.LightAngle,
		Brightness = 0,
		Shadows = true,
		Enabled = false,
	}, part))
end

local function buildZones()
	local map = workspace:WaitForChild("Map")
	local weather = map:WaitForChild("Weather", 20)
	if not weather then
		warn("[Weather] workspace.Map.Weather is missing: no storm")
		return
	end
	for _, part in weather:GetChildren() do
		if not part:IsA("BasePart") then
			continue
		end
		if part.Name == "Rain_Near" then
			buildRain(part, cfg.Near, cfg.RainNearImage, cfg.NearViewDistance)
		elseif part.Name == "Rain_Far" then
			buildRain(part, cfg.Far, cfg.RainFarImage, cfg.FarViewDistance)
		elseif part.Name == "Drip" then
			buildDrip(part)
		elseif part.Name == "Splash" then
			buildSplash(part)
		elseif part.Name == "Mist" then
			buildMist(part)
		elseif part.Name == "RainSound" then
			buildSound(part)
		elseif part.Name == "Flash" then
			buildFlash(part)
		end
	end
	-- the rain-wet floor shines
	local structure = map:FindFirstChild("Structure")
	for _, part in if structure then structure:GetChildren() else {} do
		if part:IsA("BasePart") then
			if part.Name == "WetFloor" then
				part.Reflectance = cfg.WetReflectance
			elseif part.Name == "Puddle" then
				part.Reflectance = cfg.PuddleReflectance
			end
		end
	end
end

-- Studs from a point to a box (0 inside it).
local function distanceToBox(part: BasePart, point: Vector3): number
	local p = part.CFrame:PointToObjectSpace(point)
	local half = part.Size / 2
	local dx = math.max(math.abs(p.X) - half.X, 0)
	local dy = math.max(math.abs(p.Y) - half.Y, 0)
	local dz = math.max(math.abs(p.Z) - half.Z, 0)
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function switchZones()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local from = camera.CFrame.Position
	local ground = isGround(from)
	for _, zone in zones do
		local on = zone.ground == ground and distanceToBox(zone.part, from) <= zone.distance
		if on ~= zone.on then
			zone.on = on
			for _, emitter in zone.emitters do
				emitter.Enabled = on
			end
			local sound = zone.sound
			if sound then
				if on then
					sound.TimePosition = math.random() * math.max(sound.TimeLength, 1) -- loops out of step
					sound:Play()
				else
					sound:Stop()
				end
			end
		end
	end
end

-- LIGHTNING -------------------------------------------------------------------------------------

type Pulse = { at: number, peak: number, fall: number }

local flashActive = false
local flashStart = 0 -- os.clock()
local flashStrength = 0
local flashReduced = false
local flashLength = 0
local pulses: { Pulse } = {}
local bolt: Model? = nil
local base: { [string]: any } = {} -- the light as it was before the flash
local litNow: { SurfaceLight } = {}

local function atmosphere(): Atmosphere?
	return Lighting:FindFirstChildOfClass("Atmosphere")
end

local function clouds(): Clouds?
	return workspace.Terrain:FindFirstChildOfClass("Clouds")
end

-- How bright the flash is `t` seconds in (0-1).
local function flashLevel(t: number): number
	local f = cfg.Flash
	if flashReduced then
		local level = if t < f.ReducedRiseSeconds
			then t / f.ReducedRiseSeconds
			else 1 - (t - f.ReducedRiseSeconds) / f.ReducedFallSeconds
		level = math.clamp(level, 0, 1)
		return flashStrength * f.ReducedStrength * level * level * (3 - 2 * level)
	end
	local best = 0
	for _, pulse in pulses do
		local x = t - pulse.at
		if x >= 0 then
			local level = if x < 0.02 then x / 0.02 else math.exp(-(x - 0.02) / pulse.fall)
			best = math.max(best, pulse.peak * level)
		end
	end
	return flashStrength * best
end

local function applyFlash(level: number)
	local f = cfg.Flash
	Lighting.OutdoorAmbient = base.outdoor:Lerp(f.OutdoorAmbient, level)
	Lighting.Brightness = base.brightness + f.Brightness * level
	Lighting.ExposureCompensation = base.exposure + f.Exposure * level
	local atmo = atmosphere()
	if atmo and base.atmoColor then
		atmo.Color = base.atmoColor:Lerp(f.AtmosphereColor, level)
		atmo.Decay = base.atmoDecay:Lerp(f.AtmosphereDecay, level)
		atmo.Density = base.atmoDensity * (1 - f.ClearHaze * level)
	end
	local sky = clouds()
	if sky and base.cloudColor then
		sky.Color = base.cloudColor:Lerp(f.CloudColor, level)
	end
	for _, light in litNow do
		light.Brightness = f.LightBrightness * level
		light.Enabled = level > 0.01
	end
	for _, emitter in rainEmitters do
		emitter.Brightness = 1 + f.RainGlow * level
	end
	if bolt then
		-- the bolt is only there while the light is strong
		local hidden = if level > flashStrength * 0.35 then 0 else 1
		for _, piece in bolt:GetChildren() do
			if piece:IsA("BasePart") then
				piece.Transparency = hidden
			end
		end
	end
end

local function endFlash()
	applyFlash(0)
	for _, light in litNow do
		light.Enabled = false
	end
	table.clear(litNow)
	if bolt then
		bolt:Destroy()
		bolt = nil
	end
	flashActive = false
end

-- A jagged bolt from the clouds to the street, `distance` studs from the building. The same
-- seed draws the same bolt on every screen.
local function drawBolt(rng: Random, azimuth: number, distance: number): Model
	local b = cfg.Bolt
	local model = Instance.new("Model")
	model.Name = "LightningBolt"
	local street = (Config.Storm and Config.Storm.StreetY) or -80
	local foot = Vector3.new(math.cos(azimuth) * distance, street, math.sin(azimuth) * distance)
	local head = foot + Vector3.new(rng:NextNumber(-70, 70), b.Height, rng:NextNumber(-70, 70))
	local thick = b.Thickness * distance / 200 -- further bolts are drawn thicker, to look the same size

	local function strand(from: Vector3, to: Vector3, segments: number, width: number)
		local step = (to - from).Magnitude / segments
		local last = from
		for i = 1, segments do
			local point = from:Lerp(to, i / segments)
			if i < segments then
				local kink = step * b.Jitter * 3
				point += Vector3.new(rng:NextNumber(-kink, kink), 0, rng:NextNumber(-kink, kink))
			end
			make("Part", {
				Name = "Bolt",
				Anchored = true,
				CanCollide = false,
				CanQuery = false,
				CanTouch = false,
				CastShadow = false,
				Material = Enum.Material.Neon,
				Color = b.Color,
				Size = Vector3.new(width, width, (point - last).Magnitude + width * 0.5),
				CFrame = CFrame.lookAt((last + point) / 2, point),
			}, model)
			-- now and then a thinner arm forks off
			if width == thick and i > 2 and i < segments - 1 and rng:NextNumber() < 0.22 then
				local out = Vector3.new(rng:NextNumber(-1, 1), -rng:NextNumber(0.4, 1), rng:NextNumber(-1, 1)).Unit
				strand(point, point + out * step * rng:NextNumber(2, 3.5), 4, width * 0.5)
			end
			last = point
		end
	end

	strand(head, foot, b.Segments, thick)
	model.Parent = localFolder
	return model
end

-- Starts a flash: remembers the light as it is and picks the openings near me that let it in.
local function beginFlash()
	if flashActive then
		endFlash() -- a new strike on top of an old one: start again from the true light
	end
	base.outdoor = Lighting.OutdoorAmbient
	base.brightness = Lighting.Brightness
	base.exposure = Lighting.ExposureCompensation
	local atmo = atmosphere()
	base.atmoColor = atmo and atmo.Color
	base.atmoDecay = atmo and atmo.Decay
	base.atmoDensity = atmo and atmo.Density
	local sky = clouds()
	base.cloudColor = sky and sky.Color
	flashActive = true
	local camera = workspace.CurrentCamera
	local from = if camera then camera.CFrame.Position else Vector3.zero
	for _, light in flashLights do
		local part = light.Parent
		if
			part
			and part:IsA("BasePart")
			and isGround(part.Position) == isGround(from)
			and (part.Position - from).Magnitude <= cfg.Flash.LightDistance
		then
			table.insert(litNow, light)
		end
	end
end

local function strike(s: Strike)
	local kind = s.kind
	local rng = Random.new(s.seed)
	beginFlash()
	flashStart = os.clock()
	flashStrength = kind.Flash
	flashReduced = reduced()

	-- the flicker: a hard first flash, then one to three weaker ones close behind
	table.clear(pulses)
	local t = 0
	for i = 1, rng:NextInteger(2, 4) do
		table.insert(pulses, { at = t, peak = if i == 1 then 1 else rng:NextNumber(0.4, 0.95), fall = rng:NextNumber(0.05, 0.12) })
		t += rng:NextNumber(0.07, 0.17)
	end
	flashLength = if flashReduced then cfg.Flash.ReducedRiseSeconds + cfg.Flash.ReducedFallSeconds else t + 0.5
	if kind.BoltMin and not flashReduced then
		bolt = drawBolt(rng, s.azimuth, rng:NextNumber(kind.BoltMin, kind.BoltMax))
	end

	-- thunder: later and duller the further off the strike was
	task.delay(s.delay, function()
		SoundUtil.playOnce(SoundService, "Thunder", { Volume = kind.Volume, PlaybackSpeed = s.pitch })
		if kind.Name == "Near" then -- close thunder shakes a window in its frame
			local ambience = (Config.Audio :: any).Ambience or {}
			task.delay(0.15, function()
				SoundUtil.playOnce(SoundService, "WindowRattle", { Volume = ambience.WindowRattleVolume or 0.6 })
			end)
		end
	end)
end

-- A strike right now, on this screen only (a cutscene's lightning). kindName = "Near", "Mid" or
-- "Far" (Config.Storm.Thunder.Kinds); azimuth = where the bolt stands, radians round the building.
function Weather.strikeNow(kindName: string, azimuth: number?)
	if not localFolder then
		return -- Weather.init has not run
	end
	for _, kind in cfg.Thunder.Kinds do
		if kind.Name == kindName then
			strike({
				kind = kind,
				delay = kind.DelayMin,
				pitch = (kind.PitchMin + kind.PitchMax) / 2,
				azimuth = azimuth or math.random() * math.pi * 2,
				seed = math.random(1, 1000000),
			})
			return
		end
	end
end

-- Is a flash on right now? (It changes Lighting and the haze until it is over.)
function Weather.isFlashing(): boolean
	return flashActive
end

-- Switch the weather boxes on and off for where the camera is now, without waiting for the next
-- check (a cutscene cut moves the camera a long way at once).
function Weather.refresh()
	switchZones()
end

-- START -----------------------------------------------------------------------------------------

-- mode = the ReplicatedStorage attribute ServerMode ("Lobby" or "Game").
function Weather.init(mode: string)
	localFolder = Instance.new("Folder")
	localFolder.Name = "Flat404Weather"
	localFolder.Parent = workspace

	buildZones()

	-- rain drumming on the roof: heard everywhere, dull and low
	local muffled = make("SoundGroup", { Name = "StormMuffled" }, SoundService)
	make("EqualizerSoundEffect", { HighGain = -30, MidGain = -9, LowGain = 2 }, muffled)
	local roofVolume = cfg.RoofVolume[mode] or cfg.RoofVolume.Game
	local roof = SoundUtil.make(SoundService, "Rain", {
		Looped = true,
		Volume = roofVolume,
		PlaybackSpeed = cfg.RoofPitch,
		SoundGroup = muffled,
	})
	if roof then
		roof:Play()
		player:GetAttributeChangedSignal("TapeStation"):Connect(function()
			SoundUtil.setVolume(roof, if inTape() then 0 else roofVolume)
		end)
	end

	task.spawn(function()
		while true do
			switchZones()
			task.wait(cfg.CheckSeconds)
		end
	end)

	-- Studio only, for tuning the look: set the workspace attribute StormTest to "Near", "Mid" or
	-- "Far" for a strike now, or to a number 0-1 to hold a flash at that strength (nil lets go).
	local held: number? = nil
	if RunService:IsStudio() then
		workspace:GetAttributeChangedSignal("StormTest"):Connect(function()
			local value = workspace:GetAttribute("StormTest")
			if held then
				held = nil
				endFlash()
			end
			if typeof(value) == "number" then
				beginFlash()
				flashStrength = 1
				held = value
				bolt = drawBolt(Random.new(7), math.pi, 220)
			elseif typeof(value) == "string" then
				for _, kind in cfg.Thunder.Kinds do
					if kind.Name == value then
						strike({ kind = kind, delay = kind.DelayMin, pitch = 1, azimuth = math.pi, seed = math.random(1, 1000000) })
					end
				end
			end
		end)
	end

	local slot = StormClock.slotOf(StormClock.now())
	local pending: Strike? = StormClock.strike(slot)
	RunService.RenderStepped:Connect(function()
		if held then
			applyFlash(held)
			return
		end
		local now = StormClock.now()
		local current = StormClock.slotOf(now)
		if current ~= slot then
			slot = current
			pending = StormClock.strike(slot)
		end
		if pending and now >= pending.at then
			if now - pending.at < 1 and not inTape() then -- (joined in the middle of a slot: its strike is over)
				strike(pending)
			end
			pending = nil
		end
		if flashActive then
			local t = os.clock() - flashStart
			if t >= flashLength then
				endFlash()
			else
				applyFlash(flashLevel(t))
			end
		end
	end)
end

return Weather
