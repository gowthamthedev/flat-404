-- TVDisplay: draws the cursed TV picture on YOUR screen.
-- The server only sets attributes on Map.Interact.TVScreen:
--   TVState = "off" | "static" | "slide",  SlideText = "..."
-- We put a SurfaceGui in PlayerGui and point it at the screen (Adornee),
-- then animate the static locally so it's smooth for everyone.
-- GameState PictureTorn (Routines/TVPicture.luau): the picture tears, bands of static slide
-- sideways until someone holds the tracking knob (slower and smaller with Reduce flashes).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local player = Players.LocalPlayer
local gameState = ReplicatedStorage:WaitForChild("GameState")

local TVDisplay = {}

local COLS, ROWS = 24, 16
local STATIC_INTERVAL = 1 / 12
-- Reduce flashes (player attribute ReduceFlashes): slower static with less contrast
local REDUCED_STATIC_INTERVAL = 1 / 3
local REDUCED_MIN_SHADE, REDUCED_MAX_SHADE = 60, 120
local STATIC_DISTANCE = 45
local MIN_VIEW_DOT = 0.5
local MIN_SHADE, MAX_SHADE = 20, 230
local shades: { Color3 } = {}
for value = MIN_SHADE, MAX_SHADE do
	shades[value] = Color3.fromRGB(value, value, value)
end

