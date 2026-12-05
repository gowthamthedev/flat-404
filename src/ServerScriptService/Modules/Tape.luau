-- Tape: where taken players go.
--
-- When she takes you, you don't die: you are pulled INTO the tape. You stand
-- in a black-and-white copy of the 1998 kitchen, pouring milk into steel
-- tumblers the way she did that night... and she is standing behind you,
-- creeping closer. The Hall TV shows all of this to your friends.
--
--   * Pour (client minigame) until the milk is between the two marks. Too
--     much = spill, and she jumps closer. Config.Taken.CupsNeeded good cups
--     = you are READY: a friend's rewind at the TV is much faster.
--   * If she reaches you, your cups are lost and she starts again.
--
-- The room is built here (like the ghost), far away from the flat, so it is
-- never seen from inside it. Clients clone workspace.TapeSet.Set and read
-- workspace.TapeSet.Live to draw it on the Hall TV (TVDisplay.luau).
--
-- Player attributes: TapeCups (number), TapeReady (bool).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local State = require(script.Parent:WaitForChild("State"))
local ValliModel = require(script.Parent:WaitForChild("ValliModel"))

local cfg = Config.Taken

local Tape = {}
Tape.Changed = Instance.new("BindableEvent") -- fires (player) when someone's chore progress changes

local ORIGIN = Vector3.new(0, 0, -220) -- behind the corridor, never visible from the flat
local STATION_X = { -10.5, -3.5, 3.5, 10.5 }
local ROOT_TO_FEET = 3.9
local HOVER = Config.Ghost.HoverHeight

type Station = {
	index: number,
	stand: Vector3, -- where the player's root goes
	occupant: Player?,
	valli: Model?,
	distance: number, -- how far behind the player she is
	lastPour: number,
	touchedAt: number,
}

local folder: Folder
local live: Folder
local stations: { Station } = {}
local stationOf: { [Player]: Station } = {}

-- BUILDING THE ROOM ------------------------------------------------------------

local GREY_WALL = Color3.fromRGB(150, 150, 146)
local GREY_FLOOR = Color3.fromRGB(96, 96, 94)
local GREY_DARK = Color3.fromRGB(45, 45, 45)
local STEEL = Color3.fromRGB(200, 200, 200)

