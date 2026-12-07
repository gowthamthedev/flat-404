-- SetDressing: small things about the map that change from night to night.
--   The chappals in the corridor: each neighbour's pair (the ChappalPair props in Map.Dressing)
--   lies on a random side of its door, at a random turn, every night. Asked for by the owner's
--   playtesters (2026-12-06).
-- Game servers only, started by Main.server.luau inside a pcall. Server side, so every player sees
-- the same corridor. Tunables: Config.SetDressing (each read with a default).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local SetDressing = {}

local random = Random.new()
local started = false

local function cfg(key: string, default: number): number
	local t = (Config :: any).SetDressing
	if typeof(t) == "table" and typeof(t[key]) == "number" then
		return t[key]
	end
	return default
end

-- The neighbour's door a pair of chappals belongs to: the nearest NeighbourDoor_40x.
local function doorFor(map: Instance, at: Vector3): BasePart?
	local interact = map:FindFirstChild("Interact")
	local best: BasePart? = nil
	local bestDistance = 12
	for _, part in if interact then interact:GetChildren() else {} do
		if part:IsA("BasePart") and string.match(part.Name, "^NeighbourDoor_") then
			local d = math.abs(part.Position.X - at.X)
			if d < bestDistance then
				best, bestDistance = part, d
			end
		end
	end
	return best
end

local function shuffleChappals()
	local map = workspace:FindFirstChild("Map")
	local dressing = map and map:FindFirstChild("Dressing")
	if not map or not dressing then
		return
	end
	for _, model in dressing:GetChildren() do
		if model.Name == "ChappalPair" and model:IsA("Model") then
			local pivot = model:GetPivot()
			-- its first place (from tools/studio/dress-props.luau) says how far out from the wall it lies
			local home = model:GetAttribute("HomeCFrame")
			if typeof(home) ~= "CFrame" then
				home = pivot
				model:SetAttribute("HomeCFrame", home)
			end
			local door = doorFor(map, home.Position)
			if door then
				local side = if random:NextInteger(0, 1) == 0 then -1 else 1
				local x = door.Position.X + side * random:NextNumber(cfg("ChappalSideMin", 1.0), cfg("ChappalSideMax", 1.9))
				local jitter = cfg("ChappalDepthJitter", 0.3)
				local z = home.Position.Z + random:NextNumber(-jitter, jitter)
				local turn = cfg("ChappalTurnDegrees", 28)
				model:PivotTo(
					CFrame.new(x, home.Position.Y, z)
						* CFrame.Angles(0, math.rad(random:NextNumber(-turn, turn)), 0)
						* home.Rotation
				)
			end
		end
	end
end

function SetDressing.start()
	if started then
		return
	end
	started = true
	shuffleChappals()
	-- again at the start of every night on this server
	local gameState = ReplicatedStorage:WaitForChild("GameState", 30)
	if gameState then
		gameState:GetAttributeChangedSignal("Phase"):Connect(function()
			if gameState:GetAttribute("Phase") == "Playing" then
				local ok, err = pcall(shuffleChappals)
				if not ok then
					warn("[SetDressing] " .. tostring(err))
				end
			end
		end)
	end
end

return SetDressing
