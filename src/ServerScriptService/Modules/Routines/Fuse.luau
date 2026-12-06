-- Routine "Fix the fuse" (store room, the dark maze).
-- One of the four kit-kat fuses on the flat's old fuse board is blown. Tonight FUSE WIRE lies
-- at one random spot (Items.spawnExtra). With it, a player holds the prompt on
-- Map.Interact.FuseBoard to rewire it: the fuse goes back into its socket
-- (Map.Markers.Fuse_Socket) and the tube lights of one wing come back on (Config.Fuse.Wings,
-- a random wing every night). Fitting it is noisy.
-- The prompt only shows while the team holds the wire: some nights the matchbox lies on the
-- board's ledge, and a second prompt there would hide the matchbox's (one prompt per key).

local Fuse = {
	Id = "Fuse",
	Label = "Fix the fuse",
	Where = "Store room",
	Order = 60,
}

local function wingIds(config): { string }
	local ids = {}
	for id in config.Fuse.Wings do
		table.insert(ids, id)
	end
	table.sort(ids) -- pairs order is not fixed; sorting keeps math.random fair and repeatable
	return ids
end

function Fuse.Setup(ctx)
	local Config = ctx.Config
	local board = ctx.interactPart("FuseBoard")
	local socket = ctx.map:WaitForChild("Markers"):FindFirstChild("Fuse_Socket") :: BasePart?
	local ids = wingIds(Config)
	local wing = if #ids > 0 then ids[math.random(1, #ids)] else ""

	local wire = ctx.Items.spawnExtra("FuseWire")
	ctx.glow(wire)
	ctx.Items.setCanCollect("FuseWire", false)
	-- the board's decor (tools/furnish.py fuse_board) is a folder of parts: glow the biggest one,
	-- the board itself (one Highlight per part, and a screen shows at most 31)
	local decor = ctx.map:FindFirstChild("Decor")
	local store = decor and decor:FindFirstChild("Store")
	local boardDecor = store and store:FindFirstChild("FuseBoard")
	local biggest: BasePart? = nil
	if boardDecor then
		for _, part in boardDecor:GetChildren() do
			if part:IsA("BasePart") and (not biggest or part.Size.Magnitude > biggest.Size.Magnitude) then
				biggest = part
			end
		end
	end
	ctx.glow(biggest or board)

	local handle
	handle = ctx.prompt(board, {
		action = "Fit fuse wire",
		object = "Fuse board",
		hold = Config.Fuse.HoldSeconds,
	}, function(player)
		if not ctx.Items.use("FuseWire") then
			return -- someone else fitted it first
		end
		if socket then
			ctx.part({
				Name = "FittedFuse",
				Size = socket.Size,
				CFrame = socket.CFrame,
				Color = Color3.fromRGB(236, 228, 208), -- ivory porcelain, like the three good fuses
			})
		end
		local def = Config.Fuse.Wings[wing]
		if def then
			ctx.Lights.restore(def.Lights)
		end
		ctx.State.set("PoweredWing", wing)
		ctx.Noise.emit(board.Position, Config.Noise.Fuse)
		ctx.SoundUtil.playOnce(board, "FuseFit", { Volume = 0.9 })
		task.delay(0.35, function() -- the tube lights buzzing back on
			ctx.SoundUtil.playOnce(board, "PowerOn", { Volume = Config.Audio.PowerOnVolume or 0.8 })
		end)
		ctx.complete(
			player,
			player.DisplayName .. " fixed the fuse. The lights are back in " .. (if def then def.Label else "one wing") .. "."
		)
	end)
	-- shown only while the team has the wire
	handle.want(ctx.Items.has("FuseWire"))
	ctx.whenItem("FuseWire", function()
		handle.want(true)
	end)
end

function Fuse.Begin(ctx)
	ctx.Items.setCanCollect("FuseWire", true)
end

function Fuse.Cleanup(ctx)
	ctx.Lights.clearRestored()
	ctx.State.set("PoweredWing", "")
end

return Fuse
