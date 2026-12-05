-- Routine "Fill the brass pot" (Wash area -> Kitchen). Her brass kudam stands empty under the
-- wash area tap. Hold E to fill it: whoever fills it lifts it and carries it in both hands
-- (player attribute Carrying = "BrassPot": a slow walk, no running, no torch, no phone camera;
-- see Movement.luau and Phone.luau). Set it down by the kitchen counter. Move too fast, get
-- caught or hide with it and the water spills with a loud clang: the pot is back at the tap,
-- empty. The server checks the carrier's real speed, so a modified client cannot run with it.
-- Map.Markers.Routine_PotFill (the scrubbing slab under the tap) and Routine_PotDrop (the kitchen
-- floor in front of the north counter); both mark the surface the pot stands on.
-- Tunables: Config.Routines.BrassPot, Config.Player.CarryWalkSpeed.

local Players = game:GetService("Players")

local BrassPot = {
	Id = "BrassPot",
	Label = "Fill the brass pot",
	Where = "Wash area > Kitchen",
	Order = 32,
}

local BRASS = Color3.fromRGB(196, 150, 62)
local WATER = Color3.fromRGB(118, 148, 160)
local HOLD_OFFSET = CFrame.new(0, 0.1, -1.45) -- in front of the carrier's chest
local BELLY_HEIGHT = 1.1