local function block(parent: Instance, name: string, size: Vector3, pos: Vector3, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = CFrame.new(ORIGIN + pos)
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if shape then
		p.Shape = shape
		if shape == Enum.PartType.Cylinder then
			p.CFrame = p.CFrame * CFrame.Angles(0, 0, math.rad(90)) -- stand it up
		end
	end
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function buildRoom()
	folder = Instance.new("Folder")
	folder.Name = "TapeSet"
	local set = Instance.new("Folder")
	set.Name = "Set"
	set.Parent = folder
	live = Instance.new("Folder")
	live.Name = "Live"
	live.Parent = folder

	-- Shell: 34 x 18 studs, 11 high
	block(set, "Floor", Vector3.new(34, 1, 18), Vector3.new(0, -0.5, 0), GREY_FLOOR, Enum.Material.Marble)
	block(set, "Ceiling", Vector3.new(34, 1, 18), Vector3.new(0, 11.5, 0), GREY_DARK, Enum.Material.Concrete)
	block(set, "WallN", Vector3.new(34, 11, 1), Vector3.new(0, 5.5, -9.5), GREY_WALL)
	block(set, "WallS", Vector3.new(34, 11, 1), Vector3.new(0, 5.5, 9.5), GREY_WALL)
	block(set, "WallW", Vector3.new(1, 11, 18), Vector3.new(-17.5, 5.5, 0), GREY_WALL)
	block(set, "WallE", Vector3.new(1, 11, 18), Vector3.new(17.5, 5.5, 0), GREY_WALL)
	-- Tiles above the counter, a stopped clock, a calendar from 1998
	block(set, "Tiles", Vector3.new(32, 3, 0.2), Vector3.new(0, 5.2, -8.95), Color3.fromRGB(205, 205, 200), Enum.Material.Glass)
	block(set, "Clock", Vector3.new(1.8, 1.8, 0.3), Vector3.new(0, 8.6, -8.85), Color3.fromRGB(230, 230, 225))
	block(set, "Calendar", Vector3.new(1.4, 2, 0.1), Vector3.new(14, 7, -8.95), Color3.fromRGB(220, 220, 215))
	-- The doorway she came through (dark)
	block(set, "Doorway", Vector3.new(5, 8, 0.2), Vector3.new(0, 4, 8.95), Color3.new(0, 0, 0))

	for i, x in STATION_X do
		block(set, "Counter", Vector3.new(5.5, 3.5, 2.6), Vector3.new(x, 1.75, -7.6), Color3.fromRGB(70, 70, 70), Enum.Material.Granite)
		block(set, "MilkPot", Vector3.new(1.4, 1.4, 1.4), Vector3.new(x - 1.4, 4.2, -7.4), STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		local tumbler = block(set, "Tumbler", Vector3.new(0.9, 0.7, 0.7), Vector3.new(x + 0.6, 3.95, -7.1), STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
		tumbler:SetAttribute("Station", i)
		table.insert(stations, {
			index = i,
			stand = ORIGIN + Vector3.new(x, 3, -4.8),
			occupant = nil,
			valli = nil,
			distance = cfg.ValliStartDistance,
			lastPour = 0,
			touchedAt = 0,
		})
	end

	-- One bare bulb: dim and cold
	local bulb = block(set, "Bulb", Vector3.new(0.6, 0.6, 0.6), Vector3.new(0, 10.6, -3), Color3.fromRGB(240, 240, 230), Enum.Material.Neon, Enum.PartType.Ball)
	bulb.CanCollide = false
	local light = Instance.new("PointLight")
	light.Brightness = 1.1
	light.Range = 26
	light.Color = Color3.fromRGB(235, 235, 225)
	light.Shadows = true
	light.Parent = bulb

	-- Where the TV's camera sits (TVDisplay reads it)
	local cam = block(set, "TapeCam", Vector3.new(0.5, 0.5, 0.5), Vector3.new(0, 8.5, 7.5), Color3.new(1, 0, 1))
	cam.Transparency = 1
	cam.CanCollide = false
	cam.CanQuery = false
	cam.CFrame = CFrame.lookAt(ORIGIN + Vector3.new(0, 8.5, 7.5), ORIGIN + Vector3.new(0, 2.5, -6))

	for _, p in set:GetDescendants() do
		if p:IsA("BasePart") then
			p.CanTouch = false
		end
	end
	folder.Parent = workspace
end

-- HER, BEHIND YOU ---------------------------------------------------------------

local function placeValli(station: Station)
	local valli = station.valli
	if not valli then
		return
	end
	local ground = Vector3.new(station.stand.X, ORIGIN.Y, station.stand.Z + station.distance)
	local bob = math.sin(os.clock() * 1.5 + station.index) * 0.15
	local centre = ground + Vector3.new(0, HOVER + ROOT_TO_FEET + bob, 0)
	local lookAt = Vector3.new(station.stand.X, centre.Y, station.stand.Z)
	valli:PivotTo(CFrame.lookAt(centre, lookAt))
end

local function setProgress(player: Player, cups: number)
	player:SetAttribute("TapeCups", cups)
	local ready = cups >= cfg.CupsNeeded
	local wasReady = player:GetAttribute("TapeReady") == true
	player:SetAttribute("TapeReady", ready)
	if ready and not wasReady then
		State.notifyAll(player.DisplayName .. " finished her chore. Rewind them at the TV!", "warn")
	end
	Tape.Changed:Fire(player)
end

local function update(dt: number)
	local now = os.clock()
	for _, station in stations do
		local player = station.occupant
		if player and station.valli then
			if not player:GetAttribute("TapeReady") then
				station.distance -= cfg.ValliCreepPerSecond * dt
				if station.distance <= cfg.ValliTouchDistance and now - station.touchedAt > 2 then
					-- She touched you: the cups spill, start again
					station.touchedAt = now
					State.scare(player, "tape_touch", station.valli)
					State.notify(player, "She was right behind you. Start again.", "scare")
					setProgress(player, 0)
					station.distance = cfg.ValliStartDistance
				end
			end
			placeValli(station)
		end
	end
end

-- PUBLIC API ----------------------------------------------------------------------

function Tape.isReady(player: Player): boolean
	return player:GetAttribute("TapeReady") == true
end

-- Pull `player` into the tape. Their character must exist.
function Tape.take(player: Player)
	if stationOf[player] then
		return
	end
	local station: Station? = nil
	for _, s in stations do
		if not s.occupant then
			station = s
			break
		end
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not station or not root then
		return
	end
	station.occupant = player
	station.distance = cfg.ValliStartDistance
	station.lastPour = 0
	stationOf[player] = station
	root.Anchored = true
	root.CFrame = CFrame.lookAt(station.stand, station.stand + Vector3.new(0, 0, -1))
	root.AssemblyLinearVelocity = Vector3.zero

	local valli = ValliModel.build(false)
	valli:SetAttribute("Station", station.index)
	valli:SetAttribute("Victim", player.UserId)
	valli.Parent = live
	station.valli = valli
	placeValli(station)

	player:SetAttribute("TapeStation", station.index)
	setProgress(player, 0)
end

-- Take `player` out of the tape (rewound, respawned or left).
function Tape.release(player: Player)
	local station = stationOf[player]
	stationOf[player] = nil
	if station then
		station.occupant = nil
		if station.valli then
			station.valli:Destroy()
			station.valli = nil
		end
	end
	if player.Parent then
		player:SetAttribute("TapeStation", nil)
		player:SetAttribute("TapeCups", nil)
		player:SetAttribute("TapeReady", nil)
	end
	Tape.Changed:Fire(player)
end

function Tape.releaseAll()
	for player in stationOf do
		Tape.release(player)
	end
end

function Tape.init()
	buildRoom()
	RunService.Heartbeat:Connect(update)

	-- The client says how a pour went. Cheating here only skips a chore in the
	-- tape, so a simple rate limit is enough.
	State.Remotes.Pour.OnServerEvent:Connect(function(player, result)
		local station = stationOf[player]
		if not station or (result ~= "ok" and result ~= "spill") then
			return
		end
		local now = os.clock()
		if now - station.lastPour < 1.0 or player:GetAttribute("TapeReady") then
			return
		end
		station.lastPour = now
		if result == "ok" then
			setProgress(player, (player:GetAttribute("TapeCups") or 0) + 1)
			if Tape.isReady(player) then
				station.distance = cfg.ValliStartDistance -- she steps back and waits
			end
		else
			station.distance = math.max(cfg.ValliTouchDistance, station.distance - cfg.SpillStep)
			if station.valli then
				SoundUtil.playOnce(station.valli.PrimaryPart :: BasePart, "Whisper", { Volume = 0.8 })
			end
		end
	end)

	local function watch(player: Player)
		player.CharacterAdded:Connect(function()
			if stationOf[player] then
				Tape.release(player)
			end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		if stationOf[player] then
			Tape.release(player)
		end
	end)
end

return Tape
