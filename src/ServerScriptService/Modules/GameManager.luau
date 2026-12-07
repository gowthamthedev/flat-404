-- GameManager: runs the nights (only in a game server; a lobby server runs Lobby.luau instead,
-- see ServerMode.luau).
--
--   Intermission -> players gather in the corridor, countdown (the first one waits until the
--                   whole room from the lobby has arrived, Party.luau)
--   Playing      -> 8:45 PM: explore the dark flat
--                   9:00 PM: the TV turns itself on, the serial plays,
--                            the front door slams shut, SHE wakes up
--                   do her routines (RoutineManager: find the key, the oil, and 3-6
--                   random ones like boiling the milk), find the matches; the last
--                   routine unlocks the pooja room; light the pooja lamp
--   Ended        -> win (lamp lit) or lose (everyone caught / midnight)
--
-- Every other module is a "service" that this file wires together.

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local Reach = require(Shared:WaitForChild("Reach"))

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
local StoreShift = require(Modules:WaitForChild("StoreShift"))
local RoutineManager = require(Modules:WaitForChild("RoutineManager"))
local Settings = require(Modules:WaitForChild("Settings"))
local Party = require(Modules:WaitForChild("Party"))
local Storm = require(Modules:WaitForChild("Storm"))
local Admin = require(Modules:WaitForChild("Admin"))
local Scares = require(Modules:WaitForChild("Scares"))

local GameManager = {}

local map: Instance
local markers: Instance
local roundFolder: Folder
local lampLit = false
local tvStarted = false
local roundOver = false
local roundResult = ""
local clockSkip = 0
local tvThread: thread? = nil
local nightNumber = 0 -- counts nights, so a timer from an old night can tell it is stale
local reviveToken = 0 -- cancels an earlier everyone-dead timer if someone revives
local roomArrived = false -- the first intermission waits for the whole room from the lobby (Party)
local nextPhantomAt = math.huge
local holdingLamp: { [Player]: boolean } = {}

local function getPhase(): { [string]: any }
	local idx = State.get("NightPhase") or 1
	return (Config.Phases and Config.Phases[idx]) or {}