function BrassPot.Setup(ctx)
	local cfg = ctx.config
	local Config = ctx.Config
	local fillAt = ctx.marker("Routine_PotFill")
	local dropAt = ctx.marker("Routine_PotDrop")

	-- the kudam: a round belly, a narrow neck and a flared lip, as one model
	local model = Instance.new("Model")
	model.Name = "BrassPot"
	local parts: { BasePart } = {}
	local function piece(props: { [string]: any }, offset: CFrame): BasePart
		local p = ctx.part(props)
		p:SetAttribute("Offset", offset)
		p.Parent = model
		table.insert(parts, p)
		return p
	end
	local upright = CFrame.Angles(0, 0, math.rad(90)) -- a cylinder's length runs along X
	local belly = piece({
		Name = "Belly",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(1.3, BELLY_HEIGHT, 1.3),
		Color = BRASS,
		Material = Enum.Material.Metal,
		Reflectance = 0.12,
	}, CFrame.identity)
	piece({
		Name = "Neck",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.4, 0.55, 0.55),
		Color = BRASS,
		Material = Enum.Material.Metal,
	}, CFrame.new(0, 0.6, 0) * upright)
	piece({
		Name = "Lip",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.1, 0.8, 0.8),
		Color = BRASS,
		Material = Enum.Material.Metal,
	}, CFrame.new(0, 0.82, 0) * upright)
	local water = piece({
		Name = "Water",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.02, 0.62, 0.62),
		Color = WATER,
		Material = Enum.Material.Glass,
		Transparency = 1,
	}, CFrame.new(0, 0.86, 0) * upright)
	model.PrimaryPart = belly
	model.Parent = ctx.folder

	local function placeOn(surface: BasePart)
		local base = CFrame.new(surface.Position + Vector3.new(0, BELLY_HEIGHT / 2, 0))
		for _, p in parts do
			p.CFrame = base * (p:GetAttribute("Offset") :: CFrame)
		end
	end
	placeOn(fillAt)
	ctx.glow(model)

	local carrier: Player? = nil
	local welds: { WeldConstraint } = {}
	local carryToken = 0
	local graceUntil = 0
	local fastSamples = 0
	local fill, setDown

	local function rootOf(player: Player): BasePart?
		local character = player.Character
		return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	end

	-- Let go of the pot (it stays where it is until placeOn moves it).
	local function release()
		carryToken += 1
		-- unweld first: anchoring a part still welded to the character would anchor the character
		for _, weld in welds do
			weld:Destroy()
		end
		table.clear(welds)
		for _, p in parts do
			p.Anchored = true
		end
		if carrier and carrier.Parent then
			carrier:SetAttribute("Carrying", nil)
		end
		carrier = nil
		fill.want(true)
		setDown.want(false)
	end
	ctx.onCleanup(function()
		if carrier and carrier.Parent then
			carrier:SetAttribute("Carrying", nil)
		end
		carrier = nil
	end)

	local function spill(why: string)
		local who = carrier
		local root = who and rootOf(who)
		local at = if root and root.Parent then root.Position else belly.Position
		release()
		water.Transparency = 1
		placeOn(fillAt)
		local puddle = ctx.part({
			Name = "Puddle",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.04, 3.4, 3.1),
			CFrame = CFrame.new(at.X, 0.03, at.Z) * CFrame.Angles(0, math.random() * math.pi, math.rad(90)),
			Color = WATER,
			Material = Enum.Material.Glass,
			Transparency = 0.35,
		})
		ctx.Noise.emit(at, Config.Noise.PotSpill)
		ctx.SoundUtil.playOnce(puddle, "Splash", { Volume = 1 })
		if who and who.Parent then
			ctx.State.notify(who, why .. " The water spills everywhere. Fill the pot again at the tap.", "warn")
		end
		ctx.notifyNear(at, 40, "CLANG! A brass pot hits the floor somewhere close.", "warn", who)
	end

	-- Every CheckEverySeconds while someone carries it: too fast, caught, hiding or gone = spill.
	local function check(token: number)
		if token ~= carryToken or not carrier then
			return
		end
		local who = carrier :: Player
		local root = rootOf(who)
		if not who.Parent or not root or not root.Parent then
			spill("The pot slips.")
			return
		elseif who:GetAttribute("Downed") then
			spill("You drop the pot.")
			return
		elseif who:GetAttribute("Hidden") then
			spill("You let go of the pot to hide.")
			return
		elseif os.clock() >= graceUntil then
			local v = root.AssemblyLinearVelocity
			local speed = Vector3.new(v.X, 0, v.Z).Magnitude
			if speed > Config.Player.CarryWalkSpeed + cfg.SpillMargin then
				fastSamples += 1
				if fastSamples >= 2 then -- two samples in a row, so one physics bump does not count
					spill("Too fast!")
					return
				end
			else
				fastSamples = 0
			end
		end
		ctx.delay(cfg.CheckEverySeconds, function()
			check(token)
		end)
	end

	local function lift(player: Player)
		local root = rootOf(player)
		if not root then
			return
		end
		carrier = player
		carryToken += 1
		fastSamples = 0
		graceUntil = os.clock() + cfg.GraceSeconds
		player:SetAttribute("Carrying", "BrassPot")
		ctx.PlayerService.setTorch(player, false) -- both hands on the pot
		water.Transparency = 0.2
		local held = root.CFrame * HOLD_OFFSET
		for _, p in parts do
			p.CFrame = held * (p:GetAttribute("Offset") :: CFrame)
			p.Massless = true
			p.Anchored = false
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = root
			weld.Part1 = p
			weld.Parent = p
			table.insert(welds, weld)
		end
		fill.want(false)
		setDown.want(true)
		local token = carryToken
		ctx.delay(cfg.CheckEverySeconds, function()
			check(token)
		end)
	end

	fill = ctx.prompt(fillAt, { action = "Fill the brass pot", object = "Wash area tap", hold = cfg.FillSeconds }, function(player)
		if carrier or player:GetAttribute("Carrying") then
			return
		end
		ctx.Noise.emit(fillAt.Position, Config.Noise.PotFill)
		ctx.SoundUtil.playOnce(fillAt, "TapWater", { Volume = 0.7 })
		lift(player)
		ctx.State.notify(
			player,
			"The pot is full and heavy. Carry it to the kitchen counter: walk slowly, no running, no phone.",
			"info"
		)
	end)
	setDown = ctx.prompt(dropAt, {
		action = "Set the pot down",
		object = "Kitchen counter",
		hold = cfg.SetDownHoldSeconds,
	}, function(player)
		if player ~= carrier then
			if carrier then
				ctx.State.notify(player, carrier.DisplayName .. " has the pot. Let them set it down.", "info")
			end
			return
		end
		release()
		fill.want(false)
		placeOn(dropAt)
		water.Transparency = 0.2
		ctx.complete(player, player.DisplayName .. " set the brass pot down in the kitchen. Not a drop spilled.")
	end)
	setDown.want(false)

	ctx.connect(Players.PlayerRemoving, function(player)
		if player == carrier then
			spill("The pot slips.")
		end
	end)
end

return BrassPot
