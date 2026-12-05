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
local Tape = require(Modules:WaitForChild("Tape"))
local Intercom = require(Modules:WaitForChild("Intercom"))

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
	local function addPrompt(
		partName: string,
		action: string,
		object: string,
		lines: { string },
		noise: number?,
		onTrigger: ((Player) -> ())?
	)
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
			if onTrigger then
				onTrigger(player)
			end
		end)
	end

	addPrompt("NeighbourDoor_401", "Knock", "Flat 401", {
		"An old voice trembles behind the chain lock: \"Light the kuthu vilakku before midnight...\"",
		"\"We moved in before you. Every Amavasai at 1:30, her anklets walk the hall.\"",
		"Nobody answers. Only the smell of wet jasmine drifts under the door.",
	}, Config.Noise.Knock)
	addPrompt("NeighbourDoor_402", "Knock", "Flat 402", {
		"You hear a TV inside... playing 'Pudhu Veedu' on Channel 13.",
		"Heavy footsteps rush away from the peephole. Then dead silence.",
		"A cold whisper through the keyhole: \"Don't look at the hall wall without your phone.\"",
	}, Config.Noise.Knock)
	addPrompt("NeighbourDoor_403", "Knock", "Flat 403", {
		"\"Sorry!\" a voice panics inside. \"When Valli knocked at 1:30, we bolted the door and turned up the TV!\"",
		"Fingernails scrape softly against the wood from inside.",
		"Nobody opens 403. Not then. Not tonight.",
	}, Config.Noise.Knock)
	addPrompt("LiftDoor", "Call lift", "Lift", {
		"The display flickers: 13... 4... 13. There is no 13th floor.",
		"From deep inside the pitch-black shaft, kolusu anklets jingle — coming UP.",
		"In the dim steel reflection, someone in a white saree is standing right behind you.",
	}, nil, function(player)
		if tvStarted and math.random() < 0.35 then
			State.scare(player, "phantom")
		end
	end)
	addPrompt("WallClock", "Look", "Wall clock", {
		"The clock is stopped at 1:30 AM. The glass is fogged from the inside.",
		"1:30 AM — the exact minute Flat 404 went silent.",
	}, nil, function(player)
		if tvStarted and math.random() < 0.35 then
			State.scare(player, "spotted")
		end
	end)
end

-- The one place a round result is decided. The first result wins, so a
-- late midnight tick can't overwrite a lamp that was just lit.
local function finishRound(result: string)
	if roundOver then
		return
	end
	roundResult = result
	roundOver = true
end

-- True if `player` is standing inside the pooja room (on Floor_Pooja).
local function inPoojaRoom(player: Player): boolean
	local structure = map:FindFirstChild("Structure")
	local floor = structure and structure:FindFirstChild("Floor_Pooja") :: BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not floor or not root then
		return false
	end
	local localPos = floor.CFrame:PointToObjectSpace(root.Position)
	return math.abs(localPos.X) <= floor.Size.X / 2 and math.abs(localPos.Z) <= floor.Size.Z / 2
end

