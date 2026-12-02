-- Lights: tube lights in every room + the pooja lamp.
-- The flat's power is cut during the night; corridor lights stay on but flicker.
-- Lights near the ghost flicker (a cheap, very effective warning).

local Lights = {}

type Lamp = { part: BasePart, light: PointLight, corridor: boolean, flickering: boolean }
local lamps: { Lamp } = {}
local flatPower = false
local poojaLamp: BasePart? = nil

local ON_COLOR = Color3.fromRGB(235, 245, 255)
local OFF_COLOR = Color3.fromRGB(90, 90, 95)

local function setLampVisual(lamp: Lamp, on: boolean)
	lamp.light.Enabled = on
	lamp.part.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
	lamp.part.Color = if on then ON_COLOR else OFF_COLOR
end

local function shouldBeOn(lamp: Lamp): boolean
	return lamp.corridor or flatPower
end

function Lights.setFlatPower(on: boolean)
	flatPower = on
	for _, lamp in lamps do
		if not lamp.flickering then
			setLampVisual(lamp, shouldBeOn(lamp))
		end
	end
end

local function flicker(lamp: Lamp, duration: number)
	if lamp.flickering then
		return
	end
	lamp.flickering = true
	task.spawn(function()
		local stopAt = os.clock() + duration
		local on = shouldBeOn(lamp)
		while os.clock() < stopAt do
			on = not on
			setLampVisual(lamp, on)
			task.wait(math.random(4, 14) / 100)
		end
		lamp.flickering = false
		setLampVisual(lamp, shouldBeOn(lamp))
	end)
end

-- Make lights near `pos` flicker. Dark rooms (power off) blink ON briefly,
-- which is even scarier.
function Lights.flickerNear(pos: Vector3, radius: number)
	for _, lamp in lamps do
		if (lamp.part.Position - pos).Magnitude <= radius and math.random() < 0.5 then
			flicker(lamp, 0.4 + math.random() * 0.6)
		end
	end
end

function Lights.setPoojaLamp(lit: boolean)
	if not poojaLamp then
		return
	end
	local light = poojaLamp:FindFirstChild("LampLight") :: PointLight?
	local fire = poojaLamp:FindFirstChild("LampFire") :: Fire?
	if light then
		light.Enabled = lit
	end
	if fire then
		fire.Enabled = lit
	end
end

function Lights.init(map: Instance)
	for _, part in map:WaitForChild("Lights"):GetChildren() do
		if part:IsA("BasePart") then
			local light = Instance.new("PointLight")
			light.Color = ON_COLOR
			light.Brightness = 1.1
			light.Range = 24
			light.Shadows = true
			light.Parent = part
			local lamp: Lamp = {
				part = part,
				light = light,
				corridor = string.find(part.Name, "Corridor") ~= nil,
				flickering = false,
			}
			table.insert(lamps, lamp)
			setLampVisual(lamp, shouldBeOn(lamp))
		end
	end

	-- The pooja lamp (kuthu vilakku): a small flame + warm light, off at start.
	poojaLamp = map:WaitForChild("Interact"):WaitForChild("PoojaLamp") :: BasePart
	local warm = Instance.new("PointLight")
	warm.Name = "LampLight"
	warm.Color = Color3.fromRGB(255, 170, 80)
	warm.Brightness = 2.2
	warm.Range = 26
	warm.Shadows = true
	warm.Enabled = false
	warm.Parent = poojaLamp
	local fire = Instance.new("Fire")
	fire.Name = "LampFire"
	fire.Size = 1.2
	fire.Heat = 3
	fire.Color = Color3.fromRGB(255, 160, 60)
	fire.SecondaryColor = Color3.fromRGB(255, 230, 120)
	fire.Enabled = false
	fire.Parent = poojaLamp

	-- Corridor tube lights randomly flicker on their own (old building wiring).
	task.spawn(function()
		while true do
			task.wait(math.random(5, 14))
			local corridor = {}
			for _, lamp in lamps do
				if lamp.corridor then
					table.insert(corridor, lamp)
				end
			end
			if #corridor > 0 then
				flicker(corridor[math.random(1, #corridor)], 0.3 + math.random() * 0.9)
			end
		end
	end)
end

return Lights
