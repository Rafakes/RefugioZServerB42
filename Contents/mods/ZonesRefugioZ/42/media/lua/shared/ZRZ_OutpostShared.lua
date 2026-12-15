require "ZRZ_OutpostProfileDefaults"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostSharedLoaded then return end
ZRZ._outpostSharedLoaded = true

local function outpostTypeOrDefault(value)
    local normalized = string.lower(ZRZ.trim(value, 32))
    if ZRZ.arrayContains(ZRZ.OUTPOST_TYPES, normalized) then return normalized end
    return "fuel"
end

function ZRZ.defaultOutpostTypeProfiles()
    -- The server's own category profiles are the defaults; the generic ones
    -- below only cover a type the server never had.
    local bundled = ZRZ.BUNDLED_OUTPOST_TYPE_TEMPLATES or {}
    local profiles = {}
    for _, typeId in ipairs(ZRZ.OUTPOST_TYPES or {}) do
        profiles[typeId] = bundled[typeId] and ZRZ.deepCopy(bundled[typeId]) or {
            id = typeId,
            displayName = typeId,
            fuelPricingEnabled = typeId == "fuel",
            fuelPricePerLiter = typeId == "fuel" and 0 or nil,
            defaultInventoryLimit = 10,
            lootCycleHours = 12,
            baseItemsPerCycle = 1,
        }
    end
    return profiles
end

function ZRZ.outpostRootDefaults()
    return {
        schemaVersion = ZRZ.OUTPOSTS_SCHEMA_VERSION,
        stateRevision = 0,
        definitions = {},
        outposts = {},
        factionRuntime = {
            factions = {},
            records = {},
            aliasToStableId = {},
            nextStableId = 1,
            lastOnlineRubyTickWorldHour = 0,
        },
        typeProfiles = ZRZ.defaultOutpostTypeProfiles(),
        lootProfiles = {},
        shopProfiles = {},
        audit = {},
    }
end

