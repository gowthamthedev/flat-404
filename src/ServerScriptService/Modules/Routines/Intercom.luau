-- Routine "Answer the intercom" (Hall, by the front door). Some time after the serial ends the
-- flat's old intercom buzzes, again and again, and she hears every buzz. Be at the front door
-- and hold E for AnswerHoldSeconds to answer it. Nobody answers in time: it stops, and buzzes
-- again later. While someone is holding the button it keeps buzzing (it never cuts you off).
-- Map.Markers.Routine_Intercom (the panel, Map.Decor.Hall.IntercomPanel).
-- Tunables: Config.Routines.Intercom.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = script.Parent.Parent
local Ghost = require(Modules:WaitForChild("Ghost"))

local Intercom = {
	Id = "Intercom",
	Label = "Answer the intercom",
	Where = "Hall, by the front door",
	Order = 48,
}

local VOICES = {
	"A child's voice, crackling: \"Valli akka? Amma says tuition is on tomorrow... Akka? Why are your lights off?\" The line goes dead.",
	"An old man, very far away: \"Flat 404? The watchman says your lamp is not lit yet. Is everything all right up there?\" Then only hiss.",
	"A woman, whispering: \"Valli, did you lock the pooja room? Do not open it before the lamp...\" The voice turns to static.",
}

local function roomAt(pos: Vector3): string
	local map = workspace:FindFirstChild("Map")
	local markers = map and map:FindFirstChild("Markers")
	if not markers then
		return "flat"
	end
	local bestName: string? = nil
	local bestDist = math.huge
	for _, child in markers:GetChildren() do
		if child:IsA("BasePart") and string.sub(child.Name, 1, 8) == "Writing_" then
			local d = (child.Position - pos).Magnitude
			if d < bestDist then
				bestDist = d
				bestName = string.sub(child.Name, 9)
			end
		end
	end
	if not bestName or bestName == "" then
		return "flat"
	end
	return string.lower(bestName)
end

function Intercom.Setup(ctx)
	local cfg = ctx.config
	local Config = ctx.Config or require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
	local State = ctx.State or require(Modules:WaitForChild("State"))
	local Items = ctx.Items or require(Modules:WaitForChild("Items"))
	local panel = ctx.marker("Routine_Intercom")
	local buzzing = false
	local token = 0
	local holding: { [Player]: boolean } = {}

	local function pickVoice(): string
		local tape = State.get("Tape") or 1
		local trapChance = if tape >= 2 and Config.Intercom and Config.Intercom.TrapChance
			then (Config.Intercom.TrapChance[tape] or 0)
			else 0
		if trapChance > 0 and math.random() < trapChance then
			local ghostPos = Ghost.getGroundPos()
			if ghostPos then
				return "An old neighbour, warm and urgent: \"I heard the oil tin fall in the "
					.. roomAt(ghostPos)
					.. ". Go now, quickly.\" Then the line clicks dead."
			end
			return VOICES[math.random(1, #VOICES)]
		end
		local oilPos = Items.getOilPosition()
		if oilPos then
			return "An old neighbour, kind and steady: \"The old tenants kept their lamp oil in the "
				.. roomAt(oilPos)
				.. ".\" The line goes quiet."
		end
		return VOICES[math.random(1, #VOICES)]
	end

	ctx.glowDecor("Hall", "IntercomPanel", "Housing")
	ctx.setProgress("(waiting)")

	local answer = ctx.prompt(panel, {
		action = "Answer the intercom",
		object = "Intercom",
		hold = cfg.AnswerHoldSeconds,
	}, function(player)
		if not buzzing then
			return
		end
		buzzing = false
		token += 1
		-- one message (a second one at the same moment would replace it on screen)
		ctx.complete(player, player.DisplayName .. " answered the intercom. " .. pickVoice())
	end)
	answer.want(false)
	ctx.connect(answer.prompt.PromptButtonHoldBegan, function(player)
		holding[player] = true
	end)
	ctx.connect(answer.prompt.PromptButtonHoldEnded, function(player)
		holding[player] = nil
	end)

	local buzz
	function buzz()
		buzzing = true
		token += 1
		local mine = token
		local endsAt = os.clock() + cfg.BuzzSeconds
		answer.want(true)
		ctx.setProgress("BUZZING")
		ctx.State.notifyAll("BZZZZT! The intercom is buzzing by the front door. She can hear it too.", "warn")
		local function ring()
			if mine ~= token or not buzzing then
				return
			end
			ctx.Noise.emit(panel.Position, Config.Noise.IntercomBuzz)
			ctx.SoundUtil.playOnce(panel, "IntercomBuzz", { Volume = 0.9, RollOffMaxDistance = 90 })
			if os.clock() < endsAt or next(holding) ~= nil then
				ctx.delay(cfg.NoiseEverySeconds, ring)
				return
			end
			-- nobody answered
			buzzing = false
			answer.want(false)
			ctx.setProgress("(it will buzz again)")
			ctx.notifyNear(panel.Position, 60, "The buzzing stops. Nobody answered... it will buzz again.", "info")
			ctx.delay(math.random(cfg.RebuzzMin, cfg.RebuzzMax), buzz)
		end
		ring()
	end

	ctx.onBegin = function()
		ctx.delay(math.random(cfg.FirstBuzzMin, cfg.FirstBuzzMax), buzz)
	end
end

function Intercom.Begin(ctx)
	ctx.onBegin()
end

return Intercom
