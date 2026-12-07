-- The hold stays in the player's own view. End the ordinary prompt input if they look away,
-- including on touch and gamepad. The server still owns hand validation and the shared meter.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local FinaleUI = require(script.Parent:WaitForChild("FinaleUI"))

local LampHoldCam = {}

function LampHoldCam.init()
	local player = Players.LocalPlayer
	local state = FinaleUI.gameState()
	local holding: ProximityPrompt? = nil
	local muted = Instance.new("SoundGroup")
	muted.Name = "LampHoldGhostMix"
	muted.Volume = 0
	muted.Parent = SoundService
	local groups: { [Sound]: SoundGroup? } = {}

	local function finishHold()
		if not holding then
			return
		end
		holding = nil
		-- These values belong to this client. The regular proximity effects return on release.
		for sound, group in groups do
			if sound.Parent and sound.SoundGroup == muted then
				sound.SoundGroup = if group == muted then nil else group
			end
		end
		table.clear(groups)
	end

	local function cancel()
		local prompt = holding
		finishHold()
		if prompt and prompt.Parent then
			prompt:InputHoldEnd()
		end
	end

	ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt, who)
		if who == player and not holding and state:GetAttribute("LampMode") == "team" and prompt == FinaleUI.lampPrompt() then
			holding = prompt
			-- The live spatial anklets and breath take over from the ordinary proximity layers.
			for _, name in { "StalkBed", "Heartbeat", "HuntMusic" } do
				local sound = SoundService:FindFirstChild(name)
				if sound and sound:IsA("Sound") then
					groups[sound] = sound.SoundGroup or muted
					sound.SoundGroup = muted
				end
			end
		end
	end)
	ProximityPromptService.PromptButtonHoldEnded:Connect(function(prompt, who)
		if who == player and prompt == holding then
			finishHold()
		end
	end)
	ProximityPromptService.PromptHidden:Connect(function(prompt)
		if prompt == holding then
			cancel()
		end
	end)

	RunService:BindToRenderStep("Flat404LampHold", Enum.RenderPriority.Camera.Value + 2, function()
		local prompt = holding
		if not prompt then
			return
		end
		local camera, lamp = workspace.CurrentCamera, prompt.Parent
		if state:GetAttribute("Phase") ~= "Playing" or state:GetAttribute("LampMode") ~= "team"
			or (tonumber(state:GetAttribute("LampLitAt")) or 0) > 0
			or not camera or not lamp or not lamp:IsA("BasePart")
		then
			cancel()
			return
		end
		local _, visible = camera:WorldToViewportPoint(lamp.Position)
		if not visible then
			cancel()
		end
	end)
end

return LampHoldCam
