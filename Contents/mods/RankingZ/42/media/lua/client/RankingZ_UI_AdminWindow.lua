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
--
-- Look: the Refugio Z kit (RZ_UIKit), same soft dependency as RankingZ_UI_Window.lua.
-- ============================================================

require "ISUI/ISCollapsableWindow"
require "ISUI/ISTextEntryBox"

RankingZ = RankingZ or {}

RankingZ.UIKIT_ID = RankingZ.UIKIT_ID or "RZ_UIKit"

if RankingZ.isModActive(RankingZ.UIKIT_ID) ~= false then
    pcall(require, "RZUI/Window")
    pcall(require, "RZUI/Button")
    pcall(require, "RZUI/List")
end

if not (RZUI and RZUI.Window and RZUI.Button and RZUI.List) then
    print("[RankingZ] RZ_UIKit nao esta ativo: painel de admin do ranking desativado.")
    return
end

local T = RZUI.T
local D = RZUI.Draw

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
local PAD = T.pad
local GAP = T.space.sm
local WIN_W = 380
local WIN_H = 460
local ENTRY_H = 24
local BTN_H = T.btnH
local LIST_H = 170
local HELP_BTN_W = 24

local ROW_H = T.snap(T.fontH.body + 10)

local function nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

--- Vanilla text entry restyled with the kit tokens (colours only, behaviour untouched).
local function styleEntry(entry)
    local c, b = T.color.content, T.color.border
    entry.backgroundColor = { r = c.r, g = c.g, b = c.b, a = 0.9 }
    entry.borderColor = { r = b.r, g = b.g, b = b.b, a = 1 }
end

-- ============================================================
-- Row renderer (player list)
-- ============================================================

local function adminRowRenderer(list, data, index, x, y, w, h, selected, hover)
    if not data then return end
    local topY = y + math.floor((h - T.fontH.body) / 2)
    local infoText = "Z:" .. tostring(math.floor(data.kills or 0)) ..
        "  H:" .. tostring(math.floor(data.hours or 0)) .. "h"
    local infoWidth = D.textW(infoText, "meta")

    local nameX = x + T.accentBar + T.space.sm
    local nameMaxWidth = (x + w) - nameX - infoWidth - 16
    D.text(list, D.truncate(tostring(data.username or "?"), nameMaxWidth, "body"), nameX, topY,
        selected and "text" or "label", "body")
    D.text(list, infoText, x + w - 8, topY + math.floor((T.fontH.body - T.fontH.meta) / 2), "dim", "meta", "right")
end

-- ============================================================
-- Window
-- ============================================================

RankingZ_AdminWindow = RZUI.Window:derive("RankingZ_AdminWindow")
RankingZ_AdminWindow.instance = nil

function RankingZ_AdminWindow:new(x, y)
    local o = RZUI.Window.new(self, x, y, WIN_W, WIN_H, RankingZ.txt("UI_RankingZ_Admin_Window_Title", "Ranking Z - Admin"))
    o.allStats = {}
    o.filteredStats = {}
    o.lastSearchText = ""
    o.selectedKey = nil
    o.waiting = true
    o.lastRequestAt = 0
    return o
end