-- The pooja lamp: hold E for a few seconds. Holding it is LOUD.
local function setupLamp()
	local lamp = map:WaitForChild("Interact"):WaitForChild("PoojaLamp") :: BasePart
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Light the lamp"
	prompt.ObjectText = "Kuthu vilakku"
	prompt.HoldDuration = Config.Lamp.HoldSeconds
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Parent = lamp

	-- The server times each hold itself, so a modified client can't skip it.
	local holdStart: { [Player]: number } = {}
	local lastAlarm: { [Player]: number } = {}

	-- Everything a lamp attempt needs, checked on the server.
	local function canLight(player: Player): boolean
		return State.get("Phase") == "Playing"
			and not roundOver
			and not lampLit
			and State.get("TVDone") == true
			and not player:GetAttribute("Downed")
			and not player:GetAttribute("Hidden")
			and Items.hasAll()
			and inPoojaRoom(player)
	end

	prompt.PromptButtonHoldBegan:Connect(function(player)
		holdStart[player] = os.clock()
		local now = os.clock()
		if canLight(player) and now - (lastAlarm[player] or 0) >= Config.Lamp.AlarmCooldownSeconds then
			lastAlarm[player] = now
			Noise.emit(lamp.Position, Config.Noise.Lamp)
			State.notifyAll("Someone is lighting the lamp... she can hear it!", "warn")
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		holdStart[player] = nil
		lastAlarm[player] = nil
	end)

	-- Pouring the carried oil tin into the lamp
	local oilPrompt = Instance.new("ProximityPrompt")
	oilPrompt.Name = "OilPrompt"
	oilPrompt.ActionText = "Pour the oil"
	oilPrompt.ObjectText = "Kuthu vilakku"
	oilPrompt.HoldDuration = 1.5
	oilPrompt.MaxActivationDistance = 7
	oilPrompt.RequiresLineOfSight = false
	oilPrompt.UIOffset = Vector2.new(0, 90) -- don't sit on top of the lamp prompt
	oilPrompt.Parent = lamp
	oilPrompt.Triggered:Connect(function(player)
		if State.get("Phase") ~= "Playing" or roundOver or player:GetAttribute("Downed") then
			return
		end
		if not Items.isCarrying(player) then
			State.notify(player, "Bring the oil tin here.", "info")
		elseif not inPoojaRoom(player) then
			State.notify(player, "Get closer to the lamp.", "info")
		elseif Items.depositOil(player) then
			SoundUtil.playOnce(lamp, "Pickup", { Volume = 0.8 })
		end
	end)

	prompt.Triggered:Connect(function(player)
		local started = holdStart[player]
		holdStart[player] = nil
		if State.get("Phase") ~= "Playing" or roundOver or lampLit or player:GetAttribute("Downed") then
			return
		end
		if State.get("TVDone") ~= true then
			State.notify(player, "An old brass kuthu vilakku. Dried jasmine petals ring its base. Paati said never leave it unlit on Amavasai.", "info")
			return
		end
		if not Items.hasAll() then
			State.notify(player, "The lamp is dry. Pour in the OIL and bring a MATCHBOX.", "warn")
			return
		end
		if not started or os.clock() - started < prompt.HoldDuration - Config.Lamp.HoldToleranceSeconds then
			return
		end
		if not canLight(player) then
			return
		end
		lampLit = true
		Lights.setPoojaLamp(true)
		SoundUtil.playOnce(lamp, "LampLight", { Volume = 1 })
		finishRound("win")
	end)
end

-- OBJECTIVES ----------------------------------------------------------------

local function box(done: boolean): string
	return if done then "[x] " else "[  ] "
end

local function oilCarrier(): Player?
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("Carrying") == "Oil" then
			return p
		end
	end
	return nil
end

