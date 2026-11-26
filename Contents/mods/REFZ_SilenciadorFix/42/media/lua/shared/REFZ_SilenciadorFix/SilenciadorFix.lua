-- REFZ - Ajuste do desgaste dos silenciadores do Guns of Marz (e das extensoes que usam
-- o mesmo sistema, como o Guns of Tien).
--
-- O desgaste vem do framework Gunworks (SWMG): a cada tiro, no servidor (ou no SP),
-- AttachmentsDurability.RollConditionLowering sorteia 1 em ConditionLowerChance para cada
-- peca registrada. Este patch envolve essa funcao, sem copiar nem alterar os outros mods:
--   Modo 1 (reduzido):    so 1 em cada N tiros chega ao sorteio dos silenciadores.
--   Modo 2 (inconsumivel): os silenciadores nunca chegam ao sorteio, e os que ja estavam
--                          gastos ou quebrados voltam a 100%.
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

--------------------------------------------------
-- Modo inconsumivel: devolve 100% aos silenciadores que ja tinham sido gastos
--------------------------------------------------

local function restorePart(part)
    if not part then return false end
    local fullType = part:getFullType()
    if not Fix.isSuppressor(fullType) then return false end
    if not AttachmentsDurability.IsAttachmentRegistered(fullType) then return false end
    if part:getCondition() >= part:getConditionMax() and not part:isBroken() then return false end
    part:setCondition(part:getConditionMax())
    return true
end

local function isWeaponOrPart(item)
    return instanceof(item, "HandWeapon") or instanceof(item, "WeaponPart")
end

function Fix.restorePlayer(player)
    if not player or player:isDead() then return end
    local inventory = player:getInventory()
    if not inventory then return end

    local items = inventory:getAllEvalRecurse(isWeaponOrPart)
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if instanceof(item, "HandWeapon") then
            local parts = item:getAllWeaponParts()
            local changed = false
            for j = 0, parts:size() - 1 do
                if restorePart(parts:get(j)) then changed = true end
            end
            if changed and isServer() then
                syncItemFields(player, item)
                if item == player:getPrimaryHandItem() then
                    syncHandWeaponFields(player, item)
                end
            end
        elseif restorePart(item) and isServer() then
            syncItemFields(player, item)
        end
    end
end

local function restoreAll()
    if Fix.getMode() ~= Fix.MODE_UNBREAKABLE then return end
    if isServer() then
        local players = getOnlinePlayers()
        if not players then return end
        for i = 0, players:size() - 1 do
            Fix.restorePlayer(players:get(i))
        end
        return
    end
    -- SP e cliente MP. No cliente so atualiza a copia local (o que a tela mostra).
    for i = 0, getNumActivePlayers() - 1 do
        Fix.restorePlayer(getSpecificPlayer(i))
    end
end

-- A cada 10 minutos do jogo: no modo inconsumivel nada se gasta, entao a varredura so
-- precisa achar os que ja vinham gastos. A cada minuto pesaria sem necessidade.
Events.EveryTenMinutes.Add(restoreAll)

return Fix
