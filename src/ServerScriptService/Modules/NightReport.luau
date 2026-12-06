-- NightReport: what the Morning Report card shows (server).
--
-- It listens to the night (GameState Phase, PlayerService.DownedChanged, Items.Collected and,
-- read-only, the AdminCommand remote) and, when a night ends, writes one JSON report for the
-- clients' card (ClientModules/MorningReport):
--   GameState NightResult  "" | "win" | "midnight" | "caught" | "empty" (GameManager's finishRound
--                          sets it; inferred here when that line is missing). "" at Playing.
--   GameState Report       JSON v1 (see AGENTS.md, "Lamp finale + morning report"), never for "empty"
--   GameState ReportId     +1 per report, written AFTER Report
--   GameState NextNightAt  server time the next night should start (0 = unknown / Playing)
-- A family win (LampFinale.snapshot().lit) is a record unless admin tools were used (Studio
-- always counts, into its own "_Studio" store): LampBest keeps each player's earliest lamp.
-- LampFinale and LampBest are optional; without them the card still gets a report.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local Modules = script.Parent
local State = require(Modules:WaitForChild("State"))
local RoutineManager = require(Modules:WaitForChild("RoutineManager"))
local PlayerService = require(Modules:WaitForChild("PlayerService"))
local Items = require(Modules:WaitForChild("Items"))

local NightReport = {}

local LAMP_ITEMS = { "Key", "Oil", "Matches" }
local ITEM_WORDS = { Key = "KEY", Oil = "OIL", Matches = "MATCHBOX" }

local started = false
local nights = 0 -- this module's own count (GameState.Night stays 1)
local startedAt = 0 -- server time the night's Playing began
local taken, back = 0, 0
local downedNow: { [Player]: boolean } = {}
local finder: { [string]: string } = { Key = "", Oil = "", Matches = "" }
local adminUsed, adminWin = false, false
local reportId = 0
local warned: { [string]: boolean } = {}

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

local function warnOnce(key: string, message: string)
	if not warned[key] then
		warned[key] = true
		warn("[NightReport] " .. message)
	end
end

-- A sibling module that may be missing (or fail to load): nil then.
local function optional(name: string): any
	local module = Modules:FindFirstChild(name)
	if not module or not module:IsA("ModuleScript") then
		return nil
	end
	local ok, result = pcall(require, module)
	if not ok then
		warnOnce("require" .. name, name .. " failed to load: " .. tostring(result))
		return nil
	end
	return result
end

local function lampOn(): boolean
	local map = workspace:FindFirstChild("Map")
	local interact = map and map:FindFirstChild("Interact")
	local lamp = interact and interact:FindFirstChild("PoojaLamp")
	if not lamp then
		return false
	end
	for _, d in lamp:GetDescendants() do
		if (d:IsA("Light") or d:IsA("Fire") or d:IsA("ParticleEmitter")) and (d :: any).Enabled == true then
			return true
		end
	end
	return false
end

-- One line for the loss card, from what went wrong (the first that fits).
local function pickTip(result: string, jobsLeft: number, missing: { string }, peak: number): string
	if jobsLeft > 0 then
		return "Tip: split up. Her evening still had " .. jobsLeft .. (if jobsLeft == 1 then " job left." else " jobs left.")
	end
	if #missing > 0 then
		return "Tip: find the " .. (ITEM_WORDS[missing[1]] or string.upper(missing[1])) .. " before you go to the lamp."
	end
	if peak > 0 and peak < 100 then
		return "Tip: hold the lamp together. Every extra hand makes it faster."
	end
	if result == "caught" then
		return "Tip: hide when her anklets come close."
	end
	return "Tip: go to the lamp as soon as the pooja door opens."
end

local function nextNightAfterEnd(now: number): number
	return now + nightCfg("EndScreenSeconds", 14) + nightCfg("IntermissionSeconds", 12)
end

