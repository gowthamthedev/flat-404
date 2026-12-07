-- PlayerService: per-player things the server must own.
--   * Phone torch light (made on the server so EVERY player sees your torch)
--   * Getting caught ("Downed" = dead) and reviving back at the hall
--   * Robux revive via Developer Product (Config.Player.ReviveProductId; 0 = free for testing;
--     owner sets it in Creator Dashboard -> the game -> Monetization -> Developer Products)
--   * Where characters spawn
--   * Players walk through each other (collision group "Players"), so nobody can
--     block a teammate in a doorway or the passage during a chase
--
-- Player attributes used by other scripts:
--   TorchOn (bool), Downed (bool), Hidden (bool), HideSpot (string), GraceUntil (number),
--   Carrying (string or nil: something held in both hands, e.g. "BrassPot"; no torch, no camera,
--   slow walk; set by the routine that hands it over)

local MarketplaceService = game:GetService("MarketplaceService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local SoundUtil = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SoundUtil"))
local State = require(script.Parent:WaitForChild("State"))
local Hide = require(script.Parent:WaitForChild("Hide"))
local BodyMove = require(script.Parent:WaitForChild("BodyMove"))

local PlayerService = {}
PlayerService.DownedChanged = Instance.new("BindableEvent") -- fires (player, isDowned)

local PLAYER_GROUP = "Players"

local markers: Instance
local lastToggle: { [Player]: number } = {}
local lastReviveRequest: { [Player]: number } = {}
local reviveCredits: { [Player]: number } = {}
local grantedPurchases: { [string]: boolean } = {}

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

function PlayerService.revive(player: Player, by: Player?)
	if not PlayerService.isDowned(player) then
		return
	end
	BodyMove.cancel(player) -- (revived while still falling)
	player:SetAttribute("CaughtUntil", nil)
	player:SetAttribute("Downed", false)
	player:SetAttribute("GraceUntil", workspace:GetServerTimeNow() + Config.Player.ReviveGraceSeconds)
	local character = player.Character
	local root = getRoot(player)
	if root then
		root.Anchored = false
		root.AssemblyLinearVelocity = Vector3.zero
	end
	local spawn = markers and markers:FindFirstChild("Spawn_Hall") :: BasePart?
	if character and spawn then
		character:PivotTo(spawn.CFrame + Vector3.new(0, 3, 0))
	elseif root then
		local pos = root.Position
		root.CFrame = CFrame.new(pos.X, pos.Y + 2.5, pos.Z)
	end
	State.Remotes.Revived:FireClient(player)
	State.notifyAll(player.DisplayName .. " came back!", "info")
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
	player:SetAttribute("Struggling", nil)
	player:SetAttribute("StruggleProgress", nil)
	player:SetAttribute("StruggleUntil", nil)
	player:SetAttribute("StunUntil", nil)
	player:SetAttribute("LampGraceUntil", nil)
	player:SetAttribute("Downed", true)

	local root = getRoot(player)
	if root then
		-- Lay the body on the floor
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { player.Character :: Model }
		local hit = workspace:Raycast(root.Position, Vector3.new(0, -12, 0), params)
		local floorY = if hit then hit.Position.Y else root.Position.Y - 3
		root.AssemblyLinearVelocity = Vector3.zero
		root.Anchored = true
		local lyingCF = CFrame.new(root.Position.X, floorY + 1, root.Position.Z) * CFrame.Angles(math.rad(-90), 0, 0)
		-- Seen by everybody (it was a body suddenly lying there): she lifts them off the floor facing
		-- her, they hang and kick (Movement.luau, while CaughtUntil lasts), she lets them fall.
		local c = Config.Catch or {}
		local liftSeconds, hangSeconds = c.LiftSeconds or 0.3, c.HangSeconds or 0.6
		if (c.LiftStuds or 1.6) > 0 and liftSeconds > 0 then
			local at = root.Position
			local faced = root.CFrame
			local ghostAt = ghostModel and ghostModel:GetPivot().Position
			if ghostAt then
				local toward = Vector3.new(ghostAt.X - at.X, 0, ghostAt.Z - at.Z)
				if toward.Magnitude > 0.05 then
					faced = CFrame.lookAt(at, at + toward)
				end
			end
			local lifted = (faced + Vector3.new(0, c.LiftStuds or 1.6, 0)) * CFrame.Angles(math.rad(c.LiftTiltDegrees or 14), 0, 0)
			player:SetAttribute("CaughtUntil", workspace:GetServerTimeNow() + liftSeconds + hangSeconds)
			BodyMove.run(player, root, {
				{ cf = lifted, seconds = liftSeconds, style = Enum.EasingStyle.Back, direction = Enum.EasingDirection.Out, hold = hangSeconds },
				{ cf = lyingCF, seconds = c.DropSeconds or 0.32, style = Enum.EasingStyle.Quad, direction = Enum.EasingDirection.In },
			})
			SoundUtil.playOnce(root, "Gasp", { Volume = c.GaspVolume or 0.9, RollOffMinDistance = 8, RollOffMaxDistance = 60 })
		else
			root.CFrame = lyingCF
		end
	end

	State.Remotes.Caught:FireClient(player, ghostModel)
	State.notifyAll(player.DisplayName .. " was taken by her!", "scare")
	PlayerService.DownedChanged:Fire(player, true)
