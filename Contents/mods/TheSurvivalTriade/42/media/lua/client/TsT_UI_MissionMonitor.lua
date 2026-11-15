-- ============================================================
-- TsT_UI_MissionMonitor.lua - Compact active mission HUD
-- Mod: The Survival Triade | Build 42
-- ============================================================

require "ISUI/ISPanel"
require "ISUI/ISContextMenu"

TsT = TsT or {}
TsT.MissionMonitor = TsT.MissionMonitor or {}

local PANEL_W = 286
local PANEL_MIN_H = 104
local PANEL_PAD = 10
local PANEL_RIGHT_PAD = 24
local PANEL_TOP_RATIO = 0.34
local HEADER_H = 52
local ROW_MIN_H = 66
local ROW_PAD_TOP = 7
local ROW_PAD_BOTTOM = 10
local TEXT_GAP = 3
local BAR_TOP_GAP = 7
local ROW_GAP = 6
local ICON_SIZE = 22
local BAR_H = 7
local FONT_TITLE = UIFont.Small
local FONT_BODY = UIFont.Small
local FONT_META = UIFont.Small

local HEADER_H_COMPACT = 24
local PANEL_MIN_H_COMPACT = 56
local ROW_MIN_H_COMPACT = 28
local ROW_PAD_TOP_COMPACT = 4
local ROW_PAD_BOTTOM_COMPACT = 4
local BAR_TOP_GAP_COMPACT = 4

-- Tab strip shown only while more than one mission is being tracked (a normal
-- mission and a daily can run at the same time).
local TAB_H = 20
local TAB_H_COMPACT = 16
local TAB_GAP = 2

local C_GOLD = { r = 0.95, g = 0.80, b = 0.20 }
local C_TEXT = { r = 0.88, g = 0.88, b = 0.84 }
local C_MUTED = { r = 0.58, g = 0.58, b = 0.60 }
local C_RED = { r = 0.82, g = 0.18, b = 0.10 }
local C_ORANGE = { r = 1.00, g = 0.56, b = 0.10 }
local C_GREEN = { r = 0.20, g = 0.78, b = 0.24 }

TsT_MissionMonitor = ISPanel:derive("TsT_MissionMonitor")
TsT_MissionMonitor.instance = nil

local function txt(key, fallback)
    if getText and key then
        local value = getText(key)
        if value and value ~= "" and value ~= key then return value end
    end
    return fallback
end

