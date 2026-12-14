require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "ISUI/ISRichTextPanel"
local WSS = require "WSS/Client"
local FXData = require "WSS/PunkEffectsData"
local CamoFinishes = require "WSS/CamoFinishes"
local Preview3D = require "WSS/Preview3D"
local Window = ISCollapsableWindow:derive("WSSWindow")

-- LAYOUT -------------------------------------------------------------------
local PAD, GAP = 16, 12
local BAR_H = 4 -- barra de progresso de kills nos cartões
local FONT_S, FONT_M, FONT_L, FONT_N = UIFont.Small, UIFont.Medium, UIFont.Large, UIFont.NewSmall

local ACCENT = { r = 0.95, g = 0.50, b = 0.10 }
local GOLD = { r = 1.00, g = 0.82, b = 0.30 }
local GREEN = { r = 0.45, g = 0.90, b = 0.50 }
local RED = { r = 0.95, g = 0.40, b = 0.35 }
local WHITE = { r = 1, g = 1, b = 1 }
local MUTED = { r = 0.70, g = 0.72, b = 0.78 }

local CARD_BG = { r = 0.075, g = 0.085, b = 0.105 }
local CARD_LINE = { r = 0.22, g = 0.25, b = 0.30 }

-- Cor de cada acabamento (prévia tingida + destaques da interface).
local SKIN_COLORS = {
    original = { r = 0.70, g = 0.74, b = 0.80 },
    cobalt = { r = 0.35, g = 0.60, b = 1.00 },
    cyberpunk = { r = 0.76, g = 0.35, b = 1.00 },
    solar = { r = 1.00, g = 0.68, b = 0.35 },
    glacier = { r = 0.55, g = 0.90, b = 1.00 },
    ember = { r = 0.85, g = 0.45, b = 0.15 },
    jade = { r = 0.40, g = 0.92, b = 0.65 },
    ruby = { r = 1.00, g = 0.30, b = 0.38 },
    eclipse = { r = 0.67, g = 0.40, b = 0.87 },
    acidgrin = { r = 0.75, g = 1.00, b = 0.18 },
    pinkriot = { r = 1.00, g = 0.22, b = 0.62 },
    deadstatic = { r = 0.90, g = 0.85, b = 0.80 },
    necrogold = { r = 0.95, g = 0.63, b = 0.15 },
    soulfrost = { r = 0.18, g = 0.85, b = 1.0 },
    bloodreign = { r = 1.0, g = 0.08, b = 0.18 },
    mastery = { r = 1.00, g = 0.86, b = 0.45 },
}

-- Arte de exemplo de cada acabamento (renders da AK47 em media/ui/WSS), usada
-- nas armas que ainda não têm arte própria.
local SKIN_ART = {
    cobalt = "Cobalt", cyberpunk = "Cyberpunk", solar = "Solar", glacier = "Glacier",
    ember = "Ember", jade = "Jade", ruby = "Ruby", eclipse = "Eclipse",
    acidgrin = "AcidGrin", pinkriot = "PinkRiot", deadstatic = "DeadStatic",
    necrogold = "NecroGold", soulfrost = "SoulFrost", bloodreign = "BloodReign",
}

for _, camo in ipairs(CamoFinishes) do
    SKIN_COLORS[camo.id] = camo.color
    if not camo.fullType then SKIN_ART[camo.id] = camo.suffix end
end

-- Cor do fogo do cano (igual aos shaders WSS_PunkFlash_*).
local FX_COLORS = {
    acidgrin = { r = 0.40, g = 1.00, b = 0.04, nameKey = "UI_WSS_FxLime" },
    pinkriot = { r = 1.00, g = 0.06, b = 0.52, nameKey = "UI_WSS_FxPink" },
    deadstatic = { r = 1.00, g = 0.05, b = 0.03, nameKey = "UI_WSS_FxRed" },
    necrogold = { r = 0.95, g = 0.63, b = 0.15, nameKey = "UI_WSS_FxNecroGold" },
    soulfrost = { r = 0.18, g = 0.85, b = 1.0, nameKey = "UI_WSS_FxSoulFrost" },
    bloodreign = { r = 1.0, g = 0.08, b = 0.18, nameKey = "UI_WSS_FxBloodReign" },
}

local TIERS = {
    { key = "UI_WSS_TierCommon", r = 0.65, g = 0.72, b = 0.82 },
    { key = "UI_WSS_TierRare", r = 0.66, g = 0.45, b = 1.00 },
    { key = "UI_WSS_TierLegendary", r = 1.00, g = 0.78, b = 0.20 },
    { key = "UI_WSS_TierMastery", r = 0.88, g = 0.92, b = 1.00 },
}
local TIER_FACTORY = { key = "UI_WSS_TierFactory", r = 0.55, g = 0.58, b = 0.64 }

