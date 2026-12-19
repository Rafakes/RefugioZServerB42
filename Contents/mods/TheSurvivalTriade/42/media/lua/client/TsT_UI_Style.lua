-- ============================================================
-- TsT_UI_Style.lua - the Refugio Z look for every Survival Triade window
-- Mod: The Survival Triade | Build 42
--
-- One place that decides how the mission UI is drawn:
--   * with RZ_UIKit active: the server's kit -- neutral dark surfaces, rounded
--     corners, red only as a detail, green/yellow/red only as STATE (RZUI.T
--     tokens, RZUI.Draw, RZUI.Window, RZUI.Button);
--   * without it: the look this mod always had (plain vanilla widgets and the
--     old palette), so the missions stay usable on a server that has not
--     installed the kit. RZ_UIKit is a SOFT dependency (no `require=` in
--     mod.info): it is asked about FIRST, because a require() that fails marks
--     the whole mod with "[ERRORS]" in the pause-menu list even inside pcall
--     (see the RankingZ README).
--
-- The mod's own white line icons (media/ui/TsT/icons) and its HUD icons are
-- kept untouched: they are drawn the same way in both looks.
-- ============================================================

require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISCollapsableWindow"

TsT_Style = TsT_Style or {}
local S = TsT_Style

local KIT_ID = "RZ_UIKit"

local function isModActive(modId)
    if not getActivatedMods then return nil end
    local ok, result = pcall(function()
        local mods = getActivatedMods()
        for i = 0, mods:size() - 1 do
            if mods:get(i) == modId then return true end
        end
        return false
    end)
    if not ok then return nil end
    return result
end

if isModActive(KIT_ID) ~= false then
    pcall(require, "RZUI/Window")
    pcall(require, "RZUI/Button")
    pcall(require, "RZUI/Icons")
    pcall(require, "RZUI/HudDock")
end

S.kit = (RZUI ~= nil and RZUI.T ~= nil and RZUI.Draw ~= nil and RZUI.Window ~= nil and RZUI.Button ~= nil) and true or false

local T = S.kit and RZUI.T or nil
local D = S.kit and RZUI.Draw or nil

-- ------------------------------------------------------------ palette

-- The old look (used when the kit is not active).
local LEGACY = {
    bg = { r = 0.08, g = 0.08, b = 0.10, a = 0.97 },  -- rzui-lint: ok (visual de reserva sem o kit)
    border = { r = 0.38, g = 0.38, b = 0.38, a = 1 },  -- rzui-lint: ok (visual de reserva sem o kit)
    gold = { r = 0.95, g = 0.80, b = 0.20, a = 1 },  -- rzui-lint: ok (visual de reserva sem o kit)
    green = { r = 0.20, g = 0.80, b = 0.20, a = 1 },  -- rzui-lint: ok (visual de reserva sem o kit)
    orange = { r = 1.00, g = 0.55, b = 0.10, a = 1 },  -- rzui-lint: ok (visual de reserva sem o kit)
    red = { r = 0.80, g = 0.20, b = 0.10, a = 1 },  -- rzui-lint: ok (visual de reserva sem o kit)
    accent = { r = 0.35, g = 0.60, b = 0.95, a = 1 },  -- rzui-lint: ok (visual de reserva sem o kit)
    muted = { r = 0.60, g = 0.60, b = 0.60, a = 1 },  -- rzui-lint: ok (visual de reserva sem o kit)
    text = { r = 0.92, g = 0.92, b = 0.92, a = 1 },  -- rzui-lint: ok (visual de reserva sem o kit)
    title = { r = 0.95, g = 0.80, b = 0.20, a = 1 },  -- rzui-lint: ok (visual de reserva sem o kit)
    dim = { r = 0.62, g = 0.62, b = 0.62, a = 1 },  -- rzui-lint: ok (visual de reserva sem o kit)
    purple = { r = 0.70, g = 0.45, b = 0.95, a = 1 },  -- rzui-lint: ok (visual de reserva sem o kit)
}

