-- ============================================================
-- FactionsZ_UI_Button.lua - Draggable HUD button that opens the factions window
-- Mod: Factions Z | Build 42
--
-- Same behaviour as the Ranking Z button (drag to move, click to open, position
-- remembered per character), drawn with the Refugio Z kit: neutral body,
-- full-colour shield texture, red outline on hover and unread mail badge.
-- ============================================================

require "ISUI/ISButton"

FactionsZ = FactionsZ or {}

-- RZ_UIKit is a SOFT dependency (see README): ask first, require second.
FactionsZ.UIKIT_ID = FactionsZ.UIKIT_ID or "RZ_UIKit"

if FactionsZ.isModActive(FactionsZ.UIKIT_ID) ~= false then
    pcall(require, "RZUI/Draw")
    pcall(require, "RZUI/Icons")
    pcall(require, "RZUI/HudDock")
end

if not (RZUI and RZUI.Draw and RZUI.T and RZUI.Icons) then
    print("[FactionsZ] RZ_UIKit nao esta ativo: botao/janela de faccoes desativados (o servidor continua normal).")
    return
end

local T = RZUI.T
local D = RZUI.Draw

FactionsZ_HUDButton = ISButton:derive("FactionsZ_HUDButton")

local BUTTON_SIZE = 42
local ICON_SIZE = 30
local ICON_PATH = "media/ui/FactionsZ/FactionsZ_Icon.png"
local iconTexture

-- The vanilla admin toggles live in the top-left corner and eat clicks; keep the
-- button out of it (same reasoning as RankingZ_UI_Button.lua).
local RESERVED_W = BUTTON_SIZE * 6
local RESERVED_H = BUTTON_SIZE * 6

local function keepOutOfReservedCorner(x, y)
    if x >= RESERVED_W or y >= RESERVED_H then return x, y end
    if (RESERVED_W - x) <= (RESERVED_H - y) then return RESERVED_W, y end
    return x, RESERVED_H
end

local function readSavedPosition()
    local player = getPlayer()
    if not player then return nil end
    local ok, saved = pcall(function()
        local md = player:getModData()
        return md.FactionsZ and md.FactionsZ.buttonPosition or nil
    end)
    if not ok or type(saved) ~= "table" or saved.x == nil or saved.y == nil then return nil end
    return tonumber(saved.x), tonumber(saved.y)
end

local function writeSavedPosition(x, y)
    local player = getPlayer()
    if not player then return end
    pcall(function()
        local md = player:getModData()
        md.FactionsZ = md.FactionsZ or {}
        md.FactionsZ.buttonPosition = { x = math.floor(x), y = math.floor(y) }
    end)
end

local function defaultPosition()
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local savedX, savedY = readSavedPosition()
    if savedX and savedY then
        return keepOutOfReservedCorner(
            math.max(0, math.min(sw - BUTTON_SIZE, savedX)),
            math.max(0, math.min(sh - BUTTON_SIZE, savedY)))
    end
    -- Third slot above the chat: Ranking Z sits at chat.x + 58 and NPCZ's NPCs
    -- button at chat.x + 116, so this one starts at chat.x + 174.
    if ISChat and ISChat.instance then
        local chat = ISChat.instance
        return math.max(0, math.min(sw - BUTTON_SIZE, chat:getX() + (BUTTON_SIZE + 16) * 3)),
               math.max(0, chat:getY() - BUTTON_SIZE - 12)
    end
    return 15 + (BUTTON_SIZE + 16) * 3, math.max(0, sh - 400 - BUTTON_SIZE - 12)
end

function FactionsZ_HUDButton:new(x, y)
    local o = ISButton.new(self, x, y, BUTTON_SIZE, BUTTON_SIZE, "", nil, nil)
    o:setDisplayBackground(false)
    o._dragging = false
    o._hasMoved = false
    o.tooltip = FactionsZ.txt("UI_FactionsZ_Button_Tooltip", "Faccoes - clique para abrir, arraste para mover")
    return o
end

function FactionsZ_HUDButton:prerender()
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local x = math.max(0, math.min(sw - BUTTON_SIZE, self:getX()))
    local y = math.max(0, math.min(sh - BUTTON_SIZE, self:getY()))
    x, y = keepOutOfReservedCorner(x, y)
    self:setX(x)
    self:setY(y)
end

