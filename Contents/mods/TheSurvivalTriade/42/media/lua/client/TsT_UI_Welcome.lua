-- ============================================================
-- TsT_UI_Welcome.lua - First click onboarding window
-- Mod: The Survival Triade | Build 42
-- ============================================================

require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "ISUI/ISPanel"
require "TsT_UI_Style"

local S = TsT_Style

TsT_Welcome = S.WindowBase:derive("TsT_Welcome")
TsT_Welcome.instance = nil

local WELCOME_W = 760
local WELCOME_H = 390
local CAMILA_TEXTURE_PATH = "media/ui/TsT/Camila.png"
local camilaTexture = nil

local function txt(key, fallback)
    if getText and key then
        local value = getText(key)
        if value and value ~= "" and value ~= key then return value end
    end
    return fallback
end

local function wrapText(text, maxW, font)
    font = font or UIFont.Small
    local tm = getTextManager()
    local lines = {}
    local line = ""
    for word in tostring(text or ""):gmatch("%S+") do
        local test = line == "" and word or (line .. " " .. word)
        if tm:MeasureStringX(font, test) <= maxW then
            line = test
        else
            if line ~= "" then table.insert(lines, line) end
            line = word
        end
    end
    if line ~= "" then table.insert(lines, line) end
    return lines
end

local function addWrappedLabel(panel, text, x, y, maxW, r, g, b, font)
    for _, line in ipairs(wrapText(text, maxW, font)) do
        local lbl = ISLabel:new(x, y, 18, line, r, g, b, 1, font or UIFont.Small, true)
        panel:addChild(lbl)
        y = y + 20
    end
    return y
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

local function createCamilaPortrait(parent, x, y, w, h)
    local panel = ISPanel:new(x, y, w, h)
    panel.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    panel.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    panel.render = function(self)
        S.quiet(self, 0, 0, self:getWidth(), self:getHeight())
        local tex = getCamilaTexture()
        if tex then
            drawTextureAspectFit(self, tex, 3, 3, self:getWidth() - 6, self:getHeight() - 6, 1)
        else
            self:drawTextCentre("CAMILA", math.floor(self:getWidth() / 2), math.floor(self:getHeight() / 2) - 8, S.c.muted.r, S.c.muted.g, S.c.muted.b, 1, S.font.body)
        end
    end
    panel:initialise()
    parent:addChild(panel)
end

function TsT_Welcome:new(x, y, w, h)
    return S.newWindow(self, x, y, w, h, txt("UI_TsT_Welcome_Title", "Bem-vindo ao Survival Triade"))
end

function TsT_Welcome:createChildren()
    S.baseCreateChildren(self)

    local pad = 20
    local portraitW = 210
    local portraitH = portraitW
    local contentX = pad + portraitW + 20
    local contentW = self:getWidth() - contentX - pad

    createCamilaPortrait(self, pad, 50, portraitW, portraitH)

    local y = 54
    self:addChild(ISLabel:new(contentX, y, 22, txt("UI_TsT_Welcome_Camila_Name", "Camila | Guia de Sobrevivencia"), S.c.title.r, S.c.title.g, S.c.title.b, 1, S.font.title, true))
    y = y + 30
    y = addWrappedLabel(self,
        txt("UI_TsT_Welcome_Camila_Intro", "Bem-vindo ao abrigo. Antes de sonhar com especializacoes, prove que consegue se manter vivo no basico."),
        contentX, y, contentW, S.c.text.r, S.c.text.g, S.c.text.b, S.font.body)
    y = y + 8
    y = addWrappedLabel(self,
        txt("UI_TsT_Welcome_Camila_Step", "Siga minhas 10 missoes de Sobrevivente: organizacao, recursos, seguranca e rotina. Essa e sua prova inicial."),
        contentX, y, contentW, S.c.muted.r, S.c.muted.g, S.c.muted.b, S.font.body)
    y = y + 8
    y = addWrappedLabel(self,
        txt("UI_TsT_Welcome_Camila_NoEconomy", "Sem loja, tampinhas ou fama por enquanto. So disciplina, execucao e progresso real."),
        contentX, y, contentW, S.c.gold.r, S.c.gold.g, S.c.gold.b, S.font.body)
    y = y + 10
    addWrappedLabel(self,
        txt("UI_TsT_Welcome_Camila_Motto", "Quando concluir o trajeto, TODAS as especializacoes sao liberadas de uma vez."),
        contentX, y, contentW, S.c.muted.r, S.c.muted.g, S.c.muted.b, S.font.body)

    local btnW = 210
    local btn = S.button(math.floor((self:getWidth() - btnW) / 2), self:getHeight() - 62, btnW, 36, txt("UI_TsT_Button_Start", "COMECAR"), self, TsT_Welcome.onStart, { kind = "primary", icon = "check" })
    btn:initialise()
    self:addChild(btn)
end

function TsT_Welcome:onStart()
    local player = getPlayer()
    if not player then return end
    if isClient() then
        sendClientCommand(player, "TsT", "markWelcomeSeen", {})
    else
        TsT.ProgressionManager.markWelcomeSeen(player)
    end
end

function TsT_Welcome:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    TsT_Welcome.instance = nil
end

function TsT_Welcome:openPanel()
    if TsT_Welcome.instance and TsT_Welcome.instance.javaObject then
        TsT_Welcome.instance:setVisible(true)
        return
    end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local ui = TsT_Welcome:new(math.floor((sw - WELCOME_W) / 2), math.floor((sh - WELCOME_H) / 2), WELCOME_W, WELCOME_H)
    ui:initialise()
    ui:addToUIManager()
    TsT_Welcome.instance = ui
end
