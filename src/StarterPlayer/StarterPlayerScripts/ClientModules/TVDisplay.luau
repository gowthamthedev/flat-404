-- TVDisplay: draws the cursed TV picture on YOUR screen.
-- The server only sets attributes on Map.Interact.TVScreen:
--   TVState = "off" | "static" | "slide" | "film". FilmStartedAt is server time.
-- We put a SurfaceGui in PlayerGui and point it at the screen (Adornee),
-- then animate the static locally so it's smooth for everyone.
-- GameState PictureTorn (Routines/TVPicture.luau): the picture tears, bands of static slide
-- sideways until someone holds the tracking knob (slower and smaller with Reduce flashes).
-- The film itself is drawn by TVFilm.luau.
-- Studio only, for looking at the film: the Workspace attribute TVFilmTest = a number holds the
-- film at that many seconds on this screen (change it to step through), = "play" runs it in a
-- loop; every chore of Config.Story.StepOrder is in it. Clear the attribute to end the test.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local player = Players.LocalPlayer
local gameState = ReplicatedStorage:WaitForChild("GameState")

local TVDisplay = {}
local filmConfig = Config.TVFilm
local CAMERA_STEP = "Flat404TVNudge"
local nudgeActive = false

function TVDisplay.isNudgeActive(): boolean
	return nudgeActive
end

