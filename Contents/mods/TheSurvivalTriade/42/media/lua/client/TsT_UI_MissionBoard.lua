-- ============================================================
-- TsT_UI_MissionBoard.lua - Reform mission board
-- Mod: The Survival Triade | Build 42
-- ============================================================

require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "ISUI/ISPanel"
require "TsT_UI_Style"

-- Visual: the Refugio Z kit when RZ_UIKit is active, the old look otherwise (TsT_UI_Style.lua).
local S = TsT_Style

TsT_MissionBoard = S.WindowBase:derive("TsT_MissionBoard")
TsT_MissionBoard.instance = nil

local PANEL_W = 900
local PANEL_H = 650
-- Current page: "missions" | "shop" | "status" | "ranking" | "event". The old
-- "active" tab is gone - held missions are listed on the "missions" page.
local abaAtiva = "missions"
-- Which mission the detail pane of the Missoes page shows, as "kind:id" (see
-- makeEntry), remembered per specialization so each one keeps its own pick.
local selectedEntryKey = {}
-- Set by irParaAtivas() (a mission was just accepted): the next Missoes render
-- selects that mission. It holds the accepted regular mission's id when known
-- (several can be held, one per specialization), or true otherwise.
-- lastSeenDailyId tells a freshly accepted daily apart from one that was
-- already being held.
local pendingSelectActive = false
local lastSeenDailyId = nil
-- Whether the "Concluidas" group of the mission list is opened.
local completedExpanded = false
-- Scroll offset of the mission list, kept across refreshContent() rebuilds:
-- every kill-progress tick rebuilds the page, and the list now shares it.
local missionListScrollY = 0
local missionListScrollKey = nil
-- Same idea for the shop list and for the Evento page's scrolling viewport.
local shopListScrollY = 0
local eventScrollY = 0
-- True while the shop page is open because the player talked to a shopkeeper
-- NPC (TsT_ShopNpcClient.lua). While the shop is kept by NPCs the board has
-- no "Loja" entry of its own; this is what lets the page show for that visit.
local shopNpcSession = false
local rankingCache = nil
local rankingPage = 1
-- There is exactly one community event server-wide.
local eventCache = nil
-- Desafio Global (TsT_WeekendEvent.lua): a fully separate, self-contained
-- feature with its own network module ("TsT_Weekend", not "TsT" - see that
-- file's header), so it is not part of eventCache/onEventSync above. Reward
-- claiming for it is shown right below the community event on this same
-- "Evento" tab (see renderEvent), which is why the mission board needs its
-- own copy of the latest Sync payload.
local weekendCache = nil
-- Pesca Global (TsT_FishingEvent.lua): same self-contained shape as Desafio
-- Global above, own network module ("TsT_Fishing"), reward claim shown right
-- below it on the "Evento" tab.
local fishingCache = nil
-- Entrega Global (TsT_DeliveryEvent.lua): same shape, module "TsT_Delivery".
local deliveryCache = nil
-- Cacada Global (TsT_NpcHuntEvent.lua): same shape, module "TsT_NpcHunt".
local npcHuntCache = nil
local shopTierExpanded = {}
local camilaTexture = nil
-- Which specialization each tab is currently showing, remembered alongside the
-- focus that was active when the player picked it. When the focus changes the
-- stale pick is dropped, so every tab snaps back to following the new focus.
local selectedPathTab = {}

-- Colours come from the style layer (tokens of the kit, or the old palette).
-- C_GOLD is currency / fame; C_TITLE is headings; green / orange / red are STATE.
local C_BG = S.c.bg
local C_BORDER = S.c.border
local C_GOLD = S.c.gold
local C_TITLE = S.c.title
local C_TEXT = S.c.text
local C_GREEN = S.c.green
local C_ORANGE = S.c.orange
local C_RED = S.c.red
local C_ACCENT = S.c.accent
local C_MUTED = S.c.muted
local C_DIM = S.c.dim

local WINDOW_PADDING = 12
-- Layout: header strip on top, navigation sidebar on the left, page on the right.
local HEADER_TOP = 40
local HEADER_H = 28
local BODY_TOP = 76
local SIDEBAR_W = 192
local SIDEBAR_GAP = 12
local NAV_ITEM_H = 32
local NAV_ITEM_GAP = 4
local NAV_SECTION_GAP = 12
local SECTION_GAP = 8
local LIST_W = 260
local DETAIL_PAD = 16
local CHIP_GAP = 6
local MISSION_BUTTON_W = 112
local MISSION_BUTTON_H = 30
local ITEM_ICON_SIZE = 22
local ITEM_ICON_GAP = 7
local FONT_PANEL_TITLE = S.font.title
local FONT_SECTION = S.font.title
local FONT_BODY = S.font.body
local FONT_BUTTON = S.font.body
local FONT_LIST_TITLE = FONT_PANEL_TITLE
local FONT_LIST_META = FONT_BODY
-- Real line heights of the two fonts in use. They are taller than their point
-- size suggests and grow with the player's font-size option, so everything on
-- the Missoes page that stacks under a line of text is derived from them
-- instead of assuming a fixed pixel height.
local FONT_HGT_BODY = getTextManager():getFontHeight(FONT_BODY)
local FONT_HGT_TITLE = getTextManager():getFontHeight(FONT_PANEL_TITLE)
local LINE_STEP = FONT_HGT_BODY + 2
local LIST_GROUP_H = FONT_HGT_BODY + 8
local LIST_INFO_H = FONT_HGT_BODY + 10
local LIST_ROW_H = FONT_HGT_BODY * 2 + 12
local OBJECTIVE_TEXT_H = math.max(20, FONT_HGT_BODY)
local OBJECTIVE_ROW_H = OBJECTIVE_TEXT_H + 22
local CHIP_H = FONT_HGT_BODY + 8
local TAG_H = FONT_HGT_BODY + 4
-- Tier track, top to bottom: title, node line, tier names, next-tier line.
local TIER_LINE_Y = 8 + FONT_HGT_TITLE + 8 + 9
local TIER_NAMES_Y = TIER_LINE_Y + 9 + 4
local TIER_UNLOCK_Y = TIER_NAMES_Y + FONT_HGT_BODY + 4
local TIER_TRACK_H = TIER_UNLOCK_Y + FONT_HGT_BODY + 8
local SHOP_ROW_H = LIST_ROW_H
local SHOP_TIER_HEADER_H = FONT_HGT_BODY + 14
local RANKING_ROW_H = FONT_HGT_BODY + 16
local INFO_STRIP_H = FONT_HGT_BODY + 14
local STATUS_ROW_H = FONT_HGT_BODY * 2 + 20
local RANKING_PAGE_SIZE = 20
local PATH_TAB_H = 26
local PATH_TAB_GAP = 3
local PATH_TAB_BOTTOM_GAP = 8
local SURVIVOR_GUIDE_H = 104
local SURVIVOR_GUIDE_GAP = 8
local CAMILA_TEXTURE_PATH = "media/ui/TsT/Camila.png"

local function halo(player, text, r, g, b)
    if player and player.HaloText then player:HaloText(text, r or 255, g or 255, b or 255) end
end

local function txt(key, fallback)
    if getText and key then
        local value = getText(key)
        if value and value ~= "" and value ~= key then return value end
    end
    return fallback
end

local function getTriadeSandboxValue(key, legacyKey)
    local sb = SandboxVars
    if not sb then return nil end
    local modSb = sb.TheSurvivalTriade
    if modSb and modSb[key] ~= nil then return modSb[key] end
    return sb[legacyKey]
end

local function canAdminBypassMissionObjectives(player)
    local pos = player and TsT.getModData and TsT.getModData(player) or nil
    if pos and pos.adminBypassMissionObjectives == true then
        return true
    end
    if getTriadeSandboxValue("AdminBypassMissionObjectives", "TsT_AdminBypassMissionObjectives") ~= true then
        return false
    end
    local access = player and player.getAccessLevel and player:getAccessLevel() or ""
    access = string.lower(tostring(access or ""))
    return access == "admin" or access == "moderator"
end

local function requestMissionSync(player)
    if player and isClient() then
        sendClientCommand(player, "TsT", "RequestSync", {})
    end
end

-- The community event, Desafio Global and Pesca Global each sync over their own
-- command. Asked when the board opens (not only when the Evento page is shown)
-- so the sidebar can flag a reward that is waiting to be claimed.
local function requestEventSyncs(player)
    if not player or not isClient() then return end
    sendClientCommand(player, "TsT", "RequestEventSync", {})
    sendClientCommand(player, "TsT_Weekend", "RequestSync", {})
    sendClientCommand(player, "TsT_Fishing", "RequestSync", {})
    sendClientCommand(player, "TsT_Delivery", "RequestSync", {})
    sendClientCommand(player, "TsT_NpcHunt", "RequestSync", {})
end

-- How many of the three event systems hold a reward this player can claim.
local function pendingRewardCount()
    local count = 0
    if eventCache and eventCache.hasPendingReward then count = count + 1 end
    if weekendCache and weekendCache.hasPendingReward then count = count + 1 end
    if fishingCache and fishingCache.hasPendingReward then count = count + 1 end
    if deliveryCache and deliveryCache.hasPendingReward then count = count + 1 end
    if npcHuntCache and npcHuntCache.hasPendingReward then count = count + 1 end
    return count
end

-- An event Sync only has to rebuild the board when the Evento page is showing
-- or when the sidebar's pending-reward badge changed. Rebuilding on every
-- broadcast would keep resetting whatever page the player is reading.
local function refreshAfterEventSync(pendingBefore)
    if not TsT_MissionBoard.instance then return end
    if abaAtiva == "event" or pendingRewardCount() ~= pendingBefore then
        TsT_MissionBoard.instance:refreshContent()
    end
end

local function wrapText(text, maxWidth, font)
    font = font or FONT_BODY
    local tm = getTextManager()
    local lines = {}
    local line = ""
    for word in tostring(text or ""):gmatch("%S+") do
        local test = line == "" and word or (line .. " " .. word)
        if tm:MeasureStringX(font, test) <= maxWidth then
            line = test
        else
            if line ~= "" then table.insert(lines, line) end
            line = word
        end
    end
    if line ~= "" then table.insert(lines, line) end
    return lines
end

local function cutText(text, font, maxWidth)
    local tm = getTextManager()
    if tm:MeasureStringX(font, text) <= maxWidth then return text end
    local suffix = "..."
    while #text > 0 and tm:MeasureStringX(font, text .. suffix) > maxWidth do
        text = text:sub(1, #text - 1)
    end
    return text .. suffix
end

-- Every label of the board goes through here on every redraw, and a cut label
-- costs one measurement per letter removed. The result only depends on the
-- three arguments, so it is remembered: font -> width -> text -> what fits.
-- refreshContent() starts it over, so a new font size or language is picked up
-- and it never holds more than what the current page shows.
local ellipsisCache = {}

local function ellipsizeText(text, font, maxWidth)
    text = tostring(text or "")
    font = font or FONT_BODY
    local byWidth = ellipsisCache[font]
    if not byWidth then
        byWidth = {}
        ellipsisCache[font] = byWidth
    end
    local byText = byWidth[maxWidth]
    if not byText then
        byText = {}
        byWidth[maxWidth] = byText
    end
    local shown = byText[text]
    if shown == nil then
        shown = cutText(text, font, maxWidth)
        byText[text] = shown
    end
    return shown
end

-- The vanilla list calls doDrawItem for EVERY row, also the ones scrolled out
-- of sight, and a mission row is about 20 draw calls. True when the row at
-- rowY (list coordinates) is outside what the list shows.
local function isRowHidden(list, rowY, rowH)
    local top = rowY + list:getYScroll()
    return top >= list:getHeight() or top + rowH <= 0
end

local function fontHeight(font, text)
    local ok, h = pcall(function() return getTextManager():MeasureStringY(font or FONT_BODY, text or "ABC") end)
    if ok and h and h > 0 then return h end
    return font == S.font.title and 20 or 16
end

local function drawButtonTextCentered(target, text, x, y, w, h, font, r, g, b, a)
    font = font or FONT_BUTTON
    local textY = y + math.floor((h - fontHeight(font, text)) / 2)
    target:drawTextCentre(text, x + math.floor(w / 2), textY, r or 1, g or 1, b or 1, a or 1, font)
end

local function addMissionMonitorButton(target, owner, x, y)
    if not TsT or not TsT.MissionMonitor or not TsT.MissionMonitor.toggle then return end
    local enabled = TsT.MissionMonitor.isEnabled and TsT.MissionMonitor.isEnabled()
    local label = enabled and txt("UI_TsT_Button_HideMissionMonitor", "OCULTAR HUD") or txt("UI_TsT_Button_ShowMissionMonitor", "MONITOR")
    local btn = S.button(x, y, 132, MISSION_BUTTON_H, label, owner, function()
        if TsT.MissionMonitor and TsT.MissionMonitor.toggle then
            TsT.MissionMonitor.toggle()
        end
        if TsT_MissionBoard and TsT_MissionBoard.instance then
            TsT_MissionBoard.instance:refreshContent()
        end
    end, { kind = enabled and "warn" or "info", icon = "pin" })
    btn:initialise()
    target:addChild(btn)
end

local function renderPanelFrame(target, x, y, w, h, bgAlpha)
    S.frame(target, x, y, w, h, bgAlpha)
end

-- White line icons shipped with the mod (media/ui/TsT/icons, 20x20; the two
-- currency ones also come in 16x16 as "<name>_16"). Each is looked up once; a
-- missing file stays nil and the caller simply draws without the icon.
local iconTextureCache = {}
local function getIconTexture(name)
    if not name then return nil end
    local tex = iconTextureCache[name]
    if tex == nil then
        tex = getTexture("media/ui/TsT/icons/" .. name .. ".png") or false
        iconTextureCache[name] = tex
    end
    return tex or nil
end

local PATH_ICONS = {
    survivor = "survivor",
    combatant = "combat",
    fazendeiro = "farmer",
    construtor = "builder",
    artesao = "artisan",
    engenheiro = "engineer",
    cacador = "hunter",
}
local PAGE_ICONS = { event = "event", shop = "shop", ranking = "ranking", status = "status" }

local function getCamilaTexture()
    if camilaTexture == false then return nil end
    if not camilaTexture then camilaTexture = getTexture(CAMILA_TEXTURE_PATH) or false end
    if camilaTexture == false then return nil end
    return camilaTexture
end

local function getTextureSize(tex)
    local w, h = 1, 1
    local okW, texW = pcall(function() return tex:getWidth() end)
    local okH, texH = pcall(function() return tex:getHeight() end)
    if okW and texW and texW > 0 then w = texW end
    if okH and texH and texH > 0 then h = texH end
    return w, h
end

local function drawTextureAspectFit(target, tex, x, y, w, h, alpha)
    local texW, texH = getTextureSize(tex)
    local scale = math.min(w / texW, h / texH)
    local drawW = math.floor(texW * scale)
    local drawH = math.floor(texH * scale)
    local drawX = x + math.floor((w - drawW) / 2)
    local drawY = y + math.floor((h - drawH) / 2)
    target:drawTextureScaled(tex, drawX, drawY, drawW, drawH, alpha or 1)
end

local function renderSurvivorGuidePanel(target, x, y, w, h, briefingText)
    renderPanelFrame(target, x, y, w, h, 0.13)
    local portraitW = 64
    local portraitH = portraitW
    local portraitX = x + 8
    local portraitY = y + math.floor((h - portraitH) / 2)
    S.quiet(target, portraitX, portraitY, portraitW, portraitH)
    local tex = getCamilaTexture()
    if tex then
        drawTextureAspectFit(target, tex, portraitX + 2, portraitY + 2, portraitW - 4, portraitH - 4, 1)
    else
        target:drawTextCentre("CAMILA", portraitX + math.floor(portraitW / 2), portraitY + math.floor((portraitH - fontHeight(FONT_BODY, "CAMILA")) / 2), C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
    end

    local textX = portraitX + portraitW + 10
    local textW = w - textX - 10
    target:drawText(txt("UI_TsT_Welcome_Camila_Name", "Camila | Guia de Sobrevivencia"), textX, y + 9, C_TITLE.r, C_TITLE.g, C_TITLE.b, 1, FONT_SECTION)
    local lines = wrapText(briefingText, textW, FONT_BODY)
    local maxLines = 3
    for i = 1, math.min(#lines, maxLines) do
        local line = lines[i]
        if i == maxLines and #lines > maxLines then line = line .. " ..." end
        target:drawText(ellipsizeText(line, FONT_BODY, textW), textX, y + 30 + ((i - 1) * 18), C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
    end
end

local function addSurvivorGuidePanel(cp, y, briefingText)
    local panel = ISPanel:new(0, y, cp:getWidth(), SURVIVOR_GUIDE_H)
    panel.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    panel.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    panel.briefingText = briefingText or txt("UI_TsT_Camila_Briefing", "Siga o trajeto de sobrevivente para ganhar estrutura e direcao.")
    panel.render = function(self)
        renderSurvivorGuidePanel(self, 0, 0, self:getWidth(), self:getHeight(), self.briefingText)
    end
    panel:initialise()
    cp:addChild(panel)
    return y + SURVIVOR_GUIDE_H + SURVIVOR_GUIDE_GAP
end

local function objectiveColorForProgress(current, required)
    current = tonumber(current) or 0
    required = math.max(tonumber(required) or 0, 1)
    if current >= required then return C_GREEN end
    if current <= 0 then return C_RED end
    return C_ORANGE
end

local function getMissionKillProgress(player, missionData)
    if type(missionData) ~= "table" then return 0 end
    return tonumber(missionData.killsRealizados) or 0
end

local function missionHasItemObjectives(mission)
    return mission
        and (mission.type == "LOOT" or mission.type == "MIXED")
        and mission.objectives
        and mission.objectives.items
        and #mission.objectives.items > 0
end

local function buildMissionActionState(player, mission, missionData)
    missionData = missionData or {}
    local state = {
        hasItemObjectives = false,
        allItemsDelivered = true,
        canDepositItems = false,
        objectivesComplete = true,
    }
    local adminBypass = canAdminBypassMissionObjectives(player)

    if (mission.type == "KILL" or mission.type == "MIXED") and mission.objectives and mission.objectives.kills then
        local kills = getMissionKillProgress(player, missionData)
        if kills < mission.objectives.kills then
            state.objectivesComplete = false
        end
    end

    if missionHasItemObjectives(mission) then
        state.hasItemObjectives = true
        local inv = player:getInventory()
        for _, req in ipairs(mission.objectives.items or {}) do
            local progress = TsT.getMissionItemObjectiveProgress(missionData, req, inv)
            if not progress.complete then
                state.allItemsDelivered = false
                state.objectivesComplete = false
            end
            if progress.depositable > 0 then
                state.canDepositItems = true
            end
        end
    end

    if adminBypass then
        state.primaryAction = "complete"
        state.primaryEnabled = true
    else
        state.primaryAction = (state.hasItemObjectives and not state.allItemsDelivered) and "deliver" or "complete"
        if state.primaryAction == "deliver" then
            state.primaryEnabled = state.canDepositItems
        else
            state.primaryEnabled = state.objectivesComplete
        end
    end
    return state
end

local function missionPrimaryButtonTitle(action)
    if action == "deliver" then
        return txt("UI_TsT_Button_DeliverMission", "ENTREGAR")
    end
    return txt("UI_TsT_Button_CompleteMission", "CONCLUIR")
end

local function stylePrimaryMissionButton(button, action, enabled)
    if enabled == false then
        button.enable = false
        S.setKind(button, "neutral")
        return
    end

    button.enable = true
    if action == "deliver" then
        S.setKind(button, "info")
        return
    end

    S.setKind(button, "primary")
end

local function drawItemIcon(target, itemType, x, y, size, alpha)
    size = size or ITEM_ICON_SIZE
    alpha = alpha or 1
    if itemType then
        local tex = TsT.getItemIconTexture(itemType)
        if tex then
            target:drawTextureScaled(tex, x, y, size, size, alpha)
            return
        end
    end
    S.quiet(target, x, y, size, size)
end

local function rewardItemSummary(item)
    if not item then return "?" end
    return TsT.getItemDisplayName(item.type) .. " x" .. tostring(item.count or 1)
end

local function addIconTextRow(panel, itemType, text, x, y, maxWidth, color, font, liveFn)
    local rowH = math.max(ITEM_ICON_SIZE, 20)
    local row = ISPanel:new(x, y, maxWidth, rowH)
    row.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    row.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    row.itemType = itemType
    row.text = text or ""
    row.textColor = color or C_GOLD
    row.font = font or FONT_BODY
    row.liveFn = liveFn
    row.render = function(self)
        local text, textColor = self.text, self.textColor
        if self.liveFn then
            local liveText, liveColor = self.liveFn()
            if liveText then text = liveText end
            if liveColor then textColor = liveColor end
        end
        local textX = 0
        if self.itemType then
            drawItemIcon(self, self.itemType, 0, 0, ITEM_ICON_SIZE, 1)
            textX = ITEM_ICON_SIZE + ITEM_ICON_GAP
        end
        local c = textColor or C_GOLD
        local textY = math.floor((self:getHeight() - fontHeight(self.font, text)) / 2)
        self:drawText(ellipsizeText(text, self.font, self:getWidth() - textX), textX, textY, c.r, c.g, c.b, 1, self.font)
    end
    row:initialise()
    panel:addChild(row)
    return y + rowH + 4
end

local function addWrappedLabel(panel, text, x, y, maxWidth, r, g, b, font)
    for _, line in ipairs(wrapText(text, maxWidth, font)) do
        local lbl = ISLabel:new(x, y, 18, line, r, g, b, 1, font or FONT_BODY, true)
        panel:addChild(lbl)
        y = y + 20
    end
    return y
end

local function historyKindLabel(kind)
    if kind == "daily" then return "Diaria" end
    if kind == "event" then return "Evento" end
    return "Missao"
end

local function eventRewardSummary(rewards)
    rewards = rewards or {}
    local parts = {}
    if (rewards.money or 0) > 0 then table.insert(parts, tostring(rewards.money) .. " tamp.") end
    if (rewards.fame or 0) > 0 then table.insert(parts, tostring(rewards.fame) .. " fama") end
    if rewards.bonusItems and #rewards.bonusItems > 0 then
        table.insert(parts, tostring(#rewards.bonusItems) .. " bonus")
    end
    return #parts > 0 and table.concat(parts, " | ") or txt("UI_TsT_Label_NoRewardPreview", "Sem recompensa definida.")
end

local function eventContributorsSummary(contributors)
    contributors = contributors or {}
    if #contributors == 0 then
        return txt("UI_TsT_Label_NoContributorsYet", "Ninguem contribuiu ainda.")
    end
    if #contributors <= 8 then return table.concat(contributors, ", ") end
    local visible = {}
    for i = 1, 8 do visible[i] = contributors[i] end
    return table.concat(visible, ", ") .. " +" .. tostring(#contributors - 8)
end

-- Pages reachable from the sidebar. Shop and ranking unlock with the advanced
-- stage. The community event pool is advanced-only too, but Desafio Global and
-- Pesca Global are open to every stage - so a survivor-stage player still
-- needs the "event" page to claim a pending reward from them.
local function isPageAvailable(pos, pageId)
    if pageId == "missions" or pageId == "status" or pageId == "event" then return true end
    if pageId == "ranking" then return pos.stage == "advanced" end
    if pageId == "shop" then
        if pos.stage ~= "advanced" then return false end
        -- Kept by NPCs (sandbox option, see TsT_ShopNpc.lua): the page is then
        -- only reachable by talking to a shopkeeper.
        local keptByNpc = TsT.ShopNpc ~= nil and TsT.ShopNpc.active == true
        return (not keptByNpc) or shopNpcSession
    end
    return false
end

local function pageTitle(pageId)
    if pageId == "shop" then return txt("UI_TsT_MissionBoard_Tab_Shop", "Loja") end
    if pageId == "ranking" then return txt("UI_TsT_MissionBoard_Tab_Ranking", "Ranking") end
    if pageId == "event" then return txt("UI_TsT_MissionBoard_Tab_Event", "Evento") end
    if pageId == "status" then return txt("UI_TsT_MissionBoard_Tab_Status", "Status") end
    return txt("UI_TsT_MissionBoard_Tab_Board", "Missoes")
end

-- ============================================================
-- Specialization selector shared by the Missoes / Loja / Ranking / Evento
-- tabs. It replaces the old implicit "whatever path the player locked into"
-- with an explicit per-tab choice.
-- ============================================================

-- A pick only survives while the focus it was made under is still the focus.
-- Changing the focus therefore re-points every tab at the new specialization,
-- instead of leaving the player stuck on whatever they last clicked.
local function getSelectedEntry(pos, key)
    local entry = selectedPathTab[key]
    if type(entry) ~= "table" then return nil end
    if entry.focus ~= TsT.getFocusPath(pos) then
        selectedPathTab[key] = nil
        return nil
    end
    return entry
end

local function setSelected(pos, key, id)
    selectedPathTab[key] = { id = id, focus = TsT.getFocusPath(pos) }
end

local function getSelectedPath(pos, key)
    local entry = getSelectedEntry(pos, key)
    if entry and entry.id ~= "geral" and TsT.isAdvancedPath(entry.id) then return entry.id end
    return TsT.getFocusPath(pos)
end

local function getSelectedScope(pos, key, allowGeneral)
    local entry = getSelectedEntry(pos, key)
    if allowGeneral and entry and entry.id == "geral" then return "geral" end
    return getSelectedPath(pos, key)
end

-- The focus specialization is listed FIRST, so the tab the player cares about
-- is the leftmost one instead of always being whatever AdvancedPathIds[1] is.
local function buildPathOptions(pos, includeGeneral)
    local options = {}
    if includeGeneral then
        table.insert(options, { id = "geral", label = txt("UI_TsT_Label_RankingGeneral", "GERAL"), color = C_GOLD })
    end
    local focusPath = TsT.getFocusPath(pos)
    local ordered = { focusPath }
    for _, pathId in ipairs(TsT.AdvancedPathIds) do
        if pathId ~= focusPath then table.insert(ordered, pathId) end
    end
    for _, pathId in ipairs(ordered) do
        local path = TsT.getPathById(pathId)
        table.insert(options, { id = pathId, label = path and path.nome or pathId, color = path and path.cor or C_BORDER })
    end
    return options
end

local function addPathSelector(cp, owner, pos, y, key, selectedId, options, onSelect)
    local count = #options
    if count == 0 then return y end
    local totalGap = PATH_TAB_GAP * (count - 1)
    local btnW = math.floor((cp:getWidth() - totalGap) / count)
    for i, option in ipairs(options) do
        local optionId = option.id
        local color = option.color or C_BORDER
        local isSelected = optionId == selectedId
        local btn = S.button((i - 1) * (btnW + PATH_TAB_GAP), y, btnW, PATH_TAB_H,
            ellipsizeText(option.label, FONT_BUTTON, btnW - 10), owner, function()
                setSelected(pos, key, optionId)
                if onSelect then onSelect(optionId) end
                if TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
            end)
        S.tabButton(btn, color, isSelected)
        btn:initialise()
        cp:addChild(btn)
    end
    return y + PATH_TAB_H + PATH_TAB_BOTTOM_GAP
end

local function pathDisplayName(pathId)
    local path = TsT.getPathById(pathId)
    return path and path.nome or tostring(pathId or "?")
end

-- ============================================================
-- Sidebar navigation. Replaces the old row of top tabs plus the specialization
-- selector repeated inside them: specializations and pages are picked in one
-- place, on the left.
-- ============================================================

-- One sidebar entry: an ISButton (so clicks and hover behave like every other
-- button here) with its own drawing on top - a colored strip, the label on the
-- left and an optional short text (tier, pending count) on the right.
local function addNavItem(parent, owner, y, opts)
    local selected = opts.selected == true
    local btn = S.button(0, y, parent:getWidth(), NAV_ITEM_H, "", owner, opts.onClick)
    if not S.kit then
        btn.backgroundColor = selected and { r = 0.14, g = 0.19, b = 0.28, a = 1 } or { r = 0.09, g = 0.09, b = 0.11, a = 1 }
        btn.backgroundColorMouseOver = selected and { r = 0.17, g = 0.23, b = 0.34, a = 1 } or { r = 0.14, g = 0.14, b = 0.18, a = 1 }
        btn.borderColor = selected and { r = C_ACCENT.r, g = C_ACCENT.g, b = C_ACCENT.b, a = 1 } or { r = 0.24, g = 0.24, b = 0.26, a = 1 }
    end
    btn.navLabel = tostring(opts.label or "")
    btn.navRightText = opts.rightText
    btn.navRightColor = opts.rightColor or C_MUTED
    btn.navStripColor = opts.color or C_BORDER
    btn.navSelected = selected
    btn.navIcon = getIconTexture(opts.icon)
    btn.render = function(self)
        S.ButtonClass.render(self)
        local w, h = self:getWidth(), self:getHeight()
        -- Kit: the selected entry is lifted and outlined (the button's own body is neutral).
        if S.kit and self.navSelected then S.selectedRow(self, 0, 0, w, h) end
        local strip = self.navStripColor
        self:drawRect(0, 0, 4, h, 1, strip.r, strip.g, strip.b)
        local textY = math.floor((h - fontHeight(FONT_BODY, self.navLabel)) / 2)
        local rightW = 0
        if self.navRightText then
            local rc = self.navRightColor
            rightW = getTextManager():MeasureStringX(FONT_BODY, self.navRightText) + 8
            self:drawText(self.navRightText, w - rightW, textY, rc.r, rc.g, rc.b, 1, FONT_BODY)
        end
        local shade = self.navSelected and 1 or 0.80
        local labelX = 12
        if self.navIcon then
            self:drawTexture(self.navIcon, 10, math.floor((h - 20) / 2), shade)
            labelX = 38
        end
        self:drawText(ellipsizeText(self.navLabel, FONT_BODY, w - labelX - rightW - 4), labelX, textY, shade, shade, shade, 1, FONT_BODY)
    end
    btn:initialise()
    parent:addChild(btn)
    return y + NAV_ITEM_H + NAV_ITEM_GAP
end

-- Switches page, asking the server for whatever that page shows.
local function goToPage(pageId, pos)
    abaAtiva = pageId
    -- Leaving the shop ends a visit that a shopkeeper NPC opened.
    if pageId ~= "shop" then shopNpcSession = false end
    local p = getPlayer()
    if p and isClient() then
        if pageId == "missions" then requestMissionSync(p) end
        if pageId == "ranking" then TsT_MissionBoard.requestRanking(p, pos) end
        if pageId == "event" then requestEventSyncs(p) end
    end
    if TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
end

-- Where the header strip and the body start. The title bar grows with the
-- player's font size (and is taller with the kit), so the strip starts a few
-- pixels under ITS bottom edge, not at a fixed 40: at 40 it touched the red
-- accent line under the title.
local TITLE_GAP = 8
function TsT_MissionBoard:insets()
    local th = self.titleBarHeight and self:titleBarHeight() or 0
    local headerTop = math.max(HEADER_TOP, th + TITLE_GAP)
    return headerTop, headerTop + (BODY_TOP - HEADER_TOP)
end

function TsT_MissionBoard:new(x, y, w, h)
    local win = S.newWindow(self, x, y, w, h, txt("UI_TsT_MissionBoard_Title", "Survival Triade"))
    -- Whatever the title bar took beyond the 40 px the layout was drawn for is
    -- added to the window, so the body keeps its height.
    local headerTop = TsT_MissionBoard.insets(win)
    local extra = headerTop - HEADER_TOP
    if extra > 0 then
        win:setHeight(h + extra)
        win:setY(win:getY() - math.floor(extra / 2))
    end
    return win
end

function TsT_MissionBoard:openPanel()
    if TsT_MissionBoard.instance and TsT_MissionBoard.instance.javaObject then
        TsT_MissionBoard.instance:setVisible(true)
        TsT_MissionBoard.instance:bringToTop()
        TsT_MissionBoard.instance:refreshContent()
        return TsT_MissionBoard.instance
    end
    TsT_MissionBoard.instance = nil
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local ui = TsT_MissionBoard:new(math.floor((sw - PANEL_W) / 2), math.floor((sh - PANEL_H) / 2), PANEL_W, PANEL_H)
    ui:initialise()
    ui:addToUIManager()
    TsT_MissionBoard.instance = ui

    local player = getPlayer()
    requestMissionSync(player)
    requestEventSyncs(player)
    if TsT.ShopNpc and TsT.ShopNpc.requestMode then TsT.ShopNpc.requestMode() end
    return ui
end

function TsT_MissionBoard:togglePanel()
    if TsT_MissionBoard.instance and TsT_MissionBoard.instance.javaObject then
        TsT_MissionBoard.instance:close()
        return
    end
    TsT_MissionBoard:openPanel()
end

function TsT_MissionBoard:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    TsT_MissionBoard.instance = nil
    shopNpcSession = false
end

-- Called when a mission (regular or daily) was just accepted. The old "Ativas"
-- tab is gone, so this lands on Missoes with that mission selected.
function TsT_MissionBoard.irParaAtivas(missionId)
    abaAtiva = "missions"
    pendingSelectActive = missionId or true
    requestMissionSync(getPlayer())
    if TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
end

-- Called by TsT_ShopNpcClient.lua once a shopkeeper NPC agreed to open the
-- shop: shows the board on the shop page for this visit (see shopNpcSession).
function TsT_MissionBoard.openShopFromNpc()
    shopNpcSession = true
    abaAtiva = "shop"
    TsT_MissionBoard:openPanel()
end

function TsT_MissionBoard.onRankingData(data)
    rankingCache = data
    rankingPage = 1
    if TsT_MissionBoard.instance and abaAtiva == "ranking" then TsT_MissionBoard.instance:refreshContent() end
end

-- Asks the server for either the general (total fame) ranking or one
-- specialization's ranking, per the Ranking tab's selector.
function TsT_MissionBoard.requestRanking(player, pos)
    if not player or not isClient() then return end
    local scope = getSelectedScope(pos, "ranking", true)
    if scope == "geral" then
        sendClientCommand(player, "TsT", "RequestRanking", { scope = "geral" })
    else
        sendClientCommand(player, "TsT", "RequestRanking", { scope = "path", pathId = scope })
    end
end

local function rebuildEventCacheDerivedFields(entry)
    if not entry or not entry.eventDef then return end
    local goal = entry.eventDef.goal or {}
    local progress = entry.progress or { kills = 0, items = {} }
    local remaining = { kills = 0, items = {} }
    if goal.kills then
        remaining.kills = math.max(0, (tonumber(goal.kills) or 0) - (tonumber(progress.kills) or 0))
    end
    for _, req in ipairs(goal.items or {}) do
        remaining.items[req.name] = math.max(0, (tonumber(req.count) or 0) - (tonumber(progress.items and progress.items[req.name]) or 0))
    end
    entry.remaining = remaining
end

-- A single community event runs server-wide, so the cache is a single record.
function TsT_MissionBoard.onEventSync(data)
    if not data or not data.eventDef then return end
    local pendingBefore = pendingRewardCount()
    eventCache = data
    rebuildEventCacheDerivedFields(eventCache)
    refreshAfterEventSync(pendingBefore)
end

function TsT_MissionBoard.onEventProgressUpdate(data)
    if not data or not eventCache then return end
    eventCache.progress = eventCache.progress or { kills = 0, items = {} }
    if data.type == "kills" then eventCache.progress.kills = data.value or 0 end
    if data.type == "items" then eventCache.progress.items = data.value or {} end
    rebuildEventCacheDerivedFields(eventCache)
    if TsT_MissionBoard.instance and abaAtiva == "event" then TsT_MissionBoard.instance:refreshContent() end
end

-- The personal pending-reward fields (hasPendingReward/pendingRewardItems/
-- pendingRewardTitle) only ride on a per-player Sync (see syncPlayer() in
-- TsT_WeekendEvent.lua) - a shared/broadcast Sync (progress ticks, an admin
-- config edit unrelated to this player) never includes them at all. Blindly
-- overwriting weekendCache on every Sync would therefore wipe an already-known
-- pending reward back to "nothing to claim" the instant any such broadcast
-- arrives, making the RESGATAR button flicker away while the reward is still
-- sitting there server-side. So: only replace those three fields when the
-- incoming payload actually carries them; otherwise keep whatever this
-- player was last personally told.
function TsT_MissionBoard.onWeekendSync(data)
    if not data then return end
    if data.hasPendingReward == nil and weekendCache then
        data.hasPendingReward = weekendCache.hasPendingReward
        data.pendingRewardItems = weekendCache.pendingRewardItems
        data.pendingRewardTitle = weekendCache.pendingRewardTitle
        -- Same reasoning as the three fields above: the claim deadline is
        -- personal data that only rides on a per-player Sync, so a broadcast
        -- must not blank it back to "sem prazo".
        data.pendingRewardDeadline = weekendCache.pendingRewardDeadline
        data.pendingRewardTimeLeft = weekendCache.pendingRewardTimeLeft
    end
    local pendingBefore = pendingRewardCount()
    weekendCache = data
    refreshAfterEventSync(pendingBefore)
end

-- Same personal-fields-preservation reasoning as onWeekendSync above, for the
-- "Pesca Global" feature (TsT_FishingEvent.lua, module "TsT_Fishing").
function TsT_MissionBoard.onFishingSync(data)
    if not data then return end
    if data.hasPendingReward == nil and fishingCache then
        data.hasPendingReward = fishingCache.hasPendingReward
        data.pendingRewardItems = fishingCache.pendingRewardItems
        data.pendingRewardTitle = fishingCache.pendingRewardTitle
        data.pendingRewardDeadline = fishingCache.pendingRewardDeadline
        data.pendingRewardTimeLeft = fishingCache.pendingRewardTimeLeft
    end
    local pendingBefore = pendingRewardCount()
    fishingCache = data
    refreshAfterEventSync(pendingBefore)
end

-- Same personal-fields-preservation reasoning, for "Entrega Global"
-- (TsT_DeliveryEvent.lua, module "TsT_Delivery").
function TsT_MissionBoard.onDeliverySync(data)
    if not data then return end
    if data.hasPendingReward == nil and deliveryCache then
        data.hasPendingReward = deliveryCache.hasPendingReward
        data.pendingRewardItems = deliveryCache.pendingRewardItems
        data.pendingRewardTitle = deliveryCache.pendingRewardTitle
        data.pendingRewardDeadline = deliveryCache.pendingRewardDeadline
        data.pendingRewardTimeLeft = deliveryCache.pendingRewardTimeLeft
    end
    local pendingBefore = pendingRewardCount()
    deliveryCache = data
    refreshAfterEventSync(pendingBefore)
end

-- Same for "Cacada Global" (module "TsT_NpcHunt").
function TsT_MissionBoard.onNpcHuntSync(data)
    if not data then return end
    if data.hasPendingReward == nil and npcHuntCache then
        data.hasPendingReward = npcHuntCache.hasPendingReward
        data.pendingRewardItems = npcHuntCache.pendingRewardItems
        data.pendingRewardTitle = npcHuntCache.pendingRewardTitle
        data.pendingRewardDeadline = npcHuntCache.pendingRewardDeadline
        data.pendingRewardTimeLeft = npcHuntCache.pendingRewardTimeLeft
    end
    local pendingBefore = pendingRewardCount()
    npcHuntCache = data
    refreshAfterEventSync(pendingBefore)
end

function TsT_MissionBoard:createChildren()
    -- Kit: the title-bar buttons (close / collapse) come from the base window.
    if S.kit then S.baseCreateChildren(self) end
    self:refreshContent()
end

-- Header strip: page name on the left, wallet and best tier on the right, so
-- neither needs a tab of its own to be seen.
function TsT_MissionBoard:buildHeader(pos)
    local headerTop = self:insets()
    local header = ISPanel:new(WINDOW_PADDING, headerTop, self:getWidth() - WINDOW_PADDING * 2, HEADER_H)
    header.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    header.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    header.leftText = pageTitle(abaAtiva)
    if pos.stage == "advanced" then
        local bestTier, bestTierName = TsT.getBestTier(pos)
        header.rightIcon = getIconTexture("cap")
        header.rightText = txt("UI_TsT_Label_Wallet", "Tampinhas: ") .. tostring(TsT.getMoney(pos))
            .. "  |  " .. txt("UI_TsT_Label_BestTier", "Melhor tier: ") .. tostring(bestTier) .. " - " .. tostring(bestTierName)
    else
        header.rightText = ((TsT.getPathById("survivor") or {}).nome or "Sobrevivente")
            .. " | " .. txt("UI_TsT_Label_MissionSingular", "Missao") .. " "
            .. math.min(TsT.getSurvivorCompletedCount(pos) + 1, 10) .. "/10"
    end
    header.render = function(self)
        local w, h = self:getWidth(), self:getHeight()
        renderPanelFrame(self, 0, 0, w, h, 0.18)
        self:drawText(self.leftText, 12, math.floor((h - fontHeight(FONT_SECTION, self.leftText)) / 2), C_TITLE.r, C_TITLE.g, C_TITLE.b, 1, FONT_SECTION)
        self:drawTextRight(self.rightText, w - 12, math.floor((h - fontHeight(FONT_BODY, self.rightText)) / 2), C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
        if self.rightIcon then
            local textW = getTextManager():MeasureStringX(FONT_BODY, self.rightText)
            self:drawTexture(self.rightIcon, w - 12 - textW - 26, math.floor((h - 20) / 2), 0.85)
        end
    end
    header:initialise()
    self:addChild(header)
end

-- Left column: the specializations (advanced stage) or the survivor route,
-- then the remaining pages, then the close button.
function TsT_MissionBoard:buildSidebar(pos)
    local _, bodyTop = self:insets()
    local h = self:getHeight() - bodyTop - WINDOW_PADDING
    local sidebar = ISPanel:new(WINDOW_PADDING, bodyTop, SIDEBAR_W, h)
    sidebar.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    sidebar.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    sidebar:initialise()
    self:addChild(sidebar)

    local y = 0
    if pos.stage == "advanced" then
        sidebar:addChild(ISLabel:new(4, y, 16, txt("UI_TsT_Label_AllSpecializations", "Especializacoes"), C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY, true))
        y = y + 20
        -- Every specialization is browsable; each carries its own fame and tier.
        local selectedPath = getSelectedPath(pos, "missions")
        for _, option in ipairs(buildPathOptions(pos, false)) do
            local pathId = option.id
            local tier = TsT.getTierForPath(pos, pathId)
            y = addNavItem(sidebar, self, y, {
                label = option.label,
                icon = PATH_ICONS[pathId],
                rightText = "T" .. tostring(tier),
                color = option.color,
                selected = abaAtiva == "missions" and pathId == selectedPath,
                onClick = function()
                    setSelected(pos, "missions", pathId)
                    if abaAtiva == "missions" then
                        if TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
                    else
                        goToPage("missions", pos)
                    end
                end,
            })
        end
    else
        local survivorPath = TsT.getPathById("survivor") or {}
        y = addNavItem(sidebar, self, y, {
            label = survivorPath.nome or "Sobrevivente",
            icon = PATH_ICONS.survivor,
            color = survivorPath.cor,
            selected = abaAtiva == "missions",
            onClick = function() goToPage("missions", pos) end,
        })
    end

    y = y + NAV_SECTION_GAP - NAV_ITEM_GAP
    local pending = pendingRewardCount()
    for _, pageId in ipairs({ "event", "shop", "ranking", "status" }) do
        if isPageAvailable(pos, pageId) then
            local flagged = pageId == "event" and pending > 0
            y = addNavItem(sidebar, self, y, {
                label = pageTitle(pageId),
                icon = PAGE_ICONS[pageId],
                rightText = flagged and tostring(pending) or nil,
                rightColor = C_ORANGE,
                color = flagged and C_ORANGE or nil,
                selected = abaAtiva == pageId,
                onClick = function() goToPage(pageId, pos) end,
            })
        end
    end

    local btn = S.button(0, h - 28, SIDEBAR_W, 28, txt("UI_TsT_Button_Close", "FECHAR"), self, function()
        if TsT_MissionBoard.instance then TsT_MissionBoard.instance:close() end
    end, { icon = "close" })
    btn:initialise()
    sidebar:addChild(btn)
end

function TsT_MissionBoard:refreshContent()
    ellipsisCache = {}
    if self.missionList and self.missionList.javaObject then
        missionListScrollY = self.missionList:getYScroll() or 0
    end
    self.missionList = nil
    if self.shopList and self.shopList.javaObject then
        shopListScrollY = self.shopList:getYScroll() or 0
    end
    self.shopList = nil
    if self.eventViewport and self.eventViewport.javaObject then
        eventScrollY = self.eventViewport:getYScroll() or 0
    end
    self.eventViewport = nil
    self:clearChildren()
    if S.kit then S.restoreTitleButtons(self) end
    local player = getPlayer()
    if not player then return end
    local pos = TsT.getModData(player)
    if not isPageAvailable(pos, abaAtiva) then abaAtiva = "missions" end

    self:buildHeader(pos)
    self:buildSidebar(pos)

    local contentX = WINDOW_PADDING + SIDEBAR_W + SIDEBAR_GAP
    local _, bodyTop = self:insets()
    local cp = ISPanel:new(contentX, bodyTop, self:getWidth() - contentX - WINDOW_PADDING, self:getHeight() - bodyTop - WINDOW_PADDING)
    cp.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    cp.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    cp:initialise()
    self:addChild(cp)

    if abaAtiva == "missions" then self:renderMissions(cp, pos) end
    if abaAtiva == "shop" then self:renderShop(cp, pos) end
    if abaAtiva == "status" then self:renderStatus(cp, pos) end
    if abaAtiva == "ranking" then self:renderRanking(cp, pos) end
    if abaAtiva == "event" then self:renderEvent(cp, pos) end
end

local function formatCooldownTime(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    local hours = math.floor(seconds / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    local secs = seconds % 60
    return string.format("%02d:%02d:%02d", hours, minutes, secs)
end

-- Coarser than formatCooldownTime on purpose: a 48h claim window is read as
-- "still have plenty of time" or "today", never as seconds.
local function formatClaimTimeLeft(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    local hours = math.floor(seconds / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    if hours > 0 then return hours .. "h " .. minutes .. "min" end
    return minutes .. "min"
end

-- ============================================================
-- Building blocks of the Missoes page (see TsT_MissionBoard:renderMissions):
-- a tier track on top, the mission list on the left and the detail pane of
-- the selected mission on the right.
-- ============================================================

local TYPE_COLORS = { KILL = C_RED, LOOT = C_GREEN, MIXED = C_ORANGE, NPC = S.c.purple }
local uiTextureCache = {}

-- Loose vanilla UI textures (16x16), looked up once. Missing ones stay nil and
-- the caller simply draws without them.
local function getUiTexture(path)
    local tex = uiTextureCache[path]
    if tex == nil then
        tex = getTexture(path) or false
        uiTextureCache[path] = tex
    end
    return tex or nil
end

local function missionKillGoal(mission)
    if (mission.type == "KILL" or mission.type == "MIXED") and mission.objectives and mission.objectives.kills then
        return tonumber(mission.objectives.kills)
    end
    return nil
end

-- A kill zone (objectives.zone, see TsT_Missions.lua) is a condition on the
-- kill objective rather than a type of its own, but it is what the player
-- needs to know first - so it takes over the type label.
-- The same goes for a hunt (objectives.killTarget = "npc"): the kills are
-- hostile NPCs rather than zombies. When a mission is both, the hunt names it
-- and the zone shows up in the objective's own text.
local function missionHuntsNpc(mission)
    return TsT.getMissionKillTarget ~= nil and TsT.getMissionKillTarget(mission) == "npc"
end

-- A site (objectives.site) the server fills with zombies is a place to clear,
-- which says more than "kill zone" - so it names the mission instead.
local function missionClearsSite(mission)
    return TsT.missionSpawnsTargets ~= nil and TsT.missionSpawnsTargets(mission) and not missionHuntsNpc(mission)
end

local function missionTypeLabel(mission)
    local hasZone = TsT.getMissionZone and TsT.getMissionZone(mission) ~= nil
    local huntsNpc = missionHuntsNpc(mission)
    local clearsSite = missionClearsSite(mission)
    if mission.type == "KILL" then
        if huntsNpc then return txt("UI_TsT_Type_NpcHunt", "Cacada de NPC") end
        if clearsSite then return txt("UI_TsT_Type_SiteClear", "Limpeza de local") end
        if hasZone then return txt("UI_TsT_Type_KillZone", "Zona de abate") end
        return txt("UI_TsT_Type_Kill", "Abate")
    end
    if mission.type == "LOOT" then return txt("UI_TsT_Type_Loot", "Entrega") end
    if huntsNpc then return txt("UI_TsT_Type_NpcHuntMixed", "Cacada e entrega") end
    if clearsSite then return txt("UI_TsT_Type_SiteClearMixed", "Limpeza de local e entrega") end
    if hasZone then return txt("UI_TsT_Type_MixedZone", "Zona de abate e entrega") end
    return txt("UI_TsT_Type_Mixed", "Abate e entrega")
end

-- Color a mission is drawn in: its type's, or the hunt's own when the kills
-- are NPCs (a LOOT mission has no kills, so it is never a hunt).
local function missionTypeColor(mission)
    if mission.type ~= "LOOT" and missionHuntsNpc(mission) then return TYPE_COLORS.NPC end
    return TYPE_COLORS[mission.type] or C_BORDER
end

-- "40 tamp. | +50 fama" for a list row. Falls back to the item count when a
-- mission pays in items only (the whole survivor route does).
local function shortRewardText(mission)
    local rewards = mission.rewards or {}
    local parts = {}
    if mission.pathId ~= "survivor" then
        if (tonumber(rewards.money) or 0) > 0 then table.insert(parts, tostring(rewards.money) .. " tamp.") end
        if (tonumber(rewards.fame) or 0) > 0 then table.insert(parts, "+" .. tostring(rewards.fame) .. " fama") end
    end
    if #parts == 0 then
        local count = 0
        for _, item in ipairs(rewards.items or {}) do count = count + (tonumber(item.count) or 1) end
        if count > 0 then table.insert(parts, tostring(count) .. " " .. txt("UI_TsT_Label_ItemsShort", "item(ns)")) end
    end
    return table.concat(parts, " | ")
end

-- One selectable line of the mission list. kind says where it comes from
-- ("main"/"daily" = held by the player, "offer" = today's daily, "mission" =
-- the catalog) and state how it is shown ("active", "available", "locked",
-- "done"). missionData is the live progress table of a held mission.
local function makeEntry(kind, state, mission, missionData)
    local entry = {
        kind = kind,
        state = state,
        mission = mission,
        missionData = missionData or {},
        key = kind .. ":" .. tostring(mission.id),
        isDaily = kind == "daily" or kind == "offer",
        title = TsT.getMissionTitle(mission),
        killGoal = missionKillGoal(mission),
        zone = TsT.getMissionZone and TsT.getMissionZone(mission) or nil,
        huntsNpc = mission.type ~= "LOOT" and missionHuntsNpc(mission),
    }
    entry.color = entry.isDaily and C_ACCENT or missionTypeColor(mission)
    if entry.isDaily then
        entry.title = txt("UI_TsT_MissionMonitor_TabDaily", "Diaria") .. ": " .. entry.title
    end

    local itemCount = 0
    local itemFracSum = 0
    if missionHasItemObjectives(mission) then
        -- The first item to deliver doubles as the mission's icon.
        local first = mission.objectives.items[1]
        entry.iconItemType = TsT.getObjectiveDisplayItemType and TsT.getObjectiveDisplayItemType(first) or first.name
        for _, req in ipairs(mission.objectives.items) do
            itemCount = itemCount + 1
            if state == "active" then
                local progress = TsT.getMissionItemObjectiveProgress(entry.missionData, req)
                if progress.required > 0 then itemFracSum = itemFracSum + progress.delivered / progress.required end
            end
        end
    end
    entry.objectiveCount = itemCount + (entry.killGoal and 1 or 0)
    entry.itemFracSum = itemFracSum
    if state == "available" then entry.subText = shortRewardText(mission) end
    return entry
end

-- Overall progress (0..1) of a held mission: every objective weighs the same.
-- Deliveries were summed when the entry was built; kills are read live, since
-- they tick without the page being rebuilt in between.
local function entryProgress(entry)
    local count = entry.objectiveCount or 0
    if count <= 0 then return 0 end
    local sum = entry.itemFracSum or 0
    if entry.killGoal and entry.killGoal > 0 then
        sum = sum + math.min(1, getMissionKillProgress(getPlayer(), entry.missionData) / entry.killGoal)
    end
    return math.max(0, math.min(1, sum / count))
end

local function drawEntryIcon(target, entry, x, y, size, alpha)
    local c = entry.color
    S.box(target, x, y, size, size, c, 0.30 * alpha, 0.75 * alpha)
    local inset = math.floor((size - 16) / 2)
    if entry.state == "done" then
        local tick = getUiTexture("media/ui/Tick_Mark-10.png")
        if tick then
            target:drawTexture(tick, x + inset, y + inset, 1)
            return
        end
    end
    if entry.iconItemType then
        drawItemIcon(target, entry.iconItemType, x + 3, y + 3, size - 6, alpha)
        return
    end
    -- Kill missions: the hunt icon when the kills are NPCs, a crosshair when
    -- they are tied to a zone, the vanilla skull otherwise.
    if entry.huntsNpc then
        local hunt = getIconTexture("hunt")
        if hunt then
            target:drawTexture(hunt, x + math.floor((size - 20) / 2), y + math.floor((size - 20) / 2), alpha)
            return
        end
    end
    if entry.zone then
        local crosshair = getIconTexture("zone")
        if crosshair then
            target:drawTexture(crosshair, x + math.floor((size - 20) / 2), y + math.floor((size - 20) / 2), alpha)
            return
        end
    end
    local skull = getUiTexture("media/ui/Skull1.png")
    if skull then target:drawTexture(skull, x + inset, y + inset, alpha) end
end

-- Draws one mission row of the list at y: type strip, icon, title and either a
-- progress bar (held missions) or a one-line note (reward, requirement...).
local function drawEntryRow(target, entry, y, w, selected)
    local c = entry.color
    local dim = entry.state == "locked" or entry.state == "done"
    if selected then
        S.selectedRow(target, 0, y + 1, w, LIST_ROW_H - 2)
    else
        S.divider(target, 0, y + LIST_ROW_H - 1, w)
    end
    target:drawRect(0, y, 4, LIST_ROW_H, dim and 0.40 or 1, c.r, c.g, c.b)
    drawEntryIcon(target, entry, 12, y + math.floor((LIST_ROW_H - 28) / 2), 28, dim and 0.45 or 1)

    -- Two text lines, centered as a pair in the row.
    local textX = 48
    local textW = w - textX - 20
    local titleY = y + 5
    local subY = titleY + FONT_HGT_BODY + 2
    local shade = dim and 0.58 or 1
    target:drawText(ellipsizeText(entry.title, FONT_BODY, textW), textX, titleY, shade, shade, shade, 1, FONT_BODY)

    if entry.state == "active" then
        local pct = entryProgress(entry)
        local barW = textW - 44
        local barY = subY + math.floor((FONT_HGT_BODY - 6) / 2)
        S.bar(target, textX, barY, barW, 6, pct, c)
        target:drawTextRight(tostring(math.floor(pct * 100 + 0.5)) .. "%", w - 20, subY, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
        return
    end

    local sc = entry.subColor or C_MUTED
    target:drawText(ellipsizeText(entry.subText or "", FONT_BODY, textW), textX, subY, sc.r, sc.g, sc.b, 1, FONT_BODY)
end

-- Everything the list shows for the specialization being browsed (nil while on
-- the survivor route), grouped by state: held, available, locked, done.
-- rows is what goes into the list box (group headers, info lines and entries);
-- selectable holds just the entries, in the same order.
local function buildMissionRows(pos, selectedPath)
    local rows, selectable = {}, {}
    local function addHeader(text, rightText, toggle)
        table.insert(rows, { isHeader = true, text = text, rightText = rightText, toggle = toggle })
    end
    local function addInfo(text)
        table.insert(rows, { isInfo = true, text = text })
    end
    local function addEntry(entry)
        table.insert(rows, entry)
        table.insert(selectable, entry)
        return entry
    end

    -- Held missions are listed whatever specialization is being browsed: one
    -- per specialization, plus the daily, each possibly from a different one.
    local heldMissions = TsT.getActiveMissionList(pos)
    local dailyPathId, dailyPathData, dailyMission = TsT.getActiveDailyContext(pos)
    local dailyEntry = nil
    if #heldMissions > 0 or dailyMission then
        addHeader(txt("UI_TsT_Group_InProgress", "Em andamento"), tostring(#heldMissions + (dailyMission and 1 or 0)))
        for _, held in ipairs(heldMissions) do
            addEntry(makeEntry("main", "active", held.mission, held.missionData))
        end
        if dailyMission then
            dailyEntry = addEntry(makeEntry("daily", "active", dailyMission, dailyPathData.activeDailyMissionData))
            dailyEntry.dailyPathId = dailyPathId
        end
    end

    -- Only one daily may be held at a time across every specialization, so the
    -- offer (or its cooldown) is shown only while none is held.
    local available = TsT.getAvailableMissions(pos, selectedPath)
    local offer, cooldown = nil, 0
    if selectedPath and not dailyMission then
        local now = TsT.getTimestamp()
        cooldown = TsT.getDailyCooldownRemaining(pos, now)
        offer = TsT.getAvailableDailyMissionForPath(pos, selectedPath, now)
    end
    addHeader(txt("UI_TsT_Group_Available", "Disponiveis"), tostring(#available + (offer and 1 or 0)))
    if offer then addEntry(makeEntry("offer", "available", offer)) end
    if cooldown > 0 then
        addInfo(txt("UI_TsT_MissionMonitor_TabDaily", "Diaria") .. ": " .. txt("UI_TsT_Label_DailyNextIn", "Libera em: ") .. formatCooldownTime(cooldown))
    end
    for _, mission in ipairs(available) do addEntry(makeEntry("mission", "available", mission)) end
    if #available == 0 and not offer then
        addInfo(txt("UI_TsT_Label_NoMissionsAvailable", "Nenhuma missao disponivel."))
    end

    local locked, done, total = {}, {}, 0
    local pathId = selectedPath or "survivor"
    local tier = 1
    if selectedPath then tier = TsT.getTierForPath(pos, selectedPath) end
    local unlockedOrder = TsT.getUnlockedSurvivorOrder(pos)
    for _, mission in ipairs(TsT.Missions or {}) do
        if mission.pathId == pathId then
            total = total + 1
            if TsT.isMissionCompleted(pos, mission.id) then
                table.insert(done, mission)
            elseif selectedPath then
                if (mission.tier or 1) > tier then table.insert(locked, mission) end
            elseif (mission.order or 0) > unlockedOrder then
                table.insert(locked, mission)
            end
        end
    end

    if #locked > 0 then
        addHeader(txt("UI_TsT_Group_Locked", "Bloqueadas"), tostring(#locked))
        for _, mission in ipairs(locked) do
            local entry = addEntry(makeEntry("mission", "locked", mission))
            if selectedPath then
                entry.subText = txt("UI_TsT_Label_RequiresTier", "Requer Tier") .. " " .. tostring(mission.tier or 1)
            else
                entry.subText = txt("UI_TsT_Label_RequiresPrevious", "Conclua a missao anterior")
            end
        end
    end

    -- Collapsed by default: a finished specialization would otherwise bury the
    -- rest of the list. Clicking the header toggles it.
    addHeader((completedExpanded and "[-] " or "[+] ") .. txt("UI_TsT_Group_Done", "Concluidas"), tostring(#done) .. " / " .. tostring(total), "done")
    if completedExpanded then
        for _, mission in ipairs(done) do
            local entry = addEntry(makeEntry("mission", "done", mission))
            entry.subText = txt("UI_TsT_Label_Completed", "Concluida")
            entry.subColor = C_GREEN
        end
    end

    return { rows = rows, selectable = selectable, dailyEntry = dailyEntry }
end

-- Tier track of the specialization being browsed: one node per tier, the bar
-- between them filled up to the current fame, and what the next tier opens.
local function addTierTrack(cp, pos, pathId, y)
    local path = TsT.getPathById(pathId)
    local levelCount = #(TsT.FameLevels or {})
    local fame = tonumber(TsT.getPathFame(pos, pathId)) or 0
    local tier = TsT.getTierForPath(pos, pathId)
    local curMin = tonumber(TsT.getFameMinParaTier(tier)) or 0
    local nextMin = nil
    if tier < levelCount then nextMin = tonumber(TsT.getFameMinParaTier(tier + 1)) end

    local panel = ISPanel:new(0, y, cp:getWidth(), TIER_TRACK_H)
    panel.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    panel.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    panel.stripColor = path and path.cor or C_GOLD
    panel.titleText = pathDisplayName(pathId)
    panel.tier = tier
    panel.levelCount = levelCount
    panel.levelNames = {}
    for i = 1, levelCount do panel.levelNames[i] = TsT.getNomeNivel(i) end

    local fameLabel = txt("UI_TsT_Label_FameWord", "fama")
    if nextMin and nextMin > curMin then
        local nextName = TsT.getNomeNivel(tier + 1)
        panel.progress = math.max(0, math.min(1, (fame - curMin) / (nextMin - curMin)))
        panel.fameText = fame .. " / " .. nextMin .. " " .. fameLabel .. " | "
            .. txt("UI_TsT_Label_Missing", "faltam") .. " " .. math.max(0, nextMin - fame) .. " "
            .. txt("UI_TsT_Label_For", "para") .. " " .. nextName

        local newMissions = 0
        for _, mission in ipairs(TsT.Missions or {}) do
            if mission.pathId == pathId and (mission.tier or 1) == tier + 1 then newMissions = newMissions + 1 end
        end
        -- The shop gate follows the player's BEST specialization, so this tier
        -- only opens shop items when it would also be a new best.
        local newShopItems = 0
        if tier + 1 > TsT.getBestTier(pos) then
            for _, item in ipairs(TsT.getItensLoja(pos, true) or {}) do
                if (item.tierMin or 1) == tier + 1 then newShopItems = newShopItems + 1 end
            end
        end
        local unlock = nextName .. ": +" .. newMissions .. " " .. txt("UI_TsT_Label_UnlockMissions", "missoes")
        if newShopItems > 0 then
            unlock = unlock .. ", +" .. newShopItems .. " " .. txt("UI_TsT_Label_UnlockShopItems", "itens na loja")
        end
        panel.unlockText = txt("UI_TsT_Label_NextUnlock", "Proximo tier - ") .. unlock
    else
        panel.progress = 1
        panel.fameText = fame .. " " .. fameLabel .. " | " .. txt("UI_TsT_Label_MaxTier", "Tier maximo")
        panel.unlockText = txt("UI_TsT_Label_AllTiersUnlocked", "Todos os tiers desta especializacao estao liberados.")
    end

    panel.render = function(self)
        local w, h = self:getWidth(), self:getHeight()
        local c = self.stripColor
        renderPanelFrame(self, 0, 0, w, h, 0.13)
        self:drawRect(0, 0, 4, h, 1, c.r, c.g, c.b)
        local fameW = getTextManager():MeasureStringX(FONT_BODY, self.fameText)
        self:drawText(ellipsizeText(self.titleText, FONT_PANEL_TITLE, w - fameW - 68), 16, 8, C_TITLE.r, C_TITLE.g, C_TITLE.b, 1, FONT_PANEL_TITLE)
        self:drawTextRight(self.fameText, w - 12, 8 + math.floor((FONT_HGT_TITLE - FONT_HGT_BODY) / 2), C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
        local starIcon = getIconTexture("star_16")
        if starIcon then
            self:drawTexture(starIcon, w - 12 - fameW - 22, 8 + math.floor((FONT_HGT_TITLE - 16) / 2), 0.80)
        end

        local count = self.levelCount
        if count >= 2 then
            local x0, lineY, node = 48, TIER_LINE_Y, 18
            local step = (w - 96) / (count - 1)
            local segW = math.floor(step)
            for i = 1, count - 1 do
                local sx = math.floor(x0 + (i - 1) * step)
                local fill = 0
                if i < self.tier then fill = 1 elseif i == self.tier then fill = self.progress end
                S.bar(self, sx, lineY - 2, segW, 4, fill, c)
            end
            local numberY = lineY - math.floor(fontHeight(FONT_BODY, "1") / 2)
            for i = 1, count do
                local nx = math.floor(x0 + (i - 1) * step)
                local bx, by = nx - node / 2, lineY - node / 2
                local reached = i <= self.tier
                local current = i == self.tier
                S.node(self, bx, by, node, c, reached, current)
                local numShade = reached and 0.05 or 0.60
                self:drawTextCentre(tostring(i), nx, numberY, numShade, numShade, numShade, 1, FONT_BODY)
                local nameShade = current and 1 or 0.60
                self:drawTextCentre(self.levelNames[i] or "", nx, TIER_NAMES_Y, nameShade, nameShade, nameShade, 1, FONT_BODY)
            end
        end
        self:drawText(ellipsizeText(self.unlockText, FONT_BODY, w - 32), 16, TIER_UNLOCK_Y, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
    end
    panel:initialise()
    cp:addChild(panel)
    return y + TIER_TRACK_H + SECTION_GAP
end

-- Reward chips for the detail pane, laid out left to right and wrapped to at
-- most maxRows. Returns the chips (each with its x, y, w and what to draw)
-- and the rows used; chips.hidden counts the ones that did not fit.
local function layoutRewardChips(mission, maxW, maxRows)
    local rewards = mission.rewards or {}
    local specs = {}
    if mission.pathId ~= "survivor" then
        if (tonumber(rewards.money) or 0) > 0 then
            table.insert(specs, { text = tostring(rewards.money) .. " tamp.", icon = "cap_16", swatch = C_GOLD })
        end
        if (tonumber(rewards.fame) or 0) > 0 then
            table.insert(specs, { text = "+" .. tostring(rewards.fame) .. " fama", icon = "star_16", swatch = C_ACCENT })
        end
    end
    for _, item in ipairs(rewards.items or {}) do
        table.insert(specs, { text = TsT.getItemDisplayName(item.type) .. " x" .. tostring(item.count or 1), itemType = item.type })
    end
    -- A site's loot bag (objectives.site): not handed in with the mission but
    -- dropped on the spot by the last kill, with random loot inside.
    local bagType = TsT.getMissionLootBagType and TsT.getMissionLootBagType(mission) or nil
    if bagType then
        table.insert(specs, { text = txt("UI_TsT_Site_BagReward", "Bolsa com loot no local"), itemType = bagType })
    end

    local tm = getTextManager()
    local chips = {}
    local x, row = 0, 1
    for index, spec in ipairs(specs) do
        local iconW = (spec.itemType or spec.icon) and 22 or 14
        local text = ellipsizeText(spec.text, FONT_BODY, maxW - iconW - 20)
        local chipW = 8 + iconW + tm:MeasureStringX(FONT_BODY, text) + 8
        if x > 0 and x + chipW > maxW then
            row = row + 1
            x = 0
        end
        if row > maxRows then
            chips.hidden = #specs - index + 1
            break
        end
        spec.text = text
        spec.iconW = iconW
        spec.x = x
        spec.y = (row - 1) * (CHIP_H + CHIP_GAP)
        spec.w = chipW
        table.insert(chips, spec)
        x = x + chipW + CHIP_GAP
    end
    local rowsUsed = 0
    if #chips > 0 then rowsUsed = math.min(row, maxRows) end
    return chips, rowsUsed
end

-- Detail pane of the mission selected in the list: tags, description, one bar
-- per objective, reward chips and the actions that fit its state (accept, or
-- complete/deliver + abandon + HUD monitor for a held one). browsedPath is the
-- specialization on screen, so a held mission from another one gets named.
local function addDetailPane(cp, owner, player, pos, entry, x, y, w, h, browsedPath)
    local pane = ISPanel:new(x, y, w, h)
    pane.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    pane.borderColor = { r = 0, g = 0, b = 0, a = 0 }

    if not entry then
        pane.emptyText = txt("UI_TsT_Label_SelectMission", "Selecione uma missao na lista.")
        pane.render = function(self)
            local pw, ph = self:getWidth(), self:getHeight()
            renderPanelFrame(self, 0, 0, pw, ph, 0.14)
            self:drawTextCentre(self.emptyText, math.floor(pw / 2), math.floor(ph / 2) - 8, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
        end
        pane:initialise()
        cp:addChild(pane)
        return
    end

    local mission = entry.mission
    local state = entry.state
    local active = state == "active"
    local isDaily = entry.kind == "daily"
    local innerW = w - DETAIL_PAD * 2

    local tags = {}
    if entry.isDaily then
        table.insert(tags, { text = txt("UI_TsT_MissionMonitor_TabDaily", "Diaria"), color = C_ACCENT })
    end
    table.insert(tags, { text = missionTypeLabel(mission), color = missionTypeColor(mission) })
    if mission.pathId == "survivor" then
        if mission.order then
            table.insert(tags, { text = txt("UI_TsT_Label_MissionSingular", "Missao") .. " " .. tostring(mission.order) .. "/10", color = C_BORDER })
        end
    else
        table.insert(tags, { text = "Tier " .. tostring(mission.tier or 1), color = C_BORDER })
        if mission.pathId ~= browsedPath then
            table.insert(tags, { text = pathDisplayName(mission.pathId), color = C_BORDER })
        end
    end
    if active then
        table.insert(tags, { text = txt("UI_TsT_Label_ActiveTag", "Ativa"), color = C_ACCENT })
    elseif state == "locked" then
        table.insert(tags, { text = txt("UI_TsT_Label_TierLocked", "Bloqueado"), color = C_ORANGE })
    elseif state == "done" then
        table.insert(tags, { text = txt("UI_TsT_Label_Completed", "Concluida"), color = C_GREEN })
    end

    -- Objectives. The inventory is only counted for missions the player can
    -- act on now (held or available), where "how many do I have" matters.
    local objectives = {}
    local showInventory = active or state == "available"
    local inv = nil
    if showInventory then inv = player:getInventory() end
    if entry.killGoal then
        local killLabel = entry.huntsNpc
            and txt("UI_TsT_Objective_HuntLabel", "Eliminar NPCs hostis")
            or txt("UI_TsT_Objective_KillLabel", "Eliminar zumbis")
        if entry.zone then
            local inZone = entry.huntsNpc
                and txt("UI_TsT_Objective_HuntInZone", "Eliminar NPCs hostis em")
                or (missionClearsSite(mission) and txt("UI_TsT_Objective_ClearSite", "Limpar os zumbis de"))
                or txt("UI_TsT_Objective_KillInZone", "Eliminar zumbis em")
            killLabel = inZone .. " " .. (TsT.getMissionZoneName(mission) or txt("UI_TsT_Zone_Unnamed", "zona marcada"))
        end
        table.insert(objectives, {
            label = killLabel,
            required = entry.killGoal,
            current = state == "done" and entry.killGoal or 0,
            liveKills = active,
            -- Set while the zone still matters: the row then shows, live, how
            -- far the player is from it.
            zoneMission = (entry.zone and state ~= "done") and mission or nil,
        })
    end
    if missionHasItemObjectives(mission) then
        for _, req in ipairs(mission.objectives.items) do
            local progress = TsT.getMissionItemObjectiveProgress(entry.missionData, req, inv)
            local displayType = TsT.getObjectiveDisplayItemType and TsT.getObjectiveDisplayItemType(req) or req.name
            local objective = {
                label = TsT.getItemDisplayName(displayType),
                itemType = displayType,
                required = progress.required,
                current = state == "done" and progress.required or progress.delivered,
            }
            if showInventory and not progress.complete then
                objective.note = txt("UI_TsT_Label_OnHand", "Com voce: ") .. tostring(progress.available)
            end
            table.insert(objectives, objective)
        end
    end

    -- One-line note above the buttons: why a mission cannot be taken yet.
    local noteText, noteColor = nil, C_ORANGE
    if state == "locked" then
        if mission.pathId == "survivor" then
            noteText = txt("UI_TsT_Label_RequiresPreviousLong", "Conclua a missao anterior para liberar esta.")
        else
            local missing = math.max(0, (tonumber(TsT.getFameMinParaTier(mission.tier or 1)) or 0) - (tonumber(TsT.getPathFame(pos, mission.pathId)) or 0))
            noteText = txt("UI_TsT_Label_RequiresTier", "Requer Tier") .. " " .. tostring(mission.tier or 1)
                .. " - " .. txt("UI_TsT_Label_Missing", "faltam") .. " " .. missing .. " "
                .. txt("UI_TsT_Label_FameHere", "de fama nesta especializacao.")
        end
    elseif state == "available" and entry.kind == "mission" and TsT.getActiveMissionEntry(pos, mission.pathId) then
        noteText = txt("UI_TsT_Label_FinishActiveFirst", "Conclua ou abandone a missao ativa desta especializacao para aceitar outra.")
    end

    -- Vertical layout. The description takes whatever height is left over.
    local hasButtons = active or state == "available"
    local titleY = 12 + TAG_H + 8
    local descY = titleY + FONT_HGT_TITLE + 6
    local labelH = FONT_HGT_BODY + 4
    local objectivesH = 0
    if #objectives > 0 then objectivesH = labelH + #objectives * OBJECTIVE_ROW_H end
    local noteH = noteText and (FONT_HGT_BODY + 8) or 0
    local buttonsH = hasButtons and (MISSION_BUTTON_H + 12) or 0
    -- Reward chips wrap to up to 3 rows, but never into the buttons: the rows
    -- that fit are what is left after the objectives, one line of description,
    -- the note and the buttons. Chips that do not fit are counted in "(+N)".
    local fixedH = descY + LINE_STEP + 12 + objectivesH + noteH + buttonsH + 22 + labelH
    local rowsFit = math.floor((h - fixedH) / (CHIP_H + CHIP_GAP))
    local chips, chipRows = layoutRewardChips(mission, innerW, math.max(1, math.min(3, rowsFit)))
    local rewardsH = 0
    if chipRows > 0 then rewardsH = labelH + chipRows * (CHIP_H + CHIP_GAP) end
    local descAvail = h - descY - 12 - objectivesH - rewardsH - noteH - buttonsH - 12
    local descMax = math.max(1, math.min(6, math.floor(descAvail / LINE_STEP)))
    local descLines = wrapText(TsT.getMissionDescription(mission), innerW, FONT_BODY)
    local shownLines = {}
    for i = 1, math.min(#descLines, descMax) do
        local line = descLines[i]
        if i == descMax and #descLines > descMax then line = line .. " ..." end
        shownLines[i] = line
    end

    pane.tags = tags
    pane.titleText = TsT.getMissionTitle(mission)
    pane.descLines = shownLines
    -- Zone missions get a "see on map" button on the title row (see below),
    -- so the title gives up that much width.
    local showMapButton = entry.zone ~= nil and state ~= "done" and TsT.ZoneMarker ~= nil
    local mapButtonW = 120
    pane.titleReserve = showMapButton and (mapButtonW + 8) or 0
    pane.titleY = titleY
    pane.descY = descY
    pane.labelH = labelH
    pane.objectives = objectives
    pane.objectivesY = descY + #shownLines * LINE_STEP + 12
    pane.chips = chips
    pane.rewardsY = pane.objectivesY + objectivesH
    pane.rewardsLabel = txt("UI_TsT_Label_Rewards", "Recompensas")
    if chips.hidden then pane.rewardsLabel = pane.rewardsLabel .. " (+" .. tostring(chips.hidden) .. ")" end
    pane.noteText = noteText
    pane.noteColor = noteColor
    pane.noteY = pane.rewardsY + rewardsH
    pane.missionData = entry.missionData
    pane.accentColor = entry.color
    pane.liveBars = active
    pane.barColor = state == "done" and C_GREEN or entry.color
    pane.render = function(self)
        local pw, ph = self:getWidth(), self:getHeight()
        local tm = getTextManager()
        local pad = DETAIL_PAD
        local inner = pw - pad * 2
        local ac = self.accentColor
        renderPanelFrame(self, 0, 0, pw, ph, 0.14)
        self:drawRect(0, 0, pw, 3, 1, ac.r, ac.g, ac.b)

        local tagX = pad
        for _, tag in ipairs(self.tags) do
            local tagW = tm:MeasureStringX(FONT_BODY, tag.text) + 12
            local tc = tag.color
            S.tag(self, tagX, 12, tagW, TAG_H, tc)
            self:drawText(tag.text, tagX + 6, 12 + math.floor((TAG_H - FONT_HGT_BODY) / 2), C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
            tagX = tagX + tagW + 6
        end

        self:drawText(ellipsizeText(self.titleText, FONT_PANEL_TITLE, inner - self.titleReserve), pad, self.titleY, C_TITLE.r, C_TITLE.g, C_TITLE.b, 1, FONT_PANEL_TITLE)
        for i, line in ipairs(self.descLines) do
            self:drawText(ellipsizeText(line, FONT_BODY, inner), pad, self.descY + (i - 1) * LINE_STEP, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
        end

        if #self.objectives > 0 then
            self:drawText(txt("UI_TsT_Label_Objectives", "Objetivos"), pad, self.objectivesY, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
            for i, objective in ipairs(self.objectives) do
                local oy = self.objectivesY + self.labelH + (i - 1) * OBJECTIVE_ROW_H
                local textY = oy + math.floor((OBJECTIVE_TEXT_H - FONT_HGT_BODY) / 2)
                local current = objective.current
                if objective.liveKills then
                    current = math.min(getMissionKillProgress(getPlayer(), self.missionData), objective.required)
                end
                local labelX = pad
                if objective.itemType then
                    drawItemIcon(self, objective.itemType, pad, oy + math.floor((OBJECTIVE_TEXT_H - 20) / 2), 20, 1)
                    labelX = pad + 26
                end
                local countText = tostring(current) .. " / " .. tostring(objective.required)
                local rightUsed = tm:MeasureStringX(FONT_BODY, countText) + 12
                self:drawTextRight(countText, pw - pad, textY, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
                local note = objective.note
                if objective.zoneMission and TsT.ZoneMarker and TsT.ZoneMarker.getDistanceText then
                    note = TsT.ZoneMarker.getDistanceText(objective.zoneMission)
                end
                if note and note ~= "" then
                    self:drawTextRight(note, pw - pad - rightUsed, textY, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
                    rightUsed = rightUsed + tm:MeasureStringX(FONT_BODY, note) + 12
                end
                self:drawText(ellipsizeText(objective.label, FONT_BODY, pw - pad - rightUsed - labelX), labelX, textY, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)

                local frac = 1
                if objective.required > 0 then frac = math.max(0, math.min(1, current / objective.required)) end
                local bc = self.barColor
                if self.liveBars then bc = objectiveColorForProgress(current, objective.required) end
                local barY = oy + OBJECTIVE_TEXT_H + 4
                S.bar(self, pad, barY, inner, 8, frac, bc)
            end
        end

        if #self.chips > 0 then
            self:drawText(self.rewardsLabel, pad, self.rewardsY, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
            for _, chip in ipairs(self.chips) do
                local cx, cy = pad + chip.x, self.rewardsY + self.labelH + chip.y
                S.quiet(self, cx, cy, chip.w, CHIP_H)
                if chip.itemType then
                    drawItemIcon(self, chip.itemType, cx + 6, cy + math.floor((CHIP_H - 18) / 2), 18, 1)
                else
                    -- Tampinhas / fama: their icon, or a colored square if the
                    -- icon file is missing.
                    local iconTex = getIconTexture(chip.icon)
                    if iconTex then
                        self:drawTexture(iconTex, cx + 6, cy + math.floor((CHIP_H - 16) / 2), 1)
                    else
                        local sw = chip.swatch
                        self:drawRect(cx + 8, cy + math.floor((CHIP_H - 10) / 2), 10, 10, 1, sw.r, sw.g, sw.b)
                    end
                end
                self:drawText(chip.text, cx + 8 + chip.iconW, cy + math.floor((CHIP_H - FONT_HGT_BODY) / 2), C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
            end
        end

        if self.noteText then
            local nc = self.noteColor
            self:drawText(ellipsizeText(self.noteText, FONT_BODY, inner), pad, self.noteY + 4, nc.r, nc.g, nc.b, 1, FONT_BODY)
        end
    end
    pane:initialise()
    cp:addChild(pane)

    if showMapButton then
        -- Opens the world map centered on the zone. The board is closed first:
        -- it would otherwise sit on top of the full-screen map.
        local btnMap = S.button(x + w - DETAIL_PAD - mapButtonW, y + titleY, mapButtonW, math.max(24, FONT_HGT_TITLE), txt("UI_TsT_Button_ShowOnMap", "VER NO MAPA"), owner, function()
            if TsT.ZoneMarker.showOnMap(mission) and TsT_MissionBoard.instance then
                TsT_MissionBoard.instance:close()
            end
        end)
        S.setKind(btnMap, "danger")
        btnMap:initialise()
        cp:addChild(btnMap)
    end

    if not hasButtons then return end
    local buttonX = x + DETAIL_PAD
    local buttonY = y + h - 12 - MISSION_BUTTON_H

    if not active then
        local acceptDaily = entry.kind == "offer"
        local btnAccept = S.button(buttonX, buttonY, 150, MISSION_BUTTON_H, txt("UI_TsT_Button_Accept", "ACEITAR"), owner, function()
            if isClient() then
                sendClientCommand(player, "TsT", acceptDaily and "acceptDailyMission" or "acceptMission", { missionId = mission.id })
            elseif acceptDaily then
                TsT.MissionManager.aceitarMissaoDiaria(player, mission.id)
            else
                TsT.MissionManager.aceitarMissao(player, mission.id)
            end
        end)
        S.setKind(btnAccept, "primary")
        btnAccept:initialise()
        cp:addChild(btnAccept)
        return
    end

    local actionState = buildMissionActionState(player, mission, entry.missionData)
    local btnPrimary = S.button(buttonX, buttonY, MISSION_BUTTON_W, MISSION_BUTTON_H, missionPrimaryButtonTitle(actionState.primaryAction), owner, function()
        if actionState.primaryAction == "deliver" then
            if isClient() then
                sendClientCommand(player, "TsT", isDaily and "depositDailyMissionItems" or "depositMissionItems", { missionId = mission.id })
                requestMissionSync(player)
            elseif isDaily then
                TsT.MissionManager.depositarItensMissaoDiaria(player, mission.id)
            else
                TsT.MissionManager.depositarItensMissao(player, mission.id)
            end
            return
        end

        if isClient() then
            sendClientCommand(player, "TsT", isDaily and "completeDailyMission" or "completeMission", { missionId = mission.id })
        elseif isDaily then
            TsT.MissionManager.completarMissaoDiaria(player, mission.id)
        else
            TsT.MissionManager.completarMissao(player, mission.id)
        end
    end)
    stylePrimaryMissionButton(btnPrimary, actionState.primaryAction, actionState.primaryEnabled)
    btnPrimary:initialise()
    cp:addChild(btnPrimary)

    local abandonKey = isDaily and "UI_TsT_Button_AbandonDailyMission" or "UI_TsT_Button_AbandonMission"
    local btnAbandon = S.button(buttonX + MISSION_BUTTON_W + 8, buttonY, MISSION_BUTTON_W, MISSION_BUTTON_H, txt(abandonKey, "ABANDONAR"), owner, function()
        if isClient() then
            sendClientCommand(player, "TsT", isDaily and "abandonDailyMission" or "abandonMission", { missionId = mission.id })
        elseif isDaily then
            TsT.MissionManager.abandonarMissaoDiaria(player, mission.id)
        else
            TsT.MissionManager.abandonarMissao(player, mission.id)
        end
    end)
    S.setKind(btnAbandon, "danger")
    btnAbandon:initialise()
    cp:addChild(btnAbandon)

    addMissionMonitorButton(cp, owner, buttonX + (MISSION_BUTTON_W + 8) * 2, buttonY)
end

-- ============================================================
-- Shared pieces of the Loja / Ranking / Status / Evento pages, drawn in the
-- same language as the Missoes page: framed blocks with a colored edge,
-- compact two-line rows, progress bars and the white line icons.
-- ============================================================

local function drawBar(target, x, y, w, h, frac, color)
    S.bar(target, x, y, w, h, frac, color)
end

-- One-line framed strip that opens a page: a statement on the left, a quieter
-- note on the right. Returns the y just below it.
local function addInfoStrip(cp, y, leftText, rightText, color)
    local strip = ISPanel:new(0, y, cp:getWidth(), INFO_STRIP_H)
    strip.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    strip.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    strip.leftText = tostring(leftText or "")
    strip.rightText = rightText and tostring(rightText) or nil
    strip.stripColor = color or C_GOLD
    strip.render = function(self)
        local w, h = self:getWidth(), self:getHeight()
        local c = self.stripColor
        local textY = math.floor((h - FONT_HGT_BODY) / 2)
        renderPanelFrame(self, 0, 0, w, h, 0.13)
        self:drawRect(0, 0, 4, h, 1, c.r, c.g, c.b)
        local rightW = 0
        if self.rightText then
            rightW = getTextManager():MeasureStringX(FONT_BODY, self.rightText) + 16
            self:drawTextRight(self.rightText, w - 12, textY, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
        end
        self:drawText(ellipsizeText(self.leftText, FONT_BODY, w - 28 - rightW), 16, textY, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
    end
    strip:initialise()
    cp:addChild(strip)
    return y + INFO_STRIP_H + SECTION_GAP
end

-- A labelled progress bar as a panel of its own, for pages that stack several
-- (the Evento page). Returns the y just below it.
local function addProgressRow(cp, x, y, w, label, current, required, itemType)
    local row = ISPanel:new(x, y, w, OBJECTIVE_ROW_H)
    row.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    row.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    row.label = tostring(label or "")
    row.current = tonumber(current) or 0
    row.required = tonumber(required) or 0
    row.itemType = itemType
    row.render = function(self)
        local rw = self:getWidth()
        local textY = math.floor((OBJECTIVE_TEXT_H - FONT_HGT_BODY) / 2)
        local labelX = 0
        if self.itemType then
            drawItemIcon(self, self.itemType, 0, math.floor((OBJECTIVE_TEXT_H - 20) / 2), 20, 1)
            labelX = 26
        end
        local countText = tostring(math.min(self.current, self.required)) .. " / " .. tostring(self.required)
        local countW = getTextManager():MeasureStringX(FONT_BODY, countText)
        self:drawTextRight(countText, rw, textY, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
        self:drawText(ellipsizeText(self.label, FONT_BODY, rw - countW - 12 - labelX), labelX, textY, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
        local frac = 1
        if self.required > 0 then frac = self.current / self.required end
        drawBar(self, 0, OBJECTIVE_TEXT_H + 4, rw, 8, frac, objectiveColorForProgress(self.current, self.required))
    end
    row:initialise()
    cp:addChild(row)
    return y + OBJECTIVE_ROW_H
end

-- Frame for a block whose height is only known once its content is laid out.
-- beginCard adds it first, so it sits behind whatever is added next;
-- finishCard then stretches it down to bottomY and returns the next free y.
local function beginCard(cp, y, color)
    local card = ISPanel:new(0, y, cp:getWidth(), 8)
    card.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    card.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    card.stripColor = color or C_GOLD
    card.render = function(self)
        local w, h = self:getWidth(), self:getHeight()
        local c = self.stripColor
        renderPanelFrame(self, 0, 0, w, h, 0.13)
        self:drawRect(0, 0, 4, h, 1, c.r, c.g, c.b)
    end
    card:initialise()
    cp:addChild(card)
    return card
end

local function finishCard(card, bottomY)
    card:setHeight(math.max(8, bottomY - card:getY()))
    return bottomY + SECTION_GAP
end

-- ------------------------------------------------------------
-- Loja
-- ------------------------------------------------------------

-- Where the buy button of a shop row starts; the click test uses the same x.
local function shopButtonX(listWidth)
    return listWidth - MISSION_BUTTON_W - 20
end

-- One shop item: icon, name, what you get, the price in tampinhas and the buy
-- button. money is the player's wallet, to flag a price they cannot pay yet.
local function drawShopRow(target, shopItem, y, w, h, money)
    local locked = shopItem.locked == true
    local price = tonumber(shopItem.preco) or 0
    local affordable = money >= price
    local alpha = locked and 0.45 or 1
    S.divider(target, 0, y + h - 1, w)

    local boxY = y + math.floor((h - 28) / 2)
    S.box(target, 12, boxY, 28, 28, C_GOLD, 0.25 * alpha, 0.60 * alpha)
    if shopItem.itemType then drawItemIcon(target, shopItem.itemType, 15, boxY + 3, 22, alpha) end

    local btnX = shopButtonX(w)
    local btnH = math.min(h - 12, FONT_HGT_BODY + 10)
    local btnY = y + math.floor((h - btnH) / 2)

    local priceText = tostring(price)
    local priceX = btnX - 16 - getTextManager():MeasureStringX(FONT_BODY, priceText)
    local priceColor = C_GOLD
    if locked then priceColor = C_MUTED elseif not affordable then priceColor = C_RED end
    target:drawText(priceText, priceX, y + math.floor((h - FONT_HGT_BODY) / 2), priceColor.r, priceColor.g, priceColor.b, 1, FONT_BODY)
    local capIcon = getIconTexture("cap_16")
    if capIcon then target:drawTexture(capIcon, priceX - 20, y + math.floor((h - 16) / 2), alpha) end

    local textX = 48
    local textW = priceX - 28 - textX
    local displayType = shopItem.itemType and (shopItem.itemType:match("%.(.+)") or shopItem.itemType) or "?"
    local shade = locked and 0.58 or 1
    target:drawText(ellipsizeText(shopItem.nome or displayType, FONT_BODY, textW), textX, y + 5, shade, shade, shade, 1, FONT_BODY)
    target:drawText(ellipsizeText(displayType .. " x" .. tostring(shopItem.count or 1), FONT_BODY, textW), textX, y + 5 + FONT_HGT_BODY + 2, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)

    if locked then
        S.fakeButton(target, btnX, btnY, MISSION_BUTTON_W, btnH, "neutral", false)
        drawButtonTextCentered(target, txt("UI_TsT_Button_Locked", "BLOQUEADO"), btnX, btnY, MISSION_BUTTON_W, btnH, FONT_BUTTON, C_DIM.r, C_DIM.g, C_DIM.b, 1)
    else
        S.fakeButton(target, btnX, btnY, MISSION_BUTTON_W, btnH, "primary", true)
        drawButtonTextCentered(target, txt("UI_TsT_Button_Buy", "COMPRAR"), btnX, btnY, MISSION_BUTTON_W, btnH, FONT_BUTTON, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1)
    end
end

-- One shared catalog, so the expand/collapse state is keyed by tier alone.
local function isShopTierExpanded(tier, unlocked)
    local key = tostring(tier or 1)
    if shopTierExpanded[key] == nil then return unlocked == true end
    return shopTierExpanded[key] == true
end

-- Group header of a shop tier: click to open or close it.
local function drawShopTierHeader(target, tierRow, y, w, h)
    local unlocked = tierRow.unlocked == true
    local textY = y + math.floor((h - FONT_HGT_BODY) / 2)
    S.band(target, 0, y, w, h)
    local title = (tierRow.expanded and "[-] " or "[+] ") .. "Tier " .. tostring(tierRow.tier) .. " - " .. tostring(tierRow.tierName or "?")
    target:drawText(ellipsizeText(title, FONT_BODY, w - 260), 10, textY, C_TITLE.r, C_TITLE.g, C_TITLE.b, 1, FONT_BODY)

    local status = tostring(tierRow.itemCount or 0) .. " " .. txt("UI_TsT_Label_ItemsWord", "itens") .. " | "
    local statusColor = C_GREEN
    if unlocked then
        status = status .. txt("UI_TsT_Label_TierUnlocked", "Liberado")
    else
        status = status .. txt("UI_TsT_Label_RequiresFame", "Requer fama") .. " " .. tostring(tierRow.fameMin or 0)
        statusColor = C_ORANGE
    end
    target:drawTextRight(status, w - 20, textY, statusColor.r, statusColor.g, statusColor.b, 1, FONT_BODY)
end

-- ------------------------------------------------------------
-- Ranking
-- ------------------------------------------------------------

local MEDAL_COLORS = {
    { r = 0.95, g = 0.80, b = 0.20 },
    { r = 0.78, g = 0.78, b = 0.82 },
    { r = 0.80, g = 0.50, b = 0.20 },
}

-- One ranking line: position (a medal color for the top three), name and
-- fame. isSelf highlights the local player's own line.
local function drawRankingRow(target, entry, y, w, h, isSelf)
    if isSelf then
        S.selectedRow(target, 0, y + 1, w, h - 2)
    else
        S.divider(target, 0, y + h - 1, w)
    end

    local position = tonumber(entry.pos) or 0
    local medal = MEDAL_COLORS[position]
    local boxW, boxH = 40, h - 10
    local textY = y + math.floor((h - FONT_HGT_BODY) / 2)
    if medal then
        target:drawRect(12, y + 5, boxW, boxH, 0.90, medal.r, medal.g, medal.b)
        target:drawTextCentre("#" .. tostring(position), 12 + boxW / 2, textY, C_DIM.r, C_DIM.g, C_DIM.b, 1, FONT_BODY)
    else
        S.quiet(target, 12, y + 5, boxW, boxH)
        target:drawTextCentre("#" .. tostring(position), 12 + boxW / 2, textY, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
    end

    local fameText = tostring(entry.fame or 0) .. " " .. txt("UI_TsT_Label_FameWord", "fama")
    local fameW = getTextManager():MeasureStringX(FONT_BODY, fameText)
    target:drawTextRight(fameText, w - 20, textY, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_BODY)
    local starIcon = getIconTexture("star_16")
    if starIcon then target:drawTexture(starIcon, w - 20 - fameW - 22, y + math.floor((h - 16) / 2), 0.90) end

    target:drawText(ellipsizeText(tostring(entry.username or "?"), FONT_BODY, w - 64 - fameW - 60), 64, textY, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
end

-- ------------------------------------------------------------
-- Status
-- ------------------------------------------------------------

-- Every specialization progresses in parallel, so they are all listed: icon,
-- name, tier, a bar towards the next tier and how many missions are done.
local function addStatusSpecRows(cp, pos, y)
    local focusPath = TsT.getFocusPath(pos)
    local levelCount = #(TsT.FameLevels or {})
    local totalByPath = {}
    for _, mission in ipairs(TsT.Missions or {}) do
        if mission.pathId ~= "survivor" then
            totalByPath[mission.pathId] = (totalByPath[mission.pathId] or 0) + 1
        end
    end

    local rows = {}
    for _, pathId in ipairs(TsT.AdvancedPathIds) do
        local path = TsT.getPathById(pathId)
        local pathData = TsT.getAdvancedData(pos, pathId)
        local tier, tierName = TsT.getTierForPath(pos, pathId)
        local fame = tonumber(pathData and pathData.fame) or 0
        local completed = 0
        for _, done in pairs(pathData and pathData.completedMissions or {}) do
            if done then completed = completed + 1 end
        end

        local curMin = tonumber(TsT.getFameMinParaTier(tier)) or 0
        local progress = 1
        local fameText = txt("UI_TsT_Label_FameWord", "fama") .. " " .. fame
        if tier < levelCount then
            local nextMin = tonumber(TsT.getFameMinParaTier(tier + 1)) or 0
            if nextMin > curMin then
                progress = math.max(0, math.min(1, (fame - curMin) / (nextMin - curMin)))
                fameText = fameText .. " / " .. nextMin
            end
        end

        local name = pathDisplayName(pathId)
        if pathId == focusPath then name = name .. " " .. txt("UI_TsT_Label_FocusTag", "[foco]") end
        table.insert(rows, {
            name = name,
            color = path and path.cor or C_BORDER,
            icon = PATH_ICONS[pathId],
            tierText = "Tier " .. tostring(tier) .. " - " .. tostring(tierName),
            progress = progress,
            detailText = fameText .. " | " .. txt("UI_TsT_Label_MissionsWord", "Missoes") .. " " .. completed .. "/" .. (totalByPath[pathId] or 0),
        })
    end

    local panel = ISPanel:new(0, y, cp:getWidth(), #rows * STATUS_ROW_H)
    panel.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    panel.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    panel.rows = rows
    panel.render = function(self)
        local w, h = self:getWidth(), self:getHeight()
        local tm = getTextManager()
        renderPanelFrame(self, 0, 0, w, h, 0.10)
        for i, row in ipairs(self.rows) do
            local ry = (i - 1) * STATUS_ROW_H
            local c = row.color
            local line1 = ry + 6
            local line2 = line1 + FONT_HGT_BODY + 4
            if i > 1 then S.divider(self, 4, ry, w - 4) end
            self:drawRect(0, ry, 4, STATUS_ROW_H, 1, c.r, c.g, c.b)
            local icon = getIconTexture(row.icon)
            if icon then self:drawTexture(icon, 14, line1 + math.floor((FONT_HGT_BODY - 20) / 2), 1) end
            self:drawText(row.name, 42, line1, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
            self:drawTextRight(row.tierText, w - 16, line1, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_BODY)
            local detailW = tm:MeasureStringX(FONT_BODY, row.detailText)
            self:drawTextRight(row.detailText, w - 16, line2, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
            drawBar(self, 42, line2 + math.floor((FONT_HGT_BODY - 8) / 2), math.max(40, w - 42 - 16 - detailW - 16), 8, row.progress, c)
        end
    end
    panel:initialise()
    cp:addChild(panel)
    return y + #rows * STATUS_ROW_H + SECTION_GAP
end

-- Recent history: what it was (mission, daily, event), its title and what it
-- paid. At most maxRows lines, newest first as the server sends them.
local function addHistoryPanel(cp, history, y, maxRows)
    local rowH = FONT_HGT_BODY + 8
    local rows = {}
    for i = 1, math.min(#history, maxRows) do
        local entry = history[i]
        -- Same colors as elsewhere on the board: blue for dailies, gold for
        -- events, green for a finished regular mission.
        local color = C_GREEN
        if entry.kind == "daily" then color = C_ACCENT elseif entry.kind == "event" then color = C_GOLD end
        table.insert(rows, {
            kind = historyKindLabel(entry.kind),
            color = color,
            title = tostring(entry.title or "?"),
            reward = (entry.rewardText and entry.rewardText ~= "") and tostring(entry.rewardText) or nil,
        })
    end

    local panel = ISPanel:new(0, y, cp:getWidth(), #rows * rowH)
    panel.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    panel.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    panel.rows = rows
    panel.render = function(self)
        local w = self:getWidth()
        local tm = getTextManager()
        for i, row in ipairs(self.rows) do
            local ry = (i - 1) * rowH
            local textY = ry + 4
            local c = row.color
            local tagW = tm:MeasureStringX(FONT_BODY, row.kind) + 12
            S.tag(self, 0, ry + 2, tagW, rowH - 4, c)
            self:drawText(row.kind, 6, textY, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
            local rewardW = 0
            if row.reward then
                rewardW = tm:MeasureStringX(FONT_BODY, row.reward) + 12
                self:drawTextRight(row.reward, w, textY, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_BODY)
            end
            self:drawText(ellipsizeText(row.title, FONT_BODY, w - tagW - 10 - rewardW), tagW + 10, textY, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
        end
    end
    panel:initialise()
    cp:addChild(panel)
    return y + #rows * rowH
end

-- ------------------------------------------------------------
-- Evento
-- ------------------------------------------------------------

-- A reward waiting to be claimed from one of the two self-contained global
-- events (Desafio Global / Pesca Global): what it is, how long it stays
-- claimable and the claim button. opts = { title, module, closedText,
-- windowText }. Returns the y below the card, or y unchanged when there is
-- nothing to claim.
local function addPendingRewardCard(cp, owner, y, cache, opts)
    if not cache or not cache.hasPendingReward then return y end

    local card = beginCard(cp, y, C_GREEN)
    local x, w = 16, cp:getWidth() - 32
    local cy = y + 10
    cp:addChild(ISLabel:new(x, cy, 20, opts.title .. ": " .. tostring(cache.pendingRewardTitle or "premiacao"), C_TITLE.r, C_TITLE.g, C_TITLE.b, 1, FONT_SECTION, true))
    cy = cy + FONT_HGT_TITLE + 6
    for _, item in ipairs(cache.pendingRewardItems or {}) do
        cy = addIconTextRow(cp, item.type, TsT.getItemDisplayName(item.type) .. " x" .. tostring(item.count or 1), x, cy, w, C_GOLD, FONT_BODY)
    end

    -- Claim deadline. The seconds come from the server on the per-player Sync
    -- this page requests every time it is opened, so the number is fresh on
    -- open and simply static while the panel sits there - no client-side
    -- clock that could drift past a window the server still considers open.
    local left = tonumber(cache.pendingRewardTimeLeft)
    if left then
        local color = left < 6 * 3600 and C_ORANGE or C_GREEN
        cp:addChild(ISLabel:new(x, cy + 2, 18, "Prazo para resgatar: " .. formatClaimTimeLeft(left) .. " " .. opts.closedText,
            color.r, color.g, color.b, 1, FONT_BODY, true))
    else
        cp:addChild(ISLabel:new(x, cy + 2, 18, "Disponivel ate " .. tostring(cache.claimWindowHours or 48) .. "h " .. opts.windowText,
            0.72, 0.72, 0.72, 1, FONT_BODY, true))
    end
    cy = cy + FONT_HGT_BODY + 8

    local claim = S.button(x, cy, 230, 32, "RESGATAR PREMIACAO", owner, function()
        local p = getPlayer()
        if not p then return end
        if isClient() then sendClientCommand(p, opts.module, "ClaimReward", {}) end
    end)
    S.setKind(claim, "primary")
    claim:initialise()
    cp:addChild(claim)
    cy = cy + 32

    return finishCard(card, cy + 12)
end

-- The Missoes page, laid out like a quest journal: the tier track of the
-- specialization being browsed on top, the mission list on the left (grouped
-- into held / available / locked / done) and the detail pane of the selected
-- mission on the right. Accepting, delivering, completing and abandoning all
-- happen in the detail pane.
function TsT_MissionBoard:renderMissions(cp, pos)
    local player = getPlayer()
    if not player then return end
    local y = 0
    local selectedPath = nil

    if pos.stage == "advanced" then
        selectedPath = getSelectedPath(pos, "missions")
        y = addTierTrack(cp, pos, selectedPath, y)
    else
        y = addSurvivorGuidePanel(cp, y, txt("UI_TsT_Camila_Briefing", "Camila: complete as missoes de sobrevivente para firmar sua base e liberar todas as especializacoes."))
    end

    local built = buildMissionRows(pos, selectedPath)
    local pathKey = tostring(selectedPath or "survivor")

    -- A mission was just accepted: show it, and bring the list back to the top
    -- where the held missions are.
    if pendingSelectActive then
        local wantedKey = type(pendingSelectActive) == "string" and ("main:" .. pendingSelectActive) or nil
        pendingSelectActive = false
        local picked, firstHeld = nil, nil
        for _, entry in ipairs(built.selectable) do
            if entry.kind == "main" then
                firstHeld = firstHeld or entry
                if wantedKey and entry.key == wantedKey then picked = entry end
            end
        end
        if not picked and built.dailyEntry and built.dailyEntry.mission.id ~= lastSeenDailyId then
            picked = built.dailyEntry
        end
        picked = picked or firstHeld or built.dailyEntry
        if picked then
            selectedEntryKey[pathKey] = picked.key
            missionListScrollY = 0
        end
    end
    lastSeenDailyId = built.dailyEntry and built.dailyEntry.mission.id or nil

    -- Keep the player's pick while it is still listed; otherwise fall back to
    -- the first entry (a held mission if there is one).
    local selected = nil
    for _, entry in ipairs(built.selectable) do
        if entry.key == selectedEntryKey[pathKey] then selected = entry end
    end
    if not selected then selected = built.selectable[1] end
    selectedEntryKey[pathKey] = selected and selected.key or nil

    local listH = cp:getHeight() - y
    local scroll = ISScrollingListBox:new(0, y, LIST_W, listH)
    scroll:initialise()
    scroll.itemheight = LIST_ROW_H
    scroll.drawBorder = true
    scroll.borderColor = C_BORDER
    scroll.backgroundColor = { r = 0, g = 0, b = 0, a = 0.35 }
    scroll.altBgColor = nil
    scroll.selectedKey = selected and selected.key or nil
    scroll.doDrawItem = function(this, rowY, item, alt)
        local row = item.item
        if isRowHidden(this, rowY, item.height) then return rowY + item.height end
        local w = this:getWidth()
        if row.isHeader then
            local textY = rowY + math.floor((LIST_GROUP_H - fontHeight(FONT_BODY, row.text)) / 2)
            S.band(this, 0, rowY, w, LIST_GROUP_H)
            this:drawText(row.text, 10, textY, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
            if row.rightText then
                this:drawTextRight(row.rightText, w - 20, textY, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
            end
            return rowY + LIST_GROUP_H
        end
        if row.isInfo then
            local textY = rowY + math.floor((LIST_INFO_H - fontHeight(FONT_BODY, row.text)) / 2)
            this:drawText(ellipsizeText(row.text, FONT_BODY, w - 36), 12, textY, C_DIM.r, C_DIM.g, C_DIM.b, 1, FONT_BODY)
            return rowY + LIST_INFO_H
        end
        drawEntryRow(this, row, rowY, w, row.key == this.selectedKey)
        return rowY + LIST_ROW_H
    end
    scroll.onMouseDown = function(this, x, mouseY)
        local index = this:rowAt(x, mouseY)
        if index == -1 then return end
        local item = this.items[index]
        if not item then return end
        local row = item.item
        if row.isInfo then return end
        if row.isHeader then
            if row.toggle ~= "done" then return end
            completedExpanded = not completedExpanded
        else
            selectedEntryKey[pathKey] = row.key
            getSoundManager():playUISound("UISelectListItem")
        end
        if TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
    end
    cp:addChild(scroll)

    local totalH = 0
    for _, row in ipairs(built.rows) do
        local rowH = LIST_ROW_H
        if row.isHeader then rowH = LIST_GROUP_H elseif row.isInfo then rowH = LIST_INFO_H end
        local item = scroll:addItem(row.title or row.text or "", row)
        item.height = rowH
        totalH = totalH + rowH
    end

    -- Put the list back where the player left it (every rebuild recreates it),
    -- unless they switched specialization - then it starts from the top.
    if missionListScrollKey == pathKey then
        local maxScroll = math.max(0, totalH - listH)
        scroll:setYScroll(math.max(-maxScroll, math.min(0, missionListScrollY)))
    else
        missionListScrollKey = pathKey
        missionListScrollY = 0
    end
    self.missionList = scroll

    local detailX = LIST_W + SECTION_GAP
    addDetailPane(cp, self, player, pos, selected, detailX, y, cp:getWidth() - detailX, listH, selectedPath)
end

function TsT_MissionBoard:renderShop(cp, pos)
    if pos.stage ~= "advanced" then return end
    local player = getPlayer()
    -- One shared catalog, one global wallet, and a tier gate driven by the
    -- player's best specialization - so there is nothing to select here.
    local money = TsT.getMoney(pos)
    local currentTier, currentTierName = TsT.getBestTier(pos)
    -- Opened by a shopkeeper NPC: the server only sells while the player
    -- stays near one, so the strip says so instead of the usual tier note.
    local shopNote = txt("UI_TsT_Label_ShopTierHint", "Segue o seu melhor tier entre as especializacoes.")
    if shopNpcSession then
        shopNote = txt("UI_TsT_ShopNpc_StayNear", "Atendido pelo lojista: fique por perto para comprar.")
    end
    local topY = addInfoStrip(cp, 0,
        txt("UI_TsT_Label_ShopTier", "Tier da loja: ") .. tostring(currentTier) .. " - " .. tostring(currentTierName),
        shopNote, C_GOLD)

    local items = TsT.getItensLoja(pos, true) -- includeLocked: tiers ficam dentro da mesma loja.
    local grouped = {}
    for _, item in ipairs(items) do
        local tier = item.tierMin or 1
        grouped[tier] = grouped[tier] or {}
        table.insert(grouped[tier], item)
    end

    local rows = {}
    for tier = 1, #(TsT.FameLevels or {}) do
        local group = grouped[tier] or {}
        if #group > 0 then
            local unlocked = tier <= currentTier
            local expanded = isShopTierExpanded(tier, unlocked)
            table.insert(rows, {
                kind = "tier",
                tier = tier,
                tierName = TsT.getNomeNivel(tier),
                fameMin = TsT.getFameMinParaTier(tier),
                itemCount = #group,
                unlocked = unlocked,
                expanded = expanded,
            })
            if expanded then
                for _, shopItem in ipairs(group) do
                    table.insert(rows, { kind = "item", shopItem = shopItem })
                end
            end
        end
    end

    local listH = cp:getHeight() - topY
    local scroll = ISScrollingListBox:new(0, topY, cp:getWidth(), listH)
    scroll:initialise()
    scroll.itemheight = SHOP_ROW_H
    scroll.drawBorder = true
    scroll.borderColor = C_BORDER
    scroll.backgroundColor = { r = 0, g = 0, b = 0, a = 0.35 }
    scroll.altBgColor = nil
    scroll.doDrawItem = function(this, y, item, alt)
        local row = item.item
        if isRowHidden(this, y, item.height) then return y + item.height end
        local w = this:getWidth()
        if row.kind == "tier" then
            drawShopTierHeader(this, row, y, w, SHOP_TIER_HEADER_H)
            return y + SHOP_TIER_HEADER_H
        end
        drawShopRow(this, row.shopItem, y, w, SHOP_ROW_H, money)
        return y + SHOP_ROW_H
    end
    scroll.onMouseDown = function(this, x, y)
        local row = this:rowAt(x, y)
        if row == -1 then return end
        local item = this.items[row]
        if not item then return end
        local payload = item.item
        if payload.kind == "tier" then
            shopTierExpanded[tostring(payload.tier)] = not payload.expanded
            if TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
            return
        end

        local btnX = shopButtonX(this:getWidth())
        if x < btnX or x > btnX + MISSION_BUTTON_W then return end
        local shopItem = payload.shopItem
        if shopItem.locked then
            halo(player, "Tier insuficiente para este item.", 255, 150, 50)
            return
        end
        if isClient() then sendClientCommand(player, "TsT", "buyItem", { shopItemId = shopItem.id })
        else TsT.MissionManager.comprarItem(player, shopItem.id) end
    end
    cp:addChild(scroll)

    local totalH = 0
    for _, row in ipairs(rows) do
        local rowH = row.kind == "tier" and SHOP_TIER_HEADER_H or SHOP_ROW_H
        local item
        if row.kind == "tier" then
            item = scroll:addItem("Tier " .. tostring(row.tier), row)
        else
            item = scroll:addItem(row.shopItem.nome, row)
        end
        item.height = rowH
        totalH = totalH + rowH
    end

    -- Buying or opening a tier rebuilds the page; keep the list where it was.
    local maxScroll = math.max(0, totalH - listH)
    scroll:setYScroll(math.max(-maxScroll, math.min(0, shopListScrollY)))
    self.shopList = scroll
end

function TsT_MissionBoard:renderStatus(cp, pos)
    local y = 0
    local history = pos.recentHistory or {}
    if pos.stage == "survivor" then
        local survivorPath = TsT.getPathById("survivor") or {}
        local done = TsT.getSurvivorCompletedCount(pos)
        y = addInfoStrip(cp, y, txt("UI_TsT_Label_SurvivorRoute", "Trajeto: Sobrevivente"),
            txt("UI_TsT_Label_CompletedMissions", "Missoes concluidas: ") .. done .. "/10", survivorPath.cor or C_GREEN)

        local bar = ISPanel:new(0, y, cp:getWidth(), 12)
        bar.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
        bar.borderColor = { r = 0, g = 0, b = 0, a = 0 }
        bar.progress = done / 10
        bar.barColor = survivorPath.cor or C_GREEN
        bar.render = function(self)
            drawBar(self, 0, 0, self:getWidth(), self:getHeight(), self.progress, self.barColor)
        end
        bar:initialise()
        cp:addChild(bar)
        y = y + 12 + SECTION_GAP + 4

        y = addWrappedLabel(cp, txt("UI_TsT_Label_SurvivorNoEconomy", "Nesta etapa nao existem loja, tampinhas, fama, ranking ou evento. O foco e se estabelecer."), 4, y, cp:getWidth() - 8, 0.72, 0.72, 0.72, FONT_BODY)
        y = addWrappedLabel(cp, txt("UI_TsT_Label_SurvivorUnlockAll", "Ao concluir as 10 missoes voce libera TODAS as especializacoes de uma vez."), 4, y + 6, cp:getWidth() - 8, 0.72, 0.72, 0.72, FONT_BODY)
        y = y + 12
    else
        y = addInfoStrip(cp, y,
            txt("UI_TsT_Label_AllSpecializations", "Especializacoes") .. " | " .. txt("UI_TsT_Label_TotalFame", "Fama total: ") .. TsT.getTotalFame(pos),
            txt("UI_TsT_Label_FocusIs", "Foco: ") .. pathDisplayName(TsT.getFocusPath(pos)), C_GOLD)
        y = addStatusSpecRows(cp, pos, y)

        -- Focus is purely cosmetic now (it is listed first in the sidebar and
        -- pre-selected), so it is always offered and never resets anything.
        local btn = S.button(0, y, 240, 32, txt("UI_TsT_Button_SetFocus", "DEFINIR FOCO"), self, function()
            if TsT_PathSelect then TsT_PathSelect:openPanel(true) end
        end)
        S.setKind(btn, "warn")
        btn.tooltip = txt("UI_TsT_Tooltip_SetFocus",
            "O foco so decide qual especializacao aparece primeiro na barra lateral e ja vem selecionada ao abrir o quadro.\n" ..
            "Nao reseta fama, tampinhas ou missoes concluidas, e todas as especializacoes ja estao liberadas - trocar o foco e so um atalho de navegacao.")
        btn:initialise()
        cp:addChild(btn)
        y = y + 32 + 16
    end

    if #history > 0 then
        cp:addChild(ISLabel:new(4, y, 18, txt("UI_TsT_Label_RecentHistory", "Historico recente"), C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY, true))
        y = y + FONT_HGT_BODY + 6
        local fits = math.floor((cp:getHeight() - y) / (FONT_HGT_BODY + 8))
        addHistoryPanel(cp, history, y, math.max(1, math.min(8, fits)))
    end
end

function TsT_MissionBoard:renderRanking(cp, pos)
    if pos.stage ~= "advanced" then return end

    -- "geral" ranks by total fame across every specialization; the other
    -- options rank a single specialization's fame pool.
    local scope = getSelectedScope(pos, "ranking", true)
    local topY = addPathSelector(cp, self, pos, 0, "ranking", scope, buildPathOptions(pos, true), function()
        rankingCache = nil
        rankingPage = 1
        TsT_MissionBoard.requestRanking(getPlayer(), pos)
    end)

    local cacheScope = rankingCache and (rankingCache.scope == "geral" and "geral" or rankingCache.pathId) or nil
    if not rankingCache or cacheScope ~= scope then
        cp:addChild(ISLabel:new(16, topY + 20, 18, "Carregando ranking...", C_DIM.r, C_DIM.g, C_DIM.b, 1, FONT_BODY, true))
        return
    end

    local ranking = rankingCache.ranking or {}
    local total = #ranking
    local totalPages = math.max(1, math.ceil(total / RANKING_PAGE_SIZE))
    if rankingPage < 1 then rankingPage = 1 end
    if rankingPage > totalPages then rankingPage = totalPages end

    local header = scope == "geral"
        and txt("UI_TsT_Label_GeneralRanking", "Ranking geral | fama total acumulada")
        or (txt("UI_TsT_Label_PathRanking", "Ranking") .. " | " .. pathDisplayName(scope))
    local stripColor = C_GOLD
    if scope ~= "geral" then
        local path = TsT.getPathById(scope)
        stripColor = path and path.cor or C_GOLD
    end
    local scrollY = addInfoStrip(cp, topY, header, tostring(total) .. " " .. txt("UI_TsT_Label_PlayersWord", "jogadores"), stripColor)

    local selfName = nil
    local localPlayer = getPlayer()
    if localPlayer then selfName = localPlayer:getUsername() end

    local pagerH = totalPages > 1 and 42 or 0
    local scroll = ISScrollingListBox:new(0, scrollY, cp:getWidth(), cp:getHeight() - scrollY - pagerH)
    scroll:initialise()
    scroll.itemheight = RANKING_ROW_H
    scroll.drawBorder = true
    scroll.borderColor = C_BORDER
    scroll.backgroundColor = { r = 0, g = 0, b = 0, a = 0.35 }
    scroll.altBgColor = nil
    scroll.doDrawItem = function(this, y, item, alt)
        local d = item.item
        if isRowHidden(this, y, RANKING_ROW_H) then return y + RANKING_ROW_H end
        drawRankingRow(this, d, y, this:getWidth(), RANKING_ROW_H, selfName ~= nil and d.username == selfName)
        return y + RANKING_ROW_H
    end
    cp:addChild(scroll)

    local startIndex = ((rankingPage - 1) * RANKING_PAGE_SIZE) + 1
    local endIndex = math.min(total, startIndex + RANKING_PAGE_SIZE - 1)
    for i = startIndex, endIndex do
        local entry = ranking[i]
        scroll:addItem(entry.username, { pos = i, username = entry.username, fame = entry.fame or 0 })
    end

    if totalPages > 1 then
        local pagerY = cp:getHeight() - 34
        local prevBtn = S.button(0, pagerY, 112, 30, txt("UI_TsT_Button_PreviousPage", "ANTERIOR"), self, function()
            if rankingPage <= 1 then return end
            rankingPage = math.max(1, rankingPage - 1)
            if TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
        end)
        prevBtn.enable = rankingPage > 1
        prevBtn:initialise()
        cp:addChild(prevBtn)

        local pageText = "Pagina " .. tostring(rankingPage) .. "/" .. tostring(totalPages)
        cp:addChild(ISLabel:new(126, pagerY + 6, 18, pageText, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY, true))

        local nextBtn = S.button(cp:getWidth() - 112, pagerY, 112, 30, txt("UI_TsT_Button_NextPage", "PROXIMA"), self, function()
            if rankingPage >= totalPages then return end
            rankingPage = math.min(totalPages, rankingPage + 1)
            if TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
        end)
        nextBtn.enable = rankingPage < totalPages
        nextBtn:initialise()
        cp:addChild(nextBtn)
    end
end

-- Renders the community event pool (TsT_EventManager.lua) as one card: title,
-- description, the progress of the running cycle, the reward, this player's
-- contribution and claim, the contributors and the deposit / admin-reset
-- buttons. Split out of renderEvent so that function can gate this
-- advanced-only system without also gating the Desafio Global / Pesca Global
-- cards below it (open to every stage). Returns the y just below the card.
function TsT_MissionBoard:renderCommunityEvent(cp, y)
    local cache = eventCache
    if not cache or not cache.eventDef then
        cp:addChild(ISLabel:new(16, y + 4, 18, "Carregando evento...", C_DIM.r, C_DIM.g, C_DIM.b, 1, FONT_BODY, true))
        return y + FONT_HGT_BODY + 12
    end
    local eventDef = cache.eventDef or {}
    local progress = cache.progress or { kills = 0, items = {} }
    local rewards = eventDef.rewards or {}
    local contributors = cache.contributors or {}
    local goal = eventDef.goal or {}

    local card = beginCard(cp, y, C_GOLD)
    local x, w = 16, cp:getWidth() - 32
    local cy = y + 10

    cp:addChild(ISLabel:new(x, cy, 22, ellipsizeText(eventDef.title or txt("UI_TsT_Label_DefaultEventTitle", "Evento Global"), FONT_PANEL_TITLE, w - 110), C_TITLE.r, C_TITLE.g, C_TITLE.b, 1, FONT_PANEL_TITLE, true))
    if cache.poolSize and cache.poolIndex then
        local poolText = "Evento " .. tostring(cache.poolIndex) .. "/" .. tostring(cache.poolSize)
        cp:addChild(ISLabel:new(x + w - getTextManager():MeasureStringX(FONT_BODY, poolText), cy + 4, 18, poolText, C_DIM.r, C_DIM.g, C_DIM.b, 1, FONT_BODY, true))
    end
    cy = cy + FONT_HGT_TITLE + 6
    cy = addWrappedLabel(cp, eventDef.description or "", x, cy, w, 0.72, 0.72, 0.72, FONT_BODY) + 6

    -- Progress of the cycle that is running (a finished one has none to show).
    if not cache.completed then
        cp:addChild(ISLabel:new(x, cy, 18, "Progresso do evento", C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY, true))
        cy = cy + FONT_HGT_BODY + 4
        if goal.kills then
            cy = addProgressRow(cp, x, cy, w, "Kills do grupo", progress.kills or 0, goal.kills, nil)
        end
        for _, req in ipairs(goal.items or {}) do
            cy = addProgressRow(cp, x, cy, w, TsT.getItemDisplayName(req.name), (progress.items and progress.items[req.name]) or 0, req.count, req.name)
        end
    end

    cp:addChild(ISLabel:new(x, cy, 18, "Recompensa", C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY, true))
    cy = cy + FONT_HGT_BODY + 4
    cp:addChild(ISLabel:new(x, cy, 18, eventRewardSummary(rewards), C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_BODY, true))
    cy = cy + FONT_HGT_BODY + 4
    for _, item in ipairs(rewards.bonusItems or {}) do
        cy = addIconTextRow(cp, item.type, rewardItemSummary(item), x, cy, w, C_GOLD, FONT_BODY)
    end
    cy = cy + 6

    local contributionColor = cache.hasContributed and C_GREEN or C_ORANGE
    cp:addChild(ISLabel:new(x, cy, 18, cache.hasContributed and "Voce ja contribuiu neste ciclo." or "Voce ainda nao contribuiu neste ciclo.",
        contributionColor.r, contributionColor.g, contributionColor.b, 1, FONT_BODY, true))
    cy = cy + FONT_HGT_BODY + 6

    if cache.hasPendingReward then
        local claim = S.button(x, cy, 230, 32, "RESGATAR RECOMPENSA", self, function()
            local p = getPlayer()
            if not p then return end
            if isClient() then sendClientCommand(p, "TsT", "claimEventReward", {})
            else TsT.EventManager.claimEventReward(p) end
        end)
        S.setKind(claim, "primary")
        claim:initialise()
        cp:addChild(claim)
        cy = cy + 32 + 8
    end

    cp:addChild(ISLabel:new(x, cy, 18, "Contribuidores: " .. tostring(cache.contributorCount or #contributors), C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY, true))
    cy = cy + FONT_HGT_BODY + 2
    cy = addWrappedLabel(cp, eventContributorsSummary(contributors), x, cy, w, 0.66, 0.66, 0.66, FONT_BODY) + 6

    if cache.completed then
        cp:addChild(ISLabel:new(x, cy, 20, txt("UI_TsT_Label_EventCompletedSoon", "Evento concluido. Proximo ciclo em breve."), C_GREEN.r, C_GREEN.g, C_GREEN.b, 1, FONT_BODY, true))
        cy = cy + FONT_HGT_BODY + 4
        if (cache.cooldownRestante or 0) > 0 then
            cp:addChild(ISLabel:new(x, cy, 18, "Reabre em: " .. formatCooldownTime(cache.cooldownRestante), C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY, true))
            cy = cy + FONT_HGT_BODY + 4
        end
        return finishCard(card, cy + 8)
    end

    local player = getPlayer()
    local hasButtons = false
    if goal.items and #goal.items > 0 then
        local btn = S.button(x, cy, 230, 32, txt("UI_TsT_Button_DepositItems", "DEPOSITAR ITENS"), self, function()
            local p = getPlayer()
            if not p then return end
            local inv = p:getInventory()
            local deps = {}
            for _, req in ipairs(goal.items or {}) do
                local count = TsT.getItemCount(inv, req.name)
                if count > 0 then table.insert(deps, { name = req.name, count = count }) end
            end
            if #deps == 0 then halo(p, txt("UI_TsT_Validation_NoEventItemsInInventory", "Voce nao tem itens do evento."), 255, 150, 50); return end
            if isClient() then sendClientCommand(p, "TsT", "depositEventItems", { depositos = deps })
            else TsT.EventManager.depositarItens(p, deps) end
        end)
        S.setKind(btn, "info")
        btn:initialise()
        cp:addChild(btn)
        hasButtons = true
    end

    local access = player and player:getAccessLevel() or ""
    if access == "admin" or access == "moderator" then
        local reset = S.button(x + w - 150, cy, 150, 32, "RESETAR EVENTO", self, function()
            if isClient() then sendClientCommand(player, "TsT", "resetEvent", {})
            else TsT.EventManager.resetarEvento(false) end
        end)
        S.setKind(reset, "danger")
        reset:initialise()
        cp:addChild(reset)
        hasButtons = true
    end
    if hasButtons then cy = cy + 32 + 4 end

    return finishCard(card, cy + 8)
end

-- "Desafio Global" (TsT_WeekendEvent.lua) pending-reward claim, if any. A
-- fully separate manual-claim system (own admin tab, own ModData store)
-- surfaced here because this is where players already look to redeem event
-- prizes. Unlike the community event above, this challenge is open to every
-- stage - not just "advanced" - so renderEvent calls this regardless of
-- pos.stage, and it stays visible even after the Desafio Global itself was
-- stopped/reset, since the reward is queued per-contributor rather than tied
-- to a live cycle. Returns the y just below what it drew (or the same y,
-- unchanged, if there is nothing to claim).
function TsT_MissionBoard:renderWeekendReward(cp, y)
    return addPendingRewardCard(cp, self, y, weekendCache, {
        title = "Desafio Global",
        module = "TsT_Weekend",
        closedText = "(evento encerrado)",
        windowText = "depois que o evento for encerrado.",
    })
end

-- "Pesca Global" (TsT_FishingEvent.lua) pending-reward claim, if any. Same
-- card as renderWeekendReward above, over module "TsT_Fishing" - see that
-- method for the full reasoning (open to every stage, survives the cycle
-- being stopped/reset, own claim window).
function TsT_MissionBoard:renderFishingReward(cp, y)
    return addPendingRewardCard(cp, self, y, fishingCache, {
        title = "Pesca Global",
        module = "TsT_Fishing",
        closedText = "(torneio encerrado)",
        windowText = "depois que o torneio for encerrado.",
    })
end

-- "Entrega Global" (TsT_DeliveryEvent.lua) pending-reward claim, if any.
function TsT_MissionBoard:renderDeliveryReward(cp, y)
    return addPendingRewardCard(cp, self, y, deliveryCache, {
        title = "Entrega Global",
        module = "TsT_Delivery",
        closedText = "(evento encerrado)",
        windowText = "depois que o evento for encerrado.",
    })
end

-- "Cacada Global" (TsT_NpcHuntEvent.lua) pending-reward claim, if any.
function TsT_MissionBoard:renderNpcHuntReward(cp, y)
    return addPendingRewardCard(cp, self, y, npcHuntCache, {
        title = "Cacada Global",
        module = "TsT_NpcHunt",
        closedText = "(cacada encerrada)",
        windowText = "depois que a cacada for encerrada.",
    })
end

-- The Evento page stacks up to five cards (community event, Desafio Global
-- reward, Pesca Global reward), which together can be taller than the page.
-- So the cards live in a scrolling viewport, set up the same way as the
-- admin panel's (TsT_UI_AdminPanel.lua): scroll children, a wheel handler and
-- an explicit stencil, since ISPanel does none of the three by itself.
function TsT_MissionBoard:renderEvent(cp, pos)
    local viewport = ISPanel:new(0, 0, cp:getWidth(), cp:getHeight())
    viewport.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    viewport.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    viewport:initialise()
    -- addChild is what instantiates the javaObject; the scroll calls below
    -- silently do nothing before it.
    cp:addChild(viewport)
    viewport:setScrollChildren(true)
    viewport:addScrollBars()
    viewport.onMouseWheel = function(this, del)
        local maxScroll = math.max(0, this:getScrollHeight() - this:getHeight())
        this:setYScroll(math.max(-maxScroll, math.min(0, this:getYScroll() - (del * 40))))
        return true
    end
    viewport.prerender = function(this)
        this:setStencilRect(0, 0, this:getWidth(), this:getHeight())
        ISPanel.prerender(this)
    end
    viewport.render = function(this)
        ISPanel.render(this)
        this:clearStencilRect()
    end

    -- 16 px narrower than the viewport, so the scrollbar never covers a card.
    local inner = ISPanel:new(0, 0, viewport:getWidth() - 16, viewport:getHeight())
    inner.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    inner.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    inner:initialise()
    viewport:addChild(inner)

    local y = 0
    if pos.stage == "advanced" then
        y = self:renderCommunityEvent(inner, y)
    else
        y = addInfoStrip(inner, y, "O evento da faccao libera apos o trajeto de Sobrevivente.", nil, C_BORDER)
    end

    -- Desafio Global and Pesca Global are both open to every stage, so these
    -- always run - even for a survivor-stage player who contributed before
    -- finishing their own path.
    y = self:renderWeekendReward(inner, y)
    y = self:renderFishingReward(inner, y)
    y = self:renderDeliveryReward(inner, y)
    y = self:renderNpcHuntReward(inner, y)

    inner:setHeight(math.max(viewport:getHeight(), y))
    viewport:setScrollHeight(inner:getHeight())
    -- Every sync rebuilds the page; keep the scroll where the player left it.
    local maxScroll = math.max(0, inner:getHeight() - viewport:getHeight())
    viewport:setYScroll(math.max(-maxScroll, math.min(0, eventScrollY)))
    self.eventViewport = viewport
end

-- ------------------------------------------------------------
-- Desafio Global (TsT_WeekendEvent.lua) listener. Separate from
-- TsT_Client.lua's central dispatcher on purpose: that dispatcher only
-- handles module "TsT", and TsT_WeekendEvent.lua deliberately talks over its
-- own "TsT_Weekend" module so the whole feature stays deletable as just its
-- two files (server + this UI's counterpart) without touching TsT_Client.lua.
-- ------------------------------------------------------------

local function onWeekendServerCommand(module, command, args)
    if module ~= "TsT_Weekend" then return end
    args = args or {}

    if command == "Sync" then
        TsT_MissionBoard.onWeekendSync(args)
        return
    end

    if command == "ClaimOk" then
        halo(getPlayer(), tostring(args.msg or "Premiacao resgatada!"), 120, 255, 140)
        return
    end

    if command == "ClaimError" then
        halo(getPlayer(), tostring(args.msg or "Nao ha premiacao pendente."), 255, 90, 90)
        return
    end
end

Events.OnServerCommand.Add(onWeekendServerCommand)

-- Same idea as onWeekendServerCommand above, for the "Pesca Global" feature's
-- own module ("TsT_Fishing", see TsT_FishingEvent.lua).
local function onFishingServerCommand(module, command, args)
    if module ~= "TsT_Fishing" then return end
    args = args or {}

    if command == "Sync" then
        TsT_MissionBoard.onFishingSync(args)
        return
    end

    if command == "ClaimOk" then
        halo(getPlayer(), tostring(args.msg or "Premiacao resgatada!"), 120, 255, 140)
        return
    end

    if command == "ClaimError" then
        halo(getPlayer(), tostring(args.msg or "Nao ha premiacao pendente."), 255, 90, 90)
        return
    end
end

Events.OnServerCommand.Add(onFishingServerCommand)

-- Same idea for the "Entrega Global" feature's own module ("TsT_Delivery").
local function onDeliveryServerCommand(module, command, args)
    if module ~= "TsT_Delivery" then return end
    args = args or {}

    if command == "Sync" then
        TsT_MissionBoard.onDeliverySync(args)
        return
    end

    if command == "ClaimOk" then
        halo(getPlayer(), tostring(args.msg or "Premiacao resgatada!"), 120, 255, 140)
        return
    end

    if command == "ClaimError" then
        halo(getPlayer(), tostring(args.msg or "Nao ha premiacao pendente."), 255, 90, 90)
        return
    end
end

Events.OnServerCommand.Add(onDeliveryServerCommand)

-- Same for the "Cacada Global" module ("TsT_NpcHunt").
local function onNpcHuntServerCommand(module, command, args)
    if module ~= "TsT_NpcHunt" then return end
    args = args or {}
    if command == "Sync" then
        TsT_MissionBoard.onNpcHuntSync(args)
    elseif command == "ClaimOk" then
        halo(getPlayer(), tostring(args.msg or "Premiacao resgatada!"), 120, 255, 140)
    elseif command == "ClaimError" then
        halo(getPlayer(), tostring(args.msg or "Nao ha premiacao pendente."), 255, 90, 90)
    end
end

Events.OnServerCommand.Add(onNpcHuntServerCommand)


