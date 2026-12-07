-- Client-only bathroom and bedroom mirrors. A small, reflected copy of the nearby flat
-- sits behind each glass in a ViewportFrame. Meshes are treated as left/right symmetric
-- and the picture looks best from roughly in front of the glass.
-- Studio: start in Game mode, approach both mirrors, and turn away and back. In a
-- two-client test, check your own avatar, a teammate, a swinging door and a manifest
-- ghost. Walk away from both mirrors for ReleaseSeconds, then return to check rebuilds.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Mirrors = {}

type Entry = { Model: string, Glass: string, CornerRadius: number? }
local DEFAULT_ENTRIES: { Entry } = {
	{ Model = "DressingTable", Glass = "DressingTable_Mirror", CornerRadius = 0.24 },
	{ Model = "SoapShelf", Glass = "SoapShelf_Mirror", CornerRadius = 0 },
}
local SOURCE_FOLDERS = { Structure = true, Decor = true, Dressing = true, Doors = true, Lights = true }
local RENDER_STEP = "Flat404Mirrors"
local HIDDEN_TRANSPARENCY = 0.9
local PANEL_THICKNESS = 0.01
local FULL_SIZE = UDim2.fromScale(1, 1)

local range = (Config.Mirrors or {}).Range or 26
local activeDistance = (Config.Mirrors or {}).ActiveDistance or 16
local releaseSeconds = (Config.Mirrors or {}).ReleaseSeconds or 20
local partsPerUpdate = math.max(1, math.floor((Config.Mirrors or {}).PartsPerUpdate or 8))
local maxParts = math.max(0, math.floor(if UserInputService.TouchEnabled
	then (Config.Mirrors or {}).TouchMaxParts or 110
	else (Config.Mirrors or {}).MaxParts or 180))
local updatePeriod = 1 / math.max(1, (Config.Mirrors or {}).UpdatesPerSecond or 30)
local discoveryPeriod = (Config.Mirrors or {}).DiscoverySeconds or 1
local sourceWait = (Config.Mirrors or {}).SourceWaitSeconds or 5

type PartPair = { source: BasePart, copy: BasePart, pose: CFrame? }
type BonePair = { source: Bone, copy: Bone }
type Actor = {
	copy: Model,
	parts: { PartPair },
	bones: { BonePair },
	connections: { RBXScriptConnection },
	dirty: boolean,
}
type Candidate = { source: BasePart, score: number, door: boolean }
type Scene = {
	copies: { [BasePart]: BasePart },
	doors: { [BasePart]: PartPair },
	actors: { [Model]: Actor },
	pending: { Candidate },
	cursor: number,
	dirty: boolean,
	ready: boolean,
}
type Mirror = {
	glass: BasePart,
	panel: Part,
	view: ViewportFrame,
	camera: Camera,
	world: WorldModel,
	plane: CFrame,
	corners: { Vector3 },
	height: number,
	lastNear: number,
	scene: Scene?,
}
type Slot = { entry: Entry, mirror: Mirror?, warned: boolean }

-- A model in the workspace with this tag is drawn in the mirrors like a player (its parts' own
-- Transparency, whatever LocalTransparencyModifier hides them in the room). Scares.luau uses it for
-- the mirror scare: she stands behind you in the glass, and when you turn round nobody is there.
local MIRROR_ONLY_TAG = "MirrorOnly"
local liveSlots: { Slot } = {}

local function rounded(gui: GuiObject, radius: number)
	if radius > 0 then
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(radius, 0)
		corner.Parent = gui
	end
end

