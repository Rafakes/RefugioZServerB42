-- ============================================================
-- FactionsZ_15_Notify.lua - Faction notices pushed to online members (server)
-- Mod: Factions Z | Build 42
--
-- One tiny "FactionNotice" packet per ONLINE member, only when something
-- happened (a member joined/left, the league changed, a badge was earned, an
-- officer was appointed, a weekly goal or a season ended, a prize is waiting).
-- Nothing is polled and nothing goes to players who are not in the faction.
-- The client turns it into a toast.
-- ============================================================

if isClient() then return end

FactionsZ = FactionsZ or {}
FactionsZ.Notify = FactionsZ.Notify or {}
local N = FactionsZ.Notify

-- Kinds that produce a notice when they are written to a faction's history.
local NOTICED = {
    joined = true, left = true, promoted = true, demoted = true,
    officer_on = true, officer_off = true,
    goal_set = true, goal_off = true, goal_done = true, week_end = true, season = true,
    deposit = true, slot = true,
    prize_set = true, prize_off = true, prize_end = true, weekly_prize = true,
}

-- Kinds whose notice skips the member the event is about (they get their own text).
local SKIP_SUBJECT = { joined = true, goal_done = true }

-- One notice to one online player (a prize, a goal reached).
function N.toPlayer(player, payload)
    if player and sendServerCommand then sendServerCommand(player, FactionsZ.MODULE, "FactionNotice", payload) end
end

-- Sends `payload` to every online member of faction `key` (except `exceptLower`).
function N.toFaction(key, payload, exceptLower)
    if not (FactionsZ.Roster and getOnlinePlayers and sendServerCommand) then return 0 end
    local entry = FactionsZ.Roster.read().byKey[key]
    local players = getOnlinePlayers()
    if not (entry and players) then return 0 end
    local sent = 0
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then
            local lower = string.lower(tostring(p:getUsername() or ""))
            if entry.memberSet[lower] and lower ~= exceptLower then
                sendServerCommand(p, FactionsZ.MODULE, "FactionNotice", payload)
                sent = sent + 1
            end
        end
    end
    return sent
end

-- Called by Tracker.addHistory for every event.
function N.event(key, kind, who)
    if not NOTICED[kind] then return end
    -- The newcomer does not need to be told that they joined.
    local except = SKIP_SUBJECT[kind] and string.lower(tostring(who or "")) or nil
    -- A deposit is "name:amount": the depositor already got the result of the action.
    if kind == "deposit" then except = string.lower(tostring(who or ""):match("^(.-):") or "") end
    N.toFaction(key, { kind = kind, who = tostring(who or "") }, except)
end

-- Earned badges: one notice, however many were earned in the same pass.
function N.achievements(key, ids)
    if not ids or #ids == 0 then return end
    if #ids == 1 then
        N.toFaction(key, { kind = "achievement", who = ids[1] })
    else
        N.toFaction(key, { kind = "achievements", who = tostring(#ids) })
    end
end

print("[FactionsZ] FactionsZ_15_Notify.lua carregado.")
