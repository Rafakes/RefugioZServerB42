-- ============================================================
-- RankingZ_UI_Window.lua - Compact ranking window (tabs + virtual list)
-- Mod: Ranking Z | Build 42
--
-- Deliberately medium/small and non-resizable: this is a leaderboard glanced at,
-- not a screen to live in.
--
-- Network behaviour: the window asks the server for data when it opens, when a
-- tab changes and when refresh is pressed. It never polls, so an idle window
-- costs the server nothing.
--
-- Look: the Refugio Z kit (RZ_UIKit). Neutral dark surfaces, rounded corners, red
-- only as a detail (title line, active-tab indicator, "your row" bar, primary
-- button outline). Every colour, font and spacing comes from RZUI.T - there are
-- no literal colours in this file.
--
-- Soft dependency on RZ_UIKit (CLIENT only) - see README, "Dependencias".
-- ============================================================

require "ISUI/ISCollapsableWindow"

RankingZ = RankingZ or {}

-- The activation check comes FIRST on purpose: a require() that fails is logged by
-- the engine and flags the mod with "[ERRORS]" in the pause-menu list, even when
-- wrapped in pcall. Asking whether the kit is active avoids issuing a call that
-- cannot succeed. nil (cannot tell) means "go ahead and try".
RankingZ.UIKIT_ID = "RZ_UIKit"

if RankingZ.isModActive(RankingZ.UIKIT_ID) ~= false then
    pcall(require, "RZUI/Window")
    pcall(require, "RZUI/TabBar")
    pcall(require, "RZUI/Button")
    pcall(require, "RZUI/List")
    pcall(require, "RZUI/Icons")
    pcall(require, "RZUI/Art")
end

if not (RZUI and RZUI.Window and RZUI.TabBar and RZUI.Button and RZUI.List) then
    print("[RankingZ] RZ_UIKit nao esta ativo: janela do ranking desativada (o servidor continua normal).")
    return
end

local T = RZUI.T
local D = RZUI.Draw

-- Icons and illustrations are optional extras of the kit: an older RZ_UIKit without
-- them still gets a working (icon-less) window.
local function icon(ui, name, x, y, size, color)
    if RZUI.Icons and RZUI.Icons.draw then RZUI.Icons.draw(ui, name, x, y, size, color) end
end

local function art(ui, name, x, y, size, alpha)
    if RZUI.Art and RZUI.Art.draw then return RZUI.Art.draw(ui, name, x, y, size, size, alpha) end
    return false
end

-- ------------------------------------------------------------
-- Layout constants - change here and only here
-- ------------------------------------------------------------
local PAD = T.pad                 -- outer padding inside the window
local CARD_PAD = T.pad            -- padding inside the content card
local TAB_H = T.btnH
local BTN_H = T.btnH
-- Tabs are compact (icon only, the active one with its name), so 430 holds
-- every category, the NPCZ and commerce ones included.
local WIN_W = 430
local WIN_H = 600
local POS_COL_W = 30
local ICON = (T.fontH.body > 16) and 24 or 16

-- One kit icon per ranking (RZUI.Icons). An unknown id gets the trophy.
local CATEGORY_ICON = {
    geral    = "trophy",
    fama     = "star",
    missoes  = "map_pin",
    kills    = "skull",
    npcs     = "users",
    comercio = "coin",
    tempo    = "hourglass",
}

local function categoryIcon(id)
    return CATEGORY_ICON[id or ""] or "trophy"
end

-- Podium: the top three with the kit's trophy illustrations, above the list.
local PODIUM_ART_1 = 44           -- 1st place trophy (the others are smaller)
local PODIUM_ART_N = 34
local PODIUM_H = T.snap(PODIUM_ART_1 + 6 + T.fontH.body + 2 + T.fontH.meta + 10)
local PODIUM_SHOWN = 3
local HELP_BTN_W = 24
local BTN_GAP = 6                 -- between the footer buttons
local REFRESH_W = 112

-- Vanilla gear glyph is gone: the kit ships a "gear" icon (RZUI.Icons).
local ROW_H = T.snap(T.fontH.body + 10)

-- Server logo watermark: faint background mark, not a UI element - drawn once
-- behind the list so it never competes with text or rows for attention.
local WATERMARK_PATH = "media/ui/RankingZ/ServerHand.png"
local WATERMARK_ALPHA = 0.16

