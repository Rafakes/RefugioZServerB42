if isServer() and not isClient() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._outpostClientLoaded then return end
ZRZ._outpostClientLoaded = true

local MODULE = ZRZ.OUTPOSTS_MODULE
local function emptySnapshot()
    return {
        stateRevision = 0,
        enabled = false,
        definitions = {},
        outposts = {},
        summaryDefinitions = {},
        summaryOutposts = {},
        typeProfiles = {},
        lootProfiles = {},
        shopProfiles = {},
        playerFactionId = nil,
        playerFactionState = nil,
        audit = nil,
        adminDataIncluded = false,
        snapshotGeneration = 0,
        detailLoaded = {},
    }
end

local snapshot = emptySnapshot()
local mapSnapshot = { mapRevision = 0, enabled = false, definitions = {}, outposts = {} }
local synchronized = false
local retryCount = 0
local retryAt = 0
local RETRY_MS = 5000
local RETRY_LIMIT = 6
local customCommandHandlers = {}
local activeDetailIds = {}
local mapRequestAt = 0
local MAP_REQUEST_COOLDOWN_MS = 10000

local function retryDelay(attempt)
    local exponent = math.min(math.max(tonumber(attempt) or 0, 0), 2)
    local jitter = ZombRand and ZombRand(1500) or 0
    return (RETRY_MS * (2 ^ exponent)) + jitter
end

local function localizedServerMessage(args, fallback)
    local key = args and args.messageKey or nil
    if not key and args and args.code then key = "UI_ZRZ_Server_" .. tostring(args.code) end
    if key and getText then
        local params = type(args.messageArgs) == "table" and args.messageArgs or {}
        local translated = getText(key, unpack(params))
        if translated and translated ~= key then return translated end
    end
    return tostring(args and (args.message or args.code) or fallback)
end

local function sendRequest(command, args)
    args = args or {}
    if sendClientCommand then
        sendClientCommand(MODULE, command, args)
    elseif isServer() then
        triggerEvent("OnClientCommand", MODULE, command, getPlayer(), args)
    end
end

local function requestSnapshot()
    sendRequest("requestSnapshot", {})
end

local function requestMapSnapshot(force)
    local now = getTimestampMs and getTimestampMs() or 0
    if force ~= true and now - mapRequestAt < MAP_REQUEST_COOLDOWN_MS then return end
    mapRequestAt = now
    sendRequest("requestMapSnapshot", {})
end

local function mergeFields(target, incoming)
    target = type(target) == "table" and target or {}
    for key, value in pairs(type(incoming) == "table" and incoming or {}) do target[key] = value end
    return target
end

local function applyFactionPayload(args)
    if args.hasPlayerFaction == false then
        snapshot.playerFactionId = nil
        snapshot.playerFactionState = nil
    elseif args.hasPlayerFaction == true then
        snapshot.playerFactionId = args.playerFactionId
        snapshot.playerFactionState = type(args.playerFactionState) == "table" and args.playerFactionState or nil
    end
end

ZRZ.Outposts = ZRZ.Outposts or {}
ZRZ.Outposts.Client = ZRZ.Outposts.Client or {}
ZRZ.Outposts.Client.getSnapshot = function() return snapshot end
ZRZ.Outposts.Client.getMapSnapshot = function() return mapSnapshot end
ZRZ.Outposts.Client.clearMapSnapshot = function()
    mapSnapshot = { mapRevision = 0, enabled = snapshot.enabled, definitions = {}, outposts = {} }
end
ZRZ.Outposts.Client.sendRequest = sendRequest
ZRZ.Outposts.Client.markMapRendered = requestMapSnapshot
ZRZ.Outposts.Client.requestMapResync = function() requestMapSnapshot(true) end
ZRZ.Outposts.Client.requestOutpostDetail = function(outpostId)
    local id = tostring(outpostId or "")
    if id == "" then return end
    activeDetailIds[id] = true
    sendRequest("requestOutpostDetail", { outpostId = id })
end
ZRZ.Outposts.Client.releaseOutpostDetail = function(outpostId)
    local id = tostring(outpostId or "")
    if id == "" then return end
    activeDetailIds[id] = nil
    sendRequest("closeOutpostDetail", { outpostId = id })
    if snapshot.adminDataIncluded == true then return end
    snapshot.detailLoaded[id] = nil
    if snapshot.localOutpostId == id and snapshot.localDefinition then
        snapshot.definitions[id] = snapshot.localDefinition
        snapshot.outposts[id] = snapshot.localRuntime
    elseif snapshot.summaryDefinitions[id] then
        snapshot.definitions[id] = snapshot.summaryDefinitions[id]
        snapshot.outposts[id] = snapshot.summaryOutposts[id]
    else
        snapshot.definitions[id] = nil
        snapshot.outposts[id] = nil
    end
    snapshot.snapshotGeneration = (tonumber(snapshot.snapshotGeneration) or 0) + 1
