if isServer() and not isClient() then return end

require "ISUI/ISInventoryPaneContextMenu"
require "TimedActions/ISInventoryTransferUtil"
require "TimedActions/ISReadABook"
require "Moveables/ISMoveablesAction"

local ZRZ = ZonesRefugioZ
if ZRZ._protectionHooksLoaded then return end
ZRZ._protectionHooksLoaded = true

local function snapshotZones()
    local client = ZRZ and ZRZ.Client
    local snapshot = client and client.getSnapshot and client.getSnapshot() or nil
    return snapshot and snapshot.zones or nil
end

-- Zone protection must never be bypassed during the short period between a
-- client joining and receiving its authoritative zone snapshot.
local function protectionReady()
    local client = ZRZ and ZRZ.Client
    return client and client.isSynchronized and client.isSynchronized() == true
end

local function protectionAt(x, y, z)
    local zones = snapshotZones()
    if not zones then return nil, nil end
    return ZRZ.resolveGroup(zones, x, y, z or 0, "protection")
end

local function protectionAtSquare(square)
    if not square then return nil, nil end
    return protectionAt(square:getX(), square:getY(), square:getZ())
end

local function effectiveProtectionForPlayer(playerObj)
    local square = playerObj and playerObj.getSquare and playerObj:getSquare() or nil
    return protectionAtSquare(square)
end

local function halo(playerObj, text)
    if playerObj and playerObj.setHaloNote then
        playerObj:setHaloNote(tostring(text), 255, 255, 0, 300)
    end
end

local function protectionBlocked(square, key)
    if not protectionReady() then return true end
    local _, rules = protectionAtSquare(square)
    return rules and rules[key] == true
end

-- Excecoes por jogador: outros sistemas (o comercio, por exemplo) liberam uma
-- regra num tile para quem pode. fn(playerObj, x, y, z, key) -> true libera.
ZRZ.Protection = ZRZ.Protection or {}
ZRZ.Protection.exceptions = ZRZ.Protection.exceptions or {}
function ZRZ.Protection.addException(fn)
    if type(fn) == "function" then table.insert(ZRZ.Protection.exceptions, fn) end
end

local function excepted(playerObj, x, y, z, key)
    if not playerObj or x == nil then return false end
    for _, fn in ipairs(ZRZ.Protection.exceptions) do
        local ok, yes = pcall(fn, playerObj, x, y, z or 0, key)
        if ok and yes == true then return true end
    end
    return false
end

local function exceptedAt(playerObj, square, key)
    if not square then return false end
    local ok, x, y, z = pcall(function() return square:getX(), square:getY(), square:getZ() end)
    return ok and excepted(playerObj, x, y, z, key)
end

local function isAdminBypass(playerObj)
    if not playerObj then return false end
    local ok, result = pcall(function()
        return playerObj:isAccessLevel("admin") or playerObj:isAccessLevel("gm")
    end)
    if ok and result then return true end
    local okLevel, level = pcall(function() return string.lower(tostring(playerObj:getAccessLevel() or "")) end)
    return okLevel and (level == "admin" or level == "gm")
end

local function userAllowed(list, username)
    local wanted = string.lower(tostring(username or ""))
    if wanted == "" then return false end
    for _, value in ipairs(list or {}) do
        if string.lower(tostring(value or "")) == wanted then return true end
    end
    return false
end

local protectedLiteratureReadTransfers = {}
local protectedLiteratureReturnContainers = {}

local function itemKey(item)
    if not item then return nil end
    local ok, id = pcall(function() return item:getID() end)
    if ok and id then return tostring(id) end
    return tostring(item)
end

local function safeHasTag(item, tag)
    if not item or not item.hasTag or not tag then return false end
    local ok, result = pcall(function() return item:hasTag(tag) end)
    return ok and result == true
end

