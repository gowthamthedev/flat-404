-- Hide: hiding spots (under the cot, inside the beero, behind the chest,
-- behind the bathroom drum, behind the hall curtain, under the dining table,
-- in the kitchen cupboard, under the study cot). Hidden players are invisible to the ghost...
-- unless she SAW you hide (see Ghost.luau, "Extract").

local State = require(script.Parent:WaitForChild("State"))

local Hide = {}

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

	Players.PlayerRemoving:Connect(function(player)
		for _, spot in spots do
			if spot.occupant == player then
				spot.occupant = nil
				refresh(spot)
			end
		end
	end)
end

return Hide
