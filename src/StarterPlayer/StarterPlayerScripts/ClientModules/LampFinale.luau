-- LampFinale (client): starts the shared lamp ring and decides when this screen plays the lamp-lit
-- film and shows the morning report card. The server (ServerScriptService/Modules/LampFinale and
-- NightReport) owns everything; this only reads GameState attributes:
--   LampLitAt  the moment the flame caught (server time): the film plays if it is fresh
--   ReportId / Report  the night's report (JSON v1): a win card after the film, a loss card
--              LossCardDelaySeconds after the HUD's own MIDNIGHT / SHE TOOK EVERYONE title
--   Phase      "Playing" closes the card and ends any film
-- A player who joins during Ended or Intermission gets the card only, no film.
-- Every piece is optional: if one module fails to load, the others still run (ClientMain starts
-- this with a plain task.spawn, and the night works without any of it).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FinaleUI = require(script.Parent:WaitForChild("FinaleUI"))

local cfg = FinaleUI.cfg

local LampFinale = {}

local gameState: Instance
local LampFilm: any = nil
local MorningReport: any = nil
local Cutscene: any = nil

local filmPlaying = false
local filmLitAt = 0 -- the LampLitAt the film last played for (never twice for one flame)
local pending: any = nil -- a win report waiting for the film to end
local current: any = nil -- the report on the card now
local handledId: number? = nil

local function load(name: string): any
	local module = script.Parent:WaitForChild(name, 5)
	if not module then
		warn("[LampFinale] missing ClientModules." .. name)
		return nil
	end
	local ok, result = pcall(require, module)
	if not ok then
		warn("[LampFinale] " .. name .. " did not load: " .. tostring(result))
		return nil
	end
	return result
end

local function cutscenePlaying(): boolean
	if not Cutscene or typeof(Cutscene.isPlaying) ~= "function" then
		return false
	end
	local ok, busy = pcall(Cutscene.isPlaying)
	return ok and busy == true
end

-- THE REPORT ----------------------------------------------------------------------------------------

