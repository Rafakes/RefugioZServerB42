-- ============================================================
-- TsT_UI_FishingEvent.lua - HUD icon for the admin-controlled global fishing
-- tournament
-- Mod: The Survival Triade | Build 42
--
-- Talks to the server through module "TsT_Fishing" (see TsT_FishingEvent.lua)
-- but does NOT depend on it to decide whether the icon exists. Removing this
-- file, its server counterpart and the TsT_FishingIcon.png texture fully
-- removes the feature.
--
-- Structure is a straight clone of TsT_UI_WeekendEvent.lua (same lifecycle,
-- same drag/dock behaviour, same info-panel/tabs shape) with kills swapped
-- for kg of fish caught, plus one addition: a "cycle record" line for the
-- single biggest fish landed this cycle, which the kill challenge has no
-- equivalent of.
--
-- Including the connect-time sync retry that keeps the icon from silently
-- never appearing on join (startSyncRetry, bottom of this file).
-- ============================================================

require "ISUI/ISPanel"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "TsT_UI_Style"
require "TsT_UI_EventInfo"

local S = TsT_Style
local E = TsT_EventInfo

local MODULE = "TsT_Fishing"
local ICON_SIZE = 44
local BOX_W = 190
local BOX_H = 44
local GAP = 8
-- Vertical spacing kept between this widget and whichever icon it docks on
-- top of (the Weekend challenge icon when it is showing, otherwise the
-- mission HUD icon - see getDockRect below).
local DOCK_GAP = 8
local HIDDEN_Y = -1000

local INFO_W = E.W
local INFO_H = 320
local PANEL_PAD = E.PAD
local PANEL_GAP = 12
local SECTION_PAD = 12
local SECTION_GAP = 8
local BAR_H = 8
local ITEM_ICON_SIZE = 28
local TAB_TOP_GAP = 8
local TAB_H = 24

local FONT_SECTION = S.font.title
local FONT_BODY = S.font.body

local C_BG = S.c.bg
local C_BORDER = S.c.border
local C_GOLD = S.c.gold
local C_TITLE = S.c.title
local C_GREEN = S.c.green
local C_TEXT = S.c.text
local C_MUTED = S.c.muted
local C_BLUE = S.c.accent

local openInfoPanel
local requestSync
local requestRanking

-- True once the server has answered at least one RequestSync this session.
-- See startSyncRetry below - same connect-time race as TsT_UI_WeekendEvent.
local syncReceived = false

local TsT_FishingIcon = ISPanel:derive("TsT_FishingIcon")
local widget = nil
local iconTexture = nil
local savedIconPos = nil

local FishingState = {
    active = false,
    completed = false,
    progress = 0,
    goal = 60,
    title = "Torneio de Pesca",
    description = "",
    rewardDescription = "",
    rewardItems = {},
    timeLimitHours = 0,
    timeRemaining = 0,
    minWeightForReward = 0,
    claimWindowHours = 48,
    -- { username, species, weightKg, lengthCm } or nil - biggest single fish
    -- landed this cycle, across every contributor, one per metric (a longer
    -- fish is not necessarily the heaviest one, and vice versa).
    cycleRecordWeight = nil,
    cycleRecordLength = nil,
    topContributors = {},
    totalContributors = 0,
    selfRank = nil,
    selfWeightKg = 0,
    selfCatches = 0,
}

local function shouldShow()
    return FishingState.active == true
end

local function halo(player, text, r, g, b)
    if player and player.HaloText then
        player:HaloText(text, r or 255, g or 255, b or 255)
    end
end

local function fontHeight(font)
    local ok, h = pcall(function() return getTextManager():MeasureStringY(font or FONT_BODY, "ABC") end)
    if ok and h and h > 0 then return h end
    return 16
end

local function wrapText(text, font, maxWidth)
    local tm = getTextManager()
    local lines = {}
    local current = nil
    for word in tostring(text or ""):gmatch("%S+") do
        local candidate = current and (current .. " " .. word) or word
        if current and tm:MeasureStringX(font, candidate) > maxWidth then
            table.insert(lines, current)
            current = word
        else
            current = candidate
        end
    end
    if current then table.insert(lines, current) end
    return lines
end

