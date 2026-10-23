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
-- Look: opaque NeatUI grey. Every surface is one of NeatUI's panel/button
-- textures drawn as a real nine-patch (see drawNine below), tinted to the grey
-- ramp in COL - the art ships near-white precisely so it can be tinted.
-- ============================================================

require "ISUI/ISCollapsableWindow"
require "ISUI/ISPanel"
require "ISUI/ISButton"

RankingZ = RankingZ or {}

-- Soft dependency on NeatUI - see the note in RankingZ_UI_Button.lua for why it
-- is not a mod.info `require=` and why activation is checked before requiring.
if RankingZ.isModActive(RankingZ.NEATUI_ID or "NeatUI_Framework") ~= false then
    pcall(require, "neatui_framework/neattool/neattool_truncatetext")
    pcall(require, "neatui_framework/scrollview/nivirtualscrollview")
end

if not NeatTool or not NeatTool.truncateText or not NIVirtualScrollView then
    print("[RankingZ] NeatUI_Framework nao esta ativo: janela do ranking desativada.")
    return
end

-- ------------------------------------------------------------
-- Layout constants - change here and only here
-- ------------------------------------------------------------
local PAD = 12
local TAB_H = 24
local TAB_GAP = 4
local BTN_H = 28
-- 430: room for six tabs (the NPCZ "NPCs" one included) without cutting
-- "Missoes" short; at 380 each of six got ~56 px.
local WIN_W = 430
local WIN_H = 440
local LIST_PADDING = 3
local POS_COL_W = 30
local HELP_BTN_W = 20
local BTN_GAP = 6        -- between the footer buttons
local FRAME = 4          -- inset of the list panel around the scroll view

-- Vanilla gear glyph, tinted to the mod palette at draw time. Reusing an engine
-- texture rather than shipping one keeps the mod's own media folder down to the
-- two images that actually carry the Refugio Z identity.
local ADMIN_ICON_PATH = "media/ui/inventoryPanes/Button_Gear.png"

local FONT_BODY = UIFont.Small
local FONT_META = UIFont.NewSmall

local FONT_HGT_BODY = getTextManager():getFontHeight(FONT_BODY)
local FONT_HGT_META = getTextManager():getFontHeight(FONT_META)

-- Grey ramp. These multiply near-white source art, so the number IS the final
-- brightness. Everything is drawn at alpha 1: the window must be opaque.
local COL = {
    window   = { r = 0.17, g = 0.17, b = 0.19 },
    title    = { r = 0.27, g = 0.27, b = 0.30 },
    inner    = { r = 0.11, g = 0.11, b = 0.13 },
    btn      = { r = 0.30, g = 0.30, b = 0.33 },
    btnHover = { r = 0.44, g = 0.44, b = 0.48 },
    btnDown  = { r = 0.20, g = 0.20, b = 0.22 },
    btnOff   = { r = 0.22, g = 0.22, b = 0.24 },
    border   = { r = 0.38, g = 0.38, b = 0.42 },
    -- Refugio Z brand red, taken from RefugioZChat's own theme table. Two
    -- shades: the darker one is a FILL (white text sits on it - active tab,
    -- own-row band), the lighter one is for text/borders that sit directly on
    -- the dark window background (value numbers, active-tab border, hover
    -- edges) - the dark shade would lose contrast used that way.
    accent   = { r = 0.74, g = 0.13, b = 0.13 },
    accentLit = { r = 0.82, g = 0.20, b = 0.18 },
}

local TXT = {
    main  = { r = 1.00, g = 1.00, b = 1.00 },
    label = { r = 0.72, g = 0.72, b = 0.75 },
    dim   = { r = 0.50, g = 0.50, b = 0.54 },
    off   = { r = 0.42, g = 0.42, b = 0.45 },
}

-- One height for every tab: the "Top" rating is a single value like the others.
local ROW_H = FONT_HGT_BODY + 10

