-- ============================================================
-- TsT_UI_MissionBoard.lua - Reform mission board
-- Mod: The Survival Triade | Build 42
-- ============================================================

require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "ISUI/ISPanel"

TsT_MissionBoard = ISCollapsableWindow:derive("TsT_MissionBoard")
TsT_MissionBoard.instance = nil

local PANEL_W = 720
local PANEL_H = 650
local abaAtiva = "missions"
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
local shopTierExpanded = {}
local camilaTexture = nil
-- Which specialization each tab is currently showing, remembered alongside the
-- focus that was active when the player picked it. When the focus changes the
-- stale pick is dropped, so every tab snaps back to following the new focus.
local selectedPathTab = {}

local C_BG = { r = 0.08, g = 0.08, b = 0.10, a = 0.97 }
local C_BORDER = { r = 0.38, g = 0.38, b = 0.38, a = 1 }
local C_GOLD = { r = 0.95, g = 0.80, b = 0.20, a = 1 }
local C_GREEN = { r = 0.20, g = 0.80, b = 0.20, a = 1 }
local C_ORANGE = { r = 1.00, g = 0.55, b = 0.10, a = 1 }
local C_RED = { r = 0.80, g = 0.20, b = 0.10, a = 1 }

local WINDOW_PADDING = 12
local TAB_TOP = 38
local TAB_H = 30
local TAB_GAP = 4
local CONTENT_TOP = 78
local MISSION_BUTTON_W = 112
local MISSION_BUTTON_H = 30
local MISSION_BUTTON_PAD = 16
local ITEM_ICON_SIZE = 22
local ITEM_ICON_GAP = 7
local BOTTOM_ACTION_H = 44
local ACTIVE_ACTION_TOP_GAP = 18
local ACTIVE_ACTION_BOTTOM_PAD = 18
local ACTIVE_ACTION_LEFT_PAD = 16
local ACTIVE_ACTION_GAP = 14
local FONT_TAB = UIFont.Medium
local FONT_PANEL_TITLE = UIFont.Medium
local FONT_SECTION = UIFont.Medium
local FONT_BODY = UIFont.Small
local FONT_BUTTON = UIFont.Small
local FONT_LIST_TITLE = FONT_PANEL_TITLE
local FONT_LIST_META = FONT_BODY
local STANDARD_ROW_H = 148
local SHOP_ROW_H = 94
local SHOP_TIER_HEADER_H = 94
local RANKING_ROW_H = 54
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

local function fontHeight(font, text)
    local ok, h = pcall(function() return getTextManager():MeasureStringY(font or FONT_BODY, text or "ABC") end)
    if ok and h and h > 0 then return h end
    return font == UIFont.Medium and 20 or 16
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
    local btn = ISButton:new(x, y, 132, MISSION_BUTTON_H, label, owner, function()
        if TsT.MissionMonitor and TsT.MissionMonitor.toggle then
            TsT.MissionMonitor.toggle()
        end
        if TsT_MissionBoard and TsT_MissionBoard.instance then
            TsT_MissionBoard.instance:refreshContent()
        end
    end)
    btn.backgroundColor = enabled and { r = 0.20, g = 0.18, b = 0.10, a = 1 } or { r = 0.10, g = 0.16, b = 0.24, a = 1 }
    btn.borderColor = enabled and { r = 0.75, g = 0.55, b = 0.18, a = 1 } or { r = 0.28, g = 0.50, b = 0.80, a = 1 }
    btn.font = FONT_BUTTON
    btn:initialise()
    target:addChild(btn)
end

local function renderPanelFrame(target, x, y, w, h, bgAlpha)
    target:drawRect(x, y, w, h, bgAlpha or 0.10, 0.05, 0.05, 0.05)
    target:drawRectBorder(x, y, w, h, 0.55, C_BORDER.r, C_BORDER.g, C_BORDER.b)
