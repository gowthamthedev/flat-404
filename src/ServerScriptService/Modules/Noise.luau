-- Noise: anything loud (running, doors, the lamp) calls Noise.emit().
-- The ghost asks Noise.heardBy() to find out if she heard something.

local Players = game:GetService("Players")

local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))

local Noise = {}

type NoiseEvent = { pos: Vector3, radius: number, t: number }
local events: { NoiseEvent } = {}

function Noise.emit(pos: Vector3, radius: number)
	table.insert(events, { pos = pos, radius = radius, t = os.clock() })
	if #events > 40 then
		table.remove(events, 1)
	end
end

-- Returns the position of the newest noise (after `since`) that the
-- listener at `listenerPos` is close enough to hear, or nil.
function Noise.heardBy(listenerPos: Vector3, since: number): Vector3?
	for i = #events, 1, -1 do
		local e = events[i]
		if e.t <= since then
			break
		end
		if (e.pos - listenerPos).Magnitude <= e.radius then
			return e.pos
		end
	end
	return nil
end

function Noise.clear()
	table.clear(events)
end

-- Running makes noise. We check real movement speed on the server, so
-- players can't cheat by just not reporting it.
function Noise.init()
	local lastEmit: { [Player]: number } = {}
	task.spawn(function()
		while true do
			task.wait(0.25)
			for _, player in Players:GetPlayers() do
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if root and not root.Anchored then
					local v = root.AssemblyLinearVelocity
					local flatSpeed = Vector3.new(v.X, 0, v.Z).Magnitude
					if flatSpeed > Config.Noise.SprintSpeedThreshold then
						local now = os.clock()
						if now - (lastEmit[player] or 0) > 0.5 then
							lastEmit[player] = now
							Noise.emit(root.Position, Config.Noise.Sprint)
						end
					end
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastEmit[player] = nil
	end)
end

return Noise
