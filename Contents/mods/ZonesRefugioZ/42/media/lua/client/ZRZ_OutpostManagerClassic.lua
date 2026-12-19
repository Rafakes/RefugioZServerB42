-- Zones Refugio Z: the outpost manager window (classic look, used when RZ_UIKit is off).
--
-- What the owning faction opens to run its outpost: state and upkeep, the
-- stock, the shop, the people hired to stand there (keeper, clerk and
-- mercenary)
-- and the faction side (treasury, treasurers, contest).
--
-- Laid out after UI_PADRAO.md: vanilla ISCollapsableWindow, a 4 px grid
-- driven only by the constants below, two fonts, one accent. The window only
-- reads and asks -- every action is a client command the server checks.

if isServer() and not isClient() then return end

require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISModalDialog"
require "ZRZ_OutpostNPCShared"
require "ZRZ_OutpostUI"
require "ZRZ_OutpostArea"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostManagerClassicLoaded then return end
ZRZ._outpostManagerClassicLoaded = true

local D = ZRZ.OutpostUIData
local N = ZRZ.Outposts.NPC

ZRZ_OutpostManagerPanel = ISCollapsableWindow:derive("ZRZ_OutpostManagerPanel")
ZRZ_OutpostManagerPanel.instances = {}

-- Layout constants (4 px grid) -- change here only.
local FONT_STATUS = UIFont.Medium
local FONT        = UIFont.Small
local HGT_STATUS  = getTextManager():getFontHeight(FONT_STATUS)
local HGT         = getTextManager():getFontHeight(FONT)
local PAD         = 12
local GAP         = 12
local ICON        = 48
local STAFF_ICON  = 32
local SMALL_ICON  = 16
local BAR_H       = 8
local BTN_H       = 28
local BTN_GAP     = 4    -- between buttons sharing a row or stacked
local MIN_WIDTH   = 480  -- lists with a value column need the room
local LIST_PAD    = 8    -- text inset inside list rows
local SCROLL_W    = 16   -- kept free on the right for the list's scrollbar
local LIST_ROWS   = 8
local BID_ROWS    = 3
local PRICE_W     = 96   -- unit price entry beside its button
local REFRESH_MS  = 1000
local AREA_VIEW_RANGE = 80   -- tiles: the ground further off is not loaded

local function roundUp4(v) return math.ceil(v / 4) * 4 end

local LINE_H    = roundUp4(HGT + 4)
local ROW_H     = roundUp4(math.max(SMALL_ICON + 8, HGT + 8))
local STAFF_ROW = roundUp4(math.max(STAFF_ICON + 16, 2 * HGT + 12))
local LIST_H    = ROW_H * LIST_ROWS
local BIDS_H    = ROW_H * BID_ROWS

local COL_TEXT   = { r = 1.0,  g = 1.0,  b = 1.0 }
local COL_LABEL  = { r = 0.7,  g = 0.7,  b = 0.7 }
local COL_OFF    = { r = 0.5,  g = 0.5,  b = 0.5 }
local COL_BORDER = { r = 0.4,  g = 0.4,  b = 0.4 }
local COL_ACCENT = { r = 0.95, g = 0.5,  b = 0.1 }
local COL_GOOD   = { r = 0.45, g = 0.82, b = 0.45 }
local COL_BAD    = { r = 0.9,  g = 0.2,  b = 0.2 }

local TAB_BG_ON     = { r = COL_ACCENT.r, g = COL_ACCENT.g, b = COL_ACCENT.b, a = 0.45 }
local TAB_HOVER_ON  = { r = COL_ACCENT.r, g = COL_ACCENT.g, b = COL_ACCENT.b, a = 0.55 }
local TAB_BG_OFF    = { r = 0,   g = 0,   b = 0,   a = 1 }
local TAB_HOVER_OFF = { r = 0.3, g = 0.3, b = 0.3, a = 1 }
local BORDER        = { r = COL_BORDER.r, g = COL_BORDER.g, b = COL_BORDER.b, a = 1 }

local TABS = { "summary", "stock", "shop", "depot", "staff", "faction" }
local TAB_TEXT = {
    summary = "UI_ZRZ_OPM_TabSummary", stock = "UI_ZRZ_OPM_TabStock", shop = "UI_ZRZ_OPM_TabShop",
    depot = "UI_ZRZ_OPM_TabDepot", staff = "UI_ZRZ_OPM_TabStaff", faction = "UI_ZRZ_OPM_TabFaction",
}
local DEPOT_MODULE = "ZonesRefugioZOutpostDepot"
local DEPOT_FLUID = "Petrol"
local DEPOT_PART = "Base.ElectronicsScrap"

local ICON_PATH = "media/ui/ZonesRefugioZ/Manager/"
local icons = {}
local function icon(name)
    if icons[name] == nil then
        icons[name] = getTexture(ICON_PATH .. name .. ".png") or false
    end
    return icons[name] or nil
end

-- Per kind of hire: its title, its blurb (and a longer tip for the hire
-- button, when the blurb would not fit) and its badge. The clerk has no
-- badge of its own yet (Clerk.png / ClerkOff.png): the keeper's stands in.
local STAFF_KIND = {
    keeper = { title = "UI_ZRZ_OPM_Keeper", desc = "UI_ZRZ_OPM_KeeperDesc", tip = "UI_ZRZ_OPM_KeeperTip", icon = "Keeper" },
    clerk = { title = "UI_ZRZ_OPM_Clerk", desc = "UI_ZRZ_OPM_ClerkDesc", icon = "Clerk", fallback = "Keeper" },
    merc = { title = "UI_ZRZ_OPM_Merc", desc = "UI_ZRZ_OPM_MercDesc", icon = "Merc" },
}

local function staffIcon(kind, hired)
    local spec = STAFF_KIND[kind]
    local suffix = hired and "" or "Off"
    return icon(spec.icon .. suffix) or (spec.fallback and icon(spec.fallback .. suffix)) or nil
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
local function str(value) return tostring(num(value)) end
local function hours(value) return string.format("%.1f", tonumber(value) or 0) end
local function pct(value) return tostring(math.floor((tonumber(value) or 0) + 0.5)) .. "%" end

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

local function textW(text)
    return getTextManager():MeasureStringX(FONT, tostring(text or ""))
end

local function playerName()
    local player = getPlayer()
    if player == nil then return "" end
    local ok, name = pcall(function() return tostring(player:getUsername() or "") end)
    return ok and name or ""
end

local function isTreasurer(runtime)
    local me = string.lower(playerName())
    if me == "" then return false end
    for _, user in ipairs(runtime and runtime.treasurerUsers or {}) do
        if string.lower(tostring(user)) == me then return true end
    end
    return false
end

local function playerInside(snap, outpostId)
    local player = getPlayer()
    if player == nil then return false end
    local here = ZRZ.findOutpostDefinitionAt(snap.definitions or {}, player:getX(), player:getY(), player:getZ())
    return here ~= nil and tostring(here.id) == tostring(outpostId)
end

local function newButton(self, x, y, w, onClick)
    local b = ISButton:new(x, y, w, BTN_H, "", self, onClick)
    b:initialise()
    b:instantiate()
    b.borderColor = BORDER
    self:addChild(b)
    return b
end

-- One action button: title, enabled or not, and the reason in the tooltip.
local function setAction(button, title, why, tip)
    button:setTitle(title)
    button:setEnable(why == nil)
    button:setTooltip(why or tip)
end

-- ------------------------------------------------------------------ lists

