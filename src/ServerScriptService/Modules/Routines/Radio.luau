-- Routine "Tune the radio to her song" (Dining). Her old valve radio on the crockery sideboard
-- (Map.Decor.Dining.DiningRadio) hisses between stations. Tap E to turn the dial one station:
-- the one who turned it hears how close it is ("only static", "a tune, faint under the
-- static", "her song, clear"). Then hold R to leave it there (gamepad: B). Her station: the
-- song plays for the rest of the night, and near the radio it covers her anklets (GameState
-- RadioAt; Effects.luau). A wrong station: a loud burst of static she hears.
-- Map.Markers.Routine_Radio (the radio's front). Tunables: Config.Routines.Radio.

local Radio = {
	Id = "Radio",
	Label = "Tune the radio to her song",
	Where = "Dining",
	Order = 55,
}

local function frequency(station: number): number
	return 530 + (station - 1) * 120 -- medium wave, kHz
end

function Radio.Setup(ctx)
	local cfg = ctx.config
	local Config = ctx.Config
	local at = ctx.marker("Routine_Radio")
	local stations = cfg.Stations
	local target = math.random(1, stations)
	local dial = target
	while dial == target do
		dial = math.random(1, stations)
	end

	ctx.glowDecor("Dining", "DiningRadio", "WoodCase")
	ctx.onCleanup(function()
		ctx.State.set("RadioAt", nil)
	end)

	local turn, leave
	local function showDial()
		local text = string.format("Radio: MW %d", frequency(dial))
		turn.set({ object = text })
		leave.set({ object = text })
	end

	turn = ctx.prompt(at, { action = "Turn the dial", object = "Radio" }, function(player)
		dial = dial % stations + 1
		showDial()
		ctx.Noise.emit(at.Position, Config.Noise.RadioTurn)
		ctx.SoundUtil.playOnce(at, "RadioStatic", { Volume = 0.35 })
		local off = math.abs(dial - target)
		off = math.min(off, stations - off) -- the dial goes round
		local text = if off == 0
			then "Her song comes through, clear and sweet. Leave it on."
			elseif off == 1 then "A tune, faint under the static. Close."
			else "Only static."
		ctx.State.notify(player, text, "info")
	end)
	leave = ctx.prompt(at, {
		action = "Leave it on",
		object = "Radio",
		hold = cfg.LeaveHoldSeconds,
		key = Enum.KeyCode.R,
		gamepadKey = Enum.KeyCode.ButtonB, -- Y is the torch (Phone.luau), X the usual prompt key
	}, function(player)
		if dial == target then
			local song = ctx.SoundUtil.make(at, "RadioSong", {
				Looped = true,
				Volume = 0.7,
				RollOffMinDistance = 10,
				RollOffMaxDistance = 70,
			})
			if song then
				-- a small old radio speaker: no deep bass, no crisp top, a little grit
				local audio = ctx.Config.Audio :: any
				local eq = audio.RadioEq or {}
				local filter = Instance.new("EqualizerSoundEffect")
				filter.LowGain = eq.Low or -10
				filter.MidGain = eq.Mid or 2
				filter.HighGain = eq.High or -8
				filter.Parent = song
				local grit = Instance.new("DistortionSoundEffect")
				grit.Level = audio.RadioGrit or 0.08
				grit.Parent = song
				ctx.track(song)
				song:Play()
			end
			ctx.State.set("RadioAt", at.Position)
			ctx.complete(
				player,
				player.DisplayName
					.. " found her station. An old film song fills the flat; near the radio her anklets are hard to hear."
			)
			return
		end
		ctx.Noise.emit(at.Position, Config.Noise.RadioBurst)
		ctx.SoundUtil.playOnce(at, "RadioStatic", { Volume = 1 })
		ctx.notifyNear(at.Position, 40, "KHHHRRSSSHH! A loud burst of static. That is not her station.", "warn")
	end)
	showDial()
end

return Radio