-- ------------------------------------------------------------
-- Nine-patch from a SINGLE NeatUI texture
--
-- NeatUI ships its panel art as one file per surface, not as pre-sliced corner
-- textures, so NeatTool.NinePatch (which wants nine Texture2D) cannot be used
-- directly. drawSubTexture lets us sample the nine regions out of the one
-- texture instead, which keeps corners crisp at any size and avoids copying the
-- framework's art into this mod.
--
-- The DefaultPanel art carries a 1px pure-green Android-style guide frame; the
-- stretchable band measures 12..180 on every 193px source, so usable art starts
-- 1px in and the corners are 11px. The Button art has no guide frame, so it is
-- sampled whole with a corner chosen to match its rounded radius.
-- ------------------------------------------------------------
local NEAT = "media/ui/NeatUI/"
local SLICES = {
    window = { path = NEAT .. "DefaultPanel/MainPanelBG_RoundTop.png", pad = 1, corner = 11 },
    title  = { path = NEAT .. "DefaultPanel/MainTitle_BG.png",         pad = 1, corner = 11 },
    inner  = { path = NEAT .. "DefaultPanel/InnerPanel_BG.png",        pad = 1, corner = 11 },
    btnBg  = { path = NEAT .. "Button/Background.png",                 pad = 0, corner = 16 },
    btnBd  = { path = NEAT .. "Button/Boarder.png",                    pad = 0, corner = 16 },
}

-- Radius the button/tab corners are DRAWN at, independent of how much of the
-- source arc is sampled. The Button art is a square button with a wide rounded
-- corner; sampled and drawn 1:1 on a 24px-tall tab the radius exceeds half the
-- height and the tab renders as a lozenge. Sampling the whole arc but painting
-- it into a smaller box keeps a real rounded rectangle at any element size.
local BTN_CORNER = 6

-- Same idea, for the title bar specifically. MainTitle_BG.png's top-left/
-- top-right corners have a genuine antialiased round-corner cutout (alpha
-- ramps 0->255 over ~11px, confirmed by sampling the PNG directly) - the
-- bottom corners don't, the art is a flat rectangle there since a title bar
-- sits flush on the panel below and never needs bottom rounding. Sampled at
-- native size (11px) into a title bar that is only ~18-20px tall, that
-- half-transparent top fringe eats close to half the bar's total height,
-- which is what read as "the title bar looks darker than the rest of the
-- window" - the panel behind was bleeding through the corner's own
-- transparency, and a short bar has much less opaque area to dilute it into
-- than the full window or list panel do. Painting the same sample into a
-- smaller destination corner fixes it the same way BTN_CORNER does.
local TITLE_CORNER = 6

-- Textures are resolved lazily and cached: a UI tree can be built before the
-- texture manager is ready, so a transient nil must not become permanent.
local function slice(id)
    local s = SLICES[id]
    if not s then return nil end
    if s.tex == nil or s.tex == false then
        s.tex = getTexture(s.path) or false
    end
    if not s.tex then return nil end
    return s
end

-- ------------------------------------------------------------
-- Server logo watermark
--
-- Faint background mark, not a UI element: drawn once behind the tab bar/list
-- so it never competes with text or rows for attention.
-- ------------------------------------------------------------
local WATERMARK_PATH = "media/ui/RankingZ/ServerHand.png"
local WATERMARK_ALPHA = 0.16

local watermarkTex = nil
local function ensureWatermark()
    if watermarkTex == nil then watermarkTex = getTexture(WATERMARK_PATH) or false end
    if not watermarkTex then return nil end
    return watermarkTex
end

