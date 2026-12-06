-- GhostPose: moves the bones of Mohini's rigged body on this screen.
-- Her body (ReplicatedStorage.Assets.Props.MohiniRig, made by blender/ai_rig.py) is one skinned
-- mesh with bones: Root > Hips > Spine > Chest > Neck > Head, and Chest > Shoulder > UpperArm >
-- Forearm > Hand on each side (_R is her right hand, +X when she faces -Z). Roblox does not
-- replicate bone poses, so every client runs this; the server (Ghost.luau) only sets attributes
-- on her model:
--   Rigged       true when her body has these bones
--   Twitch       Vector3 (radians: pitch, yaw, roll about her own axes) + TwitchUntil (server
--                time): her head jerks to the angle, holds it, then eases back
--   ReachAt      Vector3 (world) while she chases someone close: her right arm reaches for it,
--                the left lifts a little (Config.Ghost.Pose.Reach)
--   Manifest + BrainState "Vanished": she has just caught someone; both arms are thrown at ReachAt
--                (her victim) and her head drops forward (Config.Ghost.Pose.Lunge)
-- Always: the chest rocks slowly, the hanging arms drift and the head drifts a little.
-- Every rotation here is given in her model's axes and turns a bone about its own joint.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local cfg = Config.Ghost.Pose
local twitchCfg = Config.Ghost.Twitch

local GhostPose = {}

local TAU = 2 * math.pi
local NEEDED = { "Chest", "Head", "UpperArm_R", "Forearm_R", "Hand_R", "UpperArm_L", "Forearm_L", "Hand_L" }

type Arm = { upper: Bone, fore: Bone, hand: Bone, upperToFore: CFrame, foreToHand: CFrame, phase: number }
type Rig = {
	model: Model,
	order: { Bone }, -- parents before children
	bones: { [string]: Bone },
	right: Arm,
	left: Arm,
	twitch: Vector3,
	twitchStamp: number,
	reach: number,
	lunge: number,
	point: Vector3?, -- where the hands reach, relative to the model pivot (smoothed)
}

local rigs: { [Model]: Rig } = {}

-- Rotation that turns direction a towards b, by at most maxAngle, times share (0..1).
local function turnToward(a: Vector3, b: Vector3, maxAngle: number, share: number): CFrame
	local axis = a:Cross(b)
	if share <= 0 or axis.Magnitude < 1e-5 then
		return CFrame.identity
	end
	local angle = math.acos(math.clamp(a:Dot(b), -1, 1))
	return CFrame.fromAxisAngle(axis.Unit, math.min(angle, maxAngle) * share)
end

local function bind(model: Model): Rig?
	if not model.PrimaryPart then
		return nil -- wait for PrimaryPart (Root) to replicate before binding
	end
	local bones: { [string]: Bone } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("Bone") then
			bones[d.Name] = d
		end
	end
	for _, name in NEEDED do
		if not bones[name] then
			return nil -- not replicated yet, or not the rigged body
		end
	end
	local order: { Bone } = {}
	local queue: { Bone } = {}
	for _, bone in bones do
		local parent = bone.Parent
		if parent and not parent:IsA("Bone") then
			table.insert(queue, bone)
		end
	end
	while #queue > 0 do
		local bone = table.remove(queue, 1) :: Bone
		table.insert(order, bone)
		for _, child in bone:GetChildren() do
			if child:IsA("Bone") then
				table.insert(queue, child)
			end
		end
	end
	local function arm(side: string, phase: number): Arm
		local upper, fore, hand = bones["UpperArm_" .. side], bones["Forearm_" .. side], bones["Hand_" .. side]
		return {
			upper = upper,
			fore = fore,
			hand = hand,
			upperToFore = if fore.Parent == upper then fore.CFrame else upper.WorldCFrame:ToObjectSpace(fore.WorldCFrame),
			foreToHand = if hand.Parent == fore then hand.CFrame else fore.WorldCFrame:ToObjectSpace(hand.WorldCFrame),
			phase = phase,
		}
	end
	return {
		model = model,
		order = order,
		bones = bones,
		right = arm("R", 0),
		left = arm("L", 2.1),
		twitch = Vector3.zero,
		twitchStamp = 0,
		reach = 0,
		lunge = 0,
		point = nil,
	}
