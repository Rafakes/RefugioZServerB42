--[[ RZAgenda/MapLayer.lua -----------------------------------------------------------------------

    Mapa-mundi (ISWorldMap):
      - MARCADORES: o ponto de encontro dos eventos em que eu vou / talvez / que criei, de 1 h antes
        do inicio ate o fim; e o evento aberto por "Ver no mapa" (sempre, ate fechar o mapa).
      - ESCOLHER O PONTO: A.Map.startPick(fn) abre o mapa; clique (sem arrastar) escolhe, botao
        direito ou fechar o mapa cancela. Arrastar continua movendo o mapa normalmente.

    Vestimos os metodos do jogo (wrap: original primeiro, o nosso depois), nada copiado do vanilla.
    Erro no nosso desenho nao derruba o mapa (pcall). Minimapa: ainda nao.
]]

require "RZAgenda/Shared"
require "RZAgenda/Client"
require "RZUI/Draw"
require "RZUI/Icons"
pcall(require, "ISUI/Maps/ISWorldMap")

local A = RZAgenda
local Client = A.Client
local T = RZUI.T
local D = RZUI.Draw
local I = RZUI.Icons
local tr = A.tr
local floor = math.floor

local Map = { focusId = nil, pick = nil, reopenWindow = false }
A.Map = Map

local PIN = 24

local function mapAllowed()
    return ISWorldMap ~= nil and ISWorldMap.IsAllowed ~= nil and ISWorldMap.IsAllowed() == true
end
Map.allowed = mapAllowed

local function hideAgenda()
    local w = RZAgenda_Window and RZAgenda_Window.instance
    if w and w:getIsVisible() then
        w:setVisible(false)
        return true
    end
    return false
end

--- Eventos com marcador agora.
function Map.markers()
    local now = Client.now()
    local out = {}
    for _, e in ipairs(Client.events) do
        if e.x and e.y then
            local focused = e.id == Map.focusId
            local mine = Client.myRsvp(e) ~= nil or Client.isMine(e)
            local inWindow = now >= (e.start - A.MAP_LEAD_SECONDS) and now < A.eventEnd(e)
            if focused or (mine and inWindow) then out[#out + 1] = { e = e, focused = focused } end
        end
    end
    return out
end

local function drawPin(map, ux, uy, e, focused)
    local x, y = floor(ux - PIN / 2), floor(uy - PIN)
    D.fill(map, x - 2, y - 2, PIN + 4, PIN + 4, "chip", "window", 0.85)
    D.outline(map, x - 2, y - 2, PIN + 4, PIN + 4, "chip", focused and "accent" or "border")
    I.draw(map, "map_pin", x, y, PIN, e.official and "gold" or "text")
    local label = D.truncate(tostring(e.title), 220, "body")
    local lw = D.textW(label, "body") + 2 * T.space.sm
    local lx, ly = x + PIN + T.space.sm, y + floor((PIN - T.fontH.body) / 2) - 2
    D.fill(map, lx, ly, lw, T.fontH.body + 4, "chip", "window", 0.85)
    D.text(map, label, lx + T.space.sm, ly + 2, "text", "body")
end

local function renderLayer(map)
    local api = map.mapAPI
    if not api then return end
    local w, h = map:getWidth(), map:getHeight()
    for _, mk in ipairs(Map.markers()) do
        local ux, uy = api:worldToUIX(mk.e.x, mk.e.y), api:worldToUIY(mk.e.x, mk.e.y)
        if ux > -PIN and ux < w + PIN and uy > -PIN and uy < h + PIN then
            drawPin(map, ux, uy, mk.e, mk.focused)
        end
    end
    if Map.pick then
        -- faixa de instrucao no topo + mira no mouse
        local text = tr("Map_PickHint")
        local bw = D.textW(text, "body") + 16 + T.space.sm + 2 * T.pad
        local bh = T.snap(T.fontH.body + 2 * T.space.sm)
        local bx, by = floor((w - bw) / 2), 48
        D.fill(map, bx, by, bw, bh, "card", "window", 0.92)
        D.outline(map, bx, by, bw, bh, "card", "accent")
        I.draw(map, "map_pin", bx + T.pad, by + floor((bh - 16) / 2), 16, "text")
        D.text(map, text, bx + T.pad + 16 + T.space.sm, by + floor((bh - T.fontH.body) / 2), "text", "body")
        local mx, my = map:getMouseX(), map:getMouseY()
        I.draw(map, "plus", mx - 12, my - 12, 24, "accentHot")
    end
end

local function finishPick(x, y)
    local cb = Map.pick
    Map.pick = nil
    if cb then
        local ok, err = pcall(cb, x, y)
        if not ok then print("[RZ_Agenda] erro ao escolher ponto: " .. tostring(err)) end
    end
end

--- Abre o mapa para escolher o ponto de encontro. fn(x, y) (nil, nil = cancelado).
function Map.startPick(fn, cx, cy)
    if not mapAllowed() then
        fn(nil, nil)
        return
    end
    Map.pick = fn
    local p = getPlayer()
    ISWorldMap.ShowWorldMap(0, cx or (p and p:getX()), cy or (p and p:getY()), 18)
    if not (ISWorldMap_instance and ISWorldMap_instance:getIsVisible()) then finishPick(nil, nil) end
end

--- "Ver no mapa": abre o mapa centrado no evento, com o marcador destacado.
function Map.focus(e)
    if not e or not e.x then return end
    if not mapAllowed() then
        if RZUI.Toast then RZUI.Toast.show(tr("Form_NoMap"), "warn") end
        return
    end
    Map.focusId = e.id
    Map.reopenWindow = hideAgenda() or Map.reopenWindow
    ISWorldMap.ShowWorldMap(0, e.x, e.y, 18)
end

-- Wraps ---------------------------------------------------------------------------------------

local installed = false

local function install()
    if installed or not ISWorldMap then return end
    installed = true

    local origRender = ISWorldMap.render
    function ISWorldMap:render()
        origRender(self)
        local ok, err = pcall(renderLayer, self)
        if not ok then print("[RZ_Agenda] erro no mapa: " .. tostring(err)) end
    end

    local origUp = ISWorldMap.onMouseUp
    function ISWorldMap:onMouseUp(x, y)
        local click = Map.pick ~= nil and self.dragging and not self.dragMoved
        local r = origUp(self, x, y)
        if click and Map.pick and self.mapAPI then
            local wx, wy = self.mapAPI:uiToWorldX(x, y), self.mapAPI:uiToWorldY(x, y)
            finishPick(wx, wy)
            self:close()
        end
        return r
    end

    local origRightDown = ISWorldMap.onRightMouseDown
    function ISWorldMap:onRightMouseDown(x, y)
        if Map.pick then return true end
        return origRightDown(self, x, y)
    end

    local origRightUp = ISWorldMap.onRightMouseUp
    function ISWorldMap:onRightMouseUp(x, y)
        if Map.pick then
            finishPick(nil, nil)
            self:close()
            return true
        end
        return origRightUp(self, x, y)
    end

    local origClose = ISWorldMap.close
    function ISWorldMap:close()
        origClose(self)
        if Map.pick then finishPick(nil, nil) end
        Map.focusId = nil
        if Map.reopenWindow then
            Map.reopenWindow = false
            local w = RZAgenda_Window and RZAgenda_Window.instance
            if w then w:setVisible(true); w:bringToTop() end
        end
    end
end

install()
if not installed and Events.OnGameStart then Events.OnGameStart.Add(install) end