local TAB_ON = { bg = { r = 0.20, g = 0.12, b = 0.04, a = 1 }, hover = { r = 0.26, g = 0.15, b = 0.05, a = 1 },
    border = { r = 0.95, g = 0.50, b = 0.10, a = 1 }, text = { r = 1, g = 1, b = 1, a = 1 } }
local TAB_OFF = { bg = { r = 0.07, g = 0.08, b = 0.10, a = 1 }, hover = { r = 0.12, g = 0.13, b = 0.16, a = 1 },
    border = { r = 0.25, g = 0.27, b = 0.32, a = 1 }, text = { r = 0.65, g = 0.68, b = 0.74, a = 1 } }
local BUY_ON = { bg = { r = 0.62, g = 0.30, b = 0.04, a = 1 }, hover = { r = 0.85, g = 0.42, b = 0.06, a = 1 },
    border = { r = 0.95, g = 0.50, b = 0.10, a = 1 } }
local BUY_OFF = { bg = { r = 0.09, g = 0.10, b = 0.13, a = 1 }, hover = { r = 0.09, g = 0.10, b = 0.13, a = 1 },
    border = { r = 0.25, g = 0.27, b = 0.32, a = 1 } }

-- HELPERS ------------------------------------------------------------------
local function tw(font, text) return getTextManager():MeasureStringX(font, text) end
local function fh(font) return getTextManager():getFontHeight(font) end

local function fit(font, text, maxW)
    if tw(font, text) <= maxW then return text end
    while #text > 1 and tw(font, text .. "...") > maxW do text = text:sub(1, -2) end
    return text .. "..."
end

