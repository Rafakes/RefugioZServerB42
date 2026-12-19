-- Zones Refugio Z - Outposts: so a faccao dona mexe no outpost.
--
-- Dentro da area de um outpost com dono (status "owned"), so os membros da
-- faccao dona e a staff podem
--   * pegar, colocar, girar ou desmontar moveis (ISMoveablesAction);
--   * tirar ou guardar itens nos conteineres do outpost, com a sandbox
--     ProtectContainers ligada (padrao: ligada);
--   * pegar itens do chao (ISGrabItemAction e transferencia do "chao"), so
--     com a sandbox ProtectFloorItems ligada (padrao: desligada) e menos os
--     itens da sandbox FreeFloorItems (padrao: botijao de propano, que
--     recarrega na bomba);
--   * destruir com marreta (ISDestroyStuffAction);
--   * construir (paredes, pisos, moveis de carpintaria...), com a sandbox
--     BlockOutsiderBuilding ligada (padrao: ligada).
-- E a faccao dona (e a staff) pode construir, destruir e mexer em moveis
-- dentro do proprio posto mesmo numa zona que proibe isso, com a sandbox
-- OwnerCanBuild ligada (padrao: ligada): o posto entra na lista de excecoes
-- das regras de zona (ZRZ.Protection.exceptions), como o comercio.
-- Ficam livres para todos: o proprio inventario, largar itens no chao,
-- veiculos (porta-malas etc.), corpos e as lojas/bombas do outpost.
-- Outpost livre (sem dono) continua aberto para loot.
--
-- Sandbox ZonesRefugioZOutposts.OwnerOnlyInteraction (padrao: sim) liga e
-- desliga. Fica no cliente, como o resto da protecao do ZRZ.

if isServer() and not isClient() then return end

require "Moveables/ISMoveablesAction"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostProtectionLoaded then return end
ZRZ._outpostProtectionLoaded = true

ZRZ.Outposts = ZRZ.Outposts or {}
local P = {}
ZRZ.Outposts.Protection = P

local function enabled()
    local value = ZRZ.getSandboxOption and ZRZ.getSandboxOption("ZonesRefugioZOutposts", "OwnerOnlyInteraction")
    if value == false or value == 0 or value == "false" then return false end
    return not ZRZ.outpostsSandboxEnabled or ZRZ.outpostsSandboxEnabled() ~= false
end

local function isStaff(playerObj)
    if isClient() and isServer() then return true end
    if not playerObj then return false end
    local ok, result = pcall(function() return playerObj:isAccessLevel("admin") or playerObj:isAccessLevel("gm") end)
    if ok and result then return true end
    local okLevel, level = pcall(function() return string.lower(tostring(playerObj:getAccessLevel() or "")) end)
    return okLevel and (level == "admin" or level == "gm")
end

local function snapshot()
    local client = ZRZ.Outposts.Client
    return client and client.getSnapshot and client.getSnapshot() or nil
end

-- Outpost com dono neste tile -> definition, runtime | nil.
-- O outpost onde o jogador esta chega em localDefinition/localRuntime; os
-- outros que o cliente conhece (painel aberto, admin) tambem tem as areas.
function P.ownedOutpostAt(x, y, z)
    local snap = snapshot()
    if not snap or snap.enabled == false then return nil end
    local candidates = {}
    if snap.localDefinition then candidates[snap.localDefinition.id or "_local"] = snap.localDefinition end
    for id, definition in pairs(snap.definitions or {}) do
        if type(definition) == "table" and type(definition.areas) == "table" then candidates[id] = definition end
    end
    local definition = ZRZ.findOutpostDefinitionAt(candidates, x, y, z or 0)
    if not definition then return nil end
    local runtime = nil
    if snap.localOutpostId == definition.id then runtime = snap.localRuntime end
    runtime = runtime or (snap.outposts and snap.outposts[definition.id]) or nil
    if not runtime or runtime.status ~= "owned" or not runtime.ownerFactionId then return nil end
    return definition, runtime
end

local function isOwnerFaction(runtime)
    local snap = snapshot()
    local mine = snap and tostring(snap.playerFactionId or "") or ""
    return mine ~= "" and mine == tostring(runtime.ownerFactionId)
end

--- Este jogador pode mexer neste tile? -> true | false, runtime
function P.allowedAt(playerObj, square)
    if not square or not enabled() then return true end
    local ok, x, y, z = pcall(function() return square:getX(), square:getY(), square:getZ() end)
    if not ok then return true end
    local _, runtime = P.ownedOutpostAt(x, y, z)
    if not runtime then return true end
    if isStaff(playerObj) or isOwnerFaction(runtime) then return true end
    return false, runtime
end

local function deny(playerObj, runtime)
    if not playerObj or not playerObj.setHaloNote then return end
    local name = tostring(runtime and (runtime.ownerFactionNameCached or runtime.ownerFactionName) or "?")
    local key = "UI_ZRZ_OutpostProtected"
    local text = getText and getText(key, name) or key
    if text == key then text = "Outpost da faccao " .. name .. ": so os membros mexem aqui." end
    pcall(function() playerObj:setHaloNote(text, 255, 220, 120, 300) end)
