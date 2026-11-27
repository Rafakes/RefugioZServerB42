-- Survival Journal Z: janela do diario no padrao do servidor (RZ_UIKit).
--
-- Dependencia SOFT do kit, como os outros mods migrados. Sem o kit, este
-- arquivo carrega a janela classica de reserva (SJZ_UI_Classic.lua): o diario
-- e parte do jogo e nunca pode ficar sem janela.
--
-- So desenho e montagem mudaram. Rede, validacoes e contas sao as mesmas:
-- quem decide tudo e o servidor (SJZ_Server.lua); a janela so mostra o
-- estado que ele manda e pede as acoes.

require "SurvivalJournalZ/SJZ_Shared"
require "SurvivalJournalZ/SJZ_Client"
require "SurvivalJournalZ/SJZ_UIText"
require "ISUI/ISTextEntryBox"
require "ISUI/ISComboBox"
require "ISUI/ISModalDialog"

local SJZ = SurvivalJournalZ
local Text = SJZ.UIText

if not Text.hasKit() then
    require "SurvivalJournalZ/SJZ_UI_Classic"
    return SJZ.UI
end

SJZ.UI = SJZ.UI or {}
local UI = SJZ.UI
local T = RZUI.T
local D = RZUI.Draw
local I = RZUI.Icons
local floor, max, min = math.floor, math.max, math.min
local fmt = Text.formatNumber
local pct = Text.formatPercent

local MIN_W, MIN_H = 820, 520
local DEFAULT_W, DEFAULT_H = 960, 660
-- RZUI.List reserva esta faixa a direita para a barra de rolagem (BAR_HIT em List.lua);
-- os cabecalhos das colunas usam a mesma largura util das linhas.
local LIST_BAR = 12
local ICON = 16

local function tr(key, ...)
    return getText("UI_SurvivalJournalZ_" .. key, ...)
end

local TABS = {
    { id = "overview", key = "Overview", icon = "home" },
    { id = "skills", key = "Skills", icon = "chart" },
    { id = "recipes", key = "Recipes", icon = "book" },
    { id = "help", key = "Help", icon = "info" },
}

local CATEGORIES = { "Combat", "Firearm", "Crafting", "Survivalist", "Agility", "Passive", "Other" }
local CATEGORY_ICON = {
    Combat = "sword",
    Firearm = "crosshair",
    Crafting = "hammer",
    Survivalist = "leaf",
    Agility = "run",
    Passive = "dumbbell",
    Other = "chart",
}

local function categoryIcon(category)
    return CATEGORY_ICON[category] or CATEGORY_ICON.Other
end

local function lineH(font)
    return T.fontH[font or "body"] + 2
end

local function buttonWidth(title)
    return D.textW(title, "body") + ICON + T.space.xs + 2 * T.space.lg
end

-- Copia de um token com outro alfa (para os campos vanilla de texto e combo).
local function tokenColor(name, alpha)
    local c = T.color[name]
    return { r = c.r, g = c.g, b = c.b, a = alpha or c.a }
end

local function styleField(field)
    field.backgroundColor = tokenColor("content", 0.9)
    field.borderColor = tokenColor("border", 1)
    if field.textColor then field.textColor = tokenColor("text", 1) end
end

local function wrapLines(text, maxW, font)
    local lines = {}
    for paragraph in string.gmatch(tostring(text or "") .. "\n", "([^\n]*)\n") do
        local current = ""
        for word in string.gmatch(paragraph, "%S+") do
            local candidate = current == "" and word or (current .. " " .. word)
            if current == "" or D.textW(candidate, font) <= maxW then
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

local function drawLines(ui, lines, x, y, color, font)
    for i, line in ipairs(lines) do
        D.text(ui, line, x, y + (i - 1) * lineH(font), color, font)
    end
    return #lines * lineH(font)
end

-- Estado (verde/amarelo/vermelho/azul) so com icone e texto juntos.
local function stateIconColor(kind)
    if kind == "dim" then return "label" end
    return kind
end

-- ===================================================================== janela

SJZ_JournalWindow = RZUI.Window:derive("SJZ_JournalWindow")
local W = SJZ_JournalWindow

function W:new(character, item, x, y, width, height)
    local o = RZUI.Window.new(self, x, y, width, height, Text.journalTitle(nil))
    o.character = character
    o.playerNum = character:getPlayerNum()
    o.itemId = item:getID()
    o.resizable = true
    o.minimumWidth = MIN_W
    o.minimumHeight = MIN_H
    o.activeTab = "overview"
    o.statusText = ""
    o.statusError = false
    o.minimized = false
    o.autoMinimized = false
    o.busy = false
    o.lastQuery = ""
    o.selectedSkillId = nil
    return o
end

-- Geometria de todas as abas. Tudo que desenha ou posiciona le estes numeros,
-- entao nada se desalinha quando o jogador muda o tamanho da fonte.
function W:metrics()
    local cx, cy, cw, ch = self:contentRect()
    local m = { cx = cx, cy = cy, cw = cw, ch = ch }
    m.footerH = T.btnH
    m.footerY = cy + ch - m.footerH
    m.cardY = cy + T.btnH
    m.cardH = m.footerY - T.space.md - m.cardY
    m.ix = cx + T.pad
    m.iy = m.cardY + T.pad
    m.iw = cw - 2 * T.pad
    m.ih = m.cardH - 2 * T.pad
    m.toolH = T.btnH
    m.bodyY = m.iy + m.toolH + T.space.md
    m.headH = T.snap(T.fontH.meta + T.space.sm)
    m.listTop = m.bodyY + m.headH
    m.bottom = m.iy + m.ih
    m.detailW = max(280, floor(m.iw * 0.38))
    m.listW = m.iw - m.detailW - T.space.lg
    m.detailX = m.ix + m.listW + T.space.lg
    return m
end

