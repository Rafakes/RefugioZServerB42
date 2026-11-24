-- ============================================================
-- RZ_Apoiador/Client.lua - janela do Passe da Temporada (em cima) e da
-- vitrine de beneficios do Apoiador (embaixo) + painel admin do passe.
--
-- Interface: RZ_UIKit (dependencia SOFT, como RankingZ/Eventos: sem
-- `require=` no mod.info; sem o kit a janela nao existe e o log avisa).
-- Entrada: menu ESC ("PASSE") e a tecla F9.
-- ============================================================

if isServer() and not isClient() then return end

require "RZ_Apoiador/Config"

local M = RZ_APOIADOR

-- RZ_UIKit e opcional: pergunta ANTES de dar require (um require que falha
-- marca o mod com [ERRORS] na lista do menu).
local function isModActive(modId)
    if not getActivatedMods then return nil end
    local ok, result = pcall(function()
        local mods = getActivatedMods()
        for i = 0, mods:size() - 1 do
            if mods:get(i) == modId then return true end
        end
        return false
    end)
    if not ok then return nil end
    return result
end

if isModActive("RZ_UIKit") ~= false then
    pcall(require, "RZUI/Window")
    pcall(require, "RZUI/Button")
    pcall(require, "RZUI/Icons")
    pcall(require, "RZUI/List")
    pcall(require, "RZUI/Toast")
end

if not (RZUI and RZUI.T and RZUI.Draw and RZUI.Window and RZUI.Button and RZUI.List) then
    print("[RZ_Apoiador] RZ_UIKit nao encontrado: janela do passe desativada.")
    return
end

require "ISUI/ISTextEntryBox"

local T = RZUI.T
local D = RZUI.Draw

-- ------------------------------------------------------------ textos

local function tr(key, fallback, a1, a2)
    local full = "UI_RZAPO_" .. key
    local text = getText(full, a1, a2)
    if text == nil or text == full or text == "" then
        text = fallback or full
        if a1 ~= nil then text = text:gsub("%%1", tostring(a1)) end
        if a2 ~= nil then text = text:gsub("%%2", tostring(a2)) end
    end
    return text
end

