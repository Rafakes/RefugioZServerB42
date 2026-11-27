-- REFZ - Ajuste do desgaste dos silenciadores do Guns of Marz (e das extensoes que usam
-- o mesmo sistema, como o Guns of Tien).
--
-- O desgaste vem do framework Gunworks (SWMG): a cada tiro, no servidor (ou no SP),
-- AttachmentsDurability.RollConditionLowering sorteia 1 em ConditionLowerChance para cada
-- peca registrada. Este patch envolve essa funcao, sem copiar nem alterar os outros mods:
--   Modo 1 (reduzido):    so 1 em cada N tiros chega ao sorteio dos silenciadores.
--   Modo 2 (inconsumivel): os silenciadores nunca chegam ao sorteio. Os que ja estavam
--                          gastos ou quebrados ficam como estao; o conserto e o reparo
--                          normal (o menu para peca quebrada vem do Guns of Tien).
-- Outras pecas registradas no mesmo sistema continuam se desgastando como antes.

local AttachmentsDurability = require("WeaponSystems/Utils/AttachmentsDurability")

local Fix = {}

Fix.MODE_REDUCED = 1
Fix.MODE_UNBREAKABLE = 2
Fix.DEFAULT_DIVISOR = 10

local function settings()
    return SandboxVars and SandboxVars.REFZ_SilenciadorFix or nil
end

function Fix.getMode()
    local vars = settings()
    if vars and vars.Mode == Fix.MODE_UNBREAKABLE then return Fix.MODE_UNBREAKABLE end
    return Fix.MODE_REDUCED
end

function Fix.getDivisor()
    local vars = settings()
    local divisor = vars and tonumber(vars.Divisor) or Fix.DEFAULT_DIVISOR
    return math.max(1, math.floor(divisor))
end

function Fix.isSuppressor(fullType)
    return fullType ~= nil and string.find(fullType, "Suppressor", 1, true) ~= nil
end

-- true quando este tiro pode gastar o silenciador
local function suppressorCanWear()
    if Fix.getMode() == Fix.MODE_UNBREAKABLE then return false end
    return ZombRand(Fix.getDivisor()) == 0
end

local originalRoll = AttachmentsDurability.RollConditionLowering

AttachmentsDurability.RollConditionLowering = function(player, weapon)
    if suppressorCanWear() then
        return originalRoll(player, weapon)
    end

    -- Esconde os silenciadores so durante este sorteio. O registro continua intacto, entao
    -- a barra de condicao e o menu de reparo de outros mods seguem funcionando.
    local isRegistered = AttachmentsDurability.IsAttachmentRegistered
    AttachmentsDurability.IsAttachmentRegistered = function(fullType)
        if Fix.isSuppressor(fullType) then return false end
        return isRegistered(fullType)
    end
    local ok, err = pcall(originalRoll, player, weapon)
    AttachmentsDurability.IsAttachmentRegistered = isRegistered
    if not ok then error(err) end
end

return Fix