-- Name -> colour table ({r,g,b,a}). `gold` is currency/fame/podium, `title` is headings.
S.c = {}
if S.kit then
    local k = T.color
    S.c.bg = k.window
    S.c.border = k.border
    S.c.gold = k.gold
    S.c.green = k.good
    S.c.orange = k.warn
    S.c.red = k.bad
    S.c.accent = k.info          -- "informative" series: daily tag, selection hints
    S.c.muted = k.label
    S.c.text = k.text
    S.c.title = k.text
    S.c.dim = k.dim
    S.c.purple = LEGACY.purple   -- hunt missions: a game-data colour, like the path colours
    S.c.brand = k.accent          -- the red: DETAILS only (active tab outline)
else
    for name, c in pairs(LEGACY) do S.c[name] = c end
    S.c.brand = LEGACY.gold
end

S.font = {
    title = S.kit and T.font.title or UIFont.Medium,  -- rzui-lint: ok (visual de reserva sem o kit)
    body = S.kit and T.font.body or UIFont.Small,  -- rzui-lint: ok (visual de reserva sem o kit)
    meta = S.kit and T.font.meta or UIFont.NewSmall,  -- rzui-lint: ok (visual de reserva sem o kit)
}

--- r, g, b, a of a colour table, with the alpha scaled.
function S.rgba(c, alphaMul)
    return c.r, c.g, c.b, (c.a or 1) * (alphaMul or 1)
end

-- ------------------------------------------------------------ surfaces

--- A framed block (the "card"): rounded with the kit, plain rect pair without.
function S.frame(ui, x, y, w, h, bgAlpha)
    if S.kit then
        D.fill(ui, x, y, w, h, "card", "card")
        D.outline(ui, x, y, w, h, "card", "border")
        return
    end
    ui:drawRect(x, y, w, h, bgAlpha or 0.10, 0.05, 0.05, 0.05)
    ui:drawRectBorder(x, y, w, h, 0.55, LEGACY.border.r, LEGACY.border.g, LEGACY.border.b)
end

--- A small framed square (item icon placeholder, medal box...).
function S.box(ui, x, y, w, h, color, fillAlpha, lineAlpha)
    color = color or S.c.border
    if S.kit then
        D.fill(ui, x, y, w, h, "chip", color, fillAlpha or 0.25)
        D.outline(ui, x, y, w, h, "chip", color, lineAlpha or 0.8)
        return
    end
    ui:drawRect(x, y, w, h, fillAlpha or 0.25, color.r, color.g, color.b)
    ui:drawRectBorder(x, y, w, h, lineAlpha or 0.8, color.r, color.g, color.b)
end

--- A neutral dark chip body with a quiet border (reward chips, empty icon slots).
function S.quiet(ui, x, y, w, h)
    if S.kit then
        D.fill(ui, x, y, w, h, "chip", "content")
        D.outline(ui, x, y, w, h, "chip", "border", 0.8)
        return
    end
    ui:drawRect(x, y, w, h, 0.55, 0.10, 0.10, 0.12)
    ui:drawRectBorder(x, y, w, h, 0.70, LEGACY.border.r, LEGACY.border.g, LEGACY.border.b)
end

--- A tag: tinted body + outline in the colour (state or path colour).
function S.tag(ui, x, y, w, h, color)
    S.box(ui, x, y, w, h, color, 0.22, 0.85)
end

--- The selected row of a list: a lifted body and a quiet outline (the red is only the 1 px outline).
function S.selectedRow(ui, x, y, w, h)
    if S.kit then
        D.fill(ui, x, y, w, h, "chip", "hover")
        D.outline(ui, x, y, w, h, "chip", "accent", 0.9)
        return
    end
    local c = LEGACY.accent
    ui:drawRect(x, y, w, h, 0.28, c.r, c.g, c.b)
    ui:drawRectBorder(x, y, w, h, 0.95, c.r, c.g, c.b)
end

--- A divider line under a row.
function S.divider(ui, x, y, w)
    if S.kit then
        D.rect(ui, x, y, w, 1, "border", 0.6)
        return
    end
    ui:drawRect(x, y, w, 1, 0.35, LEGACY.border.r, LEGACY.border.g, LEGACY.border.b)
