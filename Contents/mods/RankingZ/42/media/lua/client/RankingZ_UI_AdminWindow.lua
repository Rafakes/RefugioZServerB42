-- ============================================================
-- RankingZ_UI_AdminWindow.lua - Admin editor for a player's current-life stats
-- Mod: Ranking Z | Build 42
--
-- Lets staff fix the "current life" ranking numbers (zombies killed, hours
-- survived) for a player after a death that shouldn't have counted (a bug,
-- typically) - without touching the engine's own per-character counters.
--
-- Setting a value here does not freeze it: the player's live character keeps
-- playing normally and the ranking keeps climbing from the value that was set,
-- because the server stores an OFFSET rather than overwriting the raw
-- counters (see RankingZ.StatsManager.adminSetStats in RankingZ_StatsManager.
-- lua). A real death still resets everything as usual - this only ever
-- adjusts the life that is currently running.
--
-- Opened from a button in RankingZ_Window's footer (RankingZ_UI_Window.lua),
-- shown only when RankingZ.isAdminClient() is true. That check is a UI
-- convenience only: RankingZ_Server.lua re-checks the player's access level
-- on every single request, which is the check that actually matters.
-- ============================================================

require "ISUI/ISCollapsableWindow"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"

RankingZ = RankingZ or {}

-- Same soft NeatUI dependency as RankingZ_UI_Window.lua - see the note there
-- for why this cannot be a mod.info `require=`. This window reuses
-- RankingZ_TextButton/RankingZ_HelpButton (defined by that file) and the
-- virtual scroll view, so it stands down under the same conditions.
if RankingZ.isModActive(RankingZ.NEATUI_ID or "NeatUI_Framework") ~= false then
    pcall(require, "neatui_framework/neattool/neattool_truncatetext")
    pcall(require, "neatui_framework/scrollview/nivirtualscrollview")
end

if not NeatTool or not NeatTool.truncateText or not NIVirtualScrollView then
    print("[RankingZ] NeatUI_Framework nao esta ativo: painel de admin do ranking desativado.")
    return
end

-- ------------------------------------------------------------
-- Client-side admin gate (visibility only - see file header)
-- ------------------------------------------------------------
-- Answers the same question the server asks in RankingZ_Server.lua, from the
-- three places the client can learn its own access level:
--
--  1. IsoPlayer:getAccessLevel() - the authoritative one, and the exact value
--     the server re-checks.
--  2. the getAccessLevel() global - some contexts (and the first ticks after
--     a connection) only have it here.
--  3. isAdmin() - last resort ONLY. It answers "is a full admin", so asking
--     just this hides the button from a Moderator/Overseer/GM even though the
--     server would happily accept their requests.
--
-- Every call is pcall'd: these globals do not all exist in every context this
-- file can be loaded in, and a nil global here must mean "not staff", never a
-- Lua error that takes the whole ranking window down with it.
function RankingZ.isAdminClient()
    local ok, level = pcall(function()
        local player = getPlayer()
        return player and player:getAccessLevel() or nil
    end)
    if ok and RankingZ.isAdminAccessLevel(level) then return true end

    local okGlobal, globalLevel = pcall(function() return getAccessLevel() end)
    if okGlobal and RankingZ.isAdminAccessLevel(globalLevel) then return true end

    local okAdmin, result = pcall(function() return isAdmin() end)
    return okAdmin and result == true
end


-- ------------------------------------------------------------
-- Layout constants
-- ------------------------------------------------------------
local PAD = 12
local GAP = 8
local WIN_W = 380
local WIN_H = 420
local ENTRY_H = 24
local BTN_H = 28
local LIST_H = 170
local LIST_PADDING = 3
local HELP_BTN_W = 20
local FRAME = 4

local FONT_BODY = UIFont.Small
local FONT_META = UIFont.NewSmall

local FONT_HGT_BODY = getTextManager():getFontHeight(FONT_BODY)
local FONT_HGT_META = getTextManager():getFontHeight(FONT_META)

local ROW_H = FONT_HGT_BODY + 10