local COLS, ROWS = 24, 16
local STATIC_INTERVAL = 1 / 12
-- Reduce flashes (player attribute ReduceFlashes): slower static with less contrast
local REDUCED_STATIC_INTERVAL = 1 / 3
local REDUCED_MIN_SHADE, REDUCED_MAX_SHADE = 80, 130
local STATIC_DISTANCE = 45
local MIN_VIEW_DOT = 0.5
local MIN_SHADE, MAX_SHADE = 55, 185 -- the coarse cells only mottle the snow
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
	gui.PixelsPerStud = filmConfig.PixelsPerStud or 60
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

	-- Fine snow over the coarse cells: the film grain tile (white and black specks) twice, at two
	-- sizes, thrown to a new place every time the cells change.
	local snow: { ImageLabel } = {}
	local snowFade = 0
	for i, tile in { 760, 430 } do
		local image = Instance.new("ImageLabel")
		image.Size = UDim2.fromScale(2, 2)
		image.BackgroundTransparency = 1
		image.Image = Config.Shaders.GrainImage
		image.ScaleType = Enum.ScaleType.Tile
		image.TileSize = UDim2.fromOffset(tile, tile)
		image.ZIndex = 2
		image.Parent = staticFrame
		snow[i] = image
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
			for _, image in snow do
				image.Position = UDim2.fromScale(-math.random(), -math.random())
				image.ImageTransparency = math.max(snowFade, if calm then 0.55 else 0)
				image.ImageColor3 = if scareSlide then Color3.fromRGB(255, 90, 90) else Color3.new(1, 1, 1)
			end
		end
	end

	local function stopStatic()
		if staticThread then
			task.cancel(staticThread)
			staticThread = nil
		end
	end

	-- Camera assistance runs after Roblox's camera, so looking and moving stay available.
	local skipNudge = false
	local filmEnd: number? = nil
	local function stopNudge()
		if nudgeActive then
			RunService:UnbindFromRenderStep(CAMERA_STEP)
			nudgeActive = false
		end
	end
	local input = UserInputService.InputBegan:Connect(function(key)
		if key.KeyCode == filmConfig.SkipKey and nudgeActive then
			skipNudge = true
			stopNudge()
		end
	end)

	-- Studio test (see the top of this file): the seconds to hold, "play", or nil.
	local testStart = 0
	local function filmTest(): (number | string)?
		if not RunService:IsStudio() then
			return nil
		end
		local value = workspace:GetAttribute("TVFilmTest")
		return if type(value) == "number" or value == "play" then value else nil
	end

	local filmLayer: Frame? = nil
	local filmThread: thread? = nil
	local playingStart: number? = nil
	local failedStart: number? = nil
	local alive = true

	local function stopFilm()
		if filmThread then
			task.cancel(filmThread)
			filmThread = nil
		end
		if filmLayer then
			filmLayer:Destroy()
			filmLayer = nil
		end
	end

	local function nudge(startedAt: number)
		stopNudge()
		skipNudge = false
		if not filmConfig.PushEnabled or player:GetAttribute("ReduceFlashes") == true then
			return
		end
		nudgeActive = true
		RunService:BindToRenderStep(CAMERA_STEP, Enum.RenderPriority.Camera.Value + 1, function()
			local now = workspace:GetServerTimeNow()
			if skipNudge or now >= (filmEnd or math.huge) + filmConfig.PullSeconds then
				stopNudge()
				return
			end
			local camera = workspace.CurrentCamera
			if not camera or camera.CameraType ~= Enum.CameraType.Custom or player:GetAttribute("Downed") then
				return
			end
			local frame = camera.CFrame
			local toTV = screen.Position - frame.Position
			local distance = toTV.Magnitude
			if distance < 2 or distance > filmConfig.ViewDistance then
				return
			end
			local aim = toTV.Unit
			if frame.LookVector:Dot(aim) < 0.52 then
				return
			end
			local strength = 0
			local elapsed = now - startedAt
			if filmEnd then
				strength = -0.45 * math.sin(math.pi * math.clamp((now - filmEnd) / filmConfig.PullSeconds, 0, 1))
			elseif elapsed < filmConfig.PushSeconds then
				strength = math.sin(math.pi * math.clamp(elapsed / filmConfig.PushSeconds, 0, 1))
			end
			if strength == 0 then
				return
			end
			local position = frame.Position + aim * (filmConfig.PushStuds * strength)
			camera.CFrame = if strength > 0
				then CFrame.lookAt(position, position + frame.LookVector:Lerp(aim, strength * 0.18), frame.UpVector)
				else frame + (position - frame.Position)
		end)
	end

	local refresh
	local function playFilm(startedAt: number, steps: string)
		local layer = Instance.new("Frame")
		layer.Size = UDim2.fromScale(1, 1)
		layer.BackgroundColor3 = Color3.new()
		layer.BorderSizePixel = 0
		layer.ZIndex = 4
		layer.Parent = background
		filmLayer = layer
		local viewport = Instance.new("ViewportFrame")
		viewport.Size = UDim2.fromScale(1, 1)
		viewport.BackgroundColor3 = Color3.fromRGB(22, 22, 22)
		viewport.BorderSizePixel = 0
		viewport.ZIndex = 4
		viewport.Parent = layer

		-- Defer loading so an init error can never stop the rest of the client from starting.
		filmThread = task.defer(function()
			local function fail(problem)
				warn("Flat 404 TV film: " .. tostring(problem))
				failedStart = startedAt
				filmThread = nil
				stopFilm()
				refresh()
			end
			local ok, draw = pcall(function()
				return require(script.Parent.TVFilm).build(viewport, screen.Parent.Parent, steps)
			end)
			if not ok then
				fail(draw)
				return
			end
			local interval = 1 / math.clamp(filmConfig.FramesPerSecond, 1, 30)
			while alive and playingStart == startedAt do
				local elapsed = workspace:GetServerTimeNow() - startedAt
				local test = filmTest()
				if test ~= nil then
					elapsed = if type(test) == "number" then math.clamp(test, 0, filmConfig.Seconds - 0.05) else elapsed % filmConfig.Seconds
				end
				if elapsed >= filmConfig.Seconds then
					filmThread = nil
					stopFilm()
					refresh()
					return
				end
				local camera = workspace.CurrentCamera
				if camera then
					local toTV = screen.Position - camera.CFrame.Position
					local distance = toTV.Magnitude
					if distance <= filmConfig.ViewDistance and camera.CFrame.LookVector:Dot(toTV) > distance * MIN_VIEW_DOT
						and screen.CFrame.LookVector:Dot(toTV) < 0 then
						local drew, issue = pcall(draw, math.floor(elapsed / interval) * interval, player:GetAttribute("ReduceFlashes") == true)
						if not drew then
							fail(issue)
							return
						end
					end
				end
				task.wait(interval)
			end
		end)
	end

	local wasSlide = false
	local wasScare = false
	refresh = function()
		local stateNow = screen:GetAttribute("TVState") or "off"
		local startedAt = screen:GetAttribute("FilmStartedAt")
		local steps = screen:GetAttribute("FilmSteps")
		local testing = filmTest() ~= nil
		if testing then
			if testStart == 0 then
				testStart = workspace:GetServerTimeNow()
			end
			stateNow, startedAt, steps = "film", testStart, table.concat(Config.Story.StepOrder, ",")
		else
			testStart = 0
		end
		local isFilm = stateNow == "film" and typeof(startedAt) == "number" and typeof(steps) == "string"
		if isFilm and playingStart ~= startedAt then
			stopFilm()
			playingStart = startedAt
			filmEnd = nil
			if not testing then
				nudge(startedAt)
			end
			playFilm(startedAt, steps)
		elseif not isFilm and playingStart then
			stopFilm()
			playingStart = nil
			filmEnd = workspace:GetServerTimeNow()
			if stateNow == "off" then
				stopNudge()
			end
		end
		local fallback = isFilm and failedStart == startedAt
		local isSlide = stateNow == "slide" or fallback
		local text = screen:GetAttribute("SlideText") or ""
		torn = stateNow ~= "off" and gameState:GetAttribute("PictureTorn") == true
		scareSlide = isSlide and string.find(text, "TURN AROUND", 1, true) ~= nil
		slide.Text = if torn and not isSlide then "TRACKING\n<<   >>" else text
		slide.Visible = isSlide or torn
		slide.TextColor3 = if scareSlide then Color3.fromRGB(255, 55, 55) else Color3.fromRGB(240, 235, 220)
		logo.Visible = isSlide
		staticFrame.Visible = stateNow ~= "off" and (not isFilm or filmLayer == nil)
		background.BackgroundColor3 = if scareSlide
			then Color3.fromRGB(48, 4, 8)
			elseif isSlide then Color3.fromRGB(10, 14, 40)
			else Color3.fromRGB(4, 4, 6)

		if isSlide ~= wasSlide or scareSlide ~= wasScare then
			local fade = if scareSlide then 0.55 elseif isSlide then 0.85 else 0
			for _, cell in cells do
				cell.BackgroundTransparency = fade
			end
			snowFade = fade
			for _, image in snow do
				image.ImageTransparency = math.max(fade, image.ImageTransparency)
			end
			wasSlide = isSlide
			wasScare = scareSlide
		end
		if not scareSlide then
			slide.Position = UDim2.fromScale(0.05, 0.1)
		end
		if stateNow == "off" or (isFilm and filmLayer) then
			stopStatic()
		elseif fallback then
			stopStatic()
			local slides = Config.TVFallbackSlides
			staticThread = task.defer(function()
				while true do
					local elapsed = workspace:GetServerTimeNow() - startedAt
					local index = math.clamp(math.floor(elapsed / filmConfig.Seconds * #slides) + 1, 1, #slides)
					slide.Text = slides[index]
					task.wait(0.15)
				end
			end)
		elseif not staticThread then
			staticThread = task.spawn(animateStatic)
		end
	end

	local attributeConnection = screen.AttributeChanged:Connect(refresh)
	local testConnection = workspace:GetAttributeChangedSignal("TVFilmTest"):Connect(refresh)
	local tornConnection = gameState:GetAttributeChangedSignal("PictureTorn"):Connect(refresh)
	local screenConnection = screen.Destroying:Once(function()
		gui:Destroy()
	end)
	gui.Destroying:Once(function()
		alive = false
		input:Disconnect()
		stopNudge()
		stopFilm()
		attributeConnection:Disconnect()
		testConnection:Disconnect()
		tornConnection:Disconnect()
		screenConnection:Disconnect()
		stopStatic()
	end)
	refresh()
end

return TVDisplay