function ZRZ.normalizeOutpostDefinition(input, existingId)
    if type(input) ~= "table" then return nil, "outpost_not_table" end
    local name = ZRZ.trim(input.name, 80)
    if name == "" then return nil, "name_required" end

    local requestedId = ZRZ.trim(input.id, 96)
    local definitionId = existingId
    if not definitionId or definitionId == "" then
        definitionId = requestedId ~= "" and requestedId or ("outpost_" .. tostring(getTimestampMs and getTimestampMs() or 0))
    end

    local areas = {}
    if type(input.areas) == "table" then
        for index, source in ipairs(input.areas) do
            if index > 64 then return nil, "too_many_areas" end
            local area, err = ZRZ.normalizeRect(source)
            if not area then return nil, err end
            areas[#areas + 1] = area
        end
    end
    if #areas == 0 then return nil, "area_required" end

    local center = type(input.center) == "table" and input.center or {}
    local centerX = math.floor(ZRZ.clamp(center.x, -10000000, 10000000, areas[1].x1))
    local centerY = math.floor(ZRZ.clamp(center.y, -10000000, 10000000, areas[1].y1))
    local centerZ = math.floor(ZRZ.clamp(center.z, -32, 32, areas[1].minZ or 0))

    return {
        schemaVersion = ZRZ.OUTPOSTS_SCHEMA_VERSION,
        id = definitionId,
        revision = math.floor(ZRZ.clamp(input.revision, 0, 2147483647, 0)),
        name = name,
        enabled = input.enabled ~= false,
        type = outpostTypeOrDefault(input.type),
        areas = areas,
        center = { x = centerX, y = centerY, z = centerZ },
        captureRadius = math.floor(ZRZ.clamp(input.captureRadius, 1, 1000, 25)),
        generatorRadius = math.floor(ZRZ.clamp(input.generatorRadius, 1, 1000, 20)),
        shopEnabled = input.shopEnabled ~= false,
        treasuryEnabled = input.treasuryEnabled ~= false,
        fuelPricingEnabled = input.fuelPricingEnabled == true,
        inventoryLimitOverride = input.inventoryLimitOverride and math.floor(ZRZ.clamp(input.inventoryLimitOverride, 1, 1000, 10)) or nil,
        lootProfileId = ZRZ.trim(input.lootProfileId, 64),
        shopProfileId = ZRZ.trim(input.shopProfileId, 64),
        typeProfileId = ZRZ.trim(input.typeProfileId, 64),
        lootConfigMode = input.lootConfigMode == "local" and "local" or "",
        ownership = {
            source = ZRZ.trim(input.ownership and input.ownership.source or "admin", 64),
            createdBy = ZRZ.trim(input.ownership and input.ownership.createdBy or "", 64),
        },
    }
end

function ZRZ.defaultOutpostRuntimeState(definition)
    local inventoryLimit = definition and definition.inventoryLimitOverride or nil
    inventoryLimit = inventoryLimit or 10
    return {
        id = definition and definition.id or nil,
        definitionRevision = definition and definition.revision or 0,
        status = "free",
        ownerFactionId = nil,
        ownerFactionNameCached = nil,
        founderUser = nil,
        treasurerUsers = {},
        level = 1,
        rubySpent = 0,
        treasuryBalance = 0,
        degradationMax = 72.0,
        degradationCurrent = 72.0,
        lastRealTimestamp = 0,
        lastWorldAgeHours = 0,
        lastSeenGeneratorState = "missing",
        lastPenaltyMode = "base",
        generator = {
            linked = false,
            x = nil,
            y = nil,
            z = nil,
            objectId = nil,
            state = "missing",
            desiredActive = true,
        },
        inventory = {
            maxItems = inventoryLimit,
            totalItems = 0,
            items = {},
        },
        shop = {
            enabled = definition and definition.shopEnabled ~= false or true,
            allowPlayerPricing = false,
            customPrices = {},
            listings = {},
        },
        loot = {
            cycleHours = 12,
            lastGenerationWorldHour = 0,
        },
        -- What the members handed in for the keeper to run the generator:
        -- petrol in litres and electronics scrap (ZRZ_OutpostDepot.lua).
        depot = {
            fuel = 0,
            parts = 0,
        },
        contest = {
            open = false,
            bids = {},
            nextOrder = 1,
            winnerFactionId = nil,
            winnerRuby = 0,
            winnerAt = 0,
        },
    }
end

function ZRZ.normalizeOutpostRuntimeState(definition, stored)
    local state = ZRZ.deepCopy(ZRZ.defaultOutpostRuntimeState(definition))
    stored = type(stored) == "table" and stored or {}
    for key, value in pairs(stored) do
        if type(value) ~= "table" or type(state[key]) ~= "table" then
            state[key] = ZRZ.deepCopy(value)
        else
            for nestedKey, nestedValue in pairs(value) do
                state[key][nestedKey] = ZRZ.deepCopy(nestedValue)
            end
        end
    end
    state.id = definition and definition.id or state.id
    state.definitionRevision = definition and definition.revision or state.definitionRevision or 0
    if type(state.contest) ~= "table" then
        state.contest = ZRZ.deepCopy(ZRZ.defaultOutpostRuntimeState(definition).contest)
    elseif type(state.contest.bids) ~= "table" then
        state.contest.bids = {}
    end
    if state.inventory and definition and definition.inventoryLimitOverride then
        state.inventory.maxItems = ZRZ.outpostInventoryLimit(definition, state.level)
    end
    if type(state.generator) ~= "table" then
        state.generator = ZRZ.deepCopy(ZRZ.defaultOutpostRuntimeState(definition).generator)
    end
    -- Existing linked generators predate this flag and were required to be
    -- active when claimed, so migrating them to active preserves old behavior.
    state.generator.desiredActive = state.generator.desiredActive ~= false
    state.cleanup = nil
    state.audit = nil
    return state
end

function ZRZ.getOutpostSandboxOptions()
    local enabled = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "Enabled")
    local allowMultiple = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "AllowMultipleOutpostsPerFaction")
    local maxOutposts = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "MaxOutpostsPerFaction")
    local inventoryLimit = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "DefaultInventoryLimit")
    local rubyPerHour = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "RubyPerOnlineMemberPerGameHour")
    local maintenanceCost = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "MaintenanceRubyCost")
    local maintenanceRestore = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "MaintenanceRestorePercent")
    local baseDecayHours = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "BaseRealDecayHours")
    local baseDecayPerHour = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "BaseDecayPerRealHour")
    local extraDecayPerHour = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "ExtraDecayPerRealHour")
    local noGeneratorMultiplier = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NoGeneratorDecayMultiplier")
    local contestThresholdPercent = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "ContestThresholdPercent")
    local levelUpgradeCost = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "LevelUpgradeRubyCost")
    local maxOutpostLevel = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "MaxOutpostLevel")
    local lootCycleHours = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "LootGenerationCycleGameHours")
    local fuelPricePerLiter = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "FuelPricePerLiter")
    local serverTickInterval = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "ServerTickInterval")
    local enableAudit = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "EnableAudit")
    local enableDebugAudit = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "EnableDebugAudit")
    local inventoryPerLevel = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "InventoryPerLevel")
    local autoMaintainThreshold = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "AutoMaintainThresholdPercent")
    local lowAlertPercent = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "LowIntegrityAlertPercent")
    local lowAlertItem = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "LowIntegrityAlertItem")
    local lowAlertSound = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "LowIntegrityAlertSound")
    local treasuryCovers = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "TreasuryCoversMaintenance")
    local treasuryPerRuby = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "TreasuryMoneyPerOutCoin")
    local maxMemberDiscount = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "MaxMemberDiscountPercent")
    local maxOutsiderSurcharge = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "MaxOutsiderSurchargePercent")
    return {
        enabled = enabled ~= false and enabled ~= 0 and enabled ~= "false",
        allowMultipleOutpostsPerFaction = allowMultiple == true or allowMultiple == 1 or allowMultiple == "true",
        -- Ceiling used only when several outposts are allowed; 0 means no cap.
        maxOutpostsPerFaction = math.floor(ZRZ.clamp(maxOutposts, 0, 50, 0)),
        defaultInventoryLimit = math.floor(ZRZ.clamp(inventoryLimit, 1, 1000, 10)),
        rubyPerOnlineMemberPerGameHour = tonumber(ZRZ.clamp(rubyPerHour, 0, 100000, 0)) or 0,
        maintenanceRubyCost = math.floor(ZRZ.clamp(maintenanceCost, 0, 1000000, 100)),
        maintenanceRestorePercent = tonumber(ZRZ.clamp(maintenanceRestore, 1, 100, 10)) or 10,
        baseRealDecayHours = tonumber(ZRZ.clamp(baseDecayHours, 1, 8760, 72)) or 72,
        baseDecayPerRealHour = tonumber(ZRZ.clamp(baseDecayPerHour, 0.01, 100, 1.0)) or 1.0,
        extraDecayPerRealHour = tonumber(ZRZ.clamp(extraDecayPerHour, 0, 100, 0.25)) or 0.25,
        noGeneratorDecayMultiplier = tonumber(ZRZ.clamp(noGeneratorMultiplier, 1, 100, 3.0)) or 3.0,
        contestThresholdPercent = tonumber(ZRZ.clamp(contestThresholdPercent, 1, 100, 20)) or 20,
        levelUpgradeRubyCost = math.floor(ZRZ.clamp(levelUpgradeCost, 0, 1000000, 500)),
        maxOutpostLevel = math.floor(ZRZ.clamp(maxOutpostLevel, 1, 20, 5)),
        lootGenerationCycleGameHours = tonumber(ZRZ.clamp(lootCycleHours, 1, 8760, 12)) or 12,
        fuelPricePerLiter = tonumber(ZRZ.clamp(fuelPricePerLiter, 0, 1000000, 0)) or 0,
        serverTickInterval = math.floor(ZRZ.clamp(serverTickInterval, 60, 3600, 300)),
        enableAudit = enableAudit ~= false and enableAudit ~= 0 and enableAudit ~= "false",
        enableDebugAudit = enableDebugAudit == true or enableDebugAudit == 1 or enableDebugAudit == "true",
        inventoryPerLevel = math.floor(ZRZ.clamp(inventoryPerLevel, 0, 1000, 5)),
        autoMaintainThresholdPercent = tonumber(ZRZ.clamp(autoMaintainThreshold, 1, 100, 30)) or 30,
        lowIntegrityAlertPercent = tonumber(ZRZ.clamp(lowAlertPercent, 1, 100, 20)) or 20,
        -- Empty means "no item needed" / "no sound", not "use the default".
        lowIntegrityAlertItem = ZRZ.trim(lowAlertItem == nil and "Base.Pager" or lowAlertItem, 128),
        lowIntegrityAlertSound = ZRZ.trim(lowAlertSound == nil and "PocketWatchRinging" or lowAlertSound, 64),
        -- Treasury: shop revenue pays the automatic maintenance before the
        -- faction's OutCoin does, at this many dollars per OutCoin of cost.
        treasuryCoversMaintenance = treasuryCovers ~= false and treasuryCovers ~= 0 and treasuryCovers ~= "false",
        treasuryMoneyPerOutCoin = math.floor(ZRZ.clamp(treasuryPerRuby, 1, 1000000, 10)),
        -- Ceilings of the owner's pricing policy; 0 switches that side off.
        maxMemberDiscountPercent = math.floor(ZRZ.clamp(maxMemberDiscount, 0, 90, 50)),
        maxOutsiderSurchargePercent = math.floor(ZRZ.clamp(maxOutsiderSurcharge, 0, 500, 100)),
    }
