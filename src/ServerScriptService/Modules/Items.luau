-- Items: the three things the team needs to light the pooja lamp.
--   Key     -> always in the fridge ("where the milk turns sour")
--   Oil     -> random spot each night
--   Matches -> random spot each night, revealed by writing on the hall wall
--              that you can ONLY see through the phone camera.
-- Items go into one shared TEAM inventory (co-op!).
--
-- Also creates the camera-only wall writings (tag "CameraOnly").

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local State = require(script.Parent:WaitForChild("State"))
local Noise = require(script.Parent:WaitForChild("Noise"))

local Items = {}
Items.Collected = Instance.new("BindableEvent") -- fires (itemName, player)

type SpotDef = { marker: string, action: string, object: string, message: string, hidden: boolean?, clue: string? }

local DISPLAY = { Key = "Pooja key", Oil = "Lamp oil", Matches = "Matchbox" }

local SPOTS: { [string]: { SpotDef } } = {
	Key = {
		{
			marker = "Item_Key_Fridge",
			action = "Search",
			object = "Fridge",
			hidden = true,
			message = "The milk inside has curdled... a small brass KEY is hidden behind it.",
		},
	},
	Oil = {
		{ marker = "Item_Oil_Kitchen", action = "Take", object = "Lamp oil (ennai)", message = "Found the LAMP OIL." },
		{ marker = "Item_Oil_Balcony", action = "Take", object = "Lamp oil (ennai)", message = "Found the LAMP OIL by the washing machine." },
		{ marker = "Item_Oil_Store", action = "Take", object = "Lamp oil (ennai)", message = "Found the LAMP OIL in the store room." },
	},
	Matches = {
		{
			marker = "Item_Matches_Cot",
			action = "Take",
			object = "Matchbox (theepetti)",
			message = "Found the MATCHBOX under the cot.",
			clue = "THEEPETTI...\nUNDER THE KATTIL",
		},
		{
			marker = "Item_Matches_Bathroom",
			action = "Take",
			object = "Matchbox (theepetti)",
			message = "Found the MATCHBOX in the bathroom.",
			clue = "THEEPETTI...\nIN THE BATHROOM",
		},
		{
			marker = "Item_Matches_Dining",
			action = "Take",
			object = "Matchbox (theepetti)",
			message = "Found the MATCHBOX under the dining table.",
			clue = "THEEPETTI...\nUNDER THE TABLE",
		},
	},
}

-- Flavour writings that never change. Only visible through the phone camera.
local FIXED_WRITINGS = {
	Writing_Kitchen = "WHERE THE MILK\nTURNS SOUR",
	Writing_Bathroom = "I LIVED HERE\nFIRST",
	Writing_Bedroom = "1:30\nTHE CLOCK STOPPED\nWHEN I DID",
}

local inventory: { [string]: boolean } = {}
local spawned: { Instance } = {}
local markers: Instance
local writingGuis: { [string]: TextLabel } = {}

local function updateState()
	local names = {}
	for _, key in { "Key", "Oil", "Matches" } do
		if inventory[key] then
			table.insert(names, DISPLAY[key])
		end
	end
	State.set("Items", table.concat(names, ", "))
end

function Items.has(name: string): boolean
	return inventory[name] == true
end

function Items.hasAll(): boolean
	return inventory.Key == true and inventory.Oil == true and inventory.Matches == true
end

local function makePickupPart(name: string, cf: CFrame, hidden: boolean?): BasePart
	local part = Instance.new("Part")
	part.Name = "Pickup_" .. name
	part.Anchored = true
	part.CanCollide = false
	part.CastShadow = false
	if name == "Key" then
		part.Size = Vector3.new(0.3, 0.15, 0.8)
		part.Color = Color3.fromRGB(212, 170, 60)
		part.Material = Enum.Material.Metal
	elseif name == "Oil" then
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(1.1, 0.55, 0.55) -- cylinder length is along X
		part.Color = Color3.fromRGB(230, 190, 60)
		part.Material = Enum.Material.Glass
		part.Transparency = 0.2
		cf = cf * CFrame.Angles(0, 0, math.rad(90)) -- stand the bottle upright
	else
		part.Size = Vector3.new(0.55, 0.18, 0.38)
		part.Color = Color3.fromRGB(200, 40, 40)
	end
	if hidden then
		part.Transparency = 1
	end
	part.CFrame = cf
	return part
end

local function spawnItem(name: string, def: SpotDef, parent: Instance)
	local marker = markers:WaitForChild(def.marker) :: BasePart
	local part = makePickupPart(name, marker.CFrame, def.hidden)
	part.Parent = parent
	table.insert(spawned, part)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = def.action
	prompt.ObjectText = def.object
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Parent = part

	prompt.Triggered:Connect(function(player)
		if State.get("Phase") ~= "Playing" or player:GetAttribute("Downed") or player:GetAttribute("Hidden") then
			return
		end
		if inventory[name] then
			return
		end
		inventory[name] = true
		updateState()
		Noise.emit(part.Position, Config.Noise.Pickup)
		SoundUtil.playOnce(marker, "Pickup", { Volume = 0.7 }) -- not `part`: it's destroyed below
		State.notifyAll(player.DisplayName .. ": " .. def.message, "info")
		part:Destroy()
		Items.Collected:Fire(name, player)
	end)
end

local function setWriting(markerName: string, text: string)
	local label = writingGuis[markerName]
	if label then
		label.Text = text
	end
end

-- Pick random spots and place the items. Call at the start of every night.
function Items.spawnRound(parent: Instance)
	Items.clear()
	for name, list in SPOTS do
		local def = list[math.random(1, #list)]
		spawnItem(name, def, parent)
		if def.clue then
			setWriting("Writing_Hall", def.clue)
		end
	end
end

function Items.clear()
	for _, inst in spawned do
		inst:Destroy()
	end
	table.clear(spawned)
	table.clear(inventory)
	updateState()
end

local function makeWriting(marker: BasePart, text: string)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "CameraWriting"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	gui.Brightness = 1.4
	gui.Parent = marker

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.PermanentMarker
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(170, 10, 10) -- kumkum red
	label.Text = text
	label.Rotation = -4
	label.Parent = gui

	CollectionService:AddTag(gui, "CameraOnly")
	writingGuis[marker.Name] = label
end

function Items.init(map: Instance)
	markers = map:WaitForChild("Markers")
	for _, markerName in { "Writing_Hall", "Writing_Kitchen", "Writing_Bathroom", "Writing_Bedroom" } do
		local marker = markers:WaitForChild(markerName) :: BasePart
		makeWriting(marker, FIXED_WRITINGS[markerName] or "")
	end
end

return Items