function FactionsZ_HUDButton:render()
    local hovered = self.mouseOver or self._dragging
    D.fill(self, 0, 0, BUTTON_SIZE, BUTTON_SIZE, "btn", self.pressed and "btnDown" or (hovered and "btnHover" or "btn"))
    D.outline(self, 0, 0, BUTTON_SIZE, BUTTON_SIZE, "btn", hovered and "accentHot" or "border")

    local inset = math.floor((BUTTON_SIZE - ICON_SIZE) / 2)
    if not iconTexture then iconTexture = getTexture(ICON_PATH) end
    if iconTexture then
        self:drawTextureScaled(iconTexture, inset, inset, ICON_SIZE, ICON_SIZE, 1, 1, 1, 1)
    else
        D.text(self, "FZ", BUTTON_SIZE / 2, math.floor((BUTTON_SIZE - T.fontH.section) / 2),
            hovered and "accentHot" or "accent", "section", "center")
    end

    -- Unread badge (red is a permitted detail for badges).
    local unread = FactionsZ.Client and FactionsZ.Client.unread or 0
    if unread > 0 then
        local txt = unread > 99 and "99+" or tostring(unread)
        local bw = math.max(T.fontH.meta + 4, D.textW(txt, "meta") + 8)
        local bh = T.fontH.meta + 2
        local bx, by = BUTTON_SIZE - bw + 4, -4
        D.fill(self, bx, by, bw, bh, "chip", "accent")
        D.text(self, txt, bx + math.floor(bw / 2), by + 1, "text", "meta", "center")
    end

    self:updateTooltip()
end

function FactionsZ_HUDButton:onMouseDown(x, y)
    self:bringToTop()
    self.pressed = true
    self._dragging = true
    self._hasMoved = false
end

function FactionsZ_HUDButton:onMouseMove(dx, dy)
    self.mouseOver = self:isMouseOver()
    if not self._dragging then return end
    if math.abs(dx) + math.abs(dy) > 0 then self._hasMoved = true end
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    self:setX(math.max(0, math.min(sw - BUTTON_SIZE, self:getX() + dx)))
    self:setY(math.max(0, math.min(sh - BUTTON_SIZE, self:getY() + dy)))
end

function FactionsZ_HUDButton:onMouseMoveOutside(dx, dy)
    self.mouseOver = false
    if self._dragging then self:onMouseMove(dx, dy) end
end

function FactionsZ_HUDButton:onMouseUp(x, y)
    local moved = self._hasMoved
    self.pressed, self._dragging, self._hasMoved = false, false, false
    if moved then
        writeSavedPosition(self:getX(), self:getY())
    elseif FactionsZ_Window then
        FactionsZ_Window.toggle()
    end
end

function FactionsZ_HUDButton:onMouseUpOutside(x, y)
    local moved = self._hasMoved
    self.pressed, self._dragging, self._hasMoved = false, false, false
    if moved then writeSavedPosition(self:getX(), self:getY()) end
end

local hudButton = nil

-- With the kit's HUD bar (RZUI.HudDock) the factions button joins the shared bar,
-- keeping the unread-mail badge; the standalone button above is the fallback.
local function dockAvailable()
    return RZUI.HudDock ~= nil and RZUI.HudDock.enabled()
end

local function registerInDock()
    RZUI.HudDock.register({
        id = "factionsz",
        order = 20,
        texture = ICON_PATH,
        inset = 0.14,
        fallback = "FZ",
        tooltip = FactionsZ.txt("UI_FactionsZ_Dock_Tooltip", "Faccoes"),
        badge = function()
            local unread = FactionsZ.Client and FactionsZ.Client.unread or 0
            return unread, "accent"
        end,
        onClick = function()
            if FactionsZ_Window then FactionsZ_Window.toggle() end
        end,
    })
end

function FactionsZ.createHUDButton()
    if dockAvailable() then
        registerInDock()
        return
    end
    if hudButton and hudButton.javaObject then
        hudButton:bringToTop()
        return
    end
    local x, y = defaultPosition()
    hudButton = FactionsZ_HUDButton:new(x, y)
    hudButton:initialise()
    hudButton:addToUIManager()
    hudButton:bringToTop()
end

function FactionsZ.removeHUDButton()
    if RZUI.HudDock then RZUI.HudDock.unregister("factionsz") end
    if hudButton and hudButton.javaObject then hudButton:removeFromUIManager() end
    hudButton = nil
end