local watermarkTex = nil
local function ensureWatermark()
    if watermarkTex == nil then watermarkTex = getTexture(WATERMARK_PATH) or false end
    if not watermarkTex then return nil end
    return watermarkTex
end

local function categoryLabel(category)
    if not category then return "?" end
    return RankingZ.txt(category.tabKey, category.tabFallback)
end

local function categoryTitle(category)
    if not category then return "" end
    return RankingZ.txt(category.titleKey, category.titleFallback)
end

-- ============================================================
-- Leaderboard row
-- ============================================================

local MEDAL = { [1] = "gold", [2] = "silver", [3] = "bronze" }

-- Draws one leaderboard line. Shared by the scrolling rows and by the pinned
-- "your position" strip, so the two can never drift apart visually.
local function drawRowContent(ui, data, x, y, w, h, scope, isSelf)
    if not data then return end

    local pos = tonumber(data.pos) or 0
    local category = scope and RankingZ.getCategoryById(scope) or nil

    -- Every tab shows exactly one value per player, the "Top" rating included,
    -- so a row is always a single line.
    local rightText = RankingZ.formatValue(category and category.kind or "int", data.value)
    local topY = y + math.floor((h - T.fontH.body) / 2)

    -- Podium gets a trophy in its medal colour, a plain dim number below it.
    if MEDAL[pos] then
        icon(ui, "trophy", x + POS_COL_W - ICON, y + math.floor((h - ICON) / 2), ICON, MEDAL[pos])
    else
        D.text(ui, tostring(pos), x + POS_COL_W, topY, "dim", "meta", "right")
    end

    -- The value is measured first so the name can claim exactly the leftover
    -- width instead of overlapping it.
    local rightWidth = D.textW(rightText, "body")
    local nameX = x + POS_COL_W + 8
    if isSelf then
        icon(ui, "user", nameX, y + math.floor((h - ICON) / 2), ICON, "label")
        nameX = nameX + ICON + 6
    end
    local nameMaxWidth = (x + w) - nameX - rightWidth - 14
    D.text(ui, D.truncate(tostring(data.name or "?"), nameMaxWidth, "body"), nameX, topY, "text", "body")

    D.text(ui, rightText, x + w - 8, topY, "text", "body", "right")
end

-- Row renderer for RZUI.List: zebra + "me" band. The list does not select rows
-- here (setSelectable(false)); the player's own row is marked by its data.
local function makeRowRenderer(owner)
    return function(list, data, index, x, y, w, h, selected, hover)
        if not data then return end
        local pos = tonumber(data.pos) or 0
        -- Zebra striping keeps long lists readable without drawing a line per row.
        if pos % 2 == 0 then
            D.rect(list, x, y, w, h, "hover", 0.25)
        end
        if data.me then
            -- A neutral band plus a red edge: the player's own row has to stand
            -- out without shouting over the list.
            D.rect(list, x, y, w, h, "hover", 0.7)
            D.rect(list, x, y, T.accentBar, h, "accent")
        end
        drawRowContent(list, data, x, y, w, h, owner and owner.scope or nil)
    end
end

-- ============================================================
-- Window
-- ============================================================

RankingZ_Window = RZUI.Window:derive("RankingZ_Window")
RankingZ_Window.instance = nil

local lastWindowX, lastWindowY = nil, nil

function RankingZ_Window:new(x, y)
    local o = RZUI.Window.new(self, x, y, WIN_W, WIN_H, RankingZ.txt("UI_RankingZ_Window_Title", "Ranking Z"))
    o.scope = "geral"
    o.categories = {}
    o.rows = {}
    o.totalPlayers = 0
    o.lastRequestAt = 0
    o.waiting = true
    o.podium = {}
    o.titleIcon = "trophy"
    return o
end