-- `destCorner` (optional) is the radius the corners are painted at; the source
-- arc sampled is always the full one declared in SLICES. Leave it nil to draw
-- the art at its native radius, which is what the big panels want.
local function drawNine(panel, id, x, y, w, h, a, col, destCorner)
    local s = slice(id)
    if not s then return false end

    local tex = s.tex
    local pad = s.pad
    local sw = tex:getWidth() - pad * 2
    local sh = tex:getHeight() - pad * 2
    if sw <= 0 or sh <= 0 then return false end

    x, y, w, h = math.floor(x), math.floor(y), math.floor(w), math.floor(h)
    if w <= 0 or h <= 0 then return false end

    local r, g, b = col.r, col.g, col.b

    local c = math.min(s.corner, math.floor(sw / 2), math.floor(sh / 2))
    -- Clamped to half the box so a small element degrades to a plain stretch
    -- instead of drawing slices that overlap each other.
    local dc = math.min(destCorner or c, math.floor(w / 2), math.floor(h / 2))
    if c < 1 or dc < 1 then
        panel:drawSubTexture(tex, pad, pad, sw, sh, x, y, w, h, a, r, g, b)
        return true
    end

    local smw, smh = sw - c * 2, sh - c * 2
    local dmw, dmh = w - dc * 2, h - dc * 2
    local sx, sy = pad, pad
    local sxr, syb = pad + sw - c, pad + sh - c
    local xr, yb = x + w - dc, y + h - dc

    panel:drawSubTexture(tex, sx,  sy,  c, c, x,  y,  dc, dc, a, r, g, b)
    panel:drawSubTexture(tex, sxr, sy,  c, c, xr, y,  dc, dc, a, r, g, b)
    panel:drawSubTexture(tex, sx,  syb, c, c, x,  yb, dc, dc, a, r, g, b)
    panel:drawSubTexture(tex, sxr, syb, c, c, xr, yb, dc, dc, a, r, g, b)

    if dmw > 0 then
        panel:drawSubTexture(tex, sx + c, sy,  smw, c, x + dc, y,  dmw, dc, a, r, g, b)
        panel:drawSubTexture(tex, sx + c, syb, smw, c, x + dc, yb, dmw, dc, a, r, g, b)
    end
    if dmh > 0 then
        panel:drawSubTexture(tex, sx,  sy + c, c, smh, x,  y + dc, dc, dmh, a, r, g, b)
        panel:drawSubTexture(tex, sxr, sy + c, c, smh, xr, y + dc, dc, dmh, a, r, g, b)
    end
    if dmw > 0 and dmh > 0 then
        panel:drawSubTexture(tex, sx + c, sy + c, smw, smh, x + dc, y + dc, dmw, dmh, a, r, g, b)
    end
    return true
end

-- One shared look for every clickable surface in the window: filled body plus
-- the framework's rounded border. Keeping it in one place is what stops the
-- buttons, tabs and help hotspot from drifting apart visually.
local function drawNeatButton(panel, x, y, w, h, fill, borderCol, fillAlpha)
    if not drawNine(panel, "btnBg", x, y, w, h, fillAlpha or 1, fill, BTN_CORNER) then
        panel:drawRect(x, y, w, h, fillAlpha or 1, fill.r, fill.g, fill.b)
        panel:drawRectBorder(x, y, w, h, 1, borderCol.r, borderCol.g, borderCol.b)
        return
    end
    drawNine(panel, "btnBd", x, y, w, h, 1, borderCol, BTN_CORNER)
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
-- Text button (footer action)
-- ============================================================

RankingZ_TextButton = ISButton:derive("RankingZ_TextButton")

function RankingZ_TextButton:new(x, y, w, h, text, target, onclick)
    local o = ISButton:new(x, y, w, h, text, target, onclick)
    setmetatable(o, self)
    self.__index = self
    o:setDisplayBackground(false)
    return o
end

function RankingZ_TextButton:render()
    local fill = COL.btn
    local border = COL.border
    local textColor = TXT.main

    if not self.enable then
        fill, border, textColor = COL.btnOff, COL.btnOff, TXT.off
    elseif self.pressed then
        fill = COL.btnDown
    elseif self:isMouseOver() then
        fill, border = COL.btnHover, COL.accentLit
    end

    drawNeatButton(self, 0, 0, self.width, self.height, fill, border)
    self:drawTextCentre(self.title or "", self.width / 2,
        math.floor((self.height - FONT_HGT_BODY) / 2),
        textColor.r, textColor.g, textColor.b, 1, FONT_BODY)
    self:updateTooltip()
