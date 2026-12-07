-- Lights: tube lights in every room + the pooja lamp.
-- The flat's power is cut during the night; corridor lights stay on but flicker.
-- Fixing the fuse (Fuse.luau) brings back the tube lights of one wing: Lights.restore().
-- Lights near the ghost flicker (a cheap, very effective warning).
-- The server only decides WHEN a lamp flickers (part attribute FlickerUntil, server time) and
-- whether it is on (attribute On); every client draws the flicker itself
-- (ClientModules/LightFlicker.luau), so each player's "Reduce flashes" setting is respected.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local State = require(script.Parent:WaitForChild("State"))

local Lights = {}

type Lamp = { part: BasePart, light: PointLight, corridor: boolean, restored: boolean }
local lamps: { Lamp } = {}
local flatPower = false
local poojaLamp: BasePart? = nil

local function setLampVisual(lamp: Lamp, on: boolean)
	lamp.light.Enabled = on
	lamp.part.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
	lamp.part.Color = if on then Config.Lights.OnColor else Config.Lights.OffColor
	lamp.part:SetAttribute("On", on)
end

local function shouldBeOn(lamp: Lamp): boolean
	return lamp.corridor or lamp.restored or flatPower
end

local function refresh()
	for _, lamp in lamps do
		setLampVisual(lamp, shouldBeOn(lamp))
	end
end

function Lights.setFlatPower(on: boolean)
	flatPower = on
	State.set("FlatPower", on)
	refresh()
end