function RankingZ_Window:createChildren()
    RZUI.Window.createChildren(self)

    -- The vanilla "collapse" button does not minimize anything by itself: it flips
    -- self.pin to false, which arms the auto-hide timer in onMouseMoveOutside()
    -- that shrinks the window to its title bar a moment after the mouse leaves it.
    -- A leaderboard has no reason to disappear the instant the cursor drifts off
    -- it, so both the collapse and pin buttons are hidden; self.pin stays at its
    -- default `true` forever, which keeps that branch from ever running. Close (X)
    -- is untouched and remains the only way to dismiss the window.
    self.collapseButton:setVisible(false)
    self.pinButton:setVisible(false)

    local innerX = PAD
    local innerW = self.width - PAD * 2
    local tabsY = self:titleBarHeight() + PAD

    self.tabBar = RZUI.TabBar:new(innerX, tabsY, innerW)
    if self.tabBar.setCompact then self.tabBar:setCompact(true) end
    self.tabBar:setOnChange(self, function(owner, id) owner:selectScope(id) end)
    self:addChild(self.tabBar)

    -- Content card under the tabs: header, list and the pinned "your position" strip.
    self.cardX, self.cardY, self.cardW = innerX, tabsY + TAB_H, innerW
    local cx = innerX + CARD_PAD
    local cw = innerW - CARD_PAD * 2

    local headerY = self.cardY + CARD_PAD
    self.headerY = headerY
    self.headerHeight = math.max(T.fontH.body, HELP_BTN_W)

    self.helpButton = RZUI.Button:new(cx + cw - HELP_BTN_W, headerY, HELP_BTN_W, HELP_BTN_W, "", nil, nil,
        { icon = "info" })
    self:addChild(self.helpButton)

    -- Podium strip between the header and the list.
    self.podiumY = headerY + self.headerHeight + 8
    local listY = self.podiumY + PODIUM_H + 8
    local selfH = ROW_H
    -- Everything below the list, in font-independent terms: gap + self strip +
    -- card padding + gap + footer buttons + bottom padding.
    local below = 6 + selfH + CARD_PAD + PAD + BTN_H + PAD
    local listH = self.height - listY - below

    -- Everything above the list is measured in font heights, which grow with the
    -- player's UI scale while WIN_H does not - so at a large scale the list is
    -- what absorbs the difference, down to nothing and then past it. Give it a
    -- floor and let the window grow instead of letting the rows vanish.
    local minListH = ROW_H * 5
    if listH < minListH then
        self:setHeight(self.height + (minListH - listH))
        listH = minListH
    end

    self.listX, self.listY, self.listW, self.listH = cx, listY, cw, listH
    self.selfStripY, self.selfStripH = listY + listH + 6, selfH
    self.cardH = (self.selfStripY + selfH + CARD_PAD) - self.cardY

    self.list = RZUI.List:new(cx, listY, cw, listH)
    self.list:setSelectable(false)
    self.list:setBackground("content")
    self.list.rowH = ROW_H
    self.list:setRowRenderer(makeRowRenderer(self))
    self:addChild(self.list)

    self.footerY = self.cardY + self.cardH + PAD
    self.refreshW = REFRESH_W
    self.refreshButton = RZUI.Button:new(innerX + innerW - REFRESH_W, self.footerY, REFRESH_W, BTN_H,
        RankingZ.txt("UI_RankingZ_Refresh", "Atualizar"), self, RankingZ_Window.onRefresh,
        { kind = "primary", icon = "refresh" })
    self:addChild(self.refreshButton)

    -- Admin-only entry point into RankingZ_UI_AdminWindow.lua, as a gear icon
    -- immediately left of "Atualizar".
    --
    -- The button is always built and only its VISIBILITY is decided, re-evaluated
    -- every frame in prerender: the window instance is created once and then
    -- reused for the rest of the session, so testing the access level a single
    -- time here would permanently hide the button from staff whose level had not
    -- arrived yet the first time they opened the ranking (PZ only hands the
    -- level over at login, and it lands a few ticks after the player object).
    --
    -- This only decides whether the button is drawn - the server re-checks the
    -- player's access level on every admin request regardless.
    self.adminButton = RZUI.Button:new(innerX + innerW - REFRESH_W - BTN_GAP - BTN_H, self.footerY, BTN_H, BTN_H,
        "", self, RankingZ_Window.onOpenAdmin, { icon = "gear" })
    self.adminButton.tooltip = RankingZ.txt("UI_RankingZ_Admin_Button_Tooltip",
        "Painel de administracao do ranking")
    self.adminButton:setVisible(false)
    self:addChild(self.adminButton)

    -- Where the footer text has to stop. Recomputed with the button's visibility
    -- in prerender, since a non-admin gets the whole width back.
    self.footerTextW = innerW - REFRESH_W - BTN_GAP * 2

    -- The window ends exactly under the footer buttons.
    self:setHeight(self.footerY + BTN_H + PAD)
end

function RankingZ_Window:onRefresh()
    self:requestRanking()
end

function RankingZ_Window:onOpenAdmin()
    if RankingZ_AdminWindow and RankingZ_AdminWindow.open then RankingZ_AdminWindow.open() end