end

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
    target:drawRect(portraitX, portraitY, portraitW, portraitH, 0.22, 0.05, 0.05, 0.07)
    target:drawRectBorder(portraitX, portraitY, portraitW, portraitH, 0.60, 0.44, 0.44, 0.50)
    local tex = getCamilaTexture()
    if tex then
        drawTextureAspectFit(target, tex, portraitX + 2, portraitY + 2, portraitW - 4, portraitH - 4, 1)
    else
        target:drawTextCentre("CAMILA", portraitX + math.floor(portraitW / 2), portraitY + math.floor((portraitH - fontHeight(FONT_BODY, "CAMILA")) / 2), 0.78, 0.78, 0.78, 1, FONT_BODY)
    end

    local textX = portraitX + portraitW + 10
    local textW = w - textX - 10
    target:drawText(txt("UI_TsT_Welcome_Camila_Name", "Camila | Guia de Sobrevivencia"), textX, y + 9, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_SECTION)
    local lines = wrapText(briefingText, textW, FONT_BODY)
    local maxLines = 3
    for i = 1, math.min(#lines, maxLines) do
        local line = lines[i]
        if i == maxLines and #lines > maxLines then line = line .. " ..." end
        target:drawText(ellipsizeText(line, FONT_BODY, textW), textX, y + 30 + ((i - 1) * 18), 0.78, 0.78, 0.78, 1, FONT_BODY)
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
        button.backgroundColor = { r = 0.16, g = 0.16, b = 0.16, a = 1 }
        button.borderColor = { r = 0.32, g = 0.32, b = 0.32, a = 1 }
        return
    end

    button.enable = true
    if action == "deliver" then
        button.backgroundColor = { r = 0.06, g = 0.26, b = 0.50, a = 1 }
        button.borderColor = { r = 0.10, g = 0.58, b = 0.88, a = 1 }
        return
    end

    button.backgroundColor = { r = 0.08, g = 0.38, b = 0.08, a = 1 }
    button.borderColor = { r = 0.10, g = 0.70, b = 0.10, a = 1 }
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
    target:drawRect(x, y, size, size, 0.45, 0.10, 0.10, 0.12)
    target:drawRectBorder(x, y, size, size, 0.55, 0.35, 0.35, 0.38)
end

local function rewardItemSummary(item)
    if not item then return "?" end
    return TsT.getItemDisplayName(item.type) .. " x" .. tostring(item.count or 1)
end

local function rewardTextSummary(mission)
    if not mission or not mission.rewards then return txt("UI_TsT_Label_RewardItems", "Recompensa: itens") end
    if mission.pathId ~= "survivor" then
        return txt("UI_TsT_Label_RewardPrefix", "Recompensa: ") .. (mission.rewards.money or 0) .. " tamp. | +" .. (mission.rewards.fame or 0) .. " fama"
    end
    return txt("UI_TsT_Label_RewardItems", "Recompensa: itens")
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

local function drawRewardIcons(target, mission, x, y, maxWidth)
    local rewards = mission and mission.rewards and mission.rewards.items or {}
    local drawn = 0
    local maxIcons = math.max(1, math.floor(maxWidth / (ITEM_ICON_SIZE + 4)))
    for _, item in ipairs(rewards) do
        if drawn >= maxIcons then break end
        drawItemIcon(target, item.type, x + drawn * (ITEM_ICON_SIZE + 4), y, ITEM_ICON_SIZE, 1)
        drawn = drawn + 1
    end
    return drawn
end

local function renderMissionCard(target, mission, x, y, w, h, options)
    options = options or {}
    renderPanelFrame(target, x, y, w, h, options.bgAlpha)

    local textMaxW = w - (options.reserveButton and (MISSION_BUTTON_W + MISSION_BUTTON_PAD * 3) or 24)
    local title = TsT.getMissionTitle(mission)
    local desc = TsT.getMissionDescription(mission)
    target:drawText(ellipsizeText(title, FONT_LIST_TITLE, textMaxW), x + 12, y + 10, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_LIST_TITLE)

    local descLines = wrapText(desc, textMaxW, FONT_LIST_META)
    local maxDescLines = options.maxDescLines or 3
    for i = 1, math.min(#descLines, maxDescLines) do
        local line = descLines[i]
        if i == maxDescLines and #descLines > maxDescLines then line = line .. " ..." end
        target:drawText(ellipsizeText(line, FONT_LIST_META, textMaxW), x + 12, y + 36 + ((i - 1) * 18), 0.75, 0.75, 0.75, 1, FONT_LIST_META)
    end

    if options.hideReward ~= true then
        local rewardY = y + (options.rewardY or 102)
        local rewardText = rewardTextSummary(mission)
        local iconCount = drawRewardIcons(target, mission, x + 12, rewardY, math.min(112, textMaxW))
        local rewardX = x + 12 + (iconCount > 0 and (iconCount * (ITEM_ICON_SIZE + 4) + 4) or 0)
        target:drawText(ellipsizeText(rewardText, FONT_LIST_META, math.max(120, textMaxW - (rewardX - x - 12))), rewardX, rewardY + 4, 0.85, 0.75, 0.25, 1, FONT_LIST_META)
    end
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

local function getTabs(pos)
    -- Advanced tabs unlock with the stage itself: no specialization has to be
    -- chosen first, since finishing the survivor route opens all of them.
    if pos.stage == "advanced" then
        return {
            { id = "active", title = txt("UI_TsT_MissionBoard_Tab_Active", "Ativas") },
            { id = "missions", title = txt("UI_TsT_MissionBoard_Tab_Board", "Missoes") },
            { id = "shop", title = txt("UI_TsT_MissionBoard_Tab_Shop", "Loja") },
            { id = "status", title = txt("UI_TsT_MissionBoard_Tab_Status", "Status") },
            { id = "ranking", title = txt("UI_TsT_MissionBoard_Tab_Ranking", "Ranking") },
            { id = "event", title = txt("UI_TsT_MissionBoard_Tab_Event", "Evento") },
        }
    end
    -- The community event pool is advanced-only, but Desafio Global
    -- (TsT_WeekendEvent.lua) is open to every stage - so a survivor-stage
    -- player still needs the "Evento" tab to claim a pending reward from it.
    -- renderEvent shows a placeholder for the community-event half here.
    return {
        { id = "active", title = txt("UI_TsT_MissionBoard_Tab_Active", "Ativas") },
        { id = "missions", title = txt("UI_TsT_MissionBoard_Tab_Board", "Missoes") },
        { id = "status", title = txt("UI_TsT_MissionBoard_Tab_Status", "Progresso") },
        { id = "event", title = txt("UI_TsT_MissionBoard_Tab_Event", "Evento") },
    }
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
        local btn = ISButton:new((i - 1) * (btnW + PATH_TAB_GAP), y, btnW, PATH_TAB_H,
            ellipsizeText(option.label, FONT_BUTTON, btnW - 10), owner, function()
                setSelected(pos, key, optionId)
                if onSelect then onSelect(optionId) end
                if TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
            end)
        btn.backgroundColor = isSelected
            and { r = color.r * 0.42, g = color.g * 0.42, b = color.b * 0.42, a = 1 }
            or { r = 0.09, g = 0.09, b = 0.11, a = 1 }
        btn.borderColor = isSelected
            and { r = color.r, g = color.g, b = color.b, a = 1 }
            or { r = 0.24, g = 0.24, b = 0.26, a = 1 }
        btn.font = FONT_BUTTON
        btn:initialise()
        cp:addChild(btn)
    end
    return y + PATH_TAB_H + PATH_TAB_BOTTOM_GAP
end

local function pathDisplayName(pathId)
    local path = TsT.getPathById(pathId)
    return path and path.nome or tostring(pathId or "?")
end

function TsT_MissionBoard:new(x, y, w, h)
    local o = ISCollapsableWindow:new(x, y, w, h)
    setmetatable(o, self)
    self.__index = self
    o.title = txt("UI_TsT_MissionBoard_Title", "Survival Triade")
    o.resizable = false
    o.backgroundColor = C_BG
    o.borderColor = C_BORDER
    return o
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
end

function TsT_MissionBoard.irParaAtivas()
    abaAtiva = "active"
    requestMissionSync(getPlayer())
    if TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
end

function TsT_MissionBoard:addCloseButton()
    local btn = ISButton:new(self:getWidth() - WINDOW_PADDING - 96, self:getHeight() - WINDOW_PADDING - 30, 96, 30, txt("UI_TsT_Button_Close", "FECHAR"), self, function()
        if TsT_MissionBoard.instance then TsT_MissionBoard.instance:close() end
    end)
    btn.backgroundColor = { r = 0.14, g = 0.14, b = 0.18, a = 1 }
    btn.borderColor = { r = 0.46, g = 0.46, b = 0.52, a = 1 }
    btn.font = FONT_BUTTON
    btn:initialise()
    self:addChild(btn)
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
    eventCache = data
    rebuildEventCacheDerivedFields(eventCache)
    if TsT_MissionBoard.instance and abaAtiva == "event" then TsT_MissionBoard.instance:refreshContent() end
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
    weekendCache = data
    if TsT_MissionBoard.instance and abaAtiva == "event" then TsT_MissionBoard.instance:refreshContent() end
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
    fishingCache = data
    if TsT_MissionBoard.instance and abaAtiva == "event" then TsT_MissionBoard.instance:refreshContent() end
end

function TsT_MissionBoard:createChildren()
    self:refreshContent()
end

function TsT_MissionBoard:refreshContent()
    self:clearChildren()
    local player = getPlayer()
    if not player then return end
    local pos = TsT.getModData(player)

    local tabs = getTabs(pos)
    local valid = false
    for _, tab in ipairs(tabs) do if tab.id == abaAtiva then valid = true end end
    if not valid then abaAtiva = "missions" end

    local topY = TAB_TOP
    local totalGap = TAB_GAP * (#tabs - 1)
    local tabW = math.floor((self:getWidth() - WINDOW_PADDING * 2 - totalGap) / #tabs)
    for i, tab in ipairs(tabs) do
        local tabId = tab.id
        local btnX = WINDOW_PADDING + (i - 1) * (tabW + TAB_GAP)
        local btn = ISButton:new(btnX, topY, tabW, TAB_H, tab.title, self, function()
            abaAtiva = tabId
            local p = getPlayer()
            if p and isClient() then
                if abaAtiva == "active" or abaAtiva == "missions" then requestMissionSync(p) end
                if abaAtiva == "ranking" then TsT_MissionBoard.requestRanking(p, pos) end
                if abaAtiva == "event" then
                    sendClientCommand(p, "TsT", "RequestEventSync", {})
                    sendClientCommand(p, "TsT_Weekend", "RequestSync", {})
                    sendClientCommand(p, "TsT_Fishing", "RequestSync", {})
                end
            end
            if TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
        end)
        btn.backgroundColor = tabId == abaAtiva and { r = 0.22, g = 0.22, b = 0.30, a = 1 } or { r = 0.10, g = 0.10, b = 0.13, a = 1 }
        btn.borderColor = tabId == abaAtiva and { r = 0.65, g = 0.65, b = 0.65, a = 1 } or { r = 0.25, g = 0.25, b = 0.25, a = 1 }
        btn.font = FONT_TAB
        btn:initialise()
        self:addChild(btn)
    end

    local cp = ISPanel:new(WINDOW_PADDING, CONTENT_TOP, self:getWidth() - WINDOW_PADDING * 2, self:getHeight() - CONTENT_TOP - WINDOW_PADDING - BOTTOM_ACTION_H)
    cp.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    cp.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    cp:initialise()
    self:addChild(cp)

    if abaAtiva == "active" then self:renderActive(cp, pos) end
    if abaAtiva == "missions" then self:renderMissions(cp, pos) end
    if abaAtiva == "shop" then self:renderShop(cp, pos) end
    if abaAtiva == "status" then self:renderStatus(cp, pos) end
    if abaAtiva == "ranking" then self:renderRanking(cp, pos) end
    if abaAtiva == "event" then self:renderEvent(cp, pos) end
    self:addCloseButton()
end

local function missionObjectiveRows(player, pos, mission, missionData)
    local rows = {}
    missionData = missionData or pos.activeMissionData or {}
    if (mission.type == "KILL" or mission.type == "MIXED") and mission.objectives and mission.objectives.kills then
        local goalKills = mission.objectives.kills
        local kills = getMissionKillProgress(player, missionData)
            table.insert(rows, {
                text = txt("UI_TsT_Objective_Kill", "Elimine: ") .. math.min(kills, goalKills) .. "/" .. goalKills,
                color = objectiveColorForProgress(kills, goalKills),
                itemType = nil,
                live = function()
                    local liveKills = getMissionKillProgress(getPlayer(), missionData)
                    return txt("UI_TsT_Objective_Kill", "Elimine: ") .. math.min(liveKills, goalKills) .. "/" .. goalKills,
                        objectiveColorForProgress(liveKills, goalKills)
                end,
            })
    end
    if missionHasItemObjectives(mission) then
        local inv = player:getInventory()
        for _, req in ipairs(mission.objectives.items) do
            local progress = TsT.getMissionItemObjectiveProgress(missionData, req, inv)
            local displayItemType = TsT.getObjectiveDisplayItemType and TsT.getObjectiveDisplayItemType(req) or req.name
            table.insert(rows, {
                text = txt("UI_TsT_Objective_Deliver", "Entregue: ") .. TsT.getItemDisplayName(displayItemType) .. " " .. progress.delivered .. "/" .. progress.required .. " | " .. txt("UI_TsT_Label_OnHand", "Com voce: ") .. progress.available,
                color = objectiveColorForProgress(progress.delivered, progress.required),
                itemType = displayItemType,
            })
        end
    end
    return rows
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

local function renderDailyMissionPanel(target, pos, y, pathId)
    if pos.stage ~= "advanced" then return y end
    local pathData = TsT.getAdvancedData(pos, pathId)
    if not pathData then return y end

    local w = target:getWidth()
    local h = 122
    -- Only one daily may be held at a time across every specialization, so the
    -- active one may well belong to a different specialization than the tab
    -- currently being shown.
    local activeDailyPathId, _, activeMission = TsT.getActiveDailyContext(pos)
    local cooldown = TsT.getDailyCooldownRemaining(pos, TsT.getTimestamp())
    local available = TsT.getAvailableDailyMissionForPath(pos, pathId, TsT.getTimestamp())

    local title = txt("UI_TsT_Label_DailyMission", "Missao diaria")
    local body = ""
    local mission = available
    if activeMission then
        title = txt("UI_TsT_Label_DailyActive", "Missao diaria ativa")
        body = pathDisplayName(activeDailyPathId) .. ": " .. TsT.getMissionTitle(activeMission)
            .. " - " .. txt("UI_TsT_Label_DailyActiveHint", "conclua na aba Ativas.")
        mission = activeMission
    elseif cooldown > 0 then
        title = txt("UI_TsT_Label_DailyCooldown", "Missao diaria em cooldown")
        body = txt("UI_TsT_Label_DailyNextIn", "Libera em: ") .. formatCooldownTime(cooldown)
    elseif available then
        title = txt("UI_TsT_Label_DailyAvailable", "Missao diaria disponivel")
        body = TsT.getMissionDescription(available)
    else
        body = txt("UI_TsT_Label_NoMissionsAvailable", "Nenhuma missao disponivel.")
    end

    local panel = ISPanel:new(0, y, w, h)
    panel.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    panel.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    panel.titleText = title
    panel.bodyText = body
    panel.mission = mission
    panel.render = function(self)
        renderPanelFrame(self, 0, 0, self:getWidth(), self:getHeight(), 0.12)
        self:drawText(self.titleText, 12, 10, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_LIST_TITLE)
        self:drawText(ellipsizeText(self.bodyText, FONT_LIST_META, self:getWidth() - 150), 12, 38, 0.75, 0.75, 0.75, 1, FONT_LIST_META)
        if self.mission and self.mission.rewards then
            local rewardText = rewardTextSummary(self.mission)
            self:drawText(ellipsizeText(rewardText, FONT_LIST_META, self:getWidth() - 24), 12, 72, 0.85, 0.75, 0.25, 1, FONT_LIST_META)
        end
    end
    panel:initialise()
    target:addChild(panel)

    if available and not activeMission and cooldown <= 0 then
        local player = getPlayer()
        local btn = ISButton:new(w - MISSION_BUTTON_W - MISSION_BUTTON_PAD, y + 44, MISSION_BUTTON_W, MISSION_BUTTON_H, txt("UI_TsT_Button_AcceptDailyMission", "DIARIA"), target, function()
            if isClient() then sendClientCommand(player, "TsT", "acceptDailyMission", { missionId = available.id })
            else TsT.MissionManager.aceitarMissaoDiaria(player, available.id) end
        end)
        btn.backgroundColor = { r = 0.05, g = 0.30, b = 0.05, a = 1 }
        btn.borderColor = { r = 0.08, g = 0.65, b = 0.08, a = 1 }
        btn.font = FONT_BUTTON
        btn:initialise()
        target:addChild(btn)
    end

    return y + h + 10
end

local function renderShopRow(target, shopItem, y, w, h, alt)
    renderPanelFrame(target, 0, y, w, h, alt and 0.08 or 0.10)
    local locked = shopItem.locked == true
    local textMaxW = w - MISSION_BUTTON_W - MISSION_BUTTON_PAD * 3 - ITEM_ICON_SIZE - ITEM_ICON_GAP
    local textX = 12
    if shopItem.itemType then
        drawItemIcon(target, shopItem.itemType, 12, y + 28, ITEM_ICON_SIZE, 1)
        textX = 12 + ITEM_ICON_SIZE + ITEM_ICON_GAP
    end

    local displayType = shopItem.itemType and (shopItem.itemType:match("%.(.+)") or shopItem.itemType) or "?"
    local titleColor = locked and { r = 0.55, g = 0.55, b = 0.55 } or { r = 1, g = 1, b = 1 }
    local metaColor = locked and { r = 0.48, g = 0.48, b = 0.48 } or { r = 0.70, g = 0.70, b = 0.70 }
    local priceColor = locked and { r = 0.55, g = 0.45, b = 0.20 } or C_GOLD
    target:drawText(ellipsizeText(shopItem.nome or displayType, FONT_LIST_TITLE, textMaxW), textX, y + 10, titleColor.r, titleColor.g, titleColor.b, 1, FONT_LIST_TITLE)
    target:drawText(ellipsizeText(displayType .. " x" .. tostring(shopItem.count or 1), FONT_LIST_META, textMaxW), textX, y + 38, metaColor.r, metaColor.g, metaColor.b, 1, FONT_LIST_META)
    target:drawText(ellipsizeText("Tier min: " .. tostring(shopItem.tierMin or 1) .. " | " .. tostring(shopItem.preco or 0) .. " tamp.", FONT_LIST_META, textMaxW), textX, y + 58, priceColor.r, priceColor.g, priceColor.b, 1, FONT_LIST_META)

    local btnX = w - MISSION_BUTTON_W - MISSION_BUTTON_PAD
    local btnY = y + math.floor((h - MISSION_BUTTON_H) / 2)
    if locked then
        target:drawRect(btnX, btnY, MISSION_BUTTON_W, MISSION_BUTTON_H, 1, 0.16, 0.16, 0.16)
        target:drawRectBorder(btnX, btnY, MISSION_BUTTON_W, MISSION_BUTTON_H, 1, 0.35, 0.35, 0.35)
        drawButtonTextCentered(target, txt("UI_TsT_Button_Locked", "BLOQUEADO"), btnX, btnY, MISSION_BUTTON_W, MISSION_BUTTON_H, FONT_BUTTON, 0.70, 0.70, 0.70, 1)
    else
        target:drawRect(btnX, btnY, MISSION_BUTTON_W, MISSION_BUTTON_H, 1, 0.05, 0.30, 0.05)
        target:drawRectBorder(btnX, btnY, MISSION_BUTTON_W, MISSION_BUTTON_H, 1, 0.08, 0.65, 0.08)
        drawButtonTextCentered(target, txt("UI_TsT_Button_Buy", "COMPRAR"), btnX, btnY, MISSION_BUTTON_W, MISSION_BUTTON_H, FONT_BUTTON, 1, 1, 1, 1)
    end
end

-- One shared catalog, so the expand/collapse state is keyed by tier alone.
local function isShopTierExpanded(tier, unlocked)
    local key = tostring(tier or 1)
    if shopTierExpanded[key] == nil then return unlocked == true end
    return shopTierExpanded[key] == true
end

local function renderShopTierHeader(target, tierRow, y, w, h, alt)
    renderPanelFrame(target, 0, y, w, h, alt and 0.12 or 0.15)
    local unlocked = tierRow.unlocked == true
    local marker = tierRow.expanded and "[-]" or "[+]"
    local status = unlocked and txt("UI_TsT_Label_TierUnlocked", "Liberado") or txt("UI_TsT_Label_TierLocked", "Bloqueado")
    local title = marker .. " Tier " .. tostring(tierRow.tier) .. " - " .. tostring(tierRow.tierName or "?")
    local fameText = "Fama min: " .. tostring(tierRow.fameMin or 0) .. " | " .. tostring(tierRow.itemCount or 0) .. " itens"
    local statusColor = unlocked and C_GREEN or C_ORANGE

    target:drawText(ellipsizeText(title, FONT_LIST_TITLE, w - 180), 12, y + 16, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_LIST_TITLE)
    target:drawText(ellipsizeText(fameText, FONT_LIST_META, w - 180), 12, y + 46, 0.72, 0.72, 0.72, 1, FONT_LIST_META)
    target:drawText(status, w - 140, y + 30, statusColor.r, statusColor.g, statusColor.b, 1, FONT_LIST_META)
end

local function renderRankingRow(target, entry, y, w, h, alt)
    renderPanelFrame(target, 0, y, w, h, alt and 0.08 or 0.10)
    local rankText = "#" .. tostring(entry.pos or 0) .. " " .. tostring(entry.username or "?")
    local fameText = tostring(entry.fame or 0) .. " fama"
    target:drawText(ellipsizeText(rankText, FONT_LIST_TITLE, w - 150), 12, y + 9, 0.90, 0.90, 0.90, 1, FONT_LIST_TITLE)
    target:drawText(ellipsizeText(fameText, FONT_LIST_META, 118), w - 130, y + 17, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_LIST_META)
end

local function renderActiveDaily(target, owner, player, pos, topY)
    local dailyPathId, pathData, mission = TsT.getActiveDailyContext(pos)
    if not mission then return topY end

    local cardH = math.max(190, target:getHeight() - topY - 18)
    local card = ISPanel:new(0, topY, target:getWidth(), cardH)
    card.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    card.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    card.mission = mission
    card.specLabel = txt("UI_TsT_Label_DailyMission", "Missao diaria") .. " | " .. pathDisplayName(dailyPathId)
    card.render = function(self)
        renderMissionCard(self, self.mission, 0, 0, self:getWidth(), self:getHeight(), { reserveButton = false, hideReward = true })
        self:drawText(ellipsizeText(self.specLabel, FONT_LIST_META, self:getWidth() - 24), 12, 58, 0.55, 0.75, 1.00, 1, FONT_LIST_META)
    end
    card:initialise()
    target:addChild(card)

    local y = topY + 88
    for _, row in ipairs(missionObjectiveRows(player, pos, mission, pathData.activeDailyMissionData or {})) do
        y = addIconTextRow(target, row.itemType, row.text, 20, y, target:getWidth() - 40, row.color or C_GOLD, FONT_BODY, row.live)
    end

    local rewards = mission.rewards and mission.rewards.items or {}
    if #rewards > 0 then
        y = y + 4
        target:addChild(ISLabel:new(20, y, 18, rewardTextSummary(mission), 0.85, 0.75, 0.25, 1, FONT_SECTION, true))
        y = y + 24
        for _, item in ipairs(rewards) do
            y = addIconTextRow(target, item.type, rewardItemSummary(item), 28, y, target:getWidth() - 56, C_GOLD, FONT_BODY)
        end
    end

    local actionY = math.min(y + ACTIVE_ACTION_TOP_GAP, topY + cardH - MISSION_BUTTON_H - ACTIVE_ACTION_BOTTOM_PAD)
    local actionState = buildMissionActionState(player, mission, pathData.activeDailyMissionData or {})
    local btnComplete = ISButton:new(ACTIVE_ACTION_LEFT_PAD, actionY, 150, MISSION_BUTTON_H, missionPrimaryButtonTitle(actionState.primaryAction), owner, function()
        if actionState.primaryAction == "deliver" then
            if isClient() then
                sendClientCommand(player, "TsT", "depositDailyMissionItems", { missionId = mission.id })
                requestMissionSync(player)
            else TsT.MissionManager.depositarItensMissaoDiaria(player, mission.id) end
            return
        end

        if isClient() then sendClientCommand(player, "TsT", "completeDailyMission", { missionId = mission.id })
        else TsT.MissionManager.completarMissaoDiaria(player, mission.id) end
    end)
    stylePrimaryMissionButton(btnComplete, actionState.primaryAction, actionState.primaryEnabled)
    btnComplete.font = FONT_BUTTON
    btnComplete:initialise()
    target:addChild(btnComplete)

    local btnAbandon = ISButton:new(ACTIVE_ACTION_LEFT_PAD + 150 + ACTIVE_ACTION_GAP, actionY, 150, MISSION_BUTTON_H, txt("UI_TsT_Button_AbandonDailyMission", "ABANDONAR"), owner, function()
        if isClient() then sendClientCommand(player, "TsT", "abandonDailyMission", { missionId = mission.id })
        else TsT.MissionManager.abandonarMissaoDiaria(player, mission.id) end
    end)
    btnAbandon.backgroundColor = { r = 0.38, g = 0.08, b = 0.06, a = 1 }
    btnAbandon.borderColor = { r = 0.70, g = 0.10, b = 0.08, a = 1 }
    btnAbandon.font = FONT_BUTTON
    btnAbandon:initialise()
    target:addChild(btnAbandon)

    addMissionMonitorButton(target, owner, ACTIVE_ACTION_LEFT_PAD + (150 + ACTIVE_ACTION_GAP) * 2, actionY)

    return topY + cardH + 10
end

function TsT_MissionBoard:renderActive(cp, pos)
    local player = getPlayer()
    if not player then return end
    local topY = 0
    local hasDaily = TsT.getActiveDailyContext(pos) ~= nil
    if pos.stage == "survivor" then
        topY = addSurvivorGuidePanel(cp, topY, txt("UI_TsT_Camila_Briefing_Active", "Camila: conclua sua missao ativa e mantenha o ritmo do acampamento."))
    end
    if not pos.activeMission then
        if hasDaily then
            renderActiveDaily(cp, self, player, pos, topY)
            return
        end
        local msg = ISLabel:new(0, topY + 132, 20, txt("UI_TsT_Label_NoActiveMission", "Nenhuma missao ativa."), 0.55, 0.55, 0.55, 1, FONT_SECTION, true)
        msg:setX(math.floor((cp:getWidth() - msg:getWidth()) / 2))
        cp:addChild(msg)
        return
    end

    local mission = TsT.getMissionById(pos.activeMission)
    if not mission then
        if hasDaily then renderActiveDaily(cp, self, player, pos, topY) end
        return
    end
    local y = topY + 18
    local cardH = hasDaily and math.max(190, math.floor((cp:getHeight() - topY - 28) / 2)) or math.max(210, cp:getHeight() - topY - 118)
    local card = ISPanel:new(0, topY, cp:getWidth(), cardH)
    card.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    card.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    card.mission = mission
    -- Missions can come from any specialization now, so name it on the card.
    card.specLabel = mission.pathId ~= "survivor" and pathDisplayName(mission.pathId) or nil
    card.render = function(self)
        renderMissionCard(self, self.mission, 0, 0, self:getWidth(), self:getHeight(), { reserveButton = false, hideReward = true })
        if self.specLabel then
            self:drawText(ellipsizeText(self.specLabel, FONT_LIST_META, self:getWidth() - 24), 12, 58, 0.55, 0.75, 1.00, 1, FONT_LIST_META)
        end
    end
    card:initialise()
    cp:addChild(card)

    y = topY + 82
    for _, row in ipairs(missionObjectiveRows(player, pos, mission)) do
        y = addIconTextRow(cp, row.itemType, row.text, 20, y, cp:getWidth() - 40, row.color or C_GOLD, FONT_BODY, row.live)
    end

    local rewards = mission.rewards and mission.rewards.items or {}
    if #rewards > 0 then
        y = y + 4
        cp:addChild(ISLabel:new(20, y, 18, rewardTextSummary(mission), 0.85, 0.75, 0.25, 1, FONT_SECTION, true))
        y = y + 24
        for _, item in ipairs(rewards) do
            y = addIconTextRow(cp, item.type, rewardItemSummary(item), 28, y, cp:getWidth() - 56, C_GOLD, FONT_BODY)
        end
    end

    local actionY = math.min(y + ACTIVE_ACTION_TOP_GAP, topY + cardH - MISSION_BUTTON_H - ACTIVE_ACTION_BOTTOM_PAD)
    local actionState = buildMissionActionState(player, mission, pos.activeMissionData or {})
    local btnComplete = ISButton:new(ACTIVE_ACTION_LEFT_PAD, actionY, 150, MISSION_BUTTON_H, missionPrimaryButtonTitle(actionState.primaryAction), self, function()
        if actionState.primaryAction == "deliver" then
            if isClient() then
                sendClientCommand(player, "TsT", "depositMissionItems", { missionId = mission.id })
                requestMissionSync(player)
            else TsT.MissionManager.depositarItensMissao(player, mission.id) end
            return
        end

        if isClient() then sendClientCommand(player, "TsT", "completeMission", { missionId = mission.id })
        else TsT.MissionManager.completarMissao(player, mission.id) end
    end)
    stylePrimaryMissionButton(btnComplete, actionState.primaryAction, actionState.primaryEnabled)
    btnComplete.font = FONT_BUTTON
    btnComplete:initialise()
    cp:addChild(btnComplete)

    local btnAbandon = ISButton:new(ACTIVE_ACTION_LEFT_PAD + 150 + ACTIVE_ACTION_GAP, actionY, 150, MISSION_BUTTON_H, txt("UI_TsT_Button_AbandonMission", "ABANDONAR"), self, function()
        if isClient() then sendClientCommand(player, "TsT", "abandonMission", { missionId = mission.id })
        else TsT.MissionManager.abandonarMissao(player, mission.id) end
    end)
    btnAbandon.backgroundColor = { r = 0.38, g = 0.08, b = 0.06, a = 1 }
    btnAbandon.borderColor = { r = 0.70, g = 0.10, b = 0.08, a = 1 }
    btnAbandon.font = FONT_BUTTON
    btnAbandon:initialise()
    cp:addChild(btnAbandon)

    addMissionMonitorButton(cp, self, ACTIVE_ACTION_LEFT_PAD + (150 + ACTIVE_ACTION_GAP) * 2, actionY)

    if hasDaily then
        renderActiveDaily(cp, self, player, pos, topY + cardH + 10)
    end
end
function TsT_MissionBoard:renderMissions(cp, pos)
    local player = getPlayer()
    if not player then return end
    local topY = 0
    local selectedPath = nil
    local header

    if pos.stage == "advanced" then
        -- Every specialization is browsable; the selector picks which one, and
        -- each carries its own fame pool and tier.
        selectedPath = getSelectedPath(pos, "missions")
        topY = addPathSelector(cp, self, pos, topY, "missions", selectedPath, buildPathOptions(pos, false))
        local fame = TsT.getPathFame(pos, selectedPath)
        local tier, tierName = TsT.getTierForPath(pos, selectedPath)
        header = pathDisplayName(selectedPath) .. " | Fama: " .. fame .. " | Tier " .. tier .. " - " .. tierName
    else
        topY = addSurvivorGuidePanel(cp, topY, txt("UI_TsT_Camila_Briefing", "Camila: complete as missoes de sobrevivente para firmar sua base e liberar todas as especializacoes."))
        header = (TsT.getPathById("survivor") or {}).nome or "Sobrevivente"
        header = header .. " | " .. txt("UI_TsT_Label_MissionSingular", "Missao") .. " " .. math.min(TsT.getSurvivorCompletedCount(pos) + 1, 10) .. "/10"
    end

    cp:addChild(ISLabel:new(12, topY + 8, 22, header, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_PANEL_TITLE, true))
    topY = topY + 40
    if pos.stage == "advanced" then
        topY = renderDailyMissionPanel(cp, pos, topY, selectedPath)
    end

    local missions = TsT.getAvailableMissions(pos, selectedPath)
    if #missions == 0 then
        local text = txt("UI_TsT_Label_NoMissionsAvailable", "Nenhuma missao disponivel.")
        if pos.stage == "advanced" then
            text = text .. " " .. txt("UI_TsT_Label_RaiseTierHint", "Ganhe fama nesta especializacao para liberar tiers maiores.")
        end
        cp:addChild(ISLabel:new(18, topY + 12, 18, text, 0.75, 0.75, 0.75, 1, FONT_BODY, true))
        return
    end

    local scroll = ISScrollingListBox:new(0, topY, cp:getWidth(), cp:getHeight() - (topY + 6))
    scroll:initialise()
    scroll.itemheight = STANDARD_ROW_H
    scroll.drawBorder = true
    scroll.borderColor = C_BORDER
    scroll.backgroundColor = { r = 0, g = 0, b = 0, a = 0.35 }
    scroll.doDrawItem = function(this, y, item, alt)
        local mission = item.item.mission
        local w = this:getWidth()
        renderMissionCard(this, mission, 0, y, w, item.height, { reserveButton = true, maxDescLines = 3, rewardY = 102, bgAlpha = alt and 0.08 or 0.10 })
        local btnX = w - MISSION_BUTTON_W - MISSION_BUTTON_PAD
        local btnY = y + math.floor((item.height - MISSION_BUTTON_H) / 2)
        this:drawRect(btnX, btnY, MISSION_BUTTON_W, MISSION_BUTTON_H, 1, 0.05, 0.30, 0.05)
        this:drawRectBorder(btnX, btnY, MISSION_BUTTON_W, MISSION_BUTTON_H, 1, 0.08, 0.65, 0.08)
        drawButtonTextCentered(this, txt("UI_TsT_Button_Accept", "ACEITAR"), btnX, btnY, MISSION_BUTTON_W, MISSION_BUTTON_H, FONT_BUTTON, 1, 1, 1, 1)
        return y + item.height
    end
    scroll.onMouseDown = function(this, x, y)
        local row = this:rowAt(x, y)
        if row == -1 then return end
        local btnX = this:getWidth() - MISSION_BUTTON_W - MISSION_BUTTON_PAD
        if x < btnX or x > btnX + MISSION_BUTTON_W then return end
        local item = this.items[row]
        if not item then return end
        local mission = item.item.mission
        if isClient() then sendClientCommand(player, "TsT", "acceptMission", { missionId = mission.id })
        else TsT.MissionManager.aceitarMissao(player, mission.id) end
    end
    cp:addChild(scroll)
    for _, mission in ipairs(missions) do scroll:addItem(TsT.getMissionTitle(mission), { mission = mission }) end
end
function TsT_MissionBoard:renderShop(cp, pos)
    if pos.stage ~= "advanced" then return end
    local player = getPlayer()
    -- One shared catalog, one global wallet, and a tier gate driven by the
    -- player's best specialization - so there is nothing to select here.
    local money = TsT.getMoney(pos)
    local currentTier, currentTierName = TsT.getBestTier(pos)
    local topY = 0
    cp:addChild(ISLabel:new(12, topY + 8, 22, txt("UI_TsT_MissionBoard_Tab_Shop", "Loja") .. " | Tier " .. currentTier .. " - " .. currentTierName .. " | Tampinhas: " .. money, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_PANEL_TITLE, true))
    topY = topY + 40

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

    local scroll = ISScrollingListBox:new(0, topY, cp:getWidth(), cp:getHeight() - topY - 6)
    scroll:initialise()
    scroll.itemheight = SHOP_ROW_H
    scroll.drawBorder = true
    scroll.borderColor = C_BORDER
    scroll.backgroundColor = { r = 0, g = 0, b = 0, a = 0.35 }
    scroll.doDrawItem = function(this, y, item, alt)
        local row = item.item
        local w = this:getWidth()
        if row.kind == "tier" then
            renderShopTierHeader(this, row, y, w, SHOP_TIER_HEADER_H, alt)
        else
            renderShopRow(this, row.shopItem, y, w, item.height, alt)
        end
        return y + item.height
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

        local btnX = this:getWidth() - MISSION_BUTTON_W - MISSION_BUTTON_PAD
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
    for _, row in ipairs(rows) do
        if row.kind == "tier" then
            scroll:addItem("Tier " .. tostring(row.tier), row)
        else
            scroll:addItem(row.shopItem.nome, row)
        end
    end
end

function TsT_MissionBoard:renderStatus(cp, pos)
    local y = 16
    local history = pos.recentHistory or {}
    if pos.stage == "survivor" then
        cp:addChild(ISLabel:new(16, y, 22, txt("UI_TsT_Label_SurvivorRoute", "Trajeto: Sobrevivente"), C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_PANEL_TITLE, true))
        y = y + 40
        local done = TsT.getSurvivorCompletedCount(pos)
        cp:addChild(ISLabel:new(16, y, 20, txt("UI_TsT_Label_CompletedMissions", "Missoes concluidas: ") .. done .. "/10", 0.85, 0.85, 0.85, 1, FONT_SECTION, true))
        y = y + 32
        y = addWrappedLabel(cp, txt("UI_TsT_Label_SurvivorNoEconomy", "Nesta etapa nao existem loja, tampinhas, fama, ranking ou evento. O foco e se estabelecer."), 16, y, cp:getWidth() - 32, 0.72, 0.72, 0.72, FONT_BODY)
        y = addWrappedLabel(cp, txt("UI_TsT_Label_SurvivorUnlockAll", "Ao concluir as 10 missoes voce libera TODAS as especializacoes de uma vez."), 16, y + 6, cp:getWidth() - 32, 0.72, 0.72, 0.72, FONT_BODY)
    else
        -- Every specialization progresses in parallel, so show them all with
        -- their own fame, tampinhas, tier and completion count.
        local focusPath = TsT.getFocusPath(pos)
        cp:addChild(ISLabel:new(16, y, 22, txt("UI_TsT_Label_AllSpecializations", "Especializacoes")
            .. " | " .. txt("UI_TsT_Label_TotalFame", "Fama total: ") .. TsT.getTotalFame(pos)
            .. " | Tampinhas: " .. TsT.getMoney(pos), C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_PANEL_TITLE, true))
        y = y + 34

        local totalByPath = {}
        for _, mission in ipairs(TsT.Missions or {}) do
            if mission.pathId ~= "survivor" then
                totalByPath[mission.pathId] = (totalByPath[mission.pathId] or 0) + 1
            end
        end

        for _, pathId in ipairs(TsT.AdvancedPathIds) do
            local path = TsT.getPathById(pathId)
            local cor = path and path.cor or C_BORDER
            local pathData = TsT.getAdvancedData(pos, pathId)
            local tier, tierName = TsT.getTierForPath(pos, pathId)
            local completed = 0
            for _, done in pairs(pathData and pathData.completedMissions or {}) do
                if done then completed = completed + 1 end
            end
            local isFocus = pathId == focusPath
            local name = pathDisplayName(pathId) .. (isFocus and " " .. txt("UI_TsT_Label_FocusTag", "[foco]") or "")
            cp:addChild(ISLabel:new(16, y, 18, name, cor.r, cor.g, cor.b, 1, FONT_SECTION, true))
            cp:addChild(ISLabel:new(200, y + 2, 18,
                "Tier " .. tier .. " - " .. tierName
                .. " | Fama: " .. (pathData and pathData.fame or 0)
                .. " | Missoes: " .. completed .. "/" .. (totalByPath[pathId] or 0),
                0.78, 0.78, 0.78, 1, FONT_BODY, true))
            y = y + 24
        end

        y = y + 8
        -- Focus is purely cosmetic now (it pre-selects tabs), so it is always
        -- offered and never resets anything.
        local btn = ISButton:new(16, y, 240, 34, txt("UI_TsT_Button_SetFocus", "DEFINIR FOCO"), self, function()
            if TsT_PathSelect then TsT_PathSelect:openPanel(true) end
        end)
        btn.backgroundColor = { r = 0.36, g = 0.22, b = 0.06, a = 1 }
        btn.borderColor = { r = 0.70, g = 0.45, b = 0.10, a = 1 }
        btn.font = FONT_BUTTON
        btn.tooltip = txt("UI_TsT_Tooltip_SetFocus",
            "O foco so decide qual especializacao aparece primeiro nas abas de Missoes, Loja, Ranking e Evento.\n" ..
            "Nao reseta fama, tampinhas ou missoes concluidas, e todas as especializacoes ja estao liberadas - trocar o foco e so um atalho de navegacao.")
        btn:initialise()
        cp:addChild(btn)
        y = y + 50
    end

    if #history > 0 then
        cp:addChild(ISLabel:new(16, y, 18, "Historico recente", C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_SECTION, true))
        y = y + 24
        for i = 1, math.min(#history, 6) do
            local entry = history[i]
            local line = historyKindLabel(entry.kind) .. ": " .. tostring(entry.title or "?")
            if entry.rewardText and entry.rewardText ~= "" then line = line .. " | " .. entry.rewardText end
            y = addWrappedLabel(cp, line, 20, y, cp:getWidth() - 36, 0.76, 0.76, 0.76, FONT_BODY)
        end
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
        cp:addChild(ISLabel:new(16, topY + 20, 18, "Carregando ranking...", 0.65, 0.65, 0.65, 1, FONT_BODY, true))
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
    cp:addChild(ISLabel:new(12, topY + 8, 22, header, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_PANEL_TITLE, true))

    local scrollY = topY + 40
    local pagerH = totalPages > 1 and 42 or 0
    local scroll = ISScrollingListBox:new(0, scrollY, cp:getWidth(), cp:getHeight() - scrollY - 6 - pagerH)
    scroll:initialise()
    scroll.itemheight = RANKING_ROW_H
    scroll.drawBorder = true
    scroll.borderColor = C_BORDER
    scroll.backgroundColor = { r = 0, g = 0, b = 0, a = 0.35 }
    scroll.doDrawItem = function(this, y, item, alt)
        local d = item.item
        renderRankingRow(this, d, y, this:getWidth(), item.height, alt)
        return y + item.height
    end
    cp:addChild(scroll)

    local startIndex = ((rankingPage - 1) * RANKING_PAGE_SIZE) + 1
    local endIndex = math.min(total, startIndex + RANKING_PAGE_SIZE - 1)
    for i = startIndex, endIndex do
        local entry = ranking[i]
        scroll:addItem(entry.username, { pos = i, username = entry.username, fame = entry.fame or 0 })
    end

    if totalPages > 1 then
        local pagerY = cp:getHeight() - 36
        local prevBtn = ISButton:new(12, pagerY, 112, 30, txt("UI_TsT_Button_PreviousPage", "ANTERIOR"), self, function()
            if rankingPage <= 1 then return end
            rankingPage = math.max(1, rankingPage - 1)
            if TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
        end)
        prevBtn.enable = rankingPage > 1
        prevBtn.backgroundColor = prevBtn.enable and { r = 0.14, g = 0.14, b = 0.18, a = 1 } or { r = 0.08, g = 0.08, b = 0.10, a = 1 }
        prevBtn.borderColor = prevBtn.enable and { r = 0.46, g = 0.46, b = 0.52, a = 1 } or { r = 0.24, g = 0.24, b = 0.28, a = 1 }
        prevBtn.font = FONT_BUTTON
        prevBtn:initialise()
        cp:addChild(prevBtn)

        local pageText = "Pagina " .. tostring(rankingPage) .. "/" .. tostring(totalPages) .. " | " .. tostring(total) .. " jogadores"
        cp:addChild(ISLabel:new(138, pagerY + 6, 18, pageText, 0.74, 0.74, 0.74, 1, FONT_BODY, true))

        local nextBtn = ISButton:new(cp:getWidth() - 124, pagerY, 112, 30, txt("UI_TsT_Button_NextPage", "PROXIMA"), self, function()
            if rankingPage >= totalPages then return end
            rankingPage = math.min(totalPages, rankingPage + 1)
            if TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
        end)
        nextBtn.enable = rankingPage < totalPages
        nextBtn.backgroundColor = nextBtn.enable and { r = 0.14, g = 0.14, b = 0.18, a = 1 } or { r = 0.08, g = 0.08, b = 0.10, a = 1 }
        nextBtn.borderColor = nextBtn.enable and { r = 0.46, g = 0.46, b = 0.52, a = 1 } or { r = 0.24, g = 0.24, b = 0.28, a = 1 }
        nextBtn.font = FONT_BUTTON
        nextBtn:initialise()
        cp:addChild(nextBtn)
    end
end

-- Renders the community event pool (TsT_EventManager.lua): title, reward
-- preview, contribution status/claim, contributor list and (if the current
-- cycle is still running) the progress/deposit/admin-reset block. Split out
-- of renderEvent so that function can gate this advanced-only system without
-- also gating the Desafio Global section below it (open to every stage).
-- Returns the y position just below everything it drew.
function TsT_MissionBoard:renderCommunityEvent(cp, y)
    local cache = eventCache
    if not cache or not cache.eventDef then
        cp:addChild(ISLabel:new(16, y, 18, "Carregando evento...", 0.65, 0.65, 0.65, 1, FONT_BODY, true))
        return y + 26
    end
    local eventDef = cache.eventDef or {}
    local progress = cache.progress or { kills = 0, items = {} }
    local remaining = cache.remaining or { kills = 0, items = {} }
    local rewards = eventDef.rewards or {}
    local contributors = cache.contributors or {}
    cp:addChild(ISLabel:new(12, y, 22, ellipsizeText(eventDef.title or txt("UI_TsT_Label_DefaultEventTitle", "Evento Global"), FONT_PANEL_TITLE, cp:getWidth() - 120), C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_PANEL_TITLE, true))
    if cache.poolSize and cache.poolIndex then
        cp:addChild(ISLabel:new(cp:getWidth() - 108, y + 4, 18, "Evento " .. tostring(cache.poolIndex) .. "/" .. tostring(cache.poolSize), 0.62, 0.62, 0.62, 1, FONT_BODY, true))
    end
    y = addWrappedLabel(cp, eventDef.description or "", 12, y + 32, cp:getWidth() - 24, 0.72, 0.72, 0.72, FONT_BODY) + 6

    cp:addChild(ISLabel:new(12, y, 18, "Preview da recompensa", C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_SECTION, true))
    y = y + 22
    cp:addChild(ISLabel:new(20, y, 18, eventRewardSummary(rewards), 0.85, 0.75, 0.25, 1, FONT_BODY, true))
    y = y + 22
    for _, item in ipairs(rewards.bonusItems or {}) do
        y = addIconTextRow(cp, item.type, rewardItemSummary(item), 20, y, cp:getWidth() - 40, C_GOLD, FONT_BODY)
    end

    cp:addChild(ISLabel:new(12, y, 18, cache.hasContributed and "Voce ja contribuiu neste ciclo." or "Voce ainda nao contribuiu neste ciclo.", cache.hasContributed and C_GREEN.r or C_ORANGE.r, cache.hasContributed and C_GREEN.g or C_ORANGE.g, cache.hasContributed and C_GREEN.b or C_ORANGE.b, 1, FONT_BODY, true))
    y = y + 22

    if cache.hasPendingReward then
        local claim = ISButton:new(12, y, 230, 34, "RESGATAR RECOMPENSA", self, function()
            local p = getPlayer()
            if not p then return end
            if isClient() then sendClientCommand(p, "TsT", "claimEventReward", {})
            else TsT.EventManager.claimEventReward(p) end
        end)
        claim.backgroundColor = { r = 0.08, g = 0.38, b = 0.08, a = 1 }
        claim.borderColor = { r = 0.10, g = 0.70, b = 0.10, a = 1 }
        claim.font = FONT_BUTTON
        claim:initialise()
        cp:addChild(claim)
        y = y + 42
    end

    cp:addChild(ISLabel:new(12, y, 18, "Contribuidores: " .. tostring(cache.contributorCount or #contributors), 0.75, 0.75, 0.75, 1, FONT_BODY, true))
    y = y + 20
    y = addWrappedLabel(cp, eventContributorsSummary(contributors), 20, y, cp:getWidth() - 36, 0.66, 0.66, 0.66, FONT_BODY) + 4

    if cache.completed then
        cp:addChild(ISLabel:new(12, y + 6, 20, txt("UI_TsT_Label_EventCompletedSoon", "Evento concluido. Proximo ciclo em breve."), C_GREEN.r, C_GREEN.g, C_GREEN.b, 1, FONT_SECTION, true))
        y = y + 30
        if (cache.cooldownRestante or 0) > 0 then
            cp:addChild(ISLabel:new(12, y, 18, "Reabre em: " .. formatCooldownTime(cache.cooldownRestante), 0.72, 0.72, 0.72, 1, FONT_BODY, true))
            y = y + 24
        end
        return y
    end

    cp:addChild(ISLabel:new(12, y, 18, "Progresso do evento", C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_SECTION, true))
    y = y + 24
    local goal = eventDef.goal or {}
    if goal.kills then
        cp:addChild(ISLabel:new(20, y, 18, "Kills do grupo: " .. (progress.kills or 0) .. "/" .. goal.kills .. " | Faltam: " .. (remaining.kills or 0), 1, 0.8, 0.2, 1, FONT_BODY, true))
        y = y + 24
    end
    local player = getPlayer()
    local deps = {}
    if goal.items then
        for _, req in ipairs(goal.items) do
            y = addIconTextRow(cp, req.name, TsT.getItemDisplayName(req.name) .. ": " .. ((progress.items and progress.items[req.name]) or 0) .. "/" .. req.count .. " | Faltam: " .. ((remaining.items and remaining.items[req.name]) or 0), 20, y, cp:getWidth() - 40, C_BORDER, FONT_BODY)
        end
    end
    if goal.items and #goal.items > 0 then
        local btn = ISButton:new(12, y + 8, 230, 34, txt("UI_TsT_Button_DepositItems", "DEPOSITAR ITENS"), self, function()
            local p = getPlayer()
            if not p then return end
            local inv = p:getInventory()
            deps = {}
            for _, req in ipairs(goal.items or {}) do
                local count = TsT.getItemCount(inv, req.name)
                if count > 0 then table.insert(deps, { name = req.name, count = count }) end
            end
            if #deps == 0 then halo(p, txt("UI_TsT_Validation_NoEventItemsInInventory", "Voce nao tem itens do evento."), 255, 150, 50); return end
            if isClient() then sendClientCommand(p, "TsT", "depositEventItems", { depositos = deps })
            else TsT.EventManager.depositarItens(p, deps) end
        end)
        btn.backgroundColor = { r = 0.05, g = 0.30, b = 0.55, a = 1 }
        btn.borderColor = { r = 0.10, g = 0.60, b = 0.90, a = 1 }
        btn.font = FONT_BUTTON
        btn:initialise()
        cp:addChild(btn)
    end

    local access = player and player:getAccessLevel() or ""
    if access == "admin" or access == "moderator" then
        local reset = ISButton:new(cp:getWidth() - 170, y + 8, 150, 34, "RESETAR EVENTO", self, function()
            if isClient() then sendClientCommand(player, "TsT", "resetEvent", {})
            else TsT.EventManager.resetarEvento(false) end
        end)
        reset.backgroundColor = { r = 0.45, g = 0.08, b = 0.06, a = 1 }
        reset.borderColor = { r = 0.80, g = 0.10, b = 0.08, a = 1 }
        reset:initialise()
        cp:addChild(reset)
    end
    y = y + 50
    return y
end

-- Renders the "Desafio Global" (TsT_WeekendEvent.lua) pending-reward claim,
-- if any. A fully separate manual-claim system (own admin tab, own ModData
-- store) surfaced here because this is where players already look to redeem
-- event prizes. Unlike the community event above, this challenge is open to
-- every stage - not just "advanced" - so renderEvent calls this regardless
-- of pos.stage, and it stays visible even after the Desafio Global itself
-- was stopped/reset, since the reward is queued per-contributor rather than
-- tied to a live cycle. Returns the y position just below what it drew (or
-- the same y, unchanged, if there is nothing to claim).
function TsT_MissionBoard:renderWeekendReward(cp, y)
    if not weekendCache or not weekendCache.hasPendingReward then return y end

    y = y + 10
    cp:addChild(ISLabel:new(12, y, 20, "Desafio Global: " .. tostring(weekendCache.pendingRewardTitle or "premiacao"), C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_SECTION, true))
    y = y + 24
    for _, item in ipairs(weekendCache.pendingRewardItems or {}) do
        y = addIconTextRow(cp, item.type, TsT.getItemDisplayName(item.type) .. " x" .. tostring(item.count or 1), 20, y, cp:getWidth() - 40, C_GOLD, FONT_BODY)
    end

    -- Claim deadline. The seconds come from the server on the per-player Sync
    -- this tab requests every time it is opened, so the number is fresh on
    -- open and simply static while the panel sits there - no client-side clock
    -- that could drift past a window the server still considers open.
    local left = tonumber(weekendCache.pendingRewardTimeLeft)
    local windowHours = tostring(weekendCache.claimWindowHours or 48)
    if left then
        local urgent = left < 6 * 3600
        local color = urgent and C_ORANGE or C_GREEN
        cp:addChild(ISLabel:new(12, y + 2, 18, "Prazo para resgatar: " .. formatClaimTimeLeft(left) ..
            " (evento encerrado)", color.r, color.g, color.b, 1, FONT_BODY, true))
    else
        cp:addChild(ISLabel:new(12, y + 2, 18, "Disponivel ate " .. windowHours .. "h depois que o evento for encerrado.",
            0.72, 0.72, 0.72, 1, FONT_BODY, true))
    end
    y = y + 22

    local claimWeekend = ISButton:new(12, y + 6, 230, 34, "RESGATAR PREMIACAO", self, function()
        local p = getPlayer()
        if not p then return end
        if isClient() then sendClientCommand(p, "TsT_Weekend", "ClaimReward", {}) end
    end)
    claimWeekend.backgroundColor = { r = 0.08, g = 0.38, b = 0.08, a = 1 }
    claimWeekend.borderColor = { r = 0.10, g = 0.70, b = 0.10, a = 1 }
    claimWeekend.font = FONT_BUTTON
    claimWeekend:initialise()
    cp:addChild(claimWeekend)
    y = y + 44
    return y
end

-- Renders the "Pesca Global" (TsT_FishingEvent.lua) pending-reward claim, if
-- any. Straight clone of renderWeekendReward above, module "TsT_Fishing"
-- instead of "TsT_Weekend" - see that method for the full reasoning (open to
-- every stage, survives the cycle being stopped/reset, own claim window).
function TsT_MissionBoard:renderFishingReward(cp, y)
    if not fishingCache or not fishingCache.hasPendingReward then return y end

    y = y + 10
    cp:addChild(ISLabel:new(12, y, 20, "Pesca Global: " .. tostring(fishingCache.pendingRewardTitle or "premiacao"), C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_SECTION, true))
    y = y + 24
    for _, item in ipairs(fishingCache.pendingRewardItems or {}) do
        y = addIconTextRow(cp, item.type, TsT.getItemDisplayName(item.type) .. " x" .. tostring(item.count or 1), 20, y, cp:getWidth() - 40, C_GOLD, FONT_BODY)
    end

    local left = tonumber(fishingCache.pendingRewardTimeLeft)
    local windowHours = tostring(fishingCache.claimWindowHours or 48)
    if left then
        local urgent = left < 6 * 3600
        local color = urgent and C_ORANGE or C_GREEN
        cp:addChild(ISLabel:new(12, y + 2, 18, "Prazo para resgatar: " .. formatClaimTimeLeft(left) ..
            " (torneio encerrado)", color.r, color.g, color.b, 1, FONT_BODY, true))
    else
        cp:addChild(ISLabel:new(12, y + 2, 18, "Disponivel ate " .. windowHours .. "h depois que o torneio for encerrado.",
            0.72, 0.72, 0.72, 1, FONT_BODY, true))
    end
    y = y + 22

    local claimFishing = ISButton:new(12, y + 6, 230, 34, "RESGATAR PREMIACAO", self, function()
        local p = getPlayer()
        if not p then return end
        if isClient() then sendClientCommand(p, "TsT_Fishing", "ClaimReward", {}) end
    end)
    claimFishing.backgroundColor = { r = 0.08, g = 0.38, b = 0.08, a = 1 }
    claimFishing.borderColor = { r = 0.10, g = 0.70, b = 0.10, a = 1 }
    claimFishing.font = FONT_BUTTON
    claimFishing:initialise()
    cp:addChild(claimFishing)
    y = y + 44
    return y
end

function TsT_MissionBoard:renderEvent(cp, pos)
    local y = 12
    if pos.stage == "advanced" then
        y = self:renderCommunityEvent(cp, y)
    else
        cp:addChild(ISLabel:new(16, y, 18, "O evento da faccao libera apos o trajeto de Sobrevivente.", 0.65, 0.65, 0.65, 1, FONT_BODY, true))
        y = y + 26
    end

    -- Desafio Global and Pesca Global are both open to every stage, so these
    -- always run - even for a survivor-stage player who contributed before
    -- finishing their own path.
    y = self:renderWeekendReward(cp, y)
    self:renderFishingReward(cp, y)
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