end

local function guard(playerObj, square)
    local ok, runtime = P.allowedAt(playerObj, square)
    if not ok then deny(playerObj, runtime) end
    return ok
end
P.guard = guard

local function isOwnInventory(playerObj, container)
    if not container or not playerObj then return true end
    if playerObj.getInventory and container == playerObj:getInventory() then return true end
    local ok, inside = pcall(function() return container:isInCharacterInventory(playerObj) end)
    return ok and inside == true
end

local function worldItemSquare(item)
    local ok, square = pcall(function()
        local worldItem = item and item.getWorldItem and item:getWorldItem() or nil
        return worldItem and worldItem:getSquare() or nil
    end)
    return ok and square or nil
end

-- Itens do chao que qualquer um pode pegar dentro do outpost. Vem da sandbox
-- ZonesRefugioZOutposts.FreeFloorItems (tipos completos separados por ";",
-- padrao Base.PropaneTank: o botijao e recarregado na bomba do posto, entao
-- o jogador precisa poder pegar o proprio botijao de volta do chao).
local DEFAULT_FREE_FLOOR_ITEMS = "Base.PropaneTank"
local freeFloorRaw, freeFloorSet = nil, {}

function P.freeFloorItems()
    local raw = ZRZ.getSandboxOption and ZRZ.getSandboxOption("ZonesRefugioZOutposts", "FreeFloorItems")
    if raw == nil then raw = DEFAULT_FREE_FLOOR_ITEMS end
    raw = tostring(raw)
    if raw ~= freeFloorRaw then
        freeFloorRaw, freeFloorSet = raw, {}
        for token in string.gmatch(raw, "[^;,%s]+") do
            local fullType = token
            if not string.find(fullType, ".", 1, true) then fullType = "Base." .. fullType end
            freeFloorSet[fullType] = true
        end
    end
    return freeFloorSet
end

-- Sandbox ZonesRefugioZOutposts.ProtectFloorItems (padrao: nao). Desligada,
-- todo item do chao do outpost fica livre; so moveis, conteineres e marreta
-- continuam travados.
function P.protectFloorItems()
    local value = ZRZ.getSandboxOption and ZRZ.getSandboxOption("ZonesRefugioZOutposts", "ProtectFloorItems")
    return value == true or value == 1 or value == "true"
end

-- Sandbox ZonesRefugioZOutposts.ProtectContainers (padrao: sim). Desligada,
-- qualquer um tira e guarda itens nos conteineres (prateleiras, armarios) do
-- outpost; moveis e marreta continuam travados.
function P.protectContainers()
    local value = ZRZ.getSandboxOption and ZRZ.getSandboxOption("ZonesRefugioZOutposts", "ProtectContainers")
    return not (value == false or value == 0 or value == "false")
end

local function isFreeFloorItem(item)
    if not P.protectFloorItems() then return true end
    local ok, fullType = pcall(function() return item and item.getFullType and item:getFullType() or nil end)
    return ok and fullType ~= nil and P.freeFloorItems()[fullType] == true
end
P.isFreeFloorItem = isFreeFloorItem

--- O tile que este conteiner protege, ou nil se ele nao e do outpost.
-- Conteineres de veiculo e de corpo sao livres; o "chao" protege o tile
-- do item so quando ele sai do chao (largar no chao e livre).
local function protectedSquare(container, item, isSource)
    if not container then return nil end
    local okType, kind = pcall(function() return container:getType() end)
    if okType and kind == "floor" then
        if not isSource or isFreeFloorItem(item) then return nil end
        return worldItemSquare(item)
    end
    if not P.protectContainers() then return nil end
    local parent = container.getParent and container:getParent() or nil
    if parent and instanceof and (instanceof(parent, "BaseVehicle") or instanceof(parent, "IsoDeadBody")) then
        return nil
    end
    local okPart, part = pcall(function() return container.getVehiclePart and container:getVehiclePart() or nil end)
    if okPart and part then return nil end
    local square = container.getSourceGrid and container:getSourceGrid() or nil
    if square then return square end
    if parent and parent.getSquare then return parent:getSquare() end
    return nil
end
P.protectedSquare = protectedSquare

local function objectSquare(object)
    local ok, square = pcall(function() return object and object.getSquare and object:getSquare() or nil end)
    return ok and square or nil
end

if ISMoveablesAction and ISMoveablesAction.isValid then
    local oldIsValid = ISMoveablesAction.isValid
    function ISMoveablesAction:isValid()
        if self.square and not guard(self.character, self.square) then return false end
        return oldIsValid(self)
    end
end

-- Sandbox ZonesRefugioZOutposts.BlockOutsiderBuilding (padrao: sim). Ligada,
-- quem nao e da faccao dona nao constroi dentro de um outpost com dono.
function P.blockOutsiderBuilding()
    local value = ZRZ.getSandboxOption and ZRZ.getSandboxOption("ZonesRefugioZOutposts", "BlockOutsiderBuilding")
    return not (value == false or value == 0 or value == "false")