end

--- A band behind a group header.
function S.band(ui, x, y, w, h)
    if S.kit then
        D.rect(ui, x, y, w, h, "title", 0.9)
        return
    end
    ui:drawRect(x, y, w, h, 0.55, 0.13, 0.13, 0.16)
end

--- A thin edge in a data colour (type / path colour) on the left of a block.
function S.edge(ui, x, y, w, h, color, alphaMul)
    ui:drawRect(x, y, w, h, (color.a or 1) * (alphaMul or 1), color.r, color.g, color.b)
end

--- Progress bar 0..1 in `color` (a state colour, a path colour, or S.c.accent).
function S.bar(ui, x, y, w, h, frac, color)
    frac = math.max(0, math.min(1, tonumber(frac) or 0))
    if S.kit then
        D.bar(ui, x, y, w, h, frac * 100, color)
        return
    end
    ui:drawRect(x, y, w, h, 1, 0.22, 0.22, 0.25)
    if frac > 0 then ui:drawRect(x, y, math.floor(w * frac), h, 1, color.r, color.g, color.b) end
end

--- A node of a stepper (tier track): filled when reached, ringed when current.
function S.node(ui, x, y, size, color, reached, current)
    if S.kit then
        if reached then
            D.fill(ui, x, y, size, size, "chip", color)
        else
            D.fill(ui, x, y, size, size, "chip", "content")
        end
        D.outline(ui, x, y, size, size, "chip", current and "text" or "border", current and 1 or 0.9)
        return
    end
    if reached then
        ui:drawRect(x, y, size, size, 1, color.r, color.g, color.b)
    else
        ui:drawRect(x, y, size, size, 1, 0.10, 0.10, 0.12)
    end
    local edge = current and 1 or 0.45
    ui:drawRectBorder(x, y, size, size, 1, edge, edge, edge)
end

-- ------------------------------------------------------------ buttons

-- Legacy colours of a button kind (kit off): { background, border }.
local LEGACY_KIND = {
    neutral = { { r = 0.14, g = 0.14, b = 0.18, a = 1 }, { r = 0.46, g = 0.46, b = 0.52, a = 1 } },  -- rzui-lint: ok (visual de reserva sem o kit)
    primary = { { r = 0.08, g = 0.38, b = 0.08, a = 1 }, { r = 0.10, g = 0.70, b = 0.10, a = 1 } },  -- rzui-lint: ok (visual de reserva sem o kit)
    danger = { { r = 0.38, g = 0.08, b = 0.06, a = 1 }, { r = 0.70, g = 0.10, b = 0.08, a = 1 } },  -- rzui-lint: ok (visual de reserva sem o kit)
    info = { { r = 0.05, g = 0.30, b = 0.55, a = 1 }, { r = 0.10, g = 0.60, b = 0.90, a = 1 } },  -- rzui-lint: ok (visual de reserva sem o kit)
    warn = { { r = 0.36, g = 0.22, b = 0.06, a = 1 }, { r = 0.70, g = 0.45, b = 0.10, a = 1 } },  -- rzui-lint: ok (visual de reserva sem o kit)
}

--- Sets the kind of a button made by S.button: "neutral" | "primary" | "danger" | "info" | "warn".
--- The kit has three looks (neutral, primary = red outline, danger); "info"/"warn" are neutral there
--- (the icon and the words carry the meaning).
function S.setKind(btn, kind)
    btn.tstKind = kind
    if S.kit then
        local kitKind = (kind == "primary" or kind == "danger") and kind or "neutral"
        btn:setKind(kitKind)
        return btn
    end
    local c = LEGACY_KIND[kind] or LEGACY_KIND.neutral
    btn.backgroundColor = c[1]
    btn.borderColor = c[2]
    return btn
end

