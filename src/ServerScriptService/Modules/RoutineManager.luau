-- RoutineManager: Valli's evening. Every night the team must finish a set of her routines
-- (find the key, the lamp oil, boil the milk, shut the windows...) before the pooja room opens.
--
-- Each routine is one ModuleScript in Modules/Routines/. Adding a routine never needs a change
-- here or in GameManager: drop a module in that folder. A routine module returns:
--
--   {
--       Id = "Milk",                 -- unique; Config.Routines[Id] (if any) becomes ctx.config
--       Label = "Boil the milk",     -- the objectives line
--       Where = "Kitchen",           -- optional, shown after the label
--       Always = false,              -- true: in every night (the key and the oil)
--       Weight = 1,                  -- optional: how often it is drawn (default 1)
--       Order = 30,                  -- optional: its place in the objectives list (low first)
--       Setup = function(ctx) end,   -- required: build its prompts / parts / glow for tonight
--       Begin = function(ctx) end,   -- optional: the serial is over, the night is live
--       Cleanup = function(ctx) end, -- optional: undo anything ctx does not track itself
--   }
--
-- The night:
--   pick(playerCount)  start of the night: every Always routine, then random ones (by Weight)
--                      until there are Config.Routines.PerRun[playerCount]. Runs each Setup.
--   begin()            the TV serial is over: routine prompts switch on, Begin runs.
--   stop()             the night is over (win or lose): prompts switch off, timers stop.
--   reset()            before the next night: everything a routine made is destroyed.
-- A routine calls ctx.complete(player) when it is done. When all are done, Done fires (the
-- pooja room door opens, GameManager).
--
-- ctx (one per routine per night) tracks what it makes, so reset() can undo all of it:
--   ctx.config, ctx.map, ctx.Config, ctx.State, ctx.Noise, ctx.Items, ctx.Lights, ctx.SoundUtil,
--   ctx.PlayerService
--   ctx.marker(name) / ctx.interactPart(name)   a Map.Markers / Map.Interact part (errors if missing;
--                                              tools/stuckcheck.py checks these are reachable)
--   ctx.dressing(name)                         a Blender prop in Map.Dressing, or nil (Studio only)
--   ctx.decor(room, name)                      a piece of furniture in Map.Decor/<room> (tools/furnish.py), or nil
--   ctx.part(props)                            a new anchored, non-colliding part in this routine's folder
--   ctx.folder                                 that folder (workspace.Routines.<Id>), destroyed at reset()
--   ctx.glow(target)                           the gold glow on a part or model
--   ctx.glowDecor(room, name, partName?)       the glow on the biggest part of a Map.Decor piece
--                                              (or on the Blender prop that has replaced it)
--   ctx.clue(plate, text, opts?)               gold writing on a Map.Markers plate (its name)
--                                              or on any part; opts = { face, font, rotation }
--   ctx.track(instance)                        destroyed at reset() (things parented outside the folder)
--   ctx.prompt(parent, opts, onTrigger)        a ProximityPrompt the server validates (below)
--   ctx.muteFlavour(part)                      switches off a part's own story prompt (WallClock)
--   ctx.whenItem(itemName, fn)                 fn(player) when the team picks up that item
--   ctx.connect(signal, fn)                    a connection undone by reset()
--   ctx.delay(seconds, fn, evenIfDone?)        a timer; fn only runs while the night is live and
--                                              (unless evenIfDone) this routine is not done yet
--   ctx.onCleanup(fn)                          fn runs at reset()
--   ctx.notifyNear(position, studs, text, style, except?)  (except: a player who already got a message)
--   ctx.setProgress(text)                      e.g. "1/3" after the objectives line
--   ctx.complete(player?, message?)            done! message false = silent (item routines)
--   ctx.isLive() (live night, not done), ctx.isDone(), ctx.isNightLive() (live night, done or not)
--
-- Prompts: opts = { action, object, hold, key, gamepadKey, distance }. The server checks every trigger:
-- the night is live, the routine is not done, the prompt is wanted (handle.want), the player is
-- standing, not hiding, near the prompt, and held it long enough (server-timed). The handle:
--   handle.want(on)        show it or not (e.g. the fuse board only while the team has the wire)
--   handle.set(opts)       change action / object / hold

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local Reach = require(Shared:WaitForChild("Reach"))
local MaterialVariants = require(Shared:WaitForChild("MaterialVariants"))
local Modules = script.Parent
local State = require(Modules:WaitForChild("State"))
local Noise = require(Modules:WaitForChild("Noise"))
local Items = require(Modules:WaitForChild("Items"))
local Lights = require(Modules:WaitForChild("Lights"))
local PlayerService = require(Modules:WaitForChild("PlayerService"))
local Scares = require(Modules:WaitForChild("Scares"))
local Ghost = require(Modules:WaitForChild("Ghost"))

local RoutineManager = {}
RoutineManager.Changed = Instance.new("BindableEvent") -- a routine was done or made progress
RoutineManager.Done = Instance.new("BindableEvent") -- every routine tonight is done

type Def = {
	Id: string,
	Label: string,
	Where: string?,
	Always: boolean?,
	Weight: number?,
	Order: number?,
	Setup: (any) -> (),
	Begin: ((any) -> ())?,
	Cleanup: ((any) -> ())?,
}

type Handle = {
	prompt: ProximityPrompt,
	wanted: boolean,
	hold: number,
	want: (boolean) -> (),
	set: ({ [string]: any }) -> (),
	clearHold: (() -> ())?,
}

