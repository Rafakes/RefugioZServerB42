-- ============================================================
-- TsT_UI_PathSelect.lua - Advanced path selection
-- Mod: The Survival Triade | Build 42
-- ============================================================

require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "ISUI/ISPanel"

TsT_PathSelect = ISCollapsableWindow:derive("TsT_PathSelect")
TsT_PathSelect.instance = nil

local PANEL_W = 860
local PANEL_H = 560
local selectedPathId = nil
local changeMode = false

function TsT_PathSelect:new(x, y, w, h)
    local o = ISCollapsableWindow:new(x, y, w, h)
    setmetatable(o, self)
    self.__index = self
    o.title = "Definir foco de especializacao"
    o.resizable = false
    o.backgroundColor = { r = 0.07, g = 0.07, b = 0.09, a = 0.97 }
    o.borderColor = { r = 0.45, g = 0.40, b = 0.25, a = 1 }
    return o
end

local function centeredLabel(parent, text, y, r, g, b, font)
    local tm = getTextManager()
    font = font or UIFont.Small
    local w = tm:MeasureStringX(font, text)
    local lbl = ISLabel:new(math.floor((parent:getWidth() - w) / 2), y, 18, text, r, g, b, 1, font, true)
    parent:addChild(lbl)
end

local function fitText(text, font, maxWidth)
    text = tostring(text or "")
    font = font or UIFont.Small
    local tm = getTextManager()
    if tm:MeasureStringX(font, text) <= maxWidth then return text end
    local suffix = "..."
    while #text > 0 and tm:MeasureStringX(font, text .. suffix) > maxWidth do
        text = text:sub(1, #text - 1)
    end
    return text .. suffix
end

function TsT_PathSelect:createChildren()
    ISCollapsableWindow.createChildren(self)
    -- Specializations are no longer exclusive: all five are already unlocked
    -- and progress in parallel. This only sets which one the UI pre-selects,
    -- and switching it costs nothing.
    centeredLabel(self, "Todas as especializacoes ja estao liberadas. O foco apenas define qual aparece primeiro.", 30, 0.75, 0.75, 0.70, UIFont.Small)
    centeredLabel(self, "Trocar o foco NAO reinicia fama, tampinhas ou missoes concluidas.", 48, 0.55, 0.75, 0.55, UIFont.Small)

    local margin = 14
    local gap = 10
    local rowGap = 12
    local cols = 3
    local cardW = math.floor((self:getWidth() - margin * 2 - gap * (cols - 1)) / cols)
    local cardH = 178
    local cardY = 70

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
    local btn = ISButton:new(math.floor((self:getWidth() - btnW) / 2), self:getHeight() - 60, btnW, 36, "DEFINIR FOCO", self, TsT_PathSelect.onConfirm)
    btn.backgroundColor = { r = 0.12, g = 0.45, b = 0.12, a = 1 }
    btn.borderColor = { r = 0.20, g = 0.75, b = 0.20, a = 1 }
    btn:initialise()
    self:addChild(btn)
end

function TsT_PathSelect:createCard(path, x, y, w, h)
    local cor = path.cor or { r = 0.5, g = 0.5, b = 0.5, a = 1 }
    local card = ISPanel:new(x, y, w, h)
    card.backgroundColor = { r = 0.10, g = 0.10, b = 0.12, a = 1 }
    card.borderColor = { r = 0.25, g = 0.25, b = 0.25, a = 1 }
    card.pathId = path.id
    card:initialise()
    self:addChild(card)

    local bar = ISPanel:new(0, 0, w, 5)
    bar.backgroundColor = cor
    bar.borderColor = cor
    bar:initialise()
    card:addChild(bar)

    local tm = getTextManager()
    local title = fitText(path.nome, UIFont.Medium, w - 20)
    local titleW = tm:MeasureStringX(UIFont.Medium, title)
    card:addChild(ISLabel:new(math.floor((w - titleW) / 2), 18, 20, title, cor.r, cor.g, cor.b, 1, UIFont.Medium, true))
    local focus = fitText("[" .. path.foco .. "]", UIFont.Small, w - 22)
    local focusW = tm:MeasureStringX(UIFont.Small, focus)
    card:addChild(ISLabel:new(math.floor((w - focusW) / 2), 43, 16, focus, 0.70, 0.70, 0.70, 1, UIFont.Small, true))

    local yText = 68
    local line = ""
    local descLines = 0
    for word in path.descricao:gmatch("%S+") do
        local test = line == "" and word or (line .. " " .. word)
        if tm:MeasureStringX(UIFont.Small, test) <= w - 22 then
            line = test
        else
            descLines = descLines + 1
            if descLines <= 4 then
                card:addChild(ISLabel:new(12, yText, 16, fitText(line, UIFont.Small, w - 22), 0.72, 0.72, 0.72, 1, UIFont.Small, true))
            end
            yText = yText + 18
            line = word
        end
    end
    if line ~= "" and descLines < 4 then card:addChild(ISLabel:new(12, yText, 16, fitText(line, UIFont.Small, w - 22), 0.72, 0.72, 0.72, 1, UIFont.Small, true)) end

    local btn = ISButton:new(8, h - 40, w - 16, 30, "SELECIONAR", self, function()
        selectedPathId = path.id
        if TsT_PathSelect.instance then TsT_PathSelect.instance:updateSelection() end
    end)
    btn.backgroundColor = { r = cor.r * 0.18, g = cor.g * 0.18, b = cor.b * 0.18, a = 1 }
    btn.borderColor = { r = cor.r * 0.45, g = cor.g * 0.45, b = cor.b * 0.45, a = 1 }
    btn:initialise()
    card:addChild(btn)
    self.cards[path.id] = { panel = card, button = btn, color = cor }
end

function TsT_PathSelect:updateSelection()
    for pathId, data in pairs(self.cards or {}) do
        if pathId == selectedPathId then
            data.panel.borderColor = data.color
            data.button.backgroundColor = { r = data.color.r * 0.55, g = data.color.g * 0.55, b = data.color.b * 0.55, a = 1 }
        else
            data.panel.borderColor = { r = 0.25, g = 0.25, b = 0.25, a = 1 }
            data.button.backgroundColor = { r = data.color.r * 0.18, g = data.color.g * 0.18, b = data.color.b * 0.18, a = 1 }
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
