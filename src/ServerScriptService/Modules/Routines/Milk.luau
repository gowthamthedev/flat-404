-- Routine "Boil the milk" (Kitchen). Light the stove under the milk pot (hold), wait while it
-- heats, and turn it off while the milk is rising. Too early: it was not even warm, light it
-- again. Too late: it boils over with a loud hiss she hears, and you start again.
-- Map.Markers.Routine_Milk sits on the burner under the stove prop's steel pot.
-- Tunables: Config.Routines.Milk.

local Milk = {
	Id = "Milk",
	Label = "Boil the milk",
	Where = "Kitchen",
	Order = 30,
}

local FLAME = Color3.fromRGB(70, 120, 255)
local MILK = Color3.fromRGB(250, 248, 240)
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- a cylinder's length is along X: stand it up

function Milk.Setup(ctx)
	local cfg = ctx.config
	local Config = ctx.Config
	local spot = ctx.marker("Routine_Milk")
	local base = CFrame.new(spot.Position)

	-- the stove prop's own pot (Studio, Map.Dressing.GasStove), or a plain steel pot
	local stove = ctx.dressing("GasStove")
	local pot = stove and stove:FindFirstChild("GasStove_Pot_Steel") :: BasePart?
	if not pot then
		pot = ctx.part({
			Name = "MilkPot",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.7, 0.95, 0.95),
			CFrame = base * CFrame.new(0, 0.35, 0) * UPRIGHT,
			Color = Color3.fromRGB(190, 190, 195),
			Material = Enum.Material.Metal,
		})
	end
	ctx.glow(pot)

	local milk = ctx.part({
		Name = "Milk",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.04, 0.84, 0.84),
		CFrame = base * CFrame.new(0, 0.58, 0) * UPRIGHT,
		Color = MILK,
	})
	local flame = ctx.part({
		Name = "Flame",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.05, 1.08, 1.08),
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
	local spill = ctx.part({
		Name = "SpiltMilk",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.03, 2.1, 2.1),
		CFrame = base * CFrame.new(0, -0.02, 0) * UPRIGHT,
		Color = MILK,
		Transparency = 1,
	})

	local state = "off" -- off | heating | rising | snuffed | done
	local token = 0 -- each lighting gets a new token, so old timers do nothing

	local function show()
		local lit = state == "heating" or state == "rising"
		flame.Transparency = if lit then 0.35 else 1
		glowLight.Enabled = lit
		if state == "rising" then
			milk.Size = Vector3.new(0.12, 1.0, 1.0)
			milk.CFrame = base * CFrame.new(0, 0.74, 0) * UPRIGHT
		else
			milk.Size = Vector3.new(0.04, 0.84, 0.84)
			milk.CFrame = base * CFrame.new(0, 0.58, 0) * UPRIGHT
		end
	end

	local lightPrompt, offPrompt
	local function setPrompt()
		lightPrompt.want(state == "off")
		offPrompt.want(state == "heating" or state == "rising")
	end

	local function boilOver()
		state = "off"
		token += 1
		ctx.setUrgent(nil)
		show()
		setPrompt()
		spill.Transparency = 0.05
		ctx.Noise.emit(spot.Position, Config.Noise.MilkBoilOver)
		ctx.SoundUtil.playOnce(spot, "MilkBoilOver", { Volume = 1 })
		ctx.notifyNear(spot.Position, cfg.NearbyStuds, "The milk boiled over! She heard that hiss. Light the stove again.", "scare")
	end

	local function light(player: Player)
		if state ~= "off" then
			return
		end
		state = "heating"
		token += 1
		local mine = token
		show()
		setPrompt()
		ctx.Noise.emit(spot.Position, Config.Noise.Stove)
		ctx.SoundUtil.playOnce(spot, "StoveClick", { Volume = 0.8 })
		ctx.State.notify(player, "The milk is on. Turn the stove off when it rises, before it boils over.", "info")
		local story = Config.Story
		local beat = story.Beats.Milk
		local beatDelay = beat.DelaySeconds + story.LeadSeconds[1] + math.random() * (story.LeadSeconds[2] - story.LeadSeconds[1])
		ctx.delay(beatDelay, function()
			if token ~= mine or state ~= "heating" or not ctx.triggerBeat(player, spot.Position) then
				return
			end
			ctx.delay(beat.WalkSeconds, function()
				if token ~= mine or state ~= "heating" then
					return
				end
				state = "snuffed"
				token += 1
				show()
				setPrompt()
				ctx.SoundUtil.playOnce(spot, beat.PuffCue, { Volume = 0.4 })
				ctx.delay(beat.Seconds - beat.WalkSeconds, function()
					if state == "snuffed" then
						state = "off"
						setPrompt()
					end
				end)
			end)
		end)
		ctx.delay(cfg.HeatSeconds, function()
			if token ~= mine or state ~= "heating" then
				return
			end
			state = "rising"
			show()
			ctx.setUrgent("Turn off the boiling milk (Kitchen)!")
			ctx.markBusyNear(spot.Position, cfg.NearbyStuds, cfg.RiseSeconds)
			ctx.notifyNear(spot.Position, cfg.NearbyStuds, "The milk is rising! Turn the stove off now.", "warn")
			ctx.delay(cfg.RiseSeconds, function()
				if token == mine and state == "rising" then
					boilOver()
				end
			end)
		end)
	end

	lightPrompt = ctx.prompt(spot, { action = "Light the stove", object = "Milk on the stove", hold = cfg.LightHoldSeconds }, function(player)
		light(player)
	end)
	offPrompt = ctx.prompt(spot, { action = "Turn off the stove", object = "Milk on the stove", hold = 0 }, function(player)
		if state == "heating" then
			state = "off"
			token += 1
			show()
			setPrompt()
			ctx.SoundUtil.playOnce(spot, "StoveClick", { Volume = 0.6 })
			ctx.State.notify(player, "Too soon. The milk was not even warm. Light the stove again.", "warn")
		elseif state == "rising" then
			state = "done"
			token += 1
			show()
			setPrompt()
			ctx.SoundUtil.playOnce(spot, "StoveClick", { Volume = 0.6 })
			ctx.complete(player, player.DisplayName .. " turned the stove off just as the milk rose.")
		end
	end)
	setPrompt()
end

return Milk
