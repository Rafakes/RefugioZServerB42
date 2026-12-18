NoCheat = NoCheat or {}

NoCheat.Net = {
    Module = "nocheat",
    ReportCommand = "report"
}

NoCheat.Log = {
    Root = "NoCheatLogs",
    AlertFile = "alerts",
    Categories = {
        alerts = true,
        insert = true,
        ether = true,
        cheat_menu = true,
        godmode = true,
        admin_power = true,
        skill_level = true,
        teleport = true,
        movement = true,
        inventory = true,
        stamina = true,
        item_spawn = true,
        vehicle_repair = true,
        identity = true,
        transfer = true,
        injection = true,
        system = true
    }
}

NoCheat.Const = {
    InsertKeyCode = 210,
    InsertCooldownSeconds = 10,
    InsertWindowSeconds = 300,
    InsertWarnCount = 3,
    InsertCorrelationSeconds = 600,
    MenuHotKeyCode = 59,
    MenuHotKeyCooldownSeconds = 10,
    MenuScanSeconds = 10,
    GlobalBaselineDelaySeconds = 180,
    GlobalDiffSeconds = 60,
    GlobalReportMax = 15,
    -- Mods leak globals all the time by forgetting "local", one or two at a
    -- time.  A menu injected at runtime declares a batch at once, so the count
    -- is what separates the two - measured on production: 60 leaks in 30
    -- minutes, never more than 2 at once.
    GlobalMinCluster = 3,
    GlobalAlertCluster = 5,

    ClientHeartbeatSeconds = 60,
    ClientHeartbeatGraceSeconds = 180,
    ClientHeartbeatRepeatSeconds = 600,

    AvoidDamageSampleSeconds = 1,
    AvoidDamageConsecutiveSamples = 3,

    SkillSampleSeconds = 60,
    SkillSweepSeconds = 15,
    SkillSlices = 4,
    SkillMaxSampleGapSeconds = 300,
    SkillMinSingleDelta = 2,
    SkillHighSingleDelta = 4,
    SkillHighTotalDelta = 6,

    -- Absolute skill profile, judged on every sample regardless of how fast
    -- the levels arrived.  Measured on production (2026-09-26): the most
    -- developed legitimate character had 11 skills at 10 and 204 levels in
    -- total after 446 hours; the cheater had all 42 at 10 (420) at hour zero.
    -- 2026-12-18: a legitimate veteran reached 20 at 10 (267) after 626 h, so
    -- the profile alone is not proof.  It only counts as impossible when the
    -- levels also outpace the character's age: more than
    -- SkillProfileLevelsPerHour levels per hour survived (veteran: 0.43/h,
    -- cheater: 420 at ~0 h).  Above the profile but within the pace it is
    -- logged as veteran_skill_profile, without a ban.
    SkillProfileMaxLevel = 10,
    SkillProfileMaxedCount = 20,
    SkillProfileTotalLevels = 300,
    SkillProfileLevelsPerHour = 1.0,
    SkillProfileRepeatSeconds = 600,
    SkillProfileVeteranRepeatSeconds = 21600,

    -- A Steam-mode server stores the Steam-authenticated id on the player; a
    -- connection that reads -1/0 there got in without Steam and cannot be
    -- banned by SteamID.  Re-reported while the player stays online, so a
    -- failed kick is retried.
    IdentitySweepSeconds = 5,
    IdentityRepeatSeconds = 60,

    TeleportSampleSeconds = 20,
    TeleportWarnDistance = 180,
    TeleportHighDistance = 500,
    TeleportStaffLogDistance = 75,
    TeleportReconnectGraceSeconds = 60,
    -- Beyond this the engine may park a player in an off-map slot while the
    -- cell loads.  Modded maps do extend past it (a cheater sat at 28319,27482
    -- for days, unseen), so out there a sample only counts when the server has
    -- an actual square under the player.
    WorldMaxCoordinate = 20000,
    TeleportRepeatSeconds = 60,
    -- A jump preceded by one of NoCheat.TeleportExplainCommands this recently
    -- is a bus ride, a death or a respawn.  An unexplained jump is re-checked
    -- on the next sweep, because respawn commands can land after the sample.
    TeleportExplainSeconds = 90,

    MovementSpeedSampleSeconds = 5,
    MovementSpeedMaxTilesPerSecond = 12,
    MovementSpeedConsecutiveSamples = 4,
    MovementSpeedRepeatSeconds = 60,

    CarrySampleSeconds = 5,
    CarryConsecutiveSamples = 2,
    CarryRepeatSeconds = 60,

    -- Carried weight is judged against the main inventory's hard capacity,
    -- the same limit vanilla enforces unless UnlimitedCarry is on.  The old
    -- basis, player:getMaxWeight(), is only the encumbrance threshold: normal
    -- players sorting loot at base sat at 3x-7x of it every day.
    CarryHardLimitMargin = 1.10,
    -- Below this the capacity lookups are skipped entirely.
    CarryMinWeight = 20,
    -- Above the margin the event is always logged; only above this ratio does
    -- it become an alert (Discord).  Measured on 2026-09-26: players outside
    -- the three confirmed cases averaged 63.5 kg (median 58) when over the cap
    -- - equipped EFTBP bags hold more than vanilla allows.  The mean of every
    -- alert was 201 kg, dragged up by the cheaters, which is why this is a
    -- fixed ratio and not a running average: each cheat would raise the bar
    -- for the next one.
    CarryAlertRatio = 1.30,

    -- Item origin.  Every change of a player's inventory (bags included) is
    -- diffed by item id; each item that came in needs a source the server saw.
    -- Weight alone never alerts: in 2026-09-29..10-02 nine honest players went
    -- over 100 kg (shop, harvest, outpost), and only the cheater had items
    -- with no source at all.
    -- Discord when the player carries at least this much...
    OriginWeightKg = 80,
    -- ...and at least this much of it came in without a source in the window.
    OriginUnexplainedKg = 15,
    OriginWindowSeconds = 600,
    OriginAlertRepeatSeconds = 600,
    -- A census also runs on this period when nothing else changed, so a 0 kg
    -- item put straight into a bag (vouchers) is still seen.
    OriginCensusForceSeconds = 20,
    OriginBagDepth = 3,
    -- How long a mod command or a transfer keeps explaining arrivals.
    OriginCommandSeconds = 20,
    OriginTransferSeconds = 90,
    -- Corpse loot bypasses StormTransfer (vanilla handles dead bodies), so a
    -- body next to the player explains a small batch - never a big one: one
    -- corpse does not carry 12 money piles or 100 welding rods.
    OriginCorpseRadius = 2,
    OriginCorpseMaxItems = 30,
    OriginCorpseMaxKg = 25,
    OriginConfigReloadSeconds = 300,
    -- Unexplained arrivals below this stay out of the log entirely.
    OriginLogMinKg = 5,

    -- A main inventory that grows this much between two carry samples (5 s)
    -- gets its contents itemised once.  Sawing adds 9 kg per log, so no
    -- crafting loop reaches it; a transfer burst or items out of nowhere does.
    CarryJumpKg = 30,
    CarryJumpRepeatSeconds = 60,
    -- Transfers into the inventory this recent explain a jump.
    TransferExplainSeconds = 15,
    TransferRecentMax = 300,
    -- One summary line per active player to transfer.log.
    TransferFlushSeconds = 60,
    TransferSummaryPairs = 5,
    RecentCommandsMax = 12,

    StaminaSampleSeconds = 5,
    StaminaWindowSeconds = 60,
    StaminaMinStart = 0.5,
    StaminaDropEpsilon = 0.03,
    StaminaRepeatSeconds = 120,

    -- Each player is still sampled every AdminPowerSampleSeconds; the sweep
    -- just runs more often and visits a fraction of the roster each time, so
    -- the per-frame cost is divided by the slice count.
    AdminPowerSampleSeconds = 10,
    AdminPowerSweepSeconds = 5,
    AdminPowerSlices = 2,
    AdminPowerClientFallbackSeconds = 15,

    -- Distinct unauthorized powers inside the window that request a ban.
    AutoBanPowerMinDistinct = 2,
    AutoBanPowerWindowSeconds = 1800,
    AutoBanRepeatSeconds = 600,

    ClientReportCooldownSeconds = 2,
    ClientReportMaxText = 220,
    ClientReportRateWindowSeconds = 10,
    ClientReportRateMaxCount = 30,

    -- Runtime-injected cheat signatures (native DLL that patches the client JVM
    -- and the Lua environment).  The client looks at its own Lua state; the
    -- server looks at item modData the cheat syncs for its helper items.
    RuntimeScanSeconds = 10,
    RuntimeModDataSweepSeconds = 5,
    RuntimeModDataSlices = 3,
    RuntimeModDataRepeatSeconds = 600,

    -- Behaviour of the same injector as the server sees it, for when the names
    -- above change in a new build.
    -- Weight: the injector keeps a helper item whose weight is negative so the
    -- inventory reads ~0.  A real inventory with this much loose weight never
    -- reads below RuntimeCarryZeroMaxKg.
    RuntimeCarryZeroMinItems = 8,
    RuntimeCarryZeroMinKg = 2,
    RuntimeCarryZeroMaxKg = 0.05,
    RuntimeCarryZeroSamples = 2,
    -- Modded recipes that take food in portions can leave it slightly below
    -- zero (Base.Lime seen down to -0.18 kg).  Food no lighter than this is not
    -- reported; cancelling a carried load takes far more.  The injector's helper
    -- types (cherry, candy package) get no tolerance.
    -- 2026-12-18: vanilla Base.Flour2 used in portions read -0.70 kg, so the
    -- tolerance also stretches to the item's own script weight: a leftover can
    -- not undercut more than the item weighed whole, while cancelling a load
    -- (the helper's whole purpose) needs many kilos.
    RuntimeNegativeFoodToleranceKg = 0.5,
    -- Position: its tile walker only ever stands on tile centres (x.5, y.5),
    -- one tile at a time.  Standing at a centre is common (spawns, admin
    -- teleports, click-to-move stops); hopping from one centre to another,
    -- four times in two minutes, is not.
    -- 2026-12-18: timed actions that walk to a square (farming, looting,
    -- building) also stop on centres a few tiles apart, sample after sample
    -- (legit player flagged).  The walker moves 8-19 tiles/s, which no one
    -- reaches on foot, so a hop only counts at RuntimeAlignedMinSpeed or more.
    RuntimeAlignedTolerance = 0.002,
    RuntimeAlignedMinMove = 2,
    RuntimeAlignedMinSpeed = 8,
    RuntimeAlignedHits = 4,
    RuntimeAlignedWindowSeconds = 120,
    RuntimeAlignedRepeatSeconds = 300,
    -- No-clip: it keeps the player in the climb-through-window state without a
    -- window.  Radius is in tiles around the player.
    RuntimeWindowSearchRadius = 2,
    RuntimeWindowEmptySamples = 2,
    RuntimeWindowStuckSamples = 4,
    RuntimeWindowRepeatSeconds = 300,
    -- Zombie kill aura: many zombies die inside a short window around one
    -- player.  The count is a sandbox option.
    ZombieBurstCount = 25,
    ZombieBurstWindowMs = 2000,
    ZombieBurstRadius = 35,
    ZombieBurstAlertFactor = 3,
    ZombieBurstStaffRadius = 60,
    ZombieBurstRepeatSeconds = 60,
    ZombieBurstBufferMax = 1000,

    StatePruneSeconds = 300,
    LogFlushSeconds = 1,
    LogQueueMaxLines = 500
}

-- Client commands that move a player legitimately.  Measured on production
-- (2026-10-01/02): all 34 teleports covered by the server cmd log were a bus
-- ride (15) or a death/respawn (19), always with one of these alongside.
NoCheat.TeleportExplainCommands = {
    ["BusStop.RequestTravel"] = true,
    ["ServerTools.LogDeath"] = true,
    ["BetterSafehouse.FlagPrimaryRespawnDeath"] = true,
    ["BetterSafehouse.CheckPrimaryRespawn"] = true,
    -- PROJECT RV Interior: the interior sits off-map (x > 22500, y > 12000)
    -- and has real squares, so every entry and exit is a jump.
    ["RVServer.enterRV"] = true,
    ["RVServer.exitRV"] = true,
    ["RVServer.returnedToSeat"] = true
}

-- Defaults written to Zomboid/Lua/NoCheat/origens.txt the first time; the
-- file is what the server reads afterwards.  Commands seen in the production
-- cmd log (2026-09-30..10-02) that hand items to the player who sent them.
NoCheat.OriginDefaultCommands = {
    "ServerShop.buy", "ServerShop.hello",
    "TsT.buyItem", "TsT.completeMission", "TsT.completeDailyMission", "TsT.claimEventReward",
    "SurvivorShop.buy", "SurvivorShop.orderClaimDelivery", "SurvivorShop.orderCancel", "SurvivorShop.cancel",
    "SurvivorShop.libraryBorrow", "SurvivorShop.libraryWithdraw", "SurvivorShop.reserveWithdraw",
    "SurvivorShop.vehicleRedeem", "SurvivorShop.animalConvert", "SurvivorShop.animalReleaseDocument",
    "SurvivorShopFuelEconomy.requestPurchase",
    "ZonesRefugioZOutposts.requestBuy", "ZonesRefugioZOutposts.requestBuyOutpostListing",
    "ZonesRefugioZOutposts.requestWithdrawOutpostItem",
    "REFZ07_EVE.claimDaily",
    "NPCZ.supply", "NPCZ.invView",
    "LS.AddItemToPlayer", "LS.CreateArtworkItem",
    "DestroyBoulder.Break", "vro_salvage.dropSalvage",
    "ProtectVehicle.vehicleConvertToDoc", "WeaponSkinShop.apply",
    "SurvivalJournalZ.commitRecord", "FiltroDeBarro.TakeCleanWater"
}

-- Picked up from the map by a timed action, not a transfer.  Moveable
-- furniture is recognised by class and needs no entry.
NoCheat.OriginDefaultItems = {
    "Base.Generator", "Base.Generator_Yellow", "Base.Generator_Old", "Base.Generator_Blue",
    "Base.Animal", "Base.CorpseMale", "Base.CorpseFemale", "Base.CorpseAnimal"
}

-- XP in these explains items that a timed action created (harvest, fishing,
-- butchering, crafting, salvage).  Movement and combat skills are left out on
-- purpose: Strength/Fitness rise just from carrying weight.
NoCheat.OriginXpPerks = {
    "Farming", "PlantScavenging", "Fishing", "Trapping", "Butchering", "Cooking",
    "Woodwork", "Carving", "Tailoring", "MetalWelding", "Blacksmith", "Masonry",
    "Pottery", "Glassmaking", "FlintKnapping", "Mechanics", "Electricity",
    "Husbandry", "Fletching"
}

NoCheat.ClientKinds = {
    insert_pressed = true,
    ether_detected = true,
    ether_panel_open = true,
    ether_globals_detected = true,
    ether_api_detected = true,
    ether_menu_key_pressed = true,
    avoid_damage_persistent = true,
    client_ready = true,
    client_heartbeat = true,
    client_hook_error = true,
    unexpected_globals = true,
    admin_power_toggle = true,
    admin_item_spawn = true,
    admin_teleport_ui = true,
    vehicle_cheat = true,
    injected_runtime_detected = true
}

-- Fingerprints of the PienZ injector (PienZ_6.dll), taken from its decompiled
-- classes.  Split in the source, like the menu names in the client, so a
-- scanner that greps mod files for the name does not trip on this one.
-- Everything is compared lowercase.
NoCheat.RuntimeSignature = {
    -- Prefix shared by every global, modData key and menu entry it creates.
    prefix = table.concat({ "pie", "nz" }),
    -- Globals it writes into the Lua environment (it also creates a few with
    -- other suffixes; the prefix scan covers those).
    globals = {
        table.concat({ "Pie", "nZ", "Context", "Menu" }),
        table.concat({ "Pie", "nZ", "Build", "Ghost" }),
        table.concat({ "Pie", "nZ", "Fishing", "Task" })
    },
    -- Context menu entry it adds to world and inventory menus.
    menuOption = table.concat({ "Pie", "nZ" }),
    -- Lua functions it swaps for a Java function while a feature is on.
    -- { table global, field }
    hookedFunctions = {
        { "ISBaseTimedAction", "begin" },
        { "ISReloadWeaponAction", "BeginAutomaticReload" }
    }
}

function NoCheat.isRuntimeSignaturesEnabled()
    if not NoCheat.isEnabled() then
        return false
    end
    if SandboxVars and SandboxVars.NoCheat then
        local value = SandboxVars.NoCheat.RuntimeSignatures
        if value == false or tostring(value) == "false" then
            return false
        end
    end
    return true
end

function NoCheat.isRuntimeBehaviorEnabled()
    if not NoCheat.isEnabled() then
        return false
    end
    if SandboxVars and SandboxVars.NoCheat then
        local value = SandboxVars.NoCheat.RuntimeBehavior
        if value == false or tostring(value) == "false" then
            return false
        end
    end
    return true
end

NoCheat.AdminPowerSpecs = {
    Invisible = {
        getter = "isInvisible",
        capability = "ToggleInvisibleHimself",
        category = "admin_power"
    },
    GodMod = {
        getter = "isGodMod",
        capability = "ToggleGodModHimself",
        category = "godmode",
        alertWhenAuthorized = true
    },
    NoClip = {
        getter = "isNoClip",
        capability = "ToggleNoclipHimself",
        category = "admin_power",
        alertWhenAuthorized = true
    },
    GhostMode = {
        getter = "isGhostMode",
        category = "admin_power",
        alertWhenAuthorized = true
    },
    Invincible = {
        getter = "isInvincible",
        category = "godmode",
        alertWhenAuthorized = true
    },
    FastMove = {
        getter = "isFastMoveCheat",
        capability = "UseFastMoveCheat",
        category = "admin_power",
        alertWhenAuthorized = true
    },
    TimedActionInstant = {
        getter = "isTimedActionInstantCheat",
        capability = "UseTimedActionInstantCheat",
        category = "admin_power"
    },
    UnlimitedCarry = {
        getter = "isUnlimitedCarry",
        capability = "ToggleUnlimitedCarry",
        category = "admin_power"
    },
    UnlimitedEndurance = {
        getter = "isUnlimitedEndurance",
        capability = "ToggleUnlimitedEndurance",
        category = "admin_power"
    },
    UnlimitedAmmo = {
        getter = "isUnlimitedAmmo",
        capability = "ToggleUnlimitedAmmo",
        category = "admin_power"
    },
    KnowAllRecipes = {
        getter = "isKnowAllRecipes",
        capability = "ToggleKnowAllRecipes",
        category = "admin_power"
    },
    BuildCheat = {
        getter = "isBuildCheat",
        capability = "UseBuildCheat",
        category = "admin_power"
    },
    FarmingCheat = {
        getter = "isFarmingCheat",
        capability = "UseFarmingCheat",
        category = "admin_power"
    },
    FishingCheat = {
        getter = "isFishingCheat",
        capability = "UseFishingCheat",
        category = "admin_power"
    },
    HealthCheat = {
        getter = "isHealthCheat",
        capability = "UseHealthCheat",
        category = "admin_power"
    },
    MechanicsCheat = {
        getter = "isMechanicsCheat",
        capability = "UseMechanicsCheat",
        category = "vehicle_repair",
        alertWhenAuthorized = true
    },
    MoveableCheat = {
        getter = "isMovablesCheat",
        capability = "UseMovablesCheat",
        category = "admin_power"
    },
    CanSeeAll = {
        getter = "canSeeAll",
        capability = "CanSeeAll",
        category = "admin_power"
    },
    CanHearAll = {
        getter = "canHearAll",
        capability = "CanHearAll",
        category = "admin_power"
    },
    ZombiesDontAttack = {
        getter = "isZombiesDontAttack",
        capability = "ManipulateZombie",
        category = "admin_power"
    },
    BrushTool = {
        getter = "isCanUseBrushTool",
        capability = "UseBrushToolManager",
        category = "admin_power"
    },
    LootZed = {
        getter = "canUseLootZed",
        capability = "UseLootZed",
        category = "admin_power"
    },
    LootLog = {
        getter = "canUseLootLog",
        capability = "UseLootLog",
        category = "admin_power"
    },
    AnimalCheat = {
        getter = "isAnimalCheat",
        capability = "AnimalCheats",
        category = "admin_power"
    },
    AnimalExtraValues = {
        getter = "isAnimalExtraValuesCheat",
        capability = "AnimalCheats",
        category = "admin_power"
    }
}

-- Powers that one toggle flips together count once toward the auto-ban
-- threshold; otherwise a single cheat looks like two.  Invisible and
-- GhostMode arrived in the same second in the 2026-09-16 logs.
NoCheat.AutoBanPowerGroups = {
    GhostMode = "Invisible",
    Invincible = "GodMod",
    AnimalExtraValues = "AnimalCheat"
}

NoCheat.AdminPowers = {}
for power, _ in pairs(NoCheat.AdminPowerSpecs) do
    NoCheat.AdminPowers[power] = true
end

NoCheat.VehicleActions = {
    repair_vehicle = true,
    repair_part = true,
    set_part_condition = true,
    set_content_amount = true,
    set_rust = true,
    spawn_vehicle = true,
    remove_vehicle = true,
    hotwire = true,
    get_key = true,
    mechanics_cheat_toggle = true
}

function NoCheat.safeText(value, maxLen)
    local text = tostring(value or "")
    text = text:gsub("[\r\n\t]", " ")
    text = text:gsub("%s+", " ")
    text = text:gsub("[%[%]]", "")
    maxLen = maxLen or NoCheat.Const.ClientReportMaxText
    if #text > maxLen then
        text = text:sub(1, maxLen)
    end
    return text
end

function NoCheat.safeFilePart(value, maxLen)
    local text = NoCheat.safeText(value, maxLen or 64)
    text = text:gsub("[/\\:*?\"<>|]", "_")
    text = text:gsub("%s+", "_")
    if text == "" then
        text = "unknown"
    end
    return text
end

-- File access.  Current B42 builds route getFileReader/getFileWriter through
-- the mod storage (Zomboid/mod_storage/nocheat/), which refuses absolute names:
-- "/NoCheat/x.txt" throws "Invalid storage file name".  Names here are always
-- relative ("NoCheat/origens.txt"); reading still falls back to the old copy in
-- Zomboid/Lua/ when the mod storage has none, so edited lists are kept.
local function storageName(name)
    return (tostring(name or ""):gsub("\\", "/"):gsub("^/+", ""))
end

local function modStorage()
    if type(getModStorage) ~= "function" then
        return nil
    end
    local ok, storage = pcall(getModStorage)
    if ok then
        return storage
    end
    return nil
end

function NoCheat.openFileReader(name)
    name = storageName(name)
    local storage = modStorage()
    if storage then
        local ok, reader = pcall(function() return storage:reader(name) end)
        if ok then
            return reader
        end
        return nil, reader
    end
    local ok, reader = pcall(getFileReader, "/" .. name, false)
    if ok then
        return reader
    end
    return nil, reader
end

function NoCheat.openFileWriter(name, append)
    name = storageName(name)
    local storage = modStorage()
    if storage then
        local ok, writer = pcall(function()
            if append then
                return storage:appender(name)
            end
            return storage:writer(name)
        end)
        if ok then
            return writer
        end
        return nil, writer
    end
    local ok, writer = pcall(getFileWriter, "/" .. name, true, append == true)
    if ok then
        return writer
    end
    return nil, writer
end

function NoCheat.boolText(value)
    if value == true or tostring(value) == "true" then
        return "true"
    end
    return "false"
end

function NoCheat.joinParts(parts, separator)
    local out = {}
    for i = 1, #parts do
        if parts[i] ~= nil and tostring(parts[i]) ~= "" then
            out[#out + 1] = tostring(parts[i])
        end
    end
    return table.concat(out, separator or " ")
end

function NoCheat.roundNumber(value)
    local number = tonumber(value)
    if number == nil then
        return 0
    end
    if number >= 0 then
        return math.floor(number + 0.5)
    end
    return math.ceil(number - 0.5)
end

function NoCheat.getPositionText(playerObj)
    if not playerObj then
        return "unknown"
    end
    local okX, x = pcall(function() return playerObj:getX() end)
    local okY, y = pcall(function() return playerObj:getY() end)
    local okZ, z = pcall(function() return playerObj:getZ() end)
    if not okX or not okY then
        return "unknown"
    end
    return tostring(NoCheat.roundNumber(x)) .. "," .. tostring(NoCheat.roundNumber(y)) .. "," .. tostring(NoCheat.roundNumber(okZ and z or 0))
end

function NoCheat.distance2d(x1, y1, x2, y2)
    local dx = tonumber(x2 or 0) - tonumber(x1 or 0)
    local dy = tonumber(y2 or 0) - tonumber(y1 or 0)
    return math.sqrt((dx * dx) + (dy * dy))
end

function NoCheat.categoryOrSystem(category)
    category = tostring(category or "system")
    if NoCheat.Log.Categories[category] then
        return category
    end
    return "system"
end

function NoCheat.isEnabled()
    if SandboxVars and SandboxVars.NoCheat then
        local enabled = SandboxVars.NoCheat.Enabled
        if enabled == false or tostring(enabled) == "false" then
            return false
        end
    end
    return true
end
