-- Phone torch and rechargeable battery.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ContextActionService = game:GetService("ContextActionService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local torchRemote = remotes:WaitForChild("TorchToggle") :: RemoteEvent

local cfg = Config.Phone
local Phone = {}

local battery = cfg.MaxBattery
local hud: any = nil
local lastAutoOff = 0
local aimDir: Vector3? = nil -- where my beam points (smoothed)
local aimParams = RaycastParams.new()
aimParams.FilterType = Enum.RaycastFilterType.Exclude

local function torchOn(): boolean
	return player:GetAttribute("TorchOn") == true
end

local function canUsePhone(): boolean
	-- hands full (player attribute Carrying, e.g. the brass pot): no phone until it is put down
	return not player:GetAttribute("Downed") and not player:GetAttribute("Carrying")
end

local function setTorch(on: boolean)
	if on and (battery <= cfg.MinBatteryToTurnOn or not canUsePhone()) then
		return
	end
	if on ~= torchOn() then
		torchRemote:FireServer(on)
	end
end

local function bindInputs()
	ContextActionService:BindAction("PhoneTorch", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			setTorch(not torchOn())
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.F, Enum.KeyCode.ButtonY) -- (the phone's TORCH button is TouchControls.luau's)

end

-- For the phone's own buttons (TouchControls.luau).
function Phone.toggleTorch()
	setTorch(not torchOn())
end

function Phone.isTorchOn(): boolean
	return torchOn()
end

function Phone.init(hudModule: any)
	hud = hudModule
	bindInputs()

	player.CharacterAdded:Connect(function()
		battery = cfg.MaxBattery
	end)

	RunService.RenderStepped:Connect(function(dt)
		-- Battery
		local drain = 0
		if torchOn() then
			drain += cfg.TorchDrainPerSecond
		end
		if drain > 0 then
			battery = math.max(0, battery - drain * dt)
			if battery <= 0 then
				-- don't spam the server every frame while waiting for it to reply
				if torchOn() and os.clock() - lastAutoOff >= 0.25 then
					lastAutoOff = os.clock()
					setTorch(false)
				end
			end
		else
			battery = math.min(cfg.MaxBattery, battery + cfg.RechargePerSecond * dt)
		end
		hud.setBattery(battery / cfg.MaxBattery, torchOn())

		-- Aim my torch from the phone in my hand at what I am looking at (only changes MY view of my
		-- beam; teammates see it pointing where my head faces).
		local character = player.Character
		local head = character and character:FindFirstChild("Head")
		local attachment = head and head:FindFirstChild("PhoneLight") :: Attachment?
		if attachment and torchOn() then
			local camCF = workspace.CurrentCamera.CFrame
			local look = camCF.LookVector
			aimParams.FilterDescendantsInstances = { character :: Model }
			local hit = workspace:Raycast(camCF.Position, look * cfg.TorchRange, aimParams)
			local distance = if hit then hit.Distance else cfg.TorchRange
			-- the phone in my hand, but never through a wall I am standing against
			local toHand = camCF:VectorToWorldSpace(cfg.TorchHandOffset)
			local block = workspace:Raycast(camCF.Position, toHand, aimParams)
			local origin = if block
				then camCF.Position + toHand.Unit * math.max(0, block.Distance - 0.25)
				else camCF.Position + toHand
			local wanted = (camCF.Position + look * distance - origin).Unit
			aimDir = if aimDir then aimDir:Lerp(wanted, 1 - math.exp(-cfg.TorchAimSmoothing * dt)).Unit else wanted
			attachment.WorldCFrame = CFrame.lookAt(origin, origin + (aimDir :: Vector3))
			-- dimmer right up against a wall, and unsteady only on a low battery
			local level = cfg.TorchNearDimMin
				+ (1 - cfg.TorchNearDimMin) * math.clamp(distance / cfg.TorchNearDimDistance, 0, 1)
			if battery < cfg.LowBattery then
				-- Reduce flashes: a slow sag instead of the fast stutter
				local t = os.clock()
				local sag = if player:GetAttribute("ReduceFlashes") == true
					then math.noise(t * 1.5, 5, 0) * 0.35
					else math.noise(t * 25, 5, 0) * 0.5
				level *= 1 + sag
			end
			for _, light in attachment:GetChildren() do
				if light:IsA("SpotLight") then
					local full = if light.Name == "TorchSpill" then cfg.TorchSpillBrightness else cfg.TorchBrightness
					light.Brightness = math.max(0.05, full * level)
				end
			end
		else
			aimDir = nil -- the next switch-on starts straight where I look
		end

	end)
end

return Phone
