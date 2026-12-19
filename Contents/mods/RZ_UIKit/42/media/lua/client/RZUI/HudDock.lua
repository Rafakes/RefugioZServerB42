--[[ RZUI/HudDock.lua ---------------------------------------------------------------------

    Barra de icones do HUD: junta os botoes soltos dos mods do servidor (Ranking, Faccoes,
    NPCs, Missoes, eventos...) numa coluna so, compacta, que se arrasta inteira e minimiza num
    unico botao com a soma dos avisos.

        RZUI.HudDock.register({
            id        = "rankingz",                            -- obrigatorio, unico
            order     = 10,                                    -- menor = primeiro
            group     = "main",                                -- "main" | "events" (depois do divisor)
            texture   = "media/ui/RankingZ/RankingZ_Icon.png", -- ou icon = "trophy" (icone do kit);
                                                               -- funcao = textura que muda (Texture ou caminho)
            inset     = 0.16,                                  -- margem da textura (fracao do botao)
            fallback  = "RZ",                                  -- texto se a textura faltar
            tooltip   = "Ranking Z" | function() return "linha 1\nlinha 2" end,
            onClick   = function() ... end,
            visible   = function() return true end,            -- opcional
            badge     = function() return n, "accent" end,     -- opcional: selo numerico (accent/warn/bad)
            attention = function() return true end,            -- opcional: ponto vermelho
            progress  = function() return 0.6, "gold" end,     -- opcional: barrinha no rodape do botao
            border    = function() return "gold" end,          -- opcional: contorno de estado
        })
        RZUI.HudDock.unregister("rankingz")
        RZUI.HudDock.getItemRect("rankingz")   -- x, y, w, h na tela (nil se oculto/minimizado)
        RZUI.HudDock.enabled()                 -- opcao "hud_dock" de Mod Options

    COMO OS MODS USAM: a barra e uma dependencia SUAVE. O mod pergunta `RZUI.HudDock and
    RZUI.HudDock.enabled()`; se sim registra e NAO cria o botao proprio; se nao, segue com o
    botao antigo. A opcao vale ao entrar no jogo (os mods decidem na criacao).

    Estado por jogador em getModData().RZUI_HudDock = { x, y, collapsed, horizontal }.
    Clique = abre; arrastar (mais de 6 px) = move a barra toda; botao direito na alca ou na
    seta = gira (vertical/horizontal). A barra cresce para o lado do centro da tela quando um
    item aparece/some, para nao invadir o chat nem sair da tela.
]]

require "ISUI/ISPanel"
require "RZUI/Draw"
require "RZUI/Icons"
require "RZUI/Options"
require "RZUI/Opacity"

RZUI.HudDock = RZUI.HudDock or {}
local Dock = RZUI.HudDock
local T = RZUI.T
local D = RZUI.Draw
local I = RZUI.Icons

local floor, max, min, abs = math.floor, math.max, math.min, math.abs

-- Medidas (grade de 4 px) -------------------------------------------------------------------
local PAD = 4          -- margem interna da barra
local TILE = 36        -- botao
local GAP = 4          -- entre botoes
local GRIP = 12        -- alca de arrastar (altura na vertical, largura na horizontal)
local TOGGLE = 16      -- seta de minimizar
local SEP = 4          -- espaco extra do divisor entre grupos
local BAR_H = 3        -- barrinha de progresso dentro do botao
local DRAG_PX = 6      -- quanto o mouse anda antes de virar arrasto
local RESERVED = 42 * 6 -- canto dos botoes CLIENT/ADMIN do jogo (mesma regra dos mods)
local MODDATA = "RZUI_HudDock"

local GROUP_RANK = { main = 0, events = 1 }
local BADGE_RANK = { accent = 1, warn = 2, bad = 3 }

Dock.items = Dock.items or {}      -- id -> def
Dock.instance = Dock.instance or nil

local function txt(key, fallback)
    local ok, s = pcall(getText, key)
    if ok and s and s ~= key then return s end
    return fallback
