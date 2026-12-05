-- Server AND client both read this file, so keep it plain data only.

local Config = {}

-- SOUND IDS -------------------------------------------------------------
-- Upload the files in assets/audio/ to Roblox (see GUIDE.md, step 4) and
-- paste each id here as "rbxassetid://123456789".
-- Empty string = that sound is silently skipped, the game still works.
Config.Sounds = {
	Kolusu = "", -- anklet jingle that follows the ghost (looped)
	TVStatic = "", -- cursed TV static (looped)
	TVOn = "", -- TV switching itself on
	Heartbeat = "", -- plays when the ghost is close (looped, client only)
	Jumpscare = "", -- when the ghost catches you
	DoorCreak = "", -- doors opening / closing
	Ambient = "", -- background drone (looped, client only)
	LampLight = "", -- lighting the pooja lamp
	Pickup = "", -- picking up an item
	Whisper = "", -- random whispers near the ghost
	Banish = "", -- ghost banished (win)
	PhoneCamera = "", -- raising the phone camera
	TapeRewind = "", -- clocks ticking backwards: a hunt starts in 5 seconds
	Gasp = "", -- you ran out of breath in a hiding spot
	HandReach = "", -- her hand reaching into your hiding spot
	MilkPour = "", -- pouring milk inside the tape (looped)
	IntercomBuzz = "", -- the intercom by the front door
	TapeInsert = "", -- VHS title card at the start of a tape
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

-- CARRYING (the oil tin needs both hands) ---------------------------------------
Config.Carry = {
	WalkSpeed = 7, -- no running, no phone, no torch while carrying
}

-- INTERCOM by the front door ----------------------------------------------------
Config.Intercom = {
	FirstAfterSeconds = 45,
	MinGapSeconds = 80,
	MaxGapSeconds = 140,
	AnswerWindowSeconds = 12,
	AnswerHoldSeconds = 1.5,
	BuzzNoise = 35, -- she is drawn to the buzz
	TrapChance = { 0, 0.35, 0.5 }, -- per tape: chance his advice sends you to HER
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

-- PLAYER ----------------------------------------------------------------
Config.Player = {
	WalkSpeed = 10,
	SprintSpeed = 17,
	CameraWalkSpeed = 7, -- speed while holding the phone camera up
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
	TorchDrainPerSecond = 2.2, -- ~45 s of torch
	CameraDrainPerSecond = 4.5, -- camera drains faster
	RechargePerSecond = 1.5, -- while both are off
	MinBatteryToTurnOn = 3,
	LowBattery = 20,
	TorchBrightness = 2.4,
	TorchRange = 42,
	TorchAngle = 55,
	CameraFOV = 52,
}

-- GHOST -----------------------------------------------------------------
Config.Ghost = {
	WanderSpeed = 6,
	InvestigateSpeed = 9,
	ChaseSpeed = 12.5,
	HoverHeight = 0.6, -- gap between floor and the hem of her saree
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
		NearSwingDegrees = 8,
		EaseSeconds = 1,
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
}

return Config
