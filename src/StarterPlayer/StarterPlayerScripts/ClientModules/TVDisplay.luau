-- TVDisplay: draws the cursed TV picture on YOUR screen.
-- The server only sets attributes on Map.Interact.TVScreen:
--   TVState = "off" | "static" | "slide",  SlideText = "..."
-- We put a SurfaceGui in PlayerGui and point it at the screen (Adornee),
-- then animate the static locally so it's smooth for everyone.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer

local TVDisplay = {}

local COLS, ROWS = 24, 16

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
	background.Parent = gui

	-- Static: a grid of grey cells we re-colour every few frames
	local staticFrame = Instance.new("Frame")
	staticFrame.Size = UDim2.fromScale(1, 1)
	staticFrame.BackgroundTransparency = 1
	staticFrame.Parent = background
	local cells: { Frame } = {}
	for y = 0, ROWS - 1 do
		for x = 0, COLS - 1 do
			local cell = Instance.new("Frame")
			cell.BorderSizePixel = 0
			cell.Size = UDim2.fromScale(1 / COLS, 1 / ROWS)
			cell.Position = UDim2.fromScale(x / COLS, y / ROWS)
			cell.Parent = staticFrame
			table.insert(cells, cell)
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
	logo.Text = "CH 13"
	logo.ZIndex = 3
	logo.Parent = background

	local stateNow = "off"
	local function refresh()
		stateNow = screen:GetAttribute("TVState") or "off"
		slide.Text = screen:GetAttribute("SlideText") or ""
		slide.Visible = stateNow == "slide"
		logo.Visible = stateNow == "slide"
		staticFrame.Visible = stateNow ~= "off"
		background.BackgroundColor3 = if stateNow == "slide" then Color3.fromRGB(10, 14, 40) else Color3.fromRGB(4, 4, 6)
	end
	screen.AttributeChanged:Connect(refresh)
	refresh()

	local acc = 0
	RunService.RenderStepped:Connect(function(dt)
		if stateNow == "off" then
			return
		end
		acc += dt
		if acc < 0.05 then
			return
		end
		acc = 0
		local fade = if stateNow == "slide" then 0.85 else 0
		for _, cell in cells do
			local v = math.random(20, 230)
			cell.BackgroundColor3 = Color3.fromRGB(v, v, v)
			cell.BackgroundTransparency = fade
		end
	end)
end

return TVDisplay
