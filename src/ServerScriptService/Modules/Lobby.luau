-- Lobby: what a public server runs (ServerMode.luau). Players gather on the building's ground floor
-- (Map.Lobby: the stilt parking under the flat), make a room, and the host presses START: the room's
-- members are teleported together into a new reserved server of this place, where the night runs
-- (GameManager.luau, Party.luau).
--
-- Rooms:
--   * public rooms are listed for everyone in this lobby server; private ones are joined by code
--   * 1-4 players (Config.Lobby.MaxRoomSize); the host can switch private/public, change the size,
--     remove someone and start; when the host leaves, the next member becomes host
--   * a code also works from another lobby server: each code is registered in a MemoryStore hash
--     map (code -> this server's JobId); the joiner is teleported here first, carrying the code, and
--     joins the room on arrival
--   * the ground floor has several lifts (tools/lobbymap.py LIFT_XS). A room takes a free lift while
--     it lasts: the board over that lift's doors says whose room it is, and its call button joins a
--     public room (see LIFTS below). More rooms than lifts is fine: those are only in the panel
--
-- Clients talk through ReplicatedStorage.LobbyRemotes:
--   Request (RemoteFunction) action, arg -> ok, message   (every request is checked here)
--   View    (RemoteEvent)    {room = <your room or nil>, rooms = <public rooms>, now = server time}
--   Notice  (RemoteEvent)    text, style ("info" | "warn")
-- A room's code is only ever sent to its own members.

local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterPlayer = game:GetService("StarterPlayer")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Storm = require(script.Parent:WaitForChild("Storm"))
local cfg = Config.Lobby

local Lobby = {}

type Room = {
	id: string,
	code: string,
	host: Player,
	members: { Player },
	max: number,
	private: boolean,
	state: string, -- "open" | "starting" | "teleporting"
	startsAt: number?, -- server time the countdown ends
	serverId: string?, -- the reserved server, once the room has been sent there
	token: number, -- bumped on every start/cancel, so a stale countdown does nothing
	seq: number, -- the order rooms were made in: the oldest room without a lift gets the next free one
	lift: number?, -- the lift this room has (index into lifts), if any
	wantLift: number?, -- the lift whose button the host pressed to make the room
}

-- A lift of the ground floor: Map.Lobby.Interact.LiftCallButton<n> and LiftBoard<n>.
type Lift = { button: BasePart, prompt: ProximityPrompt, label: TextLabel?, room: Room? }

local rooms: { [string]: Room } = {} -- by id
local byCode: { [string]: Room } = {}
local roomOf: { [Player]: Room } = {}
local lifts: { Lift } = {}
local roomSeq = 0
local lastRequest: { [Player]: number } = {}
local teleportTries: { [Player]: number } = {}

local remotes: Folder
local viewEvent: RemoteEvent
local noticeEvent: RemoteEvent
local codeMap: MemoryStoreHashMap? = nil

local function notice(player: Player, text: string, style: string?)
	noticeEvent:FireClient(player, text, style or "info")
end

-- CROSS-SERVER CODES -----------------------------------------------------------------

-- Studio has no JobId to send anyone to, so codes stay local there.
local function crossServer(): boolean
	return codeMap ~= nil and game.JobId ~= ""
end

local function register(room: Room)
	if not crossServer() then
		return
	end
	task.spawn(function()
		local ok, err = pcall(function()
			(codeMap :: MemoryStoreHashMap):SetAsync(room.code, { job = game.JobId }, cfg.RoomCodeTTLSeconds)
		end)
		if not ok then
			warn("Lobby: could not register room code:", err)
		end
	end)
end

local function unregister(code: string)
	if not crossServer() then
		return
	end
	task.spawn(function()
		pcall(function()
			(codeMap :: MemoryStoreHashMap):RemoveAsync(code)
		end)
	end)
end

-- The JobId of the lobby server that has this code, or nil.
local function findRemote(code: string): string?
	if not crossServer() then
		return nil
	end
	local ok, entry = pcall(function()
		return (codeMap :: MemoryStoreHashMap):GetAsync(code)
	end)
	if ok and typeof(entry) == "table" and typeof(entry.job) == "string" and entry.job ~= game.JobId then
		return entry.job
	end
	return nil
end

local function newCode(): string
	local chars = cfg.CodeChars
	for _ = 1, 50 do
		local out = table.create(cfg.CodeLength)
		for i = 1, cfg.CodeLength do
			local k = math.random(1, #chars)
			out[i] = string.sub(chars, k, k)
		end
		local code = table.concat(out)
		if not byCode[code] then
			return code
		end
	end
	error("Lobby: no free room code")
end

-- Upper case, only code characters, the right length; nil if it cannot be a code.
local function cleanCode(text: any): string?
	if typeof(text) ~= "string" then
		return nil
	end
	local code = string.upper((string.gsub(text, "%s", "")))
	if #code ~= cfg.CodeLength then
		return nil
	end
	for i = 1, #code do
		if not string.find(cfg.CodeChars, string.sub(code, i, i), 1, true) then
			return nil
		end
	end
	return code
end

-- VIEWS -----------------------------------------------------------------------------

local function roomView(room: Room)
	local members = {}
	for _, p in room.members do
		table.insert(members, { userId = p.UserId, name = p.DisplayName })
	end
	return {
		id = room.id,
		code = room.code,
		hostId = room.host.UserId,
		private = room.private,
		max = room.max,
		state = room.state,
		startsAt = room.startsAt,
		members = members,
		lift = room.lift,
	}
end

local function publicRooms()
	local list = {}
	for _, room in rooms do
		if not room.private and room.state == "open" and #room.members < room.max then
			table.insert(list, {
				id = room.id,
				host = room.host.DisplayName,
				count = #room.members,
				max = room.max,
				lift = room.lift,
			})
		end
	end
	table.sort(list, function(a, b)
		return a.count > b.count
	end)
	return list
end

-- LIFTS -----------------------------------------------------------------------------
-- Which room has which lift, and what each lift shows. Called before every view goes out, so the
-- boards, the prompts and the panels always say the same thing.
--   * a room that is gone gives its lift back; rooms without one take the free lifts, oldest first
--     (a room made at a lift's own button gets that lift if it is free)
--   * the call button's attribute RoomId is set only while the lift's room is public, open and not
--     full: LobbyUI then asks to join it (ACTIONS.joinRoom checks it like any other join). A
--     private room's id is never put there.
local function updateLifts()
	if #lifts == 0 then
		return
	end
	for _, lift in lifts do
		local room = lift.room
		if room and rooms[room.id] ~= room then
			room.lift = nil
			lift.room = nil
		end
	end
	local waiting: { Room } = {}
	for _, room in rooms do
		if not room.lift then
			table.insert(waiting, room)
		end
	end
	table.sort(waiting, function(a, b)
		return a.seq < b.seq
	end)
	for _, room in waiting do
		local index: number? = nil
		local wanted = room.wantLift
		if wanted and lifts[wanted] and not lifts[wanted].room then
			index = wanted
		else
			for i, lift in lifts do
				if not lift.room then
					index = i
					break
				end
			end
		end
		if not index then
			break -- every lift is taken
		end
		lifts[index].room = room
		room.lift = index
	end
	for i, lift in lifts do
		local room = lift.room
		local joinable = room ~= nil and not room.private and room.state == "open" and #room.members < room.max
		lift.button:SetAttribute("RoomId", if joinable and room then room.id else nil)
		local text: string
		if not room then
			text = string.format("LIFT %d\nFREE", i)
			lift.prompt.ActionText = "Call the lift"
			lift.prompt.ObjectText = string.format("Lift %d to floor 13", i)
		elseif room.state ~= "open" then
			text = string.format("LIFT %d\nGOING UP", i)
			lift.prompt.ActionText = "Call the lift"
			lift.prompt.ObjectText = string.format("Lift %d is going up", i)
		else
			local who = if room.private then "PRIVATE ROOM" else room.host.DisplayName
			text = string.format("LIFT %d    %d/%d\n%s", i, #room.members, room.max, who)
			lift.prompt.ActionText = if joinable then "Join this room" else "Call the lift"
			lift.prompt.ObjectText = if room.private
				then string.format("Lift %d: a private room", i)
				else string.format("Lift %d: %s's room  %d/%d", i, room.host.DisplayName, #room.members, room.max)
		end
		if lift.label and lift.label.Text ~= text then
			lift.label.Text = text
		end
	end
end

local function pushAll()
	updateLifts()
	local list = publicRooms()
	local now = workspace:GetServerTimeNow()
	for _, p in Players:GetPlayers() do
		local room = roomOf[p]
		viewEvent:FireClient(p, { room = if room then roomView(room) else nil, rooms = list, now = now })
	end
end

-- ROOMS -----------------------------------------------------------------------------

local function closeRoom(room: Room)
	rooms[room.id] = nil
	if byCode[room.code] == room then
		byCode[room.code] = nil
	end
	unregister(room.code)
end

local function leaveRoom(player: Player)
	local room = roomOf[player]
	if not room then
		return
	end
	roomOf[player] = nil
	local i = table.find(room.members, player)
	if i then
		table.remove(room.members, i)
	end
	if #room.members == 0 then
		closeRoom(room)
		return
	end
	if room.host == player then
		room.host = room.members[1]
		if room.state == "starting" then -- only the host starts
			room.state = "open"
			room.startsAt = nil
			room.token += 1
		end
		for _, p in room.members do
			notice(p, room.host.DisplayName .. " is the host now.")
		end
	end
end

local function joinRoom(player: Player, room: Room): (boolean, string?)
	if roomOf[player] == room then
		return true
	end
	if room.state ~= "open" then
		return false, "That room is already leaving."
	end
	if #room.members >= room.max then
		return false, "That room is full."
	end
	leaveRoom(player)
	table.insert(room.members, player)
	roomOf[player] = room
	for _, p in room.members do
		if p ~= player then
			notice(p, player.DisplayName .. " joined the room.")
		end
	end
	return true
end

local function createRoom(player: Player, private: boolean, max: number, wantLift: number?): Room
	leaveRoom(player)
	roomSeq += 1
	local room: Room = {
		id = HttpService:GenerateGUID(false),
		code = newCode(),
		host = player,
		members = { player },
		max = max,
		private = private,
		state = "open",
		startsAt = nil,
		serverId = nil,
		token = 0,
		seq = roomSeq,
		lift = nil,
		wantLift = wantLift,
	}
	rooms[room.id] = room
	byCode[room.code] = room
	roomOf[player] = room
	register(room)
	return room
end

-- TELEPORT --------------------------------------------------------------------------

local function teleportOptions(room: Room): TeleportOptions
	local options = Instance.new("TeleportOptions")
	room.serverId = room.serverId or HttpService:GenerateGUID(false)
	options.ReservedServerId = room.serverId :: string -- the same id sends late retries to the same server
	local ids = {}
	for _, p in room.members do
		table.insert(ids, p.UserId)
	end
	options:SetTeleportData({ Flat404Room = { code = room.code, host = room.host.UserId, members = ids } })
	return options
end

local function sendRoom(room: Room)
	room.state = "teleporting"
	room.startsAt = nil
	pushAll()
	local members = table.clone(room.members)
	local options = teleportOptions(room)
	for _, p in members do
		teleportTries[p] = 1
	end
	local ok, err
	for attempt = 1, cfg.TeleportRetries do
		ok, err = pcall(function()
			TeleportService:TeleportAsync(game.PlaceId, members, options)
		end)
		if ok then
			break
		end
		task.wait(attempt)
	end
	if not ok then
		warn("Lobby: teleport failed:", err)
		room.state = "open"
		room.token += 1
		for _, p in room.members do
			teleportTries[p] = nil
			notice(p, "The lift is stuck. Press START to try again.", "warn")
		end
		pushAll()
	end
end

-- One member's teleport failed after it started: try again to the same server, then give up.
local function onTeleportFailed(player: Player, result: Enum.TeleportResult, message: string)
	local room = roomOf[player]
	local tries = teleportTries[player]
	if not room or not tries then
		return
	end
	local retry = tries < cfg.TeleportRetries
		and (result == Enum.TeleportResult.Flooded or result == Enum.TeleportResult.Failure)
	if retry then
		teleportTries[player] = tries + 1
		task.wait(tries)
		if player.Parent and roomOf[player] == room then
			local options = Instance.new("TeleportOptions")
			options.ReservedServerId = room.serverId :: string
			options:SetTeleportData({ Flat404Room = { code = room.code, host = room.host.UserId, members = { player.UserId } } })
			local ok = pcall(function()
				TeleportService:TeleportAsync(game.PlaceId, { player }, options)
			end)
			if ok then
				return
			end
		end
	end
	warn("Lobby: teleport of", player.Name, "failed:", result.Name, message)
	teleportTries[player] = nil
	-- whoever is still here can press START again; the room keeps its server, so they reach the others
	room.state = "open"
	room.token += 1
	notice(player, "Could not reach the flat. Press START to try again.", "warn")
	pushAll()
end

-- REQUESTS --------------------------------------------------------------------------

local function hostOf(player: Player): (Room?, string?)
	local room = roomOf[player]
	if not room then
		return nil, "You are not in a room."
	end
	if room.host ~= player then
		return nil, "Only the host can do that."
	end
	if room.state ~= "open" then
		return nil, "The room is already leaving."
	end
	return room
end

local function roomSize(n: any): number?
	if typeof(n) ~= "number" or n ~= n then
		return nil
	end
	n = math.floor(n)
	if n < 1 or n > cfg.MaxRoomSize then
		return nil
	end
	return n
end

local ACTIONS: { [string]: (Player, any) -> (boolean, string?) } = {}

-- arg: {private = boolean, max = number, lift = number?}  (lift: the one whose button was pressed)
ACTIONS.create = function(player, arg)
	local private = typeof(arg) == "table" and arg.private == true
	local max = roomSize(typeof(arg) == "table" and arg.max) or cfg.MaxRoomSize
	local wantLift: number? = nil
	local asked = typeof(arg) == "table" and arg.lift
	if typeof(asked) == "number" and asked == math.floor(asked) and lifts[asked] then
		wantLift = asked
	end
	local current = roomOf[player]
	if current and current.state ~= "open" then
		return false, "Your room is already leaving."
	end
	createRoom(player, private, max, wantLift)
	return true
end

ACTIONS.joinRoom = function(player, id)
	local room = typeof(id) == "string" and rooms[id]
	if not room or room.private then
		return false, "That room is gone."
	end
	return joinRoom(player, room)
end

ACTIONS.joinCode = function(player, text)
	local code = cleanCode(text)
	if not code then
		return false, "A room code is " .. cfg.CodeLength .. " letters and numbers."
	end
	local room = byCode[code]
	if room then
		return joinRoom(player, room)
	end
	local job = findRemote(code)
	if not job then
		return false, "No room with the code " .. code .. "."
	end
	if roomOf[player] and roomOf[player].state ~= "open" then
		return false, "Your room is already leaving."
	end
	-- the room is in another lobby server: go there, carrying the code (see onPlayerAdded)
	local options = Instance.new("TeleportOptions")
	options.ServerInstanceId = job
	options:SetTeleportData({ Flat404JoinCode = code })
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(game.PlaceId, { player }, options)
	end)
	if not ok then
		warn("Lobby: could not move to the room's server:", err)
		return false, "Could not reach that room. Try again."
	end
	return true, "Taking you to the room..."
end

ACTIONS.leave = function(player)
	local room = roomOf[player]
	if room and room.state == "teleporting" then
		return false, "The lift is already going up."
	end
	leaveRoom(player)
	return true
end

ACTIONS.setPrivate = function(player, private)
	local room, why = hostOf(player)
	if not room then
		return false, why
	end
	room.private = private == true
	return true
end

ACTIONS.setMax = function(player, n)
	local room, why = hostOf(player)
	if not room then
		return false, why
	end
	local max = roomSize(n)
	if not max or max < #room.members then
		return false, "The room has " .. #room.members .. " players in it."
	end
	room.max = max
	return true
end

ACTIONS.kick = function(player, userId)
	local room, why = hostOf(player)
	if not room then
		return false, why
	end
	local target = typeof(userId) == "number" and Players:GetPlayerByUserId(userId)
	if not target or target == player or roomOf[target] ~= room then
		return false, "They are not in your room."
	end
	leaveRoom(target)
	notice(target, "The host removed you from the room.", "warn")
	return true
end

ACTIONS.start = function(player)
	local room, why = hostOf(player)
	if not room then
		return false, why
	end
	room.state = "starting"
	room.token += 1
	room.startsAt = workspace:GetServerTimeNow() + cfg.StartCountdown
	local token = room.token
	task.delay(cfg.StartCountdown, function()
		if rooms[room.id] == room and room.state == "starting" and room.token == token then
			sendRoom(room)
		end
	end)
	return true
end

ACTIONS.cancel = function(player)
	local room = roomOf[player]
	if not room or room.host ~= player or room.state ~= "starting" then
		return false
	end
	room.state = "open"
	room.startsAt = nil
	room.token += 1
	return true
end

local function onRequest(player: Player, action: any, arg: any): (boolean, string?)
	if typeof(action) ~= "string" or not ACTIONS[action] then
		return false, "Unknown request."
	end
	local now = os.clock()
	if now - (lastRequest[player] or 0) < cfg.RequestCooldown then
		return false, "Slow down a little."
	end
	lastRequest[player] = now
	local ok, result, message = pcall(ACTIONS[action], player, arg)
	pushAll()
	if not ok then
		warn("Lobby: request", action, "failed:", result)
		return false, "Something went wrong. Try again."
	end
	return result, message
end

-- WORLD -----------------------------------------------------------------------------

local function setupLighting()
	Lighting.ClockTime = 20.6 -- just after dusk, tube lights on
	Lighting.Brightness = cfg.Brightness
	Lighting.Ambient = cfg.Ambient
	Lighting.OutdoorAmbient = cfg.OutdoorAmbient
	Lighting.EnvironmentDiffuseScale = 0.3
	Lighting.EnvironmentSpecularScale = 0.3
	Lighting.GlobalShadows = true
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
	atmosphere.Density = cfg.FogDensity
	atmosphere.Offset = 0.15
	atmosphere.Color = Color3.fromRGB(70, 76, 100)
	atmosphere.Decay = Color3.fromRGB(40, 36, 46)
	atmosphere.Glare = 0
	atmosphere.Haze = 1.4
	atmosphere.Parent = Lighting
	local grade = Lighting:FindFirstChild("HorrorGrade") :: ColorCorrectionEffect? or Instance.new("ColorCorrectionEffect")
	grade.Name = "HorrorGrade"
	grade.Saturation = -0.15
	grade.Contrast = 0.08
	grade.TintColor = Color3.fromRGB(235, 238, 255)
	grade.Parent = Lighting
	Storm.setupSky("Lobby")
end

-- Lights on the ground floor (lobby only: in the game the building's ground floor stays dark).
local function setupWorld(lobby: Instance)
	for _, part in lobby:GetDescendants() do
		if not part:IsA("BasePart") then
			continue
		end
		if part.Name == "TubeLight" then
			local light = Instance.new("SurfaceLight")
			light.Face = Enum.NormalId.Bottom
			light.Color = Color3.fromRGB(225, 240, 255)
			light.Brightness = cfg.TubeBrightness
			light.Range = cfg.TubeRange
			light.Angle = 120
			light.Shadows = true
			light.Parent = part
		elseif part.Name == "StreetLampHead" then
			local light = Instance.new("PointLight")
			light.Color = Color3.fromRGB(255, 170, 80)
			light.Brightness = cfg.StreetLampBrightness
			light.Range = cfg.StreetLampRange
			light.Shadows = true
			light.Parent = part
		elseif part.Name == "CabinBulb" then
			local light = Instance.new("PointLight")
			light.Color = Color3.fromRGB(255, 200, 130)
			light.Brightness = 1.2
			light.Range = 14
			light.Parent = part
		end
	end
	-- signs: every part in Lobby.Signs shows its own name (front face)
	local signs = lobby:FindFirstChild("Signs")
	for _, sign in if signs then signs:GetChildren() else {} do
		if sign:IsA("BasePart") then
			local gui = Instance.new("SurfaceGui")
			gui.Face = Enum.NormalId.Front
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 50
			gui.Parent = sign
			local label = Instance.new("TextLabel")
			label.Size = UDim2.fromScale(1, 1)
			label.BackgroundTransparency = 1
			label.Font = Enum.Font.GothamBold
			label.TextScaled = true
			label.TextColor3 = sign:GetAttribute("TextColor") or Color3.fromRGB(235, 225, 195)
			label.Text = sign:GetAttribute("Text") or sign.Name
			label.Parent = gui
		end
	end
	-- the lifts: each call button gets the prompt LobbyUI listens for (it opens the room panel, and
	-- joins the lift's room when the button says there is one to join), each board its writing
	local interact = lobby:FindFirstChild("Interact")
	local n = 1
	while interact do
		local button = interact:FindFirstChild("LiftCallButton" .. n)
		if not (button and button:IsA("BasePart")) then
			break
		end
		button:SetAttribute("Lift", n)
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "LiftPrompt"
		prompt.ActionText = "Call the lift"
		prompt.ObjectText = string.format("Lift %d to floor 13", n)
		prompt.MaxActivationDistance = cfg.LiftPromptDistance or 9
		prompt.RequiresLineOfSight = false
		prompt.Parent = button
		local label: TextLabel? = nil
		local board = interact:FindFirstChild("LiftBoard" .. n)
		if board and board:IsA("BasePart") then
			local gui = Instance.new("SurfaceGui")
			gui.Name = "LiftBoardGui"
			gui.Face = Enum.NormalId.Front
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 60
			gui.LightInfluence = 0 -- a lit display: readable in the dark parking
			gui.Parent = board
			local text = Instance.new("TextLabel")
			text.Size = UDim2.new(1, -16, 1, -8)
			text.Position = UDim2.fromOffset(8, 4)
			text.BackgroundTransparency = 1
			text.Font = Enum.Font.RobotoMono
			text.TextScaled = true
			text.TextColor3 = Color3.fromRGB(255, 184, 72) -- amber display
			text.Text = string.format("LIFT %d\nFREE", n)
			text.Parent = gui
			label = text
		end
		table.insert(lifts, { button = button, prompt = prompt, label = label, room = nil })
		n += 1
	end
end

-- START -----------------------------------------------------------------------------

function Lobby.start()
	remotes = Instance.new("Folder")
	remotes.Name = "LobbyRemotes"
	local request = Instance.new("RemoteFunction")
	request.Name = "Request"
	request.Parent = remotes
	viewEvent = Instance.new("RemoteEvent")
	viewEvent.Name = "View"
	viewEvent.Parent = remotes
	noticeEvent = Instance.new("RemoteEvent")
	noticeEvent.Name = "Notice"
	noticeEvent.Parent = remotes
	remotes.Parent = ReplicatedStorage

	local ok, map = pcall(function()
		return MemoryStoreService:GetHashMap("Flat404RoomCodes")
	end)
	codeMap = if ok then map else nil

	setupLighting()
	local lobby = workspace:WaitForChild("Map"):WaitForChild("Lobby")
	setupWorld(lobby)

	request.OnServerInvoke = onRequest
	TeleportService.TeleportInitFailed:Connect(onTeleportFailed)

	-- third person in the lobby (StarterPlayer is set to first person for the game). A spawn can put
	-- the StarterPlayer camera settings back on the player, so this runs again on every spawn.
	StarterPlayer.CameraMode = Enum.CameraMode.Classic
	StarterPlayer.CameraMinZoomDistance = cfg.CameraMinZoom
	StarterPlayer.CameraMaxZoomDistance = cfg.CameraMaxZoom
	local function thirdPerson(player: Player)
		player.CameraMode = Enum.CameraMode.Classic
		player.CameraMinZoomDistance = cfg.CameraMinZoom
		player.CameraMaxZoomDistance = cfg.CameraMaxZoom
	end

	local function onPlayerAdded(player: Player)
		thirdPerson(player)
		player.CharacterAdded:Connect(function(character)
			thirdPerson(player)
			local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
			if humanoid then
				humanoid.WalkSpeed = cfg.WalkSpeed
			end
		end)
		if player.Character then
			local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				humanoid.WalkSpeed = cfg.WalkSpeed
			end
		end
		-- moved here from another lobby server to join a room by its code
		local joined = pcall(function()
			local data = player:GetJoinData().TeleportData
			local code = typeof(data) == "table" and cleanCode(data.Flat404JoinCode)
			if code then
				local room = byCode[code]
				local okJoin, why = false, "That room is gone."
				if room then
					okJoin, why = joinRoom(player, room)
				end
				if not okJoin then
					task.delay(2, notice, player, why or "Could not join that room.", "warn")
				end
			end
		end)
		if not joined then
			warn("Lobby: could not read join data for", player.Name)
		end
		pushAll()
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		leaveRoom(player)
		lastRequest[player] = nil
		teleportTries[player] = nil
		pushAll()
	end)
	game:BindToClose(function()
		for _, room in rooms do
			unregister(room.code)
		end
	end)
	if RunService:IsStudio() then
		print("Lobby: Studio playtest. Room codes stay in this server; START teleports into a test server.")
	end
end

return Lobby