end

-- Tab switching is purely local: one request already brought every tab, so this
-- costs no traffic and shows instantly.
function RankingZ_Window:selectScope(scopeId)
    if self.scope == scopeId then return end
    self.scope = scopeId
    if self.tabBar then self.tabBar:setActive(scopeId, true) end
    self:applyScopeData()
end

-- Binds the list to whichever tab is active, out of the bundle already held.
function RankingZ_Window:applyScopeData()
    local entry = self.bundle and self.bundle[self.scope] or nil
    self.rows = entry and entry.ranking or {}
    self.totalPlayers = entry and entry.total or 0
    self.selfRow = entry and entry.selfRow or nil

    -- The top three go to the podium; the list carries on from 4th place.
    self.podium, self.listRows = {}, {}
    for i, row in ipairs(self.rows) do
        if i <= PODIUM_SHOWN then
            table.insert(self.podium, row)
        else
            table.insert(self.listRows, row)
        end
    end

    self:updateHelpTooltip()
    -- New tab = new rows: the list starts from the top.
    if self.list then self.list:setItems(self.listRows) end
end

function RankingZ_Window:updateHelpTooltip()
    if not self.helpButton then return end
    local category = RankingZ.getCategoryById(self.scope)
    self.helpButton.tooltip = category
        and RankingZ.txt(category.tooltipKey, category.tooltipFallback)
        or nil
end

local function nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

-- Asks the server for the whole bundle (every tab in one reply).
function RankingZ_Window:requestRanking()
    local player = getPlayer()
    if not player then return false end

    -- Mirrors the server's own per-command cooldown, so a spammed request turns
    -- into a queued one instead of a packet the server silently drops.
    local now = nowMs()
    if (now - (self.lastRequestAt or 0)) < (RankingZ.COMMAND_COOLDOWN_MS or 500) then
        -- Retried from prerender once the cooldown clears, so a fast
        -- open/close/open never strands the window on an empty list.
        self.pendingRequest = true
        return false
    end

    self.pendingRequest = false
    self.lastRequestAt = now
    if not self.bundle then self.waiting = true end
    sendClientCommand(player, RankingZ.MODULE, "RequestRanking", {})
    return true
end

-- Reuses data already in memory when it is recent enough. Opening and closing
-- the window repeatedly then costs the server nothing.
function RankingZ_Window:requestIfStale()
    if self.bundle and self.fetchedAt
        and (nowMs() - self.fetchedAt) < (RankingZ.BUNDLE_TTL_MS or 30000) then
        return false
    end
    return self:requestRanking()
end

function RankingZ_Window:onData(args)
    self.waiting = false
    self.categories = args.categories or {}
    self.bundle = args.rankings or {}
    self.fetchedAt = nowMs()

    -- The active tab may not exist any more (Lite build, or TsT switched off
    -- while the window was open), so fall back to the first one on offer.
    if not self.bundle[self.scope] then
        self.scope = self.categories[1] or self.scope
    end

    if self.tabBar then
        local tabs = {}
        for _, id in ipairs(self.categories) do
            table.insert(tabs, { id = id, label = categoryLabel(RankingZ.getCategoryById(id)),
                icon = categoryIcon(id) })
        end
        self.tabBar:setTabs(tabs)
        self.tabBar:setActive(self.scope, true)
    end
    self:applyScopeData()
end

-- Podium slot order on screen: 2nd, 1st, 3rd (the winner in the middle, raised).
local PODIUM_ORDER = { 2, 1, 3 }

