-- Scares (client): the two world scares only YOU get (the server picks them, see ServerScriptService/Modules/Scares).
--   Mirror  : the server names a mirror near you. When you look into it, her face is in the glass for a moment.
--   Whisper : a whisper right behind your head.
--   Glimpse : she is just standing in a room you walk toward, at the edge of your view. She does nothing.
--             Look straight at her, or walk up to her, and she is gone.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local player = Players.LocalPlayer
local cfg = Config.WorldScares

local Scares = {}

local mirrorBusy = false
local glimpseBusy = false

-- The side of the mirror's glass that faces the camera (the glass is the part's thinnest side).
local function faceTowardCamera(mirror: BasePart, cameraPos: Vector3): (Enum.NormalId, Vector2)
	local s = mirror.Size
	local toCamera = mirror.CFrame:PointToObjectSpace(cameraPos)
	if s.X <= s.Y and s.X <= s.Z then
		return (if toCamera.X >= 0 then Enum.NormalId.Right else Enum.NormalId.Left), Vector2.new(s.Z, s.Y)
	elseif s.Z <= s.Y then
		return (if toCamera.Z >= 0 then Enum.NormalId.Back else Enum.NormalId.Front), Vector2.new(s.X, s.Y)
	end
	return (if toCamera.Y >= 0 then Enum.NormalId.Top else Enum.NormalId.Bottom), Vector2.new(s.X, s.Z)
end

-- Is the player really looking into this mirror? (close, near the middle of the screen, nothing in between)
local function lookingAt(mirror: BasePart): boolean
	local camera = workspace.CurrentCamera
	local camPos = camera.CFrame.Position
	local toMirror = mirror.Position - camPos
	if toMirror.Magnitude > cfg.Mirror.SeeDistance then
		return false
	end
	if camera.CFrame.LookVector:Dot(toMirror.Unit) < cfg.Mirror.LookDot then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Instance }
	local hit = workspace:Raycast(camPos, toMirror, params)
	return hit == nil or hit.Instance == mirror or (mirror.Position - hit.Position).Magnitude < 0.6
end

local function showFace(mirror: BasePart)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	local prefab = props and props:FindFirstChild("Mohini")
	local anchor = prefab and prefab:GetAttribute("Anchor_head")
	if not prefab or typeof(anchor) ~= "Vector3" then
		return
	end
	local c = cfg.Mirror
	local face, size = faceTowardCamera(mirror, workspace.CurrentCamera.CFrame.Position)

	local gui = Instance.new("SurfaceGui")
	gui.Name = "MirrorScare"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 80
	gui.LightInfluence = 0
	gui.ClipsDescendants = true
	gui.Adornee = mirror

	local view = Instance.new("ViewportFrame")
	view.Size = UDim2.fromScale(1, 1)
	view.BackgroundTransparency = 1
	view.ImageTransparency = 1
	view.Ambient = Color3.fromRGB(70, 62, 62)
	view.LightColor = Color3.fromRGB(255, 215, 210)
	view.LightDirection = Vector3.new(0, 0.35, 1) -- lit from below, from your side
	view.Parent = gui

	-- her head (and shoulders), moved so the middle of her face is at the origin, facing -Z
	local shift = CFrame.new(-anchor)
	for _, source in prefab:GetDescendants() do
		if source:IsA("BasePart") then
			local p = source:Clone()
			p.Anchored = true
			p.CFrame = shift * source.CFrame
			p.Parent = view
		end
	end

	-- life size: the camera sees as much as the glass is tall (a bit less = she is closer)
	local camera = Instance.new("Camera")
	local function place(distance: number)
		camera.FieldOfView = math.deg(2 * math.atan(size.Y / c.FaceScale / 2 / distance))
		camera.CFrame = CFrame.lookAt(Vector3.new(0, -0.15, -distance), Vector3.new(0, -0.15, 0))
	end
	place(c.StartDistance)
	camera.Parent = view
	view.CurrentCamera = camera
	gui.Parent = player:WaitForChild("PlayerGui")

	SoundUtil.playOnce(mirror, "Whisper", { Volume = c.Volume, RollOffMinDistance = 4 })
	TweenService:Create(view, TweenInfo.new(0.12), { ImageTransparency = c.Transparency }):Play()
	local started = os.clock()
	local conn = RunService.RenderStepped:Connect(function()
		local a = math.min(1, (os.clock() - started) / c.ShowSeconds)
		place(c.StartDistance + (c.EndDistance - c.StartDistance) * a) -- she leans in
	end)
	task.wait(c.ShowSeconds)
	conn:Disconnect()
	gui:Destroy() -- gone in a blink
end

local function mirrorScare(mirror: Instance)
	if mirrorBusy or typeof(mirror) ~= "Instance" or not mirror:IsA("BasePart") then
		return
	end
	mirrorBusy = true
	local untilTime = os.clock() + cfg.Mirror.WaitSeconds
	while os.clock() < untilTime and mirror.Parent do
		if lookingAt(mirror) then
			task.wait(cfg.Mirror.Delay) -- let you look for a moment first
			if lookingAt(mirror) then
				showFace(mirror)
				break
			end
		end
		task.wait(0.1)
	end
	mirrorBusy = false
end

