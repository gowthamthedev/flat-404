-- GameManager: runs the nights.
--
--   Intermission -> players gather in the corridor, countdown
--   Playing      -> 8:45 PM: explore the dark flat
--                   9:00 PM: the TV turns itself on, the serial plays,
--                            the front door slams shut, SHE wakes up
--                   find Key + Oil + Matches, light the pooja lamp
--   Ended        -> win (lamp lit) or lose (everyone caught / midnight)
--
-- Every other module is a "service" that this file wires together.

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local Modules = script.Parent
local State = require(Modules:WaitForChild("State"))
local Noise = require(Modules:WaitForChild("Noise"))
local Doors = require(Modules:WaitForChild("Doors"))
local Lights = require(Modules:WaitForChild("Lights"))
local Hide = require(Modules:WaitForChild("Hide"))
local Items = require(Modules:WaitForChild("Items"))
local TV = require(Modules:WaitForChild("TV"))
local PlayerService = require(Modules:WaitForChild("PlayerService"))
local Ghost = require(Modules:WaitForChild("Ghost"))

local GameManager = {}

local map: Instance
local markers: Instance
local roundFolder: Folder
local lampLit = false
local tvStarted = false
local roundOver = false
local roundResult = ""
local tvThread: thread? = nil

-- WORLD SETUP ---------------------------------------------------------------

local function setupLighting()
	Lighting.ClockTime = 0
	Lighting.Brightness = 0.4
	Lighting.Ambient = Color3.fromRGB(10, 10, 16)
	Lighting.OutdoorAmbient = Color3.fromRGB(28, 30, 44)
	Lighting.EnvironmentDiffuseScale = 0.1
	Lighting.EnvironmentSpecularScale = 0.2
	Lighting.GlobalShadows = true

	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
	atmosphere.Density = 0.42
	atmosphere.Offset = 0.1
	atmosphere.Color = Color3.fromRGB(38, 42, 58)
	atmosphere.Decay = Color3.fromRGB(18, 18, 26)
	atmosphere.Glare = 0
	atmosphere.Haze = 2
	atmosphere.Parent = Lighting

	local grade = Lighting:FindFirstChild("HorrorGrade") :: ColorCorrectionEffect? or Instance.new("ColorCorrectionEffect")
	grade.Name = "HorrorGrade"
	grade.Saturation = -0.35
	grade.Contrast = 0.12
	grade.TintColor = Color3.fromRGB(225, 232, 255)
	grade.Parent = Lighting
end

-- Door number plates etc: every part in Map.Signs shows its own Name as text.
local function setupSigns()
	local signs = map:FindFirstChild("Signs")
	if not signs then
		return
	end
	for _, sign in signs:GetChildren() do
		if sign:IsA("BasePart") then
			local gui = Instance.new("SurfaceGui")
			gui.Face = Enum.NormalId.Front
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 50
			gui.Parent = sign
			local label = Instance.new("TextLabel")
			label.Size = UDim2.fromScale(1, 1)
			label.BackgroundTransparency = 1
			label.Font = Enum.Font.GothamBold
			label.TextScaled = true
			label.TextColor3 = if sign.Name == "13" then Color3.fromRGB(255, 60, 40) else Color3.fromRGB(230, 220, 190)
			label.Text = sign.Name
			label.Parent = gui
		end
	end
end

