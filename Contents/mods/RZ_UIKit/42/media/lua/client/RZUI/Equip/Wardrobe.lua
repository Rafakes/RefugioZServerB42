--[[ RZUI/Equip/Wardrobe.lua --------------------------------------------------------------------

    GUARDA-ROUPA (RZUI.Wardrobe): janela do painel de equipamento, aberta pelo botao de cabide.
    Os dados e as regras estao em Equip/Outfits.lua; aqui e so a janela.

        esquerda   lista: "Novo conjunto" + os conjuntos salvos (simbolo, nome, pecas achadas / total)
        direita    o que o conjunto tem:
                     novo  -> boneco 3D do personagem como esta agora + opcoes (mochila, cinto) + simbolo
                              + botao Salvar (pede o nome)
                     salvo -> simbolo, nome, pecas (icone; as que sumiram ficam apagadas e marcadas),
                              protecao e calor da soma das pecas, e os botoes:
                                Vestir       veste as pecas que faltam vestir
                                Trocar       tira o que nao e do conjunto (guarda cada peca onde as do mesmo tipo ja
                                             ficam) e veste o conjunto
                                Substituir   regrava o conjunto com o que voce veste agora
                                Renomear / Excluir

    O botao de recolher da barra enrola a janela ate a barra de titulo (comportamento da janela do kit).
    LIMITE: a previa 3D so existe para o que o personagem veste agora (o jogo nao tem como vestir um
    modelo 3D avulso por Lua com seguranca); conjunto salvo mostra as pecas em icones.
]]

require "RZUI/Window"
require "RZUI/Button"
require "RZUI/List"
require "RZUI/Draw"
require "RZUI/Icons"
require "RZUI/Toast"
require "ISUI/ISUI3DModel"
require "ISUI/ISTextBox"
require "ISUI/ISModalDialog"
require "RZUI/Equip/Outfits"
require "RZUI/Equip/Slot"

RZUI.Wardrobe = RZUI.Window:derive("RZUI_Wardrobe")
local W = RZUI.Wardrobe
local T = RZUI.T
local D = RZUI.Draw
local E = RZUI.Equip

local floor, max, min = math.floor, math.max, math.min

W.instances = W.instances or {}

local LIST_W = 200
local PIECE = 36                -- lado do icone de peca

-- Construcao -------------------------------------------------------------------------------------

function W:new(player, equipPanel)
    local o = RZUI.Window.new(self, 0, 0, 680, 460, getText("UI_RZUI_Wardrobe_Title"))
    o.player = player
    o.pn = player:getPlayerNum()
    o.equipPanel = equipPanel
    o.opacityRegion = "inventory"   -- transparencia junto com o inventario (RZUI/Opacity.lua)
    o.sel = nil                 -- id do conjunto selecionado (nil = novo)
    o.optBags, o.optBelt = false, false
    o.symbol = E.SYMBOLS[1]
    o.tick = 0
    o.pin = true
    o.statusCache = {}
    o.hits = {}                 -- retangulos clicaveis desenhados (opcoes, simbolos)
    return o
end

local function button(self, title, icon, kind, fn)
    local b = RZUI.Button:new(0, 0, 100, T.btnH, title, self, fn, { kind = kind, icon = icon })
    b:initialise()
    b:instantiate()
    self:addChild(b)
    return b
end

