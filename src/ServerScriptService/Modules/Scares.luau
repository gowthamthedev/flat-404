-- Scares: small creepy things that happen around the flat on their own while you do her chores.
-- They never hurt anyone. Every so often (Config.WorldScares) one player is picked and ONE of these happens:
--   Door       an open door near you slowly creaks shut by itself
--   Footprints wet footprints appear one by one, walk up to you, stop at your feet, then dry away
--   Anklets    her anklets (kolusu) jingle past in the next room, then stop
--   Mirror     look into a nearby mirror and her face is in it for a moment (client: ClientModules/Scares)
--   Whisper    a whisper right behind your head (client)
--   Glimpse    she just stands in a room you walk toward and does nothing; look at her and she is gone (client)
-- Door, Footprints and Anklets happen in the world (everyone nearby sees / hears them);
-- Mirror, Whisper and Glimpse are sent only to that player with the "WorldScare" remote.
-- Nothing happens while she is chasing, taking, or searching someone.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local Modules = script.Parent
local State = require(Modules:WaitForChild("State"))
local Doors = require(Modules:WaitForChild("Doors"))
local Ghost = require(Modules:WaitForChild("Ghost"))

local Scares = {}

local cfg = Config.WorldScares
local map: Instance
local folder: Folder -- footprints and anklet sounds live here, cleared at the end of a night
local running = 0 -- bumped on start/stop so an old loop knows to quit
local lastKind: string? = nil
local random = Random.new()

local BUSY_STATES = { Chase = true, Extract = true, Approach = true, Search = true }

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root then
		return nil
	end
	return root :: BasePart
end

-- Can this player get a scare right now? (alive, standing, not hiding)
local function canScare(player: Player): boolean
	return rootOf(player) ~= nil
		and player:GetAttribute("Downed") ~= true
		and player:GetAttribute("Hidden") ~= true
		and player:GetAttribute("BreathSearch") ~= true
end

local function ghostBusy(): boolean
	local model = Ghost.getModel()
	return model ~= nil and BUSY_STATES[model:GetAttribute("BrainState")] == true
end

local function rayParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { folder }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	local model = Ghost.getModel()
	if model then
		table.insert(ignore, model)
	end
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	return params
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