-- Power back for these Map.Lights tube lights only (the fixed fuse's wing). Returns how many were found.
function Lights.restore(names: { string }): number
	local found = 0
	for _, lamp in lamps do
		if table.find(names, lamp.part.Name) then
			lamp.restored = true
			found += 1
		end
	end
	refresh()
	return found
end

-- Every restored light goes dark again (a new night).
function Lights.clearRestored()
	for _, lamp in lamps do
		lamp.restored = false
	end
	refresh()
end

local function flicker(lamp: Lamp, duration: number)
	local now = workspace:GetServerTimeNow()
	if (lamp.part:GetAttribute("FlickerUntil") or 0) > now then
		return -- already flickering
	end
	lamp.part:SetAttribute("FlickerUntil", now + duration)
end

-- Make lights near `pos` flicker. Dark rooms (power off) blink ON briefly,
-- which is even scarier.
function Lights.flickerNear(pos: Vector3, radius: number, force: boolean?)
	for _, lamp in lamps do
		if (lamp.part.Position - pos).Magnitude <= radius and (force or math.random() < 0.5) then
			flicker(lamp, 0.4 + math.random() * 0.6)
		end
	end
end

function Lights.setPoojaLamp(lit: boolean)
	if not poojaLamp then
		return
	end
	-- Every light and flame under the lamp part: the map's wick flames live on Attachments.
	for _, d in poojaLamp:GetDescendants() do
		if d:IsA("Light") or d:IsA("Fire") or d:IsA("ParticleEmitter") then
			d.Enabled = lit
		end
	end
end

function Lights.init(map: Instance)
	for _, part in map:WaitForChild("Lights"):GetChildren() do
		if part:IsA("BasePart") then
			local light = Instance.new("PointLight")
			light.Color = Config.Lights.OnColor
			light.Brightness = 1.1
			light.Range = 24
			light.Shadows = true
			light.Parent = part
			local lamp: Lamp = {
				part = part,
				light = light,
				corridor = string.find(part.Name, "Corridor") ~= nil,
				restored = false,
			}
			table.insert(lamps, lamp)
			setLampVisual(lamp, shouldBeOn(lamp))
		end
	end

	-- The pooja lamp (kuthu vilakku): flames + warm light, off at start. The dressed map already
	-- has its own (wick flames and LampLight on Attachments, see tools/studio/dress-props.luau);
	-- the plain block map gets a simple flame and light here instead.
	poojaLamp = map:WaitForChild("Interact"):WaitForChild("PoojaLamp") :: BasePart
	if not poojaLamp:FindFirstChild("LampLight", true) then
		local warm = Instance.new("PointLight")
		warm.Name = "LampLight"
		warm.Color = Color3.fromRGB(255, 170, 80)
		warm.Brightness = 2.2
		warm.Range = 26
		warm.Shadows = true
		warm.Parent = poojaLamp
	end
	if not (poojaLamp:FindFirstChildWhichIsA("Fire", true) or poojaLamp:FindFirstChildWhichIsA("ParticleEmitter", true)) then
		local fire = Instance.new("Fire")
		fire.Name = "LampFire"
		fire.Size = 2 -- the smallest Fire Roblox allows
		fire.Heat = 3
		fire.Color = Color3.fromRGB(255, 160, 60)
		fire.SecondaryColor = Color3.fromRGB(255, 230, 120)
		fire.Parent = poojaLamp
	end
	Lights.setPoojaLamp(false)

	-- Corridor tube lights randomly flicker on their own (old building wiring; faster in later phases).
	task.spawn(function()
		while true do
			local phaseIdx = State.get("NightPhase") or 1
			local phase = Config.Phases and Config.Phases[phaseIdx]
			local minWait = (phase and phase.CorridorFlickerMin) or 5
			local maxWait = (phase and phase.CorridorFlickerMax) or 14
			task.wait(math.random(minWait, maxWait))
			local corridor = {}
			for _, lamp in lamps do
				if lamp.corridor then
					table.insert(corridor, lamp)
				end
			end
			if #corridor > 0 then
				-- (2026-12-06: playtesters did not notice the old 0.3-1.2 s blinks: longer stutters now,
				-- and sometimes a second tube joins in a moment later)
				local lights = Config.Lights or {}
				local shortest = lights.CorridorFlickerMinSeconds or 0.5
				local longest = lights.CorridorFlickerMaxSeconds or 2.4
				flicker(corridor[math.random(1, #corridor)], shortest + math.random() * (longest - shortest))
				if #corridor > 1 and math.random() < (lights.CorridorDoubleChance or 0.35) then
					task.wait(0.2 + math.random() * 0.5)
					flicker(corridor[math.random(1, #corridor)], shortest + math.random() * (longest - shortest))
				end
			end
		end
	end)

	task.spawn(function()
		while true do
			if State.get("PictureTorn") == true then
				for _, lamp in lamps do
					if not lamp.corridor then
						flicker(lamp, Config.Routines.TVPicture.LightStutterSeconds)
					end
				end
			end
			task.wait(Config.Routines.TVPicture.LightStutterInterval)
		end
	end)

	-- Late-night flat ambient flicker (Phases 2 & 3: 10:00 PM+ pressure & panic).
	task.spawn(function()
		while true do
			task.wait(2)
			local phaseIdx = State.get("NightPhase") or 1
			local phase = Config.Phases and Config.Phases[phaseIdx]
			local interval = (phase and phase.FlatFlickerInterval) or 0
			if interval > 0 and State.get("Phase") == "Playing" and State.get("TVDone") == true then
				task.wait(math.max(1, interval * (0.7 + math.random() * 0.6) - 2))
				if State.get("Phase") == "Playing" and State.get("TVDone") == true then
					local flatLamps: { Lamp } = {}
					local nearLamps: { Lamp } = {}
					for _, lamp in lamps do
						if not lamp.corridor then
							table.insert(flatLamps, lamp)
							for _, player in Players:GetPlayers() do
								local char = player.Character
								local r = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
								if r and (r.Position - lamp.part.Position).Magnitude <= 28 then
									table.insert(nearLamps, lamp)
									break
								end
							end
						end
					end
					local pool = if #nearLamps > 0 then nearLamps else flatLamps
					if #pool > 0 then
						flicker(pool[math.random(1, #pool)], 0.35 + math.random() * 0.65)
					end
				end
			end
		end
	end)
end

return Lights