function W:createChildren()
    RZUI.Window.createChildren(self)

    self.list = RZUI.List:new(0, 0, LIST_W, 100)
    self.list:setBackground("content")
    self.list:setOnSelect(self, self.onListSelect)
    self.list:setEmptyText(getText("UI_RZUI_Wardrobe_Empty"))
    self.list:initialise()
    self.list:instantiate()
    self:addChild(self.list)

    self.btnSave = button(self, getText("UI_RZUI_Wardrobe_Save"), "check", "primary", self.onSave)
    self.btnWear = button(self, getText("UI_RZUI_Wardrobe_Wear"), "hanger", "primary", self.onWear)
    self.btnSwitch = button(self, getText("UI_RZUI_Wardrobe_Switch"), "swap", "neutral", self.onSwitch)
    self.btnUpdate = button(self, getText("UI_RZUI_Wardrobe_Update"), "refresh", "neutral", self.onUpdate)
    self.btnRename = button(self, getText("UI_RZUI_Wardrobe_Rename"), "edit", "neutral", self.onRename)
    self.btnDelete = button(self, getText("UI_RZUI_Wardrobe_Delete"), "trash", "danger", self.onDelete)
    self.btnWear.tooltip = getText("UI_RZUI_Wardrobe_Wear_Tip")
    self.btnSwitch.tooltip = getText("UI_RZUI_Wardrobe_Switch_Tip")
    self.btnUpdate.tooltip = getText("UI_RZUI_Wardrobe_Update_Tip")

    local avatar = ISUI3DModel:new(0, 0, 100, 100)
    avatar:setVisible(true)
    self:addChild(avatar)
    avatar:setOutfitName("Foreman", false, false)
    avatar:setState("idle")
    avatar:setDirection(IsoDirections.S)
    avatar:setIsometric(false)
    avatar:setCharacter(self.player)
    self.avatar = avatar

    self:layoutAll()
    self:reloadList()
end

-- Layout -----------------------------------------------------------------------------------------

function W:layoutAll()
    local th = self:titleBarHeight()
    local pad = T.padWindow
    local w, h = self.width, self.height
    self.layoutW, self.layoutH = w, h

    self.list:setX(pad); self.list:setY(th + pad)
    self.list:setWidth(LIST_W); self.list:setHeight(h - th - 2 * pad)

    local dx = pad + LIST_W + T.space.md
    local dw = w - dx - pad
    self.detail = { x = dx, y = th + pad, w = dw, h = h - th - 2 * pad }

    -- botoes na base do detalhe (os visiveis dependem do modo)
    local by = h - pad - T.btnH
    local gap = T.space.sm
    local bw = floor((dw - 2 * gap) / 3)
    local function place(b, col, row)
        b:setX(dx + col * (bw + gap)); b:setY(by - row * (T.btnH + gap)); b:setWidth(bw)
    end
    place(self.btnWear, 0, 1); place(self.btnSwitch, 1, 1); place(self.btnUpdate, 2, 1)
    place(self.btnRename, 0, 0); place(self.btnDelete, 1, 0)
    self.btnSave:setX(dx); self.btnSave:setY(by); self.btnSave:setWidth(dw)

    -- boneco do "novo conjunto"
    local ah = h - th - 2 * pad - 3 * T.btnH - 6 * T.space.sm - 20
    self.avatarRect = { x = dx, y = th + pad + T.fontH.body + T.space.md, w = min(dw, 220), h = max(80, ah) }
    self.avatar:setX(self.avatarRect.x); self.avatar:setY(self.avatarRect.y)
    self.avatar:setWidth(self.avatarRect.w); self.avatar:setHeight(self.avatarRect.h)

    self:syncMode()
end

-- Dados ------------------------------------------------------------------------------------------

function W:selected()
    if not self.sel then return nil end
    return E.outfitById(self.player, self.sel)
end

function W:reloadList()
    local items = { { label = getText("UI_RZUI_Wardrobe_New"), icon = "plus", outfit = false } }
    local at = 1
    self.statusCache = {}
    for _, o in ipairs(E.outfits(self.player)) do
        local st = E.outfitStatus(self.player, o)
        self.statusCache[o.id] = st
        items[#items + 1] = {
            label = o.name, icon = o.symbol, outfit = o,
            right = st.found .. "/" .. st.total,
        }
        if o.id == self.sel then at = #items end
    end
    self.list:setItems(items, true)
    self.list:setSelected(at, true)
end

function W:onListSelect(item)
    if item and item.outfit then
        self.sel = item.outfit.id
        self.optBags, self.optBelt, self.symbol = item.outfit.bags, item.outfit.belt, item.outfit.symbol
    else
        self.sel = nil
    end
    self:syncMode()
end

