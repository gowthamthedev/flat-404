-- Movement: walking is quiet, running (Shift) is fast but LOUD - the ghost
-- hears it (the server checks your real speed). Stamina limits running.
-- Carrying something in both hands (player
-- attribute Carrying, the brass pot) is slower still and you cannot run: the server spills it
-- if you move faster.
-- Also keeps the view steady while you hide (see applyHidden below).
-- Crouch (C / Left Ctrl / right stick click / the CROUCH button, press again to stand): slow and
-- low. The server keeps the player attribute Crouching (quieter steps, harder for her to see); this
-- client lowers its own body (HipHeight, which the others see as a lower body) and view, and every
-- client folds the legs of every crouching character (crouchPose below), because nothing else
-- would: there is no crouch animation asset, so it is done on the joints, after the animations.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ContextActionService = game:GetService("ContextActionService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local player = Players.LocalPlayer
local cfg = Config.Player

local Movement = {}

local wantsSprint = false
local stamina = cfg.StaminaSeconds
local exhausted = false

local crouching = false -- what this player asked for
local crouchAmount = 0 -- 0 standing .. 1 down, eased
local standingHip: { [Humanoid]: number } = setmetatable({}, { __mode = "k" }) :: any
local poseAmount: { [Player]: number } = {} -- every player's eased crouch, for the legs

local function setCrouch(on: boolean)
	if crouching == on then
		return
	end
	crouching = on
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = remotes and remotes:FindFirstChild("Crouch")
	if remote and remote:IsA("RemoteEvent") then
		remote:FireServer(on)
	end
end

-- Fold the legs and lean a little: R15 joints, turned after the animation has set them (Stepped),
-- so walking still plays on top. `amount` 0..1. A turn about +X swings a hanging limb forward:
-- thigh forward, shin back twice as far, foot flat again. Measured in Studio (2026-12-06): 45
-- degrees lifts the feet by 0.375 of the standing HipHeight, which is how far the body is lowered.
local LEG_JOINTS = {
	{ part = "LeftUpperLeg", joint = "LeftHip", turn = 1 },
	{ part = "RightUpperLeg", joint = "RightHip", turn = 1 },
	{ part = "LeftLowerLeg", joint = "LeftKnee", turn = -2 },
	{ part = "RightLowerLeg", joint = "RightKnee", turn = -2 },
	{ part = "LeftFoot", joint = "LeftAnkle", turn = 1 },
	{ part = "RightFoot", joint = "RightAnkle", turn = 1 },
}

-- A character's joints are Motor6Ds or, on newer avatars, AnimationConstraints (the owner's is:
-- checking only for Motor6D folded nothing). Both have Transform, which the Animator writes each
-- frame for the joints its animations drive. The fold is multiplied onto that after the animation
-- step (Stepped). A joint the Animator did not touch this frame still holds what was written last
-- frame, so that is recognised and the fold is put on the remembered animation pose instead of on
-- top of itself.
local jointBase: { [Instance]: CFrame } = setmetatable({}, { __mode = "k" }) :: any
local jointWritten: { [Instance]: CFrame } = setmetatable({}, { __mode = "k" }) :: any
local posed: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function turnJoint(joint: any, turn: CFrame)
	local current: CFrame = joint.Transform
	local base = if jointWritten[joint] == current then jointBase[joint] else current
	jointBase[joint] = base
	joint.Transform = base * turn
	jointWritten[joint] = joint.Transform -- read back: exactly what it holds now
end

local function findJoint(character: Model, partName: string, jointName: string): Instance?
	local part = character:FindFirstChild(partName)
	local joint = part and part:FindFirstChild(jointName)
	if joint and (joint:IsA("Motor6D") or joint:IsA("AnimationConstraint")) then
		return joint
	end
	return nil
end

