-- DawnPhoto: on winning ("Ended" + "win"), immediately captures the ghost and
-- all surviving players into a printed VHS still at the bottom-centre of the screen.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local gameState = ReplicatedStorage:WaitForChild("GameState")

local DawnPhoto = {}

local initialized = false

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(className)
	for key, value in props do
		(inst :: any)[key] = value
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function cloneGhost(worldModel: WorldModel): Model?
	local tagged = CollectionService:GetTagged("Ghost")
	local source = tagged[1]
	if not source or not source:IsA("Model") then
		return nil
	end

	local wasArchivable = source.Archivable
	source.Archivable = true
	local clone = source:Clone()
	source.Archivable = wasArchivable
	if not clone then
		return nil
	end

	CollectionService:RemoveTag(clone, "Ghost")
	for _, desc in clone:GetDescendants() do
		CollectionService:RemoveTag(desc, "CameraOnly")
		CollectionService:RemoveTag(desc, "Ghost")
		if desc:IsA("ParticleEmitter") or desc:IsA("Sound") or desc:IsA("LuaSourceContainer") then
			desc:Destroy()
		elseif desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
			desc.Transparency = if desc.Name == "Root" then 1 else 0.72
		end
	end

	clone.Parent = worldModel
	return clone
end

local function cloneCharacter(source: Model, worldModel: WorldModel): Model?
	local wasArchivable = source.Archivable
	source.Archivable = true
	local clone = source:Clone()
	source.Archivable = wasArchivable
	if not clone then
		return nil
	end

	for _, desc in clone:GetDescendants() do
		CollectionService:RemoveTag(desc, "CameraOnly")
		if
			desc:IsA("LuaSourceContainer")
			or desc:IsA("Sound")
			or desc:IsA("ForceField")
			or desc:IsA("ParticleEmitter")
			or desc:IsA("Light")
		then
			desc:Destroy()
		elseif desc:IsA("Humanoid") then
			desc.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			desc.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		elseif desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
		end
	end

	clone.Parent = worldModel
	return clone
end

local function placeOnFloor(model: Model, x: number, z: number, hoverY: number?)
	model:PivotTo(CFrame.lookAt(Vector3.new(x, 0, z), Vector3.new(x, 0, z + 1)))
	local cf, size = model:GetBoundingBox()
	local bottomY = cf.Position.Y - size.Y * 0.5
	model:PivotTo(model:GetPivot() + Vector3.new(0, -bottomY + (hoverY or 0), 0))
end

local function buildSet(worldModel: WorldModel)
	-- Floor at y = 0
	make("Part", {
		Name = "Floor",
		Anchored = true,
		Size = Vector3.new(44, 1, 32),
		Position = Vector3.new(0, -0.5, -2),
		Color = Color3.fromRGB(115, 108, 96),
		Material = Enum.Material.SmoothPlastic,
	}, worldModel)

	-- Pale green apartment back wall (darkened by dim dawn lighting)
	make("Part", {
		Name = "BackWall",
		Anchored = true,
		Size = Vector3.new(44, 18, 1),
		Position = Vector3.new(0, 8.5, -7.5),
		Color = Color3.fromRGB(122, 146, 124),
		Material = Enum.Material.SmoothPlastic,
	}, worldModel)

	-- Subtle dark wooden skirting board along the wall base
	make("Part", {
		Name = "Baseboard",
		Anchored = true,
		Size = Vector3.new(44, 0.55, 1.1),
		Position = Vector3.new(0, 0.275, -7.45),
		Color = Color3.fromRGB(68, 60, 52),
		Material = Enum.Material.SmoothPlastic,
	}, worldModel)
end

