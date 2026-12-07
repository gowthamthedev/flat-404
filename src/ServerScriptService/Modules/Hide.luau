-- Hide: hiding spots (under the cot, inside the beero, behind the chest,
-- behind the bathroom drum, behind the hall curtain, under the dining table,
-- in the kitchen cupboard, under the study cot). Hidden players are invisible to the ghost...
-- unless she SAW you hide (see Ghost.luau, "Extract"), or she checks a spot near a noise.
-- Then she searches it: her hand reaches in and you must HOLD YOUR BREATH (Hide.search).
-- Breath is tracked here on the server; the client (ClientModules/Breath.luau) only says
-- "holding" / "not holding" through the Breath remote.
--
-- Player attributes written here: Hidden, HideSpot, BreathSearch (a search is on),
-- HandIn (her hand is in right now), Breath (0..1 left, only during a search).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local Reach = require(Shared:WaitForChild("Reach"))
local State = require(script.Parent:WaitForChild("State"))
local BodyMove = require(script.Parent:WaitForChild("BodyMove"))

local Hide = {}

type Spot = {
	name: string,
	label: string,
	furniture: BasePart,
	pose: BasePart,
	exit: BasePart,
	prompt: ProximityPrompt,
	occupant: Player?,
}

local SPOT_DEFS = {
	{ name = "Cot", furniture = "Cot", label = "Hide under the cot" },
	{ name = "Beero", furniture = "Beero", label = "Hide in the beero" },
	{ name = "Chest", furniture = "StoreChest", label = "Hide behind the chest" },
	{ name = "Bath", furniture = "BathDrum", label = "Hide behind the drum" },
	{ name = "Curtain", furniture = "HallCurtain", label = "Hide behind the curtain" },
	{ name = "Dining", furniture = "DiningHide", label = "Hide under the table" },
	{ name = "Counter", furniture = "KitchenCupboard", label = "Hide in the cupboard" },
	{ name = "StudyCot", furniture = "StudyCot", label = "Hide under the small cot" },
}

local spots: { [string]: Spot } = {}
local holding: { [Player]: boolean } = {} -- is this player holding their breath (client says)
local activeSearch: { [Player]: number } = {} -- token per active Hide.search so stale calls cannot clear newer ones
local enteredAt: { [Player]: number } = {} -- os.clock() when player entered their current hiding spot

