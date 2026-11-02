-- Desafios de kills: o mesmo marco por acabamento em todas as armas. Kills contam por
-- conta e tipo de arma, só no servidor. A maestria pede todas as outras skins da arma
-- (ganhas ou compradas) e o próprio marco.
local C = {}

C.kills = {
    cobalt = 25, cyberpunk = 75, solar = 150, glacier = 250, ember = 375, jade = 500,
    ruby = 650, eclipse = 800, acidgrin = 1000, pinkriot = 1250, deadstatic = 1500,
    mastery = 2000,
}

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
