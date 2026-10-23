if isServer() and not isClient() then return end

require "ISUI/ISModalDialog"
require "ISUI/ISWorldObjectContextMenu"
require "TimedActions/ISPathFindAction"
require "TimedActions/ISTakeFuel"
require "Vehicles/ISUI/ISVehicleMenu"
require "Vehicles/ISUI/ISVehiclePartMenu"
require "Vehicles/TimedActions/ISRefuelFromGasPump"
pcall(require, "SurvivorShopFuelEconomyShared")

local ZRZ = ZonesRefugioZ
if ZRZ._outpostFuelClientLoaded then return end
ZRZ._outpostFuelClientLoaded = true

local C = ZRZ.Outposts and ZRZ.Outposts.Client or nil
if not C then return end

local pendingFuelRequests = {}
local PENDING_REQUEST_TTL_MS = 30000

local function roundFuelMoney(value)
    local amount = tonumber(value) or 0
    if amount <= 0 then return 0 end
    return math.floor((amount * 100) + 0.5) / 100
end

local function roundFuelPrice(value)
    return roundFuelMoney(value)
end

-- B42.19 Java formatting rejects legacy PZ placeholders such as %1.
-- Expand localized fuel strings in Lua to remain compatible with getText
-- wrappers installed by other mods.
local function fuelText(key, ...)
    local ok, template = pcall(getText, tostring(key or ""))
    if not ok or type(template) ~= "string" then return tostring(key or "") end
    local count = select("#", ...)
    for index = count, 1, -1 do
        local replacement = tostring(select(index, ...) or "")
        template = template:gsub("%%" .. tostring(index), function() return replacement end)
    end
    return template
end

local function resolveTypeProfile(definition, snapshot)
    local typeProfiles = snapshot and snapshot.typeProfiles or {}
    if not definition then return nil end
    local requested = tostring(definition.typeProfileId or "")
    if requested ~= "" and typeProfiles[requested] then return typeProfiles[requested] end
    return typeProfiles[definition.type]
end

local function fuelPricingEnabled(definition, snapshot)
    if not definition then return false end
    if definition.fuelPricingEnabled == true then return true end
    local typeProfile = resolveTypeProfile(definition, snapshot)
    return typeProfile and typeProfile.fuelPricingEnabled == true or false
end

local function localOutpostFuelPrice(definition, snapshot)
    local resolvedPrice = tonumber(definition and definition.fuelPricePerLiter)
    if resolvedPrice and resolvedPrice > 0 then return roundFuelPrice(resolvedPrice) end
    local typeProfile = resolveTypeProfile(definition, snapshot) or {}
    local price = tonumber(typeProfile.fuelPricePerLiter)
    if price and price > 0 then return roundFuelPrice(price) end
    local options = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
    return roundFuelPrice(options.fuelPricePerLiter)
end

local function findFuelOutpostForVehicle(vehicle)
    if not vehicle or not C.getSnapshot then return nil, nil, nil end
    local snapshot = C.getSnapshot()
    if snapshot.enabled == false then return nil, nil, snapshot end
    local definition = ZRZ.findOutpostDefinitionAt(snapshot.definitions or {}, vehicle:getX(), vehicle:getY(), vehicle:getZ())
    if not definition or not fuelPricingEnabled(definition, snapshot) then return nil, nil, snapshot end
    local runtime = snapshot.outposts and snapshot.outposts[definition.id] or nil
    if not runtime or runtime.status ~= "owned" or not runtime.ownerFactionId then return nil, nil, snapshot end
    return definition, runtime, snapshot
end

local function resolvePumpOffer(vehicle, fuelStation)
    local pumpSquare = fuelStation and fuelStation:getSquare() or nil
    if not pumpSquare then return nil end
    local definition, runtime, snapshot
    if vehicle then
        definition, runtime, snapshot = findFuelOutpostForVehicle(vehicle)
    elseif C.getSnapshot then
        snapshot = C.getSnapshot()
        if snapshot.enabled ~= false then
            definition = ZRZ.findOutpostDefinitionAt(
                snapshot.definitions or {}, pumpSquare:getX(), pumpSquare:getY(), pumpSquare:getZ()
            )
            if definition and fuelPricingEnabled(definition, snapshot) then
                runtime = snapshot.outposts and snapshot.outposts[definition.id] or nil
                if not runtime or runtime.status ~= "owned" or not runtime.ownerFactionId then
                    definition, runtime = nil, nil
                end
            else
                definition = nil
            end
        end
    end
    if not definition or not runtime
        or not ZRZ.zoneContains(definition, pumpSquare:getX(), pumpSquare:getY(), pumpSquare:getZ())
    then
        return nil
    end
    local price = localOutpostFuelPrice(definition, snapshot)
    if price <= 0 then
        return nil
    end
    return {
        scope = vehicle and "outpost" or "outpost_container",
        outpostId = definition.id,
        label = definition.name or definition.id,
        price = price,
    }
