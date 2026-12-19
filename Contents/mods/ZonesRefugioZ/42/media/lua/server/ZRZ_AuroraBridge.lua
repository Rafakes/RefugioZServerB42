-- Zones Refugio Z - ponte com o Aurora_Data_B42 (preservar areas no wipe).
--
-- O Aurora grava as safehouses vanilla em Aurora_Data/Servidor/safehouses.txt
-- (desde o 42.23, dentro de Zomboid/mod_storage/aurora_data_b42/), e o wipe
-- do painel do Aurora preserva essas areas. Os outposts e os pontos de
-- comercio nao sao safehouses, entao nao apareciam ali e o wipe apagava o
-- que estava construido neles.
--
-- Esta ponte acrescenta ao mesmo arquivo uma linha por area de:
--   * outpost com dono (claim)  -> titulo "[Outpost] Nome"
--   * ponto de comercio         -> titulo "[Comercio] Nome"
--   * provedores registrados    -> ZRZ.AuroraBridge.registerProvider(...)
-- Outpost com dono sai com owner = fundador da faccao e players = membros
-- (como uma safehouse de jogador) e uma linha extra "(raio)" que cobre o raio
-- do gerador/captura; o resto sai com owner = "ZonesRefugioZ". O formato e o do Aurora: ";" separa,
-- texto entre aspas, x2 = x + w (como SafeHouse:getX2()), lastVisited = agora.
--
-- mod_storage (42.23): getFileWriter grava na pasta do mod dono da funcao Lua
-- MAIS INTERNA que o chama. Por isso a ponte nunca chama getFileWriter: toda
-- gravacao passa pela funcao Files.write do proprio Aurora, e o arquivo cai
-- na pasta dele.
--
--   1. Embrulho: quando o Aurora vai gravar safehouses.txt, o texto dele
--      recebe as nossas linhas antes de chegar ao Files.write original.
--   2. Conferencia (EveryTenMinutes): se as nossas areas mudaram, se o
--      embrulho ainda nao pode acrescentar nada (estado carregando) ou se
--      passou REFRESH_MS, regrava o arquivo inteiro pelo Files.write do
--      Aurora: as safehouses (no mesmo formato do Aurora) + as nossas.
--
-- Sem o Aurora ativo, nada e feito.

if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._auroraBridgeLoaded then return end
ZRZ._auroraBridgeLoaded = true

ZRZ.AuroraBridge = ZRZ.AuroraBridge or {}
local Bridge = ZRZ.AuroraBridge

Bridge.AURORA_MOD_ID = "Aurora_Data_B42"
Bridge.AURORA_FILE = "Servidor/safehouses.txt"            -- como o Aurora chama Files.write
Bridge.OWNER = "ZonesRefugioZ"
Bridge.COLUMNS = { "title", "owner", "x", "x2", "y", "y2", "w", "h", "lastVisited", "players" }
Bridge.KEY_COLUMNS = 8                                      -- title..h: o que identifica a linha
Bridge.REFRESH_MS = 6 * 60 * 60 * 1000                      -- renova lastVisited nesse intervalo

local providers = {}          -- name -> fn() -> areas, ready
local providerOrder = {}
local auroraWrite = nil       -- Files.write original do Aurora
local wrapped = false
local warnedNoWriter = false
local auroraActive = nil
local lastSignature = nil     -- chaves das nossas linhas na ultima gravacao
local lastWriteAt = 0

-- ---------------------------------------------------------------- formato

-- Igual ao Csv.cell do Aurora: texto entre aspas, '"' -> "''", ';' -> ','.
local function cell(value)
    if value == nil then return "" end
    if type(value) == "string" then
        local escaped = value:gsub('"', "''"):gsub(";", ",")
        return '"' .. escaped .. '"'
    end
    return tostring(value)
end

local function line(row)
    local cells = {}
    for i = 1, #Bridge.COLUMNS do cells[i] = cell(row[Bridge.COLUMNS[i]]) end
    return table.concat(cells, ";") .. "\n"
end

function Bridge.header()
    return table.concat(Bridge.COLUMNS, ";") .. "\n"
end

local function rowKey(text)
    local parts, n = {}, 0
    for part in (tostring(text):gsub("\n$", "") .. ";"):gmatch("([^;]*);") do
        n = n + 1
        if n > Bridge.KEY_COLUMNS then break end
        parts[n] = part
    end
    return table.concat(parts, ";")
