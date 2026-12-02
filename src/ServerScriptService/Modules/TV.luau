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

-- Night 1 episode of the cursed serial "Pudhu Veedu" (The New House).
TV.NIGHT1_SLIDES = {
	"CHANNEL 13 PRESENTS\n\n'PUDHU VEEDU'\nEpisode 1",
	"A new family moved into Flat 404.",
	"They never lit the lamp\nin the pooja room.",
	"At nine o'clock...\nshe came home.",
	"The pooja room is locked.\nThe key is kept where\nthe milk turns sour.",
	"Oil. Fire. Light the lamp\nbefore midnight...",
	"...or the family becomes\npart of the serial.",
	"She is home now.",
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

-- Plays all slides. This function waits (yields) until the episode ends.
function TV.playSerial(slides: { string })
	SoundUtil.playOnce(screen, "TVOn", { Volume = 0.9 })
	setState("static")
	task.wait(2)
	for _, text in slides do
		setState("slide", text)
		task.wait(Config.Night.SlideSeconds)
		setState("static")
		task.wait(0.35)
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
