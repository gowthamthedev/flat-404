-- Hauntings: things in the flat that happen by themselves at random times, for everyone.
--   DoorSlam  a door somewhere near a player swings open and slams shut (or an open one slams).
--   Vessels   two or three steel vessels fall off the kitchen rack and clatter on the floor.
-- Asked for by the owner's playtesters (2026-12-06). It is her doing, so none of it makes Noise:
-- the ghost never comes to check her own doors. Nothing here decides progress; it is mood only.
--
-- Game servers only: Main.server.luau starts it after GameManager, inside a pcall, so a fault
-- here leaves the night as it was. It runs while Phase is "Playing" and the TV serial is over,
-- keeps out of the way of story beats (Scares.storyBeatRemaining), and tidies up when the night
-- ends. Tunables: Config.Haunt (every key is read with a default, so the module works before a
-- Config push has landed).
--
-- Studio test: set the Workspace attribute HauntTest to "DoorSlam" or "Vessels" during a night;
-- it fires once at the next tick and clears the attribute.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local Modules = script.Parent
local State = require(Modules:WaitForChild("State"))
local Doors = require(Modules:WaitForChild("Doors"))
local Lights = require(Modules:WaitForChild("Lights"))
local Scares = require(Modules:WaitForChild("Scares"))

local Hauntings = {}

local random = Random.new()
local map: Instance? = nil
local folder: Folder? = nil -- fallen vessels and sound anchors, emptied when the night ends
local started = false
local nextAt = 0 -- os.clock() of the next haunting; 0 = not armed
local vesselFalls = 0 -- this night
local busy = false

local function cfg(key: string, default: any): any
	local t = (Config :: any).Haunt
	if typeof(t) == "table" and t[key] ~= nil then
		return t[key]
	end
	return default
end

local function sub(section: string, key: string, default: any): any
	local t = cfg(section, nil)
	if typeof(t) == "table" and t[key] ~= nil then
		return t[key]
	end
	return default
end

-- Standing players (not downed) and where they are.
local function standing(): { Vector3 }
	local list = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and player:GetAttribute("Downed") ~= true then
			table.insert(list, root.Position)
		end
	end
	return list
end

local function nearest(points: { Vector3 }, pos: Vector3): number
	local best = math.huge
	for _, p in points do
		best = math.min(best, (Vector3.new(p.X - pos.X, 0, p.Z - pos.Z)).Magnitude)
	end
	return best
end

local function armNext(first: boolean)
	local phase = math.clamp(tonumber(State.get("NightPhase")) or 1, 1, 3)
	local scale = cfg("PhaseGapScale", { 1, 0.8, 0.6 })[phase] or 1
	local gap = if first
		then cfg("FirstAfterSeconds", 40)
		else random:NextNumber(cfg("MinGap", 50), cfg("MaxGap", 120)) * scale
	nextAt = os.clock() + gap
end

------------------------------------------------------------------ a door slams

