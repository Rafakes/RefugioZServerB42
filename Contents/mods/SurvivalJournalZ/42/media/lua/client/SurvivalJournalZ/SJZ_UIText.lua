-- Survival Journal Z: contas e textos da janela, sem desenho.
--
-- Usado pela janela do RZ_UIKit (SJZ_UI.lua) e pela janela classica de
-- reserva (SJZ_UI_Classic.lua, usada so quando o kit nao esta ativo).
-- Tambem decide qual das duas existe: SJZ.UIText.hasKit().

require "SurvivalJournalZ/SJZ_Shared"

SurvivalJournalZ.UIText = SurvivalJournalZ.UIText or {}
local Text = SurvivalJournalZ.UIText
local SJZ = SurvivalJournalZ

Text.UIKIT_ID = "RZ_UIKit"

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

--- true se o RZ_UIKit esta ativo e carregou o que a janela usa. O resultado
--- fica guardado: as duas janelas perguntam e precisam da mesma resposta.
function Text.hasKit()
    if Text.kitChecked then return Text.kitReady end
    Text.kitChecked = true
    if isModActive(Text.UIKIT_ID) ~= false then
        for _, name in ipairs({ "RZUI/Window", "RZUI/TabBar", "RZUI/Button", "RZUI/List",
                "RZUI/Icons", "RZUI/Search", "RZUI/Toast" }) do
            pcall(require, name)
        end
    end
    Text.kitReady = (RZUI and RZUI.Window and RZUI.TabBar and RZUI.Button and RZUI.List
        and RZUI.Icons and RZUI.Search) and true or false
    if not Text.kitReady then
        print("[SurvivalJournalZ] RZ_UIKit nao esta ativo: usando a janela classica do diario.")
    end
    return Text.kitReady
end

