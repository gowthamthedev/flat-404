-- LampFinale: "the family lights the lamp together" (server).
--
-- GameManager makes the pooja lamp's one prompt and owns the win. This module reuses that prompt:
-- it only raises its HoldDuration at runtime (Config.LampFinale.PromptHoldSeconds), so the prompt's
-- own Triggered never wins by itself, and counts the hands on the lamp instead:
--   * every player holding E on it (PromptButtonHoldBegan/Ended) who passes check() is a "hand";
--   * one shared meter fills at 1 / fillSeconds(hands, need) per second (more hands = faster),
--     drains when nobody holds, and is published as JSON on GameState.LampMeter only when
--     something other than the clock changes (clients draw p + rate * (serverNow - at));
--   * a CheckSeconds tick runs only while the finale is live: it re-checks the hands, keeps their
--     LampGraceUntil raised, parks the ghost outside the pooja door (Ghost.holdAt, or the
--     Ghost.showMoment fallback when that hook is missing), darkens the lit tube lights one by
--     one and swings the pooja door shut once the doorway is clear;
--   * at 100% it calls GameManager.debugFinish("lamp") (the same win the admin tools use) and
--     sets LampLitAt / LampLitBy for the clients' lamp-lit film.
-- Any runtime error drops back to GameManager's own 4 s hold (goLegacy), so a bug here can never
-- block the win; Config.LampFinale.Enabled = false does the same on purpose.
-- The pooja door is only opened and closed here (Doors.setOpen); this module never locks a door
-- and makes no prompts of its own (tools/stuckcheck.py reads door locks from GameManager.luau).
--
-- Contract with the clients (AGENTS.md, "Lamp finale + morning report"): GameState attributes
-- LampMode, LampMeter, LampLitAt, LampLitBy, LampGhostAt, LampHolderAt, LampHolderId and
-- the player attribute LampHand. No RemoteEvents.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local Modules = script.Parent
local State = require(Modules:WaitForChild("State"))
local Items = require(Modules:WaitForChild("Items"))
local RoutineManager = require(Modules:WaitForChild("RoutineManager"))
local PlayerService = require(Modules:WaitForChild("PlayerService"))
local Doors = require(Modules:WaitForChild("Doors"))
local Ghost = require(Modules:WaitForChild("Ghost")) :: any

local LampFinale = {}

local DOOR_NAME = "Door_Pooja"
local ITEM_WORDS = { { "Key", "KEY" }, { "Oil", "OIL" }, { "Matches", "MATCHBOX" } }
local WATCHED_ATTRIBUTES = { "Downed", "Hidden", "Struggling", "StunUntil", "Carrying" }

-- Config.LampFinale[key], or `default` when the table or the key is missing. Only nil counts as
-- missing (so false works); a value of the wrong type also falls back to the default.
local function cfg(key: string, default: any): any
	local section = (Config :: any).LampFinale
	if type(section) ~= "table" then
		return default
	end
	local value = section[key]
	if value == nil or (default ~= nil and typeof(value) ~= typeof(default)) then
		return default
	end
	return value
end

local function nightCfg(key: string, default: number): number
	local section = (Config :: any).Night
	local value = if type(section) == "table" then section[key] else nil
	return if typeof(value) == "number" then value else default
end

-- STATE ------------------------------------------------------------------------

type Credit = { name: string, userId: number, seconds: number }
type DarkEntry = { part: BasePart, at: number, dark: boolean, tok: number }

local started = false
local mode = "off" -- "off" (starting) | "team" | "legacy"
local map: Instance? = nil
local lamp: Instance? = nil
local floor: BasePart? = nil
local door: BasePart? = nil
local hinge: NumberValue? = nil
local prompt: ProximityPrompt? = nil
local promptConns: { RBXScriptConnection } = {}
local playerConns: { [Player]: { RBXScriptConnection } } = {}
local GM: any = nil

local night = 0 -- bumps at every Playing, so timers from an old night stop
local gripping: { [Player]: boolean } = {} -- pressing E on the lamp prompt right now
local valid: { [Player]: boolean } = {} -- the gripping players whose hand counts
local credit: { [Player]: Credit } = {}
local lastHint: { [Player]: number } = {}

local progress, rate, stampAt = 0, 0, 0 -- the server's own meter, exact at server time stampAt
local pubP, pubAt, pubRate = 0, 0, 0 -- the published line (changes only when the rate does)
local peak = 0
local hands, need = 0, 1
local lit = false -- the family lit it (this module's win)
local closed = false -- the night was decided some other way (midnight, a catch) before the flame caught
local litInfo: { [string]: any }? = nil
local completeThread: thread? = nil
local completeDue = 0 -- server time completeThread is due
local tickQueued = false
local dirtyQueued = false
local firstHandAt: number? = nil
local lastHandAt: number? = nil
local parked = false
local burst = false
local leadHand: Player? = nil
local leadPosition: Vector3? = nil
local approachPosition: Vector3? = nil
local approachDistance = 0
local breath: Sound? = nil
local anklet: Sound? = nil
local releaseAt = 0
local hammerToken = 0
local darkList: { DarkEntry }? = nil
local clearSince: number? = nil
local lastClockAt = os.clock()
local meterJson = ""
local warned: { [string]: boolean } = {}
local testRunning = false
local testSkipStory = false -- Studio test switch only: ignore the guided story gate for this night

-- SMALL HELPERS ------------------------------------------------------------------

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

local function warnOnce(key: string, message: string)
	if not warned[key] then
		warned[key] = true
		warn("[LampFinale] " .. message)
	end
end

local function round(x: number, places: number): number
	local m = 10 ^ places
	return math.floor(x * m + 0.5) / m
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function phase(): any
	return State.get("Phase")
end

local function lampPos(): Vector3
	local l = lamp
	if l and l:IsA("BasePart") then
		return l.Position
	elseif l and l:IsA("PVInstance") then
		return l:GetPivot().Position
	end
	return Vector3.zero
end

-- The same footprint test as GameManager's inPoojaRoom (Floor_Pooja's object-space X/Z).
local function inPooja(pos: Vector3): boolean
	local f = floor
	if not f then
		return false
	end
	local lp = f.CFrame:PointToObjectSpace(pos)
	return math.abs(lp.X) <= f.Size.X / 2 and math.abs(lp.Z) <= f.Size.Z / 2