end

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
	Storm.setupSky("Game")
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
			local display = if sign.Name == "13" then "4" else sign.Name
			label.TextColor3 = Color3.fromRGB(230, 220, 190)
			label.Text = display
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
		prompt.Name = "FlavourPrompt" -- a routine can switch it off for the night (ctx.muteFlavour)
		prompt.ActionText = action
		prompt.ObjectText = object
		prompt.MaxActivationDistance = 7
		prompt.RequiresLineOfSight = false
		prompt.Parent = part
		local cooldown = 0
		prompt.Triggered:Connect(function(player)
			if os.clock() < cooldown or not Reach.allowed(player, prompt) then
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
		"An old voice trembles behind the chain lock: \"Keep Paati's lamp lit before midnight...\"",
		"\"Never leave the threshold dark on Amavasai.\"",
		"Nobody answers. Only the scent of jasmine drifts under the door.",
	}, Config.Noise.Knock)
	addPrompt("NeighbourDoor_402", "Knock", "Flat 402", {
		"Behind the locked wood, muffled static hums—then quick footsteps and a bolt sliding shut.",
		"Heavy footsteps hurry away from the peephole. Then dead silence.",
		"A cold whisper through the keyhole: \"Keep your phone up if you want to see what's left in 404.\"",
	}, Config.Noise.Knock)
	addPrompt("NeighbourDoor_403", "Knock", "Flat 403", {
		"\"Nobody opens at night!\" a hoarse voice snaps. \"Go back inside!\"",
		"Fingernails drag once down the inside of the wood, then a heavy bolt locks.",
		"Nobody opens 403. Not at 1:30 AM. Not tonight.",
	}, Config.Noise.Knock)
	local liftTapped = false
	addPrompt("LiftDoor", "Call lift", "Lift", {
		"The lift chimes on Floor 13. Nobody steps out into the empty landing.",
		"A single silver kolusu taps once inside the dark shaft, then goes still.",
		"The steel gate hums, dead on the backup line.",
	}, nil, function()
		if not tvStarted and not liftTapped then
			liftTapped = true
			local liftPart = interact:FindFirstChild("LiftDoor")
			if liftPart and liftPart:IsA("BasePart") then
				SoundUtil.playOnce(liftPart, "KolusuSettle", { Volume = 0.45, RollOffMaxDistance = 30 })
			end
		end
	end)
	addPrompt("WallClock", "Look", "Wall clock", {
		"The clock is stopped at 1:30 AM. The glass is fogged from the inside.",
		"1:30 AM — the exact minute Flat 404 went silent.",
	}, nil, function(player)
		if not Config.Story.Guided and tvStarted and Ghost.isHunting() and math.random() < 0.35 then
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
	State.set("NightResult", result) -- read by NightReport (lamp finale card)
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
	prompt:SetAttribute("ReachRoom", "Pooja") -- only from inside the pooja room (Shared/Reach.luau): not through the study's jaali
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
			and RoutineManager.allDone()
			and Scares.lampBeatReady()
			and inPoojaRoom(player)
	end

	prompt.PromptButtonHoldBegan:Connect(function(player)
		holdStart[player] = nil
		local now = os.clock()
		if canLight(player) then
			holdStart[player] = now
			holdingLamp[player] = true
			local catchCfg = Config.Catch or {}
			player:SetAttribute("LampGraceUntil", workspace:GetServerTimeNow() + (catchCfg.LampStartGraceSeconds or 3))
			if not Scares.playStoryBeat("Lamp", player, lamp.Position) then
				Ghost.onLampHold(lamp.Position)
			end
			if now - (lastAlarm[player] or 0) >= Config.Lamp.AlarmCooldownSeconds then
				lastAlarm[player] = now
				Noise.emit(lamp.Position, Config.Noise.Lamp)
			end
		end
	end)
	prompt.PromptButtonHoldEnded:Connect(function(player)
		holdingLamp[player] = nil
		player:SetAttribute("LampGraceUntil", nil)
	end)
	Players.PlayerRemoving:Connect(function(player)
		holdStart[player] = nil
		lastAlarm[player] = nil
		holdingLamp[player] = nil
	end)

	prompt.Triggered:Connect(function(player)
		holdingLamp[player] = nil
		player:SetAttribute("LampGraceUntil", nil)
		local started = holdStart[player]
		holdStart[player] = nil
		if State.get("Phase") ~= "Playing" or roundOver or lampLit or player:GetAttribute("Downed") then
			return
		end
		if not Reach.allowed(player, prompt) then
			return -- (the balcony is 3 studs from the lamp, through the pooja room's wall)
		end
		if State.get("TVDone") ~= true then
			State.notify(player, "An old brass kuthu vilakku. Dried jasmine petals ring its base. Paati said never leave it unlit on Amavasai.", "info")
			return
		end
		if not Items.hasAll() then
			State.notify(player, "The lamp is dry. You need the KEY, lamp OIL and a MATCHBOX.", "warn")
			return
		end
		if not RoutineManager.allDone() then
			State.notify(player, "The wick will not take. Her evening is not finished yet.", "warn")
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

local function updateObjectives()
	local tvDone = State.get("TVDone") == true
	local guided = Config.Story and Config.Story.Guided == true
	State.set("UrgentObjective", if tvDone then table.concat(RoutineManager.urgentLines(), "\n") else "")
	if not tvStarted then
		State.set(
			"Objective",
			"[  ] Step inside Flat 404\n[  ] Look around before 9:00 PM\n\nThe power is out. Turn on your phone torch."
		)
		return
	end
	if not tvDone then
		State.set("Objective", "[  ] Watch the TV in the hall")
		return
	end
	local lines = RoutineManager.lines()
	if guided and #lines == 0 and not RoutineManager.allDone() then
		table.insert(lines, "[  ] Listen to the flat")
	end
	if not guided or RoutineManager.allDone() then
		table.insert(lines, box(Items.has("Matches")) .. "Find a matchbox (shine your torch on the hall wall)")
		table.insert(lines, box(lampLit) .. "Light the kuthu vilakku before 12:00 AM")
	end
	if not guided and not RoutineManager.allDone() then
		table.insert(lines, "The pooja room opens when all her routines are done.")
	end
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
		TV.static()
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
	local pCount = math.max(1, #Players:GetPlayers())
	local guided = Config.Story and Config.Story.Guided == true
	Items.spawnRound(roundFolder, { preferStoreOil = guided })
	RoutineManager.pick(pCount) -- after the items: the key and oil routines glow them
	StoreShift.reset()
	nightNumber += 1
	reviveToken += 1
	lampLit = false
	tvStarted = false
	roundOver = false
	roundResult = ""
	clockSkip = 0
	nextPhantomAt = math.huge
	table.clear(holdingLamp)
	State.set("NightPhase", 1)
	State.set("TVDone", false)
	State.set("LockedIn", false)
	State.set("CutsceneBuffer", false)
	State.set("UrgentObjective", "")
	State.set("ReviveUntil", 0)
	-- The last routine unlocks it (RoutineManager.Done below); the key alone is not enough.
	Doors.setLocked("Door_Pooja", true, "Locked. Paati always kept the key somewhere cold...", function()
		if not Items.has("Key") then
			return false
		end
		local left = RoutineManager.remaining()
		if left > 0 then
			return false,
				"The key turns, but the door will not give. Her evening is not finished: "
					.. left
					.. (if left == 1 then " routine left." else " routines left.")
		end
		return true
	end)
end

local function runTVEvent()
	Scares.tryArrival(true)
	tvStarted = true
	State.set("LockedIn", true)
	updateObjectives()

	local interact = map:FindFirstChild("Interact")
	local tvScreen = interact and interact:FindFirstChild("TVScreen") :: BasePart?
	local dressing = map:FindFirstChild("Dressing")
	local sofa = dressing and dressing:FindFirstChild("WoodenSofa")
	local decor = map:FindFirstChild("Decor")
	local sofaBack = decor and decor:FindFirstChild("SofaBack")
	local spawn = markers:FindFirstChild("Spawn_Hall") :: BasePart?

	-- Pull anyone outside the hall TV area into the hall facing the CRT, then bolt Door_Front.
	local story = Config.Story
	local viewPos: Vector3? = if tvScreen then tvScreen.Position + tvScreen.CFrame.LookVector * story.TVViewDistance else nil
	local lookTarget = if tvScreen then tvScreen.Position else Vector3.zero
	for i, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and not player:GetAttribute("Downed") then
			Hide.leave(player)
			local right = if tvScreen then tvScreen.CFrame.RightVector else Vector3.zAxis
			local spread = right * ((i - (#Players:GetPlayers() + 1) / 2) * story.TVPlayerSpacing)
			local dest = if viewPos
				then Vector3.new(viewPos.X, 3, viewPos.Z) + spread
				elseif spawn then spawn.Position + Vector3.new(math.random(-2, 2), 3, math.random(-2, 2))
				else nil
			if dest then
				local flatLook = Vector3.new(lookTarget.X, dest.Y, lookTarget.Z)
				character:PivotTo(CFrame.lookAt(dest, flatLook))
			end
		end
	end
	Doors.setOpen("Door_Front", false)
	Doors.setLocked("Door_Front", true, "Locked.")
	local doorFolder = map:FindFirstChild("Doors")
	local front = doorFolder and doorFolder:FindFirstChild("Door_Front")
	if front and front:IsA("BasePart") then
		SoundUtil.playOnce(front, "KnobTurn", { Volume = 0.82, RollOffMaxDistance = 65 })
	end

	Ghost.spawn() -- she is in her lair, silent, while the broadcast plays
	local behindSofa: Vector3? = nil
	if sofa and sofa:IsA("PVInstance") then
		local sofaCF = sofa:GetPivot()
		behindSofa = sofaCF.Position - sofaCF.LookVector * story.SofaOffset
	elseif tvScreen and sofaBack and sofaBack:IsA("BasePart") then
		behindSofa = sofaBack.Position + tvScreen.CFrame.LookVector * story.SofaOffset
	elseif tvScreen then
		behindSofa = tvScreen.Position + tvScreen.CFrame.LookVector * story.SofaFallbackDistance
	end
	TV.playSerial(RoutineManager.ids())
	if roundOver then
		return
	end
	TV.static()
	if behindSofa then
		Scares.playStoryBeat("TV", nil, behindSofa, lookTarget)
	end
	local sofaSeconds = Scares.storyBeatRemaining()
	if sofaSeconds > 0 then
		task.wait(sofaSeconds)
	end
	if roundOver then
		return
	end
	State.set("TVDone", true)
	RoutineManager.begin()
	updateObjectives()
	Ghost.activate()
	Scares.start() -- world scares only run in the gaps between steps
	local phase = getPhase()
	local minP = phase.PhantomMinSeconds or Config.Scares.MinPhantomSeconds
	local maxP = phase.PhantomMaxSeconds or Config.Scares.MaxPhantomSeconds
	nextPhantomAt = os.clock() + math.random(minP, maxP)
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

	-- Opening film buffer: give players who watch the full film 45-60 s of calm exploration before 9:00 PM.
	local bufferSeconds = if nightNumber == 1 and Config.Cutscene.Enabled then (Config.Night.CutsceneBufferSeconds or 0) else 0
	if bufferSeconds > 0 then
		State.set("CutsceneBuffer", true)
		local bufferUntil = os.clock() + bufferSeconds
		while not roundOver and clockSkip == 0 and os.clock() < bufferUntil do
			if #Players:GetPlayers() == 0 then
				finishRound("empty")
				break
			end
			task.wait(0.2)
		end
		State.set("CutsceneBuffer", false)
		if not roundOver and clockSkip == 0 then
			State.notifyAll("Night 1. Your family's new flat: 404. The power is out.", "info")
		end
	end

	local clock = Config.Night.StartMinutes
	local acc = 0
	local last = os.clock()
	local beat10, beat11, beat1130 = false, false, false
	while not roundOver do
		task.wait(0.2)
		if not tvStarted then
			Scares.tryArrival()
		end
		local now = os.clock()
		acc += now - last
		last = now
		while acc >= Config.Night.SecondsPerGameMinute do
			acc -= Config.Night.SecondsPerGameMinute
			clock += 1
			State.set("Clock", clock)
		end
		if clockSkip > 0 then
			clock += clockSkip
			clockSkip = 0
			State.set("Clock", clock)
		end
		if not tvStarted and not roundOver and clock >= Config.Night.TVMinutes then
			tvThread = task.spawn(runTVEvent)
		end
		if not Config.Story.Guided and State.get("TVDone") == true and not roundOver and now >= nextPhantomAt then
			local candidates: { Player } = {}
			for _, p in Players:GetPlayers() do
				local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if root and isInsideFlat(root.Position) and Scares.canFirePhantom(p) then
					table.insert(candidates, p)
				end
			end
			if #candidates > 0 then
				local victim = candidates[math.random(1, #candidates)]
				State.scare(victim, "phantom")
				Scares.recordPhantomScare(victim)
				local phase = getPhase()
				local minP = phase.PhantomMinSeconds or Config.Scares.MinPhantomSeconds
				local maxP = phase.PhantomMaxSeconds or Config.Scares.MaxPhantomSeconds
				nextPhantomAt = now + math.random(minP, maxP)
			else
				nextPhantomAt = now + (Config.Scares.RetrySeconds or 8)
			end
		end
		if not beat10 and clock >= 22 * 60 then
			beat10 = true
			State.set("NightPhase", 2)
			State.notifyAll("10:00 PM — The flat turns ice cold. She is moving faster now.", "scare")
		elseif not beat11 and clock >= 23 * 60 then
			beat11 = true
			State.set("NightPhase", 3)
			State.notifyAll("11:00 PM — " .. ((Config.Story and Config.Story.ChannelName) or "Nizhal TV") .. " static swells. Midnight is close!", "scare")
		elseif not beat1130 and clock >= 23 * 60 + 30 then
			beat1130 = true
			TV.setStaticVolume(Config.Night.LateStaticVolume or 0.85)
			State.notifyAll("11:30 PM — Thirty minutes until midnight. Light the kuthu vilakku!", "warn")
		end
		if clock >= Config.Night.EndMinutes then
			finishRound("midnight")
		end
		if #Players:GetPlayers() == 0 then
			finishRound("empty")
		end
	end
end

local function endNight()
	cancelTV()
	RoutineManager.stop()
	Scares.stop()
	if roundResult ~= "win" then
		-- Stop her hunting during the end screen (banish handles the win).
		Ghost.freeze()
	end
	Hide.resetAll()
	State.set("Phase", "Ended")
	updateObjectives()
	if roundResult == "win" then
		Ghost.banish()
		Lights.setFlatPower(true)
		TV.off()
		State.set("Title", "NIGHT 1 SURVIVED")
		State.set("Subtitle", "Paati's lamp burns.")
		task.delay(1.2, function()
			local interact = map and map:FindFirstChild("Interact")
			local door403 = interact and interact:FindFirstChild("NeighbourDoor_403")
			if door403 and door403:IsA("BasePart") then
				SoundUtil.playOnce(door403, "KnobTurn", { Volume = 0.7, RollOffMaxDistance = 120 })
			end
		end)
	elseif roundResult == "midnight" then
		State.set("Title", "MIDNIGHT")
		State.set("Subtitle", "The wick stayed cold.\nFlat 404 keeps you until tomorrow.")
	elseif roundResult == "caught" then
		State.set("Title", "SHE TOOK EVERYONE")
		State.set("Subtitle", "404 went quiet again.\n" .. ((Config.Story and Config.Story.ChannelName) or "Nizhal TV") .. " hums on in the empty hall.")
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
	RoutineManager.reset() -- a lost night's routines (and a fixed fuse's lights) are undone
	State.set("Objective", "")
	State.set("Title", "FLAT 404")
	while #Players:GetPlayers() == 0 do
		State.set("Subtitle", "Waiting for players...")
		task.wait(1)
	end
	if not roomArrived then
		roomArrived = true
		Party.waitForRoom(function(here, total)
			State.set("Subtitle", string.format("Waiting for your room... %d/%d", here, total))
		end)
	end
	for i = Config.Night.IntermissionSeconds, 1, -1 do
		State.set("Subtitle", "Night 1 begins in " .. i .. "...")
		task.wait(1)
	end
end

-- DEBUG / ADMIN HELPERS ----------------------------------------------------

function GameManager.debugAddMinutes(n: number)
	clockSkip += math.max(0, math.floor(n))
end

function GameManager.debugFinish(kind: string): boolean
	if State.get("Phase") ~= "Playing" or roundOver then
		return false
	end
	if kind == "lamp" or kind == "win" then
		lampLit = true
		Lights.setPoojaLamp(true)
		local interact = map and map:FindFirstChild("Interact")
		local lamp = interact and interact:FindFirstChild("PoojaLamp")
		if lamp and lamp:IsA("BasePart") then
			SoundUtil.playOnce(lamp, "LampLight", { Volume = 1 })
		end
		finishRound("win")
		return true
	elseif kind == "caught" or kind == "lose" then
		finishRound("caught")
		return true
	end
	return false
end

-- START -------------------------------------------------------------------

function GameManager.start()
	map = workspace:WaitForChild("Map")
	markers = map:WaitForChild("Markers")
	roundFolder = Instance.new("Folder")
	roundFolder.Name = "RoundItems"
	roundFolder.Parent = workspace

	setupLighting()
	Settings.init()
	Party.init()
	Noise.init()
	Lights.init(map)
	Doors.init(map)
	Hide.init(map)
	Items.init(map)
	TV.init(map)
	PlayerService.init(map)
	Ghost.init(map)
	StoreShift.init(map)
	RoutineManager.init(map)
	Admin.init()
	Scares.init(map)
	Scares.setExternalBusyCheck(function(player: Player): boolean
		return RoutineManager.isPlayerBusy(player) or holdingLamp[player] == true
	end)
	setupFlavour()
	setupLamp()

	local lampPart = map:WaitForChild("Interact"):WaitForChild("PoojaLamp") :: BasePart
	RoutineManager.Changed.Event:Connect(updateObjectives)
	-- the last routine is done: the pooja room door unlocks (after its "done" message has been read)
	RoutineManager.Done.Event:Connect(function()
		local night = nightNumber
		task.delay(Config.Routines.DoneDelaySeconds, function()
			if night ~= nightNumber or State.get("Phase") ~= "Playing" or roundOver then
				return
			end
			Doors.setLocked("Door_Pooja", false)
			Items.setCanCollect("Matches", true)
			local hints = Config.Story and Config.Story.StepHints
			if Items.hasAll() then
				State.notifyAll(
					(hints and hints.AfterChores_ReadyLamp)
						or "Her evening is done. The pooja room door has unlocked: light the lamp!",
					"scare"
				)
				Ghost.setFinale(lampPart.Position)
			else
				State.notifyAll(
					(hints and hints.AfterChores_NeedMatches)
						or "Her evening is done. Shine your torch on the hall wall for the matchbox.",
					"info"
				)
			end
			updateObjectives()
		end)
	end)
	Items.Collected.Event:Connect(function(name)
		updateObjectives()
		-- only the lamp's three items count: picking up a routine's item must not repeat this
		if Items.hasAll() and (name == "Key" or name == "Oil" or name == "Matches") then
			State.scareAll("pickup_all")
			if RoutineManager.allDone() then
				State.notifyAll("Light the kuthu vilakku before midnight.", "scare")
				Ghost.setFinale(lampPart.Position)
			end
		end
	end)

	PlayerService.DownedChanged.Event:Connect(function()
		if State.get("Phase") ~= "Playing" or roundOver then
			return
		end
		task.defer(function()
			if State.get("Phase") ~= "Playing" or roundOver then
				return
			end
			local standing, total = PlayerService.countStanding()
			if total > 0 and standing == 0 then
				if (State.get("ReviveUntil") or 0) > 0 then
					return
				end
				reviveToken += 1
				local token = reviveToken
				local night = nightNumber
				State.set("ReviveUntil", workspace:GetServerTimeNow() + Config.Player.ReviveWindowSeconds)
				task.delay(Config.Player.ReviveWindowSeconds, function()
					if token ~= reviveToken or night ~= nightNumber or State.get("Phase") ~= "Playing" or roundOver then
						return
					end
					local nowStanding, nowTotal = PlayerService.countStanding()
					if nowTotal > 0 and nowStanding == 0 then
						finishRound("caught")
					end
				end)
			elseif (State.get("ReviveUntil") or 0) > 0 then
				reviveToken += 1
				State.set("ReviveUntil", 0)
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