local function formatSpan(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    local days = math.floor(seconds / 86400)
    local hours = math.floor((seconds % 86400) / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    if days > 0 then return string.format("%dd %02dh", days, hours) end
    if hours > 0 then return string.format("%dh %02dm", hours, minutes) end
    return string.format("%dm", math.max(1, minutes))
end

local function formatDate(epoch)
    local ok, text = pcall(os.date, "%d/%m %H:%M", epoch)
    return ok and text or "?"
end

-- ------------------------------------------------------------ estado

local state = nil          -- ultimo snapshot do servidor
local receivedAt = 0
local openUI

local function serverNow()
    if not state then return os.time() end
    return (state.serverTime or os.time()) + (os.time() - receivedAt)
end

local function requestState()
    local player = getPlayer()
    if player and isClient() then sendClientCommand(player, M.MOD_ID, M.Commands.RequestState, {}) end
end

local function toSet(list)
    local set = {}
    for _, d in ipairs(list or {}) do set[tonumber(d)] = true end
    return set
end

-- ------------------------------------------------------------ helpers de desenho

local texCache = {}

-- Textura do item do script (ou nil). Cacheada: roda a cada quadro.
local function itemTexture(fullType)
    if not fullType then return nil end
    local cached = texCache[fullType]
    if cached ~= nil then return cached or nil end
    local tex = nil
    pcall(function()
        local si = getScriptManager():FindItem(fullType)
        if si then
            tex = si:getNormalTexture()
            if not tex then
                local icon = si:getIcon()
                if icon and icon ~= "" then tex = getTexture("Item_" .. icon) end
            end
        end
    end)
    texCache[fullType] = tex or false
    return tex
end

local function rewardItemType(reward)
    if reward.kind == "voucher" then return reward.item or "Base.zPointsVoucher" end
    if reward.items and reward.items[1] then return reward.items[1].item end
    return reward.item
end

-- Pilula: contorno na cor do estado + icone + texto (estado nunca so por cor).
local function drawChip(ui, rightX, y, text, color, icon)
    local tw = D.textW(text, "meta")
    local h = T.snap(T.fontH.meta + 6)
    local w = tw + T.space.sm * 2 + (icon and 16 or 0)
    local x = rightX - w
    D.fill(ui, x, y, w, h, "chip", "content")
    D.outline(ui, x, y, w, h, "chip", color)
    local tx = x + T.space.sm
    if icon and RZUI.Icons then
        RZUI.Icons.draw(ui, icon, tx - 2, y + math.floor((h - 12) / 2), 12, color)
        tx = tx + 14
    end
    D.text(ui, text, tx, y + math.floor((h - T.fontH.meta) / 2), color, "meta")
    return x, w, h
end

local function fitButtonW(text)
    return D.textW(text, "body") + 16 + T.space.lg * 2 + T.space.sm
end

-- ------------------------------------------------------------ janela principal

RZApoWindow = RZUI.Window:derive("RZApoWindow")

local WIN_W = 780
local COLS = 4
local CARD_H = T.snap(T.space.sm * 2 + T.fontH.meta * 2 + T.fontH.body + 4)
local ICON_BOX = 40
local GAP = T.space.sm

function RZApoWindow:new(x, y)
    local o = RZUI.Window.new(self, x, y, WIN_W, 600, tr("Title", "Passe e Apoiador"))
    o.cards = {}
    return o
end

function RZApoWindow:createChildren()
    RZUI.Window.createChildren(self)
    self.adminBtn = RZUI.Button:new(0, 0, T.btnH, T.btnH, "", self, self.onAdmin, { kind = "ghost", icon = "gear" })
    self.adminBtn.tooltip = tr("Admin_Title", "Passe - Administracao")
    self.adminBtn:initialise()
    self:addChild(self.adminBtn)
    self.adminBtn:setVisible(false)
end

function RZApoWindow:onAdmin()
    if RZApoAdminWindow and RZApoAdminWindow.toggle then RZApoAdminWindow.toggle() end
end

function RZApoWindow:isMouseIn(x, y, w, h)
    local mx, my = self:getMouseX(), self:getMouseY()
    return mx >= x and mx <= x + w and my >= y and my <= y + h
end

-- Cabecalho: temporada, situacao do passe e barra de progresso da temporada.
function RZApoWindow:drawHeader(season, x, y, w)
    local barH = 6
    local h = T.snap(T.space.md * 2 + T.fontH.meta + T.fontH.title + T.fontH.body + T.space.sm + barH + 6)
    D.fill(self, x, y, w, h, "card", "card")
    D.outline(self, x, y, w, h, "card", "border")
    D.accentLine(self, x + T.pad, y, 48)

    local tx, ty = x + T.pad, y + T.space.md
    D.text(self, tr("Season_Label", "PASSE DA TEMPORADA"), tx, ty, "dim", "meta")
    ty = ty + T.fontH.meta
    local name = season.valid and tostring(season.name) or tr("Season_None", "Sem temporada")
    D.text(self, name, tx, ty, "text", "title")
    ty = ty + T.fontH.title

    local now = serverNow()
    local sub, frac
    if not season.valid then
        sub, frac = tr("Season_Invalid", "Temporada nao configurada."), 0
    elseif now > (season.endEpoch or 0) then
        sub, frac = tr("Season_Ended", "Temporada encerrada."), 1
    elseif now < (season.startEpoch or 0) then
        sub, frac = tr("Season_StartsIn", "Comeca em %1", formatSpan((season.startEpoch or 0) - now)), 0
    else
        sub = tr("Season_Day", "Dia %1 de %2", season.day or 0, season.length or 0) .. "   -   " ..
            tr("Season_EndsIn", "termina em %1", formatSpan((season.endEpoch or 0) - now))
        local total = math.max(1, (season.endEpoch or 0) - (season.startEpoch or 0))
        frac = math.max(0, math.min(1, (now - (season.startEpoch or 0)) / total))
    end
    D.text(self, sub, tx, ty, "label", "body")
    ty = ty + T.fontH.body + T.space.sm

    local barW = w - T.pad * 2
    D.rect(self, tx, ty, barW, barH, "content")
    if frac > 0 then D.rect(self, tx, ty, math.max(2, math.floor(barW * frac)), barH, "info") end

    -- direita: situacao do passe (+ validade da liberacao manual) e botao admin
    local rightX = x + w - T.pad
    local chipText, chipColor, chipIcon
    if state.hasPass then
        chipText = state.passSource == "role" and tr("Pass_Role", "PASSE ATIVO (cargo)") or tr("Pass_Manual", "PASSE ATIVO")
        chipColor, chipIcon = "good", "check"
    else
        chipText, chipColor, chipIcon = tr("Pass_None", "SEM PASSE"), "warn", "lock"
    end
    local chipX, _, chipH = drawChip(self, rightX, y + T.space.md, chipText, chipColor, chipIcon)
    if state.hasPass and state.passSource == "manual" and state.passExpiresAt then
        local exp = tr("Pass_Until", "ate %1", formatDate(state.passExpiresAt))
        D.text(self, exp, rightX - D.textW(exp, "meta"), y + T.space.md + chipH + 4, "label", "meta")
    end
    if self.adminBtn then
        local show = state.isAdmin == true
        self.adminBtn:setVisible(show)
        if show then
            self.adminBtn:setX(chipX - T.btnH - T.space.sm)
            self.adminBtn:setY(y + T.space.md + math.floor((chipH - T.btnH) / 2))
        end
    end
    return y + h
end

-- Um cartao de recompensa. Devolve true se for clicavel.
function RZApoWindow:drawCard(reward, cx, cy, cardW, claimed, canClaimTrack, season)
    local now = serverNow()
    local unlockAt = (season.startEpoch or 0) + (reward.day - 1) * 86400
    local unlocked = season.active and reward.day <= (season.day or 0)
    local available = (not claimed) and unlocked and canClaimTrack
    local passBlocked = (not claimed) and (not canClaimTrack)
    local hovered = available and self:isMouseIn(cx, cy, cardW, CARD_H)

    local fade = (claimed or (not available)) and 0.55 or 1
    D.fill(self, cx, cy, cardW, CARD_H, "card", hovered and "hover" or "card")
    local border = "border"
    if available then border = hovered and "accentHot" or "accent" elseif claimed then border = "good" end
    D.outline(self, cx, cy, cardW, CARD_H, "card", border)

    -- caixa do icone
    local ix, iy = cx + T.space.sm, cy + math.floor((CARD_H - ICON_BOX) / 2)
    D.fill(self, ix, iy, ICON_BOX, ICON_BOX, "chip", "content")
    local tex = itemTexture(rewardItemType(reward))
    if tex then
        self:drawTextureScaledAspect(tex, ix + 4, iy + 4, ICON_BOX - 8, ICON_BOX - 8, fade, 1, 1, 1)
    elseif RZUI.Icons then
        RZUI.Icons.draw(self, reward.kind == "voucher" and "coin" or "gift", ix + 8, iy + 8, 24, "label", fade)
    end

    -- texto
    local tx = ix + ICON_BOX + T.space.sm
    local textW = cx + cardW - T.space.sm - tx
    local statusText, statusColor, statusIcon
    if claimed then statusText, statusColor, statusIcon = tr("Card_Claimed", "RESGATADO"), "good", "check"
    elseif available then statusText, statusColor, statusIcon = tr("Card_Claim", "RESGATAR"), "text", "gift"
    elseif passBlocked then statusText, statusColor, statusIcon = tr("Card_NeedPass", "SO PASSE"), "warn", "lock"
    elseif season.active or now < unlockAt then
        statusText, statusColor, statusIcon = tr("Card_In", "em %1", formatSpan(unlockAt - now)), "dim", "clock"
    else statusText, statusColor, statusIcon = tr("Card_Missed", "ENCERRADO"), "dim", "clock" end

    -- 3 linhas: DIA N / nome do premio / estado (icone + texto)
    local ly = cy + math.floor((CARD_H - T.fontH.meta * 2 - T.fontH.body - 4) / 2)
    D.text(self, tr("Card_Day", "DIA %1", reward.day), tx, ly, "dim", "meta")
    ly = ly + T.fontH.meta + 2
    D.text(self, D.truncate(tostring(reward.label or "?"), textW, "body"), tx, ly,
        (claimed or not available) and "label" or "text", "body")
    ly = ly + T.fontH.body + 2
    if RZUI.Icons then RZUI.Icons.draw(self, statusIcon, tx, ly + math.floor((T.fontH.meta - 12) / 2), 12, statusColor) end
    D.text(self, D.truncate(statusText, textW - 16, "meta"), tx + 16, ly, statusColor, "meta")
    return available
end

-- Trilha: cabecalho (titulo, contagem, selo) + grade de cartoes. Devolve o y abaixo.
function RZApoWindow:drawTrack(title, rewards, claimedSet, x, y, w, track, canClaimTrack, season, premium)
    local count = 0
    for _, r in ipairs(rewards) do if claimedSet[r.day] then count = count + 1 end end

    D.text(self, title, x, y, "text", "section")
    local afterTitle = x + D.textW(title, "section") + T.space.md
    if premium then
        local chipText = tr("Track_Premium", "PREMIUM")
        local cw = D.textW(chipText, "meta") + T.space.sm * 2 + 16
        drawChip(self, afterTitle + cw, y + math.floor((T.fontH.section - T.snap(T.fontH.meta + 6)) / 2), chipText, "rarityLegendary", "star")
    end
    local countText = tr("Track_Count", "%1/%2 resgatadas", count, #rewards)
    D.text(self, countText, x + w - D.textW(countText, "meta"), y + math.floor((T.fontH.section - T.fontH.meta) / 2), "label", "meta")
    y = y + T.fontH.section + T.space.xs

    if premium and not canClaimTrack then
        D.text(self, tr("Track_PassHint", "Trilha exclusiva de quem tem o Passe da Temporada. Fale com a administracao."), x, y, "warn", "meta")
        y = y + T.fontH.meta + T.space.xs
    end

    local cardW = math.floor((w - GAP * (COLS - 1)) / COLS)
    for i, reward in ipairs(rewards) do
        local col = (i - 1) % COLS
        local row = math.floor((i - 1) / COLS)
        local cx = x + col * (cardW + GAP)
        local cy = y + row * (CARD_H + GAP)
        if self:drawCard(reward, cx, cy, cardW, claimedSet[reward.day] == true, canClaimTrack, season) then
            self.cards[#self.cards + 1] = { x = cx, y = cy, w = cardW, h = CARD_H, track = track, day = reward.day }
        end
    end
    local rows = math.max(1, math.ceil(#rewards / COLS))
    return y + rows * (CARD_H + GAP)
end

-- Vitrine do Apoiador: cartao com detalhe vermelho, grade 2x2 e chamada.
function RZApoWindow:drawBenefits(x, y, w)
    local benefits = M.Benefits or {}
    local cols = 2
    local cellGap = T.space.sm
    local cellH = T.snap(T.fontH.body + T.fontH.meta + T.space.sm * 2 + 2)
    local rows = math.ceil(#benefits / cols)
    local headH = T.fontH.section + T.space.sm
    local footH = (M.BenefitsFooter and M.BenefitsFooter ~= "") and (T.fontH.body + T.space.md) or 0
    local h = T.pad * 2 + headH + rows * cellH + math.max(0, rows - 1) * cellGap + footH

    D.fill(self, x, y, w, h, "card", "card")
    D.outline(self, x, y, w, h, "card", "border")
    D.accentLine(self, x + T.pad, y, 48)

    local ix, iy = x + T.pad, y + T.pad
    if RZUI.Icons then RZUI.Icons.draw(self, "star", ix, iy + math.floor((T.fontH.section - 16) / 2), 16, "gold") end
    D.text(self, tr("Benefits_Title", "SEJA APOIADOR"), ix + 22, iy, "text", "section")
    local subtitle = tr("Benefits_Sub", "Ajude o servidor e ganhe vantagens")
    D.text(self, subtitle, x + w - T.pad - D.textW(subtitle, "meta"), iy + math.floor((T.fontH.section - T.fontH.meta) / 2), "label", "meta")
    iy = iy + headH

    local innerW = w - T.pad * 2
    local cellW = math.floor((innerW - cellGap * (cols - 1)) / cols)
    for i, b in ipairs(benefits) do
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        local cx = ix + col * (cellW + cellGap)
        local cy = iy + row * (cellH + cellGap)
        D.fill(self, cx, cy, cellW, cellH, "chip", "content")
        local iconY = cy + math.floor((cellH - 24) / 2)
        if RZUI.Icons then RZUI.Icons.draw(self, b.icon or "star", cx + T.space.sm, iconY, 24, "gold") end
        local tx = cx + T.space.sm + 24 + T.space.sm
        local maxW = cx + cellW - T.space.sm - tx
        local ty = cy + math.floor((cellH - T.fontH.body - T.fontH.meta - 2) / 2)
        D.text(self, D.truncate(tostring(b.title or ""), maxW, "body"), tx, ty, "text", "body")
        D.text(self, D.truncate(tostring(b.desc or ""), maxW, "meta"), tx, ty + T.fontH.body + 2, "label", "meta")
    end

    if footH > 0 then
        local fy = iy + rows * cellH + math.max(0, rows - 1) * cellGap + T.space.md
        if RZUI.Icons then RZUI.Icons.draw(self, "megaphone", ix, fy + math.floor((T.fontH.body - 16) / 2), 16, "label") end
        D.text(self, D.truncate(M.BenefitsFooter, innerW - 22, "body"), ix + 22, fy, "label", "body")
    end
    return y + h
end

function RZApoWindow:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed then return end
    self.cards = {}

    local cx, cy, cw, ch = self:contentRect()
    if not state then
        D.text(self, tr("Loading", "Carregando..."), cx, cy, "label", "body")
        return
    end

    local season = state.season or {}
    local x, y, w = cx, cy, cw

    y = self:drawHeader(season, x, y, w) + T.space.md
    y = self:drawTrack(tr("Track_Free", "TRILHA GRATIS"), M.FreeTrack, toSet(state.claimedFree), x, y, w, "free", true, season, false)
    y = y + T.space.sm
    y = self:drawTrack(tr("Track_Pass", "TRILHA DO PASSE"), M.PassTrack, toSet(state.claimedPass), x, y, w, "pass", state.hasPass == true, season, true)
    y = y + T.space.sm
    y = self:drawBenefits(x, y, w)

    local wantH = (y - cy) + (self:getHeight() - ch)
    wantH = math.min(wantH, getCore():getScreenHeight() - 40)
    if math.abs(self:getHeight() - wantH) > 1 then self:setHeight(wantH) end
end

function RZApoWindow:onMouseUp(x, y)
    ISCollapsableWindow.onMouseUp(self, x, y)
    for _, card in ipairs(self.cards or {}) do
        if x >= card.x and x <= card.x + card.w and y >= card.y and y <= card.y + card.h then
            local player = getPlayer()
            if player and isClient() then
                getSoundManager():playUISound("UIActivateButton")
                sendClientCommand(player, M.MOD_ID, M.Commands.Claim, { track = card.track, day = card.day })
            end
            return true
        end
    end
end

function RZApoWindow.toggle()
    local inst = RZApoWindow.instance
    if inst and inst.javaObject then
        inst:setVisible(not inst:getIsVisible())
        if inst:getIsVisible() then inst:bringToTop(); requestState() end
        return inst
    end
    local core = getCore()
    inst = RZApoWindow:new(math.floor((core:getScreenWidth() - WIN_W) / 2), 40)
    inst:initialise()
    inst:addToUIManager()
    inst:setVisible(true)
    inst:bringToTop()
    RZApoWindow.instance = inst
    requestState()
    return inst
end

openUI = function() RZApoWindow.toggle() end

-- ------------------------------------------------------------ painel admin

RZApoAdminWindow = RZUI.Window:derive("RZApoAdminWindow")

local ADMIN_W = 480
local RESULTS_H = 156
local GRANTS_H = 132

local admin = { results = {}, grants = {}, byName = {}, lastQuery = nil, queryAt = 0 }

local function adminRequestSearch(query)
    local player = getPlayer()
    if not (player and isClient()) then return end
    admin.byName = {}
    admin.lastQuery = query
    sendClientCommand(player, M.MOD_ID, M.Commands.SearchPlayers, { query = query })
    -- Mesma busca do Server Shop (online + offline) quando ele esta instalado;
    -- sem o mod o servidor simplesmente ignora o modulo.
    sendClientCommand(player, "ServerShop", "searchPlayers", { query = query })
end

local function adminRebuildResults()
    local list = {}
    for _, entry in pairs(admin.byName) do list[#list + 1] = entry end
    table.sort(list, function(a, b)
        if a.online ~= b.online then return a.online end
        return string.lower(a.username) < string.lower(b.username)
    end)
    local items = {}
    for _, e in ipairs(list) do
        items[#items + 1] = { label = e.username, icon = "user", right = e.online and tr("Admin_Online", "online") or tr("Admin_Offline", "offline"), username = e.username }
    end
    admin.results = items
    local win = RZApoAdminWindow.instance
    if win and win.resultList then win.resultList:setItems(items, true) end
end

local function adminRebuildGrants()
    local items = {}
    for _, g in ipairs(admin.grants or {}) do
        local right = g.expiresAt and tr("Pass_Until", "ate %1", formatDate(g.expiresAt)) or ""
        items[#items + 1] = { label = g.username, icon = "ticket", right = right, username = g.username }
    end
    local win = RZApoAdminWindow.instance
    if win and win.grantList then win.grantList:setItems(items, true) end
end

function RZApoAdminWindow:new(x, y)
    return RZUI.Window.new(self, x, y, ADMIN_W, 600, tr("Admin_Title", "Passe - Administracao"))
end

function RZApoAdminWindow:createChildren()
    RZUI.Window.createChildren(self)
    local cx, cy, cw = self:contentRect()
    local y = cy

    -- 1) busca
    self.searchTitleY = y
    y = y + T.fontH.section + T.space.sm
    self.searchEntry = ISTextEntryBox:new("", cx, y, cw, T.btnH)
    self.searchEntry:initialise()
    self.searchEntry:instantiate()
    self:addChild(self.searchEntry)
    y = y + T.btnH + T.space.sm

    self.resultList = RZUI.List:new(cx, y, cw, RESULTS_H)
    self.resultList:setEmptyText(tr("Admin_NoResults", "Nenhum jogador encontrado."))
    self.resultList:setOnSelect(self, function(win, item) win.selected = item and item.username or nil end)
    self:addChild(self.resultList)
    y = y + RESULTS_H + T.space.md

    -- 2) liberar: selecionado / dias / botao (cada um na sua linha, sem sobrepor)
    self.selectedY = y
    y = y + T.fontH.body + T.space.sm
    self.daysLabelY = y
    y = y + T.fontH.meta + T.space.xs
    self.daysEntry = ISTextEntryBox:new("", cx, y, 72, T.btnH)
    self.daysEntry:initialise()
    self.daysEntry:instantiate()
    self.daysEntry:setOnlyNumbers(true)
    self:addChild(self.daysEntry)
    self.daysY = y
    local grantText = tr("Admin_Grant", "LIBERAR PASSE")
    local grantW = fitButtonW(grantText)
    self.grantBtn = RZUI.Button:new(cx + cw - grantW, y, grantW, T.btnH, grantText, self, self.onGrant, { kind = "primary", icon = "check" })
    self.grantBtn:initialise()
    self:addChild(self.grantBtn)
    y = y + T.btnH + T.space.lg

    -- 3) liberacoes ativas
    self.grantsTitleY = y
    y = y + T.fontH.section + T.space.sm
    self.grantList = RZUI.List:new(cx, y, cw, GRANTS_H)
    self.grantList:setEmptyText(tr("Admin_NoGrants", "Nenhuma liberacao manual ativa."))
    self.grantList:setOnSelect(self, function(win, item) win.selectedGrant = item and item.username or nil end)
    self:addChild(self.grantList)
    y = y + GRANTS_H + T.space.sm

    local revokeText = tr("Admin_Revoke", "REVOGAR")
    local revokeW = fitButtonW(revokeText)
    self.revokeBtn = RZUI.Button:new(cx + cw - revokeW, y, revokeW, T.btnH, revokeText, self, self.onRevoke, { kind = "danger", icon = "trash" })
    self.revokeBtn:initialise()
    self:addChild(self.revokeBtn)
    self.revokeHintY = y + math.floor((T.btnH - T.fontH.meta) / 2)
    y = y + T.btnH

    self:setHeight(y + T.padWindow)
    adminRequestSearch("")
end

function RZApoAdminWindow:onGrant()
    if not self.selected then
        if RZUI.Toast then RZUI.Toast.show(tr("Admin_PickFirst", "Escolha um jogador na lista."), "warn") end
        return
    end
    local days = tonumber(self.daysEntry:getText()) or 0
    local player = getPlayer()
    if player and isClient() then
        sendClientCommand(player, M.MOD_ID, M.Commands.GrantPass, { username = self.selected, days = days })
    end
end

function RZApoAdminWindow:onRevoke()
    local name = self.selectedGrant
    if not name then
        if RZUI.Toast then RZUI.Toast.show(tr("Admin_PickGrant", "Escolha uma liberacao na lista."), "warn") end
        return
    end
    local player = getPlayer()
    if player and isClient() then
        sendClientCommand(player, M.MOD_ID, M.Commands.RevokePass, { username = name })
    end
end

function RZApoAdminWindow:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed then return end
    local cx, cy, cw = self:contentRect()

    D.text(self, tr("Admin_Search", "BUSCAR JOGADOR"), cx, self.searchTitleY, "text", "section")
    local hint = tr("Admin_SearchSub", "online e offline")
    D.text(self, hint, cx + cw - D.textW(hint, "meta"), self.searchTitleY + math.floor((T.fontH.section - T.fontH.meta) / 2), "dim", "meta")

    -- busca com atraso: so dispara 400 ms depois da ultima tecla
    local text = self.searchEntry and self.searchEntry:getText() or ""
    if text ~= (admin.lastQuery or "") then
        if admin.queryAt == 0 then admin.queryAt = getTimestampMs() end
        if getTimestampMs() - admin.queryAt > 400 then
            admin.queryAt = 0
            adminRequestSearch(text)
        end
    else
        admin.queryAt = 0
    end
    local okF, focused = pcall(function() return self.searchEntry:isFocused() end)
    if text == "" and self.searchEntry and not (okF and focused) then
        D.text(self, tr("Admin_SearchHint", "Digite o nick..."), cx + 6, self.searchEntry:getY() + math.floor((T.btnH - T.fontH.body) / 2), "dim", "body")
    end

    if self.selected then
        if RZUI.Icons then RZUI.Icons.draw(self, "user", cx, self.selectedY + math.floor((T.fontH.body - 16) / 2), 16, "good") end
        D.text(self, tr("Admin_Selected", "Selecionado: %1", self.selected), cx + 20, self.selectedY, "good", "body")
    else
        D.text(self, tr("Admin_NoneSelected", "Nenhum jogador selecionado"), cx, self.selectedY, "dim", "body")
    end
    D.text(self, tr("Admin_DaysLabel", "DIAS DE PASSE"), cx, self.daysLabelY, "label", "meta")
    D.text(self, tr("Admin_DaysHint", "vazio = ate o fim da temporada"), cx + 72 + T.space.sm, self.daysY + math.floor((T.btnH - T.fontH.meta) / 2), "dim", "meta")

    D.rect(self, cx, self.grantsTitleY - T.space.sm, cw, 1, "border")
    D.text(self, tr("Admin_Grants", "LIBERACOES MANUAIS"), cx, self.grantsTitleY, "text", "section")
    local note = tr("Admin_RoleNote", "quem tem o cargo nao aparece aqui")
    D.text(self, note, cx + cw - D.textW(note, "meta"), self.grantsTitleY + math.floor((T.fontH.section - T.fontH.meta) / 2), "dim", "meta")
end

function RZApoAdminWindow.toggle()
    local inst = RZApoAdminWindow.instance
    if inst and inst.javaObject then
        inst:close()
        return
    end
    local core = getCore()
    inst = RZApoAdminWindow:new(math.floor((core:getScreenWidth() - ADMIN_W) / 2) + 60, 80)
    inst:initialise()
    inst:addToUIManager()
    inst:setVisible(true)
    inst:bringToTop()
    RZApoAdminWindow.instance = inst
end

function RZApoAdminWindow:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    RZApoAdminWindow.instance = nil
end

-- ------------------------------------------------------------ rede

local function onServerCommand(module, command, args)
    args = args or {}
    if module == "ServerShop" then
        if command == "playerSearchResults" and RZApoAdminWindow.instance then
            for _, m in ipairs(args.matches or {}) do
                if m.username and not admin.byName[string.lower(m.username)] then
                    admin.byName[string.lower(m.username)] = { username = m.username, online = m.online == true }
                end
            end
            adminRebuildResults()
        end
        return
    end
    if module ~= M.MOD_ID then return end

    if command == M.Commands.State then
        state = args
        receivedAt = os.time()
    elseif command == M.Commands.Notice then
        if RZUI.Toast then RZUI.Toast.show(tostring(args.message or ""), args.ok and "good" or "bad") end
    elseif command == M.Commands.SearchResults then
        for _, m in ipairs(args.matches or {}) do
            admin.byName[string.lower(m.username)] = { username = m.username, online = m.online == true }
        end
        if args.grants then admin.grants = args.grants end
        adminRebuildResults()
        adminRebuildGrants()
    end
end

local function onKeyPressed(key)
    if key == ((Keyboard and Keyboard.KEY_F9) or 67) then openUI() end
    if key == ((Keyboard and Keyboard.KEY_ESCAPE) or 1) and RZApoWindow.instance and RZApoWindow.instance:getIsVisible() then
        RZApoWindow.instance:setVisible(false)
    end
end

-- ------------------------------------------------------------ menu ESC
-- Mesma tecnica do Eventos (REFZ07_EVE): posicao derivada so da ancora
-- vanilla; slot 3 (Server Shop = 1, Eventos = 2).

local MENU_SLOT = 3
local MENU_ENTRY_SPACING = 16

local function bottomPanelAnchor(screen)
    for _, candidate in ipairs({ screen.quitToDesktopOption, screen.quitToDesktop, screen.exitOption }) do
        if type(candidate) == "table" and type(candidate.x) == "number" and type(candidate.y) == "number" then
            return candidate
        end
    end
    return nil
end

local function layoutEntry(entry)
    local screen = entry.rzapoScreen or MainScreen.instance
    if not screen then return end
    local anchor = bottomPanelAnchor(screen)
    if not anchor then return end
    local step = entry:getHeight()
    if type(step) ~= "number" or step <= 0 then step = anchor:getHeight() end
    step = step + MENU_ENTRY_SPACING
    entry:setX(anchor.x)
    entry:setY(anchor.y + step * MENU_SLOT)
    entry:setWidth(anchor.width)
end

local function guardPanelHeight(panel, entry)
    if panel.__rzapoHeightGuard then return end
    panel.__rzapoHeightGuard = true
    local baseSetHeight = panel.setHeight
    panel.setHeight = function(target, height)
        local ok, bottom = pcall(entry.getBottom, entry)
        if ok and type(bottom) == "number" and type(height) == "number" and bottom > height then height = bottom end
        return baseSetHeight(target, height)
    end
end

local function attachEntryPrerender(screen, entry)
    local basePrerender = screen.prerenderBottomPanelLabel
    entry.prerender = function(target)
        layoutEntry(target)
        if basePrerender then basePrerender(target) end
    end
end

local function patchMainScreen()
    if type(MainScreen) ~= "table" or MainScreen.__RZApoPatched then return false end
    MainScreen.__RZApoPatched = true
    local baseInstantiate = MainScreen.instantiate

    function MainScreen:instantiate()
        baseInstantiate(self)
        if not self.inGame or not isClient() then return end
        if self.rzapoOption then
            attachEntryPrerender(self, self.rzapoOption)
            layoutEntry(self.rzapoOption)
            return
        end
        if not self.bottomPanel then return end
        local anchor = bottomPanelAnchor(self)
        if not anchor then return end

        local labelHeight = getTextManager():getFontHeight(UIFont.Large) + 16 -- rzui-lint: ok (menu ESC vanilla usa Large)
        local a, r, g, b = T.rgba("accentHot")
        local entry = ISLabel:new(anchor.x, anchor.y + (labelHeight + MENU_ENTRY_SPACING) * MENU_SLOT, labelHeight,
            tr("Esc_Entry", "PASSE E APOIADOR"), r, g, b, a, UIFont.Large, true) -- rzui-lint: ok (menu ESC vanilla usa Large)
        entry.internal = "RZ_APOIADOR"
        entry.rzapoScreen = self
        entry:initialise()
        entry:setWidth(anchor.width)
        entry.onMouseDown = function()
            getSoundManager():playUISound("UIActivateMainMenuItem")
            openUI()
        end
        entry.onMouseMove = function(target) if target.fade then target.fade:setFadeIn(true) end end
        entry.onMouseMoveOutside = function(target) if target.fade then target.fade:setFadeIn(false) end end
        entry.fade = UITransition.new()
        entry.fade:setFadeIn(false)
        attachEntryPrerender(self, entry)
        self.bottomPanel:addChild(entry)
        self.rzapoOption = entry
        guardPanelHeight(self.bottomPanel, entry)
        layoutEntry(entry)
    end
    return true
end

Events.OnServerCommand.Add(onServerCommand)
Events.OnKeyPressed.Add(onKeyPressed)
Events.OnCreatePlayer.Add(function() requestState() end)
if Events.OnGameBoot then Events.OnGameBoot.Add(patchMainScreen) else patchMainScreen() end

print("[RZ_Apoiador] cliente carregado.")
