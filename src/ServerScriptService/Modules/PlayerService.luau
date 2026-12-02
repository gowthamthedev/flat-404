-- PlayerService: per-player things the server must own.
--   * Phone torch light (made on the server so EVERY player sees your torch)
--   * Getting caught ("Downed") and being revived by a teammate
--   * Where characters spawn
--
-- Player attributes used by other scripts:
--   TorchOn (bool), Downed (bool), Hidden (bool), HideSpot (string), GraceUntil (number)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local State = require(script.Parent:WaitForChild("State"))
local Hide = require(script.Parent:WaitForChild("Hide"))

local PlayerService = {}
PlayerService.DownedChanged = Instance.new("BindableEvent") -- fires (player, isDowned)

local markers: Instance
local lastToggle: { [Player]: number } = {}

local function getRoot(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- TORCH ------------------------------------------------------------------

local function getTorch(player: Player): (Attachment?, SpotLight?)
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if not head then
		return nil, nil
	end
	local attachment = head:FindFirstChild("PhoneLight") :: Attachment?
	if not attachment then
		local newAttachment = Instance.new("Attachment")
		newAttachment.Name = "PhoneLight"
		newAttachment.Position = Vector3.new(0.3, -0.2, -0.7)
		local light = Instance.new("SpotLight")
		light.Name = "Torch"
		light.Color = Color3.fromRGB(255, 244, 214)
		light.Brightness = Config.Phone.TorchBrightness
		light.Range = Config.Phone.TorchRange
		light.Angle = Config.Phone.TorchAngle
		light.Face = Enum.NormalId.Front
		light.Shadows = true
		light.Enabled = false
		light.Parent = newAttachment
		newAttachment.Parent = head
		attachment = newAttachment
	end
	return attachment, (attachment :: Attachment):FindFirstChild("Torch") :: SpotLight?
end

function PlayerService.setTorch(player: Player, on: boolean)
	if on and player:GetAttribute("Downed") then
		on = false
	end
	local _, light = getTorch(player)
	if light then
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

function PlayerService.revive(player: Player, by: Player?)
	if not PlayerService.isDowned(player) then
		return
	end
	player:SetAttribute("Downed", false)
	player:SetAttribute("GraceUntil", workspace:GetServerTimeNow() + 3)
	local root = getRoot(player)
	if root then
		local prompt = root:FindFirstChild("RevivePrompt")
		if prompt then
			prompt:Destroy()
		end
		local pos = root.Position
		root.CFrame = CFrame.new(pos.X, pos.Y + 2.5, pos.Z)
		root.Anchored = false
	end
	State.Remotes.Revived:FireClient(player)
	if by then
		State.notifyAll(by.DisplayName .. " revived " .. player.DisplayName .. "!", "info")
	end
	PlayerService.DownedChanged:Fire(player, false)
end

-- Called by the ghost when she catches someone.
function PlayerService.down(player: Player, ghostModel: Model?)
	if PlayerService.isDowned(player) then
		return
	end
	if Hide.isHidden(player) then
		Hide.leave(player)
	end
	PlayerService.setTorch(player, false)
	player:SetAttribute("Downed", true)

	local root = getRoot(player)
	if root then
		-- Lay the body on the floor
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { player.Character :: Model }
		local hit = workspace:Raycast(root.Position, Vector3.new(0, -12, 0), params)
		local floorY = if hit then hit.Position.Y else root.Position.Y - 3
		root.Anchored = true
		root.CFrame = CFrame.new(root.Position.X, floorY + 1, root.Position.Z) * CFrame.Angles(math.rad(-90), 0, 0)

		-- Teammates hold E on you to revive
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "RevivePrompt"
		prompt.ActionText = "Revive"
		prompt.ObjectText = player.DisplayName
		prompt.HoldDuration = Config.Player.ReviveHoldSeconds
		prompt.MaxActivationDistance = 8
		prompt.RequiresLineOfSight = false
		prompt.Parent = root
		prompt.Triggered:Connect(function(by)
			if by ~= player and not PlayerService.isDowned(by) and not by:GetAttribute("Hidden") then
				PlayerService.revive(player, by)
			end
		end)
	end

	State.Remotes.Caught:FireClient(player, ghostModel)
	State.notifyAll(player.DisplayName .. " was taken by her!", "scare")
	PlayerService.DownedChanged:Fire(player, true)
end

-- SPAWNING ---------------------------------------------------------------

local function resetAttributes(player: Player)
	player:SetAttribute("TorchOn", false)
	player:SetAttribute("Downed", false)
	player:SetAttribute("Hidden", false)
	player:SetAttribute("HideSpot", nil)
	player:SetAttribute("GraceUntil", 0)
end

local function onCharacterAdded(player: Player, character: Model)
	resetAttributes(player)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.WalkSpeed = Config.Player.WalkSpeed
	-- Joined (or respawned) after the front door slammed? Start inside the flat.
	if State.get("Phase") == "Playing" and State.get("LockedIn") then
		task.defer(function()
			local spawn = markers:FindFirstChild("Spawn_Hall") :: BasePart?
			if spawn and character.Parent then
				character:PivotTo(spawn.CFrame + Vector3.new(math.random(-3, 3), 3, math.random(-3, 3)))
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
		PlayerService.DownedChanged:Fire(player, false)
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
