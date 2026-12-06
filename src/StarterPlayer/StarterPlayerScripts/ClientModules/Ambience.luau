-- Ambience: the night around the flat, on this screen only (a room's game, not the lobby).
--   * Beds (looped, not placed anywhere): the neighbourhood at night, wind through the old
--     building, rain on the window glass, and the flat's electric hum. The hum only plays once a
--     wing has power again (GameState PoweredWing, set when the fuse is fitted).
--   * Now and then: the building creaks or knocks somewhere near you (placed in the world, from a
--     random direction), and dogs bark far away.
-- A player taken into the tape (player attribute TapeStation, Modules/Tape.luau) is somewhere
-- else and hears none of it until they are back.
-- Tunables: Config.Audio.Ambience (DEFAULTS below fill in anything missing).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local player = Players.LocalPlayer
local gameState = ReplicatedStorage:WaitForChild("GameState")

local DEFAULTS = {
	CityNightVolume = 0.4,
	WindVolume = 0.35,
	RainOnWindowVolume = 0.45,
	HumVolume = 0.35,
	FadeSeconds = 2,
	CreakVolume = 0.8,
	CreakEveryMin = 20,
	CreakEveryMax = 55,
	CreakStudsMin = 8,
	CreakStudsMax = 22,
	DogsVolume = 0.45,
	DogsEveryMin = 50,
	DogsEveryMax = 130,
}

local Ambience = {}

local function setting(name: string): number
	local custom = Config.Audio and Config.Audio.Ambience
	local value = custom and custom[name]
	return if type(value) == "number" then value else DEFAULTS[name]
end

local function inTape(): boolean
	return player:GetAttribute("TapeStation") ~= nil
end

local function powered(): boolean
	local wing = gameState:GetAttribute("PoweredWing")
	return type(wing) == "string" and wing ~= ""
end

-- One creak or knock of the old building, somewhere near you.
local function creak(rng: Random)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local angle = rng:NextNumber(0, 2 * math.pi)
	local distance = rng:NextNumber(setting("CreakStudsMin"), setting("CreakStudsMax"))
	local spot = Instance.new("Attachment")
	spot.Name = "AmbienceCreak"
	spot.Parent = workspace.Terrain
	spot.WorldPosition = root.Position + Vector3.new(math.cos(angle) * distance, rng:NextNumber(0, 4), math.sin(angle) * distance)
	SoundUtil.playOnce(spot, "HouseCreaks", {
		Volume = setting("CreakVolume"),
		RollOffMinDistance = 6,
		RollOffMaxDistance = 50,
	})
	Debris:AddItem(spot, 30)
end

function Ambience.init()
	type Bed = { sound: Sound, volume: number, needsPower: boolean }
	local beds: { Bed } = {}
	local function bed(key: string, volume: number, needsPower: boolean)
		local sound = SoundUtil.make(SoundService, key, { Looped = true, Volume = 0 })
		if sound then
			sound:Play()
			table.insert(beds, { sound = sound, volume = volume, needsPower = needsPower })
		end
	end
	bed("CityNight", setting("CityNightVolume"), false)
	bed("Wind", setting("WindVolume"), false)
	bed("RainOnWindow", setting("RainOnWindowVolume"), false)
	bed("FridgeHum", setting("HumVolume"), true)

	local fade = TweenInfo.new(setting("FadeSeconds"))
	local function update()
		local away = inTape()
		local power = powered()
		for _, b in beds do
			local on = not away and (power or not b.needsPower)
			TweenService:Create(b.sound, fade, { Volume = SoundUtil.scaledVolume(b.sound, if on then b.volume else 0) }):Play()
		end
	end
	update()
	player:GetAttributeChangedSignal("TapeStation"):Connect(update)
	gameState:GetAttributeChangedSignal("PoweredWing"):Connect(update)

	task.spawn(function()
		local rng = Random.new()
		local now = os.clock()
		local nextCreak = now + rng:NextNumber(setting("CreakEveryMin"), setting("CreakEveryMax"))
		local nextDogs = now + rng:NextNumber(setting("DogsEveryMin"), setting("DogsEveryMax"))
		while true do
			task.wait(1)
			now = os.clock()
			if now >= nextCreak then
				nextCreak = now + rng:NextNumber(setting("CreakEveryMin"), setting("CreakEveryMax"))
				if not inTape() then
					creak(rng)
				end
			end
			if now >= nextDogs then
				nextDogs = now + rng:NextNumber(setting("DogsEveryMin"), setting("DogsEveryMax"))
				if not inTape() then
					SoundUtil.playOnce(SoundService, "DistantDogs", { Volume = setting("DogsVolume") })
				end
			end
		end
	end)
end

return Ambience
