-- Zones Refugio Z: the outpost store window.
--
-- What a visitor opens when they talk to the keeper (or use the outpost's
-- context menu): the outpost's state on top, the products on the left and the
-- selected product on the right, with a quantity picker and the buy buttons.
--
-- Laid out after UI_PADRAO.md, like the manager window: vanilla
-- ISCollapsableWindow, a 4 px grid driven only by the constants below, two
-- fonts, one accent. The window only reads and asks -- the purchase is a client
-- command the server checks (requestBuyOutpostListing).

if isServer() and not isClient() then return end

require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"
require "ZRZ_OutpostUI"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostShopLoaded then return end
ZRZ._outpostShopLoaded = true

local D = ZRZ.OutpostUIData

ZRZ_OutpostShopPanel = ISCollapsableWindow:derive("ZRZ_OutpostShopPanel")

-- Layout constants (4 px grid) -- change here only.
local FONT_STATUS = UIFont.Medium
local FONT        = UIFont.Small
local HGT_STATUS  = getTextManager():getFontHeight(FONT_STATUS)
local HGT         = getTextManager():getFontHeight(FONT)
local PAD         = 12
local GAP         = 12
local ICON        = 48   -- outpost badge and the selected product
local LIST_ICON   = 32   -- product icon in the list
local SMALL_ICON  = 16   -- stock crate
local BAR_H       = 8
local BTN_H       = 28
local BTN_GAP     = 4
local LIST_PAD    = 8    -- text inset inside list rows
local SCROLL_W    = 16   -- kept free on the right for the list's scrollbar
local SEL_BAR_W   = 4    -- accent strip on the selected row
local LIST_W      = 360
local DETAIL_W    = 264
local QTY_W       = 44   -- quantity box between the - and + buttons
local LIST_ROWS   = 6
local REFRESH_MS  = 1000

local function roundUp4(v) return math.ceil(v / 4) * 4 end

local LINE_H  = roundUp4(HGT + 4)
local TOTAL_H = roundUp4(HGT_STATUS)
local ROW_H   = roundUp4(math.max(LIST_ICON + 8, 2 * HGT + 8))

-- The detail card's natural height: hero, unit price, quantity, total, buttons.
local DETAIL_NATURAL = PAD + ICON + GAP + LINE_H + BTN_GAP + BTN_H + GAP + TOTAL_H + GAP
    + BTN_H + BTN_GAP + BTN_H + PAD

local COL_TEXT   = { r = 1.0,  g = 1.0,  b = 1.0 }
local COL_LABEL  = { r = 0.7,  g = 0.7,  b = 0.7 }
local COL_OFF    = { r = 0.5,  g = 0.5,  b = 0.5 }
local COL_BORDER = { r = 0.4,  g = 0.4,  b = 0.4 }
local COL_ACCENT = { r = 0.95, g = 0.5,  b = 0.1 }
local COL_BAD    = { r = 0.9,  g = 0.2,  b = 0.2 }

local BORDER       = { r = COL_BORDER.r, g = COL_BORDER.g, b = COL_BORDER.b, a = 1 }
local BUY_BG       = { r = COL_ACCENT.r, g = COL_ACCENT.g, b = COL_ACCENT.b, a = 0.45 }
local BUY_HOVER    = { r = COL_ACCENT.r, g = COL_ACCENT.g, b = COL_ACCENT.b, a = 0.55 }
local PLAIN_BG     = { r = 0, g = 0, b = 0, a = 1 }
local PLAIN_HOVER  = { r = 0.3, g = 0.3, b = 0.3, a = 1 }

local ICON_PATH = "media/ui/ZonesRefugioZ/Manager/"
local SHOP_ICON_PATH = "media/ui/ZonesRefugioZ/Shop/"
local icons = {}
local function icon(path, name)
    local key = path .. name
    if icons[key] == nil then
        icons[key] = getTexture(path .. name .. ".png") or false
    end
    return icons[key] or nil