function RankingZ_Window:drawPodium(x, y, w, h, category)
    local gap = 6
    local slotW = math.floor((w - gap * 2) / 3)
    for slot, place in ipairs(PODIUM_ORDER) do
        local sx = x + (slot - 1) * (slotW + gap)
        local row = self.podium[place]
        local first = (place == 1)
        D.fill(self, sx, y, slotW, h, "chip", "hover", first and 0.55 or 0.35)

        local artSize = first and PODIUM_ART_1 or PODIUM_ART_N
        local artY = y + 4 + (PODIUM_ART_1 - artSize)
        local artX = sx + math.floor((slotW - artSize) / 2)
        local placeArt = RZUI.Art and RZUI.Art.forPlace and RZUI.Art.forPlace(place) or nil
        local alpha = row and 1 or 0.3
        if not (placeArt and art(self, placeArt, artX, artY, artSize, alpha)) then
            -- No illustration: the tinted trophy icon stands in.
            local isz = 24
            icon(self, "trophy", sx + math.floor((slotW - isz) / 2), artY + math.floor((artSize - isz) / 2),
                isz, MEDAL[place])
        end

        local nameY = y + 4 + PODIUM_ART_1 + 6
        local cxs = sx + math.floor(slotW / 2)
        if row then
            local name = D.truncate(tostring(row.name or "?"), slotW - 8, "body")
            D.text(self, name, cxs, nameY, "text", "body", "center")
            local value = RankingZ.formatValue(category and category.kind or "int", row.value)
            D.text(self, D.truncate(value, slotW - 8, "meta"), cxs, nameY + T.fontH.body + 2,
                MEDAL[place], "meta", "center")
            if row.me then
                -- The player's own podium slot: the same red edge as "your row".
                D.rect(self, sx + 6, y + h - T.accentLine, slotW - 12, T.accentLine, "accent")
            end
        else
            D.text(self, "-", cxs, nameY, "dim", "body", "center")
        end
    end
end

function RankingZ_Window:prerender()
    -- Frame, title bar, red title line and the title text; also sets the stencil.
    RZUI.Window.prerender(self)

    if not self.isCollapsed and self.cardY then
        -- Content card under the tabs.
        D.fill(self, self.cardX, self.cardY, self.cardW, self.cardH, "card", "card")
        D.outline(self, self.cardX, self.cardY, self.cardW, self.cardH, "card", "border")

        -- Watermark, contained (aspect-preserved) and centred inside the list
        -- area; drawn before the list (whose background is translucent), so the
        -- rows sit over it and it never hides anything.
        local watermark = ensureWatermark()
        if watermark then
            local srcW, srcH = watermark:getWidth(), watermark:getHeight()
            if srcW > 0 and srcH > 0 then
                local scale = math.min((self.listW * 0.8) / srcW, (self.listH * 0.8) / srcH)
                local wmW, wmH = math.floor(srcW * scale), math.floor(srcH * scale)
                local wmX = self.listX + math.floor((self.listW - wmW) / 2)
                local wmY = self.listY + math.floor((self.listH - wmH) / 2)
                self:drawTextureScaled(watermark, wmX, wmY, wmW, wmH, WATERMARK_ALPHA, 1, 1, 1)
            end
        end
    end

    local ready = (nowMs() - (self.lastRequestAt or 0)) >= (RankingZ.COMMAND_COOLDOWN_MS or 500)

    -- Flush a request that was queued while the cooldown was still running.
    -- Only runs while the window is open, so an idle client costs nothing.
    if ready and self.pendingRequest then
        self:requestRanking()
        ready = false
    end

    if self.refreshButton then self.refreshButton:setEnable(ready) end

    -- See createChildren: the access level can land after the window was first
    -- built, so the admin button is revealed here rather than decided once.
    if self.adminButton then
        local isStaff = (RankingZ.isAdminClient ~= nil) and RankingZ.isAdminClient() == true
        if self.adminButton:getIsVisible() ~= isStaff then
            self.adminButton:setVisible(isStaff)
            local innerW = self.width - PAD * 2
            local reserved = (self.refreshW or REFRESH_W) + BTN_GAP * 2
                + (isStaff and (BTN_H + BTN_GAP) or 0)
            self.footerTextW = innerW - reserved
        end
    end
end