end

-- Sandbox ZonesRefugioZOutposts.OwnerCanBuild (padrao: sim). Ligada, a faccao
-- dona ignora as regras de zona de construir/destruir/moveis no proprio posto.
function P.ownerCanBuild()
    local value = ZRZ.getSandboxOption and ZRZ.getSandboxOption("ZonesRefugioZOutposts", "OwnerCanBuild")
    return not (value == false or value == 0 or value == "false")
end

local OWNER_KEYS = { noBuilding = true, noDestruction = true, noPickup = true, noPlacing = true, noScrap = true }

--- Excecao das regras de zona: a faccao dona (e a staff) libera estas regras
-- dentro do proprio outpost. fn(playerObj, x, y, z, key) -> true libera.
function P.ownerException(playerObj, x, y, z, key)
    if not OWNER_KEYS[key] or not P.ownerCanBuild() then return false end
    if ZRZ.outpostsSandboxEnabled and ZRZ.outpostsSandboxEnabled() == false then return false end
    local _, runtime = P.ownedOutpostAt(x, y, z)
    if not runtime then return false end
    return isStaff(playerObj) or isOwnerFaction(runtime)
end

ZRZ.Protection = ZRZ.Protection or {}
ZRZ.Protection.exceptions = ZRZ.Protection.exceptions or {}
table.insert(ZRZ.Protection.exceptions, P.ownerException)

--- Construir neste tile? Bloqueia quem e de fora num outpost com dono.
local function buildGuard(playerObj, square)
    if not square or not P.blockOutsiderBuilding() then return true end
    return guard(playerObj, square)
end
P.buildGuard = buildGuard

local function installBuildHooks()
    if ZRZ._outpostBuildHook then return end
    if not (ISBuildingObject and ISBuildingObject.isValid) and not (ISBuildIsoEntity and ISBuildIsoEntity.isValid) then return end
    ZRZ._outpostBuildHook = true
    if ISBuildingObject and ISBuildingObject.isValid then
        local oldIsValid = ISBuildingObject.isValid
        function ISBuildingObject:isValid(square, ...)
            if not buildGuard(getSpecificPlayer(self.player or 0), square) then return false end
            return oldIsValid(self, square, ...)
        end
        local oldTryBuild = ISBuildingObject.tryBuild
        if oldTryBuild then
            function ISBuildingObject:tryBuild(x, y, z, ...)
                local cell = getCell and getCell() or nil
                local square = cell and cell:getGridSquare(x, y, z) or nil
                if square and not buildGuard(getSpecificPlayer(self.player or 0), square) then return false end
                return oldTryBuild(self, x, y, z, ...)
            end
        end
    end
    if ISBuildIsoEntity and ISBuildIsoEntity.isValid then
        local oldIsValid = ISBuildIsoEntity.isValid
        function ISBuildIsoEntity:isValid(square, ...)
            if not buildGuard(getSpecificPlayer(self.player or 0), square) then return false end
            return oldIsValid(self, square, ...)
        end
    end
end

local function installTransferHook()
    if ZRZ._outpostTransferHook or not ISInventoryTransferAction or not ISInventoryTransferAction.isValid then return end
    ZRZ._outpostTransferHook = true
    local oldIsValid = ISInventoryTransferAction.isValid
    function ISInventoryTransferAction:isValid()
        local who = self.character
        local sides = { { self.srcContainer, true }, { self.destContainer, false } }
        for _, side in ipairs(sides) do
            local container = side[1]
            if container and not isOwnInventory(who, container) then
                local square = protectedSquare(container, self.item, side[2])
                if square and not guard(who, square) then return false end
            end
        end
        return oldIsValid(self)
    end
end

local function installGrabHook()
    if ZRZ._outpostGrabHook or not ISGrabItemAction or not ISGrabItemAction.isValid then return end
    ZRZ._outpostGrabHook = true
    local oldIsValid = ISGrabItemAction.isValid
    function ISGrabItemAction:isValid()
        local okItem, inner = pcall(function() return self.item and self.item.getItem and self.item:getItem() or nil end)
        if okItem and isFreeFloorItem(inner) then return oldIsValid(self) end
        local square = objectSquare(self.item)
        if square and not guard(self.character, square) then return false end
        return oldIsValid(self)
    end
end

local function installDestroyHook()
    if ZRZ._outpostDestroyHook or not ISDestroyStuffAction or not ISDestroyStuffAction.isValid then return end
    ZRZ._outpostDestroyHook = true
    local oldIsValid = ISDestroyStuffAction.isValid
    function ISDestroyStuffAction:isValid()
        local square = objectSquare(self.item)
        if square and not guard(self.character, square) then return false end
        return oldIsValid(self)
    end
end

installTransferHook()
installGrabHook()
installDestroyHook()
installBuildHooks()
Events.OnGameStart.Add(function()
    installTransferHook()
    installGrabHook()
    installDestroyHook()
    installBuildHooks()
end)
