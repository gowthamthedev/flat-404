-- Phone: your only tool. One battery powers both:
--   F -> torch   (the server owns the light so teammates see your beam)
--   C -> camera  (night-vision-ish view that reveals the ghost and hidden
--                 writing; drains battery faster and slows you down)
-- Works on mobile/controller too: ContextActionService makes touch buttons.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ContextActionService = game:GetService("ContextActionService")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local torchRemote = remotes:WaitForChild("TorchToggle") :: RemoteEvent
local gameState = ReplicatedStorage:WaitForChild("GameState")

local cfg = Config.Phone
local Phone = {}

local battery = cfg.MaxBattery
local cameraUp = false
local hud: any = nil
local overlay: Frame
local recDot: Frame
local stampLabel: TextLabel
local noSignal: TextLabel
local grade: ColorCorrectionEffect
local defaultFOV = 70
local fovTween: Tween? = nil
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

-- The TV's picture is torn (GameState PictureTorn, Routines/TVPicture.luau): the camera
-- shows only static and reveals nothing until someone fixes it.
function Phone.isCameraBlind(): boolean
	return gameState:GetAttribute("PictureTorn") == true
end

function Phone.isCameraUp(): boolean
	return cameraUp
end

local function setTorch(on: boolean)
	if on and (battery <= cfg.MinBatteryToTurnOn or not canUsePhone()) then
		return
	end
	if on ~= torchOn() then
		torchRemote:FireServer(on)
	end
end

local function setCamera(up: boolean)
	if up and (battery <= cfg.MinBatteryToTurnOn or not canUsePhone()) then
		up = false
	end
	if up == cameraUp then
		return
	end
	cameraUp = up
	overlay.Visible = up
	grade.Enabled = up
	local camera = workspace.CurrentCamera
	if up then
		-- only remember the "normal" FOV if we're not mid-animation
		if not fovTween or fovTween.PlaybackState ~= Enum.PlaybackState.Playing then
			defaultFOV = camera.FieldOfView
		end
		SoundUtil.playOnce(SoundService, "PhoneCamera", { Volume = 0.5 })
	end
	if fovTween then
		fovTween:Cancel()
	end
	fovTween = TweenService:Create(camera, TweenInfo.new(0.25), { FieldOfView = if up then cfg.CameraFOV else defaultFOV })
	fovTween:Play()
end

local function buildOverlay(gui: ScreenGui)
	overlay = Instance.new("Frame")
	overlay.Name = "PhoneCamera"
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.BackgroundTransparency = 1
	overlay.Visible = false
	overlay.ZIndex = 3
	overlay.Parent = gui

	-- Viewfinder corners
	local function cornerMark(ax: number, ay: number)
		for i = 1, 2 do
			local bar = Instance.new("Frame")
			bar.BackgroundColor3 = Color3.fromRGB(235, 235, 235)
			bar.BorderSizePixel = 0
			bar.AnchorPoint = Vector2.new(ax, ay)
			bar.Position = UDim2.new(ax, if ax == 0 then 40 else -40, ay, if ay == 0 then 40 else -40)
			bar.Size = if i == 1 then UDim2.fromOffset(60, 3) else UDim2.fromOffset(3, 60)
			bar.ZIndex = 3
			bar.Parent = overlay
		end
	end
	cornerMark(0, 0)
	cornerMark(1, 0)
	cornerMark(0, 1)
	cornerMark(1, 1)

	recDot = Instance.new("Frame")
	recDot.Size = UDim2.fromOffset(14, 14)
	recDot.Position = UDim2.new(0.5, -60, 0, 60)
	recDot.BackgroundColor3 = Color3.fromRGB(230, 30, 30)
	recDot.ZIndex = 3
	recDot.Parent = overlay
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(1, 0)
	round.Parent = recDot

	local rec = Instance.new("TextLabel")
	rec.Size = UDim2.fromOffset(120, 20)
	rec.Position = UDim2.new(0.5, -40, 0, 57)
	rec.BackgroundTransparency = 1
	rec.Font = Enum.Font.RobotoMono
	rec.TextSize = 18
	rec.TextColor3 = Color3.fromRGB(240, 240, 240)
	rec.TextXAlignment = Enum.TextXAlignment.Left
	rec.Text = "REC"
	rec.ZIndex = 3
	rec.Parent = overlay

	-- shown while the TV picture is torn (Phone.isCameraBlind): the camera sees nothing
	noSignal = Instance.new("TextLabel")
	noSignal.Name = "NoSignal"
	noSignal.AnchorPoint = Vector2.new(0.5, 0.5)
	noSignal.Position = UDim2.fromScale(0.5, 0.42)
	noSignal.Size = UDim2.fromScale(0.7, 0.16)
	noSignal.BackgroundTransparency = 1
	noSignal.Font = Enum.Font.RobotoMono
	noSignal.TextScaled = true
	noSignal.TextColor3 = Color3.fromRGB(240, 240, 240)
	noSignal.TextStrokeTransparency = 0.2
	noSignal.Text = "NO SIGNAL\nfix the TV picture"
	noSignal.Visible = false
	noSignal.ZIndex = 4
	noSignal.Parent = overlay
	local sizeLimit = Instance.new("UITextSizeConstraint")
	sizeLimit.MaxTextSize = 40
	sizeLimit.MinTextSize = 16
	sizeLimit.Parent = noSignal

	stampLabel = Instance.new("TextLabel")
	stampLabel.Size = UDim2.fromOffset(300, 20)
	stampLabel.Position = UDim2.new(1, -340, 1, -110)
	stampLabel.BackgroundTransparency = 1
	stampLabel.Font = Enum.Font.RobotoMono
	stampLabel.TextSize = 16
	stampLabel.TextColor3 = Color3.fromRGB(240, 240, 240)
	stampLabel.TextXAlignment = Enum.TextXAlignment.Right
	stampLabel.ZIndex = 3
	stampLabel.Parent = overlay

	-- A faint scanline tint across the whole view
	local tint = Instance.new("Frame")
	tint.Size = UDim2.fromScale(1, 1)
	tint.BackgroundColor3 = Color3.fromRGB(20, 60, 30)
	tint.BackgroundTransparency = 0.88
	tint.BorderSizePixel = 0
	tint.ZIndex = 2
	tint.Parent = overlay
