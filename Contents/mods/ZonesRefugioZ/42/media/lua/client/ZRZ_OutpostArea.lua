-- Zones Refugio Z: outpost areas on the ground.
--
-- Two small panels in the look of the game's own animal-zone tool:
--   * ZRZ.Area.view(key, title, layersFn, edit)  paints rects on the ground
--     (the outpost, where its people walk) with a legend, until closed; with
--     `edit` (admins) the sides of one layer's rects can be dragged on the
--     ground and the new size saved;
--   * ZRZ.Area.draw(opts)                  the player drags a rect on the
--     ground, checked live against the bounds (red when it leaves them),
--     and confirms it.
--
-- A layer: { rects = { {x1,y1,x2,y2,minZ,maxZ}, ... }, color = {r,g,b,a},
-- label = "..." }. Tiles are inclusive, like every Zones area.
-- Nothing here decides anything: the caller sends the rect to the server,
-- which checks it again.

if isServer() and not isClient() then return end

require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISModalDialog"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostAreaLoaded then return end
ZRZ._outpostAreaLoaded = true

ZRZ.Area = ZRZ.Area or {}
local A = ZRZ.Area

local FONT = UIFont.Small
local FONT_TITLE = UIFont.Medium
local HGT = getTextManager():getFontHeight(FONT)
local HGT_TITLE = getTextManager():getFontHeight(FONT_TITLE)
local PAD = 12
local GAP = 4
local BTN_H = 28
local SWATCH = 12
local WIDTH = 380
local LAYERS_MS = 1000
local GRAB = 0.8        -- tiles: how close to a side the mouse grabs it
local SAVED_MS = 5000   -- how long a saved size waits for the server's copy

A.COLOR = {
    outpost = { r = 0.95, g = 0.5, b = 0.1, a = 0.22 },
    keeper = { r = 0.3, g = 0.85, b = 0.35, a = 0.4 },
    merc = { r = 0.35, g = 0.6, b = 1.0, a = 0.4 },
    clerk = { r = 0.8, g = 0.4, b = 0.9, a = 0.4 },
    drawing = { r = 0.25, g = 0.35, b = 1.0, a = 0.5 },
    bad = { r = 0.95, g = 0.15, b = 0.15, a = 0.55 },
    edge = { r = 1.0, g = 0.95, b = 0.3, a = 0.85 },
}

local COL_TEXT = { r = 1, g = 1, b = 1 }
local COL_LABEL = { r = 0.7, g = 0.7, b = 0.7 }
local COL_BAD = { r = 0.95, g = 0.3, b = 0.3 }

-- ---------------------------------------------------------------- ground

local function playerZ(player)
    return math.floor(tonumber(player and player:getZ()) or 0)
end

-- One rect on the ground for this frame, on the player's floor when the
-- rect covers it, else on its lowest floor.
local function paint(playerNum, rect, z, c)
    if addAreaHighlightForPlayer == nil or rect == nil then return end
    local minZ = tonumber(rect.minZ) or z
    local maxZ = tonumber(rect.maxZ) or minZ
    if z < minZ or z > maxZ then z = minZ end
    addAreaHighlightForPlayer(playerNum, rect.x1, rect.y1, rect.x2 + 1, rect.y2 + 1, z, c.r, c.g, c.b, c.a)
end

local function paintLayers(player, layers)
    local playerNum = player:getPlayerNum()
    local z = playerZ(player)
    for _, layer in ipairs(layers or {}) do
        for _, rect in ipairs(layer.rects or {}) do paint(playerNum, rect, z, layer.color) end
    end
end

local function holds(outer, rect)
    return rect.x1 >= outer.x1 and rect.x2 <= outer.x2 and rect.y1 >= outer.y1 and rect.y2 <= outer.y2
end

-- The rect lies wholly inside one of these.
function A.fits(bounds, rect)
    for _, outer in ipairs(bounds or {}) do
        if holds(outer, rect) then return true end
    end
    return false
end

-- How far the player is from the nearest of these rects (0 inside).
function A.distanceTo(rects, x, y)
    local best = nil
    for _, rect in ipairs(rects or {}) do
        local dx = math.max(rect.x1 - x, 0, x - rect.x2 - 1)
        local dy = math.max(rect.y1 - y, 0, y - rect.y2 - 1)
        local d = math.sqrt(dx * dx + dy * dy)
        if best == nil or d < best then best = d end
    end
    return best