end

-- Turns for one arm: sway while hanging, and reaching towards rig.point by `share`.
local function armTurns(rig: Rig, a: Arm, upperBase: CFrame, share: number, t: number, turns: { [Bone]: CFrame })
	local sway = math.rad(cfg.SwayDegrees) * (1 - share)
	local hang = CFrame.Angles(
		sway * math.sin(TAU * t / cfg.SwaySeconds + a.phase),
		0,
		sway * 0.5 * math.sin(TAU * t / (cfg.SwaySeconds * 1.37) + a.phase)
	)
	local upper = hang
	local fore = CFrame.identity
	local point = rig.point
	if point and share > 0.001 then
		local r = cfg.Reach
		local forePos = (upperBase * a.upperToFore).Position
		local handPos = (upperBase * a.upperToFore * a.foreToHand).Position
		local upperDiff = forePos - upperBase.Position
		local foreDiff = handPos - forePos
		if upperDiff.Magnitude > 1e-4 and foreDiff.Magnitude > 1e-4 then
			local upperDir = upperDiff.Unit
			local foreDir = foreDiff.Unit
			local shoulder = upperBase.Position
			-- each hand aims beside the point, so the arms stay apart instead of crossing
			local want = point + Vector3.new(shoulder.X * r.HandSpread, 0, 0) - shoulder
			if want.Magnitude > 0.1 then
				upper = turnToward(upperDir, want.Unit, math.rad(r.MaxDegrees), share) * hang
				-- straighten the elbow: the forearm turns onto the line of the upper arm
				local upperNow = upper:VectorToWorldSpace(upperDir)
				local foreNow = upper:VectorToWorldSpace(foreDir)
				fore = turnToward(foreNow, upperNow, math.pi, share * r.Straighten)
			end
		end
	end
	turns[a.upper] = upper
	turns[a.fore] = fore
end

