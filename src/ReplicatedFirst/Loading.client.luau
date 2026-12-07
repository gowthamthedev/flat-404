-- Early loading film for both lobby and game servers. In Studio, put this LocalScript
-- in ReplicatedFirst and set Workspace.LoadingTest (Boolean) to true before Play to
-- hold the loader for at least 30 seconds on a cached join. SKIP still works.

local SETTINGS = {
	MinSeconds = 6,
	MaxSeconds = 40,
	SkipAfterSeconds = 8,
	SlideSeconds = 5.5,
	FadeSeconds = 0.65,
	CaptionCharsPerSecond = 34,
}

local CAPTION_HOLD_SECONDS = 2
local STUDIO_TEST_SECONDS = 30
local LOOKUP_SECONDS = 5
local CHUNK_SIZE = 40
local WORKER_COUNT = 4
local SKIP_ACTION = "Flat404LoadingSkip"

local BLACK = Color3.new(0, 0, 0)
local CREAM = Color3.fromRGB(232, 226, 210)
local BAR_HEIGHT = 0.11 -- Matches the opening film's Config.Cutscene.BarHeight.
local SAFE_MARGIN = 12
local SKIP_SIZE = Vector2.new(80, 46)
local DRIFT = 0.035
local ZOOM = 0.08
local IMAGE_GRACE_SECONDS = 1.5

-- Copied from Shared/Config.luau's Config.Shaders so the film can start before it replicates.
local GRAIN_IMAGE = "rbxassetid://137696175389128"
local VIGNETTE_IMAGE = "rbxassetid://100590734389845"
local GRAIN_TILE_SIZE = 256
local GRAIN_OPACITY = 0.10
local VIGNETTE_OPACITY = 0.55

-- Approved wall art from assets/textures/art/ids.json.
local SLIDES = {
	{ image = "rbxassetid://137298746876492", caption = "Harrington Apartment. Floor 13." }, -- passage_lake_print
	{ image = "rbxassetid://78634720919096", caption = "A family lived in Flat 404 once." }, -- hall_photo_beach
	{ image = "rbxassetid://116649553827606", caption = "Every evening she did the same things, in the same order." }, -- dining_fruit_print
	{ image = "rbxassetid://83566794702384", caption = "The lamp was always lit before midnight." }, -- bedroom_crossstitch
	{ image = "rbxassetid://135385240309215", caption = "One night it was not." }, -- hall_calendar_daily
	{ image = "rbxassetid://134725101677260", caption = "Nobody has stayed past the first week since." }, -- paati_village_photo
	{ image = "rbxassetid://138279124179118", caption = "Tonight, you are staying." }, -- study_world_map
}

local ASSET_CLASSES = {
	Sound = true,
	MeshPart = true,
	Decal = true,
	Texture = true,
	ImageLabel = true,
	ImageButton = true,
	SurfaceAppearance = true,
	MaterialVariant = true,
	ParticleEmitter = true,
	Beam = true,
}

game:GetService("ReplicatedFirst"):RemoveDefaultLoadingScreen()

local ContentProvider = game:GetService("ContentProvider")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local settings = table.clone(SETTINGS)
local connections: { RBXScriptConnection } = {}
local jobs: { thread } = {}
local gui: ScreenGui?
local skipBound = false
local acceptingAssets = true
local temporarySounds: Folder?
local soundIds: { [string]: boolean } = {}
local soundsReady = false
local totalAssets = 0
local finishedAssets = 0
local preloadDone = false

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(className)
	for key, value in props do
		(inst :: any)[key] = value
	end
	inst.Parent = parent
	return inst
end

local function smooth(value: number): number
	local x = math.clamp(value, 0, 1)
	return x * x * (3 - 2 * x)
end

local function findChild(parent: Instance, name: string): Instance?
	local ok, child = pcall(function()
		return parent:FindFirstChild(name) or parent:WaitForChild(name, LOOKUP_SECONDS)
	end)
	return if ok then child else nil
end

local function defer(job: () -> ()): thread
	local thread = task.defer(job)
	table.insert(jobs, thread)
	return thread
end