-- Same grey ramp and Refugio Z red as RankingZ_UI_Window.lua, duplicated
-- rather than shared: every UI file in this mod is self-contained on purpose
-- (see the same tradeoff already made for RankingZ_UI_Button.lua's ACCENT).
local COL = {
    window = { r = 0.17, g = 0.17, b = 0.19 },
    title  = { r = 0.27, g = 0.27, b = 0.30 },
    inner  = { r = 0.11, g = 0.11, b = 0.13 },
    border = { r = 0.38, g = 0.38, b = 0.42 },
    accentLit = { r = 0.82, g = 0.20, b = 0.18 },
    error  = { r = 0.90, g = 0.30, b = 0.28 },
    ok     = { r = 0.55, g = 0.85, b = 0.45 },
}

local TXT = {
    main  = { r = 1.00, g = 1.00, b = 1.00 },
    label = { r = 0.72, g = 0.72, b = 0.75 },
    dim   = { r = 0.50, g = 0.50, b = 0.54 },
}

local TITLE_CORNER = 6

local NEAT = "media/ui/NeatUI/"
local SLICES = {
    window = { path = NEAT .. "DefaultPanel/MainPanelBG_RoundTop.png", pad = 1, corner = 11 },
    title  = { path = NEAT .. "DefaultPanel/MainTitle_BG.png",         pad = 1, corner = 11 },
    inner  = { path = NEAT .. "DefaultPanel/InnerPanel_BG.png",        pad = 1, corner = 11 },
}

local function slice(id)
    local s = SLICES[id]
    if not s then return nil end
    if s.tex == nil or s.tex == false then
        s.tex = getTexture(s.path) or false
    end
    if not s.tex then return nil end
    return s
end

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

local function nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

-- ============================================================
-- Player row
-- ============================================================

RankingZ_AdminRow = ISPanel:derive("RankingZ_AdminRow")

function RankingZ_AdminRow:new(x, y, w, h, owner)
    local o = ISPanel:new(x, y, w, h)
    setmetatable(o, self)
    self.__index = self
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.owner = owner
    o.data = nil
    return o
end

function RankingZ_AdminRow:onMouseDown(x, y)
    if self.data and self.owner then self.owner:selectRow(self.data) end
    return true
end

function RankingZ_AdminRow:render()
    local data = self.data
    if not data then return end

    local selected = self.owner and self.owner.selectedKey == data.key

    if selected then
        self:drawRect(0, 0, self.width, self.height, 0.20, COL.accentLit.r, COL.accentLit.g, COL.accentLit.b)
        self:drawRect(0, 0, 3, self.height, 1, COL.accentLit.r, COL.accentLit.g, COL.accentLit.b)
    elseif self:isMouseOver() then
        self:drawRect(0, 0, self.width, self.height, 0.10, 1, 1, 1)
    end

    local topY = math.floor((self.height - FONT_HGT_BODY) / 2)
    local infoText = "Z:" .. tostring(math.floor(data.kills or 0)) ..
        "  H:" .. tostring(math.floor(data.hours or 0)) .. "h"
    local infoWidth = getTextManager():MeasureStringX(FONT_META, infoText)

    local nameMaxWidth = self.width - infoWidth - 16
    local name = NeatTool.truncateText(tostring(data.username or "?"), nameMaxWidth, FONT_BODY, "...")
    self:drawText(name, 4, topY, TXT.main.r, TXT.main.g, TXT.main.b, 1, FONT_BODY)
    self:drawTextRight(infoText, self.width - 4, topY + math.floor((FONT_HGT_BODY - FONT_HGT_META) / 2),
        TXT.dim.r, TXT.dim.g, TXT.dim.b, 1, FONT_META)
end

-- ============================================================
-- Window
-- ============================================================

RankingZ_AdminWindow = ISCollapsableWindow:derive("RankingZ_AdminWindow")
RankingZ_AdminWindow.instance = nil

function RankingZ_AdminWindow:new(x, y)
    local o = ISCollapsableWindow:new(x, y, WIN_W, WIN_H)
    setmetatable(o, self)
    self.__index = self
    o.title = RankingZ.txt("UI_RankingZ_Admin_Window_Title", "Ranking Z - Admin")
    o.resizable = false
    o.drawFrame = false
    o.background = false
    o.allStats = {}
    o.filteredStats = {}
    o.lastSearchText = ""
    o.selectedKey = nil
    o.waiting = true
    o.lastRequestAt = 0
    return o
end

function RankingZ_AdminWindow:createChildren()
    ISCollapsableWindow.createChildren(self)
    self.collapseButton:setVisible(false)
    self.pinButton:setVisible(false)

    local innerX = PAD
    local innerW = self.width - PAD * 2
    local y = self:titleBarHeight() + PAD

    self.searchLabelY = y
    y = y + FONT_HGT_META + 4

    self.searchEntry = ISTextEntryBox:new("", innerX, y, innerW - HELP_BTN_W - 8, ENTRY_H)
    self.searchEntry:initialise()
    self.searchEntry:instantiate()
    self:addChild(self.searchEntry)

    self.helpButton = RankingZ_HelpButton:new(innerX + innerW - HELP_BTN_W, y + math.floor((ENTRY_H - HELP_BTN_W) / 2), HELP_BTN_W)
    self.helpButton.tooltip = RankingZ.txt("UI_RankingZ_Admin_Hint",
        "Define o total atual de zumbis mortos / horas vividas do jogador. " ..
        "A vida atual continua contando a partir daqui. Se o personagem morrer, tudo volta a zerar normalmente.")
    self.helpButton:initialise()
    self:addChild(self.helpButton)

    y = y + ENTRY_H + GAP

    self.listX, self.listY, self.listW, self.listH = innerX, y, innerW, LIST_H
    self.list = NIVirtualScrollView:new(innerX + FRAME, y + FRAME, innerW - FRAME * 2, LIST_H - FRAME * 2)
    self.list:initialise()
    self:addChild(self.list)
    self.list:setConfig(ROW_H, LIST_PADDING)
    self.list:setOnCreateItem(function()
        return RankingZ_AdminRow:new(0, 0, self.list.width - 10, ROW_H, self)
    end)
    self.list:setOnUpdateItem(function(item, data)
        item.data = data
    end)

    y = y + LIST_H + GAP

    self.selectedLabelY = y
    y = y + FONT_HGT_META + GAP

    local colW = math.floor((innerW - GAP) / 2)

    self.killsLabelY = y
    self.hoursLabelY = y
    local entryY = y + FONT_HGT_META + 4

    self.killsEntry = ISTextEntryBox:new("0", innerX, entryY, colW, ENTRY_H)
    self.killsEntry:initialise()
    self.killsEntry:instantiate()
    self.killsEntry.onlyNumbers = true
    self:addChild(self.killsEntry)

    self.hoursEntry = ISTextEntryBox:new("0", innerX + colW + GAP, entryY, colW, ENTRY_H)
    self.hoursEntry:initialise()
    self.hoursEntry:instantiate()
    self.hoursEntry.onlyNumbers = true
    self:addChild(self.hoursEntry)

    y = entryY + ENTRY_H + GAP

    self.statusY = y
    y = y + FONT_HGT_META + GAP

    local btnW = math.floor((innerW - GAP) / 2)
    self.refreshButton = RankingZ_TextButton:new(innerX, y, btnW, BTN_H,
        RankingZ.txt("UI_RankingZ_Admin_Refresh", "Atualizar"), self, RankingZ_AdminWindow.onRefreshClick)
    self.refreshButton:initialise()
    self:addChild(self.refreshButton)

    self.applyButton = RankingZ_TextButton:new(innerX + btnW + GAP, y, btnW, BTN_H,
        RankingZ.txt("UI_RankingZ_Admin_Apply", "Aplicar"), self, RankingZ_AdminWindow.onApplyClick)
    self.applyButton:initialise()
    self:addChild(self.applyButton)

    -- Height comes from the content, not from WIN_H. Every vertical step above
    -- is measured in font heights, and those grow with the player's UI scale
    -- while a hardcoded height does not - which is exactly how the footer
    -- buttons ended up hanging off the bottom edge. WIN_H stays as the value
    -- the window is BUILT at (children need somewhere to be laid out first);
    -- this is the value it ends up at.
    self:setHeight(y + BTN_H + PAD)
end

function RankingZ_AdminWindow:selectRow(data)
    self.selectedKey = data.key
    self.selectedUsername = data.username
    if self.killsEntry then self.killsEntry:setText(tostring(math.floor(data.kills or 0))) end
    if self.hoursEntry then self.hoursEntry:setText(tostring(math.floor(data.hours or 0))) end
    self.statusText = nil
end

function RankingZ_AdminWindow:applyFilter()
    local query = tostring(self.lastSearchText or ""):lower()
    local filtered = {}
    for _, row in ipairs(self.allStats or {}) do
        if query == "" or tostring(row.username or ""):lower():find(query, 1, true) then
            table.insert(filtered, row)
        end
    end
    self.filteredStats = filtered
    if self.list then self.list:setDataSource(filtered, true) end
end

function RankingZ_AdminWindow:requestStats()
    local player = getPlayer()
    if not player then return false end
    local now = nowMs()
    if (now - (self.lastRequestAt or 0)) < (RankingZ.COMMAND_COOLDOWN_MS or 500) then return false end
    self.lastRequestAt = now
    self.waiting = true
    sendClientCommand(player, RankingZ.MODULE, "RequestAdminStats", {})
    return true
end

function RankingZ_AdminWindow:onRefreshClick()
    self:requestStats()
end

function RankingZ_AdminWindow:onApplyClick()
    if not self.selectedKey then
        self.statusText = RankingZ.txt("UI_RankingZ_Admin_None_Selected", "Selecione um jogador na lista.")
        self.statusIsError = true
        return
    end
    local player = getPlayer()
    if not player then return end

    local kills = math.max(0, math.floor(tonumber(self.killsEntry and self.killsEntry:getText()) or 0))
    local hours = math.max(0, math.floor(tonumber(self.hoursEntry and self.hoursEntry:getText()) or 0))

    sendClientCommand(player, RankingZ.MODULE, "AdminSetStats", {
        key = self.selectedKey, kills = kills, hours = hours,
    })
    self.statusText = RankingZ.txt("UI_RankingZ_Admin_Sending", "Enviando...")
    self.statusIsError = false
end

function RankingZ_AdminWindow:prerender()
    if not drawNine(self, "window", 0, 0, self.width, self.height, 1, COL.window) then
        self:drawRect(0, 0, self.width, self.height, 1, COL.window.r, COL.window.g, COL.window.b)
    end

    local th = self:titleBarHeight()
    if not drawNine(self, "title", 0, 0, self.width, th, 1, COL.title, TITLE_CORNER) then
        self:drawRect(0, 0, self.width, th, 1, COL.title.r, COL.title.g, COL.title.b)
    end
    if self.title then
        self:drawTextCentre(self.title, self.width / 2, 1, 1, 1, 1, 1, self.titleBarFont)
    end

    if self.listY then
        if not drawNine(self, "inner", self.listX, self.listY, self.listW, self.listH, 1, COL.inner) then
            self:drawRect(self.listX, self.listY, self.listW, self.listH, 1, COL.inner.r, COL.inner.g, COL.inner.b)
        end
    end

    ISCollapsableWindow.prerender(self)

    if self.searchEntry then
        local current = self.searchEntry:getText() or ""
        if current ~= self.lastSearchText then
            self.lastSearchText = current
            self:applyFilter()
        end
    end
end

function RankingZ_AdminWindow:render()
    ISCollapsableWindow.render(self)

    local innerX = PAD

    self:drawText(RankingZ.txt("UI_RankingZ_Admin_Search_Label", "Buscar jogador:"), innerX, self.searchLabelY,
        TXT.label.r, TXT.label.g, TXT.label.b, 1, FONT_META)

    if #(self.filteredStats or {}) == 0 then
        local message = self.waiting
            and RankingZ.txt("UI_RankingZ_Admin_Loading", "Carregando jogadores...")
            or RankingZ.txt("UI_RankingZ_Admin_Empty", "Nenhum jogador encontrado.")
        self:drawTextCentre(message, self.width / 2, self.listY + math.floor(self.listH / 2) - 6,
            TXT.dim.r, TXT.dim.g, TXT.dim.b, 1, FONT_BODY)
    end

    local selectedText = self.selectedUsername
        and (RankingZ.txt("UI_RankingZ_Admin_Selected", "Selecionado:") .. " " .. tostring(self.selectedUsername))
        or RankingZ.txt("UI_RankingZ_Admin_None_Selected", "Selecione um jogador na lista.")
    self:drawText(selectedText, innerX, self.selectedLabelY, TXT.main.r, TXT.main.g, TXT.main.b, 1, FONT_META)

    self:drawText(RankingZ.txt("UI_RankingZ_Admin_Kills_Label", "Zumbis mortos"), innerX, self.killsLabelY,
        TXT.label.r, TXT.label.g, TXT.label.b, 1, FONT_META)
    local colW = math.floor((self.width - PAD * 2 - GAP) / 2)
    self:drawText(RankingZ.txt("UI_RankingZ_Admin_Hours_Label", "Horas vividas"), innerX + colW + GAP, self.hoursLabelY,
        TXT.label.r, TXT.label.g, TXT.label.b, 1, FONT_META)

    if self.statusText then
        local col = self.statusIsError and COL.error or COL.ok
        local text = NeatTool.truncateText(self.statusText, self.width - PAD * 2, FONT_META, "...")
        self:drawText(text, innerX, self.statusY, col.r, col.g, col.b, 1, FONT_META)
    end
end

-- ============================================================
-- Public entry points
-- ============================================================

function RankingZ_AdminWindow.open()
    if not RankingZ.isAdminClient() then return end

    local instance = RankingZ_AdminWindow.instance
    if not instance or not instance.javaObject then
        local x = math.floor((getCore():getScreenWidth() - WIN_W) / 2) + 40
        local y = math.floor((getCore():getScreenHeight() - WIN_H) / 2)
        instance = RankingZ_AdminWindow:new(x, y)
        instance:initialise()
        instance:addToUIManager()
        RankingZ_AdminWindow.instance = instance

        -- createChildren resized the window to fit its content, so the centring
        -- above was done against a height that is no longer the real one. Redo
        -- it, then clamp: on a short screen at a large UI scale the window can
        -- be taller than the space it has, and a negative Y would put the title
        -- bar - the only way to drag it back - off the top of the screen.
        local screenH = getCore():getScreenHeight()
        instance:setY(math.max(0, math.min(math.floor((screenH - instance.height) / 2),
            screenH - instance.height)))
    end
    instance:setVisible(true)
    instance:bringToTop()
    instance:requestStats()
end

function RankingZ_AdminWindow.onStatsData(args)
    local instance = RankingZ_AdminWindow.instance
    if not instance or not instance.javaObject then return end
    instance.waiting = false
    instance.allStats = args.list or {}
    instance:applyFilter()
end

function RankingZ_AdminWindow.onStatsResult(args)
    local instance = RankingZ_AdminWindow.instance
    if not instance or not instance.javaObject then return end

    if args.ok then
        instance.statusText = RankingZ.txt("UI_RankingZ_Admin_Success", "Atualizado:") .. " " ..
            tostring(args.username) .. " - Z:" .. tostring(args.kills) .. " H:" .. tostring(args.hours) .. "h"
        instance.statusIsError = false

        for _, row in ipairs(instance.allStats or {}) do
            if row.key == args.key then
                row.kills = args.kills
                row.hours = args.hours
                break
            end
        end
        instance:applyFilter()
    else
        instance.statusText = RankingZ.txt("UI_RankingZ_Admin_Error", "Erro:") .. " " .. tostring(args.error)
        instance.statusIsError = true
    end
end
