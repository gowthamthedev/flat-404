-- ServerMode: is this server the lobby or a room's night?
--   a public server, or a VIP server a player bought   -> "Lobby" (Lobby.luau)
--   a reserved server (the lobby's START teleports a room into a new one) -> "Game" (GameManager.luau)
-- Studio playtests have no private servers (PrivateServerId is always empty in Test mode), so there
-- the first player decides: one who was teleported by the lobby's START (join data with a
-- Flat404Room) means "Game"; otherwise the workspace attribute StudioServerMode ("Lobby"/"Game")
-- or Config.Lobby.StudioMode.
-- The mode is published as the ReplicatedStorage attribute ServerMode for the clients, and only the
-- SpawnLocations of that mode are enabled (Map.Lobby's for the lobby, the others for the game).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local ServerMode = {}

-- The room a player was teleported with by the lobby (validated), or nil.
function ServerMode.roomData(player: Player): { code: string, host: number, members: { number } }?
	local ok, join = pcall(function()
		return player:GetJoinData()
	end)
	local data = ok and typeof(join) == "table" and join.TeleportData
	local room = typeof(data) == "table" and data.Flat404Room
	if typeof(room) ~= "table" or typeof(room.members) ~= "table" then
		return nil
	end
	local members = {}
	for _, id in room.members do
		if typeof(id) == "number" and #members < Config.Lobby.MaxRoomSize then
			table.insert(members, id)
		end
	end
	if #members == 0 then
		return nil
	end
	return {
		code = if typeof(room.code) == "string" then string.sub(room.code, 1, 12) else "",
		host = if typeof(room.host) == "number" then room.host else 0,
		members = members,
	}
end

local function detect(): string
	if game.PrivateServerId ~= "" then
		return if game.PrivateServerOwnerId == 0 then "Game" else "Lobby"
	end
	if not RunService:IsStudio() then
		return "Lobby"
	end
	local first = Players:GetPlayers()[1] or Players.PlayerAdded:Wait()
	if ServerMode.roomData(first) then
		return "Game"
	end
	local override = workspace:GetAttribute("StudioServerMode")
	if override == "Lobby" or override == "Game" then
		return override
	end
	return if Config.Lobby.StudioMode == "Game" then "Game" else "Lobby"
end

local mode: string? = nil

-- Works the mode out once (in Studio it waits for the first player) and publishes it.
function ServerMode.get(): string
	if not mode then
		mode = detect()
		local map = workspace:WaitForChild("Map")
		local lobby = map:FindFirstChild("Lobby")
		for _, spawn in map:GetDescendants() do
			if spawn:IsA("SpawnLocation") then
				local inLobby = lobby ~= nil and spawn:IsDescendantOf(lobby)
				spawn.Enabled = inLobby == (mode == "Lobby")
			end
		end
		ReplicatedStorage:SetAttribute("ServerMode", mode)
		-- Studio: the first player may have spawned before the spawns were switched
		for _, player in Players:GetPlayers() do
			task.spawn(function()
				player:LoadCharacter()
			end)
		end
	end
	return mode :: string
end

return ServerMode
