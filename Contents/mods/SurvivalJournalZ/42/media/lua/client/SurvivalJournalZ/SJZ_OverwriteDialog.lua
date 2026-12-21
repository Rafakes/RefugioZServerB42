-- Survival Journal Z: aviso de ATENCAO antes de gravar por cima de um diario
-- que guarda mais do que o personagem tem agora.
--
-- Quem decide se o aviso aparece e o servidor (SJZ_Server.lua, beginAction):
-- sem o aceite dele a gravacao nem comeca. Esta janela so mostra o que vai ser
-- perdido e devolve a resposta.
--
-- Deriva de ISModalDialog para herdar clique, joypad e foco, e a skin do
-- RZ_UIKit quando o kit esta ativo. Funciona tambem sem o kit.

require "ISUI/ISModalDialog"
require "SurvivalJournalZ/SJZ_Shared"
require "SurvivalJournalZ/SJZ_UIText"

local SJZ = SurvivalJournalZ
local Text = SJZ.UIText
local floor, max, min = math.floor, math.max, math.min

SJZ_OverwriteDialog = ISModalDialog:derive("SJZ_OverwriteDialog")
local Dialog = SJZ_OverwriteDialog

local WIDTH = 560
local PAD = 20
local GAP = 12
local ICON = 24

-- Cores da janela classica (sem o kit); com o kit valem os tokens dele.
local PLAIN = {
    text = { r = 0.94, g = 0.94, b = 0.95 },
    label = { r = 0.72, g = 0.72, b = 0.75 },
    warn = { r = 0.95, g = 0.78, b = 0.25 },
    bad = { r = 0.95, g = 0.28, b = 0.26 },
}

local function tr(key, ...)
    return getText("UI_SurvivalJournalZ_" .. key, ...)
end

local function color(name)
    local tokens = Text.hasKit() and RZUI.T.color or PLAIN
    return tokens[name]
end

local function fontH(font)
    return getTextManager():getFontHeight(font)
end

local function textW(font, text)
    return getTextManager():MeasureStringX(font, text)
end

local function levelText(level, xp)
    return tr("Overwrite_Level", tostring(level or 0), Text.formatNumber(xp))
end

