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
	PhoneCamera = "rbxassetid://128649160637091", -- raising the phone camera
	StoveClick = "rbxassetid://86265056460214", -- the gas stove's knob clicks and the flame catches (routines: milk, cooker)
	MilkBoilOver = "rbxassetid://138002509289356", -- milk foaming over onto the hot stove, a loud hiss
	CookerWhistle = "rbxassetid://73281754454155", -- a pressure cooker whistle
	WindowBang = "rbxassetid://122722668758257", -- a wooden window banging open or shut
	ClockChime = "rbxassetid://82060744055653", -- the pendulum clock striking (a wrong time on the clock routine)
	TapWater = "rbxassetid://116762506785742", -- water running from the wash area tap into the brass pot
	Splash = "rbxassetid://119994669396537", -- a brass pot of water spilling on the floor
	BooksFall = "rbxassetid://129560417703721", -- a pile of notebooks toppling off the study desk
	RadioStatic = "rbxassetid://102275371673679", -- an old valve radio between stations (also the loud burst on a wrong station)
	RadioSong = "rbxassetid://136802398268885", -- her song on the radio (looped; an old film-song style tune, original)
	Thunder = "rbxassetid://75146351969614", -- a long roll of thunder (the washing routine: rain is coming)
	Rain = "rbxassetid://123280008756933", -- heavy rain on the balcony (looped)
	IntercomBuzz = "rbxassetid://108350858525995", -- the flat's old intercom buzzer
	KnobTurn = "rbxassetid://75965062413682", -- a stiff knob clicked round (the TV's tracking knob, the radio dial)
	TapeRewind = "", -- clocks ticking backwards: a hunt starts in 5 seconds
	Gasp = "", -- you ran out of breath in a hiding spot
	HandReach = "", -- her hand reaching into your hiding spot
	MilkPour = "", -- pouring milk inside the tape (looped)
	TapeInsert = "", -- VHS title card at the start of a tape
}

Config.Audio = {
	-- Each client keeps sounds up to this long loaded all game, so they start without the
	-- ~0.5 s loading gap (SoundUtil.preloadAll). Longer ones (the ambient drone, rain, the
	-- radio song) are loops where that gap does not matter.
	KeepLoadedMaxSeconds = 6,
}

-- TAPES (a "tape" is one night of the story) -------------------------------
Config.Tape = {
	Number = 1, -- which tape is playing. Set to 2 to test Tape 2 rules (intercom traps)
	Names = { "HER EVENING", "THE NEIGHBOURS", "LAST TAPE" },
	CardSeconds = 4, -- how long the VHS title card stays up
}

-- HUNTS: the tape skips, she appears to everyone and chases one player ------
Config.Hunt = {
	WarningSeconds = 5, -- clocks tick backwards for this long before a hunt
	FirstAfterSeconds = 80, -- first hunt this long after she wakes
	MinGapSeconds = 70, -- time between hunts (random between min and max)
	MaxGapSeconds = 110,
	GapPerExtraPlayer = -8, -- each extra player makes hunts this much more often
	DurationSeconds = 28,
	Speed = 13,
	RestSeconds = 20, -- "off air" after a hunt: a breather for the team
}

-- STARE: holding the phone camera on her face makes her notice you ---------
Config.Stare = {
	Seconds = 3,
	MaxDistance = 45,
	ConeDegrees = 12, -- how close to the middle of your screen she must be
	CooldownSeconds = 10,
}

-- HOLD BREATH: when she searches your hiding spot ------------------------------
Config.Breath = {
	MaxSeconds = 5, -- how long you can hold your breath
	RecoverPerSecond = 2, -- breath back per second while you breathe
	ReachSeconds = 3, -- her hand stays in this long
	GapSeconds = 1.3, -- pause between reaches: breathe now!
	ReactSeconds = 0.6, -- time to start holding after her hand comes in
	Reaches = 2, -- normal search
	ExtractReaches = 3, -- she SAW you hide
	SearchChance = 0.5, -- chance she checks an occupied hiding spot near a noise
}

-- TAKEN: caught players go into the tape and pour her milk -------------------
Config.Taken = {
	RewindHoldSeconds = 5, -- hold at the Hall TV to bring a friend back
	RewindFastSeconds = 2, -- ...if they finished their chore in the tape
	RewindNoise = 60, -- rewinding is LOUD
	CupsNeeded = 3, -- full tumblers to finish the chore
	PourPerSecond = 38, -- % of a tumbler per second while pouring
	LineMin = 82, -- stop pouring between these two marks
	LineMax = 98,
	ValliStartDistance = 10, -- studs behind you when you arrive
	ValliTouchDistance = 2.2,
	ValliCreepPerSecond = 0.28,
	SpillStep = 2.5, -- a spill brings her this much closer
	GraceSeconds = 3, -- after a rewind, she can't take you again for this long
}

-- INTERCOM (Routines/Intercom.luau has the timing; this is what the voice says) --
Config.Intercom = {
	TrapChance = { 0, 0.35, 0.5 }, -- per tape: chance his advice sends you to HER room instead of away
}