end

-- ============================================================
-- Help hotspot ("?") - carries the active tab's explanation
-- ============================================================

RankingZ_HelpButton = ISButton:derive("RankingZ_HelpButton")

function RankingZ_HelpButton:new(x, y, size)
    local o = ISButton:new(x, y, size, size, "", nil, nil)
    setmetatable(o, self)
    self.__index = self
    o:setDisplayBackground(false)
    return o
end

function RankingZ_HelpButton:render()
    local hovered = self:isMouseOver()
    local fill = hovered and COL.btnHover or COL.btn
    local border = hovered and COL.accentLit or COL.border
    local textColor = hovered and TXT.main or TXT.label

    drawNeatButton(self, 0, 0, self.width, self.height, fill, border)
    self:drawTextCentre("?", self.width / 2,
        math.floor((self.height - FONT_HGT_META) / 2),
        textColor.r, textColor.g, textColor.b, 1, FONT_META)
    self:updateTooltip()
end

-- ============================================================
-- Icon button
-- ============================================================

-- Square icon button, wearing the same skin as RankingZ_HelpButton but drawing
-- a texture instead of a glyph. The footer already spends its left half on the
-- "Mostrando x/y - ha Ns" line, so the admin entry point has to be an icon
-- sitting beside "Atualizar" - a second full-width labelled button there would
-- land straight on top of that text.
RankingZ_IconButton = ISButton:derive("RankingZ_IconButton")

function RankingZ_IconButton:new(x, y, size, texturePath, target, onclick)
    local o = ISButton:new(x, y, size, size, "", target, onclick)
    setmetatable(o, self)
    self.__index = self
    o:setDisplayBackground(false)
    o.texturePath = texturePath
    return o
end

function RankingZ_IconButton:render()
    local hovered = self:isMouseOver()
    local fill = hovered and COL.btnHover or COL.btn
    local border = hovered and COL.accentLit or COL.border
    local tint = hovered and TXT.main or TXT.label

    drawNeatButton(self, 0, 0, self.width, self.height, fill, border)

    -- Resolved once and cached as false on failure, so a missing texture costs
    -- one lookup instead of one per frame.
    if self.texture == nil then self.texture = getTexture(self.texturePath) or false end
    if self.texture then
        local inset = math.max(4, math.floor(self.width * 0.22))
        local size = self.width - inset * 2
        self:drawTextureScaled(self.texture, inset, inset, size, size, 1, tint.r, tint.g, tint.b)
    else
        -- Never leave a blank square: without the icon the button still has to
        -- read as something clickable.
        self:drawTextCentre("*", self.width / 2,
            math.floor((self.height - FONT_HGT_META) / 2),
            tint.r, tint.g, tint.b, 1, FONT_META)
    end

    self:updateTooltip()
end

-- ============================================================
-- Tab bar
-- ============================================================

RankingZ_TabBar = ISPanel:derive("RankingZ_TabBar")

function RankingZ_TabBar:new(x, y, w, h, onSelect)
    local o = ISPanel:new(x, y, w, h)
    setmetatable(o, self)
    self.__index = self
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.tabs = {}
    o.selectedId = nil
    o.onSelect = onSelect
    return o
end