end

local function drawSwatch(panel, x, y, c)
    panel:drawRect(x, y + (HGT - SWATCH) / 2, SWATCH, SWATCH, 0.9, c.r, c.g, c.b)
    panel:drawRectBorder(x, y + (HGT - SWATCH) / 2, SWATCH, SWATCH, 1, 1, 1, 1)
end

local function newButton(panel, x, y, w, title, onClick)
    local b = ISButton:new(x, y, w, BTN_H, title, panel, onClick)
    b:initialise()
    b:instantiate()
    panel:addChild(b)
    return b
end

local function ask(text, onYes, onNo)
    local w, h = 380, 150
    local modal = ISModalDialog:new((getCore():getScreenWidth() - w) / 2, (getCore():getScreenHeight() - h) / 2,
        w, h, text, true, nil, function(_, button)
            if button and button.internal == "YES" then
                if onYes then onYes() end
            elseif onNo then
                onNo()
            end
        end)
    modal:initialise()
    modal:addToUIManager()
    modal:setAlwaysOnTop(true)
    modal.moveWithMouse = true
    return modal
end

-- ------------------------------------------------------------------ view

ZRZ_AreaView = ISPanel:derive("ZRZ_AreaView")

-- The mouse is over some window (vanilla ISBuildingObject does the same).
local function isMouseOverUI()
    local uis = UIManager.getUI()
    for i = 1, uis:size() do
        if uis:get(i - 1):isMouseOver() then return true end
    end
    return false
end

local function copyRect(rect)
    return { x1 = rect.x1, y1 = rect.y1, x2 = rect.x2, y2 = rect.y2, minZ = rect.minZ, maxZ = rect.maxZ }
end

local function sameRect(a, b)
    return a ~= nil and b ~= nil and a.x1 == b.x1 and a.y1 == b.y1 and a.x2 == b.x2 and a.y2 == b.y2
end

local function overlapsAny(rect, others)
    for _, o in ipairs(others or {}) do
        if rect.x1 <= o.x2 and o.x1 <= rect.x2 and rect.y1 <= o.y2 and o.y1 <= rect.y2
            and (rect.minZ or 0) <= (o.maxZ or 7) and (o.minZ or 0) <= (rect.maxZ or 7) then
            return true
        end
    end
    return false
end

-- edit (optional, admins only -- the server checks again):
--   layer          index of the layer whose rects can be resized
--   others()       rects the resized ones must not touch (other outposts)
--   onSave(rects)  every rect of that layer, same order, after a yes
function ZRZ_AreaView:new(key, title, layersFn, edit)
    local o = ISPanel:new((getCore():getScreenWidth() - WIDTH) / 2, 80, WIDTH, 100)
    setmetatable(o, self)
    self.__index = self
    o.key = key
    o.title = tostring(title or "")
    o.layersFn = layersFn
    o.layers = {}
    o.layersAt = -1e12
    o.edit = edit
    o.edits = {}        -- rect index -> the dragged rect, not saved yet
    o.others = {}
    o.hover = nil       -- { index, left, right, top, bottom }
    o.drag = nil
    o.waiting = false
    o.savedAt = nil
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.8 }
    o.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
    o.moveWithMouse = true
    return o
end

function ZRZ_AreaView:createChildren()
    local innerW = WIDTH - PAD * 2
    if self.edit then
        local half = math.floor((innerW - GAP) / 2)
        self.saveButton = newButton(self, PAD, 0, half, getText("UI_ZRZ_Area_Save"), ZRZ_AreaView.onSave)
        self.undoButton = newButton(self, PAD + half + GAP, 0, innerW - half - GAP, getText("UI_ZRZ_Area_Undo"),
            ZRZ_AreaView.onUndo)
    end
    self.closeButton = newButton(self, PAD, 0, innerW, getText("UI_ZRZ_Area_Close"), ZRZ_AreaView.onClose)
end

local function now()
    return getTimestampMs and getTimestampMs() or 0
end