local function whisperScare()
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if not head then
		return
	end
	local side = if math.random() < 0.5 then -1 else 1
	local spot = Instance.new("Attachment")
	spot.Name = "WhisperSpot"
	spot.Position = Vector3.new(side * 0.7, 0.2, 1.3) -- just behind your ear (a head's back is +Z)
	spot.Parent = head
	SoundUtil.playOnce(spot, "Whisper", { Volume = cfg.Whisper.Volume, RollOffMinDistance = 1.5, RollOffMaxDistance = 12 })
	Debris:AddItem(spot, 12)
end

-- Can the camera see this point? (nothing solid in between, ignoring you and her)
local function clearView(from: Vector3, to: Vector3, ignore: { Instance }): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	return workspace:Raycast(from, to - from, params) == nil
end

-- A spot in front of you (not dead centre) where she could stand and be seen: a room's ghost waypoint
-- or the spot beside a hiding place. Nil if there is none right now.
local function findGlimpseSpot(height: number): Vector3?
	local c = cfg.Glimpse
	local camera = workspace.CurrentCamera
	local camPos = camera.CFrame.Position
	local look = camera.CFrame.LookVector
	local markers = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("Markers")
	if not markers then
		return nil
	end
	local ghost = workspace:FindFirstChild("Mohini", true) -- the real ghost: never right next to her
	local ghostPos = if ghost and ghost:IsA("Model") then ghost:GetPivot().Position else nil
	local ignore: { Instance } = { player.Character :: Instance }
	local options = {}
	for _, marker in markers:GetChildren() do
		if marker:IsA("BasePart") and (marker.Name:match("^GhostWP_") or marker.Name:match("^HideExit_")) then
			local feet = Vector3.new(marker.Position.X, 0, marker.Position.Z)
			local head = feet + Vector3.new(0, height, 0)
			local toHead = head - camPos
			local d = Vector3.new(toHead.X, 0, toHead.Z).Magnitude
			local dot = look:Dot(toHead.Unit)
			if d >= c.MinDistance and d <= c.MaxDistance and dot >= c.MinDot and dot <= c.MaxDot
				and (not ghostPos or (ghostPos - feet).Magnitude > c.AwayFromGhost)
				and clearView(camPos, head, ignore) and clearView(camPos, feet + Vector3.new(0, height * 0.45, 0), ignore) then
				table.insert(options, feet)
			end
		end
	end
	return if #options > 0 then options[math.random(1, #options)] else nil
end

local function glimpseScare()
	if glimpseBusy then
		return
	end
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	local prefab = props and props:FindFirstChild("Mohini")
	local anchor = prefab and prefab:GetAttribute("Anchor_head")
	if not prefab or not prefab:IsA("Model") or typeof(anchor) ~= "Vector3" then
		return
	end
	glimpseBusy = true
	local c = cfg.Glimpse
	local headHeight = c.Hover + anchor.Y
	-- wait until you walk toward a spot where she could be standing
	local spot: Vector3? = nil
	local untilTime = os.clock() + c.WaitSeconds
	while not spot and os.clock() < untilTime do
		task.wait(0.25)
		if player:GetAttribute("Hidden") ~= true and player:GetAttribute("Downed") ~= true then
			spot = findGlimpseSpot(headHeight)
		end
	end
	if not spot then
		glimpseBusy = false
		return
	end

	-- there she is: standing still, facing you (or the wall), lit by a faint cold light
	local her = prefab:Clone()
	her.Name = "Glimpse"
	for _, d in her:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
		end
	end
	local camPos = workspace.CurrentCamera.CFrame.Position
	local root = (spot :: Vector3) + Vector3.new(0, c.Hover, 0)
	local toYou = Vector3.new(camPos.X, root.Y, camPos.Z) - root
	local facing = if math.random() < c.FaceAwayChance then -toYou else toYou
	her:PivotTo(CFrame.lookAt(root, root + facing))
	local glow = Instance.new("Attachment")
	glow.Position = anchor + Vector3.new(0, 0, -1.2)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(170, 190, 255)
	light.Brightness = c.LightBrightness
	light.Range = c.LightRange
	light.Shadows = false
	light.Parent = glow
	local holder = her.PrimaryPart or her:FindFirstChildWhichIsA("BasePart", true)
	if holder then
		glow.Parent = holder
		glow.WorldPosition = her:GetPivot():PointToWorldSpace(anchor + Vector3.new(0, 0, -1.2))
	end
	her.Parent = workspace.CurrentCamera -- only you see her

	-- she is gone the moment you look straight at her, come close, lose sight of her, or after a few seconds
	local head = root + Vector3.new(0, anchor.Y, 0)
	local shown = os.clock()
	local lookedFor, hiddenFor = 0, 0
	local last = os.clock()
	while true do
		task.wait()
		local now = os.clock()
		local dt = now - last
		last = now
		local camera = workspace.CurrentCamera
		local cp = camera.CFrame.Position
		local toHead = head - cp
		if camera.CFrame.LookVector:Dot(toHead.Unit) >= c.LookDot then
			lookedFor += dt
		end
		if clearView(cp, head, { player.Character :: Instance, her }) then
			hiddenFor = 0
		else
			hiddenFor += dt
		end
		if lookedFor >= c.LookSeconds or Vector3.new(toHead.X, 0, toHead.Z).Magnitude < c.VanishDistance
			or hiddenFor > 0.5 or now - shown > c.MaxSeconds or player:GetAttribute("Downed") == true then
			break
		end
	end
	her:Destroy() -- gone, without a sound
	glimpseBusy = false
end

function Scares.init()
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("WorldScare")
	remote.OnClientEvent:Connect(function(kind: string, payload: any)
		if kind == "Mirror" then
			task.spawn(mirrorScare, payload)
		elseif kind == "Whisper" then
			whisperScare()
		elseif kind == "Glimpse" then
			task.spawn(glimpseScare)
		end
	end)
end

return Scares
