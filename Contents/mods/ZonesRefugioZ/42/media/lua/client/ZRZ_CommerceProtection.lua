-- Zones Refugio Z - Comercio: so o dono mexe no proprio ponto.
--
-- A zona espelhada (ZRZ_CommerceZones.lua) ja bloqueia para TODOS: construir,
-- destruir, safehouse e fogo. Aqui entra o que depende de quem e: dentro de
-- um ponto, so o dono (e a staff) pode
--   * colocar, pegar ou desmontar moveis (ISMoveablesAction);
--   * tirar ou guardar itens nos conteineres do ponto;
--   * pegar itens do chao do ponto.
-- Lote vago: ninguem mexe (so a staff). Fica no cliente, como o resto da
-- protecao do ZRZ.
--
-- Com CommerceOwnerCanBuild (padrao: sim), o dono e os socios tambem
-- constroem e destroem (marreta) dentro do proprio ponto: a zona continua
-- bloqueando os outros, e o ZRZ_ProtectionHooks pergunta a excecao abaixo.

if isServer() and not isClient() then return end

require "ZRZ_CommerceClient"
require "Moveables/ISMoveablesAction"

local ZRZ = ZonesRefugioZ
if ZRZ._commerceProtectionLoaded then return end
ZRZ._commerceProtectionLoaded = true

local C = ZRZ.Commerce
local Client = C.Client

local function squareOfContainer(container)
    if not container then return nil end
    local square = container.getSourceGrid and container:getSourceGrid() or nil
    if square then return square end
    local parent = container.getParent and container:getParent() or nil
    if parent and parent.getSquare then return parent:getSquare() end
    return nil
end

local function stallAtSquare(square)
    if not square then return nil end
    local ok, x, y, z = pcall(function() return square:getX(), square:getY(), square:getZ() end)
    if not ok then return nil end
    return Client.stallAt(x, y, z)
end

--- Este jogador pode mexer neste tile? -> true | false, ponto
local function allowedAt(playerObj, square)
    local stall = stallAtSquare(square)
    if not stall then return true end
    if Client.isStaff() then return true end
    local ok, user = pcall(function() return playerObj:getUsername() end)
    if ok and C.canWork(stall, user) then return true end
    return false, stall
end

-- Construir/destruir no proprio ponto (dono, socios e staff).
local BUILD_KEYS = { noBuilding = true, noDestruction = true }
function C.Protection_canBuildAt(playerObj, x, y, z, key)
    if not BUILD_KEYS[key] or not C.settings().ownerCanBuild then return false end
    local stall = Client.stallAt(x, y, z)
    if not stall or not stall.ownerUser then return false end
    if Client.isStaff() then return true end
    local ok, user = pcall(function() return playerObj:getUsername() end)
    return ok and C.canWork(stall, user) == true
end
ZRZ.Protection = ZRZ.Protection or {}
ZRZ.Protection.exceptions = ZRZ.Protection.exceptions or {}
table.insert(ZRZ.Protection.exceptions, C.Protection_canBuildAt)

local function deny(playerObj, stall)
    if not playerObj or not playerObj.setHaloNote then return end
    local text
    if stall and stall.ownerUser then
        text = Client.tr("UI_ZRZ_Commerce_Protected", "Ponto de %1: so o dono mexe aqui.", tostring(stall.ownerName or stall.ownerUser))
    else
        text = Client.tr("UI_ZRZ_Commerce_ProtectedLot", "Lote comercial vago: alugue para usar.")
    end
    pcall(function() playerObj:setHaloNote(text, 255, 220, 120, 300) end)
end

local function guard(playerObj, square)
    local ok, stall = allowedAt(playerObj, square)
    if not ok then deny(playerObj, stall) end
    return ok
end

local function isOwnInventory(playerObj, container)
    if not container or not playerObj then return true end
    if playerObj.getInventory and container == playerObj:getInventory() then return true end
    local ok, inside = pcall(function() return container:isInCharacterInventory(playerObj) end)
    return ok and inside == true
end

if ISMoveablesAction and ISMoveablesAction.isValid then
    local oldIsValid = ISMoveablesAction.isValid
    function ISMoveablesAction:isValid()
        if self.square and not guard(self.character, self.square) then return false end
        return oldIsValid(self)
    end
end

local function installTransferHook()
    if ZRZ._commerceTransferHook or not ISInventoryTransferAction or not ISInventoryTransferAction.isValid then return end
    ZRZ._commerceTransferHook = true
    local oldIsValid = ISInventoryTransferAction.isValid
    function ISInventoryTransferAction:isValid()
        local who = self.character
        for _, container in ipairs({ self.srcContainer, self.destContainer }) do
            if container and not isOwnInventory(who, container) then
                local square = squareOfContainer(container)
                if square and not guard(who, square) then return false end
            end
        end
        return oldIsValid(self)
    end
end

local function installGrabHook()
    if ZRZ._commerceGrabHook or not ISGrabItemAction or not ISGrabItemAction.isValid then return end
    ZRZ._commerceGrabHook = true
    local oldIsValid = ISGrabItemAction.isValid
    function ISGrabItemAction:isValid()
        local item = self.item
        local square = item and item.getSquare and item:getSquare() or nil
        if square and not guard(self.character, square) then return false end
        return oldIsValid(self)
    end
end

installTransferHook()
installGrabHook()
Events.OnGameStart.Add(function()
    installTransferHook()
    installGrabHook()
end)
