-- Routine "Shut the windows" (Bedroom, Paati's room, Bathroom). Three windows stand open
-- tonight, both glass leaves swung into the room. Hold the prompt to shut one. The wind throws a
-- shut window open again (a loud bang) unless all three are shut within WindSeconds of it, so
-- it goes best with two players spread across the wing.
-- Map.Markers.WindowPlate_<Spot>: a plate the size of the window opening, just inside the wall,
-- its Front (-Z) facing into the room; the leaves are built on it. Map.Markers.Routine_Window_<Spot>:
-- the prompt, 2 studs into the room among the open leaves. The window's own glass
-- (Map.Structure WindowGlass and the middle bar) is hidden while it stands open.
-- Tunables: Config.Routines.Windows.

local TweenService = game:GetService("TweenService")

local Windows = {
	Id = "Windows",
	Label = "Shut the windows",
	Where = "Bedrooms",
	Order = 40,
}

local FRAME = Color3.fromRGB(62, 86, 72) -- the flat's green window frames (tools/flatmap.py C_FRAME)
local GLASS = Color3.fromRGB(150, 175, 185)
local OPEN_DEGREES = 80

type Window = {
	spot: string,
	marker: BasePart,
	leaves: { { parts: { BasePart }, open: CFrame, shut: CFrame, glow: Highlight? } },
	hidden: { { part: BasePart, transparency: number } },
	shut: boolean,
	token: number,
	prompt: any,
}

-- The window's own glass pane and middle bar in Map.Structure (hidden while it stands open).
local function paneParts(structure: Instance?, marker: BasePart): { BasePart }
	if not structure then
		return {}
	end
	local glass: BasePart? = nil
	local best = 3
	for _, part in structure:GetChildren() do
		if part:IsA("BasePart") and part.Name == "WindowGlass" then
			local d = (part.Position - marker.Position).Magnitude
			if d < best then
				best, glass = d, part
			end
		end
	end
	if not glass then
		return {}
	end
	local found = { glass :: BasePart }
	for _, part in structure:GetChildren() do
		if part:IsA("BasePart") and part.Name == "WindowFrame" and (part.Position - glass.Position).Magnitude < 0.35 then
			table.insert(found, part)
		end
	end
	return found
end

function Windows.Setup(ctx)
	local cfg = ctx.config
	local Config = ctx.Config
	local structure = ctx.map:FindFirstChild("Structure")
	local list: { Window } = {}

	local function shutCount(): number
		local n = 0
		for _, w in list do
			if w.shut then
				n += 1
			end
		end
		return n
	end

	local function setLeaves(w: Window, open: boolean, animate: boolean)
		for _, leaf in w.leaves do
			local goal = if open then leaf.open else leaf.shut
			for _, part in leaf.parts do
				if animate then
					TweenService:Create(part, TweenInfo.new(0.35, Enum.EasingStyle.Quad), { CFrame = goal }):Play()
				else
					part.CFrame = goal
				end
			end
			-- only the windows still open glow
			if leaf.glow then
				leaf.glow.Adornee = if open then leaf.parts[1] else nil
			end
		end
		for _, h in w.hidden do
			h.part.Transparency = if open then 1 else h.transparency
		end
	end

	local function setOpen(w: Window, open: boolean)
		w.shut = not open
		w.token += 1
		setLeaves(w, open, true)
		w.prompt.want(open)
		ctx.setProgress(shutCount() .. "/" .. #list)
	end

	for _, spot in cfg.Spots do
		local marker = ctx.marker("WindowPlate_" .. spot)
		local promptAt = ctx.marker("Routine_Window_" .. spot)
		local width, height = marker.Size.X, marker.Size.Y
		local w: Window = {
			spot = spot,
			marker = marker,
			leaves = {},
			hidden = {},
			shut = false,
			token = 0,
			prompt = nil,
		}
		for _, part in paneParts(structure, marker) do
			table.insert(w.hidden, { part = part, transparency = part.Transparency })
		end
		ctx.onCleanup(function()
			for _, h in w.hidden do
				h.part.Transparency = h.transparency
			end
		end)
		for _, side in { -1, 1 } do
			-- hinge on the window's edge; a shut leaf fills half the opening, an open one sticks
			-- out into the room (the marker's Front, -Z)
			local hinge = marker.CFrame * CFrame.new(side * width / 2, 0, -0.1)
			local shut = hinge * CFrame.new(-side * width / 4, 0, 0)
			local open = hinge * CFrame.Angles(0, math.rad(-side * OPEN_DEGREES), 0) * CFrame.new(-side * width / 4, 0, 0)
			-- a green wooden leaf with a thicker glass pane in the same place: the wood shows as
			-- a frame round the glass on both faces
			local leafWidth = width / 2 - 0.04
			local wood = ctx.part({
				Name = "WindowLeaf",
				Size = Vector3.new(leafWidth, height, 0.1),
				Color = FRAME,
				Material = Enum.Material.Wood,
				CFrame = open,
			})
			local glass = ctx.part({
				Name = "WindowLeafGlass",
				Size = Vector3.new(math.max(0.2, leafWidth - 0.3), math.max(0.2, height - 0.3), 0.12),
				Color = GLASS,
				Material = Enum.Material.Glass,
				Transparency = 0.45,
				CFrame = open,
			})
			table.insert(w.leaves, { parts = { wood, glass }, open = open, shut = shut, glow = ctx.glow(wood) })
		end
		setLeaves(w, true, false)
		w.prompt = ctx.prompt(promptAt, { action = "Shut the window", object = "Open window", hold = cfg.HoldSeconds }, function(player)
			if w.shut then
				return
			end
			setOpen(w, false)
			ctx.Noise.emit(marker.Position, Config.Noise.Window)
			ctx.SoundUtil.playOnce(marker, "WindowBang", { Volume = 0.5 })
			if shutCount() == #list then
				ctx.markBusy(player, 0)
				ctx.complete(player, player.DisplayName .. " shut the last window. The wind dies down.")
				return
			end
			ctx.markBusy(player, 8)
			-- the wind throws it open again unless the rest are shut in time
			local mine = w.token
			ctx.delay(cfg.WindSeconds, function()
				if w.shut and w.token == mine and shutCount() < #list then
					setOpen(w, true)
					ctx.Noise.emit(marker.Position, Config.Noise.WindowBang)
					ctx.SoundUtil.playOnce(marker, "WindowBang", { Volume = 1 })
					ctx.notifyNear(marker.Position, 40, "BANG! The wind threw a window open again. Shut them all, quickly.", "warn")
				end
			end)
		end)
		table.insert(list, w)
	end
	ctx.setProgress("0/" .. #list)
end

return Windows
