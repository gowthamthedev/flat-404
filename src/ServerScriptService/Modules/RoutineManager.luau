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
--   ctx.glow(target)                           the camera-only gold glow on a part or model
--   ctx.glowDecor(room, name, partName?)       the glow on the biggest part of a Map.Decor piece
--   ctx.clue(plate, text, opts?)               camera-only gold writing on a Map.Markers plate (its name)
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
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local MaterialVariants = require(Shared:WaitForChild("MaterialVariants"))
local Modules = script.Parent
local State = require(Modules:WaitForChild("State"))
local Noise = require(Modules:WaitForChild("Noise"))
local Items = require(Modules:WaitForChild("Items"))
local Lights = require(Modules:WaitForChild("Lights"))
local PlayerService = require(Modules:WaitForChild("PlayerService"))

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
}

type Run = {
	def: Def,
	ctx: any,
	active: boolean, -- false once reset() has undone it
	done: boolean,
	progress: string?,
	folder: Folder,
	prompts: { Handle },
	glows: { Highlight },
	instances: { Instance }, -- made outside the folder (clue SurfaceGuis on markers)
	conns: { RBXScriptConnection },
	threads: { thread },
	cleanups: { () -> () },
}

local defs: { Def } = {}
local running: { Run } = {}
local live = false
local doneFired = false
local map: Instance
local markers: Instance
local interact: Instance
local rootFolder: Folder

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

local function refreshPrompts(run: Run)
	for _, handle in run.prompts do
		handle.prompt.Enabled = live and run.active and not run.done and handle.wanted
	end
end

local function clearGlows(run: Run)
	for _, glow in run.glows do
		glow:Destroy()
	end
	table.clear(run.glows)
end

local function checkAllDone()
	if doneFired or #running == 0 or remaining() > 0 then
		return
	end
	doneFired = true
	RoutineManager.Done:Fire()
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
		return live and run.active and not run.done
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
		return part :: BasePart
	end

	function ctx.interactPart(name: string): BasePart
		local part = interact:FindFirstChild(name)
		if not part then
			error(string.format("routine %s: Map.Interact.%s is missing", def.Id, name))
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
		glow.Enabled = false -- Effects.luau shows it while the phone camera is up
		CollectionService:AddTag(glow, "CameraOnly")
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
		gui.Enabled = false -- Effects.luau shows it while the phone camera is up
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = o.font or Enum.Font.PermanentMarker
		label.TextScaled = true
		label.TextColor3 = Config.Routines.GlowColor
		label.Text = text
		label.Rotation = o.rotation or -3
		label.Parent = gui
		CollectionService:AddTag(gui, "CameraOnly")
		gui.Parent = plate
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

	function ctx.whenItem(itemName: string, fn: (Player?) -> ())
		ctx.connect(Items.Collected.Event, function(name, player)
			if name == itemName and run.active then
				fn(player)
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

	function ctx.complete(player: Player?, message: (string | boolean)?)
		if run.done or not run.active then
			return
		end
		run.done = true
		run.progress = nil
		clearGlows(run)
		refreshPrompts(run)
		if message ~= false then
			local left = remaining()
			local text = if type(message) == "string"
				then message
				else (if player then player.DisplayName .. " finished: " else "Done: ") .. def.Label .. "."
			if left > 0 then
				text ..= " " .. left .. (if left == 1 then " routine left." else " routines left.")
			end
			State.notifyAll(text, "info")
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
		local handle: Handle = {
			prompt = p,
			wanted = true,
			hold = opts.hold or 0,
			want = nil :: any,
			set = nil :: any,
		}
		function handle.want(on: boolean)
			handle.wanted = on
			refreshPrompts(run)
		end
		function handle.set(o: { [string]: any })
			if o.action then
				p.ActionText = o.action
			end
			if o.object then
				p.ObjectText = o.object
			end
			if o.hold then
				handle.hold = o.hold
				p.HoldDuration = o.hold
			end
		end

		ctx.connect(p.PromptButtonHoldBegan, function(player)
			holdStart[player] = os.clock()
		end)
		ctx.connect(Players.PlayerRemoving, function(player)
			holdStart[player] = nil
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
	table.clear(run.instances)
end

-- Draw tonight's routines and set them up. Call after Items.spawnRound (the item routines
-- glow the spawned items).
function RoutineManager.pick(playerCount: number)
	RoutineManager.reset()
	local perRun = Config.Routines.PerRun
	local wanted = perRun[math.clamp(playerCount, 1, #perRun)]

	local picked: { Def } = {}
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

	for _, def in picked do
		local folder = Instance.new("Folder")
		folder.Name = def.Id
		folder.Parent = rootFolder
		local run: Run = {
			def = def,
			ctx = nil,
			active = true,
			done = false,
			progress = nil,
			folder = folder,
			prompts = {},
			glows = {},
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
	for _, run in running do
		refreshPrompts(run)
		if run.def.Begin and run.active and not run.done then
			local ok, err = pcall(run.def.Begin, run.ctx)
			if not ok then
				warnf("routine %s Begin failed: %s", run.def.Id, tostring(err))
			end
		end
	end
	checkAllDone()
end

-- The night is over: prompts off, timers stop doing anything.
function RoutineManager.stop()
	live = false
	for _, run in running do
		refreshPrompts(run)
	end
end

-- Undo everything tonight's routines made.
function RoutineManager.reset()
	live = false
	doneFired = false
	for _, run in running do
		undo(run)
	end
	table.clear(running)
	RoutineManager.Changed:Fire()
end

function RoutineManager.remaining(): number
	return remaining()
end

function RoutineManager.allDone(): boolean
	return remaining() == 0
end

-- Testing helper: complete every remaining routine through ctx.complete.
function RoutineManager.debugCompleteAll(): (boolean, string)
	if not live then
		return false, "Routines have not begun yet (wait for TVDone)."
	end
	local count = 0
	for _, run in running do
		if run.active and not run.done then
			count += 1
			run.ctx.complete(nil, false)
		end
	end
	if count == 0 then
		return true, "All routines are already done."
	end
	return true, string.format("Completed %d remaining routine%s.", count, if count == 1 then "" else "s")
end

-- The objectives lines, in order: "[x] Find the pooja key", "[  ] Shut the windows 1/3 (Bedrooms)".
function RoutineManager.lines(): { string }
	local lines = {}
	for _, run in running do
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
end

return RoutineManager
