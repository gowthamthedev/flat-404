-- Hide: hiding spots (under the cot, inside the beero, behind the chest,
-- behind the bathroom drum, behind the hall curtain, under the dining table,
-- in the kitchen cupboard, under the study cot). Hidden players are invisible to the ghost...
-- unless she SAW you hide (see Ghost.luau, "Extract"), or she searches the spot:
-- then her hand reaches in and you must HOLD YOUR BREATH (Hide.search). Breath is tracked here on the server; the client only
-- says "holding" / "not holding" through the Breath remote.
--
-- Player attributes written here: Hidden, HideSpot, BreathSearch (a search
-- is on), HandIn (her hand is in right now), Breath (0..1 left).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local State = require(script.Parent:WaitForChild("State"))

local Hide = {}
Hide.Entered = Instance.new("BindableEvent") -- fires (player) when someone hides

type Spot = {
	name: string,
	label: string,
	furniture: BasePart,
	pose: BasePart,
	exit: BasePart,
	prompt: ProximityPrompt,
	occupant: Player?,
}

local SPOT_DEFS = {
	{ name = "Cot", furniture = "Cot", label = "Hide under the cot" },
	{ name = "Beero", furniture = "Beero", label = "Hide in the beero" },
	{ name = "Chest", furniture = "StoreChest", label = "Hide behind the chest" },
	{ name = "Bath", furniture = "BathDrum", label = "Hide behind the drum" },
	{ name = "Curtain", furniture = "HallCurtain", label = "Hide behind the curtain" },
	{ name = "Dining", furniture = "DiningHide", label = "Hide under the table" },
	{ name = "Counter", furniture = "KitchenCupboard", label = "Hide in the cupboard" },
	{ name = "StudyCot", furniture = "StudyCot", label = "Hide under the small cot" },
}

local spots: { [string]: Spot } = {}
local holding: { [Player]: boolean } = {}