end

-- Callbacks rodam a cada quadro: um erro e avisado UMA vez por funcao (nao enche o console.txt).
local reported = setmetatable({}, { __mode = "k" })

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then
        if not reported[fn] then
            reported[fn] = true
            print("[RZUI.HudDock] erro em callback: " .. tostring(a))
        end
        return nil
    end
    return a, b
end

local function valueOf(v)
    if type(v) == "function" then return call(v) end
    return v
end

-- Opcao --------------------------------------------------------------------------------------

RZUI.Options.register("hud_dock", true, "UI_RZUI_Opt_hud_dock", "UI_RZUI_Opt_hud_dock_tip")

function Dock.enabled()
    return RZUI.Options.enabled("hud_dock") ~= false
end

-- Estado salvo -------------------------------------------------------------------------------

local function state()
    local player = getPlayer and getPlayer()
    if not player then return nil end
    local ok, md = pcall(function() return player:getModData() end)
    if not ok or not md then return nil end
    if type(md[MODDATA]) ~= "table" then md[MODDATA] = {} end
    return md[MODDATA]
end

local function saveState(fields)
    local st = state()
    if not st then return end
    for k, v in pairs(fields) do st[k] = v end
end

-- Posicao ------------------------------------------------------------------------------------

local function keepOut(x, y)
    if x >= RESERVED or y >= RESERVED then return x, y end
    if RESERVED - x <= RESERVED - y then return RESERVED, y end
    return x, RESERVED
end

-- A barra lateral do jogo (ISEquippedItem) fica por cima da nossa e cresce com os botoes
-- (zona de animais, mapa, CLIENT/ADMIN...). Se a barra ficar por baixo dela, os cliques vao
-- para o vanilla e a alca de arrastar some atras dos icones: empurra para baixo ou para o lado.
local function sidebarRect()
    local sb = ISEquippedItem and ISEquippedItem.instance
    if not (sb and sb.javaObject and sb:isVisible()) then return nil end
    return sb:getAbsoluteX(), sb:getAbsoluteY(), sb:getWidth(), sb:getHeight()
end

local function avoidSidebar(x, y, w, h, sw, sh)
    local bx, by, bw, bh = sidebarRect()
    if not bx then return x, y end
    if x >= bx + bw or x + w <= bx or y >= by + bh or y + h <= by then return x, y end
    local below = by + bh + GAP
    local right = bx + bw + GAP
    local canBelow = below + h <= sh
    local canRight = right + w <= sw
    if canBelow and (not canRight or below - y <= right - x) then return x, below end
    if canRight then return right, y end
    return x, y
end

local function clamp(x, y, w, h)
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    x = max(0, min(sw - w, x))
    y = max(0, min(sh - h, y))
    x, y = keepOut(x, y)
    return avoidSidebar(x, y, w, h, sw, sh)
end

-- Lista ordenada dos itens visiveis ----------------------------------------------------------

