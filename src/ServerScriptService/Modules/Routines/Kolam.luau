-- Routine "Draw the kolam" (Hall, inside the front door). Nine rice-flour dots on the floor in a
-- 3 x 3 grid. Through the phone camera, gold numbers show tonight's line: 1 to 5, each dot next to
-- the last. Kneel at dot 1 and hold E, then at dot 2, and so on: every right dot draws the line
-- on. A wrong dot smudges it all and you start again from 1. You kneel with your back to the
-- room while you draw; she may come in through the hall.
-- Map.Markers.Routine_Kolam: the centre dot, on the floor. Tunables: Config.Routines.Kolam.

local Kolam = {
	Id = "Kolam",
	Label = "Draw the kolam",
	Where = "Hall, by the front door",
	Order = 47,
}

local FLOUR = Color3.fromRGB(242, 238, 226)

-- A dot is a number: column * 10 + row, both 1..3.
local function dotId(column: number, row: number): number
	return column * 10 + row
end

-- A line through `count` different dots of the 3 x 3 grid, each next to the last (diagonals too).
local function makePath(count: number): { number }
	for _ = 1, 50 do
		local path = { dotId(math.random(1, 3), math.random(1, 3)) }
		while #path < count do
			local last = path[#path]
			local options = {}
			for dx = -1, 1 do
				for dz = -1, 1 do
					local column, row = last // 10 + dx, last % 10 + dz
					local id = dotId(column, row)
					if (dx ~= 0 or dz ~= 0) and column >= 1 and column <= 3 and row >= 1 and row <= 3 and not table.find(path, id) then
						table.insert(options, id)
					end
				end
			end
			if #options == 0 then
				break
			end
			table.insert(path, options[math.random(1, #options)])
		end
		if #path == count then
			return path
		end
	end
	return { 11, 21, 31, 32, 33 }
end

function Kolam.Setup(ctx)
	local cfg = ctx.config
	local centre = ctx.marker("Routine_Kolam").Position
	local spacing = cfg.Spacing
	local path = makePath(math.clamp(cfg.Dots, 2, 9))
	local floorY = centre.Y

	local function dotPosition(dot: number): Vector3
		return Vector3.new(centre.X + (dot // 10 - 2) * spacing, floorY, centre.Z + (dot % 10 - 2) * spacing)
	end

	-- the dots, as one model so one glow covers them all
	local dots = Instance.new("Model")
	dots.Name = "KolamDots"
	dots.Parent = ctx.folder
	local lines: { BasePart } = {}
	local drawn = 0

	local function clearLines()
		for _, line in lines do
			line:Destroy()
		end
		table.clear(lines)
	end

	local function drawLine(a: number, b: number)
		local p0, p1 = dotPosition(a), dotPosition(b)
		local length = (p1 - p0).Magnitude
		local mid = (p0 + p1) / 2 + Vector3.new(0, 0.02, 0)
		table.insert(
			lines,
			ctx.part({
				Name = "KolamLine",
				Size = Vector3.new(0.14, 0.02, length + 0.14),
				CFrame = CFrame.lookAt(mid, mid + (p1 - p0)),
				Color = FLOUR,
			})
		)
	end

	for gx = 1, 3 do
		for gz = 1, 3 do
			local dot = dotId(gx, gz)
			local pos = dotPosition(dot)
			local part = ctx.part({
				Name = "KolamDot",
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(0.03, 0.34, 0.34),
				CFrame = CFrame.new(pos + Vector3.new(0, 0.015, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				Color = FLOUR,
			})
			part.Parent = dots
			-- its number in tonight's line, camera only, on the floor beside the dot
			local step = table.find(path, dot)
			if step then
				local plate = ctx.part({
					Name = "KolamNumber",
					Size = Vector3.new(0.8, 0.02, 0.8),
					-- turned so the number reads upright for someone coming in from the hall (facing north)
					CFrame = CFrame.new(pos + Vector3.new(0.55, 0.01, 0.55)) * CFrame.Angles(0, math.rad(90), 0),
					Transparency = 1,
				})
				ctx.clue(plate, tostring(step), { face = Enum.NormalId.Top, rotation = 0, font = Enum.Font.GothamBlack })
			end
			ctx.prompt(part, {
				action = "Draw to this dot",
				object = "Kolam",
				hold = cfg.HoldSeconds,
				distance = cfg.PromptDistance,
			}, function(player)
				local wanted = path[drawn + 1]
				if dot == wanted then
					if drawn >= 1 then
						drawLine(path[drawn], dot)
					end
					drawn += 1
					ctx.setProgress(drawn .. "/" .. #path)
					if drawn == #path then
						ctx.markBusy(player, 0)
						local lastLine = lines[#lines]
						if ctx.triggerBeat(player, lastLine.Position) then
							local size = lastLine.Size
							lastLine.Size = Vector3.new(size.X * 3, size.Y, size.Z * 0.68)
							lastLine.Transparency = 0.48
						end
						ctx.complete(player, false)
					else
						ctx.markBusy(player, 4)
					end
				else
					clearLines()
					drawn = 0
					ctx.markBusy(player, 0)
					ctx.setProgress("0/" .. #path)
					ctx.State.notify(
						player,
						"Wrong dot: the line wanders off and smudges. Start again from dot 1 (phone camera).",
						"warn"
					)
				end
			end)
		end
	end
	ctx.glow(dots)
	ctx.setProgress("0/" .. #path)
end

return Kolam
