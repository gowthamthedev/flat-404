-- SoundUtil: tiny helper so every script makes sounds the same way.
-- If a sound id in Config.Sounds is empty, these functions just return nil
-- and nothing plays (so the game never breaks because of a missing sound).
--
-- A Config.Sounds entry is one of:
--   "rbxassetid://123"                       an id, played as it is
--   { id = 123, gain = 2.5, speed = 1.4, from = 0, to = 1.6 }   one take
--   { { id = ... }, { id = ... }, ... }      several takes: each new Sound picks one at random
-- gain multiplies the Volume a script asks for (the library recordings are mastered much quieter
-- than the old sounds; tools/gen_sound_config.py works the gains out), speed multiplies the
-- PlaybackSpeed, and from/to (seconds) play only that part of the recording.
-- A script that changes Volume or PlaybackSpeed while a sound plays uses setVolume / setSpeed,
-- so the take's gain and speed stay applied.

local Debris = game:GetService("Debris")
local Config = require(script.Parent:WaitForChild("Config"))

local SoundUtil = {}

export type Take = { id: string, gain: number, speed: number, from: number?, to: number? }

local rng = Random.new()

local function asId(id: any): string
	if type(id) == "number" then
		return "rbxassetid://" .. id
	end
	return if type(id) == "string" then id else ""
end

-- Every take of a Config.Sounds key (an empty list when the key has no sound).
function SoundUtil.takes(key: string): { Take }
	local entry = (Config.Sounds :: any)[key]
	local raw: { any } = {}
	if type(entry) == "string" then
		raw = { { id = entry } }
	elseif type(entry) == "table" then
		raw = if entry.id ~= nil then { entry } else entry
	end
	local list: { Take } = {}
	for _, t in raw do
		local id = asId(t.id)
		if id ~= "" then
			table.insert(list, { id = id, gain = t.gain or 1, speed = t.speed or 1, from = t.from, to = t.to })
		end
	end
	return list
end

-- True when the key has at least one sound.
function SoundUtil.has(key: string): boolean
	return #SoundUtil.takes(key) > 0
end

-- One take of the key, at random when it has several (nil when it has none).
function SoundUtil.pickTake(key: string): Take?
	local list = SoundUtil.takes(key)
	if #list == 0 then
		return nil
	end
	return list[rng:NextInteger(1, #list)]
end

-- Create a Sound inside `parent`. `props` can set any Sound property,
-- e.g. { Looped = true, Volume = 0.5 }. Volume and PlaybackSpeed are then scaled by the take.
function SoundUtil.make(parent: Instance, key: string, props: { [string]: any }?): Sound?
	local take = SoundUtil.pickTake(key)
	if not take then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = key
	sound.SoundId = take.id
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = 6
	sound.RollOffMaxDistance = 60
	if props then
		for name, value in props do
			(sound :: any)[name] = value
		end
	end
	if take.gain ~= 1 then
		sound:SetAttribute("Gain", take.gain)
		sound.Volume = math.min(10, sound.Volume * take.gain)
	end
	if take.speed ~= 1 then
		sound:SetAttribute("Speed", take.speed)
		sound.PlaybackSpeed *= take.speed
	end
	if take.from or take.to then
		sound.PlaybackRegionsEnabled = true
		sound.PlaybackRegion = NumberRange.new(take.from or 0, take.to or 600)
	end
	sound.Parent = parent
	return sound
end

-- The real Volume for `volume` (what the script means, as in make's props): the take's gain on
-- top. For tweens; setVolume sets it straight away.
function SoundUtil.scaledVolume(sound: Sound, volume: number): number
	return math.min(10, volume * (sound:GetAttribute("Gain") or 1))
end

-- Change a playing sound's volume, with the take's gain applied on top.
function SoundUtil.setVolume(sound: Sound, volume: number)
	sound.Volume = SoundUtil.scaledVolume(sound, volume)
end

-- Change a playing sound's speed, with the take's own speed applied on top.
function SoundUtil.setSpeed(sound: Sound, speed: number)
	sound.PlaybackSpeed = speed * (sound:GetAttribute("Speed") or 1)
end

-- Play a one-shot sound and clean it up when it ends (or after 30 s, if it never loads).
function SoundUtil.playOnce(parent: Instance, key: string, props: { [string]: any }?)
	local sound = SoundUtil.make(parent, key, props)
	if sound then
		sound:Play()
		sound.Ended:Once(function()
			sound:Destroy()
		end)
		Debris:AddItem(sound, 30)
	end
	return sound
end

-- Client: load every sound in Config.Sounds in the background, so the first jumpscare, phone
-- beep or door creak plays at once. Measured in Studio: a Sound with an id that is not loaded
-- starts about 0.5 s late, even after PreloadAsync. While one Sound with that id stays loaded
-- in the SoundService, new ones start within a frame, but 20 s after the last one is gone it
-- is slow again. So a silent, never-played Sound of every short sound stays in
-- SoundService.LoadedSounds; long loops (where half a second does not matter) are let go.
function SoundUtil.preloadAll()
	local folder = Instance.new("Folder")
	folder.Name = "LoadedSounds"
	-- Sound instances, not id strings: a bare id string is fetched as an image and fails.
	local sounds: { Sound } = {}
	local seen: { [string]: boolean } = {}
	for key in Config.Sounds do
		for _, take in SoundUtil.takes(key) do
			if not seen[take.id] then
				seen[take.id] = true
				local sound = Instance.new("Sound")
				sound.Name = key
				sound.SoundId = take.id
				sound.Volume = 0
				sound.Parent = folder
				table.insert(sounds, sound)
			end
		end
	end
	folder.Parent = game:GetService("SoundService")
	local ok, err = pcall(function()
		game:GetService("ContentProvider"):PreloadAsync(sounds)
	end)
	if not ok then
		warn("[SoundUtil] preload failed:", err)
	end
	local deadline = os.clock() + 15
	for _, sound in sounds do
		while not sound.IsLoaded and os.clock() < deadline do
			task.wait(0.1)
		end
		if sound.TimeLength > Config.Audio.KeepLoadedMaxSeconds then
			sound:Destroy()
		end
	end
end

return SoundUtil