local function doorSlam(): boolean
	local doorsFolder = map and map:FindFirstChild("Doors")
	local people = standing()
	if not doorsFolder or #people == 0 then
		return false
	end
	local keepClear = sub("Door", "KeepClear", 5)
	local hear = sub("Door", "HearDistance", 45)
	local options = {}
	for _, part in doorsFolder:GetChildren() do
		-- a locked door stays shut (the front door, the pooja room until the chores are done)
		if part:IsA("BasePart") and not Doors.isLocked(part.Name) then
			local d = nearest(people, part.Position)
			if d > keepClear and d <= hear then
				table.insert(options, part)
			end
		end
	end
	if #options == 0 then
		return false
	end
	local door = options[random:NextInteger(1, #options)] :: BasePart
	local name = door.Name
	local slamSeconds = sub("Door", "SlamSeconds", 0.16)
	if not Doors.isOpen(name) then
		-- it creaks open by itself first (byGhost: no Noise)
		local openSeconds = sub("Door", "OpenSeconds", 0.9)
		Doors.setOpen(name, true, false, true, openSeconds)
		task.wait(openSeconds + random:NextNumber(sub("Door", "HoldMin", 0.4), sub("Door", "HoldMax", 1.3)))
	end
	-- never shut it on somebody who walked into the doorway meanwhile
	if State.get("Phase") ~= "Playing" or Doors.isLocked(name) or nearest(standing(), door.Position) <= keepClear * 0.6 then
		return true
	end
	Doors.setOpen(name, false, true, true, slamSeconds)
	task.delay(slamSeconds * 0.8, function()
		if door.Parent then
			SoundUtil.playOnce(door, if SoundUtil.has("DoorSlam") then "DoorSlam" else "WindowBang", {
				Volume = sub("Door", "Volume", 0.9),
				RollOffMaxDistance = sub("Door", "HearDistance", 45) * 2,
			})
		end
	end)
	Lights.flickerNear(door.Position, sub("Door", "FlickerRadius", 14))
	return true
end

------------------------------------------------------------------ vessels fall

local STEEL = Color3.fromRGB(176, 182, 184)

local function vessel(kind: number): BasePart
	local part = Instance.new("Part")
	part.Material = Enum.Material.Metal
	part.Color = STEEL
	part.Reflectance = 0.22
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Shape = Enum.PartType.Cylinder -- a cylinder's axis is its X
	if kind == 1 then
		part.Name = "FallenPlate"
		part.Size = Vector3.new(0.07, 1.25, 1.25)
	elseif kind == 2 then
		part.Name = "FallenTumbler"
		part.Size = Vector3.new(0.62, 0.46, 0.46)
	else
		part.Name = "FallenLid"
		part.Size = Vector3.new(0.1, 0.85, 0.85)
	end
	-- light, a little bouncy, and slippery enough to skid and ring
	part.CustomPhysicalProperties = PhysicalProperties.new(1.2, 0.25, 0.45, 1, 1)
	part.CanTouch = false
	part.CanQuery = false
	return part
end

local function vesselsFall(): boolean
	if not map or not folder then
		return false
	end
	if vesselFalls >= sub("Vessels", "MaxPerNight", 3) then
		return false
	end
	local people = standing()
	if #people == 0 then
		return false
	end
	-- from the steel rack on the kitchen's east wall (a Blender prop: its front is its LookVector)
	local dressing = map:FindFirstChild("Dressing")
	local rack = dressing and dressing:FindFirstChild(sub("Vessels", "Prop", "SteelVesselRack"))
	local base: CFrame
	if rack and rack:IsA("Model") then
		base = rack:GetPivot()
	else
		base = CFrame.new(sub("Vessels", "FallbackAt", Vector3.new(39.9, 0, -23.6))) * CFrame.Angles(0, math.rad(90), 0)
	end
	local out = sub("Vessels", "Out", 1.5)
	local origin = base * CFrame.new(0, 6.9, -out)
	-- somebody has to be near enough to hear it, and nobody right under it
	local d = nearest(people, origin.Position)
	if d > sub("Vessels", "HearDistance", 90) or d < sub("Vessels", "KeepClear", 3) then
		return false
	end
	vesselFalls += 1
	local count = random:NextInteger(sub("Vessels", "CountMin", 2), sub("Vessels", "CountMax", 3))
	local made = {}
	for i = 1, count do
		local part = vessel(((i - 1) % 3) + 1)
		part.CFrame = base
			* CFrame.new(random:NextNumber(-1.6, 1.6), random:NextNumber(6.0, 7.8), -out)
			* CFrame.Angles(random:NextNumber(-1, 1), random:NextNumber(-3, 3), random:NextNumber(-1, 1))
		part.Parent = folder
		-- a shove off the shelf, into the room, and a spin
		-- (hard enough to clear the cooking platform under the rack and reach the floor: 4 studs
		-- out in the 0.4 s it takes to fall to the slab)
		part.AssemblyLinearVelocity = base.LookVector * random:NextNumber(sub("Vessels", "ShoveMin", 8), sub("Vessels", "ShoveMax", 13))
			+ Vector3.new(0, random:NextNumber(0, 2), 0)
		part.AssemblyAngularVelocity = Vector3.new(random:NextNumber(-9, 9), random:NextNumber(-4, 4), random:NextNumber(-9, 9))
		pcall(function()
			part:SetNetworkOwner(nil) -- the server drops them: every player sees the same fall
		end)
		table.insert(made, part)
		task.wait(random:NextNumber(0.05, 0.22))
	end
	-- the clatter, from where they land
	local anchor = Instance.new("Part")
	anchor.Name = "VesselClatter"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one * 0.2
	anchor.CFrame = base * CFrame.new(0, 3.6, -out - 1)
	anchor.Parent = folder
	task.delay(sub("Vessels", "SoundDelay", 0.28), function()
		if anchor.Parent then
			SoundUtil.playOnce(anchor, if SoundUtil.has("VesselFall") then "VesselFall" else "WindowBang", {
				Volume = sub("Vessels", "Volume", 1),
				RollOffMaxDistance = sub("Vessels", "HearDistance", 90),
			})
		end
	end)
	-- once they lie still they are only clutter: nobody trips on a tumbler in the dark
	task.delay(sub("Vessels", "SettleSeconds", 7), function()
		for _, part in made do
			if part.Parent then
				part.Anchored = true
				part.CanCollide = false
			end
		end
		anchor:Destroy()
	end)
	return true
end

------------------------------------------------------------------ the scheduler

local KINDS: { [string]: () -> boolean } = {
	DoorSlam = doorSlam,
	Vessels = vesselsFall,
}

local function pickKind(): string
	local weights = cfg("Weights", { DoorSlam = 3, Vessels = 2 })
	local total = 0
	for name, weight in weights do
		if KINDS[name] then
			total += math.max(0, weight)
		end
	end
	local roll = random:NextNumber(0, total)
	for name, weight in weights do
		if KINDS[name] then
			roll -= math.max(0, weight)
			if roll <= 0 then
				return name
			end
		end
	end
	return "DoorSlam"
end

local function fire(kind: string)
	if busy then
		return
	end
	busy = true
	local ok, result = pcall(KINDS[kind])
	busy = false
	if not ok then
		warn("[Hauntings] " .. kind .. " failed: " .. tostring(result))
	elseif result == false and kind == "Vessels" then
		pcall(doorSlam) -- no vessels left tonight, or nobody to hear them: a door instead
	end
end

local function clear()
	nextAt = 0
	vesselFalls = 0
	if folder then
		folder:ClearAllChildren()
	end
end

local function tick()
	if cfg("Enabled", true) == false then
		return
	end
	local live = State.get("Phase") == "Playing" and State.get("TVDone") == true
	if not live then
		if nextAt ~= 0 or vesselFalls ~= 0 then
			clear()
		end
		return
	end
	if RunService:IsStudio() then
		local test = workspace:GetAttribute("HauntTest")
		if typeof(test) == "string" and KINDS[test] then
			workspace:SetAttribute("HauntTest", nil)
			fire(test)
			return
		end
	end
	if nextAt == 0 then
		armNext(true)
		return
	end
	if os.clock() < nextAt then
		return
	end
	-- wait for a quiet moment: not on top of a story beat
	local okBeat, remaining = pcall(Scares.storyBeatRemaining)
	if okBeat and typeof(remaining) == "number" and remaining > 0 then
		return
	end
	armNext(false)
	fire(pickKind())
end

function Hauntings.start()
	if started then
		return
	end
	started = true
	map = workspace:WaitForChild("Map")
	local f = Instance.new("Folder")
	f.Name = "Hauntings"
	f.Parent = workspace
	folder = f
	task.spawn(function()
		while started do
			task.wait(1)
			local ok, err = pcall(tick)
			if not ok then
				warn("[Hauntings] " .. tostring(err))
			end
		end
	end)
end

function Hauntings.stop()
	started = false
	clear()
	if folder then
		folder:Destroy()
		folder = nil
	end
end

return Hauntings