--- A button. opts: kind ("neutral" default), icon (an RZUI icon name, kit only).
function S.button(x, y, w, h, title, target, onclick, opts)
    opts = opts or {}
    local b
    if S.kit then
        b = RZUI.Button:new(x, y, w, h, title, target, onclick, { icon = opts.icon })
    else
        b = ISButton:new(x, y, w, h, title, target, onclick)
        b.font = S.font.body
    end
    S.setKind(b, opts.kind or "neutral")
    return b   -- (the caller calls :initialise(), as with any ISButton)
end

--- A tab-like button tinted in a data colour (a specialization): outlined in it when selected.
--- Call again to change the selection (the kit's prerender hook is installed once).
function S.tabButton(btn, color, selected)
    btn.tstTabColor, btn.tstTabSelected = color, selected == true
    if S.kit then
        if not btn.tstTabHooked then
            btn.tstTabHooked = true
            local base = RZUI.Button.prerender
            btn.prerender = function(self)
                base(self)
                if self.tstTabSelected then
                    local c = self.tstTabColor
                    D.fill(self, 0, 0, self.width, self.height, "btn", c, 0.22)
                    D.outline(self, 0, 0, self.width, self.height, "btn", c)
                end
            end
        end
        return btn
    end
    btn.backgroundColor = selected
        and { r = color.r * 0.42, g = color.g * 0.42, b = color.b * 0.42, a = 1 }
        or { r = 0.09, g = 0.09, b = 0.11, a = 1 }  -- rzui-lint: ok (visual de reserva sem o kit)
    btn.borderColor = selected
        and { r = color.r, g = color.g, b = color.b, a = 1 }
        or { r = 0.24, g = 0.24, b = 0.26, a = 1 }  -- rzui-lint: ok (visual de reserva sem o kit)
    return btn
end

--- A 1 px outline in a colour, in the card shape.
function S.outline(ui, x, y, w, h, color)
    if S.kit then
        D.outline(ui, x, y, w, h, "card", color)
        return
    end
    ui:drawRectBorder(x, y, w, h, color.a or 1, color.r, color.g, color.b)
end

--- A button DRAWN by hand inside a list row (the real click is handled by the list): kind + enabled.
function S.fakeButton(ui, x, y, w, h, kind, enabled)
    if S.kit then
        D.fill(ui, x, y, w, h, "btn", "btn", enabled and 1 or 0.5)
        D.outline(ui, x, y, w, h, "btn", (kind == "primary" and enabled) and "accent" or "border", enabled and 1 or 0.5)
        return
    end
    local c = enabled and LEGACY_KIND[kind] or { { r = 0.16, g = 0.16, b = 0.16, a = 1 }, { r = 0.35, g = 0.35, b = 0.35, a = 1 } }  -- rzui-lint: ok (visual de reserva sem o kit)
    ui:drawRect(x, y, w, h, 1, c[1].r, c[1].g, c[1].b)
    ui:drawRectBorder(x, y, w, h, 1, c[2].r, c[2].g, c[2].b)
end

--- The HUD icon's square: neutral body, red outline on hover (kit); the old dark body with a gold
--- outline without it. The icon texture itself is drawn by the caller.
function S.hudBody(ui, size, hovered)
    if S.kit then
        D.fill(ui, 0, 0, size, size, "btn", hovered and "btnHover" or "btn")
        D.outline(ui, 0, 0, size, size, "btn", hovered and "accentHot" or "border")
        return
    end
    ui:drawRect(0, 0, size, size, 0.92, 0.05, 0.05, 0.09)
    ui:drawRectBorder(0, 0, size, size, 1, 0.62, 0.52, 0.18)
end

--- The "Clique aqui!" bubble next to the HUD icon.
function S.hudHint(ui, x, y, w, h)
    if S.kit then
        D.fill(ui, x, y, w, h, "card", "card")
        D.outline(ui, x, y, w, h, "card", "accent")
        return
    end
    ui:drawRect(x, y, w, h, 0.88, 0.10, 0.08, 0.02)
    ui:drawRectBorder(x, y, w, h, 1, 0.95, 0.82, 0.22)
end

--- The translucent panel of a HUD overlay (the mission monitor).
function S.hud(ui, x, y, w, h)
    if S.kit then
        D.fill(ui, x, y, w, h, "card", "window", 0.9)
        D.outline(ui, x, y, w, h, "card", "border", 0.8)
        return
    end
    ui:drawRect(x, y, w, h, 0.82, 0.03, 0.03, 0.04)
    ui:drawRectBorder(x, y, w, h, 0.52, 0.42, 0.42, 0.46)
end

--- A dark strip behind a compact row.
function S.row(ui, x, y, w, h)
    if S.kit then
        D.fill(ui, x, y, w, h, "chip", "content")
        return
    end
    ui:drawRect(x, y, w, h, 0.36, 0.07, 0.07, 0.08)
end

--- A framed box of a HUD widget outlined in a state/data colour (the event widgets).
function S.hudBox(ui, x, y, w, h, color)
    if S.kit then
        D.fill(ui, x, y, w, h, "btn", "btn")
        D.outline(ui, x, y, w, h, "btn", color)
        return
    end
    ui:drawRect(x, y, w, h, 0.9, 0.05, 0.05, 0.08)
    ui:drawRectBorder(x, y, w, h, 1, color.r, color.g, color.b)
end

--- The class a custom-drawn button (nav items) draws its base with.
S.ButtonClass = S.kit and RZUI.Button or ISButton

-- ------------------------------------------------------------ windows

--- Base class for a window: the kit's frame, or the vanilla one.
S.WindowBase = S.kit and RZUI.Window or ISCollapsableWindow

--- Builds a window instance of `class` (a table made with S.WindowBase:derive).
function S.newWindow(class, x, y, w, h, title)
    if S.kit then
        return RZUI.Window.new(class, x, y, w, h, title)
    end
    local o = ISCollapsableWindow:new(x, y, w, h)
    setmetatable(o, class)
    class.__index = class
    o.title = title
    o.resizable = false
    o.backgroundColor = LEGACY.bg
    o.borderColor = LEGACY.border
    return o
end

--- Window createChildren: the title-bar buttons (kit) / the vanilla ones.
function S.baseCreateChildren(win)
    S.WindowBase.createChildren(win)
end

--- After a self:clearChildren(): the title-bar buttons go back.
function S.restoreTitleButtons(win)
    for _, b in ipairs({ win.closeButton, win.collapseButton, win.pinButton, win.infoButton }) do
        if b and b.javaObject then win:addChild(b) end
    end
end

--- Height of the window's title bar (so content can start below it).
function S.titleH(win)
    if win.titleBarHeight then return win:titleBarHeight() end
    return 16
end

-- ------------------------------------------------------------
-- HUD bar of the kit (RZUI.HudDock): when it is on, the mission icon and the event
-- icons join the shared bar instead of floating on their own. nil = keep the old icons.
-- ------------------------------------------------------------
function S.dock()
    if not S.kit then return nil end
    local dock = RZUI and RZUI.HudDock
    if dock and dock.enabled() then return dock end
    return nil
end

--- Registers one event icon in the bar. spec: id, order, texture (path or function),
--- icon (kit icon name), fallback, visible(), completed(), title(), line(), progress()
--- -> value, goal (goal <= 0 = no bar), onClick(). Returns true when registered.
function S.dockEvent(spec)
    local dock = S.dock()
    if not dock then return false end
    local function stateColor() return spec.completed() and "good" or "gold" end
    dock.register({
        id = spec.id,
        group = "events",
        order = spec.order,
        texture = spec.texture,
        icon = spec.icon,
        inset = spec.inset or 0.06,
        fallback = spec.fallback,
        visible = spec.visible,
        border = stateColor,
        progress = function()
            local value, goal = spec.progress()
            goal = tonumber(goal) or 0
            if goal <= 0 then return nil end
            return (tonumber(value) or 0) / goal, stateColor()
        end,
        tooltip = function()
            local title = spec.title()
            if spec.completed() then title = title .. " - Concluido!" end
            return title .. "\n" .. spec.line()
        end,
        onClick = spec.onClick,
    })
    return true
end

return S
