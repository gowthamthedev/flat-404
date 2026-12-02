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
}

-- NIGHT CLOCK -----------------------------------------------------------
Config.Night = {
	StartMinutes = 20 * 60 + 45, -- 8:45 PM
	TVMinutes = 21 * 60, -- 9:00 PM: the cursed serial starts
	EndMinutes = 24 * 60, -- 12:00 AM: deadline to light the lamp
	SecondsPerGameMinute = 4, -- 9 PM -> midnight = 180 min * 4 s = 12 real minutes
	IntermissionSeconds = 12,
	EndScreenSeconds = 14,
	SlideSeconds = 3.6, -- how long each TV serial slide stays on screen
}

-- PLAYER ----------------------------------------------------------------
Config.Player = {
	WalkSpeed = 10,
	SprintSpeed = 17,
	CameraWalkSpeed = 7, -- speed while holding the phone camera up
	StaminaSeconds = 5, -- how long you can sprint from full
	StaminaRegenPerSecond = 0.6, -- fraction of seconds regained per second
	ReviveHoldSeconds = 3,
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