local function containerSquare(container)
    if not container then return nil end
    local square = nil
    if container.getSourceGrid then square = container:getSourceGrid() end
    local parent = container.getParent and container:getParent() or nil
    if not square and parent and parent.getSquare then square = parent:getSquare() end
    return square
end

local function isPlayerInventory(playerObj, container)
    return playerObj and container and playerObj.getInventory and container == playerObj:getInventory()
end

local function isLiteratureItem(item)
    if not item then return false end
    local okScript, scriptItem = pcall(function() return item:getScriptItem() end)
    if okScript and scriptItem and ItemType and ItemType.LITERATURE then
        local okType, isType = pcall(function() return scriptItem:isItemType(ItemType.LITERATURE) end)
        if okType and isType then return true end
    end
    local category = item.getCategory and tostring(item:getCategory() or "") or ""
    if category == "Literature" or category == "Map" then return true end
    local displayCategory = item.getDisplayCategory and tostring(item:getDisplayCategory() or "") or ""
    if displayCategory == "Literature" or displayCategory == "Map" then return true end
    local okType, typeName = pcall(function() return tostring(item:getType() or "") end)
    if okType and (string.find(string.lower(typeName), "book", 1, true) or string.find(string.lower(typeName), "magazine", 1, true) or string.find(string.lower(typeName), "map", 1, true)) then
        return true
    end
    return safeHasTag(item, ItemTag and ItemTag.PICTUREBOOK) or safeHasTag(item, ItemTag and ItemTag.PICTURE) or safeHasTag(item, ItemTag and ItemTag.NEWSPAPER_READ)
end

local function protectedLiteratureRules(playerObj, item, srcContainer)
    if not playerObj or not item or not srcContainer then return nil end
    if isAdminBypass(playerObj) then return nil end
    if isPlayerInventory(playerObj, srcContainer) then return nil end
    local okInInventory, inInventory = pcall(function() return srcContainer:isInCharacterInventory(playerObj) end)
    if okInInventory and inInventory then return nil end
    local square = containerSquare(srcContainer)
    if not square then return nil end
    local _, rules = protectionAtSquare(square)
    if not rules or rules.noLiteratureRemoval ~= true then return nil end
    local username = playerObj.getUsername and playerObj:getUsername() or ""
    if userAllowed(rules.allowLiteratureRemovalUsers, username) then return nil end
    if not isLiteratureItem(item) then return nil end
    return rules
end

local function blockLiteratureRemoval(playerObj, item, srcContainer)
    if not protectedLiteratureRules(playerObj, item, srcContainer) then return false end
    halo(playerObj, getText("UI_ZRZ_ProtectionSayNoLiteratureRemoval"))
    return true
end

local function markLiteratureReadTransfer(playerObj, item)
    if not playerObj or not item or not item.getContainer then return end
    local srcContainer = item:getContainer()
    if not srcContainer or isPlayerInventory(playerObj, srcContainer) then return end
    if not protectedLiteratureRules(playerObj, item, srcContainer) then return end
    local key = itemKey(item)
    if not key then return end
    protectedLiteratureReadTransfers[key] = { playerObj = playerObj, srcContainer = srcContainer }
    protectedLiteratureReturnContainers[key] = { playerObj = playerObj, srcContainer = srcContainer }
end

local function allowLiteratureReadTransfer(action)
    if not action or not isPlayerInventory(action.character, action.destContainer) then return false end
    local key = itemKey(action.item)
    local record = key and protectedLiteratureReadTransfers[key] or nil
    if not record then return false end
    if record.playerObj ~= action.character or record.srcContainer ~= action.srcContainer then return false end
    if record.action and record.action ~= action then return false end
    record.action = action
    return true
end

local function clearLiteratureReadTransfer(action)
    if not action then return end
    for key, record in pairs(protectedLiteratureReadTransfers) do
        if record.action == action or (action.item and itemKey(action.item) == key) then
            protectedLiteratureReadTransfers[key] = nil
        end
    end
