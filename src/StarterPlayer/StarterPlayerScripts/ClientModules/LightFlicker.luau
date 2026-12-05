-- LightFlicker: draws the tube-light flicker on THIS screen.
-- The server (Lights.luau) decides when a lamp flickers (part attribute FlickerUntil, in server
-- time) and whether the lamp is on (attribute On). This only changes how it looks here, and it
-- puts the lamp back to the server's state when the flicker ends.
--   Normal:          the old fast blinking (dark rooms blink ON, lit rooms blink off).
--   Reduce flashes:  no blinking. A lit lamp dims slowly and comes back; a dark one glows
--                    faintly and fades. Still a warning that she is near, never a strobe.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local player = Players.LocalPlayer
local LightFlicker = {}

local TAU = 2 * math.pi
local active: { [BasePart]: boolean } = {}

local function reduced(): boolean
	return player:GetAttribute("ReduceFlashes") == true
end

local function show(part: BasePart, light: PointLight, on: boolean)
	light.Enabled = on
	part.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
	part.Color = if on then Config.Lights.OnColor else Config.Lights.OffColor
end

local function run(part: BasePart)
	if active[part] then
		return -- the running loop reads FlickerUntil again, so a longer flicker just extends it
	end
	local light = part:FindFirstChildOfClass("PointLight")
	if not light then
		return
	end
	active[part] = true
	local brightness = light.Brightness
	local on = part:GetAttribute("On") == true
	local started = os.clock()
	local wave = 0
	-- with Reduce flashes a pulse that is still going finishes smoothly instead of snapping back
	while part.Parent
		and (workspace:GetServerTimeNow() < (part:GetAttribute("FlickerUntil") or 0) or (reduced() and wave > 0.03))
	do
		local steady = part:GetAttribute("On") == true
		if reduced() then
			-- 0 -> 1 -> 0 once per ReducedPulseSeconds, smooth
			wave = 0.5 - 0.5 * math.cos((os.clock() - started) * TAU / Config.Lights.ReducedPulseSeconds)
			show(part, light, steady)
			if steady then
				light.Brightness = brightness * (1 - 0.6 * wave)
			else
				light.Enabled = wave > 0.02
				light.Brightness = brightness * 0.3 * wave
			end
			RunService.Heartbeat:Wait()
		else
			wave = 0
			light.Brightness = brightness
			on = not on
			show(part, light, on)
			task.wait(math.random(4, 14) / 100)
		end
	end
	light.Brightness = brightness
	if part.Parent then
		show(part, light, part:GetAttribute("On") == true)
	end
	active[part] = nil
end

local function watch(part: Instance)
	if not part:IsA("BasePart") then
		return
	end
	part:GetAttributeChangedSignal("FlickerUntil"):Connect(function()
		task.spawn(run, part)
	end)
end

function LightFlicker.init()
	local lights = workspace:WaitForChild("Map"):WaitForChild("Lights")
	for _, part in lights:GetChildren() do
		watch(part)
	end
	lights.ChildAdded:Connect(watch)
end

return LightFlicker
