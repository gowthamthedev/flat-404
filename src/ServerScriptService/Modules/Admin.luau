-- Admin: developer testing commands (server-side).
-- Only players approved by Admin.isAdmin(player) get the "IsAdmin" attribute and can run commands.
-- Every command is re-checked on the server so a modified client can never cheat.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local Modules = script.Parent
local State = require(Modules:WaitForChild("State"))
local Ghost = require(Modules:WaitForChild("Ghost"))
local TV = require(Modules:WaitForChild("TV"))
local RoutineManager = require(Modules:WaitForChild("RoutineManager"))
local Items = require(Modules:WaitForChild("Items"))
local PlayerService = require(Modules:WaitForChild("PlayerService"))
local Hide = require(Modules:WaitForChild("Hide"))
local Scares = require(Modules:WaitForChild("Scares"))

local Admin = {}

local initialized = false
local gameManagerRef: any = nil

-- Lazy require avoids a circular dependency since GameManager requires Admin.
local function getGameManager(): any
	if not gameManagerRef then
		gameManagerRef = require(Modules:WaitForChild("GameManager"))
	end
	return gameManagerRef
end

function Admin.isAdmin(player: Player): boolean
	local cfg = Config.Admin
	if RunService:IsStudio() and cfg and cfg.AllowInStudio then
		return true
	end
	if game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId then
		return true
	end
	if cfg and typeof(cfg.UserIds) == "table" and table.find(cfg.UserIds, player.UserId) ~= nil then
		return true
	end
	return false
end

local function handleCommand(player: Player, name: any, arg: any)
	if not Admin.isAdmin(player) then
		return
	end
	if typeof(name) ~= "string" then
		return
	end

	if name == "addMinutes" then
		if typeof(arg) ~= "number" or arg ~= arg then
			State.notify(player, "Invalid minutes.", "info")
			return
		end
		if State.get("Phase") ~= "Playing" then
			State.notify(player, "Clock only runs during a night.", "info")
			return
		end
		local mins = math.clamp(math.floor(arg), 1, 240)
		getGameManager().debugAddMinutes(mins)
		State.notify(player, string.format("Skipped clock forward %d min.", mins), "info")
	elseif name == "skipTV" then
		if State.get("Phase") ~= "Playing" then
			State.notify(player, "Wait for the night to start.", "info")
			return
		end
		if State.get("TVDone") == true then
			State.notify(player, "TV serial is already over.", "info")
			return
		end
		local clock = State.get("Clock") or 0
		if clock < Config.Night.TVMinutes then
			getGameManager().debugAddMinutes(Config.Night.TVMinutes - clock)
			task.delay(2.5, TV.skip)
			State.notify(player, "Advancing to 9:00 PM and skipping TV serial...", "info")
		else
			TV.skip()
			State.notify(player, "Skipping TV serial.", "info")
		end
	elseif name == "ghostToMe" then
		local _, msg = Ghost.debugComeTo(player)
		State.notify(player, msg, "info")
	elseif name == "ghostSearchNow" then
		local _, msg = Ghost.debugSearchNow(player)
		State.notify(player, msg, "info")
	elseif name == "ghostAway" then
		local _, msg = Ghost.debugSendAway()
		State.notify(player, msg, "info")
	elseif name == "huntNow" then
		local _, msg = RoutineManager.debugHuntNow()
		State.notify(player, msg, "info")
	elseif name == "ghostFreeze" then
		if typeof(arg) ~= "boolean" then
			State.notify(player, "Expected true or false for ghostFreeze.", "info")
			return
		end
		local frozen = Ghost.debugSetFrozen(arg)
		State.notify(player, "Ghost freeze: " .. (if frozen then "ON" else "OFF"), "info")
	elseif name == "godMode" then
		if typeof(arg) ~= "boolean" then
			State.notify(player, "Expected true or false for godMode.", "info")
			return
		end
		player:SetAttribute("AdminGod", arg)
		State.notify(player, "God mode: " .. (if arg then "ON" else "OFF"), "info")
	elseif name == "giveItems" then
		if State.get("Phase") ~= "Playing" then
			State.notify(player, "Wait for the night to start.", "info")
			return
		end
		Items.debugGiveAll()
		State.notify(player, "Gave team all lamp items (Key, Oil, Matches).", "info")
	elseif name == "completeRoutines" then
		if State.get("TVDone") ~= true then
			State.notify(player, "Routines have not begun yet (wait for TVDone).", "info")
			return
		end
		local _, msg = RoutineManager.debugCompleteAll()
		State.notify(player, msg, "info")
	elseif name == "kill" then
		if State.get("Phase") ~= "Playing" then
			State.notify(player, "Wait for the night to start.", "info")
			return
		end
		if PlayerService.isDowned(player) then
			State.notify(player, "You are already downed.", "info")
			return
		end
		PlayerService.down(player)
		State.notify(player, "Downed you for testing.", "info")
	elseif name == "revive" then
		if not PlayerService.isDowned(player) then
			State.notify(player, "You are not downed.", "info")
			return
		end
		PlayerService.revive(player)
		State.notify(player, "Revived you.", "info")
	elseif name == "teleport" then
		if typeof(arg) ~= "string" then
			State.notify(player, "Invalid teleport target.", "info")
			return
		end
		local map = workspace:FindFirstChild("Map")
		local markers = map and map:FindFirstChild("Markers")
		local marker = markers and markers:FindFirstChild(arg)
		if not marker or not marker:IsA("BasePart") then
			State.notify(player, "Marker not found: " .. arg, "info")
			return
		end
		local character = player.Character
		if not character then
			State.notify(player, "No character to teleport.", "info")
			return
		end
		if Hide.isHidden(player) then
			Hide.leave(player)
		else
			Hide.release(player)
		end
		character:PivotTo(marker.CFrame + Vector3.new(0, 3, 0))
		State.notify(player, "Teleported to " .. arg .. ".", "info")
	elseif name == "scareNow" then
		-- arg = "Door" | "Footprints" | "Anklets" | "Mirror" | "Whisper" | "Peek", or nil for a random one
		local kind = if typeof(arg) == "string" then arg else nil
		local done = Scares.trigger(player, kind)
		if done == "Mirror" then
			State.notify(player, "Mirror scare armed: look into the nearest mirror.", "info")
		elseif done == "Peek" then
			State.notify(player, "Peek armed: walk toward an open doorway.", "info")
		elseif not done then
			State.notify(player, "Couldn't do that scare here (no open door / mirror / room nearby).", "info")
		end
	elseif name == "win" or (name == "night" and arg == "win") then
		if getGameManager().debugFinish("lamp") then
			State.notify(player, "Ending night: win (lamp lit).", "info")
		else
			State.notify(player, "No active night to finish.", "info")
		end
	elseif name == "lose" or (name == "night" and arg == "lose") then
		if getGameManager().debugFinish("caught") then
			State.notify(player, "Ending night: lose (caught).", "info")
		else
			State.notify(player, "No active night to finish.", "info")
		end
	end
end

local function markIfAdmin(player: Player)
	if Admin.isAdmin(player) then
		player:SetAttribute("IsAdmin", true)
	end
end

function Admin.init()
	if initialized then
		return
	end
	initialized = true

	Players.PlayerAdded:Connect(markIfAdmin)
	for _, player in Players:GetPlayers() do
		markIfAdmin(player)
	end

	State.Remotes.AdminCommand.OnServerEvent:Connect(handleCommand)
end

return Admin
