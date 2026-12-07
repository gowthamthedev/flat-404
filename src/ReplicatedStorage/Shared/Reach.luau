-- Reach: can this character use that thing from where it stands?
--
-- ProximityPrompts only measure distance, so a prompt 7 studs off works straight through a wall:
-- the owner's friends hid under the bedroom cot from the corridor (and so got into the flat without
-- the front door), and got "Light the lamp" from the balcony through the pooja room's wall
-- (playtest, 2026-12-06). RequiresLineOfSight is no answer here: it casts at everything, and most
-- prompt parts sit inside or behind furniture blocks.
--
-- The rule: near enough, and no part of Map.Structure (walls, floors, ceilings, window glass,
-- grilles, the unseen barriers) or of Map.Doors (a shut door: the hall curtain was reachable from
-- the corridor through the closed front door) between the character's head and the nearest point of
-- the thing. Furniture never blocks. An open doorway or arch is not a wall: reaching through works.
-- A lattice does not stop a thin line, so a prompt can also name the one room it is used from
-- (attribute ReachRoom = "Pooja" on the lamp's prompt: the study's jaali looks straight at it).
--
-- Used on both sides with the same maths:
--   * the server calls Reach.allowed(player, prompt) at the top of every prompt's Triggered
--     handler (Hide, Items, Doors, GameManager, RoutineManager): this is the check that counts
--   * the client (ClientModules/PromptReach.luau) switches off, for this player only, the prompts
--     it cannot reach, so they are not shown and do not take the E key from a prompt that is
--     really in the room
-- Tunables: Config.Reach.

local Config = require(script.Parent:WaitForChild("Config"))

local Reach = {}

local function tune(key: string, default: number): number
	local t = (Config :: any).Reach
	if typeof(t) == "table" and typeof(t[key]) == "number" then
		return t[key]
	end
	return default
end

local params: RaycastParams? = nil
local paramsFor: Instance? = nil

-- Only the flat's own structure and doors stop a reach (the lobby's is Map.Lobby.Structure: not this).
local function wallParams(): RaycastParams?
	local map = workspace:FindFirstChild("Map")
	local structure = map and map:FindFirstChild("Structure")
	if not structure then
		return nil
	end
	if not params or paramsFor ~= structure then
		local p = RaycastParams.new()
		p.FilterType = Enum.RaycastFilterType.Include
		p.FilterDescendantsInstances = { structure, map:FindFirstChild("Doors") :: Instance }
		p.RespectCanCollide = false
		params, paramsFor = p, structure
	end
	return params
end

-- Is this point over the floor of the room? (Map.Structure.Floor_<room>, its footprint.)
function Reach.inRoom(position: Vector3, room: string): boolean
	local map = workspace:FindFirstChild("Map")
	local structure = map and map:FindFirstChild("Structure")
	local floor = structure and structure:FindFirstChild("Floor_" .. room)
	if not floor or not floor:IsA("BasePart") then
		return true -- no such floor in this map: the rule cannot be applied, so it does not block
	end
	local o = floor.CFrame:PointToObjectSpace(position)
	return math.abs(o.X) <= floor.Size.X / 2 and math.abs(o.Z) <= floor.Size.Z / 2
end

-- The room a prompt must be used from, if it names one, and whether the character is in it.
function Reach.inPromptRoom(character: Model?, prompt: ProximityPrompt): boolean
	local room = prompt:GetAttribute("ReachRoom")
	if typeof(room) ~= "string" or room == "" then
		return true
	end
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root ~= nil and root:IsA("BasePart") and Reach.inRoom(root.Position, room)
end

-- The point of the part's box nearest to `from`.
function Reach.closestPoint(part: BasePart, from: Vector3): Vector3
	local o = part.CFrame:PointToObjectSpace(from)
	local h = part.Size / 2
	return part.CFrame:PointToWorldSpace(
		Vector3.new(math.clamp(o.X, -h.X, h.X), math.clamp(o.Y, -h.Y, h.Y), math.clamp(o.Z, -h.Z, h.Z))
	)
end

-- Where a character reaches from: its head (so a crouching or lying player reaches from there).
function Reach.origin(character: Model?): Vector3?
	if not character then
		return nil
	end
	local head = character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head.Position
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position + Vector3.new(0, tune("HeadHeight", 1.5), 0)
	end
	return nil
end

-- Does the structure stop a straight line from `from` to `to`? A hit right at `to` does not
-- count (things stand against walls and on floors), nor does a hit on the thing itself (a door).
local function stopped(from: Vector3, to: Vector3, part: BasePart, filter: RaycastParams): boolean
	local step = to - from
	if step.Magnitude < 0.05 then
		return false
	end
	local hit = workspace:Raycast(from, step, filter)
	if not hit then
		return false
	end
	if hit.Instance == part or hit.Instance:IsDescendantOf(part) or part:IsDescendantOf(hit.Instance) then
		return false
	end
	return (hit.Position - to).Magnitude > tune("WallSlackStuds", 0.6)
end

-- Is a wall between `from` and the part? Two lines are tried, to the nearest point of the part and
-- to its middle, and one clear line is enough: beside a doorway the nearest edge of a door is
-- often just behind the frame while its middle is in plain view. A whole wall stops both.
function Reach.wallBetween(from: Vector3, part: BasePart): boolean
	local filter = wallParams()
	if not filter then
		return false
	end
	local near = Reach.closestPoint(part, from)
	if not stopped(from, near, part, filter) then
		return false
	end
	local middle = part.Position
	if (middle - near).Magnitude > 0.5 and not stopped(from, middle, part, filter) then
		return false
	end
	return true
end

-- Near enough (to the nearest point of the part) and no wall between.
function Reach.canUse(character: Model?, part: BasePart, maxDistance: number): boolean
	local from = Reach.origin(character)
	if not from then
		return false
	end
	if (Reach.closestPoint(part, from) - from).Magnitude > maxDistance then
		return false
	end
	return not Reach.wallBetween(from, part)
end

-- The part a prompt belongs to (its parent, or its attachment's parent).
function Reach.partOf(prompt: ProximityPrompt): BasePart?
	local parent = prompt.Parent
	if parent and parent:IsA("Attachment") then
		parent = parent.Parent
	end
	return if parent and parent:IsA("BasePart") then parent else nil
end

-- SERVER: may this player use this prompt now? `distance` = the prompt's real reach when the
-- caller knows it (the client may have set its own copy's to 0). A little extra for lag.
function Reach.allowed(player: Player, prompt: ProximityPrompt, distance: number?): boolean
	local part = Reach.partOf(prompt)
	if not part then
		return true -- nothing to measure to: the caller's own checks decide
	end
	if not Reach.inPromptRoom(player.Character, prompt) then
		return false
	end
	local reach = (distance or prompt.MaxActivationDistance) + tune("ServerExtraStuds", 4)
	return Reach.canUse(player.Character, part, reach)
end

return Reach