function W:createChildren()
    RZUI.Window.createChildren(self)
    local m = self:metrics()

    -- Recolher/fixar do jogo viram "minimizar": recolhida, a janela abre
    -- sozinha quando o mouse passa pela barra de titulo e fecha ao sair.
    if self.collapseButton then
        self.collapseButton.onclick = W.onMinimize
        self.collapseButton.tooltip = tr("MinimizeHint")
    end
    if self.pinButton then
        self.pinButton.onclick = W.onMinimize
        self.pinButton.tooltip = tr("RestoreHint")
    end

    self.tabBar = RZUI.TabBar:new(m.cx, m.cy, m.cw)
    local tabs = {}
    for _, tab in ipairs(TABS) do
        tabs[#tabs + 1] = { id = tab.id, label = tr(tab.key), icon = tab.icon }
    end
    self.tabBar:setTabs(tabs)
    self.tabBar:setOnChange(self, function(target, id) target:setActiveTab(id) end)
    self.tabBar:setActive(self.activeTab, true)
    self:addChild(self.tabBar)

    self.searchEntry = ISTextEntryBox:new("", m.ix, m.iy, 200, m.toolH)
    self.searchEntry.font = T.font.body
    self.searchEntry:initialise()
    self.searchEntry:instantiate()
    if self.searchEntry.setPlaceholderText then self.searchEntry:setPlaceholderText(tr("SearchHint")) end
    if self.searchEntry.setClearButton then self.searchEntry:setClearButton(true) end
    styleField(self.searchEntry)
    self:addChild(self.searchEntry)

    self.categoryFilter = ISComboBox:new(m.ix, m.iy, 200, m.toolH, self, W.onFilterChanged)
    self.categoryFilter.font = T.font.body
    self.categoryFilter:initialise()
    self.categoryFilter:addOptionWithData(tr("FilterAll"), "All")
    for _, category in ipairs(CATEGORIES) do
        self.categoryFilter:addOptionWithData(tr("Category_" .. category), category)
    end
    styleField(self.categoryFilter)
    self:addChild(self.categoryFilter)

    self.skillsList = RZUI.List:new(m.ix, m.listTop, 10, 10)
    self.skillsList.rowH = T.snap(T.fontH.body + 2 * T.space.sm + 4)
    self.skillsList.window = self
    self.skillsList:setBackground("content")
    self.skillsList:setEmptyText(tr("Sk_Empty"))
    self.skillsList:setRowRenderer(W.renderSkillRow)
    self.skillsList:setOnSelect(self, W.onSkillSelected)
    self:addChild(self.skillsList)

    self.recipesList = RZUI.List:new(m.ix, m.listTop, 10, 10)
    self.recipesList.window = self
    self.recipesList:setSelectable(false)
    self.recipesList:setBackground("content")
    self.recipesList:setEmptyText(tr("Rc_Empty"))
    self.recipesList:setRowRenderer(W.renderRecipeRow)
    self:addChild(self.recipesList)

    self.recordButton = RZUI.Button:new(0, 0, buttonWidth(tr("RecordAll")), T.btnH, tr("RecordAll"), self, W.onRecord,
        { icon = "edit" })
    self.recoverButton = RZUI.Button:new(0, 0, buttonWidth(tr("RecoverAll")), T.btnH, tr("RecoverAll"), self, W.onRecover,
        { icon = "book" })
    self.refreshButton = RZUI.Button:new(0, 0, buttonWidth(tr("Refresh")), T.btnH, tr("Refresh"), self, W.onRefresh,
        { icon = "refresh" })
    self.footerCloseButton = RZUI.Button:new(0, 0, buttonWidth(tr("Close")), T.btnH, tr("Close"), self, W.onClose,
        { kind = "ghost", icon = "close" })
    for _, button in ipairs({ self.recordButton, self.recoverButton, self.refreshButton, self.footerCloseButton }) do
        self:addChild(button)
    end

    self:setActiveTab(self.activeTab)
    self:refreshButtons()
end

function W:applyLayout()
    local m = self:metrics()
    self.lastLayoutW, self.lastLayoutH = self.width, self.height

    self.tabBar:setX(m.cx)
    self.tabBar:setY(m.cy)
    self.tabBar:setWidth(m.cw)

    local onSkills = self.activeTab == "skills"
    local comboW = min(220, max(160, floor(m.listW * 0.4)))
    self.categoryFilter:setX(m.ix + m.listW - comboW)
    self.categoryFilter:setY(m.iy)
    self.categoryFilter:setWidth(comboW)
    self.categoryFilter:setHeight(m.toolH)
    local searchW = onSkills and (m.listW - comboW - T.space.sm) or max(200, floor(m.iw * 0.5))
    self.searchEntry:setX(m.ix)
    self.searchEntry:setY(m.iy)
    self.searchEntry:setWidth(max(120, searchW))
    self.searchEntry:setHeight(m.toolH)

    local listH = max(T.btnH, m.bottom - m.listTop)
    self.skillsList:setX(m.ix)
    self.skillsList:setY(m.listTop)
    self.skillsList:setWidth(m.listW)
    self.skillsList:setHeight(listH)
    self.recipesList:setX(m.ix)
    self.recipesList:setY(m.listTop)
    self.recipesList:setWidth(m.iw)
    self.recipesList:setHeight(listH)

    self.recordButton:setX(m.cx)
    self.recordButton:setY(m.footerY)
    self.recoverButton:setX(self.recordButton:getX() + self.recordButton.width + T.space.sm)
    self.recoverButton:setY(m.footerY)
    self.footerCloseButton:setX(m.cx + m.cw - self.footerCloseButton.width)
    self.footerCloseButton:setY(m.footerY)
    self.refreshButton:setX(self.footerCloseButton:getX() - T.space.sm - self.refreshButton.width)
    self.refreshButton:setY(m.footerY)
end

function W:setActiveTab(id)
    self.activeTab = id
    if self.tabBar and self.tabBar:getActive() ~= id then self.tabBar:setActive(id, true) end
    local onSkills = id == "skills"
    local onRecipes = id == "recipes"
    self.searchEntry:setVisible(onSkills or onRecipes)
    self.categoryFilter:setVisible(onSkills)
    self.skillsList:setVisible(onSkills)
    self.recipesList:setVisible(onRecipes)
    self:applyLayout()
end

function W:onFilterChanged()
    self:applyFilter()
end

function W:onSkillSelected(item)
    self.selectedSkillId = item and item.id or nil
end

function W:getSelectedSkill()
    local item = self.skillsList and self.skillsList:getSelected() or nil
    return item
end

-- Filtra as duas listas pela busca (sem acento, varios termos) e pela
-- categoria. A selecao segue a habilidade, nao a posicao na lista.
function W:applyFilter()
    local state = self.state
    if not state then return end
    local terms = RZUI.Search.parse(self.searchEntry:getText() or "")
    local filter = self.categoryFilter:getOptionData(self.categoryFilter.selected) or "All"

    local skills, selectedIndex = {}, nil
    for _, row in ipairs(state.skills or {}) do
        local category = tr("Category_" .. tostring(row.category or "Other"))
        if (filter == "All" or row.category == filter) and RZUI.Search.matches(terms, row.name, category) then
            skills[#skills + 1] = row
            if row.id == self.selectedSkillId then selectedIndex = #skills end
        end
    end
    self.skillsList:setItems(skills, true)
    -- Se a habilidade escolhida saiu do filtro, mostra a primeira sem esquecer
    -- a escolha: ao limpar o filtro ela volta a ficar selecionada.
    if not selectedIndex and #skills > 0 then selectedIndex = 1 end
    self.skillsList:setSelected(selectedIndex, true)
    if not self.selectedSkillId and selectedIndex then self.selectedSkillId = skills[selectedIndex].id end

    local recipes = {}
    for _, row in ipairs(state.recipes or {}) do
        if RZUI.Search.matches(terms, row.name) then recipes[#recipes + 1] = row end
    end
    self.recipesList:setItems(recipes, true)
end

function W:applyState(state)
    if not state.valid then
        self.busy = false
        self:refreshButtons(true)
        self:setStatus(SJZ.Client.getErrorText(state.reason, state.duplicateOwner), true)
        return
    end
    if state.itemId ~= self.itemId then return end
    for _, row in ipairs(state.skills or {}) do
        local perk = SJZ.getPerkById(row.id)
        if perk then row.name = tostring(perk:getName()) end
    end
    if getRecipeDisplayName then
        for _, row in ipairs(state.recipes or {}) do
            local name = getRecipeDisplayName(row.id)
            if name and name ~= "" then row.name = tostring(name) end
        end
    end
    self.state = state
    self.busy = false
    self:applyFilter()
    self:refreshButtons()
    self:setStatus("", false)
end

-- Um so botao primario por tela: o que o jogador provavelmente quer fazer.
function W:refreshButtons(forceDisabled)
    local state = self.state
    local canRecord = not forceDisabled and not self.busy and state ~= nil and state.canRecord == true
    local canRecover = not forceDisabled and not self.busy and state ~= nil and state.canRecover == true
    self.recordButton:setEnable(canRecord)
    self.recoverButton:setEnable(canRecover)
    self.recoverButton:setKind(canRecover and "primary" or "neutral")
    self.recordButton:setKind((canRecord and not canRecover) and "primary" or "neutral")
    if state then
        self.recordButton.tooltip = tr("Tip_RecordButton", tostring(state.recordableSkillCount or 0),
            tostring(state.recordableRecipeCount or 0))
        self.recoverButton.tooltip = tr("Tip_RecoverButton", fmt(state.recoverableXP),
            tostring(state.recoverableSkillCount or 0), tostring(state.recoverableRecipeCount or 0))
    end
end

function W:restoreButtonState()
    self.busy = false
    self:refreshButtons()
end

function W:setStatus(text, isError)
    self.statusText = tostring(text or "")
    self.statusError = isError == true
end

function W:onRecord()
    if self.busy or not (self.state and self.state.canRecord) then return end
    self.busy = true
    self:refreshButtons()
    self:setStatus(tr("Writing"), false)
    SJZ.Client.beginRecord(self.itemId)
end

function W:onRecover()
    local state = self.state
    if self.busy or not (state and state.canRecover) then return end
    local lines = {
        tr("ConfirmRecovery"),
        "",
        Text.labelled("UI_SurvivalJournalZ_EstimatedXP", fmt(state.recoverableXP)),
        Text.labelled("UI_SurvivalJournalZ_Skills", tostring(state.recoverableSkillCount)),
        Text.labelled("UI_SurvivalJournalZ_Recipes", tostring(state.recoverableRecipeCount)),
        Text.labelled("UI_SurvivalJournalZ_WearPenalty", pct(state.wearPenalty)),
        Text.labelled("UI_SurvivalJournalZ_UseConsumed", (tonumber(state.maxUses) or 0) == 0 and tr("Unlimited") or "1"),
        Text.labelled("UI_SurvivalJournalZ_WillDestroy", state.willDestroy and tr("Yes") or tr("No")),
    }
    local mw, mh = 440, 300
    local modal = ISModalDialog:new(floor((getCore():getScreenWidth() - mw) / 2), floor((getCore():getScreenHeight() - mh) / 2),
        mw, mh, table.concat(lines, "\n"), true, self, W.onConfirmRecover, self.playerNum)
    modal:initialise()
    modal:addToUIManager()
end

function W.onConfirmRecover(target, button)
    if button.internal ~= "YES" then return end
    target.busy = true
    target:refreshButtons()
    target:setStatus(tr("ReadingPrevious"), false)
    SJZ.Client.beginRecover(target.itemId)
end

function W:onRefresh()
    SJZ.Client.requestState(self.itemId)
end

function W:onClose()
    self:close()
end

-- Chamado pelo cliente (SJZ_Client.lua) ao iniciar e ao terminar a acao, e
-- pelos botoes recolher/fixar da barra de titulo.
function W:onMinimize()
    if self.minimized then
        self.minimized = false
        self.isCollapsed = false
        if self.clearMaxDrawHeight then self:clearMaxDrawHeight() end
        -- self.pin e campo booleano no vanilla (sombreia o metodo): chame pela classe.
        ISCollapsableWindow.pin(self)
    else
        self.minimized = true
        ISCollapsableWindow.collapse(self)
        self.isCollapsed = true
        if self.setMaxDrawHeight then self:setMaxDrawHeight(self:titleBarHeight()) end
    end
    self:saveGeometry()
end

function W:saveGeometry()
    local player = self.character
    if not player then return end
    player:getModData().SurvivalJournalZ_UI = {
        x = self.x, y = self.y, width = self.width, height = self.height,
        minimized = self.minimized == true,
    }
end

function W:close()
    self:saveGeometry()
    self:setVisible(false)
    self:removeFromUIManager()
    if UI.instance == self then UI.instance = nil end
end

function W:onMouseUp(x, y)
    if RZUI.Window.onMouseUp then RZUI.Window.onMouseUp(self, x, y) end
    self:saveGeometry()
end

function W:update()
    if RZUI.Window.update then RZUI.Window.update(self) end
    -- A busca e lida aqui (e nao so no onTextChange) para pegar tambem o
    -- botao de limpar do campo.
    local query = self.searchEntry and self.searchEntry:getText() or ""
    if query ~= self.lastQuery then
        self.lastQuery = query
        self:applyFilter()
    end
end

-- ===================================================================== desenho

function W:prerender()
    if self.width ~= self.lastLayoutW or self.height ~= self.lastLayoutH then self:applyLayout() end
    local statusTitle = self.minimized and self.activeActionKind and self.statusText ~= "" and self.statusText or nil
    self.title = statusTitle or Text.journalTitle(self.state)
    RZUI.Window.prerender(self)
    if not statusTitle then self:renderIntegrity() end
    if self.isCollapsed then return end

    local m = self:metrics()
    D.fill(self, m.cx, m.cardY, m.cw, m.cardH, "card", "card")
    if not self.state then
        D.text(self, tr("Loading"), m.cx + floor(m.cw / 2), m.cardY + floor((m.cardH - T.fontH.body) / 2), "dim", "body", "center")
    elseif self.activeTab == "overview" then
        self:renderOverview(m)
    elseif self.activeTab == "skills" then
        self:renderSkills(m)
    elseif self.activeTab == "recipes" then
        self:renderRecipes(m)
    else
        self:renderHelp(m)
    end
    self:renderFooter(m)
end

-- Integridade na barra de titulo, a esquerda dos botoes.
function W:renderIntegrity()
    local state = self.state
    if not state then return end
    local th = self:titleBarHeight()
    local size = th - T.accentLine - 2 * T.space.xs
    local right = self.width - 2 * (size + T.space.xs) - T.space.md
    local value = tonumber(state.integrity) or 100
    local color = value < 40 and "bad" or (value < 75 and "warn" or "label")
    local text = Text.labelled("UI_SurvivalJournalZ_Integrity", pct(value))
    local ty = floor((th - T.accentLine - T.fontH.body) / 2)
    local textW = D.textW(text, "body")
    D.text(self, text, right, ty, color, "body", "right")
    I.draw(self, "shield", right - textW - T.space.xs - ICON, floor((th - T.accentLine - ICON) / 2), ICON, color)
end

function W:renderFooter(m)
    local left = self.recoverButton:getX() + self.recoverButton.width + T.space.md
    local right = self.refreshButton:getX() - T.space.md
    local width = right - left
    if width < 40 then return end
    if self.statusText ~= "" then
        local kind = self.statusError and "bad" or "good"
        local ty = m.footerY + floor((m.footerH - T.fontH.body) / 2)
        I.draw(self, self.statusError and "close" or "check", left, m.footerY + floor((m.footerH - ICON) / 2), ICON, kind)
        D.text(self, D.truncate(self.statusText, width - ICON - T.space.xs, "body"), left + ICON + T.space.xs, ty, kind, "body")
    else
        local ty = m.footerY + floor((m.footerH - T.fontH.meta) / 2)
        D.text(self, D.truncate(tr("ServerAuthorityNotice"), width, "meta"), left, ty, "dim", "meta")
    end
end

-- Cartao com titulo e linhas "icone  rotulo ........ valor". Linha com
-- `lost = true` (valor que o diario nao guarda) fica em vermelho de estado,
-- com icone, e o cartao ganha a legenda `legend` no pe.
local function legendLines(legend, w)
    if not legend then return nil end
    return wrapLines(legend, w - 2 * T.pad - ICON - T.space.sm, "meta")
end

local function infoCardHeight(rows, legend, w)
    local h = T.snap(T.fontH.section + T.space.md) + #rows * T.snap(T.fontH.body + T.space.sm + 2) + T.space.sm
    local lines = legendLines(legend, w)
    if lines then h = h + T.space.sm + #lines * lineH("meta") + T.space.sm end
    return h
end

function W:drawInfoCard(x, y, w, h, icon, title, rows, legend)
    D.panel(self, x, y, w, h, "card", "content", "border")
    local headH = T.snap(T.fontH.section + T.space.md)
    I.draw(self, icon, x + T.pad, y + floor((headH - ICON) / 2), ICON, "label")
    D.text(self, D.truncate(title, w - 2 * T.pad - ICON - T.space.sm, "section"), x + T.pad + ICON + T.space.sm,
        y + floor((headH - T.fontH.section) / 2), "text", "section")
    local rowH = T.snap(T.fontH.body + T.space.sm + 2)
    local ry = y + headH
    for i, row in ipairs(rows) do
        if i > 1 then D.rect(self, x + T.pad, ry, w - 2 * T.pad, 1, "border", 0.5) end
        local ty = ry + floor((rowH - T.fontH.body) / 2)
        I.draw(self, row.icon, x + T.pad, ry + floor((rowH - ICON) / 2), ICON, "dim")
        local labelX = x + T.pad + ICON + T.space.sm
        local labelW = D.textW(row.label, "body")
        D.text(self, row.label, labelX, ty, "label", "body")
        local valueRight = x + w - T.pad
        local valueMax = valueRight - (labelX + labelW + T.space.md)
        local color = row.color or "text"
        if row.lost then
            color = "bad"
            valueMax = valueMax - ICON - T.space.xs
        end
        local value = D.truncate(tostring(row.value), max(24, valueMax), "body")
        D.text(self, value, valueRight, ty, color, "body", "right")
        if row.lost then
            I.draw(self, "warning", valueRight - D.textW(value, "body") - T.space.xs - ICON,
                ry + floor((rowH - ICON) / 2), ICON, "bad")
        end
        ry = ry + rowH
    end

    local lines = legendLines(legend, w)
    if lines then
        local ly = y + h - T.space.sm - #lines * lineH("meta")
        D.rect(self, x + T.pad, ly - T.space.sm, w - 2 * T.pad, 1, "border", 0.5)
        I.draw(self, "warning", x + T.pad, ly + floor((T.fontH.meta - ICON) / 2), ICON, "bad")
        drawLines(self, lines, x + T.pad + ICON + T.space.sm, ly, "bad", "meta")
    end
end

function W:renderOverview(m)
    local state = self.state
    local x, y, w = m.ix, m.iy, m.iw
    local gap = T.space.md

    -- Situacao do diario para este personagem.
    local status = Text.journalStatus(state)
    local bannerH = T.snap(T.fontH.body + 2 * T.space.sm + 4)
    D.panel(self, x, y, w, bannerH, "card", "content", "border")
    D.rect(self, x, y + T.space.xs, T.accentBar, bannerH - 2 * T.space.xs, stateIconColor(status.kind))
    I.draw(self, status.icon, x + T.pad, y + floor((bannerH - ICON) / 2), ICON, stateIconColor(status.kind))
    local note = (state.canRecover and state.willDestroy) and tr("Ov_WillDestroy") or nil
    local noteW = note and (D.textW(note, "body") + ICON + T.space.xs) or 0
    local textX = x + T.pad + ICON + T.space.sm
    D.text(self, D.truncate(getText(status.key), w - (textX - x) - T.pad - noteW - T.space.md, "body"), textX,
        y + floor((bannerH - T.fontH.body) / 2), "text", "body")
    if note then
        local nx = x + w - T.pad
        D.text(self, note, nx, y + floor((bannerH - T.fontH.body) / 2), "warn", "body", "right")
        I.draw(self, "warning", nx - noteW, y + floor((bannerH - ICON) / 2), ICON, "warn")
    end
    y = y + bannerH + gap

    -- Quatro numeros principais.
    local tiles = {
        { icon = "chart", value = fmt(state.recoverableXP), label = tr("Ov_RecoverXP"),
          color = (tonumber(state.recoverableXP) or 0) > 0 and "good" or "text" },
        { icon = "star", value = tostring(state.recoverableSkillCount or 0) .. " / " .. tostring(state.recordedSkillCount or 0),
          label = tr("Ov_RecoverSkills") },
        { icon = "book", value = tostring(state.recoverableRecipeCount or 0) .. " / " .. tostring(state.recordedRecipeCount or 0),
          label = tr("Ov_RecoverRecipes") },
        { icon = "shield", value = pct(state.effectivePercent), label = tr("NextRecovery") },
    }
    local tileH = T.snap(2 * T.space.md + T.fontH.section + T.space.xs + T.fontH.meta)
    local tileW = floor((w - 3 * gap) / 4)
    for i, tile in ipairs(tiles) do
        local tx = x + (i - 1) * (tileW + gap)
        D.panel(self, tx, y, tileW, tileH, "card", "content", "border")
        I.draw(self, tile.icon, tx + T.pad, y + floor((tileH - 24) / 2), 24, "label")
        local vx = tx + T.pad + 24 + T.space.md
        local vw = tileW - (vx - tx) - T.pad
        D.text(self, D.truncate(tile.value, vw, "section"), vx, y + T.space.md, tile.color or "text", "section")
        D.text(self, D.truncate(tile.label, vw, "meta"), vx, y + T.space.md + T.fontH.section + T.space.xs, "dim", "meta")
    end
    y = y + tileH + gap

    -- Dados do diario e do personagem.
    local owner = (state.owner and state.owner ~= "") and state.owner or tr("Unassigned")
    local journalRows = {
        { icon = "user", label = tr("Owner"), value = owner },
        { icon = "chart", label = tr("TierRecovery"), value = pct(state.tierPercent) },
        { icon = "warning", label = tr("WearPenalty"), value = pct(state.wearPenalty),
          color = (tonumber(state.wearPenalty) or 0) > 0 and "bad" or nil },
        { icon = "shield", label = tr("JournalIntegrity"), value = pct(state.integrity) },
        { icon = "refresh", label = tr("Uses"), value = Text.usesText(state) },
        { icon = "calendar", label = tr("LastRecordedDate"), value = Text.lastRecordedText(state) },
    }
    -- Horas sobrevividas e zumbis mortos so voltam se o servidor ligar a
    -- opcao (o servidor grava, mas so aplica com ela ligada). Desligada, o
    -- jogador perde esses numeros ao morrer: avisa em vermelho de estado.
    local hoursLost = SJZ.getSandbox("RecoverSurvivalTime") ~= true
    local killsLost = SJZ.getSandbox("RecoverZombieKills") ~= true
    local characterRows = {
        { icon = "user", label = tr("CharacterName"), value = state.characterName or "" },
        { icon = "hourglass", label = tr("HoursSurvived"), value = Text.formatHoursSurvived(state.survivedHours), lost = hoursLost },
        { icon = "skull", label = tr("ZombieKills"), value = tostring(state.zombieKills or 0), lost = killsLost },
        { icon = "chart", label = tr("RecordedSkills"), value = tostring(state.recordedSkillCount or 0) },
        { icon = "book", label = tr("RecordedRecipes"), value = tostring(state.recordedRecipeCount or 0) },
    }
    local legend = (hoursLost or killsLost) and tr("Ov_LostOnDeath") or nil
    local colW = floor((w - gap) / 2)
    local rightW = w - colW - gap
    local cardH = max(infoCardHeight(journalRows, nil, colW), infoCardHeight(characterRows, legend, rightW))
    if y + cardH > m.bottom then return end
    self:drawInfoCard(x, y, colW, cardH, "book", tr("SectionJournal"), journalRows)
    self:drawInfoCard(x + colW + gap, y, rightW, cardH, "user", tr("SectionCharacter"), characterRows, legend)
    y = y + cardH + gap

    self:renderTraits(x, y, w, m.bottom - y)
end

-- Quantas linhas de chips os traits ocupam na largura w.
local function traitRows(traits, w)
    if #traits == 0 then return 1 end
    local rows, cx, left, right = 1, 0, 0, w
    for _, trait in ipairs(traits) do
        local chipW = D.textW(tostring(trait), "meta") + 2 * T.space.sm
        if cx + chipW > right and cx > left then
            rows = rows + 1
            cx = left
        end
        cx = cx + chipW + T.space.xs
    end
    return rows
end

-- Traits como chips; o que nao couber vira "+N". O cartao tem a altura do
-- conteudo (no maximo a que sobra na aba).
function W:renderTraits(x, y, w, h)
    local headH = T.snap(T.fontH.section + T.space.md)
    local chipH = T.snap(T.fontH.meta + T.space.sm)
    local rows = traitRows(self.state.traits or {}, w - 2 * T.pad)
    h = min(h, headH + rows * chipH + (rows - 1) * T.space.xs + T.space.md)
    if h < headH + chipH + T.space.sm then return end
    D.panel(self, x, y, w, h, "card", "content", "border")
    I.draw(self, "dna", x + T.pad, y + floor((headH - ICON) / 2), ICON, "label")
    D.text(self, tr("SectionTraits"), x + T.pad + ICON + T.space.sm, y + floor((headH - T.fontH.section) / 2), "text", "section")

    local traits = self.state.traits or {}
    local cx, cy = x + T.pad, y + headH
    if #traits == 0 then
        D.text(self, tr("NoTraits"), cx, cy, "dim", "body")
        return
    end
    local right, bottom = x + w - T.pad, y + h - T.space.sm
    for i, trait in ipairs(traits) do
        local label = tostring(trait)
        local chipW = D.textW(label, "meta") + 2 * T.space.sm
        if cx + chipW > right and cx > x + T.pad then
            cx = x + T.pad
            cy = cy + chipH + T.space.xs
        end
        local lastRow = cy + 2 * chipH + T.space.xs > bottom
        if cy + chipH > bottom or (lastRow and i < #traits and cx + chipW + D.textW("+99", "meta") + 3 * T.space.sm > right) then
            if cy + chipH <= bottom then
                D.text(self, "+" .. tostring(#traits - i + 1), cx, cy + floor((chipH - T.fontH.meta) / 2), "dim", "meta")
            end
            return
        end
        D.fill(self, cx, cy, min(chipW, right - cx), chipH, "chip", "hover")
        D.text(self, D.truncate(label, right - cx - 2 * T.space.sm, "meta"), cx + T.space.sm,
            cy + floor((chipH - T.fontH.meta) / 2), "label", "meta")
        cx = cx + chipW + T.space.xs
    end
end

-- ---------------------------------------------------------------- habilidades

-- Colunas da lista de habilidades (x relativo a linha). Mesma conta para o
-- cabecalho e para as linhas.
local function skillColumns(w)
    local numberW = max(D.textW("888.8k", "body"), D.textW(tr("ColSavedXP"), "meta"), D.textW(tr("ColRecover"), "meta")) + T.space.md
    local levelW = max(2 * D.textW("10", "body") + 12 + 2 * T.space.xs, D.textW(tr("ColLevel"), "meta")) + T.space.md
    local c = {}
    c.iconX = T.accentBar + T.space.sm
    c.nameX = c.iconX + ICON + T.space.sm
    c.stateX = w - ICON - T.space.sm
    c.recoverX = c.stateX - T.space.sm - numberW
    c.savedX = c.recoverX - numberW
    c.levelX = c.savedX - levelW
    return c
end

-- "0 > 6": nivel atual e, se a leitura sobe o nivel, o nivel estimado.
local function drawLevel(ui, current, estimated, x, y, h)
    local ty = y + floor((h - T.fontH.body) / 2)
    D.text(ui, tostring(current), x, ty, "label", "body")
    if estimated and estimated > current then
        local ax = x + D.textW(tostring(current), "body") + T.space.xs
        I.draw(ui, "chevron_right", ax, y + floor((h - 12) / 2), 12, "dim")
        D.text(ui, tostring(estimated), ax + 12 + T.space.xs, ty, "good", "body")
    end
end

local function skillStateIcon(state, row)
    local info = Text.skillBreakdown(state, row)
    if info.lost > 0 then return "warning", "warn" end
    if Text.needsUpdate(row) then return "edit", "info" end
    if info.recover > 0 then return "check", "good" end
    return "check", "dim"
end

function W.renderSkillRow(list, row, index, x, y, w, h, selected, hover)
    local win = list.window
    local c = skillColumns(w)
    local ty = y + floor((h - T.fontH.body) / 2)
    I.draw(list, categoryIcon(row.category), x + c.iconX, y + floor((h - ICON) / 2), ICON, selected and "text" or "label")
    D.text(list, D.truncate(tostring(row.name), c.levelX - c.nameX - T.space.sm, "body"), x + c.nameX, ty,
        row.eligible == false and "dim" or "text", "body")
    drawLevel(list, tonumber(row.currentLevel) or 0, tonumber(row.estimatedLevel), x + c.levelX, y, h)
    D.text(list, fmt(row.recordedActual), x + c.savedX, ty, "label", "body")
    local recover = tonumber(row.recoverableXP) or 0
    D.text(list, fmt(recover), x + c.recoverX, ty, recover > 0 and "good" or "dim", "body")
    local icon, color = skillStateIcon(win.state, row)
    I.draw(list, icon, x + c.stateX, y + floor((h - ICON) / 2), ICON, color)
end

function W:renderSkills(m)
    local listW = self.skillsList.width - LIST_BAR
    local c = skillColumns(listW)
    local hy = m.bodyY + floor((m.headH - T.fontH.meta) / 2)
    local lx = self.skillsList:getX()
    D.text(self, tr("ColSkill"), lx + c.nameX, hy, "dim", "meta")
    D.text(self, tr("ColLevel"), lx + c.levelX, hy, "dim", "meta")
    D.text(self, tr("ColSavedXP"), lx + c.savedX, hy, "dim", "meta")
    D.text(self, tr("ColRecover"), lx + c.recoverX, hy, "dim", "meta")
    self:renderSkillDetail(m)
end

-- Bloco de aviso: barra de estado, icone, titulo e texto quebrado.
local function noticeHeight(text, width)
    local lines = text and #wrapLines(text, width, "body") or 0
    return T.space.sm + T.fontH.body + (lines > 0 and (T.space.xs + lines * lineH("body")) or 0) + T.space.sm
end

function W:drawNotice(x, y, w, kind, icon, title, text)
    local innerW = w - 2 * T.space.sm - T.accentBar - ICON - T.space.sm
    local h = noticeHeight(text, innerW)
    D.fill(self, x, y, w, h, "chip", kind, 0.12)
    D.rect(self, x, y + T.space.xs, T.accentBar, h - 2 * T.space.xs, kind)
    local ix = x + T.accentBar + T.space.sm
    I.draw(self, icon, ix, y + T.space.sm + floor((T.fontH.body - ICON) / 2), ICON, kind)
    local tx = ix + ICON + T.space.sm
    D.text(self, D.truncate(title, innerW, "body"), tx, y + T.space.sm, kind, "body")
    if text then
        drawLines(self, wrapLines(text, innerW, "body"), tx, y + T.space.sm + T.fontH.body + T.space.xs, "label", "body")
    end
    return h
end

function W:renderSkillDetail(m)
    local x, y, w = m.detailX, m.bodyY, m.detailW
    local h = m.bottom - y
    D.panel(self, x, y, w, h, "card", "content", "border")
    local px, pw = x + T.pad, w - 2 * T.pad
    local row = self:getSelectedSkill()
    if not row then
        drawLines(self, wrapLines(tr("SkillsHint"), pw, "body"), px, y + T.pad, "dim", "body")
        return
    end
    local state = self.state
    local info = Text.skillBreakdown(state, row)
    local bottom = y + h - T.pad
    local cy = y + T.pad

    -- Cabecalho: icone da categoria, nome e categoria.
    I.draw(self, categoryIcon(row.category), px, cy, 24, "label")
    local nx = px + 24 + T.space.sm
    D.text(self, D.truncate(tostring(row.name), pw - (nx - px), "section"), nx, cy, "text", "section")
    D.text(self, D.truncate(tr("Category_" .. tostring(row.category or "Other")), pw - (nx - px), "meta"), nx,
        cy + T.fontH.section + T.space.xs, "dim", "meta")
    cy = cy + max(24, T.fontH.section + T.space.xs + T.fontH.meta) + T.space.md

    local rowH = T.snap(T.fontH.body + T.space.sm)
    local function pair(label, value, color, swatch)
        local ty = cy + floor((rowH - T.fontH.body) / 2)
        local lx = px
        if swatch then
            D.fill(self, px, cy + floor((rowH - 8) / 2), 8, 8, "chip", swatch.color, swatch.alpha)
            lx = px + 8 + T.space.sm
        end
        local valueW = D.textW(value, "body")
        D.text(self, D.truncate(label, pw - (lx - px) - valueW - T.space.md, "body"), lx, ty, "label", "body")
        D.text(self, value, px + pw, ty, color or "text", "body", "right")
        cy = cy + rowH
    end

    -- Nivel agora e depois da leitura.
    local current = tonumber(row.currentLevel) or 0
    local estimated = tonumber(row.estimatedLevel) or current
    D.text(self, tr("ColLevel"), px, cy + floor((rowH - T.fontH.body) / 2), "label", "body")
    local levelW = D.textW(tostring(current), "body")
    if estimated > current then levelW = levelW + 2 * T.space.xs + 12 + D.textW(tostring(estimated), "body") end
    drawLevel(self, current, estimated, px + pw - levelW, cy, rowH)
    cy = cy + rowH + T.space.sm

    -- Barra: ja coberto | volta | fica de fora, em proporcao ao XP salvo.
    local barH = 8
    D.fill(self, px, cy, pw, barH, "chip", "hover")
    if info.saved > 0 then
        local bx = px
        local function segment(amount, color, alpha)
            local sw = floor(pw * amount / info.saved + 0.5)
            sw = min(sw, px + pw - bx)
            if sw > 0 then D.rect(self, bx, cy, sw, barH, color, alpha) end
            bx = bx + max(0, sw)
        end
        segment(info.covered, "label", 0.6)
        segment(info.recover, "good", 1)
        segment(info.lost, "warn", 0.85)
    end
    cy = cy + barH + T.space.md

    pair(tr("Tip_Saved"), fmt(info.saved))
    local recoverText = fmt(info.recover)
    if info.covered == 0 then recoverText = recoverText .. " (" .. tostring(info.percent) .. "%)" end
    pair(tr("Tip_YouRecover"), recoverText, info.recover > 0 and "good" or "dim", { color = "good" })
    if info.covered > 0 then pair(tr("Tip_AlreadyCovered"), fmt(info.covered), "label", { color = "label", alpha = 0.6 }) end
    if info.lost > 0 then pair(tr("Tip_LeftOut"), fmt(info.lost), "warn", { color = "warn", alpha = 0.85 }) end

    cy = cy + T.space.xs
    D.rect(self, px, cy, pw, 1, "border", 0.6)
    cy = cy + T.space.sm
    local lowerBonus = (tonumber(row.currentMultiplier) or 1) + 0.0001 < (tonumber(row.recordMultiplier) or 1)
    pair(tr("Tip_WriterBonus"), "x" .. tostring(row.recordMultiplier))
    pair(tr("Tip_YourBonus"), "x" .. tostring(row.currentMultiplier), lowerBonus and "warn" or "text")
    cy = cy + T.space.sm

    -- Avisos: so os que cabem (sem cortar texto pela metade).
    local innerW = pw - 2 * T.space.sm - T.accentBar - ICON - T.space.sm
    local notices = {}
    if info.bonusLoss > 0 then
        notices[#notices + 1] = { "warn", "warning", Text.labelled("UI_SurvivalJournalZ_Tip_LostByBonus", fmt(info.bonusLoss)),
            tr("Tip_BonusWarning") }
    end
    if info.journalLoss > 0 then
        notices[#notices + 1] = { "warn", "warning", Text.labelled("UI_SurvivalJournalZ_Tip_LostByJournal", fmt(info.journalLoss)),
            Text.labelled("UI_SurvivalJournalZ_Tip_JournalWarning", pct(info.journalPercent)) }
    end
    if info.lost == 0 then
        notices[#notices + 1] = { "good", "check", tr("Tip_NothingLost"), nil }
    end
    if Text.needsUpdate(row) then
        notices[#notices + 1] = { "info", "edit", tr("StatusUpdateDetail"), tr("Sk_UpdateHint") }
    end
    for _, n in ipairs(notices) do
        local nh = noticeHeight(n[4], innerW)
        if cy + nh > bottom then break end
        cy = cy + self:drawNotice(px, cy, pw, n[1], n[2], n[3], n[4]) + T.space.sm
    end
end

-- ---------------------------------------------------------------- receitas

local function recipeColumns(w)
    local colW = max(D.textW(tr("ColRecorded"), "meta"), D.textW(tr("ColKnown"), "meta"), D.textW(tr("ColRecoverable"), "meta"))
        + T.space.lg
    local c = {}
    c.iconX = T.space.sm
    c.nameX = c.iconX + ICON + T.space.sm
    c.recoverableX = w - colW
    c.knownX = c.recoverableX - colW
    c.recordedX = c.knownX - colW
    return c
end

local function yesNoIcon(ui, yes, x, y, h, yesColor)
    if yes then
        I.draw(ui, "check", x, y + floor((h - ICON) / 2), ICON, yesColor or "label")
    else
        I.draw(ui, "minus", x, y + floor((h - ICON) / 2), ICON, "dim")
    end
end

function W.renderRecipeRow(list, row, index, x, y, w, h)
    local c = recipeColumns(w)
    if index % 2 == 0 then D.rect(list, x, y, w, h, "hover", 0.25) end
    I.draw(list, "book", x + c.iconX, y + floor((h - ICON) / 2), ICON, row.known and "dim" or "label")
    D.text(list, D.truncate(tostring(row.name), c.recordedX - c.nameX - T.space.sm, "body"), x + c.nameX,
        y + floor((h - T.fontH.body) / 2), row.known and "dim" or "text", "body")
    yesNoIcon(list, row.recorded, x + c.recordedX, y, h)
    yesNoIcon(list, row.known, x + c.knownX, y, h)
    yesNoIcon(list, row.recoverable, x + c.recoverableX, y, h, "good")
end

function W:renderRecipes(m)
    local state = self.state
    -- Resumo a direita da busca.
    local sy = m.iy + floor((m.toolH - T.fontH.body) / 2)
    local right = m.ix + m.iw
    if state.recoverRecipesEnabled == false then
        local text = tr("Rc_Disabled")
        local maxW = right - (self.searchEntry:getX() + self.searchEntry.width + T.space.md) - ICON - T.space.xs
        text = D.truncate(text, max(40, maxW), "body")
        D.text(self, text, right, sy, "warn", "body", "right")
        I.draw(self, "warning", right - D.textW(text, "body") - T.space.xs - ICON, m.iy + floor((m.toolH - ICON) / 2), ICON, "warn")
    else
        local recoverable = 0
        for _, row in ipairs(state.recipes or {}) do
            if row.recoverable then recoverable = recoverable + 1 end
        end
        D.text(self, tr("Rc_Summary", tostring(#(state.recipes or {})), tostring(recoverable)), right, sy, "label", "body", "right")
    end

    local c = recipeColumns(self.recipesList.width - LIST_BAR)
    local lx = self.recipesList:getX()
    local hy = m.bodyY + floor((m.headH - T.fontH.meta) / 2)
    D.text(self, tr("ColRecipe"), lx + c.nameX, hy, "dim", "meta")
    D.text(self, tr("ColRecorded"), lx + c.recordedX, hy, "dim", "meta")
    D.text(self, tr("ColKnown"), lx + c.knownX, hy, "dim", "meta")
    D.text(self, tr("ColRecoverable"), lx + c.recoverableX, hy, "dim", "meta")
end

-- ---------------------------------------------------------------- ajuda

function W:renderHelp(m)
    local x, y, w = m.ix, m.iy, m.iw
    local bottom = m.bottom
    local textW = w - ICON - T.space.sm

    local function heading(icon, color, title)
        I.draw(self, icon, x, y + floor((T.fontH.section - ICON) / 2), ICON, color)
        D.text(self, title, x + ICON + T.space.sm, y, "text", "section")
        y = y + T.fontH.section + T.space.sm
    end
    local function paragraph(key)
        local lines = wrapLines(tr(key), textW, "body")
        if y + #lines * lineH("body") > bottom then return end
        y = y + drawLines(self, lines, x + ICON + T.space.sm, y, "label", "body") + T.space.sm
    end

    heading("info", "label", tr("HelpTitle"))
    paragraph("HelpLine1")
    paragraph("HelpLine2")
    y = y + T.space.sm

    local noticeText = tr("HelpImportantLine1") .. "\n" .. tr("HelpImportantLine2") .. "\n" .. tr("HelpBooks")
    local innerW = w - 2 * T.space.sm - T.accentBar - ICON - T.space.sm
    if y + noticeHeight(noticeText, innerW) <= bottom then
        y = y + self:drawNotice(x, y, w, "warn", "warning", tr("HelpImportant"), noticeText) + T.space.md
    end

    heading("check", "label", tr("Help_ReadTitle"))
    paragraph("HelpLine3")
end

-- ===================================================================== abrir

function UI.open(character, item)
    if not character or not item then return end
    if UI.instance then UI.instance:close() end
    SJZ.Client.activePlayerNum = character:getPlayerNum()
    local screenW = getCore():getScreenWidth()
    local screenH = getCore():getScreenHeight()
    local saved = character:getModData().SurvivalJournalZ_UI or {}
    -- A janela cresce com a fonte; o tamanho salvo pelo jogador vence.
    local scale = max(1, min(1.6, T.fontH.body / 14))
    local minW = min(MIN_W, max(420, screenW - 20))
    local minH = min(MIN_H, max(240, screenH - 20))
    local width = max(minW, min(tonumber(saved.width) or floor(DEFAULT_W * scale), screenW - 20))
    local height = max(minH, min(tonumber(saved.height) or floor(DEFAULT_H * scale), screenH - 20))
    local x = max(0, min(tonumber(saved.x) or floor((screenW - width) / 2), screenW - width))
    local y = max(0, min(tonumber(saved.y) or floor((screenH - height) / 2), screenH - height))

    local window = W:new(character, item, x, y, width, height)
    window.minimumWidth, window.minimumHeight = minW, minH
    window:initialise()
    window:addToUIManager()
    UI.instance = window
    if saved.minimized then window:onMinimize() end
    SJZ.Client.requestState(item:getID())
end

return UI
