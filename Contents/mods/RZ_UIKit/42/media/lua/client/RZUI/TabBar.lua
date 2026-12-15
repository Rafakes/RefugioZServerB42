--[[ RZUI/TabBar.lua -----------------------------------------------------------------------

    Barra de abas: so o TOPO das abas e arredondado; a aba ativa tem a cor do cartao (`card`) e o
    indicador vermelho de 2 px embaixo; as inativas ficam na cor da barra de titulo; hover clareia.
    A barra tem T.btnH de altura e NAO desenha o conteudo: ponha um cartao (`card`) logo abaixo.

        local tabs = RZUI.TabBar:new(cx, cy, cw)
        tabs:setTabs({
            { id = "geral",  label = getText("UI_X_Geral"),  icon = "home" },
            { id = "alertas", label = getText("UI_X_Alertas"), icon = "bell", badge = 3 },
        })
        tabs:setOnChange(self, self.onTabChange)     -- fn(self, id, tab)
        tabs:setActive("geral")
        self:addChild(tabs)

    `badge` > 0 desenha um selo vermelho com o numero (selo e detalhe permitido do vermelho).

    MODO COMPACTO (muitas abas numa janela estreita): `tabs:setCompact(true)`. Aba com icone e
    inativa mostra SO o icone (o rotulo vira dica no hover); a ativa mostra icone + rotulo. Aba sem
    icone continua com o rotulo.
]]

require "ISUI/ISPanel"
require "RZUI/Draw"
require "RZUI/Icons"

RZUI.TabBar = ISPanel:derive("RZUI_TabBar")
local TB = RZUI.TabBar
local T = RZUI.T
local D = RZUI.Draw

local floor, max = math.floor, math.max

local MIN_W = 72
local MIN_SHRINK_W = 28    -- piso so para nao sumir; abaixo disso o rotulo e truncado a ""

function TB:new(x, y, width)
    local o = ISPanel.new(self, x, y, width, T.btnH)
    o.background = false
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.tabs = {}
    o.active = nil
    o.hoverIndex = nil
    o.cells = {}                -- { x =, w = } por aba, calculado em relayout()
    o.laidOutWidth = -1
    o.compact = false
    return o
end

local function iconPx()
    return T.fontH.body > 16 and 24 or 16
end

function TB:setTabs(tabs)
    self.tabs = tabs or {}
    if not self.active and self.tabs[1] then self.active = self.tabs[1].id end
    self.laidOutWidth = -1
end

function TB:setOnChange(target, fn)
    self.onChangeTarget = target
    self.onChangeFn = fn
end

function TB:getActive() return self.active end

function TB:setCompact(on)
    self.compact = on and true or false
    self.laidOutWidth = -1
end

--- Aba que, no modo compacto, mostra so o icone.
local function iconOnly(self, tab)
    return self.compact and tab.icon ~= nil and tab.id ~= self.active
end

function TB:setActive(id, silent)
    if self.active == id then return end
    self.active = id
    if self.compact then self.laidOutWidth = -1 end   -- a ativa muda de largura
    if not silent and self.onChangeFn then
        for _, tab in ipairs(self.tabs) do
            if tab.id == id then
                self.onChangeFn(self.onChangeTarget, id, tab)
                break
            end
        end
    end
end

function TB:setBadge(id, count)
    for _, tab in ipairs(self.tabs) do
        if tab.id == id then tab.badge = count end
    end
end

