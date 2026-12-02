-- Doors: every Part inside Map.Doors becomes a hinged door with an E prompt.
-- The hinge is on the door's left edge (local -X side).
-- Doors can be locked with a custom message and an optional unlock check.

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local State = require(script.Parent:WaitForChild("State"))
local Noise = require(script.Parent:WaitForChild("Noise"))

local Doors = {}

type Door = {
	part: BasePart,
	label: string,
	closedCF: CFrame,
	hingeCF: CFrame,
	offset: CFrame,
	angle: NumberValue,
	open: boolean,
	locked: boolean,
	lockedMessage: string,
	unlockCheck: ((Player) -> boolean)?,
	prompt: ProximityPrompt,
	tween: Tween?,
}

local doors: { [string]: Door } = {}

-- Friendly names shown on the prompt
local LABELS = {
	Door_Front = "Flat 404",
	Door_Bedroom = "Bedroom",
	Door_Bathroom = "Bathroom",
	Door_Kitchen = "Kitchen",
	Door_Pooja = "Pooja room",
	Door_Store = "Store room",
	Door_Balcony = "Balcony",
}

local OPEN_ANGLE = math.rad(95)

local function applyAngle(door: Door)
	door.part.CFrame = door.hingeCF * CFrame.Angles(0, door.angle.Value, 0) * door.offset
end

local function refreshPrompt(door: Door)
	door.prompt.ActionText = if door.open then "Close" else "Open"
end

-- silent: no sound at all. byGhost: creaks, but makes no "noise" the ghost
-- would hear (otherwise she would chase the sound of her own doors).
function Doors.setOpen(name: string, open: boolean, silent: boolean?, byGhost: boolean?)
	local door = doors[name]
	if not door or door.open == open then
		return
	end
	door.open = open
	refreshPrompt(door)
	local tween = TweenService:Create(
		door.angle,
		TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Value = if open then OPEN_ANGLE else 0 }
	)
	if door.tween then
		door.tween:Cancel()
	end
	door.tween = tween
	tween:Play()
	if not silent then
		SoundUtil.playOnce(door.part, "DoorCreak", { Volume = 0.8 })
		if not byGhost then
			Noise.emit(door.part.Position, Config.Noise.Door)
		end
	end
end

function Doors.isOpen(name: string): boolean
	local door = doors[name]
	return door ~= nil and door.open
end

-- Lock a door. `message` is shown when someone tries it.
-- `unlockCheck(player)` (optional) can return true to unlock it on the spot.
function Doors.setLocked(name: string, locked: boolean, message: string?, unlockCheck: ((Player) -> boolean)?)
	local door = doors[name]
	if not door then
		return
	end
	door.locked = locked
	door.lockedMessage = message or "It's locked."
	door.unlockCheck = unlockCheck
	if locked then
		Doors.setOpen(name, false, true)
	end
end

-- Used by the ghost: she opens closed (unlocked) doors that are in her way.
function Doors.openNear(pos: Vector3, radius: number)
	for name, door in doors do
		if not door.open and not door.locked then
			local p = door.closedCF.Position
			if (Vector3.new(p.X, pos.Y, p.Z) - pos).Magnitude <= radius then
				Doors.setOpen(name, true, false, true)
			end
		end
	end
end

-- Close everything instantly (round reset)
function Doors.resetAll()
	for name, door in doors do
		door.locked = false
		door.unlockCheck = nil
		door.open = false
		if door.tween then
			door.tween:Cancel()
			door.tween = nil
		end
		door.angle.Value = 0
		applyAngle(door)
		refreshPrompt(door)
	end
end

function Doors.init(map: Instance)
	local folder = map:WaitForChild("Doors")
	for _, part in folder:GetChildren() do
		if not part:IsA("BasePart") then
			continue
		end
		local closedCF = part.CFrame
		local hingeCF = closedCF * CFrame.new(-part.Size.X / 2, 0, 0)

		-- Let the ghost's pathfinding plan routes through doors
		-- (she opens them when she gets close).
		local modifier = Instance.new("PathfindingModifier")
		modifier.PassThrough = true
		modifier.Parent = part

		local prompt = Instance.new("ProximityPrompt")
		prompt.ObjectText = LABELS[part.Name] or "Door"
		prompt.ActionText = "Open"
		prompt.MaxActivationDistance = 8
		prompt.RequiresLineOfSight = false
		prompt.Parent = part

		local angle = Instance.new("NumberValue")
		angle.Name = "HingeAngle"
		angle.Parent = part

		local door: Door = {
			part = part,
			label = prompt.ObjectText,
			closedCF = closedCF,
			hingeCF = hingeCF,
			offset = hingeCF:Inverse() * closedCF,
			angle = angle,
			open = false,
			locked = false,
			lockedMessage = "It's locked.",
			unlockCheck = nil,
			prompt = prompt,
			tween = nil,
		}
		doors[part.Name] = door

		angle.Changed:Connect(function()
			applyAngle(door)
		end)

		prompt.Triggered:Connect(function(player)
			if player:GetAttribute("Downed") or player:GetAttribute("Hidden") then
				return
			end
			if door.locked then
				if door.unlockCheck and door.unlockCheck(player) then
					door.locked = false
					door.unlockCheck = nil
				else
					State.notify(player, door.lockedMessage, "warn")
					return
				end
			end
			Doors.setOpen(part.Name, not door.open)
		end)
	end
end

return Doors