end

local function rootOf(p: Player): BasePart?
	local character = p.Character
	local r = character and character:FindFirstChild("HumanoidRootPart")
	if r and r:IsA("BasePart") then
		return r
	end
	return nil
end

local function isSet(v: any): boolean
	return v ~= nil and v ~= false and v ~= ""
end

local function setHand(p: Player, on: boolean)
	if p.Parent then
		p:SetAttribute("LampHand", if on then true else nil)
	end
end

local function clearHands()
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("LampHand") ~= nil then
			p:SetAttribute("LampHand", nil)
		end
	end
	table.clear(valid)
end

local function cancelComplete()
	local th = completeThread
	completeThread = nil
	if th and th ~= coroutine.running() and coroutine.status(th) == "suspended" then
		task.cancel(th)
	end
end

-- defined further down
local goLegacy: (reason: string) -> ()
local recompute: () -> ()
local tick: (n: number) -> ()
local approach: (number, boolean?) -> (CFrame?, Vector3?, number?)
local stopApproachSounds: () -> ()

-- Runs fn; any error puts the lamp back on GameManager's own hold for good.
local function safe(fn: (...any) -> ...any, ...: any)
	local ok, err = pcall(fn, ...)
	if not ok then
		warn("[LampFinale] error: " .. tostring(err))
		goLegacy(tostring(err))
	end
end

-- READINESS AND HANDS ------------------------------------------------------------

-- The teammate's guided story (Scares.lampBeatReady, also in GameManager's canLight): the lamp waits until
-- her earlier story beats have played. Required lazily; missing or failing means no extra gate.
local function storyReady(): boolean
	if testSkipStory then
		return true
	end
	local ok, result = pcall(function()
		local module = Modules:FindFirstChild("Scares")
		local Scares: any = if module then require(module :: ModuleScript) else nil
		if Scares and typeof(Scares.lampBeatReady) == "function" then
			return Scares.lampBeatReady()
		end
		return true
	end)
	return not ok or result ~= false
end

local function readiness(): (boolean, { string }, number)
	local missing: { string } = {}
	for _, pair in ITEM_WORDS do
		if not Items.has(pair[1]) then
			table.insert(missing, pair[2])
		end
	end
	local jobsLeft = RoutineManager.remaining()
	local ready = State.get("TVDone") == true and Items.hasAll() and RoutineManager.allDone() and storyReady()
	return ready, missing, jobsLeft
end

-- Does p's hand count right now? reason = "tv" | "items" | "routines" | "room" for a hint, else nil.
local function check(p: Player): (boolean, string?)
	if mode ~= "team" or lit or closed or phase() ~= "Playing" then
		return false, nil
	end
	if State.get("TVDone") ~= true then
		return false, "tv"
	end
	if not Items.hasAll() then
		return false, "items"
	end
	if not RoutineManager.allDone() then
		return false, "routines"
	end
	if not storyReady() then
		return false, nil
	end
	local character = p.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = rootOf(p)
	if not p.Parent or not humanoid or humanoid.Health <= 0 or not root then
		return false, nil
	end
	if
		p:GetAttribute("Downed") == true
		or p:GetAttribute("Hidden") == true
		or p:GetAttribute("Struggling") == true
		or isSet(p:GetAttribute("Carrying"))
	then
		return false, nil
	end
	local stun = p:GetAttribute("StunUntil")
	if typeof(stun) == "number" and stun > serverNow() then
		return false, nil
	end
	if not inPooja(root.Position) or (root.Position - lampPos()).Magnitude > cfg("HandReach", 8.5) then
		return false, "room"
	end
	return true, nil
end

-- Why a grip did not count (the teammate's alarm only fires when their canLight passes, so the
-- two never overlap). Per-player cooldown.
local function hint(p: Player, reason: string)
	local now = os.clock()
	if now - (lastHint[p] or -math.huge) < cfg("HintCooldownSeconds", 4) then
		return
	end
	local text: string
	local style = "warn"
	if reason == "tv" then
		text = "An old brass kuthu vilakku. Dried jasmine petals ring its base. Paati said never leave it unlit on Amavasai."
		style = "info"
	elseif reason == "items" then
		local _, missing = readiness()
		text = "The lamp is dry. You still need: " .. table.concat(missing, ", ") .. "."
	elseif reason == "routines" then
		local left = RoutineManager.remaining()
		text = "The wick will not take. Her evening is not finished yet ("
			.. left
			.. (if left == 1 then " job left)." else " jobs left).")
	elseif reason == "room" then
		text = "Step inside the pooja room to put your hand on the lamp."
	else
		return
	end
	lastHint[p] = now
	State.notify(p, text, style)
end

-- At most one recompute per frame, however many events arrive.
local function markDirty()
	if mode ~= "team" or lit or closed or dirtyQueued or phase() ~= "Playing" then
		return
	end
	dirtyQueued = true
	task.defer(function()
		dirtyQueued = false
		safe(recompute)
	end)
end

-- Bring the meter up to server time t (and credit the counted hands while it was filling).
local function settle(t: number)
	local dt = t - stampAt
	if dt > 0 then
		if rate > 0 then
			for p in valid do
				local c = credit[p]
				if c then
					c.seconds += dt
				end
			end
		end
		progress = math.clamp(progress + rate * dt, 0, 1)
	end
	peak = math.max(peak, progress)
	stampAt = t
end

-- Seconds for a full ring with h hands out of n needed.
local function fillSeconds(h: number, n: number): number
	local team = math.max(0.5, cfg("TeamSeconds", 6))
	if n <= 1 then
		return math.max(0.5, cfg("AloneSeconds", 8))
	end
	local solo = math.max(team, cfg("SoloSeconds", 16))
	return math.clamp(team * n / math.max(1, h), team, solo)
end