function W:syncMode()
    local isNew = self.sel == nil
    self.btnSave:setVisible(isNew)
    self.avatar:setVisible(isNew)
    for _, b in ipairs({ self.btnWear, self.btnSwitch, self.btnUpdate, self.btnRename, self.btnDelete }) do
        b:setVisible(not isNew)
    end
end

-- Acoes ------------------------------------------------------------------------------------------

local function askName(self, title, default, fn)
    local modal = ISTextBox:new(0, 0, 320, 160, title, default, self, fn, self.pn)
    modal:initialise()
    modal:addToUIManager()
    return modal
end

local function nameOf(button)
    if button.internal ~= "OK" then return nil end
    local text = button.parent.entry:getText()
    if not text or text == "" then return nil end
    return text
end

function W:onSave()
    local _, all = E.collect(self.player)
    if #all == 0 then
        RZUI.Toast.show(getText("UI_RZUI_Wardrobe_NothingWorn"), "warn")
        return
    end
    local default = getText("UI_RZUI_Wardrobe_DefaultName", #E.outfits(self.player) + 1)
    askName(self, getText("UI_RZUI_Wardrobe_NamePrompt"), default, self.onSaveNamed)
end

function W:onSaveNamed(button)
    local name = nameOf(button)
    if not name then return end
    local o = E.saveOutfit(self.player, name, self.symbol, self.optBags, self.optBelt)
    self.sel = o.id
    self:reloadList()
    self:syncMode()
    RZUI.Toast.show(getText("UI_RZUI_Wardrobe_Saved", name), "good")
end

function W:onWear()
    local o = self:selected()
    if not o then return end
    local st, rows = E.outfitStatus(self.player, o)
    if st.found == 0 then
        RZUI.Toast.show(getText("UI_RZUI_Wardrobe_NoneFound"), "bad")
        return
    end
    E.wearOutfit(self.player, o)
    if st.missing > 0 then RZUI.Toast.show(getText("UI_RZUI_Wardrobe_SomeMissing", st.missing), "warn") end
end

function W:onSwitch()
    local o = self:selected()
    if not o then return end
    local st = E.outfitStatus(self.player, o)
    if st.found == 0 then
        RZUI.Toast.show(getText("UI_RZUI_Wardrobe_NoneFound"), "bad")
        return
    end
    E.switchToOutfit(self.player, o)
    if st.missing > 0 then RZUI.Toast.show(getText("UI_RZUI_Wardrobe_SomeMissing", st.missing), "warn") end
end

function W:onUpdate()
    local o = self:selected()
    if not o then return end
    o.bags, o.belt, o.symbol = self.optBags, self.optBelt, self.symbol
    E.updateOutfit(self.player, o)
    self:reloadList()
    RZUI.Toast.show(getText("UI_RZUI_Wardrobe_Updated", o.name), "good")
end

function W:onRename()
    local o = self:selected()
    if not o then return end
    askName(self, getText("UI_RZUI_Wardrobe_NamePrompt"), o.name, self.onRenamed)
end

function W:onRenamed(button)
    local name = nameOf(button)
    local o = self:selected()
    if not name or not o then return end
    E.renameOutfit(o, name, nil)
    self:reloadList()
end

function W:onDelete()
    local o = self:selected()
    if not o then return end
    local modal = ISModalDialog:new(0, 0, 300, 140, getText("UI_RZUI_Wardrobe_DeleteConfirm", o.name), true,
        self, self.onDeleteConfirmed, self.pn)
    modal:initialise()
    modal:addToUIManager()
end

function W:onDeleteConfirmed(button)
    if button.internal ~= "YES" then return end
    local o = self:selected()
    if not o then return end
    E.deleteOutfit(self.player, o.id)
    self.sel = nil
    self:reloadList()
    self:syncMode()
end

-- Cliques nas opcoes e simbolos --------------------------------------------------------------------

function W:onMouseDown(x, y)
    for _, h in ipairs(self.hits) do
        if x >= h.x and x < h.x + h.w and y >= h.y and y < h.y + h.h then
            h.fn(self)
            return true
        end
    end
    return RZUI.Window.onMouseDown(self, x, y)
end

local function toggleBags(self) self.optBags = not self.optBags end
local function toggleBelt(self) self.optBelt = not self.optBelt end

-- Desenho ----------------------------------------------------------------------------------------

local function checkbox(self, x, y, on, label, fn)
    local s = 16
    D.fill(self, x, y, s, s, "chip", "content")
    D.outline(self, x, y, s, s, "chip", on and "label" or "border")
    if on then RZUI.Icons.draw(self, "check", x, y, s, "good") end
    D.text(self, label, x + s + T.space.sm, y + floor((s - T.fontH.body) / 2), "text", "body")
    local used = s + T.space.sm + D.textW(label, "body")
    self.hits[#self.hits + 1] = { x = x, y = y, w = used, h = s, fn = fn }
    return used
end

local function symbolRow(self, x, y, w)
    local cell = 28
    local per = max(1, floor(w / cell))
    for i, name in ipairs(E.SYMBOLS) do
        local cx = x + ((i - 1) % per) * cell
        local cy = y + floor((i - 1) / per) * cell
        local on = (name == self.symbol)
        D.fill(self, cx, cy, cell - 4, cell - 4, "chip", on and "hover" or "content")
        D.outline(self, cx, cy, cell - 4, cell - 4, "chip", on and "label" or "border")
        RZUI.Icons.draw(self, name, cx + 2, cy + 2, 16 + 4, on and "text" or "dim")
        self.hits[#self.hits + 1] = {
            x = cx, y = cy, w = cell - 4, h = cell - 4,
            fn = function(s)
                s.symbol = name
                local o = s:selected()
                if o then E.renameOutfit(o, nil, name); s:reloadList() end
            end,
        }
    end
    return y + math.ceil(#E.SYMBOLS / per) * cell
end

local STATS = {
    { "UI_RZUI_Wardrobe_StatBite", "bite" }, { "UI_RZUI_Wardrobe_StatScratch", "scratch" },
    { "UI_RZUI_Wardrobe_StatBullet", "bullet" }, { "UI_RZUI_Wardrobe_StatWarmth", "insulation" },
    { "UI_RZUI_Wardrobe_StatWind", "wind" },
}

--- Protecao e calor: rotulos alinhados a esquerda, valores numa coluna logo depois do rotulo mais largo.
local function statLines(self, x, y, s)
    local col = 0
    for _, st in ipairs(STATS) do col = max(col, D.textW(getText(st[1]), "body")) end
    for _, st in ipairs(STATS) do
        D.text(self, getText(st[1]), x, y, "label", "body")
        D.text(self, string.format("%.1f", s[st[2]]), x + col + T.space.md, y, "text", "body")
        y = y + T.fontH.body + 2
    end
    return y
end

function W:renderNew(d)
    D.text(self, getText("UI_RZUI_Wardrobe_NewTitle"), d.x, d.y, "text", "section")
    -- caixa do boneco
    local a = self.avatarRect
    D.fill(self, a.x, a.y, a.w, a.h, "card", "content")
    D.outline(self, a.x, a.y, a.w, a.h, "card", "border", 0.6)

    local x = a.x + a.w + T.space.md
    local w = d.x + d.w - x
    local y = a.y
    D.text(self, getText("UI_RZUI_Wardrobe_Options"), x, y, "label", "body")
    y = y + T.fontH.body + T.space.sm
    checkbox(self, x, y, self.optBags, getText("UI_RZUI_Wardrobe_OptBags"), toggleBags)
    y = y + 24
    checkbox(self, x, y, self.optBelt, getText("UI_RZUI_Wardrobe_OptBelt"), toggleBelt)
    y = y + 24 + T.space.sm
    D.text(self, getText("UI_RZUI_Wardrobe_Symbol"), x, y, "label", "body")
    y = y + T.fontH.body + T.space.sm
    symbolRow(self, x, y, w)
end

function W:renderSaved(d, o)
    local th = T.fontH.section
    RZUI.Icons.draw(self, o.symbol, d.x, d.y + floor((th - 20) / 2), 20, "text")
    D.text(self, D.truncate(o.name, d.w - 30, "section"), d.x + 28, d.y, "text", "section")
    local y = d.y + th + T.space.sm

    local used = checkbox(self, d.x, y, self.optBags, getText("UI_RZUI_Wardrobe_OptBags"), toggleBags)
    checkbox(self, d.x + used + T.space.lg, y, self.optBelt, getText("UI_RZUI_Wardrobe_OptBelt"), toggleBelt)
    y = y + 24
    D.text(self, getText("UI_RZUI_Wardrobe_Symbol"), d.x, y, "label", "body")
    y = symbolRow(self, d.x, y + T.fontH.body + 4, d.w) + T.space.sm

    -- pecas
    D.text(self, getText("UI_RZUI_Wardrobe_Pieces"), d.x, y, "label", "body")
    y = y + T.fontH.body + 4
    local st, rows = E.outfitStatus(self.player, o)
    local per = max(1, floor(d.w / (PIECE + 4)))
    local found = {}
    for i, e in ipairs(rows) do
        local cx = d.x + ((i - 1) % per) * (PIECE + 4)
        local cy = y + floor((i - 1) / per) * (PIECE + 4)
        D.fill(self, cx, cy, PIECE, PIECE, "card", "card")
        if e.item then
            found[#found + 1] = e.item
            E.drawItem(self, e.item, cx + 2, cy + 2, PIECE - 4, PIECE - 4, e.worn and 1 or 0.7)
            D.outline(self, cx, cy, PIECE, PIECE, "card", e.worn and "good" or "border")
        else
            RZUI.Icons.draw(self, "warning", cx + floor((PIECE - 16) / 2), cy + floor((PIECE - 16) / 2), 16, "warn")
            D.outline(self, cx, cy, PIECE, PIECE, "card", "warn", 0.7)
        end
    end
    y = y + math.ceil(max(1, #rows) / per) * (PIECE + 4)

    local line = getText("UI_RZUI_Wardrobe_Status", st.found, st.total, st.worn)
    D.text(self, line, d.x, y, st.missing > 0 and "warn" or "label", "body")
    y = y + T.fontH.body + T.space.sm

    -- protecao e calor
    statLines(self, d.x, y, E.stats(found))
end

function W:render()
    RZUI.Window.render(self)
    if self.isCollapsed then return end
    self.hits = {}
    local d = self.detail
    if not d then return end
    local o = self:selected()
    if o then self:renderSaved(d, o) else self:renderNew(d) end
end

function W:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed or not self.detail then return end
    local d = self.detail
    D.fill(self, d.x - 6, d.y - 6, d.w + 12, d.h + 12, "card", "card")
end

function W:update()
    ISCollapsableWindow.update(self)
    self.tick = self.tick + 1
    if self.layoutW ~= self.width or self.layoutH ~= self.height then self:layoutAll() end
    if self.tick % 30 == 0 then self:reloadList() end
    if self.tick % 20 == 0 and self.avatar:getIsVisible() then self.avatar:setCharacter(self.player) end
    -- o conjunto selecionado sumiu (apagado por outro caminho): volta ao "novo"
    if self.sel and not self:selected() then
        self.sel = nil
        self:reloadList()
        self:syncMode()
    end
end

-- Abrir / fechar -----------------------------------------------------------------------------------

function W:close()
    W.instances[self.pn] = nil
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
end

function W.closeFor(player)
    local inst = W.instances[player:getPlayerNum()]
    if inst then inst:close() end
end

function W.toggle(player, equipPanel)
    local pn = player:getPlayerNum()
    local inst = W.instances[pn]
    if inst then inst:close() return end
    local win = W:new(player, equipPanel)
    win:initialise()
    win:instantiate()
    -- ao lado do painel de equipamento (ou do inventario), no lado com mais espaco
    local ref = equipPanel or getPlayerInventory(pn)
    local sw = getCore():getScreenWidth()
    local x = ref:getAbsoluteX() + ref:getWidth() + T.space.sm
    if x + win.width > sw then x = max(0, ref:getAbsoluteX() - win.width - T.space.sm) end
    win:setX(x); win:setY(ref:getAbsoluteY())
    win:addToUIManager()
    win:setVisible(true)
    W.instances[pn] = win
end

return W