type Run = {
	def: Def,
	ctx: any,
	active: boolean, -- false once reset() has undone it
	stepActive: boolean, -- true when this step is currently unlocked (all at once if not Guided)
	done: boolean,
	beatPlayed: boolean,
	beatPending: boolean,
	spotPos: Vector3?,
	progress: string?,
	urgent: string?,
	folder: Folder,
	prompts: { Handle },
	glows: { Highlight },
	clues: { SurfaceGui },
	instances: { Instance }, -- made outside the folder (clue SurfaceGuis on markers)
	conns: { RBXScriptConnection },
	threads: { thread },
	cleanups: { () -> () },
}

local defs: { Def } = {}
local running: { Run } = {}
local live = false
local doneFired = false
local storyComplete = false
local roundToken = 0
local suppressBeats = false
local map: Instance
local markers: Instance
local interact: Instance
local rootFolder: Folder
local holdingPrompts: { [Player]: number } = {}
local playerBusyUntil: { [Player]: number } = {}

local function warnf(fmt: string, ...)
	warn("RoutineManager: " .. string.format(fmt, ...))
end

-- LOADING ------------------------------------------------------------------------

local function loadDefs()
	local folder = Modules:WaitForChild("Routines")
	local seen = {}
	for _, module in folder:GetChildren() do
		if not module:IsA("ModuleScript") then
			continue
		end
		local ok, def = pcall(require, module)
		if not ok then
			warnf("Routines.%s failed to load: %s", module.Name, tostring(def))
			continue
		end
		if type(def) ~= "table" or type(def.Id) ~= "string" or type(def.Label) ~= "string" or type(def.Setup) ~= "function" then
			warnf("Routines.%s needs Id, Label and Setup; skipped", module.Name)
			continue
		end
		if seen[def.Id] then
			warnf("two routines use the Id %q; Routines.%s skipped", def.Id, module.Name)
			continue
		end
		seen[def.Id] = true
		table.insert(defs, def)
	end
	table.sort(defs, function(a, b)
		return a.Id < b.Id -- GetChildren order is not fixed; this keeps the draw fair and repeatable
	end)
end

-- HELPERS -------------------------------------------------------------------------

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function positionOf(inst: Instance): Vector3?
	if inst:IsA("BasePart") then
		return inst.Position
	elseif inst:IsA("Attachment") then
		return inst.WorldPosition
	elseif inst:IsA("Model") then
		return inst:GetPivot().Position
	end
	return nil
end

local function remaining(): number
	local left = 0
	for _, run in running do
		if not run.done then
			left += 1
		end
	end
	return left
end

local function isGuided(): boolean
	return Config.Story ~= nil and Config.Story.Guided == true
end

local function stepOrderIndex(id: string): number
	local order = Config.Story and Config.Story.StepOrder
	if typeof(order) == "table" then
		local idx = table.find(order, id)
		if idx then
			return idx
		end
	end
	return 1000
end

local function refreshPrompts(run: Run)
	for _, handle in run.prompts do
		local enable = live and run.active and run.stepActive and not run.done and handle.wanted
		if not enable and handle.clearHold then
			handle.clearHold()
		end
		handle.prompt.Enabled = enable
	end
end

local function setStepClues(run: Run, on: boolean)
	for _, glow in run.glows do
		if glow.Parent then
			glow.Enabled = on and not run.done
		end
	end
	for _, clue in run.clues do
		if clue.Parent then
			clue.Enabled = on and not run.done
		end
	end
end

local function clearGlows(run: Run)
	for _, glow in run.glows do
		glow:Destroy()
	end
	table.clear(run.glows)
	for _, clue in run.clues do
		clue.Enabled = false
	end
end

-- Hunt rhythm state (see HUNT RHYTHM below).
local washingBeatPlayed = false
local fillerToken = 0
local rhythmStarted = false -- the clock step is done
local inHuntMoment = false
local beatHold = false -- a story beat is playing: she stays away
local huntToken = 0
local firstHideDone = false
local huntLine = ""
local phaseConn: RBXScriptConnection? = nil

local function activateStep(idx: number, announceHint: boolean?)
	local run = running[idx]
	if not run or not run.active or run.done or run.stepActive then
		return
	end
	run.stepActive = true
	setStepClues(run, true)
	refreshPrompts(run)
	if run.def.Id == "Key" or run.def.Id == "Oil" then
		Items.setCanCollect(run.def.Id, true)
	end
	if run.def.Begin then
		local ok, err = pcall(run.def.Begin, run.ctx)
		if not ok then
			warnf("routine %s Begin failed: %s", run.def.Id, tostring(err))
		end
	end
	if rhythmStarted then
		local hr = Config.HuntRhythm
		local token = roundToken
		fillerToken += 1
		local slot = fillerToken
		State.set("ChoreFillerToken", slot)
		for _, player in Players:GetPlayers() do
			if math.random() < hr.RoomPeekChance then
				local delays = hr.RoomPeekDelaySeconds
				task.delay(delays[1] + math.random() * (delays[2] - delays[1]), function()
					if token == roundToken and live and run.stepActive and not run.done and not inHuntMoment
						and not beatHold and player.Parent then
						Scares.tryFiller(player, washingBeatPlayed, workspace:GetServerTimeNow() + hr.FillerWindowSeconds, slot)
					end
				end)
			end
		end
	end
	if announceHint then
		local hints = Config.Story and Config.Story.StepHints
		local hint = hints and hints[run.def.Id]
		if typeof(hint) == "string" and hint ~= "" then
			State.notifyAll(hint, "info")
		end
	end
	RoutineManager.Changed:Fire()