-- Only ever RAISES LampGraceUntil (the teammate's HoldEnded / down / respawn clear it).
local function refreshGrace(t: number)
	local want = t + cfg("GraceSeconds", 1.5)
	for p in valid do
		if p.Parent then
			local current = p:GetAttribute("LampGraceUntil")
			local currentN = if typeof(current) == "number" then current else 0
			if currentN < want - 0.25 then
				p:SetAttribute("LampGraceUntil", want)
			end
		end
	end
end

local function updatePromptText(ready: boolean)
	local pp = prompt
	if not pp or mode ~= "team" then
		return
	end
	local action = if ready then cfg("ActionText", "Hold with your family") else "Light the lamp"
	local object = "Kuthu vilakku" .. (if hands > 0 then " - " .. hands .. "/" .. need .. " hands" else "")
	if pp.ActionText ~= action then
		pp.ActionText = action
	end
	if pp.ObjectText ~= object then
		pp.ObjectText = object
	end
end

-- Writes GameState.LampMeter only when its JSON changes (never per frame).
local function publish(force: boolean?)
	if mode ~= "team" then
		return
	end
	local ready, missing, jobsLeft = readiness()
	local ok, json = pcall(function()
		return HttpService:JSONEncode({
			v = 1,
			p = round(math.clamp(pubP, 0, 1), 4),
			at = round(pubAt, 3),
			rate = round(pubRate, 6),
			hands = hands,
			need = need,
			ready = ready,
			missing = missing,
			jobsLeft = jobsLeft,
			parked = parked,
			releaseAt = round(releaseAt, 3),
		})
	end)
	if not ok then
		warnOnce("encode", "could not encode the lamp meter: " .. tostring(json))
		return
	end
	if force or json ~= meterJson then
		meterJson = json
		State.set("LampMeter", json)
	end
end

local function creditedHands(): { { n: string, u: number, s: number } }
	local entries: { Credit } = {}
	local minSeconds = cfg("CreditMinSeconds", 1)
	for p, c in credit do
		if c.seconds >= minSeconds or valid[p] then
			table.insert(entries, c)
		end
	end
	table.sort(entries, function(a, b)
		return a.seconds > b.seconds
	end)
	local out = {}
	for i = 1, math.min(4, #entries) do
		local c = entries[i]
		table.insert(out, { n = c.name, u = c.userId, s = math.floor(c.seconds) })
	end
	return out
end

-- TICK ---------------------------------------------------------------------------

local function live(): boolean
	return mode == "team"
		and not lit
		and not closed
		and phase() == "Playing"
		and (next(gripping) ~= nil or parked or progress > 0 or rate ~= 0)
end

local function ensureTick()
	if tickQueued or not live() then
		return
	end
	tickQueued = true
	task.delay(math.max(0.1, cfg("CheckSeconds", 0.5)), tick, night)
end

-- THE FLAME ----------------------------------------------------------------------

local function complete(n: number)
	if completeThread == coroutine.running() then
		completeThread = nil
	end
	if n ~= night or lit or closed or mode ~= "team" or phase() ~= "Playing" then
		return
	end
	local t = serverNow()
	settle(t)
	if progress < 0.999 then
		recompute()
		return
	end
	-- re-validate: someone must really have a hand on it at the moment the flame catches
	local still = 0
	for p in gripping do
		if check(p) then
			still += 1
		end
	end
	if still == 0 then
		recompute()
		return
	end
	local spm = math.max(0.1, nightCfg("SecondsPerGameMinute", 4))
	local clock = (tonumber(State.get("Clock")) or 0) + math.clamp((os.clock() - lastClockAt) / spm, 0, 0.999)
	local credited = creditedHands()
	local names = {}
	for _, h in credited do
		table.insert(names, h.n)
	end
	local info = { clock = clock, at = t, hands = credited }
	local firstAt = firstHandAt or t
	local needNow = need

	-- Capture the final blocking before GameManager can start the banish. Staging may fail
	-- independently of the win, in which case the film uses its doorway shot.
	local staged, ghostAt, handAt, holderId = pcall(approach, 1, true)
	stopApproachSounds()
	lit = true
	cancelComplete()
	local ok, res = pcall(GM.debugFinish, "lamp")
	if ok and res == true then
		litInfo = info
		State.set("LampLitBy", table.concat(names, ", ")) -- before LampLitAt: the film reads it on LampLitAt
		State.set("LampGhostAt", if staged then ghostAt else nil)
		State.set("LampHolderAt", if staged then handAt else nil)
		State.set("LampHolderId", if staged then holderId else nil)
		State.set("LampLitAt", t)
		progress, rate, stampAt = 1, 0, t
		peak = 1
		pubP, pubAt, pubRate = 1, t, 0
		hands = 0
		releaseAt = 0
		clearHands()
		hammerToken += 1
		publish()
		print(string.format("[LampFinale] lit in %.1f s by %d/%d hands", t - firstAt, still, needNow))
		local myNight = night
		local d = door
		task.delay(cfg("DoorBurstSeconds", 1.0), function()
			if myNight ~= night or not d or not d.Parent then
				return
			end
			pcall(function()
				if not Doors.isOpen(DOOR_NAME) then
					Doors.setOpen(DOOR_NAME, true, false, true, 0.35)
					SoundUtil.playOnce(d, "WindowBang", { Volume = 1, RollOffMaxDistance = 90 })
				end
			end)
		end)
		-- she stays parked: Ghost.banish takes her at GameManager's endNight
	elseif ok then
		-- midnight or a catch won the race (GameManager's first result wins): nothing is lit
		lit = false
		closed = true
		rate = 0
		hammerToken += 1
	else
		lit = false
		goLegacy("debugFinish: " .. tostring(res))
	end
end

local function scheduleComplete()
	if rate <= 0 or lit or closed or mode ~= "team" then
		cancelComplete()
		return
	end
	local due = serverNow() + math.max(0, (1 - progress) / rate) + 0.03
	local th = completeThread
	if th and coroutine.status(th) == "suspended" and completeDue <= due then
		-- keep the sooner check: complete() re-validates and reschedules if it is early, so a
		-- flood of recomputes (grip spam) can never push the flame back for ever
		return
	end
	cancelComplete()
	completeDue = due
	completeThread = task.delay(math.max(0, due - serverNow()), safe, complete, night)
end

recompute = function()
	if mode ~= "team" or lit or closed or phase() ~= "Playing" then
		return
	end
	local t = serverNow()
	settle(t)

	-- the hands: every gripping player who passes check() right now
	for p in gripping do
		if not p.Parent then
			gripping[p] = nil
		end
	end
	local nowValid: { [Player]: boolean } = {}
	local count = 0
	for p in gripping do
		if check(p) then
			nowValid[p] = true
			count += 1
		end
	end
	for p in valid do
		if not nowValid[p] then
			setHand(p, false)
		end
	end
	for p in nowValid do
		if not valid[p] then
			setHand(p, true)
			if not credit[p] then
				credit[p] = { name = p.DisplayName, userId = p.UserId, seconds = 0 }
			end
		end
	end
	valid = nowValid
	local prevHands = hands
	hands = count
	local standing = PlayerService.countStanding()
	need = math.max(1, hands, standing)

	if hands > 0 then
		firstHandAt = firstHandAt or t
		lastHandAt = t
		releaseAt = 0
	else
		if prevHands > 0 then
			lastHandAt = t
		end
		if parked and releaseAt == 0 then
			releaseAt = (lastHandAt or t) + cfg("ReleaseAfterSeconds", 2.5)
		end
		if progress <= 0.0005 then
			progress = 0
			if not parked then
				firstHandAt = nil
			end
		end
	end

	local newRate = if hands > 0
		then 1 / fillSeconds(hands, need)
		elseif progress > 0 then -math.abs(cfg("DrainPerSecond", 0.05))
		else 0
	if newRate ~= rate then
		rate = newRate
		pubP, pubAt, pubRate = progress, t, rate
	end

	refreshGrace(t)
	local ready = readiness()
	updatePromptText(ready)
	publish()
	scheduleComplete()
	ensureTick()
end

-- THE LIGHTS DIE -----------------------------------------------------------------

-- The same four writes as Lights.setLampVisual. Lights.refresh() overwrites them (the win's
-- setFlatPower(true), the next night's setFlatPower(false)).
local function paint(part: BasePart, on: boolean)
	local lc = (Config :: any).Lights
	local onColor = if type(lc) == "table" and typeof(lc.OnColor) == "Color3" then lc.OnColor else Color3.fromRGB(235, 245, 255)
	local offColor = if type(lc) == "table" and typeof(lc.OffColor) == "Color3" then lc.OffColor else Color3.fromRGB(90, 90, 95)
	local light = part:FindFirstChildOfClass("PointLight")
	if light then
		light.Enabled = on
	end
	part.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
	part.Color = if on then onColor else offColor
	part:SetAttribute("On", on)
end

-- The DarkMaxLamps lit lamps nearest to the lamp, farthest first; their marks spread from
-- DarkFrom to DarkTo (the nearest, Light_Pooja when the fuse lit it, dies last).
local function buildDarkList(): { DarkEntry }
	local list: { DarkEntry } = {}
	local folder = map and map:FindFirstChild("Lights")
	if not folder then
		return list
	end
	local origin = lampPos()
	local found: { { part: BasePart, d: number } } = {}
	for _, part in folder:GetChildren() do
		if part:IsA("BasePart") and part:GetAttribute("On") == true then
			table.insert(found, { part = part, d = (part.Position - origin).Magnitude })
		end
	end
	table.sort(found, function(a, b)
		return a.d < b.d
	end)
	local keep = math.min(#found, math.max(0, math.floor(cfg("DarkMaxLamps", 8))))
	local from, to = cfg("DarkFrom", 0.15), cfg("DarkTo", 0.85)
	for i = keep, 1, -1 do
		local order = keep - i -- 0 for the farthest kept lamp
		local at = if keep <= 1 then to else from + (to - from) * order / (keep - 1)
		table.insert(list, { part = found[i].part, at = at, dark = false, tok = 0 })
	end
	return list
end

local function darkStep(t: number)
	if mode ~= "team" or lit or closed or phase() ~= "Playing" then
		return
	end
	if not darkList then
		if progress <= 0 then
			return
		end
		darkList = buildDarkList()
	end
	local list = darkList :: { DarkEntry }
	local flickerSeconds = cfg("DarkFlickerSeconds", 0.7)
	for _, entry in list do
		local part = entry.part
		if not part.Parent then
			continue
		end
		if not entry.dark and progress >= entry.at then
			entry.dark = true
			entry.tok += 1
			local tok, myNight = entry.tok, night
			local flickerUntil = part:GetAttribute("FlickerUntil")
			if not (typeof(flickerUntil) == "number" and flickerUntil > t) then
				part:SetAttribute("FlickerUntil", t + flickerSeconds) -- each client flickers it (Reduce flashes: a soft pulse)
			end
			task.delay(flickerSeconds, function()
				if
					entry.dark
					and entry.tok == tok
					and myNight == night
					and mode == "team"
					and not lit
					and not closed
					and phase() == "Playing"
					and part.Parent
				then
					paint(part, false)
				end
			end)
		elseif entry.dark and progress < entry.at - 0.05 then
			entry.dark = false
			entry.tok += 1
			if part:GetAttribute("On") == false then
				paint(part, true)
			end
		end
	end
end

-- Puts back every lamp this module darkened (a loss, an abandoned fill, goLegacy).
local function restoreDark()
	local list = darkList
	if not list then
		return
	end
	for _, entry in list do
		if entry.dark then
			entry.dark = false
			entry.tok += 1
			if entry.part.Parent and entry.part:GetAttribute("On") == false then
				paint(entry.part, true)
			end
		end
	end
end

-- SHE IS AT THE DOOR ---------------------------------------------------------------

-- ParkStudsFromDoor outside Door_Pooja (along the doorway's normal, on the side away from
-- Floor_Pooja), and the doorway itself for her to face.
local function parkSpot(): (Vector3?, Vector3?)
	local d, f = door, floor
	if not d or not f then
		return nil, nil
	end
	local attr = d:GetAttribute("ClosedCFrame")
	local dc: CFrame = if typeof(attr) == "CFrame" then attr else d.CFrame
	local away = flat(dc.Position - f.Position)
	local normal = flat(dc.LookVector)
	local dir: Vector3
	if normal.Magnitude > 0.1 then
		dir = normal.Unit
		if away.Magnitude > 0.05 and dir:Dot(away) < 0 then
			dir = -dir
		end
	elseif away.Magnitude > 0.05 then
		dir = away.Unit
	else
		return nil, nil
	end
	local spot = dc.Position + dir * cfg("ParkStudsFromDoor", 3)
	return Vector3.new(spot.X, 0, spot.Z), dc.Position
end

-- Her fists on the door while she is parked: WindowBang + a small inward shudder of the closed
-- door, faster as the ring fills, silent from HammerStopAt; knob rattles while nobody holds.
local function hammer(tok: number, k: number)
	if tok ~= hammerToken or burst or not parked or lit or closed or mode ~= "team" or phase() ~= "Playing" then
		return
	end
	local d = door
	if not d or not d.Parent then
		return
	end
	local t = serverNow()
	local p = math.clamp(pubP + pubRate * (t - pubAt), 0, 1)
	local stopAt = cfg("HammerStopAt", 0.9)
	local nextIn = 0.5
	if hands == 0 then
		SoundUtil.playOnce(d, "KnobTurn", { Volume = 0.6, RollOffMaxDistance = 60 })
		nextIn = 0.8
	elseif p < stopAt and not Doors.isOpen(DOOR_NAME) then
		SoundUtil.playOnce(d, "WindowBang", {
			Volume = cfg("HammerVolume", 0.9) * (0.75 + 0.25 * p),
			RollOffMaxDistance = 90,
		})
		if k % 3 == 0 then
			task.delay(0.25, function()
				if tok == hammerToken and not burst and parked and d.Parent then
					SoundUtil.playOnce(d, "KnobTurn", { Volume = 0.6, RollOffMaxDistance = 60 })
				end
			end)
		end
		local h = hinge
		if h and h.Parent and math.abs(h.Value) < 0.001 then
			-- a newer tween on HingeAngle (a player opening the door) replaces this one
			local tween = TweenService:Create(
				h,
				TweenInfo.new(0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, true),
				{ Value = math.rad(cfg("RattleDegrees", 2.5)) }
			)
			tween.Completed:Once(function()
				tween:Destroy()
			end)
			tween:Play()
		end
		local slow, fast = cfg("HammerSlowSeconds", 1.6), cfg("HammerFastSeconds", 0.8)
		local f = if stopAt > 0 then math.clamp(p / stopAt, 0, 1) else 1
		nextIn = (slow + (fast - slow) * f) * (0.85 + 0.3 * math.random())
	end
	task.delay(math.max(0.2, nextIn), safe, hammer, tok, k + 1)
end

local function holdLost(m: Model?): boolean
	if not m or not m.Parent then
		return true
	end
	if typeof(Ghost.isHeld) == "function" and not Ghost.isHeld() then
		return true
	end
	return m:GetAttribute("BrainState") ~= "SofaStalk"
end

stopApproachSounds = function()
	if breath then
		breath:Destroy()
		breath = nil
	end
	if anklet then
		anklet:Destroy()
		anklet = nil
	end
end

-- Follow a stable hand until they let go; keep their last position while the ring drains.
approach = function(p: number, final: boolean?): (CFrame?, Vector3?, number?)
	if not parked or typeof(Ghost.isHeld) ~= "function" or not Ghost.isHeld() then
		return nil, nil
	end
	local d, f = door, floor
	local m: Model? = Ghost.getModel()
	local start, doorway = parkSpot()
	if not d or not f or not m or not start or not doorway then
		return nil, nil
	end
	local burstAt = cfg("BurstAt", 0.45)
	if not burst then
		if p < burstAt or hands == 0 then
			return nil, nil
		end
		burst = true
		hammerToken += 1
		Doors.setOpen(DOOR_NAME, true, false, true, cfg("BurstSwingSeconds", 0.25))
		SoundUtil.playOnce(d, "WindowBang", { Volume = 1.3, RollOffMaxDistance = 90 })
	elseif not Doors.isOpen(DOOR_NAME) then
		Doors.setOpen(DOOR_NAME, true, true, true, cfg("BurstSwingSeconds", 0.25))
	end
	local wick = flat(lampPos())
	local holder = leadHand
	local candidates = if final then gripping else valid
	local hand = if holder and candidates[holder] and (not final or check(holder)) then rootOf(holder) else nil
	if not hand then
		local nearest = math.huge
		for player in candidates do
			local candidate = rootOf(player)
			if candidate and (not final or check(player)) then
				local distance = (candidate.Position - lampPos()).Magnitude
				if distance < nearest then
					nearest, leadHand, hand = distance, player, candidate
				end
			end
		end
	end
	if hand then
		leadPosition = hand.Position
	end
	local handAt = leadPosition
	if not handAt or (final and not hand) then
		return nil, nil
	end
	local handFloor = flat(handAt)
	local away = handFloor - wick
	if away.Magnitude < 0.1 then
		away = start - wick
		if away.Magnitude < 0.1 then
			return nil, nil
		end
	end
	local dest = handFloor + away.Unit * cfg("BehindStuds", 1.5)
	local localDest = f.CFrame:PointToObjectSpace(dest)
	local destOnFloor = flat(f.CFrame:PointToWorldSpace(Vector3.new(
		math.clamp(localDest.X, -f.Size.X / 2 + 0.3, f.Size.X / 2 - 0.3),
		localDest.Y,
		math.clamp(localDest.Z, -f.Size.Z / 2 + 0.3, f.Size.Z / 2 - 0.3)
	)))
	local alpha = math.clamp((p - burstAt) / math.max(0.01, cfg("ApproachEnd", 0.97) - burstAt), 0, 1)
	local threshold = flat(doorway)
	local outside = (threshold - start).Magnitude
	local distance = (outside + (destOnFloor - threshold).Magnitude) * alpha * alpha * (3 - 2 * alpha)
	local pos = if distance < outside then start:Lerp(threshold, distance / outside)
		else threshold:Lerp(destOnFloor, math.clamp((distance - outside) / math.max(0.01, (destOnFloor - threshold).Magnitude), 0, 1))
	if not Ghost.holdAt(pos, if distance < outside then threshold else handFloor) then
		return nil, nil
	end

	local anchor = m.PrimaryPart
	local previous = approachPosition or start
	approachPosition = pos
	local quietAt = cfg("QuietAt", 0.94)
	if not anchor or hands == 0 or p >= quietAt then
		stopApproachSounds()
		approachDistance = 0
	else
		approachDistance += (pos - previous).Magnitude
		if approachDistance >= cfg("ApproachStrideStuds", 1.65) then
			approachDistance = 0
			if anklet then
				anklet:Destroy()
			end
			anklet = SoundUtil.playOnce(anchor, "Kolusu", { Volume = 0.55, RollOffMaxDistance = 35 })
			if anklet then
				Debris:AddItem(anklet, 0.3)
			end
		end
		local breathFrom = cfg("BreathFrom", 0.72)
		if p >= breathFrom then
			if not breath then
				breath = SoundUtil.make(anchor, "StalkBed", { Looped = true, Volume = 0, RollOffMaxDistance = 20 })
				if breath then
					breath:Play()
				end
			end
			if breath then
				local build = math.clamp((p - breathFrom) / math.max(0.01, quietAt - breathFrom), 0, 1)
				SoundUtil.setVolume(breath, 1.3 * math.min(build * 2, (1 - build) * 5))
			end
		end
	end
	return m:GetPivot(), handAt, if leadHand then leadHand.UserId else nil
end

local function unpark(m: Model?, manifestOff: boolean)
	stopApproachSounds()
	leadHand, leadPosition, approachPosition = nil, nil, nil
	approachDistance = 0
	parked = false
	releaseAt = 0
	clearSince = nil
	hammerToken += 1
	if m and manifestOff then
		m:SetAttribute("Manifest", false)
	end
end

local function ghostStep(t: number)
	if mode ~= "team" or lit or closed or phase() ~= "Playing" then
		return
	end
	local m: Model? = Ghost.getModel()
	if parked then
		if holdLost(m) then
			-- something else took her (an admin command, a story beat): park her again on a later tick
			local bs = m and m:GetAttribute("BrainState")
			unpark(m, bs == "Wander" or bs == "Investigate" or bs == "Chase")
			if typeof(Ghost.releaseHold) == "function" and typeof(Ghost.isHeld) == "function" then
				Ghost.releaseHold(nil) -- she is not in SofaStalk any more: this only forgets the stale hold
			end
			publish()
			return
		end
		if hands == 0 and releaseAt > 0 and t >= releaseAt then
			-- nobody held on: she comes in
			firstHandAt = nil
			unpark(m, true)
			publish()
			if typeof(Ghost.releaseHold) == "function" then
				Ghost.releaseHold(lampPos()) -- the teammate's lamp rush; she opens the door herself (yields)
			end
		end
		return
	end

	if hands <= 0 or not m then
		return
	end
	local bs = m:GetAttribute("BrainState")
	if bs == "Idle" or bs == "Vanished" then
		return
	end
	local spot, look = parkSpot()
	if not spot or not look then
		return
	end
	local pivot = m:GetPivot().Position
	local near = (flat(pivot) - flat(spot)).Magnitude <= cfg("ParkRadius", 12) or inPooja(pivot)
	if not near and (not firstHandAt or t - firstHandAt < cfg("ParkAfterSeconds", 2)) then
		return
	end
	local ok = false
	if typeof(Ghost.holdAt) == "function" then
		ok = Ghost.holdAt(spot, look) == true
	elseif bs == "Wander" or bs == "Investigate" then
		-- without the Ghost hook: a long story-beat pose at the door (it cannot be cancelled)
		local r = math.max(rate, 1 / 16)
		Ghost.showMoment(spot, look, math.max(4, (1 - progress) / r + 3), 0)
		ok = m:GetAttribute("BrainState") == "SofaStalk"
	end
	if not ok then
		return -- Search / Extract / Approach / Struggle / a story beat: try again next tick
	end
	parked = true
	releaseAt = 0
	clearSince = nil
	m:SetAttribute("Manifest", true)
	hammerToken += 1
	task.delay(0.3, safe, hammer, hammerToken, 1)
	publish()
end

local function doorwayClear(): boolean
	local d = door
	if not d then
		return false
	end
	local attr = d:GetAttribute("ClosedCFrame")
	local centre = if typeof(attr) == "CFrame" then attr.Position else d.Position
	local radius = cfg("DoorClearStuds", 4)
	for _, p in Players:GetPlayers() do
		local r = rootOf(p)
		if r and (flat(r.Position) - flat(centre)).Magnitude <= radius then
			return false
		end
	end
	return true
end

-- While she is parked, an open pooja door swings shut once nobody has stood in the doorway for 1 s.
local function doorStep(t: number)
	if
		mode ~= "team"
		or lit
		or closed
		or phase() ~= "Playing"
		or not parked
		or burst
		or cfg("DoorAutoClose", true) == false
		or not door
		or not Doors.isOpen(DOOR_NAME)
		or not doorwayClear()
	then
		clearSince = nil
		return
	end
	if not clearSince then
		clearSince = t
		return
	end
	if t - (clearSince :: number) < 1 then
		return
	end
	clearSince = nil
	Doors.setOpen(DOOR_NAME, false, false, true)
	local d = door :: BasePart
	local tok = hammerToken
	task.delay(0.25, function()
		if tok == hammerToken and not burst and parked and d.Parent then
			SoundUtil.playOnce(d, "WindowBang", { Volume = 0.8, RollOffMaxDistance = 90 })
		end
	end)
end

tick = function(n: number)
	if n ~= night then
		return
	end
	tickQueued = false
	if not live() then
		return
	end
	safe(recompute)
	local t = serverNow()
	safe(ghostStep, t)
	safe(darkStep, t)
	safe(doorStep, t)
	ensureTick()
end

-- NIGHT FLOW ---------------------------------------------------------------------

local function lampOn(): boolean
	local l = lamp
	if not l then
		return false
	end
	for _, d in l:GetDescendants() do
		if (d:IsA("Light") or d:IsA("Fire") or d:IsA("ParticleEmitter")) and (d :: any).Enabled == true then
			return true
		end
	end
	return false
end

local function resetForNight()
	night += 1
	cancelComplete()
	hammerToken += 1
	tickQueued = false
	table.clear(gripping)
	clearHands()
	table.clear(credit)
	table.clear(lastHint)
	local t = serverNow()
	progress, rate, stampAt = 0, 0, t
	pubP, pubAt, pubRate = 0, t, 0
	peak = 0
	hands, need = 0, 1
	lit, closed, litInfo = false, false, nil
	firstHandAt, lastHandAt = nil, nil
	testSkipStory = false
	parked, releaseAt, clearSince = false, 0, nil
	burst = false
	leadHand, leadPosition, approachPosition = nil, nil, nil
	approachDistance = 0
	stopApproachSounds()
	darkList = nil
	lastClockAt = os.clock()
	State.set("LampLitAt", 0)
	State.set("LampLitBy", "")
	State.set("LampGhostAt", nil)
	State.set("LampHolderAt", nil)
	State.set("LampHolderId", nil)
	if mode ~= "team" then
		return
	end
	local pp = prompt
	if pp then
		local want = cfg("PromptHoldSeconds", 3600)
		if pp.HoldDuration ~= want then
			warnOnce("holdDuration", "another script changed the lamp prompt's HoldDuration; setting it back to " .. want)
			pp.HoldDuration = want
		end
		pp.ActionText = "Light the lamp"
		pp.ObjectText = "Kuthu vilakku"
	end
	publish(true)
end

local function endOfNight()
	stopApproachSounds()
	local t = serverNow()
	if mode == "team" then
		settle(t)
	end
	cancelComplete()
	hammerToken += 1
	-- an admin or legacy win: the film still plays (LampLitBy stays "")
	if not lit and (State.get("NightResult") == "win" or lampOn()) and (tonumber(State.get("LampLitAt")) or 0) == 0 then
		State.set("LampLitBy", "")
		State.set("LampLitAt", t)
	end
	if not lit then
		restoreDark()
	end
	-- no Ghost calls: GameManager has already frozen or banished her
	parked = false
	releaseAt = 0
	clearSince = nil
	rate = 0
	pubP, pubAt, pubRate = math.clamp(progress, 0, 1), t, 0
	hands = 0
	clearHands()
	table.clear(gripping)
	publish()
end

local function onPhase()
	local ph = phase()
	if ph == "Playing" then
		resetForNight()
	elseif ph == "Ended" then
		endOfNight()
	elseif ph == "Intermission" then
		meterJson = ""
		State.set("LampMeter", "")
	end
end

goLegacy = function(reason: string)
	stopApproachSounds()
	local wasParked = parked
	mode = "legacy"
	warnOnce("legacy", "using GameManager's own lamp hold: " .. tostring(reason))
	cancelComplete()
	hammerToken += 1
	tickQueued = false
	pcall(restoreDark)
	parked = false
	releaseAt = 0
	clearSince = nil
	if wasParked then
		pcall(function()
			local m = Ghost.getModel()
			if m then
				m:SetAttribute("Manifest", false)
			end
		end)
		if typeof(Ghost.releaseHold) == "function" then
			task.spawn(pcall, Ghost.releaseHold, nil) -- back to wandering (pathfinding yields)
		end
	end
	local pp = prompt
	if pp then
		pcall(function()
			local lampCfg = (Config :: any).Lamp
			local hold = if type(lampCfg) == "table" then tonumber(lampCfg.HoldSeconds) else nil
			pp.HoldDuration = hold or 4
			pp.ActionText = "Light the lamp"
			pp.ObjectText = "Kuthu vilakku"
		end)
	end
	table.clear(gripping)
	pcall(clearHands)
	meterJson = ""
	State.set("LampMode", "legacy")
	State.set("LampMeter", "")
end

-- WIRING -------------------------------------------------------------------------

local function onGrip(p: Player)
	if mode ~= "team" or typeof(p) ~= "Instance" or not p:IsA("Player") then
		return
	end
	local already = gripping[p] == true
	gripping[p] = true
	local ok, reason = check(p)
	if not ok and reason then
		hint(p, reason)
	end
	if not already then
		markDirty()
	end
end

local function onRelease(p: Player)
	if gripping[p] then
		gripping[p] = nil
		markDirty()
	end
end

local function isLampPrompt(inst: Instance): boolean
	return inst:IsA("ProximityPrompt") and inst.Name ~= "FlavourPrompt" and inst.Name ~= "RoutinePrompt"
end

-- GameManager's lamp prompt: the first prompt on the lamp that is not a story or routine prompt.
local function findPrompt(l: Instance, timeout: number): ProximityPrompt?
	local deadline = os.clock() + timeout
	repeat
		for _, child in l:GetChildren() do
			if isLampPrompt(child) then
				return child :: ProximityPrompt
			end
		end
		task.wait(0.25)
	until os.clock() >= deadline
	return nil
end

local function bindPrompt(pp: ProximityPrompt)
	for _, c in promptConns do
		c:Disconnect()
	end
	table.clear(promptConns)
	prompt = pp
	table.insert(promptConns, pp.PromptButtonHoldBegan:Connect(onGrip))
	table.insert(promptConns, pp.PromptButtonHoldEnded:Connect(onRelease))
	if mode == "team" then
		pp.HoldDuration = cfg("PromptHoldSeconds", 3600)
	end
end

local function watchPlayer(p: Player)
	if playerConns[p] then
		return
	end
	local list: { RBXScriptConnection } = {}
	table.insert(
		list,
		p.CharacterRemoving:Connect(function()
			gripping[p] = nil
			markDirty()
		end)
	)
	for _, attr in WATCHED_ATTRIBUTES do
		table.insert(list, p:GetAttributeChangedSignal(attr):Connect(markDirty))
	end
	playerConns[p] = list
end

local function forgetPlayer(p: Player)
	gripping[p] = nil
	valid[p] = nil
	credit[p] = nil
	lastHint[p] = nil
	local list = playerConns[p]
	playerConns[p] = nil
	if list then
		for _, c in list do
			c:Disconnect()
		end
	end
	markDirty()
end

-- STUDIO TEST SWITCH ---------------------------------------------------------------

-- workspace attribute LampFinaleTest = "ready" (Studio only, during Playing): skips the TV,
-- finishes every routine, gives the lamp items and puts everyone standing in the pooja room.
local function runStudioTest()
	if testRunning or (workspace:GetAttribute("LampFinaleTest") ~= "ready"
		and workspace:GetAttribute("LampClimaxTest") ~= "ready") then
		return
	end
	testRunning = true
	task.spawn(function()
		local ok, err = pcall(function()
			if phase() ~= "Playing" then
				error("it needs a night in progress (Phase Playing)")
			end
			if State.get("TVDone") ~= true then
				local tvModule = Modules:FindFirstChild("TV")
				local TV: any = if tvModule then require(tvModule :: ModuleScript) else nil
				local clock = tonumber(State.get("Clock")) or 0
				local tvMinutes = nightCfg("TVMinutes", 21 * 60)
				if clock < tvMinutes and GM and typeof(GM.debugAddMinutes) == "function" then
					GM.debugAddMinutes(tvMinutes - clock)
					task.wait(2.5)
				end
				local deadline = os.clock() + 10
				while State.get("TVDone") ~= true and os.clock() < deadline and phase() == "Playing" do
					if TV and typeof(TV.skip) == "function" then
						TV.skip()
					end
					task.wait(0.5)
				end
				if State.get("TVDone") ~= true then
					error("the TV serial did not finish")
				end
				task.wait(0.5)
			end
			local done = false
			for _ = 1, 6 do
				if phase() ~= "Playing" then
					error("the night ended")
				end
				local okC, res = pcall(RoutineManager.debugCompleteAll)
				if okC and res == true then
					done = true
					break
				end
				task.wait(0.5)
			end
			if not done then
				error("could not complete the routines")
			end
			Items.debugGiveAll()
			testSkipStory = true -- the debug routines skip the teammate's story beats
			local routinesCfg = (Config :: any).Routines
			local doneDelay = if type(routinesCfg) == "table" then tonumber(routinesCfg.DoneDelaySeconds) else nil
			task.wait((doneDelay or 3) + 0.5) -- GameManager unlocks the pooja door meanwhile
			if phase() ~= "Playing" then
				error("the night ended")
			end
			local f = floor
			if f then
				-- 4 studs in front of the lamp, on the floor centre's side (inside HandReach and the prompt's range)
				local lp = lampPos()
				local towards = flat(f.Position - lp)
				local pos = if towards.Magnitude > 0.1
					then Vector3.new(lp.X, f.Position.Y + 3, lp.Z) + towards.Unit * 4
					else f.Position + Vector3.new(0, 3, 3)
				local face = Vector3.new(lp.X, pos.Y, lp.Z)
				local cf = CFrame.lookAt(pos, face)
				local players = Players:GetPlayers()
				for i, p in players do
					local character = p.Character
					if character and p:GetAttribute("Downed") ~= true and p:GetAttribute("Hidden") ~= true then
						local place = pos + cf.RightVector * (i - (#players + 1) / 2) * 1.6
						character:PivotTo(CFrame.lookAt(place, face))
					end
				end
			end
			print("[LampFinale] LampFinaleTest: ready. Hold E on the lamp.")
		end)
		if not ok then
			warn("[LampFinale] LampFinaleTest: " .. tostring(err))
		end
		workspace:SetAttribute("LampFinaleTest", nil)
		workspace:SetAttribute("LampClimaxTest", nil)
		testRunning = false
	end)
end

-- PUBLIC -------------------------------------------------------------------------

-- For NightReport: mode, the lighting (nil unless the family lit it: { clock, at, hands }) and
-- the highest the ring reached tonight (0..1).
function LampFinale.snapshot(): { [string]: any }
	return { mode = mode, lit = litInfo, peak = math.clamp(math.max(peak, progress), 0, 1) }
end

function LampFinale.start()
	if started then
		return
	end
	started = true

	-- LampLitAt bookkeeping and the meter reset run in every mode (a legacy or admin win still films).
	State.Folder:GetAttributeChangedSignal("Phase"):Connect(function()
		safe(onPhase)
	end)

	if cfg("Enabled", true) == false then
		goLegacy("disabled (Config.LampFinale.Enabled = false)")
		return
	end

	local m = workspace:WaitForChild("Map", 10)
	map = m
	local interact = m and m:FindFirstChild("Interact")
	lamp = if interact then interact:WaitForChild("PoojaLamp", 10) else nil
	local structure = m and m:FindFirstChild("Structure")
	local f = structure and structure:FindFirstChild("Floor_Pooja")
	floor = if f and f:IsA("BasePart") then f else nil
	local doorsFolder = m and m:FindFirstChild("Doors")
	local d = doorsFolder and doorsFolder:FindFirstChild(DOOR_NAME)
	door = if d and d:IsA("BasePart") then d else nil
	local h = door and door:FindFirstChild("HingeAngle")
	hinge = if h and h:IsA("NumberValue") then h else nil
	local l = lamp
	local pp = if l then findPrompt(l, 10) else nil
	local okGM, gm = pcall(function()
		return require(Modules:WaitForChild("GameManager", 5) :: ModuleScript)
	end)
	GM = if okGM then gm else nil
	if not l or not floor or not pp then
		goLegacy("the lamp, Floor_Pooja or the lamp prompt is missing")
		return
	end
	if typeof(GM) ~= "table" or typeof(GM.debugFinish) ~= "function" then
		goLegacy("GameManager.debugFinish is missing")
		return
	end
	if not door then
		warnOnce("door", "Map.Doors." .. DOOR_NAME .. " is missing: she will not be parked at the door")
	end

	bindPrompt(pp)
	l.ChildAdded:Connect(function(child)
		if isLampPrompt(child) and child ~= prompt then
			bindPrompt(child :: ProximityPrompt) -- the prompt was recreated
			table.clear(gripping)
			markDirty()
		end
	end)
	Players.PlayerAdded:Connect(watchPlayer)
	for _, p in Players:GetPlayers() do
		watchPlayer(p)
	end
	Players.PlayerRemoving:Connect(forgetPlayer)
	PlayerService.DownedChanged.Event:Connect(markDirty)
	State.Folder:GetAttributeChangedSignal("TVDone"):Connect(markDirty)
	State.Folder:GetAttributeChangedSignal("Clock"):Connect(function()
		lastClockAt = os.clock()
	end)
	RoutineManager.Changed.Event:Connect(markDirty)
	Items.Collected.Event:Connect(markDirty)
	if RunService:IsStudio() then
		workspace:GetAttributeChangedSignal("LampFinaleTest"):Connect(runStudioTest)
		workspace:GetAttributeChangedSignal("LampClimaxTest"):Connect(runStudioTest)
	end

	-- last: from here on GameManager's prompt never wins by itself
	pp.HoldDuration = cfg("PromptHoldSeconds", 3600)
	mode = "team"
	State.set("LampMode", "team")
	RunService.Heartbeat:Connect(function()
		if parked and mode == "team" and not lit and not closed and phase() == "Playing" then
			local p = math.clamp(progress + rate * (serverNow() - stampAt), 0, 1)
			if burst or p >= cfg("BurstAt", 0.45) then
				safe(approach, p)
			end
		end
	end)
	if phase() == "Playing" then
		resetForNight() -- publishes the meter
	else
		meterJson = ""
		State.set("LampMeter", "") -- written at the next Playing
	end
	if RunService:IsStudio() then
		runStudioTest()
	end
end

return LampFinale
