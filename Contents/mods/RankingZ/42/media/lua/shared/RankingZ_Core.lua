-- ============================================================
-- RankingZ_Core.lua - Namespace, provider registry and category metadata
-- Mod: Ranking Z | Build 42
--
-- Shared file: loads on client AND server.
--  * Server side registers providers (the actual data sources).
--  * Client side only reads the category metadata to build tabs/labels.
--
-- [WORKSHOP-SPLIT] This file must stay free of any TsT reference. Every
-- TsT-specific data source lives in server/RankingZ_TsT_Bridge.lua and reaches
-- the core exclusively through registerProvider(). See RankingZ.CompositeParts
-- below for the only place a TsT provider id is named outside the bridge, and
-- the note attached to it.
-- ============================================================

RankingZ = RankingZ or {}

RankingZ.SCHEMA_ID = "rz1"
RankingZ.MODULE = "RankingZ"

-- Rows sent to a client per request. The requesting player's own row is always
-- appended when they fall outside the cut, so a big server never turns the
-- leaderboard into a large packet.
RankingZ.MAX_ROWS = 50

-- Per (player, command) throttle, mirroring TheSurvivalTriade's own router:
-- stops a modified client from spamming requests that each rebuild rankings.
RankingZ.COMMAND_COOLDOWN_MS = 500

-- ============================================================
-- Admin stat editor (RankingZ_UI_AdminWindow.lua on the client,
-- "RequestAdminStats"/"AdminSetStats" in RankingZ_Server.lua)
--
-- Lets staff fix a "current life" ranking value (kills/hours) after a death
-- that shouldn't have counted (e.g. a bug), without touching the engine's own
-- per-character counters. The client-side check only hides the button - the
-- server re-checks every request against this same table, which is the one
-- that actually matters.
-- ============================================================
RankingZ.ADMIN_ACCESS_LEVELS = { Admin = true, Moderator = true, Overseer = true, GM = true }

-- Case-insensitive membership test for the table above. The engine does not
-- always hand the access level out with the same capitalisation ("Admin" from
-- IsoPlayer:getAccessLevel(), "admin" from some of the globals), so comparing
-- the raw string against the table silently answers "not staff" for a real
-- admin. Both gates (client button, server request) go through here so they
-- can never disagree.
function RankingZ.isAdminAccessLevel(level)
    if level == nil then return false end
    local wanted = string.lower(tostring(level))
    for name in pairs(RankingZ.ADMIN_ACCESS_LEVELS) do
        if string.lower(name) == wanted then return true end
    end
    return false
end

-- Upper bound accepted from the admin editor, so a typo (or a modified client
-- skipping the UI entirely) cannot wedge an unusable number into the store.
RankingZ.ADMIN_STAT_MAX = 100000

-- Server-side cache of provider results. Thirty players opening the window at
-- the same time then costs ONE rebuild instead of thirty.
RankingZ.CACHE_TTL_MS = 10000

-- How long the client reuses a bundle it already has.
--
-- One request returns EVERY tab at once, so switching tabs costs no traffic at
-- all - the expensive half of the work (collecting provider data) is shared
-- between the tabs anyway, and this turns "one command per tab click" into "one
-- command per window opening". Reopening the window inside this window of time
-- reuses what is already in memory instead of asking again.
RankingZ.BUNDLE_TTL_MS = 30000

