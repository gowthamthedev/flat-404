-- Items: the three things the team needs to light the pooja lamp.
--   Key     -> always in the fridge ("where the milk turns sour")
--   Oil     -> random spot each night
--   Matches -> random spot each night, revealed by writing on the hall wall
-- Those three spawn every night (spawnRound). Other items belong to a routine and only spawn
-- on nights that routine is drawn (spawnExtra): FuseWire (random spot) for the store room's
-- fuse board (Routines/Fuse.luau), which uses it up. Items.hasAll() does not need them.
-- Items go into one shared TEAM inventory (co-op!).
--

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local Reach = require(Shared:WaitForChild("Reach"))
local State = require(script.Parent:WaitForChild("State"))
local Noise = require(script.Parent:WaitForChild("Noise"))

local Items = {}
Items.Collected = Instance.new("BindableEvent") -- fires (itemName, player)

type SpotDef = { marker: string, action: string, object: string, message: string, hidden: boolean?, clue: string? }

local DISPLAY = { Key = "Pooja key", Oil = "Lamp oil", Matches = "Matchbox", FuseWire = "Fuse wire" }
local LAMP_ITEMS = { "Key", "Oil", "Matches" } -- spawned every night; the rest only by their routine

local SPOTS: { [string]: { SpotDef } } = {
	Key = {
		{
			marker = "Item_Key_Fridge",
			action = "Search",
			object = "Fridge",
			hidden = true,
			message = "Found the brass pooja key behind the milk.",
		},
	},
	Oil = {
		{ marker = "Item_Oil_Kitchen", action = "Take", object = "Lamp oil (ennai)", message = "Found Paati's sesame LAMP OIL (ennai)." },
		{ marker = "Item_Oil_Balcony", action = "Take", object = "Lamp oil (ennai)", message = "Found the LAMP OIL by the washing machine." },
		{ marker = "Item_Oil_Store", action = "Take", object = "Lamp oil (ennai)", message = "Found a tin of LAMP OIL behind the store racks." },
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
			clue = "THEEPETTI...\nBY THE DRUM",
		},
		{
			marker = "Item_Matches_Dining",
			action = "Take",
			object = "Matchbox (theepetti)",
			message = "Found the MATCHBOX under the dining table.",
			clue = "THEEPETTI...\nUNDER THE TABLE",
		},
		{
			marker = "Item_Matches_Store",
			action = "Take",
			object = "Matchbox (theepetti)",
			message = "Found the MATCHBOX by the fuse board in the store room.",
			clue = "THEEPETTI...\nBY THE FUSE BOARD",
		},
	},
	-- Only on nights with the fuse routine (Routines/Fuse.luau): for the store room's fuse board.
	FuseWire = {
		{
			marker = "Item_FuseWire_Study",
			action = "Take",
			object = "Fuse wire",
			message = "Found a card of FUSE WIRE on the study desk. It fits the fuse board in the store room.",
		},
		{
			marker = "Item_FuseWire_Paati",
			action = "Take",
			object = "Fuse wire",
			message = "Found a card of FUSE WIRE on Paati's sewing box. It fits the fuse board in the store room.",
		},
		{
			marker = "Item_FuseWire_Utility",
			action = "Take",
			object = "Fuse wire",
			message = "Found a card of FUSE WIRE hanging by the brooms in the wash area. It fits the fuse board in the store room.",
		},
	},
}

-- Flavour writings that never change.
local FIXED_WRITINGS = {
	Writing_Kitchen = "THE MILK CURDLED AT 1:30.\nTHE NIGHT WENT DARK.",
	Writing_Bathroom = "1:30 AM — I KNOCKED AT 403.\nNOBODY OPENED THE BOLT.",
	Writing_Bedroom = "1:30 AM\nTHE CLOCK STOPPED\nWHEN ONE KOLUSU FELL.",
}

local inventory: { [string]: boolean } = {}
local spawned: { Instance } = {}
local pickups: { [string]: BasePart } = {} -- tonight's pickup part of each item still lying around
local pickupPrompts: { [string]: ProximityPrompt } = {}
local canCollect: { [string]: boolean } = {}
local roundParent: Instance? = nil
local markers: Instance
local writingGuis: { [string]: TextLabel } = {}

local function updateState()
	local names = {}
	for _, key in { "Key", "Oil", "Matches", "FuseWire" } do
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

-- Use an item up (the fuse wire, when it is fitted). Returns false if the team doesn't have it.
function Items.use(name: string): boolean
	if inventory[name] ~= true then
		return false
	end
	inventory[name] = nil
	updateState()
	return true
end

-- Blender models of the pickups (ReplicatedStorage.Assets.Props, blender/prop_pickup*.py, prop batch 5).
-- A marker marks the centre of the old plain block, so each model (origin = its bottom centre) goes
-- down by that block's half height to rest where the block rested.
local PICKUP_MODELS = { Key = "PickupKey", Oil = "PickupOil", FuseWire = "PickupFuseWire", Matches = "PickupMatches" }
local PICKUP_REST = { Key = 0.075, Oil = 0.55, FuseWire = 0.06, Matches = 0.09 }

