-- Client entry point. Starts every client module in the right order.
-- In a lobby server (ReplicatedStorage attribute ServerMode, set by the server's ServerMode.luau)
-- only the lobby screen runs; in a room's server the night's modules do.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local Modules = script.Parent:WaitForChild("ClientModules")

local mode = ReplicatedStorage:GetAttribute("ServerMode")
while mode == nil do
	ReplicatedStorage:GetAttributeChangedSignal("ServerMode"):Wait()
	mode = ReplicatedStorage:GetAttribute("ServerMode")
end

task.spawn(require(Modules:WaitForChild("Shaders")).init, mode)

if mode == "Lobby" then
	require(Modules:WaitForChild("LobbyUI")).init()
	require(Modules:WaitForChild("StartScreen")).init() -- headphones, content warning, brightness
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
	Movement.init(HUD, Phone)
	Effects.init(HUD, Phone)
	task.spawn(TVDisplay.init)
	task.spawn(PropMotion.init)
	task.spawn(LightFlicker.init)
	task.spawn(GhostPose.init)
	task.spawn(SoundUtil.preloadAll)
	require(Modules:WaitForChild("TitleCard")).init() -- VHS "TAPE 1" card at the start of a tape
	require(Modules:WaitForChild("DawnPhoto")).init() -- the photo at dawn (she is in it)
	require(Modules:WaitForChild("Breath")).init() -- hold your breath when her hand comes in
	require(Modules:WaitForChild("Pour")).init() -- pouring her milk inside the tape when you are taken
	require(Modules:WaitForChild("NoLookBack")).init() -- the Tape 3 run (off until GameState "RunDir" is set)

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
