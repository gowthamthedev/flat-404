-- Client entry point. Starts every client module in the right order.
-- In a lobby server (ReplicatedStorage attribute ServerMode, set by the server's ServerMode.luau)
-- only the lobby screen runs; in a room's server the night's modules do. The look (Shaders) and
-- the storm (Weather) run in both.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local Modules = script.Parent:WaitForChild("ClientModules")

-- Developer tool: in Studio, the Workspace attribute SoundLab = true (everyone) or = a UserId (only
-- that person; the place is Team Create) runs only the Sound Lab, a board for choosing the game's
-- sounds by ear (ClientModules/SoundLab.luau).
local soundLab = workspace:GetAttribute("SoundLab")
if
	game:GetService("RunService"):IsStudio()
	and (soundLab == true or soundLab == game:GetService("Players").LocalPlayer.UserId)
then
	require(Modules:WaitForChild("SoundLab")).init()
	return
end

local mode = ReplicatedStorage:GetAttribute("ServerMode")
while mode == nil do
	ReplicatedStorage:GetAttributeChangedSignal("ServerMode"):Wait()
	mode = ReplicatedStorage:GetAttribute("ServerMode")
end

task.spawn(require(Modules:WaitForChild("Shaders")).init, mode)
task.spawn(require(Modules:WaitForChild("Weather")).init, mode) -- the storm
task.spawn(require(Modules:WaitForChild("Footsteps")).init, mode) -- everyone's footsteps, by floor
task.spawn(require(Modules:WaitForChild("Cutscene")).init, mode) -- the opening film of a room's first night
task.spawn(function() -- our own prompt boxes (key + action) and the white outline on usable things
	local m = Modules:WaitForChild("PromptUI", 5)
	if m then
		require(m).init()
	end
end)

if mode == "Lobby" then
	require(Modules:WaitForChild("LobbyUI")).init()
else
	local SoundUtil = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SoundUtil"))
	local HUD = require(Modules:WaitForChild("HUD"))
	local Phone = require(Modules:WaitForChild("Phone"))
	local Movement = require(Modules:WaitForChild("Movement"))
	local Effects = require(Modules:WaitForChild("Effects"))
	local TVDisplay = require(Modules:WaitForChild("TVDisplay"))
	local PropMotion = require(Modules:WaitForChild("PropMotion"))
	local LightFlicker = require(Modules:WaitForChild("LightFlicker"))
	local GhostPose = require(Modules:WaitForChild("GhostPose"))

	HUD.init()
	Phone.init(HUD)
	Movement.init(HUD)
	Effects.init(HUD)
	task.spawn(TVDisplay.init)
	task.spawn(PropMotion.init)
	task.spawn(LightFlicker.init)
	task.spawn(GhostPose.init)
	task.spawn(SoundUtil.preloadAll)
	task.spawn(require(Modules:WaitForChild("Ambience")).init) -- the night around the flat: city, wind, creaks
	task.spawn(function() -- a phone's RUN, CROUCH and TORCH buttons, clear of the jump button (optional)
		local touch = Modules:WaitForChild("TouchControls", 5)
		if touch then
			require(touch).init(Movement, Phone)
		end
	end)
	task.spawn(function() -- prompts behind a wall are not offered (the server refuses them anyway)
		local reach = Modules:WaitForChild("PromptReach", 5)
		if reach then
			require(reach).init()
		end
	end)
	require(Modules:WaitForChild("Breath")).init() -- hold your breath when her hand reaches into your hiding spot
	require(Modules:WaitForChild("AdminPanel")).init() -- developer testing panel (only builds for admins)
	require(Modules:WaitForChild("Scares")).init() -- her face in a mirror, a whisper behind you
	task.spawn(function() -- working mirrors: the dressing table and the bathroom glass (optional)
		local mirrors = Modules:WaitForChild("Mirrors", 5)
		if mirrors then
			require(mirrors).init()
		end
	end)
	task.spawn(function() -- the shared lamp ring, the lamp-lit film and the morning report (optional)
		local m = Modules:WaitForChild("LampFinale", 5)
		if m then
			require(m).init()
		end
	end)
	task.spawn(function() -- the climax camera while the family holds the lamp (optional)
		local m = Modules:WaitForChild("LampHoldCam", 5)
		if m then
			require(m).init()
		end
	end)

	-- No resetting your character to escape the ghost :)
	task.spawn(function()
		for _ = 1, 20 do
			local ok = pcall(function()
				StarterGui:SetCore("ResetButtonCallback", false)
			end)
			if ok then
				break
			end
			task.wait(0.5)
		end
	end)
end