-- ============================================================
-- File export (RankingZ_Export.lua, server-only)
--
-- Writes the full leaderboards to disk periodically so an external tool (this
-- server's website) can read them without ever talking to the game server
-- directly - the site pulls the file over SFTP on its own schedule, the mod
-- never pushes anything anywhere. See RankingZ_Export.lua for the format.
-- ============================================================

-- Kill switch: set to false to stop writing the file without removing the
-- export module.
RankingZ.EXPORT_ENABLED = true

-- Rows written per category. Separate from RankingZ.MAX_ROWS (the in-game
-- window's cap): the file is read by a website that may want more than the
-- top 50 shown in-game, and it costs nothing extra to store since the export
-- only runs every few minutes, not per player action.
RankingZ.EXPORT_MAX_ROWS = 200

-- ============================================================
-- Provider registry
--
-- A provider is a bulk data source:
--     fn() -> { [identityKey] = { username = <string>, value = <number> } }
--
-- Bulk (not per-player) on purpose: every source we have is already a
-- server-wide table, so one call covers the whole leaderboard.
--
-- `availableFn` is optional and answers "can this provider produce data right
-- now?". Categories whose provider is unavailable are hidden from the UI, which
-- is exactly how the TsT-dependent tabs disappear in a build without the bridge
-- without the core knowing TsT ever existed.
-- ============================================================

RankingZ.providers = {}

function RankingZ.registerProvider(id, fn, availableFn)
    if type(id) ~= "string" or type(fn) ~= "function" then return false end
    RankingZ.providers[id] = { fn = fn, availableFn = availableFn }
    return true
end

function RankingZ.isProviderAvailable(id)
    local provider = RankingZ.providers[id]
    if not provider then return false end
    if not provider.availableFn then return true end
    local ok, result = pcall(provider.availableFn)
    return ok and result == true
end

function RankingZ.callProvider(id)
    local provider = RankingZ.providers[id]
    if not provider then return {} end
    local ok, result = pcall(provider.fn)
    if not ok or type(result) ~= "table" then
        print("[RankingZ] ERRO ao coletar provider '" .. tostring(id) .. "': " .. tostring(result))
        return {}
    end
    return result
end

-- ============================================================
-- Categories (one per tab)
--
-- `requires` names the provider that feeds the tab. A category whose provider
-- is not registered/available is simply not offered to the client.
-- `kind` drives client-side formatting only.
-- ============================================================

RankingZ.Categories = {
    {
        id = "geral",
        composite = true,
        requires = nil,
        -- Shown as a single 0-1000 rating rather than the raw components. It is
        -- measured against the server leader, so it still moves when somebody
        -- else raises the bar - but zero progress always scores zero.
        kind = "score",
        tabKey = "UI_RankingZ_Tab_Geral",          tabFallback = "Top",
        titleKey = "UI_RankingZ_Title_Geral",      titleFallback = "Top Jogadores",
        tooltipKey = "UI_RankingZ_Tooltip_Geral",
        tooltipFallback = "Pontuacao de 0 a 1000: 70% pela sua Fama Total comparada a do lider do servidor, mais 30% pelo seu Tempo de Sobrevivencia comparado ao maior. Sem fama e sem tempo, a pontuacao e 0. A fama nunca reseta; o tempo reseta quando o personagem morre.",
    },
    {
        id = "fama",
        requires = "fama_tst",
        kind = "int",
        tabKey = "UI_RankingZ_Tab_Fama",           tabFallback = "Fama",
        titleKey = "UI_RankingZ_Title_Fama",       titleFallback = "Fama Total",
        tooltipKey = "UI_RankingZ_Tooltip_Fama",
        tooltipFallback = "Fama somada de todas as especializacoes. Nao reseta quando o personagem morre.",
    },
    {
        id = "missoes",
        requires = "missoes_tst",
        kind = "int",
        tabKey = "UI_RankingZ_Tab_Missoes",        tabFallback = "Missoes",
        titleKey = "UI_RankingZ_Title_Missoes",    titleFallback = "Missoes Concluidas",
        tooltipKey = "UI_RankingZ_Tooltip_Missoes",
        tooltipFallback = "Total de missoes concluidas somando o trajeto de Sobrevivente e todas as especializacoes. Nao reseta quando o personagem morre.",
    },
    {
        id = "kills",
        requires = "kills_run",
        kind = "int",
        tabKey = "UI_RankingZ_Tab_Kills",          tabFallback = "Zumbis",
        titleKey = "UI_RankingZ_Title_Kills",      titleFallback = "Zumbis Mortos (vida atual)",
        tooltipKey = "UI_RankingZ_Tooltip_Kills",
        tooltipFallback = "Zumbis mortos pelo personagem atual. Zera quando o personagem morre.",
    },
    {
        -- Fed by server/RankingZ_NPCZ_Bridge.lua. Without the NPCZ mod (or
        -- with its event system switched off) the provider is unavailable
        -- and the tab is simply not offered.
        id = "npcs",
        requires = "npcz_event_kills",
        kind = "int",
        tabKey = "UI_RankingZ_Tab_NPCs",           tabFallback = "NPCs",
        titleKey = "UI_RankingZ_Title_NPCs",       titleFallback = "NPCs Hostis Eliminados",
        tooltipKey = "UI_RankingZ_Tooltip_NPCs",
        tooltipFallback = "NPCs hostis dos eventos de NPC eliminados (bandidos e o lider do bando). NPCs dos postos avancados e outros NPCs NAO contam. A morte vai para quem deu o ultimo golpe ou tiro. Nao zera quando o personagem morre.",
    },
    {
        -- Fed by server/RankingZ_Local_Bridge.lua (Survivor Shop: mercado +
        -- Comercio Local). Without that mod the provider is unavailable and the tab hides.
        id = "comercio",
        requires = "comercio_vendas",
        kind = "money",
        tabKey = "UI_RankingZ_Tab_Comercio",       tabFallback = "Comercio",
        titleKey = "UI_RankingZ_Title_Comercio",   titleFallback = "Maiores Comerciantes",
        tooltipKey = "UI_RankingZ_Tooltip_Comercio",
        tooltipFallback = "Dinheiro recebido com vendas no Survivor Shop (anuncios, pedidos e lojas dos jogadores). Conta o que entrou para o dono, sem a taxa. Nao zera quando o personagem morre.",
    },
    {
        id = "tempo",
        requires = "horas_run",
        kind = "hours",
        tabKey = "UI_RankingZ_Tab_Tempo",          tabFallback = "Tempo",
        titleKey = "UI_RankingZ_Title_Tempo",      titleFallback = "Tempo de Sobrevivencia (vida atual)",
        tooltipKey = "UI_RankingZ_Tooltip_Tempo",
        tooltipFallback = "Horas sobrevividas pelo personagem atual. Zera quando o personagem morre.",
    },
}

-- Composition of the "geral" (Top Jogadores) ranking.
--
-- Each component is scored as a fraction of the SERVER LEADER's value, then
-- weighted, giving 0..1 which ships as 0..1000 points.
--
-- Why not a plain "fama + N x horas" sum: fame has no ceiling (repeatable
-- dailies keep feeding it) while survival hours are capped by how long a
-- character actually lives, so fixed constants would need recalibrating as the
-- server matures and would let idle survival time outweigh active play.
-- Measuring against the current leader is self-calibrating - the yardstick
-- grows with the server.
--
-- Why not percentiles (the previous approach): a percentile only encodes your
-- POSITION, so the sole player on a fresh server scored 1000 with zero fame and
-- zero hours. Against the leader, zero progress scores zero.
--
-- [WORKSHOP-SPLIT] This is the ONE spot outside the bridge that names a
-- TsT-backed provider id, and it is inert data: when the bridge is gone the
-- "fama_tst" part is dropped and the remaining weights are renormalized
-- automatically (see RankingZ_Server.lua). Removing the entry by hand is
-- optional cleanup, not a requirement, for the Lite build.
RankingZ.CompositeParts = {
    { categoryId = "fama",  providerId = "fama_tst",  weight = 0.70 },
    { categoryId = "tempo", providerId = "horas_run", weight = 0.30 },
}

function RankingZ.getCategoryById(id)
    for _, category in ipairs(RankingZ.Categories) do
        if category.id == id then return category end
    end
    return nil
end

-- Shared ordering so the client and the server never disagree about ties.
function RankingZ.sortEntries(list)
    table.sort(list, function(a, b)
        local av, bv = a.value or 0, b.value or 0
        if av == bv then
            return tostring(a.username or "") < tostring(b.username or "")
        end
        return av > bv
    end)
    return list
end

-- ============================================================
-- Formatting (client-facing, kept here so both sides agree)
-- ============================================================

function RankingZ.formatHours(hours)
    hours = math.floor(tonumber(hours) or 0)
    if hours < 24 then return hours .. "h" end
    local days = math.floor(hours / 24)
    local rest = hours % 24
    if rest == 0 then return days .. "d" end
    return days .. "d " .. rest .. "h"
end

-- Percentile score (0..1) rendered as a 0-1000 rating. Scaled on the server so
-- the payload carries an integer instead of a float.
RankingZ.SCORE_SCALE = 1000

function RankingZ.formatValue(kind, value)
    if kind == "hours" then return RankingZ.formatHours(value) end
    if kind == "score" then
        return tostring(math.floor(tonumber(value) or 0)) .. " " ..
            RankingZ.txt("UI_RankingZ_Points", "pts")
    end
    if kind == "money" then return "$" .. tostring(math.floor(tonumber(value) or 0)) end
    return tostring(math.floor(tonumber(value) or 0))
end

-- Is a mod active in the CURRENT Lua environment?
--
-- Needed because a failed require() is logged by the engine and flags the whole
-- mod with "[ERRORS]" in the pause-menu mod list, even when the call is wrapped
-- in pcall. Asking first means we never attempt a require that cannot succeed.
--
-- Returns true/false, or nil when it cannot be determined - callers should treat
-- nil as "go ahead and try".
function RankingZ.isModActive(modId)
    if not getActivatedMods then return nil end
    local ok, result = pcall(function()
        local mods = getActivatedMods()
        if not mods then return nil end
        for i = 0, mods:size() - 1 do
            if mods:get(i) == modId then return true end
        end
        return false
    end)
    if not ok then return nil end
    return result
end

-- ============================================================
-- Minimal JSON string escaping - shared by every file export
-- (RankingZ_Export.lua, RankingZ_WorldExport.lua).
--
-- Not a generic JSON encoder: each export builds a fixed document shape by
-- hand with table.concat, so the only thing that needs real escaping is
-- player-controlled text (usernames). Numeric fields are always produced by
-- RankingZ code itself (never raw user input), so numbers never need quoting
-- or NaN/Infinity handling.
-- ============================================================
local JSON_ESCAPES = {
    ['\\'] = '\\\\', ['"'] = '\\"',
    ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t',
    ['\b'] = '\\b', ['\f'] = '\\f',
}

function RankingZ.jsonString(value)
    local s = tostring(value or "")
    s = s:gsub('[\\"\n\r\t\b\f]', JSON_ESCAPES)
    -- Any other control character is stripped rather than escaped as \u00XX:
    -- legitimate text never contains them, and it keeps this encoder from
    -- needing a full \u escape table.
    s = s:gsub("%c", "")
    return '"' .. s .. '"'
end

function RankingZ.txt(key, fallback)
    if getText and key then
        local value = getText(key)
        if value and value ~= "" and value ~= key then return value end
    end
    return fallback
end