end

-- --------------------------------------------------------------- helpers

local function client()
    return ZRZ.Outposts and ZRZ.Outposts.Client or nil
end

local function snapshot()
    local C = client()
    return C and C.getSnapshot and C.getSnapshot() or {}
end

local function send(command, args)
    local C = client()
    if C and C.sendRequest then C.sendRequest(command, args) end
end

local function num(value) return math.floor(tonumber(value) or 0) end
local function hours(value) return string.format("%.1f", tonumber(value) or 0) end
local function pct(value) return tostring(math.floor((tonumber(value) or 0) + 0.5)) .. "%" end
local function money(value) return getText("UI_ZRZ_OPM_Money", tostring(num(value))) end

local function textW(text)
    return getTextManager():MeasureStringX(FONT, tostring(text or ""))
end

-- Cut a string with "..." so it fits in maxWidth. Only called from refresh().
local function fit(text, maxWidth)
    text = tostring(text or "")
    local tm = getTextManager()
    if maxWidth <= 0 then return "" end
    if tm:MeasureStringX(FONT, text) <= maxWidth then return text end
    local ellipsisW = tm:MeasureStringX(FONT, "...")
    while #text > 1 and tm:MeasureStringX(FONT, text) + ellipsisW > maxWidth do
        text = string.sub(text, 1, #text - 1)
    end
    return text .. "..."
end

local function playerInside(snap, outpostId)
    local player = getPlayer()
    if player == nil then return false end
    local here = ZRZ.findOutpostDefinitionAt(snap.definitions or {}, player:getX(), player:getY(), player:getZ())
    return here ~= nil and tostring(here.id) == tostring(outpostId)
end

local function newButton(self, x, y, w, title, onClick)
    local b = ISButton:new(x, y, w, BTN_H, title or "", self, onClick)
    b:initialise()
    b:instantiate()
    b.borderColor = BORDER
    self:addChild(b)
    return b
end

-- One action button: title, enabled or not, and the reason in the tooltip.
local function setAction(button, title, why, tip)
    if title then button:setTitle(title) end
    button:setEnable(why == nil)
    button:setTooltip(why or tip)
end

local function generatorKey(runtime)
    local value = tostring(runtime and runtime.lastSeenGeneratorState
        or runtime and runtime.generator and runtime.generator.state or "missing")
    if value == "active" then return "UI_ZRZ_OPM_GenActive", COL_LABEL end
    if value == "nofuel" then return "UI_ZRZ_OPM_GenNoFuel", COL_BAD end
    if value == "inactive" then return "UI_ZRZ_OPM_GenOff", COL_LABEL end
    return "UI_ZRZ_OPM_GenMissing", COL_BAD
end

-- ------------------------------------------------------------------ list

local function drawProductRow(list, y, item)
    local row = item.item
    local w = list:getWidth() - SCROLL_W
    if list.selected == item.index then
        list:drawRect(0, y, w, item.height, 0.12, COL_ACCENT.r, COL_ACCENT.g, COL_ACCENT.b)
        list:drawRect(0, y, SEL_BAR_W, item.height, 0.9, COL_ACCENT.r, COL_ACCENT.g, COL_ACCENT.b)
    elseif list.mouseoverselected == item.index then
        list:drawRect(0, y, w, item.height, 0.06, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b)
    end
    list:drawRect(LIST_PAD, y + item.height - 1, w - LIST_PAD * 2, 1, 0.35, COL_BORDER.r, COL_BORDER.g, COL_BORDER.b)

    local x = LIST_PAD + SEL_BAR_W
    if row.texture then
        list:drawTextureScaled(row.texture, x, y + (item.height - LIST_ICON) / 2, LIST_ICON, LIST_ICON, 1, 1, 1, 1)
    end
    x = x + LIST_ICON + LIST_PAD
    local textY = y + (item.height - HGT * 2) / 2
    list:drawText(row.fitName, x, textY, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, 1, FONT)
    local crate = icon(SHOP_ICON_PATH, "Box")
    local stockX = x
    if crate then
        list:drawTextureScaled(crate, x, textY + HGT + (HGT - SMALL_ICON) / 2, SMALL_ICON, SMALL_ICON, 1, 1, 1, 1)
        stockX = x + SMALL_ICON + BTN_GAP
    end
    list:drawText(row.stockText, stockX, textY + HGT, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
    list:drawTextRight(row.priceText, w - LIST_PAD, y + (item.height - HGT) / 2, COL_ACCENT.r, COL_ACCENT.g, COL_ACCENT.b, 1, FONT)
    return y + item.height
end

local function newList(self, x, y, w, h)
    local list = ISScrollingListBox:new(x, y, w, h)
    list:initialise()
    list:instantiate()
    list.itemheight = ROW_H
    list.font = FONT
    list.drawBorder = true
    list.borderColor = BORDER
    list.backgroundColor = { r = 0, g = 0, b = 0, a = 0.5 }
    list.doDrawItem = drawProductRow
    self:addChild(list)
    return list
end

local function selectedRow(list)
    local item = list and list.items and list.items[list.selected]
    return item and item.item or nil
end

-- Rebuild the list keeping the selection on the same listing; with nothing
-- selected the first product is picked, so the detail card is never blank.
local function fillList(list, rows)
    local keep = selectedRow(list)
    keep = keep and keep.listingId
    list:clear()
    for _, row in ipairs(rows) do
        local item = list:addItem(row.fitName, row)
        item.height = ROW_H
    end
    list.selected = 0
    if keep ~= nil then
        for index, row in ipairs(rows) do
            if row.listingId == keep then list.selected = index; break end
        end
    end
    if list.selected == 0 and #rows > 0 then list.selected = 1 end
end

-- ---------------------------------------------------------------- window

function ZRZ_OutpostShopPanel:new(x, y, outpostId, title)
    local minW = PAD + LIST_W + GAP + DETAIL_W + PAD
    local width = math.max(minW, roundUp4(getTextManager():MeasureStringX(FONT, title) + 80))
    local o = ISCollapsableWindow:new(x, y, width, 100)
    setmetatable(o, self)
    self.__index = self
    o.outpostId = outpostId
    o:setTitle(title)
    o:setResizable(false)
    o.view = nil
    o.qty = 1
    o.selectedId = nil
    o.lastRevision = -1
    o.lastRuntime = nil
    o.nextRefreshAt = 0
    o.selectionKey = ""
    return o
end

function ZRZ_OutpostShopPanel:createChildren()
    ISCollapsableWindow.createChildren(self)

    local top = self:titleBarHeight() + PAD
    self.layout = {}
    local L = self.layout

    -- Header (badge, state, owner), then the integrity bar.
    L.headerY = top
    local y = top + ICON + GAP
    L.decayY = y
    y = y + HGT + BTN_GAP + BAR_H + GAP
    L.sectionY = y
    y = y + LINE_H
    L.bodyY = y

    local bodyH = math.max(ROW_H * LIST_ROWS, DETAIL_NATURAL)
    L.bodyH = bodyH
    self.shopList = newList(self, PAD, L.bodyY, LIST_W, bodyH)

    -- Detail card, right of the list.
    local dx = PAD + LIST_W + GAP
    L.dx, L.dy, L.dw, L.dh = dx, L.bodyY, DETAIL_W, bodyH
    local ix = dx + PAD
    local iw = DETAIL_W - PAD * 2
    L.ix, L.iw = ix, iw
    L.heroY = L.dy + PAD
    L.div1 = L.heroY + ICON + GAP / 2
    L.unitY = L.heroY + ICON + GAP
    L.qtyY = L.unitY + LINE_H + BTN_GAP
    L.div2 = L.qtyY + BTN_H + GAP / 2
    L.totalY = L.qtyY + BTN_H + GAP
    L.buyAllY = L.dy + bodyH - PAD - BTN_H
    L.buyY = L.buyAllY - BTN_GAP - BTN_H

    local stepW = BTN_H * 2 + QTY_W + BTN_GAP * 2
    local stepX = ix + iw - stepW
    self.lessButton = newButton(self, stepX, L.qtyY, BTN_H, "-", ZRZ_OutpostShopPanel.onLess)
    L.qtyBoxX = stepX + BTN_H + BTN_GAP
    self.moreButton = newButton(self, L.qtyBoxX + QTY_W + BTN_GAP, L.qtyY, BTN_H, "+", ZRZ_OutpostShopPanel.onMore)
    self.buyButton = newButton(self, ix, L.buyY, iw, "", ZRZ_OutpostShopPanel.onBuy)
    self.buyButton.backgroundColor = BUY_BG
    self.buyButton.backgroundColorMouseOver = BUY_HOVER
    self.buyAllButton = newButton(self, ix, L.buyAllY, iw, "", ZRZ_OutpostShopPanel.onBuyAll)
    self.buyAllButton.backgroundColor = PLAIN_BG
    self.buyAllButton.backgroundColorMouseOver = PLAIN_HOVER
    self.lessButton.backgroundColor, self.lessButton.backgroundColorMouseOver = PLAIN_BG, PLAIN_HOVER
    self.moreButton.backgroundColor, self.moreButton.backgroundColorMouseOver = PLAIN_BG, PLAIN_HOVER

    L.hintY = L.bodyY + bodyH + GAP
    self:setHeight(L.hintY + HGT + PAD)

    self.dataChanged = true
    self:refresh()
    self.dataChanged = false
end

-- ----------------------------------------------------------------- state

function ZRZ_OutpostShopPanel:data()
    local snap = snapshot()
    local id = self.outpostId
    return snap, snap.definitions and snap.definitions[id] or nil, snap.outposts and snap.outposts[id] or nil
end

-- Everything render() draws is built here, at most once a second, when the
-- server sends a new revision or when the selection / quantity changes.
function ZRZ_OutpostShopPanel:refresh()
    local snap, definition, runtime = self:data()
    self.lastRevision = num(snap.stateRevision)
    self.nextRefreshAt = (getTimestampMs and getTimestampMs() or 0) + REFRESH_MS

    local L = self.layout
    local v = {}
    local loaded = runtime ~= nil and runtime.shop ~= nil
    v.loaded = loaded

    -- Header.
    local percent = loaded and D.degradationPercent(runtime) or 0
    local owned = runtime ~= nil and runtime.status == "owned"
    local contestOpen = loaded and runtime.contest and runtime.contest.open == true
    local outpostType = tostring(definition and definition.type or "base")
    if not loaded then
        v.status, v.statusCol, v.iconName = getText("UI_ZRZ_OPM_Loading"), COL_OFF, outpostType .. "_free"
    elseif not owned then
        v.status, v.statusCol, v.iconName = getText("UI_ZRZ_OPM_StateFree"), COL_OFF, outpostType .. "_free"
    elseif contestOpen then
        v.status, v.statusCol, v.iconName = getText("UI_ZRZ_OPM_StateContest"), COL_BAD, outpostType .. "_danger"
    elseif percent <= 40 then
        v.status, v.statusCol, v.iconName = getText("UI_ZRZ_OPM_StateWarn"), COL_BAD, outpostType .. "_danger"
    else
        v.status, v.statusCol, v.iconName = getText("UI_ZRZ_OPM_StateSafe"), COL_ACCENT, outpostType .. "_active"
    end
    if icon(ICON_PATH, v.iconName) == nil then v.iconName = "base_active" end

    v.ownerLabel = getText("UI_ZRZ_SHOP_Owner")
    local ownerText = loaded and tostring(runtime.ownerFactionNameCached or "-") or "-"
    local ownerRoom = self.width - PAD * 2 - ICON - GAP * 2 - textW(v.ownerLabel)
    v.ownerValue = fit(ownerText, math.min(ownerRoom, 160))
    local ownerW = math.max(textW(v.ownerLabel), textW(v.ownerValue))
    if not loaded then
        v.sub, v.subCol = getText("UI_ZRZ_OPM_LoadingSub"), COL_LABEL
    else
        local genKey, genCol = generatorKey(runtime)
        v.sub = getText("UI_ZRZ_SHOP_Sub", tostring(num(runtime.level or 1)), getText(genKey))
        v.subCol = genCol
    end
    v.sub = fit(v.sub, self.width - PAD * 2 - ICON - GAP * 2 - ownerW)

    -- Integrity.
    v.decayLabel = getText("UI_ZRZ_OPM_Integrity")
    v.decayText = getText("UI_ZRZ_OPM_IntegrityValue", pct(percent), hours(loaded and D.estimatedRealHoursLeft(runtime) or 0))
    v.decayFrac = math.max(0, math.min(1, percent / 100))
    v.decayCol = percent <= 20 and COL_BAD or COL_ACCENT

    -- Products: rebuilt only when the server data really changed.
    local rows = self.rows
    if self.dataChanged or rows == nil then
        rows = loaded and D.aggregateListings(runtime) or {}
        local nameX = LIST_PAD + SEL_BAR_W + LIST_ICON + LIST_PAD
        local priceW = 0
        -- The price this buyer pays: the owner's policy applied, exactly as
        -- the server will charge it (members of the owning faction get the
        -- discount, everyone else the surcharge).
        local mine = tostring(snap.playerFactionId or "")
        local isMember = mine ~= "" and runtime ~= nil and mine == tostring(runtime.ownerFactionId or "")
        for _, row in ipairs(rows) do
            row.unitPrice = ZRZ.outpostEffectiveUnitPrice(row.unitPrice, runtime and runtime.shop, isMember)
        end
        -- Tells the buyer why the price differs from the owner's list price.
        local discount, surcharge = ZRZ.outpostShopRates(runtime and runtime.shop)
        if isMember and discount > 0 then
            self.rateNote = getText("UI_ZRZ_SHOP_RateMember", tostring(discount) .. "%")
        elseif not isMember and surcharge > 0 then
            self.rateNote = getText("UI_ZRZ_SHOP_RateOutsider", tostring(surcharge) .. "%")
        else
            self.rateNote = nil
        end
        for _, row in ipairs(rows) do
            row.priceText = money(row.unitPrice)
            row.stockText = getText("UI_ZRZ_SHOP_Stock", tostring(row.amount))
            priceW = math.max(priceW, textW(row.priceText))
        end
        for _, row in ipairs(rows) do
            local room = LIST_W - SCROLL_W - nameX - LIST_PAD - priceW - GAP
            row.fitName = fit(row.displayName or row.itemId, room)
        end
        self.rows = rows
        fillList(self.shopList, rows)
    end
    v.count = #rows
    v.countText = #rows == 1 and getText("UI_ZRZ_SHOP_ItemCountOne") or getText("UI_ZRZ_SHOP_ItemCount", tostring(#rows))
    v.sectionLabel = getText("UI_ZRZ_SHOP_Products")
    v.empty = loaded and #rows == 0
    v.emptyText = getText("UI_ZRZ_SHOP_EmptyShop")
    v.hint = fit(self.rateNote or getText("UI_ZRZ_SHOP_Hint"), self.width - PAD * 2)

    -- Selected product.
    local row = selectedRow(self.shopList)
    if row and row.listingId ~= self.selectedId then
        self.qty = 1
        self.selectedId = row.listingId
    end
    local why = nil
    if not loaded then
        why = getText("UI_ZRZ_OPM_WhyLoading")
    elseif row == nil then
        why = getText("UI_ZRZ_SHOP_Pick")
    elseif not playerInside(snap, self.outpostId) then
        why = getText("UI_ZRZ_SHOP_WhyInside")
    end

    local d = {}
    d.pickText = getText("UI_ZRZ_SHOP_PickPrompt")
    d.unitLabel = getText("UI_ZRZ_SHOP_UnitPrice")
    d.qtyLabel = getText("UI_ZRZ_SHOP_Quantity")
    d.totalLabel = getText("UI_ZRZ_SHOP_Total")
    if row then
        self.qty = math.max(1, math.min(self.qty, row.amount))
        d.row = row
        d.nameFit = fit(row.displayName or row.itemId, L.iw - ICON - GAP)
        d.stockText = row.stockText
        d.unitText = row.priceText
        d.qtyText = tostring(self.qty)
        d.totalText = money(row.unitPrice * self.qty)
        setAction(self.lessButton, nil, self.qty <= 1 and getText("UI_ZRZ_SHOP_WhyMin") or nil, getText("UI_ZRZ_SHOP_Less"))
        setAction(self.moreButton, nil,
            self.qty >= row.amount and getText("UI_ZRZ_SHOP_WhyMax", tostring(row.amount)) or nil, getText("UI_ZRZ_SHOP_More"))
        setAction(self.buyButton, getText("UI_ZRZ_SHOP_Buy", tostring(self.qty)), why, getText("UI_ZRZ_SHOP_TipBuy"))
        setAction(self.buyAllButton, getText("UI_ZRZ_SHOP_BuyAll", tostring(row.amount)), why, getText("UI_ZRZ_SHOP_TipBuyAll"))
    else
        d.totalText = money(0)
        d.qtyText = "-"
        setAction(self.lessButton, nil, getText("UI_ZRZ_SHOP_Pick"))
        setAction(self.moreButton, nil, getText("UI_ZRZ_SHOP_Pick"))
        setAction(self.buyButton, getText("UI_ZRZ_SHOP_Buy", "0"), why or getText("UI_ZRZ_SHOP_Pick"))
        setAction(self.buyAllButton, getText("UI_ZRZ_OPM_BuyAll"), why or getText("UI_ZRZ_SHOP_Pick"))
    end
    v.detail = d
    v.why = why

    -- Swapped in whole, so render() never sees a half-built view.
    self.view = v
end

function ZRZ_OutpostShopPanel:update()
    ISCollapsableWindow.update(self)

    local snap, definition, runtime = self:data()
    -- The outpost was deleted by an admin.
    if definition ~= nil then
        self.hadDefinition = true
    elseif self.hadDefinition and num(snap.stateRevision) > 0 then
        self:close()
        return
    end

    local revision = num(snap.stateRevision)
    self.dataChanged = revision ~= self.lastRevision or runtime ~= self.lastRuntime
    self.lastRuntime = runtime

    local key = tostring(self.shopList.selected) .. "|" .. tostring(self.qty)
    local selectionChanged = key ~= self.selectionKey
    self.selectionKey = key

    local now = getTimestampMs and getTimestampMs() or 0
    if self.dataChanged or selectionChanged or now >= self.nextRefreshAt then
        self:refresh()
    end
    self.dataChanged = false
end

-- ---------------------------------------------------------------- render

local function drawDivider(self, y, x, w)
    self:drawRect(x or PAD, y, w or (self.width - PAD * 2), 1, 0.5, COL_BORDER.r, COL_BORDER.g, COL_BORDER.b)
end

local function drawPair(self, y, x, w, label, value, col)
    col = col or COL_TEXT
    self:drawText(label, x, y, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
    self:drawTextRight(value, x + w, y, col.r, col.g, col.b, 1, FONT)
end

function ZRZ_OutpostShopPanel:render()
    ISCollapsableWindow.render(self)
    local v = self.view
    if self.isCollapsed or v == nil then return end
    local L = self.layout
    local innerW = self.width - PAD * 2

    -- Header: outpost badge, state, generator, owner.
    local tex = icon(ICON_PATH, v.iconName)
    if tex then self:drawTextureScaled(tex, PAD, L.headerY, ICON, ICON, 1, 1, 1, 1) end
    local textX = PAD + ICON + GAP
    local textY = L.headerY + (ICON - HGT_STATUS - HGT) / 2
    self:drawText(v.status, textX, textY, v.statusCol.r, v.statusCol.g, v.statusCol.b, 1, FONT_STATUS)
    self:drawText(v.sub, textX, textY + HGT_STATUS, v.subCol.r, v.subCol.g, v.subCol.b, 1, FONT)
    local ownerY = L.headerY + (ICON - HGT * 2) / 2
    self:drawTextRight(v.ownerLabel, self.width - PAD, ownerY, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
    self:drawTextRight(v.ownerValue, self.width - PAD, ownerY + HGT, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, 1, FONT)
    drawDivider(self, L.decayY - GAP / 2)

    -- Integrity bar.
    drawPair(self, L.decayY, PAD, innerW, v.decayLabel, v.decayText)
    local barY = L.decayY + HGT + BTN_GAP
    self:drawRect(PAD, barY, innerW, BAR_H, 0.6, 0, 0, 0)
    if v.decayFrac > 0 then
        self:drawRect(PAD, barY, math.max(1, innerW * v.decayFrac), BAR_H, 0.9, v.decayCol.r, v.decayCol.g, v.decayCol.b)
    end
    self:drawRectBorder(PAD, barY, innerW, BAR_H, 1, COL_BORDER.r, COL_BORDER.g, COL_BORDER.b)
    drawDivider(self, L.sectionY - GAP / 2)

    -- Products title + count, empty state.
    drawPair(self, L.sectionY, PAD, innerW, v.sectionLabel, v.countText)
    if v.empty then
        local cx = PAD + LIST_W / 2
        local cy = L.bodyY + L.bodyH / 2
        local crate = icon(SHOP_ICON_PATH, "Empty")
        if crate then self:drawTextureScaled(crate, cx - LIST_ICON / 2, cy - LIST_ICON - BTN_GAP, LIST_ICON, LIST_ICON, 1, 1, 1, 1) end
        self:drawTextCentre(v.emptyText, cx, cy + BTN_GAP, COL_OFF.r, COL_OFF.g, COL_OFF.b, 1, FONT)
    end

    -- Detail card.
    self:drawRect(L.dx, L.dy, L.dw, L.dh, 0.5, 0, 0, 0)
    self:drawRectBorder(L.dx, L.dy, L.dw, L.dh, 1, COL_BORDER.r, COL_BORDER.g, COL_BORDER.b)
    local d = v.detail
    local row = d.row
    if row == nil then
        self:drawTextCentre(d.pickText, L.dx + L.dw / 2, L.dy + (L.dh - HGT) / 2 - BTN_H,
            COL_OFF.r, COL_OFF.g, COL_OFF.b, 1, FONT)
    else
        if row.texture then
            self:drawTextureScaled(row.texture, L.ix, L.heroY, ICON, ICON, 1, 1, 1, 1)
        end
        local nameX = L.ix + ICON + GAP
        local nameY = L.heroY + (ICON - HGT * 2) / 2
        self:drawText(d.nameFit, nameX, nameY, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, 1, FONT)
        local crate = icon(SHOP_ICON_PATH, "Box")
        local stockX = nameX
        if crate then
            self:drawTextureScaled(crate, nameX, nameY + HGT + (HGT - SMALL_ICON) / 2, SMALL_ICON, SMALL_ICON, 1, 1, 1, 1)
            stockX = nameX + SMALL_ICON + BTN_GAP
        end
        self:drawText(d.stockText, stockX, nameY + HGT, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
        drawDivider(self, L.div1, L.ix, L.iw)
        drawPair(self, L.unitY, L.ix, L.iw, d.unitLabel, d.unitText)
        drawDivider(self, L.div2, L.ix, L.iw)
    end

    -- Quantity picker: label, then the box between the - and + buttons.
    self:drawText(d.qtyLabel, L.ix, L.qtyY + (BTN_H - HGT) / 2, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
    self:drawRect(L.qtyBoxX, L.qtyY, QTY_W, BTN_H, 0.6, 0, 0, 0)
    self:drawRectBorder(L.qtyBoxX, L.qtyY, QTY_W, BTN_H, 1, COL_BORDER.r, COL_BORDER.g, COL_BORDER.b)
    self:drawTextCentre(d.qtyText, L.qtyBoxX + QTY_W / 2, L.qtyY + (BTN_H - HGT) / 2, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, 1, FONT)

    -- Total: the one big figure of the card.
    self:drawText(d.totalLabel, L.ix, L.totalY + (TOTAL_H - HGT) / 2, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
    local totalCol = row and COL_ACCENT or COL_OFF
    self:drawTextRight(d.totalText, L.ix + L.iw, L.totalY, totalCol.r, totalCol.g, totalCol.b, 1, FONT_STATUS)

    -- Footer.
    self:drawText(v.hint, PAD, L.hintY, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
    if v.why and row ~= nil then
        self:drawTextRight(fit(v.why, innerW - textW(v.hint) - GAP), self.width - PAD, L.hintY, COL_BAD.r, COL_BAD.g, COL_BAD.b, 1, FONT)
    end
end

-- --------------------------------------------------------------- actions

function ZRZ_OutpostShopPanel:onLess()
    self.qty = math.max(1, self.qty - 1)
    self:refresh()
end

function ZRZ_OutpostShopPanel:onMore()
    local row = selectedRow(self.shopList)
    if row then self.qty = math.min(row.amount, self.qty + 1) end
    self:refresh()
end

function ZRZ_OutpostShopPanel:buy(all)
    local row = selectedRow(self.shopList)
    if not row then return end
    send("requestBuyOutpostListing", {
        outpostId = self.outpostId,
        listingId = row.listingId,
        amount = all and row.amount or self.qty,
    })
end

function ZRZ_OutpostShopPanel:onBuy() self:buy(false) end
function ZRZ_OutpostShopPanel:onBuyAll() self:buy(true) end

-- ------------------------------------------------------------ open/close

function ZRZ_OutpostShopPanel:close()
    if ZRZ_OutpostShopPanel.instance == self then ZRZ_OutpostShopPanel.instance = nil end
    if ZRZ_OutpostWindow and ZRZ_OutpostWindow.instance == self then ZRZ_OutpostWindow.instance = nil end
    if D.releaseOutpostDetail then D.releaseOutpostDetail(self.outpostId) end
    self:setVisible(false)
    self:removeFromUIManager()
end

-- ZRZ_OutpostWindow.closeOpen() closes whatever it holds through onClose().
ZRZ_OutpostShopPanel.onClose = ZRZ_OutpostShopPanel.close

function ZRZ_OutpostShopPanel.open(outpostId)
    if outpostId == nil then return end
    outpostId = tostring(outpostId)
    if D.requestOutpostDetail then D.requestOutpostDetail(outpostId) end

    local snap = snapshot()
    local definition = snap.definitions and snap.definitions[outpostId] or nil
    local title = getText("UI_ZRZ_SHOP_Title", tostring(definition and definition.name or outpostId))
    local panel = ZRZ_OutpostShopPanel:new(0, 0, outpostId, title)
    panel:initialise()
    panel:instantiate()
    panel:addToUIManager()
    panel:setVisible(true)
    panel:setAlwaysOnTop(true)
    local core = getCore()
    panel:setX(math.max(0, (core:getScreenWidth() - panel:getWidth()) / 2))
    panel:setY(math.max(0, (core:getScreenHeight() - panel:getHeight()) / 2))
    ZRZ_OutpostShopPanel.instance = panel
    if ZRZ_OutpostWindow then ZRZ_OutpostWindow.instance = panel end
    return panel
end
