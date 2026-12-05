-- Intercom: the old intercom by the front door buzzes now and then.
-- Answer it (hold E) and the old neighbour talks. The buzz is noise: she
-- hears it too, so answering fast is a risk worth taking.
--
-- Tape 1: he is kind and his tips are TRUE.
-- Tape 2+: Config.Intercom.TrapChance says how often his "tip" sends you to
--          the room SHE is in. (Config.Tape.Number = 2 to test it.)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local State = require(script.Parent:WaitForChild("State"))
local Noise = require(script.Parent:WaitForChild("Noise"))
local Items = require(script.Parent:WaitForChild("Items"))
local Ghost = require(script.Parent:WaitForChild("Ghost"))

local cfg = Config.Intercom
local Intercom = {}

local part: BasePart? = nil
local prompt: ProximityPrompt? = nil
local ringing = false
local generation = 0

-- Room names from the floor plan in tools/build_place.py.
local function roomAt(pos: Vector3): string
	local x, z = pos.X, pos.Z
	if z > 28 then
		return "balcony"
	elseif x < -15 then
		return if z < 4 then "bedroom" else "bathroom"
	elseif x > 15 then
		return if z < 0 then "kitchen" else "store room"
	elseif z > 10 and x < 0 then
		return "pooja room"
	elseif z > 10 then
		return "dining room"
	end
	return "hall"
end

local function say(text: string)
	-- Everyone near the door hears the speaker
	if not part then
		return
	end
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and (root.Position - part.Position).Magnitude < 30 and not player:GetAttribute("Downed") then
			State.notify(player, "Old neighbour: \"" .. text .. "\"", "info")
		end
	end
end

local function pickLine(): string
	local tape = State.get("Tape") or 1
	local trapChance = cfg.TrapChance[tape] or 0
	local ghostPos = Ghost.getGroundPos()
	if ghostPos and math.random() < trapChance then
		return "I heard the oil tin fall in the " .. roomAt(ghostPos) .. ". Go now, quickly."
	end
	local oil = Items.getOilPosition()
	local lines = {
		"Keep your door shut, child. Whatever knocks.",
		"She never crossed the lamp light. Never.",
		"Don't stare at her through that phone. She notices.",
	}
	if oil then
		table.insert(lines, "The old tenants kept their lamp oil in the " .. roomAt(oil) .. ".")
		table.insert(lines, "The old tenants kept their lamp oil in the " .. roomAt(oil) .. ".") -- twice as likely
	end
	return lines[math.random(1, #lines)]
end

local function setLit(on: boolean)
	if part then
		part.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
		part.Color = if on then Color3.fromRGB(255, 70, 50) else Color3.fromRGB(60, 58, 54)
	end
end

local function ring(myGeneration: number)
	if not part or not prompt then
		return
	end
	ringing = true
	prompt.Enabled = true
	local stopAt = os.clock() + cfg.AnswerWindowSeconds
	while ringing and generation == myGeneration and os.clock() < stopAt do
		setLit(true)
		SoundUtil.playOnce(part, "IntercomBuzz", { Volume = 1, RollOffMaxDistance = 90 })
		Noise.emit(part.Position, cfg.BuzzNoise)
		task.wait(0.6)
		setLit(false)
		task.wait(1.9)
	end
	ringing = false
	if prompt then
		prompt.Enabled = false
	end
	setLit(false)
end

function Intercom.init(map: Instance)
	part = map:WaitForChild("Interact"):FindFirstChild("Intercom") :: BasePart?
	if not part then
		warn("[Intercom] Map.Interact.Intercom is missing; the intercom is off.")
		return
	end
	local p = Instance.new("ProximityPrompt")
	p.ActionText = "Answer"
	p.ObjectText = "Intercom"
	p.HoldDuration = cfg.AnswerHoldSeconds
	p.MaxActivationDistance = 7
	p.RequiresLineOfSight = false
	p.Enabled = false
	p.Parent = part
	prompt = p
	setLit(false)
	p.Triggered:Connect(function(player)
		if not ringing or player:GetAttribute("Downed") or State.get("Phase") ~= "Playing" then
			return
		end
		ringing = false
		say(pickLine())
	end)
end

-- Start buzzing now and then (call when she wakes up).
function Intercom.start()
	generation += 1
	local myGeneration = generation
	task.spawn(function()
		task.wait(cfg.FirstAfterSeconds)
		while generation == myGeneration do
			ring(myGeneration)
			task.wait(math.random(cfg.MinGapSeconds, cfg.MaxGapSeconds))
		end
	end)
end

function Intercom.stop()
	generation += 1
	ringing = false
	if prompt then
		prompt.Enabled = false
	end
	setLit(false)
end

return Intercom
