-- PlayerService: per-player things the server must own.
--   * Phone torch light (made on the server so EVERY player sees your torch)
--   * Getting taken ("Downed" = you are inside the tape, see Tape.luau) and
--     being rewound back by a teammate holding Rewind at the Hall TV
--   * Where characters spawn
--   * Players walk through each other (collision group "Players"), so nobody can
--     block a teammate in a doorway or the passage during a chase
--
-- Player attributes used by other scripts:
--   TorchOn (bool), Downed (bool: taken into the tape), Hidden (bool), HideSpot (string), GraceUntil (number),
--   Carrying (string or nil: something held in both hands, e.g. "BrassPot"; no torch, no camera,
--   slow walk; set by the routine that hands it over)

local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local State = require(script.Parent:WaitForChild("State"))
local Hide = require(script.Parent:WaitForChild("Hide"))
local Noise = require(script.Parent:WaitForChild("Noise"))
local Tape = require(script.Parent:WaitForChild("Tape"))

local PlayerService = {}
PlayerService.DownedChanged = Instance.new("BindableEvent") -- fires (player, isDowned)

local PLAYER_GROUP = "Players"

local markers: Instance
local lastToggle: { [Player]: number } = {}
local takenFrom: { [Player]: CFrame } = {} -- where each taken player was standing
local takenOrder: { Player } = {} -- first taken = first in line for a rewind
local rewindPrompt: ProximityPrompt? = nil

