require "SurvivalJournalZ/SJZ_Shared"

SurvivalJournalZ.Crafting = SurvivalJournalZ.Crafting or {}
local Crafting = SurvivalJournalZ.Crafting

function Crafting.canCraft(craftRecipeData, character)
    return SurvivalJournalZ.getSandbox("EnableMod") and SurvivalJournalZ.getSandbox("EnableCrafting")
end

function Crafting.onUpgrade(craftRecipeData, character)
    if not craftRecipeData then return end
    local consumed = craftRecipeData:getAllConsumedItems()
    local created = craftRecipeData:getAllCreatedItems()
    if not consumed or not created or created:isEmpty() then return end

    local oldJournal = nil
    for i = 0, consumed:size() - 1 do
        local candidate = consumed:get(i)
        if SurvivalJournalZ.isJournal(candidate) then
            oldJournal = candidate
            break
        end
    end
    if not oldJournal then return end

    local newJournal = created:get(0)
    local uuid = SurvivalJournalZ.copyJournalIdentity(oldJournal, newJournal)
    if not uuid then return end

    if not isClient() and SurvivalJournalZ.Server and SurvivalJournalZ.Server.onJournalUpgrade then
        SurvivalJournalZ.Server.onJournalUpgrade(character, oldJournal, newJournal, uuid)
    end
end

return Crafting
