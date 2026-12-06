-- Routine "Count the cooker whistles" (Kitchen). Light the stove under the pressure cooker
-- (hold) and switch it off after EXACTLY three whistles. Every whistle is noise she hears.
-- Too early: the dal is still hard. A fourth whistle: it has burnt. Either way, start again.
-- Map.Markers.Routine_Cooker sits on the stove's free burner.
-- Tunables: Config.Routines.Cooker.

local Cooker = {
	Id = "Cooker",
	Label = "Count 3 cooker whistles",
	Where = "Kitchen",
	Order = 35,
}

local FLAME = Color3.fromRGB(70, 120, 255)
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- a cylinder's length is along X: stand it up

function Cooker.Setup(ctx)
	local cfg = ctx.config
	local Config = ctx.Config
	local spot = ctx.marker("Routine_Cooker")
	local base = CFrame.new(spot.Position)

	local body = ctx.part({
		Name = "PressureCooker",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.95, 1.0, 1.0),
		CFrame = base * CFrame.new(0, 0.475, 0) * UPRIGHT,
		Color = Color3.fromRGB(205, 205, 210),
		Material = Enum.Material.Metal,
	})
	ctx.part({
		Name = "CookerLid",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.1, 0.9, 0.9),
		CFrame = base * CFrame.new(0, 1.0, 0) * UPRIGHT,
		Color = Color3.fromRGB(170, 170, 176),
		Material = Enum.Material.Metal,
	})
	ctx.part({
		Name = "CookerHandle", -- points out over the front of the stove, into the kitchen
		Size = Vector3.new(1.1, 0.12, 0.2),
		CFrame = base * CFrame.new(-0.95, 0.95, 0),
		Color = Color3.fromRGB(25, 25, 25),
	})
	ctx.part({
		Name = "CookerWeight",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.22, 0.16, 0.16),
		CFrame = base * CFrame.new(0, 1.16, 0) * UPRIGHT,
		Color = Color3.fromRGB(25, 25, 25),
	})
	ctx.glow(body)

	local flame = ctx.part({
		Name = "Flame",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.05, 1.12, 1.12),
		CFrame = base * CFrame.new(0, 0.03, 0) * UPRIGHT,
		Color = FLAME,
		Material = Enum.Material.Neon,
		Transparency = 1,
	})
	local glowLight = Instance.new("PointLight")
	glowLight.Color = FLAME
	glowLight.Brightness = 1.2
	glowLight.Range = 5
	glowLight.Enabled = false
	glowLight.Parent = flame
	local steam = ctx.part({
		Name = "Steam",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(0.9, 0.9, 0.9),
		CFrame = base * CFrame.new(0, 1.75, 0),
		Color = Color3.fromRGB(240, 240, 240),
		Transparency = 1,
	})

	local state = "off" -- off | cooking | done
	local whistles = 0
	local token = 0 -- each lighting gets a new token, so old timers do nothing

	local function show()
		local lit = state == "cooking"
		flame.Transparency = if lit then 0.35 else 1
		glowLight.Enabled = lit
	end

	local lightPrompt, offPrompt
	local function setPrompt()
		lightPrompt.want(state == "off")
		offPrompt.want(state == "cooking")
	end

	local function stopCooking()
		state = "off"
		whistles = 0
		token += 1
		steam.Transparency = 1
		show()
		setPrompt()
	end

	local function whistle(mine: number)
		if token ~= mine or state ~= "cooking" then
			return
		end
		whistles += 1
		steam.Transparency = 0.45
		ctx.delay(1.2, function()
			steam.Transparency = 1
		end)
		ctx.Noise.emit(spot.Position, Config.Noise.CookerWhistle)
		ctx.SoundUtil.playOnce(spot, "CookerWhistle", { Volume = 1 })
		if whistles > cfg.Whistles then
			stopCooking()
			ctx.notifyNear(spot.Position, cfg.NearbyStuds, "Another whistle... the dal has burnt. Start the cooker again.", "warn")
			return
		end
		if whistles == cfg.Whistles then
			ctx.markBusyNear(spot.Position, cfg.NearbyStuds, cfg.WhistleEverySeconds)
		end
		ctx.notifyNear(spot.Position, cfg.NearbyStuds, "Pssshht! The cooker whistles.", "info")
		ctx.delay(cfg.WhistleEverySeconds, function()
			whistle(mine)
		end)
	end

	lightPrompt = ctx.prompt(spot, { action = "Light the stove", object = "Pressure cooker", hold = cfg.LightHoldSeconds }, function(player)
		if state ~= "off" then
			return
		end
		state = "cooking"
		whistles = 0
		token += 1
		local mine = token
		show()
		setPrompt()
		ctx.Noise.emit(spot.Position, Config.Noise.Stove)
		ctx.SoundUtil.playOnce(spot, "StoveClick", { Volume = 0.8 })
		ctx.State.notify(player, "The cooker is on. Switch it off after exactly three whistles.", "info")
		ctx.delay(cfg.FirstWhistleSeconds, function()
			whistle(mine)
		end)
	end)
	offPrompt = ctx.prompt(spot, { action = "Switch off", object = "Pressure cooker", hold = 0 }, function(player)
		if state ~= "cooking" then
			return
		end
		if whistles == cfg.Whistles then
			state = "done"
			token += 1
			show()
			setPrompt()
			ctx.SoundUtil.playOnce(spot, "StoveClick", { Volume = 0.6 })
			ctx.complete(player, player.DisplayName .. " switched the cooker off after three whistles.")
		else
			stopCooking()
			ctx.SoundUtil.playOnce(spot, "StoveClick", { Volume = 0.6 })
			ctx.State.notify(player, "Too soon. The dal is still hard. Start the cooker again.", "warn")
		end
	end)
	setPrompt()
end

return Cooker