--- Quebra o texto em linhas que cabem em maxW px na fonte (UIFont) dada.
function Text.wrapLines(text, maxW, font)
    local tm = getTextManager()
    local lines = {}
    for paragraph in string.gmatch(tostring(text or "") .. "\n", "([^\n]*)\n") do
        local current = ""
        for word in string.gmatch(paragraph, "%S+") do
            local candidate = current == "" and word or (current .. " " .. word)
            if current == "" or tm:MeasureStringX(font, candidate) <= maxW then
                current = candidate
            else
                lines[#lines + 1] = current
                current = word
            end
        end
        lines[#lines + 1] = current
    end
    return lines
end

function Text.formatNumber(value)
    value = tonumber(value) or 0
    if value >= 100000 then return string.format("%.0fk", value / 1000) end
    if value >= 1000 then return string.format("%.1fk", value / 1000) end
    return string.format("%.1f", value)
end

function Text.formatPercent(value)
    value = tonumber(value) or 0
    if math.abs(value - math.floor(value + 0.5)) < 0.05 then
        return string.format("%d%%", math.floor(value + 0.5))
    end
    return string.format("%.1f%%", value)
end

function Text.formatHoursSurvived(hours)
    hours = math.max(0, tonumber(hours) or 0)
    local wholeHours = math.floor(hours)
    local minutes = math.floor((hours - wholeHours) * 60 + 0.5)
    if minutes >= 60 then
        wholeHours = wholeHours + 1
        minutes = minutes - 60
    end
    return string.format(getText("UI_SurvivalJournalZ_HoursMinutes"), wholeHours, minutes)
end

local JOURNAL_TITLE_KEYS = {
    Basic = "UI_SurvivalJournalZ_Journal_Basic",
    Advanced = "UI_SurvivalJournalZ_Journal_Advanced",
    Expert = "UI_SurvivalJournalZ_Journal_Expert",
}

local function localizeText(key)
    if not key or key == "" then return nil end
    local localized = getText(key)
    if localized and localized ~= "" and localized ~= key then return localized end
    return nil
end

function Text.journalTitle(state)
    if not state then return getText("UI_SurvivalJournalZ_Title") end
    local localized = localizeText(JOURNAL_TITLE_KEYS[state.tier])
    if localized then return localized end
    local rawName = tostring(state.itemName or "")
    if rawName ~= "" and not string.find(rawName, "SurvivalJournalZ%.", 1, true) then
        return rawName
    end
    return getText("UI_SurvivalJournalZ_Title")
end

function Text.labelled(key, value)
    return getText(key) .. ": " .. tostring(value)
end

function Text.lastRecordedText(state)
    if state.lastRecordedText and state.lastRecordedText ~= "" then return state.lastRecordedText end
    if (tonumber(state.lastRecordedAt) or 0) > 0 then
        return string.format(getText("UI_SurvivalJournalZ_DayFormat"), state.lastRecordedAt / 24)
    end
    return getText("UI_SurvivalJournalZ_Never")
end

function Text.usesText(state)
    if (tonumber(state.maxUses) or 0) == 0 then return getText("UI_SurvivalJournalZ_Unlimited") end
    return tostring(state.uses) .. " / " .. tostring(state.maxUses)
end

--- O personagem ja tem mais XP do que o diario guarda: vale gravar de novo.
function Text.needsUpdate(row)
    return row ~= nil and (tonumber(row.currentXP) or 0) > ((tonumber(row.recordedActual) or 0) + 0.05)
end

-- Separa, so para exibicao, o que o personagem recebe e o que fica de fora.
-- A perda e medida pelos numeros do servidor, nao pelo lossReason: ele marca
-- "lostBonus"/"cappedToOriginal" tambem em casos em que nenhum XP se perde.
function Text.skillBreakdown(state, row)
    local saved = math.max(0, tonumber(row.recordedActual) or 0)
    local target = SJZ.clamp(tonumber(row.targetActual) or 0, 0, saved)
    local recover = math.max(0, tonumber(row.recoverableXP) or 0)
    local journalPercent = SJZ.clamp(state and state.effectivePercent or 100, 0, 100)
    local afterJournal = saved * journalPercent / 100
    -- O servidor manda o percentual com uma casa decimal: a folga evita que o
    -- arredondamento apareca como perda.
    local tolerance = saved * 0.0005 + 0.05

    local journalLoss = saved - afterJournal
    if journalLoss <= tolerance then journalLoss = 0 end
    local bonusLoss = afterJournal - target
    if bonusLoss <= tolerance then bonusLoss = 0 end
    local covered = target - recover
    if covered <= tolerance then covered = 0 end

    local percent = saved > 0 and math.floor(target / saved * 100 + 0.5) or 100
    if journalLoss + bonusLoss > 0 then percent = math.min(99, percent) end

    return {
        saved = saved,
        recover = recover,
        covered = covered,
        percent = percent,
        journalPercent = journalPercent,
        journalLoss = journalLoss,
        bonusLoss = bonusLoss,
        lost = journalLoss + bonusLoss,
    }
end

--- Situacao geral do diario para este leitor: { key, kind, icon }.
--- kind e um estado (good/warn/bad/info/dim), sempre mostrado com o texto.
function Text.journalStatus(state)
    if not state then return nil end
    local exhausted = state.destroyed or ((tonumber(state.maxUses) or 0) > 0 and (tonumber(state.uses) or 0) >= state.maxUses)
    if state.canRecover then
        return { key = "UI_SurvivalJournalZ_Ov_StatusReady", kind = "good", icon = "check" }
    elseif state.ownerMatch == false then
        return { key = "UI_SurvivalJournalZ_Error_wrongOwner", kind = "bad", icon = "lock" }
    elseif state.claimed then
        return { key = "UI_SurvivalJournalZ_Error_alreadyClaimed", kind = "info", icon = "check" }
    elseif exhausted then
        return { key = "UI_SurvivalJournalZ_Error_exhausted", kind = "bad", icon = "close" }
    elseif state.sameLife then
        return { key = "UI_SurvivalJournalZ_Error_sameLife", kind = "info", icon = "edit" }
    end
    return { key = "UI_SurvivalJournalZ_Error_nothingToRecover", kind = "dim", icon = "info" }
end

return Text