-- NO LOOK BACK (for the Tape 3 run; turned on by GameState "RunDir") ----------
Config.NoLookBack = {
	MaxAngleDegrees = 100, -- looking further back than this = looking back
	GraceSeconds = 0.35,
	TakeSeconds = 1.5, -- keep looking back this long and she takes you
}

-- NIGHT CLOCK -----------------------------------------------------------
Config.Night = {
	StartMinutes = 20 * 60 + 45, -- 8:45 PM
	TVMinutes = 21 * 60, -- 9:00 PM: the cursed serial starts
	EndMinutes = 24 * 60, -- 12:00 AM: deadline to light the lamp
	SecondsPerGameMinute = 4, -- 9 PM -> midnight = 180 min * 4 s = 12 real minutes
	IntermissionSeconds = 12,
	EndScreenSeconds = 14,
	SlideSeconds = 3.3, -- how long each TV serial slide stays on screen
}

-- SCARES ----------------------------------------------------------------
Config.Scares = {
	MinPhantomSeconds = 32, -- minimum wait between random phantom scares
	MaxPhantomSeconds = 55, -- maximum wait between random phantom scares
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
	-- the ground floor (Map.Lobby): Lighting and the lights Lobby.luau adds there
	Ambient = Color3.fromRGB(78, 80, 94),
	OutdoorAmbient = Color3.fromRGB(80, 84, 104),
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

-- PLAYER ----------------------------------------------------------------
Config.Player = {
	WalkSpeed = 10,
	SprintSpeed = 17,
	CameraWalkSpeed = 7, -- speed while holding the phone camera up
	CarryWalkSpeed = 6, -- speed while carrying something in both hands (the brass pot); no running
	StaminaSeconds = 5, -- how long you can sprint from full
	StaminaRegenPerSecond = 0.6, -- fraction of seconds regained per second
	ReviveHoldSeconds = 3,
	ReviveHoldToleranceSeconds = 0.35, -- server allows this much network slack on the hold
}

-- POOJA LAMP ------------------------------------------------------------
Config.Lamp = {
	HoldSeconds = 4, -- hold E this long to light it
	HoldToleranceSeconds = 0.35, -- server allows this much network slack on the hold
	AlarmCooldownSeconds = 3, -- "she can hear it" warning + noise at most this often per player
}

-- PHONE (torch + camera share one battery) ------------------------------
Config.Phone = {
	MaxBattery = 100,
	TorchDrainPerSecond = 0.6, -- about 2 min 45 s of torch from a full battery
	CameraDrainPerSecond = 4.5, -- camera drains faster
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
	-- Close to a wall the beam dims (like a phone camera's exposure) instead of turning it white.
	TorchNearDimDistance = 7, -- studs
	TorchNearDimMin = 0.4, -- brightness multiplier right up against a wall
	CameraFOV = 52,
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
	PerRun = { 5, 6, 7, 8 },
	HoldToleranceSeconds = 0.35, -- server allows this much network slack on every routine hold
	GlowColor = Color3.fromRGB(255, 196, 64), -- the camera-only gold glow on her routines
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
	-- Wind the wall clock (Hall): set the hands to the time written in gold (camera only).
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
	-- Stack the homework (Study): four notebooks, in the order written in gold (camera only).
	Homework = {
		Subjects = { "TAMIL", "MATHS", "ENGLISH", "SCIENCE" },
	},
	-- Tune the radio (Dining): turn the dial to her station, then leave it there.
	Radio = {
		Stations = 10, -- dial positions
		LeaveHoldSeconds = 1,
		MaskStuds = 36, -- her song covers the anklets for players this close to the radio
	},
	-- Draw the kolam (Hall, inside the front door): join the dots in the order shown (camera only).
	Kolam = {
		Dots = 5, -- how many dots the line joins
		Spacing = 2, -- studs between the 3x3 dots
		HoldSeconds = 0.8, -- kneel and draw to the next dot
		PromptDistance = 4.5, -- from the standing character's middle (3 studs up) to the dot on the floor
	},
	-- Bring in the washing (Balcony): five clothes on the line, rain is coming.
	Washing = {
		ThunderAfterMin = 25, -- seconds after the serial ends
		ThunderAfterMax = 60,
		RainAfterThunder = 50, -- the thunder warns this long before the rain
		RainLastsSeconds = 150, -- the rain covers her anklets while it lasts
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
	-- Answer the intercom (Hall, front door): be there when it buzzes, hold the button.
	Intercom = {
		FirstBuzzMin = 35, -- seconds after the serial ends
		FirstBuzzMax = 100,
		BuzzSeconds = 20, -- how long it keeps buzzing
		NoiseEverySeconds = 2, -- she hears every buzz
		AnswerHoldSeconds = 8,
		RebuzzMin = 45, -- missed: it buzzes again after this long
		RebuzzMax = 75,
	},
	-- Fix the picture (Hall TV): the picture tears, and the phone camera shows only static until
	-- someone holds the tracking knob.
	TVPicture = {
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
	Lamp = 70, -- lighting the lamp is LOUD: she will come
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
	BooksFall = 30, -- the homework pile topples
	RadioTurn = 10, -- the dial clicks, static
	RadioBurst = 42, -- a wrong station: a loud burst of static
	IntercomBuzz = 45, -- every buzz
	KnobTurn = 8, -- the TV's tracking knob
}

return Config
