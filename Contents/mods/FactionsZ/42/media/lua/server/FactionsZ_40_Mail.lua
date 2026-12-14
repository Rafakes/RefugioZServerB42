-- ============================================================
-- FactionsZ_40_Mail.lua - Recruitment mailbox (server)
-- Mod: Factions Z | Build 42
--
-- Two kinds of box, both inside ModData "FactionsZ_Data" (d.mail):
--   "u:<userLower>"  a player's own box:   invite (a faction recruits them),
--                                          accepted / declined / info answers
--   "f:<factionKey>" a faction's box:      request (a player asks to join)
-- Only the faction OWNER reads and answers the faction box: the engine only lets
-- the owner invite people, and the actual invitation always goes through the
-- engine's own faction invite (the owner's client sends it, see "DoInvite" in
-- FactionsZ_50_Server.lua), so Factions Z never edits faction membership itself.
--
-- Every box is capped and expires, so a spammer cannot grow the save.
-- ============================================================

if isClient() then return end

FactionsZ = FactionsZ or {}
FactionsZ.Mail = FactionsZ.Mail or {}
local M = FactionsZ.Mail

local function box(d, boxKey, create)
    local b = d.mail[boxKey]
    if not b and create then b = {}; d.mail[boxKey] = b end
    return b
end

-- Removes expired mail; returns the box (or nil when it has nothing left).
local function prune(d, boxKey)
    local b = d.mail[boxKey]
    if not b then return nil end
    local stamp = FactionsZ.Tracker.now()
    for i = #b, 1, -1 do
        if (stamp - (b[i].ts or 0)) > FactionsZ.MAIL_TTL_S then table.remove(b, i) end
    end
    if #b == 0 then d.mail[boxKey] = nil; return nil end
    return b
end

function M.userBox(lower) return "u:" .. lower end
function M.factionBox(key) return "f:" .. key end

-- Adds a message; when the box is full the oldest READ one goes first, then the
-- oldest of all. Returns the stored entry.
function M.add(boxKey, entry)
    local d = FactionsZ.Tracker.data()
    prune(d, boxKey)
    local b = box(d, boxKey, true)

    entry.id = d.nextMailId
    d.nextMailId = d.nextMailId + 1
    entry.ts = FactionsZ.Tracker.now()
    entry.read = false
    entry.text = FactionsZ.clipText(entry.text, FactionsZ.TEXT_MAX.request)

    while #b >= FactionsZ.MAIL_MAX_PER_BOX do
        local drop = 1
        for i = 1, #b do
            if b[i].read then drop = i; break end
        end
        table.remove(b, drop)
    end
    b[#b + 1] = entry
    return entry
end

function M.find(boxKey, id)
    local d = FactionsZ.Tracker.data()
    local b = prune(d, boxKey)
    if not b then return nil, nil end
    id = tonumber(id)
    for i, m in ipairs(b) do
        if m.id == id then return m, i end
    end
    return nil, nil
end

function M.remove(boxKey, id)
    local d = FactionsZ.Tracker.data()
    local m, index = M.find(boxKey, id)
    if not m then return false end
    table.remove(d.mail[boxKey], index)
    if #d.mail[boxKey] == 0 then d.mail[boxKey] = nil end
    return true
end

-- Seconds left on the 24h cooldown of a user (0 = free).
function M.cooldownRemaining(lower)
    local d = FactionsZ.Tracker.data()
    local untilTs = d.cooldown[lower]
    if not untilTs then return 0 end
    local left = untilTs - FactionsZ.Tracker.now()
    if left <= 0 then d.cooldown[lower] = nil; return 0 end
    return left
end

-- Pending join requests this user has sent, and whether one targets `key`.
function M.pendingFrom(lower, key)
    local d = FactionsZ.Tracker.data()
    local total, toKey = 0, false
    for boxKey, b in pairs(d.mail) do
        if string.sub(boxKey, 1, 2) == "f:" then
            for _, m in ipairs(b) do
                if m.kind == "request" and string.lower(tostring(m.from or "")) == lower then
                    total = total + 1
                    if boxKey == "f:" .. tostring(key) then toKey = true end
                end
            end
        end
    end
    return total, toKey
end

-- Invitations a faction has out right now (sent to personal boxes).
function M.invitesFrom(key, targetLower)
    local d = FactionsZ.Tracker.data()
    local total, toTarget = 0, false
    for boxKey, b in pairs(d.mail) do
        if string.sub(boxKey, 1, 2) == "u:" then
            for _, m in ipairs(b) do
                if m.kind == "invite" and m.fkey == key then
                    total = total + 1
                    if boxKey == "u:" .. tostring(targetLower) then toTarget = true end
                end
            end
        end
    end
    return total, toTarget
end

-- Everything the player can read: their own box plus, for an owner or officer
-- (`ownedKey` = the faction they manage), the faction box. Newest first.
function M.listFor(lower, ownedKey)
    local d = FactionsZ.Tracker.data()
    local items, unread = {}, 0
    local function collect(boxKey, label)
        local b = prune(d, boxKey)
        if not b then return end
        for _, m in ipairs(b) do
            items[#items + 1] = {
                box = label, id = m.id, kind = m.kind, from = m.from, fname = m.fname, fkey = m.fkey,
                text = m.text, ts = m.ts, read = m.read == true, pre = m.pre == true, by = m.approvedBy,
            }
            if not m.read then unread = unread + 1 end
        end
    end
    collect(M.userBox(lower), "me")
    if ownedKey then collect(M.factionBox(ownedKey), "faction") end
    table.sort(items, function(a, b) return (a.ts or 0) > (b.ts or 0) end)
    while #items > 60 do items[#items] = nil end
    return items, unread
end

function M.unread(lower, ownedKey)
    local _, unread = M.listFor(lower, ownedKey)
    return unread
end

function M.markAllRead(lower, ownedKey)
    local d = FactionsZ.Tracker.data()
    for _, boxKey in ipairs({ M.userBox(lower), ownedKey and M.factionBox(ownedKey) or nil }) do
        local b = d.mail[boxKey]
        if b then
            for _, m in ipairs(b) do m.read = true end
        end
    end
end
