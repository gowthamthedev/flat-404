-- Scares (client): the two world scares only YOU get (the server picks them, see ServerScriptService/Modules/Scares).
--   Mirror  : the server names a mirror near you. When you look into it, her face is in the glass for a moment.
--   Whisper : a whisper right behind your head.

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

function Scares.init()
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("WorldScare")
	remote.OnClientEvent:Connect(function(kind: string, payload: any)
		if kind == "Mirror" then
			task.spawn(mirrorScare, payload)
		elseif kind == "Whisper" then
			whisperScare()
		end
	end)
end

return Scares
