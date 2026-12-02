-- Client entry point. Starts every client module in the right order.

local StarterGui = game:GetService("StarterGui")

local Modules = script.Parent:WaitForChild("ClientModules")
local HUD = require(Modules:WaitForChild("HUD"))
local Phone = require(Modules:WaitForChild("Phone"))
local Movement = require(Modules:WaitForChild("Movement"))
local Effects = require(Modules:WaitForChild("Effects"))
local TVDisplay = require(Modules:WaitForChild("TVDisplay"))

HUD.init()
Phone.init(HUD)
Movement.init(HUD, Phone)
Effects.init(HUD, Phone)
task.spawn(TVDisplay.init)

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