local function getRoot(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function refresh(spot: Spot)
	if spot.occupant then
		spot.prompt.ActionText = "Leave"
		spot.prompt.ObjectText = "Someone is hiding"
	else
		spot.prompt.ActionText = "Hide"
		spot.prompt.ObjectText = spot.label
	end
end

function Hide.isHidden(player: Player): boolean
	return player:GetAttribute("Hidden") == true
end

function Hide.getEnteredAt(player: Player): number?
	if not Hide.isHidden(player) then
		return nil
	end
	return enteredAt[player]
end

function Hide.getHiddenPlayers(): { Player }
	local list = {}
	for _, spot in spots do
		if spot.occupant then
			table.insert(list, spot.occupant)
		end
	end
	return list
end

-- Where the ghost should go to pull a player out of their hiding spot.
function Hide.getExitPosition(player: Player): Vector3?
	local name = player:GetAttribute("HideSpot")
	local spot = name and spots[name]
	return if spot and spot.occupant == player then spot.exit.Position else nil
end

local function clearSearch(player: Player)
	player:SetAttribute("BreathSearch", false)
	player:SetAttribute("HandIn", false)
	player:SetAttribute("Breath", nil)
end

-- Clear an aborted or errored search cleanly without moving the player.
function Hide.abortSearch(player: Player)
	activeSearch[player] = nil
	holding[player] = nil
	if player.Parent then
		clearSearch(player)
	end
end

-- The player hiding nearest to `pos` (their spot's exit within `radius` studs), or nil.
function Hide.occupantNear(pos: Vector3, radius: number): Player?
	local best, bestDist = nil, radius
	for _, spot in spots do
		if spot.occupant then
			local d = (Vector3.new(spot.exit.Position.X, 0, spot.exit.Position.Z) - Vector3.new(pos.X, 0, pos.Z)).Magnitude
			if d <= bestDist then
				best, bestDist = spot.occupant, d
			end
		end
	end
	return best
end

-- Where her hand goes in (the furniture), so she can face it.
function Hide.getSpotPosition(player: Player): Vector3?
	local name = player:GetAttribute("HideSpot")
	local spot = name and spots[name]
	return if spot and spot.occupant == player then spot.furniture.Position else nil
end

-- She searches `player`'s hiding spot: `reaches` times her hand comes in.
-- While it is in you must hold your breath; between reaches, breathe.
-- `shouldStop` (optional) is asked between reaches: true = she gives up early
-- (a teammate made a noise somewhere else). `isGone` (optional) is asked every step: true = she
-- is not standing there any more (she caught someone who walked into her, the night ended), so
-- the search ends at once and finds nobody. Yields. Returns true if she found you.
function Hide.search(player: Player, reaches: number, shouldStop: (() -> boolean)?, isGone: (() -> boolean)?): boolean
	local cfg = Config.Breath
	local name = player:GetAttribute("HideSpot")
	local spot = name and spots[name]
	if not spot or spot.occupant ~= player then
		return false
	end
	local token = (activeSearch[player] or 0) + 1
	activeSearch[player] = token

	local maxSeconds = cfg.MaxSeconds or 5
	local recoverPerSecond = cfg.RecoverPerSecond or 2
	local reachSeconds = cfg.ReachSeconds or 3
	local gapSeconds = cfg.GapSeconds or 1.3
	local reactSeconds = cfg.ReactSeconds or 0.6
	local totalReaches = math.max(1, reaches or cfg.Reaches or 2)

	local breath = maxSeconds
	local found = false
	holding[player] = nil -- a stale "holding" from the last search must not drain this one
	player:SetAttribute("BreathSearch", true)
	player:SetAttribute("Breath", 1)
	-- "Start holding within ReactSeconds" is measured here, but the player only sees her hand
	-- after their network delay and answers after it again: give them that time back.
	-- (the "or" values: Config is edited in Studio by more than one person; a missing key must not break her)
	local ping = player:GetNetworkPing()
	if ping ~= ping or ping < 0 then
		ping = 0
	end
	local react = reactSeconds + math.clamp(ping, 0, cfg.PingSlackMaxSeconds or 0.4)
	local warnSeconds = cfg.WarnSeconds or 1.2

	local function stillHere(): boolean
		return activeSearch[player] == token
			and player.Parent ~= nil
			and spot.occupant == player
			and not (isGone ~= nil and isGone())
	end
	-- One 0.1 s step of breathing. handInFor = seconds her hand has been in (nil = it is out).
	local function step(handInFor: number?): number
		local dt = task.wait(0.1)
		-- Breath only drains while her hand is in AND you hold, and comes back whenever her hand is out:
		-- "hold while her hand is in" is the whole rule (holding the whole time is fine too).
		if handInFor and holding[player] then
			breath -= dt
		elseif not handInFor then
			breath = math.min(maxSeconds, breath + recoverPerSecond * dt)
		end
		if breath <= 0 then
			found = true -- you gasped
		elseif handInFor and handInFor > react and not holding[player] then
			found = true -- you breathed with her hand right there
		end
		if stillHere() then
			player:SetAttribute("Breath", math.max(0, breath / maxSeconds))
		end
		return dt
	end

	-- She is at the spot. A moment to get ready (the client shows the bar and the button):
	-- without it the first reach came in the same instant as the warning.
	local ready = 0
	while ready < warnSeconds and not found and stillHere() do
		ready += step(nil)
	end

	for i = 1, totalReaches do
		if found or not stillHere() then
			break
		end
		player:SetAttribute("HandIn", true)
		SoundUtil.playOnce(spot.furniture, "HandReach", { Volume = 0.9, RollOffMaxDistance = 30 })
		SoundUtil.playOnce(spot.furniture, "HandReachGlass", {
			Volume = (Config.Audio :: any).HandReachGlassVolume or 0.5,
			RollOffMaxDistance = 30,
		})
		local t = 0
		while t < reachSeconds and not found and stillHere() do
			t += step(t)
		end
		if stillHere() then
			player:SetAttribute("HandIn", false)
		end
		if found or i == totalReaches or not stillHere() then
			break
		end
		t = 0
		while t < gapSeconds and not found and stillHere() do
			t += step(nil)
		end
		if found or (shouldStop and shouldStop()) then
			break
		end
	end

	local caught = found and stillHere()
	if activeSearch[player] == token then
		activeSearch[player] = nil
		holding[player] = nil
		if player.Parent then
			clearSearch(player)
		end
	end
	if caught then
		SoundUtil.playOnce(spot.furniture, "Gasp", { Volume = 1, RollOffMaxDistance = 40 })
	end
	return caught
end

-- GETTING IN AND OUT, SEEN ---------------------------------------------------------------------
-- The body ducks at the spot's exit and slides to its pose (and the other way coming out) instead
-- of jumping there: BodyMove tweens the anchored root, Movement.luau folds the legs on every
-- client while the player attribute HideDuck is set. Hidden is set at once on the way in and
-- cleared at once on the way out, so what the ghost may see is decided exactly as before; only
-- the picture takes a moment. Tunables: Config.HideMove.
local function moveCfg(key: string, default: number): number
	local t = (Config :: any).HideMove
	return if typeof(t) == "table" and typeof(t[key]) == "number" then t[key] else default
end

-- Is the spot one you lie in (under a cot, a table, in the low cupboard)?
local function lying(spot: Spot): boolean
	return spot.pose.CFrame.UpVector.Y < 0.5
end

-- Where the body is at the spot's exit, on its way in or out: ducked and leaning toward a lying
-- spot, upright in front of a standing one.
local function doorstep(spot: Spot): CFrame
	local exit = spot.exit.Position
	local floorY = exit.Y - spot.exit.Size.Y / 2
	local toward = Vector3.new(spot.pose.Position.X - exit.X, 0, spot.pose.Position.Z - exit.Z)
	if toward.Magnitude < 0.05 then
		toward = Vector3.new(0, 0, -1)
	end
	if lying(spot) then
		local at = Vector3.new(exit.X, floorY + moveCfg("DuckHeight", 1.9), exit.Z)
		return CFrame.lookAt(at, at + toward) * CFrame.Angles(-math.rad(moveCfg("DuckLeanDegrees", 35)), 0, 0)
	end
	local at = Vector3.new(exit.X, floorY + 3, exit.Z)
	return CFrame.lookAt(at, at + toward)
end

local function moveIn(player: Player, root: BasePart, spot: Spot)
	local step = doorstep(spot)
	local walk = math.clamp((root.Position - step.Position).Magnitude / moveCfg("ApproachSpeed", 16), 0.12, moveCfg("ApproachMaxSeconds", 0.4))
	local low = lying(spot)
	player:SetAttribute("HideDuck", if low then true else nil)
	BodyMove.run(player, root, {
		{ cf = step, seconds = walk, style = Enum.EasingStyle.Quad, direction = Enum.EasingDirection.Out },
		{ cf = spot.pose.CFrame, seconds = if low then moveCfg("SlideSeconds", 0.55) else moveCfg("StepInSeconds", 0.35) },
	}, function()
		player:SetAttribute("HideDuck", nil)
	end)
end

-- Out of the spot to standing at its exit, then free to walk.
local function moveOut(player: Player, root: BasePart, spot: Spot)
	local low = lying(spot)
	player:SetAttribute("HideDuck", if low then true else nil)
	local stand = spot.exit.CFrame + Vector3.new(0, 3, 0)
	BodyMove.run(player, root, {
		{ cf = doorstep(spot), seconds = if low then moveCfg("SlideSeconds", 0.55) else moveCfg("StepInSeconds", 0.35) },
		{ cf = stand, seconds = moveCfg("StandSeconds", 0.25), style = Enum.EasingStyle.Quad, direction = Enum.EasingDirection.Out },
	}, function()
		player:SetAttribute("HideDuck", nil)
		-- (she may have her hands on this player by now: then the body is hers to hold)
		if root.Parent and not player:GetAttribute("Downed") and not player:GetAttribute("Struggling") and not Hide.isHidden(player) then
			root.Anchored = false
		end
	end)
end

local function stopMove(player: Player)
	BodyMove.cancel(player)
	player:SetAttribute("HideDuck", nil)
end

-- Clear hiding spot ownership and attributes without teleporting the character (for respawns / resets).
function Hide.release(player: Player)
	stopMove(player)
	local hadSpot = false
	for _, spot in spots do
		if spot.occupant == player then
			spot.occupant = nil
			refresh(spot)
			hadSpot = true
		end
	end
	if hadSpot then
		local root = getRoot(player)
		if root and root.Anchored and not player:GetAttribute("Downed") then
			root.Anchored = false
		end
	end
	activeSearch[player] = nil
	holding[player] = nil
	enteredAt[player] = nil
	player:SetAttribute("Hidden", false)
	player:SetAttribute("HideSpot", nil)
	player:SetAttribute("SearchIncoming", nil)
	clearSearch(player)
end

-- `seen` = the player comes out by themselves (the prompt, the COME OUT button): the body crawls
-- out. Everything else (she drags them out, they are caught, they die, the night resets) puts the
-- body at the exit at once, as it always did.
function Hide.leave(player: Player, seen: boolean?)
	stopMove(player)
	for _, spot in spots do
		if spot.occupant == player then
			spot.occupant = nil
			refresh(spot)
			local root = getRoot(player)
			if root and seen and root.Anchored then
				moveOut(player, root, spot)
			elseif root then
				root.Anchored = false
				root.CFrame = spot.exit.CFrame + Vector3.new(0, 3, 0)
			end
		end
	end
	activeSearch[player] = nil
	holding[player] = nil
	enteredAt[player] = nil
	player:SetAttribute("Hidden", false)
	player:SetAttribute("HideSpot", nil)
	player:SetAttribute("SearchIncoming", nil)
	clearSearch(player)
end

function Hide.enter(player: Player, spot: Spot)
	if spot.occupant or Hide.isHidden(player) or player:GetAttribute("Downed") then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = getRoot(player)
	if not root or not humanoid or humanoid.Health <= 0 then
		return
	end
	Hide.release(player)
	spot.occupant = player
	enteredAt[player] = os.clock()
	refresh(spot)
	root.AssemblyLinearVelocity = Vector3.zero
	root.Anchored = true
	player:SetAttribute("Hidden", true)
	player:SetAttribute("HideSpot", spot.name)
	moveIn(player, root, spot)
end

function Hide.resetAll()
	for _, spot in spots do
		if spot.occupant then
			Hide.leave(spot.occupant)
		end
	end
end

function Hide.init(map: Instance)
	-- The COME OUT button / E key while hidden (HUD.luau): works wherever you look
	State.Remotes.LeaveHide.OnServerEvent:Connect(function(player)
		if Hide.isHidden(player) then
			Hide.leave(player, true)
		end
	end)
	local interact = map:WaitForChild("Interact")
	local markers = map:WaitForChild("Markers")
	for _, def in SPOT_DEFS do
		local furniture = interact:WaitForChild(def.furniture) :: BasePart
		local prompt = Instance.new("ProximityPrompt")
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.MaxActivationDistance = 7
		prompt.RequiresLineOfSight = false
		prompt.Parent = furniture

		local spot: Spot = {
			name = def.name,
			label = def.label,
			furniture = furniture,
			pose = markers:WaitForChild("Hide_" .. def.name) :: BasePart,
			exit = markers:WaitForChild("HideExit_" .. def.name) :: BasePart,
			prompt = prompt,
			occupant = nil,
		}
		spots[def.name] = spot
		refresh(spot)

		prompt.Triggered:Connect(function(player)
			if spot.occupant == player then
				Hide.leave(player, true)
			elseif not Reach.allowed(player, prompt) then
				return -- through a wall (the cot from the corridor), or too far: not from there
			elseif spot.occupant then
				State.notify(player, "Someone is already hiding here!", "warn")
			elseif State.get("Phase") == "Playing" then
				Hide.enter(player, spot)
			end
		end)
	end

	local Players = game:GetService("Players")
	local function watch(player: Player)
		local function watchCharacter(character: Model)
			local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 5) :: Humanoid?
			if humanoid then
				humanoid.Died:Connect(function()
					if Hide.isHidden(player) then
						Hide.leave(player)
					end
				end)
			end
		end
		player.CharacterAdded:Connect(watchCharacter)
		if player.Character then
			task.spawn(watchCharacter, player.Character)
		end
		player.CharacterRemoving:Connect(function()
			if Hide.isHidden(player) then
				Hide.leave(player)
			else
				Hide.release(player)
			end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end

	State.Remotes.Breath.OnServerEvent:Connect(function(player, isHolding)
		if typeof(isHolding) == "boolean" then
			holding[player] = isHolding
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		activeSearch[player] = nil
		holding[player] = nil
		enteredAt[player] = nil
		for _, spot in spots do
			if spot.occupant == player then
				spot.occupant = nil
				refresh(spot)
			end
		end
	end)
end

return Hide