local function pose(rig: Rig, dt: number, t: number, serverNow: number)
	local model = rig.model
	local pivot = model:GetPivot()
	local camera = workspace.CurrentCamera
	if camera and (camera.CFrame.Position - pivot.Position).Magnitude > cfg.MaxDistance then
		return
	end

	-- head twitch (a jerk to the server's angle, held, then eased back)
	local stamp = model:GetAttribute("TwitchUntil")
	local angles = model:GetAttribute("Twitch")
	if typeof(stamp) == "number" and typeof(angles) == "Vector3" and stamp ~= rig.twitchStamp then
		rig.twitchStamp = stamp
		rig.twitch = angles
	elseif serverNow >= rig.twitchStamp then
		rig.twitch = rig.twitch:Lerp(Vector3.zero, math.min(1, dt * twitchCfg.ReturnSpeed))
	end

	-- reaching and the caught lunge
	local reachAt = model:GetAttribute("ReachAt")
	local caught = model:GetAttribute("Manifest") == true and model:GetAttribute("BrainState") == "Vanished"
	local r = cfg.Reach
	if typeof(reachAt) == "Vector3" then
		local target = pivot:PointToObjectSpace(reachAt)
		if model:GetAttribute("BrainState") == "Search" then
			-- feeling around inside your hiding spot: the hand sweeps side to side and pats down
			local g = cfg.Search
			target += Vector3.new(
				math.sin(t * g.SweepSpeed) * g.SweepWidth,
				math.abs(math.sin(t * g.SweepSpeed * 1.7)) * g.PatHeight - g.PatHeight,
				math.sin(t * g.SweepSpeed * 0.6) * g.SweepDepth
			)
		end
		rig.point = if rig.point then rig.point:Lerp(target, math.min(1, dt * r.Follow)) else target
		rig.reach = math.min(1, rig.reach + dt * r.EaseIn)
	else
		rig.reach = math.max(0, rig.reach - dt * r.EaseOut)
		if rig.reach <= 0 then
			rig.point = nil
		end
	end
	if caught then
		rig.lunge = math.min(1, rig.lunge + dt * cfg.Lunge.EaseIn)
	else
		rig.lunge = math.max(0, rig.lunge - dt * r.EaseOut)
	end

	-- searching a hiding spot: she bends over it, head down
	local sc = cfg.Search
	local stoop = (rig :: any).stoop or 0
	if model:GetAttribute("BrainState") == "Search" then
		stoop = math.min(1, stoop + dt * sc.EaseSpeed)
	else
		stoop = math.max(0, stoop - dt * sc.EaseSpeed)
	end
	;(rig :: any).stoop = stoop

	local turns: { [Bone]: CFrame } = {}
	local breath = math.rad(cfg.BreathDegrees) * math.sin(TAU * t / cfg.BreathSeconds)
	turns[rig.bones.Chest] = CFrame.Angles(breath + math.rad(sc.ChestPitch) * stoop, 0, 0)
	local drift = math.rad(cfg.HeadDriftDegrees)
	turns[rig.bones.Head] = CFrame.Angles(rig.twitch.X, rig.twitch.Y, rig.twitch.Z)
		* CFrame.Angles(
			drift * math.sin(TAU * t / cfg.HeadDriftSeconds) + math.rad(cfg.Lunge.HeadPitch) * rig.lunge + math.rad(sc.HeadPitch) * stoop,
			drift * math.sin(TAU * t / (cfg.HeadDriftSeconds * 1.6) + 1),
			drift * 0.6 * math.sin(TAU * t / (cfg.HeadDriftSeconds * 0.8) + 2)
		)
	local share = math.max(rig.reach, rig.lunge)
	-- her wrist twists and claws while she feels around your spot
	if stoop > 0.01 and rig.reach > 0.01 then
		local w = math.rad(sc.WristDegrees) * math.min(stoop, rig.reach)
		turns[rig.right.hand] = CFrame.Angles(w * math.sin(t * 5.3), w * 0.6 * math.sin(t * 3.1), w * math.sin(t * 4.2 + 1))
	end

	-- walk the bones from the root out: each one keeps its parent's motion, then turns about its joint
	local posed: { [Bone]: CFrame } = {}
	for _, bone in rig.order do
		local parent = bone.Parent
		local base: CFrame
		if parent and parent:IsA("Bone") and posed[parent] then
			base = posed[parent] * bone.CFrame
		elseif parent and parent:IsA("BasePart") then
			base = pivot:ToObjectSpace(parent.CFrame) * bone.CFrame
		else
			base = pivot:ToObjectSpace(bone.WorldCFrame)
		end
		if bone == rig.right.upper then
			armTurns(rig, rig.right, base, share, t, turns)
		elseif bone == rig.left.upper then
			armTurns(rig, rig.left, base, math.max(rig.reach * r.OtherArm, rig.lunge), t, turns)
		end
		local turn = turns[bone]
		if turn then
			posed[bone] = CFrame.new(base.Position) * turn * base.Rotation
			bone.Transform = base.Rotation:Inverse() * turn * base.Rotation
		else
			posed[bone] = base
			bone.Transform = CFrame.identity
		end
	end
end

function GhostPose.init()
	CollectionService:GetInstanceRemovedSignal("Ghost"):Connect(function(inst)
		rigs[inst :: Model] = nil
	end)

	local nextBindTry = 0 -- a new ghost is bound within a second, once her bones have arrived
	RunService.RenderStepped:Connect(function(dt)
		local t = os.clock()
		if t >= nextBindTry then
			nextBindTry = t + 1
			for _, inst in CollectionService:GetTagged("Ghost") do
				if inst:IsA("Model") and not rigs[inst] and inst:GetAttribute("Rigged") == true then
					rigs[inst] = bind(inst)
				end
			end
		end
		local serverNow = workspace:GetServerTimeNow()
		for model, rig in rigs do
			if model.Parent then
				pose(rig, dt, t, serverNow)
			else
				rigs[model] = nil
			end
		end
	end)
end

return GhostPose