local function ellipsizeText(text, font, maxWidth)
    text = tostring(text or "")
    local tm = getTextManager()
    if tm:MeasureStringX(font, text) <= maxWidth then return text end
    local suffix = "..."
    while #text > 0 and tm:MeasureStringX(font, text .. suffix) > maxWidth do
        text = text:sub(1, #text - 1)
    end
    return text .. suffix
end

local function fontHeight(font, text)
    local ok, h = pcall(function() return getTextManager():MeasureStringY(font or FONT_BODY, text or "ABC") end)
    if ok and h and h > 0 then return h end
    return 16
end

local function clamp(value, minValue, maxValue)
    return math.max(minValue, math.min(maxValue, value))
end

local function stripTrailingColon(text)
    return (tostring(text or ""):gsub("%s*:%s*$", ""))
end

local function defaultCompact()
    local player = getPlayer()
    if player and TsT.getModData then
        local pos = TsT.getModData(player)
        return pos ~= nil and pos.monitorCompact == true
    end
    return false
end

local function defaultPosition()
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local player = getPlayer()
    if player and TsT.getModData then
        local pos = TsT.getModData(player)
        local saved = pos and pos.monitorPosition or nil
        if type(saved) == "table" and saved.x ~= nil and saved.y ~= nil then
            return tonumber(saved.x) or 0, tonumber(saved.y) or 0
        end
    end
    return sw - PANEL_W - PANEL_RIGHT_PAD, math.floor(sh * PANEL_TOP_RATIO)
end

local function progressColor(current, required)
    current = tonumber(current) or 0
    required = math.max(tonumber(required) or 0, 1)
    if current >= required then return C_GREEN end
    if current <= 0 then return C_RED end
    return C_ORANGE
end

local function drawItemIcon(target, itemType, x, y, size)
    local tex = itemType and TsT.getItemIconTexture and TsT.getItemIconTexture(itemType) or nil
    if tex then
        target:drawTextureScaled(tex, x, y, size, size, 1)
        return
    end
    target:drawRect(x, y, size, size, 0.48, 0.10, 0.10, 0.12)
    target:drawRectBorder(x, y, size, size, 0.55, 0.36, 0.36, 0.38)
end

local function getRowHeight(row, compact)
    if compact then
        local textH = fontHeight(FONT_BODY, row and row.title or "")
        return math.max(ROW_MIN_H_COMPACT, ROW_PAD_TOP_COMPACT + textH + BAR_TOP_GAP_COMPACT + BAR_H + ROW_PAD_BOTTOM_COMPACT)
    end
    local textH = fontHeight(FONT_BODY, row and row.title or "")
        + TEXT_GAP
        + fontHeight(FONT_BODY, row and row.status or "")
    if row and row.meta then
        textH = textH + TEXT_GAP + fontHeight(FONT_META, row.meta)
    end
    return math.max(ROW_MIN_H, ROW_PAD_TOP + textH + BAR_TOP_GAP + BAR_H + ROW_PAD_BOTTOM)
end

-- Which tracked mission the monitor is currently showing. Module-local so the
-- choice survives the panel being rebuilt / re-shown.
local selectedEntry = 1

-- Every mission being tracked right now: the normal active mission and the
-- held daily can both be running, so this returns a list instead of just the
-- first one it finds (which is why the daily used to be invisible here).
local function getActiveMissionEntries(player)
    local entries = {}
    if not player or not TsT.getModData then return entries end
    local pos = TsT.getModData(player)
    if not pos then return entries end

    if pos.activeMission and TsT.getMissionById then
        local mission = TsT.getMissionById(pos.activeMission)
        if mission then
            table.insert(entries, {
                mission = mission,
                missionData = pos.activeMissionData or {},
                tabLabel = txt("UI_TsT_MissionMonitor_TabMission", "Missao"),
            })
        end
    end

    -- The daily can be held on any specialization now, so scan for it instead
    -- of only looking at the focus specialization.
    if TsT.getActiveDailyContext then
        local _, pathData, mission = TsT.getActiveDailyContext(pos)
        if mission then
            table.insert(entries, {
                mission = mission,
                missionData = pathData.activeDailyMissionData or {},
                tabLabel = txt("UI_TsT_MissionMonitor_TabDaily", "Diaria"),
            })
        end
    end

    return entries
end

local function getSelectedEntry(player)
    local entries = getActiveMissionEntries(player)
    if #entries == 0 then return nil, entries end
    if selectedEntry < 1 or selectedEntry > #entries then selectedEntry = 1 end
    return entries[selectedEntry], entries
end

local function getMissionKillProgress(player, missionData)
    if type(missionData) ~= "table" then return 0 end
    return tonumber(missionData.killsRealizados) or 0
end

local function buildObjectiveRows(player, mission, missionData)
    local rows = {}
    missionData = missionData or {}
    if not player or not mission or not mission.objectives then return rows end

    if (mission.type == "KILL" or mission.type == "MIXED") and mission.objectives.kills then
        local required = tonumber(mission.objectives.kills) or 0
        local kills = getMissionKillProgress(player, missionData)
        -- Kills tied to a zone (objectives.zone): name it, and say how far it is.
        local zoneMeta = nil
        if TsT.getMissionZone and TsT.getMissionZone(mission) then
            zoneMeta = TsT.getMissionZoneName(mission) or txt("UI_TsT_Zone_Unnamed", "zona marcada")
            if TsT.ZoneMarker and TsT.ZoneMarker.getDistanceText then
                zoneMeta = zoneMeta .. " | " .. TsT.ZoneMarker.getDistanceText(mission)
            end
        end
        -- A hunt (objectives.killTarget = "npc") counts hostile NPCs, not zombies.
        if TsT.getMissionKillTarget and TsT.getMissionKillTarget(mission) == "npc" then
            local huntText = txt("UI_TsT_Hunt_Meta", "NPCs hostis")
            zoneMeta = zoneMeta and (huntText .. " | " .. zoneMeta) or huntText
        end
        table.insert(rows, {
            title = txt("UI_TsT_Objective_Kill", "Elimine: "),
            status = tostring(math.min(kills, required)) .. "/" .. tostring(required),
            meta = zoneMeta,
            current = math.min(kills, required),
            required = required,
            color = progressColor(kills, required),
            itemType = nil,
        })
    end

    if (mission.type == "LOOT" or mission.type == "MIXED") and mission.objectives.items then
        local inv = player:getInventory()
        for _, req in ipairs(mission.objectives.items) do
            local progress = TsT.getMissionItemObjectiveProgress(missionData, req, inv)
            local displayItemType = TsT.getObjectiveDisplayItemType and TsT.getObjectiveDisplayItemType(req) or req.name
            table.insert(rows, {
                title = ellipsizeText(TsT.getItemDisplayName(displayItemType), FONT_BODY, PANEL_W - PANEL_PAD * 2 - ICON_SIZE - 24),
                status = txt("UI_TsT_Objective_Deliver", "Entregue: ") .. tostring(progress.delivered) .. "/" .. tostring(progress.required),
                meta = txt("UI_TsT_Label_OnHand", "Com voce: ") .. tostring(progress.available),
                current = progress.delivered,
                required = progress.required,
                color = progressColor(progress.delivered, progress.required),
                itemType = displayItemType,
            })
        end
    end

    return rows
end

function TsT_MissionMonitor:new(x, y)
    local o = ISPanel:new(x, y, PANEL_W, PANEL_MIN_H)
    setmetatable(o, self)
    self.__index = self
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o._dragging = false
    o._hasMoved = false
    o.compact = defaultCompact()
    return o
end

function TsT_MissionMonitor:setCompact(value)
    value = value == true
    if self.compact == value then return end
    self.compact = value
    if isClient() then
        local player = getPlayer()
        if player then
            sendClientCommand(player, "TsT", "saveMonitorCompact", { compact = value })
            local pos = TsT.getModData and TsT.getModData(player) or nil
            if pos then pos.monitorCompact = value end
        end
    end
end

function TsT_MissionMonitor:onToggleCompact()
    self:setCompact(not self.compact)
end

function TsT_MissionMonitor:onRightMouseUp(x, y)
    local context = ISContextMenu.get(self.playerNum or 0, self:getX() + x, self:getY() + y)
    local label = self.compact
        and txt("UI_TsT_MissionMonitor_Expand", "Expandir interface")
        or txt("UI_TsT_MissionMonitor_Compact", "Reduzir interface")
    context:addOption(label, self, TsT_MissionMonitor.onToggleCompact)
end

function TsT_MissionMonitor:onMouseDown(x, y)
    self._dragging = true
    self._hasMoved = false
    return true
end

function TsT_MissionMonitor:onMouseMove(dx, dy)
    if not self._dragging then return end
    self:setX(self:getX() + dx)
    self:setY(self:getY() + dy)
    if math.abs(dx) + math.abs(dy) > 0 then self._hasMoved = true end
    self:clampToScreen()
end

function TsT_MissionMonitor:onMouseMoveOutside(dx, dy)
    if not self._dragging then return end
    self:onMouseMove(dx, dy)
end

-- A press that did not move the panel counts as a click: if it landed on a tab,
-- switch the tracked mission. Dragging keeps working untouched.
function TsT_MissionMonitor:tabAt(x, y)
    for _, r in ipairs(self._tabRects or {}) do
        if x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h then
            return r.index
        end
    end
    return nil
end

function TsT_MissionMonitor:onMouseUp(x, y)
    local moved = self._hasMoved
    self._dragging = false
    if not moved then
        local index = self:tabAt(x, y)
        if index then
            selectedEntry = index
            self._hasMoved = false
            return true
        end
    end
    if moved and isClient() then
        local player = getPlayer()
        if player then
            sendClientCommand(player, "TsT", "saveMonitorPosition", { x = self:getX(), y = self:getY() })
            local pos = TsT.getModData and TsT.getModData(player) or nil
            if pos then pos.monitorPosition = { x = self:getX(), y = self:getY() } end
        end
    end
    return true
end

function TsT_MissionMonitor:onMouseUpOutside(x, y)
    self._dragging = false
    if self._hasMoved and isClient() then
        local player = getPlayer()
        if player then
            sendClientCommand(player, "TsT", "saveMonitorPosition", { x = self:getX(), y = self:getY() })
            local pos = TsT.getModData and TsT.getModData(player) or nil
            if pos then pos.monitorPosition = { x = self:getX(), y = self:getY() } end
        end
    end
    return true
end

function TsT_MissionMonitor:clampToScreen()
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    self:setX(clamp(self:getX(), 0, math.max(0, sw - self:getWidth())))
    self:setY(clamp(self:getY(), 0, math.max(0, sh - self:getHeight())))
end

function TsT_MissionMonitor:prerender()
    self:clampToScreen()
end

function TsT_MissionMonitor:render()
    local player = getPlayer()
    local entry, entries = getSelectedEntry(player)
    if not entry then return end
    local mission, missionData = entry.mission, entry.missionData

    local compact = self.compact == true
    local rows = buildObjectiveRows(player, mission, missionData)
    local rowsHeight = 0
    for i, row in ipairs(rows) do
        rowsHeight = rowsHeight + getRowHeight(row, compact)
        if i < #rows then rowsHeight = rowsHeight + ROW_GAP end
    end
    local headerH = compact and HEADER_H_COMPACT or HEADER_H
    local minH = compact and PANEL_MIN_H_COMPACT or PANEL_MIN_H
    -- The tab strip only takes space when there is more than one mission.
    local tabsH = (#entries > 1) and ((compact and TAB_H_COMPACT or TAB_H) + 4) or 0
    local h = tabsH + headerH + rowsHeight + PANEL_PAD + 2
    self:setHeight(math.max(minH + tabsH, h))

    self:drawRect(0, 0, self:getWidth(), self:getHeight(), 0.82, 0.03, 0.03, 0.04)
    self:drawRectBorder(0, 0, self:getWidth(), self:getHeight(), 0.52, 0.42, 0.42, 0.46)

    -- Tab strip. Rects are cached for onMouseUp's hit test, so a click that did
    -- not drag the panel switches tracked mission instead.
    self._tabRects = nil
    if #entries > 1 then
        local tabH = compact and TAB_H_COMPACT or TAB_H
        local usableW = self:getWidth() - PANEL_PAD * 2
        local tabW = math.floor((usableW - TAB_GAP * (#entries - 1)) / #entries)
        local rects = {}
        for i, e in ipairs(entries) do
            local tx = PANEL_PAD + (i - 1) * (tabW + TAB_GAP)
            local isSel = (i == selectedEntry)
            if isSel then
                self:drawRect(tx, 2, tabW, tabH, 0.85, 0.18, 0.16, 0.08)
                self:drawRectBorder(tx, 2, tabW, tabH, 0.90, C_GOLD.r, C_GOLD.g, C_GOLD.b)
            else
                self:drawRect(tx, 2, tabW, tabH, 0.55, 0.09, 0.09, 0.10)
                self:drawRectBorder(tx, 2, tabW, tabH, 0.45, 0.40, 0.40, 0.44)
            end
            local label = ellipsizeText(e.tabLabel, FONT_META, tabW - 8)
            local lw = getTextManager():MeasureStringX(FONT_META, label)
            local ly = 2 + math.floor((tabH - fontHeight(FONT_META, label)) / 2)
            local c = isSel and C_GOLD or C_MUTED
            self:drawText(label, tx + math.floor((tabW - lw) / 2), ly, c.r, c.g, c.b, 1, FONT_META)
            table.insert(rects, { x = tx, y = 2, w = tabW, h = tabH, index = i })
        end
        self._tabRects = rects
    end

    local top = tabsH
    if compact then
        self:drawText(ellipsizeText(TsT.getMissionTitle(mission), FONT_TITLE, self:getWidth() - PANEL_PAD * 2), PANEL_PAD, top + 6, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_TITLE)
    else
        self:drawText(txt("UI_TsT_MissionMonitor_Title", "Missao Ativa"), PANEL_PAD, top + 8, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_TITLE)
        self:drawText(ellipsizeText(TsT.getMissionTitle(mission), FONT_BODY, self:getWidth() - PANEL_PAD * 2), PANEL_PAD, top + 25, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
    end

    local y = tabsH + headerH
    for _, row in ipairs(rows) do
        local rowH = getRowHeight(row, compact)

        if compact then
            self:drawRect(PANEL_PAD, y, self:getWidth() - PANEL_PAD * 2, rowH, 0.36, 0.07, 0.07, 0.08)

            local textX = PANEL_PAD + 6
            local label = stripTrailingColon(row.title or "") .. ": " .. tostring(row.current or 0) .. "/" .. tostring(row.required or 0)
            local textMaxW = self:getWidth() - textX - PANEL_PAD - 6
            self:drawText(ellipsizeText(label, FONT_BODY, textMaxW), textX, y + ROW_PAD_TOP_COMPACT, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)

            local barX = textX
            local barY = y + rowH - BAR_H - ROW_PAD_BOTTOM_COMPACT
            local barW = self:getWidth() - barX - PANEL_PAD - 6
            local pct = 0
            if row.required and row.required > 0 then pct = clamp(row.current / row.required, 0, 1) end
            self:drawRect(barX, barY, barW, BAR_H, 0.50, 0.12, 0.12, 0.13)
            if pct > 0 then
                self:drawRect(barX, barY, math.max(2, math.floor(barW * pct)), BAR_H, 0.88, row.color.r, row.color.g, row.color.b)
            end
        else
            self:drawRect(PANEL_PAD, y, self:getWidth() - PANEL_PAD * 2, rowH, 0.42, 0.07, 0.07, 0.08)
            self:drawRectBorder(PANEL_PAD, y, self:getWidth() - PANEL_PAD * 2, rowH, 0.22, 0.70, 0.70, 0.72)

            local textX = PANEL_PAD + 8
            if row.itemType then
                drawItemIcon(self, row.itemType, PANEL_PAD + 6, y + 5, ICON_SIZE)
                textX = PANEL_PAD + 6 + ICON_SIZE + 7
            end

            local titleY = y + ROW_PAD_TOP
            local statusY = titleY + fontHeight(FONT_BODY, row.title or "") + TEXT_GAP
            local metaY = statusY
            local textMaxW = self:getWidth() - textX - PANEL_PAD - 6

            self:drawText(ellipsizeText(row.title or "", FONT_BODY, textMaxW), textX, titleY, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
            self:drawText(ellipsizeText(row.status or "", FONT_BODY, textMaxW), textX, statusY, row.color.r, row.color.g, row.color.b, 1, FONT_BODY)
            if row.meta then
                metaY = statusY + fontHeight(FONT_BODY, row.status or "") + TEXT_GAP
                self:drawText(ellipsizeText(row.meta, FONT_META, textMaxW), textX, metaY, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_META)
            end

            local barX = textX
            local lastTextY = row.meta and metaY or statusY
            local lastTextH = row.meta and fontHeight(FONT_META, row.meta) or fontHeight(FONT_BODY, row.status or "")
            local barY = math.min(y + rowH - BAR_H - ROW_PAD_BOTTOM, lastTextY + lastTextH + BAR_TOP_GAP)
            local barW = self:getWidth() - barX - PANEL_PAD - 6
            local pct = 0
            if row.required and row.required > 0 then pct = clamp(row.current / row.required, 0, 1) end
            self:drawRect(barX, barY, barW, BAR_H, 0.50, 0.12, 0.12, 0.13)
            if pct > 0 then
                self:drawRect(barX, barY, math.max(2, math.floor(barW * pct)), BAR_H, 0.88, row.color.r, row.color.g, row.color.b)
            end
        end

        y = y + rowH + ROW_GAP
    end
end

function TsT.MissionMonitor.hasActiveMission()
    return #getActiveMissionEntries(getPlayer()) > 0
end

function TsT.MissionMonitor.isEnabled()
    return TsT.MissionMonitor.enabled == true
end

function TsT.MissionMonitor.setEnabled(enabled)
    TsT.MissionMonitor.enabled = enabled == true
    TsT.MissionMonitor.refreshVisibility()
end

function TsT.MissionMonitor.toggle()
    TsT.MissionMonitor.setEnabled(not TsT.MissionMonitor.isEnabled())
end

function TsT.MissionMonitor.refreshVisibility()
    local shouldShow = TsT.MissionMonitor.enabled == true and TsT.MissionMonitor.hasActiveMission()
    if shouldShow then
        if not TsT_MissionMonitor.instance or not TsT_MissionMonitor.instance.javaObject then
            local x, y = defaultPosition()
            local ui = TsT_MissionMonitor:new(x, y)
            ui:initialise()
            ui:addToUIManager()
            TsT_MissionMonitor.instance = ui
        end
        local savedX, savedY = defaultPosition()
        TsT_MissionMonitor.instance:setX(savedX)
        TsT_MissionMonitor.instance:setY(savedY)
        TsT_MissionMonitor.instance:clampToScreen()
        TsT_MissionMonitor.instance:setVisible(true)
    elseif TsT_MissionMonitor.instance and TsT_MissionMonitor.instance.javaObject then
        TsT_MissionMonitor.instance:removeFromUIManager()
        TsT_MissionMonitor.instance = nil
    end
end

local function onCreatePlayer()
    TsT.MissionMonitor.refreshVisibility()
end

local function onGameStart()
    TsT.MissionMonitor.refreshVisibility()
end

Events.OnCreatePlayer.Add(onCreatePlayer)
Events.OnGameStart.Add(onGameStart)

print("[TsT] TsT_UI_MissionMonitor.lua carregado.")
