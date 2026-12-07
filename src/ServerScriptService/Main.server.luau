-- Server entry point. All the real logic lives in the Modules folder.
-- A public server is the lobby (Lobby.luau); a room's reserved server runs the night (GameManager.luau).
local Modules = script.Parent:WaitForChild("Modules")
local mode = require(Modules:WaitForChild("ServerMode")).get()
if mode == "Lobby" then
	require(Modules:WaitForChild("Lobby")).start()
else
	require(Modules:WaitForChild("GameManager")).start()
	-- Lamp finale + morning report, the hauntings (doors that slam, vessels that fall) and the
	-- corridor's set dressing (optional: if a module is missing or fails, the night runs exactly as before)
	for _, name in { "NightReport", "LampFinale", "Hauntings", "SetDressing" } do
		local module = Modules:FindFirstChild(name)
		if module then
			local ok, err = pcall(function()
				require(module).start()
			end)
			if not ok then
				warn("[Flat404] " .. name .. " did not start: " .. tostring(err))
			end
		end
	end
end
