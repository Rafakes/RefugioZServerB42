-- Zones Refugio Z - Comercio no mapa-mundi.
--
-- Cada ponto vira um pino em camadas (molduras dos postos + simbolo do tipo,
-- arte de gen_commerce_icons.py):
--   cinza tracejado  lote vago (pode alugar)
--   azul             loja de outro jogador
--   verde duplo      sua loja
-- As Zonas de Comercio aparecem pela camada de zonas do ZRZ (area azul).
-- Passar o mouse num pino abre o mesmo cartao das zonas e dos postos.
-- C.Map.focus(rect) abre o mapa centrado num ponto e o destaca por alguns
-- segundos (botao "Ver no mapa" do Gerenciador; o Survivor Shop usa na Fase 2).

if isServer() and not isClient() then return end

require "ISUI/Maps/ISWorldMap"
require "ZRZ_CommerceClient"

local ZRZ = ZonesRefugioZ
if ZRZ._commerceMapLoaded then return end
ZRZ._commerceMapLoaded = true

local C = ZRZ.Commerce
local Client = C.Client
local tr = Client.tr
C.Map = C.Map or {}
local Map = C.Map

local PLATE_DIR = "media/ui/ZonesRefugioZ/Outposts/"
local GLYPH_DIR = "media/ui/ZonesRefugioZ/Commerce/"
local ICON_BIG, ICON_SMALL = 36, 26
local GLYPH_SCALE = 0.58
local FOCUS_MS = 8000

-- Mesmas cores das molduras (arte de gen_outpost_icons.py).
local STATE_COLORS = {
    free = { r = 0.72, g = 0.72, b = 0.74, a = 1 }, -- rzui-lint: ok (cor da arte do icone)
    owned = { r = 0.36, g = 0.62, b = 0.95, a = 1 }, -- rzui-lint: ok (cor da arte do icone)
    mine = { r = 0.36, g = 0.78, b = 0.42, a = 1 }, -- rzui-lint: ok (cor da arte do icone)
}
local WHITE = { r = 1, g = 1, b = 1 }

local textureCache = {}
local hits = {}
local focusRect, focusUntil = nil, 0

local function texture(path)
    if textureCache[path] == nil then
        local ok, tex = pcall(getTexture, path)
        textureCache[path] = ok and tex or false
    end
    return textureCache[path] or nil
end

--- PURO: estado visual de um ponto para quem olha.
function Map.visualState(stall, username)
    if not stall.ownerUser then return "free" end
    if C.canWork(stall, username) then return "mine" end
    return "owned"
end

