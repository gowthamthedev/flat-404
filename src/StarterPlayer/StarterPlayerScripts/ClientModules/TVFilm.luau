-- TVFilm: the 9 PM serial on the unplugged TV, drawn on this screen (TVDisplay.luau calls it).
-- The picture is the flat itself, in colour (Config.TVFilm.Colour) or in black and white:
--   * a title card;
--   * one shot of the real place of every chore of tonight (the server's FilmSteps), numbered, in
--     which the thing does it by itself: the fridge opens on the key, the milk rises, the clock's
--     hands race to 1:30 and stop, wet footprints cross the kolam, the washing flaps, a garland
--     drops over the photo, the fuse slides home. Nobody is in these shots;
--   * the pooja lamp: the oil, the matches, the flame;
--   * a live picture of the hall seen from above the TV: the players in front of it, and then,
--     for the first time, her, behind the sofa.
--
-- How it is made:
--   * A shot clones the map parts its camera can see (biggest on screen first, at most
--     Config.TVFilm.MaxParts) into the ViewportFrame's WorldModel, at their real places: with
--     their own colours and textures, or as plain grey parts. A ViewportFrame has no lamps or
--     shadows, so a part is darkened by a falloff with distance from the camera: the picture looks
--     lit by a lamp on the camera. The next shot's parts are cloned a few per frame.
--   * What moves is the film's own (a door on the fridge, the milk, the garland...), placed from
--     the real props' sizes and markers; the clock's hands and pendulum are the cloned ones.
--   * She is the rigged body (ReplicatedStorage.Assets.Props.MohiniRig); her bones are posed here.
--   * The last shot copies the players' characters into the picture every frame.
--   * Every pose and cut is a function of the broadcast clock (`elapsed`), so everyone sees the
--     same film. build() returns draw(elapsed, calm), called about 24 times a second.
--   * calm (Reduce flashes): no static bursts, flicker or camera wobble; cuts dip to black.
-- A shot whose place is not in the map is left out. Tunables: Config.TVFilm.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")) :: any
local cfg = Config.TVFilm

local TVFilm = {}

local V3 = Vector3.new
local UP = Vector3.yAxis
local SOURCE_FOLDERS = { "Structure", "Decor", "Dressing", "Doors", "Lights", "Signs", "Outside" }
local HOVER = 0.55 -- her model's origin is this far above the soles of her feet

local function setting(name: string, default: any): any
	local value = cfg[name]
	if value == nil then
		return default
	end
	return value
end

local function grey(shade: number): Color3
	shade = math.clamp(shade, 0, 1)
	return Color3.new(shade, shade, shade)
end

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- MAP PARTS ------------------------------------------------------------------------------------

type Source = { part: BasePart, pos: Vector3, radius: number, shade: number }

local function shadeOf(part: BasePart): number
	if part.Material == Enum.Material.Neon then
		return 1
	end
	local c = part.Color
	local shade = 0.299 * c.R + 0.587 * c.G + 0.114 * c.B
	if part:IsA("MeshPart") and (part.TextureID ~= "" or part:FindFirstChildWhichIsA("SurfaceAppearance") ~= nil) then
		shade = 0.5 + (#part.Name % 5) * 0.05 -- a textured prop: its Color is only a tint
	end
	return shade
end

local function gather(map: Instance): { Source }
	local list: { Source } = {}
	for _, name in SOURCE_FOLDERS do
		local folder = map:FindFirstChild(name)
		if folder then
			for _, d in folder:GetDescendants() do
				if d:IsA("BasePart") and d.Transparency < 0.9 and d.Archivable then
					table.insert(list, { part = d, pos = d.Position, radius = d.Size.Magnitude / 2, shade = shadeOf(d) })
				end
			end
		end
	end
	return list
end

-- A grey copy of one map part, lit as if by a lamp at lampPos.
local function copyPart(source: Source, lampPos: Vector3, far: number): BasePart?
	local ok, clone = pcall(function()
		return source.part:Clone()
	end)
	if not ok or not clone then
		return nil
	end
	local colour = setting("Colour", true)
	for _, child in clone:GetChildren() do
		if child:IsA("SpecialMesh") then
			if not colour then
				child.TextureId = ""
			end
		elseif colour and (child:IsA("Decal") or child:IsA("SurfaceAppearance")) then
			continue -- the part's picture (a Texture is a Decal too)
		elseif not child:IsA("DataModelMesh") then
			child:Destroy()
		end
	end
	for _, tag in clone:GetTags() do
		clone:RemoveTag(tag) -- or LightFlicker, PropMotion and the others would treat it as the real thing
	end
	local distance = (source.pos - lampPos).Magnitude - source.radius * 0.5
	local falloff = math.clamp(1.1 - distance / far, setting("DarkestShare", 0.16), 1)
	local neon = source.part.Material == Enum.Material.Neon
	if colour then
		-- its own colour, material and textures, darker with distance
		local k = falloff ^ setting("Contrast", 1.15) * setting("ColourExposure", 1)
		if not neon then
			local c = source.part.Color
			clone.Color = Color3.new(math.min(c.R * k, 1), math.min(c.G * k, 1), math.min(c.B * k, 1))
			for _, child in clone:GetChildren() do
				if child:IsA("SurfaceAppearance") then
					child.Color = grey(k)
				elseif child:IsA("Decal") then
					local d = child.Color3
					child.Color3 = Color3.new(d.R * k, d.G * k, d.B * k)
				end
			end
		end
	else
		if clone:IsA("MeshPart") then
			clone.TextureID = ""
		elseif clone:IsA("UnionOperation") then
			clone.UsePartColor = true
		end
		if neon then
			clone.Color = grey(1)
		else
			clone.Material = Enum.Material.SmoothPlastic
			-- lifted blacks: nothing in the flat is as dark as she is
			local lift = setting("BlackLift", 0.25)
			local shade = (lift + (1 - lift) * source.shade) * falloff
			clone.Color = grey(shade ^ setting("Contrast", 1.15) * setting("Exposure", 0.8))
		end
		clone.MaterialVariant = ""
	end
	clone.Anchored = true
	clone.CanCollide = false
	clone.CanTouch = false
	clone.CanQuery = false
	clone.CastShadow = false
	return clone
end

-- CHARACTERS (the live shot) -------------------------------------------------------------------

type Pair = { real: BasePart, copy: BasePart }

local function pathIn(root: Instance, inst: Instance): string
	local names = {}
	local at: Instance? = inst
	while at and at ~= root do
		table.insert(names, 1, at.Name)
		at = at.Parent
	end
	return table.concat(names, "/")
end

-- A copy of a player's character and the pairs that move it like the real one: as it looks
-- (the Humanoid stays, it draws the clothes), or grey and faceless in black and white.
local function copyCharacter(character: Model): (Model?, { Pair })
	local was = character.Archivable
	character.Archivable = true
	local ok, copy = pcall(function()
		return character:Clone()
	end)
	character.Archivable = was
	if not ok or not copy then
		return nil, {}
	end
	local realByPath: { [string]: BasePart } = {}
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") then
			realByPath[pathIn(character, d)] = d
		end
	end
	local colour = setting("Colour", true)
	local pairsList: { Pair } = {}
	for _, d in copy:GetDescendants() do
		if d:IsA("BasePart") then
			local real = realByPath[pathIn(copy, d)]
			if real and d.Transparency < 0.9 then
				if not colour then
					local c = d.Color
					d.Color = grey(math.clamp((0.299 * c.R + 0.587 * c.G + 0.114 * c.B) * 0.55, 0.14, 0.5))
					d.Material = Enum.Material.SmoothPlastic
					if d:IsA("MeshPart") then
						d.TextureID = ""
					end
				end
				d.Anchored = true
				d.CanCollide = false
				d.CanTouch = false
				d.CanQuery = false
				for _, tag in d:GetTags() do
					d:RemoveTag(tag)
				end
				table.insert(pairsList, { real = real, copy = d })
			else
				d.Transparency = 1
			end
		elseif d:IsA("SpecialMesh") then
			if not colour then
				d.TextureId = ""
			end
		elseif colour and d:IsA("Humanoid") then
			-- it only draws the clothes here: no name, no dying for want of a neck
			d.RequiresNeck = false
			d.BreakJointsOnDeath = false
			d.EvaluateStateMachine = false
			d.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			d.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		elseif colour and (d:IsA("Decal") or d:IsA("SurfaceAppearance") or d:IsA("Clothing") or d:IsA("ShirtGraphic")
			or d:IsA("BodyColors") or d:IsA("CharacterMesh") or d:IsA("BaseWrap")) then
			continue -- the face, the skin, the clothes
		elseif not d:IsA("DataModelMesh") and not d:IsA("Accessory") and not d:IsA("Model") and not d:IsA("Folder") then
			d:Destroy() -- scripts, sounds, joints (and in black and white the Humanoid and the face)
		end
	end
	for _, tag in copy:GetTags() do
		copy:RemoveTag(tag)
	end
	return copy, pairsList
end

-- HER -------------------------------------------------------------------------------------------

type Her = {
	model: Model,
	pose: (turns: { [string]: CFrame }) -> (),
}

-- Her rigged body with its bones. turns: bone name -> a rotation about that joint, in her own
-- axes (she faces -Z, +Y is up); every other bone rests.
local function makeHer(): Her?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	local prefab = props and props:FindFirstChild("MohiniRig")
	if not prefab or not prefab:IsA("Model") then
		return nil
	end
	local model = prefab:Clone()
	model.Name = "Her"
	local colour = setting("Colour", true)
	local body: BasePart? = nil
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
			if not colour then
				d.Material = Enum.Material.SmoothPlastic
				d.Color = grey(setting("HerShade", 0.06))
				if d:IsA("MeshPart") then
					d.TextureID = ""
				end
			end
			for _, tag in d:GetTags() do
				d:RemoveTag(tag)
			end
			body = body or d
		elseif colour and d:IsA("SurfaceAppearance") then
			d.Color = grey(setting("HerColourShade", 0.7)) -- her own skin and saree, a little in shadow
		elseif not d:IsA("Bone") then
			d:Destroy()
		end
	end
	if not body then
		model:Destroy()
		return nil
	end
	local order: { Bone } = {}
	local queue: { Bone } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("Bone") and not (d.Parent and d.Parent:IsA("Bone")) then
			table.insert(queue, d)
		end
	end
	while #queue > 0 do
		local bone = table.remove(queue, 1) :: Bone
		table.insert(order, bone)
		for _, child in bone:GetChildren() do
			if child:IsA("Bone") then
				table.insert(queue, child)
			end
		end
	end
	local bodyOffset = model:GetPivot():ToObjectSpace((body :: BasePart).CFrame)
	local function pose(turns: { [string]: CFrame })
		local posed: { [Bone]: CFrame } = {}
		for _, bone in order do
			local parent = bone.Parent
			local base = if parent and parent:IsA("Bone") and posed[parent]
				then posed[parent] * bone.CFrame
				else bodyOffset * bone.CFrame
			local turn = turns[bone.Name]
			if turn then
				posed[bone] = CFrame.new(base.Position) * turn * base.Rotation
				bone.Transform = base.Rotation:Inverse() * turn * base.Rotation
			else
				posed[bone] = base
				bone.Transform = CFrame.identity
			end
		end
	end
	return { model = model, pose = pose }
end

-- THE FILM ---------------------------------------------------------------------------------------

type Spec = {
	set: string, -- shots with the same name share their cloned parts
	cam: Vector3, -- where the camera starts
	look: Vector3, -- the point it looks at
	push: number?, -- it moves this share of the way to `look` over the shot
	fov: number?,
	far: number?, -- parts further than this are left out, and the picture falls to dark here
	force: { Instance }?, -- every part under these is in the picture, however small
	props: Model?, -- the film's own things in this shot, in the picture only while it plays
	-- moves them (u = 0-1 through the shot); may return the brightness of the picture (1 = normal)
	act: ((u: number, elapsed: number, calm: boolean, id: string) -> number?)?,
	herAt: Vector3?, -- the live shot: the floor point where she stands
	herFace: Vector3?, -- and what she faces
}

function TVFilm.build(view: ViewportFrame, map: Instance, stepList: string)
	local layer = view.Parent :: GuiObject
	local world = Instance.new("WorldModel")
	world.Parent = view
	local camera = Instance.new("Camera")
	camera.Parent = view
	view.CurrentCamera = camera
	view.BackgroundColor3 = grey(0.02)
	local viewSize = view.AbsoluteSize
	local aspect = if viewSize.Y > 0 then viewSize.X / viewSize.Y else 1.29

	local sources = gather(map)
	local wallParams = RaycastParams.new() -- walls, floors and the (closed) doors
	wallParams.FilterType = Enum.RaycastFilterType.Include
	local solid: { Instance } = {}
	for _, name in { "Structure", "Doors" } do
		local folder = map:FindFirstChild(name)
		if folder then
			table.insert(solid, folder)
		end
	end
	wallParams.FilterDescendantsInstances = solid
	wallParams.RespectCanCollide = false

	local function floorAt(p: Vector3): Vector3
		local hit = workspace:Raycast(V3(p.X, 4, p.Z), V3(0, -12, 0), wallParams)
		return if hit then hit.Position else V3(p.X, 0, p.Z)
	end
	-- The level direction away from the wall nearest to p (for things that hang on a wall).
	local function awayFromWall(p: Vector3): Vector3
		local best, bestDistance = V3(0, 0, -1), math.huge
		local origin = V3(p.X, math.max(p.Y, 3.5), p.Z) -- a marker on the floor looks from waist height
		for _, dir in { V3(1, 0, 0), V3(-1, 0, 0), V3(0, 0, 1), V3(0, 0, -1) } do
			local hit = workspace:Raycast(origin - dir * 0.6, dir * 12, wallParams)
			if hit and hit.Distance < bestDistance then
				best, bestDistance = -dir, hit.Distance
			end
		end
		return best
	end
	-- True when a wall or a big piece of furniture stands between a and b.
	local function blocked(a: Vector3, b: Vector3, ignore: Instance?): boolean
		local middle = (a + b) / 2
		local half = (b - a).Magnitude / 2
		for _, source in sources do
			local part = source.part
			if source.radius >= 1.2 and part.Transparency < 0.5 and (source.pos - middle).Magnitude <= half + source.radius
				and not (ignore and part:IsDescendantOf(ignore)) then
				local frame = part.CFrame
				local p0 = frame:PointToObjectSpace(a)
				local d = frame:PointToObjectSpace(b) - p0
				local size = part.Size / 2 - V3(0.05, 0.05, 0.05)
				local enter, leave = 0, 1
				local hit = true
				for _, axis in { "X", "Y", "Z" } do
					local o, v, h = (p0 :: any)[axis], (d :: any)[axis], (size :: any)[axis]
					if math.abs(v) < 1e-6 then
						if math.abs(o) > h then
							hit = false
							break
						end
					else
						local t1, t2 = (-h - o) / v, (h - o) / v
						if t1 > t2 then
							t1, t2 = t2, t1
						end
						enter, leave = math.max(enter, t1), math.min(leave, t2)
						if enter > leave then
							hit = false
							break
						end
					end
				end
				if hit then
					return true
				end
			end
		end
		return false
	end
	-- The camera place for a shot: `at` in the thing's own frame, or the same on its other side,
	-- or nearer, whichever has a clear view first.
	local function cameraFor(frame: CFrame, at: Vector3, look: Vector3, herFloor: Vector3?, ignore: Instance?): Vector3
		local first = frame:PointToWorldSpace(at)
		local head = herFloor and herFloor + UP * 6.5
		for _, share in { 1, 0.8, 0.62 } do
			for _, sign in { 1, -1 } do
				local cam = frame:PointToWorldSpace(V3(at.X * sign, at.Y, at.Z * share))
				if not blocked(cam, look, ignore) and not (head and blocked(cam, head, ignore)) then
					return cam
				end
			end
		end
		return first
	end
	local function child(folderName: string, name: string): Instance?
		local folder = map:FindFirstChild(folderName)
		return folder and folder:FindFirstChild(name)
	end
	local function frameOf(inst: Instance?): CFrame?
		if inst and inst:IsA("PVInstance") then
			return inst:GetPivot()
		end
		return nil
	end
	-- A frame at p whose front (-Z) points away from the nearest wall.
	local function wallFrame(inst: Instance?): CFrame?
		local frame = frameOf(inst)
		if not frame then
			return nil
		end
		return CFrame.lookAt(frame.Position, frame.Position + awayFromWall(frame.Position))
	end

	-- THE FILM'S OWN THINGS ----------------------------------------------------------------------

	local inColour = setting("Colour", true)
	local function tone(color: Color3): Color3
		if inColour then
			return color
		end
		return grey(0.299 * color.R + 0.587 * color.G + 0.114 * color.B)
	end
	local function rgb(r: number, g: number, b: number): Color3
		return tone(Color3.fromRGB(r, g, b))
	end
	local function make(parent: Instance, size: Vector3, color: Color3, shape: Enum.PartType?, neon: boolean?): Part
		local p = Instance.new("Part")
		p.Size = size
		p.Shape = shape or Enum.PartType.Block
		p.Material = if neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
		p.Color = color
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CastShadow = false
		p.Parent = parent
		return p
	end
	-- A flat disc lying on the floor or a shelf (a Cylinder's axis is its X).
	local function disc(parent: Instance, diameter: number, thickness: number, color: Color3, neon: boolean?): Part
		return make(parent, V3(thickness, diameter, diameter), color, Enum.PartType.Cylinder, neon)
	end
	local function lying(at: Vector3): CFrame
		return CFrame.new(at) * CFrame.Angles(0, 0, math.pi / 2)
	end
	local function show(part: BasePart, visible: boolean)
		part.Transparency = if visible then 0 else 1
	end
	-- A pickup's model (the key, the oil tin, the matchbox) as it looks in the game.
	local function pickup(name: string): Model?
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		local props = assets and assets:FindFirstChild("Props")
		local prefab = props and props:FindFirstChild(name)
		if not prefab or not prefab:IsA("Model") then
			return nil
		end
		local model = prefab:Clone()
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
				d.CanCollide = false
				d.CanTouch = false
				d.CanQuery = false
				if not inColour then
					local c = d.Color
					d.Material = Enum.Material.SmoothPlastic
					d.Color = grey(math.max(0.299 * c.R + 0.587 * c.G + 0.114 * c.B, 0.55))
					if d:IsA("MeshPart") then
						d.TextureID = ""
					end
				end
				for _, tag in d:GetTags() do
					d:RemoveTag(tag)
				end
			elseif inColour and (d:IsA("SurfaceAppearance") or d:IsA("Decal")) then
				continue
			elseif not d:IsA("DataModelMesh") then
				d:Destroy()
			end
		end
		return model
	end
	-- A part's box in another frame: its centre and its size along that frame's axes.
	local function boxIn(frame: CFrame, part: BasePart): (Vector3, Vector3)
		local rel = frame:ToObjectSpace(part.CFrame)
		local x, y, z, s = rel.XVector, rel.YVector, rel.ZVector, part.Size
		return rel.Position,
			V3(
				math.abs(x.X) * s.X + math.abs(y.X) * s.Y + math.abs(z.X) * s.Z,
				math.abs(x.Y) * s.X + math.abs(y.Y) * s.Y + math.abs(z.Y) * s.Z,
				math.abs(x.Z) * s.X + math.abs(y.Z) * s.Y + math.abs(z.Z) * s.Z
			)
	end

	-- THE SETS: the cloned map parts of a shot ---------------------------------------------------

	type Set = { model: Model, plan: { Source }, made: number, lamp: Vector3, far: number, byName: { [string]: BasePart } }
	local sets: { [string]: Set } = {}
	local maxParts = setting("MaxParts", 260)

	local function planSet(spec: Spec): Set
		local far = spec.far or setting("FarStuds", 46)
		local frame = CFrame.lookAt(spec.cam, spec.look)
		local tanV = math.tan(math.rad(spec.fov or cfg.FieldOfView) / 2) * 1.25
		local tanH = tanV * aspect
		local forced: { [BasePart]: boolean } = {}
		for _, inst in spec.force or {} do
			for _, d in inst:GetDescendants() do
				if d:IsA("BasePart") then
					forced[d] = true
				end
			end
		end
		local scored: { { source: Source, score: number } } = {}
		for _, source in sources do
			local rel = frame:PointToObjectSpace(source.pos)
			local depth = -rel.Z
			local r = source.radius
			local reach = math.max(depth, 0)
			if forced[source.part] then
				table.insert(scored, { source = source, score = math.huge })
			elseif depth > -r and depth < far + r and math.abs(rel.X) < reach * tanH + r and math.abs(rel.Y) < reach * tanV + r then
				table.insert(scored, { source = source, score = r / math.max(depth, 1) })
			end
		end
		table.sort(scored, function(a, b)
			return a.score > b.score
		end)
		local plan: { Source } = {}
		for i = 1, math.min(#scored, maxParts) do
			plan[i] = scored[i].source
		end
		local model = Instance.new("Model")
		model.Name = "Set_" .. spec.set
		return { model = model, plan = plan, made = 0, lamp = spec.cam, far = far, byName = {} }
	end

	-- Clones up to `budget` more parts of the shot's set; true when the set is complete.
	local function buildSet(spec: Spec, budget: number): boolean
		local set = sets[spec.set]
		if not set then
			set = planSet(spec)
			sets[spec.set] = set
		end
		local stop = math.min(#set.plan, set.made + budget)
		for i = set.made + 1, stop do
			local source = set.plan[i]
			local clone = copyPart(source, set.lamp, set.far)
			if clone then
				clone.Parent = set.model
				set.byName[source.part.Name] = clone
			end
		end
		set.made = stop
		return set.made >= #set.plan
	end

	-- THE SHOTS: the camera's place and what moves by itself, from the real props and markers -------

	local specs: { [string]: Spec } = {}
	local unlit = setting("UnlitLight", 0.42)
	do
		-- A shot of a thing with its own frame (front = -Z): the camera at camAt looks at lookAt,
		-- both in that frame. Its props model is in the picture only while the shot plays.
		local function shot(id: string, inst: Instance?, frame: CFrame?, camAt: Vector3, lookAt: Vector3, fov: number, force: { Instance }?): (Spec?, Model)
			local props = Instance.new("Model")
			props.Name = "Props_" .. id
			if not frame then
				return nil, props
			end
			local look = frame:PointToWorldSpace(lookAt)
			local spec: Spec = {
				set = id,
				cam = cameraFor(frame, camAt, look, nil, inst),
				look = look,
				fov = fov,
				force = force,
				props = props,
			}
			specs[id] = spec
			return spec, props
		end

		-- KEY: the fridge opens by itself; the key lies on a shelf beside the curdled milk
		local fridge = child("Dressing", "Fridge")
		local fridgeFrame = frameOf(fridge)
		local body = fridge and fridge:FindFirstChild("Fridge_FridgeBody", true)
		if fridge and fridgeFrame and body and body:IsA("BasePart") then
			local f = fridgeFrame
			local centre, size = boxIn(f, body)
			local front = centre.Z - size.Z / 2
			local spec, props = shot("Key", fridge, f, V3(3.8, centre.Y + 1.2, front - 9.4), V3(-0.2, centre.Y - 0.1, front), 42, { fridge })
			if spec then
				local w, h = size.X * 0.9, size.Y * 0.88
				local door = make(props, V3(w, h, 0.14), tone(body.Color))
				local hinge = f * CFrame.new(centre.X + w / 2, centre.Y, front - 0.03)
				local inside = Instance.new("Model")
				inside.Name = "Inside"
				make(inside, V3(w * 0.92, h * 0.94, 0.04), rgb(232, 214, 160), nil, true).CFrame = f * CFrame.new(centre.X, centre.Y, front - 0.02)
				for i = -1, 1 do
					make(inside, V3(w * 0.92, 0.07, 0.07), rgb(52, 54, 60)).CFrame = f * CFrame.new(centre.X, centre.Y + i * h * 0.26, front - 0.06)
				end
				local shelf = centre.Y + 0.04
				local pot = make(inside, V3(0.5, 0.62, 0.62), rgb(238, 238, 230), Enum.PartType.Cylinder)
				pot.CFrame = f * CFrame.new(centre.X - 0.45, shelf + 0.25, front - 0.38) * CFrame.Angles(0, 0, math.pi / 2)
				make(inside, V3(0.95, 0.05, 0.3), rgb(255, 206, 92), nil, true).CFrame = f * CFrame.new(centre.X + 0.5, shelf + 0.02, front - 0.3)
				local key = pickup("PickupKey")
				if key then
					key:PivotTo(f * CFrame.new(centre.X + 0.5, shelf + 0.08, front - 0.3) * CFrame.Angles(0, math.pi / 2, 0))
					key.Parent = inside
				end
				spec.act = function(u: number)
					local open = smooth((u - 0.2) / 0.42)
					door.CFrame = hinge * CFrame.Angles(0, -open * math.rad(108), 0) * CFrame.new(-w / 2, 0, -0.07)
					inside.Parent = if open > 0.02 then props else nil
					return 1 + 0.12 * open -- the fridge's light spills out
				end
			end
		end

		-- MILK: the burner lights, the milk rises to the rim and over it
		local stove = child("Dressing", "GasStove")
		local stoveFrame = frameOf(stove)
		local pot = stove and stove:FindFirstChild("GasStove_Pot_Steel", true)
		if stove and stoveFrame and pot and pot:IsA("BasePart") then
			local at = stoveFrame:PointToObjectSpace(pot.Position)
			local spec, props = shot("Milk", stove, stoveFrame, V3(at.X - 2.2, at.Y + 1.5, at.Z - 5.6), at, 40, { stove })
			if spec then
				local width = math.min(pot.Size.X, pot.Size.Z) * 0.84
				local rim = pot.Position.Y + pot.Size.Y / 2
				local burner = child("Markers", "Routine_Milk")
				local flameAt = if burner and burner:IsA("BasePart") then burner.Position else pot.Position - UP * (pot.Size.Y / 2 + 0.05)
				local flame = disc(props, width * 1.25, 0.08, rgb(96, 150, 255), true)
				local milk = disc(props, width, 0.3, rgb(246, 244, 236))
				local foam = make(props, V3(width, 0.3, width), rgb(250, 249, 242))
				local mesh = Instance.new("SpecialMesh")
				mesh.MeshType = Enum.MeshType.Sphere
				mesh.Parent = foam
				local runs: { Part } = {}
				for i = 1, 4 do
					runs[i] = make(props, V3(0.12, 0.3, 0.12), rgb(246, 244, 236))
				end
				spec.act = function(u: number, elapsed: number, calm: boolean)
					local lit = u >= 0.12
					local flicker = if calm then 0 else math.sin(elapsed * 17) * 0.06
					show(flame, lit)
					flame.Size = V3(0.08, width * (1.25 + flicker), width * (1.25 + flicker))
					flame.CFrame = lying(V3(pot.Position.X, flameAt.Y + 0.02, pot.Position.Z))
					local rise = smooth((u - 0.28) / 0.55)
					local level = rim - 0.3 + 0.38 * rise
					local over = smooth((rise - 0.72) / 0.28) -- above the rim it spreads
					milk.Size = V3(0.3, width * (1 + 0.22 * over), width * (1 + 0.22 * over))
					milk.CFrame = lying(V3(pot.Position.X, level - 0.15, pot.Position.Z))
					show(milk, lit)
					show(foam, over > 0)
					foam.Size = V3(width * (0.95 + 0.35 * over), 0.1 + 0.16 * over, width * (0.95 + 0.35 * over))
					foam.CFrame = CFrame.new(pot.Position.X, level + 0.02, pot.Position.Z)
					-- it boils over: milk runs down the pot on four sides
					local spill = smooth((u - 0.8) / 0.18)
					for i, run in runs do
						local a = i * math.pi / 2 + 0.6
						local length = 0.08 + (pot.Size.Y * 0.9) * spill * (0.6 + 0.1 * i)
						show(run, spill > 0)
						run.Size = V3(0.12, length, 0.12)
						run.Position = V3(pot.Position.X + math.cos(a) * width * 0.56, rim - length / 2, pot.Position.Z + math.sin(a) * width * 0.56)
					end
					return nil
				end
			end
		end

		-- CLOCK: the hands race round and stop dead at 1:30; the pendulum stops with them
		local clock = child("Dressing", "PendulumClock")
		local clockFrame = frameOf(clock)
		if clock and clockFrame then
			local dial = clock:GetAttribute("Anchor_dial_centre")
			local dialAt: Vector3 = if typeof(dial) == "Vector3" then dial else V3(0, 2.62, -0.5)
			local spec = shot("Clock", clock, clockFrame, V3(1.9, dialAt.Y - 0.4, -6.6), V3(0, dialAt.Y - 0.8, dialAt.Z), 36, { clock })
			if spec then
				-- the same maths as Routines/Clock.luau, which sets the real hands
				local HANDS = { HourHand = { length = 0.3, front = 0.02 }, MinuteHand = { length = 0.46, front = 0.03 } }
				local stopAt = setting("ClockStopsAt", 0.6)
				local pendulum = clock:FindFirstChild("PendulumClock_Pendulum_Textured", true)
				spec.act = function(u: number, elapsed: number)
					local set = sets[spec.set]
					if not set then
						return nil
					end
					local running = u < stopAt
					local minutes = 90 - (1 - smooth(u / stopAt)) * 770 -- 1:30 at the end
					for name, hand in HANDS do
						local part = set.byName[name]
						if part then
							local turns = if name == "HourHand" then minutes / 720 else (minutes % 60) / 60
							local a = turns * 2 * math.pi
							local dir = V3(-math.sin(a), math.cos(a), 0)
							local at = dialAt + dir * ((hand.length - 0.08) / 2) - V3(0, 0, hand.front)
							part.CFrame = clockFrame * CFrame.fromMatrix(at, dir:Cross(Vector3.zAxis), dir)
						end
					end
					local swinging = set.byName["PendulumClock_Pendulum_Textured"]
					if swinging and pendulum and pendulum:IsA("BasePart") then
						local swing = if running then math.sin(elapsed * 3.1) * math.rad(7) else 0
						local top = pendulum.CFrame * CFrame.new(0, pendulum.Size.Y / 2, 0)
						swinging.CFrame = top * CFrame.Angles(0, 0, swing) * CFrame.new(0, -pendulum.Size.Y / 2, 0)
					end
					return nil
				end
			end
		end

		-- KOLAM: the line draws itself from dot to dot; then wet footprints come in from the door
		-- and walk across it
		local kolam = child("Markers", "Routine_Kolam")
		if kolam and kolam:IsA("BasePart") then
			local centre = floorAt(kolam.Position)
			local hall = awayFromWall(kolam.Position) -- into the hall, away from the front door
			local side = hall:Cross(UP)
			local props = Instance.new("Model")
			props.Name = "Props_Kolam"
			local spacing = (Config.Routines and Config.Routines.Kolam and Config.Routines.Kolam.Spacing) or 2
			local function dotAt(column: number, row: number): Vector3
				return V3(centre.X + (column - 2) * spacing, centre.Y + 0.03, centre.Z + (row - 2) * spacing)
			end
			for column = 1, 3 do
				for row = 1, 3 do
					disc(props, 0.46, 0.04, grey(1), true).CFrame = lying(dotAt(column, row))
				end
			end
			local path = { { 1, 1 }, { 2, 1 }, { 3, 1 }, { 3, 2 }, { 3, 3 } }
			local lines: { { part: Part, at: Vector3, smudgedBy: number? } } = {}
			for i = 1, #path - 1 do
				local a, b = dotAt(path[i][1], path[i][2]), dotAt(path[i + 1][1], path[i + 1][2])
				local part = make(props, V3(0.2, 0.03, (b - a).Magnitude), grey(1), nil, true)
				part.CFrame = CFrame.lookAt((a + b) / 2, b)
				lines[i] = { part = part, at = (a + b) / 2 }
			end
			local prints: { Part } = {}
			local count = 8
			for i = 1, count do
				local at = centre - hall * 5.2 + hall * (i * 1.2) + side * (if i % 2 == 0 then 0.42 else -0.42) + UP * 0.05
				local part = disc(props, 1, 0.05, rgb(18, 22, 30))
				part.Size = V3(0.05, 0.5, 1.02)
				part.CFrame = CFrame.lookAt(at, at + hall) * CFrame.Angles(0, 0, math.pi / 2)
				prints[i] = part
				for _, line in lines do
					if not line.smudgedBy and (V3(at.X, line.at.Y, at.Z) - line.at).Magnitude <= spacing * 0.75 then
						line.smudgedBy = i
					end
				end
			end
			specs.Kolam = {
				set = "Kolam",
				cam = centre + hall * 8.6 + side * 3.2 + UP * 6.4,
				look = centre + hall * 0.3 + UP * 0.2,
				fov = 46,
				props = props,
				act = function(u: number)
					local stepped = math.floor((u - 0.5) / 0.055) + 1 -- how many prints have landed
					for i, line in lines do
						local drawn = u >= 0.05 + i * 0.09
						local smudged = line.smudgedBy ~= nil and stepped >= (line.smudgedBy :: number)
						line.part.Transparency = if not drawn then 1 elseif smudged then 0.7 else 0
						line.part.Size = V3(if smudged then 0.55 else 0.2, 0.03, line.part.Size.Z)
					end
					for i, wet in prints do
						wet.Transparency = if stepped >= i then 0.25 else 1
					end
					return nil
				end,
			}
		end

		-- TV: its picture tears and rolls
		local tv = child("Dressing", "CrtTV")
		local tvFrame = frameOf(tv)
		local screen = child("Interact", "TVScreen")
		if tv and tvFrame and screen and screen:IsA("BasePart") then
			local spec, props = shot("TVPicture", tv, tvFrame, V3(-2.4, 2.4, -7.6), tvFrame:PointToObjectSpace(screen.Position), 40, { tv })
			if spec then
				local glow = make(props, V3(screen.Size.X, screen.Size.Y, 0.05), grey(1), nil, true)
				local bandsOnTV: { Part } = {}
				for i = 1, 3 do
					bandsOnTV[i] = make(props, V3(screen.Size.X, screen.Size.Y * 0.14, 0.06), grey(0.2), nil, true)
				end
				spec.act = function(_, elapsed: number, calm: boolean)
					local shade = if calm then 0.8 else 0.72 + 0.2 * math.sin(elapsed * 31)
					glow.Color = if inColour then Color3.new(0.8 * shade, 0.88 * shade, shade) else grey(shade)
					glow.CFrame = screen.CFrame * CFrame.new(0, 0, -0.08)
					for i, band in bandsOnTV do
						local roll = ((elapsed * (if calm then 0.3 else 0.9) + i / 3) % 1)
						local slip = if calm then 0 else math.sin(elapsed * 9 + i * 2.1) * screen.Size.X * 0.12
						band.CFrame = screen.CFrame * CFrame.new(slip, screen.Size.Y * (0.42 - roll * 0.84), -0.1)
					end
					return nil
				end
			end
		end

		-- WASHING: the clothes hang still, then the wind turns and they flap, and the rain reaches them
		local line = child("Markers", "Routine_Washing")
		local lineFrame = wallFrame(line)
		if lineFrame then
			local spec, props = shot("Washing", nil, lineFrame, V3(-4.6, -1.3, -8.4), V3(0, -1.6, 0), 46, nil)
			if spec then
				local washing = Config.Routines and Config.Routines.Washing or {}
				local sway = math.rad(washing.ClothSwayDegrees or 7)
				local hz = washing.ClothSwayHz or 0.52
				local cloths: { { upper: Part, lower: Part, x: number, height: number } } = {}
				local drips: { Part } = {}
				local looks = {
					{ 2.6, rgb(232, 228, 214) },
					{ 1.9, rgb(150, 60, 62) },
					{ 2.9, rgb(72, 100, 138) },
					{ 2.2, rgb(214, 170, 70) },
					{ 2.5, rgb(236, 236, 232) },
				}
				for i, look in looks do
					local height = look[1] :: number
					cloths[i] = {
						upper = make(props, V3(1.35, height / 2, 0.05), look[2] :: Color3),
						lower = make(props, V3(1.35, height / 2, 0.05), look[2] :: Color3),
						x = (i - 3) * 1.6,
						height = height,
					}
					drips[i] = make(props, V3(0.05, 0.18, 0.05), rgb(200, 214, 226))
				end
				spec.act = function(u: number, elapsed: number)
					local gust = smooth((u - 0.5) / 0.25) -- the wind turns
					for i, cloth in cloths do
						local phase = elapsed * 2 * math.pi * hz * (1 + gust) + i * 1.3
						local reach = sway * (1 + 2.2 * gust)
						local top = lineFrame * CFrame.new(cloth.x, -0.06, 0)
						local half = cloth.height / 2
						local fold = top * CFrame.Angles(reach * math.sin(phase), 0, 0) * CFrame.new(0, -half, 0)
						cloth.upper.CFrame = fold * CFrame.new(0, half / 2, 0)
						cloth.lower.CFrame = fold * CFrame.Angles(reach * 0.9 * math.sin(phase - 0.9), 0, 0) * CFrame.new(0, -half / 2, 0)
						local fall = (elapsed * 2.4 + i * 0.37) % 1.6
						drips[i].CFrame = top * CFrame.new(0.3, -cloth.height - fall, 0)
						show(drips[i], gust > 0.6)
					end
					return nil
				end
			end
		end

		-- GARLAND: a string of jasmine drops over the old photo and swings to rest
		local photo = child("Markers", "Routine_Photo")
		local photoFrame = wallFrame(photo)
		if photoFrame then
			local spec, props = shot("Garland", nil, photoFrame, V3(2.4, -0.2, -6.8), V3(0, -0.1, 0), 40, nil)
			if spec then
				local buds: { { part: Part, at: Vector3 } } = {}
				local count = 33
				for i = 1, count do
					local s = (i - 1) / (count - 1)
					-- from one top corner of the frame down round the photo to the other
					local at = V3((s - 0.5) * 2.95, 1.6 - 2.7 * math.sin(math.pi * s) ^ 0.75, -0.12)
					buds[i] = { part = make(props, V3(0.19, 0.19, 0.19), rgb(246, 244, 232), Enum.PartType.Ball), at = at }
				end
				spec.act = function(u: number, elapsed: number, calm: boolean)
					local fall = smooth((u - 0.22) / 0.2)
					local settle = smooth((u - 0.42) / 0.4)
					local swing = if calm then 0 else math.sin(elapsed * 4.2) * 0.14 * (1 - settle)
					for _, bud in buds do
						show(bud.part, u >= 0.22)
						-- it swings about the frame's top edge: the lower a bud hangs, the further it moves
						local hang = 1.6 - bud.at.Y
						bud.part.CFrame = photoFrame * CFrame.new(bud.at + V3(0, (1 - fall) * 2.4, -swing * hang))
					end
					return nil
				end
			end
		end

		-- FUSE: the missing fuse slides into its socket, a spark, and the lights come back
		local board = child("Interact", "FuseBoard")
		local boardFrame = wallFrame(board)
		local socket = child("Markers", "Fuse_Socket")
		if boardFrame and socket and socket:IsA("BasePart") then
			-- the board is furnish.py's blocks (Decor.Store.FuseBoard) until prop batch 9 is in the
			-- place, then the Blender prop standing there (Dressing.FuseBoard): every part of
			-- whichever is seen goes into the picture, however small
			local store = child("Decor", "Store")
			local boardDecor = store and store:FindFirstChild("FuseBoard")
			local boardProp = child("Dressing", "FuseBoard")
			local boardParts: { Instance } = {}
			if boardDecor then
				table.insert(boardParts, boardDecor)
			end
			if boardProp then
				table.insert(boardParts, boardProp)
			end
			local spec, props = shot(
				"Fuse",
				nil,
				boardFrame,
				V3(1.7, 0.5, -5.4),
				boardFrame:PointToObjectSpace(socket.Position),
				38,
				if #boardParts > 0 then boardParts else nil
			)
			if spec then
				local out = boardFrame.LookVector
				local fuse = make(props, socket.Size, rgb(220, 216, 192))
				local spark = make(props, V3(0.3, 0.3, 0.3), rgb(255, 244, 200), Enum.PartType.Ball, true)
				spark.Position = socket.Position + out * 0.12
				spec.act = function(u: number, _, calm: boolean)
					local slide = smooth((u - 0.18) / 0.3)
					fuse.CFrame = socket.CFrame + out * (1.2 * (1 - slide))
					show(spark, not calm and u >= 0.48 and u < 0.48 + 0.04)
					return if u >= 0.56 then 1.15 else unlit
				end
			end
		end

		-- THE LAMP (three shots at one place): the unlit lamp in the dark, the oil, the matches, the flame
		local lamp = child("Dressing", "KuthuVilakku")
		local lampFrame = frameOf(lamp)
		if lamp and lampFrame then
			local wick = lamp:FindFirstChild("KuthuVilakku_Wick", true)
			local wickAt: Vector3 = if wick and wick:IsA("BasePart") then wick.Position else lampFrame.Position + UP * 2
			local wickRadius = if wick and wick:IsA("BasePart") then math.min(wick.Size.X, wick.Size.Z) * 0.36 else 0.4
			local spec, props = shot("Lamp", lamp, lampFrame, V3(1.6, wickAt.Y - lampFrame.Position.Y + 0.5, -7.6), lampFrame:PointToObjectSpace(wickAt - UP * 0.4), 42, { lamp })
			if spec then
				spec.push = 0.05
				local _, boxSize = (lamp :: Model):GetBoundingBox()
				local base = (lamp :: Model):GetBoundingBox().Position - UP * (boxSize.Y / 2)
				local oilTin = pickup("PickupOil")
				local matchbox = pickup("PickupMatches")
				if oilTin then
					oilTin:PivotTo(CFrame.new(base) * lampFrame.Rotation * CFrame.new(-1.5, 0, -0.9) * CFrame.Angles(0, 0.5, 0))
				end
				if matchbox then
					matchbox:PivotTo(CFrame.new(base) * lampFrame.Rotation * CFrame.new(1.35, 0, -1.1) * CFrame.Angles(0, -0.4, 0))
				end
				local flames: { Part } = {}
				for i, turn in { 0, 2.1, -2.1 } do
					local dir = (CFrame.Angles(0, turn, 0) * lampFrame.Rotation).LookVector
					flames[i] = make(props, V3(0.26, 0.5, 0.26), rgb(255, 160, 64), Enum.PartType.Ball, true)
					flames[i].Position = wickAt + dir * wickRadius + UP * 0.2
				end
				local litAt = setting("LampLitAt", 0.45)
				spec.act = function(u: number, elapsed: number, calm: boolean, id: string)
					local lit = id == "PoojaLamp" and u >= litAt
					if oilTin then
						oilTin.Parent = if id ~= "Oil" or u >= 0.4 then props else nil
					end
					if matchbox then
						matchbox.Parent = if id == "PoojaLamp" or (id == "Matchbox" and u >= 0.4) then props else nil
					end
					local flicker = if calm then 0 else math.sin(elapsed * 13) * 0.05 + math.sin(elapsed * 29) * 0.03
					for _, flame in flames do
						show(flame, lit)
						flame.Size = V3(0.26, 0.5 + flicker, 0.26)
					end
					return if lit then 1.2 + flicker * 0.5 else unlit
				end
				specs.Oil = spec
				specs.Matchbox = spec
				specs.PoojaLamp = spec
				specs.Lamp = nil
			end
		end

		-- LIVE: the hall from above the TV, the players in front of it; then she is behind the sofa
		local sofa = frameOf(child("Dressing", "WoodenSofa"))
		if sofa and screen and screen:IsA("BasePart") then
			local out = screen.CFrame.LookVector
			local right = screen.CFrame.RightVector
			specs.Sofa = {
				set = "Sofa",
				cam = screen.Position - out * 1.6 + right * 3.4 + UP * 3.5,
				look = sofa.Position + UP * 3.4,
				push = 0,
				fov = 50,
				far = 60,
				-- the same spot the server puts her at when the film ends (GameManager.runTVEvent)
				herAt = floorAt(sofa.Position - sofa.LookVector * Config.Story.SofaOffset),
				herFace = screen.Position,
				force = { child("Dressing", "WoodenSofa") :: Instance },
			}
		end
	end

	-- THE TIMELINE ------------------------------------------------------------------------------

	type Shot = { id: string, spec: Spec?, start: number, weight: number, number: number? }
	local timeline: { Shot } = {}
	local total = 0
	local function add(id: string, number: number?)
		local weight = cfg.ShotWeights[id]
		if type(weight) ~= "number" or weight <= 0 then
			return
		end
		if id ~= "Title" and not specs[id] then
			return -- its place is not in this map
		end
		table.insert(timeline, { id = id, spec = specs[id], start = total, weight = weight, number = number })
		total += weight
	end
	add("Title")
	local chores = 0
	for _, id in string.split(stepList, ",") do
		if id ~= "" and id ~= "Title" and id ~= "Sofa" then
			chores += 1
			add(id, chores)
		end
	end
	add("Matchbox")
	add("PoojaLamp")
	add("Sofa")
	assert(#timeline > 0 and total > 0, "the TV film has no shots")
	local secondsPerWeight = cfg.Seconds / total
	local lastOfSet: { [string]: number } = {}
	for i, shot in timeline do
		if shot.spec then
			lastOfSet[shot.spec.set] = i
		end
	end

	-- THE GLASS: caption, title, channel mark, scanlines, grain, static ---------------------------

	local function label(z: number, props: { [string]: any }): TextLabel
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.BorderSizePixel = 0
		l.TextScaled = true
		l.Font = Enum.Font.SpecialElite
		l.TextColor3 = Color3.fromRGB(236, 236, 228)
		l.TextStrokeTransparency = 0.35
		l.Text = ""
		l.ZIndex = z
		for name, value in props do
			(l :: any)[name] = value
		end
		l.Parent = layer
		return l
	end
	local function panel(z: number, size: UDim2, position: UDim2, shade: number, transparency: number): Frame
		local frame = Instance.new("Frame")
		frame.Size = size
		frame.Position = position
		frame.BorderSizePixel = 0
		frame.BackgroundColor3 = grey(shade)
		frame.BackgroundTransparency = transparency
		frame.ZIndex = z
		frame.Parent = layer
		return frame
	end
	local story = Config.Story or {}
	local captionBar = panel(5, UDim2.fromScale(1, 0.17), UDim2.fromScale(0, 0.83), 0, 0.45)
	local caption = label(5, {
		Size = UDim2.fromScale(0.94, 0.125),
		Position = UDim2.fromScale(0.04, 0.852),
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	local mark = label(5, {
		Size = UDim2.fromScale(0.24, 0.085),
		Position = UDim2.fromScale(0.73, 0.045),
		Font = Enum.Font.GothamBlack,
		TextTransparency = 0.25,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = story.ChannelTag or "NIZHAL",
	})
	local live = label(5, {
		Size = UDim2.fromScale(0.3, 0.1),
		Position = UDim2.fromScale(0.105, 0.04),
		Font = Enum.Font.GothamBlack,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = setting("LiveText", "LIVE"),
		Visible = false,
	})
	local liveDot = panel(5, UDim2.fromScale(0.04, 0.052), UDim2.fromScale(0.045, 0.064), 0.93, 0)
	Instance.new("UICorner", liveDot).CornerRadius = UDim.new(1, 0)
	liveDot.Visible = false
	local titleTop = label(5, {
		Size = UDim2.fromScale(0.86, 0.11),
		Position = UDim2.fromScale(0.07, 0.2),
		Font = Enum.Font.GothamBlack,
		TextTransparency = 0.2,
		Text = string.upper(story.ChannelName or "Nizhal TV"),
		Visible = false,
	})
	local titleMain = label(5, {
		Size = UDim2.fromScale(0.9, 0.3),
		Position = UDim2.fromScale(0.05, 0.34),
		Text = string.upper(story.SerialName or "Pudhu Veedu"),
		Visible = false,
	})
	local titleSub = label(5, {
		Size = UDim2.fromScale(0.86, 0.1),
		Position = UDim2.fromScale(0.07, 0.68),
		TextTransparency = 0.15,
		Text = setting("TitleLine", "9:00 PM  ·  FLAT 404"),
		Visible = false,
	})
	for i = 0, cfg.Scanlines - 1 do
		panel(6, UDim2.fromScale(1, 0.36 / cfg.Scanlines), UDim2.fromScale(0, i / cfg.Scanlines), 0, 0.8)
	end
	local grain = Instance.new("ImageLabel")
	grain.Size = UDim2.fromScale(1.12, 1.12)
	grain.BackgroundTransparency = 1
	grain.Image = Config.Shaders.GrainImage
	grain.ImageTransparency = 1 - cfg.GrainOpacity
	grain.ScaleType = Enum.ScaleType.Tile
	grain.TileSize = UDim2.fromOffset(96, 96)
	grain.ZIndex = 7
	grain.Parent = layer
	local vignette = Instance.new("ImageLabel")
	vignette.Size = UDim2.fromScale(1, 1)
	vignette.BackgroundTransparency = 1
	vignette.Image = Config.Shaders.VignetteImage
	vignette.ImageTransparency = 1 - cfg.VignetteOpacity
	vignette.ZIndex = 8
	vignette.Parent = layer
	local roll = panel(9, UDim2.fromScale(1, 0.07), UDim2.fromScale(0, 0), 0, 0.9)
	-- static bursts at cuts: bright and dark bands across the picture
	local bands: { Frame } = {}
	for i = 1, 5 do
		bands[i] = panel(10, UDim2.fromScale(1, 0.1), UDim2.fromScale(0, 0), if i % 2 == 0 then 0 else 0.85, 0.3)
		bands[i].Visible = false
	end
	local dip = panel(11, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), 0, 1) -- calm cuts dip to black

	local captions = setting("Captions", {})
	local function captionOf(shot: Shot): string
		local text = captions[shot.id]
		if type(text) ~= "string" or text == "" then
			return ""
		end
		return if shot.number then string.format("%d  %s", shot.number, text) else text
	end

	-- HER AND THE PLAYERS (the live shot only) ----------------------------------------------------

	local her = makeHer()
	local doubles = Instance.new("Model")
	doubles.Name = "Players"
	local doublePairs: { Pair } = {}
	local doublesMade = false
	local function makeDoubles()
		doublesMade = true
		for _, player in Players:GetPlayers() do
			local character = player.Character
			if character then
				local copy, list = copyCharacter(character)
				if copy then
					copy.Parent = doubles
					for _, pair in list do
						table.insert(doublePairs, pair)
					end
				end
			end
		end
	end

	-- DRAWING ------------------------------------------------------------------------------------

	local current = 0
	local clonesPerFrame = setting("ClonesPerFrame", 24)
	local burst = setting("BurstSeconds", 0.14)
	local rng = Random.new(404)
	local LIVE_STAGES = { 0.26, 0.5, 0.74 } -- shares of the live shot: she is far behind, at the sofa, lifts her head

	local function cutTo(index: number)
		local shot = timeline[index]
		local spec = shot.spec
		for name, set in sets do
			local keep = spec ~= nil and spec.set == name
			if not keep and (lastOfSet[name] or 0) < index then
				set.model:Destroy()
				sets[name] = nil
			elseif not keep then
				set.model.Parent = nil
			end
		end
		for _, other in specs do
			if other.props then
				other.props.Parent = if other == spec then world else nil
			end
		end
		if spec then
			buildSet(spec, math.huge)
			sets[spec.set].model.Parent = world
			local frame = CFrame.lookAt(spec.cam, spec.look)
			-- the lamp is on the camera, a little up and to the right
			view.LightDirection = (frame.LookVector - frame.UpVector * 0.55 + frame.RightVector * 0.4).Unit
			camera.FieldOfView = spec.fov or cfg.FieldOfView
		end
		view.Visible = spec ~= nil
		local isTitle = shot.id == "Title"
		titleTop.Visible = isTitle
		titleMain.Visible = isTitle
		titleSub.Visible = isTitle
		mark.Visible = not isTitle
		local isLive = shot.id == "Sofa"
		live.Visible = isLive
		liveDot.Visible = isLive
		if isLive and not doublesMade then
			makeDoubles()
		end
		doubles.Parent = if isLive then world else nil
		current = index
	end

	return function(elapsed: number, calm: boolean)
		local t = math.clamp(elapsed / secondsPerWeight, 0, total - 1e-4)
		local index = #timeline
		for i, candidate in timeline do
			if t < candidate.start + candidate.weight then
				index = i
				break
			end
		end
		if index ~= current then
			cutTo(index)
		end
		local shot = timeline[index]
		local spec = shot.spec
		local id = shot.id
		local u = (t - shot.start) / shot.weight
		local shotSeconds = shot.weight * secondsPerWeight
		local sinceCut = u * shotSeconds
		-- get the next shot's parts ready a few at a time
		local nextShot = timeline[index + 1]
		if nextShot and nextShot.spec and nextShot.spec ~= spec then
			buildSet(nextShot.spec, clonesPerFrame)
		end

		-- the picture jumps at the cut into a shot and, live, each time she is somewhere new
		local stage = 0
		local nearest = sinceCut
		if id == "Sofa" then
			for i, share in LIVE_STAGES do
				if u >= share then
					stage = i
					nearest = math.min(nearest, (u - share) * shotSeconds)
				end
			end
		end
		local bursting = not calm and nearest < burst
		for _, band in bands do
			band.Visible = bursting
			if bursting then
				band.Size = UDim2.fromScale(1, rng:NextNumber(0.03, 0.16))
				band.Position = UDim2.fromScale(0, rng:NextNumber(0, 0.9))
				band.BackgroundTransparency = rng:NextNumber(0.15, 0.6)
			end
		end
		view.Position = if bursting then UDim2.fromScale(rng:NextNumber(-0.05, 0.05), rng:NextNumber(-0.02, 0.02)) else UDim2.fromScale(0, 0)
		dip.BackgroundTransparency = if calm then math.clamp(nearest / 0.4, 0, 1) else 1

		-- the caption types itself in
		local text = captionOf(shot)
		caption.Text = string.sub(text, 1, math.floor(math.clamp(sinceCut / 0.6, 0, 1) * #text + 0.5))
		captionBar.Visible = text ~= ""
		roll.Position = UDim2.fromScale(0, (elapsed / 4) % 1)
		roll.Visible = not calm
		grain.Position = if calm
			then UDim2.fromScale(-0.05, -0.05)
			else UDim2.fromScale(-0.055 + math.sin(elapsed * 43) * 0.031, -0.055 + math.cos(elapsed * 37) * 0.031)
		liveDot.BackgroundTransparency = if calm or elapsed % 1 < 0.6 then 0 else 1

		if not spec then
			-- the title card: the name flickers a little on the dark glass
			titleMain.TextTransparency = if calm then 0 else 0.12 * math.abs(math.sin(elapsed * 23))
			return
		end

		local wobble = if calm then 0 else 1
		local light = 1
		local from = spec.cam:Lerp(spec.look, (spec.push or setting("Push", 0.1)) * u)
		local look = spec.look

		-- the things that move by themselves in this shot
		if spec.act then
			light = spec.act(u, elapsed, calm, id) or 1
		end

		-- live: nobody behind the players, then she is far behind the sofa, then at it, then she
		-- lifts her head and reaches
		local herFrame: CFrame? = nil
		if id == "Sofa" and her and spec.herAt and spec.herFace and stage > 0 then
			local floor, face = spec.herAt, spec.herFace
			local frame = CFrame.lookAt(floor + UP * HOVER, V3(face.X, floor.Y + HOVER, face.Z))
			local breathe = math.sin(elapsed * 1.4) * 0.02
			local turns: { [string]: CFrame } = {
				Chest = CFrame.Angles(breathe, 0, 0),
				Head = CFrame.Angles(math.rad(-22), 0, 0),
			}
			if stage == 1 then
				frame = frame - frame.LookVector * setting("SofaFarStuds", 9) -- away from the TV
			elseif stage == 3 then
				local rise = smooth((u - LIVE_STAGES[3]) / 0.2)
				turns.Head = CFrame.Angles(math.rad(-9 + 24 * rise), 0, math.rad(16 * rise))
				turns.UpperArm_R = CFrame.Angles(math.rad(62 * rise), 0, 0)
				turns.UpperArm_L = CFrame.Angles(math.rad(48 * rise), 0, 0)
				turns.Chest = CFrame.Angles(math.rad(-10 * rise) + breathe, 0, 0)
				-- the camera closes in on her
				local zoom = smooth((u - LIVE_STAGES[3]) / (1 - LIVE_STAGES[3]))
				camera.FieldOfView = (spec.fov or cfg.FieldOfView) - setting("SofaZoomDegrees", 20) * zoom
				look = look:Lerp(frame.Position + UP * 5.6, zoom)
			end
			herFrame = frame
			her.model:PivotTo(frame)
			her.pose(turns)
		end
		if her then
			her.model.Parent = if herFrame then world else nil
		end
		if id == "Sofa" then
			if stage < 3 then
				camera.FieldOfView = spec.fov or cfg.FieldOfView
			end
			for _, pair in doublePairs do
				if pair.real.Parent then
					pair.copy.CFrame = pair.real.CFrame
				end
			end
		end

		local sway = V3(math.sin(elapsed * 3.6) * 0.04, math.sin(elapsed * 2.7) * 0.03, 0) * wobble
		camera.CFrame = CFrame.lookAt(from + sway, look) * CFrame.Angles(0, 0, math.sin(elapsed * 2.2) * cfg.Roll * wobble)
		local flick = 1 - cfg.Flicker * wobble * (0.5 + 0.5 * math.sin(elapsed * 15))
		if inColour then
			-- a cool shadow, a warm lamp, and the old tube's faint green over it all
			local tint = setting("Tint", Color3.fromRGB(228, 244, 232))
			local ambient = setting("AmbientColour", Color3.fromRGB(92, 102, 122))
			local sun = setting("SunColour", Color3.fromRGB(255, 236, 208))
			view.ImageColor3 = Color3.new(tint.R * flick, tint.G * flick, tint.B * flick)
			view.Ambient = Color3.new(math.min(ambient.R * light, 1), math.min(ambient.G * light, 1), math.min(ambient.B * light, 1))
			view.LightColor = Color3.new(math.min(sun.R * light, 1), math.min(sun.G * light, 1), math.min(sun.B * light, 1))
		else
			view.ImageColor3 = grey(flick)
			view.Ambient = grey(setting("Ambient", 0.42) * light)
			view.LightColor = grey(setting("Sun", 0.95) * light)
		end
	end
end

return TVFilm
