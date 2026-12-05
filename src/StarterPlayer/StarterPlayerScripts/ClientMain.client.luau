-- Client entry point. Starts every client module in the right order.

local StarterGui = game:GetService("StarterGui")

local Modules = script.Parent:WaitForChild("ClientModules")
local HUD = require(Modules:WaitForChild("HUD"))
local Phone = require(Modules:WaitForChild("Phone"))
local Movement = require(Modules:WaitForChild("Movement"))
local Effects = require(Modules:WaitForChild("Effects"))
local TVDisplay = require(Modules:WaitForChild("TVDisplay"))
local StartScreen = require(Modules:WaitForChild("StartScreen"))
local TitleCard = require(Modules:WaitForChild("TitleCard"))
local DawnPhoto = require(Modules:WaitForChild("DawnPhoto"))
local Breath = require(Modules:WaitForChild("Breath"))
local Pour = require(Modules:WaitForChild("Pour"))
local NoLookBack = require(Modules:WaitForChild("NoLookBack"))

HUD.init()
Phone.init(HUD)
Movement.init(HUD, Phone)
Effects.init(HUD, Phone)
task.spawn(TVDisplay.init)
TitleCard.init() -- VHS "TAPE 1" card at the start of a tape
DawnPhoto.init() -- the photo at dawn (she is in it)
Breath.init() -- hold your breath when her hand comes in
Pour.init() -- pouring her milk inside the tape when you are taken
NoLookBack.init() -- the Tape 3 run (off until GameState "RunDir" is set)
StartScreen.init() -- headphones, content warning, brightness: shown once when you join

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