function RankingZ_TabBar:setTabs(categoryIds, selectedId)
    self.tabs = {}
    self.selectedId = selectedId
    local count = #categoryIds
    if count == 0 then return end

    -- Tabs are separated by TAB_GAP so each reads as its own pill; drawn
    -- edge-to-edge the rounded borders collide and look like artefacts.
    local available = self.width - TAB_GAP * (count - 1)
    local tabWidth = math.floor(available / count)
    local x = 0
    for index, id in ipairs(categoryIds) do
        -- Last tab absorbs the rounding remainder so the row ends flush.
        local width = (index == count) and (self.width - x) or tabWidth
        table.insert(self.tabs, {
            id = id,
            x = x,
            width = width,
            label = categoryLabel(RankingZ.getCategoryById(id)),
        })
        x = x + width + TAB_GAP
    end
end

function RankingZ_TabBar:render()
    local mouseX = self:getMouseX()
    local inside = self:isMouseOver()

    for _, tab in ipairs(self.tabs) do
        local active = (tab.id == self.selectedId)
        local hovered = inside and mouseX >= tab.x and mouseX < (tab.x + tab.width)

        local fill, border, textColor
        if active then
            fill, border, textColor = COL.accent, COL.accentLit, TXT.main
        elseif hovered then
            fill, border, textColor = COL.btnHover, COL.accentLit, TXT.main
        else
            fill, border, textColor = COL.btn, COL.border, TXT.label
        end

        drawNeatButton(self, tab.x, 0, tab.width, self.height, fill, border)

        local label = NeatTool.truncateText(tab.label, tab.width - 10, FONT_BODY, "...")
        self:drawTextCentre(label, tab.x + tab.width / 2,
            math.floor((self.height - FONT_HGT_BODY) / 2),
            textColor.r, textColor.g, textColor.b, 1, FONT_BODY)
    end
end

function RankingZ_TabBar:onMouseDown(x, y)
    for _, tab in ipairs(self.tabs) do
        if x >= tab.x and x < (tab.x + tab.width) then
            if tab.id ~= self.selectedId and self.onSelect then self.onSelect(tab.id) end
            return true
        end
    end
    return false
end

-- ============================================================
-- Leaderboard row
-- ============================================================

-- Draws one leaderboard line. Shared by the scrolling rows and by the pinned
-- "your position" strip, so the two can never drift apart visually.
local function drawRowContent(panel, data, x, y, w, h, scope)
    if not data then return end

    local pos = tonumber(data.pos) or 0
    local category = scope and RankingZ.getCategoryById(scope) or nil

    -- Every tab shows exactly one value per player, the "Top" rating included,
    -- so a row is always a single line.
    local rightText = RankingZ.formatValue(category and category.kind or "int", data.value)
    local topY = y + math.floor((h - FONT_HGT_BODY) / 2)

    -- Medal tint for the podium, plain grey below it.
    local posColor = TXT.dim
    if pos == 1 then posColor = { r = 1.00, g = 0.84, b = 0.30 }
    elseif pos == 2 then posColor = { r = 0.82, g = 0.82, b = 0.86 }
    elseif pos == 3 then posColor = { r = 0.80, g = 0.55, b = 0.32 } end

    panel:drawTextRight(tostring(pos), x + POS_COL_W, topY,
        posColor.r, posColor.g, posColor.b, 1, FONT_META)

    -- The value is measured first so the name can claim exactly the leftover
    -- width instead of overlapping it.
    local rightWidth = getTextManager():MeasureStringX(FONT_BODY, rightText)
    local nameX = x + POS_COL_W + 8
    local nameMaxWidth = (x + w) - nameX - rightWidth - 14
    local name = NeatTool.truncateText(tostring(data.name or "?"), nameMaxWidth, FONT_BODY, "...")
    panel:drawText(name, nameX, topY, TXT.main.r, TXT.main.g, TXT.main.b, 1, FONT_BODY)

    -- Every row's value is red now, not just the viewer's own - the accent
    -- color reads as "this is the number that matters" for a scoreboard, and
    -- the player's own row already stands out separately via the band tint
    -- and left edge bar drawn in RankingZ_Row:render() below.
    panel:drawTextRight(rightText, x + w - 8, topY,
        COL.accentLit.r, COL.accentLit.g, COL.accentLit.b, 1, FONT_BODY)