local function drawListRow(list, y, item)
    local row = item.item
    local w = list:getWidth() - SCROLL_W
    if list.selected == item.index then
        list:drawRect(0, y, w, item.height, 0.12, COL_ACCENT.r, COL_ACCENT.g, COL_ACCENT.b)
    elseif list.mouseoverselected == item.index then
        list:drawRect(0, y, w, item.height, 0.06, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b)
    end
    local x = LIST_PAD
    if row.texture then
        list:drawTextureScaled(row.texture, x, y + (item.height - SMALL_ICON) / 2, SMALL_ICON, SMALL_ICON, 1, 1, 1, 1)
        x = x + SMALL_ICON + LIST_PAD
    end
    local textY = y + (item.height - HGT) / 2
    list:drawText(row.fitName, x, textY, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, 1, FONT)
    if row.valueText then
        list:drawTextRight(row.valueText, w - LIST_PAD, textY, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
    end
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
    list.doDrawItem = drawListRow
    self:addChild(list)
    return list
end

local function selectedRow(list)
    local item = list and list.items and list.items[list.selected]
    return item and item.item or nil
end

-- Rebuild a list keeping the selection on the same key.
local function fillList(list, rows, key)
    local keep = selectedRow(list)
    keep = keep and keep[key]
    list:clear()
    for _, row in ipairs(rows) do
        list:addItem(row.fitName, row)
    end
    list.selected = 0
    if keep == nil then return end
    for index, row in ipairs(rows) do
        if row[key] == keep then list.selected = index; return end
    end
end

-- Truncate names so the value column never overlaps them.
local function prepareRows(rows, listW, valueOf)
    local nameX = LIST_PAD + SMALL_ICON + LIST_PAD
    for _, row in ipairs(rows) do
        row.valueText = valueOf(row)
        local room = listW - SCROLL_W - nameX - LIST_PAD - textW(row.valueText) - GAP
        row.fitName = fit(row.displayName or row.itemId, room)
    end
    return rows
end

-- ---------------------------------------------------------------- window

function ZRZ_OutpostManagerPanel:new(x, y, outpostId, title)
    local width = math.max(MIN_WIDTH, roundUp4(getTextManager():MeasureStringX(FONT, title) + 80))
    local o = ISCollapsableWindow:new(x, y, width, 100)
    setmetatable(o, self)
    self.__index = self
    o.outpostId = outpostId
    o:setTitle(title)
    o:setResizable(false)
    o.activeTab = "summary"
    o.view = nil
    o.lastRevision = -1
    o.lastRuntime = nil
    o.nextRefreshAt = 0
    o.selectionKey = ""
    return o
end

function ZRZ_OutpostManagerPanel:createChildren()
    ISCollapsableWindow.createChildren(self)

    local innerW = self.width - PAD * 2
    local halfW = math.floor((innerW - BTN_GAP) / 2)
    local top = self:titleBarHeight() + PAD
    self.layout = {}
    local L = self.layout

    -- Tabs row under the header.
    local y = top + ICON + GAP
    local tabW = math.floor((innerW - BTN_GAP * (#TABS - 1)) / #TABS)
    self.tabButtons = {}
    for index, tabId in ipairs(TABS) do
        local b = newButton(self, PAD + (index - 1) * (tabW + BTN_GAP), y, tabW, ZRZ_OutpostManagerPanel.onTab)
        b.internal = tabId
        b:setTitle(getText(TAB_TEXT[tabId]))
        self.tabButtons[tabId] = b
    end
    L.tabsY = y
    local contentY = y + BTN_H + GAP
    L.contentY = contentY
    self.tabControls = { summary = {}, stock = {}, shop = {}, depot = {}, staff = {}, faction = {} }
    local heights = {}

    -- Summary: two bars, the readouts, three actions.
    y = contentY
    L.integrityY = y
    y = y + HGT + 4 + BAR_H + GAP
    L.storageY = y
    y = y + HGT + 4 + BAR_H + GAP
    L.rowsY = y
    L.summaryRows = 5
    y = y + LINE_H * L.summaryRows + GAP
    self.maintainButton = newButton(self, PAD, y, innerW, ZRZ_OutpostManagerPanel.onMaintain)
    y = y + BTN_H + BTN_GAP
    self.autoMaintainButton = newButton(self, PAD, y, innerW, ZRZ_OutpostManagerPanel.onAutoMaintain)
    y = y + BTN_H + BTN_GAP
    self.upgradeButton = newButton(self, PAD, y, innerW, ZRZ_OutpostManagerPanel.onUpgrade)
    y = y + BTN_H + BTN_GAP
    self.generatorButton = newButton(self, PAD, y, innerW, ZRZ_OutpostManagerPanel.onGenerator)
    y = y + BTN_H + BTN_GAP
    self.areaButton = newButton(self, PAD, y, innerW, ZRZ_OutpostManagerPanel.onShowArea)
    y = y + BTN_H
    self.tabControls.summary = { self.maintainButton, self.autoMaintainButton, self.upgradeButton, self.generatorButton, self.areaButton }
    heights.summary = y - contentY

    -- Stock: list + take / list-for-sale.
    y = contentY
    L.stockTitleY = y
    y = y + LINE_H
    self.stockList = newList(self, PAD, y, innerW, LIST_H)
    L.stockListY = y
    y = y + LIST_H + GAP
    self.takeOneButton = newButton(self, PAD, y, halfW, ZRZ_OutpostManagerPanel.onTakeOne)
    self.takeAllButton = newButton(self, PAD + halfW + BTN_GAP, y, innerW - halfW - BTN_GAP, ZRZ_OutpostManagerPanel.onTakeAll)
    y = y + BTN_H + BTN_GAP
    self.sellOneButton = newButton(self, PAD, y, halfW, ZRZ_OutpostManagerPanel.onSellOne)
    self.sellAllButton = newButton(self, PAD + halfW + BTN_GAP, y, innerW - halfW - BTN_GAP, ZRZ_OutpostManagerPanel.onSellAll)
    y = y + BTN_H
    self.tabControls.stock = { self.stockList, self.takeOneButton, self.takeAllButton, self.sellOneButton, self.sellAllButton }
    heights.stock = y - contentY

    -- Shop: listings + price + buy back.
    y = contentY
    L.shopTitleY = y
    y = y + LINE_H
    self.shopList = newList(self, PAD, y, innerW, LIST_H)
    L.shopListY = y
    y = y + LIST_H + GAP
    self.priceEntry = ISTextEntryBox:new("0", PAD, y, PRICE_W, BTN_H)
    self.priceEntry:initialise()
    self.priceEntry:instantiate()
    self.priceEntry:setOnlyNumbers(true)
    self:addChild(self.priceEntry)
    self.priceButton = newButton(self, PAD + PRICE_W + BTN_GAP, y, innerW - PRICE_W - BTN_GAP, ZRZ_OutpostManagerPanel.onSetPrice)
    y = y + BTN_H + BTN_GAP
    self.buyOneButton = newButton(self, PAD, y, halfW, ZRZ_OutpostManagerPanel.onBuyOne)
    self.buyAllButton = newButton(self, PAD + halfW + BTN_GAP, y, innerW - halfW - BTN_GAP, ZRZ_OutpostManagerPanel.onBuyAll)
    y = y + BTN_H
    self.tabControls.shop = { self.shopList, self.priceEntry, self.priceButton, self.buyOneButton, self.buyAllButton }
    heights.shop = y - contentY

    -- Depot: petrol and electronics scrap for the keeper, two bars, the
    -- keeper's line, a hint and the two hand-in buttons.
    y = contentY
    L.depotTitleY = y
    y = y + LINE_H + GAP
    L.depotFuelY = y
    y = y + HGT + 4 + BAR_H + GAP
    L.depotPartsY = y
    y = y + HGT + 4 + BAR_H + GAP
    L.depotRowsY = y
    L.depotRows = 3
    y = y + LINE_H * L.depotRows + GAP
    self.depotFuelButton = newButton(self, PAD, y, halfW, ZRZ_OutpostManagerPanel.onDepositFuel)
    self.depotPartsButton = newButton(self, PAD + halfW + BTN_GAP, y, innerW - halfW - BTN_GAP, ZRZ_OutpostManagerPanel.onDepositParts)
    y = y + BTN_H
    self.tabControls.depot = { self.depotFuelButton, self.depotPartsButton }
    heights.depot = y - contentY

    -- Staff: keeper, clerk and mercenary, each a header row + hire/dismiss
    -- and the walk area side by side.
    y = contentY
    L.staff = {}
    self.staffButtons = {}
    self.walkButtons = {}
    self.tabControls.staff = {}
    for index, kind in ipairs(N.KINDS) do
        if index > 1 then y = y + GAP end
        L.staff[kind] = y
        y = y + STAFF_ROW + BTN_GAP
        local b = newButton(self, PAD, y, halfW, ZRZ_OutpostManagerPanel.onStaff)
        b.internal = kind
        self.staffButtons[kind] = b
        local w = newButton(self, PAD + halfW + BTN_GAP, y, innerW - halfW - BTN_GAP, ZRZ_OutpostManagerPanel.onWalk)
        w.internal = kind
        self.walkButtons[kind] = w
        table.insert(self.tabControls.staff, b)
        table.insert(self.tabControls.staff, w)
        y = y + BTN_H + GAP
    end
    L.staffReasonY = y
    y = y + LINE_H
    heights.staff = y - contentY

    -- Faction: owner, treasurers, treasury, bids, abandon.
    y = contentY
    L.factionRowsY = y
    y = y + LINE_H * 4   -- owner, treasurers, sales revenue, maintenance paid by the treasury
    self.treasurerEntry = ISTextEntryBox:new("", PAD, y, halfW, BTN_H)
    self.treasurerEntry:initialise()
    self.treasurerEntry:instantiate()
    self:addChild(self.treasurerEntry)
    self.treasurerButton = newButton(self, PAD + halfW + BTN_GAP, y, innerW - halfW - BTN_GAP, ZRZ_OutpostManagerPanel.onTreasurer)
    y = y + BTN_H + BTN_GAP
    self.distributeButton = newButton(self, PAD, y, innerW, ZRZ_OutpostManagerPanel.onDistribute)
    y = y + BTN_H + BTN_GAP
    -- Shop price policy: each click steps the percentage up, wrapping to 0.
    self.memberRateButton = newButton(self, PAD, y, halfW, ZRZ_OutpostManagerPanel.onRate)
    self.memberRateButton.internal = "member"
    self.outsiderRateButton = newButton(self, PAD + halfW + BTN_GAP, y, innerW - halfW - BTN_GAP, ZRZ_OutpostManagerPanel.onRate)
    self.outsiderRateButton.internal = "outsider"
    y = y + BTN_H + GAP
    L.bidsTitleY = y
    y = y + LINE_H
    self.bidList = newList(self, PAD, y, innerW, BIDS_H)
    L.bidListY = y
    y = y + BIDS_H + GAP
    self.abandonButton = newButton(self, PAD, y, innerW, ZRZ_OutpostManagerPanel.onAbandon)
    y = y + BTN_H
    self.tabControls.faction = { self.treasurerEntry, self.treasurerButton, self.distributeButton,
        self.memberRateButton, self.outsiderRateButton, self.bidList, self.abandonButton }
    heights.faction = y - contentY

    -- Every tab gets the tallest tab's height, so switching never resizes.
    local contentH = 0
    for _, h in pairs(heights) do contentH = math.max(contentH, h) end
    self:setHeight(contentY + contentH + PAD)

    self:setTab(self.activeTab)
    self.dataChanged = true
    self:refresh()
    self.dataChanged = false
end

-- ----------------------------------------------------------------- state

function ZRZ_OutpostManagerPanel:data()
    local snap = snapshot()
    local id = self.outpostId
    return snap, snap.definitions and snap.definitions[id] or nil, snap.outposts and snap.outposts[id] or nil
end

-- Everything render() draws is built here, at most once a second or when
-- the server sends a new revision.
function ZRZ_OutpostManagerPanel:refresh()
    local snap, definition, runtime = self:data()
    self.lastRevision = num(snap.stateRevision)
    self.nextRefreshAt = (getTimestampMs and getTimestampMs() or 0) + REFRESH_MS

    local v = {}
    local innerW = self.width - PAD * 2
    local opts = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
    local loaded = runtime ~= nil and runtime.inventory ~= nil
    local owner = D.isOwnerFaction(snap, runtime)
    local owned = runtime ~= nil and runtime.status == "owned"
    local ruby = num(snap.playerFactionState and snap.playerFactionState.rubyBalance)
    local founder = owner and D.isFounderPlayer(runtime)
    v.loaded = loaded

    -- Why an owner-only action cannot run, before any action-specific check.
    local blocked = nil
    if not loaded then
        blocked = getText("UI_ZRZ_OPM_WhyLoading")
    elseif not owner then
        blocked = getText("UI_ZRZ_OPM_WhyReadOnly")
    elseif not owned then
        blocked = getText("UI_ZRZ_OPM_WhyNotOwned")
    end
    local function needRuby(cost)
        if blocked then return blocked end
        if cost > 0 and ruby < cost then return getText("UI_ZRZ_OPM_WhyNoRuby", tostring(ruby), tostring(cost)) end
        return nil
    end

    -- Header.
    local percent = loaded and D.degradationPercent(runtime) or 0
    local contestOpen = loaded and runtime.contest and runtime.contest.open == true
    local outpostType = tostring(definition and definition.type or "base")
    if not loaded then
        v.status, v.statusCol = getText("UI_ZRZ_OPM_Loading"), COL_OFF
        v.iconName = outpostType .. "_free"
    elseif not owned then
        v.status, v.statusCol = getText("UI_ZRZ_OPM_StateFree"), COL_OFF
        v.iconName = outpostType .. "_free"
    elseif contestOpen then
        v.status, v.statusCol = getText("UI_ZRZ_OPM_StateContest"), COL_BAD
        v.iconName = outpostType .. "_danger"
    elseif percent <= 40 then
        v.status, v.statusCol = getText("UI_ZRZ_OPM_StateWarn"), COL_BAD
        v.iconName = outpostType .. "_danger"
    else
        v.status, v.statusCol = getText("UI_ZRZ_OPM_StateSafe"), COL_ACCENT
        v.iconName = outpostType .. "_active"
    end
    if icon(v.iconName) == nil then v.iconName = "base_active" end
    v.rubyLabel = getText("UI_ZRZ_OPM_Ruby")
    v.rubyValue = tostring(ruby)
    local headerTextW = innerW - ICON - GAP - GAP - math.max(textW(v.rubyLabel), textW(v.rubyValue))
    if not loaded then
        v.sub, v.subCol = getText("UI_ZRZ_OPM_LoadingSub"), COL_LABEL
    elseif not owner then
        v.sub, v.subCol = getText("UI_ZRZ_OPM_ReadOnly"), COL_BAD
    else
        v.sub, v.subCol = getText("UI_ZRZ_OPM_Subtitle", str(runtime.level or 1),
            tostring(runtime.ownerFactionNameCached or "-")), COL_LABEL
    end
    v.sub = fit(v.sub, headerTextW)

    for tabId, button in pairs(self.tabButtons) do
        button:setEnable(loaded or tabId == "summary")
    end

    self:refreshSummary(v, snap, runtime, opts, loaded, needRuby, blocked, percent)
    self:refreshStock(v, runtime, loaded, blocked)
    self:refreshShop(v, snap, definition, runtime, loaded, blocked)
    self:refreshDepot(v, snap, runtime, loaded, blocked)
    self:refreshStaff(v, snap, runtime, loaded, needRuby, blocked)
    self:refreshFaction(v, runtime, loaded, blocked, founder)
    -- Swapped in whole, so render() never sees a half-built view.
    self.view = v
end

function ZRZ_OutpostManagerPanel:refreshSummary(v, snap, runtime, opts, loaded, needRuby, blocked, percent)
    local left = loaded and D.estimatedRealHoursLeft(runtime) or 0
    local maxHours = loaded and D.estimatedRealHoursMax(runtime) or 0
    v.integrityFrac = math.max(0, math.min(1, percent / 100))
    v.integrityText = getText("UI_ZRZ_OPM_IntegrityValue", pct(percent), hours(left))
    v.integrityCol = v.integrityFrac <= 0.2 and COL_BAD or COL_ACCENT

    local total = num(runtime and runtime.inventory and runtime.inventory.totalItems)
    local maxItems = num(runtime and runtime.inventory and runtime.inventory.maxItems)
    local full = maxItems > 0 and total >= maxItems
    v.storageFrac = maxItems > 0 and math.max(0, math.min(1, total / maxItems)) or 0
    v.storageText = getText("UI_ZRZ_OPM_Count", tostring(total), tostring(maxItems))
    v.storageCol = full and COL_BAD or COL_ACCENT

    local genState = tostring(runtime and (runtime.lastSeenGeneratorState
        or (runtime.generator and runtime.generator.state)) or "missing")
    local genActive = genState == "active"
    local genKey = ({ active = "UI_ZRZ_OPM_GenActive", nofuel = "UI_ZRZ_OPM_GenNoFuel",
        inactive = "UI_ZRZ_OPM_GenOff" })[genState] or "UI_ZRZ_OPM_GenMissing"
    local adminPowered = runtime and runtime.generator and runtime.generator.adminPowered == true
    if adminPowered then genKey = "UI_ZRZ_OPM_GenAdmin" end

    local baseRate = tonumber(opts.baseDecayPerRealHour) or 1.0
    local factor = baseRate > 0 and (D.currentDecayRate(runtime) / baseRate) or 1
    local wearText, wearCol = getText("UI_ZRZ_OPM_WearNormal"), COL_TEXT
    if factor > 1.05 then
        wearText, wearCol = getText("UI_ZRZ_OPM_WearFaster", string.format("%.1f", factor)), COL_BAD
    end

    local contestText, contestCol = getText("UI_ZRZ_OPM_ContestIn", hours(D.hoursUntilContest(runtime))), COL_TEXT
    if runtime and runtime.contest and runtime.contest.open then
        contestText, contestCol = getText("UI_ZRZ_OPM_ContestOpen"), COL_BAD
    end

    local prodText, prodCol = getText("UI_ZRZ_OPM_ProdOn"), COL_GOOD
    if runtime == nil or runtime.status ~= "owned" then
        prodText, prodCol = getText("UI_ZRZ_OPM_WhyNotOwned"), COL_BAD
    elseif not genActive then
        prodText, prodCol = getText("UI_ZRZ_OPM_ProdNoGen"), COL_BAD
    elseif full then
        prodText, prodCol = getText("UI_ZRZ_OPM_ProdFull"), COL_BAD
    end

    v.rows = {
        { getText("UI_ZRZ_OPM_Generator"), getText(genKey), genActive and COL_GOOD or COL_BAD },
        { getText("UI_ZRZ_OPM_Wear"), wearText, wearCol },
        { getText("UI_ZRZ_OPM_Contest"), contestText, contestCol },
        { getText("UI_ZRZ_OPM_Production"), prodText, prodCol },
        { getText("UI_ZRZ_OPM_Treasury"), getText("UI_ZRZ_OPM_Money", str(runtime and runtime.treasuryBalance)), COL_TEXT },
    }
    local labelRoom = 0
    for _, row in ipairs(v.rows) do labelRoom = math.max(labelRoom, textW(row[1])) end
    for _, row in ipairs(v.rows) do
        row[2] = fit(row[2], self.width - PAD * 2 - labelRoom - GAP)
    end

    -- Maintenance.
    local maintainCost = num(opts.maintenanceRubyCost)
    local restorePct = tonumber(opts.maintenanceRestorePercent) or 10
    local why = needRuby(maintainCost)
    if why == nil and percent >= 99.5 then why = getText("UI_ZRZ_OPM_WhyFull") end
    setAction(self.maintainButton,
        getText("UI_ZRZ_OPM_BtnMaintain", hours(maxHours * restorePct / 100), tostring(maintainCost)),
        why, getText("UI_ZRZ_OPM_TipMaintain", pct(restorePct)))

    local autoOn = runtime ~= nil and runtime.autoMaintain == true
    setAction(self.autoMaintainButton, getText(autoOn and "UI_ZRZ_OPM_BtnAutoOn" or "UI_ZRZ_OPM_BtnAutoOff"),
        blocked, opts.treasuryCoversMaintenance == true
            and getText("UI_ZRZ_OPM_TipAutoMaintainTreasury", pct(tonumber(opts.autoMaintainThresholdPercent) or 30),
                tostring(maintainCost * math.max(1, num(opts.treasuryMoneyPerOutCoin))), tostring(maintainCost))
            or getText("UI_ZRZ_OPM_TipAutoMaintain", pct(tonumber(opts.autoMaintainThresholdPercent) or 30), tostring(maintainCost)))

    -- Level upgrade: every level adds 6 real hours at the base rate.
    local level = math.max(1, num(runtime and runtime.level or 1))
    local maxLevel = math.max(1, num(opts.maxOutpostLevel or 5))
    local upgradeCost = num(opts.levelUpgradeRubyCost)
    if level >= maxLevel then
        setAction(self.upgradeButton, getText("UI_ZRZ_OPM_BtnUpgradeMax"), blocked or getText("UI_ZRZ_OPM_WhyMaxLevel"))
    else
        setAction(self.upgradeButton, getText("UI_ZRZ_OPM_BtnUpgrade", tostring(level + 1), tostring(upgradeCost)),
            needRuby(upgradeCost), getText("UI_ZRZ_OPM_TipUpgrade", "6"))
    end

    -- Staff can re-link a generator on any claimed outpost, owner or not.
    local generatorBlocked = blocked
    if loaded and owned and not owner and D.isAdminBypass(getPlayer()) then generatorBlocked = nil end
    setAction(self.generatorButton, getText("UI_ZRZ_OPM_BtnGenerator"),
        generatorBlocked or (adminPowered and getText("UI_ZRZ_OPM_WhyAdminPowered")) or nil, getText("UI_ZRZ_OPM_TipGenerator"))

    -- Anyone who can open the window may look at the area; only the ground
    -- near the player is drawn, so they have to be around.
    local definition = snap.definitions and snap.definitions[self.outpostId] or nil
    local player = getPlayer()
    local far = definition == nil or player == nil
        or (ZRZ.Area.distanceTo(definition.areas, player:getX(), player:getY()) or 1e9) > AREA_VIEW_RANGE
    local viewing = ZRZ.Area.isViewing(self:areaKey())
    setAction(self.areaButton, getText(viewing and "UI_ZRZ_OPM_HideArea" or "UI_ZRZ_OPM_ShowArea"),
        (not viewing and far) and getText("UI_ZRZ_OPM_WhyFar") or nil, getText("UI_ZRZ_OPM_TipShowArea"))
end

function ZRZ_OutpostManagerPanel:refreshStock(v, runtime, loaded, blocked)
    v.stockTitle = getText("UI_ZRZ_OPM_StockTitle")
    v.stockCount = getText("UI_ZRZ_OPM_Count", str(runtime and runtime.inventory and runtime.inventory.totalItems),
        str(runtime and runtime.inventory and runtime.inventory.maxItems))
    if self.dataChanged then
        local rows = loaded and D.aggregateInventory(runtime) or {}
        prepareRows(rows, self.stockList:getWidth(), function(row)
            return getText("UI_ZRZ_OPM_Amount", tostring(row.amount))
        end)
        fillList(self.stockList, rows, "itemId")
    end
    v.stockEmpty = #self.stockList.items == 0

    local why = blocked
    if why == nil and selectedRow(self.stockList) == nil then why = getText("UI_ZRZ_OPM_WhyPickStock") end
    setAction(self.takeOneButton, getText("UI_ZRZ_OPM_TakeOne"), why)
    setAction(self.takeAllButton, getText("UI_ZRZ_OPM_TakeAll"), why)
    setAction(self.sellOneButton, getText("UI_ZRZ_OPM_ListOne"), why)
    setAction(self.sellAllButton, getText("UI_ZRZ_OPM_ListAll"), why)
end

function ZRZ_OutpostManagerPanel:refreshShop(v, snap, definition, runtime, loaded, blocked)
    local pricing = runtime and runtime.shop and runtime.shop.allowPlayerPricing == true
    v.shopTitle = getText("UI_ZRZ_OPM_ShopTitle")
    v.shopPricing = getText(pricing and "UI_ZRZ_OPM_PricingOn" or "UI_ZRZ_OPM_PricingOff")
    if self.dataChanged then
        local rows = loaded and D.aggregateListings(runtime) or {}
        prepareRows(rows, self.shopList:getWidth(), function(row)
            return getText("UI_ZRZ_OPM_ListingValue", tostring(row.amount), tostring(row.unitPrice))
        end)
        fillList(self.shopList, rows, "listingId")
    end
    v.shopEmpty = #self.shopList.items == 0

    local row = selectedRow(self.shopList)
    local pick = row == nil and getText("UI_ZRZ_OPM_WhyPickShop") or nil
    local priceWhy = blocked or pick or (not pricing and getText("UI_ZRZ_OPM_WhyPricing")) or nil
    setAction(self.priceButton, getText("UI_ZRZ_OPM_SetPrice"), priceWhy)
    self.priceEntry:setEditable(priceWhy == nil)

    -- The price box follows the selection, but never overwrites typing.
    local key = row and tostring(row.itemId) or ""
    if key ~= self.priceKey and not self.priceEntry:isFocused() then
        self.priceKey = key
        self.priceEntry:setText(row and tostring(D.currentConfigPrice(snap, runtime, definition, row.itemId)) or "0")
    end

    local buyWhy = (not loaded and getText("UI_ZRZ_OPM_WhyLoading")) or pick
    setAction(self.buyOneButton, getText("UI_ZRZ_OPM_BuyOne"), buyWhy)
    setAction(self.buyAllButton, getText("UI_ZRZ_OPM_BuyAll"), buyWhy)
end

-- What the player carries of one depot supply: litres of petrol (any
-- container whose main fluid is petrol) or pieces of electronics scrap.
local function carriedSupply(kind)
    local player = getPlayer()
    local inventory = player and player:getInventory() or nil
    if inventory == nil then return 0 end
    local total = 0
    local function walk(container, depth)
        local ok, list = pcall(function() return container:getItems() end)
        if not ok or list == nil then return end
        for index = 0, list:size() - 1 do
            local item = list:get(index)
            if item then
                if kind == "fuel" then
                    pcall(function()
                        local fluid = item:getFluidContainer()
                        local primary = fluid and fluid:getPrimaryFluid() or nil
                        if primary and tostring(primary:getFluidTypeString()) == DEPOT_FLUID then
                            total = total + (tonumber(fluid:getAmount()) or 0)
                        end
                    end)
                elseif item:getFullType() == DEPOT_PART then
                    total = total + 1
                end
                if depth < 3 and item.getInventory then
                    local okInv, inner = pcall(function() return item:getInventory() end)
                    if okInv and inner then walk(inner, depth + 1) end
                end
            end
        end
    end
    walk(inventory, 0)
    return total
end

local function litres(value) return string.format("%.1f", tonumber(value) or 0) end

function ZRZ_OutpostManagerPanel:refreshDepot(v, snap, runtime, loaded, blocked)
    local options = ZRZ.getOutpostNPCOptions()
    local maxFuel = tonumber(options.depotMaxFuelLitres) or 40
    local maxParts = num(options.depotMaxScrap)
    local depot = runtime and runtime.depot or {}
    local fuel = math.max(0, tonumber(depot.fuel) or 0)
    local parts = num(depot.parts)

    v.depotTitle = getText("UI_ZRZ_OPM_DepotTitle")
    v.depotFuelText = getText("UI_ZRZ_OPM_DepotLitres", litres(fuel), litres(maxFuel))
    v.depotFuelFrac = maxFuel > 0 and math.max(0, math.min(1, fuel / maxFuel)) or 0
    v.depotFuelCol = (maxFuel > 0 and fuel >= maxFuel) and COL_GOOD or COL_ACCENT
    v.depotPartsText = getText("UI_ZRZ_OPM_Count", tostring(parts), tostring(maxParts))
    v.depotPartsFrac = maxParts > 0 and math.max(0, math.min(1, parts / maxParts)) or 0
    v.depotPartsCol = (maxParts > 0 and parts >= maxParts) and COL_GOOD or COL_ACCENT

    -- Who uses it: the keeper, at the thresholds the server set.
    local keeper = N.clientAvailable() and N.clientHired and N.clientHired(self.outpostId, N.KIND_KEEPER) or nil
    local innerW = self.width - PAD * 2
    v.depotRows = {}
    if keeper and options.generatorService then
        v.depotRows[1] = { fit(getText("UI_ZRZ_OPM_DepotKeeper", tostring(keeper.name or "?")), innerW), COL_GOOD }
    elseif keeper then
        v.depotRows[1] = { fit(getText("UI_ZRZ_OPM_DepotServiceOff"), innerW), COL_BAD }
    else
        v.depotRows[1] = { fit(getText("UI_ZRZ_OPM_DepotNoKeeper"), innerW), COL_BAD }
    end
    v.depotRows[2] = { fit(getText("UI_ZRZ_OPM_DepotRefuel", pct(options.refuelBelowPercent)), innerW), COL_LABEL }
    v.depotRows[3] = { fit(getText("UI_ZRZ_OPM_DepotRepair", pct(options.repairBelowPercent),
        tostring(num(options.repairPerScrap))), innerW), COL_LABEL }

    local why = blocked
    if why == nil and not playerInside(snap, self.outpostId) then why = getText("UI_ZRZ_OPM_WhyInside") end
    local fuelWhy, partsWhy = why, why
    if fuelWhy == nil and maxFuel <= 0 then fuelWhy = getText("UI_ZRZ_OPM_WhyDepotOff") end
    if fuelWhy == nil and fuel >= maxFuel - 0.001 then fuelWhy = getText("UI_ZRZ_OPM_WhyDepotFull") end
    if fuelWhy == nil and carriedSupply("fuel") <= 0.001 then fuelWhy = getText("UI_ZRZ_OPM_WhyNoFuel") end
    if partsWhy == nil and maxParts <= 0 then partsWhy = getText("UI_ZRZ_OPM_WhyDepotOff") end
    if partsWhy == nil and parts >= maxParts then partsWhy = getText("UI_ZRZ_OPM_WhyDepotFull") end
    if partsWhy == nil and carriedSupply("parts") <= 0 then partsWhy = getText("UI_ZRZ_OPM_WhyNoParts") end
    setAction(self.depotFuelButton, getText("UI_ZRZ_OPM_DepositFuel"), fuelWhy, getText("UI_ZRZ_OPM_TipDepositFuel"))
    setAction(self.depotPartsButton, getText("UI_ZRZ_OPM_DepositParts"), partsWhy, getText("UI_ZRZ_OPM_TipDepositParts"))
end

local STAFF_STATE = {
    active = { "UI_ZRZ_OPM_StaffWorking", COL_ACCENT },
    hungry = { "UI_ZRZ_OPM_StaffHungry", COL_BAD },
    starving = { "UI_ZRZ_OPM_StaffStarving", COL_BAD },
}

function ZRZ_OutpostManagerPanel:refreshStaff(v, snap, runtime, loaded, needRuby, blocked)
    local options = ZRZ.getOutpostNPCOptions()
    local npcz = N.clientAvailable()
    local inside = playerInside(snap, self.outpostId)
    local textRoom = self.width - PAD * 2 - STAFF_ICON - GAP
    v.staff = {}
    local commonWhy = nil

    for _, kind in ipairs(N.KINDS) do
        local spec = STAFF_KIND[kind]
        local hired = npcz and N.clientHired and N.clientHired(self.outpostId, kind) or nil
        local cost, wage = N.costsOf(options, kind)
        local s = { kind = kind, title = getText(spec.title) }
        s.hired = hired ~= nil

        if hired then
            local state = STAFF_STATE[tostring(hired.state)] or STAFF_STATE.active
            s.state, s.stateCol = getText(state[1]), state[2]
            if num(hired.meta and hired.meta.unpaidDays) > 0 then
                s.state, s.stateCol = getText("UI_ZRZ_OPM_StaffUnpaid"), COL_BAD
            end
            s.line = getText("UI_ZRZ_OPM_StaffLine", tostring(hired.name or "?"), pct(hired.hp or 100),
                pct(hired.food), pct(hired.water))
            s.lineCol = COL_LABEL
            setAction(self.staffButtons[kind], fit(getText("UI_ZRZ_OPM_Dismiss", tostring(hired.name or "?")),
                self.staffButtons[kind]:getWidth() - GAP), blocked)
            self.staffButtons[kind].hiredName = tostring(hired.name or "?")
            -- Drawing needs the ground loaded and on screen: from inside.
            setAction(self.walkButtons[kind], getText("UI_ZRZ_OPM_WalkArea"),
                blocked or (not inside and getText("UI_ZRZ_OPM_WhyInside")) or nil,
                getText("UI_ZRZ_OPM_TipWalkArea", tostring(hired.name or "?")))
        else
            s.state, s.stateCol = getText("UI_ZRZ_OPM_Nobody"), COL_OFF
            s.line = getText(spec.desc)
            s.lineCol = COL_LABEL
            local why = nil
            if not npcz then why = getText("UI_ZRZ_OPM_WhyNoNPCZ") end
            why = why or needRuby(cost)
            if why == nil and not inside then why = getText("UI_ZRZ_OPM_WhyInside") end
            commonWhy = commonWhy or why
            setAction(self.staffButtons[kind], getText("UI_ZRZ_OPM_Hire", tostring(cost)), why,
                getText(spec.tip or spec.desc))
            self.staffButtons[kind].hiredName = nil
            setAction(self.walkButtons[kind], getText("UI_ZRZ_OPM_WalkArea"), getText("UI_ZRZ_OPM_WhyHireFirst"))
        end
        s.wage = getText("UI_ZRZ_OPM_Wage", tostring(wage))
        s.state = fit(s.state, textRoom - textW(s.title) - GAP)
        s.line = fit(s.line, textRoom - textW(s.wage) - GAP)
        v.staff[kind] = s
    end
    -- The first thing stopping a hire, spelled out under the buttons.
    v.staffReason = commonWhy and fit(commonWhy, self.width - PAD * 2) or nil
end

function ZRZ_OutpostManagerPanel:refreshFaction(v, runtime, loaded, blocked, founder)
    local innerW = self.width - PAD * 2
    v.factionRows = {
        { getText("UI_ZRZ_OPM_Owner"), tostring(runtime and runtime.ownerFactionNameCached or "-") },
        { getText("UI_ZRZ_OPM_Treasurers"), (function()
            local names = {}
            for _, user in ipairs(runtime and runtime.treasurerUsers or {}) do names[#names + 1] = tostring(user) end
            return #names > 0 and table.concat(names, ", ") or "-"
        end)() },
        -- What the shop and the pumps have earned, and how much of it the
        -- treasury has already spent keeping the outpost up.
        { getText("UI_ZRZ_OPM_Revenue"), getText("UI_ZRZ_OPM_Money", str(runtime and runtime.treasuryEarned)) },
        { getText("UI_ZRZ_OPM_TreasuryMaint"), getText("UI_ZRZ_OPM_Money", str(runtime and runtime.treasurySpentOnMaintenance)) },
    }
    local labelRoom = 0
    for _, row in ipairs(v.factionRows) do labelRoom = math.max(labelRoom, textW(row[1])) end
    for _, row in ipairs(v.factionRows) do row[2] = fit(row[2], innerW - labelRoom - GAP) end

    local founderWhy = blocked or (not founder and getText("UI_ZRZ_OPM_WhyFounder")) or nil
    self.treasurerEntry:setEditable(founderWhy == nil)
    local typed = self.treasurerEntry:getText() or ""
    local treasurerWhy = founderWhy
    if treasurerWhy == nil and typed == "" then treasurerWhy = getText("UI_ZRZ_OPM_WhyTypeName") end
    setAction(self.treasurerButton, getText("UI_ZRZ_OPM_ToggleTreasurer"), treasurerWhy)

    local treasury = num(runtime and runtime.treasuryBalance)
    local distributeWhy = blocked
    if distributeWhy == nil and not (founder or isTreasurer(runtime)) then distributeWhy = getText("UI_ZRZ_OPM_WhyTreasurer") end
    if distributeWhy == nil and treasury <= 0 then distributeWhy = getText("UI_ZRZ_OPM_WhyEmptyTreasury") end
    setAction(self.distributeButton, getText("UI_ZRZ_OPM_Distribute", tostring(treasury)), distributeWhy)

    -- Price policy: only the founder or a treasurer sets it, within the
    -- ceilings the server's sandbox allows (0 switches that side off).
    local opts = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
    local discount, surcharge = ZRZ.outpostShopRates(runtime and runtime.shop, opts)
    local ratesWhy = blocked
    if ratesWhy == nil and not (founder or isTreasurer(runtime)) then ratesWhy = getText("UI_ZRZ_OPM_WhyTreasurer") end
    setAction(self.memberRateButton, getText("UI_ZRZ_OPM_BtnMemberRate", tostring(discount) .. "%"),
        ratesWhy or ((tonumber(opts.maxMemberDiscountPercent) or 0) <= 0 and getText("UI_ZRZ_OPM_WhyRateOff") or nil),
        getText("UI_ZRZ_OPM_TipMemberRate", tostring(num(opts.maxMemberDiscountPercent)) .. "%"))
    setAction(self.outsiderRateButton, getText("UI_ZRZ_OPM_BtnOutsiderRate", tostring(surcharge) .. "%"),
        ratesWhy or ((tonumber(opts.maxOutsiderSurchargePercent) or 0) <= 0 and getText("UI_ZRZ_OPM_WhyRateOff") or nil),
        getText("UI_ZRZ_OPM_TipOutsiderRate", tostring(num(opts.maxOutsiderSurchargePercent)) .. "%"))

    local contestOpen = runtime and runtime.contest and runtime.contest.open == true
    v.bidsTitle = getText("UI_ZRZ_OPM_Bids")
    v.bidsState = getText(contestOpen and "UI_ZRZ_OPM_ContestOpen" or "UI_ZRZ_OPM_ContestClosed")
    v.bidsStateCol = contestOpen and COL_BAD or COL_TEXT
    if self.dataChanged then
        local rows = {}
        for _, bid in ipairs(loaded and D.contestRows(runtime) or {}) do
            rows[#rows + 1] = { factionId = bid.factionId, displayName = bid.factionName, ruby = bid.ruby }
        end
        prepareRows(rows, self.bidList:getWidth(), function(row)
            return getText("UI_ZRZ_OPM_BidValue", tostring(row.ruby))
        end)
        fillList(self.bidList, rows, "factionId")
    end
    v.bidsEmpty = #self.bidList.items == 0

    setAction(self.abandonButton, getText("UI_ZRZ_OPM_Abandon"), founderWhy)
end

-- ---------------------------------------------------------------- frames

function ZRZ_OutpostManagerPanel:update()
    ISCollapsableWindow.update(self)

    local snap, definition, runtime = self:data()
    -- The outpost was deleted by an admin.
    if definition ~= nil then
        self.hadDefinition = true
    elseif self.hadDefinition and num(snap.stateRevision) > 0 then
        self:close()
        return
    end

    -- Lists are rebuilt only when the server data really changed, so the
    -- scroll position and the selection survive the once-a-second refresh.
    local revision = num(snap.stateRevision)
    self.dataChanged = revision ~= self.lastRevision or runtime ~= self.lastRuntime
    self.lastRuntime = runtime

    local key = tostring(self.stockList.selected) .. "|" .. tostring(self.shopList.selected)
        .. "|" .. tostring(self.treasurerEntry:getText() or "")
    local selectionChanged = key ~= self.selectionKey
    self.selectionKey = key

    local now = getTimestampMs and getTimestampMs() or 0
    if self.dataChanged or selectionChanged or now >= self.nextRefreshAt then
        self:refresh()
    end
    self.dataChanged = false
end

local function drawDivider(self, y)
    self:drawRect(PAD, y, self.width - PAD * 2, 1, 0.5, COL_BORDER.r, COL_BORDER.g, COL_BORDER.b)
end

local function drawBar(self, y, frac, col)
    local w = self.width - PAD * 2
    self:drawRect(PAD, y, w, BAR_H, 0.6, 0, 0, 0)
    if frac > 0 then
        self:drawRect(PAD, y, math.max(1, w * frac), BAR_H, 0.9, col.r, col.g, col.b)
    end
    self:drawRectBorder(PAD, y, w, BAR_H, 1, COL_BORDER.r, COL_BORDER.g, COL_BORDER.b)
end

local function drawPair(self, y, label, value, col)
    col = col or COL_TEXT
    self:drawText(label, PAD, y, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
    self:drawTextRight(value, self.width - PAD, y, col.r, col.g, col.b, 1, FONT)
end

local function drawEmpty(self, listY, listH, empty)
    if not empty then return end
    local text = getText("UI_ZRZ_OPM_Empty")
    self:drawTextCentre(text, self.width / 2, listY + (listH - HGT) / 2, COL_OFF.r, COL_OFF.g, COL_OFF.b, 1, FONT)
end

function ZRZ_OutpostManagerPanel:render()
    ISCollapsableWindow.render(self)
    local v = self.view
    if self.isCollapsed or v == nil then return end
    local L = self.layout
    local top = self:titleBarHeight() + PAD

    -- Header: outpost badge, state, level/owner, and the faction's rubies.
    local tex = icon(v.iconName)
    if tex then self:drawTextureScaled(tex, PAD, top, ICON, ICON, 1, 1, 1, 1) end
    local textX = PAD + ICON + GAP
    local textY = top + (ICON - HGT_STATUS - HGT) / 2
    self:drawText(v.status, textX, textY, v.statusCol.r, v.statusCol.g, v.statusCol.b, 1, FONT_STATUS)
    self:drawText(v.sub, textX, textY + HGT_STATUS, v.subCol.r, v.subCol.g, v.subCol.b, 1, FONT)
    local rubyY = top + (ICON - HGT * 2) / 2
    self:drawTextRight(v.rubyLabel, self.width - PAD, rubyY, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
    self:drawTextRight(v.rubyValue, self.width - PAD, rubyY + HGT, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, 1, FONT)
    drawDivider(self, L.tabsY - GAP / 2)
    drawDivider(self, L.contentY - GAP / 2)

    local tab = self.activeTab
    if tab == "summary" then
        drawPair(self, L.integrityY, getText("UI_ZRZ_OPM_Integrity"), v.integrityText)
        drawBar(self, L.integrityY + HGT + 4, v.integrityFrac, v.integrityCol)
        drawPair(self, L.storageY, getText("UI_ZRZ_OPM_Storage"), v.storageText)
        drawBar(self, L.storageY + HGT + 4, v.storageFrac, v.storageCol)
        drawDivider(self, L.rowsY - GAP / 2)
        for index, row in ipairs(v.rows) do
            drawPair(self, L.rowsY + (index - 1) * LINE_H, row[1], row[2], row[3])
        end
        drawDivider(self, L.rowsY + L.summaryRows * LINE_H + GAP / 2)
    elseif tab == "stock" then
        drawPair(self, L.stockTitleY, v.stockTitle, v.stockCount)
        drawEmpty(self, L.stockListY, LIST_H, v.stockEmpty)
    elseif tab == "shop" then
        drawPair(self, L.shopTitleY, v.shopTitle, v.shopPricing)
        drawEmpty(self, L.shopListY, LIST_H, v.shopEmpty)
    elseif tab == "depot" then
        drawPair(self, L.depotTitleY, v.depotTitle, "")
        drawPair(self, L.depotFuelY, getText("UI_ZRZ_OPM_DepotFuel"), v.depotFuelText)
        drawBar(self, L.depotFuelY + HGT + 4, v.depotFuelFrac, v.depotFuelCol)
        drawPair(self, L.depotPartsY, getText("UI_ZRZ_OPM_DepotParts"), v.depotPartsText)
        drawBar(self, L.depotPartsY + HGT + 4, v.depotPartsFrac, v.depotPartsCol)
        drawDivider(self, L.depotRowsY - GAP / 2)
        for index, row in ipairs(v.depotRows) do
            self:drawText(row[1], PAD, L.depotRowsY + (index - 1) * LINE_H, row[2].r, row[2].g, row[2].b, 1, FONT)
        end
        drawDivider(self, L.depotRowsY + L.depotRows * LINE_H + GAP / 2)
    elseif tab == "staff" then
        local index = 0
        for _, kind in ipairs(N.KINDS) do
            index = index + 1
            local s = v.staff[kind]
            local y = L.staff[kind]
            if index > 1 then drawDivider(self, y - GAP / 2) end
            local staffTex = staffIcon(kind, s.hired)
            if staffTex then
                self:drawTextureScaled(staffTex, PAD, y + (STAFF_ROW - STAFF_ICON) / 2, STAFF_ICON, STAFF_ICON, 1, 1, 1, 1)
            end
            local x = PAD + STAFF_ICON + GAP
            local lineY = y + (STAFF_ROW - HGT * 2) / 2
            self:drawText(s.title, x, lineY, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, 1, FONT)
            self:drawTextRight(s.state, self.width - PAD, lineY, s.stateCol.r, s.stateCol.g, s.stateCol.b, 1, FONT)
            self:drawText(s.line, x, lineY + HGT, s.lineCol.r, s.lineCol.g, s.lineCol.b, 1, FONT)
            self:drawTextRight(s.wage, self.width - PAD, lineY + HGT, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
        end
        if v.staffReason then
            self:drawText(v.staffReason, PAD, L.staffReasonY, COL_BAD.r, COL_BAD.g, COL_BAD.b, 1, FONT)
        end
    elseif tab == "faction" then
        for index, row in ipairs(v.factionRows) do
            drawPair(self, L.factionRowsY + (index - 1) * LINE_H, row[1], row[2])
        end
        drawDivider(self, L.bidsTitleY - GAP / 2)
        drawPair(self, L.bidsTitleY, v.bidsTitle, v.bidsState, v.bidsStateCol)
        if v.bidsEmpty then
            self:drawTextCentre(getText("UI_ZRZ_OPM_NoBids"), self.width / 2, L.bidListY + (BIDS_H - HGT) / 2,
                COL_OFF.r, COL_OFF.g, COL_OFF.b, 1, FONT)
        end
    end
end

-- ----------------------------------------------------------------- tabs

function ZRZ_OutpostManagerPanel:setTab(tabId)
    self.activeTab = tabId
    for id, button in pairs(self.tabButtons) do
        local on = id == tabId
        button.backgroundColor = on and TAB_BG_ON or TAB_BG_OFF
        button.backgroundColorMouseOver = on and TAB_HOVER_ON or TAB_HOVER_OFF
    end
    for id, controls in pairs(self.tabControls) do
        for _, control in ipairs(controls) do control:setVisible(id == tabId) end
    end
end

function ZRZ_OutpostManagerPanel:onTab(button)
    self:setTab(button.internal)
end

-- --------------------------------------------------------------- actions

function ZRZ_OutpostManagerPanel:onMaintain()
    send("requestMaintainOutpost", { outpostId = self.outpostId })
end

function ZRZ_OutpostManagerPanel:onAutoMaintain()
    local _, _, runtime = self:data()
    send("requestSetOutpostAutoMaintain", {
        outpostId = self.outpostId,
        enabled = not (runtime and runtime.autoMaintain == true),
    })
end

function ZRZ_OutpostManagerPanel:onUpgrade()
    send("requestUpgradeOutpostLevel", { outpostId = self.outpostId })
end

function ZRZ_OutpostManagerPanel:onGenerator()
    send("requestReplaceGenerator", { outpostId = self.outpostId })
end

function ZRZ_OutpostManagerPanel:deposit(kind)
    local args = { outpostId = self.outpostId, kind = kind }
    if isClient and isClient() and sendClientCommand then
        sendClientCommand(DEPOT_MODULE, "requestDepositOutpostDepot", args)
        return
    end
    -- Single player: the server half is in this same process.
    local player = getSpecificPlayer and getSpecificPlayer(0)
    if player and triggerEvent then
        pcall(triggerEvent, "OnClientCommand", DEPOT_MODULE, "requestDepositOutpostDepot", player, args)
    end
end

function ZRZ_OutpostManagerPanel:onDepositFuel() self:deposit("fuel") end
function ZRZ_OutpostManagerPanel:onDepositParts() self:deposit("parts") end

function ZRZ_OutpostManagerPanel:withStock(command, all)
    local row = selectedRow(self.stockList)
    if row == nil then return end
    send(command, { outpostId = self.outpostId, itemId = row.itemId, amount = all and row.amount or 1 })
end

function ZRZ_OutpostManagerPanel:onTakeOne() self:withStock("requestWithdrawOutpostItem", false) end
function ZRZ_OutpostManagerPanel:onTakeAll() self:withStock("requestWithdrawOutpostItem", true) end
function ZRZ_OutpostManagerPanel:onSellOne() self:withStock("requestSendOutpostItemToShop", false) end
function ZRZ_OutpostManagerPanel:onSellAll() self:withStock("requestSendOutpostItemToShop", true) end

function ZRZ_OutpostManagerPanel:onSetPrice()
    local row = selectedRow(self.shopList)
    local price = tonumber(self.priceEntry:getText() or "")
    if row == nil or price == nil or price < 0 then return end
    send("requestSetOutpostItemPrice", { outpostId = self.outpostId, itemId = row.itemId, unitPrice = math.floor(price) })
end

function ZRZ_OutpostManagerPanel:buy(all)
    local row = selectedRow(self.shopList)
    if row == nil then return end
    send("requestBuyOutpostListing", { outpostId = self.outpostId, listingId = row.listingId, amount = all and row.amount or 1 })
end

function ZRZ_OutpostManagerPanel:onBuyOne() self:buy(false) end
function ZRZ_OutpostManagerPanel:onBuyAll() self:buy(true) end

-- Yes/no before anything that cannot be taken back.
function ZRZ_OutpostManagerPanel:confirm(text, onYes)
    local w, h = 360, 144
    local modal = ISModalDialog:new(self:getX() + (self.width - w) / 2, self:getY() + (self.height - h) / 2,
        w, h, text, true, self, function(target, button)
            if button and button.internal == "YES" then onYes(target) end
        end)
    modal:initialise()
    modal:addToUIManager()
    modal:setAlwaysOnTop(true)
end

function ZRZ_OutpostManagerPanel:onStaff(button)
    local kind = button.internal
    if button.hiredName == nil then
        if N.requestHire then N.requestHire(self.outpostId, kind) end
        return
    end
    self:confirm(getText("UI_ZRZ_OPM_ConfirmDismiss", button.hiredName), function(target)
        if N.requestDismiss then N.requestDismiss(target.outpostId, kind) end
    end)
end

-- ------------------------------------------------------------ the ground

function ZRZ_OutpostManagerPanel:areaKey()
    return "outpost:" .. tostring(self.outpostId)
end

-- Where one of the outpost's people walks, as NPCZ last synced it (only a
-- drawn or outpost-wide rect list counts; nothing when nobody is hired).
local function walkRects(outpostId, kind)
    local hired = N.clientHired and N.clientHired(outpostId, kind) or nil
    local wander = hired and hired.wander
    return type(wander) == "table" and type(wander.rects) == "table" and wander.rects or nil
end

function ZRZ_OutpostManagerPanel:onShowArea()
    local key = self:areaKey()
    if ZRZ.Area.isViewing(key) then
        ZRZ.Area.hideView()
    else
        local outpostId = self.outpostId
        -- Admins may drag the outpost's sides on the ground to resize it.
        local edit = nil
        if D.isAdminBypass(getPlayer()) then
            edit = {
                layer = 1,
                others = function()
                    local rects = {}
                    for id, other in pairs(snapshot().definitions or {}) do
                        if tostring(id) ~= outpostId and other.enabled ~= false then
                            for _, area in ipairs(other.areas or {}) do rects[#rects + 1] = area end
                        end
                    end
                    return rects
                end,
                onSave = function(rects)
                    send("requestAdminResizeOutpostArea", { outpostId = outpostId, areas = rects })
                end,
            }
        end
        ZRZ.Area.view(key, getText("UI_ZRZ_Area_ViewTitle") .. ": " .. tostring(self.title or ""), function()
            local definition = (snapshot().definitions or {})[outpostId]
            return {
                { rects = definition and definition.areas, color = ZRZ.Area.COLOR.outpost,
                    label = getText("UI_ZRZ_Area_Outpost") },
                { rects = walkRects(outpostId, N.KIND_KEEPER), color = ZRZ.Area.COLOR.keeper,
                    label = getText("UI_ZRZ_Area_KeeperWalk") },
                { rects = walkRects(outpostId, N.KIND_MERC), color = ZRZ.Area.COLOR.merc,
                    label = getText("UI_ZRZ_Area_MercWalk") },
                { rects = walkRects(outpostId, N.KIND_CLERK), color = ZRZ.Area.COLOR.clerk,
                    label = getText("UI_ZRZ_Area_ClerkWalk") },
            }
        end, edit)
    end
    self:refresh()
end

-- Draw where the keeper, the clerk or the mercenary may walk. The window steps aside
-- while the player draws, and comes back when they are done.
function ZRZ_OutpostManagerPanel:onWalk(button)
    local kind = button.internal
    local _, definition = self:data()
    local hired = N.clientHired and N.clientHired(self.outpostId, kind) or nil
    if definition == nil or hired == nil or N.requestWalk == nil then return end
    local name = tostring(hired.name or "?")
    local outpostId = self.outpostId
    ZRZ.Area.hideView()
    self:setVisible(false)
    ZRZ.Area.draw({
        title = getText("UI_ZRZ_Area_DrawTitle", name),
        bounds = definition.areas,
        current = walkRects(outpostId, kind),
        confirmText = getText("UI_ZRZ_Area_Confirm", name),
        onDone = function(rect) N.requestWalk(outpostId, kind, rect) end,
        wholeText = getText("UI_ZRZ_Area_ConfirmWhole", name),
        onWhole = function() N.requestWalk(outpostId, kind, nil) end,
        onClose = function()
            if ZRZ_OutpostManagerPanel.instances[outpostId] == self then
                self:setVisible(true)
                self:bringToTop()
            end
        end,
    })
end

function ZRZ_OutpostManagerPanel:onTreasurer()
    local name = self.treasurerEntry:getText() or ""
    if name == "" then return end
    send("requestSetOutpostTreasurer", { outpostId = self.outpostId, username = name })
end

function ZRZ_OutpostManagerPanel:onDistribute()
    send("requestDistributeOutpostTreasury", { outpostId = self.outpostId })
end

-- One click steps a shop rate up by a tenth of its ceiling (rounded to a
-- tidy number), then back to 0 after the ceiling. The server clamps it again.
function ZRZ_OutpostManagerPanel:onRate(button)
    local _, _, runtime = self:data()
    local opts = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
    local discount, surcharge = ZRZ.outpostShopRates(runtime and runtime.shop, opts)
    local isMember = button.internal == "member"
    local ceiling = num(isMember and opts.maxMemberDiscountPercent or opts.maxOutsiderSurchargePercent)
    if ceiling <= 0 then return end
    local current = isMember and discount or surcharge
    local step = math.max(1, 5 * math.ceil(ceiling / 50))
    local nextValue = current + step
    if nextValue > ceiling then nextValue = current < ceiling and ceiling or 0 end
    send("requestSetOutpostShopRates", {
        outpostId = self.outpostId,
        memberDiscountPercent = isMember and nextValue or discount,
        outsiderSurchargePercent = isMember and surcharge or nextValue,
    })
end

function ZRZ_OutpostManagerPanel:onAbandon()
    self:confirm(getText("UI_ZRZ_OPM_ConfirmAbandon", self.title or ""), function(target)
        send("requestAbandonOutpost", { outpostId = target.outpostId })
        target:close()
    end)
end

-- ------------------------------------------------------------ open/close

function ZRZ_OutpostManagerPanel:close()
    ZRZ_OutpostManagerPanel.instances[self.outpostId] = nil
    if D.releaseOutpostDetail then D.releaseOutpostDetail(self.outpostId) end
    self:setVisible(false)
    self:removeFromUIManager()
end

function ZRZ_OutpostManagerPanel.openPanel(outpostId)
    if outpostId == nil then return end
    outpostId = tostring(outpostId)
    if D.requestOutpostDetail then D.requestOutpostDetail(outpostId) end

    local existing = ZRZ_OutpostManagerPanel.instances[outpostId]
    if existing then
        existing:setVisible(true)
        existing:addToUIManager()
        existing:bringToTop()
        return existing
    end

    local snap = snapshot()
    local definition = snap.definitions and snap.definitions[outpostId] or nil
    local title = definition and definition.name and tostring(definition.name) or getText("UI_ZRZ_OPM_Title")
    local panel = ZRZ_OutpostManagerPanel:new(getMouseX() + 10, getMouseY() + 10, outpostId, title)
    panel:initialise()
    panel:instantiate()
    panel:addToUIManager()
    panel:setVisible(true)
    -- Keep the whole window on screen when opened near an edge.
    local core = getCore()
    panel:setX(math.max(0, math.min(panel:getX(), core:getScreenWidth() - panel:getWidth())))
    panel:setY(math.max(0, math.min(panel:getY(), core:getScreenHeight() - panel:getHeight())))
    ZRZ_OutpostManagerPanel.instances[outpostId] = panel
    return panel
end

function ZRZ_OutpostManagerPanel.closeAll()
    local open = {}
    for _, panel in pairs(ZRZ_OutpostManagerPanel.instances) do open[#open + 1] = panel end
    for _, panel in ipairs(open) do panel:close() end
end