--- PURO: o cartao do ponto (mesmo formato de ZRZ.MapTooltip.describe).
function Map.describe(stall, username, settings)
    settings = settings or C.settings()
    local state = Map.visualState(stall, username)
    local lines = {}
    local function add(icon, tone, text) lines[#lines + 1] = { icon = icon, tone = tone, text = text } end
    local kind = C.Manager and C.Manager.kindLabel and C.Manager.kindLabel(stall.kind) or tostring(stall.kind)
    local w, h = C.rectSize(stall.rect)
    if state == "free" then
        add("check", "good", tr("UI_ZRZ_Commerce_TipVacant", "Lote vago: pode ser alugado"))
        add("info", "label", tr("UI_ZRZ_Commerce_TipRent", "Aluguel: $%1", tostring(stall.rentPrice or settings.claimCost)))
    elseif state == "mine" then
        add("home", "good", tr("UI_ZRZ_Commerce_TipMine", "Seu ponto"))
    else
        add("user", "label", tr("UI_ZRZ_Commerce_TipOwner", "Dono: %1", tostring(stall.ownerName or stall.ownerUser)))
    end
    add("info", "label", tr("UI_ZRZ_Commerce_TipSize", "Tamanho: %1x%2", tostring(w), tostring(h)))
    local title = stall.name ~= nil and stall.name ~= "" and stall.name or tr("UI_ZRZ_Commerce_Unnamed", "Ponto sem nome")
    return {
        key = "commerce:" .. tostring(stall.id),
        title = title,
        subtitle = state == "free" and tr("UI_ZRZ_Commerce_TipLot", "Lote comercial") or kind,
        color = STATE_COLORS[state],
        state = state,
        lines = lines,
        signature = table.concat({ tostring(stall.id), title, state, tostring(stall.ownerUser), w .. "x" .. h }, "|"),
    }
end

local function visibleWorldBounds(api, width, height)
    local xs = { api:uiToWorldX(0, 0), api:uiToWorldX(width, 0), api:uiToWorldX(width, height), api:uiToWorldX(0, height) }
    local ys = { api:uiToWorldY(0, 0), api:uiToWorldY(width, 0), api:uiToWorldY(width, height), api:uiToWorldY(0, height) }
    return math.min(xs[1], xs[2], xs[3], xs[4]), math.min(ys[1], ys[2], ys[3], ys[4]),
        math.max(xs[1], xs[2], xs[3], xs[4]), math.max(ys[1], ys[2], ys[3], ys[4])
end

local function drawLayer(map, tex, cx, cy, size, tint)
    if not tex then return false end
    map:drawTextureScaled(tex, math.floor(cx - size / 2), math.floor(cy - size / 2), size, size, 1, tint.r, tint.g, tint.b)
    return true
end

local function drawPin(map, x, y, size, kind, state)
    local color = STATE_COLORS[state]
    if not drawLayer(map, texture(PLATE_DIR .. "plate_" .. state .. ".png"), x, y, size, WHITE) then
        map:drawRect(math.floor(x - size / 2), math.floor(y - size / 2), size, size, 0.88, color.r, color.g, color.b)
        return
    end
    local glyph = texture(GLYPH_DIR .. "glyph_" .. (C.KIND_SET[kind] and kind or "shop") .. ".png")
    drawLayer(map, glyph, x, y, math.floor(size * GLYPH_SCALE), state == "free" and color or WHITE)
end

local function drawFocusRing(map, x, y, size)
    local t = (getTimestampMs and getTimestampMs() or 0) % 1000 / 1000
    local grow = math.floor(size * (0.7 + 0.5 * t))
    local c = STATE_COLORS.mine
    map:drawRectBorder(math.floor(x - grow), math.floor(y - grow), grow * 2, grow * 2, 1 - t, c.r, c.g, c.b)
end

local function renderPins(map)
    hits = {}
    local snap = Client.getSnapshot()
    if not snap.enabled or not map.mapAPI then return end
    local api = map.mapAPI
    local width, height = map:getWidth(), map:getHeight()
    local minX, minY, maxX, maxY = visibleWorldBounds(api, width, height)
    local me = Client.username()
    local now = getTimestampMs and getTimestampMs() or 0
    map:setStencilRect(0, 0, width, height)
    for _, stall in pairs(snap.stalls or {}) do
        local cx, cy = C.rectCenter(stall.rect)
        if cx >= minX and cx <= maxX and cy >= minY and cy <= maxY then
            local ux, uy = api:worldToUIX(cx, cy), api:worldToUIY(cx, cy)
            local scale = math.abs((api:worldToUIX(cx + 20, cy) or ux) - ux)
            if scale >= 3 then
                local size = scale >= 10 and ICON_BIG or ICON_SMALL
                local state = Map.visualState(stall, me)
                drawPin(map, ux, uy, size, stall.kind, state)
                hits[#hits + 1] = { x = ux, y = uy, radius = size / 2, stall = stall }
                if scale >= 16 and stall.name and stall.name ~= "" then
                    local color = STATE_COLORS[state]
                    local lx, ly = math.floor(ux + size * 0.65), math.floor(uy - size * 0.65)
                    map:drawText(stall.name, lx + 1, ly + 1, 0, 0, 0, 0.72, UIFont.Small) -- rzui-lint: ok (rotulo sobre o mapa, como o dos postos)
                    map:drawText(stall.name, lx, ly, color.r, color.g, color.b, 0.98, UIFont.Small) -- rzui-lint: ok (rotulo sobre o mapa)
                end
                if focusRect and now < focusUntil and C.rectsNear(stall.rect, focusRect, 0) then
                    drawFocusRing(map, ux, uy, size)
                end
            end
        end
    end
    map:clearStencilRect()
end

--- Pino sob o mouse -> cartao, ou nil.
function Map.pick(mx, my)
    local best, bestDistance = nil, math.huge
    for _, hit in ipairs(hits) do
        local dx, dy = mx - hit.x, my - hit.y
        local d = dx * dx + dy * dy
        if d <= hit.radius * hit.radius and d < bestDistance then best, bestDistance = hit, d end
    end
    if not best then return nil end
    return Map.describe(best.stall, Client.username())
end

--- Abre o mapa centrado no retangulo e destaca o pino.
function Map.focus(rect)
    if not rect or not ISWorldMap or not ISWorldMap.ShowWorldMap then return end
    local cx, cy = C.rectCenter(rect)
    focusRect = C.copyRect(rect)
    focusUntil = (getTimestampMs and getTimestampMs() or 0) + FOCUS_MS
    local player = getPlayer()
    local playerNum = player and player:getPlayerNum() or 0
    pcall(ISWorldMap.ShowWorldMap, playerNum, cx, cy, 19.0)
    local inst = ISWorldMap_instance
    if inst and inst.mapAPI then
        pcall(function()
            inst.mapAPI:centerOn(cx, cy)
            inst.mapAPI:setZoom(19.0)
        end)
    end
end

-- Entra como camada do mapa dos postos (ZRZ_OutpostMap.lua): os pinos saem
-- depois dos icones dos postos e antes do cartao do mouse.
local function safeRender(map)
    local ok, err = pcall(renderPins, map)
    if not ok then
        hits = {}
        error(err)
    end
end

ZRZ.Outposts = ZRZ.Outposts or {}
ZRZ.Outposts.Map = ZRZ.Outposts.Map or {}
local layers = ZRZ.Outposts.Map
layers.overlays = layers.overlays or {}
layers.pickers = layers.pickers or {}
layers.overlays[#layers.overlays + 1] = safeRender
layers.pickers[#layers.pickers + 1] = Map.pick
