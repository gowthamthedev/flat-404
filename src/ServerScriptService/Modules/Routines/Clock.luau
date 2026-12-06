-- Routine "Set the wall clock" (Hall). The pendulum clock is stopped at 1:30. Tonight a time is
-- written in gold on the hall wall, seen only through the phone camera (Map.Markers.Clue_Clock).
-- Turn the hands (E, a tap: StepMinutes each, they creak) to that time, then hold R to leave
-- them there (gamepad: X turns, B leaves). The right time: done. A wrong time: the clock
-- strikes (loud) and the hands spin back to 1:30. The hall has no door to hide behind.
-- The hands are the HourHand / MinuteHand parts that tools/studio/dress-props.luau put in
-- Map.Dressing.PendulumClock (Studio only); the prompt also shows the time in words.
-- Tunables: Config.Routines.Clock.

local Clock = {
	Id = "Clock",
	Label = "Set the clock to her time",
	Where = "Hall",
	Order = 50,
}

local STOPPED = 90 -- 1:30, in minutes after 12:00

local function timeText(minutes: number): string
	local hour = minutes // 60
	return string.format("%d:%02d", if hour == 0 then 12 else hour, minutes % 60)
end

-- Same maths as tools/studio/dress-props.luau, which made the hands.
local HANDS = {
	HourHand = { length = 0.3, front = 0.02 },
	MinuteHand = { length = 0.46, front = 0.03 },
}
local TAIL = 0.08

local function setHands(model: Instance?, minutes: number)
	if not model or not model:IsA("Model") then
		return
	end
	local dial = model:GetAttribute("Anchor_dial_centre")
	dial = if typeof(dial) == "Vector3" then dial else Vector3.new(0, 2.62, -0.5)
	local frame = model:GetPivot()
	for name, spec in HANDS do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			local turns = if name == "HourHand" then minutes / 720 else (minutes % 60) / 60
			local a = turns * 2 * math.pi
			-- the clock's front faces -Z, so seen from the front clockwise runs from +Y towards -X
			local dir = Vector3.new(-math.sin(a), math.cos(a), 0)
			local centre = dial + dir * ((spec.length - TAIL) / 2) - Vector3.new(0, 0, spec.front)
			part.CFrame = frame * CFrame.fromMatrix(centre, dir:Cross(Vector3.zAxis), dir)
		end
	end
end

function Clock.Setup(ctx)
	local cfg = ctx.config
	local Config = ctx.Config
	local wallClock = ctx.interactPart("WallClock")
	local model = ctx.dressing("PendulumClock")
	local step = cfg.StepMinutes
	local positions = 720 // step

	-- tonight's time: authored lesson time in Guided mode, else any step on the dial except 1:30
	local target = STOPPED
	if Config.Story and Config.Story.Guided and Config.Story.ClockTargetMinutes then
		target = Config.Story.ClockTargetMinutes
	else
		while target == STOPPED do
			target = math.random(0, positions - 1) * step
		end
	end
	local current = STOPPED
	setHands(model, current)
	ctx.onCleanup(function()
		setHands(model, STOPPED)
		ctx.State.set("ClockTicking", false)
	end)

	ctx.glow(model or wallClock)
	ctx.clue("Clue_Clock", "VALLI'S LAST LESSON\nSET TO " .. timeText(target))

	local turn, set
	local function showTime()
		local text = "Wall clock: " .. timeText(current)
		turn.set({ object = text })
		set.set({ object = text, action = "Leave it at " .. timeText(current) })
	end

	turn = ctx.prompt(wallClock, { action = "Turn the hands", object = "Wall clock" }, function(player)
		current = (current + step) % 720
		setHands(model, current)
		showTime()
		ctx.Noise.emit(wallClock.Position, Config.Noise.ClockTurn)
	end)
	set = ctx.prompt(wallClock, {
		action = "Leave it",
		object = "Wall clock",
		hold = cfg.SetHoldSeconds,
		key = Enum.KeyCode.R,
		gamepadKey = Enum.KeyCode.ButtonB, -- Y is the torch (Phone.luau), X the usual prompt key
	}, function(player)
		if current == target then
			ctx.State.set("ClockTicking", true) -- PropMotion: the pendulum swings again
			ctx.complete(player, player.DisplayName .. " set the clock to " .. timeText(target) .. ". It starts to tick.")
			return
		end
		current = STOPPED
		setHands(model, current)
		showTime()
		ctx.Noise.emit(wallClock.Position, Config.Noise.ClockChime)
		ctx.SoundUtil.playOnce(wallClock, "ClockChime", { Volume = 1 })
		ctx.notifyNear(
			wallClock.Position,
			40,
			"DONG... DONG... The clock strikes. Wrong time: the hands spin back to 1:30.",
			"warn"
		)
	end)
	showTime()
end

function Clock.Begin(ctx)
	-- Keep the inspection available until the clock routine takes over its prompt.
	ctx.muteFlavour(ctx.interactPart("WallClock"))
end

return Clock
