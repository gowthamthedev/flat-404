-- Routine "Find the pooja key" (every night). The key is hidden behind the curdled milk in the
-- fridge (Items.luau); the fridge glows gold in the camera. Done when the team picks it up.

local Key = {
	Id = "Key",
	Label = "Find the pooja key",
	Always = true,
	Order = 10,
}

function Key.Setup(ctx)
	ctx.glow(ctx.dressing("Fridge") or ctx.interactPart("Fridge"))
	if ctx.Items.has("Key") then
		ctx.complete(nil, false)
		return
	end
	ctx.whenItem("Key", function(player)
		ctx.complete(player, false) -- Items.luau already told everyone what was found
	end)
end

return Key
