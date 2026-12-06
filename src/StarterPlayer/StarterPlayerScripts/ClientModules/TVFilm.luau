-- A miniature set. Every pose and cut is derived from the broadcast clock.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local cfg = Config.TVFilm

local TVFilm = {}
local V = Vector3.new
local CF = CFrame.new

local function grey(shade)
	return Color3.fromRGB(shade, shade, shade)
end

local function panel(parent, z, size, position, transparency)
	local frame = Instance.new("Frame")
	frame.Size = size
	frame.Position = position
	frame.BorderSizePixel = 0
	frame.BackgroundColor3 = Color3.new()
	frame.BackgroundTransparency = transparency
	frame.ZIndex = z
	frame.Parent = parent
	return frame
end

function TVFilm.build(view, map, stepList)
	local world = Instance.new("WorldModel")
	world.Parent = view
	local camera = Instance.new("Camera")
	camera.FieldOfView = cfg.FieldOfView
	camera.Parent = view
	view.CurrentCamera = camera
	view.Ambient = grey(150)
	view.LightColor = grey(235)
	view.LightDirection = V(-3, -5, -2)

	local count = 0
	local function part(parent, size, frame, shade, shape)
		count += 1
		assert(count <= cfg.MaxParts, "TV film exceeded its part budget")
		local p = Instance.new("Part")
		p.Size = size
		p.CFrame = frame
		p.Color = grey(shade)
		p.Shape = shape or Enum.PartType.Block
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Parent = parent
		return p
	end
	local function block(x, y, z, w, h, d, shade, angle)
		return part(world, V(w, h, d), CF(x, y, z) * CFrame.Angles(0, 0, angle or 0), shade)
	end
	local function room(x, shade)
		block(x, -0.12, 0, 16, 0.24, 13, 51)
		block(x, 4, 5, 16, 8, 0.3, shade)
		block(x - 8, 4, 0, 0.25, 8, 10, shade - 12)
		block(x, 0.25, 4.78, 16, 0.45, 0.14, 51)
	end
	local function furniture(name, at, targetSize, shade, axis)
		local dressing = map:FindFirstChild("Dressing")
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		local props = assets and assets:FindFirstChild("Props")
		local source = (dressing and dressing:FindFirstChild(name)) or (props and props:FindFirstChild(name))
		if not source or not source:IsA("Model") then
			return false
		end
		local bounds, size = source:GetBoundingBox()
		local scale = targetSize / math.max(size.X, size.Y, size.Z)
		local orientation = if axis and size.Z > size.X then CFrame.Angles(0, math.pi / 2, 0) else CF()
		local model = Instance.new("Model")
		model.Parent = world
		local originalParts = {}
		for _, original in source:GetDescendants() do
			if original:IsA("BasePart") and original.Transparency < 1 and original.Archivable then
				table.insert(originalParts, original)
			end
		end
		if #originalParts == 0 or #originalParts > 12 or count + #originalParts > cfg.MaxParts then
			model:Destroy()
			return false
		end
		for _, original in originalParts do
			local clone = original:Clone()
			clone:ClearAllChildren()
			for _, tag in clone:GetTags() do
				clone:RemoveTag(tag)
			end
			if clone:IsA("MeshPart") then
				clone.TextureID = ""
			end
			local relative = bounds:ToObjectSpace(original.CFrame)
			clone.Size = original.Size * scale
			clone.CFrame = at * orientation * (relative.Rotation + relative.Position * scale)
			clone.Color = grey(shade)
			clone.Material = Enum.Material.SmoothPlastic
			clone.MaterialVariant = ""
			clone.LocalTransparencyModifier = 0
			clone.Transparency = 0
			clone.Anchored = true
			clone.CanCollide = false
			clone.CanTouch = false
			clone.CanQuery = false
			clone.Parent = model
			count += 1
		end
		return true
	end

	-- Hall, kitchen, doorstep and balcony sit side by side on the miniature soundstage.
	room(0, 104)
	room(24, 118)
	room(48, 89)
	room(72, 69)
	if not furniture("WoodenSofa", CF(0, 1.35, 1.2), 6.3, 62, true) then
		block(0, 0.65, 1.2, 6, 1.3, 2, 66)
		block(0, 1.5, 2.06, 6, 2.4, 0.35, 86)
		for _, x in { -2.8, 2.8 } do
			block(x, 1, 1.2, 0.5, 1.1, 2, 65)
		end
	end
	local clock = part(world, V(0.2, 2.1, 2.1), CF(-4.3, 4.4, 4.68) * CFrame.Angles(0, math.pi / 2, 0), 198, Enum.PartType.Cylinder)
	for i = 1, 12 do
		local a = i * math.pi / 6
		block(-4.3 + math.sin(a) * 0.84, 4.4 + math.cos(a) * 0.84, 4.54, 0.06, 0.13, 0.04, 35, -a)
	end
	local hour = block(-4.3, 4.4, 4.44, 0.09, 0.52, 0.05, 20)
	local minute = block(-4.3, 4.4, 4.38, 0.065, 0.78, 0.05, 20)
	local crt = block(4, 1.55, 3, 2.6, 1.85, 1.65, 28)
	local picture = block(4, 1.56, 2.15, 2.13, 1.46, 0.05, 177)
	block(4, 0.42, 3, 3.2, 0.83, 2, 57)

	block(20, 2.2, 3.83, 2.7, 4.4, 0.23, 156)
	for _, x in { 18.75, 21.25 } do
		block(x, 2.2, 3, 0.2, 4.4, 1.8, 156)
	end
	for _, y in { 0.1, 4.3 } do
		block(20, y, 3, 2.7, 0.2, 1.8, 156)
	end
	local fridgeDoor = block(20, 2.2, 2.04, 2.7, 4.35, 0.16, 196)
	local fridgeHandle = block(20.9, 2.5, 1.91, 0.11, 0.8, 0.17, 68)
	block(20, 1.7, 2, 2.5, 0.12, 1, 174)
	block(19.65, 2.13, 1.68, 0.46, 0.76, 0.44, 217)
	block(20.46, 1.85, 1.65, 0.62, 0.105, 0.22, 222, 0.2)
	block(24, 1.3, 2.5, 5, 2.6, 2.2, 74)
	block(24, 2.66, 2.5, 5.2, 0.14, 2.3, 159)
	block(24, 2.79, 1.9, 1.6, 0.15, 1.25, 44)
	part(world, V(0.63, 1.14, 1.14), CF(24, 3.1, 1.9) * CFrame.Angles(0, 0, math.pi / 2), 114, Enum.PartType.Cylinder)
	block(24.7, 3.14, 1.9, 0.56, 0.12, 0.19, 63)
	local milk = part(world, V(0.18, 1.04, 1.04), CF(24, 3.19, 1.9) * CFrame.Angles(0, 0, math.pi / 2), 247, Enum.PartType.Cylinder)

	for _, x in { 46.45, 49.55 } do
		block(x, 2.2, 3.5, 0.25, 4.4, 0.24, 155)
	end
	block(48, 0.065, 3.5, 3.35, 0.13, 0.55, 113)
	local flour = {}
	for i = 1, 4 do
		local angle = (i - 0.5) * math.pi / 2
		local centre = CF(48, 0.023, 1.8) * CFrame.Angles(0, angle, 0) * CF(0, 0, -0.75)
		flour[i] = part(world, V(1.52, 0.025, 0.085), centre, 220)
	end
	local wetPrint = {}
	for _, dimensions in { V(0.48, 0.025, 0.67), V(0.32, 0.025, 0.4), V(0.19, 0.025, 0.22) } do
		local mark = part(world, dimensions, CF(), 18, Enum.PartType.Ball)
		mark.Transparency = 1
		table.insert(wetPrint, mark)
	end

	block(72, 2.55, 3.65, 14, 0.12, 0.46, 160)
	block(72, 1.25, 3.65, 14, 2.5, 0.3, 95)
	block(72, 4.6, 1.5, 12, 0.04, 0.04, 207)
	local washing = {}
	local drips = {}
	for i = 1, 4 do
		drips[i] = part(world, V(0.04, 0.15, 0.04), CF(), 187, Enum.PartType.Ball)
	end
	for i = 1, 15 do
		local x = 68.7 + (i - 1) * 0.46
		local length = if i <= 6 then 2.55 else if i <= 10 then 1.65 else 2.02
		washing[i] = block(x, 4.6 - length / 2, 1.5, 0.49, length, 0.065, 104 + (i % 3) * 22)
	end
	-- The small inserts show the actual chore objects.
	block(96, 1.2, 2, 8, 2.4, 1.9, 87)
	local oil = block(94, 2.83, 1.65, 0.65, 0.83, 0.62, 163)
	block(94, 3.34, 1.65, 0.31, 0.22, 0.31, 52)
	block(93.7, 4.02, 2.12, 2.5, 0.14, 1.9, 59)
	block(92.51, 3.18, 2.85, 0.13, 1.76, 0.16, 49)
	-- An abstract close-up keeps the randomized matchbox hiding place unrevealed.
	block(105, 1.86, 2, 4.5, 0.26, 2.8, 28)
	block(105, 2.12, 2, 0.62, 0.17, 0.43, 163)
	local matchTray = block(105, 2.12, 2, 0.51, 0.13, 0.36, 95)
	local match = block(105, 2.22, 2, 0.44, 0.027, 0.042, 218)
	block(96.5, 3.08, 2.24, 1.35, 1.35, 0.16, 40)
	local flowers = {}
	for i = 0, 8 do
		local a = math.pi * i / 8
		local rest = V(math.cos(a) * 0.72, -math.sin(a) * 0.56, 0)
		local flower = block(96.5 + rest.X, 3.4 + rest.Y, 2.06, 0.23, 0.22, 0.18, 227)
		table.insert(flowers, { flower, rest })
	end
	block(98.6, 3.35, 2, 1.06, 1.8, 0.3, 66)
	for i = 1, 3 do
		block(98.16 + i * 0.22, 3.42, 1.8, 0.11, 0.58, 0.11, 153)
	end
	local fuseWire = block(98.58, 3.43, 1.71, 0.32, 0.055, 0.052, 212, 0.16)
	local lampStem = block(92, 3.04, 2, 0.15, 1.27, 0.15, 163)
	block(92, 2.46, 2, 0.66, 0.11, 0.66, 135)
	part(world, V(0.16, 0.72, 0.72), CF(92, 3.64, 2) * CFrame.Angles(0, 0, math.pi / 2), 185, Enum.PartType.Cylinder)
	local flame = part(world, V(0.14, 0.34, 0.14), CF(92, 3.86, 2), 255, Enum.PartType.Ball)
	flame.Material = Enum.Material.Neon

	-- The 15 R15 body pieces are posed directly. The sari and hair follow their body pivots.
	local actorModel = Instance.new("Model")
	actorModel.Name = "Valli"
	actorModel.Parent = world
	local actor = {}
	local function limb(size, frame, shade, shape, movesWith, name)
		local p = part(actorModel, size, CF(), shade, shape)
		p.Name = name or "Costume"
		table.insert(actor, { p, frame, movesWith })
	end
	local ball = Enum.PartType.Ball
	limb(V(0.87, 0.89, 0.55), CF(0, 2.76, 0), 118, ball, nil, "UpperTorso")
	limb(V(0.78, 0.44, 0.54), CF(0, 2.26, 0.03), 106, ball, nil, "LowerTorso")
	limb(V(0.96, 1.82, 0.67), CF(0, 1.4, 0.02), 72)
	for i = -2, 2 do
		limb(V(0.16, 1.82, 0.15), CF(i * 0.17, 1.4, -0.34), 81 + (i % 2) * 12)
	end
	limb(V(1, 0.18, 0.73), CF(0, 0.53, 0), 172)
	limb(V(0.34, 1.25, 0.14), CF(0.09, 2.68, -0.3) * CFrame.Angles(0, 0, -0.55), 76)
	for _, sign in { -1, 1 } do
		local side = if sign == -1 then "Right" else "Left"
		limb(V(0.32, 0.58, 0.32), CF(0, -0.2, 0), 108, ball, side, side .. "UpperArm")
		limb(V(0.22, 0.52, 0.23), CF(0, -0.64, -0.06), 173, ball, side, side .. "LowerArm")
		limb(V(0.19, 0.23, 0.21), CF(0, -0.93, -0.08), 179, ball, side, side .. "Hand")
		limb(V(0.31, 0.87, 0.34), CF(sign * 0.25, 1.74, 0.02), 155, ball, nil, side .. "UpperLeg")
		limb(V(0.25, 0.86, 0.28), CF(sign * 0.25, 0.91, 0.02), 155, ball, nil, side .. "LowerLeg")
		limb(V(0.29, 0.21, 0.46), CF(sign * 0.25, 0.3, -0.08), 155, ball, nil, side .. "Foot")
	end
	limb(V(0.28, 0.31, 0.28), CF(0, 3.28, 0), 167, ball)
	limb(V(0.62, 0.76, 0.62), CF(0, 0.31, 0), 182, ball, "head", "Head")
	limb(V(0.68, 0.63, 0.6), CF(0, 0.48, 0.1), 38, ball, "head")
	limb(V(0.45, 0.43, 0.39), CF(0, 0.43, 0.43), 33, ball, "head")
	for _, sign in { -1, 1 } do
		limb(V(0.11, 0.046, 0.047), CF(sign * 0.13, 0.37, -0.28), 41, ball, "head")
	end
	limb(V(0.1, 0.14, 0.1), CF(0, 0.285, -0.299), 173, ball, "head")
	limb(V(0.16, 0.033, 0.042), CF(0, 0.2, -0.279), 88, ball, "head")
	local function pose(root, turn, reach)
		local neck = root * CF(0, 3.28, 0) * CFrame.Angles(0, turn, 0)
		local anchors = {
			head = neck,
			Right = root * CF(-0.49, 2.92, 0) * CFrame.Angles(reach, 0, -0.13),
			Left = root * CF(0.49, 2.92, 0) * CFrame.Angles(reach * 0.62, 0, 0.13),
		}
		for _, piece in actor do
			piece[1].CFrame = (anchors[piece[3] or ""] or root) * piece[2]
		end
	end
	if not furniture("MohiniRig", CF(-1.5, 2.18, 3.4), 4.36, 20, false) then
		block(-1.5, 1.65, 3.4, 0.74, 3.3, 0.48, 24)
		part(world, V(0.69, 0.86, 0.59), CF(-1.5, 3.43, 3.4), 23, ball)
	end

	local shots = {
		Key = { V(21.3, 2.45, -2.2), V(20.32, 2.03, 1.82) },
		Milk = { V(26.5, 4.46, -3.8), V(24.45, 3.37, 1.7) },
		Clock = { V(-3.2, 4.64, 0.58), clock.Position },
		Kolam = { V(49.55, 3.8, -1.85), V(48, 0.22, 2.0) },
		TVPicture = { V(4.75, 2.35, -1.7), crt.Position },
		Washing = { V(70, 3.8, -6.1), V(71.45, 3.38, 1.4) },
		Garland = { V(96.98, 3.51, -0.3), V(96.5, 3.02, 2.1) },
		Fuse = { V(99.02, 3.82, -0.2), V(98.6, 3.35, 1.83) },
		Oil = { V(94.75, 3.62, -0.7), oil.Position },
		Matchbox = { V(105.72, 2.88, 0.34), V(105, 2.08, 2) },
		PoojaLamp = { V(91.05, 3.64, -1.55), lampStem.Position + V(0, 0.42, 0) },
		Sofa = { V(1.63, 3.72, -4.3), V(0.32, 2.92, 0.55) },
	}
	local timeline = {}
	local total = 0
	local function add(id)
		local weight = cfg.ShotWeights[id]
		assert(shots[id] and weight and weight > 0, "Missing TV film shot: " .. id)
		table.insert(timeline, { id = id, start = total, weight = weight })
		total += weight
	end
	for _, id in string.split(stepList, ",") do
		if id ~= "" and shots[id] then
			add(id)
		end
	end
	add("Matchbox")
	add("PoojaLamp")
	add("Sofa")

	for i = 0, cfg.Scanlines - 1 do
		panel(view.Parent, 5, UDim2.fromScale(1, 0.36 / cfg.Scanlines), UDim2.fromScale(0, i / cfg.Scanlines), 0.77)
	end
	local grain = Instance.new("ImageLabel")
	grain.Size = UDim2.fromScale(1.12, 1.12)
	grain.BackgroundTransparency = 1
	grain.Image = Config.Shaders.GrainImage
	grain.ImageTransparency = 1 - cfg.GrainOpacity
	grain.ScaleType = Enum.ScaleType.Tile
	grain.TileSize = UDim2.fromOffset(96, 96)
	grain.ZIndex = 6
	grain.Parent = view.Parent
	local vignette = Instance.new("ImageLabel")
	vignette.Size = UDim2.fromScale(1, 1)
	vignette.BackgroundTransparency = 1
	vignette.Image = Config.Shaders.VignetteImage
	vignette.ImageTransparency = 1 - cfg.VignetteOpacity
	vignette.ZIndex = 7
	vignette.Parent = view.Parent
	local roll = panel(view.Parent, 8, UDim2.fromScale(1, 0.07), UDim2.fromScale(0, 0), 0.91)

	return function(elapsed, calm)
		local t = math.clamp(elapsed / cfg.Seconds * total, 0, total)
		local shot = timeline[#timeline]
		for _, candidate in timeline do
			if t < candidate.start + candidate.weight then
				shot = candidate
				break
			end
		end
		local u = (t - shot.start) / shot.weight
		local id = shot.id
		local from, target = table.unpack(shots[id])
		local wobble = if calm then 0 else 1
		camera.CFrame = CFrame.lookAt(from:Lerp(target, u * 0.18) + V(math.sin(elapsed * 3.6) * 0.039, math.sin(elapsed * 2.7) * 0.03, 0) * wobble, target)
			* CFrame.Angles(0, 0, math.sin(elapsed * 2.2) * cfg.Roll * wobble)
		view.ImageColor3 = grey(255 * (1 - cfg.Flicker * wobble * (0.5 + 0.5 * math.sin(elapsed * 15))))
		roll.Position = UDim2.fromScale(0, (elapsed / 4) % 1)
		roll.Visible = not calm
		grain.Position = if calm then UDim2.fromScale(-0.05, -0.05)
			else UDim2.fromScale(-0.055 + math.sin(elapsed * 43) * 0.031, -0.055 + math.cos(elapsed * 37) * 0.031)

		local root = CF(0, -15, 0)
		local turn, reach = 0, 0
		if id == "Key" then
			local hinge = CF(18.65, 2.2, 2.03) * CFrame.Angles(0, math.min(u * 2, 1) * 1.9, 0)
			fridgeDoor.CFrame = hinge * CF(1.35, 0, 0)
			fridgeHandle.CFrame = hinge * CF(2.25, 0.3, -0.13)
		elseif id == "Milk" then
			root = CF(25.73, 0, 0.88) * CFrame.Angles(0, math.rad(122), 0)
			reach = 0.92 + math.sin(u * math.pi) * 0.22
			milk.CFrame = CF(24, 3.34 + u * u * 0.14, 1.9) * CFrame.Angles(0, 0, math.pi / 2)
		elseif id == "Clock" then
			-- The historical outage stopped it at 1:30.
			local motion = math.max(0, 1 - u * 3)
			hour.CFrame = CF(-4.3, 4.4, 4.44) * CFrame.Angles(0, 0, math.pi / 4 + motion * 0.016) * CF(0, 0.24, 0)
			minute.CFrame = CF(-4.3, 4.4, 4.38) * CFrame.Angles(0, 0, math.pi + motion * 0.12) * CF(0, 0.38, 0)
		elseif id == "Kolam" then
			local arrival = math.clamp((u - 0.15) * 3, 0, 1)
			local smudge = math.clamp((u - 0.44) * 8, 0, 1)
			for i, mark in wetPrint do
				mark.Position = V(48.48, 0.047, 3.4 - 1.13 * arrival + ({ 0, 0.44, -0.43 })[i])
				mark.Transparency = 1 - arrival
			end
			flour[3].Transparency = smudge * 0.55
			flour[3].Size = V(1.52 - 0.46 * smudge, 0.025, 0.085 + 0.23 * smudge)
		elseif id == "TVPicture" then
			picture.Position = crt.Position + V(math.sin(u * 21) * 0.14, 0, -0.85)
			picture.Color = grey(151 + 28 * math.sin(u * 27) * wobble)
		elseif id == "Washing" then
			for i, drip in drips do
				drip.Position = V(68.64 + i * 0.58, 2.17 - ((elapsed * 2.3 + i * 0.37) % 1.5), 1.47)
			end
			for i, cloth in washing do
				local x = 68.7 + (i - 1) * 0.46
				cloth.CFrame = CF(x, 4.6, 1.5) * CFrame.Angles(math.sin(u * 8 + i * 0.23) * 0.16, (i % 2 - 0.5) * 0.55, 0)
					* CF(0, -cloth.Size.Y / 2, 0)
			end
		elseif id == "Garland" then
			local pivot = CF(96.5, 3.4, 2.06) * CFrame.Angles(math.sin(u * 8) * (1 - u) * 0.35, 0, 0)
			for _, flower in flowers do
				flower[1].Position = pivot:PointToWorldSpace(flower[2])
			end
		elseif id == "Fuse" then
			fuseWire.Position = V(98.58, 3.43, 1.71 - 0.35 * (1 - math.clamp(u * 1.7, 0, 1)))
		elseif id == "Matchbox" then
			local slide = math.clamp(u * 1.6 - 0.22, 0, 1) * 0.36
			matchTray.Position = V(105 + slide, 2.12, 2)
			match.Position = V(105 + slide, 2.22, 2)
		elseif id == "PoojaLamp" then
			flame.Transparency = 1 - math.clamp((u - 0.54) * 7, 0, 1)
			flame.Size = V(0.14, 0.32 + math.sin(elapsed * 13) * 0.045 * wobble, 0.14)
		elseif id == "Sofa" then
			root = CF(0.93, 0, -0.25) * CFrame.Angles(0, math.rad(-70), 0)
			local reveal = math.clamp((u - 0.22) / 0.58, 0, 1)
			turn = math.rad(59) * reveal * reveal * (3 - 2 * reveal)
		end
		pose(root, turn, reach)
	end
end

return TVFilm
