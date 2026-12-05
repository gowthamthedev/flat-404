-- Server entry point. All the real logic lives in the Modules folder.
-- A public server is the lobby (Lobby.luau); a room's reserved server runs the night (GameManager.luau).
local Modules = script.Parent:WaitForChild("Modules")
local mode = require(Modules:WaitForChild("ServerMode")).get()
if mode == "Lobby" then
	require(Modules:WaitForChild("Lobby")).start()
else
	require(Modules:WaitForChild("GameManager")).start()
end
