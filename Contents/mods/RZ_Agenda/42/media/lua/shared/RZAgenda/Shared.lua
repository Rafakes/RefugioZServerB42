--[[ RZAgenda/Shared.lua -------------------------------------------------------------------------

    Agenda de eventos dos jogadores: constantes, tipos, validacao e ajudantes PUROS (sem UI, sem
    rede), usados pelo servidor (que decide tudo) e pelo cliente (que so mostra e pede).

    Horario: todo evento guarda `start` em segundos de epoch (os.time()), que nao depende de fuso.
    Cada cliente mostra no relogio do proprio PC (os.date), entao quem esta em Brasilia ve o horario
    de Brasilia e quem esta em Portugal ve o de Portugal, para o mesmo evento.
]]

RZAgenda = RZAgenda or {}
local A = RZAgenda

A.MOD = "RZAgenda"

A.Commands = {
    -- cliente -> servidor
    Sync = "sync", Create = "create", Cancel = "cancel", Rsvp = "rsvp",
    SetOfficial = "setOfficial", Delete = "delete",
    -- servidor -> cliente
    Snapshot = "snapshot", Result = "result", Remind = "remind", Started = "started",
}

-- Tipos de evento (ordem do seletor). icon = RZUI.Icons; color = token do kit para a faixa de 3 px
-- (sempre junto do icone e do nome do tipo, nunca sozinha).
A.TYPES = {
    { id = "comercio",   icon = "coin",      color = "gold" },
    { id = "expedicao",  icon = "backpack",  color = "rarityRare" },
    { id = "pvp",        icon = "crosshair", color = "bronze" },
    { id = "corrida",    icon = "car",       color = "rarityEpic" },
    { id = "construcao", icon = "hammer",    color = "silver" },
    { id = "encontro",   icon = "users",     color = "rarityUncommon" },
    { id = "outro",      icon = "star_o",    color = "label" },
}
A.OFFICIAL_TYPE = { id = "oficial", icon = "megaphone", color = "accent" }

A.TYPE_BY_ID = {}
for i, t in ipairs(A.TYPES) do A.TYPE_BY_ID[t.id] = t; t.index = i end
A.TYPE_BY_ID[A.OFFICIAL_TYPE.id] = A.OFFICIAL_TYPE

function A.typeInfo(id)
    return A.TYPE_BY_ID[tostring(id or "")] or A.TYPE_BY_ID.outro
end

A.VISIBILITY = { "all", "faction" }

-- Limites fixos (os configuraveis estao em A.config()).
A.TITLE_MIN, A.TITLE_MAX = 3, 40
A.PLACE_MAX = 40
A.DESC_MAX = 160
A.DUR_MIN, A.DUR_MAX, A.DUR_STEP, A.DUR_DEFAULT = 30, 480, 30, 60
A.SLOTS = { 0, 2, 3, 4, 5, 6, 8, 10, 15, 20, 30, 50 }   -- 0 = sem limite
A.MIN_LEAD_SECONDS = 5 * 60          -- comeca no minimo daqui a 5 minutos
A.REMINDERS = { 30 * 60, 5 * 60 }    -- avisos a quem vai, antes do inicio
A.MAP_LEAD_SECONDS = 60 * 60         -- marcador no mapa desde 1 h antes ate o fim
A.WORLD_MAX = 40000                  -- coordenada maxima aceita (mapa vanilla ~20000)

function A.config()
    local sv = SandboxVars and SandboxVars.RZAgenda or {}
    local function num(v, d) v = tonumber(v); if v == nil then return d end; return v end
    return {
        maxActive = math.floor(num(sv.MaxActivePerPlayer, 3)),
        maxDays = math.floor(num(sv.MaxDaysAhead, 30)),
        cooldown = math.floor(num(sv.CreateCooldownMinutes, 10)) * 60,
        keepEnded = math.floor(num(sv.KeepEndedHours, 24)) * 3600,
        announce = sv.AnnounceStart ~= false,
    }
end

-- Texto ---------------------------------------------------------------------------------------