end

-- HUNT RHYTHM -----------------------------------------------------------------------
-- From the clock step on (Config.Story.HuntAfterStep), every step goes: the chore -> its story beat (she keeps
-- away) -> "she's coming" (warning, "Hide!") -> a hunt moment (she searches the hiding spots) -> she leaves ->
-- the next step. Tune it in Config.HuntRhythm.

local function rhythmOn(): boolean
	local hr = Config.HuntRhythm
	return hr ~= nil and hr.Enabled == true and isGuided()
end

local function freeHuntNow(): boolean
	local hr = Config.HuntRhythm
	return (State.get("NightPhase") or 1) >= ((hr and hr.FreeHuntFromPhase) or 2)
end

-- Between hunt moments: she hunts during chores only from FreeHuntFromPhase on, never while a beat plays.
local function refreshStepHunting()
	if not rhythmOn() or not rhythmStarted or inHuntMoment or beatHold or not live or doneFired then
		return
	end
	local want = freeHuntNow()
	if Ghost.isHunting() ~= want then
		if want then
			Ghost.setHunting(true)
		else
			Ghost.holdForBeat()
		end
	end
end

-- Suspend hunting before dispatch, then start the hold timer from the dispatched beat.
local function playStepBeat(run: Run, player: Player?, pos: Vector3?)
	run.beatPlayed = true
	if not Config.Story.Beats[run.def.Id] then
		return
	end
	State.set("ChoreFillerToken", 0)
	local beatPos = pos or run.spotPos
	if not beatPos and player then
		local root = rootOf(player)
		beatPos = root and root.Position
	end
	local stepId = run.def.Id
	if not rhythmOn() or (not rhythmStarted and stepId ~= Config.Story.HuntAfterStep) then
		Scares.playStoryBeat(stepId, player, beatPos)
		return
	end

	local token = roundToken
	run.beatPending = true
	beatHold = true
	-- A test hunt may already be running when the chore is finished.
	local huntTimeout = os.clock() + Config.HuntRhythm.WarnSeconds + Config.HuntRhythm.HuntMaxSeconds + Config.HuntRhythm.BusyExtraSeconds + 2
	while inHuntMoment and token == roundToken and live and os.clock() < huntTimeout do
		task.wait()
	end
	if token == roundToken and live then
		Ghost.holdForBeat()
		local giveUpAt = os.clock() + 15 -- never let a stuck ghost state stop the story
		while Ghost.beatBlocked() and token == roundToken and live and os.clock() < giveUpAt do
			task.wait()
		end
	end
	run.beatPending = false
	if token ~= roundToken or not live or not run.active then
		return
	end
	local played = Scares.playStoryBeat(stepId, player, beatPos)
	if played and stepId == "Washing" then
		washingBeatPlayed = true
	end
	-- Completion keeps the ghost held through the aftermath. An unfinished step can resume free hunting.
	task.delay(Scares.storyBeatRemaining() + 0.5, function()
		if token == roundToken and not run.done then
			beatHold = false
			refreshStepHunting()
		end
	end)
end

local function hidePart(): BasePart?
	local hr = Config.HuntRhythm
	local part = interact and interact:FindFirstChild((hr and hr.HighlightPart) or "Cot")
	if part and part:IsA("Model") then
		return part.PrimaryPart or part:FindFirstChildWhichIsA("BasePart", true)
	end
	return if part and part:IsA("BasePart") then part else nil
end

-- "She's coming": warn, tell everyone to hide, let her hunt for a while, then send her away and call `done`.
local function runHuntMoment(done: () -> ())
	local hr = Config.HuntRhythm
	huntToken += 1
	local myHunt, token = huntToken, roundToken
	local function valid(): boolean
		return myHunt == huntToken and token == roundToken and live
	end
	inHuntMoment = true
	State.set("ChoreFillerToken", 0)
	beatHold = false
	local first = not firstHideDone
	firstHideDone = true
	huntLine = if first then hr.FirstHideText else hr.HideText
	RoutineManager.Changed:Fire()

	-- the warning: anklets running toward the flat, the lights stutter, a door creaks
	local hall = markers and markers:FindFirstChild("Spawn_Hall")
	local hallPos = if hall and hall:IsA("BasePart") then hall.Position else Vector3.zero
	local front = map and map:FindFirstChild("Doors") and map.Doors:FindFirstChild("Door_Front")
	local soundAt: Instance = if front and front:IsA("BasePart") then front else (hall or workspace)
	SoundUtil.playOnce(soundAt, hr.WarnCue, { Volume = hr.WarnVolume, RollOffMaxDistance = 90 })
	Lights.flickerNear(hallPos, hr.FlickerRadius)
	task.delay(hr.WarnSeconds * 0.5, function()
		if valid() then
			SoundUtil.playOnce(soundAt, hr.CreakCue, { Volume = hr.CreakVolume, RollOffMaxDistance = 90 })
		end
	end)
	local glow: Highlight? = nil
	local cot = if first then hidePart() else nil
	if cot then
		local h = Instance.new("Highlight")
		h.Name = "HideHere"
		h.Adornee = (cot:FindFirstAncestorOfClass("Model") or cot) :: Instance
		h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		h.FillColor = hr.HighlightColor
		h.FillTransparency = 0.8
		h.OutlineColor = hr.HighlightColor
		h.OutlineTransparency = 0.15
		h.Parent = cot
		glow = h
		task.delay(hr.HighlightSeconds, function()
			h:Destroy()
		end)
	end

	local function finish()
		if glow then
			glow:Destroy()
		end
		if myHunt == huntToken then
			inHuntMoment = false
			huntLine = ""
			RoutineManager.Changed:Fire()
		end
	end

	task.delay(hr.WarnSeconds, function()
		if not valid() then
			finish()
			return
		end
		Ghost.beginHuntMoment()
		local started = os.clock()
		while valid() do
			task.wait(0.5)
			local t = os.clock() - started
			local busy = Ghost.huntBusy()
			if (t >= hr.HuntMinSeconds and not busy) or t >= hr.HuntMaxSeconds + hr.BusyExtraSeconds then
				break
			end
			if t >= hr.HuntMaxSeconds and not busy then
				break
			end
		end
		if not valid() then
			finish()
			return
		end
		Ghost.endHuntMoment(doneFired or freeHuntNow())
		finish()
		done()
	end)