end

local function bindInputs()
	ContextActionService:BindAction("PhoneTorch", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			setTorch(not torchOn())
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.F, Enum.KeyCode.ButtonY)
	ContextActionService:SetTitle("PhoneTorch", "Torch")
	ContextActionService:SetPosition("PhoneTorch", UDim2.new(1, -110, 1, -190))

	ContextActionService:BindAction("PhoneCamera", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			setCamera(not cameraUp)
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.C, Enum.KeyCode.ButtonL2)
	ContextActionService:SetTitle("PhoneCamera", "Cam")
	ContextActionService:SetPosition("PhoneCamera", UDim2.new(1, -180, 1, -230))
end

function Phone.init(hudModule: any)
	hud = hudModule
	buildOverlay(hud.getGui())

	grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "PhoneCameraGrade"
	grade.Brightness = 0.12
	grade.Contrast = 0.25
	grade.Saturation = -0.7
	grade.TintColor = Color3.fromRGB(190, 255, 200)
	grade.Enabled = false
	grade.Parent = workspace.CurrentCamera

	bindInputs()

	-- Turn everything off when caught or when a new character spawns
	player:GetAttributeChangedSignal("Downed"):Connect(function()
		if player:GetAttribute("Downed") then
			setCamera(false)
		end
	end)
	player:GetAttributeChangedSignal("Carrying"):Connect(function()
		if player:GetAttribute("Carrying") then
			setCamera(false) -- the server switches the torch off
			hud.notify("Both hands full. No phone, no running.", "warn")
		end
	end)
	player.CharacterAdded:Connect(function()
		setCamera(false)
		battery = cfg.MaxBattery
	end)

	local blink = 0
	RunService.RenderStepped:Connect(function(dt)
		-- Battery
		local drain = 0
		if torchOn() then
			drain += cfg.TorchDrainPerSecond
		end
		if cameraUp then
			drain += cfg.CameraDrainPerSecond
		end
		if drain > 0 then
			battery = math.max(0, battery - drain * dt)
			if battery <= 0 then
				-- don't spam the server every frame while waiting for it to reply
				if torchOn() and os.clock() - lastAutoOff >= 0.25 then
					lastAutoOff = os.clock()
					setTorch(false)
				end
				setCamera(false)
			end
		else
			battery = math.min(cfg.MaxBattery, battery + cfg.RechargePerSecond * dt)
		end
		hud.setBattery(battery / cfg.MaxBattery, torchOn() or cameraUp)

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

		-- Camera overlay details
		if cameraUp then
			blink += dt
			recDot.Visible = (blink % 1) < 0.6
			noSignal.Visible = Phone.isCameraBlind()
			local minutes = gameState:GetAttribute("Clock") or 0
			stampLabel.Text = string.format("FLAT 404   %02d:%02d   BAT %d%%", math.floor(minutes / 60) % 24, minutes % 60, math.floor(battery))
		end
	end)
end

return Phone