end

--- Retangulo inclusivo de tiles -> linha no formato do Aurora.
function Bridge.formatRow(title, rect, now)
    local x1 = math.floor(tonumber(rect.x1) or 0)
    local y1 = math.floor(tonumber(rect.y1) or 0)
    local x2 = math.floor(tonumber(rect.x2) or x1)
    local y2 = math.floor(tonumber(rect.y2) or y1)
    if x1 > x2 then x1, x2 = x2, x1 end
    if y1 > y2 then y1, y2 = y2, y1 end
    local w = x2 - x1 + 1
    local h = y2 - y1 + 1
    -- owner/members opcionais: outpost com dono usa o fundador da faccao, para
    -- a linha ficar igual a de uma safehouse de jogador.
    local owner = tostring(rect.owner or "")
    if owner == "" then owner = Bridge.OWNER end
    local names, seen = { owner }, { [string.lower(owner)] = true }
    for _, name in ipairs(type(rect.members) == "table" and rect.members or {}) do
        name = tostring(name or "")
        if name ~= "" and not seen[string.lower(name)] then
            seen[string.lower(name)] = true
            names[#names + 1] = name
        end
    end
    return line({
        title = tostring(title or ""),
        owner = owner,
        x = x1, x2 = x1 + w,
        y = y1, y2 = y1 + h,
        w = w, h = h,
        lastVisited = now,
        players = "Players(" .. table.concat(names, ", ") .. ")",
    })
end

-- ---------------------------------------------------------------- areas

function Bridge.registerProvider(name, fn)
    name = tostring(name or "")
    if name == "" or type(fn) ~= "function" then return false end
    if not providers[name] then providerOrder[#providerOrder + 1] = name end
    providers[name] = fn
    lastSignature = nil
    return true
end

-- So outposts com dono (claim de uma faccao): o que foi construido num
-- outpost livre nao e de ninguem e pode sair no wipe.
local function isClaimed(runtimes, id)
    local runtime = runtimes[id]
    return type(runtime) == "table" and runtime.status == "owned"
        and runtime.ownerFactionId ~= nil and tostring(runtime.ownerFactionId) ~= ""
end

-- O retangulo "areas" do outpost e so a zona desenhada; o gerador e procurado
-- num quadrado de generatorRadius em volta do centro, a captura usa
-- captureRadius, e o que o dono constroi fica nessa volta. Sem esta linha o
-- wipe apagava o gerador e a construcao que ficavam fora do retangulo.
local function outpostReach(def, runtime)
    local center = type(def.center) == "table" and def.center or nil
    local cx, cy = tonumber(center and center.x), tonumber(center and center.y)
    if not cx or not cy then return nil end
    local radius = math.max(tonumber(def.generatorRadius) or 20, tonumber(def.captureRadius) or 25)
    radius = math.floor(math.min(math.max(radius, 1), 200))
    cx, cy = math.floor(cx), math.floor(cy)
    local x1, y1, x2, y2 = cx - radius, cy - radius, cx + radius, cy + radius
    -- Gerador vinculado fora do raio (relink antigo): estica para cobri-lo.
    local gen = type(runtime) == "table" and type(runtime.generator) == "table" and runtime.generator or nil
    local gx, gy = tonumber(gen and gen.x), tonumber(gen and gen.y)
    if gen and gen.linked and gx and gy and math.abs(gx - cx) <= 200 and math.abs(gy - cy) <= 200 then
        gx, gy = math.floor(gx), math.floor(gy)
        x1, y1 = math.min(x1, gx - 2), math.min(y1, gy - 2)
        x2, y2 = math.max(x2, gx + 2), math.max(y2, gy + 2)
    end
    return { x1 = x1, y1 = y1, x2 = x2, y2 = y2 }
end

-- Fundador (ou primeiro membro) da faccao dona + membros. Devolve false se a
-- lista de faccoes ainda nao carregou; nil se nao achou ninguem (usa OWNER).
local function outpostOwner(runtime)
    local faction = ZRZ.Outposts and ZRZ.Outposts.Faction or nil
    if not faction or not faction.resolveById then return nil, nil end
    if faction.canQuery and not faction.canQuery() then return false, nil end
    local ok, info = pcall(faction.resolveById, runtime.ownerFactionId)
    if not ok or type(info) ~= "table" then return nil, nil end
    local members = type(info.members) == "table" and info.members or {}
    local owner = tostring(info.founder or "")
    if owner == "" then owner = tostring(members[1] or "") end
    if owner == "" then return nil, nil end
    return owner, members
end

local function outpostAreas()
    local out = {}
    local server = ZRZ.Outposts and ZRZ.Outposts.Server or nil
    if not server or not server.isReady or not server.isReady() then return out, false end
    if not server.getRuntimeStates then return out, false end
    local defs = server.getDefinitions() or {}
    local runtimes = server.getRuntimeStates() or {}
    local ids = {}
    for id in pairs(defs) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
    for _, id in ipairs(ids) do
        local def = defs[id]
        if type(def) == "table" and def.enabled ~= false and type(def.areas) == "table"
            and isClaimed(runtimes, id) then
            local title = "[Outpost] " .. tostring(def.name or id)
            local owner, members = outpostOwner(runtimes[id])
            if owner == false then return out, false end   -- faccoes ainda carregando
            local function add(t, rect)
                out[#out + 1] = { title = t, x1 = rect.x1, y1 = rect.y1, x2 = rect.x2, y2 = rect.y2, owner = owner, members = members }
            end
            for _, rect in ipairs(def.areas) do add(title, rect) end
            local reach = outpostReach(def, runtimes[id])
            if reach then add(title .. " (raio)", reach) end
        end
    end
    return out, true
end

local function commerceAreas()
    local out = {}
    local source = ZRZ.Commerce and ZRZ.Commerce.ZONE_SOURCE_STALL or nil
    if not source or not ZRZ.API or not ZRZ.API.getZonesBySource then return out, true end
    if not ZRZ.Server or not ZRZ.Server.isReady or not ZRZ.Server.isReady() then return out, false end
    local zones = ZRZ.API.getZonesBySource(source) or {}
    table.sort(zones, function(a, b) return tostring(a.id) < tostring(b.id) end)
    for _, zone in ipairs(zones) do
        for _, rect in ipairs(zone.areas or {}) do
            out[#out + 1] = { title = "[Comercio] " .. tostring(zone.name or zone.id), x1 = rect.x1, y1 = rect.y1, x2 = rect.x2, y2 = rect.y2 }
        end
    end
    return out, true
end

Bridge.registerProvider("outposts", outpostAreas)
Bridge.registerProvider("commerce", commerceAreas)

--- Nossas linhas (texto), assinatura (sem lastVisited) e se tudo ja carregou.
function Bridge.buildRows(now)
    local lines, keys, complete = {}, {}, true
    for _, name in ipairs(providerOrder) do
        local ok, areas, ready = pcall(providers[name])
        if not ok then
            ZRZ.log("WARN", "AuroraBridge: provedor " .. name .. " falhou: " .. tostring(areas))
            complete = false
        else
            if ready == false then complete = false end
            for _, area in ipairs(type(areas) == "table" and areas or {}) do
                local text = Bridge.formatRow(area.title, area, now)
                lines[#lines + 1] = text
                keys[#keys + 1] = rowKey(text)
            end
        end
    end
    return lines, table.concat(keys, "\n"), complete
end

-- ---------------------------------------------------------------- safehouses

-- Mesmo texto que Snapshots.saveSafehouses do Aurora produz (sem cabecalho).
local function memberList(owner, players)
    local names = { owner }
    if players then
        for i = 0, players:size() - 1 do
            local name = players:get(i)
            if name ~= owner then names[#names + 1] = name end
        end
    end
    return "Players(" .. table.concat(names, ", ") .. ")"
end

function Bridge.safehouseLines()
    local out = {}
    if not SafeHouse or not SafeHouse.getSafehouseList then return out end
    local list = SafeHouse.getSafehouseList()
    if not list then return out end
    for i = 0, list:size() - 1 do
        local sh = list:get(i)
        out[#out + 1] = line({
            title = sh:getTitle(), owner = sh:getOwner(),
            x = sh:getX(), x2 = sh:getX2(), y = sh:getY(), y2 = sh:getY2(),
            w = sh:getW(), h = sh:getH(),
            lastVisited = sh:getLastVisited(),
            players = memberList(sh:getOwner(), sh:getPlayers()),
        })
    end
    return out
end

--- Texto do Aurora (pode ser "") + as nossas linhas.
function Bridge.appendRows(text, ourLines)
    if #ourLines == 0 then return text end
    text = text or ""
    local prefix = text == "" and Bridge.header() or text
    if prefix:sub(-1) ~= "\n" then prefix = prefix .. "\n" end
    return prefix .. table.concat(ourLines)
end

-- ---------------------------------------------------------------- Aurora

local function nowMs()
    return getTimestampMs and getTimestampMs() or 0
end

function Bridge.isAuroraActive()
    if auroraActive ~= nil then return auroraActive end
    if not getActivatedMods then return false end
    local ok, result = pcall(function()
        local mods = getActivatedMods()
        if not mods then return false end
        for i = 0, mods:size() - 1 do
            local id = tostring(mods:get(i))
            if id == Bridge.AURORA_MOD_ID or id == "\\" .. Bridge.AURORA_MOD_ID then return true end
        end
        return false
    end)
    auroraActive = ok and result == true
    return auroraActive
end

local function wrapAuroraFiles()
    if wrapped or not Bridge.isAuroraActive() then return end
    -- require so depois de confirmar que o mod esta ativo: um require que
    -- falha marca o mod inteiro com [ERRORS], mesmo dentro de pcall.
    local ok, Files = pcall(require, "Aurora/Server/Files")
    if not ok or type(Files) ~= "table" or type(Files.write) ~= "function" then
        ZRZ.log("WARN", "AuroraBridge: Files.write do Aurora indisponivel; nada sera gravado")
        return
    end
    if Files._zrzOriginalWrite then
        auroraWrite = Files._zrzOriginalWrite
        wrapped = true
        return
    end
    local original = Files.write
    auroraWrite = original
    Files._zrzOriginalWrite = original
    Files.write = function(path, text, append)
        if append ~= true and path == Bridge.AURORA_FILE then
            local okRows, ourLines, signature, complete = pcall(Bridge.buildRows, nowMs())
            if okRows and complete then
                local result = original(path, Bridge.appendRows(text, ourLines), append)
                if result then
                    lastSignature = signature
                    lastWriteAt = nowMs()
                end
                return result
            end
            -- Estado carregando: o Aurora grava sem as nossas linhas e a
            -- conferencia regrava assim que estiver pronto.
            lastSignature = nil
        end
        return original(path, text, append)
    end
    wrapped = true
    ZRZ.log("INFO", "AuroraBridge: ligado ao Files.write do Aurora")
end

--- Regrava o arquivo do Aurora se as nossas areas mudaram (ou force).
function Bridge.sync(force)
    if not Bridge.isAuroraActive() then return false end
    if not auroraWrite then wrapAuroraFiles() end
    if not auroraWrite then
        if not warnedNoWriter then
            warnedNoWriter = true
            ZRZ.log("WARN", "AuroraBridge: sem Files.write do Aurora, as areas nao entram no safehouses.txt")
        end
        return false
    end
    local now = nowMs()
    local ourLines, signature, complete = Bridge.buildRows(now)
    if not complete then return false end
    local stale = now > 0 and now - lastWriteAt >= Bridge.REFRESH_MS
    if force ~= true and not stale and signature == lastSignature then return false end
    local text = table.concat(Bridge.safehouseLines())
    if text ~= "" then text = Bridge.header() .. text end
    -- Chamando a funcao do Aurora, o arquivo vai para o mod_storage dele.
    if not auroraWrite(Bridge.AURORA_FILE, Bridge.appendRows(text, ourLines), false) then
        ZRZ.log("ERROR", "AuroraBridge: o Aurora nao conseguiu gravar " .. Bridge.AURORA_FILE)
        return false
    end
    lastSignature = signature
    lastWriteAt = now
    ZRZ.log("INFO", "AuroraBridge: " .. tostring(#ourLines) .. " areas do ZRZ no safehouses.txt do Aurora")
    return true
end

local function onInitWorld()
    local ok, err = pcall(wrapAuroraFiles)
    if not ok then ZRZ.log("WARN", "AuroraBridge: " .. tostring(err)) end
end

local function onTenMinutes()
    local ok, err = pcall(Bridge.sync, false)
    if not ok then ZRZ.log("WARN", "AuroraBridge: " .. tostring(err)) end
end

if Events then
    if Events.OnInitWorld then Events.OnInitWorld.Add(onInitWorld) end
    if Events.EveryTenMinutes then Events.EveryTenMinutes.Add(onTenMinutes) end
end
