-- Desafios de kills: o mesmo marco por acabamento em todas as armas. Kills contam por
-- conta e tipo de arma, só no servidor. A maestria pede todas as outras skins da arma
-- (ganhas ou compradas) e o próprio marco.
local C = {}
local CamoFinishes = require "WSS/CamoFinishes"

-- Lendárias sem marco só se compram. Os desbloqueios já obtidos continuam válidos.
C.kills = {
    cobalt = 100, cyberpunk = 300, solar = 600, glacier = 1000, ember = 1500, jade = 2000,
    ruby = 2600, eclipse = 3200,
    mastery = 10000,
}

for _, camo in ipairs(CamoFinishes) do
    C.kills[camo.id] = camo.kills
end

local function options()
    return SandboxVars and SandboxVars.WeaponSkinShop or {}
end

function C.enabled()
    return options().EnableChallenges ~= false
end

-- Kills exigidos para a skin, já com o multiplicador do sandbox. nil = sem desafio.
function C.required(id)
    local base = C.kills[id]
    if not base then return nil end
    local multiplier = tonumber(options().ChallengeMultiplier) or 1
    if multiplier ~= multiplier or multiplier <= 0 or multiplier == math.huge then multiplier = 1 end
    return math.max(1, math.floor(base * multiplier + 0.5))
end

return C