local function sortedVisible()
    local list = {}
    for _, def in pairs(Dock.items) do
        local vis = true
        if def.visible ~= nil then vis = valueOf(def.visible) and true or false end
        if vis then list[#list + 1] = def end
    end
    table.sort(list, function(a, b)
        local ga, gb = GROUP_RANK[a.group] or 0, GROUP_RANK[b.group] or 0
        if ga ~= gb then return ga < gb end
        if (a.order or 50) ~= (b.order or 50) then return (a.order or 50) < (b.order or 50) end
        return a.id < b.id
    end)
    return list
end

-- Resumo (barra minimizada): soma dos selos, pior cor, algum ponto de atencao ---------------

function Dock.summary(list)
    list = list or sortedVisible()
    local total, worst, attention = 0, nil, false
    for _, def in ipairs(list) do
        local n, color = call(def.badge)
        n = tonumber(n) or 0
        if n > 0 then
            total = total + n
            color = color or "accent"
            if worst == nil or (BADGE_RANK[color] or 1) > (BADGE_RANK[worst] or 1) then worst = color end
        end
        if call(def.attention) then attention = true end
    end
    return total, worst, attention
end

-- Painel -------------------------------------------------------------------------------------

RZUI_HudDockPanel = ISPanel:derive("RZUI_HudDockPanel")
local P = RZUI_HudDockPanel

function P:new(x, y)
    local o = ISPanel.new(self, x, y, PAD * 2 + TILE, PAD * 2 + TILE)
    o.background = false
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.moveWithMouse = false
    o.cells = {}
    o.collapsed = false
    o.horizontal = false
    o.press = nil          -- { cell, mx, my, moved }
    o.hoverCell = nil
    return o
end

-- Calcula as celulas (alca, botoes, divisor, lancador, seta) e o tamanho da barra.
function P:layout()
    local list = sortedVisible()
    self.visibleList = list
    local cells = {}
    local horiz = self.horizontal
    local pos = PAD

    local function add(kind, len, extra)
        local c = extra or {}
        c.kind = kind
        -- A lista de celulas e refeita a cada quadro: compare celulas pela chave, nunca pela tabela.
        c.key = c.def and ("item:" .. c.def.id) or kind
        if horiz then
            c.x, c.y, c.w, c.h = pos, PAD, len, TILE
        else
            c.x, c.y, c.w, c.h = PAD, pos, TILE, len
        end
        cells[#cells + 1] = c
        pos = pos + len
        return c
    end

    if #list == 0 then
        self.cells = {}
        self.empty = true
        return 0, 0
    end
    self.empty = false

    add("grip", GRIP)
    pos = pos + GAP
    if self.collapsed then
        add("launcher", TILE)
        pos = pos + GAP
    else
        local lastGroup = nil
        for _, def in ipairs(list) do
            local g = def.group or "main"
            if lastGroup ~= nil and g ~= lastGroup then
                add("sep", SEP)
                pos = pos + GAP
            end
            lastGroup = g
            add("item", TILE, { def = def })
            pos = pos + GAP
        end
    end
    add("toggle", TOGGLE)
    pos = pos + PAD

    self.cells = cells
    if horiz then return pos, PAD * 2 + TILE end
    return PAD * 2 + TILE, pos
end

function P:cellAt(mx, my)
    for _, c in ipairs(self.cells) do
        if c.kind ~= "sep" and mx >= c.x and mx < c.x + c.w and my >= c.y and my < c.y + c.h then
            return c
        end
    end
    return nil
end

function P:prerender()
    local w, h = self:layout()
    if self.empty then
        if self:getWidth() ~= 1 then self:setWidth(1); self:setHeight(1) end
        return
    end

    -- Cresce para o lado do centro da tela: barra na metade de baixo mantem a base, na
    -- metade da direita mantem a borda direita.
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local x, y = self:getX(), self:getY()
    local oldW, oldH = self:getWidth(), self:getHeight()
    if oldW > 1 and oldH > 1 then
        if h ~= oldH and (y + oldH / 2) > sh / 2 then y = y + oldH - h end
        if w ~= oldW and (x + oldW / 2) > sw / 2 then x = x + oldW - w end
    end
    if w ~= oldW then self:setWidth(w) end
    if h ~= oldH then self:setHeight(h) end
    if not self.press or not self.press.moved then
        x, y = clamp(x, y, w, h)
    end
    if x ~= self:getX() then self:setX(x) end
    if y ~= self:getY() then self:setY(y) end

    if self:isMouseOver() then
        self.hoverCell = self:cellAt(self:getMouseX(), self:getMouseY())
    else
        self.hoverCell = nil
    end
end

local function drawBadge(ui, x, y, n, color)
    local text = n > 99 and "99+" or tostring(n)
    local bh = T.fontH.meta + 2
    local bw = max(bh, D.textW(text, "meta") + 8)
    local bx, by = x + TILE - bw + 4, y - 4
    D.fill(ui, bx, by, bw, bh, "chip", color or "accent")
    D.outline(ui, bx, by, bw, bh, "chip", "window")
    D.text(ui, text, bx + floor(bw / 2), by + 1, color == "warn" and "window" or "text", "meta", "center")
end

local function drawDot(ui, x, y)
    D.fill(ui, x + TILE - 8, y - 2, 10, 10, "chip", "accent")
    D.outline(ui, x + TILE - 8, y - 2, 10, 10, "chip", "window")
end

function P:drawTile(c, def, hovered, pressed)
    local x, y = c.x, c.y
    local border = def and valueOf(def.border) or nil
    D.fill(self, x, y, TILE, TILE, "btn", pressed and "btnDown" or (hovered and "btnHover" or "btn"))
    -- Vermelho so como detalhe: contorno no hover. Estado (ouro/verde) pelo contorno tambem.
    D.outline(self, x, y, TILE, TILE, "btn", hovered and "accentHot" or (border or "border"))

    if def then
        -- Com barrinha de progresso o icone encolhe e sobe, para a barra nao cobrir a arte.
        local frac, pcolor = call(def.progress)
        local barSpace = (frac ~= nil) and (BAR_H + 4) or 0
        local inset = floor(TILE * (def.inset or 0.12))
        local size = TILE - inset * 2 - barSpace
        local ix = x + floor((TILE - size) / 2)
        local iy = y + inset
        local tex = nil
        if type(def.texture) == "function" then
            tex = call(def.texture)                  -- textura que muda (ex.: icone de um item)
            if type(tex) == "string" then tex = getTexture(tex) end
        elseif def.texture then
            if def._tex == nil then def._tex = getTexture(def.texture) or false end
            tex = def._tex or nil
        end
        if tex then
            self:drawTextureScaled(tex, ix, iy, size, size, 1, 1, 1, 1)
        elseif def.icon then
            local s = min(24, size)
            I.draw(self, def.icon, x + floor((TILE - s) / 2), y + floor((TILE - barSpace - s) / 2), s, hovered and "text" or "label")
        else
            D.text(self, def.fallback or "?", x + floor(TILE / 2), y + floor((TILE - T.fontH.body) / 2),
                hovered and "accentHot" or "accent", "body", "center")
        end

        if frac ~= nil then
            frac = max(0, min(1, tonumber(frac) or 0))
            local bx, bw = x + 5, TILE - 10
            local by = y + TILE - BAR_H - 4
            D.rect(self, bx, by, bw, BAR_H, "window")
            if frac > 0 then D.rect(self, bx, by, max(1, floor(bw * frac)), BAR_H, pcolor or "gold") end
        end

        local n, bcolor = call(def.badge)
        n = tonumber(n) or 0
        if n > 0 then
            drawBadge(self, x, y, n, bcolor)
        elseif call(def.attention) then
            drawDot(self, x, y)
        end
    else
        -- Lancador da barra minimizada.
        local s = 24
        I.draw(self, "apps", x + floor((TILE - s) / 2), y + floor((TILE - s) / 2), s, hovered and "text" or "label")
        local total, worst, attention = Dock.summary(self.visibleList)
        if total > 0 then
            drawBadge(self, x, y, total, worst)
        elseif attention then
            drawDot(self, x, y)
        end
    end
end

function P:tooltipFor(c)
    if not c then return nil end
    if c.kind == "item" then return valueOf(c.def.tooltip) end
    if c.kind == "launcher" or (c.kind == "toggle" and self.collapsed) then
        return txt("UI_RZUI_Dock_Expand", "Abrir a barra")
    end
    if c.kind == "toggle" then return txt("UI_RZUI_Dock_Collapse", "Minimizar a barra") end
    if c.kind == "grip" then return txt("UI_RZUI_Dock_Grip", "Arraste para mover. Botao direito: girar") end
    return nil
end

-- Dica propria ao lado da barra (o ISToolTip do jogo fica preso ao elemento inteiro).
function P:drawTooltip(c)
    local text = self:tooltipFor(c)
    if not text or text == "" then return end
    local lines = {}
    for line in string.gmatch(tostring(text), "[^\n]+") do lines[#lines + 1] = line end
    if #lines == 0 then return end
    local lh = T.fontH.body
    local tw = 0
    for i, line in ipairs(lines) do
        tw = max(tw, D.textW(line, i == 1 and "body" or "meta"))
    end
    local w = tw + T.space.md * 2
    local h = #lines * (lh + 2) + T.space.sm * 2
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local ax, ay = self:getAbsoluteX(), self:getAbsoluteY()
    local tx, ty
    if self.horizontal then
        tx = c.x + floor((c.w - w) / 2)
        ty = (ay + self:getHeight() + 6 + h <= sh) and (self:getHeight() + 6) or (-h - 6)
    else
        tx = (ax + self:getWidth() + 6 + w <= sw) and (self:getWidth() + 6) or (-w - 6)
        ty = c.y + floor((c.h - h) / 2)
    end
    tx = max(-ax, min(sw - ax - w, tx))
    ty = max(-ay, min(sh - ay - h, ty))
    D.panel(self, tx, ty, w, h, "chip", "window", "border")
    local yy = ty + T.space.sm
    for i, line in ipairs(lines) do
        D.text(self, line, tx + T.space.md, yy, i == 1 and "text" or "label", i == 1 and "body" or "meta")
        yy = yy + lh + 2
    end
end

function P:render()
    if self.empty then return end
    local w, h = self:getWidth(), self:getHeight()
    local alpha = RZUI.Opacity.mul("panels")
    D.fill(self, 0, 0, w, h, "card", "window", alpha)
    D.outline(self, 0, 0, w, h, "card", "border")

    local press = self.press
    for _, c in ipairs(self.cells) do
        local hovered = self.hoverCell == c
        local pressed = press and press.key ~= nil and press.key == c.key and not press.moved
        if c.kind == "grip" then
            local s = 12
            I.draw(self, "grip", c.x + floor((c.w - s) / 2), c.y + floor((c.h - s) / 2), s,
                (hovered or (press and press.moved)) and "text" or "dim")
        elseif c.kind == "sep" then
            if self.horizontal then
                D.rect(self, c.x + floor(c.w / 2), c.y + 6, 1, c.h - 12, "border")
            else
                D.rect(self, c.x + 6, c.y + floor(c.h / 2), c.w - 12, 1, "border")
            end
        elseif c.kind == "item" then
            self:drawTile(c, c.def, hovered, pressed)
        elseif c.kind == "launcher" then
            self:drawTile(c, nil, hovered, pressed)
        elseif c.kind == "toggle" then
            local icon
            if self.horizontal then
                icon = self.collapsed and "chevron_right" or "chevron_left"
            else
                icon = self.collapsed and "chevron_down" or "chevron_up"
            end
            local s = 16
            I.draw(self, icon, c.x + floor((c.w - s) / 2), c.y + floor((c.h - s) / 2), s, hovered and "text" or "dim")
        end
    end

    if self.hoverCell and not (press and press.moved) then self:drawTooltip(self.hoverCell) end
end

-- Mouse --------------------------------------------------------------------------------------

function P:onMouseDown(x, y)
    if self.empty then return false end
    local cell = self:cellAt(x, y)
    -- Posicoes absolutas do mouse: o arrasto nao depende de somar os dx/dy do jogo.
    self.press = { key = cell and cell.key, sx = getMouseX(), sy = getMouseY(),
                   ox = self:getX(), oy = self:getY(), moved = false }
    return true
end

-- Clique rapido em seguida chega como duplo clique: trata como um clique normal.
function P:onMouseDoubleClick(x, y)
    return self:onMouseDown(x, y)
end

function P:onMouseMove(dx, dy)
    local press = self.press
    if not press then return end
    local mx, my = getMouseX() - press.sx, getMouseY() - press.sy
    if not press.moved and abs(mx) + abs(my) > DRAG_PX then
        press.moved = true
    end
    if press.moved then
        self:setX(press.ox + mx)
        self:setY(press.oy + my)
    end
end

function P:onMouseMoveOutside(dx, dy)
    if self.press then self:onMouseMove(dx, dy) end
end

local function playClick()
    pcall(function() getSoundManager():playUISound("UIActivateButton") end)
end

function P:finishPress()
    local press = self.press
    self.press = nil
    if not press then return nil end
    if press.moved then
        local x, y = clamp(self:getX(), self:getY(), self:getWidth(), self:getHeight())
        self:setX(x); self:setY(y)
        saveState({ x = floor(x), y = floor(y) })
        return nil
    end
    return press.key
end

function P:onMouseUp(x, y)
    local key = self:finishPress()
    local cell = self:cellAt(x, y)
    if not key or not cell or cell.key ~= key then return true end
    if cell.kind == "item" then
        playClick()
        call(cell.def.onClick)
    elseif cell.kind == "launcher" or cell.kind == "toggle" then
        playClick()
        self:setCollapsed(not self.collapsed)
    end
    return true
end

function P:onMouseUpOutside(x, y)
    self:finishPress()
end

function P:onRightMouseUp(x, y)
    local cell = self:cellAt(x, y)
    if cell and (cell.kind == "grip" or cell.kind == "toggle") then
        playClick()
        self.horizontal = not self.horizontal
        saveState({ horizontal = self.horizontal })
        return true
    end
    return false
end

function P:setCollapsed(on)
    self.collapsed = on and true or false
    saveState({ collapsed = self.collapsed })
end

-- Criacao ------------------------------------------------------------------------------------

local function defaultPosition()
    local sh = getCore():getScreenHeight()
    if ISChat and ISChat.instance then
        local chat = ISChat.instance
        return chat:getX(), max(0, chat:getY() - 12 - (PAD * 2 + TILE))
    end
    return 15, max(0, sh - 400 - 12 - (PAD * 2 + TILE))
end

function Dock.ensure()
    if Dock.instance and Dock.instance.javaObject then return Dock.instance end
    if not getPlayer or not getPlayer() then return nil end
    local st = state() or {}
    local x, y = tonumber(st.x), tonumber(st.y)
    if x == nil or y == nil then x, y = defaultPosition() end
    local panel = P:new(x, y)
    panel.collapsed = st.collapsed == true
    panel.horizontal = st.horizontal == true
    panel:initialise()
    panel:addToUIManager()
    Dock.instance = panel
    return panel
end

local function ensureLater()
    if Dock.ensure() then
        Events.OnTick.Remove(ensureLater)
    end
end

function Dock.register(def)
    if type(def) ~= "table" or type(def.id) ~= "string" then
        print("[RZUI.HudDock] register sem id")
        return false
    end
    def.group = def.group or "main"
    def._tex = nil
    Dock.items[def.id] = def
    if not Dock.ensure() then
        Events.OnTick.Remove(ensureLater)
        Events.OnTick.Add(ensureLater)
    end
    return true
end

function Dock.unregister(id)
    Dock.items[id] = nil
end

function Dock.has(id)
    return Dock.items[id] ~= nil
end

function Dock.isCollapsed()
    return Dock.instance ~= nil and Dock.instance.collapsed == true
end

function Dock.setCollapsed(on)
    if Dock.instance then Dock.instance:setCollapsed(on) end
end

-- Posicao do botao de um item na tela, para quem precisa ancorar algo nele.
function Dock.getItemRect(id)
    local panel = Dock.instance
    if not (panel and panel.javaObject) then return nil end
    for _, c in ipairs(panel.cells or {}) do
        if c.kind == "item" and c.def.id == id then
            return panel:getAbsoluteX() + c.x, panel:getAbsoluteY() + c.y, c.w, c.h
        end
    end
    return nil
end

-- Remove a barra (troca de personagem / morte: os mods registram de novo ao criar o HUD).
function Dock.remove()
    if Dock.instance and Dock.instance.javaObject then Dock.instance:removeFromUIManager() end
    Dock.instance = nil
end

return Dock
