-- LampBest: each player's earliest lamp (the in-game clock when their family lit it), kept in a
-- DataStore the same way Settings.luau keeps the settings.
--   Store  Config.LampFinale.BestStoreName (.. "_Studio" in Studio, so a test never touches live
--          bests), key "u_" .. UserId, value { v = 1, c = minutes since 00:00, t = os.time() }.
--   Player attributes for the Morning Report card:
--     LampBest       the best (fractional minutes), loaded on join and updated after a submit
--     LampBestPrev   the previous best when a new one was set (0 = first lamp ever)
--     LampNewBestId  the ReportId whose win set the new best (written last)
-- Budget: one GetAsync per join, at most one UpdateAsync per player per family win.
-- In Studio the DataStore only works with "Enable Studio Access to API Services"; without it
-- there is one warning and the card simply shows no best.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local LampBest = {}

local store: DataStore? = nil
local started = false
local warned = false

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

local function key(player: Player): string
	return "u_" .. player.UserId
end

local function warnOnce(what: string, err: any)
	if not warned then
		warned = true
		warn("[LampBest] could not " .. what .. " lamp bests (" .. tostring(err) .. "). The report card shows no best time.")
	end
end

local function load(player: Player)
	local s = store
	if not s then
		return
	end
	local ok, data = pcall(function()
		return s:GetAsync(key(player))
	end)
	if not ok then
		warnOnce("load", data)
		return
	end
	-- skip if they left, or a submit already set a newer best while this was loading
	if type(data) == "table" and typeof(data.c) == "number" and player.Parent and player:GetAttribute("LampBest") == nil then
		player:SetAttribute("LampBest", data.c)
	end
end

function LampBest.start()
	if started then
		return
	end
	started = true
	local name = cfg("BestStoreName", "Flat404LampBest") .. (if RunService:IsStudio() then "_Studio" else "")
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(name)
	end)
	if ok then
		store = result
	else
		warnOnce("open the DataStore for", result)
	end
	Players.PlayerAdded:Connect(function(player)
		task.spawn(load, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(load, player)
	end
end

-- After a family win: keep `minutes` if it is earlier than the stored best. Returns at once.
function LampBest.submit(player: Player, minutes: number?, reportId: number)
	task.spawn(function()
		local s = store
		if not s or typeof(minutes) ~= "number" then
			return
		end
		local isNew, prev = false, 0
		local ok, err = pcall(function()
			s:UpdateAsync(key(player), function(old)
				-- recomputed on every retry
				local oldC = if type(old) == "table" and typeof(old.c) == "number" then old.c else nil
				isNew = oldC == nil or minutes < oldC - 0.001
				prev = oldC or 0
				if not isNew then
					return nil -- cancels the write
				end
				return { v = 1, c = math.floor(minutes * 100) / 100, t = os.time() }
			end)
		end)
		if not ok then
			warnOnce("save", err)
			return
		end
		if not player.Parent then
			return
		end
		if isNew then
			player:SetAttribute("LampBestPrev", prev)
			player:SetAttribute("LampBest", minutes)
			player:SetAttribute("LampNewBestId", reportId) -- last: the card stamps NEW BEST when this equals report.id
		else
			player:SetAttribute("LampBest", prev)
		end
	end)
end

return LampBest
