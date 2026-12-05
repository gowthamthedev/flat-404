-- Routine "Carry the oil to the lamp" (every night). The oil tin lies at a random spot
-- (Items.luau) and glows gold in the camera. It needs both hands (player attribute
-- Carrying = "Oil": slow walk, no torch, no phone); caught or hiding = the tin drops.
-- Done when the carrier leaves it at the pooja room door (GameManager's OilPrompt, key G
-- -> Items.depositOil, which fires Items.Collected("Oil")).

local Oil = {
	Id = "Oil",
	Label = "Carry the oil to the lamp",
	Always = true,
	Order = 20,
}

function Oil.Setup(ctx)
	ctx.glow(ctx.Items.getPickup("Oil"))
	if ctx.Items.has("Oil") then
		ctx.complete(nil, false)
		return
	end
	ctx.whenItem("Oil", function(player)
		ctx.complete(player, false) -- Items.luau already told everyone what was found
	end)
end

return Oil