end

local function waitForBeat(token: number, minimum: number): boolean
	local earliest = os.clock() + minimum
	local deadline = os.clock() + math.max(minimum, Scares.storyBeatRemaining()) + Config.Story.RevealTailSeconds + Config.Story.TextAfterHitSeconds + 0.5
	while token == roundToken and live and os.clock() < deadline
		and (os.clock() < earliest or Scares.storyBeatRemaining() > 0) do
		task.wait(0.1)
	end
	return token == roundToken and live
end

local function checkAllDone()
	if doneFired or #running == 0 or remaining() > 0 then
		return
	end
	doneFired = true
	if isGuided() and not suppressBeats then
		local token = roundToken
		task.spawn(function()
			if waitForBeat(token, 0) then
				if rhythmOn() and rhythmStarted then
					beatHold = false
					Ghost.setHunting(true)
				end
				storyComplete = true
				RoutineManager.Done:Fire()
				RoutineManager.Changed:Fire()
			end
		end)
	else
		storyComplete = true
		RoutineManager.Done:Fire()
	end
end

-- CONTEXT -------------------------------------------------------------------------

local function makeContext(run: Run)
	local def = run.def
	local ctx = {}
	ctx.id = def.Id
	ctx.config = (Config.Routines :: any)[def.Id] or {}
	ctx.map = map
	ctx.Config = Config
	ctx.State = State
	ctx.Noise = Noise
	ctx.Items = Items
	ctx.Lights = Lights
	ctx.SoundUtil = SoundUtil
	ctx.PlayerService = PlayerService
	ctx.folder = run.folder -- workspace.Routines.<Id>: anything parented here is destroyed at reset()

	function ctx.isLive(): boolean
		return live and run.active and run.stepActive and not run.done
	end

	function ctx.isNightLive(): boolean
		return live and run.active
	end

	function ctx.isDone(): boolean
		return run.done
	end

	function ctx.marker(name: string): BasePart
		local part = markers:FindFirstChild(name)
		if not part then
			error(string.format("routine %s: Map.Markers.%s is missing", def.Id, name))
		end
		if not run.spotPos then
			run.spotPos = (part :: BasePart).Position
		end
		return part :: BasePart
	end

	function ctx.interactPart(name: string): BasePart
		local part = interact:FindFirstChild(name)
		if not part then
			error(string.format("routine %s: Map.Interact.%s is missing", def.Id, name))
		end
		if not run.spotPos then
			run.spotPos = (part :: BasePart).Position
		end
		return part :: BasePart
	end

	function ctx.dressing(name: string): Instance?
		local dressing = map:FindFirstChild("Dressing")
		return dressing and dressing:FindFirstChild(name)
	end

	function ctx.decor(room: string, name: string): Instance?
		local decor = map:FindFirstChild("Decor")
		local roomFolder = decor and decor:FindFirstChild(room)
		return roomFolder and roomFolder:FindFirstChild(name)
	end

	function ctx.part(props: { [string]: any }): BasePart
		local part = Instance.new("Part")
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.SmoothPlastic
		for key, value in props do
			(part :: any)[key] = value
		end
		if props.MaterialVariant == nil then -- look like the map's parts of the same material
			part.MaterialVariant = MaterialVariants.Defaults[part.Material.Name] or ""
		end
		part.Parent = run.folder
		return part
	end

	function ctx.glow(target: Instance?): Highlight?
		if not target or run.done then
			return nil
		end
		local glow = Instance.new("Highlight")
		glow.Name = "RoutineGlow"
		glow.Adornee = target
		glow.FillColor = Config.Routines.GlowColor
		glow.FillTransparency = 0.72
		glow.OutlineColor = Config.Routines.GlowColor
		glow.OutlineTransparency = 0.1
		glow.DepthMode = Enum.HighlightDepthMode.Occluded
		glow.Enabled = run.stepActive
		glow.Parent = run.folder
		table.insert(run.glows, glow)
		return glow
	end

	function ctx.track(inst: Instance)
		table.insert(run.instances, inst)
	end

	-- A Decor piece is a Folder of parts and a Highlight needs a part or a model: glow its
	-- biggest part (or its biggest part called partName).
	function ctx.glowDecor(room: string, name: string, partName: string?): Highlight?
		local piece = ctx.decor(room, name)
		if not piece then
			return nil
		end
		local best: BasePart? = nil
		local volume = 0
		for _, p in piece:GetDescendants() do
			if p:IsA("BasePart") and (partName == nil or p.Name == partName) then
				local v = p.Size.X * p.Size.Y * p.Size.Z
				if v > volume then
					best, volume = p, v
				end
			end
		end
		-- A piece that has a Blender prop now: tools/studio/dress-props.luau made its blocks
		-- invisible (attribute DressOldTransparency) and put the prop in Map.Dressing. Glow the
		-- prop that stands where the block is.
		if best and best:GetAttribute("DressOldTransparency") ~= nil then
			local dressing = map:FindFirstChild("Dressing")
			local nearest: Model? = nil
			local distance = 3
			for _, model in if dressing then dressing:GetChildren() else {} do
				if model:IsA("Model") then
					local d = (model:GetBoundingBox().Position - best.Position).Magnitude
					if d < distance then
						nearest, distance = model, d
					end
				end
			end
			if nearest then
				return ctx.glow(nearest)
			end
		end
		return ctx.glow(best)
	end

	function ctx.clue(target: string | BasePart, text: string, opts: { [string]: any }?): SurfaceGui
		local o = opts or {}
		local plate = if type(target) == "string" then ctx.marker(target) else target
		local gui = Instance.new("SurfaceGui")
		gui.Name = "RoutineClue"
		gui.Face = o.face or Enum.NormalId.Front
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 40
		gui.LightInfluence = 0
		gui.Brightness = 1.4
		gui.Enabled = run.stepActive
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = o.font or Enum.Font.PermanentMarker
		label.TextScaled = true
		label.TextColor3 = Config.Routines.GlowColor
		label.Text = text
		label.Rotation = o.rotation or -3
		label.Parent = gui
		gui.Parent = plate
		table.insert(run.clues, gui)
		table.insert(run.instances, gui)
		return gui
	end

	function ctx.connect(signal: RBXScriptSignal, fn: (...any) -> ()): RBXScriptConnection
		local conn = signal:Connect(fn)
		table.insert(run.conns, conn)
		return conn
	end

	function ctx.delay(seconds: number, fn: () -> (), evenIfDone: boolean?)
		-- drop finished timers so a repeating one (ctx.delay inside its own fn) does not pile up
		for i = #run.threads, 1, -1 do
			if coroutine.status(run.threads[i]) == "dead" then
				table.remove(run.threads, i)
			end
		end
		table.insert(
			run.threads,
			task.delay(seconds, function()
				if (evenIfDone and ctx.isNightLive()) or ctx.isLive() then
					fn()
				end
			end)
		)
	end

	function ctx.onCleanup(fn: () -> ())
		table.insert(run.cleanups, fn)
	end

	function ctx.whenItem(itemName: string, fn: (Player?, string?) -> ())
		ctx.connect(Items.Collected.Event, function(name, player, message)
			if name == itemName and run.active then
				fn(player, message)
			end
		end)
	end

	-- A part's own story prompt (GameManager names them "FlavourPrompt") would take the same
	-- key as this routine's prompt (one prompt per key shows); switch it off for tonight.
	function ctx.muteFlavour(part: Instance)
		local flavour = part:FindFirstChild("FlavourPrompt")
		if flavour and flavour:IsA("ProximityPrompt") then
			flavour.Enabled = false
			ctx.onCleanup(function()
				flavour.Enabled = true
			end)
		end
	end

	-- (a second message at the same moment replaces the first on screen: pass `except` for a
	-- player who was just told something else)
	function ctx.notifyNear(position: Vector3, studs: number, text: string, style: string?, except: Player?)
		for _, player in Players:GetPlayers() do
			local root = rootOf(player)
			if player ~= except and root and (root.Position - position).Magnitude <= studs then
				State.notify(player, text, style)
			end
		end
	end

	function ctx.setProgress(text: string?)
		if run.progress ~= text then
			run.progress = text
			RoutineManager.Changed:Fire()
		end
	end

	function ctx.setUrgent(text: string?)
		if run.urgent ~= text then
			run.urgent = text
			RoutineManager.Changed:Fire()
		end
	end

	function ctx.markBusy(player: Player?, seconds: number)
		if not player then
			return
		end
		if seconds <= 0 then
			playerBusyUntil[player] = nil
		else
			playerBusyUntil[player] = math.max(playerBusyUntil[player] or 0, os.clock() + seconds)
		end
	end

	function ctx.markBusyNear(position: Vector3, studs: number, seconds: number)
		local untilTime = os.clock() + seconds
		for _, player in Players:GetPlayers() do
			local root = rootOf(player)
			if root and (root.Position - position).Magnitude <= studs then
				playerBusyUntil[player] = math.max(playerBusyUntil[player] or 0, untilTime)
			end
		end
	end

	function ctx.triggerBeat(player: Player?, pos: Vector3?): boolean
		if not isGuided() or run.beatPlayed or suppressBeats or not ctx.isLive() then
			return false
		end
		task.spawn(playStepBeat, run, player, pos)
		return true
	end

	function ctx.complete(player: Player?, message: (string | boolean)?)
		if run.done or not run.active then
			return
		end
		run.done = true
		State.set("ChoreFillerToken", 0)
		run.stepActive = false
		run.progress = nil
		run.urgent = nil
		if player then
			playerBusyUntil[player] = nil
		end
		clearGlows(run)
		refreshPrompts(run)
		local completionText: string? = nil
		if message ~= false then
			local left = remaining()
			local text = if type(message) == "string"
				then message
				else (if player then player.DisplayName .. " finished: " else "Done: ") .. def.Label .. "."
			if left > 0 and not isGuided() then
				text ..= " " .. left .. (if left == 1 then " routine left." else " routines left.")
			end
			completionText = text
		end

		if isGuided() and not suppressBeats then
			local token = roundToken
			if not run.beatPlayed then
				playStepBeat(run, player)
			end
			local pendingLimit = os.clock() + 65
			while run.beatPending and token == roundToken and live and os.clock() < pendingLimit do
				task.wait()
			end
			if token ~= roundToken or not live or not run.active then
				return
			end
			local text = completionText
			if text then
				task.spawn(function()
					if not waitForBeat(token, 0) then
						return
					end
					if token == roundToken and live then
						State.notifyAll(text, "info")
					end
				end)
			end
			if def.Id == Config.Story.HuntAfterStep and rhythmOn() then
				rhythmStarted = true -- the hunt moments begin after this step's beat (the door slam)
			elseif def.Id == Config.Story.HuntAfterStep and not Ghost.isHunting() then
				task.delay(Scares.storyBeatRemaining(), function()
					if token == roundToken and live and run.active then
						Ghost.setHunting(true)
					end
				end)
			end
			local nextIdx: number? = nil
			for i, r in running do
				if r.active and not r.done and not r.stepActive then
					nextIdx = i
					break
				end
			end
			if nextIdx then
				local doHunt = rhythmOn() and rhythmStarted
				local aftermath = 0
				if doHunt and Config.Story.Beats[def.Id] then
					local range = Config.HuntRhythm.AftermathSeconds
					aftermath = range[1] + math.random() * (range[2] - range[1])
					beatHold = true
					Ghost.holdForBeat()
				end
				task.spawn(function()
					if not waitForBeat(token, Config.Story.StepAdvanceDelaySeconds) then
						return
					end
					if aftermath > 0 then
						task.wait(aftermath)
					end
					if token ~= roundToken or not live then
						return
					end
					local function advance()
						if token == roundToken and live then
							activateStep(nextIdx :: number, true)
						end
					end
					if doHunt then
						runHuntMoment(advance)
					elseif Scares.tryStoryGap(player) then
						task.delay(Config.Story.StepAdvanceDelaySeconds, advance)
					else
						advance()
					end
				end)
			end
		elseif completionText then
			State.notifyAll(completionText, "info")
		end

		RoutineManager.Changed:Fire()
		checkAllDone()
	end

	function ctx.prompt(parent: Instance, opts: { [string]: any }, onTrigger: (Player) -> ()): Handle
		local p = Instance.new("ProximityPrompt")
		p.Name = "RoutinePrompt"
		p.ActionText = opts.action or "Use"
		p.ObjectText = opts.object or ""
		p.HoldDuration = opts.hold or 0
		p.MaxActivationDistance = opts.distance or 7
		p.RequiresLineOfSight = false
		if opts.key then
			p.KeyboardKeyCode = opts.key
		end
		if opts.gamepadKey then
			p.GamepadKeyCode = opts.gamepadKey
		end
		p.Enabled = false
		p.Parent = parent

		local holdStart: { [Player]: number } = {}
		local holdingNow: { [Player]: boolean } = {}
		local function clearHold()
			table.clear(holdStart)
			for player in holdingNow do
				local count = (holdingPrompts[player] or 1) - 1
				holdingPrompts[player] = if count > 0 then count else nil
			end
			table.clear(holdingNow)
		end

		local handle: Handle = {
			prompt = p,
			wanted = true,
			hold = opts.hold or 0,
			want = nil :: any,
			set = nil :: any,
			clearHold = clearHold,
		}
		function handle.want(on: boolean)
			handle.wanted = on
			refreshPrompts(run)
		end
		function handle.set(o: { [string]: any })
			if o.action ~= nil then
				p.ActionText = o.action
			end
			if o.object ~= nil then
				p.ObjectText = o.object
			end
			if o.hold ~= nil then
				local changed = o.hold ~= handle.hold
				handle.hold = o.hold
				p.HoldDuration = o.hold
				if changed then
					clearHold()
					if p.Enabled then
						-- Cycle Enabled so clients rebuild ProximityPrompt hold UI cleanly
						p.Enabled = false
						task.defer(refreshPrompts, run)
					end
				end
			end
		end

		ctx.connect(p.PromptButtonHoldBegan, function(player)
			holdStart[player] = os.clock()
			if not holdingNow[player] then
				holdingNow[player] = true
				holdingPrompts[player] = (holdingPrompts[player] or 0) + 1
			end
		end)
		ctx.connect(p.PromptButtonHoldEnded, function(player)
			if holdingNow[player] then
				holdingNow[player] = nil
				local count = (holdingPrompts[player] or 1) - 1
				holdingPrompts[player] = if count > 0 then count else nil
			end
		end)
		ctx.connect(Players.PlayerRemoving, function(player)
			holdStart[player] = nil
			if holdingNow[player] then
				holdingNow[player] = nil
				holdingPrompts[player] = nil
			end
		end)
		ctx.connect(p.Triggered, function(player)
			local started = holdStart[player]
			holdStart[player] = nil
			if not ctx.isLive() or not handle.wanted then
				return
			end
			if player:GetAttribute("Downed") or player:GetAttribute("Hidden") then
				return
			end
			local root = rootOf(player)
			local at = positionOf(parent)
			if not root or not at or (root.Position - at).Magnitude > p.MaxActivationDistance + 4 then
				return
			end
			if not Reach.allowed(player, p) then
				return -- no chore is done through a wall
			end
			-- the server times each hold itself, so a modified client can't skip it
			if handle.hold > 0 then
				if not started or os.clock() - started < handle.hold - Config.Routines.HoldToleranceSeconds then
					return
				end
			end
			onTrigger(player)
		end)

		table.insert(run.prompts, handle)
		refreshPrompts(run)
		return handle
	end

	return ctx
