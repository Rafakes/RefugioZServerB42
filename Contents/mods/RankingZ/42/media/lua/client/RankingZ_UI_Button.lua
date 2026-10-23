-- ============================================================
-- RankingZ_UI_Button.lua - Draggable HUD button that opens the ranking window
-- Mod: Ranking Z | Build 42
--
-- Built on NeatUI's NI_SquareButton so the icon button matches the framework's
-- look instead of being a hand-drawn ISButton.
--
-- Drag vs. click is resolved the same way TheSurvivalTriade's HUD icon does it:
-- the mouse-up only opens the window when the button did not actually move.
-- ============================================================

require "ISUI/ISButton"

RankingZ = RankingZ or {}

-- NeatUI is a SOFT dependency, not a mod.info `require=`.
--
-- Reason: PZ drops a mod from the available list entirely when a mod.info
-- requirement cannot be resolved, and a server does not discover mods that ship
-- only a versioned `42/mod.info` with no root mod.info - which is exactly how
-- NeatUI_Framework is packaged. Hard-requiring it made the whole of Ranking Z
-- vanish server-side. NeatUI is only ever needed on the CLIENT anyway (the
-- server files never touch it), so it is pulled in here and the UI simply
-- stands down if it is missing.
--
-- The activation check comes FIRST on purpose: a require() that fails is logged
-- by the engine and marks the mod with "[ERRORS]" in the pause-menu mod list,
-- even when wrapped in pcall. Asking whether the mod is active avoids ever
-- issuing a call that cannot succeed.
RankingZ.NEATUI_ID = "NeatUI_Framework"

if RankingZ.isModActive(RankingZ.NEATUI_ID) ~= false then
    pcall(require, "neatui_framework/ui/ni_squarebutton")
end

if not NI_SquareButton then
    print("[RankingZ] NeatUI_Framework nao esta ativo: botao/janela do ranking desativados (o servidor continua normal).")
    return
end

RankingZ_HUDButton = NI_SquareButton:derive("RankingZ_HUDButton")

local BUTTON_SIZE = 32

-- The vanilla client renders its own "CLIENT"/"ADMIN" debug-panel toggle
-- buttons fixed in the extreme top-left corner for players with admin/mod
-- access, on top of every mod's UI and capturing every click over its own
-- area. If this icon is ever dragged (or loads from a stale saved position)
-- under that corner, it becomes completely unresponsive - not just to
-- dragging, to the open-window click too - because the vanilla panel eats
-- the input before this button ever sees it, and there is no way to drag it
-- back out from inside a dead zone. So this is a hard exclusion, not just a
-- spawn hint: both the default/saved position and every drag frame are kept
-- outside of it. Sized generously (6 icon-widths) since the exact vanilla
-- panel bounds are not exposed to Lua and are not worth hardcoding precisely.
local RESERVED_CORNER_W = BUTTON_SIZE * 6
local RESERVED_CORNER_H = BUTTON_SIZE * 6

-- Pushes (x, y) out of the reserved corner along whichever axis is closer to
-- already being clear, so the icon slides along the zone's edge instead of
-- jumping across the screen when a drag or a stale save lands inside it.
local function keepOutOfReservedCorner(x, y)
    if x >= RESERVED_CORNER_W or y >= RESERVED_CORNER_H then
        return x, y
    end
    local penetrationX = RESERVED_CORNER_W - x
    local penetrationY = RESERVED_CORNER_H - y
    if penetrationX <= penetrationY then
        return RESERVED_CORNER_W, y
    end
    return x, RESERVED_CORNER_H
end
-- Refugio Z brand red (matches RankingZ_UI_Window.lua's COL.accentLit, the
-- lighter of its two red shades): this color is drawn AS the button's own
-- icon/text tint against NI_SquareButton's dark background, so it needs to be
-- the light-enough-to-read shade, not the darker fill-only one.
local ACCENT = { r = 0.82, g = 0.20, b = 0.18 }
local ICON_PATH = "media/ui/RankingZ/RankingZ_Icon.png"

-- Looked up lazily and cached: a UI tree can be built before the texture manager
-- is ready, so a transient nil must not become permanent (same approach NeatUI's
-- own widgets use).
local iconTexture = nil
local function ensureIcon()
    if not iconTexture then iconTexture = getTexture(ICON_PATH) end
    return iconTexture
end

-- Position is remembered in the local player's mod data. Deliberately NOT
-- round-tripped through the server: where somebody parked a HUD button is not
-- worth a network command on a 30+ player server.
local function readSavedPosition()
    local player = getPlayer()
    if not player then return nil end
    local ok, saved = pcall(function()
        local md = player:getModData()
        return md.RankingZ and md.RankingZ.buttonPosition or nil
    end)
    if not ok or type(saved) ~= "table" then return nil end
    if saved.x == nil or saved.y == nil then return nil end
    return tonumber(saved.x), tonumber(saved.y)
end

