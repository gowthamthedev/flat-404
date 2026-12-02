-- Effects: the scary bits that only happen on YOUR screen.
--   * "CameraOnly" things (the ghost, wall writing) are hidden unless your
--     phone camera is up, or the ghost is "Manifest"ing.
--   * Heartbeat + red vignette + shake when she is close.
--   * The jumpscare when she catches you.
--   * Background drone.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")

local Effects = {}

local jumpscareUntil = 0

local function isManifest(inst: Instance): boolean
	local model = inst:FindFirstAncestorOfClass("Model")
	return model ~= nil and model:GetAttribute("Manifest") == true
end

local function getGhost(): Model?
	local list = CollectionService:GetTagged("Ghost")
	return list[1] :: Model?
end

local function myRoot(): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function playJumpscare(ghost: Model?)
	jumpscareUntil = os.clock() + 1.7
	SoundUtil.playOnce(SoundService, "Jumpscare", { Volume = 1 })
	local camera = workspace.CurrentCamera
	local head = ghost and ghost:FindFirstChild("Head") :: BasePart?
	if not head then
		return
	end
	camera.CameraType = Enum.CameraType.Scriptable
	local startTime = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - startTime
		if t > 1.6 or not head.Parent then
			conn:Disconnect()
			camera.CameraType = Enum.CameraType.Custom
			return
		end
		-- Camera rushes up to her face and shakes
		local face = head.CFrame
		local distance = math.max(1.6, 5 - t * 10)
		local shake = Vector3.new(math.random() - 0.5, math.random() - 0.5, 0) * 0.35
		local eye = face.Position + face.LookVector * distance + shake
		camera.CFrame = CFrame.lookAt(eye, face.Position)
	end)
end

function Effects.init(hud: any, phone: any)
	-- Background drone (2D, local only)
	local ambient = SoundUtil.make(SoundService, "Ambient", { Looped = true, Volume = 0.35 })
	if ambient then
		ambient:Play()
	end
	local heartbeat = SoundUtil.make(SoundService, "Heartbeat", { Looped = true, Volume = 0 })
	if heartbeat then
		heartbeat:Play()
	end

	remotes:WaitForChild("Caught").OnClientEvent:Connect(function(ghost)
		playJumpscare(ghost)
	end)
	remotes:WaitForChild("Revived").OnClientEvent:Connect(function()
		hud.notify("You can breathe again. Move!", "warn")
	end)

	RunService.RenderStepped:Connect(function()
		local seeAll = phone.isCameraUp() or os.clock() < jumpscareUntil

		-- Show / hide camera-only things on this screen only
		for _, inst in CollectionService:GetTagged("CameraOnly") do
			local visible = seeAll or isManifest(inst)
			if inst:IsA("BasePart") then
				inst.LocalTransparencyModifier = if visible then 0 else 1
			elseif inst:IsA("SurfaceGui") or inst:IsA("BillboardGui") then
				inst.Enabled = visible
			end
		end

		-- How close is she?
		local ghost = getGhost()
		local root = myRoot()
		local fear = 0
		if ghost and root and ghost.PrimaryPart then
			local brain = ghost:GetAttribute("BrainState")
			if brain ~= "Idle" and brain ~= "Vanished" then
				local d = (ghost.PrimaryPart.Position - root.Position).Magnitude
				fear = math.clamp(1 - (d - 6) / 34, 0, 1)
				if brain == "Chase" then
					fear = math.max(fear, 0.35)
				end
			end
		end
		hud.setFear(fear)
		if heartbeat then
			heartbeat.Volume = fear * 0.9
			heartbeat.PlaybackSpeed = 0.9 + fear * 0.6
		end

		-- Small camera shake when she is very close
		if fear > 0.6 and os.clock() > jumpscareUntil then
			local camera = workspace.CurrentCamera
			local s = (fear - 0.6) * 0.06
			camera.CFrame = camera.CFrame * CFrame.Angles((math.random() - 0.5) * s, (math.random() - 0.5) * s, 0)
		end
	end)
end

return Effects
