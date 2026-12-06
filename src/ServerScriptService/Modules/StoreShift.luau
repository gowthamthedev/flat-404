-- StoreShift: "things shifting behind the shelves" in the store room (the dark maze).
-- While a standing player is in the store room, every so often a carton on a rack the
-- player cannot see (a rack's tin back is in the way) slides a little along its shelf,
-- with a scrape. It makes no Noise, so it never calls the ghost. The cartons are the
-- Map.Decor.Store.ShiftingCarton folders (tools/furnish.py); they go home every night.

local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SoundUtil = require(Shared:WaitForChild("SoundUtil"))
local State = require(script.Parent:WaitForChild("State"))

local StoreShift = {}

type Carton = {
	parts: { BasePart },
	home: { CFrame },
	axis: Vector3, -- along the shelf
	step: number, -- -1, 0 or 1: how far from home it has slid
}

local cartons: { Carton } = {}
local tweens: { Tween } = {}
local roomMin = Vector3.zero
local roomMax = Vector3.zero
local started = false

local function inRoom(pos: Vector3): boolean
	return pos.X > roomMin.X and pos.X < roomMax.X and pos.Z > roomMin.Z and pos.Z < roomMax.Z
end

local function hiddenFrom(eye: Vector3, carton: Carton, character: Model): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { character }
	for _, part in carton.parts do
		table.insert(ignore, part)
	end
	params.FilterDescendantsInstances = ignore
	local target = carton.parts[1].Position
	return workspace:Raycast(eye, target - eye, params) ~= nil
end

local function slide(carton: Carton)
	local cfg = Config.StoreShift
	local step = if carton.step ~= 0 then 0 elseif math.random() < 0.5 then -1 else 1
	carton.step = step
	local info = TweenInfo.new(cfg.SlideSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
	for i, part in carton.parts do
		local tween = TweenService:Create(part, info, { CFrame = carton.home[i] + carton.axis * (cfg.Offset * step) })
		table.insert(tweens, tween)
		tween.Completed:Once(function()
			local at = table.find(tweens, tween)
			if at then
				table.remove(tweens, at)
			end
		end)
		tween:Play()
	end
	SoundUtil.playOnce(carton.parts[1], "ShelfScrape", { Volume = 0.8 })
end

-- One try: pick a standing player in the store room and a carton behind a rack near them.
function StoreShift.tryShift(): boolean
	local cfg = Config.StoreShift
	local players = Players:GetPlayers()
	for i = #players, 2, -1 do -- shuffle, so it is not always the same player
		local j = math.random(1, i)
		players[i], players[j] = players[j], players[i]
	end
	for _, player in players do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and character and inRoom(root.Position) and not player:GetAttribute("Downed")
			and not player:GetAttribute("Hidden") then
			local eye = root.Position + Vector3.new(0, 1.5, 0)
			local candidates = {}
			for _, carton in cartons do
				local d = (carton.parts[1].Position - eye).Magnitude
				if d >= cfg.MinDistance and d <= cfg.MaxDistance and hiddenFrom(eye, carton, character) then
					table.insert(candidates, carton)
				end
			end
			if #candidates > 0 then
				slide(candidates[math.random(1, #candidates)])
				return true
			end
		end
	end
	return false
end

-- Shift one unseen carton near a specific player (or fall back to tryShift).
function StoreShift.triggerFor(player: Player): boolean
	local cfg = Config.StoreShift
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root and character and inRoom(root.Position) and not player:GetAttribute("Downed") and not player:GetAttribute("Hidden") then
		local eye = root.Position + Vector3.new(0, 1.5, 0)
		local candidates = {}
		for _, carton in cartons do
			local d = (carton.parts[1].Position - eye).Magnitude
			if d >= cfg.MinDistance and d <= cfg.MaxDistance and hiddenFrom(eye, carton, character) then
				table.insert(candidates, carton)
			end
		end
		if #candidates > 0 then
			slide(candidates[math.random(1, #candidates)])
			return true
		end
	end
	return StoreShift.tryShift()
end

function StoreShift.reset()
	for _, tween in tweens do
		tween:Cancel()
	end
	table.clear(tweens)
	for _, carton in cartons do
		carton.step = 0
		for i, part in carton.parts do
			part.CFrame = carton.home[i]
		end
	end
end

function StoreShift.init(map: Instance)
	local floor = map:WaitForChild("Structure"):FindFirstChild("Floor_Store") :: BasePart?
	local store = map:WaitForChild("Decor"):FindFirstChild("Store")
	if not floor or not store then
		warn("StoreShift: Map.Structure.Floor_Store or Map.Decor.Store is missing; no shifting shelves")
		return
	end
	roomMin = floor.Position - floor.Size / 2
	roomMax = floor.Position + floor.Size / 2
	for _, folder in store:GetChildren() do
		if folder.Name == "ShiftingCarton" then
			local parts: { BasePart } = {}
			local box: BasePart? = nil
			for _, part in folder:GetChildren() do
				if part:IsA("BasePart") then
					if part.Name == "CardboardBox" then
						box = part
					else
						table.insert(parts, part)
					end
				end
			end
			if box then
				table.insert(parts, 1, box) -- the box first: its position is the carton's
				local home = {}
				for i, part in parts do
					home[i] = part.CFrame
				end
				-- the longer side of the box lies along the shelf
				local axis = if box.Size.X >= box.Size.Z then box.CFrame.RightVector else box.CFrame.LookVector
				table.insert(cartons, { parts = parts, home = home, axis = Vector3.new(axis.X, 0, axis.Z).Unit, step = 0 })
			end
		end
	end
	if started or Config.Story.Guided then
		return
	end
	started = true
	task.spawn(function()
		while true do
			local cfg = Config.StoreShift
			task.wait(cfg.MinDelay + math.random() * (cfg.MaxDelay - cfg.MinDelay))
			if State.get("Phase") == "Playing" and State.get("CutsceneBuffer") ~= true then
				StoreShift.tryShift()
			end
		end
	end)
end

return StoreShift
