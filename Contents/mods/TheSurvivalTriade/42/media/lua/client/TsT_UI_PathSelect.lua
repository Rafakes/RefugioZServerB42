-- ============================================================
-- TsT_UI_PathSelect.lua - Advanced path selection
-- Mod: The Survival Triade | Build 42
-- ============================================================

require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "ISUI/ISPanel"
require "TsT_UI_Style"

local S = TsT_Style

TsT_PathSelect = S.WindowBase:derive("TsT_PathSelect")
TsT_PathSelect.instance = nil

local PANEL_W = 860
local PANEL_H = 560
local selectedPathId = nil
local changeMode = false

function TsT_PathSelect:new(x, y, w, h)
    return S.newWindow(self, x, y, w, h, "Definir foco de especializacao")
end

local function centeredLabel(parent, text, y, r, g, b, font)
    local tm = getTextManager()
    font = font or S.font.body
    local w = tm:MeasureStringX(font, text)
    local lbl = ISLabel:new(math.floor((parent:getWidth() - w) / 2), y, 18, text, r, g, b, 1, font, true)
    parent:addChild(lbl)
end

local function fitText(text, font, maxWidth)
    text = tostring(text or "")
    font = font or S.font.body
    local tm = getTextManager()
    if tm:MeasureStringX(font, text) <= maxWidth then return text end
    local suffix = "..."
    while #text > 0 and tm:MeasureStringX(font, text .. suffix) > maxWidth do
        text = text:sub(1, #text - 1)
    end
    return text .. suffix
end

function TsT_PathSelect:createChildren()
    S.baseCreateChildren(self)
    -- Below the (taller) title bar of the kit window.
    local dy = S.kit and 10 or 0
    -- Specializations are no longer exclusive: all five are already unlocked
    -- and progress in parallel. This only sets which one the UI pre-selects,
    -- and switching it costs nothing.
    centeredLabel(self, "Todas as especializacoes ja estao liberadas. O foco apenas define qual aparece primeiro.", 30 + dy, S.c.text.r, S.c.text.g, S.c.text.b, S.font.body)
    centeredLabel(self, "Trocar o foco NAO reinicia fama, tampinhas ou missoes concluidas.", 48 + dy, S.c.muted.r, S.c.muted.g, S.c.muted.b, S.font.body)

    local margin = 14
    local gap = 10
    local rowGap = 12
    local cols = 3
    local cardW = math.floor((self:getWidth() - margin * 2 - gap * (cols - 1)) / cols)
    local cardH = 178
    local cardY = 70 + dy

    self.cards = {}
    for i, pathId in ipairs(TsT.AdvancedPathIds) do
        local path = TsT.getPathById(pathId)
        local row = math.floor((i - 1) / cols)
        local col = (i - 1) % cols
        local colsInRow = math.min(cols, #TsT.AdvancedPathIds - (row * cols))
        local rowW = colsInRow * cardW + math.max(0, colsInRow - 1) * gap
        local x = math.floor((self:getWidth() - rowW) / 2) + col * (cardW + gap)
        local y = cardY + row * (cardH + rowGap)
        self:createCard(path, x, y, cardW, cardH)
    end

    local btnW = 230
    local btn = S.button(math.floor((self:getWidth() - btnW) / 2), self:getHeight() - 60, btnW, 36, "DEFINIR FOCO", self, TsT_PathSelect.onConfirm, { kind = "primary", icon = "check" })
    btn:initialise()
    self:addChild(btn)
end

function TsT_PathSelect:createCard(path, x, y, w, h)
    local cor = path.cor or { r = 0.5, g = 0.5, b = 0.5, a = 1 }
    local card = ISPanel:new(x, y, w, h)
    card.backgroundColor = { r = 0.10, g = 0.10, b = 0.12, a = 1 }
    card.borderColor = { r = 0.25, g = 0.25, b = 0.25, a = 1 }
    if S.kit then
        -- Rounded card of the kit; the selection outline is drawn in the path colour.
        card.background = false
        card.borderColor = { r = 0, g = 0, b = 0, a = 0 }
        card.prerender = function(self)
            S.frame(self, 0, 0, self.width, self.height)
            if self.tstSelected then S.outline(self, 0, 0, self.width, self.height, cor) end
        end
    end
    card.pathId = path.id
    card:initialise()
    self:addChild(card)

    local bar = S.kit and ISPanel:new(8, 6, w - 16, 4) or ISPanel:new(0, 0, w, 5)
    bar.backgroundColor = cor
    bar.borderColor = cor
    bar:initialise()
    card:addChild(bar)

    local tm = getTextManager()
    local title = fitText(path.nome, S.font.title, w - 20)
    local titleW = tm:MeasureStringX(S.font.title, title)
    card:addChild(ISLabel:new(math.floor((w - titleW) / 2), 18, 20, title, cor.r, cor.g, cor.b, 1, S.font.title, true))
    local focus = fitText("[" .. path.foco .. "]", S.font.body, w - 22)
    local focusW = tm:MeasureStringX(S.font.body, focus)
    card:addChild(ISLabel:new(math.floor((w - focusW) / 2), 43, 16, focus, S.c.muted.r, S.c.muted.g, S.c.muted.b, 1, S.font.body, true))

    local yText = 68
    local line = ""
    local descLines = 0
    for word in path.descricao:gmatch("%S+") do
        local test = line == "" and word or (line .. " " .. word)
        if tm:MeasureStringX(S.font.body, test) <= w - 22 then
            line = test
        else
            descLines = descLines + 1
            if descLines <= 4 then
                card:addChild(ISLabel:new(12, yText, 16, fitText(line, S.font.body, w - 22), S.c.muted.r, S.c.muted.g, S.c.muted.b, 1, S.font.body, true))
            end
            yText = yText + 18
            line = word
        end
    end
    if line ~= "" and descLines < 4 then card:addChild(ISLabel:new(12, yText, 16, fitText(line, S.font.body, w - 22), S.c.muted.r, S.c.muted.g, S.c.muted.b, 1, S.font.body, true)) end

    local btn = S.button(8, h - 40, w - 16, 30, "SELECIONAR", self, function()
        selectedPathId = path.id
        if TsT_PathSelect.instance then TsT_PathSelect.instance:updateSelection() end
    end)
    S.tabButton(btn, cor, false)
    btn:initialise()
    card:addChild(btn)
    self.cards[path.id] = { panel = card, button = btn, color = cor }
end

function TsT_PathSelect:updateSelection()
    for pathId, data in pairs(self.cards or {}) do
        local selected = pathId == selectedPathId
        data.panel.tstSelected = selected
        S.tabButton(data.button, data.color, selected)
        if not S.kit then
            data.panel.borderColor = selected and data.color or { r = 0.25, g = 0.25, b = 0.25, a = 1 }
        end
    end
end

function TsT_PathSelect:onConfirm()
    if not selectedPathId then
        local player = getPlayer()
        if player and player.HaloText then player:HaloText("Selecione uma especializacao.", 255, 150, 50) end
        return
    end
    local player = getPlayer()
    if not player then return end
    -- Both commands now just set the focus; changeMode only reflects whether a
    -- focus already existed.
    local command = changeMode and "changeAdvancedPath" or "chooseAdvancedPath"
    if isClient() then
        sendClientCommand(player, "TsT", command, { pathId = selectedPathId })
    else
        if changeMode then TsT.ProgressionManager.changeAdvancedPath(player, selectedPathId)
        else TsT.ProgressionManager.chooseAdvancedPath(player, selectedPathId) end
    end
end

function TsT_PathSelect:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    TsT_PathSelect.instance = nil
    selectedPathId = nil
end

function TsT_PathSelect:openPanel(asChangeMode)
    changeMode = asChangeMode == true
    if TsT_PathSelect.instance and TsT_PathSelect.instance.javaObject then
        TsT_PathSelect.instance:removeFromUIManager()
        TsT_PathSelect.instance = nil
    end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local ui = TsT_PathSelect:new(math.floor((sw - PANEL_W) / 2), math.floor((sh - PANEL_H) / 2), PANEL_W, PANEL_H)
    ui:initialise()
    ui:addToUIManager()
    TsT_PathSelect.instance = ui
    selectedPathId = nil
end