local function fill(parent: Instance, name: string, colour: Color3, transparency: number, z: number, radius: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = FULL_SIZE
	frame.BorderSizePixel = 0
	frame.BackgroundColor3 = colour
	frame.BackgroundTransparency = transparency
	frame.ZIndex = z
	rounded(frame, radius)
	frame.Parent = parent
	return frame
end

local function makeMirror(prop: Model, glass: BasePart, entry: Entry): Mirror
	local size, frame = glass.Size, glass.CFrame
	local normal, up, width, height, depth
	if size.X <= size.Y and size.X <= size.Z then
		normal, up, width, height, depth = frame.RightVector, frame.UpVector, size.Z, size.Y, size.X
	elseif size.Y <= size.Z then
		normal, up, width, height, depth = frame.UpVector, frame.LookVector, size.X, size.Z, size.Y
	else
		normal, up, width, height, depth = frame.LookVector, frame.UpVector, size.X, size.Y, size.Z
	end
	local pivot = prop:GetPivot()
	if normal:Dot(pivot.LookVector) < 0 then
		normal = -normal
	end
	if up:Dot(pivot.UpVector) < 0 then
		up = -up
	end
	local centre = frame.Position + normal * (depth / 2)
	local plane = CFrame.lookAt(centre, centre + normal, up)
	local rightOffset, upOffset = plane.RightVector * (width / 2), plane.UpVector * (height / 2)

	local panel = Instance.new("Part")
	panel.Name = entry.Model .. "Reflection"
	panel.Size = Vector3.new(width, height, PANEL_THICKNESS)
	panel.CFrame = plane * CFrame.new(0, 0, PANEL_THICKNESS / 2 - ((Config.Mirrors or {}).GlassOffset or 0.02))
	panel.Anchored = true
	panel.Transparency = 1
	panel.CanCollide = false
	panel.CanQuery = false -- The scare's sight check can still hit the original glass.
	panel.CanTouch = false
	panel.CastShadow = false

	local surface = Instance.new("SurfaceGui")
	surface.Face = Enum.NormalId.Front
	surface.Active = false
	surface.AlwaysOnTop = false
	surface.LightInfluence = 0
	surface.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	surface.PixelsPerStud = if UserInputService.TouchEnabled
		then (Config.Mirrors or {}).TouchPixelsPerStud or 56
		else (Config.Mirrors or {}).PixelsPerStud or 84
	-- Off until there is a reflection to show: from far away, from behind or while the copy is
	-- still being made, the player sees the prop's own glass, not a black panel.
	surface.Enabled = false
	-- In PlayerGui with the panel as Adornee: a ViewportFrame in a SurfaceGui that is parented to a
	-- part in Workspace is not drawn at all (seen in Studio, 2026-12-06: labels showed, it did not).
	surface.Name = entry.Model .. "Reflection"
	surface.ResetOnSpawn = false
	surface.Adornee = panel
	surface.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local radius = math.clamp(entry.CornerRadius or 0, 0, 0.5)
	local backing = Color3.fromRGB(15, 17, 21)
	fill(surface, "DarkGlass", backing, 0, 1, radius)
	local view = Instance.new("ViewportFrame")
	view.Name = "Reflection"
	view.Size = FULL_SIZE
	view.BackgroundTransparency = 1
	view.Visible = false
	view.ZIndex = 2
	view.Ambient = (Config.Mirrors or {}).Ambient or Color3.fromRGB(118, 123, 135)
	view.LightColor = (Config.Mirrors or {}).LightColor or Color3.fromRGB(94, 101, 116)
	view.LightDirection = (-normal - up).Unit
	rounded(view, radius)
	view.Parent = surface

	-- UICorner rounds only its own object, so every layer gets the same radius.
	local black = Color3.new()
	fill(surface, "Tint", (Config.Mirrors or {}).Tint or black,
		math.clamp((Config.Mirrors or {}).TintTransparency or 0.35, 0, 1), 3, radius)
	local edge = math.clamp((Config.Mirrors or {}).VignetteTransparency or 0.84, 0, 1)
	for _, angle in { 0, 90 } do
		local shade = fill(surface, "EdgeShade", black, 0, 4, radius)
		local gradient = Instance.new("UIGradient")
		gradient.Rotation = angle
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, edge),
			NumberSequenceKeypoint.new(0.25, 1),
			NumberSequenceKeypoint.new(0.75, 1),
			NumberSequenceKeypoint.new(1, edge),
		})
		gradient.Parent = shade
	end

	local camera = Instance.new("Camera")
	camera.FieldOfViewMode = Enum.FieldOfViewMode.Vertical
	camera.Parent = view
	view.CurrentCamera = camera
	local world = Instance.new("WorldModel")
	world.Parent = view
	panel.Parent = workspace
	return {
		glass = glass, panel = panel, view = view, world = world, camera = camera, plane = plane,
		height = height, lastNear = 0,
		corners = {
			centre + rightOffset + upOffset, centre - rightOffset + upOffset,
			centre + rightOffset - upOffset, centre - rightOffset - upOffset,
		},
	}
