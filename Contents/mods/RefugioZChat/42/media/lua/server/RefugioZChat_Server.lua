--[[
    RefugioZChat_Server.lua

    Two jobs: relaying a "typing" ping to
    whoever is close enough to see it (a client can only see its own text
    entry), and the tags shown in front of names (see the end of the file).
--]]

require "RefugioZChat_Shared"
local M = RefugioZChat

-- Server-side floor under the client's own TYPING_PING_EVERY throttle, so a
-- modified client can't spam relayTyping's O(online players) broadcast.
local TYPING_SERVER_COOLDOWN_MS = M.TYPING_PING_EVERY - 250
local lastTypingAt = {}

local function relayTyping(sender)
    local uname = sender:getUsername()
    if not uname then return end

    local now = getTimestampMs and getTimestampMs() or (os.time() * 1000)
    local last = lastTypingAt[uname]
    if last and (now - last) < TYPING_SERVER_COOLDOWN_MS then return end
    lastTypingAt[uname] = now

    local list = getOnlinePlayers()
    if not list then return end

    local sx, sy, sz = sender:getX(), sender:getY(), sender:getZ()
    local r2 = M.TYPING_NET_RANGE * M.TYPING_NET_RANGE

    for i = 0, list:size() - 1 do
        local other = list:get(i)
        if other and other ~= sender and math.abs(other:getZ() - sz) < 1 then
            local dx, dy = other:getX() - sx, other:getY() - sy
            if (dx * dx + dy * dy) <= r2 then
                sendServerCommand(other, M.MODID, M.NET_TYPING, { u = uname })
            end
        end
    end
end

Events.OnClientCommand.Add(function(module, command, player, args)
    if module == M.MODID and command == M.NET_TYPING then
        relayTyping(player)
    end
end)

Events.OnDisconnect.Add(function(player)
    local uname = player and player.getUsername and player:getUsername()
    if uname then lastTypingAt[uname] = nil end
end)

-------------------------------------------------------------------------------
-- Tags in front of names: staff, supporter, faction and Top Jogadores rank,
-- plus an exclusive colour (top 3 of the ranking, or supporter). Built here
-- only, from the server's own data, so a client can never claim a tag. The
-- list of online players is rebuilt every 10 game minutes (about 25 s of
-- real time on a 1-hour day) and pushed to every client
-- when it changes; a client that just arrived asks once.
-------------------------------------------------------------------------------
local STAFF_ROLES = { admin = true, moderator = true, overseer = true, gm = true }
local RANK_SHOWN  = 10          -- "#n" only for the top 10
local RANK_TTL_MS = 5 * 60000   -- the ranking is heavy: rebuild at most every 5 min

local function nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

local function roleName(player)
    local name
    pcall(function()
        local role = player:getRole()
        name = role and role:getName()
    end)
    return name and string.lower(tostring(name)) or nil
end

local function isStaff(player)
    local role = roleName(player)
    if role and STAFF_ROLES[role] then return true end
    local ok, level = pcall(function() return player:getAccessLevel() end)
    level = ok and level and string.lower(tostring(level)) or ""
    return STAFF_ROLES[level] == true
end

-- Game roles (Admin panel > Roles, any case) that mark a supporter.
local SUPPORTER_ROLES = { apoiador = true }

-- A supporter: the game's "Apoiador" role, or the same rule as RZ_Apoiador's
-- season pass (a pass role, or an admin grant that has not expired).
local function isSupporter(player, username)
    local cfg = RZ_APOIADOR
    local role = roleName(player)
    if role and SUPPORTER_ROLES[role] then return true end
    if cfg and role then
        for _, allowed in ipairs(cfg.PassRoleNames or {}) do
            if string.lower(tostring(allowed)) == role then return true end
        end
    end
    local grant
    pcall(function()
        local data = ModData.exists("RZ_Apoiador") and ModData.get("RZ_Apoiador")
        grant = data and data.grants and data.grants[string.lower(username)]
    end)
    if not grant then return false end
    return not grant.expiresAt or os.time() <= grant.expiresAt
end

local function factionOf(username)
    local tag, r, g, b
    pcall(function()
        local f = Faction.getPlayerFaction(username)
        if not f then return end
        tag = f:getTag()
        if not tag or tostring(tag) == "" then tag = f:getName() end
        local c = f:getTagColor()
        if c then r, g, b = c:getR(), c:getG(), c:getB() end
    end)
    if not tag or tostring(tag) == "" then return nil end
    tag = tostring(tag)
    if #tag > 12 then tag = tag:sub(1, 12) end
    return tag, r, g, b
end

local rankCache, rankAt = {}, -RANK_TTL_MS
local function rankPositions()
    local now = nowMs()
    if now - rankAt < RANK_TTL_MS then return rankCache end
    rankAt = now
    local positions = {}
    pcall(function()
        if not (RankingZ and RankingZ.Server and RankingZ.Server.buildRanking and RankingZ.Categories) then return end
        local list = RankingZ.Server.buildRanking(RankingZ.Categories[1])
        local pos = 0
        for _, entry in ipairs(list or {}) do
            if (tonumber(entry.value) or 0) > 0 and entry.username then
                pos = pos + 1
                if pos > RANK_SHOWN then break end
                positions[string.lower(tostring(entry.username))] = pos
            end
        end
    end)
    rankCache = positions
    return positions
end

local PODIUM = { "gold", "silver", "bronze" }

local function buildTags()
    local list = {}
    local online = getOnlinePlayers()
    if not online then return list end
    local ranks = rankPositions()
    for i = 0, online:size() - 1 do
        local p = online:get(i)
        local uname = p and p:getUsername()
        if uname and uname ~= "" then
            local t = { u = uname }
            if isStaff(p) then t.s = true end
            if isSupporter(p, uname) then t.a = true end
            local tag, r, g, b = factionOf(uname)
            if tag then t.f, t.fr, t.fg, t.fb = tag, r, g, b end
            local pos = ranks[string.lower(uname)]
            if pos then t.r = pos end
            -- highlight colour, most important first: staff, top 3, supporter
            t.c = (t.s and "staff") or (pos and PODIUM[pos]) or (t.a and "supporter") or nil
            if t.s or t.a or t.f or t.r then list[#list + 1] = t end
        end
    end
    table.sort(list, function(a, b) return a.u < b.u end)
    return list
end

local function signature(list)
    local parts = {}
    for _, t in ipairs(list) do
        parts[#parts + 1] = table.concat({ t.u, tostring(t.s), tostring(t.a), tostring(t.f), tostring(t.fr),
            tostring(t.fg), tostring(t.fb), tostring(t.r), tostring(t.c) }, "|")
    end
    return table.concat(parts, ";")
end

local tagList, tagSig = {}, nil
local lastAsk = {}

local function refreshTags(force)
    local list = buildTags()
    local sig = signature(list)
    tagList = list
    if sig ~= tagSig or force then
        tagSig = sig
        sendServerCommand(M.MODID, M.NET_TAGS, { list = list })   -- every client
    end
end

Events.OnClientCommand.Add(function(module, command, player, args)
    if module ~= M.MODID or command ~= M.NET_TAGS or not player then return end
    local uname = player:getUsername() or ""
    local now = nowMs()
    if lastAsk[uname] and now - lastAsk[uname] < 10000 then return end
    lastAsk[uname] = now
    -- A newcomer changes the list for everybody (their own tags): rebuild,
    -- push to all if different, and always answer the one who asked.
    refreshTags(false)
    sendServerCommand(player, M.MODID, M.NET_TAGS, { list = tagList })
end)

Events.EveryTenMinutes.Add(function() refreshTags(false) end)
