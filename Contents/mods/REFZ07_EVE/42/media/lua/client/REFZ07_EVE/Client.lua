-- ============================================================
-- REFZ07_EVE/Client.lua - Janela de EVENTOS do Refugio Z (resgates diarios,
-- calendario, atualizacoes e configuracoes) + entrada no menu ESC.
--
-- Visual: kit do servidor (RZ_UIKit). Base escura neutra, cantos arredondados,
-- vermelho so em detalhe (linha do titulo, aba ativa, cartao selecionado,
-- contorno do botao primario, marcador de evento). Verde/amarelo so como
-- estado e sempre junto de icone + texto. Nenhuma cor/fonte literal aqui:
-- tudo vem de RZUI.T. Ilustracoes das recompensas vem do kit (RZUI.Art,
-- media/ui/RZUI/art/rewards/); arte que so este mod tem fica em
-- media/ui/REFZ07_EVE/Rewards/ e e usada quando o kit nao tem o nome.
--
-- Rede, cooldown, calendario e menu ESC sao os mesmos de antes da migracao:
-- so o desenho e a montagem dos widgets mudaram.
--
-- Duas trilhas na aba Resgates: os 7 dias (DailyRewards) em cima e, abaixo, o
-- resgate de 30 dias (MonthlyRewards), que so libera depois do 7o dia. Quem
-- decide a trilha do proximo resgate e o servidor (snapshot.track).
--
-- Dependencia SOFT do RZ_UIKit (so cliente), como o RankingZ: sem o kit a
-- janela nao existe (o servidor e o aviso de login no chat seguem normais).
-- ============================================================

require "REFZ07_EVE/Shared"
require "ISUI/ISLabel"

local M = REFZ07_EVE
M.UIKIT_ID = "RZ_UIKit"

-- nil = nao da para saber (tenta mesmo assim). A checagem vem ANTES do require:
-- um require que falha marca o mod com [ERRORS] mesmo dentro de pcall.
local function isModActive(modId)
    if not getActivatedMods then return nil end
    local ok, result = pcall(function()
        local mods = getActivatedMods()
        if not mods then return nil end
        for i = 0, mods:size() - 1 do
            if mods:get(i) == modId then return true end
        end
        return false
    end)
    if not ok then return nil end
    return result
end

if isModActive(M.UIKIT_ID) ~= false then
    pcall(require, "RZUI/Window")
    pcall(require, "RZUI/TabBar")
    pcall(require, "RZUI/Button")
    pcall(require, "RZUI/List")
    pcall(require, "RZUI/Icons")
    pcall(require, "RZUI/Toast")
    pcall(require, "RZUI/Art")
end

if not (RZUI and RZUI.Window and RZUI.TabBar and RZUI.Button and RZUI.List and RZUI.Icons) then
    print("[REFZ07_EVE] RZ_UIKit nao esta ativo: janela de EVENTOS desativada (o servidor continua normal).")
    return
end

local T = RZUI.T
local D = RZUI.Draw
local I = RZUI.Icons
local floor, max, min = math.floor, math.max, math.min

local function tr(key, ...)
    return getText("UI_REFZ07_" .. key, ...)
end

local state = {
    nextDay = 1, campaign = 1, remaining = 0, campaignLength = 7, adminBypass = false, completed = false,
    monthly = { nextDay = 1, completed = false, length = 0 },
    preferences = { loginNotice = true, eventNotice = true, escBadge = true },
    mutedEvents = {},
}
local receivedAt = 0 -- os.time() when `state` was last refreshed from the server.
local hasSyncedOnce = false

-- Last notice sent by the server, echoed inside the panel. The Say bubble on
-- its own sits behind the open window, so a refused or failed claim looks
-- exactly like nothing happening at all.
local notice = { message = nil, ok = true, at = 0 }
local NOTICE_VISIBLE_SECONDS = 12

local function send(command, args)
    local player = getPlayer()
    if not player then return end
    if isClient() then
        sendClientCommand(player, M.MOD_ID, command, args or {})
    else
        -- Exercise the same server command handler in singleplayer.
        triggerEvent("OnClientCommand", M.MOD_ID, command, player, args or {})
    end
end

local function monthlyLength()
    return #(M.MonthlyRewards or {})
end

-- Track the next claim comes from: "daily" | "monthly" | nil (nothing left).
-- The server sends it; an older server (no `track` field) only has the 7 days.
local function currentTrack()
    if state.track == "daily" or state.track == "monthly" then return state.track end
    if state.allCompleted == true then return nil end
    if state.completed ~= true then return "daily" end
    if monthlyLength() > 0 and not (state.monthly and state.monthly.completed) then return "monthly" end
    return nil
end

local function trackNextDay(track)
    if track == "monthly" then return (state.monthly and tonumber(state.monthly.nextDay)) or 1 end
    return state.nextDay or 1
end

local function rewardFor(track, day)
    if track == "monthly" then return M.getMonthlyReward(day) end
    return M.getReward(day)
end

-- Nothing left to claim on either track.
local function campaignFinished()
    return currentTrack() == nil
end

-- Ticks the last known cooldown down locally between server polls, so the
-- panel doesn't need to be reopened to see the timer move.
local function effectiveRemaining()
    if campaignFinished() then return 0 end
    if state.adminBypass then return 0 end
    local elapsed = os.time() - (receivedAt or os.time())
    return max(0, (state.remaining or 0) - elapsed)
end

local function claimAvailable()
    return (effectiveRemaining() <= 0 or state.adminBypass) and not campaignFinished()
end

-- ===================== calendar date helpers =====================

local function safeTime(spec)
    local ok, t = pcall(os.time, spec)
    if ok then return t end
    return nil
end

local function daysInMonth(year, month)
    local nextMonth, nextYear = month % 12 + 1, (month == 12 and year + 1 or year)
    local t = safeTime({ year = nextYear, month = nextMonth, day = 1, hour = 12 })
    if not t then return 30 end
    local ok, d = pcall(os.date, "%d", t - 86400)
    return (ok and tonumber(d)) or 30
end

local function weekdayOfFirst(year, month)
    local t = safeTime({ year = year, month = month, day = 1, hour = 12 })
    if not t then return 1 end
    local ok, w = pcall(os.date, "%w", t)
    return (ok and tonumber(w) or 0) + 1 -- 1=Sunday..7=Saturday
end

local function todayParts()
    local ok, t = pcall(os.date, "*t")
    if ok and t then return t end
    return { year = 2026, month = 1, day = 1 }
end

local function dateKey(year, month, day)
    return string.format("%04d-%02d-%02d", year, month, day)
end

-- An event covers startsAt..endsAt; endsAt is optional and defaults to a
-- single-day event. Guarded against a bad config describing a huge span.
local MAX_EVENT_DAYS = 90

