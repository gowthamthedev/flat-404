-- SoundLab: a developer tool for choosing the game's sounds by ear. Studio only.
-- Turn it on: in Studio, give Workspace the Boolean attribute SoundLab = true and press Play
-- (with StudioServerMode = "Lobby" nothing else gets in the way). ClientMain then starts only this
-- board, nothing else on the client.
-- Left: every sound the game needs (a "slot"). Right: the candidates for that slot, from
-- SoundLabList.luau, and the sound the game plays now. PLAY plays one (again to stop), PICK chooses
-- it. Slots marked "pick 3 or more" take several (the game plays one of them at random).
-- The picks live on the local player as the attribute SoundLabPicks (JSON) and SAVE also prints
-- them to the Output as one line starting with SOUNDLAB_PICKS. They are not stored anywhere else:
-- stopping the playtest forgets them.
-- Every sound plays at about the same loudness (SoundLoudness.gainFor), so the comparison is fair.
-- Keys: 1-9 play the candidates, 0 the sound in the game now, Space stops, Up / Down change slot.
-- The Workspace string attribute SoundLabGroup (e.g. "FOOTSTEPS") shows only that group's slots.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local List = require(script.Parent:WaitForChild("SoundLabList"))
local SoundLoudness = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SoundLoudness"))
local SoundUtil = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SoundUtil"))

local player = Players.LocalPlayer

local SoundLab = {}

local BG = Color3.fromRGB(6, 6, 8)
local CARD = Color3.fromRGB(16, 16, 20)
local RED = Color3.fromRGB(150, 24, 20)
local CREAM = Color3.fromRGB(240, 232, 214)
local WHITE = Color3.fromRGB(242, 240, 236)
local DIM = Color3.fromRGB(160, 154, 146)
local GOLD = Color3.fromRGB(236, 190, 90)
local TYPE_FONT = Enum.Font.SpecialElite
local HAND_FONT = Enum.Font.Kalam

local KEYS = {
	[Enum.KeyCode.Zero] = 0,
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.Five] = 5,
	[Enum.KeyCode.Six] = 6,
	[Enum.KeyCode.Seven] = 7,
	[Enum.KeyCode.Eight] = 8,
	[Enum.KeyCode.Nine] = 9,
}

type Candidate = { id: number, name: string, what: string?, speed: number?, from: number?, to: number?, loop: boolean? }
type Slot = {
	key: string,
	title: string,
	where: string,
	old: string?,
	loop: boolean?,
	multi: number?,
	c: { Candidate },
}
type Choice = { kind: string, set: { [number]: boolean } } -- kind: "list", "old" or "none"

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(className)
	for key, value in props do
		(inst :: any)[key] = value
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function label(props: { [string]: any }, parent: Instance): TextLabel
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextColor3 = CREAM,
		TextSize = 18,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
	}
	for k, v in props do
		defaults[k] = v
	end
	return make("TextLabel", defaults, parent)
end