end

RankingZ_Row = ISPanel:derive("RankingZ_Row")

function RankingZ_Row:new(x, y, w, h, owner)
    local o = ISPanel:new(x, y, w, h)
    setmetatable(o, self)
    self.__index = self
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.owner = owner
    o.data = nil
    return o
end

function RankingZ_Row:render()
    local data = self.data
    if not data then return end

    local pos = tonumber(data.pos) or 0

    -- Zebra striping keeps long lists readable without drawing a line per row.
    if pos % 2 == 0 then
        self:drawRect(0, 0, self.width, self.height, 0.05, 1, 1, 1)
    end

    if data.me then
        -- A tinted band plus an accent edge, rather than a solid orange fill:
        -- the player's own row has to stand out without shouting over the list.
        self:drawRect(0, 0, self.width, self.height, 0.14, COL.accentLit.r, COL.accentLit.g, COL.accentLit.b)
        self:drawRect(0, 0, 3, self.height, 1, COL.accentLit.r, COL.accentLit.g, COL.accentLit.b)
    end

    drawRowContent(self, data, 0, 0, self.width, self.height,
        self.owner and self.owner.scope or nil)
end

-- ============================================================
-- Window
-- ============================================================

RankingZ_Window = ISCollapsableWindow:derive("RankingZ_Window")
RankingZ_Window.instance = nil

local lastWindowX, lastWindowY = nil, nil

function RankingZ_Window:new(x, y)
    local o = ISCollapsableWindow:new(x, y, WIN_W, WIN_H)
    setmetatable(o, self)
    self.__index = self
    o.title = RankingZ.txt("UI_RankingZ_Window_Title", "Ranking Z")
    o.resizable = false
    -- The vanilla frame and body fill are switched off so the NeatUI nine-patch
    -- below is the only thing painting the window. drawFrame/background are
    -- purely drawing flags in ISCollapsableWindow - dragging and the title-bar
    -- buttons do not depend on them.
    o.drawFrame = false
    o.background = false
    o.scope = "geral"
    o.categories = {}
    o.rows = {}
    o.totalPlayers = 0
    o.lastRequestAt = 0
    o.waiting = true
    return o
end

