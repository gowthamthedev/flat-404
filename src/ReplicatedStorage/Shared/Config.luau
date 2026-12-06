-- Server AND client both read this file, so keep it plain data only.

local Config = {}

-- SOUND IDS -------------------------------------------------------------
-- The files in assets/audio/ (made by tools/make_sounds.py), uploaded to Roblox as
-- Audio assets; ids as "rbxassetid://123456789". assets/audio/README.md says which file is which.
-- Empty string = that sound is silently skipped, the game still works.
Config.Sounds = {
	Kolusu = "rbxassetid://90052697207576", -- anklet jingle that follows the ghost (looped)
	ShelfScrape = "rbxassetid://94957334121934", -- a carton dragged along a steel shelf (store room, StoreShift)
	FuseFit = "rbxassetid://81526819916334", -- a kit-kat fuse pushed home and the main switch thrown (store room, Fuse)
	TVStatic = "rbxassetid://135889357983680", -- cursed TV static (looped)
	TVOn = "rbxassetid://122973291652421", -- TV switching itself on
	Heartbeat = "rbxassetid://118117550812627", -- plays when the ghost is close (looped, client only)
	Jumpscare = "rbxassetid://113342057246927", -- synthetic screech: the phantom-face flash, and under her scream when she catches you
	JumpscareScream = "rbxassetid://87567865339238", -- her real scream when she catches you (assets/audio/jumpscare_scream.ogg, 2.6 s)
	DoorCreak = "rbxassetid://113782178548900", -- doors opening / closing
	Ambient = "rbxassetid://98872507871048", -- background drone (looped, client only)
	LampLight = "rbxassetid://88982256412489", -- lighting the pooja lamp
	Pickup = "rbxassetid://101546289327842", -- picking up an item
	Whisper = "rbxassetid://79919834214676", -- random whispers near the ghost
	Banish = "rbxassetid://72861344756011", -- ghost banished (win)
	StoveClick = "rbxassetid://86265056460214", -- the gas stove's knob clicks and the flame catches (routines: milk, cooker)
	MilkBoilOver = "rbxassetid://138002509289356", -- milk foaming over onto the hot stove, a loud hiss
	CookerWhistle = "rbxassetid://73281754454155", -- a pressure cooker whistle
	WindowBang = "rbxassetid://122722668758257", -- a wooden window banging open or shut
	ClockChime = "rbxassetid://82060744055653", -- the pendulum clock striking (a wrong time on the clock routine)
	TapWater = "rbxassetid://116762506785742", -- water running from the wash area tap into the brass pot
	Splash = "rbxassetid://119994669396537", -- a brass pot of water spilling on the floor
	RadioStatic = "rbxassetid://102275371673679", -- an old valve radio between stations (also the loud burst on a wrong station)
	RadioSong = "rbxassetid://136802398268885", -- her song on the radio (looped; an old film-song style tune, original)
	Thunder = "rbxassetid://75146351969614", -- a crack and a long roll of thunder (the storm, and the washing routine's warning)
	Rain = "rbxassetid://123280008756933", -- heavy rain (looped): the storm all night, and the washing routine's downpour
	IntercomBuzz = "rbxassetid://108350858525995", -- the flat's old intercom buzzer
	KnobTurn = "rbxassetid://75965062413682", -- a stiff knob clicked round (the TV's tracking knob, the radio dial)
	Gasp = "rbxassetid://135322173248326", -- you ran out of breath in a hiding spot (assets/audio/gasp.ogg)
	HandReach = "rbxassetid://123672709614313", -- her saree over the wood and glass bangles: her hand reaching into your hiding spot (assets/audio/hand_reach.ogg)
	KolusuSettle = "rbxassetid://138867742608954", -- her anklets settling to silence: she has stopped right outside your hiding spot (assets/audio/kolusu_settle.ogg)
	-- footsteps (ClientModules/Footsteps.luau): three takes per floor
	StepTile1 = "rbxassetid://85112117113294", -- the flat's marble / mosaic / red-oxide floors and the granite corridor
	StepTile2 = "rbxassetid://97726088898540",
	StepTile3 = "rbxassetid://101328603376155",
	StepConcrete1 = "rbxassetid://75631720441628", -- concrete: store room, wash area, balcony, the lobby
	StepConcrete2 = "rbxassetid://113241379984293",
	StepConcrete3 = "rbxassetid://109466388625961",
	StepWet1 = "rbxassetid://124894798470462", -- a rain-wet floor: the corridor's open ends, a spilled brass pot
	StepWet2 = "rbxassetid://110254802473332",
	StepWet3 = "rbxassetid://92046271840691",
}

Config.Audio = {
	-- Each client keeps sounds up to this long loaded all game, so they start without the
	-- ~0.5 s loading gap (SoundUtil.preloadAll). Longer ones (the ambient drone, rain, the
	-- radio song) are loops where that gap does not matter.
	KeepLoadedMaxSeconds = 6,
}

-- NIGHT CLOCK -----------------------------------------------------------
Config.Night = {
	StartMinutes = 20 * 60 + 45, -- 8:45 PM
	TVMinutes = 21 * 60, -- 9:00 PM: the cursed serial starts
	EndMinutes = 24 * 60, -- 12:00 AM: deadline to light the lamp
	SecondsPerGameMinute = 4, -- 9 PM -> midnight = 180 min * 4 s = 12 real minutes
	CutsceneBufferSeconds = 28, -- Night 1 opening-film buffer before 8:45 starts ticking (45-60 s calm exploration after film)
	IntermissionSeconds = 12,
	EndScreenSeconds = 14,
	SlideSeconds = 3.3, -- how long each TV serial slide stays on screen
	LateStaticVolume = 0.85, -- TV static volume after the 11:30 PM warning
}

-- SCARES ----------------------------------------------------------------
Config.Scares = {
	MinPhantomSeconds = 55, -- minimum wait between random phantom scares (fallback / Phase 1)
	MaxPhantomSeconds = 90, -- maximum wait between random phantom scares (fallback / Phase 1)
	MinAnyScareGap = 15, -- minimum seconds between any two scares (phantom or WorldScare) on the same player
	RetrySeconds = 8, -- retry this soon if phantom scare was blocked by a chase, search, or chore
	SpottedCooldownSeconds = 12, -- cooldown before "spotted" scare stings again
}

-- PLAYER SETTINGS (server, Settings.luau; the toggle is in the HUD) -------
-- Each setting is a player attribute the client reads, saved in a DataStore.
Config.Settings = {
	DataStoreName = "Flat404Settings",
	MinChangeSeconds = 0.4, -- a player can change a setting at most this often
	Defaults = {
		-- Reduce flashes: no strobing scare frames, glitch bars, blinking phantom or zoom strobe;
		-- tube lights pulse slowly instead of flickering; calmer TV static and torch.
		ReduceFlashes = false,
	},
}

-- TUBE LIGHTS (server Lights.luau decides on/off and when they flicker; clients draw the flicker)
Config.Lights = {
	OnColor = Color3.fromRGB(235, 245, 255),
	OffColor = Color3.fromRGB(90, 90, 95),
	ReducedPulseSeconds = 1.2, -- Reduce flashes: one slow dim-and-back per this many seconds
}

-- DOORS (server Doors.luau). A door turns about the corner of its hinge edge on the side it swings
-- to, so the open leaf lies just clear of the frame; past 89 degrees it cuts into the lining.
-- tools/stuckcheck.py reads OpenDegrees from here.
Config.Doors = {
	OpenDegrees = 88,
	SwingSeconds = 0.7,
}

-- LOBBY (Lobby.luau, LobbyUI.luau, Party.luau). A public server is the lobby on the building's
-- ground floor; a room's night runs in a reserved server of this same place (ServerMode.luau).
Config.Lobby = {
	-- Studio playtests have no reserved servers: "Lobby" or "Game" decides what a playtest starts in
	-- (set the workspace attribute StudioServerMode to override it without touching code). A player
	-- teleported from the lobby's START always gets the game.
	StudioMode = "Lobby",
	MaxRoomSize = 4, -- the night is for 1-4 players
	PhoneLayoutBelowScale = 0.75, -- the lobby panel uses its phone layout when the computer one would be smaller than this
	CodeLength = 5,
	CodeChars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789", -- no 0/O or 1/I to mix up
	StartCountdown = 3, -- seconds between START and the teleport
	TeleportRetries = 3,
	RequestCooldown = 0.25, -- seconds between a player's room requests
	RoomCodeTTLSeconds = 3 * 60 * 60, -- how long another lobby server can find a room's code
	ArrivalTimeoutSeconds = 30, -- game server: wait this long for the whole room before the countdown
	WalkSpeed = 16,
	-- the lobby is third person (the game's StarterPlayer camera is locked first person)
	CameraMinZoom = 4,
	CameraMaxZoom = 18,
	-- the ground floor (Map.Lobby): Lighting and the lights Lobby.luau adds there. A storm evening:
	-- little light from the sky, the tube lights and street lamps do the work.
	Brightness = 0.6,
	FogDensity = 0.34,
	Ambient = Color3.fromRGB(78, 80, 94),
	OutdoorAmbient = Color3.fromRGB(66, 72, 94),
	TubeBrightness = 3,
	TubeRange = 24,
	StreetLampBrightness = 2.5,
	StreetLampRange = 44,
}

-- SHADERS (client post-processing, ClientModules/Shaders.luau) ------------
-- Per server mode. Bloom: Threshold = how bright a pixel must be to glow. Grade adds to the
-- server's HorrorGrade. Depth: everything beyond FocusDistance + InFocusRadius studs goes soft.
-- Vignette and Grain are how strong (0-1) the two overlays are.
Config.Shaders = {
	GrainImage = "rbxassetid://137696175389128", -- assets/textures/Flat404FilmGrain.png
	VignetteImage = "rbxassetid://100590734389845", -- assets/textures/Flat404Vignette.png
	GrainTileSize = 256, -- pixels on screen
	GrainFps = 24, -- new grain this many times a second (still with Reduce flashes)
	Lobby = {
		Bloom = { Intensity = 0.8, Size = 28, Threshold = 1.05 },
		Grade = { Brightness = 0.01, Contrast = 0.15, Saturation = 0.1, Tint = Color3.fromRGB(255, 246, 232) },
		Depth = { FarIntensity = 0.3, FocusDistance = 14, InFocusRadius = 36 },
		Vignette = 0.8,
		Grain = 0.14,
	},
	Game = {
		Bloom = { Intensity = 0.6, Size = 24, Threshold = 1.1 },
		Grade = { Brightness = 0, Contrast = 0.14, Saturation = 0, Tint = Color3.fromRGB(248, 248, 240) },
		Depth = { FarIntensity = 0.2, FocusDistance = 10, InFocusRadius = 40 },
		Vignette = 0.75,
		Grain = 0.16,
	},
}

-- THE STORM (client: ClientModules/Weather.luau; the sky: server Modules/Storm.luau) ----------
-- It rains all night, in the lobby and in the game. Where it rains is in the map (Map.Weather,
-- tools/stormmap.py). When lightning strikes is worked out from the server's clock
-- (Shared/StormClock.luau), so every player sees and hears the same strike.
Config.Storm = {
	RainNearImage = "rbxassetid://104613147434865", -- assets/textures/Flat404RainNear.png (2x2 frames)
	RainFarImage = "rbxassetid://82740033965124", -- assets/textures/Flat404RainFar.png (2x2 frames)
	RippleImage = "rbxassetid://110443101973014", -- assets/textures/Flat404Ripple.png
	MistImage = "rbxasset://textures/particles/smoke_main.dds",
	DropletImage = "rbxasset://textures/particles/sparkles_main.dds",

	GroundLevelY = -40, -- weather boxes below this belong to the lobby, the ones above to the flat
	NearViewDistance = 95, -- studs from the camera to a box: further away it is switched off
	FarViewDistance = 170,
	CheckSeconds = 0.5, -- how often the boxes are switched on and off
	WindDegrees = 7, -- the rain's slant, towards +Z (south)
	RainColor = Color3.fromRGB(206, 212, 222),
	RainLightInfluence = 0.2, -- 1 = rain is only seen where a lamp lights it
	RainLightEmission = 0.6,
	StreakRotation = 90, -- the images' streaks run up; this turns them along the fall
	-- Density = particles alive per 1000 cubic studs of a box; Size in studs (one particle of the
	-- Near image carries 3-4 streaks, one of the Far image about 17).
	Near = { Speed = 85, Size = 2.6, Density = 14, MaxRate = 700, Transparency = 0.42 },
	Far = { Speed = 78, Size = 10, Density = 1.4, MaxRate = 420, Transparency = 0.46 },
	Drip = { PerStud = 3, MaxRate = 280, Gravity = 80, Size = 1.3, Transparency = 0.38 }, -- drops off an edge
	Splash = { PerArea = 0.3, MaxRate = 170, RingSize = 1.0, RingTransparency = 0.4, DropletSize = 0.1 },
	Mist = { PerVolume = 0.004, MinRate = 3, MaxRate = 16, Size = 8, Transparency = 0.93, Color = Color3.fromRGB(150, 160, 182) },
	WetReflectance = 0.22, -- the rain-wet floor at the corridor's ends (Structure.WetFloor)
	PuddleReflectance = 0.5,

	-- Sound: the rain is heard from the map's RainSound points, and as a dull drumming on the
	-- roof everywhere (quiet, so her anklets still carry; the washing routine's downpour covers them).
	RainVolume = 0.36,
	RainRollOffMin = 9,
	RainRollOffMax = 80,
	RoofVolume = { Lobby = 0.1, Game = 0.13 },
	RoofPitch = 0.8,

	Thunder = {
		SlotSeconds = 7, -- time is cut into slots this long: each has at most one strike
		StrikeChance = 0.42, -- so lightning comes about every 17 seconds
		-- Weight = how common; Delay = seconds between the flash and its thunder; Flash = how
		-- bright (0-1); Bolt = studs from the building to the bolt (nil = sheet lightning in the clouds).
		Kinds = {
			{ Name = "Near", Weight = 2, DelayMin = 0.2, DelayMax = 0.55, Volume = 1, PitchMin = 0.95, PitchMax = 1.08, Flash = 1, BoltMin = 170, BoltMax = 260 },
			{ Name = "Mid", Weight = 4, DelayMin = 1.1, DelayMax = 2.3, Volume = 0.6, PitchMin = 0.8, PitchMax = 0.92, Flash = 0.6, BoltMin = 300, BoltMax = 420 },
			{ Name = "Far", Weight = 5, DelayMin = 2.8, DelayMax = 5, Volume = 0.32, PitchMin = 0.62, PitchMax = 0.75, Flash = 0.3 },
		},
	},
	-- A flash at full strength. The Flash plates in Map.Weather shine in through the openings.
	Flash = {
		OutdoorAmbient = Color3.fromRGB(170, 185, 225),
		Brightness = 3, -- added to Lighting.Brightness
		Exposure = 0.1, -- added to Lighting.ExposureCompensation
		AtmosphereColor = Color3.fromRGB(150, 165, 205),
		AtmosphereDecay = Color3.fromRGB(96, 106, 140),
		ClearHaze = 0.35, -- the haze thins by this share, so for a moment the far city shows
		CloudColor = Color3.fromRGB(190, 200, 230),
		LightColor = Color3.fromRGB(205, 218, 255),
		LightBrightness = 2.4,
		LightRange = 60,
		LightAngle = 110,
		LightDistance = 150, -- only plates this close to the camera light up
		RainGlow = 2.5, -- the rain itself lights up
		-- Reduce flashes: one slow swell instead of the flicker, and no bolt
		ReducedStrength = 0.4,
		ReducedRiseSeconds = 0.6,
		ReducedFallSeconds = 1.6,
	},
	Bolt = {
		Height = 300, -- studs above the street
		Segments = 13,
		Jitter = 0.14, -- sideways kinks, as a share of a segment's length
		Thickness = 2.4,
		Color = Color3.fromRGB(228, 234, 255),
	},
	-- The sky (server, Modules/Storm.luau): heavy cloud, no stars or moon. The haze (Atmosphere) is
	-- what the eye reads as the night sky: black haze = a black hole past the grilles, so it is a
	-- dull storm blue, the same in the lobby and the game.
	Clouds = { Cover = 0.92, Density = 0.85, Color = Color3.fromRGB(44, 48, 60) },
	Sky = {
		Lobby = { HazeColor = Color3.fromRGB(104, 112, 138), HazeDecay = Color3.fromRGB(64, 70, 90) }, -- the dusk there is brighter
		Game = { HazeColor = Color3.fromRGB(150, 160, 190), HazeDecay = Color3.fromRGB(96, 104, 130) },
	},
}

-- OPENING FILM (client: ClientModules/Cutscene.luau) ----------------------
-- Plays when a room's first night starts, over the quiet minute before the TV event. The shots,
-- captions and cues are in Cutscene.luau ("THE EDIT"); these are the knobs.
Config.Cutscene = {
	Enabled = true, -- false: the first night starts without the film
	SkipAfterSeconds = 1.5, -- the SKIP button (and Enter / gamepad B) works from here on
	BarHeight = 0.11, -- the two black bars: each this share of the screen's height
	TypeLettersPerSecond = 34, -- how fast a caption types itself in
	HandheldDegrees = 0.5, -- how far the "held" camera drifts
}

-- PLAYER ----------------------------------------------------------------
Config.Player = {
	WalkSpeed = 10,
	SprintSpeed = 17,
	CarryWalkSpeed = 6, -- speed while carrying something in both hands (the brass pot); no running
	StaminaSeconds = 5, -- how long you can sprint from full
	StaminaRegenPerSecond = 0.6, -- fraction of seconds regained per second
	ReviveWindowSeconds = 15, -- everyone dead: seconds left to press Revive before the night is lost
	ReviveGraceSeconds = 5, -- seconds of invulnerability after reviving
	ReviveProductId = 0, -- Robux Developer Product id, set later
}

-- HOLD BREATH: when she searches your hiding spot (server Hide.search, client Breath.luau) --
-- Her hand reaches in a few times. While it is in, hold your breath (Space / A / the button);
-- between reaches, let go and breathe. Run out of breath, or breathe with her hand in: caught.
Config.Breath = {
	MaxSeconds = 5, -- how long you can hold your breath
	RecoverPerSecond = 2, -- breath back per second while you breathe
	ReachSeconds = 3, -- her hand stays in this long
	GapSeconds = 1.3, -- pause between reaches: breathe now!
	WarnSeconds = 1.2, -- she is at your spot: this long to get ready before her hand first comes in
	ReactSeconds = 0.6, -- time to start holding after her hand comes in...
	PingSlackMaxSeconds = 0.4, -- ...plus the player's own network delay, up to this much
	Reaches = 2, -- she checks a spot near a noise: this many reaches
	ExtractReaches = 3, -- she SAW you hide: this many reaches
	SearchChance = 0.5, -- chance she checks an occupied hiding spot she walks up to (after a noise)
	SearchCooldownSeconds = 15, -- at least this long between two noise searches
	SearchRadius = 12, -- studs: a hiding spot this close to where she stops counts as "near"
	StandSeconds = 1.6, -- she stands right outside your spot (you see her feet) before the first reach
	GuaranteedClockMinutes = 21 * 60 + 20, -- 9:20 PM: first time a player hides after this, she comes to search once per night
	GuaranteedHideGraceSeconds = 4, -- must stay hidden this long before she locks on for the guaranteed search
}

-- POOJA LAMP ------------------------------------------------------------
Config.Lamp = {
	HoldSeconds = 4, -- hold E this long to light it
	HoldToleranceSeconds = 0.35, -- server allows this much network slack on the hold
	AlarmCooldownSeconds = 3, -- time between noise pulses for the same player
	FinalePatrolRadius = 65, -- studs from PoojaLamp: once unlocked with all items, she patrols near here
	RushSpeed = 9.5, -- studs/s when rushing to stop someone lighting the lamp
}

-- CATCHING / STRUGGLE (Ghost.luau, PlayerService.luau, Movement.luau, HUD.luau) --
Config.Catch = {
	WindupSeconds = 0.7, -- tell before a grab lands (her arm reaches, scream starts)
	WindupEscapeMargin = 1.0, -- extra studs beyond CatchDistance to break out of the wind-up
	ShoveDistance = 8, -- studs shoved back on warning grab or breaking free
	StunSeconds = 1.5, -- stun duration after a before-10-PM warning grab
	StruggleSeconds = 2.5, -- window to mash E / tap button to break free (first grab from 10 PM)
	StruggleTaps = 8, -- taps needed within StruggleSeconds to break free
	GraceSeconds = 5, -- grab grace after spawn, revive, warning grab, or breaking free
	LampStartGraceSeconds = 3, -- grab grace during the first seconds of holding the pooja lamp
}

-- PHONE TORCH (rechargeable battery) ------------------------------
Config.Phone = {
	MaxBattery = 100,
	TorchDrainPerSecond = 0.6, -- about 2 min 45 s of torch from a full battery
	RechargePerSecond = 1.5, -- while both are off
	MinBatteryToTurnOn = 3,
	LowBattery = 20,
	-- The torch is two lights: a bright core and a wide, soft spill around it, so the beam fades out
	-- at its edge instead of ending in a hard circle.
	TorchColor = Color3.fromRGB(236, 242, 255), -- a phone LED: slightly cool white
	TorchBrightness = 2.2,
	TorchRange = 45,
	TorchAngle = 40,
	TorchSpillBrightness = 0.55,
	TorchSpillRange = 24,
	TorchSpillAngle = 100,
	-- Your own view only: the light comes from the phone in your hand (studs right, up, back from the
	-- camera; -Z is forward), so things cast shadows you can see, and it follows where you look with a
	-- little lag. Keep it in front of your own body, which blocks the light; Phone.luau pulls it back
	-- from a wall you stand against.
	TorchHandOffset = Vector3.new(0.4, -0.3, -0.8),
	TorchAimSmoothing = 14, -- higher = the beam follows your look faster
	-- Close to a wall the beam dims (like a real torch) instead of turning it white.
	TorchNearDimDistance = 7, -- studs
	TorchNearDimMin = 0.4, -- brightness multiplier right up against a wall
}

-- GHOST -----------------------------------------------------------------
Config.Ghost = {
	WanderSpeed = 6,
	InvestigateSpeed = 9,
	ChaseSpeed = 12.5,
	HoverHeight = 0.8, -- floor to her model's origin (her bare feet hang 0.55 below it)
	-- Sudden head twitches (Ghost.twitchHead): her head jerks to a random angle (degrees), holds it,
	-- then eases back. Seconds between twitches; while she chases or drags someone out the gap is
	-- multiplied by HuntGapScale. On the rigged body (Props.MohiniRig) the Head bone turns, on every
	-- client (GhostPose.luau). On the older body the head is a separate mesh cut at the neck
	-- (blender/ai/mohini/prop.json): past about these angles that cut starts to show.
	Twitch = {
		MinGap = 1.5,
		MaxGap = 5,
		HuntGapScale = 0.4,
		HoldMin = 0.15,
		HoldMax = 0.7,
		MaxPitch = 14,
		MaxYaw = 22,
		MaxRoll = 20,
		ReturnSpeed = 5,
	},
	-- Her rigged body (ReplicatedStorage.Assets.Props.MohiniRig, made by blender/ai_rig.py) is
	-- posed by ClientModules/GhostPose.luau on every screen: bone poses do not replicate. Degrees and
	-- seconds. Her left arm lifts less than her right one: her saree's pallu lies on that shoulder.
	Pose = {
		MaxDistance = 150, -- studs from your camera: further away her bones are left alone
		BreathDegrees = 1.4, -- the chest rocks slowly, as if she breathes
		BreathSeconds = 4.6,
		SwayDegrees = 2.5, -- her hanging arms drift
		SwaySeconds = 6.8,
		HeadDriftDegrees = 3,
		HeadDriftSeconds = 9,
		Reach = {
			Distance = 15, -- studs: chasing someone this close, she reaches for them
			UpdateInterval = 0.2, -- server: how often the point she reaches for is sent
			EaseIn = 3, -- share of the way per second
			EaseOut = 1.6,
			Follow = 8, -- how fast her hand follows the moving point (per second)
			MaxDegrees = 100, -- largest swing of an upper arm away from hanging
			Straighten = 0.8, -- how much the elbow and wrist straighten while reaching (0..1)
			OtherArm = 0.4, -- the left arm lifts this share of the right arm's reach
			-- How far apart her hands stay, as a share of her shoulder width: 1 = the arms point
			-- the same way (parallel), 0 = both hands meet at the point (they cross on her chest).
			HandSpread = 0.9,
		},
		-- Caught: Manifest on and BrainState "Vanished". Both arms are thrown at her victim and
		-- her head drops forward, while the jumpscare camera flies at her face.
		Lunge = {
			EaseIn = 9,
			HeadPitch = -10,
		},
		-- Searching your hiding spot (BrainState "Search"): she bends over it and her head drops to look in.
		Search = {
			ChestPitch = -35, -- degrees, negative = bends forward
			HeadPitch = -25,
			EaseSpeed = 1.5, -- share of the bend per second
			-- her hand feels around your spot: it sweeps side to side and pats down (studs, per second)
			SweepSpeed = 2.4,
			SweepWidth = 1.3,
			SweepDepth = 0.7,
			PatHeight = 0.5,
			WristDegrees = 30, -- her wrist twists and claws while she searches
		},
	},
	SightRange = 38,
	TorchSightRange = 55, -- players with the torch ON are seen from further away
	CatchDistance = 4.2,
	ExtractDistance = 14, -- hiding closer than this while chased = she saw you hide
	LoseTargetSeconds = 4,
	CatchCooldownSeconds = 9, -- after catching someone she vanishes for this long
	ThinkInterval = 0.2,
	RepathInterval = 0.6,
	LightFlickerRadius = 18,
}

-- PROP MOTION (client only: the swing, fan and clock in Map.Dressing) ----
Config.PropMotion = {
	GhostNear = 8, -- studs, flat on the floor: this close, the props react fully to her
	GhostFar = 26, -- further than this, they ignore her
	Swing = {
		PeriodSeconds = 3.4, -- one full swing, there and back
		IdleDegrees = 2.5, -- the draught from the balcony
		NearDegrees = 11,
		EaseSeconds = 1.5, -- how fast the swing builds up and dies down
	},
	Fan = {
		PowerTurnsPerSecond = 3, -- full speed when the flat's power is on
		IdleTurnsPerSecond = 0.04, -- power cut: it only drifts
		NearTurnsPerSecond = 0.6, -- she is near: it turns by itself
		SpinUpSeconds = 2.5,
	},
	Clock = {
		PeriodSeconds = 1.2, -- tick ... tock
		IdleSwingDegrees = 0, -- the clock is stopped at 1:30 (story clue); above 0 = always ticking
		TickingSwingDegrees = 5, -- after the team sets it right (clock routine)
		NearSwingDegrees = 8,
		EaseSeconds = 1,
	},
}

-- STORE ROOM: things shifting behind the shelves (server, StoreShift.luau) --
Config.StoreShift = {
	MinDelay = 14, -- seconds between shifts while someone is in the store room
	MaxDelay = 28,
	MinDistance = 5, -- studs from the player's eyes: near enough to hear,
	MaxDistance = 18, -- and always behind a rack, never in the torch beam
	Offset = 0.3, -- how far a carton slides along its shelf
	SlideSeconds = 0.6,
}

-- ROUTINES: Valli's evening (server, RoutineManager.luau + one module per routine in Modules/Routines/)
-- Every night the team must finish a set of her routines before the pooja room opens. The ones
-- with Always = true (find the key, the lamp oil) are in every night; the rest are drawn at random.
Config.Routines = {
	-- how many routines a night has, by number of players (1, 2, 3, 4+); never more than exist
	PerRun = { 6, 7, 8, 9 },
	HoldToleranceSeconds = 0.35, -- server allows this much network slack on every routine hold
	GlowColor = Color3.fromRGB(255, 196, 64), -- the gold glow on her routines
	DoneDelaySeconds = 3, -- after the last routine, wait this long before "the pooja room opens"
	MaskedKolusuVolume = 0.3, -- her anklets are this loud (0-1) under the rain or near her song on the radio

	-- Boil the milk (Kitchen): light the stove, turn it off while the milk is rising.
	Milk = {
		LightHoldSeconds = 1,
		HeatSeconds = 28, -- from lighting the stove until the milk starts to rise
		RiseSeconds = 10, -- the milk is rising: turn the stove off now
		NearbyStuds = 30, -- players this close get the "rising" / "boiled over" messages
	},
	-- Count the cooker whistles (Kitchen): switch off after exactly three whistles.
	Cooker = {
		LightHoldSeconds = 1,
		FirstWhistleSeconds = 12,
		WhistleEverySeconds = 8,
		Whistles = 3,
		NearbyStuds = 34,
	},
	-- Close the windows (Bedroom, Paati's room, Bathroom): the wind reopens one left too long.
	Windows = {
		Spots = { "Bedroom", "Paati", "Bath" }, -- Map.Markers.Routine_Window_<Spot>
		HoldSeconds = 1.2,
		WindSeconds = 25, -- a shut window blows open again unless all three are shut by then
	},
	-- Wind the wall clock (Hall): set the hands to the time written in gold.
	Clock = {
		StepMinutes = 30, -- each turn of the hands moves them this far
		SetHoldSeconds = 1,
	},
	-- Fill the brass pot (Wash area -> Kitchen): carry it in both hands. No running, no phone.
	BrassPot = {
		FillSeconds = 4, -- hold E at the tap
		SpillMargin = 3, -- moving this much faster than Config.Player.CarryWalkSpeed spills it
		GraceSeconds = 1.2, -- after lifting, before the server starts checking the speed
		CheckEverySeconds = 0.25,
		SetDownHoldSeconds = 1,
	},
	-- Tune the radio (Dining): turn the dial to her station, then leave it there.
	Radio = {
		Stations = 10, -- dial positions
		LeaveHoldSeconds = 1,
		MaskStuds = 36, -- her song covers the anklets for players this close to the radio
	},
	-- Draw the kolam (Hall, inside the front door): join the dots in the order shown.
	Kolam = {
		Dots = 5, -- how many dots the line joins
		Spacing = 2, -- studs between the 3x3 dots
		HoldSeconds = 0.8, -- kneel and draw to the next dot
		PromptDistance = 4.5, -- from the standing character's middle (3 studs up) to the dot on the floor
	},
	-- Bring in the washing (Balcony): five clothes on the line under the sunshade; the wind will
	-- turn and blow the storm's rain in on them.
	Washing = {
		ClothSwayDegrees = 7,
		ClothSwayHz = 0.52,
		ClothViewDistance = 55,
		ThunderAfterMin = 25, -- seconds after the serial ends
		ThunderAfterMax = 60,
		RainAfterThunder = 50, -- the thunder warns this long before the downpour
		RainLastsSeconds = 150, -- the downpour covers her anklets while it lasts
		SoakedHoldSeconds = 2.5, -- a soaked cloth must be wrung out first
	},
	-- Garland the photo (Balcony -> Paati's room): pick jasmine, string it to a steady beat, hang it.
	Garland = {
		PickHoldSeconds = 2,
		Flowers = 6, -- taps to string the garland
		MinGapSeconds = 0.45, -- faster than this between taps: the thread knots
		MaxGapSeconds = 1.8, -- slower: the garland is started again
		HangHoldSeconds = 2,
	},
	-- Fix the picture (Hall TV): the picture tears and lights stutter until
	-- someone holds the tracking knob.
	TVPicture = {
		LightStutterSeconds = 0.55,
		LightStutterInterval = 2.4,
		TearAfterMin = 20, -- seconds after the serial ends
		TearAfterMax = 60,
		HoldSeconds = 6,
	},
}

-- FUSE BOARD: fit fuse wire in the store room, one wing gets its lights back (Routines/Fuse.luau)
-- One of the random routines. Each night one wing is picked at random.
Config.Fuse = {
	HoldSeconds = 3, -- hold E this long to fit the wire
	HoldToleranceSeconds = 0.35, -- server allows this much network slack on the hold
	Wings = {
		-- Lights = the Map.Lights tube lights that come back on. Fan = the bedroom ceiling fan runs too.
		Bedrooms = {
			Label = "the bedroom, Paati's room, the bathroom and the passage",
			Lights = { "Light_Bedroom", "Light_Paati", "Light_Bath", "Light_Passage" },
			Fan = true,
		},
		Hall = {
			Label = "the hall, the dining room and the pooja room",
			Lights = { "Light_Hall1", "Light_Hall2", "Light_Dining", "Light_Pooja" },
		},
		Kitchen = {
			Label = "the kitchen, the wash area and the study",
			Lights = { "Light_Kitchen", "Light_Utility", "Light_Study" },
		},
	},
}

-- NOISE (how far away the ghost hears things, in studs) ------------------
Config.Noise = {
	SprintSpeedThreshold = 13, -- moving faster than this = running
	Sprint = 45,
	Door = 30,
	Pickup = 16,
	Lamp = 140, -- lighting the lamp is LOUD (whole flat): she is forced to come
	Knock = 35,
	Fuse = 40, -- the fuse clicks in and the main switch clunks
	Stove = 14, -- the stove knob clicks and the gas catches
	MilkBoilOver = 55, -- milk hissing over the stove: she will come
	CookerWhistle = 34, -- every whistle
	Window = 22, -- a window shut by hand
	WindowBang = 32, -- the wind throwing a window open
	ClockTurn = 10, -- the hands creak round
	ClockChime = 45, -- a wrong time: the clock strikes
	PotFill = 12, -- the tap running into the brass pot
	PotSpill = 30, -- a brass pot dropped, water everywhere
	RadioTurn = 10, -- the dial clicks, static
	RadioBurst = 42, -- a wrong station: a loud burst of static
	IntercomBuzz = 45, -- every buzz
	KnobTurn = 8, -- the TV's tracking knob
	-- walls muffle sound (Noise.luau): each wall between a noise and her cuts its radius to this share,
	-- and behind more than MaxWalls walls she does not hear it at all. An open door is no wall.
	WallFactor = 0.45,
	MaxWalls = 3,
}

-- ADMIN PANEL (server Admin.luau, client AdminPanel.luau) ---------------
Config.Admin = {
	UserIds = {}, -- Roblox user ids allowed in live servers
	AllowInStudio = true,
}

-- NIGHT PHASES (3-phase escalation tied to 10:00 PM and 11:00 PM) --------
Config.Phases = {
	{
		Name = "Dread", -- 9:09 PM - 10:00 PM
		StartMinutes = 0,
		WanderSpeed = 5.5,
		InvestigateSpeed = 8.5,
		ChaseSpeed = 11.5,
		SightRange = 36,
		TorchSightRange = 52,
		HearingScale = 0.9,
		SearchChance = 0.4,
		WorldScareMinGap = 48,
		WorldScareMaxGap = 75,
		PhantomMinSeconds = 60,
		PhantomMaxSeconds = 95,
		FlickerChance = 0.15,
		CorridorFlickerMin = 5,
		CorridorFlickerMax = 14,
		FlatFlickerInterval = 0,
	},
	{
		Name = "Pressure", -- 10:00 PM - 11:00 PM
		StartMinutes = 22 * 60,
		WanderSpeed = 6.5,
		InvestigateSpeed = 9.5,
		ChaseSpeed = 12.5,
		SightRange = 40,
		TorchSightRange = 56,
		HearingScale = 1.05,
		SearchChance = 0.55,
		WorldScareMinGap = 35,
		WorldScareMaxGap = 58,
		PhantomMinSeconds = 45,
		PhantomMaxSeconds = 75,
		FlickerChance = 0.28,
		CorridorFlickerMin = 3,
		CorridorFlickerMax = 9,
		FlatFlickerInterval = 22,
	},
	{
		Name = "Panic", -- 11:00 PM - 12:00 AM
		StartMinutes = 23 * 60,
		WanderSpeed = 7.5,
		InvestigateSpeed = 10.5,
		ChaseSpeed = 13.5,
		SightRange = 44,
		TorchSightRange = 60,
		HearingScale = 1.25,
		SearchChance = 0.75,
		WorldScareMinGap = 25,
		WorldScareMaxGap = 45,
		PhantomMinSeconds = 32,
		PhantomMaxSeconds = 55,
		FlickerChance = 0.45,
		CorridorFlickerMin = 2,
		CorridorFlickerMax = 6,
		FlatFlickerInterval = 12,
	},
}

-- World scares (ServerScriptService/Modules/Scares): small creepy things around the flat during the night.
-- They never hurt anyone. Per-player director deck ensures each kind hits every player once, then repeats.
Config.WorldScares = {
	Enabled = true,
	FirstAfterSeconds = 45, -- first player's scare comes this long after the TV serial ends
	PlayerStaggerSeconds = 8, -- per-player stagger at start so 4-player lobbies spread out naturally
	GlobalMinGap = 8, -- minimum seconds between world scares across different players
	MinGap = 45, -- fallback seconds between scares (phase values in Config.Phases override these)
	MaxGap = 80,
	RetrySeconds = 8, -- she was busy, or nothing could happen: try again this soon
	AjarLeadSeconds = 3.5, -- seconds after cracking a nearby closed door open before Door/Peek triggers
	Deck = { "Door", "Whisper", "Anklets", "Footprints", "Peek", "Mirror" }, -- guaranteed once per player per night
	-- how often each kind is picked in the repeat pool (0 = never). The same kind never happens twice in a row.
	Weights = { Door = 3, Footprints = 3, Anklets = 2, Mirror = 2, Whisper = 2, Peek = 3 },
	Door = {
		MinDistance = 6, -- an OPEN door this far from you (studs) slowly creaks shut
		MaxDistance = 25,
		KeepClear = 4, -- never a door someone is standing in
		CloseSeconds = 3.5, -- how slowly it swings shut
	},
	Footprints = {
		Steps = 8, -- wet footprints walking up to you
		MinSteps = 4, -- no room for this many? pick another scare
		Stride = 1.15, -- studs between prints
		Gap = 0.28, -- left / right foot apart
		StopShort = 1.3, -- the last print is this far from you
		StepSeconds = 0.4,
		HoldSeconds = 6, -- they stay this long, then dry away
		FadeSeconds = 9,
		Width = 0.42,
		Length = 0.95,
		Color = Color3.fromRGB(28, 30, 34),
		Transparency = 0.06,
		Reflectance = 0.13,
		TrailIndoorStuds = 5,
		TrailHoldSeconds = 16,
	},
	Anklets = {
		MinDistance = 8, -- her anklets jingle past this far from you (often in the next room)
		MaxDistance = 14,
		Travel = 10, -- studs they move
		Seconds = 4,
		Volume = 0.8,
	},
	Mirror = {
		MaxDistance = 25, -- only a mirror this close to you is picked
		SeeDistance = 14, -- she shows when you look into it from this close
		LookDot = 0.85, -- how straight at it you must look (1 = dead centre)
		WaitSeconds = 25, -- you never looked: nothing happens
		Delay = 0.35, -- you look a moment before she is there
		ShowSeconds = 0.9,
		StartDistance = 3.2, -- she leans in toward the glass while she shows
		EndDistance = 2.4,
		FaceScale = 1.15, -- bigger = her face fills more of the glass
		Transparency = 0.12,
		Volume = 0.7,
	},
	Whisper = {
		Volume = 1,
	},
	Peek = {
		-- walking toward an open doorway, she leans out from behind the wall beside it and looks at you
		WaitSeconds = 30, -- waits this long for you to walk toward an open doorway, else nothing happens
		MinDistance = 7, -- studs from you to the doorway
		MaxDistance = 22,
		MinDot = 0.6, -- the doorway must be in front of you
		BehindWall = 1.4, -- her middle is this far past the edge of the door frame (so her body is hidden)
		Depth = 1.1, -- and this far behind the wall
		BodyHalfWidth = 1.1, -- her body is about this wide each side of her middle (to check the wall hides it)
		HipHeight = 3.4, -- she bends sideways at her hips (this high above her model's origin)...
		LeanDegrees = 40, -- ...this far, to bring her head and a shoulder past the frame
		HeadTiltDegrees = 14, -- her head tilts further, the way a curious face peeks
		LeanInSeconds = 1.6, -- she leans out slowly...
		PullBackSeconds = 0.18, -- ...and snaps back fast
		LookDot = 0.97, -- look straight at her...
		LookSeconds = 0.5, -- ...for this long and she pulls back
		VanishDistance = 4.5, -- or come this close to the doorway
		HoldSeconds = 3.5, -- or she pulls back after watching you this long
		Hover = 0.8, -- like the real ghost: her model floats this high (Config.Ghost.HoverHeight)
		LightBrightness = 0.9, -- a faint cold light on her face, so she is just visible in the dark
		LightRange = 7,
	},
	-- Every hidden story scare first gives you a REASON to look: a sound where she will be (the sofa's anklets,
	-- a wet step in the doorway, a knock inside the beero). Look and she shows. Don't, and the sound comes again,
	-- closer. Still not: you flinch toward it (a gasp, a quick startled turn of the head). No story scare is missed.
	Attention = {
		FirstWait = 2.6, -- seconds after the first sound to look on your own
		SecondWait = 2.0, -- after the second, closer sound
		LookDot = 0.82, -- this straight = you are looking at it
		TurnSeconds = 0.32, -- the startled head turn
		GaspVolume = 0.55,
		SofaLead = 0.6, -- after the TV cuts to static, a breath of silence before the sofa sound
		SofaCue = "KolusuSettle", SofaVolumes = { 0.4, 0.7 },
		PeekCues = { "StepWet1", "KolusuSettle" }, PeekVolumes = { 0.7, 0.65 }, -- she came back soaked
		MirrorCues = { "DoorCreak", "WindowBang" }, MirrorVolumes = { 0.6, 0.45 }, -- something inside the beero
	},
	-- mirror glass parts in the map (see-through ones are skipped)
	MirrorNames = { "Mirror", "SilveredGlass", "ExposedGlass", "SteelBeero_Mirror", "DressingTable_Mirror" },
}

-- GUIDED NIGHT 1 STORY (RoutineManager, Scares, Ghost, GameManager, TV, TVDisplay)
-- One clear path after the 9:00 PM TV broadcast: chores unlock one at a time in StepOrder,
-- each with its own scripted experience and a clue pointing to the next step.
-- Early steps (until HuntAfterStep completes): she only stalks and appears, never hunting.
Config.Story = {
	Guided = true,
	ChannelName = "Nizhal TV",
	ChannelTag = "NIZHAL",
	SerialName = "Pudhu Veedu",
	StepOrder = { "Key", "Milk", "Clock", "Kolam", "TVPicture", "Washing", "Garland", "Fuse", "Oil" },
	CoreSteps = { "Key", "Milk", "Clock", "Kolam", "Washing", "Oil" }, -- 6 chores for solo
	ExtraSteps = { "Garland", "TVPicture", "Fuse" }, -- added in StepOrder for 2, 3, 4+ players
	HuntAfterStep = "Clock", -- she starts hunting after the clock door slams
	StepAdvanceDelaySeconds = 1.6,
	GapScareChance = 0.2, -- at most one physical scare after a step beat, before the next objective
	TVViewDistance = 5.2,
	TVPlayerSpacing = 2.2,
	SofaOffset = 3.4,
	SofaFallbackDistance = 11.5,
	BeatOrder = { "Arrival", "TV", "Key", "Milk", "Clock", "Kolam", "Washing", "Oil", "Lamp" },
	Beats = {
		Arrival = { Seconds = 1.5, Radius = 24, Cue = "KolusuSettle", Volume = 0.45 },
		TV = { Seconds = 8, Cue = "TVStatic", FlickerRadius = 28, LightBrightness = 0.8, LightRange = 12 },
		Key = { Seconds = 2, Cue = "Whisper", Word = "Mine.", Voice = "2", VoiceVolume = 0.40, VoicePitch = -2, VoiceSpeed = 0.86, BreathLead = 0.25 },
		Milk = { Seconds = 4, DelaySeconds = 12, Cue = "KolusuSettle", WalkSeconds = 3.4, Far = 11, Close = 2.2, Speed = 0.85, Volume = 0.7 },
		Clock = { Seconds = 1.5, Cue = "WindowBang", Doors = { "Door_Bedroom", "Door_Front", "Door_Kitchen" },
			LeadSeconds = 0.75, SlamSeconds = 0.18, Volume = 0.9 },
		Kolam = { Seconds = 2, Cue = "StepWet1", HoldSeconds = 16, Volume = 0.65, FloorOffset = 0.04, FlickerRadius = 16 },
		Washing = { Seconds = 22, Cue = "StepWet1", Doors = { "Door_Balcony", "Door_StoreBalcony" }, OpenSeconds = 0.6, AjarDegrees = 60, FlickerRadius = 19,
			MinDistance = 4.8, MaxDistance = 28, FallbackVolume = 0.66, FallbackSeconds = 1.2 },
		Oil = { Seconds = 25, Cue = "Whisper", Mirror = "SteelBeero_Mirror", MapFallbackMirror = "Mirror",
			SeeDistance = 24, MirrorCueVolume = 0.28, FlickerRadius = 20, FallbackDistance = 3.5, FallbackVolume = 0.72, FallbackSeconds = 1.4 },
		Lamp = { Seconds = 5, Cue = "Kolusu", WalkSeconds = 3.0, Far = 13, Close = 2, Speed = 1.5, Volume = 0.95,
			Doors = { "Door_Paati", "Door_Study", "Door_Utility" }, LeadSeconds = 0.85, SlamSeconds = 0.22, FlickerRadius = 32 },
	},
	CoopCueVolume = 0.32,
	CoopNearStuds = 28, -- teammates within this distance share the beat; farther players get a distant cue
	SofaLookDot = 0.94, -- how straight you must look at her behind the sofa to make her vanish
	SofaLookHoldSeconds = 0.3,
	SofaLookRange = 26,
	SofaLookHeight = 3.3,
	ClockTargetMinutes = 8 * 60 + 30, -- 8:30: her time (Guided Night 1)
	TVTearDelayMin = 2, -- seconds after TVPicture step opens before the screen tears
	TVTearDelayMax = 4,
	WashingThunderDelay = 1.5, -- seconds after Washing step opens before thunder warns of rain
	WashingRainAfterThunder = 22, -- seconds after thunder before the balcony downpour hits
	StepHints = {
		Key = "Search the kitchen fridge.",
		Milk = "Light the kitchen stove.",
		Clock = "Set the hall clock. Check the wall beside it.",
		Kolam = "Draw the kolam by the front door. Follow the gold numbers.",
		TVPicture = "Return to the hall. Watch for the CRT picture to tear.",
		Washing = "Bring in the balcony washing.",
		Garland = "Pick jasmine on the balcony and garland Paati's photo in her bedroom.",
		Fuse = "A fuse is blown in the store room — find fuse wire and restore a wing's lights.",
		Oil = "One last thing before the pooja room: find Paati's lamp oil (ennai).",
		AfterChores_NeedMatches = "Shine your torch on the hall wall for the matchbox.",
		AfterChores_ReadyLamp = "Key, oil, and matches ready! Light the kuthu vilakku in the pooja room before 12:00 AM.",
	},
}

-- Hunt rhythm (owner decision 2026-12-06). From the clock step on, every step goes:
-- do the chore -> its scare plays (she keeps away) -> "she's coming" -> hide -> she searches and leaves -> next step.
-- Explorer: ReplicatedStorage -> Shared -> Config -> HuntRhythm.
Config.HuntRhythm = {
	Enabled = true,
	WarnSeconds = 6, -- anklets running, lights flicker, a door creaks: time to get under the cot
	HuntMinSeconds = 25, -- she stays at least this long (unless she is still busy, then she finishes first)
	HuntMaxSeconds = 40, -- then she leaves as soon as she is not chasing, searching or grabbing
	BusyExtraSeconds = 20, -- the longest she may stay past HuntMaxSeconds to finish a search or struggle
	FreeHuntFromPhase = 2, -- from Config.Phases[2] (10:00 PM) she also hunts during chores (never during a scare)
	FirstHideText = "She's coming. Hide! Under the cot in the bedroom.",
	HideText = "She's coming. Hide!",
	HighlightPart = "Cot", -- Map.Interact part that glows through walls the first time
	HighlightSeconds = 14,
	HighlightColor = Color3.fromRGB(255, 196, 120),
	WarnCue = "Kolusu",
	WarnVolume = 0.9,
	CreakCue = "DoorCreak",
	CreakVolume = 0.8,
	FlickerRadius = 60,
	-- She is in every room now: after the clock, entering rooms during a chore she may peek from a doorway ahead.
	RoomPeekChance = 0.7, -- per chore, per player
	RoomPeekDelaySeconds = { 5, 12 }, -- after the chore starts, she starts watching the doorways
}

-- The film timeline is normalized to Seconds, using the chores selected for this round.
Config.TVFilm = {
	Enabled = true,
	Seconds = 38,
	TuneSeconds = 1,
	SlideBreakSeconds = 0.35,
	FramesPerSecond = 24,
	MaxParts = 180, -- includes the miniature actor and up to two Studio props
	ViewDistance = 38,
	FieldOfView = 39,
	PushEnabled = true,
	PushSeconds = 2,
	PushStuds = 0.45,
	PullSeconds = 0.8,
	SkipKey = Enum.KeyCode.Space,
	Scanlines = 52,
	GrainOpacity = 0.15,
	VignetteOpacity = 0.48,
	Flicker = 0.06,
	Roll = 0.009,
	ShotWeights = {
		Key = 3, Milk = 5, Clock = 4, Kolam = 3, TVPicture = 2,
		Washing = 5, Garland = 2, Fuse = 2, Oil = 2, Matchbox = 2, PoojaLamp = 4, Sofa = 7,
	},
}

Config.TVFallbackSlides = {
	string.upper(Config.Story.ChannelName) .. "\n\n" .. string.upper(Config.Story.SerialName) .. "\n9:00 PM — FLAT 404",
	"Unplugged at the wall.\nYet the screen remembers\nwhat happened at 1:30 AM.",
	"Follow her wet footprints.\n403 never opened.\nPaati left a lamp for us.",
	"SHE IS BEHIND THE SOFA.\n\nTURN AROUND.",
}

-- SCREEN LOOK (ClientModules/PromptUI: our own prompt boxes instead of Roblox's default)
Config.UI = {
	CustomPrompts = true, -- false = Roblox's default prompt boxes
	PromptOutline = true, -- thin white outline on the thing whose prompt is showing
	OutlineTransparency = 0.3,
	OutlineMaxStuds = 24, -- bigger things (walls, whole rooms) get no outline
}

-- LAMP FINALE + MORNING REPORT (Modules/LampFinale, NightReport, LampBest; ClientModules/LampFinale, LampRing, LampFilm, MorningReport, FinaleUI)
Config.LampFinale = {
	Enabled = true, -- false = the teammate's own 4 s hold (Config.Lamp.HoldSeconds) lights the lamp; the report still runs
	ReportEnabled = true, -- false = no report, film or card
	PromptHoldSeconds = 3600, -- set at runtime on GameManager's lamp prompt so its own Triggered never wins by itself
	ActionText = "Hold with your family", -- prompt text when the lamp is ready ("Light the lamp" otherwise)
	TeamSeconds = 6, -- fill time when every standing player holds
	SoloSeconds = 16, -- the slowest fill: one hand among many (fill = clamp(Team*need/hands, Team, Solo))
	AloneSeconds = 8, -- fill time when need == 1 (solo server or last one standing)
	DrainPerSecond = 0.05, -- the ring empties this fast when nobody holds
	HandReach = 8.5, -- studs from PoojaLamp for a hand to count (prompt range is 7)
	CheckSeconds = 0.5, -- server re-check tick, runs only while the finale is live
	GraceSeconds = 1.5, -- LampGraceUntil = now + this for counted hands, each tick
	HintCooldownSeconds = 4, -- per-player "not ready" hints sent on a grip
	CreditMinSeconds = 1, -- seconds of counted holding to be named
	ParkAfterSeconds = 2, -- park her at the pooja door at most this long after the first hand
	ParkRadius = 12, -- or sooner once she is this close to the park spot (or inside the pooja room)
	ParkStudsFromDoor = 3, -- park spot: this far outside Door_Pooja, on the side away from Floor_Pooja
	ReleaseAfterSeconds = 2.5, -- nobody holding this long: she is released and rushes the lamp
	DoorAutoClose = true, -- while she is parked, an open pooja door swings shut once the doorway is clear
	DoorClearStuds = 4, -- no character root this close (flat) to the doorway
	DoorBurstSeconds = 1.0, -- after the flame catches, the pooja door swings open
	HammerSlowSeconds = 1.6, -- bang interval at 0%
	HammerFastSeconds = 0.8, -- bang interval near HammerStopAt
	HammerStopAt = 0.9, -- she goes silent from this progress
	HammerVolume = 0.9, -- WindowBang base volume
	RattleDegrees = 2.5, -- inward door shudder per bang (closed door only)
	DarkFrom = 0.15, DarkTo = 0.85, -- progress marks spread over the lit lamps, farthest first
	DarkMaxLamps = 8, -- at most this many lit lamps (the nearest to the lamp) take part
	DarkFlickerSeconds = 0.7, -- FlickerUntil before a lamp goes dark
	FillLightning = true, -- one 'Near' strike on every client when she is first parked
	DimBrightness = -0.08, DimSaturation = -0.3, -- client grade at a full ring
	EmberMaxBrightness = 1.4, -- client-local wick glow at a full ring (steady, no flicker)
	FilmEnabled = true,
	FilmSkipAfterSeconds = 1.0,
	FilmLiveWindowSeconds = 3, -- the film plays only if LampLitAt is this fresh
	LightWaveStepSeconds = 0.25,
	LossCardDelaySeconds = 2.5, -- the HUD's MIDNIGHT / SHE TOOK EVERYONE shows first
	LobbyConfirmSeconds = 3,
	RingDisplayOrder = 30, CardDisplayOrder = 45, FilmDisplayOrder = 58,
	UIMinScale = 0.85, UIMaxScale = 1.3,
	UIMinScaleShort = 0.72, ShortScreenHeight = 430, -- landscape phones: smaller card text, more rows on screen
	BestStoreName = "Flat404LampBest", -- key "u_"..UserId, value {v=1, c=minutes, t=os.time()}; "_Studio" is appended in Studio
}

return Config
