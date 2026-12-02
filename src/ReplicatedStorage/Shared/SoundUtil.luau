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

return SoundUtil
