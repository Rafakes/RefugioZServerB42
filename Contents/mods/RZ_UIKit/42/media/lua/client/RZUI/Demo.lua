--[[ RZUI/Demo.lua ---------------------------------------------------------------------------

    Janela de DEMONSTRACAO do kit (so em debug). Usa os widgets reais: TabBar, Button, List,
    Toast e Icons. Serve para validar texturas, tokens e widgets no jogo.

    Abas:  Componentes (texto, chips, botoes, paleta) | Lista (500 linhas virtuais) | Icones

    Abrir: modo debug + tecla F8 (RZUI.DEMO_KEY), ou no console Lua: RZUI.openDemo()

    Os textos aqui sao literais de proposito (tela de teste). Telas reais usam getText().
]]

require "RZUI/Window"
require "RZUI/TabBar"
require "RZUI/Button"
require "RZUI/List"
require "RZUI/Toast"
require "RZUI/Icons"

RZUI_Demo = RZUI.Window:derive("RZUI_Demo")
local T = RZUI.T
local D = RZUI.Draw
local floor = math.floor

local WIN_W, WIN_H = 560, 448
local SWATCHES = { "window", "title", "card", "hover", "accent", "good", "warn", "bad" }
local ICON_COLS = 6

function RZUI_Demo:new(x, y)
    local o = RZUI.Window.new(self, x, y, WIN_W, WIN_H, "RZ UIKit - demonstracao")
    o.tab = "comp"
    return o
end

function RZUI_Demo:cardRect()
    local cx, cy, cw, ch = self:contentRect()
    local top = cy + T.btnH
    return cx, top, cw, ch - T.btnH
end