function TVDisplay.init()
	local screen = workspace:WaitForChild("Map"):WaitForChild("Interact"):WaitForChild("TVScreen") :: BasePart

	local gui = Instance.new("SurfaceGui")
	gui.Name = "CursedTV"
	gui.Adornee = screen
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.LightInfluence = 0
	gui.Brightness = 1.2
	gui.ResetOnSpawn = false
	gui.Parent = player:WaitForChild("PlayerGui")

	local background = Instance.new("Frame")
	background.Size = UDim2.fromScale(1, 1)
	background.BackgroundColor3 = Color3.fromRGB(4, 4, 6)
	background.BorderSizePixel = 0
	background.ClipsDescendants = true -- the torn picture's bands slide off the edge
	background.Parent = gui

	-- Static: a grid of grey cells that keeps its last picture between updates.
	local staticFrame = Instance.new("Frame")
	staticFrame.Size = UDim2.fromScale(1, 1)
	staticFrame.BackgroundTransparency = 1
	staticFrame.Parent = background
	local cells: { Frame } = {}
	local cellRow: { number } = {}
	local cellCol: { number } = {}
	for y = 0, ROWS - 1 do
		for x = 0, COLS - 1 do
			local cell = Instance.new("Frame")
			cell.BorderSizePixel = 0
			cell.Size = UDim2.fromScale(1 / COLS, 1 / ROWS)
			cell.Position = UDim2.fromScale(x / COLS, y / ROWS)
			cell.BackgroundColor3 = shades[math.random(MIN_SHADE, MAX_SHADE)]
			cell.Parent = staticFrame
			table.insert(cells, cell)
			cellRow[#cells] = y
			cellCol[#cells] = x
		end
	end

	-- The serial's slide
	local slide = Instance.new("TextLabel")
	slide.Size = UDim2.fromScale(0.9, 0.8)
	slide.Position = UDim2.fromScale(0.05, 0.1)
	slide.BackgroundTransparency = 1
	slide.Font = Enum.Font.SpecialElite
	slide.TextScaled = true
	slide.TextColor3 = Color3.fromRGB(240, 235, 220)
	slide.TextStrokeTransparency = 0.3
	slide.Text = ""
	slide.ZIndex = 3
	slide.Parent = background

	local logo = Instance.new("TextLabel")
	logo.Size = UDim2.fromScale(0.25, 0.12)
	logo.Position = UDim2.fromScale(0.72, 0.04)
	logo.BackgroundTransparency = 1
	logo.Font = Enum.Font.GothamBlack
	logo.TextScaled = true
	logo.TextColor3 = Color3.fromRGB(220, 40, 40)
	logo.Text = Config.Story and Config.Story.ChannelTag or "NIZHAL"
	logo.ZIndex = 3
	logo.Parent = background

	local staticThread: thread? = nil
	local scareSlide = false
	local torn = false
	local tearPhase = 0
	local shifted = false
	local function placeCells(shifts: { number }?)
		for i, cell in cells do
			local shift = if shifts then shifts[cellRow[i]] else 0
			cell.Position = UDim2.fromScale(cellCol[i] / COLS + shift, cellRow[i] / ROWS)
		end
		shifted = shifts ~= nil
	end
	local function animateStatic()
		while true do
			local calm = player:GetAttribute("ReduceFlashes") == true
			task.wait(if calm then REDUCED_STATIC_INTERVAL else STATIC_INTERVAL)
			local camera = workspace.CurrentCamera
			if not camera then
				continue
			end
			local cameraCFrame = camera.CFrame
			local screenCFrame = screen.CFrame
			local toScreen = screenCFrame.Position - cameraCFrame.Position
			local distance = toScreen.Magnitude
			if distance > STATIC_DISTANCE
				or cameraCFrame.LookVector:Dot(toScreen) <= distance * MIN_VIEW_DOT
				or screenCFrame.LookVector:Dot(toScreen) >= 0
			then
				continue
			end

			if scareSlide then
				slide.Position = UDim2.fromScale(0.05 + (math.random() - 0.5) * 0.025, 0.1 + (math.random() - 0.5) * 0.025)
			else
				slide.Position = UDim2.fromScale(0.05, 0.1)
			end
			if torn then
				-- bands of three rows slide sideways; a dark bar rolls down the screen
				tearPhase = (tearPhase + (if calm then 0.5 else 1)) % ROWS
				local shifts = {}
				for row = 0, ROWS - 1 do
					local band = row // 3
					shifts[row] = ((band * 7 + math.floor(tearPhase)) % 5 - 2) * (if calm then 0.035 else 0.08)
				end
				placeCells(shifts)
			elseif shifted then
				placeCells(nil)
			end
			for _, cell in cells do
				local v = if calm then math.random(REDUCED_MIN_SHADE, REDUCED_MAX_SHADE) else math.random(MIN_SHADE, MAX_SHADE)
				cell.BackgroundColor3 = if scareSlide then Color3.fromRGB(v, math.floor(v * 0.25), math.floor(v * 0.25)) else shades[v]
			end
			if torn then
				for i, cell in cells do
					local d = (cellRow[i] - tearPhase) % ROWS
					if d < 2 then
						cell.BackgroundColor3 = shades[MIN_SHADE]
					end
				end
			end
		end
	end

	local function stopStatic()
		if staticThread then
			task.cancel(staticThread)
			staticThread = nil
		end
	end

	local wasSlide = false
	local wasScare = false
	local function refresh()
		local stateNow = screen:GetAttribute("TVState") or "off"
		local isSlide = stateNow == "slide"
		local text = screen:GetAttribute("SlideText") or ""
		torn = stateNow ~= "off" and gameState:GetAttribute("PictureTorn") == true
		scareSlide = isSlide and string.find(text, "TURN AROUND", 1, true) ~= nil
		slide.Text = if torn and not isSlide then "TRACKING\n<<   >>" else text
		slide.Visible = isSlide or torn
		slide.TextColor3 = if scareSlide then Color3.fromRGB(255, 55, 55) else Color3.fromRGB(240, 235, 220)
		logo.Visible = isSlide
		staticFrame.Visible = stateNow ~= "off"
		background.BackgroundColor3 = if scareSlide
			then Color3.fromRGB(48, 4, 8)
			elseif isSlide then Color3.fromRGB(10, 14, 40)
			else Color3.fromRGB(4, 4, 6)

		if isSlide ~= wasSlide or scareSlide ~= wasScare then
			local fade = if scareSlide then 0.55 elseif isSlide then 0.85 else 0
			for _, cell in cells do
				cell.BackgroundTransparency = fade
			end
			wasSlide = isSlide
			wasScare = scareSlide
		end
		if not scareSlide then
			slide.Position = UDim2.fromScale(0.05, 0.1)
		end
		if stateNow == "off" then
			stopStatic()
		elseif not staticThread then
			staticThread = task.spawn(animateStatic)
		end
	end

	local attributeConnection = screen.AttributeChanged:Connect(refresh)
	local tornConnection = gameState:GetAttributeChangedSignal("PictureTorn"):Connect(refresh)
	local screenConnection = screen.Destroying:Once(function()
		gui:Destroy()
	end)
	gui.Destroying:Once(function()
		attributeConnection:Disconnect()
		tornConnection:Disconnect()
		screenConnection:Disconnect()
		stopStatic()
	end)
	refresh()
end

return TVDisplay
