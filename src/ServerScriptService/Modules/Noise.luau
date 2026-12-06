-- Noise: anything loud (running, doors, the lamp, a routine going wrong) calls Noise.emit(pos, radius).
-- The ghost asks Noise.heardBy() from her think (every 0.2 s) whether she heard something.
--
-- Walls muffle sound. Every wall between the noise and the listener cuts the noise's radius by
-- Config.Noise.WallFactor (0.45: through one wall she hears it out to 45 % of its radius, through
-- two out to 20 %), and behind more than Config.Noise.MaxWalls walls (3) she does not hear it at all.
--
-- Walls are counted with a ray from the noise to the listener, both ends at ear height (y = 4.5):
-- every floor is at y = 0, doorways are 8 tall and the arch springs at 7.5, so the ray never meets
-- a floor or a ceiling and passes through every doorway. Not a round 4: the hall window's sill is
-- exactly y = 4 (the wall under it, the stone sill and the frame all end there), and a ray lying in
-- a part's top or bottom face may or may not hit it. No part of the flat starts or ends at 4.5, so
-- the ray meets a window's glass or the wall under a higher sill, and goes between a jaali's rails.
-- It only sees Map.Structure and Map.Doors: furniture, props (Map.Dressing), players and the ghost
-- never block sound. The ray is cast again from just past each hit. Every inside wall is two half-thickness
-- slabs (tools/flatmap.py), so a hit less than 1.5 studs along the ray from the last wall hit is
-- the same wall, and so is a hit touching the last wall part (a ray that crosses a wall at a slant
-- runs on into its next piece or its door).
-- Sound goes through: a door turned more than 20 degrees from shut; the shut door that made the
-- noise (its own creak or slam); the trim round doorways, the arch and the jaalis; the pooja
-- room's jaali lattices and the window grilles; and Map.Structure parts nobody can see.
--
-- Cheap on purpose: a noise outside its raw radius casts nothing, and the ray stops as soon as it
-- has met more walls than that distance allows, so a noise in the same room costs one cast and a
-- ray that meets only walls never more than MaxWalls + 1. Noise.wallsBetween(a, b) is for tests.

local Players = game:GetService("Players")

local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))

local Noise = {}

type NoiseEvent = { pos: Vector3, radius: number, t: number }
local events: { NoiseEvent } = {}

function Noise.emit(pos: Vector3, radius: number)
	table.insert(events, { pos = pos, radius = radius, t = os.clock() })
	if #events > 40 then
		table.remove(events, 1)
	end
end

-- WALLS ----------------------------------------------------------------------