end

-- How many outposts one faction may own at the same time: one unless the
-- sandbox allows several, and then MaxOutpostsPerFaction.  Returns 0 for
-- "no cap", so callers must test for it before comparing.
function ZRZ.outpostsAllowedPerFaction(opts)
    opts = opts or ZRZ.getOutpostSandboxOptions()
    if not opts.allowMultipleOutpostsPerFaction then return 1 end
    return math.max(0, math.floor(tonumber(opts.maxOutpostsPerFaction) or 0))
end

-- Fallback wording of the "faction is at its outpost cap" rejection; clients
-- prefer the translated UI_ZRZ_Server_outpost_limit_reached, with the cap as %1.
function ZRZ.outpostLimitText(cap)
    cap = math.max(1, math.floor(tonumber(cap) or 1))
    if cap <= 1 then return "A faccao ja possui um posto avancado" end
    return "A faccao ja atingiu o limite de " .. cap .. " postos avancados"
end

-- Price policy of an outpost's shop, clamped to the sandbox ceilings.  The
-- owner stores plain percentages in runtime.shop; the server and the client
-- both read them through here so the price on screen is the price charged.
function ZRZ.outpostShopRates(shop, opts)
    opts = opts or ZRZ.getOutpostSandboxOptions()
    local discount = math.floor(tonumber(shop and shop.memberDiscountPercent) or 0)
    local surcharge = math.floor(tonumber(shop and shop.outsiderSurchargePercent) or 0)
    discount = math.max(0, math.min(opts.maxMemberDiscountPercent or 0, discount))
    surcharge = math.max(0, math.min(opts.maxOutsiderSurchargePercent or 0, surcharge))
    return discount, surcharge