-- The layers are asked for again every second: an area just redrawn, or
-- somebody hired, shows up without reopening the view.
function ZRZ_AreaView:currentLayers()
    local t = now()
    if t - self.layersAt >= LAYERS_MS and self.layersFn then
        self.layersAt = t
        local ok, layers = pcall(self.layersFn)
        self.layers = ok and type(layers) == "table" and layers or {}
        if self.edit then
            local okOthers, others = true, nil
            if self.edit.others then okOthers, others = pcall(self.edit.others) end
            self.others = okOthers and type(others) == "table" and others or {}
            self:settleEdits(t)
        end
    end
    return self.layers
end

-- ------------------------------------------------------------ resizing

-- The rects as the server has them.
function ZRZ_AreaView:baseRects()
    local layer = self.layers[self.edit and self.edit.layer or 1]
    return layer and layer.rects or {}
end

-- The rects as they look now: the server's, with the drags on top.
function ZRZ_AreaView:rectsNow()
    local rects = {}
    for index, rect in ipairs(self:baseRects()) do
        rects[index] = self.edits[index] or rect
    end
    return rects
end

function ZRZ_AreaView:dirty()
    local base = self:baseRects()
    for index, rect in pairs(self.edits) do
        if not sameRect(rect, base[index]) then return true end
    end
    return false
end