local function readModule(parent: Instance, name: string): any
	local module = findChild(parent, name)
	if not module or not module:IsA("ModuleScript") or not acceptingAssets then
		return nil
	end

	-- A module can yield during require, even after its Instance has replicated.
	local result: any
	local finished = false
	local deadline = os.clock() + LOOKUP_SECONDS
	local job = defer(function()
		local ok, value = pcall(require, module)
		if ok and type(value) == "table" then
			result = value
		end
		finished = true
	end)
	while not finished and os.clock() < deadline do
		RunService.Heartbeat:Wait()
	end
	if not finished then
		pcall(task.cancel, job)
	end
	return result
end

local function stopPreloading()
	acceptingAssets = false
	for _, job in jobs do
		if coroutine.status(job) ~= "dead" then
			pcall(task.cancel, job)
		end
	end
	table.clear(jobs)
	if temporarySounds then
		temporarySounds:Destroy()
		temporarySounds = nil
	end
end

local function loadConfig()
	local shared = findChild(ReplicatedStorage, "Shared")
	local config = if shared then readModule(shared, "Config") else nil
	if config and acceptingAssets then
		local overrides = if type(config.Loading) == "table" then config.Loading else {}
		for key, default in SETTINGS do
			local value = overrides[key] or default
			local allowsZero = key == "MinSeconds" or key == "SkipAfterSeconds"
			if type(value) == "number" and value < math.huge and (value > 0 or (allowsZero and value == 0)) then
				settings[key] = value
			end
		end
	end

	if shared and config and type(config.Sounds) == "table" then
		local soundUtil = readModule(shared, "SoundUtil")
		if acceptingAssets and soundUtil and type(soundUtil.takes) == "function" then
			for key in config.Sounds do
				local ok, takes = pcall(soundUtil.takes, key)
				if ok and type(takes) == "table" then
					for _, take in takes do
						if type(take) == "table" and type(take.id) == "string" and take.id ~= "" then
							soundIds[take.id] = true
						end
					end
				end
			end
		end
	end
	soundsReady = true
end

local function preloadChunk(chunk: { Instance | string }, soundFolder: Folder)
	local loadedIds: { [string]: boolean } = {}
	pcall(function()
		ContentProvider:PreloadAsync(chunk, function(id, status)
			if acceptingAssets and status == Enum.AssetFetchStatus.Success then
				loadedIds[id] = true
			end
		end)
	end)
	if not acceptingAssets then
		return
	end

	-- Some clients fetch a bare sound ID as an image. Retry those IDs as Sounds,
	-- as SoundUtil.preloadAll does, and count the entry only after both attempts.
	local retry: { Sound } = {}
	for _, asset in chunk do
		if type(asset) == "string" and not loadedIds[asset] then
			table.insert(retry, make("Sound", { SoundId = asset, Volume = 0 }, soundFolder))
		end
	end
	if #retry > 0 then
		pcall(function()
			ContentProvider:PreloadAsync(retry)
		end)
		for _, sound in retry do
			sound:Destroy()
		end
	end
end

local function preloadGame(soundFolder: Folder)
	if not game:IsLoaded() then
		game.Loaded:Wait()
	end
	local lookupDeadline = os.clock() + LOOKUP_SECONDS
	local roots = {
		ReplicatedStorage,
		workspace,
		game:GetService("SoundService"),
		game:GetService("MaterialService"),
		game:GetService("Lighting"),
	}
	local assets: { Instance | string } = {}
	for _, root in roots do
		for _, inst in root:GetDescendants() do
			if ASSET_CLASSES[inst.ClassName] then
				table.insert(assets, inst)
			end
		end
	end
	while acceptingAssets and not soundsReady and os.clock() < lookupDeadline do
		RunService.Heartbeat:Wait()
	end
	if not acceptingAssets then
		return
	end
	-- Config.Sounds ids go in as Sound instances: a bare id string is fetched as an image and fails
	-- ("Asset type does not match requested type", once per id in the Output).
	for id in soundIds do
		table.insert(assets, make("Sound", { SoundId = id, Volume = 0 }, soundFolder))
	end

	totalAssets = #assets
	preloadDone = totalAssets == 0
	local nextIndex = 1
	for _ = 1, math.min(WORKER_COUNT, math.ceil(totalAssets / CHUNK_SIZE)) do
		defer(function()
			while acceptingAssets and nextIndex <= totalAssets do
				-- Claim the chunk before yielding so another worker can take the next one.
				local first = nextIndex
				nextIndex += CHUNK_SIZE
				local chunk = {}
				table.move(assets, first, math.min(totalAssets, nextIndex - 1), 1, chunk)
				preloadChunk(chunk, soundFolder)
				if not acceptingAssets then
					return
				end
				finishedAssets += #chunk
				preloadDone = finishedAssets == totalAssets
				RunService.Heartbeat:Wait()
			end
		end)
	end
