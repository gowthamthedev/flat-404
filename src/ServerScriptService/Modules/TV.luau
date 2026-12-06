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
local staticBaseVolume = 0.6

-- Night 1 broadcast on Nizhal TV: "Pudhu Veedu" (The New House) — short slides that
-- foreshadow THIS flat, THIS family's chores, 403's bolted door, and the sofa scare.
TV.NIGHT1_SLIDES = {
	string.upper(Config.Story.ChannelName) .. "\n\n" .. string.upper(Config.Story.SerialName) .. "\n9:00 PM — FLAT 404",
	"Unplugged at the wall.\nYet the screen remembers\nwhat happened at 1:30 AM.",
	"Valli Miss taught here.\nHer milk and notebooks\nare where she left them.",
	"Follow her wet footprints.\n403 never opened.\nPaati left a lamp for us.",
	"SHE IS BEHIND THE SOFA.\n\nTURN AROUND.",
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
		staticSound.Volume = if state == "static" then staticBaseVolume else 0.15
	end
end

function TV.setStaticVolume(volume: number)
	staticBaseVolume = volume
	if staticSound and screen and screen:GetAttribute("TVState") == "static" then
		staticSound.Volume = staticBaseVolume
	end
end

function TV.off()
	staticBaseVolume = 0.6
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
function TV.playSerial(slides: { string }, onLastSlide: (() -> ())?)
	skipping = false
	SoundUtil.playOnce(screen, "TVOn", { Volume = 0.9 })
	setState("static")
	if waitOrSkip(2) then
		return
	end
	for index, text in slides do
		setState("slide", text)
		if index == #slides and onLastSlide then
			onLastSlide()
		end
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
