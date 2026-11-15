-- ============================================================
-- FactionsZ_15_Notify.lua - Faction notices pushed to online members (server)
-- Mod: Factions Z | Build 42
--
-- One tiny "FactionNotice" packet per ONLINE member, only when something
-- happened (a member joined/left, the league changed, a badge was earned, an
-- officer was appointed). Nothing is polled and nothing goes to players who are
-- not in the faction. The client turns it into a toast.
-- ============================================================

if isClient() then return end

FactionsZ = FactionsZ or {}
FactionsZ.Notify = FactionsZ.Notify or {}
local N = FactionsZ.Notify

-- Kinds that produce a notice when they are written to a faction's history.
local NOTICED = {
    joined = true, left = true, promoted = true, demoted = true,
    officer_on = true, officer_off = true,
}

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
    local except = (kind == "joined") and string.lower(tostring(who or "")) or nil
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