end

local function run(playerGui: Instance)
	gui = make("ScreenGui", {
		Name = "Flat404Loading",
		DisplayOrder = 100,
		IgnoreGuiInset = true,
		ScreenInsets = Enum.ScreenInsets.None,
		ClipToDeviceSafeArea = false,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, nil)
	local film = make("Frame", {
		Size = UDim2.fromScale(1, 1), BackgroundColor3 = BLACK, BorderSizePixel = 0, Active = true,
	}, gui)
	local picture = make("Frame", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ClipsDescendants = true,
	}, film)
	local images: { ImageLabel } = {}
	local filmAssets: { Instance } = {}
	-- Which film images PreloadAsync has fetched. ImageLabel.IsLoaded alone is not enough: a label
	-- that is still fully transparent stayed "not loaded" for good, so no picture ever faded in.
	local filmReady: { [string]: boolean } = {}
	local function ready(label: ImageLabel): boolean
		return label.IsLoaded or filmReady[label.Image] == true
	end
	for i, slide in SLIDES do
		local image = make("ImageLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1,
			Image = slide.image, ImageTransparency = 1, ScaleType = Enum.ScaleType.Crop, Visible = false,
		}, picture)
		images[i] = image
		table.insert(filmAssets, image)
	end
	local topBar = make("Frame", { BackgroundColor3 = BLACK, BorderSizePixel = 0, ZIndex = 2 }, film)
	local bottomBar = make("Frame", {
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1),
		BackgroundColor3 = BLACK, BorderSizePixel = 0, ZIndex = 2,
	}, film)
	local vignette = make("ImageLabel", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
		Image = VIGNETTE_IMAGE, ImageTransparency = 1, ZIndex = 3,
	}, film)
	local grain = make("ImageLabel", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
		Image = GRAIN_IMAGE, ImageTransparency = 1, ZIndex = 3,
		-- Match Shaders' tiled grain. Keep it still while the flashes setting is unknown.
		ScaleType = Enum.ScaleType.Tile, TileSize = UDim2.fromOffset(GRAIN_TILE_SIZE, GRAIN_TILE_SIZE),
	}, film)
	table.insert(filmAssets, vignette)
	table.insert(filmAssets, grain)

	local safe = make("Frame", { BackgroundTransparency = 1, ZIndex = 4 }, film)
	local caption = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 1), Size = UDim2.new(0.84, 0, 0.15, 0),
		BackgroundTransparency = 1, Font = Enum.Font.SpecialElite, TextColor3 = CREAM,
		TextStrokeColor3 = BLACK, TextScaled = true, TextWrapped = true, Text = "", MaxVisibleGraphemes = 0,
	}, safe)
	make("UITextSizeConstraint", { MinTextSize = 14, MaxTextSize = 30 }, caption)

	local progress = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -SAFE_MARGIN - 4),
		Size = UDim2.new(1, -2 * (SKIP_SIZE.X + SAFE_MARGIN), 0, 26), BackgroundTransparency = 1,
	}, safe)
	make("UISizeConstraint", { MinSize = Vector2.new(64, 26), MaxSize = Vector2.new(220, 26) }, progress)
	local progressText = make("TextLabel", {
		Size = UDim2.new(1, 0, 1, -7), BackgroundTransparency = 1,
		Font = Enum.Font.SpecialElite, TextColor3 = CREAM, TextScaled = true, Text = "LOADING 0%",
	}, progress)
	make("UITextSizeConstraint", { MinTextSize = 10, MaxTextSize = 15 }, progressText)
	local track = make("Frame", {
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 3),
		BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.8, BorderSizePixel = 0,
	}, progress)
	local fill = make("Frame", {
		Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.fromRGB(240, 240, 244),
		BackgroundTransparency = 0.1, BorderSizePixel = 0,
	}, track)
	make("UICorner", { CornerRadius = UDim.new(0, 2) }, track)
	make("UICorner", { CornerRadius = UDim.new(0, 2) }, fill)
	local skip = make("TextButton", {
		AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -SAFE_MARGIN, 1, -SAFE_MARGIN),
		Size = UDim2.fromOffset(SKIP_SIZE.X, SKIP_SIZE.Y), BackgroundColor3 = Color3.fromRGB(18, 18, 18),
		BorderSizePixel = 0, BackgroundTransparency = 1, AutoButtonColor = false, Selectable = false,
		Font = Enum.Font.SpecialElite, TextColor3 = CREAM, TextSize = 16, Text = "SKIP",
		TextTransparency = 1, Visible = false,
	}, safe)
	local shutter = make("Frame", {
		Size = UDim2.fromScale(1, 1), BackgroundColor3 = BLACK, BackgroundTransparency = 1,
		BorderSizePixel = 0, ZIndex = 5, Visible = false,
	}, gui)

	local function layout()
		local full = GuiService:GetInsetArea(Enum.ScreenInsets.None)
		local inset = GuiService:GetInsetArea(Enum.ScreenInsets.CoreUISafeInsets)
		local origin = inset.Min - full.Min
		local bottomInset = full.Max.Y - inset.Max.Y
		local bottomHeight = math.max(full.Height * BAR_HEIGHT, bottomInset + SKIP_SIZE.Y + SAFE_MARGIN)
		safe.Position = UDim2.fromOffset(origin.X, origin.Y)
		safe.Size = UDim2.fromOffset(inset.Width, inset.Height)
		topBar.Size = UDim2.fromScale(1, BAR_HEIGHT)
		bottomBar.Size = UDim2.new(1, 0, 0, bottomHeight)
		caption.Position = UDim2.new(0.5, 0, 1, bottomInset - bottomHeight - SAFE_MARGIN)
	end

	local skipRequested = false
	local function requestSkip()
		if skip.Visible then
			skipRequested = true
		end
	end
	table.insert(connections, skip.Activated:Connect(requestSkip))
	local screen = gui :: ScreenGui
	screen.Parent = playerGui
	local startedAt = os.clock()
	layout()
	table.insert(connections, film:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
	table.insert(connections, GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(layout))

	-- Read every frame, not once: this script starts before Workspace's attributes have arrived.
	local testSeconds = 0
	local inStudio = RunService:IsStudio()
	local soundFolder = Instance.new("Folder")
	temporarySounds = soundFolder
	defer(loadConfig)
	defer(function()
		pcall(function()
			ContentProvider:PreloadAsync(filmAssets, function(id, status)
				if status == Enum.AssetFetchStatus.Success then
					filmReady[id] = true
				end
			end)
		end)
	end)
	defer(function()
		preloadGame(soundFolder)
	end)

	local index = 0
	local slideStart = 0
	local slideDuration = 0
	local slideFade = 0
	local captionRate = 0
	local captionReadyAt = 0
	local imageReadyAt: number?
	local vignetteReadyAt: number?
	local grainReadyAt: number?
	local skipShownAt: number?
	local percent = 0
	local exitFade = SETTINGS.FadeSeconds
	while screen.Parent == playerGui do
		RunService.RenderStepped:Wait()
		local now = os.clock() - startedAt
		if inStudio and workspace:GetAttribute("LoadingTest") == true then
			testSeconds = STUDIO_TEST_SECONDS
		end
		local maxSeconds = math.max(settings.MaxSeconds, testSeconds)
		exitFade = math.min(settings.FadeSeconds, maxSeconds / 4)
		local exitDeadline = maxSeconds - 2 * exitFade
		local minimumMet = now >= settings.MinSeconds - 2 * exitFade
		local finishing = skipRequested or (preloadDone and minimumMet and now >= testSeconds - 2 * exitFade)

		local fraction = if totalAssets > 0 then finishedAssets / totalAssets else (if preloadDone then 1 else 0)
		local nextPercent = math.floor(fraction * 100)
		if nextPercent ~= percent then
			percent = nextPercent
			progressText.Text = ("LOADING %d%%"):format(percent)
			fill.Size = UDim2.fromScale(fraction, 1)
		end
		if index > 0 and (now >= exitDeadline or (
			finishing and minimumMet and now >= captionReadyAt + CAPTION_HOLD_SECONDS
		)) then
			break
		end

		local nextSlide = SLIDES[index + 1]
		local nextStart = slideStart + slideDuration
		local canAdvance = nextSlide and nextStart + #nextSlide.caption / settings.CaptionCharsPerSecond
			+ CAPTION_HOLD_SECONDS <= exitDeadline
		if index == 0 or (not finishing and canAdvance and now >= nextStart) then
			if index > 0 then
				images[index].Visible = false
			end
			index += 1
			slideStart = now
			slideFade = exitFade
			captionRate = settings.CaptionCharsPerSecond
			local line = SLIDES[index].caption
			captionReadyAt = now + #line / captionRate
			slideDuration = math.max(settings.SlideSeconds, captionReadyAt - now + CAPTION_HOLD_SECONDS + slideFade)
			caption.Text = line
			caption.MaxVisibleGraphemes = 0
			imageReadyAt = nil
			images[index].Visible = true
		end

		-- Once a slide begins fading out, finish that fade before switching images.
		local elapsed = now - slideStart
		local nextLine = SLIDES[index + 1]
		nextStart = slideStart + slideDuration
		local canFitNext = nextLine and nextStart + #nextLine.caption / settings.CaptionCharsPerSecond
			+ CAPTION_HOLD_SECONDS <= exitDeadline
		local fadeOut = if canFitNext then 1 - smooth((now - nextStart + slideFade) / slideFade) else 1
		local alpha = smooth(elapsed / slideFade) * fadeOut
		caption.MaxVisibleGraphemes = math.floor(elapsed * captionRate)
		caption.TextTransparency = 1 - alpha
		caption.TextStrokeTransparency = 1 - alpha * 0.65
		local image = images[index]
		if not imageReadyAt and elapsed <= IMAGE_GRACE_SECONDS and ready(image) then
			imageReadyAt = now
		end
		local imageAlpha = if imageReadyAt then smooth((now - imageReadyAt) / slideFade) else 0
		image.ImageTransparency = 1 - math.min(imageAlpha, alpha)
		local travel = math.clamp(elapsed / slideDuration, 0, 1)
		local direction = if index % 2 == 0 then -1 else 1
		local scale = 1 + 2 * DRIFT + ZOOM * travel
		image.Size = UDim2.fromScale(scale, scale)
		image.Position = UDim2.fromScale(0.5 + direction * DRIFT * (2 * travel - 1), 0.5 + DRIFT * travel)

		if ready(vignette) then
			vignetteReadyAt = vignetteReadyAt or now
			vignette.ImageTransparency = 1 - VIGNETTE_OPACITY * smooth((now - vignetteReadyAt) / slideFade)
		end
		if ready(grain) then
			grainReadyAt = grainReadyAt or now
			grain.ImageTransparency = 1 - GRAIN_OPACITY * smooth((now - grainReadyAt) / slideFade)
		end

		if not skipBound and now >= settings.SkipAfterSeconds then
			ContextActionService:BindActionAtPriority(SKIP_ACTION, function(_, inputState)
				if inputState == Enum.UserInputState.Begin then
					requestSkip()
				end
				return Enum.ContextActionResult.Sink
			end, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.ButtonB, Enum.KeyCode.Return)
			skipBound = true
			skipShownAt = now
			skip.Visible = true
		end
		if skipShownAt then
			local skipAlpha = smooth((now - skipShownAt) / exitFade)
			skip.BackgroundTransparency = 1 - skipAlpha
			skip.TextTransparency = 1 - skipAlpha
		end
	end

	stopPreloading()
	shutter.Visible = true
	-- The black shutter covers the film first, then reveals the game underneath it.
	for pass = 1, 2 do
		local fadeStart = os.clock()
		repeat
			local alpha = smooth((os.clock() - fadeStart) / exitFade)
			shutter.BackgroundTransparency = if pass == 1 then 1 - alpha else alpha
			RunService.RenderStepped:Wait()
		until os.clock() - fadeStart >= exitFade or screen.Parent ~= playerGui
		shutter.BackgroundTransparency = if pass == 1 then 0 else 1
		film.Visible = false
	end
end

if player then
	player:SetAttribute("Flat404Loading", true)
	local ok, err = pcall(function()
		local playerGui = findChild(player, "PlayerGui")
		if playerGui then
			run(playerGui)
		end
	end)

	stopPreloading()
	if skipBound then
		ContextActionService:UnbindAction(SKIP_ACTION)
	end
	for _, connection in connections do
		connection:Disconnect()
	end
	if gui then
		gui:Destroy()
	end
	player:SetAttribute("Flat404Loading", nil)
	if not ok then
		warn("[Flat404Loading]", err)
	end
end