function DawnPhoto.init()
	if initialized then
		return
	end
	initialized = true

	local playerGui = player:WaitForChild("PlayerGui")
	local currentGui: ScreenGui? = nil
	local activeWin = false
	local token = 0

	local function clearPhoto()
		activeWin = false
		token += 1
		if currentGui then
			currentGui:Destroy()
			currentGui = nil
		end
	end

	local function showPhoto()
		if activeWin then
			return
		end
		activeWin = true
		token += 1
		local myToken = token

		local gui: ScreenGui = make("ScreenGui", {
			Name = "Flat404DawnPhoto",
			ResetOnSpawn = false,
			IgnoreGuiInset = true,
			DisplayOrder = 30,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		}, playerGui)
		currentGui = gui

		-- Printed still card with cream border, 46% width, 16:9, bottom-centre, -2 deg
		local card: Frame = make("Frame", {
			Name = "PhotoCard",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 0.93, -30),
			Size = UDim2.fromScale(0.46, 0.46),
			Rotation = -2,
			BackgroundColor3 = Color3.fromRGB(242, 234, 214),
			BorderSizePixel = 0,
		}, gui)
		make("UIAspectRatioConstraint", {
			AspectRatio = 16 / 9,
			AspectType = Enum.AspectType.ScaleWithParentSize,
			DominantAxis = Enum.DominantAxis.Width,
		}, card)
		make("UIStroke", {
			Color = Color3.fromRGB(185, 176, 152),
			Thickness = 1,
		}, card)
		make("UIPadding", {
			PaddingLeft = UDim.new(0.02, 0),
			PaddingRight = UDim.new(0.02, 0),
			PaddingTop = UDim.new(0.035, 0),
			PaddingBottom = UDim.new(0.035, 0),
		}, card)

		local viewport: ViewportFrame = make("ViewportFrame", {
			Name = "StillViewport",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.fromRGB(14, 18, 14),
			BorderSizePixel = 0,
			Ambient = Color3.fromRGB(110, 88, 68),
			LightColor = Color3.fromRGB(240, 178, 118),
			LightDirection = Vector3.new(-0.55, -0.35, -0.75),
		}, card)

		local worldModel: WorldModel = make("WorldModel", {
			Name = "Scene",
		}, viewport)

		buildSet(worldModel)

		-- Clone players immediately and stand them side by side facing +Z
		local charClones: { Model } = {}
		for _, p in Players:GetPlayers() do
			local character = p.Character
			if character then
				local clone = cloneCharacter(character, worldModel)
				if clone then
					table.insert(charClones, clone)
				end
			end
		end

		local spacing = 3.1
		local count = #charClones
		for idx, charClone in charClones do
			local x = (idx - (count + 1) * 0.5) * spacing
			placeOnFloor(charClone, x, 0)
		end

		-- Clone ghost immediately (before banish fades her) and hide her subtly behind them
		local ghostClone = cloneGhost(worldModel)
		if ghostClone then
			local valliX = if count == 3 then 1.65 else 2.25
			placeOnFloor(ghostClone, valliX, -4.3, 0.3)
		end

		local camZ = 11.5 + math.max(0, count - 1) * 1.1
		local camera: Camera = make("Camera", {
			Name = "PhotoCamera",
			FieldOfView = 42,
			CFrame = CFrame.lookAt(Vector3.new(0, 5.1, camZ), Vector3.new(0, 3.0, -1.5)),
		}, viewport)
		viewport.CurrentCamera = camera

		-- Static VHS still overlays inside the photo (zero per-frame cost)
		local overlay: Frame = make("Frame", {
			Name = "VHSOverlay",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			ClipsDescendants = true,
			ZIndex = 3,
		}, viewport)

		-- Faint scanlines
		local numScanlines = 18
		for i = 1, numScanlines do
			make("Frame", {
				Name = "Scanline",
				Size = UDim2.new(1, 0, 0, 1),
				Position = UDim2.fromScale(0, i / (numScanlines + 1)),
				BackgroundColor3 = Color3.new(0, 0, 0),
				BackgroundTransparency = 0.86,
				BorderSizePixel = 0,
				ZIndex = 3,
			}, overlay)
		end

		-- Cheap chromatic / noise strips
		make("Frame", {
			Name = "ChromaLeft",
			Size = UDim2.fromScale(0.015, 1),
			Position = UDim2.fromScale(0, 0),
			BackgroundColor3 = Color3.fromRGB(255, 45, 75),
			BackgroundTransparency = 0.9,
			BorderSizePixel = 0,
			ZIndex = 4,
		}, overlay)
		make("Frame", {
			Name = "ChromaRight",
			Size = UDim2.fromScale(0.015, 1),
			Position = UDim2.fromScale(0.985, 0),
			BackgroundColor3 = Color3.fromRGB(60, 220, 255),
			BackgroundTransparency = 0.9,
			BorderSizePixel = 0,
			ZIndex = 4,
		}, overlay)
		local noiseStreaks = {
			{ y = 0.14, h = 0.008, t = 0.88 },
			{ y = 0.43, h = 0.005, t = 0.90 },
			{ y = 0.77, h = 0.010, t = 0.86 },
			{ y = 0.91, h = 0.014, t = 0.84 },
		}
		for idx, streak in noiseStreaks do
			make("Frame", {
				Name = "NoiseStreak" .. tostring(idx),
				Size = UDim2.fromScale(1, streak.h),
				Position = UDim2.fromScale(0, streak.y),
				BackgroundColor3 = Color3.fromRGB(225, 232, 240),
				BackgroundTransparency = streak.t,
				BorderSizePixel = 0,
				ZIndex = 4,
			}, overlay)
		end

		local recLabel: TextLabel = make("TextLabel", {
			Name = "RecIndicator",
			Size = UDim2.fromOffset(100, 24),
			Position = UDim2.fromOffset(12, 10),
			BackgroundTransparency = 1,
			Font = Enum.Font.RobotoMono,
			TextSize = 18,
			TextColor3 = Color3.fromRGB(235, 38, 38),
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = "● REC",
			ZIndex = 5,
		}, overlay)

		local tapeNum = tonumber(gameState:GetAttribute("Tape")) or 1
		make("TextLabel", {
			Name = "Timestamp",
			Size = UDim2.fromOffset(160, 40),
			Position = UDim2.new(1, -172, 1, -48),
			BackgroundTransparency = 1,
			Font = Enum.Font.RobotoMono,
			TextSize = 15,
			TextColor3 = Color3.fromRGB(245, 245, 248),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextYAlignment = Enum.TextYAlignment.Bottom,
			Text = string.format("06:00 AM\nTAPE %d", tapeNum),
			ZIndex = 5,
		}, overlay)

		-- Caption underneath: "Dawn. Look closer." fades in over 0.8s after 1.5s
		local caption: TextLabel = make("TextLabel", {
			Name = "DawnCaption",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0.93, -20),
			Size = UDim2.new(0.6, 0, 0, 34),
			BackgroundTransparency = 1,
			Font = Enum.Font.RobotoMono,
			TextSize = 20,
			TextColor3 = Color3.fromRGB(238, 234, 224),
			TextStrokeColor3 = Color3.new(0, 0, 0),
			TextTransparency = 1,
			TextStrokeTransparency = 1,
			Text = "Dawn. Look closer.",
			ZIndex = 6,
		}, gui)

		-- Blink only REC every ~0.55s (no per-frame RenderStepped work)
		task.spawn(function()
			while activeWin and token == myToken and gui.Parent do
				recLabel.Visible = not recLabel.Visible
				task.wait(0.55)
			end
		end)

		task.delay(1.5, function()
			if not activeWin or token ~= myToken or not gui.Parent then
				return
			end
			TweenService:Create(
				caption,
				TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ TextTransparency = 0, TextStrokeTransparency = 0.35 }
			):Play()
		end)
	end

	local function refresh()
		local phase = gameState:GetAttribute("Phase")
		local result = gameState:GetAttribute("Result")
		if phase == "Ended" and result == "win" then
			showPhoto()
		elseif phase ~= "Ended" then
			clearPhoto()
		end
	end

	gameState:GetAttributeChangedSignal("Phase"):Connect(refresh)
	gameState:GetAttributeChangedSignal("Result"):Connect(refresh)
	refresh()
end

return DawnPhoto