end

ZRZ.Outposts.FuelBilling = ZRZ.Outposts.FuelBilling or {}
ZRZ.Outposts.FuelBilling.clientOwnsPump = function(vehicle, fuelStation)
    return resolvePumpOffer(vehicle, fuelStation) ~= nil
end

if SurvivorShop and SurvivorShop.FuelEconomy and SurvivorShop.FuelEconomy.registerPumpExemptionProvider then
    SurvivorShop.FuelEconomy.registerPumpExemptionProvider("ZonesRefugioZOutposts", function(vehicle, fuelStation, side)
        if side ~= nil and side ~= "client" then return false end
        return resolvePumpOffer(vehicle, fuelStation) ~= nil
    end)
end

local function estimatePumpLitres(part, fuelStation)
    local tankStart = tonumber(part and part:getContainerContentAmount()) or 0
    local tankFree = math.max(0, (tonumber(part and part:getContainerCapacity()) or 0) - tankStart)
    local pumpStart = tonumber(fuelStation and fuelStation:getPipedFuelAmount()) or 0
    return math.min(tankFree, math.max(0, pumpStart * (Vehicles.JerryCanLitres / 8)))
end

local function copyItems(source)
    local result = {}
    for _, item in ipairs(type(source) == "table" and source or {}) do result[#result + 1] = item end
    return result
end

local function estimatePumpContainerLitres(playerObj, fuelStation, items)
    local freeCapacity = 0
    for _, item in ipairs(items or {}) do
        local fluid = item and item.getFluidContainer and item:getFluidContainer() or nil
        freeCapacity = freeCapacity + math.max(0, tonumber(fluid and fluid:getFreeCapacity()) or 0)
    end
    return math.min(freeCapacity, math.max(0, tonumber(fuelStation and fuelStation:getPipedFuelAmount()) or 0))
end

local function requestKey(sourceKind, vehicleId, partId, requestId)
    if requestId and tostring(requestId) ~= "" then return tostring(requestId) end
    return tostring(sourceKind) .. ":" .. tostring(vehicleId) .. ":" .. tostring(partId)
end

local function prunePendingRequests()
    local now = getTimestampMs and getTimestampMs() or 0
    for key, request in pairs(pendingFuelRequests) do
        if now - (tonumber(request.createdAt) or 0) >= PENDING_REQUEST_TTL_MS then pendingFuelRequests[key] = nil end
    end
end

local function cancelFuelPurchase(request)
    if not request or not request.sessionId or not C.sendRequest then return end
    C.sendRequest("requestCancelFuelPurchase", { sessionId = request.sessionId })
end

local function queueApprovedPump(request)
    local fuelStation = ISVehiclePartMenu.getNearbyFuelPump(request.part:getVehicle())
    if not fuelStation then
        cancelFuelPurchase(request)
        return
    end
    if request.playerObj:getVehicle() then ISVehicleMenu.onExit(request.playerObj) end
    local action = ISPathFindAction:pathToVehicleArea(request.playerObj, request.part:getVehicle(), request.part:getArea())
    action:setOnFail(function(playerObj)
        cancelFuelPurchase(request)
        return ISVehiclePartMenu.onPumpGasolinePathFail(playerObj)
    end, request.playerObj)
    ISTimedActionQueue.add(action)
    local refuel = ISRefuelFromGasPump:new(request.playerObj, request.part, fuelStation)
    -- Set by the server after it caps the transaction to the actual Survivor
    -- Shop balance.  It is applied in start(), after vanilla has initialized
    -- tankTarget for this timed action.
    refuel.zrzApprovedLitres = tonumber(request.maxLitres) or 0
    ISTimedActionQueue.add(refuel)
end

local originalRefuelStart = ISRefuelFromGasPump.start
function ISRefuelFromGasPump:start(...)
    local approved = tonumber(self.zrzApprovedLitres) or 0
    if approved > 0 then
        local current = tonumber(self.part and self.part:getContainerContentAmount()) or tonumber(self.tankStart) or 0
        self.tankTarget = current + approved
    end
    return originalRefuelStart(self, ...)
end

local originalOnTakeFuelNew

local function queueApprovedPumpContainers(request)
    if originalOnTakeFuelNew then
        return originalOnTakeFuelNew(
            request.worldobjects,
            request.fuelStation,
            request.fuelContainerList,
            request.fuelContainer,
            request.playerNum
        )
    end
end

local function submitFuelRequest(payload)
    if not payload or not C.sendRequest then return end
    prunePendingRequests()
    payload.createdAt = getTimestampMs and getTimestampMs() or 0
    payload.requestId = payload.requestId or (tostring(payload.sourceKind) .. ":" .. tostring(payload.createdAt) .. ":" .. tostring(ZombRand and ZombRand(1000000) or 0))
    pendingFuelRequests[requestKey(payload.sourceKind, payload.vehicleId, payload.partId, payload.requestId)] = payload
    C.sendRequest("requestFuelPurchaseStart", {
        requestId = payload.requestId,
        sourceKind = payload.sourceKind,
        outpostId = payload.outpostId,
        vehicleId = payload.vehicleId,
        partId = payload.partId,
        pumpX = payload.pumpX,
        pumpY = payload.pumpY,
        pumpZ = payload.pumpZ,
        pumpObjectIndex = payload.pumpObjectIndex,
        itemIds = payload.itemIds,
        billingScope = payload.billingScope,
        quotedPrice = payload.quotedPrice,
    })
end

local function onFuelModalResponse(target, button, internal)
    local chosen = internal or (button and button.internal)
    if chosen ~= "YES" then return end
    local payload = target and target.zrzFuelPayload or nil
    if not payload and button and button.parent then payload = button.parent.zrzFuelPayload end
    submitFuelRequest(payload)
end

local function promptFuelPurchase(payload, offer, estimatedLitres)
    payload.billingScope = offer.scope
    payload.quotedPrice = offer.price
    local estimatedCost = roundFuelMoney(estimatedLitres * offer.price)
    local text = fuelText(
        "UI_ZRZ_FuelPurchasePrompt",
        tostring(offer.label), string.format("%.2f", estimatedLitres), string.format("%.2f", offer.price), string.format("%.2f", estimatedCost)
    )
    local modal = ISModalDialog:new(0, 0, 440, 200, text, true, nil, onFuelModalResponse)
    modal:initialise()
    modal:addToUIManager()
    modal.zrzFuelPayload = payload
    modal.target = modal
end


local function promptPumpContainers(worldobjects, fuelStation, fuelContainerList, fuelContainer, playerNum)
    local offer = resolvePumpOffer(nil, fuelStation)
    if not offer then return false end
    local playerObj = getSpecificPlayer(playerNum)
    local items = fuelContainer and { fuelContainer } or copyItems(fuelContainerList)
    local selected, itemIds = {}, {}
    for _, item in ipairs(items) do
        local fluid = item and item.getFluidContainer and item:getFluidContainer() or nil
        if fluid and (tonumber(fluid:getFreeCapacity()) or 0) > 0 then
            selected[#selected + 1] = item
            itemIds[#itemIds + 1] = item:getID()
        end
    end
    local estimated = estimatePumpContainerLitres(playerObj, fuelStation, selected)
    if estimated <= 0 or #selected == 0 then return false end
    local square = fuelStation and fuelStation:getSquare() or nil
    if not square then return false end
    promptFuelPurchase({
        sourceKind = "container",
        outpostId = offer.outpostId,
        playerObj = playerObj,
        worldobjects = worldobjects,
        fuelStation = fuelStation,
        fuelContainerList = fuelContainerList,
        fuelContainer = fuelContainer,
        playerNum = playerNum,
        itemIds = itemIds,
        pumpX = square:getX(), pumpY = square:getY(), pumpZ = square:getZ(),
        pumpObjectIndex = fuelStation.getObjectIndex and fuelStation:getObjectIndex() or nil,
    }, offer, estimated)
    return true
end

local originalOnPumpGasoline = ISVehiclePartMenu.onPumpGasoline
function ISVehiclePartMenu.onPumpGasoline(playerObj, part)
    if not playerObj or not part or not part.getVehicle then return originalOnPumpGasoline(playerObj, part) end
    local vehicle = part:getVehicle()
    local fuelStation = ISVehiclePartMenu.getNearbyFuelPump(vehicle)
    local offer = fuelStation and resolvePumpOffer(vehicle, fuelStation) or nil
    if not offer then return originalOnPumpGasoline(playerObj, part) end
    local estimatedLitres = estimatePumpLitres(part, fuelStation)
    if estimatedLitres <= 0 then return originalOnPumpGasoline(playerObj, part) end
    local square = fuelStation:getSquare()
    promptFuelPurchase({
        sourceKind = "pump",
        outpostId = offer.outpostId,
        vehicleId = vehicle:getId(),
        partId = part:getId(),
        playerObj = playerObj,
        part = part,
        pumpX = square:getX(),
        pumpY = square:getY(),
        pumpZ = square:getZ(),
        pumpObjectIndex = fuelStation.getObjectIndex and fuelStation:getObjectIndex() or nil,
    }, offer, estimatedLitres)
end

originalOnTakeFuelNew = ISWorldObjectContextMenu.onTakeFuelNew
ISWorldObjectContextMenu.onTakeFuelNew = function(worldobjects, fuelStation, fuelContainerList, fuelContainer, playerNum)
    if not promptPumpContainers(worldobjects, fuelStation, fuelContainerList, fuelContainer, playerNum) then
        return originalOnTakeFuelNew(worldobjects, fuelStation, fuelContainerList, fuelContainer, playerNum)
    end
end

local function annotatePumpContainerOptions(menu, fuelStation, price)
    if not menu or type(menu.options) ~= "table" then return end
    for _, option in ipairs(menu.options) do
        if option.param1 == ISWorldObjectContextMenu.onTakeFuelNew then
            local items = option.param5 and { option.param5 } or copyItems(option.param4)
            local playerObj = getSpecificPlayer(tonumber(option.param6) or 0)
            local litres = estimatePumpContainerLitres(playerObj, fuelStation, items)
            if litres > 0 then
                local cost = roundFuelMoney(litres * price)
                local tooltip = option.toolTip or ISWorldObjectContextMenu.addToolTip()
                tooltip.maxLineWidth = 512
                local maximumText = "<RGB:1,0,0> $" .. string.format("%.2f", cost) .. " <RGB:1,1,1>"
                local priceText = "<RGB:0,1,0> $" .. string.format("%.2f", price) .. " <RGB:1,1,1>"
                local estimate = fuelText(
                    "UI_ZRZ_FuelMenuEstimate",
                    maximumText, string.format("%.2f", litres), priceText
                )
                tooltip.description = tostring(tooltip.description or "")
                if tooltip.description ~= "" then tooltip.description = tooltip.description .. "\n" end
                tooltip.description = tooltip.description .. estimate
                option.toolTip = tooltip
            end
        end
        if option.subOption and menu.getSubMenu then
            annotatePumpContainerOptions(menu:getSubMenu(option.subOption), fuelStation, price)
        end
    end
end

local originalDoFillFuelMenu = ISWorldObjectContextMenu.doFillFuelMenu
ISWorldObjectContextMenu.doFillFuelMenu = function(source, playerNum, context)
    local result = originalDoFillFuelMenu(source, playerNum, context)
    local offer = resolvePumpOffer(nil, source)
    if offer then annotatePumpContainerOptions(context, source, offer.price) end
    return result
end

if C.registerServerHandler then
    C.registerServerHandler("fuelPumpApproved", function(args)
        local sourceKind = tostring(args and args.sourceKind or "pump")
        local key = requestKey(sourceKind, args and args.vehicleId, args and args.partId, args and args.requestId)
        local request = pendingFuelRequests[key]
        pendingFuelRequests[key] = nil
        if not request then return end
        request.sessionId = args and args.sessionId or nil
        request.maxLitres = tonumber(args and args.maxLitres) or request.maxLitres
        if sourceKind == "container" then queueApprovedPumpContainers(request) else queueApprovedPump(request) end
    end)
end
