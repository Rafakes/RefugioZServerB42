RZ_ServerPulse = RZ_ServerPulse or {}
RZ_ServerPulse.Net = RZ_ServerPulse.Net or {}

RZ_ServerPulse.Net.Module = "RZ_ServerPulse"
RZ_ServerPulse.Net.Cmd = {
    RequestSnapshot = "RequestSnapshot",
    Snapshot = "Snapshot",
}

RZ_ServerPulse.Const = RZ_ServerPulse.Const or {
    RingSeconds = 60,
    HistoryMinutes = 60,
    HistoryIncidentRows = 12,
    HistoryPeriods = { 1, 5, 15, 60 },
    SnapshotThrottleMs = 1000,
    ClientPollMs = 2000,
    StallWarnMs = 120,
    StallBadMs = 250,
    ModuleBurstPerSecond = 15,
    TotalBurstPerSecond = 35,
    OutboundBurstPerSecond = 12,
    OutboundWeightPerSecond = 8192,
    OutboundWeightTotalPerSecond = 24576,
    ModDataBurstPerSecond = 2,
    AlertCooldownSeconds = 8,
    TopRows = 8,
    ProfilerEnabled = true,
    ProfilerSampleEvery = 5,
    ProfilerSlowMs = 10,
    ProfilerBadMs = 40,
    ProfilerLogCooldownSeconds = 10,
    ProfilerCauseShareMin = 0.35,
    PayloadWeightSampleEvery = 10,
    ProfilerEvents = { "OnTick", "OnPlayerUpdate", "OnZombieUpdate", "OnCharacterCollide", "EveryTenMinutes", "EveryHours" },
    ProfilerFullSampleEvents = { EveryTenMinutes = true, EveryHours = true },
}

RZ_ServerPulse.ModuleOwners = RZ_ServerPulse.ModuleOwners or {
    AACS = { owner = "AnimalAdoption", kind = "mod" },
    Aurora_Data = { owner = "Aurora_Data_B42", kind = "mod" },
    Aurora_Data_LE = { owner = "Aurora_Data_B42", kind = "mod" },
    BetterFactions = { owner = "Better Factions", kind = "mod" },
    BetterSafehouse = { owner = "BetterSafehouse", kind = "mod" },
    BetterSafehouseCC = { owner = "BetterSafehouse", kind = "mod" },
    ProtectVehicle = { owner = "ProtectVehicle", kind = "mod" },
    JaxeRevival = { owner = "REVIVAL by Jaxe", kind = "mod" },
    LS = { owner = "Lifestyle: Hobbies", kind = "mod" },
    RoleSafehouseExpansion = { owner = "RoleSafehouseExpansion", kind = "mod" },
    RSL_Admin = { owner = "RSL_Admin", kind = "mod" },
    RVServer = { owner = "PROJECT RV Interior", kind = "mod" },
    ServerShop = { owner = "Server Shop", kind = "mod" },
    ServerShopStats = { owner = "Server Shop", kind = "mod" },
    SurvivorShop = { owner = "Survivor Shop", kind = "mod" },
    TsT = { owner = "TheSurvivalTriade", kind = "mod" },
    vehicle = { owner = "Base Game", kind = "vanilla" },
    ISLogSystem = { owner = "Base Game", kind = "vanilla" },
}

RZ_ServerPulse.TagOwnerPrefixes = RZ_ServerPulse.TagOwnerPrefixes or {
    { prefix = "AACS", owner = "AACS" },
    { prefix = "Aurora_Data", owner = "Aurora_Data" },
    { prefix = "Aurora_Data_LE", owner = "Aurora_Data_LE" },
    { prefix = "BF", owner = "BetterFactions" },
    { prefix = "BetterFactions", owner = "BetterFactions" },
    { prefix = "BetterSafehouse", owner = "BetterSafehouse" },
    { prefix = "PV", owner = "ProtectVehicle" },
    { prefix = "ProtectVehicle", owner = "ProtectVehicle" },
    { prefix = "RSE", owner = "RoleSafehouseExpansion" },
    { prefix = "RoleSafehouseExpansion", owner = "RoleSafehouseExpansion" },
    { prefix = "ServerShop", owner = "ServerShop" },
    { prefix = "SurvivorShop", owner = "SurvivorShop" },
    { prefix = "TsT", owner = "TsT" },
}

function RZ_ServerPulse.resolveModuleInfo(moduleName)
    local key = tostring(moduleName or "")
    local info = RZ_ServerPulse.ModuleOwners[key]
    if info then
        return info
    end
    return { owner = "Unknown or custom", kind = "unknown" }
end

function RZ_ServerPulse.resolveDataTagInfo(tagName)
    local tag = tostring(tagName or "")
    for _, row in ipairs(RZ_ServerPulse.TagOwnerPrefixes or {}) do
        local prefix = tostring(row.prefix or "")
        if prefix ~= "" and tag:sub(1, #prefix) == prefix then
            local info = RZ_ServerPulse.ModuleOwners[row.owner]
            if info then
                return info
            end
        end
    end
    return { owner = "Unknown or custom", kind = "unknown" }
end