local function wrap(font, text, maxW)
    local lines, line = {}, ""
    for word in string.gmatch(text, "%S+") do
        local try = line == "" and word or (line .. " " .. word)
        if line ~= "" and tw(font, try) > maxW then
            lines[#lines + 1] = line
            line = word
        else
            line = try
        end
    end
    if line ~= "" then lines[#lines + 1] = line end
    return lines
end

-- A maestria não tem preço: o tier dela vem do catálogo.
local function tierOf(price, mastery)
    if mastery then return 4 end
    price = price or 0
    if price >= 1000 then return 3 elseif price >= 500 then return 2 end
    return 1
end

-- Skin ainda bloqueada que um desafio de kills pode liberar.
local function challengeOf(data)
    return not data.isOriginal and not data.owned and data.need ~= nil
end

-- Só mostra o efeito quando a skin tem um flash próprio e peças para esta arma.
local function fxOf(fullType, id)
    local parts = FXData.parts[fullType]
    if parts and parts[id] then
        return FX_COLORS[id]
    end
end

local function pulse(speed) return 0.5 + 0.5 * math.sin(getTimestampMs() / speed) end

local function chip(ui, text, x, y, c, filled, right)
    local w, h = tw(FONT_N, text) + 12, fh(FONT_N) + 6
    if right then x = x - w end
    if filled then
        ui:drawRect(x, y, w, h, 0.95, c.r, c.g, c.b)
        ui:drawText(text, x + 6, y + 3, 0.05, 0.05, 0.07, 1, FONT_N)
    else
        ui:drawRect(x, y, w, h, 0.12 + 0.12 * pulse(350), c.r, c.g, c.b)
        ui:drawRectBorder(x, y, w, h, 0.9, c.r, c.g, c.b)
        ui:drawText(text, x + 6, y + 3, c.r, c.g, c.b, 1, FONT_N)
    end
    return w, h
end

local function styleButton(btn, s)
    btn.backgroundColor, btn.backgroundColorMouseOver, btn.borderColor = s.bg, s.hover, s.border
    if s.text then btn.textColor = s.text end
end

-- LINHA DA LISTA (cartão de skin) --------------------------------------------
local function drawCard(list, y, item)
    local h = item.height
    local scroll = list:getYScroll()
    if y + scroll + h < 0 or y + scroll >= list.height then return y + h end
    local win, data = list.window, item.item
    local c = data.color
    local w = list.width - ((list.vscroll and list:isVScrollBarVisible()) and list.vscroll.width or 0)
    local selected = list.selected == item.index
    local hover = list.mouseoverselected == item.index and list:isMouseOver() and not list:isMouseOverScrollBar()

    local cx, cy, cw, ch = 4, y + 3, w - 8, h - 6
    list:drawRect(cx, cy, cw, ch, 1, CARD_BG.r, CARD_BG.g, CARD_BG.b)
    if selected then list:drawRect(cx, cy, cw, ch, 0.16, c.r, c.g, c.b)
    elseif hover then list:drawRect(cx, cy, cw, ch, 0.07, c.r, c.g, c.b) end
    if selected then list:drawRectBorder(cx, cy, cw, ch, 0.95, c.r, c.g, c.b)
    else list:drawRectBorder(cx, cy, cw, ch, 1, CARD_LINE.r, CARD_LINE.g, CARD_LINE.b) end
    list:drawRect(cx, cy, 4, ch, 1, c.r, c.g, c.b)

    local ts = win.thumb
    local tx, ty = cx + 12, cy + math.floor((ch - ts) / 2)
    list:drawRect(tx, ty, ts, ts, 1, 0.04, 0.045, 0.06)
    list:drawRectBorder(tx, ty, ts, ts, 0.6, c.r, c.g, c.b)
    if data.preview then
        local t = (data.isOriginal or not data.previewTint) and WHITE or c
        list:drawTextureScaledAspect(data.preview, tx + 4, ty + 4, ts - 8, ts - 8, 1, t.r, t.g, t.b)
    end

    local textX = tx + ts + 12
    local right = cx + cw - 12
    local line1 = cy + 8
    list:drawText(fit(FONT_M, data.name, right - textX), textX, line1, 1, 1, 1, 1, FONT_M)

    local line2 = line1 + win.f.M + 2
    local tier = data.isOriginal and TIER_FACTORY or TIERS[data.tier]
    list:drawText(getText(tier.key), textX, line2 + 1, tier.r, tier.g, tier.b, 1, FONT_N)
    if data.id == win.active then
        list:drawTextRight(getText("UI_WSS_BadgeActive"), right, line2, GREEN.r, GREEN.g, GREEN.b, 1, FONT_S)
    elseif data.owned then
        list:drawTextRight(getText(data.free and "UI_WSS_BadgeFree" or "UI_WSS_BadgeOwned"), right, line2,
            MUTED.r, MUTED.g, MUTED.b, 1, FONT_S)
    elseif data.mastery then
        list:drawTextRight(getText("UI_WSS_BadgeLocked"), right, line2, tier.r, tier.g, tier.b, 1, FONT_S)
    else
        local poor = win.balance >= 0 and win.balance < data.price
        local p = poor and RED or GOLD
        list:drawTextRight(getText("UI_WSS_PriceTag", tostring(data.price)), right, line2, p.r, p.g, p.b, 1, FONT_S)
    end
    if data.fx then chip(list, getText("UI_WSS_FxBadge"), textX, line2 + win.f.S + 6, data.fx, false) end
    if challengeOf(data) then
        -- progresso de kills rumo ao desbloqueio grátis, no rodapé do cartão
        local barY, barW = cy + ch - BAR_H - 6, right - textX
        list:drawRect(textX, barY, barW, BAR_H, 1, CARD_LINE.r, CARD_LINE.g, CARD_LINE.b)
        local fill = math.floor(barW * math.min(win.kills / data.need, 1))
        if fill > 0 then list:drawRect(textX, barY, fill, BAR_H, 1, c.r, c.g, c.b) end
    end
    return y + h
end

-- JANELA -------------------------------------------------------------------
function Window:new(player, item)
    local scale = math.max(1, fh(FONT_S) / 16)
    local w = math.min(math.floor(780 * scale), getCore():getScreenWidth() - 32)
    local h = math.min(math.floor(600 * scale), getCore():getScreenHeight() - 32)
    local o = ISCollapsableWindow.new(self, (getCore():getScreenWidth() - w) / 2,
        (getCore():getScreenHeight() - h) / 2, w, h)
    o.player, o.item = player, item
    o.title = getText("UI_WSS_Title")
    o.resizable = false
    o.backgroundColor = { r = 0.045, g = 0.055, b = 0.07, a = 0.98 }
    o.status = getText("UI_WSS_Loading")
    o.balance, o.ready = -1, false
    o.kills, o.challenges = 0, false
    o.tab, o.rows, o.selectedByTab = "shop", {}, {}
    o.active = "original"
    o.f = { S = fh(FONT_S), M = fh(FONT_M), L = fh(FONT_L), N = fh(FONT_N) }
    o.thumb = 44
    return o
end

function Window:createChildren()
    ISCollapsableWindow.createChildren(self)
    local f = self.f
    local th = self:titleBarHeight()
    local L = {}
    L.headY = th + GAP
    L.headH = f.N + f.M + 8
    L.tabY = L.headY + L.headH + 8
    L.tabH = f.S + 16
    L.bodyY = L.tabY + L.tabH
    L.btnH = f.S + 16
    L.btnY = self.height - PAD - L.btnH
    L.statusY = L.btnY - 8 - f.S
    L.bodyH = L.statusY - 8 - L.bodyY
    L.listW = math.floor((self.width - PAD * 2 - GAP) * 0.44)
    L.showX = PAD + L.listW + GAP
    L.showW = self.width - PAD - L.showX
    L.showY = L.tabY
    L.showH = L.bodyY + L.bodyH - L.showY
    L.stageH = math.floor(L.showH * 0.48)
    self.L = L

    local half = math.floor(L.listW / 2)
    self.tabShop = ISButton:new(PAD, L.tabY, half, L.tabH, "", self, Window.onTabShop)
    self.tabOwned = ISButton:new(PAD + half, L.tabY, L.listW - half, L.tabH, "", self, Window.onTabOwned)
    for _, btn in ipairs({ self.tabShop, self.tabOwned }) do
        btn:initialise()
        btn.render = function(b)
            ISButton.render(b)
            if b.wssActive then
                b:drawRect(0, b.height - 3, b.width, 3, 1, ACCENT.r, ACCENT.g, ACCENT.b)
            end
        end
        self:addChild(btn)
    end

    local list = ISScrollingListBox:new(PAD, L.bodyY, L.listW, L.bodyH)
    list:initialise()
    list:instantiate()
    list.font = FONT_S
    list.drawBorder = true
    list.backgroundColor = { r = 0.03, g = 0.035, b = 0.045, a = 1 }
    list.borderColor = { r = 0.22, g = 0.25, b = 0.30, a = 1 }
    list.rowH = math.max(f.M + f.S + 24, self.thumb + 16) + BAR_H + 4
    list.rowFxH = list.rowH + f.N + 10
    list.itemheight = list.rowFxH -- maior altura: evita corte indevido ao rolar
    list.window = self
    list.doDrawItem = drawCard
    local baseRender = list.render
    list.render = function(l)
        baseRender(l)
        local hint = self:emptyHint()
        if not hint then return end
        local y = (l.listHeight or 0) + GAP
        for _, line in ipairs(wrap(FONT_S, hint, l.width - PAD * 2)) do
            l:drawTextCentre(line, l.width / 2, y, MUTED.r, MUTED.g, MUTED.b, 1, FONT_S)
            y = y + f.S + 2
        end
    end
    self:addChild(list)
    self.list = list

    self.help = ISRichTextPanel:new(L.showX + PAD, L.showY + L.showH - f.S * 3 - 12, L.showW - PAD * 2, f.S * 3)
    self.help:initialise()
    self.help.background = false
    self.help.autosetheight = false
    self.help.text = getText("UI_WSS_Help")
    self.help:paginate()
    self:addChild(self.help)

    self.refresh = ISButton:new(PAD, L.btnY, L.listW, L.btnH, getText("UI_WSS_Refresh"), self, Window.onRefresh)
    self.refresh:initialise()
    self:addChild(self.refresh)
    self.buy = ISButton:new(L.showX, L.btnY, L.showW, L.btnH, getText("UI_WSS_Buy"), self, Window.onApply)
    self.buy:initialise()
    self.buy.enable = false
    self:addChild(self.buy)
    Preview3D.attach(self)
    self:refreshTabs()
end

-- Jogo solo (sem servidor, logo sem Server Shop): não há saldo nem desbloqueio.
-- Toda skin é grátis e a aplicação é local, espelhando a resposta do servidor.
function Window:soloReply(code)
    local item = self.item
    local entry = WSS.catalog[item:getFullType()]
    local args = { code = code, balance = 0, solo = true, fullType = item:getFullType(),
        active = item:getModData().WSS_skin or "original", rows = {} }
    if entry then
        for i, skin in ipairs(entry.skins) do
            args.rows[i] = { id = skin.id, price = skin.price, owned = true, mastery = skin.mastery == true }
        end
    end
    self:receive(args)
end

function Window:soloRequest(command, skinId)
    local item = self.item
    if not WSS.isGun(item) then self:soloReply("Missing"); return end
    local entry = WSS.catalog[item:getFullType()]
    if not entry then self:soloReply("Empty"); return end
    if command ~= "apply" then self:soloReply("Ready"); return end
    if type(skinId) ~= "string" or not WSS.applyVisual(item, skinId) then
        self:soloReply("Invalid"); return
    end
    item:getModData().WSS_skin = skinId
    self.player:resetEquippedHandsModels()
    self:soloReply("Applied")
end

function Window:request(command, skinId)
    if WSS.isSolo() then
        self:soloRequest(command, skinId)
        return
    end
    if not isClient() then
        self.status = getText("UI_WSS_MPOnly")
        self.code = "MPOnly"
        self.ready = false
        return
    end
    WSS.sequence = WSS.sequence + 1
    self.requestId = WSS.sequence
    self.pendingUntil = getTimestampMs() + 8000
    self.ready = false
    self.code = nil
    self.status = getText("UI_WSS_Loading")
    sendClientCommand(self.player, WSS.MODULE, command,
        { itemId = self.item:getID(), requestId = self.requestId, skinId = skinId })
end

function Window:onRefresh()
    if not self.pendingUntil then self:request("status") end
end

function Window:onApply()
    local selected = self.list.items[self.list.selected]
    if not self.ready or self.pendingUntil or not selected then return end
    if self.item:getOutermostContainer() ~= self.player:getInventory() then
        self.ready = false
        self.status = getText("UI_WSS_Missing")
        self.code = "Missing"
        return
    end
    self:request("apply", selected.item.id)
end

function Window:onTabShop() self:setTab("shop") end
function Window:onTabOwned() self:setTab("owned") end

function Window:setTab(tab)
    if self.tab == tab then return end
    self.tab = tab
    self:populate()
    self:refreshTabs()
end

function Window:refreshTabs()
    local shop, owned = 0, 0
    for _, data in ipairs(self.rows) do
        if not data.isOriginal then
            shop = shop + 1
            if data.owned then owned = owned + 1 end
        end
    end
    self.ownedCount = owned
    if self.tabShop then
        self.tabShop:setTitle(getText("UI_WSS_TabShop", tostring(shop)))
        self.tabOwned:setTitle(getText("UI_WSS_TabOwned", tostring(owned)))
        self.tabShop.wssActive = self.tab == "shop"
        self.tabOwned.wssActive = self.tab == "owned"
        styleButton(self.tabShop, self.tab == "shop" and TAB_ON or TAB_OFF)
        styleButton(self.tabOwned, self.tab == "owned" and TAB_ON or TAB_OFF)
    end
end

-- Reconstrói a lista da aba atual, mantendo a skin que estava selecionada nela.
function Window:populate()
    local list = self.list
    list:clear()
    for _, data in ipairs(self.rows) do
        local visible = self.tab == "shop" and not data.isOriginal or self.tab == "owned" and data.owned
        if visible then
            local entry = list:addItem(data.name, data)
            entry.height = data.fx and list.rowFxH or list.rowH
        end
    end
    local keep, index = self.selectedByTab[self.tab], 1
    for i, entry in ipairs(list.items) do
        if entry.item.id == keep then index = i; break end
    end
    list.selected = #list.items > 0 and index or -1
    list:setYScroll(0)
    if index > 1 then list:ensureVisible(index) end
end

function Window:emptyHint()
    if #self.rows == 0 then return self.status end
    if self.tab == "owned" and self.ownedCount == 0 then return getText("UI_WSS_EmptyOwned") end
end

function Window:receive(args)
    self.pendingUntil = nil
    if (args.solo == true) ~= (self.solo == true) then
        self.solo = args.solo == true
        self.help.text = getText(self.solo and "UI_WSS_HelpSolo" or "UI_WSS_Help")
        self.help:paginate()
    end
    self.balance = args.balance or -1
    self.kills = tonumber(args.kills) or 0
    self.challenges = args.challenges == true
    self.active = args.active or "original"
    self.code = args.code
    self.status = getText("UI_WSS_" .. (args.code or "Unavailable"))
    self.ready = self.balance >= 0 and args.fullType == self.item:getFullType()
        and args.code ~= "Empty" and args.code ~= "Unavailable" and args.code ~= "Missing"
    self.rows = {}
    local entry = args.fullType and WSS.catalog[args.fullType]
    if entry then
        self.rows[1] = { id = "original", price = 0, owned = true, isOriginal = true, tier = 0,
            name = getText("UI_WSS_Original"), preview = getTexture(entry.originalIcon),
            color = SKIN_COLORS.original }
        for _, row in ipairs(args.rows or {}) do
            local skin = WSS.getSkin(args.fullType, row.id)
            if skin then
                local preview, tint, note = getTexture(skin.preview), skin.previewTint, skin.previewNoteKey
                local sample = tint and SKIN_ART[row.id] and getTexture("media/ui/WSS/AK47_" .. SKIN_ART[row.id] .. ".png")
                if sample then preview, tint, note = sample, nil, "UI_WSS_PreviewExample" end
                local isSample = sample ~= nil and sample ~= false
                local need = tonumber(row.need)
                self.rows[#self.rows + 1] = { id = row.id, price = row.price, owned = row.owned,
                    free = args.solo == true, mastery = row.mastery == true,
                    need = need and need > 0 and need or nil,
                    name = getText(skin.nameKey), preview = preview,
                    previewTint = tint, previewNoteKey = note, isSample = isSample,
                    color = SKIN_COLORS[row.id] or SKIN_COLORS[skin.previewTint] or SKIN_COLORS.cobalt,
                    tier = tierOf(row.price, row.mastery), fx = fxOf(args.fullType, row.id) }
            end
        end
    end
    Preview3D.invalidate(self)
    self:refreshTabs()
    self:populate()
end

-- DESENHO ------------------------------------------------------------------
function Window:activeName()
    for _, data in ipairs(self.rows) do
        if data.id == self.active then return data.name end
    end
    return getText("UI_WSS_Original")
end

function Window:drawHeader()
    local L, f = self.L, self.f
    local bal = self.solo and getText("UI_WSS_Free")
        or (self.balance >= 0 and string.format("%.2f", self.balance) or "...")
    local label = getText(self.solo and "UI_WSS_SoloLabel" or "UI_WSS_BalanceLabel")
    local pw = math.max(tw(FONT_M, bal), tw(FONT_N, label)) + 24
    local px = self.width - PAD - pw
    self:drawRect(px, L.headY, pw, L.headH, 1, 0.10, 0.085, 0.04)
    self:drawRectBorder(px, L.headY, pw, L.headH, 0.9, GOLD.r, GOLD.g, GOLD.b)
    self:drawTextCentre(label, px + pw / 2, L.headY + 4, MUTED.r, MUTED.g, MUTED.b, 1, FONT_N)
    self:drawTextCentre(bal, px + pw / 2, L.headY + 4 + f.N, GOLD.r, GOLD.g, GOLD.b, 1, FONT_M)

    if self.challenges and not self.solo and #self.rows > 0 then
        -- abates com este tipo de arma, ao lado do saldo
        local kills, killsLabel = tostring(self.kills), getText("UI_WSS_KillsLabel")
        local kw = math.max(tw(FONT_M, kills), tw(FONT_N, killsLabel)) + 24
        px = px - 8 - kw
        self:drawRect(px, L.headY, kw, L.headH, 1, 0.10, 0.06, 0.03)
        self:drawRectBorder(px, L.headY, kw, L.headH, 0.9, ACCENT.r, ACCENT.g, ACCENT.b)
        self:drawTextCentre(killsLabel, px + kw / 2, L.headY + 4, MUTED.r, MUTED.g, MUTED.b, 1, FONT_N)
        self:drawTextCentre(kills, px + kw / 2, L.headY + 4 + f.N, ACCENT.r, ACCENT.g, ACCENT.b, 1, FONT_M)
    end

    local maxW = px - GAP - PAD
    self:drawText(fit(FONT_M, self.item:getName(), maxW), PAD, L.headY, 1, 1, 1, 1, FONT_M)
    self:drawText(fit(FONT_S, getText("UI_WSS_Equipped", self:activeName()), maxW), PAD, L.headY + f.M + 2,
        MUTED.r, MUTED.g, MUTED.b, 1, FONT_S)
end

-- Cano de brinquedo disparando na cor do efeito.
function Window:drawMuzzleDemo(x, y, w, h, fx)
    local bh = math.floor(h * 0.30)
    local by = y + math.floor((h - bh) / 2)
    local bw = math.floor(w * 0.45)
    self:drawRect(x, by, bw, bh, 1, 0.38, 0.40, 0.44)
    self:drawRect(x, by, bw, 2, 1, 0.58, 0.60, 0.64)
    self:drawRect(x + bw - 6, by - 2, 6, bh + 4, 1, 0.28, 0.29, 0.33)
    local mx, mid = x + bw, y + math.floor(h / 2)
    self:drawRect(mx, by, 4, bh, 0.45, fx.r, fx.g, fx.b)
    local t = (getTimestampMs() % 1400) / 1400
    local k = t < 0.4 and (1 - t / 0.4) or 0
    if k > 0 then
        local len = w - bw
        for i = 1, 4 do
            local l = math.floor(len * (1 - (i - 1) * 0.2) * (0.35 + 0.65 * k))
            local hh = math.floor(bh * (2.2 - (i - 1) * 0.5))
            self:drawRect(mx, mid - math.floor(hh / 2), l, hh, (0.18 + i * 0.12) * k, fx.r, fx.g, fx.b)
        end
        self:drawRect(mx, mid - 1, math.floor(len * 0.4 * k), 3, 0.9 * k, 1, 1, 1)
    end
end

function Window:drawStage(data, c)
    local L, f = self.L, self.f
    local x, y, w, stageH = L.showX, L.showY, L.showW, L.stageH
    local tier = data and data.tier or 0
    local glow = 0.85 + 0.15 * math.sin(getTimestampMs() / 500)

    -- prévia 3D real (modelo + shader do jogo) logo abaixo dos selos
    local noteH = f.N + 8
    local chipY = y + GAP
    local imgTop = chipY + f.N + 6 + 8
    local imgH = stageH - noteH - imgTop + y - 4
    local live = Preview3D.show(self, data, x + 1, imgTop, w - 2, imgH)

    local texture = not live and data and data.preview
    local render = texture and data and not data.previewTint and not data.isOriginal
    -- arte real da skin (media/ui/WSS): ocupa a vitrine inteira, sem tingir
    if render then
        local side = math.min(w - 2, stageH)
        self:drawTextureScaledAspect(texture, x + (w - side) / 2, y + (stageH - side) / 2, side, side, 1, 1, 1, 1)
    end

    -- holofote: degradê da cor da skin subindo do chão da vitrine
    local bands = 14
    local bh = stageH / bands
    local strength = render and 0.12 or 0.22
    for i = 0, bands - 1 do
        local t = (i + 1) / bands
        self:drawRect(x + 1, y + 1 + math.floor(i * bh), w - 2, math.ceil(bh), strength * t * t * glow, c.r, c.g, c.b)
    end
    self:drawRect(x + PAD, y + stageH - 2, w - PAD * 2, 2, 0.75, c.r, c.g, c.b)

    if data then
        local tierInfo = data.isOriginal and TIER_FACTORY or TIERS[data.tier]
        chip(self, getText(tierInfo.key), x + GAP, chipY, tierInfo, true)
        if data.fx then chip(self, getText("UI_WSS_FxBadge"), x + w - GAP, chipY, data.fx, true, true) end
        if data.isSample and not live then
            chip(self, getText("UI_WSS_ExampleBadge"), x + GAP, chipY + f.N + 6 + 6, { r = 0.85, g = 0.88, b = 0.95 }, true)
        end
    end

    if texture and not render then
        local side = math.min(w - PAD * 2, imgH, data.previewTint and 160 or 256)
        local t = (data.isOriginal or not data.previewTint) and WHITE or c
        self:drawTextureScaledAspect(texture, x + (w - side) / 2, imgTop + (imgH - side) / 2, side, side, 1, t.r, t.g, t.b)
    elseif data and not texture and not live then
        self:drawTextCentre(getText("UI_WSS_NoPreview"), x + w / 2, imgTop + 24, MUTED.r, MUTED.g, MUTED.b, 1, FONT_S)
    end
    if data and (live or data.previewTint or data.previewNoteKey) then
        local note = getText(live and "UI_WSS_Preview3DHint" or data.previewNoteKey or "UI_WSS_PreviewTint")
        self:drawTextCentre(fit(FONT_N, note, w - PAD), x + w / 2, y + stageH - noteH + 2, 0.6, 0.66, 0.74, 1, FONT_N)
    end

    -- moldura por raridade
    if tier >= 2 then
        self:drawRectBorder(x, y, w, L.showH, 0.85, c.r, c.g, c.b)
        self:drawRect(x + 5, y + 5, w - 10, 2, 0.95, c.r, c.g, c.b)
        self:drawRect(x + 5, y + L.showH - 7, w - 10, 2, 0.95, c.r, c.g, c.b)
    else
        self:drawRectBorder(x, y, w, L.showH, 1, CARD_LINE.r, CARD_LINE.g, CARD_LINE.b)
    end
    if tier >= 3 then
        local a, l = 0.95, 14
        for _, corner in ipairs({ { x + 2, y + 2, 1, 1 }, { x + w - 3, y + 2, -1, 1 },
            { x + 2, y + L.showH - 3, 1, -1 }, { x + w - 3, y + L.showH - 3, -1, -1 } }) do
            local cx, cy, dx, dy = corner[1], corner[2], corner[3], corner[4]
            self:drawRect(math.min(cx, cx + dx * l), cy, l, 1, a, c.r, c.g, c.b)
            self:drawRect(cx, math.min(cy, cy + dy * l), 1, l, a, c.r, c.g, c.b)
        end
    end
end

function Window:drawInfo(data, c)
    local L, f = self.L, self.f
    local ix, iw = L.showX + PAD, L.showW - PAD * 2
    local y = L.showY + L.stageH + GAP
    self:drawText(fit(FONT_L, data.name, iw), ix, y, 1, 1, 1, 1, FONT_L)
    y = y + f.L + 2
    if data.isOriginal then
        self:drawText(getText("UI_WSS_Free"), ix, y, MUTED.r, MUTED.g, MUTED.b, 1, FONT_M)
    elseif data.owned then
        self:drawText(getText(data.free and "UI_WSS_Free" or "UI_WSS_Owned"), ix, y, GREEN.r, GREEN.g, GREEN.b, 1, FONT_M)
    elseif data.mastery then
        local t = TIERS[4]
        self:drawText(getText("UI_WSS_MasteryOnly"), ix, y, t.r, t.g, t.b, 1, FONT_M)
    else
        self:drawText(getText("UI_WSS_PriceTag", tostring(data.price)), ix, y, GOLD.r, GOLD.g, GOLD.b, 1, FONT_M)
    end
    y = y + f.M + 4

    -- uma linha só: o painel de efeito abaixo precisa do espaço
    local goal
    if data.mastery and not data.owned then
        goal = data.need and getText("UI_WSS_MasteryNeed", tostring(data.need), tostring(math.min(self.kills, data.need)))
            or getText("UI_WSS_MasteryAll")
    elseif challengeOf(data) then
        goal = getText("UI_WSS_KillsNeed", tostring(data.need), tostring(math.max(data.need - self.kills, 0)))
    end
    if goal then
        self:drawText(fit(FONT_S, goal, iw), ix, y, c.r, c.g, c.b, 1, FONT_S)
        y = y + f.S
    end
    y = y + GAP - 4

    local fx = data.fx
    if not fx then
        if not data.isOriginal then
            self:drawText(fit(FONT_S, getText("UI_WSS_NoFx"), iw), ix, y, 0.6, 0.64, 0.7, 1, FONT_S)
        end
        return
    end
    local demoW = 72
    local textX = ix + 4 + GAP + demoW + GAP
    local lines = wrap(FONT_S, getText("UI_WSS_FxDesc", getText(fx.nameKey)), ix + iw - GAP - textX)
    local bh = 8 + f.M + 2 + #lines * f.S + 2 + f.N + 8
    self:drawRect(ix, y, iw, bh, 1, 0.03 + fx.r * 0.10, 0.03 + fx.g * 0.10, 0.03 + fx.b * 0.10)
    self:drawRectBorder(ix, y, iw, bh, 0.55, fx.r, fx.g, fx.b)
    self:drawRect(ix, y, 4, bh, 1, fx.r, fx.g, fx.b)
    self:drawMuzzleDemo(ix + 4 + GAP, y + 8, demoW, bh - 16, fx)
    local ty = y + 8
    self:drawText(getText("UI_WSS_FxBadge"), textX, ty, fx.r, fx.g, fx.b, 1, FONT_M)
    ty = ty + f.M + 2
    for _, line in ipairs(lines) do
        self:drawText(line, textX, ty, 1, 1, 1, 1, FONT_S)
        ty = ty + f.S
    end
    self:drawText(fit(FONT_N, getText("UI_WSS_FxNote"), ix + iw - GAP - textX), textX, ty + 2,
        MUTED.r, MUTED.g, MUTED.b, 1, FONT_N)
end

function Window:drawStatus(row, price)
    local L = self.L
    local text, col = self.status, MUTED
    if self.code == "Applied" then col = GREEN
    elseif self.code == "Funds" or self.code == "Invalid" or self.code == "Missing"
        or self.code == "Unavailable" or self.code == "Timeout" or self.code == "MPOnly"
        or self.code == "Locked" then col = RED end
    if self.ready and not self.pendingUntil and row and not row.owned and self.balance >= 0
        and self.balance < price and self.code ~= "Applied" then
        text = getText("UI_WSS_NeedMore", string.format("%.2f", price - self.balance))
        col = RED
    end
    self:drawText(fit(FONT_S, text, self.width - PAD * 2), PAD, L.statusY, col.r, col.g, col.b, 1, FONT_S)
end

function Window:prerender()
    ISCollapsableWindow.prerender(self)
    if self.pendingUntil and getTimestampMs() > self.pendingUntil then
        self.pendingUntil = nil
        self.ready = false
        self.code = "Timeout"
        self.status = getText("UI_WSS_Timeout")
    end
    if self.player:isDead() then self:close(); return end
    if self.isCollapsed then Preview3D.hide(self); return end

    local selected = self.list.items[self.list.selected]
    local row = selected and selected.item
    if row then self.selectedByTab[self.tab] = row.id end
    local price = row and (row.owned and 0 or row.price) or 0
    local locked = row ~= nil and row.mastery and not row.owned
    local inInventory = self.item:getOutermostContainer() == self.player:getInventory()
    self.buy.enable = self.ready and not self.pendingUntil and row ~= nil and inInventory
        and not locked and self.balance >= price and row.id ~= self.active
    self.refresh.enable = not self.pendingUntil
    self.buy:setTitle(row and row.id == self.active and getText("UI_WSS_Active")
        or (locked and getText("UI_WSS_LockedButton"))
        or (price == 0 and getText("UI_WSS_Apply") or getText("UI_WSS_BuyPrice", tostring(price))))
    styleButton(self.buy, self.buy.enable and BUY_ON or BUY_OFF)

    self:drawHeader()
    local c = row and row.color or SKIN_COLORS.original
    self:drawStage(row, c)
    if row then self:drawInfo(row, c) end
    self:drawStatus(row, price)
end

function Window:close()
    WSS.windows[self.player:getPlayerNum()] = nil
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
end

function WSS.open(player, item)
    local old = WSS.windows[player:getPlayerNum()]
    if old then old:close() end
    local window = Window:new(player, item)
    window:initialise()
    window:addToUIManager()
    window:setVisible(true)
    WSS.windows[player:getPlayerNum()] = window
    window:request("status")
end

Events.OnFillInventoryObjectContextMenu.Add(function(playerIndex, context, selections)
    local player = getSpecificPlayer(playerIndex)
    if not player then return end
    for _, selected in ipairs(selections) do
        local item = instanceof(selected, "InventoryItem") and selected or selected.items and selected.items[1]
        if WSS.isGun(item) and item:getOutermostContainer() == player:getInventory() then
            context:addOption(getText("UI_WSS_Context"), player, WSS.open, item)
            return
        end
    end
end)

return Window