-- Drags the server now agrees with are dropped; after a save, whatever is
-- left goes once the server had its time (it said no, or never answered).
function ZRZ_AreaView:settleEdits(t)
    if self.drag then return end
    local base = self:baseRects()
    local done = {}
    for index, rect in pairs(self.edits) do
        if base[index] == nil or sameRect(base[index], rect) then done[#done + 1] = index end
    end
    for _, index in ipairs(done) do self.edits[index] = nil end
    if self.savedAt and t - self.savedAt >= SAVED_MS then
        self.edits = {}
        self.savedAt = nil
    end
end

-- The mouse on the ground, in tiles (not rounded), on the player's floor.
local function mouseWorld()
    local player = getPlayer()
    if player == nil or screenToIsoX == nil then return nil end
    local playerNum = player:getPlayerNum()
    local z = playerZ(player)
    local sx, sy = getMouseX(), getMouseY()
    return screenToIsoX(playerNum, sx, sy, z), screenToIsoY(playerNum, sx, sy, z)
end

-- The side (or corner) of a rect under the mouse. A rect's left side runs
-- along x1 and its right side along x2 + 1: tiles are inclusive.
function ZRZ_AreaView:sidesAt(mx, my)
    for index, r in ipairs(self:rectsNow()) do
        local alongY = my >= r.y1 - GRAB and my <= r.y2 + 1 + GRAB
        local alongX = mx >= r.x1 - GRAB and mx <= r.x2 + 1 + GRAB
        local dl, dr = math.abs(mx - r.x1), math.abs(mx - (r.x2 + 1))
        local dt, db = math.abs(my - r.y1), math.abs(my - (r.y2 + 1))
        local grab = { index = index }
        if alongY and math.min(dl, dr) <= GRAB then
            if dl <= dr then grab.left = true else grab.right = true end
        end
        if alongX and math.min(dt, db) <= GRAB then
            if dt <= db then grab.top = true else grab.bottom = true end
        end
        if grab.left or grab.right or grab.top or grab.bottom then return grab end
    end
    return nil
end

-- Move the grabbed side(s) to the grid line nearest the mouse; a rect never
-- gets thinner than one tile.
function ZRZ_AreaView:dragTo(mx, my)
    local d = self.drag
    local current = self:rectsNow()[d.index]
    if current == nil then
        self.drag = nil
        return
    end
    local r = copyRect(current)
    local gx, gy = math.floor(mx + 0.5), math.floor(my + 0.5)
    if d.left then r.x1 = math.min(gx, r.x2) end
    if d.right then r.x2 = math.max(gx - 1, r.x1) end
    if d.top then r.y1 = math.min(gy, r.y2) end
    if d.bottom then r.y2 = math.max(gy - 1, r.y1) end
    self.edits[d.index] = r
end

-- Every frame: follow the drag (the button can be let go over a window,
-- where no "outside" event arrives) and find the side under the mouse.
function ZRZ_AreaView:updateEdit()
    local mx, my = mouseWorld()
    if self.drag then
        if not isMouseButtonDown(0) then
            self.drag = nil
        elseif mx then
            self:dragTo(mx, my)
        end
    end
    self.hover = nil
    if self.drag == nil and not self.waiting and mx and not isMouseOverUI() then
        self.hover = self:sidesAt(mx, my)
    end
end

function ZRZ_AreaView:onMouseDownOutside(x, y)
    if not self.edit or self.waiting or isMouseOverUI() then return end
    local mx, my = mouseWorld()
    if mx == nil then return end
    self.drag = self:sidesAt(mx, my)
    -- Dragging again after a save: the new drag is what counts now.
    if self.drag then self.savedAt = nil end
end

function ZRZ_AreaView:onSave()
    if self.waiting or not self:dirty() then return end
    local rects = {}
    for index, r in ipairs(self:rectsNow()) do
        rects[index] = { x1 = r.x1, y1 = r.y1, x2 = r.x2, y2 = r.y2 }
    end
    self.waiting = true
    ask(getText("UI_ZRZ_Area_ConfirmResize"), function()
        self.waiting = false
        if self.edit.onSave then self.edit.onSave(rects) end
        self.savedAt = now()
        self.layersAt = -1e12
    end, function()
        self.waiting = false
    end)
end

function ZRZ_AreaView:onUndo()
    if self.waiting then return end
    self.edits = {}
    self.savedAt = nil
    self.drag = nil
end

-- The grabbed side(s), one tile wide, just inside the rect.
local function sideStrips(r, grab)
    local strips = {}
    local function add(x1, y1, x2, y2)
        strips[#strips + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2, minZ = r.minZ, maxZ = r.maxZ }
    end
    if grab.left then add(r.x1, r.y1, r.x1, r.y2) end
    if grab.right then add(r.x2, r.y1, r.x2, r.y2) end
    if grab.top then add(r.x1, r.y1, r.x2, r.y1) end
    if grab.bottom then add(r.x1, r.y2, r.x2, r.y2) end
    return strips
end

-- ------------------------------------------------------------ drawing

function ZRZ_AreaView:prerender()
    local layers = self:currentLayers()
    local rects, dirty, overlap = nil, false, false
    if self.edit then
        self:updateEdit()
        rects = self:rectsNow()
        dirty = self:dirty()
        for _, r in ipairs(rects) do
            if overlapsAny(r, self.others) then overlap = true end
        end
    end

    local labelled = 0
    for _, layer in ipairs(layers) do
        if layer.label and layer.rects and #layer.rects > 0 then labelled = labelled + 1 end
    end
    local editLines = self.edit and 2 or 0
    local buttonsH = self.edit and (BTN_H * 2 + GAP) or BTN_H
    local height = PAD + HGT_TITLE + GAP + (labelled + editLines) * (HGT + GAP) + PAD + buttonsH + PAD
    if self.height ~= height then
        self:setHeight(height)
        self.closeButton:setY(height - PAD - BTN_H)
        if self.saveButton then
            self.saveButton:setY(height - PAD - BTN_H * 2 - GAP)
            self.undoButton:setY(height - PAD - BTN_H * 2 - GAP)
        end
    end
    if self.saveButton then
        self.saveButton:setEnable(dirty and not overlap and not self.waiting and self.savedAt == nil)
        self.undoButton:setEnable(dirty and not self.waiting)
    end
    ISPanel.prerender(self)

    local y = PAD
    self:drawTextCentre(self.title, self.width / 2, y, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, 1, FONT_TITLE)
    y = y + HGT_TITLE + GAP
    for _, layer in ipairs(layers) do
        if layer.label and layer.rects and #layer.rects > 0 then
            drawSwatch(self, PAD, y, layer.color)
            self:drawText(layer.label, PAD + SWATCH + 8, y, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
            y = y + HGT + GAP
        end
    end

    if self.edit then
        self:drawText(getText("UI_ZRZ_Area_ResizeHint"), PAD, y, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
        y = y + HGT + GAP
        local grab = self.drag or self.hover
        local focus = rects[grab and grab.index or 1]
        local text, col = "", COL_TEXT
        if overlap then
            text, col = getText("UI_ZRZ_Area_Overlap"), COL_BAD
        elseif self.savedAt then
            text = getText("UI_ZRZ_Area_Saving")
        elseif focus then
            text = getText("UI_ZRZ_Area_Size", tostring(focus.x2 - focus.x1 + 1), tostring(focus.y2 - focus.y1 + 1))
        end
        self:drawText(text, PAD, y, col.r, col.g, col.b, 1, FONT)
    end

    local player = getPlayer()
    if player == nil then return end
    paintLayers(player, layers)
    if self.edit == nil then return end

    -- The new size over the old one, red while it runs into another outpost.
    if dirty then
        local changed = {}
        local base = self:baseRects()
        for index, r in ipairs(rects) do
            if not sameRect(r, base[index]) then changed[#changed + 1] = r end
        end
        paintLayers(player, { { rects = changed, color = overlap and A.COLOR.bad or A.COLOR.drawing } })
    end
    local grab = self.drag or self.hover
    if grab and rects[grab.index] then
        paintLayers(player, { { rects = sideStrips(rects[grab.index], grab), color = A.COLOR.edge } })
    end
end

function ZRZ_AreaView:onClose()
    A.hideView()
end

function A.view(key, title, layersFn, edit)
    A.hideView()
    local panel = ZRZ_AreaView:new(key, title, layersFn, edit)
    panel:initialise()
    panel:instantiate()
    panel:addToUIManager()
    A.viewing = panel
    return panel
end

function A.hideView()
    if A.viewing then
        A.viewing:setVisible(false)
        A.viewing:removeFromUIManager()
        A.viewing = nil
    end
end

function A.isViewing(key)
    return A.viewing ~= nil and A.viewing.key == key
end

-- ------------------------------------------------------------------ draw

ZRZ_AreaDraw = ISPanel:derive("ZRZ_AreaDraw")

-- opts:
--   title        panel heading
--   bounds       rects the drawn area has to fit in (painted orange)
--   current      rects in use now (painted green), optional
--   confirmText  the question before onDone
--   onDone(rect) the confirmed rect { x1, y1, x2, y2 } (tiles inclusive)
--   wholeText    with onWhole: a "whole outpost" button, and its question
--   onWhole()
--   onClose()    always, however the panel went away
function ZRZ_AreaDraw:new(opts)
    local height = PAD + HGT_TITLE + GAP + (HGT + GAP) * 3 + PAD + BTN_H + PAD
    local o = ISPanel:new((getCore():getScreenWidth() - WIDTH) / 2, 80, WIDTH, height)
    setmetatable(o, self)
    self.__index = self
    o.opts = opts or {}
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.8 }
    o.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
    o.moveWithMouse = true
    o.player = getPlayer()
    o.startX, o.startY, o.endX, o.endY = nil, nil, nil, nil
    o.dragging = false
    o.waiting = false
    return o
end

function ZRZ_AreaDraw:createChildren()
    local y = self.height - PAD - BTN_H
    local innerW = WIDTH - PAD * 2
    if self.opts.onWhole then
        local half = math.floor((innerW - GAP) / 2)
        self.wholeButton = newButton(self, PAD, y, half, getText("UI_ZRZ_Area_Whole"), ZRZ_AreaDraw.onWhole)
        self.cancelButton = newButton(self, PAD + half + GAP, y, innerW - half - GAP, getText("UI_Cancel"),
            ZRZ_AreaDraw.onCancel)
    else
        self.cancelButton = newButton(self, PAD, y, innerW, getText("UI_Cancel"), ZRZ_AreaDraw.onCancel)
    end
end

-- The tile under the mouse, on the player's floor.
function ZRZ_AreaDraw:tileAtMouse()
    if self.player == nil or screenToIsoX == nil then return nil end
    local playerNum = self.player:getPlayerNum()
    local z = playerZ(self.player)
    local sx, sy = getMouseX(), getMouseY()
    return math.floor(screenToIsoX(playerNum, sx, sy, z)), math.floor(screenToIsoY(playerNum, sx, sy, z)), z
end

function ZRZ_AreaDraw:rect()
    if self.startX == nil then return nil end
    return {
        x1 = math.min(self.startX, self.endX), y1 = math.min(self.startY, self.endY),
        x2 = math.max(self.startX, self.endX), y2 = math.max(self.startY, self.endY),
    }
end

function ZRZ_AreaDraw:onMouseDownOutside(x, y)
    if self.waiting or self.dragging then return end
    local tx, ty = self:tileAtMouse()
    if tx == nil then return end
    self.startX, self.startY, self.endX, self.endY = tx, ty, tx, ty
    self.dragging = true
end

function ZRZ_AreaDraw:onMouseMoveOutside(dx, dy)
    if not self.dragging then return end
    local tx, ty = self:tileAtMouse()
    if tx then self.endX, self.endY = tx, ty end
end

function ZRZ_AreaDraw:onMouseUpOutside(x, y)
    if not self.dragging then return end
    self.dragging = false
    local rect = self:rect()
    if rect == nil or not A.fits(self.opts.bounds, rect) then
        -- Left on screen in red, with the reason, until the next drag.
        return
    end
    self.waiting = true
    ask(self.opts.confirmText or getText("UI_ZRZ_Area_Confirm", ""), function()
        if self.opts.onDone then self.opts.onDone(rect) end
        self:close()
    end, function()
        self.waiting = false
        self.startX = nil
    end)
end

function ZRZ_AreaDraw:prerender()
    ISPanel.prerender(self)
    local y = PAD
    self:drawTextCentre(tostring(self.opts.title or ""), self.width / 2, y, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, 1,
        FONT_TITLE)
    y = y + HGT_TITLE + GAP
    self:drawText(getText("UI_ZRZ_Area_HowTo"), PAD, y, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
    y = y + HGT + GAP
    if self.opts.current and #self.opts.current > 0 then
        drawSwatch(self, PAD, y, A.COLOR.keeper)
        self:drawText(getText("UI_ZRZ_Area_Current"), PAD + SWATCH + 8, y, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1,
            FONT)
    end
    y = y + HGT + GAP

    local player = self.player
    if player == nil then return end
    local rect = self:rect()
    local layers = {
        { rects = self.opts.bounds, color = A.COLOR.outpost },
        { rects = self.opts.current, color = A.COLOR.keeper },
    }
    if rect then
        local ok = A.fits(self.opts.bounds, rect)
        local text = getText("UI_ZRZ_Area_Size", tostring(rect.x2 - rect.x1 + 1), tostring(rect.y2 - rect.y1 + 1))
        local col = COL_TEXT
        if not ok then text, col = getText("UI_ZRZ_Area_Outside"), COL_BAD end
        self:drawText(text, PAD, y, col.r, col.g, col.b, 1, FONT)
        local z = playerZ(player)
        layers[#layers + 1] = {
            rects = { { x1 = rect.x1, y1 = rect.y1, x2 = rect.x2, y2 = rect.y2, minZ = z, maxZ = z } },
            color = ok and A.COLOR.drawing or A.COLOR.bad,
        }
    end
    paintLayers(player, layers)

    -- The tile under the mouse, solid, so the player sees where a drag starts.
    if not self.waiting and self:isMouseOver() == false then
        local tx, ty, tz = self:tileAtMouse()
        if tx and addAreaHighlightForPlayer then
            local c = A.COLOR.drawing
            addAreaHighlightForPlayer(player:getPlayerNum(), tx, ty, tx + 1, ty + 1, tz, c.r, c.g, c.b, 1)
        end
    end
end

function ZRZ_AreaDraw:onWhole()
    if self.waiting then return end
    self.waiting = true
    ask(self.opts.wholeText or getText("UI_ZRZ_Area_Whole"), function()
        if self.opts.onWhole then self.opts.onWhole() end
        self:close()
    end, function()
        self.waiting = false
    end)
end

function ZRZ_AreaDraw:onCancel()
    if self.waiting then return end
    self:close()
end

function ZRZ_AreaDraw:close()
    ISWorldObjectContextMenu.disableWorldMenu = false
    self:setVisible(false)
    self:removeFromUIManager()
    if A.drawing == self then A.drawing = nil end
    if self.opts.onClose then pcall(self.opts.onClose) end
end

function A.draw(opts)
    if A.drawing then A.drawing:close() end
    local panel = ZRZ_AreaDraw:new(opts)
    panel:initialise()
    panel:instantiate()
    panel:addToUIManager()
    -- No right-click world menu while the ground is being drawn on.
    ISWorldObjectContextMenu.disableWorldMenu = true
    A.drawing = panel
    return panel
end
