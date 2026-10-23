REFZ06 = REFZ06 or {}
REFZ06.Crafting = REFZ06.Crafting or {}

function REFZ06.Crafting.AddSeatFabricTailoringXP(craftRecipeData, character)
    if not character or not character.getXp then
        return
    end

    local xp = character:getXp()
    if not xp then
        return
    end

    xp:AddXP(Perks.Tailoring, 0.15)
end