end

-- SPAWNING ---------------------------------------------------------------

local function resetAttributes(player: Player)
	player:SetAttribute("TorchOn", false)
	player:SetAttribute("CaughtUntil", nil)
	player:SetAttribute("Downed", false)
	player:SetAttribute("GraceUntil", 0)
	player:SetAttribute("StunUntil", nil)
	player:SetAttribute("Struggling", nil)
	player:SetAttribute("StruggleProgress", nil)
	player:SetAttribute("StruggleUntil", nil)
	player:SetAttribute("LampGraceUntil", nil)
	Hide.release(player)
end

local function setPlayerGroup(inst: Instance)
	if inst:IsA("BasePart") then
		inst.CollisionGroup = PLAYER_GROUP
	end
end

local function onCharacterAdded(player: Player, character: Model)
	resetAttributes(player)
	if State.get("Phase") == "Playing" then
		player:SetAttribute("GraceUntil", workspace:GetServerTimeNow() + (Config.Catch and Config.Catch.GraceSeconds or 5))
	end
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
		lastReviveRequest[player] = nil
		reviveCredits[player] = nil
		PlayerService.DownedChanged:Fire(player, false)
	end)

	-- Crouching (player attribute Crouching): slower and lower, quieter steps (Footsteps.luau) and
	-- harder for her to see (Ghost.luau, Config.Ghost.CrouchSightFactor). The client moves the body;
	-- the server only keeps the attribute, and never while down or hiding.
	local lastCrouch: { [Player]: number } = {}
	local function setCrouch(player: Player, on: boolean)
		if on and (player:GetAttribute("Downed") == true or player:GetAttribute("Hidden") == true) then
			on = false
		end
		player:SetAttribute("Crouching", if on then true else nil)
	end
	local crouchRemote = State.Remotes.Crouch
	if crouchRemote then -- (nil if State.luau's push has not landed yet)
		crouchRemote.OnServerEvent:Connect(function(player, on)
			if typeof(on) ~= "boolean" then
				return
			end
			local now = os.clock()
			if now - (lastCrouch[player] or 0) < 0.15 then
				return
			end
			lastCrouch[player] = now
			setCrouch(player, on)
		end)
	end
	local function watchCrouch(player: Player)
		for _, attribute in { "Downed", "Hidden" } do
			player:GetAttributeChangedSignal(attribute):Connect(function()
				if player:GetAttribute(attribute) == true then
					setCrouch(player, false)
				end
			end)
		end
		player.CharacterAdded:Connect(function()
			setCrouch(player, false)
		end)
	end
	for _, player in Players:GetPlayers() do
		watchCrouch(player)
	end
	Players.PlayerAdded:Connect(watchCrouch)
	Players.PlayerRemoving:Connect(function(player)
		lastCrouch[player] = nil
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

	MarketplaceService.ProcessReceipt = function(receipt)
		local ok, decision = pcall(function(): Enum.ProductPurchaseDecision
			if Config.Player.ReviveProductId == 0 or receipt.ProductId ~= Config.Player.ReviveProductId then
				return Enum.ProductPurchaseDecision.NotProcessedYet
			end
			local player = Players:GetPlayerByUserId(receipt.PlayerId)
			if not player then
				return Enum.ProductPurchaseDecision.NotProcessedYet
			end
			if grantedPurchases[receipt.PurchaseId] then
				return Enum.ProductPurchaseDecision.PurchaseGranted
			end
			if PlayerService.isDowned(player) and State.get("Phase") == "Playing" then
				PlayerService.revive(player)
			else
				reviveCredits[player] = (reviveCredits[player] or 0) + 1
				State.notify(player, "Revive saved. It will be used the next time you press REVIVE.", "info")
			end
			grantedPurchases[receipt.PurchaseId] = true
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end)
		if not ok then
			warn("ProcessReceipt failed:", decision)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		return decision
	end

	State.Remotes.ReviveRequest.OnServerEvent:Connect(function(player)
		local now = os.clock()
		if now - (lastReviveRequest[player] or 0) < 1 then
			return
		end
		lastReviveRequest[player] = now
		if not PlayerService.isDowned(player) or State.get("Phase") ~= "Playing" then
			return
		end
		local credits = reviveCredits[player] or 0
		if credits > 0 then
			reviveCredits[player] = if credits > 1 then credits - 1 else nil
			PlayerService.revive(player)
		elseif Config.Player.ReviveProductId == 0 then
			PlayerService.revive(player)
		else
			local ok, err = pcall(function()
				MarketplaceService:PromptProductPurchase(player, Config.Player.ReviveProductId)
			end)
			if not ok then
				warn("PromptProductPurchase failed:", err)
			end
		end
	end)
end

return PlayerService
