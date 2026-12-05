-- Party: the room a reserved server was made for (Lobby.luau sends its member list along with the
-- teleport), so the first night waits until the whole room has arrived; and the way back to the
-- lobby (the HUD's LOBBY button fires Remotes.BackToLobby).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local State = require(script.Parent:WaitForChild("State"))
local ServerMode = require(script.Parent:WaitForChild("ServerMode"))

local Party = {}

local expected: { number }? = nil -- user ids of the room, from the first player who brought them
local leaving: { [Player]: boolean } = {}

-- How many of the room are here, and how many there are (0, 0 when nobody came from a room).
function Party.arrival(): (number, number)
	if not expected then
		return 0, 0
	end
	local here = 0
	for _, id in expected do
		if Players:GetPlayerByUserId(id) then
			here += 1
		end
	end
	return here, #expected
end

-- Blocks until the whole room is here, or Config.Lobby.ArrivalTimeoutSeconds have passed.
-- onWait(here, total) is called while waiting.
function Party.waitForRoom(onWait: (number, number) -> ())
	local deadline = os.clock() + Config.Lobby.ArrivalTimeoutSeconds
	while os.clock() < deadline do
		local here, total = Party.arrival()
		if total == 0 or here >= total then
			return
		end
		onWait(here, total)
		task.wait(0.5)
	end
end

local function backToLobby(player: Player)
	if leaving[player] then
		return
	end
	leaving[player] = true
	State.notify(player, "Going back down to the lobby...", "info")
	-- no server option: Roblox picks a public lobby server (or the VIP lobby the player came from)
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(game.PlaceId, { player })
	end)
	if not ok then
		warn("Party: back to lobby failed:", err)
		leaving[player] = nil
		State.notify(player, if RunService:IsStudio()
			then "Teleports need Test mode in Studio."
			else "Could not reach the lobby. Try again.", "warn")
	end
end

function Party.init()
	local function onPlayerAdded(player: Player)
		if not expected then
			local room = ServerMode.roomData(player)
			if room then
				expected = room.members
			end
		end
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		leaving[player] = nil
	end)
	State.Remotes.BackToLobby.OnServerEvent:Connect(backToLobby)
	TeleportService.TeleportInitFailed:Connect(function(player)
		if leaving[player] then
			leaving[player] = nil
			State.notify(player, "Could not reach the lobby. Try again.", "warn")
		end
	end)
end

return Party
