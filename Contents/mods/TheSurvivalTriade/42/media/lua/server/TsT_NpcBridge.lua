-- ============================================================
-- TsT_NpcBridge.lua - Credits NPC kills to hunt missions
-- Mod: The Survival Triade | Build 42
--
-- A mission whose kill objective targets NPCs (objectives.killTarget = "npc",
-- see TsT_Missions.lua) counts hostile NPCs of the NPCZ mod instead of
-- zombies. NPCZ already tells the world when one of its NPCs dies and who
-- killed them (NPCZ.API.listen -> "died" { killer }); this file listens for
-- that and hands the kill to TsT.MissionManager.contribuirKillMissao.
--
-- Only NPCZ's public API is used, and nothing in NPCZ is changed. Without
-- NPCZ (not installed, or disabled) this file does nothing: hunt missions
-- then simply never progress, everything else is unaffected.
--
-- Which NPCs count: the same ones NPCZ itself counts as kills - event NPCs
-- marked meta.bandit. An outpost's keeper or a hired mercenary never counts,
-- so nobody completes a hunt by shooting their own people.
-- ============================================================

if isClient() then return end

TsT = TsT or {}
TsT.NpcBridge = TsT.NpcBridge or {}
local Bridge = TsT.NpcBridge

local REGISTER_MAX_ATTEMPTS = 10
local registerAttempts = 0

local function findPlayer(username)
    username = tostring(username or "")
    if username == "" then return nil end

    local found = nil
    pcall(function()
        local list = getOnlinePlayers and getOnlinePlayers() or nil
        if list then
            for i = 0, list:size() - 1 do
                local player = list:get(i)
                if player and player:getUsername() == username then found = player end
            end
        end
    end)
    if found then return found end

    -- Singleplayer has no online list.
    pcall(function()
        local player = getSpecificPlayer and getSpecificPlayer(0) or nil
        if player and player:getUsername() == username then found = player end
    end)
    return found
end

-- Where the NPC died, for missions with a kill zone. NPCZ reports where the
-- body stands; if it cannot (the body is already gone), the killer's own
-- position stands in for it.
local function deathPosition(record, player)
    local x, y, z = nil, nil, nil
    pcall(function()
        local a, b, c = NPCZ.API.position(record)
        if type(a) == "table" then
            x, y, z = tonumber(a.x), tonumber(a.y), tonumber(a.z)
        else
            x, y, z = tonumber(a), tonumber(b), tonumber(c)
        end
    end)
    if not x or not y then
        pcall(function()
            x, y, z = player:getX(), player:getY(), player:getZ()
        end)
    end
    return x, y, z
end

function Bridge.onNpcEvent(event, record, detail)
    if event ~= "died" then return end
    if type(record) ~= "table" or type(detail) ~= "table" then return end
    if not detail.killer then return end
    if not (type(record.meta) == "table" and record.meta.bandit == true) then return end
    if not (TsT.MissionManager and TsT.MissionManager.contribuirKillMissao) then return end

    local player = findPlayer(detail.killer)
    if not player then return end
    local x, y, z = deathPosition(record, player)
    TsT.MissionManager.contribuirKillMissao(player, 1, x, y, "npc", z)
end

-- NPCZ may load after this file (mod order is not ours to decide), so the
-- listener is registered as soon as its API shows up. The flag lives on the
-- shared table, not in a local: reloading this file must not register a
-- second listener and count every kill twice. The listener itself looks
-- Bridge.onNpcEvent up at call time, so a reload still updates the logic.
local function tryRegister()
    if Bridge.registered then return true end
    if not (NPCZ and NPCZ.API and NPCZ.API.listen) then return false end
    local ok, accepted = pcall(NPCZ.API.listen, function(event, record, detail)
        TsT.NpcBridge.onNpcEvent(event, record, detail)
    end)
    if ok and accepted == true then
        Bridge.registered = true
        print("[TsT] Ponte com NPCZ ativa: mortes de NPCs hostis contam para missoes de cacada.")
    end
    return Bridge.registered == true
end

local function retryRegister()
    registerAttempts = registerAttempts + 1
    if tryRegister() or registerAttempts >= REGISTER_MAX_ATTEMPTS then
        Events.EveryOneMinute.Remove(retryRegister)
        if not Bridge.registered then
            print("[TsT] NPCZ nao encontrado: missoes de cacada de NPC ficam sem progresso.")
        end
    end
end

if not tryRegister() then
    Events.EveryOneMinute.Add(retryRegister)
end
