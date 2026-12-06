-- TV: the cursed old TV in the hall.
-- The server only sets attributes on the screen part:
--   TVState = "off" | "static" | "slide" | "film"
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

local function setState(state: string, text: string?)
	screen:SetAttribute("SlideText", text or "")
	screen:SetAttribute("TVState", state)
	glow.Enabled = state ~= "off"
	if staticSound then
		if state == "off" then
			staticSound:Stop()
		elseif not staticSound.IsPlaying then
			staticSound:Play()
		end
		SoundUtil.setVolume(staticSound, if state == "static" then staticBaseVolume else 0.15)
	end
end

function TV.setStaticVolume(volume: number)
	staticBaseVolume = volume
	if staticSound and screen and screen:GetAttribute("TVState") == "static" then
		SoundUtil.setVolume(staticSound, staticBaseVolume)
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

-- Runs the broadcast to its cut to static. Clients render from the same server clock.
function TV.playSerial(steps: { string })
	skipping = false
	SoundUtil.playOnce(screen, "TVOn", { Volume = 0.9 })
	setState("static")
	local film = Config.TVFilm
	if waitOrSkip(film.TuneSeconds) then
		return
	end
	if film.Enabled then
		screen:SetAttribute("FilmSteps", table.concat(steps, ","))
		screen:SetAttribute("FilmStartedAt", workspace:GetServerTimeNow())
		setState("film")
		waitOrSkip(film.Seconds)
		setState("static")
		return not skipping
	end
	for _, text in Config.TVFallbackSlides do
		setState("slide", text)
		if waitOrSkip(Config.Night.SlideSeconds) then
			break
		end
		setState("static")
		if waitOrSkip(film.SlideBreakSeconds) then
			break
		end
	end
	setState("static")
	return not skipping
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
