-- SoundUtil: tiny helper so every script makes sounds the same way.
-- If a sound id in Config.Sounds is empty, these functions just return nil
-- and nothing plays (so the game never breaks because of a missing sound).

local Debris = game:GetService("Debris")
local Config = require(script.Parent:WaitForChild("Config"))

local SoundUtil = {}

-- Create a Sound inside `parent`. `props` can set any Sound property,
-- e.g. { Looped = true, Volume = 0.5 }.
function SoundUtil.make(parent: Instance, key: string, props: { [string]: any }?): Sound?
	local id = Config.Sounds[key]
	if id == nil or id == "" then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = key
	sound.SoundId = id
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = 6
	sound.RollOffMaxDistance = 60
	if props then
		for name, value in props do
			(sound :: any)[name] = value
		end
	end
	sound.Parent = parent
	return sound
end

-- Play a one-shot sound and clean it up afterwards.
function SoundUtil.playOnce(parent: Instance, key: string, props: { [string]: any }?)
	local sound = SoundUtil.make(parent, key, props)
	if sound then
		sound:Play()
		Debris:AddItem(sound, 12)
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
	for key, id in Config.Sounds do
		if id ~= "" then
			local sound = Instance.new("Sound")
			sound.Name = key
			sound.SoundId = id
			sound.Volume = 0
			sound.Parent = folder
			table.insert(sounds, sound)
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
