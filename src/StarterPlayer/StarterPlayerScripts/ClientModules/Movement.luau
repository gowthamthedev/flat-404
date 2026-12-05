-- Movement: walking is quiet, running (Shift) is fast but LOUD - the ghost
-- hears it (the server checks your real speed). Stamina limits running.
-- Holding the phone camera up slows you down. Carrying something in both hands (player
-- attribute Carrying, the brass pot) is slower still and you cannot run: the server spills it
-- if you move faster.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ContextActionService = game:GetService("ContextActionService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local player = Players.LocalPlayer
local cfg = Config.Player

local Movement = {}

local wantsSprint = false
local stamina = cfg.StaminaSeconds
local exhausted = false

function Movement.init(hud: any, phone: any)
	ContextActionService:BindAction("Sprint", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			wantsSprint = true
		elseif inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel then
			wantsSprint = false
		end
		return Enum.ContextActionResult.Pass
	end, true, Enum.KeyCode.LeftShift, Enum.KeyCode.ButtonL3)
	ContextActionService:SetTitle("Sprint", "Run")
	ContextActionService:SetPosition("Sprint", UDim2.new(1, -200, 1, -140))

	RunService.RenderStepped:Connect(function(dt)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not humanoid then
			return
		end

		local moving = humanoid.MoveDirection.Magnitude > 0.1
		local carrying = player:GetAttribute("Carrying") ~= nil
		local sprinting = wantsSprint and moving and not exhausted and not phone.isCameraUp() and not carrying

		if sprinting then
			stamina = math.max(0, stamina - dt)
			if stamina <= 0 then
				exhausted = true -- must recover a bit before running again
			end
		else
			stamina = math.min(cfg.StaminaSeconds, stamina + cfg.StaminaRegenPerSecond * dt)
			if exhausted and stamina >= cfg.StaminaSeconds * 0.4 then
				exhausted = false
			end
		end

		local speed = cfg.WalkSpeed
		if carrying then
			speed = cfg.CarryWalkSpeed
		elseif phone.isCameraUp() then
			speed = cfg.CameraWalkSpeed
		elseif sprinting then
			speed = cfg.SprintSpeed
		end
		humanoid.WalkSpeed = speed
		hud.setStamina(stamina / cfg.StaminaSeconds)
	end)

	player.CharacterAdded:Connect(function()
		stamina = cfg.StaminaSeconds
		exhausted = false
	end)
end

return Movement