function RankingZ_Window:render()
    if self.isCollapsed then
        RZUI.Window.render(self)
        return
    end

    local cx = self.cardX + CARD_PAD
    local cw = self.cardW - CARD_PAD * 2
    local category = RankingZ.getCategoryById(self.scope)

    -- Header: icon + name of the active ranking, with the info hotspot on the right.
    icon(self, categoryIcon(self.scope), cx, self.headerY + math.floor((self.headerHeight - ICON) / 2), ICON, "label")
    local titleX = cx + ICON + 8
    D.text(self, D.truncate(categoryTitle(category), cw - HELP_BTN_W - 10 - ICON - 8, "body"), titleX,
        self.headerY + math.floor((self.headerHeight - T.fontH.body) / 2), "text", "body")
    D.accentLine(self, titleX, self.headerY + self.headerHeight + 2, 24)

    if self.podiumY and #self.rows > 0 then
        self:drawPodium(cx, self.podiumY, cw, PODIUM_H, category)
    end

    if #self.rows == 0 then
        local message = self.waiting
            and RankingZ.txt("UI_RankingZ_Loading", "Carregando ranking...")
            or RankingZ.txt("UI_RankingZ_Empty", "Nenhum jogador no ranking ainda.")
        local midY = self.podiumY + math.floor((self.listY + self.listH - self.podiumY) / 2)
        icon(self, self.waiting and "hourglass" or "trophy", math.floor(self.width / 2 - 12), midY - 32, 24, "dim")
        D.text(self, message, self.width / 2, midY, "dim", "body", "center")
    end

    -- Pinned "your position" strip. Always on screen, whatever the scroll is at,
    -- because the whole point is answering "where am I" for the players who are
    -- nowhere near the top - the ones who would otherwise have to scroll fifty
    -- rows to find themselves, or not appear at all.
    if self.selfStripY then
        local sx, sy, sw, sh = cx, self.selfStripY, cw, self.selfStripH
        D.fill(self, sx, sy, sw, sh, "chip", "hover")
        D.rect(self, sx, sy, T.accentBar, sh, "accent")

        if self.selfRow then
            drawRowContent(self, self.selfRow, sx, sy, sw, sh, self.scope, true)
        else
            local msg = RankingZ.txt("UI_RankingZ_NotRanked", "Voce ainda nao esta neste ranking.")
            icon(self, "user", sx + POS_COL_W + 8, sy + math.floor((sh - ICON) / 2), ICON, "dim")
            msg = D.truncate(msg, sw - POS_COL_W - 8 - ICON - 6 - 8, "body")
            D.text(self, msg, sx + POS_COL_W + 8 + ICON + 6,
                sy + math.floor((sh - T.fontH.body) / 2), "dim", "body")
        end
    end

    -- Footer metadata, left of the refresh button. The age is shown because tab
    -- switching reuses the bundle instead of refetching, so the player can see
    -- how old what they are looking at is.
    if self.totalPlayers and self.totalPlayers > 0 then
        local shown = math.min(#self.rows, RankingZ.MAX_ROWS or 50)
        local footerText = RankingZ.txt("UI_RankingZ_Footer", "Mostrando") .. " " ..
            tostring(shown) .. "/" .. tostring(self.totalPlayers)
        if self.fetchedAt then
            local age = math.floor((nowMs() - self.fetchedAt) / 1000)
            footerText = footerText .. "  -  " ..
                RankingZ.txt("UI_RankingZ_Age", "ha") .. " " .. tostring(age) .. "s"
        end
        -- Clipped to the space the footer buttons leave, so a big player count
        -- (or a wide UI scale) runs out of room instead of running under them.
        local fIcon = 16
        icon(self, "users", PAD, self.footerY + math.floor((BTN_H - fIcon) / 2), fIcon, "dim")
        footerText = D.truncate(footerText, (self.footerTextW or (self.width - PAD * 2)) - fIcon - 6, "meta")
        D.text(self, footerText, PAD + fIcon + 6,
            self.footerY + math.floor((BTN_H - T.fontH.meta) / 2), "dim", "meta")
    end

    RZUI.Window.render(self)
end

function RankingZ_Window:close()
    ISCollapsableWindow.close(self)
    lastWindowX, lastWindowY = self:getX(), self:getY()
end

-- ============================================================
-- Public entry points
-- ============================================================

function RankingZ_Window.open()
    local instance = RankingZ_Window.instance
    if not instance or not instance.javaObject then
        local x = lastWindowX or math.floor((getCore():getScreenWidth() - WIN_W) / 2)
        local y = lastWindowY or math.floor((getCore():getScreenHeight() - WIN_H) / 2)
        instance = RankingZ_Window:new(x, y)
        instance:initialise()
        instance:addToUIManager()
        RankingZ_Window.instance = instance
    end
    instance:setVisible(true)
    instance:bringToTop()
    -- Only fetches when what is held is stale. Nothing else in this window ever
    -- asks the server on its own: an open window sits idle and silent, and data
    -- moves only on an opening or on the refresh button.
    instance:requestIfStale()
end

function RankingZ_Window.toggle()
    local instance = RankingZ_Window.instance
    if instance and instance.javaObject and instance:getIsVisible() then
        instance:close()
        return
    end
    RankingZ_Window.open()
end

function RankingZ_Window.onRankingData(args)
    local instance = RankingZ_Window.instance
    if not instance or not instance.javaObject then return end
    instance:onData(args or {})
end