local function writeSavedPosition(x, y)
    local player = getPlayer()
    if not player then return end
    pcall(function()
        local md = player:getModData()
        md.RankingZ = md.RankingZ or {}
        md.RankingZ.buttonPosition = { x = math.floor(x), y = math.floor(y) }
    end)
end

local function defaultPosition()
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()

    local savedX, savedY = readSavedPosition()
    if savedX and savedY then
        return keepOutOfReservedCorner(
            math.max(0, math.min(sw - BUTTON_SIZE, savedX)),
            math.max(0, math.min(sh - BUTTON_SIZE, savedY))
        )
    end

    -- Default parking spot: just above the chat box, nudged clear of the
    -- TheSurvivalTriade icon so the two do not spawn on top of each other.
    if ISChat and ISChat.instance then
        local chat = ISChat.instance
        return math.max(0, math.min(sw - BUTTON_SIZE, chat:getX() + BUTTON_SIZE + 16)),
               math.max(0, chat:getY() - BUTTON_SIZE - 12)
    end
    return 15 + BUTTON_SIZE + 16, math.max(0, sh - 400 - BUTTON_SIZE - 12)
end

function RankingZ_HUDButton:new(x, y)
    local o = NI_SquareButton:new(x, y, BUTTON_SIZE, nil, nil, nil)
    setmetatable(o, self)
    self.__index = self
    o._dragging = false
    o._hasMoved = false
    o:setActiveColor(ACCENT.r, ACCENT.g, ACCENT.b)
    o.tooltip = RankingZ.txt("UI_RankingZ_Button_Tooltip", "Ranking Z - clique para abrir, arraste para mover")
    return o
end

function RankingZ_HUDButton:clampToScreen()
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local x = math.max(0, math.min(sw - BUTTON_SIZE, self:getX()))
    local y = math.max(0, math.min(sh - BUTTON_SIZE, self:getY()))
    -- Runs every frame regardless of how the position was set, which is what
    -- self-heals an icon that is already stuck under the vanilla admin
    -- corner from an earlier session (dragged there before this check
    -- existed, or loaded from a stale save) without needing the player to
    -- click it - the one thing it cannot do while trapped there.
    x, y = keepOutOfReservedCorner(x, y)
    self:setX(x)
    self:setY(y)
end

function RankingZ_HUDButton:prerender()
    self:clampToScreen()
end

function RankingZ_HUDButton:render()
    -- Feed the icon in before drawing: NI_SquareButton renders self.iconTexture
    -- itself, centred and scaled by iconSizeRatio.
    self.iconTexture = ensureIcon()

    -- NI_SquareButton draws the framework background/border/hover states plus
    -- the icon above.
    NI_SquareButton.render(self)

    -- Wordmark fallback, only if the texture could not be resolved, so the
    -- button is never a blank square.
    if not self.iconTexture then
        self:drawTextCentre("RZ", BUTTON_SIZE / 2, math.floor(BUTTON_SIZE / 2) - 8,
            ACCENT.r, ACCENT.g, ACCENT.b, 1, UIFont.Medium)
    end

    -- NI_SquareButton replaces ISButton:render wholesale, which is where the
    -- vanilla tooltip pump normally lives, so drive it by hand.
    self:updateTooltip()
end

function RankingZ_HUDButton:onMouseDown(x, y)
    self:bringToTop()
    self.pressed = true
    self._dragging = true
    self._hasMoved = false
end

function RankingZ_HUDButton:onMouseMove(dx, dy)
    self.mouseOver = self:isMouseOver()
    if not self._dragging then return end
    if math.abs(dx) + math.abs(dy) > 0 then self._hasMoved = true end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    self:setX(math.max(0, math.min(sw - BUTTON_SIZE, self:getX() + dx)))
    self:setY(math.max(0, math.min(sh - BUTTON_SIZE, self:getY() + dy)))
end

function RankingZ_HUDButton:onMouseMoveOutside(dx, dy)
    self.mouseOver = false
    if self._dragging then self:onMouseMove(dx, dy) end
end

function RankingZ_HUDButton:onMouseUp(x, y)
    local moved = self._hasMoved
    self.pressed = false
    self._dragging = false
    self._hasMoved = false
    if moved then
        writeSavedPosition(self:getX(), self:getY())
    elseif RankingZ_Window then
        RankingZ_Window.toggle()
    end
end

function RankingZ_HUDButton:onMouseUpOutside(x, y)
    local moved = self._hasMoved
    self.pressed = false
    self._dragging = false
    self._hasMoved = false
    if moved then writeSavedPosition(self:getX(), self:getY()) end
end

-- ============================================================
-- Lifecycle
-- ============================================================

local hudButton = nil

function RankingZ.createHUDButton()
    if hudButton and hudButton.javaObject then
        hudButton:bringToTop()
        return
    end
    local x, y = defaultPosition()
    hudButton = RankingZ_HUDButton:new(x, y)
    hudButton:initialise()
    hudButton:addToUIManager()
    hudButton:bringToTop()
end

function RankingZ.removeHUDButton()
    if hudButton and hudButton.javaObject then
        hudButton:removeFromUIManager()
    end
    hudButton = nil
end