-- The model's biggest mesh becomes the pickup part (it holds the prompt and gets the routine glow);
-- the other meshes go inside it, so destroying the pickup removes them all. nil if the model is missing.
local function modelPickup(name: string, cf: CFrame, hidden: boolean?): BasePart?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	local prefab = props and PICKUP_MODELS[name] and props:FindFirstChild(PICKUP_MODELS[name])
	if not prefab or not prefab:IsA("Model") then
		return nil
	end
	local model = prefab:Clone()
	model:PivotTo(cf * CFrame.new(0, -(PICKUP_REST[name] or 0), 0))
	local parts: { BasePart } = {}
	local main: BasePart? = nil
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
			if not main or d.Size.Magnitude > (main :: BasePart).Size.Magnitude then
				main = d
			end
		end
	end
	if not main then
		model:Destroy()
		return nil
	end
	for _, part in parts do
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CastShadow = false
		part.CanQuery = part == main
		if hidden then
			part.Transparency = 1
		end
		if part ~= main then
			part.Parent = main
		end
	end
	main.Name = "Pickup_" .. name
	main.Parent = nil
	model:Destroy()
	return main
end

local function makePickupPart(name: string, cf: CFrame, hidden: boolean?): BasePart
	local modelled = modelPickup(name, cf, hidden)
	if modelled then
		return modelled
	end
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
	elseif name == "FuseWire" then
		-- a flat card wound with copper wire; the marker's turn decides lying flat or hanging
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(0.12, 0.6, 0.6) -- cylinder length is along X
		part.Color = Color3.fromRGB(190, 110, 60)
		part.Material = Enum.Material.Metal
		cf = cf * CFrame.Angles(0, 0, math.rad(90))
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

local function collectItem(name: string, player: Player?, message: string?)
	inventory[name] = true
	local part = pickups[name]
	pickups[name] = nil
	pickupPrompts[name] = nil
	updateState()
	if part then
		part:Destroy()
	end
	Items.Collected:Fire(name, player, message)
end

local matchClue = ""

function Items.setCanCollect(name: string, allowed: boolean)
	canCollect[name] = allowed
	if name == "Matches" and writingGuis.Writing_Hall then
		writingGuis.Writing_Hall.Text = if allowed then matchClue else ""
	end
	local prompt = pickupPrompts[name]
	if prompt and prompt.Parent then
		prompt.Enabled = allowed and not inventory[name]
	end
end

local function spawnItem(name: string, def: SpotDef, parent: Instance)
	local marker = markers:WaitForChild(def.marker) :: BasePart
	local part = makePickupPart(name, marker.CFrame, def.hidden)
	part.Parent = parent
	table.insert(spawned, part)
	pickups[name] = part

	local guided = Config.Story and Config.Story.Guided == true
	local allowed = if canCollect[name] ~= nil then canCollect[name] else not guided
	canCollect[name] = allowed

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = def.action
	prompt.ObjectText = def.object
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Enabled = allowed
	prompt.Parent = part
	pickupPrompts[name] = prompt

	prompt.Triggered:Connect(function(player)
		if State.get("Phase") ~= "Playing" or player:GetAttribute("Downed") or player:GetAttribute("Hidden") then
			return
		end
		if guided and not canCollect[name] then
			return
		end
		if inventory[name] then
			return
		end
		if not Reach.allowed(player, prompt) then
			return -- not through a wall
		end
		Noise.emit(part.Position, Config.Noise.Pickup)
		SoundUtil.playOnce(marker, "Pickup", { Volume = 0.7 }) -- not `part`: it's destroyed below
		local text = player.DisplayName .. ": " .. def.message
		local delayText = guided and (name == "Key" or name == "Oil")
		if not delayText then
			State.notifyAll(text, "info")
		end
		collectItem(name, player, if delayText then text else nil)
	end)
end

local function setWriting(markerName: string, text: string)
	local label = writingGuis[markerName]
	if label then
		label.Text = text
	end
end

-- Pick random spots and place the lamp's items. Call at the start of every night.
function Items.spawnRound(parent: Instance, opts: { preferStoreOil: boolean? }?)
	Items.clear()
	roundParent = parent
	local guided = Config.Story and Config.Story.Guided == true
	for _, name in LAMP_ITEMS do
		canCollect[name] = not guided
		local list = SPOTS[name]
		local def = list[math.random(1, #list)]
		if name == "Oil" and opts and opts.preferStoreOil then
			for _, candidate in list do
				if candidate.marker == "Item_Oil_Store" then
					def = candidate
					break
				end
			end
		end
		spawnItem(name, def, parent)
		if def.clue then
			matchClue = def.clue
			setWriting("Writing_Hall", if guided then "" else matchClue)
		end
	end
end

-- Place a routine's item (FuseWire) at one of its random spots. Call after spawnRound.
function Items.spawnExtra(name: string): BasePart?
	local list = SPOTS[name]
	if not list or not roundParent or pickups[name] or inventory[name] then
		return pickups[name]
	end
	spawnItem(name, list[math.random(1, #list)], roundParent :: Instance)
	return pickups[name]
end

-- The pickup part of an item that is still lying in the flat tonight (nil once picked up).
function Items.getPickup(name: string): BasePart?
	return pickups[name]
end

-- Testing helper: give the team all three lamp items via the normal pickup path.
function Items.debugGiveAll()
	for _, name in LAMP_ITEMS do
		if not inventory[name] then
			collectItem(name, nil)
		end
	end
end

function Items.clear()
	for _, inst in spawned do
		inst:Destroy()
	end
	table.clear(spawned)
	table.clear(inventory)
	table.clear(pickups)
	table.clear(pickupPrompts)
	table.clear(canCollect)
	updateState()
end

local function makeWriting(marker: BasePart, text: string)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "WallWriting"
	gui.Enabled = false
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

	CollectionService:AddTag(gui, "WallWriting")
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
