-- Routine "Find the lamp oil" (every night). The oil tin lies at a random spot (Items.luau)
-- and glows gold during its step. Done when the team picks it up.
-- Later (game plan): carry the tin to the pooja door at walking speed without spilling.

local Oil = {
	Id = "Oil",
	Label = "Find the lamp oil",
	Always = true,
	Order = 20,
}

function Oil.Setup(ctx)
	ctx.glow(ctx.Items.getPickup("Oil"))
	ctx.whenItem("Oil", function(player)
		if ctx.isLive() then
			ctx.complete(player, false) -- Items.luau already told everyone what was found
		end
	end)
end

function Oil.Begin(ctx)
	if ctx.Items.has("Oil") then
		ctx.complete(nil, false)
	end
end

return Oil