-- Monta tudo que vai ser desenhado, ja com as posicoes: a altura da janela sai
-- daqui, entao nada fica por cima dos botoes com fonte grande ou texto longo.
local function buildLayout(info, width)
    local small, medium = UIFont.Small, UIFont.Medium
    local lineH = fontH(small) + 2
    local inner = width - 2 * PAD
    local ops = {}
    local y = PAD

    local function line(text, x, colorName, font)
        ops[#ops + 1] = { text = text, x = x, y = y, color = colorName, font = font or small }
    end
    local function paragraph(text, colorName)
        for _, part in ipairs(Text.wrapLines(text, inner, small)) do
            line(part, PAD, colorName)
            y = y + lineH
        end
        y = y + GAP
    end

    local title = tr("Overwrite_Title")
    local titleY, titleH = y, max(ICON, fontH(medium))
    y = titleY + floor((titleH - fontH(medium)) / 2)
    line(title, floor((width - textW(medium, title)) / 2), "bad", medium)
    y = titleY + titleH + GAP

    paragraph(tr("Overwrite_Intro"), "text")
    if info.canRecover then paragraph(tr("Overwrite_NotRead"), "warn") end

    local rows = info.skills or {}
    if #rows > 0 then
        local colSaved = PAD + floor(inner * 0.40)
        local colNow = PAD + floor(inner * 0.71)
        line(tr("ColSkill"), PAD, "label")
        line(tr("Overwrite_ColSaved"), colSaved, "label")
        line(tr("Overwrite_ColNow"), colNow, "label")
        y = y + lineH + 2
        for _, row in ipairs(rows) do
            local perk = SJZ.getPerkById(row.id)
            line(perk and tostring(perk:getName()) or tostring(row.id), PAD, "text")
            line(levelText(row.savedLevel, row.savedXP), colSaved, "text")
            line(levelText(row.newLevel, row.newXP), colNow, "bad")
            y = y + lineH
        end
        local hidden = (tonumber(info.skillCount) or 0) - #rows
        if hidden > 0 then
            line(tr("Overwrite_More", tostring(hidden)), PAD, "label")
            y = y + lineH
        end
        y = y + GAP
    end
    if (tonumber(info.recipeCount) or 0) > 0 then
        paragraph(tr("Overwrite_Recipes", tostring(info.recipeCount)), "bad")
    end
    paragraph(tr("Overwrite_Question"), "text")

    return ops, y, titleY + floor((titleH - ICON) / 2), textW(medium, title)
end

function Dialog:initialise()
    ISModalDialog.initialise(self)
    -- "Cancelar" e a escolha segura; gravar por cima e a acao destrutiva.
    local gap = 10
    self.yes:setTitle(tr("Overwrite_Accept"))
    self.no:setTitle(tr("Overwrite_Cancel"))
    if self.yes.enableCancelColor then self.yes:enableCancelColor() end
    if self.no.enableAcceptColor then self.no:enableAcceptColor() end
    -- Lidos so pelos botoes do kit (RZUI.SkinButton).
    self.yes.kind, self.yes.iconName = "danger", "warning"
    self.no.kind, self.no.iconName = "primary", "close"
    local buttonW = max(textW(UIFont.Small, self.yes.title), textW(UIFont.Small, self.no.title)) + 60
    buttonW = min(buttonW, floor((self.width - 2 * PAD - gap) / 2))
    self.yes:setWidth(buttonW)
    self.no:setWidth(buttonW)
    self.yes:setX(floor((self.width - gap) / 2) - buttonW)
    self.no:setX(floor((self.width + gap) / 2))
end

function Dialog:prerender()
    ISModalDialog.prerender(self) -- so o fundo: self.text e vazio
    if Text.hasKit() then
        local iconX = floor((self.width - self.titleW) / 2) - ICON - 8
        RZUI.Icons.draw(self, "warning", iconX, self.iconY, ICON, "bad")
        RZUI.Icons.draw(self, "warning", self.width - iconX - ICON, self.iconY, ICON, "bad")
    end
    for _, op in ipairs(self.layoutOps) do
        local c = color(op.color)
        self:drawText(op.text, op.x, op.y, c.r, c.g, c.b, 1, op.font)
    end
end

function Dialog:destroy()
    if Dialog.instance == self then Dialog.instance = nil end
    ISModalDialog.destroy(self)
end

--- Mostra o aviso. onAnswer(accepted) roda uma vez, com true so no aceite.
function Dialog.open(player, info, onAnswer)
    if Dialog.instance then Dialog.instance:destroy() end
    local playerNum = player:getPlayerNum()
    local screenW, screenH = getCore():getScreenWidth(), getCore():getScreenHeight()
    local width = min(WIDTH + max(0, fontH(UIFont.Small) - 16) * 20, screenW - 40)
    local ops, contentBottom, iconY, titleW = buildLayout(info, width)
    local height = contentBottom + fontH(UIFont.Small) + 6 + 12

    local o = ISModalDialog.new(Dialog, max(1, floor((screenW - width) / 2)), max(1, floor((screenH - height) / 2)),
        width, height, "", true, nil, function(_, button) onAnswer(button.internal == "YES") end, playerNum)
    o.layoutOps, o.iconY, o.titleW = ops, iconY, titleW
    o:initialise()
    o:addToUIManager()
    o:bringToTop()
    Dialog.instance = o

    local window = SJZ.UI and SJZ.UI.instance
    if window and window.joyfocus then
        o.prevFocus = window
        setJoypadFocus(playerNum, o)
    end
    return o
end

return Dialog