local function ellipsizeText(text, font, maxWidth)
    text = tostring(text or "")
    font = font or FONT_BODY
    local tm = getTextManager()
    if tm:MeasureStringX(font, text) <= maxWidth then return text end
    local suffix = "..."
    while #text > 0 and tm:MeasureStringX(font, text .. suffix) > maxWidth do
        text = text:sub(1, #text - 1)
    end
    return text .. suffix
end

local function formatDuration(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    if h > 0 then return h .. "h" .. string.format("%02d", m) .. "m" end
    return m .. "m"
end

local function formatKg(value)
    return string.format("%.2f", tonumber(value) or 0)
end

local function saveIconPosition(icon)
    savedIconPos = { x = icon:getX(), y = icon:getY() }
    local player = getPlayer()
    if player and isClient() then
        sendClientCommand(player, MODULE, "SaveIconPos", { x = savedIconPos.x, y = savedIconPos.y })
    end
end

function TsT_FishingIcon:new()
    local sw = getCore():getScreenWidth()
    local w = ICON_SIZE + GAP + BOX_W
    local o = ISPanel:new((sw - w) / 2, 10, w, ICON_SIZE)
    setmetatable(o, self)
    self.__index = self
    o.moveWithMouse = false
    o._dragging = false
    o._hasMoved = false
    o.background = false
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    return o
end

function TsT_FishingIcon:clampToScreen()
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    self:setX(math.max(0, math.min(sw - self:getWidth(), self:getX())))
    self:setY(math.max(0, math.min(sh - ICON_SIZE, self:getY())))
end

-- Docks above the Weekend challenge icon when it is currently showing, so the
-- two never overlap; falls back to the mission HUD icon otherwise (Weekend
-- inactive, or its UI file not installed at all).
local function getDockRect()
    if TsT and TsT.WeekendUI and TsT.WeekendUI.getIconRect then
        local x, y = TsT.WeekendUI.getIconRect()
        if x then return x, y end
    end
    if TsT and TsT.Client and TsT.Client.getHUDIconRect then
        local x, y = TsT.Client.getHUDIconRect()
        if x then return x, y end
    end
    return nil
end

-- Where the icon sits when there is nothing to dock onto (neither the Weekend
-- icon nor the mission HUD icon exists yet this frame). Used INSTEAD of
-- bailing out of prerender, which left the panel at HIDDEN_Y - invisible for
-- the rest of the session even with a tournament running. Same reasoning and
-- same layout as fallbackPosition in TsT_UI_WeekendEvent.lua, one icon-row
-- higher so the two do not land on top of each other.
local FALLBACK_CHAT_GAP = 12

local function fallbackPosition(width)
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local stack = FALLBACK_CHAT_GAP + ICON_SIZE + (DOCK_GAP + ICON_SIZE) * 2
    local x, y
    if ISChat and ISChat.instance then
        x = ISChat.instance:getX()
        y = ISChat.instance:getY() - stack
    else
        x, y = 15, sh - 400 - stack
    end
    return math.max(0, math.min(sw - width, x)), math.max(0, math.min(sh - ICON_SIZE, y))
end

function TsT_FishingIcon:prerender()
    -- Re-raise on the hidden -> shown edge only: anything opened while this
    -- icon was parked off-screen is above it in the z-order, and repositioning
    -- alone would bring it back underneath. Mirrors TsT_UI_WeekendEvent.lua.
    local show = shouldShow()
    if self._shown ~= show then
        self._shown = show
        if show then self:bringToTop() end
    end

    if not show then
        if self:getY() ~= HIDDEN_Y then self:setY(HIDDEN_Y) end
        return
    end

    if self._dragging then return end

    if savedIconPos then
        if self:getX() ~= savedIconPos.x then self:setX(savedIconPos.x) end
        if self:getY() ~= savedIconPos.y then self:setY(savedIconPos.y) end
        self:clampToScreen()
        return
    end

    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local dockX, dockY = getDockRect()
    local x, y
    if dockX then
        x = math.max(0, math.min(sw - self:getWidth(), dockX))
        y = math.max(0, math.min(sh - ICON_SIZE, dockY - ICON_SIZE - DOCK_GAP))
    else
        x, y = fallbackPosition(self:getWidth())
    end
    if self:getX() ~= x then self:setX(x) end
    if self:getY() ~= y then self:setY(y) end
end

function TsT_FishingIcon:render()
    if not shouldShow() then return end

    local completed = FishingState.completed
    local borderColor = completed and S.c.green or S.c.gold

    S.hudBox(self, 0, 0, ICON_SIZE, ICON_SIZE, borderColor)
    if iconTexture == nil then
        iconTexture = getTexture("media/textures/UI/TsT_FishingIcon.png") or false
    end
    if iconTexture then
        self:drawTextureScaled(iconTexture, 2, 2, ICON_SIZE - 4, ICON_SIZE - 4, 1)
    else
        self:drawTextCentre("PESCA", ICON_SIZE / 2, ICON_SIZE / 2 - 8, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, S.font.body)
    end

    local boxX = ICON_SIZE + GAP
    S.hudBox(self, boxX, 0, BOX_W, BOX_H, borderColor)

    local title = completed and "Concluido!" or (FishingState.title or "Torneio de Pesca")
    title = ellipsizeText(title, S.font.body, BOX_W - 8)
    self:drawTextCentre(title, boxX + BOX_W / 2, 4, borderColor.r, borderColor.g, borderColor.b, 1, S.font.body)
    -- goal <= 0 means "sem meta" (see TsT_FishingEvent.lua's applyConfig) -
    -- there is nothing to show a fraction of, so this just reports the
    -- running total instead of a fake "/ 0 kg".
    local line = (FishingState.goal or 0) > 0
        and (formatKg(FishingState.progress) .. " / " .. tostring(FishingState.goal) .. " kg")
        or (formatKg(FishingState.progress) .. " kg pescados")
    self:drawTextCentre(line, boxX + BOX_W / 2, 22, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, S.font.body)
end

function TsT_FishingIcon:onMouseDown(x, y)
    if not shouldShow() then return end
    self:bringToTop()
    self._dragging = true
    self._hasMoved = false
    return true
end

function TsT_FishingIcon:onMouseMove(dx, dy)
    if not self._dragging then return end
    if math.abs(dx) + math.abs(dy) > 0 then self._hasMoved = true end
    self:setX(self:getX() + dx)
    self:setY(self:getY() + dy)
    self:clampToScreen()
end

function TsT_FishingIcon:onMouseMoveOutside(dx, dy)
    if self._dragging then self:onMouseMove(dx, dy) end
end

function TsT_FishingIcon:onMouseUp(x, y)
    local moved = self._hasMoved
    self._dragging = false
    self._hasMoved = false
    if not shouldShow() then return end
    if moved then
        saveIconPosition(self)
    else
        openInfoPanel()
    end
    return true
end

function TsT_FishingIcon:onMouseUpOutside(x, y)
    local moved = self._hasMoved
    self._dragging = false
    self._hasMoved = false
    if moved then saveIconPosition(self) end
end

-- ------------------------------------------------------------
-- Info panel: what the event is, what the reward is, where it stands.
-- ------------------------------------------------------------

local TsT_FishingInfo = S.WindowBase:derive("TsT_FishingInfo")
TsT_FishingInfo.instance = nil

function TsT_FishingInfo:new(x, y, w, h)
    local o = S.newWindow(self, x, y, w, h, FishingState.title or "Torneio de Pesca")
    o.activeTab = "info"
    return o
end

function TsT_FishingInfo:createChildren()
    S.baseCreateChildren(self)

    local window = self
    local function setTab(tab)
        window.activeTab = tab
        window:updateTabStyles()
        if tab == "ranking" then requestRanking() end
    end

    self.tabInfoBtn, self.tabRankingBtn = E.makeTabs(self, function() setTab("info") end, function() setTab("ranking") end)

    self:updateTabStyles()
end

function TsT_FishingInfo:updateTabStyles()
    local function style(btn, active)
        if not btn then return end
        S.tabButton(btn, S.c.brand, active)
    end
    style(self.tabInfoBtn, self.activeTab ~= "ranking")
    style(self.tabRankingBtn, self.activeTab == "ranking")
end

-- record.species may already come pre-dressed with its own length suffix
-- (e.g. "Robalo Grande - 32cm" - see TsT_FishingEvent.lua's fishLabel), so the
-- length is only appended when it's not already in there.
local function recordWhat(record)
    local species = tostring(record.species or "Peixe")
    local lengthTxt = ""
    if record.lengthCm and not string.find(species, tostring(record.lengthCm) .. "cm", 1, true) then
        lengthTxt = " - " .. tostring(record.lengthCm) .. "cm"
    end
    return species .. lengthTxt .. "  (" .. formatKg(record.weightKg) .. " kg)"
end

-- Body drawn by TsT_UI_EventInfo.lua (compact cards shared by every event).
function TsT_FishingInfo:render()
    S.WindowBase.render(self)
    -- Janela recolhida (sem o alfinete, mouse fora): o jogo para de desenhar texto e
    -- retangulos, mas nao as texturas, e os icones dos cartoes ficavam soltos na tela.
    if self.isCollapsed then return end
    local st = FishingState
    local y = E.top(self)

    if self.activeTab == "ranking" then
        local rows = {}
        for _, c in ipairs(st.topContributors or {}) do
            table.insert(rows, { name = c.username,
                value = formatKg(c.weightKg) .. " kg  (" .. tostring(c.catches or 0) .. ")" })
        end
        y = E.rankingCard(self, y, {
            title = "MAIORES PESCADORES (KG)", icon = "trophy", rows = rows,
            empty = "Ninguem pescou ainda neste ciclo.",
            selfRank = st.selfRank, total = st.totalContributors,
            selfValue = formatKg(st.selfWeightKg or 0) .. " kg  (" .. tostring(st.selfCatches or 0) .. ")",
            selfEmpty = "Voce ainda nao pontuou neste ciclo.",
        })
    else
        -- goal <= 0 means "sem meta" (see TsT_FishingEvent.lua's applyConfig):
        -- no fraction, no bar; the cycle closes by time limit or admin stop.
        local goal = st.goal or 0
        local hasGoal = goal > 0
        local progress = hasGoal and math.min(st.progress or 0, goal) or (st.progress or 0)
        y = E.progressCard(self, y, {
            icon = "scale",
            value = formatKg(progress) .. " kg",
            goal = hasGoal and ("/ " .. tostring(goal) .. " kg") or "pescados",
            frac = hasGoal and (progress / goal) or nil,
            completed = st.completed,
            timeRemaining = ((st.timeLimitHours or 0) > 0) and (st.timeRemaining or 0) or nil,
            self = st.selfRank and ("Voce: " .. formatKg(st.selfWeightKg or 0) .. " kg  -  #" .. tostring(st.selfRank)
                .. " de " .. tostring(st.totalContributors or st.selfRank)) or nil,
            note = (not hasGoal) and "Sem meta de peso: vale pelo ranking ate o torneio encerrar." or nil,
        })

        local records = {}
        if st.cycleRecordWeight then
            table.insert(records, { icon = "scale", label = "Mais pesado",
                who = tostring(st.cycleRecordWeight.username or "?"), what = recordWhat(st.cycleRecordWeight) })
        end
        if st.cycleRecordLength then
            table.insert(records, { icon = "chart", label = "Mais comprido",
                who = tostring(st.cycleRecordLength.username or "?"), what = recordWhat(st.cycleRecordLength) })
        end
        y = E.recordsCard(self, y, "RECORDES DO CICLO", records)

        y = E.rulesCard(self, y, {
            description = st.description,
            reward = st.rewardDescription,
            requirement = ((st.minWeightForReward or 0) > 0)
                and ("Minimo de " .. formatKg(st.minWeightForReward) .. " kg pessoais neste ciclo para receber a premiacao.") or nil,
        })
        y = E.rewardsCard(self, y, st.rewardItems, st.claimWindowHours, "torneio")
    end

    E.finish(self, y)
    self.title = st.title or "Torneio de Pesca"
end

function TsT_FishingInfo:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    TsT_FishingInfo.instance = nil
end

openInfoPanel = function()
    if TsT_FishingInfo.instance and TsT_FishingInfo.instance.javaObject then
        TsT_FishingInfo.instance:close()
        return
    end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local ui = TsT_FishingInfo:new(math.floor((sw - INFO_W) / 2), math.floor((sh - INFO_H) / 2), INFO_W, INFO_H)
    ui:initialise()
    ui:addToUIManager()
    ui:bringToTop()
    TsT_FishingInfo.instance = ui
    requestSync()
    -- the progress card shows the player's own position too
    requestRanking()
end

-- With the kit's HUD bar (RZUI.HudDock) this event shows as one icon in the shared bar
-- (state outline, progress strip, title and count in the tooltip) instead of the
-- floating icon + box above; see TsT_Style.dockEvent.
local dockedId = nil

local function ensureWidget()
    if dockedId then return end
    if S.dockEvent({
        id = "tst_fishing", order = 120,
        texture = "media/textures/UI/TsT_FishingIcon.png", fallback = "PESCA",
        visible = shouldShow,
        completed = function() return FishingState.completed == true end,
        title = function() return FishingState.title or "Torneio de Pesca" end,
        line = function()
            return (FishingState.goal or 0) > 0
                and (formatKg(FishingState.progress) .. " / " .. tostring(FishingState.goal) .. " kg")
                or (formatKg(FishingState.progress) .. " kg pescados")
        end,
        progress = function() return FishingState.progress, FishingState.goal end,
        onClick = function() openInfoPanel() end,
    }) then
        dockedId = "tst_fishing"
        return
    end
    if widget and widget.javaObject then return end
    widget = TsT_FishingIcon:new()
    widget:initialise()
    widget:addToUIManager()
    widget:bringToTop()
end

-- Lets TsT_UI_DeliveryEvent.lua dock above this icon while it is showing.
TsT.FishingUI = TsT.FishingUI or {}
function TsT.FishingUI.getIconRect()
    if dockedId then
        if not shouldShow() then return nil end
        return RZUI.HudDock.getItemRect(dockedId)
    end
    if not (shouldShow() and widget) then return nil end
    return widget:getX(), widget:getY(), ICON_SIZE, ICON_SIZE
end

local function applyState(args)
    FishingState.active = args.active == true
    FishingState.completed = args.completed == true
    FishingState.progress = tonumber(args.progress) or 0
    FishingState.goal = tonumber(args.goal) or FishingState.goal
    FishingState.title = args.title or FishingState.title
    FishingState.description = args.description or FishingState.description
    FishingState.rewardDescription = args.rewardDescription or FishingState.rewardDescription
    FishingState.rewardItems = args.rewardItems or {}
    FishingState.timeLimitHours = tonumber(args.timeLimitHours) or 0
    FishingState.timeRemaining = tonumber(args.timeRemaining) or 0
    FishingState.minWeightForReward = tonumber(args.minWeightForReward) or 0
    FishingState.claimWindowHours = tonumber(args.claimWindowHours) or FishingState.claimWindowHours
    FishingState.cycleRecordWeight = args.cycleRecordWeight
    FishingState.cycleRecordLength = args.cycleRecordLength

    local pos = args.iconPos
    if pos and pos.x ~= nil and pos.y ~= nil then
        savedIconPos = { x = tonumber(pos.x) or 0, y = tonumber(pos.y) or 0 }
    end
end

local function onServerCommand(module, command, args)
    if module ~= MODULE then return end
    args = args or {}
    if command == "Sync" then
        syncReceived = true
        applyState(args)
        return
    end
    if command == "RankingSync" then
        FishingState.topContributors = args.topContributors or {}
        FishingState.totalContributors = tonumber(args.totalContributors) or 0
        FishingState.selfRank = tonumber(args.selfRank)
        FishingState.selfWeightKg = tonumber(args.selfWeightKg) or 0
        FishingState.selfCatches = tonumber(args.selfCatches) or 0
        return
    end
    if command == "Announce" then
        halo(getPlayer(), args.msg or "", args.r, args.g, args.b)
        return
    end
end

requestSync = function()
    local player = getPlayer()
    if not player then return end
    if isClient() then
        sendClientCommand(player, MODULE, "RequestSync", {})
    end
end

-- Same connect-time race as TsT_UI_WeekendEvent.lua: sync is pull-only and
-- the server only re-broadcasts on a state change, so one lost request at
-- OnCreatePlayer meant no icon for the whole session. Retry until an answer
-- arrives, then stop.
local SYNC_RETRY_TICKS = 120   -- ~2s between attempts at 60fps
local SYNC_RETRY_LIMIT = 15    -- give up after ~30s
local retryTicks = 0
local retryCount = 0
local retryRunning = false
local onSyncRetryTick

onSyncRetryTick = function()
    if syncReceived or retryCount >= SYNC_RETRY_LIMIT then
        Events.OnTick.Remove(onSyncRetryTick)
        retryRunning = false
        return
    end
    retryTicks = retryTicks + 1
    if retryTicks < SYNC_RETRY_TICKS then return end
    retryTicks = 0
    retryCount = retryCount + 1
    requestSync()
end

local function startSyncRetry()
    -- Single player has no server to answer, so there is nothing to retry.
    if not isClient() then return end
    if retryRunning or syncReceived then return end
    retryTicks = 0
    retryCount = 0
    retryRunning = true
    Events.OnTick.Add(onSyncRetryTick)
end

requestRanking = function()
    local player = getPlayer()
    if not player then return end
    if isClient() then
        sendClientCommand(player, MODULE, "RequestRanking", {})
    end
end

Events.OnServerCommand.Add(onServerCommand)
Events.OnCreatePlayer.Add(function()
    ensureWidget()
    requestSync()
    startSyncRetry()
end)
Events.OnGameStart.Add(function()
    ensureWidget()
    requestSync()
    startSyncRetry()
end)

print("[TsT] TsT_UI_FishingEvent.lua carregado.")