------------------------------------------------------------------ Door
local function scareDoor(player: Player): boolean
	local root = rootOf(player)
	local doorsFolder = map:FindFirstChild("Doors")
	if not root or not doorsFolder then
		return false
	end
	local c = cfg.Door
	local options = {}
	for _, door in doorsFolder:GetChildren() do
		if door:IsA("BasePart") and Doors.isOpen(door.Name) then
			local d = flat(door.Position - root.Position).Magnitude
			local someoneInDoorway = false
			for _, p in Players:GetPlayers() do
				local r = rootOf(p)
				if r and flat(r.Position - door.Position).Magnitude < c.KeepClear then
					someoneInDoorway = true
				end
			end
			if d >= c.MinDistance and d <= c.MaxDistance and not someoneInDoorway then
				table.insert(options, door.Name)
			end
		end
	end
	if #options == 0 then
		return false
	end
	-- byGhost = true: it creaks, but the ghost does not come to check the sound
	Doors.setOpen(options[random:NextInteger(1, #options)], false, false, true, c.CloseSeconds)
	return true
end

------------------------------------------------------------------ Footprints
-- One bare wet foot: the ball of the foot and the heel, two flat ovals (`at` faces the way she walks).
local function makePrint(at: CFrame): { BasePart }
	local c = cfg.Footprints
	local parts = {}
	for _, piece in {
		{ size = Vector3.new(c.Width, 0.04, c.Length * 0.58), offset = -c.Length * 0.2 }, -- ball of the foot (front)
		{ size = Vector3.new(c.Width * 0.72, 0.04, c.Length * 0.36), offset = c.Length * 0.32 }, -- heel (back)
	} do
		local p = Instance.new("Part")
		p.Name = "WetFootprint"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Size = piece.size
		p.Color = c.Color
		p.Material = Enum.Material.Glass
		p.Reflectance = 0.35
		p.Transparency = 1
		p.CFrame = at * CFrame.new(0, 0, piece.offset)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere -- a flat oval
		mesh.Parent = p
		p.Parent = folder
		TweenService:Create(p, TweenInfo.new(0.25), { Transparency = c.Transparency }):Play()
		table.insert(parts, p)
	end
	return parts
end

local function scareFootprints(player: Player): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	local c = cfg.Footprints
	local params = rayParams()
	local look = flat(root.CFrame.LookVector)
	look = if look.Magnitude > 0.01 then look.Unit else Vector3.new(0, 0, -1)
	local waist = root.Position
	-- find a clear line on the floor leading to you, in front of you if we can (so you watch them come)
	local needed = c.Steps * c.Stride + c.StopShort
	local best: Vector3? = nil
	local bestLength = 0
	for _, degrees in { 0, 25, -25, 50, -50, 80, -80, 120, -120, 180 } do
		local dir = CFrame.Angles(0, math.rad(degrees), 0):VectorToWorldSpace(look)
		local hit = workspace:Raycast(waist, dir * needed, params)
		local length = if hit then (hit.Position - waist).Magnitude - 1 else needed
		if length >= needed - 0.01 then
			best, bestLength = dir, length
			break
		elseif length > bestLength then
			best, bestLength = dir, length
		end
	end
	local steps = if best then math.min(c.Steps, math.floor((bestLength - c.StopShort) / c.Stride)) else 0
	if not best or steps < c.MinSteps then
		return false
	end
	local dir = best :: Vector3
	local walk = -dir -- the feet walk toward you
	task.spawn(function()
		local prints = {}
		for i = steps, 1, -1 do -- far ones first
			local spot = waist + dir * (c.StopShort + (i - 1) * c.Stride)
			local side = walk:Cross(Vector3.yAxis).Unit * (if i % 2 == 0 then c.Gap else -c.Gap)
			spot += side
			local down = workspace:Raycast(spot + Vector3.new(0, 1, 0), Vector3.new(0, -8, 0), params)
			if down then
				local floor = down.Position + Vector3.new(0, 0.03, 0)
				local turn = math.rad(random:NextNumber(-8, 8))
				local cf = CFrame.lookAt(floor, floor + walk) * CFrame.Angles(0, turn, 0)
				table.insert(prints, makePrint(cf))
			end
			task.wait(c.StepSeconds)
		end
		task.wait(c.HoldSeconds)
		for _, foot in prints do -- they dry away, the oldest first
			for _, p in foot do
				if p.Parent then
					TweenService:Create(p, TweenInfo.new(c.FadeSeconds), { Transparency = 1 }):Play()
					Debris:AddItem(p, c.FadeSeconds + 0.5)
				end
			end
			task.wait(0.3)
		end
	end)
	return true
end

------------------------------------------------------------------ Anklets
local function scareAnklets(player: Player): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	local c = cfg.Anklets
	local angle = random:NextNumber(0, math.pi * 2)
	local away = Vector3.new(math.cos(angle), 0, math.sin(angle))
	local across = away:Cross(Vector3.yAxis)
	local middle = root.Position + away * random:NextNumber(c.MinDistance, c.MaxDistance)
	local from = middle - across * c.Travel / 2
	local to = middle + across * c.Travel / 2
	local carrier = Instance.new("Part")
	carrier.Name = "AnkletSound"
	carrier.Anchored = true
	carrier.CanCollide = false
	carrier.CanQuery = false
	carrier.CanTouch = false
	carrier.Transparency = 1
	carrier.Size = Vector3.new(0.2, 0.2, 0.2)
	carrier.Position = Vector3.new(from.X, 0.5, from.Z) -- at her feet
	carrier.Parent = folder
	local sound = SoundUtil.make(carrier, "Kolusu", { Looped = true, Volume = c.Volume, RollOffMaxDistance = 45 })
	if not sound then
		carrier:Destroy()
		return false
	end
	sound:Play()
	TweenService:Create(carrier, TweenInfo.new(c.Seconds, Enum.EasingStyle.Linear), { Position = Vector3.new(to.X, 0.5, to.Z) }):Play()
	task.delay(c.Seconds, function()
		-- the steps stop... then the jingle fades out where she stood
		TweenService:Create(sound, TweenInfo.new(0.8), { Volume = 0 }):Play()
		Debris:AddItem(carrier, 1)
	end)
	return true
end

------------------------------------------------------------------ Mirror / Whisper (client side)
local mirrors: { BasePart } = {}

local function scareMirror(player: Player): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	local options = {}
	for _, mirror in mirrors do
		if mirror.Parent and (mirror.Position - root.Position).Magnitude <= cfg.Mirror.MaxDistance then
			table.insert(options, mirror)
		end
	end
	if #options == 0 then
		return false
	end
	State.Remotes.WorldScare:FireClient(player, "Mirror", options[random:NextInteger(1, #options)])
	return true
end

local function scareWhisper(player: Player): boolean
	State.Remotes.WorldScare:FireClient(player, "Whisper")
	return true
end

local function scareGlimpse(player: Player): boolean
	State.Remotes.WorldScare:FireClient(player, "Glimpse")
	return true
end

local KINDS: { [string]: (Player) -> boolean } = {
	Door = scareDoor,
	Footprints = scareFootprints,
	Anklets = scareAnklets,
	Mirror = scareMirror,
	Whisper = scareWhisper,
	Glimpse = scareGlimpse,
}

-- Try one scare on this player. kind = nil: a random one (weighted, never the same twice in a row).
-- Returns the kind that happened, or nil if none could (no open door nearby, no mirror nearby...).
function Scares.trigger(player: Player, kind: string?): string?
	if kind then
		local fn = KINDS[kind]
		if fn and fn(player) then
			lastKind = kind
			return kind
		end
		return nil
	end
	local pool = {}
	for name, weight in cfg.Weights do
		if name ~= lastKind and KINDS[name] and weight > 0 then
			table.insert(pool, { name = name, weight = weight })
		end
	end
	while #pool > 0 do
		local total = 0
		for _, entry in pool do
			total += entry.weight
		end
		local roll = random:NextNumber(0, total)
		local index = #pool
		for i, entry in pool do
			roll -= entry.weight
			if roll <= 0 then
				index = i
				break
			end
		end
		local name = pool[index].name
		table.remove(pool, index)
		if KINDS[name](player) then
			lastKind = name
			return name
		end
	end
	return nil
end

-- The night's scare loop: starts after the TV serial, stops when the night ends.
function Scares.start()
	if not cfg.Enabled then
		return
	end
	running += 1
	local myRun = running
	task.spawn(function()
		local wait = cfg.FirstAfterSeconds
		while true do
			task.wait(wait)
			if running ~= myRun or State.get("Phase") ~= "Playing" then
				return
			end
			wait = random:NextNumber(cfg.MinGap, cfg.MaxGap)
			if ghostBusy() then
				wait = cfg.RetrySeconds -- she is busy with someone: try again soon
			else
				local candidates = {}
				for _, p in Players:GetPlayers() do
					if canScare(p) then
						table.insert(candidates, p)
					end
				end
				if #candidates == 0 or not Scares.trigger(candidates[random:NextInteger(1, #candidates)]) then
					wait = cfg.RetrySeconds
				end
			end
		end
	end)
end

function Scares.stop()
	running += 1
	folder:ClearAllChildren()
end

function Scares.init(theMap: Instance)
	map = theMap
	folder = Instance.new("Folder")
	folder.Name = "WorldScares"
	folder.Parent = workspace
	for _, d in map:GetDescendants() do
		if d:IsA("BasePart") and table.find(cfg.MirrorNames, d.Name) and d.Transparency < 0.5 then
			table.insert(mirrors, d)
		end
	end
end

return Scares