local function num(value: any, default: number): number
	if typeof(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge then
		return value
	end
	return default
end

local function int(value: any, default: number, lo: number, hi: number): number
	return math.clamp(math.floor(num(value, default)), lo, hi)
end

-- Report JSON v1 -> a clean table, or nil when it is not the report `wantId` names.
local function validate(raw: any, wantId: any): any
	if typeof(wantId) ~= "number" then
		return nil
	end
	local t = FinaleUI.decode(raw)
	if not t or t.id ~= wantId then
		return nil
	end
	local result = t.result
	if result ~= "win" and result ~= "midnight" and result ~= "caught" then
		return nil
	end
	local source = t.source
	if source ~= "family" and source ~= "admin" and source ~= "legacy" then
		source = ""
	end
	local items = {}
	for _, name in { "Key", "Oil", "Matches" } do
		local item = if typeof(t.items) == "table" then t.items[name] else nil
		items[name] = {
			found = typeof(item) == "table" and item.found == true,
			by = if typeof(item) == "table" then FinaleUI.cut(item.by, 40) else "",
		}
	end
	local hands = {}
	if typeof(t.hands) == "table" then
		for _, hand in t.hands do
			if #hands >= 4 then
				break
			end
			if typeof(hand) == "table" and typeof(hand.n) == "string" and hand.n ~= "" then
				table.insert(hands, { n = FinaleUI.cut(hand.n, 40), s = int(hand.s, 0, 0, 100000) })
			end
		end
	end
	return {
		v = 1,
		id = wantId,
		night = int(t.night, 1, 0, 100000),
		result = result,
		source = source,
		litClock = if typeof(t.litClock) == "number" and t.litClock == t.litClock then math.clamp(t.litClock, 0, 2880) else nil,
		endClock = int(t.endClock, 0, 0, 2880),
		realSeconds = int(t.realSeconds, 0, 0, 1000000),
		routinesDone = int(t.routinesDone, 0, 0, 999),
		routinesTotal = int(t.routinesTotal, 0, 0, 999),
		items = items,
		hands = hands,
		taken = int(t.taken, 0, 0, 999),
		back = int(t.back, 0, 0, 999),
		peak = int(t.peak, 0, 0, 100),
		record = t.record == true,
		tip = FinaleUI.cut(t.tip, 200),
		endedAt = num(t.endedAt, FinaleUI.serverNow()),
	}
end

local function showReport(report: any)
	if not MorningReport then
		return
	end
	current = report
	local ok, err = pcall(MorningReport.show, report)
	if not ok then
		warn("[LampFinale] report card: " .. tostring(err))
	end
end

-- THE FILM ------------------------------------------------------------------------------------------

-- Called by the film when it ends or is skipped, BEFORE it gives the other screens back.
local function onFilmDone()
	filmPlaying = false
	local report = pending
	pending = nil
	if report and gameState:GetAttribute("Phase") ~= "Playing" then
		showReport(report)
	end
end

local function maybeFilm()
	if not LampFilm or filmPlaying then
		return
	end
	if cfg("ReportEnabled", true) == false or cfg("FilmEnabled", true) == false then
		return
	end
	local litAt = gameState:GetAttribute("LampLitAt")
	if typeof(litAt) ~= "number" or litAt <= 0 or litAt == filmLitAt then
		return
	end
	local phase = gameState:GetAttribute("Phase")
	if phase ~= "Playing" and phase ~= "Ended" then
		return
	end
	if FinaleUI.serverNow() - litAt >= cfg("FilmLiveWindowSeconds", 3) then
		return
	end
	if cutscenePlaying() then
		return
	end
	filmLitAt = litAt
	-- a win card that beat the flame here waits for the film (the card would cover it)
	if current and current.result == "win" and MorningReport and MorningReport.isOpen() then
		pending = current
		pcall(MorningReport.hide)
	end
	filmPlaying = true
	local by = gameState:GetAttribute("LampLitBy")
	local ok, started = pcall(LampFilm.play, litAt, if typeof(by) == "string" then by else "", onFilmDone)
	if not ok or started ~= true then
		if not ok then
			warn("[LampFinale] film: " .. tostring(started))
		end
		filmPlaying = false
		local report = pending
		pending = nil
		if report then
			showReport(report)
		end
	end
end

-- EVENTS --------------------------------------------------------------------------------------------

local function onReport()
	if cfg("ReportEnabled", true) == false or not MorningReport then
		return
	end
	local id = gameState:GetAttribute("ReportId")
	if typeof(id) ~= "number" or id == handledId then
		return
	end
	-- (Report is written before ReportId; if they arrive apart, the Report signal calls this again)
	local report = validate(gameState:GetAttribute("Report"), id)
	if not report then
		return
	end
	handledId = id
	if report.result == "win" then
		maybeFilm() -- (an admin or legacy win sets LampLitAt together with Ended)
		if filmPlaying then
			pending = report
		else
			showReport(report)
		end
	else
		-- the HUD's own title first
		local delaySeconds = math.clamp(report.endedAt + cfg("LossCardDelaySeconds", 2.5) - FinaleUI.serverNow(), 0, 10)
		task.delay(delaySeconds, function()
			if handledId == report.id and gameState:GetAttribute("ReportId") == report.id
				and gameState:GetAttribute("Phase") ~= "Playing"
			then
				showReport(report)
			end
		end)
	end
end

local function onPhase()
	local phase = gameState:GetAttribute("Phase")
	if phase == "Playing" then
		pending = nil
		current = nil
		if LampFilm then
			pcall(LampFilm.finish)
		end
		filmPlaying = false
		if MorningReport then
			pcall(MorningReport.hide)
		end
	elseif phase == "Ended" then
		maybeFilm()
	end
end

function LampFinale.init()
	gameState = ReplicatedStorage:WaitForChild("GameState")

	local LampRing = load("LampRing")
	if LampRing then
		local ok, err = pcall(LampRing.init)
		if not ok then
			warn("[LampFinale] LampRing did not start: " .. tostring(err))
		end
	end
	LampFilm = load("LampFilm")
	MorningReport = load("MorningReport")
	Cutscene = load("Cutscene")
	for _, module in { LampFilm, MorningReport } do
		if module and typeof(module.init) == "function" then
			local ok, err = pcall(module.init) -- (Studio test switches)
			if not ok then
				warn("[LampFinale] " .. tostring(err))
			end
		end
	end

	gameState:GetAttributeChangedSignal("LampLitAt"):Connect(maybeFilm)
	gameState:GetAttributeChangedSignal("ReportId"):Connect(onReport)
	gameState:GetAttributeChangedSignal("Report"):Connect(onReport)
	gameState:GetAttributeChangedSignal("Phase"):Connect(onPhase)

	-- joined after the night ended: the card only
	local phase = gameState:GetAttribute("Phase")
	if (phase == "Ended" or phase == "Intermission") and MorningReport and cfg("ReportEnabled", true) ~= false then
		local id = gameState:GetAttribute("ReportId")
		local report = validate(gameState:GetAttribute("Report"), id)
		if report and gameState:GetAttribute("NightResult") == report.result then
			handledId = id
			showReport(report)
		end
	end
end

return LampFinale