end

local function itemMatches(a, b)
    if a == b then return true end
    local aKey = itemKey(a)
    return aKey and aKey == itemKey(b)
end

local function hasQueuedLiteratureReturn(playerObj, item, destContainer)
    if not ISTimedActionQueue or not ISTimedActionQueue.getTimedActionQueue then return false end
    local queue = ISTimedActionQueue.getTimedActionQueue(playerObj)
    if not queue or not queue.queue then return false end
    for _, action in ipairs(queue.queue) do
        if action and action.Type == "ISInventoryTransferAction" and action.destContainer == destContainer and itemMatches(action.item, item) then
            return true
        end
    end
    return false
end

local function itemInPlayerInventory(playerObj, item)
    if not playerObj or not item or not playerObj.getInventory then return false end
    local inventory = playerObj:getInventory()
    if not inventory then return false end
    local okContains, contains = pcall(function() return inventory:contains(item) end)
    if okContains and contains then return true end
    local okId, id = pcall(function() return item:getID() end)
    if okId and id and inventory.containsID then
        local okContainsId, containsId = pcall(function() return inventory:containsID(id) end)
        if okContainsId and containsId then return true end
    end
    return false
end

local function queueLiteratureReturn(playerObj, item)
    local key = itemKey(item)
    local record = key and protectedLiteratureReturnContainers[key] or nil
    if not record or record.playerObj ~= playerObj then return false end

    local destContainer = record.srcContainer
    protectedLiteratureReturnContainers[key] = nil
    if not destContainer or not playerObj or not playerObj.getInventory or not itemInPlayerInventory(playerObj, item) then return false end
    if hasQueuedLiteratureReturn(playerObj, item, destContainer) then return true end

    local action = ISInventoryTransferUtil.newInventoryTransferAction(playerObj, item, playerObj:getInventory(), destContainer, nil)
    if not action then return false end
    if action and action.setAllowMissingItems then action:setAllowMissingItems(true) end
    ISTimedActionQueue.add(action)
    return true
end

if ISBuildingObject then
    local oldTryBuild = ISBuildingObject.tryBuild
    function ISBuildingObject:tryBuild(x, y, z)
        local playerObj = getSpecificPlayer(self.player)
        if not protectionReady() then
            halo(playerObj, getText("UI_ZRZ_SyncFailed"))
            return false
        end
        local _, rules = protectionAt(x, y, z)
        if self.selectedSqDrop then
            if rules and rules.noPlacing == true and not excepted(playerObj, x, y, z, "noPlacing") then
                halo(playerObj, getText("UI_ZRZ_ProtectionSayNoPlacing"))
                return false
            end
        else
            if rules and rules.noBuilding == true and self.sledgehammer == nil and self.cacheObject == nil
                and not excepted(playerObj, x, y, z, "noBuilding") then
                halo(playerObj, getText("UI_ZRZ_ProtectionSayNoBuild"))
                return false
            end
        end
        return oldTryBuild(self, x, y, z)
    end

    local oldIsValid = ISBuildingObject.isValid
    function ISBuildingObject:isValid(square)
        local playerObj = getSpecificPlayer(self.player)
        if not protectionReady() then
            halo(playerObj, getText("UI_ZRZ_SyncFailed"))
            return false
        end
        local key = self.selectedSqDrop and "noPlacing" or "noBuilding"
        if protectionBlocked(square, key) and self.sledgehammer == nil and self.cacheObject == nil
            and not exceptedAt(playerObj, square, key) then
            halo(playerObj, getText(self.selectedSqDrop and "UI_ZRZ_ProtectionSayNoPlacing" or "UI_ZRZ_ProtectionSayNoBuild"))
            return false
        end
        return oldIsValid(self, square)
    end
end

