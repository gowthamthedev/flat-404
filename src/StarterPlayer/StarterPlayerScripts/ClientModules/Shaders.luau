-- Shaders: the client's post-processing, the "look" of the game on top of the server's Lighting.
-- Roblox has no custom shaders, so this is a stack of post effects under the local camera (only
-- this player sees them) plus two screen overlays:
--   Bloom        lamps, tube lights and the TV glow
--   Grade        a film-like colour grade (contrast, saturation, tint)
--   DepthOfField the far city and the end of long rooms go soft
--   Vignette     dark corners (Flat404Vignette.png, made by tools/make_shader_images.py)
--   Film grain   a fine moving grain (Flat404FilmGrain.png); with "Reduce flashes" it stands still
-- Presets per server mode in Config.Shaders (Lobby / Game). Roblox itself drops the post effects on
-- low graphics quality, so phones stay smooth.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local player = Players.LocalPlayer
local cfg = Config.Shaders

local Shaders = {}

local effects: { PostEffect } = {}
local grain: ImageLabel? = nil

local function reduceFlashes(): boolean
	return player:GetAttribute("ReduceFlashes") == true
end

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

-- Post effects live under the camera so they are this player's only; follow a new camera.
local function parentEffects()
	local camera = workspace.CurrentCamera
	for _, effect in effects do
		effect.Parent = camera
	end
end

local function buildEffects(preset)
	table.insert(effects, make("BloomEffect", {
		Name = "ShaderBloom",
		Intensity = preset.Bloom.Intensity,
		Size = preset.Bloom.Size,
		Threshold = preset.Bloom.Threshold,
	}))
	table.insert(effects, make("ColorCorrectionEffect", {
		Name = "ShaderGrade",
		Brightness = preset.Grade.Brightness,
		Contrast = preset.Grade.Contrast,
		Saturation = preset.Grade.Saturation,
		TintColor = preset.Grade.Tint,
	}))
	table.insert(effects, make("DepthOfFieldEffect", {
		Name = "ShaderDepth",
		NearIntensity = 0,
		FarIntensity = preset.Depth.FarIntensity,
		FocusDistance = preset.Depth.FocusDistance,
		InFocusRadius = preset.Depth.InFocusRadius,
	}))
	parentEffects()
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(parentEffects)
end

local function buildOverlay(preset)
	-- under every other screen (DisplayOrder) so the HUD and the lobby panel stay crisp
	local gui = make("ScreenGui", {
		Name = "Flat404Shaders",
		DisplayOrder = -10,
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
	}, player:WaitForChild("PlayerGui"))
	make("ImageLabel", {
		Name = "Vignette",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Image = cfg.VignetteImage,
		ImageTransparency = 1 - preset.Vignette,
		ScaleType = Enum.ScaleType.Stretch,
	}, gui)

	-- the grain is one image tiled over a frame a tile bigger than the screen; moving the frame by
	-- a random part of a tile gives new grain each step without new images
	local tile = cfg.GrainTileSize
	local clip = make("Frame", {
		Name = "GrainClip",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
	}, gui)
	grain = make("ImageLabel", {
		Name = "Grain",
		Size = UDim2.new(1, tile, 1, tile),
		Position = UDim2.fromOffset(-tile / 2, -tile / 2),
		BackgroundTransparency = 1,
		Image = cfg.GrainImage,
		ImageTransparency = 1 - preset.Grain,
		ScaleType = Enum.ScaleType.Tile,
		TileSize = UDim2.fromOffset(tile, tile),
	}, clip)

	local step = 1 / cfg.GrainFps
	local acc = 0
	RunService.RenderStepped:Connect(function(dt)
		if reduceFlashes() then
			return -- grain stays still
		end
		acc += dt
		if acc < step then
			return
		end
		acc = 0
		local g = grain :: ImageLabel
		g.Position = UDim2.fromOffset(-math.random(0, tile - 1), -math.random(0, tile - 1))
	end)
end

-- mode = the ReplicatedStorage attribute ServerMode ("Lobby" or "Game").
function Shaders.init(mode: string)
	local preset = cfg[mode] or cfg.Game
	buildEffects(preset)
	buildOverlay(preset)
end

return Shaders