local function crouchPose(character: Model, amount: number)
	if amount <= 0.001 and not posed[character] then
		return -- standing, and nothing of ours on its joints
	end
	posed[character] = amount > 0.001 -- (one last pass at 0 hands the joints back clean)
	local fold = math.rad(cfg.CrouchLegDegrees or 45) * amount
	for _, leg in LEG_JOINTS do
		local joint = findJoint(character, leg.part, leg.joint)
		if joint then
			turnJoint(joint, CFrame.Angles(fold * leg.turn, 0, 0))
		end
	end
	local waist = findJoint(character, "UpperTorso", "Waist")
	if waist then
		turnJoint(waist, CFrame.Angles(-math.rad(cfg.CrouchLeanDegrees or 14) * amount, 0, 0))
	end
end

-- SOMEBODY HIDING ------------------------------------------------------------------------------
-- A hidden character is anchored in its spot, and from across the room it looked like a dropped
-- doll (playtest, 2026-12-06: "when someone hides make it show little movement"). On every client
-- it now breathes, shifts its arms and legs a little, and trembles; the tremble grows while her
-- hand is in the spot (the player attribute BreathSearch). Same joints, same turnJoint as the
-- crouch, so the two never stack on one joint. `breath`, `shift`, `shiver` = how much of each a
-- joint takes; `seed` keeps the joints (and, with the player's UserId, the players) out of step.
local HIDE_JOINTS = {
	{ part = "UpperTorso", joint = "Waist", breath = 1, shift = 0.15, shiver = 0.5, seed = 1.3 },
	{ part = "Head", joint = "Neck", breath = -0.5, shift = 0.5, shiver = 0.8, seed = 4.1 },
	{ part = "LeftUpperArm", joint = "LeftShoulder", breath = 0.3, shift = 0.7, shiver = 1, seed = 7.7 },
	{ part = "RightUpperArm", joint = "RightShoulder", breath = 0.3, shift = 0.7, shiver = 1, seed = 11.2 },
	{ part = "LeftUpperLeg", joint = "LeftHip", breath = 0, shift = 1, shiver = 0.8, seed = 15.9 },
	{ part = "RightUpperLeg", joint = "RightHip", breath = 0, shift = 1, shiver = 0.8, seed = 19.4 },
	{ part = "LeftLowerLeg", joint = "LeftKnee", breath = 0, shift = -0.8, shiver = 0.5, seed = 23.6 },
	{ part = "RightLowerLeg", joint = "RightKnee", breath = 0, shift = -0.8, shiver = 0.5, seed = 27.1 },
}
local hideAmount: { [Player]: number } = {}
local hidePosed: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function hidePose(character: Model, other: Player, amount: number, now: number)
	if amount <= 0.001 and not hidePosed[character] then
		return -- not hiding, and nothing of ours on its joints
	end
	hidePosed[character] = amount > 0.001 -- (one last pass at 0 hands the joints back clean)
	local t = now + (other.UserId % 97) * 0.61
	local scared = if other:GetAttribute("BreathSearch") == true then cfg.HideSearchShiverScale or 2.2 else 1
	local breath = math.sin(t * math.pi * 2 * (cfg.HideBreathHz or 0.38)) * math.rad(cfg.HideBreathDegrees or 2.4)
	local shiftBy = math.rad(cfg.HideShiftDegrees or 5)
	local shiverBy = math.rad(cfg.HideShiverDegrees or 1.3) * scared
	for _, j in HIDE_JOINTS do
		local joint = findJoint(character, j.part, j.joint)
		if joint then
			-- (math.noise runs about -0.5 .. 0.5: doubled to -1 .. 1)
			local shift = math.noise(t * (cfg.HideShiftHz or 0.3), j.seed) * 2
			local shiver = math.noise(t * (cfg.HideShiverHz or 9), j.seed + 50) * 2
			local pitch = (breath * j.breath + shift * shiftBy * j.shift + shiver * shiverBy * j.shiver) * amount
			local roll = shiver * shiverBy * j.shiver * 0.6 * amount
			turnJoint(joint, CFrame.Angles(pitch, 0, roll))
		end
	end
end

-- SOMEBODY CAUGHT ------------------------------------------------------------------------------
-- The server lifts a caught player off the floor and drops them (PlayerService.down). While the
-- player attribute CaughtUntil (server time) lasts, every client makes the body fight: both
-- hands at the throat, the head thrown back, the legs kicking. Config.Catch.
local CAUGHT_JOINTS = {
	{ part = "LeftUpperArm", joint = "LeftShoulder", arms = 1, kick = 0.15, phase = 0 },
	{ part = "RightUpperArm", joint = "RightShoulder", arms = 1, kick = 0.15, phase = 1.9 },
	{ part = "LeftLowerArm", joint = "LeftElbow", arms = 0.7, kick = 0.1, phase = 0.7 },
	{ part = "RightLowerArm", joint = "RightElbow", arms = 0.7, kick = 0.1, phase = 2.6 },
	{ part = "Head", joint = "Neck", arms = 0.14, kick = 0.12, phase = 1.1 },
	{ part = "LeftUpperLeg", joint = "LeftHip", arms = 0, kick = 1, phase = 0 },
	{ part = "RightUpperLeg", joint = "RightHip", arms = 0, kick = 1, phase = math.pi },
	{ part = "LeftLowerLeg", joint = "LeftKnee", arms = 0, kick = -0.9, phase = 0.9 },
	{ part = "RightLowerLeg", joint = "RightKnee", arms = 0, kick = -0.9, phase = math.pi + 0.9 },
}
local caughtAmount: { [Player]: number } = {}
local caughtPosed: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function caughtPose(character: Model, amount: number, now: number)
	if amount <= 0.001 and not caughtPosed[character] then
		return
	end
	caughtPosed[character] = amount > 0.001 -- (one last pass at 0 hands the joints back clean)
	local c = (Config :: any).Catch or {}
	local arms = math.rad(c.ArmsUpDegrees or 130) * amount
	local kick = math.rad(c.KickDegrees or 26) * amount
	local beat = now * math.pi * 2 * (c.KickHz or 5)
	for _, j in CAUGHT_JOINTS do
		local joint = findJoint(character, j.part, j.joint)
		if joint then
			local swing = math.sin(beat + j.phase)
			-- (a knee only folds one way: its kick is the upper half of the wave)
			if j.kick < 0 then
				swing = -math.abs(swing)
			end
			turnJoint(joint, CFrame.Angles(arms * j.arms + swing * kick * math.abs(j.kick), 0, 0))
		end
	end
end

-- For the phone's own buttons (TouchControls.luau).
function Movement.setSprint(on: boolean)
	wantsSprint = on
end

function Movement.toggleCrouch()
	setCrouch(not crouching)
end

function Movement.isCrouching(): boolean
	return crouching
end

function Movement.init(hud: any)
	ContextActionService:BindAction("Sprint", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			wantsSprint = true
		elseif inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel then
			wantsSprint = false
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.LeftShift, Enum.KeyCode.ButtonL3) -- (the phone's RUN button is TouchControls.luau's)

	ContextActionService:BindAction("Crouch", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			setCrouch(not crouching)
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.C, Enum.KeyCode.LeftControl, Enum.KeyCode.ButtonR3)

	-- every crouching character's legs, on every client (the joints do not replicate)
	RunService.Stepped:Connect(function(_, dt)
		local rate = dt / math.max(cfg.CrouchSeconds or 0.18, 0.01)
		for _, other in Players:GetPlayers() do
			local want = if other:GetAttribute("Crouching") == true then 1 else 0
			if other == player then
				want = if crouching then 1 else 0 -- no wait for the server's echo
			end
			if other:GetAttribute("HideDuck") == true then
				want = 1 -- ducking in or out of a spot you lie in (Hide.luau): the same folded legs
			end
			local amount = poseAmount[other] or 0
			amount += math.clamp(want - amount, -rate, rate)
			poseAmount[other] = amount
			local hideWant = if other:GetAttribute("Hidden") == true then 1 else 0
			local hideRate = dt / math.max(cfg.HideMotionSeconds or 0.5, 0.01)
			local hidden = hideAmount[other] or 0
			hidden += math.clamp(hideWant - hidden, -hideRate, hideRate)
			hideAmount[other] = hidden
			local caughtUntil = other:GetAttribute("CaughtUntil")
			local caughtWant = if typeof(caughtUntil) == "number" and workspace:GetServerTimeNow() < caughtUntil then 1 else 0
			local caught = caughtAmount[other] or 0
			caught += math.clamp(caughtWant - caught, -dt / 0.12, dt / 0.12)
			caughtAmount[other] = caught
			local character = other.Character
			if character then
				crouchPose(character, amount)
				hidePose(character, other, hidden, os.clock())
				caughtPose(character, caught, os.clock())
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(other)
		poseAmount[other] = nil
		hideAmount[other] = nil
		caughtAmount[other] = nil
	end)

	RunService.RenderStepped:Connect(function(dt)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not humanoid then
			return
		end

		local stunned = (player:GetAttribute("StunUntil") or 0) > workspace:GetServerTimeNow()
			or player:GetAttribute("Struggling") == true
		local moving = humanoid.MoveDirection.Magnitude > 0.1
		local carrying = player:GetAttribute("Carrying") ~= nil
		local sprinting = not stunned and wantsSprint and moving and not exhausted and not carrying
		-- running, hiding, being held or down: on your feet (or the floor) again
		if crouching and (sprinting or stunned or player:GetAttribute("Hidden") == true or player:GetAttribute("Downed") == true) then
			setCrouch(false)
		end

		if sprinting then
			stamina = math.max(0, stamina - dt)
			if stamina <= 0 then
				exhausted = true -- must recover a bit before running again
			end
		else
			stamina = math.min(cfg.StaminaSeconds, stamina + cfg.StaminaRegenPerSecond * dt)
			if exhausted and stamina >= cfg.StaminaSeconds * 0.4 then
				exhausted = false
			end
		end

		local speed = cfg.WalkSpeed
		if stunned then
			speed = 0
		elseif carrying then
			speed = cfg.CarryWalkSpeed

		elseif sprinting then
			speed = cfg.SprintSpeed
		end
		if crouching and not stunned then
			speed = math.min(speed, cfg.CrouchSpeed or 5)
		end
		humanoid.WalkSpeed = speed

		-- the body and the view go down together (other players see the lower body)
		local hip = standingHip[humanoid]
		if hip == nil then
			hip = humanoid.HipHeight
			standingHip[humanoid] = hip
		end
		local rate = dt / math.max(cfg.CrouchSeconds or 0.18, 0.01)
		crouchAmount += math.clamp((if crouching then 1 else 0) - crouchAmount, -rate, rate)
		if player:GetAttribute("Hidden") ~= true then
			humanoid.HipHeight = hip * (1 - (cfg.CrouchDropFraction or 0.375) * crouchAmount)
			humanoid.CameraOffset = Vector3.new(0, -(cfg.CrouchCameraDrop or 0.7) * crouchAmount, 0)
		end
		hud.setStamina(stamina / cfg.StaminaSeconds)
	end)

	player.CharacterAdded:Connect(function()
		stamina = cfg.StaminaSeconds
		exhausted = false
		crouching = false -- (the server clears the attribute on a new character too)
		crouchAmount = 0
	end)

	-- Hiding: the server pins your body in the hiding pose (often lying down under a cot).
	-- Left alone, the humanoid keeps trying to stand up and, in first person, keeps turning the
	-- body to face the camera; on a pinned body both shake the view hard. So while hidden it
	-- doesn't balance (PlatformStand) or turn with the camera (AutoRotate); you can still look around.
	local function applyHidden()
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not humanoid then
			return
		end
		local hidden = player:GetAttribute("Hidden") == true
		humanoid.PlatformStand = hidden
		humanoid.AutoRotate = not hidden
	end
	player:GetAttributeChangedSignal("Hidden"):Connect(applyHidden)
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("Humanoid")
		applyHidden()
	end)
	applyHidden()
end

return Movement
