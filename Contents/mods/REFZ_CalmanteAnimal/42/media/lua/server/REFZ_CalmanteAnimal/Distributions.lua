require "Items/ProceduralDistributions"
require "REFZ_CalmanteAnimal/Shared"

-- Loot dos calmantes. Roda no OnPreDistributionMerge, quando o sandbox ja foi carregado.

local LOOT = {
    -- Calmante Veterinario (forte): clinicas, farmacias, pet shops e fazendas.
    { REFZCalm.SEDATIVE, "MedicalClinicDrugs", 1.0 },
    { REFZCalm.SEDATIVE, "MedicalStorageDrugs", 1.0 },
    { REFZCalm.SEDATIVE, "MedicalCabinet", 0.3 },
    { REFZCalm.SEDATIVE, "StoreShelfMedical", 0.5 },
    { REFZCalm.SEDATIVE, "PetShopShelf", 2.0 },
    { REFZCalm.SEDATIVE, "CratePetSupplies", 2.0 },
    { REFZCalm.SEDATIVE, "BarnTools", 0.8 },
    { REFZCalm.SEDATIVE, "FarmerTools", 0.6 },
    { REFZCalm.SEDATIVE, "CrateAnimalFeed", 1.0 },

    -- Calmante Herbal (fraco): fazendas e lojas de jardinagem.
    { REFZCalm.HERBAL, "BarnTools", 1.2 },
    { REFZCalm.HERBAL, "FarmerTools", 1.0 },
    { REFZCalm.HERBAL, "CrateAnimalFeed", 1.5 },
    { REFZCalm.HERBAL, "CrateFarming", 0.8 },
    { REFZCalm.HERBAL, "GigamartFarming", 0.6 },
    { REFZCalm.HERBAL, "ToolStoreFarming", 0.6 },
    { REFZCalm.HERBAL, "PetShopShelf", 1.0 },
}

local initialized = false

local function addLoot()
    if initialized then return end
    initialized = true
    if not REFZCalm.getOption("EnableWorldLoot") then return end

    local mult = tonumber(REFZCalm.getOption("LootMultiplier")) or 1
    local list = ProceduralDistributions and ProceduralDistributions.list
    if not list then return end

    for _, entry in ipairs(LOOT) do
        local dist = list[entry[2]]
        if dist and dist.items then
            table.insert(dist.items, entry[1])
            table.insert(dist.items, entry[3] * mult)
        end
    end
end

Events.OnPreDistributionMerge.Add(addLoot)