function RankingZ_Window:createChildren()
    ISCollapsableWindow.createChildren(self)

    -- ISCollapsableWindow's title bar ships a "collapse" icon (its B42 art is a
    -- thumbtack, which reads as "pin" - it is not one). Clicking it does not
    -- minimize anything by itself: it just flips self.pin to false, which arms
    -- the vanilla auto-hide timer in onMouseMoveOutside() that shrinks the
    -- window to its title bar a moment after the mouse leaves it - the same
    -- behaviour loot containers and the crafting window use so they get out of
    -- the way while you work. A leaderboard has no such reason to disappear
    -- the instant the cursor drifts off it, so both the collapse and pin
    -- buttons are hidden here; self.pin stays at its default `true` forever,
    -- which is what keeps that auto-hide branch from ever running. Close (X)
    -- is untouched and remains the only way to dismiss the window.
    self.collapseButton:setVisible(false)
    self.pinButton:setVisible(false)

    local innerX = PAD
    local innerW = self.width - PAD * 2
    local tabsY = self:titleBarHeight() + PAD

    self.tabBar = RankingZ_TabBar:new(innerX, tabsY, innerW, TAB_H, function(id)
        self:selectScope(id)
    end)
    self.tabBar:initialise()
    self:addChild(self.tabBar)

    local headerY = tabsY + TAB_H + PAD
    self.headerY = headerY
    self.headerHeight = math.max(FONT_HGT_BODY, HELP_BTN_W)

    self.helpButton = RankingZ_HelpButton:new(innerX + innerW - HELP_BTN_W, headerY, HELP_BTN_W)
    self.helpButton:initialise()
    self:addChild(self.helpButton)

    local listY = headerY + self.headerHeight + 8
    local footerH = BTN_H + PAD * 2
    -- Space for the pinned "your position" strip, reserved on every tab so
    -- switching tabs never reflows the list.
    local selfH = ROW_H + 6
    local listH = self.height - listY - footerH - selfH

    -- Everything above the list is measured in font heights, which grow with the
    -- player's UI scale while WIN_H does not - so at a large scale the list is
    -- what absorbs the difference, down to nothing and then past it. Give it a
    -- floor and let the window grow instead of letting the rows vanish.
    local minListH = ROW_H * 5 + FRAME * 2
    if listH < minListH then
        self:setHeight(self.height + (minListH - listH))
        listH = minListH
    end

    self.listX, self.listY, self.listW, self.listH = innerX, listY, innerW, listH
    self.selfStripY, self.selfStripH = listY + listH + 6, ROW_H

    self.list = NIVirtualScrollView:new(innerX + FRAME, listY + FRAME,
        innerW - FRAME * 2, listH - FRAME * 2)
    self.list:initialise()
    -- addChild triggers instantiate/createChildren, which the pool setup below
    -- depends on, so it has to happen before setOnCreateItem.
    self:addChild(self.list)
    self.list:setConfig(ROW_H, LIST_PADDING)
    self.list:setOnCreateItem(function()
        return RankingZ_Row:new(0, 0, self.list.width - 10, ROW_H, self)
    end)
    self.list:setOnUpdateItem(function(item, data)
        item.data = data
    end)

    local refreshW = 92
    self.refreshW = refreshW
    self.footerY = self.selfStripY + self.selfStripH + PAD
    self.refreshButton = RankingZ_TextButton:new(
        innerX + innerW - refreshW, self.footerY, refreshW, BTN_H,
        RankingZ.txt("UI_RankingZ_Refresh", "Atualizar"), self, RankingZ_Window.onRefresh)
    self.refreshButton:initialise()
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
    self.adminButton = RankingZ_IconButton:new(
        innerX + innerW - refreshW - BTN_GAP - BTN_H, self.footerY, BTN_H,
        ADMIN_ICON_PATH, self, RankingZ_Window.onOpenAdmin)
    self.adminButton.tooltip = RankingZ.txt("UI_RankingZ_Admin_Button_Tooltip",
        "Painel de administracao do ranking")
    self.adminButton:initialise()
    self.adminButton:setVisible(false)
    self:addChild(self.adminButton)

    -- Where the footer text has to stop. Recomputed with the button's visibility
    -- in prerender, since a non-admin gets the whole width back.
    self.footerTextW = innerW - refreshW - BTN_GAP * 2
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
    if self.tabBar then self.tabBar.selectedId = scopeId end
    self:applyScopeData()
end

-- Binds the list to whichever tab is active, out of the bundle already held.
function RankingZ_Window:applyScopeData()
    local entry = self.bundle and self.bundle[self.scope] or nil
    self.rows = entry and entry.ranking or {}
    self.totalPlayers = entry and entry.total or 0
    self.selfRow = entry and entry.selfRow or nil

    self:updateHelpTooltip()
    -- forceRefresh: without it the view keeps the previously bound rows when the
    -- visible index range happens to be unchanged (same scroll, new tab).
    if self.list then self.list:setDataSource(self.rows, true) end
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

    if self.tabBar then self.tabBar:setTabs(self.categories, self.scope) end
    self:applyScopeData()
end

