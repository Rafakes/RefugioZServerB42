if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._outpostFactionAdminLoaded then return end
ZRZ._outpostFactionAdminLoaded = true

-- Read/write access to the faction ruby ledger for staff.  Kept out of
-- ZRZ_OutpostServer.lua because that file is close to the 200 top-level local
-- ceiling Kahlua enforces per main chunk; everything here reaches the runtime
-- through ZRZ.Outposts.Server exports instead.
ZRZ.Outposts = ZRZ.Outposts or {}
ZRZ.Outposts.FactionAdmin = ZRZ.Outposts.FactionAdmin or {}

local A = ZRZ.Outposts.FactionAdmin
local MAX_LIST_ENTRIES = 200

local function server()
    return ZRZ.Outposts and ZRZ.Outposts.Server or nil
end

local function factionApi()
    return ZRZ.Outposts and ZRZ.Outposts.Faction or nil
end

local function reject(player, code, message)
    local S = server()
    if S and S.reject then S.reject(player, code, message) end
end

local function info(player, message)
    local S = server()
    if S and S.info then S.info(player, message) end
end

local function onlineCountsByFaction()
    local counts = {}
    local players = getOnlinePlayers()
    local api = factionApi()
    if not players or not api or not api.resolvePlayerFaction then return counts end
    for index = 0, players:size() - 1 do
        local factionInfo = api.resolvePlayerFaction(players:get(index))
        if factionInfo and factionInfo.id then
            counts[tostring(factionInfo.id)] = (counts[tostring(factionInfo.id)] or 0) + 1
        end
    end
    return counts
end

local function outpostCountsByFaction()
    local counts = {}
    local S = server()
    for _, runtime in pairs(S and S.getRuntimeStates and S.getRuntimeStates() or {}) do
        if runtime and runtime.status == "owned" and runtime.ownerFactionId then
            local key = tostring(runtime.ownerFactionId)
            counts[key] = (counts[key] or 0) + 1
        end
    end
    return counts
end

local function ledgerEntries()
    local S = server()
    local state = S and S.getState and S.getState() or nil
    local runtime = state and state.factionRuntime or nil
    return type(runtime) == "table" and type(runtime.factions) == "table" and runtime.factions or {}
end

local function statsOf(entry)
    local stats = type(entry) == "table" and entry.stats or nil
    if type(stats) ~= "table" then return {} end
    return {
        kills = math.floor(tonumber(stats.kills) or 0),
        onlineRubyGranted = math.floor(tonumber(stats.onlineRubyGranted) or 0),
        spentOnMaintenance = math.floor(tonumber(stats.spentOnMaintenance) or 0),
        spentOnLevels = math.floor(tonumber(stats.spentOnLevels) or 0),
        spentOnBids = math.floor(tonumber(stats.spentOnBids) or 0),
    }
end

-- Live factions first, then ledger rows whose faction the engine can no longer
-- resolve.  Those orphans are exactly the balances an admin needs to see: they
-- are what a disbanded (or still unresolvable) faction left behind.
local function collectFactions()
    local api = factionApi()
    local ledger = ledgerEntries()
    local online = onlineCountsByFaction()
    local outposts = outpostCountsByFaction()
    local rows = {}
    local seen = {}

    for _, faction in ipairs(api and api.listAll and api.listAll() or {}) do
        local key = tostring(faction.id)
        local entry = ledger[faction.id]
        seen[key] = true
        rows[#rows + 1] = {
            id = faction.id,
            name = faction.name or key,
            tag = faction.tag,
            founder = faction.founder,
            memberCount = #(faction.members or {}),
            onlineCount = online[key] or 0,
            outpostCount = outposts[key] or 0,
            rubyBalance = math.floor(tonumber(entry and entry.rubyBalance) or 0),
            stats = statsOf(entry),
            resolved = true,
        }
    end

    local S = server()
    local state = S and S.getState and S.getState() or nil
    local records = state and state.factionRuntime and state.factionRuntime.records or nil
    for factionId, entry in pairs(ledger) do
        local key = tostring(factionId)
        if not seen[key] then
            local record = type(records) == "table" and records[factionId] or nil
            rows[#rows + 1] = {
                id = factionId,
                name = (record and record.currentName) or key,
                tag = record and record.currentTag or nil,
                founder = record and record.founder or nil,
                memberCount = 0,
                onlineCount = 0,
                outpostCount = outposts[key] or 0,
                rubyBalance = math.floor(tonumber(entry and entry.rubyBalance) or 0),
                stats = statsOf(entry),
                resolved = false,
                missingSinceMs = tonumber(entry and entry.missingSinceMs) or nil,
            }
        end
    end

    table.sort(rows, function(a, b)
        if a.resolved ~= b.resolved then return a.resolved end
        if a.rubyBalance ~= b.rubyBalance then return a.rubyBalance > b.rubyBalance end
        return string.lower(tostring(a.name)) < string.lower(tostring(b.name))
    end)

    for index = #rows, MAX_LIST_ENTRIES + 1, -1 do
        rows[index] = nil
    end
    return rows
end

A.sendList = function(player)
    local S = server()
    if not S or not S.sendOne then return end
    S.sendOne(player, "adminFactionLedger", {
        factions = collectFactions(),
        canQuery = factionApi() and factionApi().canQuery and factionApi().canQuery() or false,
    })
end

A.adjustRuby = function(player, args)
    args = args or {}
    local S = server()
    if not S then return end

    local factionId = ZRZ.trim(args.factionId, 96)
    if factionId == "" then
        reject(player, "faction_required", "Selecione uma faccao")
        return
    end

    local mode = tostring(args.mode or "add")
    if mode ~= "add" and mode ~= "remove" and mode ~= "set" then
        reject(player, "invalid_mode", "Operacao invalida")
        return
    end

    local amount = math.floor(tonumber(args.amount) or 0)
    if amount < 0 or (mode ~= "set" and amount <= 0) then
        reject(player, "invalid_amount", "Quantidade invalida")
        return
    end

    -- A balance may legitimately belong to a faction the engine cannot resolve
    -- right now, so the ledger is authoritative for "does this id exist".
    local api = factionApi()
    local known = ledgerEntries()[factionId] ~= nil
    if not known and api and api.exists and not api.exists(factionId) then
        reject(player, "faction_not_found", "Faccao nao encontrada")
        return
    end

    local entry = S.getFactionRuntime and S.getFactionRuntime(factionId, true) or nil
    if not entry then
        reject(player, "faction_runtime_missing", "Ledger indisponivel")
        return
    end

    local before = math.floor(tonumber(entry.rubyBalance) or 0)
    local after = before
    if mode == "add" then
        after = before + amount
    elseif mode == "remove" then
        after = math.max(0, before - amount)
    else
        after = amount
    end
    if after == before then
        info(player, "Saldo ja era " .. tostring(before) .. " OutCoin")
        A.sendList(player)
        return
    end
    entry.rubyBalance = after

    if S.commit then
        S.commit("admin_faction_ruby", player, nil,
            tostring(factionId) .. ":" .. tostring(before) .. "->" .. tostring(after))
    elseif S.persist then
        S.persist()
    end
    if S.broadcastFactionUpdate then S.broadcastFactionUpdate(factionId) end

    info(player, "OutCoin de " .. tostring(args.factionName or factionId) .. ": "
        .. tostring(before) .. " -> " .. tostring(after))
    A.sendList(player)
end