end

local function reflectVector(vector: Vector3, normal: Vector3): Vector3
	return vector - 2 * vector:Dot(normal) * normal
end

local function reflectFrame(frame: CFrame, plane: CFrame): CFrame
	local centre, normal = plane.Position, plane.LookVector
	local position = centre + reflectVector(frame.Position - centre, normal)
	-- Negating the reflected right vector gives Roblox a right-handed frame.
	return CFrame.fromMatrix(position, -reflectVector(frame.RightVector, normal), reflectVector(frame.UpVector, normal))
end

local function moveCopy(pair: PartPair, plane: CFrame)
	local pose = pair.source.CFrame
	if pair.pose ~= pose then
		pair.copy.CFrame = reflectFrame(pose, plane)
		pair.pose = pose
	end
end

local function stripTags(instance: Instance)
	for _, tag in instance:GetTags() do
		instance:RemoveTag(tag)
	end
end

local function preparePart(part: BasePart)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.LocalTransparencyModifier = 0
end

local function isSurface(instance: Instance): boolean
	return instance:IsA("DataModelMesh") or instance:IsA("Decal") or instance:IsA("SurfaceAppearance")
end

local function copyMapPart(source: BasePart, plane: CFrame): BasePart?
	local copy = source:Clone()
	if not copy then
		return nil
	end
	for _, child in copy:GetChildren() do
		if not isSurface(child) then
			child:Destroy()
		else
			child:ClearAllChildren()
			stripTags(child)
			if child:IsA("Decal") then
				child.LocalTransparencyModifier = 0
			end
		end
	end
	stripTags(copy)
	preparePart(copy)
	copy.CFrame = reflectFrame(source.CFrame, plane)
	return copy
end

local function isAppearance(instance: Instance): boolean
	return instance:IsA("BasePart") or instance:IsA("Accessory") or instance:IsA("Humanoid")
		or instance:IsA("Clothing") or instance:IsA("ShirtGraphic") or instance:IsA("BodyColors")
		or instance:IsA("CharacterMesh") or instance:IsA("BaseWrap") or instance:IsA("Attachment")
		or instance:IsA("FaceControls") or isSurface(instance)
end

local function prepareActor(source: Instance, copy: Instance, actor: Actor)
	stripTags(copy)
	if source:IsA("BasePart") and copy:IsA("BasePart") then
		preparePart(copy)
		table.insert(actor.parts, { source = source, copy = copy })
	elseif source:IsA("Bone") and copy:IsA("Bone") then
		table.insert(actor.bones, { source = source, copy = copy })
	elseif copy:IsA("Decal") then
		-- First person can hide the face decal as well as the head.
		copy.LocalTransparencyModifier = 0
	elseif copy:IsA("Humanoid") then
		copy.RequiresNeck = false
		copy.BreakJointsOnDeath = false
		copy.EvaluateStateMachine = false
		copy.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		copy.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	end

	local originals = source:GetChildren()
	local used: { [Instance]: boolean } = {}
	for _, child in copy:GetChildren() do
		if isAppearance(child) or child:IsA("Model") or child:IsA("Folder") then
			-- Pair within each parent so repeated accessory/Handle names do not overwrite each other.
			local matched = false
			for _, original in originals do
				if original.Archivable and not used[original] and original.ClassName == child.ClassName
					and original.Name == child.Name then
					used[original] = true
					matched = true
					prepareActor(original, child, actor)
					break
				end
			end
			if matched then
				continue
			end
		end
		child:Destroy()
	end
end

local function copyActor(source: Model): Actor?
	local wasArchivable = source.Archivable
	source.Archivable = true
	local ok, copy = pcall(function()
		return source:Clone()
	end)
	source.Archivable = wasArchivable
	if not ok or not copy then
		return nil
	end
	local actor: Actor = { copy = copy, parts = {}, bones = {}, connections = {}, dirty = false }
	prepareActor(source, copy, actor)
	local function appearanceChanged(instance: Instance)
		if isAppearance(instance) then
			actor.dirty = true
		end
	end
	table.insert(actor.connections, source.DescendantAdded:Connect(appearanceChanged))
	table.insert(actor.connections, source.DescendantRemoving:Connect(appearanceChanged))
	return actor
