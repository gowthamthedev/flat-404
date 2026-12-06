-- TV: the cursed old TV in the hall.
-- The server only sets attributes on the screen part:
--   TVState = "off" | "static" | "slide"
--   SlideText = the text currently shown
-- Each client draws the picture itself (see ClientModules/TVDisplay.luau),
-- so the static animation is smooth and costs no network traffic.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))

local TV = {}

local screen: BasePart
local glow: SurfaceLight
local staticSound: Sound? = nil
local skipping = false

-- Night 1 episode of the cursed serial "Pudhu Veedu" (The New House).
TV.NIGHT1_SLIDES = {
	"CHANNEL 13 PRESENTS\n\n'PUDHU VEEDU'\nEpisode 1 — 9:00 PM",
	"A new family moved into\nFlat 404 tonight.",
	"Before them lived Valli.\nShe waited every Amavasai\nwith an unlit lamp.",
	"At 1:30 AM the lift stopped\non a floor that shouldn't exist.\nNobody opened 401, 402, or 403.",
	"The power is out.\nYet you are watching\nyour own living room.",
	"The pooja door is locked.\nThe key freezes where\nthe milk turned sour.",
	"Find the oil and fire.\nLight the kuthu vilakku\nbefore midnight...",
	"...or Flat 404 keeps you\nfor Episode 2.",
	"She is standing inside your flat.\n\nTURN AROUND.",
}

local function setState(state: string, text: string?)
	screen:SetAttribute("TVState", state)
	screen:SetAttribute("SlideText", text or "")
	glow.Enabled = state ~= "off"
	if staticSound then
		if state == "off" then
			staticSound:Stop()
		elseif not staticSound.IsPlaying then
			staticSound:Play()
		end
		staticSound.Volume = if state == "static" then 0.6 else 0.15
	end
end

function TV.off()
	setState("off")
end

function TV.static()
	setState("static")
end

local function waitOrSkip(seconds: number): boolean
	local left = seconds
	while left > 0 and not skipping do
		left -= task.wait(math.min(0.1, left))
	end
	return skipping
end

function TV.skip()
	skipping = true
end

-- Plays all slides. This function waits (yields) until the episode ends.
function TV.playSerial(slides: { string })
	skipping = false
	SoundUtil.playOnce(screen, "TVOn", { Volume = 0.9 })
	setState("static")
	if waitOrSkip(2) then
		return
	end
	for _, text in slides do
		setState("slide", text)
		if waitOrSkip(Config.Night.SlideSeconds) then
			break
		end
		setState("static")
		if waitOrSkip(0.35) then
			break
		end
	end
end

function TV.init(map: Instance)
	screen = map:WaitForChild("Interact"):WaitForChild("TVScreen") :: BasePart
	glow = Instance.new("SurfaceLight")
	glow.Face = Enum.NormalId.Front
	glow.Color = Color3.fromRGB(170, 190, 255)
	glow.Brightness = 1.6
	glow.Range = 18
	glow.Angle = 120
	glow.Enabled = false
	glow.Parent = screen
	staticSound = SoundUtil.make(screen, "TVStatic", { Looped = true, Volume = 0.6, RollOffMaxDistance = 45 })
	setState("off")
end

return TV