local function build()
	local now = workspace:GetServerTimeNow()
	local LampFinale = optional("LampFinale")
	local snap: { [string]: any } = {}
	if LampFinale and typeof(LampFinale.snapshot) == "function" then
		local ok, s = pcall(LampFinale.snapshot)
		if ok and type(s) == "table" then
			snap = s
		end
	end
	local lit = if type(snap.lit) == "table" then snap.lit else nil

	local result = State.get("NightResult")
	if typeof(result) ~= "string" or result == "" then
		if #Players:GetPlayers() == 0 then
			result = "empty"
		elseif lit or lampOn() then
			result = "win"
		elseif (tonumber(State.get("Clock")) or 0) >= nightCfg("EndMinutes", 24 * 60) then
			result = "midnight"
		else
			result = "caught"
		end
		State.set("NightResult", result)
	end
	if result ~= "win" and result ~= "midnight" and result ~= "caught" then
		State.set("NextNightAt", nextNightAfterEnd(now)) -- "empty": no card
		return
	end
	if cfg("ReportEnabled", true) == false then
		State.set("NextNightAt", nextNightAfterEnd(now))
		return
	end

	local source = ""
	if result == "win" then
		source = if lit then "family" elseif adminWin then "admin" else "legacy"
	end
	local record = result == "win" and source == "family" and (RunService:IsStudio() or not adminUsed)

	local total, done = 0, 0
	pcall(function()
		total = #RoutineManager.ids()
		done = math.max(0, total - RoutineManager.remaining())
	end)

	local litClock: number? = nil
	if lit and typeof(lit.clock) == "number" then
		litClock = lit.clock
	elseif result == "win" then
		litClock = tonumber(State.get("Clock"))
	end
	local endAt = if lit and typeof(lit.at) == "number" then lit.at else now
	local realSeconds = if startedAt > 0 then math.max(0, math.floor(endAt - startedAt + 0.5)) else 0

	local items = {}
	local missing: { string } = {}
	for _, name in LAMP_ITEMS do
		local found = Items.has(name)
		items[name] = { found = found, by = finder[name] or "" }
		if not found then
			table.insert(missing, name)
		end
	end

	local hands = {}
	if source == "family" and lit and type(lit.hands) == "table" then
		for _, h in lit.hands do
			if #hands >= 4 then
				break
			end
			if type(h) == "table" and typeof(h.n) == "string" then
				table.insert(hands, { n = h.n, s = math.floor(tonumber(h.s) or 0) })
			end
		end
	end

	local peak = math.clamp(math.floor((tonumber(snap.peak) or 0) * 100 + 0.5), 0, 100)
	local tip = if result ~= "win" then pickTip(result, math.max(0, total - done), missing, peak) else ""

	local id = reportId + 1
	local report = {
		v = 1,
		id = id,
		night = nights,
		result = result,
		source = source,
		litClock = litClock, -- nil (left out) on a loss
		endClock = math.floor(tonumber(State.get("Clock")) or 0),
		realSeconds = realSeconds,
		routinesDone = done,
		routinesTotal = total,
		items = items,
		hands = hands,
		taken = taken,
		back = back,
		peak = peak,
		record = record,
		tip = tip,
		endedAt = now,
	}
	local ok, json = pcall(function()
		return HttpService:JSONEncode(report)
	end)
	if not ok then
		warnOnce("encode", "could not encode the report: " .. tostring(json))
		State.set("NextNightAt", nextNightAfterEnd(now))
		return
	end
	reportId = id
	State.set("Report", json)
	State.set("ReportId", reportId) -- after Report: clients show a card only when ReportId == Report.id
	State.set("NextNightAt", nextNightAfterEnd(now))

	if record and lit and typeof(lit.clock) == "number" then
		local LampBest = optional("LampBest")
		if LampBest and typeof(LampBest.submit) == "function" then
			for _, p in Players:GetPlayers() do
				local okSubmit, err = pcall(LampBest.submit, p, lit.clock, reportId) -- async
				if not okSubmit then
					warnOnce("submit", "LampBest.submit failed: " .. tostring(err))
				end
			end
		end
	end
end

local function onPlaying()
	nights += 1
	startedAt = workspace:GetServerTimeNow()
	taken, back = 0, 0
	table.clear(downedNow)
	finder = { Key = "", Oil = "", Matches = "" }
	adminUsed, adminWin = false, false
	State.set("NightResult", "")
	State.set("NextNightAt", 0)
end

local function onEnded()
	-- deferred, so LampFinale's own Ended handler (snapshot, LampLitAt) has run first
	task.defer(function()
		local ok, err = pcall(build)
		if not ok then
			warn("[NightReport] could not build the report: " .. tostring(err))
		end
	end)
end

local function onIntermission()
	State.set("NextNightAt", workspace:GetServerTimeNow() + nightCfg("IntermissionSeconds", 12))
end

local function onDowned(p: Player, isDowned: boolean)
	if State.get("Phase") ~= "Playing" or typeof(p) ~= "Instance" then
		return
	end
	if isDowned == true then
		taken += 1
		downedNow[p] = true
	else
		-- only a real revive: not a death while downed, not leaving the game
		if downedNow[p] and p.Parent and p:GetAttribute("Downed") == false then
			back += 1
		end
		downedNow[p] = nil
	end
end

local function onCollected(name: string, player: Player?)
	if typeof(name) ~= "string" or finder[name] == nil or finder[name] ~= "" then
		return
	end
	if typeof(player) == "Instance" and (player :: Instance):IsA("Player") then
		finder[name] = (player :: Player).DisplayName
	end
end

-- Listen only: Admin.luau decides and runs the command.
local function onAdmin(p: Player, name: any, arg: any)
	if State.get("Phase") ~= "Playing" or p:GetAttribute("IsAdmin") ~= true then
		return
	end
	adminUsed = true
	if name == "win" or (name == "night" and arg == "win") then
		adminWin = true
	end
end

function NightReport.start()
	if started then
		return
	end
	started = true
	reportId = math.max(0, math.floor(tonumber(State.get("ReportId")) or 0))

	local LampBest = optional("LampBest")
	if LampBest and typeof(LampBest.start) == "function" then
		local ok, err = pcall(LampBest.start)
		if not ok then
			warnOnce("best", "LampBest did not start: " .. tostring(err))
		end
	end

	State.Folder:GetAttributeChangedSignal("Phase"):Connect(function()
		local ph = State.get("Phase")
		if ph == "Playing" then
			onPlaying()
		elseif ph == "Ended" then
			onEnded()
		elseif ph == "Intermission" then
			onIntermission()
		end
	end)
	PlayerService.DownedChanged.Event:Connect(onDowned)
	Items.Collected.Event:Connect(onCollected)
	State.Remotes.AdminCommand.OnServerEvent:Connect(onAdmin)
	Players.PlayerRemoving:Connect(function(p)
		downedNow[p] = nil
	end)

	if State.get("Phase") == "Playing" then
		onPlaying()
	end
end

return NightReport
