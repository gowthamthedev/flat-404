-- PromptReach: a prompt behind a wall is switched off for this player.
--
-- The server refuses a prompt used through a wall (Shared/Reach.luau, called in every Triggered
-- handler). This is the other half: the player should not be offered it. Hiding only our own
-- prompt box would not be enough, because Roblox shows one prompt per key and a prompt behind the
-- wall could still take the E key from the one in the room. So the prompt's own
-- MaxActivationDistance is set to 0 on this client while a wall is in the way, and put back when
-- there is none. That is a local change: the server's prompt and every other player's are as they
-- were. (The lamp ring appears with the lamp's prompt, so it stays away from the balcony too.)
--
-- Game mode only (ClientMain). Tunables: Config.Reach.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Reach = require(Shared:WaitForChild("Reach"))

local player = Players.LocalPlayer

local PromptReach = {}

local function tune(key: string, default: number): number
	local t = (Config :: any).Reach
	if typeof(t) == "table" and typeof(t[key]) == "number" then
		return t[key]
	end
	return default
end

function PromptReach.init()
	-- every prompt in the world -> the distance the server gave it
	local real: { [ProximityPrompt]: number } = {}
	local function add(inst: Instance)
		if inst:IsA("ProximityPrompt") and real[inst] == nil then
			real[inst] = inst.MaxActivationDistance
		end
	end
	workspace.DescendantAdded:Connect(add)
	workspace.DescendantRemoving:Connect(function(inst)
		if inst:IsA("ProximityPrompt") then
			real[inst] = nil
		end
	end)
	for _, inst in workspace:GetDescendants() do
		add(inst)
	end

	task.spawn(function()
		while true do
			task.wait(tune("ClientCheckSeconds", 0.15))
			local character = player.Character
			local from = Reach.origin(character)
			local margin = tune("ClientMarginStuds", 3)
			for prompt, distance in real do
				-- (a new distance from the server arrives as a value that is neither ours nor the old one)
				local now = prompt.MaxActivationDistance
				if now > 0 and now ~= distance then
					distance = now
					real[prompt] = now
				end
				local want = distance
				local part = Reach.partOf(prompt)
				if from and part and prompt.Enabled then
					local away = (Reach.closestPoint(part, from) - from).Magnitude
					if away <= distance + margin
						and (not Reach.inPromptRoom(character, prompt) or Reach.wallBetween(from, part))
					then
						want = 0
					end
				end
				if now ~= want then
					prompt.MaxActivationDistance = want
				end
			end
		end
	end)
end

return PromptReach
