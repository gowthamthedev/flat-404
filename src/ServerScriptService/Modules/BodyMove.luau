-- BodyMove: a player's anchored body is carried through a few poses, for everyone to see.
--
-- Hiding and being caught used to be one teleport each: the body was simply somewhere else, lying
-- down. The playtesters asked for both to be seen happening ("crouching into the bed", "when the
-- ghost catches someone it should be visible for the other players", 2026-12-07). The server tweens
-- the anchored HumanoidRootPart from pose to pose (TweenService: no loop of ours runs), which every
-- client sees; the limbs' own motion is added on each client by Movement.luau from the attributes
-- the callers set.
--
-- One move per player at a time: a new one, or BodyMove.cancel, stops the one that is running, and
-- a stopped move never runs its `done`. Used by Hide.luau (in and out of a hiding spot) and
-- PlayerService.luau (caught: lifted, then dropped).

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local BodyMove = {}

export type Step = { cf: CFrame, seconds: number, style: Enum.EasingStyle?, direction: Enum.EasingDirection?, hold: number? }

local token: { [Player]: number } = {}
local running: { [Player]: Tween } = {}

function BodyMove.cancel(player: Player)
	token[player] = (token[player] or 0) + 1
	local tween = running[player]
	if tween then
		running[player] = nil
		tween:Cancel()
	end
end

function BodyMove.isMoving(player: Player): boolean
	return running[player] ~= nil
end

-- Carry `root` through `steps` in order (`hold` = seconds to stay at a step's pose before the
-- next), then call `done`. The root must be anchored and is left anchored.
function BodyMove.run(player: Player, root: BasePart, steps: { Step }, done: (() -> ())?)
	BodyMove.cancel(player)
	local mine = token[player]
	local index = 0
	local function nextStep()
		if token[player] ~= mine or not root.Parent then
			return
		end
		index += 1
		local step = steps[index]
		if not step then
			running[player] = nil
			if done then
				done()
			end
			return
		end
		local info = TweenInfo.new(
			math.max(step.seconds, 0.03),
			step.style or Enum.EasingStyle.Sine,
			step.direction or Enum.EasingDirection.InOut
		)
		local tween = TweenService:Create(root, info, { CFrame = step.cf })
		running[player] = tween
		tween.Completed:Once(function(state)
			if state ~= Enum.PlaybackState.Completed or token[player] ~= mine then
				return
			end
			if step.hold and step.hold > 0 then
				task.delay(step.hold, nextStep)
			else
				nextStep()
			end
		end)
		tween:Play()
	end
	nextStep()
end

Players.PlayerRemoving:Connect(function(player)
	BodyMove.cancel(player)
	token[player] = nil
end)

return BodyMove