function RankingZ_Window:prerender()
    local th = self:titleBarHeight()

    -- Opaque NeatUI panel, painted before anything else.
    if not drawNine(self, "window", 0, 0, self.width, self.height, 1, COL.window) then
        self:drawRect(0, 0, self.width, self.height, 1, COL.window.r, COL.window.g, COL.window.b)
    end

    if not drawNine(self, "title", 0, 0, self.width, th, 1, COL.title, TITLE_CORNER) then
        self:drawRect(0, 0, self.width, th, 1, COL.title.r, COL.title.g, COL.title.b)
    end
    if self.title then
        self:drawTextCentre(self.title, self.width / 2, 1, 1, 1, 1, 1, self.titleBarFont)
    end

    -- Inset panel behind the list.
    if self.listY then
        if not drawNine(self, "inner", self.listX, self.listY, self.listW, self.listH, 1, COL.inner) then
            self:drawRect(self.listX, self.listY, self.listW, self.listH, 1,
                COL.inner.r, COL.inner.g, COL.inner.b)
        end

        -- Watermark, contained (aspect-preserved) and centred inside the list
        -- panel, drawn on top of its fill but before the rows. This is the
        -- one surface in the window that stays behind genuinely transparent
        -- content - RankingZ_Row never paints an opaque background, only a
        -- faint zebra tint - so it is the only place a background mark
        -- actually reads as being "behind the ranking" instead of getting
        -- fully hidden under an opaque panel.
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

    ISCollapsableWindow.prerender(self)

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
            local reserved = (self.refreshW or 92) + BTN_GAP * 2
                + (isStaff and (BTN_H + BTN_GAP) or 0)
            self.footerTextW = innerW - reserved
        end
    end
end

function RankingZ_Window:render()
    ISCollapsableWindow.render(self)

    local innerX = PAD
    local innerW = self.width - PAD * 2
    local category = RankingZ.getCategoryById(self.scope)

    -- Header: name of the active ranking, with the "?" hotspot on the right.
    local title = NeatTool.truncateText(categoryTitle(category), innerW - HELP_BTN_W - 10, FONT_BODY, "...")
    self:drawText(title, innerX, self.headerY + math.floor((self.headerHeight - FONT_HGT_BODY) / 2),
        TXT.main.r, TXT.main.g, TXT.main.b, 1, FONT_BODY)

    if #self.rows == 0 then
        local message = self.waiting
            and RankingZ.txt("UI_RankingZ_Loading", "Carregando ranking...")
            or RankingZ.txt("UI_RankingZ_Empty", "Nenhum jogador no ranking ainda.")
        self:drawTextCentre(message, self.width / 2,
            self.listY + math.floor(self.listH / 2) - 8,
            TXT.dim.r, TXT.dim.g, TXT.dim.b, 1, FONT_BODY)
    end

    -- Pinned "your position" strip. Always on screen, whatever the scroll is at,
    -- because the whole point is answering "where am I" for the players who are
    -- nowhere near the top - the ones who would otherwise have to scroll fifty
    -- rows to find themselves, or not appear at all.
    if self.selfStripY then
        local sx, sy = innerX, self.selfStripY
        local sw, sh = innerW, self.selfStripH

        drawNine(self, "inner", sx, sy, sw, sh, 1, COL.inner)
        self:drawRect(sx, sy, sw, sh, 0.16, COL.accentLit.r, COL.accentLit.g, COL.accentLit.b)
        self:drawRect(sx, sy, 3, sh, 1, COL.accentLit.r, COL.accentLit.g, COL.accentLit.b)

        if self.selfRow then
            drawRowContent(self, self.selfRow, sx, sy, sw, sh, self.scope)
        else
            local msg = RankingZ.txt("UI_RankingZ_NotRanked", "Voce ainda nao esta neste ranking.")
            self:drawText(msg, sx + POS_COL_W + 8,
                sy + math.floor((sh - FONT_HGT_BODY) / 2),
                TXT.dim.r, TXT.dim.g, TXT.dim.b, 1, FONT_BODY)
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
        footerText = NeatTool.truncateText(footerText, self.footerTextW or innerW, FONT_META, "...")
        self:drawText(footerText, innerX,
            self.footerY + math.floor((BTN_H - FONT_HGT_META) / 2),
            TXT.dim.r, TXT.dim.g, TXT.dim.b, 1, FONT_META)
    end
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