end
ZRZ.Outposts.Client.registerServerHandler = function(command, callback)
    if type(command) ~= "string" or type(callback) ~= "function" then return end
    customCommandHandlers[command] = callback
end

local function halo(text, r, g, b)
    local player = getPlayer()
    if player and player.setHaloNote then
        pcall(function() player:setHaloNote(tostring(text), r or 255, g or 255, b or 255, 350) end)
    end
end

ZRZ.Outposts.Client.showHalo = halo

-- Low-integrity warnings and automatic-maintenance notices from the server.
-- The warning only reaches members who carry the alert item (a beeper) when
-- the sandbox names one; the maintenance notice always shows.
local ALERT_SOUND_MS = 3500
local alertSound = nil

local function stopAlertSound()
    if alertSound == nil then return end
    if getTimestampMs() < alertSound.stopAt then return end
    pcall(function() alertSound.emitter:stopSoundByName(alertSound.name) end)
    alertSound = nil
    Events.OnTick.Remove(stopAlertSound)
end

local function playAlertSound(name)
    local player = getPlayer()
    local emitter = player and player:getEmitter()
    if not emitter or name == "" then return end
    local ok = pcall(function() emitter:playSound(name) end)
    if not ok then return end
    if alertSound == nil then Events.OnTick.Add(stopAlertSound) end
    alertSound = { emitter = emitter, name = name, stopAt = getTimestampMs() + ALERT_SOUND_MS }
end

local function carriesItem(itemType)
    if itemType == "" then return true end
    local player = getPlayer()
    local inventory = player and player:getInventory()
    if not inventory then return false end
    local ok, found = pcall(function() return inventory:containsTypeRecurse(itemType) end)
    return ok and found == true
end

local function onOutpostAlert(args)
    local kind = tostring(args.kind or "")
    local name = tostring(args.name or args.outpostId or "?")
    local percent = tostring(math.floor(tonumber(args.percent) or 0)) .. "%"
    if kind == "autoOk" then
        local outCoin = math.floor(tonumber(args.spent) or 0)
        local money = math.floor(tonumber(args.spentMoney) or 0)
        if money > 0 and outCoin > 0 then
            halo(getText("UI_ZRZ_Alert_AutoOkBoth", name, tostring(money), tostring(outCoin), percent), 120, 255, 140)
        elseif money > 0 then
            halo(getText("UI_ZRZ_Alert_AutoOkTreasury", name, tostring(money), percent), 120, 255, 140)
        else
            halo(getText("UI_ZRZ_Alert_AutoOk", name, tostring(outCoin), percent), 120, 255, 140)
        end
        return
    end
    if not carriesItem(tostring(args.itemType or "")) then return end
    local key = kind == "noRuby" and "UI_ZRZ_Alert_NoRuby" or "UI_ZRZ_Alert_Low"
    halo(getText(key, name, percent), 255, 90, 90)
    playAlertSound(tostring(args.sound or ""))
end

local function showOutpostEnterMessage(runtime)
    if runtime and runtime.status == "owned" and runtime.ownerFactionNameCached then
        halo(getText("UI_ZRZ_OutpostEnteredOwned", tostring(runtime.ownerFactionNameCached)), 120, 255, 140)
    else
        halo(getText("UI_ZRZ_OutpostEnteredFree"), 220, 220, 120)
    end
end