function RankingZ_AdminWindow:createChildren()
    RZUI.Window.createChildren(self)
    self.collapseButton:setVisible(false)
    self.pinButton:setVisible(false)

    local innerX = PAD
    local innerW = self.width - PAD * 2
    local y = self:titleBarHeight() + PAD

    self.searchLabelY = y
    y = y + T.fontH.meta + 4

    self.searchEntry = ISTextEntryBox:new("", innerX, y, innerW - HELP_BTN_W - 8, ENTRY_H)
    self.searchEntry:initialise()
    self.searchEntry:instantiate()
    styleEntry(self.searchEntry)
    self:addChild(self.searchEntry)

    self.helpButton = RZUI.Button:new(innerX + innerW - HELP_BTN_W, y + math.floor((ENTRY_H - HELP_BTN_W) / 2),
        HELP_BTN_W, HELP_BTN_W, "", nil, nil, { icon = "info" })
    self.helpButton.tooltip = RankingZ.txt("UI_RankingZ_Admin_Hint",
        "Define o total atual de zumbis mortos / horas vividas do jogador. " ..
        "A vida atual continua contando a partir daqui. Se o personagem morrer, tudo volta a zerar normalmente.")
    self:addChild(self.helpButton)

    y = y + ENTRY_H + GAP

    self.listX, self.listY, self.listW, self.listH = innerX, y, innerW, LIST_H
    self.list = RZUI.List:new(innerX, y, innerW, LIST_H)
    self.list:setBackground("content")
    self.list.rowH = ROW_H
    self.list:setRowRenderer(adminRowRenderer)
    self.list:setOnSelect(self, function(owner, item) owner:selectRow(item) end)
    self:addChild(self.list)

    y = y + LIST_H + GAP

    self.selectedLabelY = y
    y = y + T.fontH.meta + GAP

    local colW = math.floor((innerW - GAP) / 2)

    self.killsLabelY = y
    self.hoursLabelY = y
    local entryY = y + T.fontH.meta + 4

    self.killsEntry = ISTextEntryBox:new("0", innerX, entryY, colW, ENTRY_H)
    self.killsEntry:initialise()
    self.killsEntry:instantiate()
    self.killsEntry.onlyNumbers = true
    styleEntry(self.killsEntry)
    self:addChild(self.killsEntry)

    self.hoursEntry = ISTextEntryBox:new("0", innerX + colW + GAP, entryY, colW, ENTRY_H)
    self.hoursEntry:initialise()
    self.hoursEntry:instantiate()
    self.hoursEntry.onlyNumbers = true
    styleEntry(self.hoursEntry)
    self:addChild(self.hoursEntry)

    y = entryY + ENTRY_H + GAP

    self.statusY = y
    y = y + T.fontH.meta + GAP

    local btnW = math.floor((innerW - GAP) / 2)
    self.refreshButton = RZUI.Button:new(innerX, y, btnW, BTN_H,
        RankingZ.txt("UI_RankingZ_Admin_Refresh", "Atualizar"), self, RankingZ_AdminWindow.onRefreshClick,
        { icon = "refresh" })
    self:addChild(self.refreshButton)

    self.applyButton = RZUI.Button:new(innerX + btnW + GAP, y, btnW, BTN_H,
        RankingZ.txt("UI_RankingZ_Admin_Apply", "Aplicar"), self, RankingZ_AdminWindow.onApplyClick,
        { kind = "primary", icon = "check" })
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
    if self.list then
        -- keepScroll: a refresh or a search keystroke must not throw the list back to the top.
        self.list:setItems(filtered, true)
        -- The selection follows the player (by key), not the row index: filtering reorders rows.
        local idx
        if self.selectedKey then
            for i, row in ipairs(filtered) do
                if row.key == self.selectedKey then idx = i break end
            end
        end
        self.list:setSelected(idx, true)
    end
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
    RZUI.Window.prerender(self)

    if self.searchEntry then
        local current = self.searchEntry:getText() or ""
        if current ~= self.lastSearchText then
            self.lastSearchText = current
            self:applyFilter()
        end
    end
end

function RankingZ_AdminWindow:render()
    if self.isCollapsed then
        RZUI.Window.render(self)
        return
    end

    local innerX = PAD

    D.text(self, RankingZ.txt("UI_RankingZ_Admin_Search_Label", "Buscar jogador:"), innerX, self.searchLabelY,
        "label", "meta")

    if #(self.filteredStats or {}) == 0 then
        local message = self.waiting
            and RankingZ.txt("UI_RankingZ_Admin_Loading", "Carregando jogadores...")
            or RankingZ.txt("UI_RankingZ_Admin_Empty", "Nenhum jogador encontrado.")
        D.text(self, message, self.width / 2, self.listY + math.floor(self.listH / 2) - 6, "dim", "body", "center")
    end

    local selectedText = self.selectedUsername
        and (RankingZ.txt("UI_RankingZ_Admin_Selected", "Selecionado:") .. " " .. tostring(self.selectedUsername))
        or RankingZ.txt("UI_RankingZ_Admin_None_Selected", "Selecione um jogador na lista.")
    D.text(self, D.truncate(selectedText, self.width - PAD * 2, "meta"), innerX, self.selectedLabelY, "text", "meta")

    D.text(self, RankingZ.txt("UI_RankingZ_Admin_Kills_Label", "Zumbis mortos"), innerX, self.killsLabelY,
        "label", "meta")
    local colW = math.floor((self.width - PAD * 2 - GAP) / 2)
    D.text(self, RankingZ.txt("UI_RankingZ_Admin_Hours_Label", "Horas vividas"), innerX + colW + GAP, self.hoursLabelY,
        "label", "meta")

    if self.statusText then
        -- Success/error is a STATE colour and the text itself says which one it is.
        local color = self.statusIsError and "bad" or "good"
        D.text(self, D.truncate(self.statusText, self.width - PAD * 2, "meta"), innerX, self.statusY, color, "meta")
    end

    RZUI.Window.render(self)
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
