-- Routine "Bring in the washing" (Balcony). Five clothes hang on the line by the balcony wall,
-- under the sunshade (Map.Decor.Balcony.WashingLine). It rains all night (the storm,
-- ClientModules/Weather.luau), but the wind keeps that rain off the line. Tap E on each cloth to
-- take it in. Some time after the serial ends, a crash of thunder warns everyone that the wind is
-- turning; RainAfterThunder seconds later a downpour blows in under the sunshade. A cloth still on
-- the line is soaked: it must be wrung out first (a longer hold). The downpour comes whether the
-- washing is in or not, and while it lasts it covers her anklets everywhere (GameState Raining;
-- Effects.luau): bring it in fast and keep your eyes open.
-- Map.Markers.Routine_Washing: the middle of the line. Tunables: Config.Routines.Washing.

local CollectionService = game:GetService("CollectionService")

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
local BALCONY = { x0 = -40.5, x1 = 40.5, z0 = 30.5, z1 = 40.5 } -- tools/flatmap.py ROOMS
-- The downpour falls from a plate out over the parapet, leaning in towards the flat: it passes the
-- edge of the sunshade (z 33.75, 12 studs up) and wets the floor right up to the wall.
local CLOUD_HEIGHT = 18
local CLOUD_Z0, CLOUD_Z1 = 37, 46
local LEAN_DEGREES = 21