--- Calcula x e largura de cada aba: natural (texto + icone + padding) e, se passar da largura da
--- barra, encolhe proporcionalmente (rotulo truncado).
function TB:relayout()
    local pad = T.space.md
    local isz = iconPx()
    local gap = T.space.xs
    local natural, total = {}, 0
    for i, tab in ipairs(self.tabs) do
        local w
        if iconOnly(self, tab) then
            w = isz + 2 * pad
        else
            w = D.textW(tab.label or "", "body") + 2 * pad
            if tab.icon then w = w + isz + gap end
            w = max(MIN_W, w)
        end
        natural[i] = w
        total = total + w
    end
    local avail = self.width - (#self.tabs - 1) * T.space.xs
    local scale = total > avail and (avail / total) or 1
    local x = 0
    self.cells = {}
    for i = 1, #self.tabs do
        local w = floor(natural[i] * scale)
        if scale < 1 then w = max(MIN_SHRINK_W, w) end
        self.cells[i] = { x = x, w = w }
        x = x + w + T.space.xs
    end
    self.laidOutWidth = self.width
end

local function indexAt(self, mx, my)
    if my < 0 or my >= self.height then return nil end
    for i, c in ipairs(self.cells) do
        if mx >= c.x and mx < c.x + c.w then return i end
    end
    return nil
end

function TB:onMouseMove(dx, dy)
    self.hoverIndex = indexAt(self, self:getMouseX(), self:getMouseY())
end

function TB:onMouseMoveOutside(dx, dy)
    self.hoverIndex = nil
end

-- Dica com o rotulo das abas que mostram so o icone (modo compacto). ISToolTip do jogo, criado sob
-- demanda; sem ele (teste offline) nada acontece.
function TB:updateHint()
    local tab = self.hoverIndex and self.tabs[self.hoverIndex] or nil
    local want = (tab and iconOnly(self, tab) and self:isMouseOver()) and (tab.label or "") or nil
    if want == self.hintText then
        if self.hint and want then self.hint:setDescription(want) end
        return
    end
    self.hintText = want
    if not want then
        if self.hint then self.hint:removeFromUIManager(); self.hint = nil end
        return
    end
    if not ISToolTip then return end
    if not self.hint then
        self.hint = ISToolTip:new()
        self.hint:initialise()
        self.hint:setOwner(self)
        self.hint:addToUIManager()
    end
    self.hint:setDescription(want)
end

function TB:removeFromUIManager()
    if self.hint then self.hint:removeFromUIManager(); self.hint = nil; self.hintText = nil end
    ISPanel.removeFromUIManager(self)
end

function TB:onMouseDown(x, y)
    local i = indexAt(self, x, y)
    if i then
        self:setActive(self.tabs[i].id)
        return true
    end
    return false
end

function TB:prerender()
    if self.laidOutWidth ~= self.width then self:relayout() end
    local h = self.height
    local pad = T.space.md
    local isz = iconPx()
    local gap = T.space.xs

    for i, tab in ipairs(self.tabs) do
        local c = self.cells[i]
        local active = (tab.id == self.active)
        local fill = active and "card" or ((i == self.hoverIndex) and "hover" or "title")
        D.fill(self, c.x, 0, c.w, h, "top8", fill)

        local textColor = active and "text" or "label"
        local label = iconOnly(self, tab) and "" or (tab.label or "")
        local iconW = tab.icon and (isz + gap) or 0
        local maxText = c.w - 2 * pad - iconW
        label = D.truncate(label, maxText, "body")
        local tw = label ~= "" and D.textW(label, "body") or 0
        if tw == 0 then iconW = tab.icon and isz or 0 end
        local x = c.x + floor((c.w - (iconW + tw)) / 2)

        if tab.icon then
            RZUI.Icons.draw(self, tab.icon, x, floor((h - isz) / 2), isz, textColor)
            x = x + iconW
        end
        D.text(self, label, x, floor((h - T.accentLine - T.fontH.body) / 2) + 1, textColor, "body")

        if tab.badge and tab.badge > 0 then
            local txt = tab.badge > 99 and "99+" or tostring(tab.badge)
            local bw = max(16, D.textW(txt, "meta") + 8)
            local bh = 16
            local bx = c.x + c.w - bw - 4
            D.fill(self, bx, 4, bw, bh, "chip", "accent")
            D.text(self, txt, bx + floor(bw / 2), 4 + floor((bh - T.fontH.meta) / 2), "text", "meta", "center")
        end

        if active then
            D.accentLine(self, c.x, h - T.accentLine, c.w)
        end
    end
    if self.compact then self:updateHint() end
end

return TB