end

local function removeActor(scene: Scene, source: Model)
	local actor = scene.actors[source]
	if actor then
		for _, connection in actor.connections do
			connection:Disconnect()
		end
		actor.copy:Destroy()
		scene.actors[source] = nil
	end
end

local function updateActor(mirror: Mirror, scene: Scene, source: Model, position: Vector3, ghost: boolean)
	local actor = scene.actors[source]
	if (position - mirror.plane.Position).Magnitude > range then
		if actor and actor.copy.Parent then
			actor.copy.Parent = nil
		end
		return
	end
	if actor and actor.dirty then
		removeActor(scene, source)
		actor = nil
	end
	if not actor then
		actor = copyActor(source)
		if not actor then
			return
		end
		scene.actors[source] = actor
	end
	local visible = false
	local centre, normal = mirror.plane.Position, mirror.plane.LookVector
	for _, pair in actor.parts do
		local part, copy = pair.source, pair.copy
		local transparency = 1
		if part:IsDescendantOf(source) and (part.Position - centre):Dot(normal) > 0 then
			transparency = part.Transparency
			if ghost then
				-- Effects can hide Valli locally even when her replicated parts are opaque.
				transparency = 1 - (1 - transparency) * (1 - part.LocalTransparencyModifier)
			end
			if transparency < 1 then
				visible = true
				moveCopy(pair, mirror.plane)
			end
		end
		if copy.Transparency ~= transparency then
			copy.Transparency = transparency
		end
	end
	if visible then
		for _, pair in actor.bones do
			if pair.source:IsDescendantOf(source) then
				pair.copy.Transform = pair.source.Transform
			end
		end
	end
	local parent = if visible then mirror.world else nil
	if actor.copy.Parent ~= parent then
		actor.copy.Parent = parent
	end
end

local function distanceInFront(part: BasePart, plane: CFrame, margin: number): number?
	local frame, half = part.CFrame, part.Size / 2
	local normal = plane.LookVector
	local projectedHalf = math.abs(frame.RightVector:Dot(normal)) * half.X
		+ math.abs(frame.UpVector:Dot(normal)) * half.Y + math.abs(frame.LookVector:Dot(normal)) * half.Z
	if (frame.Position - plane.Position):Dot(normal) + projectedHalf + margin <= 0 then
		return nil
	end
	-- Use the distance to the box so long floors and walls can be kept even with faraway centres.
	local offset = frame:PointToObjectSpace(plane.Position)
	local distance = Vector3.new(
		math.max(0, math.abs(offset.X) - half.X),
		math.max(0, math.abs(offset.Y) - half.Y),
		math.max(0, math.abs(offset.Z) - half.Z)
	).Magnitude
	return if distance <= range + margin then distance else nil
end

local function doorTravel(part: BasePart, folder: Instance): number
	local top: Instance = part
	while top.Parent and top.Parent ~= folder do
		top = top.Parent
	end
	return if top:IsA("BasePart") then top.Size.X + top.Size.Z else 0
end