local function getRoot(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- TORCH ------------------------------------------------------------------

-- The phone torch: a SpotLight "Torch" (the bright core) and "TorchSpill" (a wide, dim cone around
-- it) in Head.PhoneLight. Phone.luau moves the attachment to the player's hand in their own view.
local function getTorch(player: Player): { SpotLight }
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if not head then
		return {}
	end
	local cfg = Config.Phone
	local attachment = head:FindFirstChild("PhoneLight") :: Attachment?
	if not attachment then
		local newAttachment = Instance.new("Attachment")
		newAttachment.Name = "PhoneLight"
		newAttachment.Position = Vector3.new(0.3, -0.2, -0.7)
		for _, spec in { { "Torch", cfg.TorchBrightness, cfg.TorchRange, cfg.TorchAngle }, { "TorchSpill", cfg.TorchSpillBrightness, cfg.TorchSpillRange, cfg.TorchSpillAngle } } do
			local light = Instance.new("SpotLight")
			light.Name = spec[1]
			light.Color = cfg.TorchColor
			light.Brightness = spec[2]
			light.Range = spec[3]
			light.Angle = spec[4]
			light.Face = Enum.NormalId.Front
			light.Shadows = true
			light.Enabled = false
			light.Parent = newAttachment
		end
		newAttachment.Parent = head
		attachment = newAttachment
	end
	local lights = {}
	for _, child in (attachment :: Attachment):GetChildren() do
		if child:IsA("SpotLight") then
			table.insert(lights, child)
		end
	end
	return lights
end

function PlayerService.setTorch(player: Player, on: boolean)
	if on and (player:GetAttribute("Downed") or player:GetAttribute("Carrying")) then
		on = false
	end
	for _, light in getTorch(player) do
		light.Enabled = on
	end
	player:SetAttribute("TorchOn", on)
end

-- DOWNED / REVIVE ----------------------------------------------------------

function PlayerService.isDowned(player: Player): boolean
	return player:GetAttribute("Downed") == true
end

-- Players who are in the game and still standing.
function PlayerService.countStanding(): (number, number)
	local standing, total = 0, 0
	for _, player in Players:GetPlayers() do
		if player.Character then
			total += 1
			if not PlayerService.isDowned(player) then
				standing += 1
			end
		end
	end
	return standing, total
end

-- The Rewind prompt on the Hall TV always rewinds the player who was taken first.
local function nextToRewind(): Player?
	for _, p in takenOrder do
		if p.Parent and PlayerService.isDowned(p) then
			return p
		end
	end
	return nil
end

local function refreshRewindPrompt()
	local prompt = rewindPrompt
	if not prompt then
		return
	end
	local who = nextToRewind()
	prompt.Enabled = who ~= nil and State.get("Phase") == "Playing"
	if who then
		local ready = Tape.isReady(who)
		prompt.ObjectText = who.DisplayName .. (if ready then " (ready)" else "")
		prompt.HoldDuration = if ready then Config.Taken.RewindFastSeconds else Config.Taken.RewindHoldSeconds
	end
end

local function forget(player: Player)
	takenFrom[player] = nil
	local i = table.find(takenOrder, player)
	if i then
		table.remove(takenOrder, i)
	end
end

function PlayerService.revive(player: Player, by: Player?)
	if not PlayerService.isDowned(player) then
		return
	end
	Tape.release(player)
	local from = takenFrom[player]
	forget(player)
	player:SetAttribute("Downed", false)
	player:SetAttribute("GraceUntil", workspace:GetServerTimeNow() + Config.Taken.GraceSeconds)
	local root = getRoot(player)
	if root then
		if from then
			root.CFrame = from + Vector3.new(0, 0.5, 0)
		else
			local spawn = markers:FindFirstChild("Spawn_Hall") :: BasePart?
			if spawn then
				root.CFrame = spawn.CFrame + Vector3.new(0, 3, 0)
			end
		end
		root.Anchored = false
	end
	State.Remotes.Revived:FireClient(player)
	if by then
		State.notifyAll(by.DisplayName .. " rewound " .. player.DisplayName .. " out of the tape!", "info")
	end
	refreshRewindPrompt()
	PlayerService.DownedChanged:Fire(player, false)
end

-- Called by the ghost (or the no-look-back run) when she takes someone.
function PlayerService.down(player: Player, ghostModel: Model?)
	if PlayerService.isDowned(player) then
		return
	end
	if Hide.isHidden(player) then
		Hide.leave(player)
	end
	-- Drop whatever they carried (Items listens to DownedChanged) BEFORE moving them
	PlayerService.setTorch(player, false)
	player:SetAttribute("Downed", true)
	PlayerService.DownedChanged:Fire(player, true)

	local root = getRoot(player)
	if root then
		takenFrom[player] = root.CFrame
		root.Anchored = true -- frozen while the jumpscare plays
	end
	table.insert(takenOrder, player)
	State.Remotes.Caught:FireClient(player, ghostModel)
	State.notifyAll(player.DisplayName .. " was pulled into the tape!", "scare")
	-- Let the jumpscare play where it happened, then into the tape
	task.delay(1.6, function()
		if PlayerService.isDowned(player) and player.Character then
			Tape.take(player)
		end
	end)
	refreshRewindPrompt()
end

-- The Rewind prompt on the Hall TV. Rewinding is LOUD.
local function setupRewind(map: Instance)
	local screen = map:WaitForChild("Interact"):WaitForChild("TVScreen") :: BasePart
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RewindPrompt"
	prompt.ActionText = "Rewind"
	prompt.ObjectText = ""
	prompt.HoldDuration = Config.Taken.RewindHoldSeconds
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	-- R, not E: the TV screen has other prompts (the TV picture routine) on the same key
	prompt.KeyboardKeyCode = Enum.KeyCode.R
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	prompt.Parent = screen
	rewindPrompt = prompt

	local holdStart: { [Player]: number } = {}
	prompt.PromptButtonHoldBegan:Connect(function(player)
		holdStart[player] = os.clock()
		Noise.emit(screen.Position, Config.Taken.RewindNoise)
	end)
	prompt.Triggered:Connect(function(player)
		local started = holdStart[player]
		holdStart[player] = nil
		if PlayerService.isDowned(player) or player:GetAttribute("Hidden") or State.get("Phase") ~= "Playing" then
			return
		end
		-- The server times the hold itself, so a modified client can't skip it
		if not started or os.clock() - started < prompt.HoldDuration - Config.Player.ReviveHoldToleranceSeconds then
			return
		end
		local who = nextToRewind()
		if who then
			PlayerService.revive(who, player)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		holdStart[player] = nil
	end)
	Tape.Changed.Event:Connect(refreshRewindPrompt)
	State.Folder:GetAttributeChangedSignal("Phase"):Connect(refreshRewindPrompt)
end

-- SPAWNING ---------------------------------------------------------------

local function resetAttributes(player: Player)
	if takenFrom[player] or table.find(takenOrder, player) then
		forget(player)
		task.defer(refreshRewindPrompt)
	end
	player:SetAttribute("Carrying", nil)
	player:SetAttribute("TorchOn", false)
	player:SetAttribute("Downed", false)
	player:SetAttribute("Hidden", false)
	player:SetAttribute("HideSpot", nil)
	player:SetAttribute("GraceUntil", 0)
end

local function setPlayerGroup(inst: Instance)
	if inst:IsA("BasePart") then
		inst.CollisionGroup = PLAYER_GROUP
	end
end

local function onCharacterAdded(player: Player, character: Model)
	resetAttributes(player)
	for _, inst in character:GetDescendants() do
		setPlayerGroup(inst)
	end
	character.DescendantAdded:Connect(setPlayerGroup) -- accessories and tools load later
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.WalkSpeed = Config.Player.WalkSpeed
	-- Joined (or respawned) after the front door slammed? Start inside the flat.
	-- Roblox may still move a fresh character onto the corridor SpawnLocation
	-- after CharacterAdded, so check a few times and pull them in if they are
	-- standing on the corridor floor.
	if State.get("Phase") == "Playing" and State.get("LockedIn") then
		task.spawn(function()
			local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
			for _ = 1, 4 do
				task.wait(0.25)
				if not root or not character.Parent or not State.get("LockedIn") then
					return
				end
				local params = RaycastParams.new()
				params.FilterType = Enum.RaycastFilterType.Exclude
				params.FilterDescendantsInstances = { character }
				local hit = workspace:Raycast(root.Position, Vector3.new(0, -12, 0), params)
				local spawn = markers:FindFirstChild("Spawn_Hall") :: BasePart?
				local onCorridor = not hit or hit.Instance.Name == "Floor_Corridor" or hit.Instance:IsA("SpawnLocation")
				if spawn and onCorridor then
					character:PivotTo(spawn.CFrame + Vector3.new(math.random(-3, 3), 3, math.random(-3, 3)))
				end
			end
		end)
	end
	humanoid.Died:Connect(function()
		if player:GetAttribute("Downed") then
			PlayerService.DownedChanged:Fire(player, false)
		end
	end)
end

function PlayerService.respawnAll()
	for _, player in Players:GetPlayers() do
		resetAttributes(player)
		task.spawn(function()
			player:LoadCharacter()
		end)
	end
end

function PlayerService.init(map: Instance)
	markers = map:WaitForChild("Markers")
	if not PhysicsService:IsCollisionGroupRegistered(PLAYER_GROUP) then
		PhysicsService:RegisterCollisionGroup(PLAYER_GROUP)
	end
	PhysicsService:CollisionGroupSetCollidable(PLAYER_GROUP, PLAYER_GROUP, false)
	setupRewind(map)

	local function onPlayerAdded(player: Player)
		resetAttributes(player)
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
		if player.Character then
			onCharacterAdded(player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastToggle[player] = nil
		forget(player)
		PlayerService.DownedChanged:Fire(player, false)
		task.defer(refreshRewindPrompt)
	end)

	State.Remotes.TorchToggle.OnServerEvent:Connect(function(player, on)
		if typeof(on) ~= "boolean" then
			return
		end
		-- Ignore spam (more than ~6 toggles per second)
		local now = os.clock()
		if now - (lastToggle[player] or 0) < 0.15 then
			return
		end
		lastToggle[player] = now
		PlayerService.setTorch(player, on)
	end)
end

return PlayerService
