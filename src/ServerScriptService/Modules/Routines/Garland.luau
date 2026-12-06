-- Routine "Garland the photo" (Balcony -> Paati's room). Every evening she strung fresh jasmine
-- for the old photo in Paati's room. Hold E at the jasmine pot on the balcony to pick a handful
-- of buds (Map.Decor.Balcony.JasminePot). Then at the photo, tap E to string the buds one by
-- one to a steady beat, about one a second: too fast and the thread knots (start again), too
-- slow and the garland is started again. Then hold E to hang it on the photo.
-- Map.Markers.Routine_Jasmine (the flowers) and Routine_Photo (the middle of the photo's front).
-- Tunables: Config.Routines.Garland.

local Garland = {
	Id = "Garland",
	Label = "Garland the photo",
	Where = "Balcony > Paati's room",
	Order = 80,
}

local JASMINE = Color3.fromRGB(250, 249, 238)
local KANAKAMBARAM = Color3.fromRGB(240, 132, 60) -- a few orange flowers between the jasmine
-- half of the garland's curve, from the top corner of the frame down to the middle, as offsets
-- (across, up) from the middle of the photo (the sandalwood garland in tools/furnish.py has the same shape)
local CURVE = {
	Vector2.new(1.02, 1.24),
	Vector2.new(1.0, 0.92),
	Vector2.new(0.93, 0.6),
	Vector2.new(0.8, 0.28),
	Vector2.new(0.6, 0.03),
	Vector2.new(0.35, -0.16),
	Vector2.new(0.11, -0.28),
}

function Garland.Setup(ctx)
	local cfg = ctx.config
	local plant = ctx.marker("Routine_Jasmine")
	local photo = ctx.marker("Routine_Photo")
	local picked = false
	local strung = 0
	local lastTap = 0

	local plantGlow = ctx.glowDecor("Balcony", "JasminePot", "TerracottaPot")

	local pick, thread, hang
	local function progress()
		if not picked then
			ctx.setProgress(nil)
		elseif strung < cfg.Flowers then
			ctx.setProgress("strung " .. strung .. "/" .. cfg.Flowers)
		else
			ctx.setProgress("ready to hang")
		end
		thread.set({ object = "Garland " .. strung .. "/" .. cfg.Flowers })
	end

	pick = ctx.prompt(plant, { action = "Pick jasmine", object = "Jasmine pot", hold = cfg.PickHoldSeconds }, function(player)
		if picked then
			return
		end
		picked = true
		pick.want(false)
		thread.want(true)
		-- the glow moves from the plant to the photo
		if plantGlow then
			plantGlow.Adornee = nil
		end
		ctx.glowDecor("Paati", "PaatisPortrait", "WoodFrame")
		progress()
		ctx.State.notify(
			player,
			"A handful of jasmine buds. String them at the old photo in Paati's room: one flower a second.",
			"info"
		)
	end)

	thread = ctx.prompt(photo, { action = "String a flower", object = "Garland" }, function(player)
		if not picked or strung >= cfg.Flowers then
			return
		end
		local now = os.clock()
		local gap = now - lastTap
		lastTap = now
		if strung == 0 then
			strung = 1
			ctx.markBusy(player, cfg.MaxGapSeconds + 0.8)
		elseif gap < cfg.MinGapSeconds then
			strung = 0
			ctx.markBusy(player, 0)
			ctx.State.notify(player, "Too fast: the thread knots. Start again, one flower a second.", "warn")
		elseif gap > cfg.MaxGapSeconds then
			strung = 1
			ctx.markBusy(player, cfg.MaxGapSeconds + 0.8)
			ctx.State.notify(player, "Too slow: the buds slip off the thread. Start again, one flower a second.", "info")
		else
			strung += 1
			ctx.markBusy(player, cfg.MaxGapSeconds + 0.8)
		end
		if strung >= cfg.Flowers then
			ctx.markBusy(player, 0)
			thread.want(false)
			hang.want(true)
			ctx.State.notify(player, "The garland is ready. Hold E to hang it on the photo.", "info")
		end
		progress()
	end)
	thread.want(false)

	hang = ctx.prompt(photo, { action = "Hang the garland", object = "Old photo", hold = cfg.HangHoldSeconds }, function(player)
		if strung < cfg.Flowers then
			return
		end
		hang.want(false)
		-- the fresh garland, just in front of the old sandalwood one
		local i = 0
		for _, side in { -1, 1 } do
			for _, point in CURVE do
				i += 1
				ctx.part({
					Name = "Jasmine",
					Shape = Enum.PartType.Ball,
					Size = Vector3.new(0.26, 0.26, 0.26),
					Position = photo.Position + photo.CFrame.RightVector * (side * point.X) + Vector3.new(0, point.Y, 0),
					Color = if i % 4 == 0 then KANAKAMBARAM else JASMINE,
				})
			end
		end
		ctx.part({
			Name = "JasmineTassel",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.3, 0.55, 0.3),
			Position = photo.Position + Vector3.new(0, -0.62, 0),
			Color = JASMINE,
		})
		ctx.complete(player, player.DisplayName .. " hung fresh jasmine on Paati's photo. The room smells of jasmine.")
	end)
	hang.want(false)
	progress()
end

return Garland
