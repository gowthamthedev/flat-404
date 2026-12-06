-- StormClock: when lightning strikes. Server and clients can both ask.
-- Nothing is sent over the network. The server's clock (workspace:GetServerTimeNow, the same
-- number on every machine) is cut into slots of Config.Storm.Thunder.SlotSeconds; a slot's number
-- seeds a Random, which decides whether that slot has a strike, when, how near and where. So
-- every player sees the same flash at the same moment, and somebody who joins late is in step.

local Config = require(script.Parent:WaitForChild("Config"))

local cfg = Config.Storm.Thunder

local StormClock = {}

export type Strike = {
	slot: number,
	at: number, -- server time of the flash
	kind: any, -- one of Config.Storm.Thunder.Kinds
	delay: number, -- seconds from the flash to the thunder
	pitch: number,
	azimuth: number, -- radians round the building
	seed: number, -- for the flicker and the bolt's shape
}

local totalWeight = 0
for _, kind in cfg.Kinds do
	totalWeight += kind.Weight
end

function StormClock.now(): number
	return workspace:GetServerTimeNow()
end

function StormClock.slotOf(serverTime: number): number
	return math.floor(serverTime / cfg.SlotSeconds)
end

-- The strike of a slot, or nil when that slot has none.
function StormClock.strike(slot: number): Strike?
	local rng = Random.new(slot * 31 + 404)
	if rng:NextNumber() >= cfg.StrikeChance then
		return nil
	end
	local at = (slot + rng:NextNumber() * 0.85) * cfg.SlotSeconds
	local roll = rng:NextNumber() * totalWeight
	local kind = cfg.Kinds[#cfg.Kinds]
	for _, k in cfg.Kinds do
		roll -= k.Weight
		if roll < 0 then
			kind = k
			break
		end
	end
	return {
		slot = slot,
		at = at,
		kind = kind,
		delay = rng:NextNumber(kind.DelayMin, kind.DelayMax),
		pitch = rng:NextNumber(kind.PitchMin, kind.PitchMax),
		azimuth = rng:NextNumber() * math.pi * 2,
		seed = rng:NextInteger(1, 1000000000),
	}
end

return StormClock