local function button(text: string, filled: boolean, size: UDim2, parent: Instance): TextButton
	local b = make("TextButton", {
		Size = size,
		BackgroundColor3 = if filled then RED else CARD,
		AutoButtonColor = true,
		Font = Enum.Font.GothamBold,
		Text = text,
		TextSize = 18,
		TextColor3 = WHITE,
	}, parent)
	make("UICorner", { CornerRadius = UDim.new(0, 3) }, b)
	make("UIStroke", {
		Color = CREAM,
		Thickness = 1.5,
		Transparency = 0.45,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, b)
	return b
end

local function setFilled(b: TextButton, filled: boolean)
	b.BackgroundColor3 = if filled then RED else CARD
end

function SoundLab.init()
	if not RunService:IsStudio() then
		return
	end

	-- stand still: the arrow keys and Space belong to the lab
	pcall(function()
		local playerModule = require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule") :: any)
		playerModule:GetControls():Disable()
	end)

	-- the rows to show: all, or only one group's (Workspace attribute SoundLabGroup)
	local onlyGroup = workspace:GetAttribute("SoundLabGroup")
	local shown: { any } = {}
	local inGroup = type(onlyGroup) ~= "string"
	for _, row in List do
		if row.group and type(onlyGroup) == "string" then
			inGroup = row.group == onlyGroup
		end
		if inGroup then
			table.insert(shown, row)
		end
	end
	local slots: { Slot } = {}
	for _, row in shown do
		if row.key then
			table.insert(slots, row)
		end
	end

	local choices: { [string]: Choice } = {}
	local heard: { [string]: boolean } = {}
	for _, slot in slots do
		local set = {}
		for i = 1, math.min(slot.multi or 1, #slot.c) do
			set[i] = true
		end
		choices[slot.key] = { kind = "list", set = set }
	end
	local current = 1
	local master = 0.6
	local playing: { sound: Sound, button: TextButton, gain: number }? = nil

	-- UI -------------------------------------------------------------------------------------
	local gui = make("ScreenGui", {
		Name = "SoundLab",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		DisplayOrder = 100,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, player:WaitForChild("PlayerGui"))
	local root = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = BG,
		BorderSizePixel = 0,
		Active = true,
	}, gui)
	-- everything sits under Roblox's top bar (its menu and chat buttons would cover the title)
	local inset = game:GetService("GuiService").TopbarInset.Height
	if inset <= 0 then
		inset = 58
	end
	local content = make("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, inset),
		Size = UDim2.new(1, 0, 1, -inset),
	}, root)
	local body = make("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(16, 62),
		Size = UDim2.new(1, -32, 1, -74),
	}, content)

	-- top bar
	label({
		Position = UDim2.fromOffset(16, 12),
		Size = UDim2.fromOffset(220, 40),
		Font = TYPE_FONT,
		TextSize = 32,
		TextColor3 = WHITE,
		Text = "SOUND LAB",
	}, content)
	local progress = label({
		Position = UDim2.fromOffset(240, 14),
		Size = UDim2.new(1, -760, 0, 36),
		TextColor3 = DIM,
		TextSize = 17,
		Text = "",
	}, content)
	local bar = make("Frame", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 10),
		Size = UDim2.fromOffset(500, 42),
	}, content)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, bar)
	local volDown = button("VOL -", false, UDim2.fromOffset(74, 40), bar)
	volDown.LayoutOrder = 1
	local volText = label({
		Size = UDim2.fromOffset(56, 40),
		TextXAlignment = Enum.TextXAlignment.Center,
		LayoutOrder = 2,
		Text = "",
	}, bar)
	local volUp = button("VOL +", false, UDim2.fromOffset(74, 40), bar)
	volUp.LayoutOrder = 3
	local stopAll = button("STOP", false, UDim2.fromOffset(90, 40), bar)
	stopAll.LayoutOrder = 4
	local saveBtn = button("SAVE", true, UDim2.fromOffset(110, 40), bar)
	saveBtn.LayoutOrder = 5
	make("Frame", {
		Position = UDim2.fromOffset(16, 56),
		Size = UDim2.new(1, -32, 0, 1),
		BackgroundColor3 = CREAM,
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
	}, content)

	-- left: the slots
	local list = make("ScrollingFrame", {
		Size = UDim2.new(0, 330, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, body)
	make("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, list)

	-- right: the chosen slot
	local pane = make("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(346, 0),
		Size = UDim2.new(1, -346, 1, 0),
	}, body)
	local title = label({
		Size = UDim2.new(1, 0, 0, 36),
		Font = TYPE_FONT,
		TextSize = 30,
		TextColor3 = WHITE,
		TextWrapped = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, pane)
	local where = label({
		Position = UDim2.fromOffset(0, 38),
		Size = UDim2.new(1, 0, 0, 52),
		Font = HAND_FONT,
		TextSize = 24,
		TextColor3 = Color3.fromRGB(220, 212, 196),
		TextYAlignment = Enum.TextYAlignment.Top,
	}, pane)
	local hint = label({
		Position = UDim2.fromOffset(0, 92),
		Size = UDim2.new(1, 0, 0, 22),
		TextSize = 16,
		TextColor3 = GOLD,
	}, pane)
	local rows = make("ScrollingFrame", {
		Position = UDim2.fromOffset(0, 120),
		Size = UDim2.new(1, 0, 1, -172),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, pane)
	make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, rows)
	local noneBtn = button("NONE OF THESE ARE GOOD", false, UDim2.fromOffset(290, 42), pane)
	noneBtn.AnchorPoint = Vector2.new(0, 1)
	noneBtn.Position = UDim2.fromScale(0, 1)
	label({
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(1, 1),
		Size = UDim2.new(1, -310, 0, 42),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 15,
		TextColor3 = DIM,
		Text = "Keys: 1-9 play, 0 the one in the game now, Space stops, Up / Down change sound",
	}, pane)

	-- STATE -> SCREEN ------------------------------------------------------------------------
	local slotButtons: { [string]: TextButton } = {}
	local slotTags: { [string]: TextLabel } = {}
	local rowButtons: { [number]: { play: TextButton, pick: TextButton?, status: TextLabel, run: (() -> ())? } } = {}
	local select: (number) -> ()

	local function letter(i: number): string
		return string.char(64 + i)
	end

	local function tagFor(slot: Slot): string
		local choice = choices[slot.key]
		if choice.kind == "old" then
			return "NOW"
		elseif choice.kind == "none" then
			return "NONE"
		end
		local parts = {}
		for i = 1, #slot.c do
			if choice.set[i] then
				table.insert(parts, letter(i))
			end
		end
		return table.concat(parts, " ")
	end

	local function save(): string
		local out = {}
		for _, slot in slots do
			local choice = choices[slot.key]
			local picked = {}
			if choice.kind == "list" then
				for i, cand in slot.c do
					if choice.set[i] then
						table.insert(picked, { id = cand.id, name = cand.name, speed = cand.speed, from = cand.from, to = cand.to })
					end
				end
			end
			out[slot.key] = { kind = choice.kind, heard = heard[slot.key] == true, picks = picked }
		end
		local json = HttpService:JSONEncode(out)
		player:SetAttribute("SoundLabPicks", json)
		return json
	end

	local function refreshList()
		local count = 0
		for _, slot in slots do
			if heard[slot.key] then
				count += 1
			end
			local b = slotButtons[slot.key]
			b.TextColor3 = if heard[slot.key] then CREAM else DIM
			b.BackgroundColor3 = if slots[current] == slot then RED else CARD
			b.BackgroundTransparency = if slots[current] == slot then 0.1 else 0.4
			slotTags[slot.key].Text = tagFor(slot)
		end
		progress.Text = string.format("Listened to %d of %d sounds", count, #slots)
		volText.Text = string.format("%d%%", math.floor(master * 100 + 0.5))
	end

	local function stop()
		local p = playing
		if p then
			playing = nil
			p.sound:Destroy()
			if p.button.Parent then
				p.button.Text = "PLAY"
				setFilled(p.button, false)
			end
		end
	end

	local function play(slot: Slot, soundId: string, cand: Candidate?, b: TextButton, status: TextLabel)
		if playing and playing.button == b then
			stop()
			return
		end
		stop()
		-- every sound at about the same loudness, so a quiet recording is not judged by its level
		local gain = SoundLoudness.gainFor(soundId)
		local s = make("Sound", {
			Name = "SoundLabSound",
			SoundId = soundId,
			Volume = math.min(10, master * gain),
			PlaybackSpeed = cand and cand.speed or 1,
			Looped = if cand and cand.loop ~= nil then cand.loop else slot.loop == true,
		})
		if cand and (cand.from or cand.to) then
			s.PlaybackRegionsEnabled = true
			s.PlaybackRegion = NumberRange.new(cand.from or 0, cand.to or 600)
		end
		s.Parent = SoundService
		playing = { sound = s, button = b, gain = gain }
		b.Text = "STOP"
		setFilled(b, true)
		status.Text = "loading..."
		s.Ended:Connect(function()
			if playing and playing.sound == s then
				stop()
			end
		end)
		task.spawn(function()
			local started = os.clock()
			while not s.IsLoaded and s.Parent and os.clock() - started < 8 do
				task.wait(0.1)
			end
			if not status.Parent then
				return
			end
			if s.IsLoaded then
				local seconds = s.TimeLength
				if cand and (cand.from or cand.to) then
					seconds = math.min(seconds, cand.to or seconds) - (cand.from or 0)
				end
				status.Text = string.format("%.1f s", seconds / (cand and cand.speed or 1))
			elseif s.Parent then
				status.Text = "won't load"
			end
		end)
		s:Play()
		heard[slot.key] = true
		refreshList()
	end

	local function refreshRows()
		local slot = slots[current]
		local choice = choices[slot.key]
		noneBtn.Text = if choice.kind == "none" then "NONE OF THESE (CHOSEN)" else "NONE OF THESE ARE GOOD"
		setFilled(noneBtn, choice.kind == "none")
		for i, r in rowButtons do
			if r.pick then
				local on = if i == 0 then choice.kind == "old" else (choice.kind == "list" and choice.set[i] == true)
				r.pick.Text = if on then (if i == 0 then "KEPT" else "PICKED") else (if i == 0 then "KEEP" else "PICK")
				setFilled(r.pick, on)
			end
		end
		refreshList()
		save()
	end

	local function choose(i: number)
		local slot = slots[current]
		local choice = choices[slot.key]
		if i == 0 then
			choices[slot.key] = { kind = "old", set = {} }
		elseif slot.multi and choice.kind == "list" then
			choice.set[i] = not choice.set[i] or nil
			if next(choice.set) == nil then
				choice.set[i] = true -- keep at least one
			end
		else
			choices[slot.key] = { kind = "list", set = { [i] = true } }
		end
		refreshRows()
	end

	local function addRow(order: number, i: number, name: string, what: string, soundId: string?, cand: Candidate?, canPick: boolean)
		local slot = slots[current]
		local row = make("Frame", {
			Size = UDim2.new(1, -10, 0, 62),
			BackgroundTransparency = 1,
			LayoutOrder = order,
		}, rows)
		make("Frame", {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = CREAM,
			BackgroundTransparency = 0.88,
			BorderSizePixel = 0,
		}, row)
		local playBtn = button("PLAY", false, UDim2.fromOffset(84, 44), row)
		playBtn.Position = UDim2.fromOffset(0, 8)
		label({
			Position = UDim2.fromOffset(100, 6),
			Size = UDim2.new(1, -330, 0, 26),
			Font = Enum.Font.GothamBold,
			TextWrapped = false,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = (if i == 0 then "0   " else i .. "   ") .. name,
		}, row)
		label({
			Position = UDim2.fromOffset(122, 32),
			Size = UDim2.new(1, -352, 0, 26),
			Font = HAND_FONT,
			TextSize = 21,
			TextColor3 = DIM,
			TextWrapped = false,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = what,
		}, row)
		local status = label({
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -128, 0, 8),
			Size = UDim2.fromOffset(100, 44),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextSize = 15,
			TextColor3 = DIM,
			Text = "",
		}, row)
		local pick: TextButton? = nil
		if canPick then
			local p = button("PICK", false, UDim2.fromOffset(112, 44), row)
			p.AnchorPoint = Vector2.new(1, 0)
			p.Position = UDim2.new(1, 0, 0, 8)
			p.Activated:Connect(function()
				choose(i)
			end)
			pick = p
		end
		local run: (() -> ())? = nil
		if soundId and soundId ~= "" then
			local id: string = soundId
			run = function()
				play(slot, id, cand, playBtn, status)
			end
			playBtn.Activated:Connect(run)
		else
			playBtn.AutoButtonColor = false
			playBtn.TextTransparency = 0.6
		end
		rowButtons[i] = { play = playBtn, pick = pick, status = status, run = run }
	end

	select = function(index: number)
		stop()
		current = math.clamp(index, 1, #slots)
		local slot = slots[current]
		for _, child in rows:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		table.clear(rowButtons)
		title.Text = slot.title
		where.Text = slot.where
		hint.Text = if slot.multi
			then string.format("Pick %d or more: the game plays one of them at random each time.", slot.multi)
			else "Pick one."
		if slot.old then
			local now = SoundUtil.takes(slot.old)[1] -- the first take, when the game picks among several
			if now then
				addRow(0, 0, "The sound in the game now", "", now.id, nil, true)
			end
		end
		for i, cand in slot.c do
			addRow(i, i, cand.name, cand.what or "", "rbxassetid://" .. cand.id, cand, true)
		end
		rows.CanvasPosition = Vector2.zero
		refreshRows()
		-- keep the chosen slot in view in the list
		local b = slotButtons[slot.key]
		local top = b.AbsolutePosition.Y - list.AbsolutePosition.Y + list.CanvasPosition.Y
		if top < list.CanvasPosition.Y or top + b.AbsoluteSize.Y > list.CanvasPosition.Y + list.AbsoluteSize.Y then
			list.CanvasPosition = Vector2.new(0, math.max(0, top - list.AbsoluteSize.Y / 2))
		end
	end

	-- the list of slots
	local order = 0
	local index = 0
	for _, row in shown do
		order += 1
		if row.group then
			label({
				Size = UDim2.new(1, -10, 0, 34),
				Font = TYPE_FONT,
				TextSize = 19,
				TextColor3 = DIM,
				TextYAlignment = Enum.TextYAlignment.Bottom,
				LayoutOrder = order,
				Text = row.group,
			}, list)
		elseif row.key then
			index += 1
			local myIndex = index
			local b = make("TextButton", {
				Size = UDim2.new(1, -10, 0, 34),
				BackgroundColor3 = CARD,
				BackgroundTransparency = 0.4,
				AutoButtonColor = true,
				Font = Enum.Font.GothamMedium,
				TextSize = 16,
				TextColor3 = DIM,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Text = row.title,
				LayoutOrder = order,
			}, list)
			make("UICorner", { CornerRadius = UDim.new(0, 3) }, b)
			make("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 70) }, b)
			slotTags[row.key] = label({
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, 64, 0, 0),
				Size = UDim2.new(0, 60, 1, 0),
				TextXAlignment = Enum.TextXAlignment.Right,
				TextSize = 14,
				TextColor3 = GOLD,
				Text = "",
			}, b)
			b.Activated:Connect(function()
				select(myIndex)
			end)
			slotButtons[row.key] = b
		end
	end

	-- BUTTONS AND KEYS ----------------------------------------------------------------------
	noneBtn.Activated:Connect(function()
		local key = slots[current].key
		if choices[key].kind == "none" then
			local set = {}
			for i = 1, math.min(slots[current].multi or 1, #slots[current].c) do
				set[i] = true
			end
			choices[key] = { kind = "list", set = set }
		else
			choices[key] = { kind = "none", set = {} }
		end
		refreshRows()
	end)
	volDown.Activated:Connect(function()
		master = math.max(0.1, master - 0.1)
		if playing then
			playing.sound.Volume = math.min(10, master * playing.gain)
		end
		refreshList()
	end)
	volUp.Activated:Connect(function()
		master = math.min(1, master + 0.1)
		if playing then
			playing.sound.Volume = math.min(10, master * playing.gain)
		end
		refreshList()
	end)
	stopAll.Activated:Connect(stop)
	saveBtn.Activated:Connect(function()
		print("SOUNDLAB_PICKS " .. save())
		saveBtn.Text = "SAVED"
		task.delay(1.5, function()
			saveBtn.Text = "SAVE"
		end)
	end)
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		local key = input.KeyCode
		if key == Enum.KeyCode.Space then
			stop()
		elseif key == Enum.KeyCode.Down then
			select(current + 1)
		elseif key == Enum.KeyCode.Up then
			select(current - 1)
		elseif KEYS[key] then
			local r = rowButtons[KEYS[key]]
			if r and r.run then
				r.run() -- the same as clicking PLAY on that row
			end
		end
	end)

	select(1)
end

return SoundLab