function RZUI_Demo:createChildren()
    RZUI.Window.createChildren(self)

    local cx, cy, cw = self:contentRect()
    local _, cardY, _, cardH = self:cardRect()
    local p = T.pad

    self.tabBar = RZUI.TabBar:new(cx, cy, cw)
    self.tabBar:setTabs({
        { id = "comp",  label = "Componentes", icon = "gear" },
        { id = "lista", label = "Lista",       icon = "users" },
        { id = "icons", label = "Icones",      icon = "star" },
    })
    self.tabBar:setOnChange(self, self.onTabChange)
    self:addChild(self.tabBar)

    -- Aba Componentes: botoes reais
    local bw, bh = 112, T.btnH
    local by = cardY + cardH - p - bh
    local x = cx + p
    self.compWidgets = {}
    local function add(btn)
        self:addChild(btn)
        table.insert(self.compWidgets, btn)
    end
    add(RZUI.Button:new(x, by, bw, bh, "Neutro", self, self.onToast, { icon = "info" }))
    add(RZUI.Button:new(x + (bw + T.space.sm), by, bw, bh, "Primario", self, self.onToast, { kind = "primary", icon = "check" }))
    add(RZUI.Button:new(x + 2 * (bw + T.space.sm), by, bw, bh, "Perigo", self, self.onToast, { kind = "danger", icon = "trash" }))
    local off = RZUI.Button:new(x + 3 * (bw + T.space.sm), by, bw, bh, "Desativado", self, self.onToast)
    off:setEnable(false)
    add(off)
    add(RZUI.Button:new(x + 4 * (bw + T.space.sm), by, bh, bh, "", self, self.onToast, { kind = "ghost", icon = "refresh" }))
    self.toastKinds = { "info", "good", "warn", "bad" }
    self.toastIndex = 0

    -- Aba Lista: lista virtual de 500 linhas
    local items = {}
    local icons = { "user", "star", "trophy", "heart", "car", "home" }
    for i = 1, 500 do
        items[i] = { label = string.format("Jogador %03d", i), icon = icons[(i % #icons) + 1],
                     right = tostring(5000 - i * 7) .. " pts" }
    end
    self.list = RZUI.List:new(cx + p, cardY + p, cw - 2 * p, cardH - 2 * p - T.fontH.meta - T.space.sm)
    self.list:setItems(items)
    self.list:setSelected(3, true)
    self.list:setOnSelect(self, function(self, item, index)
        RZUI.Toast.show("Selecionado: " .. item.label, "info", 3)
    end)
    self:addChild(self.list)

    self:applyTab()
end

function RZUI_Demo:onTabChange(id)
    self.tab = id
    self:applyTab()
end

function RZUI_Demo:applyTab()
    local comp = (self.tab == "comp")
    for _, w in ipairs(self.compWidgets) do w:setVisible(comp) end
    self.list:setVisible(self.tab == "lista")
end

function RZUI_Demo:onToast()
    self.toastIndex = (self.toastIndex % #self.toastKinds) + 1
    local kind = self.toastKinds[self.toastIndex]
    local msg = {
        info = "Aviso informativo: tudo certo por aqui.",
        good = "Salvo com sucesso. Seu progresso foi gravado no servidor.",
        warn = "Atencao: o cooldown desta acao termina em 30 segundos.",
        bad  = "Acao negada: voce nao tem permissao para fazer isso agora.",
    }
    RZUI.Toast.show(msg[kind], kind)
end

function RZUI_Demo:drawComponents(cardX, cardY, cardW)
    local p = T.pad
    local x = cardX + p
    local y = cardY + p
    local rowW = cardW - 2 * p

    D.text(self, "Titulo de secao (Medium)", x, y, "text", "section")
    y = y + T.fontH.section + T.space.xs
    D.text(self, "Corpo em Small, texto principal", x, y, "text", "body")
    y = y + T.fontH.body + T.space.xs
    D.text(self, "Rotulo secundario em Small", x, y, "label", "body")
    y = y + T.fontH.body + T.space.xs
    D.text(self, "Metadado em NewSmall", x, y, "dim", "meta")
    y = y + T.fontH.meta + T.space.md

    -- chips de estado, cada um com icone (cor nunca sozinha)
    local cx = x
    local function chip(icon, label, color)
        local h = T.snap(T.fontH.body + 4)
        local w = D.textW(label, "body") + 3 * T.space.sm + 16
        D.fill(self, cx, y, w, h, "chip", color, 0.18)
        D.outline(self, cx, y, w, h, "chip", color, 0.9)
        RZUI.Icons.draw(self, icon, cx + T.space.sm, y + floor((h - 16) / 2), 16, color)
        D.text(self, label, cx + 2 * T.space.sm + 16, y + floor((h - T.fontH.body) / 2), color, "body")
        cx = cx + w + T.space.sm
    end
    chip("check", "Online", "good")
    chip("clock", "Cooldown 30s", "warn")
    chip("close", "Negado", "bad")
    y = y + T.snap(T.fontH.body + 4) + T.space.md

    -- linha selecionada
    local rowH = T.snap(T.fontH.body + T.rowPad)
    D.fill(self, x, y + 1, rowW, rowH - 2, "chip", "hover")
    D.rect(self, x, y + 1, T.accentBar, rowH - 2, "accent")
    RZUI.Icons.draw(self, "user", x + T.accentBar + T.space.sm, y + floor((rowH - 16) / 2), 16, "text")
    D.text(self, "Linha selecionada de uma lista", x + T.accentBar + T.space.sm + 20,
        y + floor((rowH - T.fontH.body) / 2), "text", "body")
    y = y + rowH
    RZUI.Icons.draw(self, "user", x + T.accentBar + T.space.sm, y + floor((rowH - 16) / 2), 16, "label")
    D.text(self, "Linha normal", x + T.accentBar + T.space.sm + 20,
        y + floor((rowH - T.fontH.body) / 2), "label", "body")
    y = y + rowH + T.space.md

    -- paleta
    local sw = 24
    local step = floor(rowW / #SWATCHES)
    for i, name in ipairs(SWATCHES) do
        local sx = x + (i - 1) * step
        D.fill(self, sx, y, sw, sw, "chip", name)
        D.outline(self, sx, y, sw, sw, "chip", "border")
        D.text(self, name, sx, y + sw + 2, "dim", "meta")
    end
end

function RZUI_Demo:drawIcons(cardX, cardY, cardW)
    local p = T.pad
    local cell = floor((cardW - 2 * p) / ICON_COLS)
    local rowH = 24 + T.fontH.meta + T.space.md
    for i, name in ipairs(RZUI.Icons.names) do
        local col, row = (i - 1) % ICON_COLS, floor((i - 1) / ICON_COLS)
        local x = cardX + p + col * cell
        local y = cardY + p + row * rowH
        RZUI.Icons.draw(self, name, x, y, 24, "text")
        RZUI.Icons.draw(self, name, x + 28, y + 4, 16, "label")
        D.text(self, name, x, y + 26, "dim", "meta")
    end
end

function RZUI_Demo:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed then return end

    local cardX, cardY, cardW, cardH = self:cardRect()
    D.fill(self, cardX, cardY, cardW, cardH, "card", "card")
    D.outline(self, cardX, cardY, cardW, cardH, "card", "border")

    if self.tab == "comp" then
        self:drawComponents(cardX, cardY, cardW)
    elseif self.tab == "icons" then
        self:drawIcons(cardX, cardY, cardW)
    end
end

function RZUI_Demo:render()
    -- rodape da aba Lista: quantas linhas foram realmente desenhadas neste quadro
    if self.tab == "lista" and not self.isCollapsed then
        local cardX, cardY, cardW, cardH = self:cardRect()
        D.text(self, string.format("%d itens, %d linhas desenhadas (lista virtual)",
            self.list.count, self.list.visibleCount),
            cardX + T.pad, cardY + cardH - T.pad - T.fontH.meta, "dim", "meta")
    end
    RZUI.Window.render(self)
end

-- Abrir / alternar -----------------------------------------------------------------------------

function RZUI.openDemo()
    local inst = RZUI_Demo.instance
    if inst then
        inst:setVisible(not inst:getIsVisible())
        if inst:getIsVisible() then inst:bringToTop() end
        return inst
    end
    local core = getCore()
    inst = RZUI_Demo:new(floor((core:getScreenWidth() - WIN_W) / 2), floor((core:getScreenHeight() - WIN_H) / 2))
    inst:initialise()
    inst:addToUIManager()
    inst:setVisible(true)
    RZUI_Demo.instance = inst
    return inst
end

RZUI.DEMO_KEY = Keyboard.KEY_F8

Events.OnKeyPressed.Add(function(key)
    if key == RZUI.DEMO_KEY and getDebug() then
        RZUI.openDemo()
    end
end)