local function getRoot(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function refresh(spot: Spot)
	if spot.occupant then
		spot.prompt.ActionText = "Leave"
		spot.prompt.ObjectText = "Someone is hiding"
	else
		spot.prompt.ActionText = "Hide"
		spot.prompt.ObjectText = spot.label
	end
end

function Hide.isHidden(player: Player): boolean
	return player:GetAttribute("Hidden") == true
end

-- Where the ghost should go to pull a player out of their hiding spot.
function Hide.getExitPosition(player: Player): Vector3?
	local name = player:GetAttribute("HideSpot")
	local spot = name and spots[name]
	return spot and spot.exit.Position or nil
end

local function clearSearch(player: Player)
	player:SetAttribute("BreathSearch", false)
	player:SetAttribute("HandIn", false)
	player:SetAttribute("Breath", nil)
end

-- The player hiding nearest to `pos` (their spot's exit within `radius`), or nil.
function Hide.occupantNear(pos: Vector3, radius: number): Player?
	local best, bestDist = nil, radius
	for _, spot in spots do
		if spot.occupant then
			local d = (Vector3.new(spot.exit.Position.X, 0, spot.exit.Position.Z) - Vector3.new(pos.X, 0, pos.Z)).Magnitude
			if d <= bestDist then
				best, bestDist = spot.occupant, d
			end
		end
	end
	return best
end

-- Where her hand goes in (the furniture), for facing it.
function Hide.getSpotPosition(player: Player): Vector3?
	local name = player:GetAttribute("HideSpot")
	local spot = name and spots[name]
	return spot and spot.furniture.Position or nil
end

-- She searches `player`'s hiding spot: `reaches` times her hand comes in.
-- While it is in you must hold your breath; between reaches, breathe.
-- `shouldStop` (optional) is asked between reaches: true = she gives up early
-- (a teammate made noise somewhere else). Yields. Returns true if she found you.
function Hide.search(player: Player, reaches: number, shouldStop: (() -> boolean)?): boolean
	local cfg = Config.Breath
	local name = player:GetAttribute("HideSpot")
	local spot = name and spots[name]
	if not spot or spot.occupant ~= player then
		return false
	end
	local breath = cfg.MaxSeconds
	local found = false
	player:SetAttribute("BreathSearch", true)
	player:SetAttribute("Breath", 1)

	local function stillHere(): boolean
		return player.Parent ~= nil and spot.occupant == player
	end
	-- One 0.1 s step of breathing. handInFor = seconds her hand has been in (or nil).
	local function step(handInFor: number?)
		local dt = task.wait(0.1)
		if holding[player] then
			breath -= dt
		else
			breath = math.min(cfg.MaxSeconds, breath + cfg.RecoverPerSecond * dt)
		end
		if breath <= 0 then
			found = true -- you gasped
		elseif handInFor and handInFor > cfg.ReactSeconds and not holding[player] then
			found = true -- you breathed with her hand right there
		end
		if stillHere() then
			player:SetAttribute("Breath", math.max(0, breath / cfg.MaxSeconds))
		end
		return dt
	end

	for i = 1, reaches do
		if not stillHere() then
			break
		end
		player:SetAttribute("HandIn", true)
		SoundUtil.playOnce(spot.furniture, "HandReach", { Volume = 0.9, RollOffMaxDistance = 30 })
		local t = 0
		while t < cfg.ReachSeconds and not found and stillHere() do
			t += step(t)
		end
		if stillHere() then
			player:SetAttribute("HandIn", false)
		end
		if found or i == reaches or not stillHere() then
			break
		end
		t = 0
		while t < cfg.GapSeconds and not found and stillHere() do
			t += step(nil)
		end
		if found or (shouldStop and shouldStop()) then
			break
		end
	end

	if player.Parent then
		clearSearch(player)
	end
	if found then
		SoundUtil.playOnce(spot.furniture, "Gasp", { Volume = 1, RollOffMaxDistance = 40 })
	end
	return found and stillHere()
end

function Hide.leave(player: Player)
	for _, spot in spots do
		if spot.occupant == player then
			spot.occupant = nil
			refresh(spot)
			local root = getRoot(player)
			if root then
				root.Anchored = false
				root.CFrame = spot.exit.CFrame + Vector3.new(0, 3, 0)
			end
		end
	end
	player:SetAttribute("Hidden", false)
	player:SetAttribute("HideSpot", nil)
	clearSearch(player)
end

function Hide.enter(player: Player, spot: Spot)
	if spot.occupant or Hide.isHidden(player) or player:GetAttribute("Downed") then
		return
	end
	local root = getRoot(player)
	if not root then
		return
	end
	spot.occupant = player
	refresh(spot)
	root.Anchored = true
	root.CFrame = spot.pose.CFrame
	player:SetAttribute("Hidden", true)
	player:SetAttribute("HideSpot", spot.name)
	Hide.Entered:Fire(player)
end

function Hide.resetAll()
	for _, spot in spots do
		if spot.occupant then
			Hide.leave(spot.occupant)
		end
	end
end

function Hide.init(map: Instance)
	local interact = map:WaitForChild("Interact")
	local markers = map:WaitForChild("Markers")
	for _, def in SPOT_DEFS do
		local furniture = interact:WaitForChild(def.furniture) :: BasePart
		local prompt = Instance.new("ProximityPrompt")
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.MaxActivationDistance = 7
		prompt.RequiresLineOfSight = false
		prompt.Parent = furniture

		local spot: Spot = {
			name = def.name,
			label = def.label,
			furniture = furniture,
			pose = markers:WaitForChild("Hide_" .. def.name) :: BasePart,
			exit = markers:WaitForChild("HideExit_" .. def.name) :: BasePart,
			prompt = prompt,
			occupant = nil,
		}
		spots[def.name] = spot
		refresh(spot)

		prompt.Triggered:Connect(function(player)
			if spot.occupant == player then
				Hide.leave(player)
			elseif spot.occupant then
				State.notify(player, "Someone is already hiding here!", "warn")
			elseif State.get("Phase") == "Playing" then
				Hide.enter(player, spot)
			end
		end)
	end

	local Players = game:GetService("Players")
	local function watch(player: Player)
		player.CharacterRemoving:Connect(function()
			if Hide.isHidden(player) then
				Hide.leave(player)
			end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end

	State.Remotes.Breath.OnServerEvent:Connect(function(player, isHolding)
		if typeof(isHolding) == "boolean" then
			holding[player] = isHolding
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		holding[player] = nil
		for _, spot in spots do
			if spot.occupant == player then
				spot.occupant = nil
				refresh(spot)
			end
		end
	end)
end

return Hide