--- Tira caracteres de controle e espacos das pontas, junta espacos repetidos e corta no maximo.
function A.cleanText(s, maxLen)
    s = tostring(s or "")
    s = s:gsub("%c", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if maxLen and #s > maxLen then s = s:sub(1, maxLen):gsub("%s+$", "") end
    return s
end

-- Tempo ---------------------------------------------------------------------------------------

function A.eventEnd(e)
    if not e then return 0 end
    if e.finish then return e.finish end
    return (tonumber(e.start) or 0) + (tonumber(e.dur) or 0) * 60
end

--- "upcoming" | "soon" (menos de 1 h) | "live" | "ended"
function A.status(e, now)
    local s = tonumber(e.start) or 0
    if now >= A.eventEnd(e) and now >= s then return "ended" end
    if now >= s then return "live" end
    if s - now <= 3600 then return "soon" end
    return "upcoming"
end

--- Duracao curta: "2d 03h", "1h 05m", "12m".
function A.formatDuration(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    local d = math.floor(seconds / 86400)
    local h = math.floor((seconds % 86400) / 3600)
    local m = math.floor((seconds % 3600) / 60)
    if d > 0 then return string.format("%dd %02dh", d, h) end
    if h > 0 then return string.format("%dh %02dm", h, m) end
    return string.format("%dm", math.max(1, m))
end

--- Chave "AAAA-MM-DD" do dia local de um epoch.
function A.dayKey(epoch)
    local ok, t = pcall(os.date, "*t", epoch)
    if not ok or not t then return "" end
    return string.format("%04d-%02d-%02d", t.year, t.month, t.day)
end

-- Visibilidade --------------------------------------------------------------------------------

--- viewer = { username, faction, admin }
function A.canSee(e, viewer)
    if not e then return false end
    if e.vis ~= "faction" then return true end
    if viewer.admin then return true end
    if e.owner and e.owner == viewer.username then return true end
    return e.faction ~= nil and e.faction ~= "" and e.faction == viewer.faction
end

-- Validacao (servidor) ------------------------------------------------------------------------

local function inList(list, v)
    for _, x in ipairs(list) do if x == v then return true end end
    return false
end

--- Confere um pedido de criacao. Devolve (evento limpo, nil) ou (nil, chave do erro).
--- `now` = os.time() do servidor; `cfg` = A.config().
function A.validate(args, now, cfg)
    if type(args) ~= "table" then return nil, "Err_Invalid" end
    local title = A.cleanText(args.title, A.TITLE_MAX)
    if #title < A.TITLE_MIN then return nil, "Err_Title" end
    local typeId = tostring(args.type or "")
    if not A.TYPE_BY_ID[typeId] or typeId == A.OFFICIAL_TYPE.id then return nil, "Err_Type" end
    local start = math.floor(tonumber(args.start) or 0)
    if start < now + A.MIN_LEAD_SECONDS - 60 then return nil, "Err_TooSoon" end
    if start > now + cfg.maxDays * 86400 then return nil, "Err_TooFar" end
    local dur = math.floor(tonumber(args.dur) or A.DUR_DEFAULT)
    if dur < A.DUR_MIN or dur > A.DUR_MAX then return nil, "Err_Duration" end
    local x, y, z = tonumber(args.x), tonumber(args.y), tonumber(args.z) or 0
    if not x or not y or x < 0 or y < 0 or x > A.WORLD_MAX or y > A.WORLD_MAX then return nil, "Err_Place" end
    local vis = tostring(args.vis or "all")
    if not inList(A.VISIBILITY, vis) then return nil, "Err_Invalid" end
    local slots = math.floor(tonumber(args.slots) or 0)
    if not inList(A.SLOTS, slots) then return nil, "Err_Invalid" end
    return {
        title = title,
        place = A.cleanText(args.place, A.PLACE_MAX),
        desc = A.cleanText(args.desc, A.DESC_MAX),
        type = typeId,
        start = start,
        dur = dur,
        x = math.floor(x), y = math.floor(y), z = math.max(0, math.min(31, math.floor(z))),
        vis = vis,
        slots = slots,
    }, nil
end

-- Participacao --------------------------------------------------------------------------------

function A.countKeys(t)
    local n = 0
    if t then for _ in pairs(t) do n = n + 1 end end
    return n
end

--- Lista ordenada (A-Z, sem diferenciar caixa) dos nomes de um conjunto { nome = true }.
function A.sortedNames(set)
    local out = {}
    if set then for name in pairs(set) do out[#out + 1] = tostring(name) end end
    table.sort(out, function(a, b) return a:lower() < b:lower() end)
    return out
end

--- Vagas cheias? (quem ja vai continua podendo ficar)
function A.isFull(e)
    local slots = tonumber(e.slots) or 0
    return slots > 0 and A.countKeys(e.going) >= slots
end