if ISBuildIsoEntity then
    local oldIsoEntityIsValid = ISBuildIsoEntity.isValid
    function ISBuildIsoEntity:isValid(square)
        local playerObj = getSpecificPlayer(self.player)
        if not protectionReady() then
            halo(playerObj, getText("UI_ZRZ_SyncFailed"))
            return false
        end
        if protectionBlocked(square, "noBuilding") and self.sledgehammer == nil and self.cacheObject == nil
            and not exceptedAt(playerObj, square, "noBuilding") then
            halo(playerObj, getText("UI_ZRZ_ProtectionSayNoBuild"))
            return false
        end
        return oldIsoEntityIsValid(self, square)
    end
end

if buildUtil then
    local oldBuildUtilCanBePlace = buildUtil.canBePlace
    function buildUtil.canBePlace(...)
        if not protectionReady() then return false end
        local args = { ... }
        local square = args[2]
        local playerObj = args[1] and args[1].player and getSpecificPlayer(args[1].player) or getSpecificPlayer(0)
        local _, rules = protectionAtSquare(square)
        if rules and rules.noBuilding == true and not exceptedAt(playerObj, square, "noBuilding") then
            halo(playerObj, getText("UI_ZRZ_ProtectionSayNoBuild"))
            return false
        end
        return oldBuildUtilCanBePlace(...)
    end
end

if ISMoveablesAction then
    local oldMoveablesIsValid = ISMoveablesAction.isValid
    function ISMoveablesAction:isValid()
        local square = self.square
        if not square then return false end
        if not protectionReady() then
            halo(self.character, getText("UI_ZRZ_SyncFailed"))
            return false
        end
        local _, rules = protectionAtSquare(square)
        local who = self.character
        if rules and rules.noPlacing == true and self.mode == "place" and not exceptedAt(who, square, "noPlacing") then
            halo(self.character, getText("UI_ZRZ_ProtectionSayNoPlacing"))
            return false
        elseif rules and rules.noPickup == true and self.mode == "pickup" and not exceptedAt(who, square, "noPickup") then
            halo(self.character, getText("UI_ZRZ_ProtectionSayNoPickup"))
            return false
        elseif rules and rules.noScrap == true and self.mode == "scrap" and not exceptedAt(who, square, "noScrap") then
            halo(self.character, getText("UI_ZRZ_ProtectionSayNoScrap"))
            return false
        end
        return oldMoveablesIsValid(self)
    end
end

if ISDestroyStuffAction and ISDestroyStuffAction.isValid then
    local oldDestroyStuffIsValid = ISDestroyStuffAction.isValid
    function ISDestroyStuffAction:isValid()
        local _, rules = effectiveProtectionForPlayer(self.character)
        local here = self.character and self.character.getSquare and self.character:getSquare() or nil
        if rules and rules.noDestruction == true and not exceptedAt(self.character, here, "noDestruction") then
            halo(self.character, getText("UI_ZRZ_ProtectionSayNoDestruction"))
            return false
        end
        return oldDestroyStuffIsValid(self)
    end
end

if ISDestroyCursor and ISDestroyCursor.isValid then
    local oldDestroyCursorIsValid = ISDestroyCursor.isValid
    function ISDestroyCursor:isValid(square)
        if not square then return false end
        if protectionBlocked(square, "noDestruction") and not exceptedAt(self.character, square, "noDestruction") then
            halo(self.character, getText("UI_ZRZ_ProtectionSayNoDestruction"))
            return false
        end
        return oldDestroyCursorIsValid(self, square)
    end
end

if ISWorldObjectContextMenu and ISWorldObjectContextMenu.onTakeSafeHouse then
    local oldTakeSafeHouse = ISWorldObjectContextMenu.onTakeSafeHouse
    ISWorldObjectContextMenu.onTakeSafeHouse = function(worldobjects, square, player)
        local playerObj = getSpecificPlayer(player)
        if protectionBlocked(square, "noSafehouse") then
            halo(playerObj, getText("UI_ZRZ_ProtectionSayNoSafehouse"))
            return false
        end
        return oldTakeSafeHouse(worldobjects, square, player)
    end