-- Neighbour doors, the lift and the wall clock: tiny scares and story bits.
local function setupFlavour()
	setupSigns()
	local interact = map:WaitForChild("Interact")
	local function addPrompt(partName: string, action: string, object: string, lines: { string }, noise: number?)
		local part = interact:FindFirstChild(partName) :: BasePart?
		if not part then
			return
		end
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = action
		prompt.ObjectText = object
		prompt.MaxActivationDistance = 7
		prompt.RequiresLineOfSight = false
		prompt.Parent = part
		local cooldown = 0
		prompt.Triggered:Connect(function(player)
			if os.clock() < cooldown then
				return
			end
			cooldown = os.clock() + 2
			State.notify(player, lines[math.random(1, #lines)], "info")
			if noise then
				Noise.emit(part.Position, noise)
			end
		end)
	end

	local knockLines = {
		"Nobody answers.",
		"You hear a TV inside... playing the same serial.",
		"A voice whispers through the door: \"Don't stay in 404 after nine.\"",
		"Silence. Then something scratches the other side of the door.",
	}
	addPrompt("NeighbourDoor_401", "Knock", "Flat 401", knockLines, Config.Noise.Knock)
	addPrompt("NeighbourDoor_402", "Knock", "Flat 402", knockLines, Config.Noise.Knock)
	addPrompt("NeighbourDoor_403", "Knock", "Flat 403", knockLines, Config.Noise.Knock)
	addPrompt("LiftDoor", "Call lift", "Lift", {
		"The display says 13. There is no 13th floor.",
		"The lift doesn't come. You hear a woman humming inside the shaft.",
	})
	addPrompt("WallClock", "Look", "Wall clock", { "The clock is stopped at 1:30." })
end

-- The pooja lamp: hold E for a few seconds. Holding it is LOUD.
local function setupLamp()
	local lamp = map:WaitForChild("Interact"):WaitForChild("PoojaLamp") :: BasePart
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Light the lamp"
	prompt.ObjectText = "Kuthu vilakku"
	prompt.HoldDuration = 4
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Parent = lamp

	prompt.PromptButtonHoldBegan:Connect(function(player)
		if
			State.get("Phase") == "Playing"
			and tvStarted
			and not lampLit
			and not player:GetAttribute("Downed")
			and not player:GetAttribute("Hidden")
			and Items.hasAll()
		then
			Noise.emit(lamp.Position, Config.Noise.Lamp)
			State.notifyAll("Someone is lighting the lamp... she can hear it!", "warn")
		end
	end)

	prompt.Triggered:Connect(function(player)
		if State.get("Phase") ~= "Playing" or lampLit or player:GetAttribute("Downed") then
			return
		end
		if not tvStarted then
			State.notify(player, "An old brass lamp. Paati said to light it every evening...", "info")
			return
		end
		if not Items.has("Oil") or not Items.has("Matches") then
			State.notify(player, "The lamp is dry. You need lamp OIL and a MATCHBOX.", "warn")
			return
		end
		lampLit = true
		Lights.setPoojaLamp(true)
		SoundUtil.playOnce(lamp, "LampLight", { Volume = 1 })
		roundResult = "win"
		roundOver = true
	end)
end

-- OBJECTIVES ----------------------------------------------------------------

local function box(done: boolean): string
	return if done then "[x] " else "[  ] "
end

local function updateObjectives()
	if not tvStarted then
		State.set(
			"Objective",
			"[  ] Go inside Flat 404\n[  ] Look around your new home\n\nThe power is out. Press F for your phone torch."
		)
		return
	end
	local lines = {
		box(Items.has("Key")) .. "Find the pooja room key",
		box(Items.has("Oil")) .. "Find lamp oil",
		box(Items.has("Matches")) .. "Find a matchbox",
		box(lampLit) .. "Light the pooja lamp before 12:00 AM",
		"",
		"C: phone camera sees what eyes can't.",
	}
	State.set("Objective", table.concat(lines, "\n"))
end

-- NIGHT FLOW -------------------------------------------------------------------

local function isInsideFlat(pos: Vector3): boolean
	-- Flat 404 spans x -40..40, z -28..40 (see tools/build_place.py)
	return pos.X > -40 and pos.X < 40 and pos.Z > -28 and pos.Z < 40
end

local function cancelTV()
	if tvThread and coroutine.status(tvThread) ~= "dead" then
		task.cancel(tvThread)
	end
	tvThread = nil
end

local function resetWorld()
	cancelTV()
	Ghost.despawn()
	Hide.resetAll()
	Doors.resetAll()
	Lights.setFlatPower(false)
	Lights.setPoojaLamp(false)
	TV.off()
	Noise.clear()
	Items.spawnRound(roundFolder)
	lampLit = false
	tvStarted = false
	roundOver = false
	roundResult = ""
	State.set("TVDone", false)
	State.set("LockedIn", false)
	Doors.setLocked("Door_Pooja", true, "Locked. Paati always kept the key somewhere cold...", function()
		return Items.has("Key")
	end)
end

local function runTVEvent()
	tvStarted = true
	State.set("LockedIn", true)
	updateObjectives()

	-- Anyone still outside gets pulled in, then the front door slams.
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and not isInsideFlat(root.Position) then
			local spawn = markers:FindFirstChild("Spawn_Hall") :: BasePart?
			if spawn then
				Hide.leave(player)
				character:PivotTo(spawn.CFrame + Vector3.new(math.random(-3, 3), 3, math.random(-3, 3)))
				State.notify(player, "Something pulled you inside...", "scare")
			end
		end
	end
	Doors.setOpen("Door_Front", false)
	Doors.setLocked("Door_Front", true, "It won't open. Something is holding it shut from outside.")

	State.notifyAll("The TV turned on by itself... but the power is out.", "scare")
	Ghost.spawn() -- she is in her lair, silent, while the serial plays
	TV.playSerial(TV.NIGHT1_SLIDES)
	if roundOver then
		return
	end
	TV.static()
	State.set("TVDone", true)
	Ghost.activate()
	State.notifyAll("You hear anklets... kolusu. She is inside the flat.", "scare")
	task.delay(4, function()
		if not roundOver then
			State.notifyAll("Tip: press C to raise your phone camera. It sees what your eyes can't.", "info")
		end
	end)
end

local function playNight()
	resetWorld()
	State.set("Phase", "Playing")
	State.set("Title", "")
	State.set("Subtitle", "")
	State.set("Clock", Config.Night.StartMinutes)
	PlayerService.respawnAll()
	updateObjectives()
	State.notifyAll("Night 1. Your family's new flat: 404. The power is out.", "info")

	local clock = Config.Night.StartMinutes
	local acc = 0
	local last = os.clock()
	while not roundOver do
		task.wait(0.2)
		local now = os.clock()
		acc += now - last
		last = now
		while acc >= Config.Night.SecondsPerGameMinute do
			acc -= Config.Night.SecondsPerGameMinute
			clock += 1
			State.set("Clock", clock)
		end
		if not tvStarted and clock >= Config.Night.TVMinutes then
			tvThread = task.spawn(runTVEvent)
		end
		if clock >= Config.Night.EndMinutes then
			roundResult = "midnight"
			roundOver = true
		end
		if #Players:GetPlayers() == 0 then
			roundResult = "empty"
			roundOver = true
		end
	end
end

local function endNight()
	cancelTV()
	Hide.resetAll()
	State.set("Phase", "Ended")
	updateObjectives()
	if roundResult == "win" then
		Ghost.banish()
		Lights.setFlatPower(true)
		TV.off()
		State.set("Title", "NIGHT 1 SURVIVED")
		State.set("Subtitle", "The lamp burns. She is gone... for tonight.\nThe serial continues tomorrow at nine.")
	elseif roundResult == "midnight" then
		State.set("Title", "MIDNIGHT")
		State.set("Subtitle", "The lamp was never lit.\nThe serial has a new family now.")
	elseif roundResult == "caught" then
		State.set("Title", "SHE TOOK EVERYONE")
		State.set("Subtitle", "Channel 13 thanks you for watching 'Pudhu Veedu'.")
	end
	if roundResult ~= "win" then
		local m = Ghost.getModel()
		if m then
			m:SetAttribute("Manifest", true)
		end
	end
	for _, player in Players:GetPlayers() do
		PlayerService.setTorch(player, false)
	end
	task.wait(Config.Night.EndScreenSeconds)
	Ghost.despawn()
end

local function intermission()
	State.set("Phase", "Intermission")
	Ghost.despawn()
	TV.off()
	Doors.resetAll()
	Lights.setFlatPower(false)
	State.set("Objective", "")
	State.set("Title", "FLAT 404")
	while #Players:GetPlayers() == 0 do
		State.set("Subtitle", "Waiting for players...")
		task.wait(1)
	end
	for i = Config.Night.IntermissionSeconds, 1, -1 do
		State.set("Subtitle", "Night 1 begins in " .. i .. "...")
		task.wait(1)
	end
end

-- START -------------------------------------------------------------------

function GameManager.start()
	map = workspace:WaitForChild("Map")
	markers = map:WaitForChild("Markers")
	roundFolder = Instance.new("Folder")
	roundFolder.Name = "RoundItems"
	roundFolder.Parent = workspace

	setupLighting()
	Noise.init()
	Lights.init(map)
	Doors.init(map)
	Hide.init(map)
	Items.init(map)
	TV.init(map)
	PlayerService.init(map)
	Ghost.init(map)
	setupFlavour()
	setupLamp()

	Items.Collected.Event:Connect(function(name)
		updateObjectives()
		if name == "Key" then
			State.notifyAll("The pooja room door can be opened now.", "info")
		end
	end)

	PlayerService.DownedChanged.Event:Connect(function()
		if State.get("Phase") ~= "Playing" or roundOver then
			return
		end
		task.defer(function()
			local standing, total = PlayerService.countStanding()
			if total > 0 and standing == 0 then
				roundResult = "caught"
				roundOver = true
			end
		end)
	end)

	task.spawn(function()
		while true do
			intermission()
			playNight()
			endNight()
		end
	end)
end

return GameManager
