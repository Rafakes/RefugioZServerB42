-- Zones Refugio Z - ponte com o Aurora_Data_B42 (preservar areas no wipe).
--
-- O Aurora grava as safehouses vanilla em Zomboid/Lua/Aurora_Data/Servidor/
-- safehouses.txt, e o wipe do painel do Aurora preserva essas areas. Os
-- outposts e os pontos de comercio nao sao safehouses, entao nao apareciam
-- ali e o wipe apagava o que estava construido neles.
--
-- Esta ponte acrescenta ao mesmo arquivo uma linha por area de:
--   * outpost habilitado        -> titulo "[Outpost] Nome"
--   * ponto de comercio         -> titulo "[Comercio] Nome"
--   * provedores registrados    -> ZRZ.AuroraBridge.registerProvider(...)
-- sempre com owner = "ZonesRefugioZ" (e assim que reconhecemos as nossas).
-- O formato e o do Aurora: ";" separa, texto entre aspas, x2 = x + w (como
-- SafeHouse:getX2()), lastVisited = agora.
--
-- Dois caminhos, porque o Aurora reescreve o arquivo do zero a cada rodada:
--   1. Embrulha Files.write do Aurora: logo depois que ele grava
--      safehouses.txt, as nossas linhas sao acrescentadas (sem janela).
--   2. Conferencia a cada EveryTenMinutes: le o arquivo e, se as nossas
--      linhas faltam ou estao velhas, regrava (linhas do Aurora + as nossas).
--      Cobre o caso de o require do Aurora devolver outra copia da tabela.
--
-- Sem o Aurora ativo, nada e feito (nem a pasta Aurora_Data e criada).

if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._auroraBridgeLoaded then return end
ZRZ._auroraBridgeLoaded = true

ZRZ.AuroraBridge = ZRZ.AuroraBridge or {}
local Bridge = ZRZ.AuroraBridge

Bridge.AURORA_MOD_ID = "Aurora_Data_B42"
Bridge.AURORA_FILE = "Servidor/safehouses.txt"            -- como o Aurora chama Files.write
Bridge.PATH = "Aurora_Data/" .. Bridge.AURORA_FILE          -- relativo a Zomboid/Lua
Bridge.OWNER = "ZonesRefugioZ"
Bridge.COLUMNS = { "title", "owner", "x", "x2", "y", "y2", "w", "h", "lastVisited", "players" }
Bridge.KEY_COLUMNS = 8                                      -- title..h: o que identifica a linha
Bridge.REFRESH_MS = 6 * 60 * 60 * 1000                      -- renova lastVisited nesse intervalo

local providers = {}          -- name -> fn() -> { { title=, x1=, y1=, x2=, y2= }, ... }
local providerOrder = {}
local wrapped = false
local lastWriteAt = 0
local auroraActive = nil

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

function Bridge.header()
    return table.concat(Bridge.COLUMNS, ";") .. "\n"
end