local function planScene(map: Instance, mirror: Mirror, scene: Scene)
	local candidates: { Candidate } = {}
	for name in SOURCE_FOLDERS do
		local folder = map:FindFirstChild(name)
		if not folder then
			continue
		end
		local door = name == "Doors"
		for _, part in folder:GetDescendants() do
			-- Not the mirror's own prop: its meshes are one piece per colour, so the frame and the
			-- back board behind the glass cannot be left out alone, and mirrored they would stand in
			-- front of the glass and fill the whole picture (they did).
			if part:IsA("BasePart") and part ~= mirror.glass and part.Archivable and part.Transparency < HIDDEN_TRANSPARENCY
				and not (mirror.glass.Parent and part:IsDescendantOf(mirror.glass.Parent))
			then
				-- Include the hinge's travel so a door can swing into the reflection after loading.
				local distance = distanceInFront(part, mirror.plane, if door then doorTravel(part, folder) else 0)
				if distance then
					local size = part.Size
					local area = size.X * size.Y + size.Y * size.Z + size.X * size.Z
					table.insert(candidates, { source = part, score = area / (1 + distance * distance), door = door })
				end
			end
		end
	end
	table.sort(candidates, function(a, b)
		return a.score > b.score
	end)
	local keep: { [BasePart]: boolean } = {}
	local pending: { Candidate } = {}
	for index = 1, math.min(maxParts, #candidates) do
		local candidate = candidates[index]
		keep[candidate.source] = true
		if not scene.copies[candidate.source] then
			table.insert(pending, candidate)
		end
	end
	for source, copy in scene.copies do
		if not keep[source] then
			copy:Destroy()
			scene.copies[source] = nil
			scene.doors[source] = nil
		end
	end
	scene.pending, scene.cursor, scene.dirty = pending, 1, false
end

local function buildBatch(map: Instance, mirror: Mirror, scene: Scene)
	if scene.dirty then
		planScene(map, mirror, scene)
	elseif #scene.pending == 0 then
		return
	end
	local last = math.min(#scene.pending, scene.cursor + partsPerUpdate - 1)
	for index = scene.cursor, last do
		local candidate = scene.pending[index]
		local source = candidate.source
		if source.Archivable and source:IsDescendantOf(map) and source.Transparency < HIDDEN_TRANSPARENCY then
			local copy = copyMapPart(source, mirror.plane)
			if copy then
				if candidate.door then
					scene.doors[source] = { source = source, copy = copy, pose = source.CFrame }
				end
				scene.copies[source] = copy
				copy.Parent = mirror.world
			end
		end
	end
	scene.cursor = last + 1
	if last == #scene.pending then
		table.clear(scene.pending)
		scene.ready = true
	end
end

local function updateDoors(mirror: Mirror, scene: Scene, map: Instance)
	for source, pair in scene.doors do
		local transparency = 1
		if source:IsDescendantOf(map) and distanceInFront(source, mirror.plane, 0) then
			transparency = source.Transparency
			if transparency < 1 then
				moveCopy(pair, mirror.plane)
			end
		end
		if pair.copy.Transparency ~= transparency then
			pair.copy.Transparency = transparency
		end
	end
end

local function release(mirror: Mirror)
	local scene = mirror.scene
	if scene then
		for source in scene.actors do
			removeActor(scene, source)
		end
		mirror.world:ClearAllChildren()
		mirror.scene = nil
	end
end

local function onScreen(camera: Camera, mirror: Mirror): boolean
	local centre, centreOnScreen = camera:WorldToViewportPoint(mirror.plane.Position)
	if centreOnScreen and centre.Z > 0 then
		return true
	end
	local left, right, top, bottom = math.huge, -math.huge, math.huge, -math.huge
	for _, corner in mirror.corners do
		local point, visible = camera:WorldToViewportPoint(corner)
		if visible and point.Z > 0 then
			return true
		end
		if point.Z > 0 then
			left, right = math.min(left, point.X), math.max(right, point.X)
			top, bottom = math.min(top, point.Y), math.max(bottom, point.Y)
		end
	end
	-- The rectangle can cross the screen even if none of its corners are inside it.
	local size = camera.ViewportSize
	return left < size.X and right > 0 and top < size.Y and bottom > 0
end

local function characterRoot(character: Model): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") and character:IsDescendantOf(workspace) then root else nil
end

local function anyPlayerNear(characters: { [Player]: Model }, centre: Vector3): boolean
	for _, character in characters do
		local root = characterRoot(character)
		if root and (root.Position - centre).Magnitude <= activeDistance then
			return true
		end
	end
	return false
end

local function updateMirror(map: Instance, mirror: Mirror, camera: Camera?, now: number, characters: { [Player]: Model })
	local offset = camera and camera.CFrame.Position - mirror.plane.Position
	local distance = if offset then offset.Magnitude else math.huge
	local nearby = distance <= activeDistance
	local scene = mirror.scene
	if nearby or (scene and anyPlayerNear(characters, mirror.plane.Position)) then
		mirror.lastNear = now
	end
	if not (camera and offset and nearby and offset:Dot(mirror.plane.LookVector) > 0 and onScreen(camera, mirror)) then
		if mirror.view.Visible then
			mirror.view.Visible = false
			local surface = mirror.view.Parent
			if surface and surface:IsA("SurfaceGui") then
				surface.Enabled = false
			end
		end
		if scene and now - mirror.lastNear >= releaseSeconds then
			release(mirror)
		end
		return
	end

	if not scene then
		scene = { copies = {}, doors = {}, actors = {}, pending = {}, cursor = 1, dirty = true, ready = false }
		mirror.scene = scene
	end
	buildBatch(map, mirror, scene)
	updateDoors(mirror, scene, map)
	for _, character in characters do
		local root = characterRoot(character)
		if root then
			updateActor(mirror, scene, character, root.Position, false)
		else
			removeActor(scene, character)
		end
	end
	for _, ghost in CollectionService:GetTagged("Ghost") do
		if ghost:IsA("Model") and ghost:IsDescendantOf(workspace) then
			updateActor(mirror, scene, ghost, ghost:GetPivot().Position, true)
		end
	end
	for _, apparition in CollectionService:GetTagged(MIRROR_ONLY_TAG) do
		if apparition:IsA("Model") and apparition:IsDescendantOf(workspace) then
			updateActor(mirror, scene, apparition, apparition:GetPivot().Position, false)
		end
	end

	-- Roblox has no off-axis projection. A centred camera with a matching vertical
	-- field of view approximates it and looks best from roughly in front of the glass.
	local plane = mirror.plane
	mirror.camera.CFrame = CFrame.lookAt(camera.CFrame.Position, plane.Position, plane.UpVector)
	mirror.camera.FieldOfView = math.clamp(math.deg(2 * math.atan(mirror.height / (2 * distance))), 5, 110)
	if mirror.view.Visible ~= scene.ready then
		mirror.view.Visible = scene.ready
		local surface = mirror.view.Parent
		if surface and surface:IsA("SurfaceGui") then
			surface.Enabled = scene.ready
		end
	end
end

local started = false

-- The tag for a model that only the mirrors show (see MIRROR_ONLY_TAG).
Mirrors.OnlyTag = MIRROR_ONLY_TAG

-- For the mirror scare: if this glass is a working mirror that is drawing a reflection right now,
-- its plane (at the glass, LookVector = out of the glass into the room); else nil.
function Mirrors.planeOf(glass: BasePart): CFrame?
	for _, slot in liveSlots do
		local mirror = slot.mirror
		if mirror and mirror.glass == glass and mirror.view.Visible then
			return mirror.plane
		end
	end
	return nil
end

function Mirrors.init()
	if started or (Config.Mirrors or {}).Enabled == false then
		return
	end
	started = true
	local map = workspace:WaitForChild("Map", sourceWait)
	local entries: { Entry } = (Config.Mirrors or {}).Entries or DEFAULT_ENTRIES
	local slots: { Slot } = {}
	for _, entry in entries do
		if not map then
			warn(("Mirrors: missing Map.Dressing.%s.%s"):format(entry.Model, entry.Glass))
		else
			table.insert(slots, { entry = entry, warned = false })
		end
	end
	if not map or #slots == 0 then
		started = false
		return
	end
	liveSlots = slots
	local rootMap = map
	local localPlayer = Players.LocalPlayer
	local characters: { [Player]: Model } = {}
	local playerConnections: { [Player]: { RBXScriptConnection } } = {}
	local connections: { RBXScriptConnection } = {}
	local running = true

	local function dropMirror(slot: Slot)
		local mirror = slot.mirror
		if mirror then
			release(mirror)
			local surface = mirror.view.Parent
			if surface then
				surface:Destroy() -- it lives in PlayerGui, not under the panel
			end
			mirror.panel:Destroy()
			slot.mirror = nil
		end
	end

	local function dropActor(character: Model)
		for _, slot in slots do
			local scene = slot.mirror and slot.mirror.scene
			if scene then
				removeActor(scene, character)
			end
		end
	end

	local function addPlayer(player: Player)
		if playerConnections[player] then
			return
		end
		playerConnections[player] = {
			player.CharacterAdded:Connect(function(character)
				if characters[player] then
					dropActor(characters[player])
				end
				characters[player] = character
			end),
			player.CharacterRemoving:Connect(function(character)
				if characters[player] == character then
					characters[player] = nil
				end
				dropActor(character)
			end),
		}
		characters[player] = player.Character
	end

	local function dropPlayer(player: Player)
		local owned = playerConnections[player]
		if owned then
			for _, connection in owned do
				connection:Disconnect()
			end
			playerConnections[player] = nil
		end
		local character = characters[player]
		if character then
			characters[player] = nil
			dropActor(character)
		end
	end

	local function stop()
		if not running then
			return
		end
		running = false
		RunService:UnbindFromRenderStep(RENDER_STEP)
		for _, connection in connections do
			connection:Disconnect()
		end
		for player in playerConnections do
			dropPlayer(player)
		end
		for _, slot in slots do
			dropMirror(slot)
		end
		started = false
	end

	local function mapChanged(instance: Instance, removing: boolean)
		if not instance:IsA("BasePart") then
			return
		end
		local top: Instance? = instance
		while top and top.Parent ~= rootMap do
			top = top.Parent
		end
		local relevant = top and SOURCE_FOLDERS[top.Name]
		for _, slot in slots do
			local mirror = slot.mirror
			if not mirror then
				continue
			end
			if removing and mirror.glass == instance then
				dropMirror(slot)
				continue
			end
			local scene = mirror.scene
			if scene then
				local copy = scene.copies[instance]
				if copy or relevant then
					scene.dirty = true
				end
				if removing and copy then
					copy:Destroy()
					scene.copies[instance] = nil
					scene.doors[instance] = nil
				end
			end
		end
	end

	table.insert(connections, Players.PlayerAdded:Connect(addPlayer))
	table.insert(connections, Players.PlayerRemoving:Connect(function(player)
		if player == localPlayer then
			stop()
		else
			dropPlayer(player)
		end
	end))
	table.insert(connections, rootMap.Destroying:Connect(stop))
	table.insert(connections, rootMap.AncestryChanged:Connect(function()
		if rootMap.Parent ~= workspace then
			stop()
		end
	end))
	table.insert(connections, rootMap.DescendantAdded:Connect(function(instance)
		mapChanged(instance, false)
	end))
	table.insert(connections, rootMap.DescendantRemoving:Connect(function(instance)
		mapChanged(instance, true)
	end))
	table.insert(connections, CollectionService:GetInstanceRemovedSignal("Ghost"):Connect(function(instance)
		if instance:IsA("Model") then
			dropActor(instance)
		end
	end))
	table.insert(connections, CollectionService:GetInstanceRemovedSignal(MIRROR_ONLY_TAG):Connect(function(instance)
		if instance:IsA("Model") then
			dropActor(instance)
		end
	end))
	for _, player in Players:GetPlayers() do
		addPlayer(player)
	end

	local warnAt = os.clock() + sourceWait
	local nextDiscovery, nextUpdate = 0, 0
	RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Last.Value, function()
		local now = os.clock()
		if now < nextUpdate then
			return
		end
		nextUpdate = now + updatePeriod
		local discover = now >= nextDiscovery
		if discover then
			nextDiscovery = now + discoveryPeriod
		end
		for _, slot in slots do
			local mirror = slot.mirror
			if mirror and (not mirror.glass:IsDescendantOf(rootMap) or not mirror.panel.Parent) then
				dropMirror(slot)
				mirror = nil
			end
			if discover and not mirror then
				local dressing = rootMap:FindFirstChild("Dressing")
				local entry = slot.entry
				local prop = dressing and dressing:FindFirstChild(entry.Model)
				local glass = prop and prop:FindFirstChild(entry.Glass, true)
				if prop and prop:IsA("Model") and glass and glass:IsA("BasePart") then
					mirror = makeMirror(prop, glass, entry)
					slot.mirror = mirror
				elseif not slot.warned and now >= warnAt then
					warn(("Mirrors: missing Map.Dressing.%s.%s"):format(entry.Model, entry.Glass))
					slot.warned = true
				end
			end
			if mirror then
				updateMirror(rootMap, mirror, workspace.CurrentCamera, now, characters)
			end
		end
	end)
end

return Mirrors