end

-- What one unit costs this buyer: members of the owning faction get the
-- discount, everyone else pays the surcharge.
function ZRZ.outpostEffectiveUnitPrice(unitPrice, shop, isMember, opts)
    local base = math.max(0, math.floor(tonumber(unitPrice) or 0))
    if base <= 0 then return 0 end
    local discount, surcharge = ZRZ.outpostShopRates(shop, opts)
    local percent = isMember and (100 - discount) or (100 + surcharge)
    -- A discount never makes a priced item free.
    return math.max(1, math.floor(base * percent / 100 + 0.5))
end

-- Storage an outpost has at a given level: the base limit (the outpost's own
-- override, else the sandbox default) plus the per-level bonus.
function ZRZ.outpostInventoryLimit(definition, level, opts)
    opts = opts or ZRZ.getOutpostSandboxOptions()
    local base = definition and definition.inventoryLimitOverride or opts.defaultInventoryLimit
    local bonus = math.max(0, (math.floor(tonumber(level) or 1)) - 1) * (opts.inventoryPerLevel or 0)
    return math.max(1, math.floor(tonumber(base) or opts.defaultInventoryLimit) + bonus)
end

-- Degradation points burned per real hour.  A dead generator is the harshest
-- state an outpost can be in, so it multiplies the whole base rate; zombies
-- only add a flat surcharge on top.  Shared with the client so the management
-- panel counts down at the rate the server is really applying.
function ZRZ.outpostDecayRate(opts, generatorActive, hasZombies)
    opts = opts or ZRZ.getOutpostSandboxOptions()
    local rate = tonumber(opts.baseDecayPerRealHour) or 1.0
    if generatorActive ~= true then
        rate = rate * (tonumber(opts.noGeneratorDecayMultiplier) or 3.0)
    end
    if hasZombies == true then
        rate = rate + (tonumber(opts.extraDecayPerRealHour) or 0.25)
    end
    return math.max(0.01, rate)
end

function ZRZ.outpostsSandboxEnabled()
    local opts = ZRZ.getOutpostSandboxOptions()
    return ZRZ.sandboxEnabled() and opts.enabled ~= false
end

function ZRZ.findOutpostDefinitionAt(definitions, x, y, z)
    local matches = {}
    for _, definition in pairs(definitions or {}) do
        if definition.enabled ~= false and ZRZ.zoneContains(definition, x, y, z) then
            matches[#matches + 1] = definition
        end
    end
    table.sort(matches, function(a, b)
        local aa = ZRZ.zoneArea(a)
        local ba = ZRZ.zoneArea(b)
        if aa ~= ba then return aa < ba end
        return tostring(a.id) < tostring(b.id)
    end)
    return matches[1]
end
