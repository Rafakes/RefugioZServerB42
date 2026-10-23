-- Halloween Costume Pack: makes the costumes selectable in character creation.
require "Definitions/ClothingSelectionDefinitions"

local add = {
    Female = {
        Jacket = { "RZHalloween.RZHW_LogoTrailCoat", "RZHalloween.RZHW_LogoStreetJacket", "RZHalloween.RZHW_LogoGothicCoat", "RZHalloween.RZHW_GothicCoat", "RZHalloween.RZHW_StreetJacket", "RZHalloween.RZHW_TrailCoat" },
        Legs1 = { "RZHalloween.RZHW_LogoStreetLegWarmers", "RZHalloween.RZHW_StreetLegWarmers" },
        Boilersuit = { "RZHalloween.RZHW_SkeletonSuit", "RZHalloween.RZHW_SlasherCoveralls" },
        Tshirt = { "RZHalloween.RZHW_SkeletonShirt", "RZHalloween.RZHW_PumpkinTee", "RZHalloween.RZHW_MummyShirt", "RZHalloween.RZHW_BatCropTop" },
        Pants = { "RZHalloween.RZHW_MummyPants" },
        Bathrobe = { "RZHalloween.RZHW_VampireCloak" },
        Sweater = { "RZHalloween.RZHW_HalloweenSweater" },
        TorsoExtra = { "RZHalloween.RZHW_ButcherApron" },
        Dress = { "RZHalloween.RZHW_HauntedPatientGown", "RZHalloween.RZHW_ReaperRobe", "RZHalloween.RZHW_WitchDress" },
        Hat = { "RZHalloween.RZHW_WitchHat", "RZHalloween.RZHW_BlackCatEars" },
        Socks = { "RZHalloween.RZHW_LogoTrailSocks", "RZHalloween.RZHW_LogoGothicSocks", "RZHalloween.RZHW_WitchStockings", "RZHalloween.RZHW_GothicSocks", "RZHalloween.RZHW_TrailSocks" },
        UnderwearExtra1 = { "RZHalloween.RZHW_SpiderwebTights" },
        UnderwearTop = { "RZHalloween.RZHW_VampireCorset" },
        Skirt = { "RZHalloween.RZHW_PumpkinSkirt" },
    },
    Male = {
        Socks = { "RZHalloween.RZHW_LogoTrailSocks", "RZHalloween.RZHW_LogoGothicSocks", "RZHalloween.RZHW_GothicSocks", "RZHalloween.RZHW_TrailSocks" },
        Jacket = { "RZHalloween.RZHW_LogoTrailCoat", "RZHalloween.RZHW_LogoStreetJacket", "RZHalloween.RZHW_LogoGothicCoat", "RZHalloween.RZHW_GothicCoat", "RZHalloween.RZHW_StreetJacket", "RZHalloween.RZHW_TrailCoat" },
        Legs1 = { "RZHalloween.RZHW_LogoStreetLegWarmers", "RZHalloween.RZHW_StreetLegWarmers" },
        Boilersuit = { "RZHalloween.RZHW_SkeletonSuit", "RZHalloween.RZHW_SlasherCoveralls" },
        Tshirt = { "RZHalloween.RZHW_SkeletonShirt", "RZHalloween.RZHW_PumpkinTee", "RZHalloween.RZHW_MummyShirt" },
        Pants = { "RZHalloween.RZHW_MummyPants" },
        Bathrobe = { "RZHalloween.RZHW_VampireCloak" },
        Sweater = { "RZHalloween.RZHW_HalloweenSweater" },
        TorsoExtra = { "RZHalloween.RZHW_ButcherApron" },
        Dress = { "RZHalloween.RZHW_HauntedPatientGown", "RZHalloween.RZHW_ReaperRobe" },
        Hat = { "RZHalloween.RZHW_WitchHat", "RZHalloween.RZHW_BlackCatEars" },
    },
}

local default = ClothingSelectionDefinitions.default
if default then
    for sex, slots in pairs(add) do
        local def = default[sex]
        if def then
            for location, items in pairs(slots) do
                -- new slots get chance 0 so random outfits never pick them
                def[location] = def[location] or { chance = 0, items = {} }
                local slot = def[location]
                if slot.items then
                    for _, fullType in ipairs(items) do
                        table.insert(slot.items, fullType)
                    end
                end
            end
        end
    end
end