local function splitCells(line)
    local cells = {}
    for part in (tostring(line) .. ";"):gmatch("([^;]*);") do
        cells[#cells + 1] = part
    end
    return cells
end

local function rowKey(cells)
    local parts = {}
    for i = 1, Bridge.KEY_COLUMNS do parts[i] = cells[i] or "" end
    return table.concat(parts, ";")
end

local function isOurLine(line)
    local cells = splitCells(line)
    return cells[2] == cell(Bridge.OWNER), cells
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
    local row = {
        title = tostring(title or ""),
        owner = Bridge.OWNER,
        x = x1, x2 = x1 + w,
        y = y1, y2 = y1 + h,
        w = w, h = h,
        lastVisited = now,
        players = "Players(" .. Bridge.OWNER .. ")",
    }
    local cells = {}
    for i = 1, #Bridge.COLUMNS do cells[i] = cell(row[Bridge.COLUMNS[i]]) end
    return table.concat(cells, ";") .. "\n"
end

-- ---------------------------------------------------------------- areas

function Bridge.registerProvider(name, fn)
    name = tostring(name or "")
    if name == "" or type(fn) ~= "function" then return false end
    if not providers[name] then providerOrder[#providerOrder + 1] = name end
    providers[name] = fn
    return true
end

local function outpostAreas()
    local out = {}
    local server = ZRZ.Outposts and ZRZ.Outposts.Server or nil
    if not server or not server.isReady or not server.isReady() then return out, false end
    local ids = {}
    for id in pairs(server.getDefinitions() or {}) do ids[#ids + 1] = tostring(id) end
    table.sort(ids)
    local defs = server.getDefinitions() or {}
    for _, id in ipairs(ids) do
        local def = defs[id]
        if type(def) == "table" and def.enabled ~= false and type(def.areas) == "table" then
            for _, rect in ipairs(def.areas) do
                out[#out + 1] = { title = "[Outpost] " .. tostring(def.name or id), x1 = rect.x1, y1 = rect.y1, x2 = rect.x2, y2 = rect.y2 }
            end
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

--- Linhas atuais (texto) e se todos os provedores ja estao prontos.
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
                local line = Bridge.formatRow(area.title, area, now)
                lines[#lines + 1] = line
                keys[#keys + 1] = rowKey(splitCells(line:sub(1, -2)))
            end
        end
    end
    return lines, keys, complete
end

-- ---------------------------------------------------------------- arquivo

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

local function readLines(path)
    local reader = getFileReader(path, false)
    if not reader then return nil end
    local lines = {}
    local ok = pcall(function()
        local line = reader:readLine()
        while line ~= nil do
            lines[#lines + 1] = line
            line = reader:readLine()
        end
    end)
    pcall(function() reader:close() end)
    if not ok then return nil end
    return lines
end

local function writeText(path, text, append)
    local writer = getFileWriter(path, true, append == true)
    if not writer then return false end
    writer:write(text)
    writer:close()
    return true
end

--- Separa o arquivo em: cabecalho do Aurora, linhas do Aurora, chaves das nossas.
function Bridge.parseFile(lines)
    local header = Bridge.header():sub(1, -2)
    local theirs, ourKeys = {}, {}
    for _, line in ipairs(lines or {}) do
        if line ~= "" and line ~= header then
            local ours, cells = isOurLine(line)
            if ours then
                ourKeys[#ourKeys + 1] = rowKey(cells)
            else
                theirs[#theirs + 1] = line
            end
        end
    end
    return theirs, ourKeys
end

local function sameKeys(a, b)
    if #a ~= #b then return false end
    local seen = {}
    for _, key in ipairs(a) do seen[key] = (seen[key] or 0) + 1 end
    for _, key in ipairs(b) do
        if not seen[key] or seen[key] == 0 then return false end
        seen[key] = seen[key] - 1
    end
    return true
end

--- Conteudo completo: linhas do Aurora (as que nao sao nossas) + as nossas.
function Bridge.composeFile(theirs, ourLines)
    if #theirs == 0 and #ourLines == 0 then return "" end
    local parts = { Bridge.header() }
    for _, line in ipairs(theirs) do parts[#parts + 1] = line .. "\n" end
    for _, line in ipairs(ourLines) do parts[#parts + 1] = line end
    return table.concat(parts)
end

--- Confere o arquivo e regrava se faltar alguma das nossas linhas.
--- force = true regrava mesmo se estiver igual (renova lastVisited).
function Bridge.sync(force)
    if not Bridge.isAuroraActive() then return false end
    local now = nowMs()
    local ourLines, ourKeys, complete = Bridge.buildRows(now)
    -- Antes de o estado carregar, nao apaga as linhas que ja estao no arquivo.
    if not complete then return false end
    local theirs, fileKeys = Bridge.parseFile(readLines(Bridge.PATH) or {})
    local stale = now > 0 and now - lastWriteAt >= Bridge.REFRESH_MS
    if force ~= true and not stale and sameKeys(ourKeys, fileKeys) then return false end
    if not writeText(Bridge.PATH, Bridge.composeFile(theirs, ourLines), false) then
        ZRZ.log("ERROR", "AuroraBridge: nao foi possivel gravar " .. Bridge.PATH)
        return false
    end
    lastWriteAt = now
    ZRZ.log("INFO", "AuroraBridge: " .. tostring(#ourLines) .. " areas do ZRZ em " .. Bridge.PATH)
    return true
end

-- Chamado logo depois de o Aurora reescrever safehouses.txt com `text`.
local function appendAfterAurora(text)
    local ourLines, _, complete = Bridge.buildRows(nowMs())
    if not complete or #ourLines == 0 then
        -- Sem estado pronto a conferencia periodica regrava depois.
        return
    end
    local prefix = (text == nil or text == "") and Bridge.header() or ""
    if writeText(Bridge.PATH, prefix .. table.concat(ourLines), true) then
        lastWriteAt = nowMs()
    end
end

local function wrapAuroraFiles()
    if wrapped or not Bridge.isAuroraActive() then return end
    -- require so depois de confirmar que o mod esta ativo: um require que
    -- falha marca o mod inteiro com [ERRORS], mesmo dentro de pcall.
    local ok, Files = pcall(require, "Aurora/Server/Files")
    if not ok or type(Files) ~= "table" or type(Files.write) ~= "function" then
        ZRZ.log("WARN", "AuroraBridge: Files do Aurora indisponivel; so a conferencia periodica vai funcionar")
        return
    end
    if Files._zrzWrapped then wrapped = true return end
    local original = Files.write
    Files.write = function(path, text, append)
        local result = original(path, text, append)
        if result and append ~= true and path == Bridge.AURORA_FILE then
            local okAppend, err = pcall(appendAfterAurora, text)
            if not okAppend then ZRZ.log("WARN", "AuroraBridge: " .. tostring(err)) end
        end
        return result
    end
    Files._zrzWrapped = true
    wrapped = true
    ZRZ.log("INFO", "AuroraBridge: ligado ao Files.write do Aurora")
end

local function onInitWorld()
    pcall(wrapAuroraFiles)
end

local function onTenMinutes()
    local ok, err = pcall(Bridge.sync, false)
    if not ok then ZRZ.log("WARN", "AuroraBridge: " .. tostring(err)) end
end

if Events then
    if Events.OnInitWorld then Events.OnInitWorld.Add(onInitWorld) end
    if Events.OnServerStarted then Events.OnServerStarted.Add(function() pcall(Bridge.sync, true) end) end
    if Events.EveryTenMinutes then Events.EveryTenMinutes.Add(onTenMinutes) end
end
