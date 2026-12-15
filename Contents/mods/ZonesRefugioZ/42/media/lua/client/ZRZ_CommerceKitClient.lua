-- Zones Refugio Z - Comercio (Fase 3): Kit de Banca no inventario.
--
-- Clique direito no item ZonesRefugioZ.StallKit > "Montar banca aqui" abre a
-- ferramenta de clamar no modo kit (gratis, temporario). O servidor confere
-- tudo de novo e tira o kit do inventario (ZRZ_CommerceKit.lua).

if isServer() and not isClient() then return end

require "ZRZ_CommerceClient"
require "ZRZ_CommerceClaimTool"

local ZRZ = ZonesRefugioZ
if ZRZ._commerceKitClientLoaded then return end
ZRZ._commerceKitClientLoaded = true

local C = ZRZ.Commerce
local Client = C.Client
local Tool = C.ClaimTool
local tr = Client.tr

local function kitIn(items)
    for _, entry in ipairs(items or {}) do
        local item = entry
        if type(entry) == "table" and entry.items then item = entry.items[1] end
        local ok, ft = pcall(function() return item:getFullType() end)
        if ok and ft == C.KIT_ITEM then return item end
    end
    return nil
end

local function onPlace(item)
    local okId, id = pcall(function() return item:getID() end)
    Tool.open({ kit = true, itemId = okId and id or nil })
end

local function onFill(playerNum, context, items)
    local item = kitIn(items)
    if not item then return end
    local snap = Client.getSnapshot()
    local settings = C.settings()
    local option = context:addOption(tr("UI_ZRZ_Commerce_KitMenu", "Montar banca aqui"), item, onPlace)
    local reason = nil
    if not snap.enabled then
        reason = tr("UI_ZRZ_Commerce_Err_disabled", "O comercio esta desligado.")
    elseif not settings.kitEnabled then
        reason = tr("UI_ZRZ_Commerce_Err_kit_disabled", "O Kit de Banca esta desligado neste servidor.")
    elseif C.countKitsOf(snap.stalls, Client.username()) >= 1 then
        reason = tr("UI_ZRZ_Commerce_Err_kit_one", "Voce ja tem uma banca montada.")
    end
    -- O kit precisa estar no inventario principal (o servidor procura so ali).
    local okInv, inMain = pcall(function() return item:getContainer() == getSpecificPlayer(playerNum):getInventory() end)
    if not reason and okInv and not inMain then
        reason = tr("UI_ZRZ_Commerce_KitNotMain", "Tire o kit da mochila primeiro.")
    end
    if reason then
        option.notAvailable = true
        local tip = ISInventoryPaneContextMenu.addToolTip and ISInventoryPaneContextMenu.addToolTip() or nil
        if tip then
            tip.description = reason
            option.toolTip = tip
        end
    end
end

Events.OnFillInventoryObjectContextMenu.Add(onFill)
