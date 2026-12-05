-- Routine "Fix the TV picture" (Hall). Some time after the serial ends the old TV's picture
-- tears into rolling bands (GameState PictureTorn; TVDisplay.luau draws it). While it is torn
-- every phone camera shows only static: no gold glow, no writing, no ghost (Phone.luau,
-- Effects.luau). Hold E on the TV for HoldSeconds to turn the tracking knob and fix it.
-- Map.Interact.TVScreen. Tunables: Config.Routines.TVPicture.

local TVPicture = {
	Id = "TVPicture",
	Label = "Fix the TV picture",
	Where = "Hall",
	Order = 52,
}

function TVPicture.Setup(ctx)
	local cfg = ctx.config
	local Config = ctx.Config
	local screen = ctx.interactPart("TVScreen")

	ctx.onCleanup(function()
		ctx.State.set("PictureTorn", false)
	end)
	ctx.setProgress("(the picture holds, for now)")

	local knob = ctx.prompt(screen, {
		action = "Hold the tracking knob",
		object = "TV",
		hold = cfg.HoldSeconds,
	}, function(player)
		if ctx.State.get("PictureTorn") ~= true then
			return
		end
		ctx.State.set("PictureTorn", false)
		ctx.Noise.emit(screen.Position, Config.Noise.KnobTurn)
		ctx.SoundUtil.playOnce(screen, "KnobTurn", { Volume = 0.6 })
		ctx.complete(player, player.DisplayName .. " fixed the TV picture. The phone cameras work again.")
	end)
	knob.want(false)

	ctx.onBegin = function()
		ctx.delay(math.random(cfg.TearAfterMin, cfg.TearAfterMax), function()
			ctx.State.set("PictureTorn", true)
			knob.want(true)
			ctx.setProgress(nil)
			-- no gold glow: the cameras cannot show it now
			ctx.State.notifyAll(
				"The TV picture tears into rolling static, and your phone cameras show only static too! Fix the TV (Hall).",
				"warn"
			)
		end)
	end
end

function TVPicture.Begin(ctx)
	ctx.onBegin()
end

return TVPicture