-- Height of both ends of the wall ray (see the header: at 4 it would lie exactly on the hall
-- window's sill, so whether that window muffled anything would be down to float rounding)
local EAR_Y = 4.5
-- A wall hit less than this further along the ray than the last one is the same wall (its second
-- slab, half a stud on), and after a new wall the next cast starts this far on
local SAME_WALL_GAP = 1.5
-- A wall hit this close to the last wall part hit, measured from that part's box, is the same wall
-- too: the ray crossed it at a slant and met its next piece or its door. (Smaller than the gap
-- above, so a ray that cuts a room's corner still meets two walls.)
local WALL_TOUCH = 0.6
-- How far past a part the next cast starts, so it does not find the same face again
local STEP = 0.05
-- Casts allowed on top of one per wall, for hits that are not a new wall (an open door, a jaali bar,
-- more of a wall crossed at a slant). When they run out, the rest of the way counts as clear.
local EXTRA_CASTS = 4
-- A door turned further than this from shut leaves its doorway open to sound
local DOOR_OPEN_RADIANS = math.rad(20)
-- How near the arc that a door's middle swings along a noise must be to be that door's own noise
local DOOR_OWN_TOLERANCE = 0.25
-- Map.Structure parts that sound goes through (names from tools/flatmap.py). The trim that lines or
-- frames a doorway, the arch or a jaali: a ray that nicks it at a slant still went through the
-- opening, and a ray through the wall beside it meets the wall itself next. The jaali lattices and
-- the window grilles. (A window's frame is not here: its middle bar stands in the glass.)
local SOUND_THROUGH: { [string]: boolean } = {
	Architrave = true,
	DoorFrame = true,
	ArchPillar = true,
	JaaliFrame = true,
	JaaliBar = true,
	JaaliRail = true,
	JaaliBoss = true,
	Grille = true,
}

-- Map.Structure and Map.Doors and the ray filter for them. Found on first use, and found again when
-- the map is rebuilt between nights (the old folders are no longer in the workspace).
local structureFolder: Instance? = nil
local doorsFolder: Instance? = nil
local rayParams: RaycastParams? = nil

local function getRayParams(): RaycastParams?
	local structure, doors, params = structureFolder, doorsFolder, rayParams
	if
		params
		and structure
		and structure:IsDescendantOf(workspace)
		and (doors == nil or doors:IsDescendantOf(workspace))
	then
		return params
	end
	structureFolder, doorsFolder, rayParams = nil, nil, nil
	local map = workspace:FindFirstChild("Map")
	local newStructure = map and map:FindFirstChild("Structure")
	if not map or not newStructure then
		return nil -- no map yet: nothing muffles any sound
	end
	local newDoors = map:FindFirstChild("Doors")
	local newParams = RaycastParams.new()
	newParams.FilterType = Enum.RaycastFilterType.Include
	newParams.FilterDescendantsInstances = if newDoors then { newStructure, newDoors } else { newStructure }
	newParams.IgnoreWater = true
	structureFolder, doorsFolder, rayParams = newStructure, newDoors, newParams
	return newParams
end

-- How far the ray goes along one axis of a box (local start o, direction d, half size h) before it
-- leaves through that axis' faces.
local function axisExit(o: number, d: number, h: number): number
	if d > 1e-6 then
		return (h - o) / d
	elseif d < -1e-6 then
		return (-h - o) / d
	end
	return math.huge -- running parallel to these faces: they never end it
end

-- Distance along the ray (origin + dir * t, dir a unit vector) at which it leaves `part`'s box.
local function exitDistance(part: BasePart, origin: Vector3, dir: Vector3): number
	local cf = part.CFrame
	local o = cf:PointToObjectSpace(origin)
	local d = cf:VectorToObjectSpace(dir)
	local h = part.Size / 2
	return math.min(axisExit(o.X, d.X, h.X), axisExit(o.Y, d.Y, h.Y), axisExit(o.Z, d.Z, h.Z))
end

-- How far `point` is from `part`'s box (0 inside it).
local function distanceToBox(part: BasePart, point: Vector3): number
	local p = part.CFrame:PointToObjectSpace(point)
	local h = part.Size / 2
	return Vector3.new(
		math.max(math.abs(p.X) - h.X, 0),
		math.max(math.abs(p.Y) - h.Y, 0),
		math.max(math.abs(p.Z) - h.Z, 0)
	).Magnitude
end

-- The Map.Doors part that `hit` is (or is inside), or nil.
local function doorPartOf(hit: BasePart, doors: Instance): BasePart?
	local node: Instance? = hit
	while node and node.Parent ~= doors do
		node = node.Parent
	end
	if node and node:IsA("BasePart") then
		return node :: BasePart
	end
	return nil
end

-- Is the noise at `noisePos` this door's own creak or slam? Doors.luau emits it at the door's middle
-- as the swing starts: where the door stands shut, or (closing) where it stands open. Both lie on the
-- quarter circle the middle turns along round the hinge (the door's -X edge on its front face) on
-- the front side, so it is found there whatever the door has done since.
local function isDoorsOwnNoise(door: BasePart, noisePos: Vector3): boolean
	local closed = door:GetAttribute("ClosedCFrame") -- set by Doors.init
	local frame = if typeof(closed) == "CFrame" then closed else door.CFrame
	local half = door.Size / 2
	local p = frame:PointToObjectSpace(noisePos) + Vector3.new(half.X, 0, half.Z) -- from the hinge
	local fromHinge = Vector2.new(p.X, p.Z).Magnitude
	return math.abs(fromHinge - Vector2.new(half.X, half.Z).Magnitude) < DOOR_OWN_TOLERANCE
		and p.X > -DOOR_OWN_TOLERANCE
		and p.Z < half.Z + DOOR_OWN_TOLERANCE
end

-- Does this hit stop the sound of a noise at `noisePos`?
local function blocksSound(hit: BasePart, noisePos: Vector3): boolean
	local doors = doorsFolder
	if doors and hit:IsDescendantOf(doors) then
		-- (a dressed door's part is invisible on purpose and its model inside takes no rays, so the
		-- part is the door here whatever its Transparency)
		local door = doorPartOf(hit, doors)
		if not door then
			return true
		end
		local hinge = door:FindFirstChild("HingeAngle") -- made by Doors.init: 0 = shut
		if hinge and hinge:IsA("NumberValue") and math.abs(hinge.Value) > DOOR_OPEN_RADIANS then
			return false
		end
		return not isDoorsOwnNoise(door, noisePos)
	end
	return hit.Transparency < 1 and not SOUND_THROUGH[hit.Name]
end

-- Walls between a noise at `from` and a listener at `to`, counted up to `cap` (it stops there).
local function countWalls(from: Vector3, to: Vector3, cap: number): number
	local params = getRayParams()
	if not params or cap <= 0 then
		return 0
	end
	local origin = Vector3.new(from.X, EAR_Y, from.Z)
	local offset = Vector3.new(to.X, EAR_Y, to.Z) - origin
	local length = offset.Magnitude
	if length < 0.01 then
		return 0
	end
	local dir = offset / length
	local walls = 0
	local lastWallPart: BasePart? = nil -- the last part hit that belongs to a wall
	local lastWallAt = -math.huge -- and how far along the ray it was hit
	local previousHit: BasePart? = nil
	local travelled = 0 -- where along the ray the next cast starts
	local extra = 0
	while travelled < length do
		local result = workspace:Raycast(origin + dir * travelled, dir * (length - travelled), params)
		if not result then
			break
		end
		local hit = result.Instance
		local at = travelled + result.Distance
		local leaves = math.max(at, exitDistance(hit, origin, dir))
		if hit == previousHit then
			-- the same part again (the cast started inside it): go on past its far side
			extra += 1
			if extra > EXTRA_CASTS then
				break
			end
			travelled = leaves + STEP
			continue
		end
		previousHit = hit
		local blocks = blocksSound(hit, from)
		local sameWall = false
		if blocks then
			sameWall = at - lastWallAt < SAME_WALL_GAP
				or (lastWallPart ~= nil and distanceToBox(lastWallPart, result.Position) < WALL_TOUCH)
			lastWallPart, lastWallAt = hit, at
		end
		if blocks and not sameWall then
			-- a new wall: count it and jump past it (its second slab and the trim on its far face)
			walls += 1
			if walls >= cap then
				return walls
			end
			travelled = math.max(at + SAME_WALL_GAP, leaves + STEP)
		else
			-- an open door, a lattice, trim, or more of the wall just counted: go on from just
			-- inside its far side, so a wall right behind it is still met (a ray never hits the
			-- part it starts in)
			extra += 1
			if extra > EXTRA_CASTS then
				break
			end
			travelled = math.max(at + STEP, leaves - STEP)
		end
	end
	return walls
end

-- Walls between a noise at `a` and a listener at `b`, counted up to Config.Noise.MaxWalls + 1
-- (that many = too many to hear through). `a` must be the noise: the door that made it does not count.
function Noise.wallsBetween(a: Vector3, b: Vector3): number
	local maxWalls = math.max(0, Config.Noise.MaxWalls or 3)
	return countWalls(a, b, maxWalls + 1)
end

-- HEARING --------------------------------------------------------------------

-- Returns the position of the newest noise (after `since`) that the listener at `listenerPos` can
-- hear, or nil: it must be inside the noise's radius after each wall in between has cut it (header).
function Noise.heardBy(listenerPos: Vector3, since: number, radiusScale: number?): Vector3?
	-- (the "or" values: Config is edited in Studio by more than one person and may not have these yet)
	local factor = math.clamp(Config.Noise.WallFactor or 0.45, 0, 1)
	local maxWalls = math.max(0, Config.Noise.MaxWalls or 3)
	local scale = radiusScale or 1
	for i = #events, 1, -1 do
		local e = events[i]
		if e.t <= since then
			break
		end
		local distance = (e.pos - listenerPos).Magnitude
		local radius = e.radius * scale
		if distance <= radius then
			-- how many walls this distance still allows: each one cuts the radius by `factor`
			local allowed = 0
			local reach = radius * factor
			while allowed < maxWalls and distance <= reach do
				allowed += 1
				reach *= factor
			end
			if countWalls(e.pos, listenerPos, allowed + 1) <= allowed then
				return e.pos
			end
		end
	end
	return nil
end

function Noise.clear()
	table.clear(events)
end

-- Running makes noise. We check real movement speed on the server, so
-- players can't cheat by just not reporting it.
function Noise.init()
	local lastEmit: { [Player]: number } = {}
	task.spawn(function()
		while true do
			task.wait(0.25)
			for _, player in Players:GetPlayers() do
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if root and not root.Anchored then
					local v = root.AssemblyLinearVelocity
					local flatSpeed = Vector3.new(v.X, 0, v.Z).Magnitude
					if flatSpeed > Config.Noise.SprintSpeedThreshold then
						local now = os.clock()
						if now - (lastEmit[player] or 0) > 0.5 then
							lastEmit[player] = now
							Noise.emit(root.Position, Config.Noise.Sprint)
						end
					end
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastEmit[player] = nil
	end)
end

return Noise