local function onServerCommand(module, command, args)
    if module ~= MODULE then return end
    args = args or {}
    if command == "outpostMapSnapshot" then
        mapSnapshot = {
            mapRevision = tonumber(args.mapRevision) or 0,
            enabled = args.enabled ~= false,
            definitions = type(args.definitions) == "table" and args.definitions or {},
            outposts = type(args.outposts) == "table" and args.outposts or {},
        }
    elseif command == "outpostMapPatch" then
        local incomingRevision = tonumber(args.mapRevision)
        local currentRevision = tonumber(mapSnapshot.mapRevision) or 0
        if not incomingRevision or incomingRevision <= currentRevision then return end
        if incomingRevision ~= currentRevision + 1 then
            requestMapSnapshot(true)
            return
        end
        mapSnapshot.mapRevision = incomingRevision
        mapSnapshot.enabled = args.enabled ~= false
        for id, definition in pairs(type(args.definitions) == "table" and args.definitions or {}) do
            mapSnapshot.definitions[id] = definition
        end
        for id, runtime in pairs(type(args.outposts) == "table" and args.outposts or {}) do
            mapSnapshot.outposts[id] = runtime
        end
        for _, id in ipairs(type(args.deleted) == "table" and args.deleted or {}) do
            mapSnapshot.definitions[id] = nil
            mapSnapshot.outposts[id] = nil
        end
    elseif command == "outpostLocalContext" then
        local id = tostring(args.outpostId or "")
        if id == "" or type(args.definition) ~= "table" or type(args.runtime) ~= "table" then return end
        local previousId = snapshot.localOutpostId
        if previousId and previousId ~= id and snapshot.adminDataIncluded ~= true
            and not snapshot.detailLoaded[previousId] and not snapshot.summaryDefinitions[previousId]
        then
            snapshot.definitions[previousId] = nil
            snapshot.outposts[previousId] = nil
        end
        if previousId ~= id then showOutpostEnterMessage(args.runtime) end
        snapshot.localOutpostId = id
        snapshot.localDefinition = args.definition
        snapshot.localRuntime = args.runtime
        if not snapshot.detailLoaded[id] then
            snapshot.definitions[id] = args.definition
            snapshot.outposts[id] = args.runtime
        end
        snapshot.enabled = args.enabled ~= false
        snapshot.stateRevision = math.max(tonumber(snapshot.stateRevision) or 0, tonumber(args.stateRevision) or 0)
        snapshot.snapshotGeneration = (tonumber(snapshot.snapshotGeneration) or 0) + 1
        applyFactionPayload(args)
    elseif command == "outpostLocalClear" then
        local id = snapshot.localOutpostId
        snapshot.localOutpostId = nil
        snapshot.localDefinition = nil
        snapshot.localRuntime = nil
        if id and snapshot.adminDataIncluded ~= true and not snapshot.detailLoaded[id] and not snapshot.summaryDefinitions[id] then
            snapshot.definitions[id] = nil
            snapshot.outposts[id] = nil
        end
        snapshot.snapshotGeneration = (tonumber(snapshot.snapshotGeneration) or 0) + 1
    elseif command == "snapshot" then
        local previousGeneration = tonumber(snapshot.snapshotGeneration) or 0
        local incomingDefinitions = type(args.definitions) == "table" and args.definitions or {}
        local incomingOutposts = type(args.outposts) == "table" and args.outposts or {}
        local detailLoaded = snapshot.detailLoaded or {}
        if args.adminDataIncluded == true then
            snapshot.adminDataIncluded = true
            snapshot.definitions = incomingDefinitions
            snapshot.outposts = incomingOutposts
            detailLoaded = {}
            for id in pairs(incomingOutposts) do detailLoaded[id] = true end
            snapshot.typeProfiles = type(args.typeProfiles) == "table" and args.typeProfiles or {}
            snapshot.lootProfiles = type(args.lootProfiles) == "table" and args.lootProfiles or {}
            snapshot.shopProfiles = type(args.shopProfiles) == "table" and args.shopProfiles or {}
            snapshot.audit = type(args.audit) == "table" and args.audit or nil
        else
            snapshot.summaryDefinitions = incomingDefinitions
            snapshot.summaryOutposts = incomingOutposts
            local definitions = {}
            local outposts = {}
            for id in pairs(detailLoaded) do
                if snapshot.definitions and snapshot.definitions[id] then definitions[id] = snapshot.definitions[id] end
                if snapshot.outposts and snapshot.outposts[id] then outposts[id] = snapshot.outposts[id] end
            end
            if snapshot.localOutpostId then
                definitions[snapshot.localOutpostId] = snapshot.localDefinition
                outposts[snapshot.localOutpostId] = snapshot.localRuntime
            end
            for id, definition in pairs(incomingDefinitions) do
                definitions[id] = detailLoaded[id] and mergeFields(snapshot.definitions and snapshot.definitions[id], definition) or definition
            end
            for id, runtime in pairs(incomingOutposts) do
                outposts[id] = detailLoaded[id] and mergeFields(snapshot.outposts and snapshot.outposts[id], runtime) or runtime
            end
            snapshot.definitions = definitions
            snapshot.outposts = outposts
        end
        snapshot.schemaVersion = args.schemaVersion
        snapshot.stateRevision = args.stateRevision or 0
        snapshot.enabled = args.enabled ~= false
        snapshot.detailLoaded = detailLoaded
        snapshot.snapshotGeneration = previousGeneration + 1
        applyFactionPayload(args)
        synchronized = true
    elseif command == "outpostDetail" then
        local id = tostring(args.outpostId or "")
        if id ~= "" and activeDetailIds[id] == true
            and type(args.definition) == "table" and type(args.runtime) == "table"
        then
            snapshot.definitions[id] = args.definition
            snapshot.outposts[id] = args.runtime
            snapshot.detailLoaded = snapshot.detailLoaded or {}
            snapshot.detailLoaded[id] = true
            for profileId, profile in pairs(type(args.shopProfiles) == "table" and args.shopProfiles or {}) do
                snapshot.shopProfiles[profileId] = profile
            end
            snapshot.stateRevision = math.max(tonumber(snapshot.stateRevision) or 0, tonumber(args.stateRevision) or 0)
            snapshot.snapshotGeneration = (tonumber(snapshot.snapshotGeneration) or 0) + 1
            applyFactionPayload(args)
        end
    elseif command == "playerOverview" then
        if snapshot.adminDataIncluded ~= true then
            for id in pairs(snapshot.summaryDefinitions or {}) do
                if id ~= snapshot.localOutpostId and not snapshot.detailLoaded[id] then
                    snapshot.definitions[id] = nil
                    snapshot.outposts[id] = nil
                end
            end
        end
        snapshot.summaryDefinitions = {}
        snapshot.summaryOutposts = {}
        for id, definition in pairs(type(args.definitions) == "table" and args.definitions or {}) do
            snapshot.summaryDefinitions[id] = definition
            snapshot.definitions[id] = mergeFields(snapshot.definitions[id], definition)
        end
        for id, runtime in pairs(type(args.outposts) == "table" and args.outposts or {}) do
            snapshot.summaryOutposts[id] = runtime
            snapshot.outposts[id] = mergeFields(snapshot.outposts[id], runtime)
        end
        snapshot.factionSummary = type(args.factionSummary) == "table" and args.factionSummary or {}
        snapshot.overviewAtMs = getTimestampMs and getTimestampMs() or 0
        snapshot.stateRevision = math.max(tonumber(snapshot.stateRevision) or 0, tonumber(args.stateRevision) or 0)
        snapshot.snapshotGeneration = (tonumber(snapshot.snapshotGeneration) or 0) + 1
        applyFactionPayload(args)
        local listener = ZRZ.Outposts.Client.onPlayerOverview
        if type(listener) == "function" then pcall(listener, snapshot) end
    elseif command == "factionRubyUpdate" then
        if args.hasPlayerFaction == false then
            snapshot.playerFactionId = nil
            snapshot.playerFactionState = nil
        else
            snapshot.playerFactionId = args.factionId
            snapshot.playerFactionState = type(args.factionState) == "table" and args.factionState or nil
        end
    elseif command == "rejected" then
        halo("[Outposts] " .. localizedServerMessage(args, "Rejected"), 255, 90, 90)
    elseif command == "info" then
        halo("[Outposts] " .. localizedServerMessage(args, "OK"), 120, 255, 140)
    elseif command == "outpostAlert" then
        onOutpostAlert(args)
    elseif command == "notReady" then
        synchronized = false
    elseif customCommandHandlers[command] then
        customCommandHandlers[command](args)
    end
