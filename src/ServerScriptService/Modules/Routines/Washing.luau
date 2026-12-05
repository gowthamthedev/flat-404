-- Routine "Bring in the washing" (Balcony). Five clothes hang on the line by the balcony wall
-- (Map.Decor.Balcony.WashingLine). Tap E on each to take it in. Some time after the serial
-- ends, thunder warns everyone that rain is coming; RainAfterThunder seconds later it pours on
-- the balcony. A cloth still on the line is soaked: it must be wrung out first (a longer hold).
-- The rain comes whether the washing is in or not, and while it lasts it covers her anklets
-- everywhere (GameState Raining; Effects.luau): bring it in fast and keep your eyes open.
-- Map.Markers.Routine_Washing: the middle of the line. Tunables: Config.Routines.Washing.

local Washing = {
	Id = "Washing",
	Label = "Bring in the washing",
	Where = "Balcony",
	Order = 75,
}

local CLOTHES = {
	{ name = "towel", size = Vector3.new(1.3, 1.9, 0.08), color = Color3.fromRGB(214, 196, 148) },
	{ name = "saree", size = Vector3.new(2.1, 2.7, 0.06), color = Color3.fromRGB(146, 38, 70) },
	{ name = "shirt", size = Vector3.new(1.4, 1.6, 0.1), color = Color3.fromRGB(196, 208, 228) },
	{ name = "veshti", size = Vector3.new(1.9, 2.3, 0.06), color = Color3.fromRGB(236, 232, 218) },
	{ name = "frock", size = Vector3.new(1.1, 1.4, 0.1), color = Color3.fromRGB(226, 146, 58) },
}
local GAP = 0.15
local SOAKED = 0.6 -- a soaked cloth's colour is this much darker
local BALCONY = { x0 = -40.5, x1 = 40.5, z0 = 30.5, z1 = 40.5 } -- tools/flatmap.py ROOMS (open to the sky)

function Washing.Setup(ctx)
	local cfg = ctx.config
	local line = ctx.marker("Routine_Washing")
	local taken = 0
	local raining = false

	type Cloth = { name: string, part: BasePart, prompt: any, taken: boolean }
	local clothes: { Cloth } = {}

	local function progress()
		ctx.setProgress(taken .. "/" .. #CLOTHES)
	end

	-- the clothes hang from the line, in a random order along it
	local order = table.clone(CLOTHES)
	for i = #order, 2, -1 do
		local j = math.random(1, i)
		order[i], order[j] = order[j], order[i]
	end
	local width = -GAP
	for _, c in order do
		width += c.size.X + GAP
	end
	local x = line.Position.X - width / 2
	for _, c in order do
		local cx = x + c.size.X / 2
		x += c.size.X + GAP
		local part = ctx.part({
			Name = "Washing_" .. c.name,
			Size = c.size,
			CFrame = CFrame.new(cx, line.Position.Y - c.size.Y / 2, line.Position.Z)
				* CFrame.Angles(0, 0, math.rad(math.random(-3, 3))),
			Color = c.color,
			Material = Enum.Material.Fabric,
		})
		ctx.glow(part)
		local cloth: Cloth = { name = c.name, part = part, prompt = nil, taken = false }
		cloth.prompt = ctx.prompt(part, { action = "Take in the " .. c.name, object = "Washing line" }, function(player)
			if cloth.taken then
				return
			end
			cloth.taken = true
			taken += 1
			part.Transparency = 1
			cloth.prompt.want(false)
			progress()
			if taken == #CLOTHES then
				ctx.complete(
					player,
					player.DisplayName .. " brought in the last of the washing" .. (if raining then ", dripping." else " before the rain.")
				)
			end
		end)
		table.insert(clothes, cloth)
	end
	progress()

	-- THE RAIN -----------------------------------------------------------------------
	local cloud: BasePart? = nil
	local rainSound: Sound? = nil
	ctx.onCleanup(function()
		ctx.State.set("Raining", false)
	end)

	local function stopRain()
		ctx.State.set("Raining", false)
		if cloud then
			local emitter = cloud:FindFirstChildOfClass("ParticleEmitter")
			if emitter then
				emitter.Enabled = false
			end
		end
		if rainSound then
			rainSound:Stop()
		end
		ctx.notifyNear(line.Position, 200, "The rain stops. You can hear the flat again.", "info")
	end

	local function startRain()
		raining = true
		ctx.State.set("Raining", true)
		-- rain over the open balcony only (nothing on the server moves every frame: the
		-- ParticleEmitter is drawn by each client)
		cloud = ctx.part({
			Name = "RainCloud",
			Size = Vector3.new(BALCONY.x1 - BALCONY.x0, 1, BALCONY.z1 - BALCONY.z0 + 1),
			CFrame = CFrame.new((BALCONY.x0 + BALCONY.x1) / 2, 18, (BALCONY.z0 + BALCONY.z1) / 2 + 0.5),
			Transparency = 1,
		})
		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = "Rain"
		emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		emitter.EmissionDirection = Enum.NormalId.Bottom
		emitter.Rate = 700
		emitter.Lifetime = NumberRange.new(0.32, 0.4)
		emitter.Speed = NumberRange.new(55, 60)
		emitter.Size = NumberSequence.new(0.09)
		emitter.Squash = NumberSequence.new(2.5)
		emitter.Orientation = Enum.ParticleOrientation.VelocityParallel
		emitter.Color = ColorSequence.new(Color3.fromRGB(190, 205, 220))
		emitter.Transparency = NumberSequence.new(0.45)
		emitter.LightInfluence = 1
		emitter.Parent = cloud
		rainSound = ctx.SoundUtil.make(cloud :: BasePart, "Rain", { Looped = true, Volume = 0.8, RollOffMaxDistance = 120 })
		if rainSound then
			rainSound:Play()
		end
		-- whatever is still on the line is soaked
		for _, cloth in clothes do
			if not cloth.taken then
				local c = cloth.part.Color
				cloth.part.Color = Color3.new(c.R * SOAKED, c.G * SOAKED, c.B * SOAKED)
				cloth.prompt.set({ action = "Wring out the " .. cloth.name, hold = cfg.SoakedHoldSeconds })
			end
		end
		ctx.State.notifyAll(
			if ctx.isDone()
				then "Rain pours down on the balcony. In the rain you can hardly hear her anklets."
				else "Rain! The washing is soaked: wring each cloth out. In the rain you can hardly hear her anklets.",
			"warn"
		)
		ctx.delay(cfg.RainLastsSeconds, stopRain, true)
	end

	ctx.onBegin = function()
		ctx.delay(math.random(cfg.ThunderAfterMin, cfg.ThunderAfterMax), function()
			ctx.SoundUtil.playOnce(line, "Thunder", { Volume = 1, RollOffMaxDistance = 300 })
			ctx.State.notifyAll(
				if ctx.isDone()
					then "Thunder rolls over the city. Rain is coming."
					else "Thunder rolls over the city. Rain is coming: bring in the washing on the balcony!",
				"warn"
			)
			ctx.delay(cfg.RainAfterThunder, startRain, true)
		end, true)
	end
end

function Washing.Begin(ctx)
	ctx.onBegin()
end

return Washing