end

local function checkFire(fire)
    local square = fire and fire.getSquare and fire:getSquare() or nil
    if not square then return end
    local _, rules = protectionAtSquare(square)
    local extinguish = rules and (rules.noFireStart == true or rules.noFireSpread == true)
    if extinguish then
        local fireSpread = getSandboxOptions():getOptionByName("FireSpread"):getValue()
        getSandboxOptions():set("FireSpread", false)
        for i = 1, square:getMovingObjects():size() do
            local chr = square:getMovingObjects():get(i - 1)
            if instanceof(chr, "IsoGameCharacter") and chr:isOnFire() then
                if not isServer() then
                    if chr.sendStopBurning then chr:sendStopBurning() end
                    chr:StopBurning()
                else
                    stopFire(chr)
                end
            end
        end
        if not isServer() then
            if square.transmitStopFire then square:transmitStopFire() end
            square:stopFire()
        else
            stopFire(square)
        end
        getSandboxOptions():set("FireSpread", fireSpread)
    end
end

if Events and Events.OnNewFire then
    Events.OnNewFire.Add(checkFire)
end

local function installReadItemHook()
    if ZRZ._protectionReadItemHookInstalled then return end
    if not ISInventoryPaneContextMenu or not ISInventoryPaneContextMenu.readItem then return end
    ZRZ._protectionReadItemHookInstalled = true

    local oldReadItem = ISInventoryPaneContextMenu.readItem
    ISInventoryPaneContextMenu.readItem = function(item, player)
        markLiteratureReadTransfer(getSpecificPlayer(player), item)
        return oldReadItem(item, player)
    end
end

local function installInventoryTransferHook()
    if ZRZ._protectionTransferHookInstalled then return end
    if not ISInventoryTransferAction or not ISInventoryTransferAction.isValid then return end
    ZRZ._protectionTransferHookInstalled = true

    local oldInventoryTransferIsValid = ISInventoryTransferAction.isValid
    function ISInventoryTransferAction:isValid()
        if allowLiteratureReadTransfer(self) then
            local valid = oldInventoryTransferIsValid(self)
            if not valid then clearLiteratureReadTransfer(self) end
            return valid
        end
        if blockLiteratureRemoval(self.character, self.item, self.srcContainer) then
            return false
        end
        return oldInventoryTransferIsValid(self)
    end

    if ISInventoryTransferAction.perform then
        local oldInventoryTransferPerform = ISInventoryTransferAction.perform
        function ISInventoryTransferAction:perform()
            local result = oldInventoryTransferPerform(self)
            clearLiteratureReadTransfer(self)
            return result
        end
    end

    if ISInventoryTransferAction.stop then
        local oldInventoryTransferStop = ISInventoryTransferAction.stop
        function ISInventoryTransferAction:stop()
            local result = oldInventoryTransferStop(self)
            clearLiteratureReadTransfer(self)
            return result
        end
    end
end

local function installReadBookHook()
    if ZRZ._protectionReadBookHookInstalled then return end
    if not ISReadABook then return end
    ZRZ._protectionReadBookHookInstalled = true

    if ISReadABook.stop then
        local oldReadBookStop = ISReadABook.stop
        function ISReadABook:stop()
            local result = oldReadBookStop(self)
            queueLiteratureReturn(self.character, self.item)
            return result
        end
    end

    if ISReadABook.perform then
        local oldReadBookPerform = ISReadABook.perform
        function ISReadABook:perform()
            local result = oldReadBookPerform(self)
            queueLiteratureReturn(self.character, self.item)
            return result
        end
    end
end

installReadItemHook()
installInventoryTransferHook()
installReadBookHook()

if Events and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        installReadItemHook()
        installInventoryTransferHook()
        installReadBookHook()
    end)
end