function Washing.Setup(ctx)
	local cfg = ctx.config
	local Config = ctx.Config
	local guided = Config.Story and Config.Story.Guided == true
	local line = ctx.marker("Routine_Washing")
	local taken = 0

	type Cloth = { name: string, pieces: Model, prompt: any, taken: boolean }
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
		local isWetSaree = guided and c.name == "saree"
		local clothColor = if isWetSaree then Color3.new(c.color.R * SOAKED, c.color.G * SOAKED, c.color.B * SOAKED) else c.color
		local top = CFrame.new(cx, line.Position.Y, line.Position.Z)
		local part = ctx.part({
			Name = "Washing_" .. c.name,
			Size = c.size,
			CFrame = top * CFrame.new(0, -c.size.Y / 2, 0),
			Transparency = 1,
		})
		local pieces = Instance.new("Model")
		pieces.Name = "Cloth"
		pieces.Parent = part
		local function fold(offset, size, color, yaw)
			local rest = top * CFrame.new(offset) * CFrame.Angles(0, yaw, 0)
			local panel = ctx.part({
				Name = "Fold",
				Size = size,
				CFrame = rest,
				Color = color,
				Material = Enum.Material.Fabric,
				MaterialVariant = "",
			})
			panel:SetAttribute("ClothTop", top)
			panel:SetAttribute("ClothRest", top:ToObjectSpace(rest))
			panel.Parent = pieces
			CollectionService:AddTag(panel, "WashingCloth")
		end
		local folds = if c.name == "saree" then 7 else 5
		local widthPerFold = c.size.X / folds
		for i = 1, folds do
			local distanceFromCenter = math.abs(i - (folds + 1) / 2)
			local length = c.size.Y * (0.95 + 0.045 * math.cos(i * 1.9))
			if c.name == "shirt" and distanceFromCenter == 2 then
				length *= 0.46 -- sleeves, with the body hanging lower
			elseif c.name == "frock" and distanceFromCenter == 2 then
				length *= 0.73
			end
			local px = (i - (folds + 1) / 2) * widthPerFold
			local pz = math.sin(i * 1.9) * 0.065
			local yaw = math.rad(28) * (if i % 2 == 0 then 1 else -1)
			fold(Vector3.new(px, -length / 2, pz), Vector3.new(widthPerFold * 1.22, length, 0.035),
				clothColor:Lerp(Color3.new(), if i % 2 == 0 then 0.14 else 0), yaw)
			if c.name == "saree" then
				local trim = clothColor:Lerp(Color3.fromRGB(216, 174, 98), 0.6)
				fold(Vector3.new(px, -length + 0.096, pz), Vector3.new(widthPerFold * 1.23, 0.16, 0.044), trim, yaw)
			end
		end
		ctx.glow(pieces)
		local cloth: Cloth = { name = c.name, pieces = pieces, prompt = nil, taken = false }
		local promptOpts = if isWetSaree
			then { action = "Wring out the wet saree", object = "Washing line", hold = cfg.SoakedHoldSeconds }
			else { action = "Take in the " .. c.name, object = "Washing line" }
		cloth.prompt = ctx.prompt(part, promptOpts, function(player)
			if cloth.taken then
				return
			end
			local pickupPosition = part.Position
			cloth.taken = true
			taken += 1
			pieces:Destroy()
			cloth.prompt.want(false)
			progress()
			if taken == #CLOTHES then
				ctx.triggerBeat(player, pickupPosition)
				ctx.complete(
					player,
					if guided then false else player.DisplayName .. " brought in the last of the washing."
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
	end

	local function startRain()
		ctx.State.set("Raining", true)
		-- the downpour on the balcony (nothing on the server moves every frame: the
		-- ParticleEmitter is drawn by each client, like the storm's own rain)
		local storm = ctx.Config.Storm
		local lean = math.rad(LEAN_DEGREES)
		cloud = ctx.part({
			Name = "RainCloud",
			Size = Vector3.new(BALCONY.x1 - BALCONY.x0, 0.5, CLOUD_Z1 - CLOUD_Z0),
			CFrame = CFrame.new((BALCONY.x0 + BALCONY.x1) / 2, CLOUD_HEIGHT, (CLOUD_Z0 + CLOUD_Z1) / 2)
				* CFrame.Angles(lean, 0, 0),
			Transparency = 1,
			CanCollide = false,
			CanQuery = false,
			CastShadow = false,
		})
		local speed = 62
		local life = CLOUD_HEIGHT / math.cos(lean) / speed
		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = "Rain"
		emitter.Texture = storm.RainNearImage
		emitter.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2
		emitter.FlipbookFramerate = NumberRange.new(0) -- each particle keeps one random frame
		emitter.FlipbookStartRandom = true
		emitter.EmissionDirection = Enum.NormalId.Bottom
		emitter.Rate = (ctx.Config.Routines.Washing and ctx.Config.Routines.Washing.DownpourRate) or 380
		emitter.Lifetime = NumberRange.new(life, life * 1.08)
		emitter.Speed = NumberRange.new(speed, speed * 1.06)
		emitter.Size = NumberSequence.new(storm.Near.Size * 1.2)
		emitter.Orientation = Enum.ParticleOrientation.VelocityParallel
		emitter.Color = ColorSequence.new(storm.RainColor)
		emitter.Transparency = NumberSequence.new(0.3)
		emitter.LightInfluence = storm.RainLightInfluence
		emitter.LightEmission = storm.RainLightEmission
		emitter.Parent = cloud
		rainSound = ctx.SoundUtil.make(cloud :: BasePart, "Rain", { Looped = true, Volume = 0.8, RollOffMaxDistance = 120 })
		if rainSound then
			rainSound:Play()
		end
		-- whatever is still on the line is soaked
		for _, cloth in clothes do
			if not cloth.taken then
				for _, panel in cloth.pieces:GetChildren() do
					panel.Color = panel.Color:Lerp(Color3.new(), 1 - SOAKED)
				end
				cloth.prompt.set({ action = "Wring out the " .. cloth.name, hold = cfg.SoakedHoldSeconds })
			end
		end
		if not ctx.isDone() then
			ctx.setUrgent("Wring out the washing (Balcony) — downpour")
		end
		ctx.delay(cfg.RainLastsSeconds, stopRain, true)
	end

	ctx.onBegin = function()
		local thunderWait = if guided
			then (Config.Story.WashingThunderDelay or 1.5)
			else math.random(cfg.ThunderAfterMin, cfg.ThunderAfterMax)
		local rainDelay = if guided
			then (Config.Story.WashingRainAfterThunder or 22)
			else cfg.RainAfterThunder
		ctx.delay(thunderWait, function()
			ctx.SoundUtil.playOnce(line, "Thunder", { Volume = 1, RollOffMaxDistance = 300 })
			if not ctx.isDone() then
				ctx.setUrgent("Bring in the washing (Balcony) — rain coming")
			end
			ctx.delay(rainDelay, startRain, true)
		end, true)
	end
end

function Washing.Begin(ctx)
	ctx.onBegin()
end

return Washing