end

local function retryTick()
    if synchronized or retryCount >= RETRY_LIMIT then
        Events.OnTick.Remove(retryTick)
        return
    end
    local now = getTimestampMs()
    if now < retryAt then return end
    retryCount = retryCount + 1
    retryAt = now + retryDelay(retryCount)
    requestSnapshot()
end

local function onGameStart()
    -- A reconnect in the same game process must not retain inventories,
    -- permissions or faction state from the previous connection.
    snapshot = emptySnapshot()
    mapSnapshot = { mapRevision = 0, enabled = false, definitions = {}, outposts = {} }
    activeDetailIds = {}
    synchronized = false
    retryCount = 0
    mapRequestAt = 0
    -- The initial snapshot request was just sent above; do not duplicate it on the
    -- very next OnTick. Map data is requested only while the map renders.
    retryAt = getTimestampMs() + retryDelay(0)
    requestSnapshot()
    Events.OnTick.Add(retryTick)
end

Events.OnGameStart.Add(onGameStart)
Events.OnServerCommand.Add(onServerCommand)

require "ZRZ_OutpostAdminPanel"
require "ZRZ_OutpostUI"
require "ZRZ_OutpostContextMenu"
require "ZRZ_OutpostFuelClient"
require "ZRZ_OutpostMap"
require "ZRZ_OutpostUserPanel"