local function eventDays(event)
    local startEpoch = M.parseIso8601(event.startsAt)
    if not startEpoch then return {} end
    local endEpoch = M.parseIso8601(event.endsAt) or startEpoch
    if endEpoch < startEpoch then endEpoch = startEpoch end
    local okStart, s = pcall(os.date, "*t", startEpoch)
    local okEnd, e = pcall(os.date, "*t", endEpoch)
    if not okStart or not okEnd then return {} end
    -- Step from midday to midday: a daylight-saving shift can make a calendar
    -- day 23 or 25 hours long, which would skip or repeat a day at midnight.
    local cursor = safeTime({ year = s.year, month = s.month, day = s.day, hour = 12 })
    local last = safeTime({ year = e.year, month = e.month, day = e.day, hour = 12 })
    if not cursor or not last then return {} end
    local days = {}
    while cursor <= last and #days < MAX_EVENT_DAYS do
        local ok, dt = pcall(os.date, "*t", cursor)
        if not ok then break end
        days[#days + 1] = { year = dt.year, month = dt.month, day = dt.day }
        cursor = cursor + 86400
    end
    return days
end

-- Epoch the event stops being "current"; falls back to its start.
local function eventEndEpoch(event)
    return M.parseIso8601(event.endsAt) or M.parseIso8601(event.startsAt)
end

-- Banner of the agenda card. An explicit `banner` (ini) wins; otherwise the
-- event's `category` (sent by other mods, e.g. TheSurvivalTriade), then a guess
-- from the title, then the kind. Art: gen_event_banners.py.
local BANNER_DIR = "media/ui/REFZ07_EVE/Events/"
local CATEGORY_ALIASES = { kills = "zumbis", zombies = "zumbis", fishing = "pesca", delivery = "entrega", bandidos = "npc", npchunt = "npc" }

local function eventCategory(event)
    local cat = event.category and string.lower(tostring(event.category)) or nil
    if cat then return CATEGORY_ALIASES[cat] or cat end
    local text = string.upper(tostring(event.title or "") .. " " .. tostring(event.id or ""))
    if text:find("KILL") or text:find("ZUMBI") or text:find("ABATE") or text:find("HORDA") then return "zumbis" end
    if text:find("BANDID") or text:find("CACADA") or text:find("NPC") then return "npc" end
    if text:find("PESCA") then return "pesca" end
    if text:find("ENTREGA") or text:find("SUPRIMENTO") then return "entrega" end
    if text:find("XP") then return "xp" end
    return (event.kind == "aviso") and "aviso" or "evento"
end

local bannerCache = {}

local function loadTexture(path)
    if bannerCache[path] == nil then bannerCache[path] = getTexture(path) or false end
    return bannerCache[path] or nil
end

local function eventBanner(event)
    if event.banner and event.banner ~= "" then
        local tex = loadTexture(tostring(event.banner))
        if tex then return tex end
    end
    return loadTexture(BANNER_DIR .. "banner_" .. eventCategory(event) .. ".png")
        or loadTexture(BANNER_DIR .. "banner_evento.png")
end

local function eventsForMonth(events, year, month)
    local map = {}
    for _, event in ipairs(events or {}) do
        for _, d in ipairs(eventDays(event)) do
            if d.year == year and d.month == month then
                map[d.day] = map[d.day] or {}
                table.insert(map[d.day], event)
            end
        end
    end
    return map
end

local function eventsOnDate(events, key)
    local y, mo, d = tostring(key or ""):match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
    if not y then return {} end
    y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
    local list = {}
    for _, event in ipairs(events or {}) do
        for _, span in ipairs(eventDays(event)) do
            if span.year == y and span.month == mo and span.day == d then
                list[#list + 1] = event
                break
            end
        end
    end
    return list
end

local function formatDateLabel(key)
    local y, mo, d = tostring(key or ""):match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
    if not y then return tostring(key or "") end
    return d .. "/" .. mo .. "/" .. y
end

-- ===================== text helpers (kit fonts) =====================

local function lineH(font)
    return T.fontH[font or "body"] + 3
end

-- Wraps on word boundaries, then clips every produced line to the box: a single
-- word wider than the box has no boundary to wrap at and would otherwise bleed
-- over the card border.
local function wrapIntoLines(text, width, font, maxLines)
    local words, line, lines = {}, "", {}
    maxLines = max(1, maxLines or 1)
    for word in tostring(text or ""):gmatch("%S+") do table.insert(words, word) end
    for _, word in ipairs(words) do
        local candidate = line == "" and word or (line .. " " .. word)
        if D.textW(candidate, font) > width and line ~= "" then
            table.insert(lines, line); line = word
            if #lines >= maxLines then break end
        else
            line = candidate
        end
    end
    if #lines < maxLines and line ~= "" then table.insert(lines, line) end
    -- Last visible line got cut short: mark it so callers know text is missing.
    if #lines == maxLines and line ~= lines[maxLines] and line ~= "" then
        lines[maxLines] = lines[maxLines] .. "..."
    end
    for index = 1, #lines do lines[index] = D.truncate(lines[index], width, font) end
    return lines
end

local function drawLines(ui, lines, x, y, color, font, align)
    local lh = lineH(font)
    for index, value in ipairs(lines) do D.text(ui, value, x, y + (index - 1) * lh, color, font, align) end
    return #lines * lh
end

-- Icon + text on one line; returns the width used. `align` = "left" | "center".
local function iconText(ui, icon, text, x, y, color, font, align, maxW)
    font = font or "body"
    local fh = T.fontH[font]
    local isz = 16
    local gap = T.space.xs
    if maxW then text = D.truncate(text, max(8, maxW - isz - gap), font) end
    local w = isz + gap + D.textW(text, font)
    if align == "center" then x = floor(x - w / 2) end
    I.draw(ui, icon, x, y + floor((fh - isz) / 2), isz, color)
    D.text(ui, text, x + isz + gap, y, color, font)
    return w
end

local function chipWidth(text, icon)
    return D.textW(text, "body") + 2 * T.space.sm + (icon and (16 + T.space.xs) or 0)
end

local CHIP_H = T.snap(T.fontH.body + 4)

-- "WaterBottleFull" -> "Water Bottle Full": lets item type names wrap/fit
-- on word boundaries instead of overflowing as one unbreakable token.
local function humanizeItemName(itemType)
    local name = tostring(itemType or ""):gsub("^[%w_]+%.", ""):gsub("_", " ")
    return (name:gsub("(%l)(%u)", "%1 %2"))
end

local function scriptItem(itemType)
    if type(itemType) ~= "string" or itemType == "" then return nil end
    local ok, item = pcall(function() return getScriptManager():FindItem(itemType) end)
    if ok then return item end
    return nil
end

-- Resolves the texture for one item type, or nil when the item's mod isn't
-- installed (a voucher without Server Shop, say). Asks the item's own script
-- for its icon instead of guessing a texture name from the item type.
local function itemTexture(itemType)
    local item = scriptItem(itemType)
    if item then
        local okTex, tex = pcall(function() return item:getNormalTexture() end)
        if okTex and tex then return tex end
    end
    if type(itemType) ~= "string" or itemType == "" then return nil end
    return getTexture("Item_" .. tostring(itemType):gsub("^Base%.", ""))
end

-- Translated item name from the script (B42 display names), falling back to the
-- humanized type when the item's mod isn't installed on this client.
local function itemDisplayName(itemType)
    local item = scriptItem(itemType)
    if item then
        local ok, name = pcall(function() return item:getDisplayName() end)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return humanizeItemName(itemType)
end

-- ===================== reward art =====================

-- Art lives in the kit (RZUI.Art "rewards/<name>"). This folder only keeps
-- art the kit doesn't have (kit_survival.png) and anything a server owner
-- drops in for a custom `icon`.
local REWARD_ART_DIR = "media/ui/REFZ07_EVE/Rewards/"

-- Item type -> art name, used when the reward has no `icon` of its own (a
-- server-side REFZ07_EVE.ini written before the art existed, say). The kit's
-- RZUI.Art.items table is asked first; this is the fallback without it.
local REWARD_ART = {
    ["Base.Money"] = "dinheiro.png",
    ["Base.Crowbar"] = "pe_de_cabra.png",
    ["Base.TinnedBeans"] = "feijao.png",
    ["Base.Axe"] = "machado.png",
}

local function itemArtName(itemType)
    if not itemType then return nil end
    local kitName = RZUI.Art and RZUI.Art.forItem and RZUI.Art.forItem(itemType)
    if kitName then return (kitName:gsub("^rewards/", "")) .. ".png" end
    return REWARD_ART[itemType]
end

local KIND_ICON = { bundle = "gift", item = "backpack", voucher = "ticket", vehicle = "car" }
local KIND_KEY = { bundle = "Kind_bundle", item = "Kind_item", voucher = "Kind_voucher", vehicle = "Kind_vehicle" }

local function kindLabel(reward)
    return tr(KIND_KEY[reward.kind] or "Kind_item")
end

local texCache = {}
local function cachedTexture(path)
    local t = texCache[path]
    if t == nil then
        t = getTexture(path) or false
        texCache[path] = t
    end
    return t or nil
end

local function rewardArtName(reward)
    if reward.icon then return tostring(reward.icon) end
    if reward.kind == "voucher" then
        return (tonumber(reward.zPoints) or 0) >= 200 and "voucher_200.png" or "voucher_100.png"
    end
    if reward.kind == "vehicle" then return "veiculo.png" end
    local byItem = itemArtName(reward.item)
    if byItem then return byItem end
    if reward.kind == "bundle" then
        for _, entry in ipairs(reward.items or {}) do
            byItem = itemArtName(entry.item)
            if byItem then return byItem end
        end
    end
    return nil
end

-- "dinheiro.png" -> kit (rewards/dinheiro) first, then this mod's folder.
local function artTexture(name)
    local base = tostring(name):gsub("%.png$", "")
    local tex = RZUI.Art and RZUI.Art.get and RZUI.Art.get("rewards/" .. base)
    if tex then return tex end
    return cachedTexture(REWARD_ART_DIR .. base .. ".png")
end

local function rewardIcon(reward)
    local name = rewardArtName(reward)
    if name then
        local tex = artTexture(name)
        if tex then return tex end
    end
    local direct = itemTexture(reward.item)
    if direct then return direct end
    for _, entry in ipairs(reward.items or {}) do
        local tex = itemTexture(entry.item)
        if tex then return tex end
    end
    return artTexture("presente")
end

-- Draws a texture fitted (aspect kept) and centred in a square box.
local function drawFitted(ui, tex, x, y, size, alpha)
    if not tex then return end
    local tw = tex.getWidth and tex:getWidth() or size
    local th = tex.getHeight and tex:getHeight() or size
    if not tw or tw <= 0 then tw = size end
    if not th or th <= 0 then th = size end
    local s = size / max(tw, th)
    local w, h = floor(tw * s), floor(th * s)
    ui:drawTextureScaled(tex, x + floor((size - w) / 2), y + floor((size - h) / 2), w, h, alpha or 1, 1, 1, 1)
end

local function trackDone(track)
    if track == "monthly" then return state.monthly and state.monthly.completed == true end
    return state.completed == true
end

-- Per-day status shared by the cards and the detail panel.
-- returns key ("received" | "available" | "countdown" | "locked"), text, color, icon
local function dayStatus(day, track)
    track = track or "daily"
    if day < trackNextDay(track) or trackDone(track) then
        return "received", tr("Status_Received"), "label", "check"
    end
    if track == currentTrack() and day == trackNextDay(track) then
        if claimAvailable() then return "available", tr("Status_Available"), "good", "gift" end
        return "countdown", M.formatDuration(effectiveRemaining()), "warn", "clock"
    end
    return "locked", tr("Status_Locked"), "dim", "lock"
end

-- ===================== window =====================

REFZ07_EVE_UI = RZUI.Window:derive("REFZ07_EVE_UI")
local UI = REFZ07_EVE_UI

local TABS = {
    { id = "daily", key = "Tab_Daily", icon = "gift" },
    { id = "calendar", key = "Tab_Calendar", icon = "calendar" },
    { id = "updates", key = "Tab_Updates", icon = "megaphone" },
    { id = "settings", key = "Tab_Settings", icon = "gear" },
}

function UI:new(x, y, width, height)
    local o = RZUI.Window.new(self, x, y, width, height, tr("Title"))
    o.activeTab = "daily"
    o.selectedTrack = "daily"
    o.selectedDay = 1
    local today = todayParts()
    o.calYear, o.calMonth = today.year, today.month
    o.selectedDate = nil
    o.claimPending = false
    return o
end

-- Geometry shared by every tab: content card under the tab bar, a right-hand
-- detail column and the left work area. Everything that draws or hit-tests
-- reads these numbers, so nothing drifts when the font size changes.
function UI:metrics()
    local cx, cy, cw, ch = self:contentRect()
    local m = { cx = cx, cy = cy, cw = cw, ch = ch }
    m.scale = max(1, min(1.6, T.fontH.body / 14))
    m.cardY = cy + T.btnH
    m.cardH = ch - T.btnH
    m.ix = cx + T.pad
    m.iy = m.cardY + T.pad
    m.iw = cw - 2 * T.pad
    m.ih = m.cardH - 2 * T.pad
    m.detailW = max(260, floor(m.iw * 0.32))
    m.detailX = m.ix + m.iw - m.detailW
    m.leftW = m.iw - m.detailW - T.space.lg
    m.claimH = T.snap(T.btnH + 8)
    m.claimY = m.iy + m.ih - T.pad - m.claimH
    return m
end

function UI:createChildren()
    RZUI.Window.createChildren(self)
    local m = self:metrics()

    self.tabBar = RZUI.TabBar:new(m.cx, m.cy, m.cw)
    local tabs = {}
    for _, tab in ipairs(TABS) do tabs[#tabs + 1] = { id = tab.id, label = tr(tab.key), icon = tab.icon } end
    self.tabBar:setTabs(tabs)
    self.tabBar:setOnChange(self, function(target, id) target:selectTab(id) end)
    self.tabBar:setActive(self.activeTab, true)
    self:addChild(self.tabBar)

    self.claimButton = RZUI.Button:new(0, 0, 10, m.claimH, tr("Claim"), self, UI.onClaim, { kind = "primary", icon = "gift" })
    self:addChild(self.claimButton)

    -- Calendar month navigation.
    self.calPrevButton = RZUI.Button:new(0, 0, T.btnH, T.btnH, "", self, function(target) target:shiftMonth(-1) end,
        { kind = "ghost", icon = "chevron_left" })
    self.calPrevButton.tooltip = tr("Cal_PrevMonth")
    self:addChild(self.calPrevButton)
    self.calNextButton = RZUI.Button:new(0, 0, T.btnH, T.btnH, "", self, function(target) target:shiftMonth(1) end,
        { kind = "ghost", icon = "chevron_right" })
    self.calNextButton.tooltip = tr("Cal_NextMonth")
    self:addChild(self.calNextButton)
    self.calTodayButton = RZUI.Button:new(0, 0, 10, T.btnH, tr("Cal_Today"), self, function(target) target:goToToday() end,
        { icon = "calendar" })
    self:addChild(self.calTodayButton)

    -- Updates: virtual list (wheel, scrollbar), read only.
    self.updatesList = RZUI.List:new(0, 0, 10, 10)
    self.updatesList.rowH = T.snap(T.pad + CHIP_H + T.space.xs + 2 * lineH("body") + T.space.sm)
    self.updatesList:setSelectable(false)
    self.updatesList:setBackground("content")
    self.updatesList:setEmptyText(tr("Upd_Empty"))
    self.updatesList:setRowRenderer(UI.renderUpdateRow)
    self:addChild(self.updatesList)

    -- Admin-only (settings tab).
    self.reloadButton = RZUI.Button:new(0, 0, 10, T.btnH, tr("Admin_Reload"), self, function() send(M.Commands.ReloadConfig) end,
        { icon = "refresh" })
    self.resetButton = RZUI.Button:new(0, 0, 10, T.btnH, tr("Admin_Reset"), self, function() send(M.Commands.ResetRewards) end,
        { kind = "danger", icon = "trash" })
    self.claimAllButton = RZUI.Button:new(0, 0, 10, T.btnH, tr("Admin_ClaimAll"), self, function() send(M.Commands.ClaimAllRewards) end,
        { icon = "gift" })
    for _, button in ipairs({ self.reloadButton, self.resetButton, self.claimAllButton }) do
        button:setWidth(D.textW(button.title, "body") + 16 + T.space.xs + 2 * T.space.lg)
        button:setVisible(false)
        self:addChild(button)
    end

    self:applyLayout()
    self:refresh()
end

function UI:applyLayout()
    local m = self:metrics()
    if self.claimButton then
        self.claimButton:setX(m.detailX + T.pad)
        self.claimButton:setY(m.claimY)
        self.claimButton:setWidth(m.detailW - 2 * T.pad)
        self.claimButton:setHeight(m.claimH)
    end
    if self.calPrevButton then
        local monthW = max(D.textW("SETEMBRO 8888", "section") + 2 * T.space.lg, 160)
        self.calMonthX, self.calMonthW = m.ix + T.btnH + T.space.xs, monthW
        self.calPrevButton:setX(m.ix); self.calPrevButton:setY(m.iy)
        self.calNextButton:setX(self.calMonthX + monthW + T.space.xs); self.calNextButton:setY(m.iy)
        self.calTodayButton:setX(self.calNextButton:getX() + T.btnH + T.space.sm); self.calTodayButton:setY(m.iy)
        self.calTodayButton:setWidth(D.textW(self.calTodayButton.title, "body") + 16 + T.space.xs + 2 * T.space.lg)
    end
    if self.updatesList then
        local top = m.iy + T.fontH.section + T.space.md
        self.updatesList:setX(m.ix); self.updatesList:setY(top)
        self.updatesList:setWidth(m.iw); self.updatesList:setHeight(m.iy + m.ih - top)
    end
end

function UI:selectTab(id)
    -- Com o RZ_Agenda ativo o calendario mora la (eventos oficiais + dos jogadores num lugar so):
    -- a aba abre a Agenda e esta janela fica na aba em que estava.
    if id == "calendar" and RZAgenda and RZAgenda.openWindow and RZAgenda_Window then
        if self.tabBar then self.tabBar:setActive(self.activeTab, true) end
        RZAgenda.openWindow("calendar")
        return
    end
    self.activeTab = id
    if self.tabBar and self.tabBar:getActive() ~= id then self.tabBar:setActive(id, true) end
    self:refresh()
end

function UI:shiftMonth(delta)
    self.calMonth = self.calMonth + delta
    if self.calMonth < 1 then self.calMonth = 12; self.calYear = self.calYear - 1
    elseif self.calMonth > 12 then self.calMonth = 1; self.calYear = self.calYear + 1 end
    self:refresh()
end

function UI:goToToday()
    local today = todayParts()
    self.calYear, self.calMonth = today.year, today.month
    self.selectedDate = dateKey(today.year, today.month, today.day)
    self:refresh()
end

function UI:isSelectedCurrent()
    local track = currentTrack()
    return track ~= nil and self.selectedTrack == track and self.selectedDay == trackNextDay(track)
end

function UI:onClaim()
    if not self.claimPending and self:isSelectedCurrent() and claimAvailable() then
        print("[REFZ07_EVE] client requested claim track=" .. tostring(self.selectedTrack))
        self.claimPending = true
        self:refreshClaimButton()
        send(M.Commands.ClaimDaily, { track = self.selectedTrack })
    end
end

-- Selects a card; `track` defaults to the 7-day row.
function UI:selectDay(track, day)
    self.selectedTrack, self.selectedDay = track or "daily", day
    self:refresh()
end

function UI:refreshClaimButton()
    local b = self.claimButton
    if not b then return end
    b:setVisible(self.activeTab == "daily")
    if self.claimPending then
        b.title, b.enable = tr("Claim_Sending"), false
        b:setKind("neutral"); b:setIcon("clock")
        return
    end
    local status = dayStatus(self.selectedDay, self.selectedTrack)
    local isCurrent = self:isSelectedCurrent()
    local monthlyLocked = self.selectedTrack == "monthly" and currentTrack() == "daily"
    if campaignFinished() then
        b.title, b.tooltip = tr("Claim_CycleDone"), tr("Tip_CycleDone")
        b:setKind("neutral"); b:setIcon("check")
    elseif isCurrent and status == "available" then
        b.title = tr("Claim")
        b.tooltip = state.adminBypass and tr("Tip_Bypass") or tr("Tip_Claim")
        b:setKind("primary"); b:setIcon("gift")
    elseif not isCurrent then
        local received = status == "received"
        b.title = received and tr("Claim_Received") or tr("Claim_Locked")
        b.tooltip = received and tr("Tip_Received") or (monthlyLocked and tr("Tip_MonthlyLocked", tostring(#(M.DailyRewards or {}))) or tr("Tip_Locked"))
        b:setKind("neutral"); b:setIcon(received and "check" or "lock")
    else
        b.title, b.tooltip = tr("Claim_In", M.formatDuration(effectiveRemaining())), tr("Tip_Locked")
        b:setKind("neutral"); b:setIcon("clock")
    end
    b.enable = isCurrent and status == "available"
end

function UI:refresh()
    self:applyLayout()
    if self.tabBar then
        self.tabBar:setBadge("daily", (hasSyncedOnce and claimAvailable()) and 1 or 0)
    end
    self:refreshClaimButton()

    local onCalendar = self.activeTab == "calendar"
    if self.calPrevButton then
        self.calPrevButton:setVisible(onCalendar)
        self.calNextButton:setVisible(onCalendar)
        self.calTodayButton:setVisible(onCalendar)
    end

    if self.updatesList then
        local onUpdates = self.activeTab == "updates"
        self.updatesList:setVisible(onUpdates)
        if self.updatesSource ~= M.Updates then
            self.updatesSource = M.Updates
            self.updatesList:setItems(M.Updates or {}, false)
        end
    end

    local onAdminSettings = self.activeTab == "settings" and state.adminBypass == true
    for _, button in ipairs({ self.reloadButton, self.resetButton, self.claimAllButton }) do
        if button then button:setVisible(onAdminSettings) end
    end
end

function UI:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed then return end
    local m = self:metrics()
    D.fill(self, m.cx, m.cardY, m.cw, m.cardH, "card", "card")
    if self.activeTab == "daily" then self:renderDaily(m)
    elseif self.activeTab == "calendar" then self:renderCalendar(m)
    elseif self.activeTab == "settings" then self:renderSettings(m)
    else self:renderUpdates(m) end
end

function UI:update()
    if RZUI.Window.update then RZUI.Window.update(self) end
    -- Countdown / button state move with the clock even with no server push.
    if self.activeTab == "daily" then self:refreshClaimButton() end
end

-- Last server notice as a banner (icon + text in the state colour); returns
-- the height used so the caller can keep laying out below it.
function UI:drawNotice(x, y, width)
    if not notice.message or notice.message == "" then return 0 end
    if os.time() - (notice.at or 0) > NOTICE_VISIBLE_SECONDS then return 0 end
    local color = notice.ok and "good" or "bad"
    local lines = wrapIntoLines(notice.message, width - 2 * T.pad - 16 - T.space.sm, "body", 3)
    local height = T.snap(#lines * lineH("body") + 2 * T.space.sm)
    D.fill(self, x, y, width, height, "card", color, 0.12)
    D.outline(self, x, y, width, height, "card", color, 0.8)
    I.draw(self, notice.ok and "check" or "warning", x + T.pad, y + T.space.sm, 16, color)
    drawLines(self, lines, x + T.pad + 16 + T.space.sm, y + T.space.sm, "text", "body")
    return height + T.space.sm
end

-- ===================== daily tab =====================

-- Card grid geometry, shared by renderDaily and the mouse hit-test.
function UI:dailyCardLayout(m)
    local count = max(1, #(M.DailyRewards or {}))
    local gap = T.space.sm
    local minW = floor(84 * m.scale)
    local cols = max(1, min(count, floor((m.leftW + gap) / (minW + gap))))
    local rows = math.ceil(count / cols)
    local cardW = floor((m.leftW - gap * (cols - 1)) / cols)
    local labelLines = rows > 1 and 1 or 2
    local art = min(cardW - 2 * T.space.md, T.snap(floor(52 * m.scale)))
    local cardH = T.space.sm + T.fontH.body + T.space.xs + art + T.space.sm + T.fontH.meta + T.space.xs
        + labelLines * lineH("body") + T.space.sm + T.fontH.body + T.space.md
    local cardY = m.iy + T.fontH.section + T.space.xs + CHIP_H + T.space.md
    return { w = cardW, h = cardH, y = cardY, gap = gap, cols = cols, rows = rows, art = art, labelLines = labelLines }
end

-- Progress "n/total" at the right end of a section header.
local function trackProgress(track, total)
    local done = trackDone(track) and total or max(0, min(total, trackNextDay(track) - 1))
    return tostring(done) .. "/" .. tostring(total)
end

-- 30-day grid geometry: header, status line, then the tiles filling what is
-- left of the left column. Shared by the render pass and the tests.
function UI:monthlyLayout(m, L)
    local count = monthlyLength()
    if count == 0 then return nil end
    local gap = T.space.xs
    local top = L.y + L.rows * (L.h + L.gap) + T.space.md
    local gridY = top + T.fontH.section + T.space.xs + CHIP_H + T.space.sm
    local minW = floor(52 * m.scale)
    local cols = max(1, min(count, 10, floor((m.leftW + gap) / (minW + gap))))
    local rows = math.ceil(count / cols)
    local w = floor((m.leftW - gap * (cols - 1)) / cols)
    local minH = T.fontH.meta + 16 + 16 + 3 * T.space.xs
    local h = max(minH, min(floor(w * 1.25),floor((m.iy + m.ih - gridY - gap * (rows - 1)) / rows)))
    local art = max(12, min(w - 2 * T.space.sm, h - T.fontH.meta - 16 - 3 * T.space.xs))
    return { top = top, y = gridY, w = w, h = h, gap = gap, cols = cols, rows = rows, art = art }
end

function UI:renderDaily(m)
    -- header + status line
    D.text(self, tr("Daily_Header", tostring(state.campaign or 1)), m.ix, m.iy, "text", "section")
    local dailyTotal = #(M.DailyRewards or {})
    if dailyTotal > 0 then
        D.text(self, trackProgress("daily", dailyTotal), m.ix + m.leftW, m.iy + floor((T.fontH.section - T.fontH.body) / 2), "dim", "body", "right")
    end
    local sy = m.iy + T.fontH.section + T.space.xs
    local statusText, statusColor, statusIcon
    local showingNotice = notice.message and notice.message ~= "" and os.time() - (notice.at or 0) <= NOTICE_VISIBLE_SECONDS
    if showingNotice then
        -- The server's last word (claim delivered / refused) takes the status
        -- line for a few seconds; the toast says it too.
        statusText, statusColor, statusIcon = notice.message, notice.ok and "good" or "bad", notice.ok and "check" or "warning"
    elseif campaignFinished() then
        statusText, statusColor, statusIcon = tr("Daily_CycleDone"), "label", "check"
    elseif state.adminBypass then
        statusText, statusColor, statusIcon = tr("Daily_AdminBypass"), "warn", "warning"
    elseif effectiveRemaining() <= 0 then
        statusText, statusColor, statusIcon = tr("Daily_AvailableNow"), "good", "gift"
    else
        statusText, statusColor, statusIcon = tr("Daily_AvailableIn", M.formatDuration(effectiveRemaining())), "label", "clock"
    end
    iconText(self, statusIcon, statusText, m.ix, sy + floor((CHIP_H - T.fontH.body) / 2), statusColor, "body", "left", m.leftW)

    local L = self:dailyCardLayout(m)
    local mx, my = self:getMouseX(), self:getMouseY()
    self.dailyHitRegions = {}
    for i, reward in ipairs(M.DailyRewards or {}) do
        local col, row = (i - 1) % L.cols, floor((i - 1) / L.cols)
        local x = m.ix + col * (L.w + L.gap)
        local y = L.y + row * (L.h + L.gap)
        self:renderDayCard(reward, i, x, y, L, mx >= x and mx < x + L.w and my >= y and my < y + L.h)
        self.dailyHitRegions[#self.dailyHitRegions + 1] = { x = x, y = y, w = L.w, h = L.h, day = i, track = "daily" }
    end

    self:renderMonthly(m, L, mx, my)
    self:renderRewardDetail(m)
end

function UI:renderMonthly(m, L, mx, my)
    self.monthlyHitRegions = {}
    local G = self:monthlyLayout(m, L)
    if not G then return end
    local total = monthlyLength()
    D.rect(self, m.ix, G.top - floor(T.space.md / 2), m.leftW, 1, "border", 0.7)
    D.text(self, tr("Monthly_Header", tostring(total)), m.ix, G.top, "text", "section")
    D.text(self, trackProgress("monthly", total), m.ix + m.leftW, G.top + floor((T.fontH.section - T.fontH.body) / 2), "dim", "body", "right")

    local sy = G.top + T.fontH.section + T.space.xs + floor((CHIP_H - T.fontH.body) / 2)
    local track = currentTrack()
    if trackDone("monthly") then
        iconText(self, "check", tr("Monthly_Done", tostring(total)), m.ix, sy, "label", "body", "left", m.leftW)
    elseif track == "daily" then
        iconText(self, "lock", tr("Monthly_Locked", tostring(#(M.DailyRewards or {}))), m.ix, sy, "dim", "body", "left", m.leftW)
    else
        iconText(self, "calendar", tr("Monthly_Running", tostring(trackNextDay("monthly")), tostring(total)), m.ix, sy, "label", "body", "left", m.leftW)
    end

    for i, reward in ipairs(M.MonthlyRewards or {}) do
        local col, row = (i - 1) % G.cols, floor((i - 1) / G.cols)
        local x = m.ix + col * (G.w + G.gap)
        local y = G.y + row * (G.h + G.gap)
        self:renderMonthTile(reward, i, x, y, G, mx >= x and mx < x + G.w and my >= y and my < y + G.h)
        self.monthlyHitRegions[#self.monthlyHitRegions + 1] = { x = x, y = y, w = G.w, h = G.h, day = i, track = "monthly" }
    end
end

-- Small card of the 30-day grid: day number, art and the state icon. The
-- label lives in the detail panel (select the card to read it).
function UI:renderMonthTile(reward, day, x, y, G, hovered)
    local key, statusText, statusColor, statusIcon = dayStatus(day, "monthly")
    local selected = self.selectedTrack == "monthly" and day == self.selectedDay
    D.fill(self, x, y, G.w, G.h, "card", (selected or hovered) and "hover" or "content", (hovered and not selected) and 0.7 or 1)
    if selected then
        D.outline(self, x, y, G.w, G.h, "card", "accent")
    elseif key == "available" then
        D.outline(self, x, y, G.w, G.h, "card", "good", 0.8)
    elseif reward.highlight then
        D.outline(self, x, y, G.w, G.h, "card", "gold", 0.7)
    else
        D.outline(self, x, y, G.w, G.h, "card", "border", 0.8)
    end
    local cx = x + floor(G.w / 2)
    local cy = y + T.space.xs
    D.text(self, tostring(day), cx, cy, key == "available" and "text" or "label", "meta", "center")
    if reward.highlight then I.draw(self, "star", x + G.w - 16 - 2, y + 2, 16, "gold") end
    cy = cy + T.fontH.meta + T.space.xs
    local alpha = (key == "received") and 0.4 or ((key == "locked") and 0.55 or 1)
    drawFitted(self, rewardIcon(reward), x + floor((G.w - G.art) / 2), cy, G.art, alpha)
    local iy = y + G.h - 16 - T.space.xs
    if key == "available" or key == "countdown" then
        -- the claimable card says it in words too; the others are icon-only
        -- (check / lock), the wording is in the detail panel.
        iconText(self, statusIcon, statusText, cx, iy + floor((16 - T.fontH.meta) / 2), statusColor, "meta", "center", G.w - 2 * T.space.xs)
    else
        I.draw(self, statusIcon, cx - 8, iy, 16, key == "received" and "good" or "dim")
    end
end

function UI:renderDayCard(reward, day, x, y, L, hovered)
    local key, statusText, statusColor, statusIcon = dayStatus(day, "daily")
    local selected = self.selectedTrack ~= "monthly" and day == self.selectedDay
    D.fill(self, x, y, L.w, L.h, "card", (selected or hovered) and "hover" or "content", (hovered and not selected) and 0.7 or 1)
    if selected then
        D.outline(self, x, y, L.w, L.h, "card", "accent")
    elseif key == "available" then
        D.outline(self, x, y, L.w, L.h, "card", "good", 0.8)
    else
        D.outline(self, x, y, L.w, L.h, "card", "border")
    end

    local cx, inner = x + floor(L.w / 2), L.w - 2 * T.space.sm
    local cy = y + T.space.sm
    D.text(self, D.truncate(tr("Day", tostring(day)), inner, "body"), cx, cy, key == "available" and "text" or "label", "body", "center")
    cy = cy + T.fontH.body + T.space.xs
    local alpha = (key == "received") and 0.45 or ((key == "locked") and 0.7 or 1)
    drawFitted(self, rewardIcon(reward), x + floor((L.w - L.art) / 2), cy, L.art, alpha)
    if key == "received" then
        I.draw(self, "check", x + floor((L.w + L.art) / 2) - 16, cy + L.art - 16, 16, "good")
    end
    cy = cy + L.art + T.space.sm
    D.text(self, D.truncate(kindLabel(reward), inner, "meta"), cx, cy, "dim", "meta", "center")
    cy = cy + T.fontH.meta + T.space.xs
    drawLines(self, wrapIntoLines(reward.label, inner, "body", L.labelLines), cx, cy, "text", "body", "center")
    iconText(self, statusIcon, statusText, cx, y + L.h - T.space.md - T.fontH.body, statusColor, "meta", "center", inner)
end

function UI:renderRewardDetail(m)
    local track = self.selectedTrack or "daily"
    local reward = rewardFor(track, self.selectedDay) or M.getReward(state.nextDay)
    local x, w = m.detailX, m.detailW
    D.panel(self, x, m.iy, w, m.ih, "card", "content", "border")
    if not reward then return end
    local key, statusText, statusColor, statusIcon = dayStatus(self.selectedDay, track)
    local innerX, innerW = x + T.pad, w - 2 * T.pad
    local centreX = x + floor(w / 2)

    local y = m.iy + T.space.md
    iconText(self, "gift", tr("Detail_Title"), innerX, y, "label", "body", "left", innerW)
    y = y + T.fontH.body + T.space.sm
    D.rect(self, innerX, y, innerW, 1, "border")
    y = y + T.space.md

    -- preview card
    local labelLines = wrapIntoLines(reward.label or tr("Detail_DefaultLabel"), innerW - 2 * T.pad, "body", 2)
    local art = min(innerW - 4 * T.pad, T.snap(floor(96 * m.scale)))
    local previewH = T.space.md + T.fontH.section + T.space.sm + art + T.space.sm + CHIP_H + T.space.sm
        + #labelLines * lineH("body") + T.space.xs + CHIP_H + T.space.md
    D.panel(self, innerX, y, innerW, previewH, "card", "card", key == "available" and "good" or "border")
    local py = y + T.space.md
    local dayTitle = track == "monthly" and tr("Monthly_Day", tostring(self.selectedDay), tostring(monthlyLength())) or tr("Day", tostring(self.selectedDay))
    D.text(self, D.truncate(dayTitle, innerW - 2 * T.pad, "section"), centreX, py, "text", "section", "center")
    if reward.highlight then I.draw(self, "star", innerX + innerW - 16 - T.space.sm, py, 16, "gold") end
    py = py + T.fontH.section + T.space.sm
    drawFitted(self, rewardIcon(reward), centreX - floor(art / 2), py, art, key == "received" and 0.5 or 1)
    py = py + art + T.space.sm
    local kind = kindLabel(reward)
    local kindIcon = KIND_ICON[reward.kind] or "backpack"
    D.chip(self, centreX - floor(chipWidth(kind, kindIcon) / 2), py, kind, "label", kindIcon)
    py = py + CHIP_H + T.space.sm
    py = py + drawLines(self, labelLines, centreX, py, "text", "body", "center") + T.space.xs
    D.chip(self, centreX - floor(chipWidth(statusText, statusIcon) / 2), py, statusText, statusColor, statusIcon)

    -- description and kit contents share the space above the claim button.
    local textY = y + previewH + T.space.md
    local bottom = m.claimY - T.space.md
    local description = reward.description or (reward.kind == "vehicle" and tr("Detail_DefaultVehicle") or tr("Detail_DefaultItem"))
    local descLines = max(1, min(reward.kind == "bundle" and 3 or 4, floor((bottom - textY) / lineH("body"))))
    textY = textY + drawLines(self, wrapIntoLines(description, innerW, "body", descLines), innerX, textY, "label", "body") + T.space.sm

    if reward.kind == "bundle" and type(reward.items) == "table" and textY + T.fontH.body + T.space.sm + lineH("body") <= bottom then
        D.text(self, tr("Detail_KitContents"), innerX, textY, "text", "body")
        textY = textY + T.fontH.body + T.space.xs
        D.accentLine(self, innerX, textY, 24)
        textY = textY + T.space.sm
        local rowH = max(lineH("body"), 18)
        for index, entry in ipairs(reward.items) do
            if textY + rowH > bottom then
                D.text(self, tr("Detail_More", tostring(#reward.items - index + 1)), innerX, textY, "dim", "body")
                break
            end
            local tex = itemTexture(entry.item)
            if tex then self:drawTextureScaled(tex, innerX, textY + floor((rowH - 16) / 2), 16, 16, 1, 1, 1, 1) end
            local amount = tostring(entry.amount or 1) .. "x"
            local ax = innerX + 16 + T.space.sm
            D.text(self, amount, ax, textY + floor((rowH - T.fontH.body) / 2), "dim", "body")
            local nx = ax + D.textW("00x", "body") + T.space.xs
            D.text(self, D.truncate(itemDisplayName(entry.item), innerX + innerW - nx, "body"), nx,
                textY + floor((rowH - T.fontH.body) / 2), "text", "body")
            textY = textY + rowH
        end
    end
end

-- ===================== calendar tab =====================

function UI:calendarLayout(m)
    local gridX = m.ix
    local legendY = m.iy + T.btnH + T.space.md
    local headerY = legendY + CHIP_H + T.space.sm
    local gridY = headerY + T.fontH.meta + T.space.xs
    local gridW = m.leftW
    return gridX, gridY, gridW, headerY, legendY
end

function UI:renderCalendar(m)
    local gridX, gridY, gridW, headerY, legendY = self:calendarLayout(m)
    D.text(self, tr("Month_" .. tostring(self.calMonth)) .. " " .. tostring(self.calYear),
        (self.calMonthX or m.ix) + floor((self.calMonthW or 160) / 2), m.iy + floor((T.btnH - T.fontH.section) / 2),
        "text", "section", "center")

    -- legend: colour is never alone, every marker has its word next to it
    local dot = 8
    local lx = gridX
    local function legend(color, text, outline)
        local ly = legendY + floor((CHIP_H - dot) / 2)
        if outline then D.outline(self, lx, ly, dot, dot, "chip", color) else D.fill(self, lx, ly, dot, dot, "chip", color) end
        D.text(self, text, lx + dot + T.space.xs, legendY + floor((CHIP_H - T.fontH.meta) / 2), "label", "meta")
        lx = lx + dot + T.space.xs + D.textW(text, "meta") + T.space.lg
    end
    legend("accent", tr("Cal_Legend_Event"))
    legend("warn", tr("Cal_Legend_Notice"))
    legend("text", tr("Cal_Legend_Today"), true)

    local cols, rows, cellGap = 7, 6, T.space.xs
    local cellW = floor((gridW - cellGap * (cols - 1)) / cols)
    local availH = m.iy + m.ih - gridY
    local cellH = max(T.fontH.body + 16, floor((availH - cellGap * (rows - 1)) / rows))

    for i = 1, 7 do
        local x = gridX + (i - 1) * (cellW + cellGap)
        D.text(self, tr("Week_" .. tostring(i)), x + floor(cellW / 2), headerY, "dim", "meta", "center")
    end

    local firstWeekday = weekdayOfFirst(self.calYear, self.calMonth)
    local totalDays = daysInMonth(self.calYear, self.calMonth)
    local eventsByDay = eventsForMonth(M.Events, self.calYear, self.calMonth)
    local today = todayParts()
    local todayKey = dateKey(today.year, today.month, today.day)
    local now = os.time()
    local mx, my = self:getMouseX(), self:getMouseY()

    self.calendarHitRegions = {}
    for day = 1, totalDays do
        local slot = firstWeekday - 1 + (day - 1)
        local row, col = floor(slot / cols), slot % cols
        local x = gridX + col * (cellW + cellGap)
        local y = gridY + row * (cellH + cellGap)
        local key = dateKey(self.calYear, self.calMonth, day)
        local dayEvents = eventsByDay[day]
        local isToday = key == todayKey
        local isSelected = key == self.selectedDate
        local hovered = mx >= x and mx < x + cellW and my >= y and my < y + cellH
        -- A day with events gets the lighter "card" surface, so it already stands out before
        -- reading the chips below.
        local baseFill = dayEvents and "card" or "content"
        D.fill(self, x, y, cellW, cellH, "card", (isSelected or hovered) and "hover" or baseFill, (hovered and not isSelected) and 0.8 or 1)
        if isSelected then
            D.outline(self, x, y, cellW, cellH, "card", "accent")
        elseif isToday then
            D.outline(self, x, y, cellW, cellH, "card", "text", 0.8)
        else
            D.outline(self, x, y, cellW, cellH, "card", "border", 0.6)
        end
        D.text(self, tostring(day), x + T.space.sm, y + T.space.xs, (isToday or dayEvents) and "text" or "label", "body")
        if dayEvents then
            -- One chip per event: a 3 px stripe in the kind's colour (red = evento, amber =
            -- aviso; the legend above names them) plus the event title, so the day says WHAT
            -- happens, not just that something does. Ended events fade. When the cell is too
            -- short for all of them, the last line becomes "+N".
            local chipH = T.snap(T.fontH.meta + 4)
            local chipGap = 3
            local chipX, chipW = x + T.space.xs, cellW - 2 * T.space.xs
            local listTop = y + T.space.xs + T.fontH.body + T.space.xs
            -- Thumbnail of the day's featured event (first one still running or ahead,
            -- else the first) between the day number and the chips: the art tells the
            -- kind of event at a glance. Width of the chips, true aspect of the art;
            -- skipped when the cell is too short to keep at least one chip under it.
            local featured = dayEvents[1]
            for _, event in ipairs(dayEvents) do
                local endEpoch = eventEndEpoch(event)
                if not (endEpoch and endEpoch < now) then featured = event; break end
            end
            local banner = eventBanner(featured)
            if banner then
                local tw, th = banner:getWidth(), banner:getHeight()
                local bh = (tw and tw > 0) and floor(chipW * th / tw) or floor(chipW * 0.47)
                if listTop + bh + T.space.xs + chipH <= y + cellH - T.space.xs then
                    local fEnd = eventEndEpoch(featured)
                    local fEnded = fEnd and fEnd < now
                    self:drawTextureScaled(banner, chipX, listTop, chipW, bh, fEnded and 0.4 or 1, 1, 1, 1)
                    D.outline(self, chipX, listTop, chipW, bh, "chip", "border", 0.8)
                    if #dayEvents > 1 then
                        -- event count over the art's corner, so a busy day reads as busy
                        local badge = tostring(#dayEvents)
                        local bw = D.textW(badge, "meta") + 2 * T.space.xs
                        local bx, by = chipX + chipW - bw - 2, listTop + 2
                        D.fill(self, bx, by, bw, chipH, "chip", "content", 0.85)
                        D.text(self, badge, bx + floor(bw / 2), by + floor((chipH - T.fontH.meta) / 2), "text", "meta", "center")
                    end
                    listTop = listTop + bh + T.space.xs
                end
            end
            local fit =max(1, floor((y + cellH - T.space.xs - listTop + chipGap) / (chipH + chipGap)))
            local shown = (#dayEvents > fit) and (fit - 1) or #dayEvents
            for index = 1, shown do
                local event = dayEvents[index]
                local cy = listTop + (index - 1) * (chipH + chipGap)
                local endEpoch = eventEndEpoch(event)
                local ended = endEpoch and endEpoch < now
                local alpha = ended and 0.45 or 1
                D.fill(self, chipX, cy, chipW, chipH, "chip", "hover", 0.85 * alpha)
                D.rect(self, chipX, cy, 3, chipH, event.kind == "aviso" and "warn" or "accent", alpha)
                local title = D.truncate(tostring(event.title or ""), chipW - 3 - 2 * T.space.xs, "meta")
                D.text(self, title, chipX + 3 + T.space.xs, cy + floor((chipH - T.fontH.meta) / 2), ended and "dim" or "text", "meta")
            end
            if shown < #dayEvents then
                local cy = listTop + shown * (chipH + chipGap)
                D.text(self, "+" .. tostring(#dayEvents - shown), chipX + T.space.xs, cy + floor((chipH - T.fontH.meta) / 2), "label", "meta")
            end
        end
        self.calendarHitRegions[#self.calendarHitRegions + 1] = { x = x, y = y, w = cellW, h = cellH, key = key }
    end

    self:renderAgenda(m)
end

function UI:renderAgenda(m)
    local x, w = m.detailX, m.detailW
    D.panel(self, x, m.iy, w, m.ih, "card", "content", "border")
    local innerX, innerW = x + T.pad, w - 2 * T.pad
    local bottom = m.iy + m.ih - T.space.md
    local y = m.iy + T.space.md

    self.notifyHitRegions = {}
    if not self.selectedDate then
        I.draw(self, "calendar", x + floor((w - 24) / 2), m.iy + floor(m.ih / 3), 24, "dim")
        drawLines(self, wrapIntoLines(tr("Cal_SelectDay"), innerW, "body", 2), x + floor(w / 2), m.iy + floor(m.ih / 3) + 24 + T.space.sm,
            "dim", "body", "center")
        return
    end

    local today = todayParts()
    local isToday = self.selectedDate == dateKey(today.year, today.month, today.day)
    local header = formatDateLabel(self.selectedDate) .. (isToday and ("  " .. tr("Cal_TodaySuffix")) or "")
    D.text(self, D.truncate(header, innerW, "section"), innerX, y, "text", "section")
    y = y + T.fontH.section + T.space.xs
    D.accentLine(self, innerX, y, 32)
    y = y + T.space.md
    local dayEvents = eventsOnDate(M.Events, self.selectedDate)
    if #dayEvents == 0 then
        iconText(self, "info", isToday and tr("Cal_NoEventsToday") or tr("Cal_NoEvents"), innerX, y, "dim", "body", "left", innerW)
        return
    end

    local now = os.time()
    local lh = lineH("body")
    for _, event in ipairs(dayEvents) do
        -- Rough height of one entry; stop before drawing anything that would
        -- spill past the panel instead of overprinting the border.
        if y + CHIP_H + lh * 2 > bottom then
            D.text(self, "...", innerX, y, "dim", "body")
            break
        end
        local epoch = M.parseIso8601(event.startsAt)
        local endEpoch = eventEndEpoch(event)
        local ended = endEpoch and endEpoch < now
        local running = epoch and endEpoch and epoch <= now and now <= endEpoch
        local isNotice = (event.kind or "aviso") == "aviso"

        -- banner (true aspect of the art), only when there is still room for the text below
        local banner = eventBanner(event)
        if banner then
            local tw, th = banner:getWidth(), banner:getHeight()
            local bh = (tw and tw > 0) and floor(innerW * th / tw) or floor(innerW * 0.47)
            if y + bh + T.space.sm + CHIP_H + lh * 3 <= bottom then
                self:drawTextureScaled(banner, innerX, y, innerW, bh, ended and 0.45 or 1, 1, 1, 1)
                D.outline(self, innerX, y, innerW, bh, "chip", "border")
                y = y + bh + T.space.sm
            end
        end

        -- kind marker + start time
        local dot = 8
        D.fill(self, innerX, y + floor((CHIP_H - dot) / 2), dot, dot, "chip", isNotice and "warn" or "accent")
        D.text(self, isNotice and tr("Kind_Notice") or tr("Kind_Event"), innerX + dot + T.space.xs, y + floor((CHIP_H - T.fontH.body) / 2), "label", "body")
        local timeText = tostring(event.startsAt or ""):sub(12, 16)
        local timeW = 16 + T.space.xs + D.textW(timeText, "body")
        iconText(self, "clock", timeText, innerX + innerW - timeW, y + floor((CHIP_H - T.fontH.body) / 2), "label", "body")
        y = y + CHIP_H + T.space.xs
        y = y + drawLines(self, wrapIntoLines(event.title, innerW, "body", 2), innerX, y, "text", "body") + 2

        -- Multi-day events repeat on every day they cover, so each of those
        -- days states the full period rather than just the day being viewed.
        local startDay = formatDateLabel(tostring(event.startsAt):sub(1, 10))
        local endDay = event.endsAt and formatDateLabel(tostring(event.endsAt):sub(1, 10)) or nil
        if endDay and endDay ~= startDay then
            iconText(self, "calendar", tr("Cal_Period", startDay, endDay), innerX, y, "dim", "body", "left", innerW)
            y = y + lh
        end
        if event.location and event.location ~= "" then
            iconText(self, "map_pin", tostring(event.location), innerX, y, "dim", "body", "left", innerW)
            y = y + lh
        end
        local descLines = max(1, min(3, floor((bottom - y) / lh) - 1))
        y = y + drawLines(self, wrapIntoLines(event.description, innerW, "body", descLines), innerX, y, "label", "body") + T.space.xs

        if ended then
            iconText(self, "check", tr("Cal_Ended"), innerX, y, "dim", "body", "left", innerW)
            y = y + T.fontH.body + T.space.sm
        elseif running then
            local text = endEpoch and tr("Cal_RunningEnds", M.formatDuration(endEpoch - now)) or tr("Cal_Running")
            iconText(self, "bell", text, innerX, y, "warn", "body", "left", innerW)
            y = y + T.fontH.body + T.space.sm
        elseif epoch then
            iconText(self, "clock", tr("Cal_StartsIn", M.formatDuration(epoch - now)), innerX, y, "good", "body", "left", innerW)
            y = y + T.fontH.body + T.space.sm
        end

        if not ended and not isNotice and event.id and y + 16 + T.space.sm <= bottom then
            local muted = state.mutedEvents and state.mutedEvents[event.id]
            local boxY = y + floor((T.fontH.body - 16) / 2)
            self:drawCheckbox(innerX, boxY, 16, not muted)
            D.text(self, D.truncate(tr("Cal_Notify"), innerW - 16 - T.space.sm, "body"), innerX + 16 + T.space.sm, y, "label", "body")
            self.notifyHitRegions[#self.notifyHitRegions + 1] = { x = innerX, y = boxY - 2, w = innerW, h = 20, eventId = event.id }
            y = y + max(T.fontH.body, 16) + T.space.sm
        end
        D.rect(self, innerX, y, innerW, 1, "border", 0.7)
        y = y + T.space.md
    end
end

function UI:drawCheckbox(x, y, size, on)
    if on then
        D.fill(self, x, y, size, size, "chip", "good", 0.2)
        D.outline(self, x, y, size, size, "chip", "good")
        I.draw(self, "check", x, y, size, "good")
    else
        D.fill(self, x, y, size, size, "chip", "content")
        D.outline(self, x, y, size, size, "chip", "border")
    end
end

-- ===================== updates tab =====================

local UPDATE_KIND = {
    NOVIDADE = { color = "info", icon = "star" },
    CORRECAO = { color = "good", icon = "wrench" },
}

function UI.renderUpdateRow(list, update, index, x, y, w, h)
    local style = UPDATE_KIND[tostring(update.kind or ""):upper()] or { color = "label", icon = "info" }
    local px = x + T.pad
    local py = y + floor(T.pad / 2)
    local kind = tostring(update.kind or "")
    local cw = D.chip(list, px, py, kind, style.color, style.icon)
    local tx = px + cw + T.space.sm
    local date = tostring(update.date or "")
    D.text(list, date, tx, py + floor((CHIP_H - T.fontH.body) / 2), "dim", "body")
    tx = tx + D.textW(date, "body") + T.space.md
    D.text(list, D.truncate(tostring(update.title or ""), x + w - T.pad - tx, "body"), tx, py + floor((CHIP_H - T.fontH.body) / 2), "text", "body")
    drawLines(list, wrapIntoLines(update.description, w - 2 * T.pad, "body", 2), px, py + CHIP_H + T.space.xs, "label", "body")
    D.rect(list, px, y + h - 1, w - 2 * T.pad, 1, "border", 0.6)
end

function UI:renderUpdates(m)
    D.text(self, tr("Upd_Title"), m.ix, m.iy, "text", "section")
    local total = #(M.Updates or {})
    if total > 0 then
        D.text(self, tr("Upd_Count", tostring(total)), m.ix + m.iw, m.iy + floor((T.fontH.section - T.fontH.body) / 2), "dim", "body", "right")
    end
end

-- ===================== settings tab =====================

local SETTINGS_ROWS = {
    { key = "loginNotice", label = "Set_loginNotice", desc = "Set_loginNotice_desc", icon = "bell" },
    { key = "eventNotice", label = "Set_eventNotice", desc = "Set_eventNotice_desc", icon = "calendar" },
    { key = "escBadge", label = "Set_escBadge", desc = "Set_escBadge_desc", icon = "star" },
}

function UI:renderSettings(m)
    D.text(self, tr("Set_Title"), m.ix, m.iy, "text", "section")
    D.text(self, tr("Set_Sub"), m.ix, m.iy + T.fontH.section + T.space.xs, "dim", "body")

    local prefs = state.preferences or {}
    local mx, my = self:getMouseX(), self:getMouseY()
    self.settingsHitRegions = {}
    local y = m.iy + T.fontH.section + T.space.xs + T.fontH.body + T.space.lg
    local rowW = m.iw
    local rowH = T.snap(T.space.md + T.fontH.body + T.space.xs + T.fontH.body + T.space.md)
    for _, row in ipairs(SETTINGS_ROWS) do
        local value = prefs[row.key]
        if value == nil then value = true end
        local hovered = mx >= m.ix and mx < m.ix + rowW and my >= y and my < y + rowH
        D.panel(self, m.ix, y, rowW, rowH, "card", hovered and "hover" or "content", "border")
        local textX = m.ix + T.pad + 24 + T.space.md
        local textW = rowW - (textX - m.ix) - T.pad - 16 - T.space.lg
        I.draw(self, row.icon, m.ix + T.pad, y + floor((rowH - 24) / 2), 24, value and "text" or "dim")
        D.text(self, D.truncate(tr(row.label), textW, "body"), textX, y + T.space.md, "text", "body")
        local desc = row.key == "eventNotice" and tr(row.desc, tostring(floor(M.EVENT_NOTICE_SECONDS / 60))) or tr(row.desc)
        D.text(self, D.truncate(desc, textW, "body"), textX, y + T.space.md + T.fontH.body + T.space.xs, "dim", "body")
        self:drawCheckbox(m.ix + rowW - T.pad - 16, y + floor((rowH - 16) / 2), 16, value)
        self.settingsHitRegions[#self.settingsHitRegions + 1] = { x = m.ix, y = y, w = rowW, h = rowH, key = row.key, value = value }
        y = y + rowH + T.space.sm
    end

    y = y + T.space.sm
    if state.adminBypass then
        local noteLines = wrapIntoLines(tr("Admin_Note"), rowW - 2 * T.pad, "body", 2)
        local buttonsW = rowW - 2 * T.pad
        local b1, b2, b3 = self.reloadButton, self.resetButton, self.claimAllButton
        local oneRow = b1.width + b2.width + b3.width + 2 * T.space.sm <= buttonsW
        local buttonRows = oneRow and 1 or 2
        local blockH = T.space.md + T.fontH.body + T.space.sm + #noteLines * lineH("body") + T.space.md
            + buttonRows * T.btnH + (buttonRows - 1) * T.space.sm + T.space.md
        D.panel(self, m.ix, y, rowW, blockH, "card", "content", "border")
        D.rect(self, m.ix, y + T.space.sm, T.accentBar, blockH - 2 * T.space.sm, "warn", 0.8)
        local ay = y + T.space.md
        iconText(self, "warning", tr("Admin_Title"), m.ix + T.pad, ay, "warn", "body")
        ay = ay + T.fontH.body + T.space.sm
        ay = ay + drawLines(self, noteLines, m.ix + T.pad, ay, "label", "body") + T.space.md
        b1:setX(m.ix + T.pad); b1:setY(ay)
        b2:setX(b1:getX() + b1.width + T.space.sm); b2:setY(ay)
        if oneRow then
            b3:setX(b2:getX() + b2.width + T.space.sm); b3:setY(ay)
        else
            b3:setX(m.ix + T.pad); b3:setY(ay + T.btnH + T.space.sm)
        end
        self:drawNotice(m.ix, y + blockH + T.space.md, rowW)
    else
        self:drawNotice(m.ix, y, rowW)
    end
end

-- ===================== input =====================

local function inside(region, x, y)
    return x >= region.x and x <= region.x + region.w and y >= region.y and y <= region.y + region.h
end

function UI:onMouseDown(x, y)
    -- Hit regions are recorded by the render pass, so they always match what
    -- the player is actually looking at, whatever the current font metrics are.
    if self.activeTab == "daily" then
        for _, list in ipairs({ self.dailyHitRegions or {}, self.monthlyHitRegions or {} }) do
            for _, region in ipairs(list) do
                if inside(region, x, y) then
                    self:selectDay(region.track, region.day)
                    return true
                end
            end
        end
    elseif self.activeTab == "calendar" then
        for _, region in ipairs(self.calendarHitRegions or {}) do
            if inside(region, x, y) then
                self.selectedDate = region.key
                self:refresh()
                return true
            end
        end
        for _, region in ipairs(self.notifyHitRegions or {}) do
            if inside(region, x, y) then
                send(M.Commands.ToggleEventMute, { eventId = region.eventId })
                return true
            end
        end
    elseif self.activeTab == "settings" then
        for _, region in ipairs(self.settingsHitRegions or {}) do
            if inside(region, x, y) then
                send(M.Commands.SetPreference, { key = region.key, value = not region.value })
                return true
            end
        end
    end
    return RZUI.Window.onMouseDown(self, x, y)
end

function UI:open()
    self:setVisible(true); self:bringToTop(); send(M.Commands.RequestState)
end

local function getUI()
    if UI.instance then return UI.instance end
    -- The window itself grows with the font size, otherwise the extra font
    -- height eats the space the cards and the agenda need.
    local scale = max(1, min(1.6, T.fontH.body / 14))
    local w = min(floor(1080 * scale), getCore():getScreenWidth() - 40)
    local h = min(floor(760 * scale), getCore():getScreenHeight() - 40)
    UI.instance = UI:new(floor((getCore():getScreenWidth() - w) / 2), floor((getCore():getScreenHeight() - h) / 2), w, h)
    UI.instance:initialise()
    -- When opened from ESC this must be a MainScreen child, exactly like
    -- Server Shop; otherwise the pause screen can consume its mouse input.
    if MainScreen and MainScreen.instance and MainScreen.instance.inGame then
        MainScreen.instance:addChild(UI.instance)
    else
        UI.instance:addToUIManager()
    end
    return UI.instance
end

local function openUI()
    getUI():open()
end
M.openUI = openUI

local function requestStateRefresh()
    if getPlayer() then send(M.Commands.RequestState) end
end

-- EveryTenMinutes is measured in game time, not real time: with a fast day
-- length setting, 10 in-game minutes can pass every fraction of a real
-- second, which was flooding the server with a RequestState burst from every
-- online player several times a second. Gate the periodic auto-refresh to a
-- real-world cadence so it stays a light background sync regardless of how
-- the server's time multiplier is configured.
--
-- The mod's actual job (claim one reward a day via a click) never needs a
-- background sync at all - everything that changes server-side already pushes
-- State back on its own (claim/preference/mute/reload). This timer only exists
-- to keep the open panel's countdown/admin-bypass/config from drifting stale
-- during a long session, so it has nothing to do while the panel is closed.
local AUTO_REFRESH_MIN_REAL_SECONDS = 120
local lastAutoRefreshAt = 0

local function autoRequestStateRefresh()
    if not (UI.instance and UI.instance:getIsVisible()) then return end
    local now = os.time()
    if now - lastAutoRefreshAt < AUTO_REFRESH_MIN_REAL_SECONDS then return end
    lastAutoRefreshAt = now
    requestStateRefresh()
end

local function onServerCommand(module, command, args)
    if module ~= M.MOD_ID then return end
    if command == M.Commands.State then
        local previousTrack = currentTrack()
        local previousNextDay = trackNextDay(previousTrack)
        state = args or state
        state.preferences = state.preferences or { loginNotice = true, eventNotice = true, escBadge = true }
        state.mutedEvents = state.mutedEvents or {}
        state.completed = state.completed == true
        state.monthly = type(state.monthly) == "table" and state.monthly or { nextDay = 1, completed = false }
        receivedAt = os.time()
        hasSyncedOnce = true
        if type(args.dailyRewards) == "table" then M.DailyRewards = args.dailyRewards end
        if type(args.monthlyRewards) == "table" then M.MonthlyRewards = args.monthlyRewards end
        if type(args.events) == "table" then M.Events = args.events end
        if type(args.updates) == "table" then M.Updates = args.updates end
        if tonumber(args.eventNoticeSeconds) then M.EVENT_NOTICE_SECONDS = tonumber(args.eventNoticeSeconds) end
        if UI.instance then
            local ui = UI.instance
            ui.claimPending = false
            -- Keep the preview on the claimable card: on the first sync, and
            -- after a claim when the player was looking at the claimed one (the
            -- 7th day hands over to day 1 of the 30-day track). With nothing
            -- left the preview stays on the last reward.
            local track = currentTrack()
            local wasOnCurrent = ui.selectedTrack == (previousTrack or ui.selectedTrack) and ui.selectedDay == previousNextDay
            if track and (not ui.synced or (wasOnCurrent and (track ~= previousTrack or trackNextDay(track) ~= previousNextDay))) then
                ui.selectedTrack, ui.selectedDay = track, trackNextDay(track)
            end
            ui.synced = true
            local lastDay = ui.selectedTrack == "monthly" and monthlyLength() or #(M.DailyRewards or {})
            if lastDay > 0 and ui.selectedDay > lastDay then ui.selectedDay = lastDay end
            ui:refresh()
        end
    elseif command == M.Commands.Notice then
        local message = tostring(args and args.message or "")
        notice.message, notice.ok, notice.at = message, (args and args.ok) ~= false, os.time()
        if getPlayer() then getPlayer():Say(message) end
        if RZUI.Toast and message ~= "" then RZUI.Toast.show(message, notice.ok and "good" or "bad") end
        -- Also re-enables the claim button, which the click handler disabled
        -- while the request was in flight.
        if UI.instance then
            UI.instance.claimPending = false
            UI.instance:refresh()
        end
    end
end

-- Drives the small badge on the ESC-menu "EVENTOS" entry.
local function hasPendingNotice()
    if not hasSyncedOnce then return false end
    if state.preferences and state.preferences.escBadge == false then return false end
    if not campaignFinished() and effectiveRemaining() <= 0 then return true end
    local now = os.time()
    for _, event in ipairs(M.Events or {}) do
        if not (state.mutedEvents and event.id and state.mutedEvents[event.id]) then
            local epoch = M.parseIso8601(event.startsAt)
            if epoch then
                local secondsUntil = epoch - now
                if secondsUntil > 0 and secondsUntil <= M.EVENT_NOTICE_SECONDS then return true end
            end
        end
    end
    return false
end

-- Fallback access. The pause-menu integration below is intentionally best effort.
local function onKeyPressed(key)
    if key == ((Keyboard and Keyboard.KEY_F8) or 66) then openUI() end
    -- Escape closes the window like every other one (inventory, crafting...);
    -- otherwise it stays visible - and polling - for the rest of the session.
    if key == ((Keyboard and Keyboard.KEY_ESCAPE) or 1) and UI.instance and UI.instance:getIsVisible() then
        UI.instance:setVisible(false)
    end
end

-- The ESC screen is MainScreen with inGame=true, the same supported extension
-- point Server Shop uses. Build 42.20 renamed the "quit to desktop" label from
-- MainScreen.quitToDesktop to MainScreen.quitToDesktopOption and reused the old
-- name for a plain function, so a nil-guard on the old name passed and indexing
-- it crashed instantiate. Resolve the anchor by shape instead of by one name.
local MENU_ENTRY_SPACING = 16

local function bottomPanelAnchor(screen)
    local candidates = { screen.quitToDesktopOption, screen.quitToDesktop, screen.exitOption }
    for _, candidate in ipairs(candidates) do
        if type(candidate) == "table" and type(candidate.x) == "number" and type(candidate.y) == "number" then
            return candidate
        end
    end
    return nil
end

-- Where this entry sits in the stack under the vanilla quit-to-desktop option.
-- Slot 1 belongs to Server Shop, which hardcodes quitToDesktopOption.y +
-- labelHgt + 16 (ServerShopMainScreenButton.lua), so this takes slot 2 and the
-- two sit on consecutive lines.
--
-- The position is derived from the vanilla anchor alone, never from where the
-- other mod entries currently are: two entries each following the other move a
-- little further down every frame, which is what made the whole menu flicker.
local MENU_SLOT = 2

local function layoutEventsEntry(entry)
    local screen = entry.refz07Screen or MainScreen.instance
    if not screen then return end
    local anchor = bottomPanelAnchor(screen)
    if not anchor then return end
    local step = entry:getHeight()
    if type(step) ~= "number" or step <= 0 then step = anchor:getHeight() end
    step = step + MENU_ENTRY_SPACING
    entry:setX(anchor.x)
    entry:setY(anchor.y + step * MENU_SLOT)
    entry:setWidth(anchor.width)
    entry.name = hasPendingNotice() and (tr("Esc_Entry") .. " *") or tr("Esc_Entry")
end

-- Server Shop resets bottomPanel's height to its own entry's bottom on every
-- render, which would leave this label outside the panel and unclickable.
-- Wrapping setHeight means the panel can never shrink past this entry, no
-- matter which mod calls it or in what order.
local function guardPanelHeight(panel, entry)
    if panel.__refz07HeightGuard then return end
    panel.__refz07HeightGuard = true
    local baseSetHeight = panel.setHeight
    panel.setHeight = function(target, height)
        local ok, bottom = pcall(entry.getBottom, entry)
        if ok and type(bottom) == "number" and type(height) == "number" and bottom > height then
            height = bottom
        end
        return baseSetHeight(target, height)
    end
end

-- Vanilla resets child.prerender for every bottomPanel label near the end of
-- MainScreen:instantiate, so the hook has to be (re)installed after each of
-- those runs, not only when the label is first created.
local function attachEntryPrerender(screen, entry)
    local basePrerender = screen.prerenderBottomPanelLabel
    entry.prerender = function(target)
        layoutEventsEntry(target)
        if basePrerender then basePrerender(target) end
    end
end

local function patchMainScreen()
    if type(MainScreen) ~= "table" or MainScreen.__REFZ07EventsPatched then return false end
    MainScreen.__REFZ07EventsPatched = true

    local baseInstantiate = MainScreen.instantiate

    function MainScreen:instantiate()
        baseInstantiate(self)
        if not self.inGame or not isClient() then return end
        if self.refz07EventsOption then
            attachEntryPrerender(self, self.refz07EventsOption)
            layoutEventsEntry(self.refz07EventsOption)
            return
        end
        if not self.bottomPanel then return end
        local anchor = bottomPanelAnchor(self)
        if not anchor then return end

        -- The ESC menu is vanilla territory (Large font, like its siblings); only
        -- the colour comes from the kit: the brand red marks the server's entry.
        local labelHeight = getTextManager():getFontHeight(UIFont.Large) + 16 -- rzui-lint: ok (menu ESC vanilla usa Large)
        local a, r, g, b = T.rgba("accentHot")
        local entry = ISLabel:new(
            anchor.x,
            anchor.y + (labelHeight + MENU_ENTRY_SPACING) * MENU_SLOT,
            labelHeight,
            tr("Esc_Entry"),
            r, g, b, a,
            UIFont.Large, -- rzui-lint: ok (menu ESC vanilla usa Large)
            true
        )
        entry.internal = "REFZ07_EVENTS"
        entry.refz07Screen = self
        entry:initialise()
        entry:setWidth(anchor.width)
        entry.onMouseDown = function()
            getSoundManager():playUISound("UIActivateMainMenuItem")
            openUI()
        end
        entry.onMouseMove = function(target)
            if target.fade then target.fade:setFadeIn(true) end
        end
        entry.onMouseMoveOutside = function(target)
            if target.fade then target.fade:setFadeIn(false) end
        end
        entry.fade = UITransition.new()
        entry.fade:setFadeIn(false)
        -- The label paints itself every frame, which is the one hook no other
        -- mod can take over: re-anchor from here.
        attachEntryPrerender(self, entry)
        self.bottomPanel:addChild(entry)
        self.refz07EventsOption = entry
        guardPanelHeight(self.bottomPanel, entry)
        layoutEventsEntry(entry)
    end
    return true
end

Events.OnServerCommand.Add(onServerCommand)
Events.OnKeyPressed.Add(onKeyPressed)
Events.OnCreatePlayer.Add(requestStateRefresh)
if Events.EveryTenMinutes then Events.EveryTenMinutes.Add(autoRequestStateRefresh) end
if Events.OnGameBoot then Events.OnGameBoot.Add(patchMainScreen) else patchMainScreen() end