end

-- THE NIGHT -----------------------------------------------------------------------

local function undo(run: Run)
	run.active = false
	for _, thread in run.threads do
		if coroutine.status(thread) ~= "dead" then
			task.cancel(thread)
		end
	end
	for _, conn in run.conns do
		conn:Disconnect()
	end
	for i = #run.cleanups, 1, -1 do
		local ok, err = pcall(run.cleanups[i])
		if not ok then
			warnf("routine %s cleanup failed: %s", run.def.Id, tostring(err))
		end
	end
	if run.def.Cleanup then
		local ok, err = pcall(run.def.Cleanup, run.ctx)
		if not ok then
			warnf("routine %s Cleanup failed: %s", run.def.Id, tostring(err))
		end
	end
	for _, handle in run.prompts do
		handle.prompt:Destroy() -- prompts sit on map parts, outside the routine's folder
	end
	for _, inst in run.instances do
		inst:Destroy()
	end
	run.folder:Destroy()
	table.clear(run.threads)
	table.clear(run.conns)
	table.clear(run.cleanups)
	table.clear(run.prompts)
	table.clear(run.glows)
	table.clear(run.clues)
	table.clear(run.instances)
end

-- Draw tonight's routines and set them up. Call after Items.spawnRound (the item routines
-- glow the spawned items).
function RoutineManager.pick(playerCount: number)
	RoutineManager.reset()
	local perRun = Config.Routines.PerRun
	local wanted = perRun[math.clamp(playerCount, 1, #perRun)]

	local picked: { Def } = {}
	if isGuided() then
		local byId: { [string]: Def } = {}
		for _, def in defs do
			byId[def.Id] = def
		end
		local seenPicked: { [string]: boolean } = {}
		local function addId(id: string)
			local d = byId[id]
			if d and not seenPicked[id] then
				seenPicked[id] = true
				table.insert(picked, d)
			end
		end
		for _, id in (Config.Story.CoreSteps or {}) do
			addId(id)
		end
		for _, id in (Config.Story.ExtraSteps or {}) do
			if #picked >= wanted then
				break
			end
			addId(id)
		end
		-- Fallback if any core/extra id was missing
		for _, def in defs do
			if #picked >= wanted then
				break
			end
			if not seenPicked[def.Id] and def.Always then
				addId(def.Id)
			end
		end
		table.sort(picked, function(a, b)
			local sa, sb = stepOrderIndex(a.Id), stepOrderIndex(b.Id)
			if sa ~= sb then
				return sa < sb
			end
			local oa, ob = a.Order or 50, b.Order or 50
			return if oa == ob then a.Id < b.Id else oa < ob
		end)
	else
		local pool: { Def } = {}
		for _, def in defs do
			if def.Always then
				table.insert(picked, def)
			else
				table.insert(pool, def)
			end
		end
		while #picked < wanted and #pool > 0 do
			local total = 0
			for _, def in pool do
				total += math.max(0, def.Weight or 1)
			end
			local roll = math.random() * total
			local index = #pool
			for i, def in pool do
				roll -= math.max(0, def.Weight or 1)
				if roll <= 0 then
					index = i
					break
				end
			end
			table.insert(picked, table.remove(pool, index) :: Def)
		end
		table.sort(picked, function(a, b)
			local oa, ob = a.Order or 50, b.Order or 50
			return if oa == ob then a.Id < b.Id else oa < ob
		end)
	end

	local startActive = not isGuided()
	for _, def in picked do
		local folder = Instance.new("Folder")
		folder.Name = def.Id
		folder.Parent = rootFolder
		local run: Run = {
			def = def,
			ctx = nil,
			active = true,
			stepActive = startActive,
			done = false,
			beatPlayed = false,
			beatPending = false,
			spotPos = nil,
			progress = nil,
			urgent = nil,
			folder = folder,
			prompts = {},
			glows = {},
			clues = {},
			instances = {},
			conns = {},
			threads = {},
			cleanups = {},
		}
		run.ctx = makeContext(run)
		local ok, err = pcall(def.Setup, run.ctx)
		if ok then
			table.insert(running, run)
		else
			-- a broken routine must never make the night unwinnable: leave it out
			warnf("routine %s Setup failed, left out tonight: %s", def.Id, tostring(err))
			undo(run)
		end
	end
	RoutineManager.Changed:Fire()
end

-- The TV serial is over: the routines can be done now.
function RoutineManager.begin()
	live = true
	if not phaseConn then
		phaseConn = ReplicatedStorage:WaitForChild("GameState"):GetAttributeChangedSignal("NightPhase"):Connect(refreshStepHunting)
	end
	if isGuided() then
		if #running > 0 then
			activateStep(1, true)
		end
	else
		for i, run in running do
			run.stepActive = true
			setStepClues(run, true)
			refreshPrompts(run)
			if run.def.Begin and run.active and not run.done then
				local ok, err = pcall(run.def.Begin, run.ctx)
				if not ok then
					warnf("routine %s Begin failed: %s", run.def.Id, tostring(err))
				end
			end
		end
	end
	checkAllDone()
end

-- The night is over: prompts off, timers stop doing anything.
local function resetRhythm()
	washingBeatPlayed = false
	State.set("ChoreFillerToken", 0)
	rhythmStarted = false
	inHuntMoment = false
	beatHold = false
	huntToken += 1
	firstHideDone = false
	huntLine = ""
end

function RoutineManager.stop()
	live = false
	roundToken += 1
	resetRhythm()
	for _, run in running do
		refreshPrompts(run)
	end
end

-- Undo everything tonight's routines made.
function RoutineManager.reset()
	live = false
	doneFired = false
	storyComplete = false
	roundToken += 1
	resetRhythm()
	suppressBeats = false
	table.clear(holdingPrompts)
	table.clear(playerBusyUntil)
	for _, run in running do
		undo(run)
	end
	table.clear(running)
	RoutineManager.Changed:Fire()
end

-- Testing helper: start a hunt moment now ("she's coming", hide, she searches and leaves).
function RoutineManager.debugHuntNow(): (boolean, string)
	if not live then
		return false, "Routines have not begun yet (wait for TVDone)."
	end
	if inHuntMoment then
		return false, "A hunt moment is already running."
	end
	if beatHold then
		return false, "Wait for the current story transition to finish."
	end
	if isGuided() and not doneFired then
		local stepActive = false
		for _, run in running do
			if run.active and run.stepActive and not run.done then
				stepActive = true
				break
			end
		end
		if not stepActive then
			return false, "Wait for the next chore to start."
		end
	end
	if not Config.HuntRhythm then
		return false, "Config.HuntRhythm is missing."
	end
	runHuntMoment(refreshStepHunting)
	return true, "She's coming: hunt moment started."
end

function RoutineManager.isPlayerBusy(player: Player): boolean
	if player:GetAttribute("Carrying") ~= nil then
		return true
	end
	if (holdingPrompts[player] or 0) > 0 then
		return true
	end
	return os.clock() < (playerBusyUntil[player] or 0)
end

-- Urgent active routines (e.g. torn TV picture, incoming washing rain) to show above the normal next chore.
function RoutineManager.urgentLines(): { string }
	local lines = {}
	if huntLine ~= "" then
		table.insert(lines, huntLine)
	end
	for _, run in running do
		if run.active and not run.done and run.urgent and run.urgent ~= "" then
			table.insert(lines, run.urgent)
		end
	end
	return lines
end

function RoutineManager.remaining(): number
	return remaining()
end

function RoutineManager.allDone(): boolean
	if remaining() > 0 or (isGuided() and not storyComplete) then
		return false
	end
	for _, run in running do
		if run.beatPending then
			return false
		end
	end
	return true
end

-- Testing helper: complete every remaining routine through ctx.complete.
function RoutineManager.debugCompleteAll(): (boolean, string)
	if not live then
		return false, "Routines have not begun yet (wait for TVDone)."
	end
	suppressBeats = true
	roundToken += 1
	local count = 0
	for _, run in running do
		if run.active and not run.done then
			count += 1
			run.ctx.complete(nil, false)
		end
	end
	suppressBeats = false
	Ghost.setHunting(true)
	if count == 0 then
		return true, "All routines are already done."
	end
	return true, string.format("Completed %d remaining routine%s.", count, if count == 1 then "" else "s")
end

-- During the gap before the next chore, keep the last checked-off objective visible.
function RoutineManager.lines(): { string }
	local lines = {}
	local guided = isGuided()
	local lastDone: Run? = nil
	for _, run in running do
		if run.done then
			lastDone = run
		end
		if not guided or run.stepActive then
			local def = run.def
			local text = (if run.done then "[x] " else "[  ] ") .. def.Label
			if run.progress and not run.done then
				text ..= " " .. run.progress
			end
			if def.Where then
				text ..= " (" .. def.Where .. ")"
			end
			table.insert(lines, text)
		end
	end
	if guided and #lines == 0 and lastDone and not RoutineManager.allDone() then
		table.insert(lines, "[x] " .. lastDone.def.Label)
	end
	return lines
end

-- Tonight's routine ids, in objectives order (for tests and the end screen).
function RoutineManager.ids(): { string }
	local ids = {}
	for _, run in running do
		table.insert(ids, run.def.Id)
	end
	return ids
end

function RoutineManager.init(mapRoot: Instance)
	map = mapRoot
	markers = map:WaitForChild("Markers")
	interact = map:WaitForChild("Interact")
	rootFolder = Instance.new("Folder")
	rootFolder.Name = "Routines"
	rootFolder.Parent = workspace
	loadDefs()
	if #defs == 0 then
		warnf("no routines found in Modules/Routines")
	end
	Players.PlayerRemoving:Connect(function(player)
		holdingPrompts[player] = nil
		playerBusyUntil[player] = nil
	end)
end

return RoutineManager
