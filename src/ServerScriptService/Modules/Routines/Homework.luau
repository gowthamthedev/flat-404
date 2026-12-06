-- Routine "Stack the homework" (Study). Four notebooks lie around the study: on the cot, the
-- bookshelf, the floor and the chair. Each has its subject written big on the cover. Tonight's
-- order is written in gold on the study wall, seen only through the phone camera
-- (Map.Markers.Clue_Homework). Tap a notebook to put it on the pile on the desk, in that order.
-- A wrong notebook on top of the pile: the pile slides off the desk (noise) and every notebook
-- is back where it lay. A wrong first notebook only gets a hint.
-- Map.Markers.Routine_Notebook_1..4 (where the notebooks lie) and Routine_HomeworkPile (the desk)
-- mark the surfaces the notebooks lie on. Tunables: Config.Routines.Homework.

local Homework = {
	Id = "Homework",
	Label = "Stack the homework",
	Where = "Study",
	Order = 70,
}

local COVERS = { -- the subject is also written on the cover, so colour is never the only cue
	TAMIL = Color3.fromRGB(150, 58, 50),
	MATHS = Color3.fromRGB(58, 88, 140),
	ENGLISH = Color3.fromRGB(66, 118, 78),
	SCIENCE = Color3.fromRGB(186, 146, 56),
}
local BOOK = Vector3.new(0.85, 0.08, 1.15)

local function shuffled<T>(list: { T }): { T }
	local out = table.clone(list)
	for i = #out, 2, -1 do
		local j = math.random(1, i)
		out[i], out[j] = out[j], out[i]
	end
	return out
end

local function coverLabel(book: BasePart, subject: string)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Cover"
	gui.Face = Enum.NormalId.Top
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 80
	gui.LightInfluence = 0.6
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = UDim2.fromScale(0.86, 0.36)
	label.BackgroundColor3 = Color3.fromRGB(240, 236, 222)
	label.BorderSizePixel = 0
	label.Font = Enum.Font.SourceSansBold
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(30, 30, 34)
	label.Text = if subject == "TAMIL" then "TAMIL · Valli Miss" else subject
	label.Rotation = 90 -- along the notebook's length; the top of the words points along its LookVector
	label.Parent = gui
	gui.Parent = book
end

function Homework.Setup(ctx)
	local cfg = ctx.config
	local Config = ctx.Config
	local subjects: { string } = cfg.Subjects
	local order = shuffled(subjects) -- tonight's pile, first (bottom) to last
	local spots = shuffled({ 1, 2, 3, 4 })
	local pile = ctx.marker("Routine_HomeworkPile")

	-- turn a notebook so its cover reads the right way up for someone in the middle of the room
	-- (the middle of the notebook spots and the pile)
	local middle = pile.Position
	for i = 1, 4 do
		middle += ctx.marker("Routine_Notebook_" .. i).Position
	end
	middle /= 5
	local function facing(position: Vector3, wobble: number): CFrame
		local away = Vector3.new(position.X - middle.X, 0, position.Z - middle.Z)
		if away.Magnitude < 0.1 then
			away = Vector3.new(0, 0, 1)
		end
		return CFrame.lookAt(position, position + away) * CFrame.Angles(0, math.rad(math.random(-wobble, wobble)), 0)
	end

	ctx.clue(
		"Clue_Homework",
		string.format("VALLI MISS — STACK:\n1 %s   2 %s\n3 %s   4 %s", order[1], order[2], order[3], order[4])
	)

	type Book = { part: BasePart, home: CFrame, prompt: any }
	local books: { [string]: Book } = {}
	local stacked = 0
	local onPile: { string } = {}

	local function progress()
		ctx.setProgress(stacked .. "/" .. #order)
	end

	local function topple()
		for _, subject in onPile do
			local book = books[subject]
			book.part.CFrame = book.home
			book.prompt.want(true)
		end
		table.clear(onPile)
		stacked = 0
		progress()
	end

	for i, subject in subjects do
		local spot = ctx.marker("Routine_Notebook_" .. spots[i])
		local home = facing(spot.Position + Vector3.new(0, BOOK.Y / 2, 0), 25)
		local part = ctx.part({
			Name = "Notebook_" .. subject,
			Size = BOOK,
			Color = COVERS[subject] or Color3.fromRGB(120, 120, 120),
			Material = Enum.Material.Fabric,
			CFrame = home,
		})
		coverLabel(part, subject)
		ctx.glow(part)
		local book: Book = { part = part, home = home, prompt = nil }
		book.prompt = ctx.prompt(part, { action = "Put on the pile", object = subject .. " notebook" }, function(player)
			if table.find(onPile, subject) then
				return
			end
			local wanted = order[stacked + 1]
			if subject == wanted then
				stacked += 1
				table.insert(onPile, subject)
				part.CFrame = facing(pile.Position + Vector3.new(0, BOOK.Y / 2 + (stacked - 1) * BOOK.Y, 0), 8)
				book.prompt.want(false)
				progress()
				if stacked == #order - 1 then
					ctx.triggerBeat(player, pile.Position)
				end
				if stacked == #order then
					ctx.complete(player, player.DisplayName .. " stacked the homework in her order.")
				end
			elseif stacked == 0 then
				ctx.State.notify(
					player,
					"Not that one first. Her order is written on the study wall (phone camera).",
					"info"
				)
			else
				topple()
				ctx.Noise.emit(pile.Position, Config.Noise.BooksFall)
				ctx.SoundUtil.playOnce(pile, "BooksFall", { Volume = 0.9 })
				ctx.notifyNear(
					pile.Position,
					30,
					"Wrong order! The pile slides off the desk and the notebooks scatter back where they were.",
					"warn"
				)
			end
		end)
		books[subject] = book
	end
	progress()
end

return Homework