local function updateObjectives()
	if not tvStarted then
		State.set(
			"Objective",
			"[  ] Go inside Flat 404\n[  ] Look around your new home\n\nThe power is out. Press F for your phone torch."
		)
		return
	end
	local found = (if Items.has("Key") then 1 else 0) + (if Items.has("Oil") then 1 else 0) + (if Items.has("Matches") then 1 else 0)
	local carrier = oilCarrier()
	local oilLine = if Items.has("Oil")
		then box(true) .. "Lamp oil"
		elseif carrier then "[..] Oil: " .. carrier.DisplayName .. " carrying"
		else box(false) .. "Lamp oil (both hands)"
	local lines = {
		string.format("LAMP THINGS  %d/3", found),
		box(Items.has("Key")) .. "Pooja key",
		oilLine,
		box(Items.has("Matches")) .. "Matchbox",
		box(lampLit) .. "Light the lamp",
	}
	local taken = 0
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("Downed") then
			taken += 1
		end
	end
	if taken > 0 then
		table.insert(lines, "")
		table.insert(lines, string.format("TAKEN  %d  - rewind at the TV", taken))
	end
	table.insert(lines, "")
	table.insert(lines, "C: camera sees her. Don't stare.")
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
	Tape.releaseAll()
	Intercom.stop()
	State.set("RunDir", nil)
	State.set("Result", "")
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
	State.scareAll("tv_end")
	Ghost.activate()
	Intercom.start()
	State.notifyAll("You hear anklets... kolusu. Valli is inside the flat.", "scare")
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
	local tapeNumber = Config.Tape.Number
	State.set("Tape", tapeNumber)
	State.set("TapeCard", "TAPE " .. tapeNumber .. "|" .. (Config.Tape.Names[tapeNumber] or ""))
	task.delay(Config.Tape.CardSeconds, function()
		State.set("TapeCard", "")
		if not roundOver then
			State.notifyAll("Tape " .. tapeNumber .. ". Your new flat: 404. The power is out.", "info")
		end
	end)

	local clock = Config.Night.StartMinutes
	local acc = 0
	local last = os.clock()
	local beat10, beat11, beat1130 = false, false, false
	local nextPhantomAt = math.huge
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
		if not tvStarted and not roundOver and clock >= Config.Night.TVMinutes then
			tvThread = task.spawn(runTVEvent)
			nextPhantomAt = now + math.random(Config.Scares.MinPhantomSeconds, Config.Scares.MaxPhantomSeconds)
		end
		if tvStarted and not roundOver and now >= nextPhantomAt then
			nextPhantomAt = now + math.random(Config.Scares.MinPhantomSeconds, Config.Scares.MaxPhantomSeconds)
			local candidates: { Player } = {}
			for _, p in Players:GetPlayers() do
				local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if root and not p:GetAttribute("Downed") and not p:GetAttribute("Hidden") and isInsideFlat(root.Position) then
					table.insert(candidates, p)
				end
			end
			if #candidates > 0 then
				State.scare(candidates[math.random(1, #candidates)], "phantom")
			end
		end
		if not beat10 and clock >= 22 * 60 then
			beat10 = true
			State.notifyAll("10:00 PM — The flat turns ice cold. Your breath fogs in the dark.", "scare")
		elseif not beat11 and clock >= 23 * 60 then
			beat11 = true
			State.notifyAll("11:00 PM — Channel 13 static swells. She is getting desperate.", "scare")
		elseif not beat1130 and clock >= 23 * 60 + 30 then
			beat1130 = true
			State.notifyAll("11:30 PM — Thirty minutes until midnight. Light the kuthu vilakku!", "warn")
		end
		if clock >= Config.Night.EndMinutes then
			finishRound("midnight")
		end
		if #Players:GetPlayers() == 0 then
			finishRound("empty")
		end
		if tvStarted then
			updateObjectives() -- cheap: the attribute only replicates when the text changes
		end
	end
end

local function endNight()
	cancelTV()
	Intercom.stop()
	State.set("RunDir", nil)
	if roundResult ~= "win" then
		-- Stop her hunting during the end screen (banish handles the win).
		Ghost.freeze()
	end
	Hide.resetAll()
	State.set("Result", roundResult) -- before Phase: the dawn photo reads it
	State.set("Phase", "Ended")
	updateObjectives()
	if roundResult == "win" then
		Ghost.banish()
		Lights.setFlatPower(true)
		TV.off()
		State.set("Title", "TAPE " .. Config.Tape.Number .. " SURVIVED")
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
	State.set("Result", "")
	-- Anyone still inside the tape comes back to the corridor
	Tape.releaseAll()
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Downed") then
			task.spawn(function()
				player:LoadCharacter()
			end)
		end
	end
	while #Players:GetPlayers() == 0 do
		State.set("Subtitle", "Waiting for players...")
		task.wait(1)
	end
	for i = Config.Night.IntermissionSeconds, 1, -1 do
		State.set("Subtitle", "Tape " .. Config.Tape.Number .. " begins in " .. i .. "...")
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
	Tape.init()
	PlayerService.init(map)
	Ghost.init(map)
	Intercom.init(map)
	setupFlavour()
	setupLamp()

	-- Taken or hiding: the oil tin drops
	PlayerService.DownedChanged.Event:Connect(function(player, isDowned)
		if isDowned then
			Items.dropCarried(player)
		end
	end)
	Hide.Entered.Event:Connect(function(player)
		Items.dropCarried(player, Hide.getExitPosition(player))
	end)

	-- Stared at her through the camera for too long (the client measures it)
	local lastStare: { [Player]: number } = {}
	State.Remotes.Stared.OnServerEvent:Connect(function(player)
		local now = os.clock()
		if State.get("Phase") ~= "Playing" or now - (lastStare[player] or 0) < Config.Stare.CooldownSeconds then
			return
		end
		lastStare[player] = now
		Ghost.onStared(player)
	end)

	-- No-look-back run (Tape 3): the client says "I looked back"; only counts while it is on
	State.Remotes.LookedBack.OnServerEvent:Connect(function(player)
		if State.get("RunDir") == nil or State.get("Phase") ~= "Playing" or roundOver then
			return
		end
		if not player:GetAttribute("Downed") then
			PlayerService.down(player, Ghost.getModel())
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastStare[player] = nil
	end)

	Items.Collected.Event:Connect(function(name, player)
		updateObjectives()
		if Items.hasAll() then
			State.scareAll("pickup_all")
			State.notifyAll("You have the key, oil, and matches! Light the kuthu vilakku — she is coming!", "scare")
		elseif name == "Key" then
			State.notifyAll("The pooja room door can be opened now.", "info")
		elseif name == "Oil" then
			State.notifyAll(player.DisplayName .. " poured the oil into the lamp.", "info")
		end
	end)

	PlayerService.DownedChanged.Event:Connect(function()
		if State.get("Phase") ~= "Playing" or roundOver then
			return
		end
		task.defer(function()
			local standing, total = PlayerService.countStanding()
			if total > 0 and standing == 0 then
				finishRound("caught")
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
