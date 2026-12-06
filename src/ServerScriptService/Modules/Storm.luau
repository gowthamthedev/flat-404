-- Storm (server): the sky of the storm night, the same in a lobby server and a game server.
-- Heavy cloud, no stars, no moon, a dull blue haze. Everything that moves (rain, lightning, thunder) is drawn by
-- each client: ClientModules/Weather.luau, in the places the map gives (Map.Weather), at the
-- moments Shared/StormClock.luau gives. So nothing here runs after the server has started.
-- Tunables: Config.Storm.Clouds and Config.Storm.Sky.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local Storm = {}

-- Call after the server has set its Lighting (GameManager / Lobby setupLighting).
-- mode = "Lobby" or "Game": which Config.Storm.Sky colours the haze gets.
function Storm.setupSky(mode: string)
	local cfg = Config.Storm.Clouds
	local haze = Config.Storm.Sky[mode]
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere and haze then
		atmosphere.Color = haze.HazeColor
		atmosphere.Decay = haze.HazeDecay
	end
	local sky = Lighting:FindFirstChildOfClass("Sky") or Instance.new("Sky")
	sky.StarCount = 0
	sky.CelestialBodiesShown = false
	sky.Parent = Lighting

	local clouds = workspace.Terrain:FindFirstChildOfClass("Clouds") or Instance.new("Clouds")
	clouds.Cover = cfg.Cover
	clouds.Density = cfg.Density
	clouds.Color = cfg.Color
	clouds.Parent = workspace.Terrain
end

return Storm
