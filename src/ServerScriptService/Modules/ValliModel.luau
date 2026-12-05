-- ValliModel: builds the copies of her that stand behind taken players inside the tape
-- (Tape.luau). Uses her real model when the place has it (ReplicatedStorage.Assets.Props.Mohini,
-- else Props.MohiniRig, the same ones Ghost.luau uses), else a body made of parts.
-- (Ghost.luau builds the real ghost itself.)
--
-- Every body part is tagged "CameraOnly": clients only draw it through the
-- phone camera, or when the model's "Manifest" attribute is true.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ROOT_TO_FEET = 3.9 -- same as Ghost.luau: the model's centre is this far above her hem

local ValliModel = {}

-- BUILDING HER --------------------------------------------------------------

local SAREE = Color3.fromRGB(236, 233, 226)
local SKIN = Color3.fromRGB(188, 194, 200)
local HAIR = Color3.fromRGB(12, 10, 10)

local function addPart(parent: Model, name: string, props: { [string]: any }, offset: CFrame): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(part :: any)[key] = value
	end
	part:SetAttribute("Offset", offset) -- remembered so we can rebuild the pose
	part.CFrame = offset
	part.Parent = parent
	CollectionService:AddTag(part, "CameraOnly")
	return part
end

-- isMainGhost = true: the real ghost (tag "Ghost", starts hidden).
-- false: a tape copy (always visible, no petals).
function ValliModel.build(isMainGhost: boolean): Model
	local m = Instance.new("Model")
	m.Name = "Mohini"

	local r = addPart(m, "Root", { Size = Vector3.new(2, 8, 2), Transparency = 1 }, CFrame.new())
	CollectionService:RemoveTag(r, "CameraOnly")
	m.PrimaryPart = r

	-- Her real model, if the place has it (the static one first: the rigged one would stand in
	-- its bind pose, since only the real ghost gets posed by GhostPose.luau)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	local prefab = props and (props:FindFirstChild("Mohini") or props:FindFirstChild("MohiniRig"))
	if prefab and prefab:IsA("Model") then
		local body = prefab:Clone()
		body:PivotTo(CFrame.new(0, -ROOT_TO_FEET, 0))
		for _, part in body:GetDescendants() do
			if part:IsA("BasePart") then
				part.Anchored = true
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.CastShadow = false
				part.Massless = true
				CollectionService:AddTag(part, "CameraOnly")
				part.Parent = m
			end
		end
		body:Destroy()
		if isMainGhost then
			CollectionService:AddTag(m, "Ghost")
			m:SetAttribute("Manifest", false)
		else
			m.Name = "TapeValli"
			m:SetAttribute("Manifest", true)
		end
		return m
	end

	local vertical = CFrame.Angles(0, 0, math.rad(90)) -- cylinders point along X; this stands them up
	-- Saree skirt (y -3.9 .. 1.3)
	addPart(m, "Saree", {
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(5.2, 2.5, 2.5),
		Color = SAREE,
		Material = Enum.Material.Fabric,
	}, CFrame.new(0, -1.3, 0) * vertical)
	-- Red border at the hem
	addPart(m, "SareeBorder", {
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.35, 2.58, 2.58),
		Color = Color3.fromRGB(140, 15, 20),
		Material = Enum.Material.Fabric,
	}, CFrame.new(0, -3.7, 0) * vertical)
	-- Blouse / upper body
	addPart(m, "Torso", {
		Size = Vector3.new(1.6, 1.8, 0.9),
		Color = SAREE,
		Material = Enum.Material.Fabric,
	}, CFrame.new(0, 2.1, 0))
	-- Pallu (saree end over the shoulder)
	addPart(m, "Pallu", {
		Size = Vector3.new(0.5, 3.6, 1.05),
		Color = SAREE,
		Material = Enum.Material.Fabric,
	}, CFrame.new(0.35, 1.5, 0) * CFrame.Angles(0, 0, math.rad(-24)))
	-- Arms hanging slightly forward
	for _, side in { -1, 1 } do
		addPart(m, if side < 0 then "LeftArm" else "RightArm", {
			Size = Vector3.new(0.32, 3.1, 0.32),
			Color = SKIN,
			Material = Enum.Material.SmoothPlastic,
		}, CFrame.new(side * 1.0, 1.1, -0.25) * CFrame.Angles(math.rad(-14), 0, side * math.rad(4)))
	end
	-- Head (tilted a little, which looks wrong in a good way)
	addPart(m, "Head", {
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(1.45, 1.45, 1.45),
		Color = SKIN,
		Material = Enum.Material.SmoothPlastic,
	}, CFrame.new(0, 3.75, 0) * CFrame.Angles(0, 0, math.rad(12)))
	-- Hollow black eyes with a faint red glint
	for _, side in { -1, 1 } do
		addPart(m, "Eye", {
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.26, 0.26, 0.26),
			Color = Color3.new(0, 0, 0),
		}, CFrame.new(side * 0.28, 3.85, -0.62))
		addPart(m, "Glint", {
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.07, 0.07, 0.07),
			Color = Color3.fromRGB(255, 40, 40),
			Material = Enum.Material.Neon,
		}, CFrame.new(side * 0.28, 3.85, -0.74))
	end
	-- Long black hair: cap, back, and strands hanging over the face
	addPart(m, "HairCap", {
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(1.6, 1.6, 1.6),
		Color = HAIR,
	}, CFrame.new(0, 3.9, 0.15))
	addPart(m, "HairBack", {
		Size = Vector3.new(1.5, 4.4, 0.35),
		Color = HAIR,
	}, CFrame.new(0, 1.9, 0.6))
	for _, x in { -0.42, -0.12, 0.38 } do
		addPart(m, "HairStrand", {
			Size = Vector3.new(0.22, 2.2, 0.15),
			Color = HAIR,
		}, CFrame.new(x, 3.0, -0.72))
	end
	-- Jasmine (malli poo) string in her hair
	for i = 0, 5 do
		addPart(m, "Jasmine", {
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.24, 0.24, 0.24),
			Color = Color3.fromRGB(255, 255, 245),
			Material = Enum.Material.SmoothPlastic,
		}, CFrame.new(-0.4 + i * 0.16, 3.35 - math.abs(i - 2.5) * 0.08, 0.82))
	end

	-- Falling jasmine petals: a clue everybody can see, even without the camera.
	local petals = Instance.new("ParticleEmitter")
	petals.Name = "Petals"
	petals.Rate = 3
	petals.Lifetime = NumberRange.new(2.5, 4)
	petals.Speed = NumberRange.new(0.3, 0.8)
	petals.SpreadAngle = Vector2.new(40, 40)
	petals.Acceleration = Vector3.new(0, -1.5, 0)
	petals.Size = NumberSequence.new(0.14)
	petals.Color = ColorSequence.new(Color3.fromRGB(255, 255, 240))
	petals.LightEmission = 0.4
	petals.Rotation = NumberRange.new(0, 360)
	petals.RotSpeed = NumberRange.new(-60, 60)
	petals.Parent = r

	if isMainGhost then
		CollectionService:AddTag(m, "Ghost")
		m:SetAttribute("Manifest", false)
		m:SetAttribute("BrainState", "Idle")
	else
		m.Name = "TapeValli"
		petals.Enabled = false
		m:SetAttribute("Manifest", true)
	end
	return m
end

return ValliModel
