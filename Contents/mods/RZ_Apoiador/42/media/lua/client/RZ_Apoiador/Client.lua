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
    pcall(require, "RZUI/Art")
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

local function fitButtonW(text)
    return D.textW(text, "body") + 16 + T.space.lg * 2 + T.space.sm
end

-- ------------------------------------------------------------ ilustracoes
-- Arte do kit (RZUI.Art, media/ui/RZUI/art/). Ausente = nil: a janela cai no
-- icone do item / glifo do kit, nunca da erro.

local function art(name)
    return (RZUI.Art and name) and RZUI.Art.get(name) or nil
end

-- Ilustracao da recompensa (Config pode forcar com reward.art = "<pasta/nome>" ou so "<nome>").
local function rewardArt(reward, grand)
    if reward.art then
        return art(reward.art:find("/") and reward.art or ("rewards/" .. reward.art))
    end
    if not RZUI.Art then return nil end
    if reward.kind == "voucher" then return art(RZUI.Art.forVoucher(reward.zPoints, grand)) end
    if grand then return art("rewards/bau") end
    if reward.kind == "bundle" then
        for _, it in ipairs(reward.items or {}) do
            if it.item == "Base.Bandage" or it.item == "Base.Disinfectant" then return art("rewards/kit_curativos") end
        end
        return art("rewards/presente")
    end
    return art(RZUI.Art.forItem(reward.item))
end

-- Beneficio -> ilustracao (b.art no Config, ou pelo icone).
local BENEFIT_ART = { star = "benefits/apoiador", coin = "benefits/zpoints", home = "benefits/safehouse", car = "benefits/veiculo" }
local function benefitArt(b)
    if b.art then return art(b.art:find("/") and b.art or ("benefits/" .. b.art)) end
    return art(BENEFIT_ART[b.icon or ""])
end

-- ------------------------------------------------------------ janela principal
-- Layout "passe de batalha": cabecalho com contagem regressiva, regua de dias
-- com a linha de progresso e as duas trilhas alinhadas por dia (coluna = dia).
-- Se os dias nao couberem na tela, a regua e as trilhas rolam na horizontal
-- (roda do mouse ou setas).

RZApoWindow = RZUI.Window:derive("RZApoWindow")

local floor, max, min = math.floor, math.max, math.min

local GAP = T.space.sm
local COL_IDEAL = 116      -- largura de coluna usada para escolher a largura da janela
local COL_MIN = 104        -- abaixo disto a linha do tempo passa a rolar
local ICON_BOX = 60
local MIN_WIN_W = 780
local FONT_HERO = UIFont.Large or T.font.title -- rzui-lint: ok (nome da temporada em destaque)
local DARK = { r = 0.09, g = 0.08, b = 0.07, a = 1 }  -- rzui-lint: ok (texto escuro sobre o dourado solido)

local function heroH() return getTextManager():getFontHeight(FONT_HERO) end

-- Dias que aparecem na regua: uniao dos dias das duas trilhas.
local function seasonDays()
    local seen, days = {}, {}
    for _, track in ipairs({ M.FreeTrack or {}, M.PassTrack or {} }) do
        for _, r in ipairs(track) do
            local d = tonumber(r.day)
            if d and not seen[d] then seen[d] = true; days[#days + 1] = d end
        end
    end
    table.sort(days)
    return days
end

local function byDay(track)
    local t = {}
    for _, r in ipairs(track or {}) do t[tonumber(r.day)] = r end
    return t
end

-- Ultimo premio da trilha do passe = grande premio (ou reward.grand = true).
local function isGrand(reward, track)
    if reward.grand ~= nil then return reward.grand == true end
    if track ~= "pass" then return false end
    local last = M.PassTrack and M.PassTrack[#M.PassTrack]
    return last == reward
end

local function desiredWidth()
    local n = max(4, #seasonDays())
    local w = n * COL_IDEAL + (n - 1) * GAP + T.padWindow * 2
    return max(MIN_WIN_W, min(w, getCore():getScreenWidth() - 40))
end

-- Quebra em ate maxLines linhas (a ultima ganha "..." se sobrar texto). Cacheado.
local wrapCache = {}
local function wrapLines(text, maxW, font, maxLines)
    text = tostring(text or "")
    local key = text .. "\0" .. maxW .. "\0" .. font .. "\0" .. maxLines
    local cached = wrapCache[key]
    if cached then return cached end
    local lines, cur = {}, ""
    for word in text:gmatch("%S+") do
        local cand = (cur == "") and word or (cur .. " " .. word)
        if cur == "" or D.textW(cand, font) <= maxW then
            cur = cand
        else
            lines[#lines + 1] = cur
            cur = word
        end
    end
    if cur ~= "" then lines[#lines + 1] = cur end
    if #lines > maxLines then
        local rest = table.concat(lines, " ", maxLines)
        for i = #lines, maxLines + 1, -1 do lines[i] = nil end
        lines[maxLines] = rest
    end
    for i, line in ipairs(lines) do
        if D.textW(line, font) > maxW then lines[i] = D.truncate(line, maxW, font) end
    end
    wrapCache[key] = lines
    return lines
end

local nameCache = {}
local function itemName(fullType)
    local cached = nameCache[fullType]
    if cached then return cached end
    local name = fullType
    pcall(function()
        local si = getScriptManager():FindItem(fullType)
        if si and si.getDisplayName then name = si:getDisplayName() or fullType end
    end)
    nameCache[fullType] = name
    return name
end

-- Pilula ancorada a esquerda: fundo na cor (alfa baixo ou solido), icone + texto.
local function pill(ui, x, y, text, color, icon, solid)
    local h = T.snap(T.fontH.meta + 8)
    local iconW = icon and 14 or 0
    local w = D.textW(text, "meta") + T.space.sm * 2 + iconW
    local fg = solid and DARK or color
    D.fill(ui, x, y, w, h, "chip", color, solid and 1 or 0.14)
    if not solid then D.outline(ui, x, y, w, h, "chip", color, 0.8) end
    local tx = x + T.space.sm
    if icon and RZUI.Icons then
        RZUI.Icons.draw(ui, icon, tx - 2, y + floor((h - 12) / 2), 12, fg)
        tx = tx + iconW
    end
    D.text(ui, text, tx, y + floor((h - T.fontH.meta) / 2), fg, "meta")
    return w, h
end

local function pulse()
    return 0.5 + 0.5 * math.sin(getTimestampMs() / 1000 * 4)
end

function RZApoWindow:new(x, y, w)
    local o = RZUI.Window.new(self, x, y, w or MIN_WIN_W, 600, tr("Title", "Passe e Apoiador"))
    o.cards = {}
    o.arrows = {}
    o.scrollX = 0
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
    return mx >= x and mx < x + w and my >= y and my < y + h
end

-- Situacao da temporada usada em varios pontos.
local function seasonStatus(season)
    local now = serverNow()
    if not season.valid then return "invalid", now end
    if now > (season.endEpoch or 0) then return "ended", now end
    if now < (season.startEpoch or 0) then return "soon", now end
    return "active", now
end

-- Cabecalho: banner ilustrado a direita, brasao + nome da temporada em destaque,
-- datas/dia, barra de progresso, contagem regressiva grande e situacao do passe.
-- As duas colunas sao empilhadas e a altura sai da mais alta (nada se sobrepoe
-- com fonte grande).
local EMBLEM = 72

function RZApoWindow:drawHeader(season, x, y, w)
    local status, now = seasonStatus(season)
    local barH = 8
    local pillH = T.snap(T.fontH.meta + 8)

    local chipText, chipColor, chipIcon
    if state.hasPass then
        chipText = state.passSource == "role" and tr("Pass_Role", "PASSE ATIVO (cargo)") or tr("Pass_Manual", "PASSE ATIVO")
        chipColor, chipIcon = "good", "check"
    else
        chipText, chipColor, chipIcon = tr("Pass_None", "SEM PASSE"), "warn", "lock"
    end
    local until_ = nil
    if state.hasPass and state.passSource == "manual" and state.passExpiresAt then
        until_ = tr("Pass_Until", "ate %1", formatDate(state.passExpiresAt))
    end
    local caption, value
    if status == "soon" then
        caption, value = tr("Count_Starts", "COMECA EM"), formatSpan((season.startEpoch or 0) - now)
    elseif status == "active" then
        caption, value = tr("Count_Ends", "TERMINA EM"), formatSpan((season.endEpoch or 0) - now)
    elseif status == "ended" then
        caption, value = tr("Count_Over", "TEMPORADA"), tr("Count_Closed", "ENCERRADA")
    end

    local leftH = max(EMBLEM, T.fontH.meta + heroH() + T.space.xs + T.fontH.body + T.space.md + barH)
    local rightH = pillH + (until_ and (T.fontH.meta + 2) or 0) + (caption and (T.space.sm + T.fontH.meta + heroH()) or 0)
    local h = T.snap(max(leftH, rightH) + T.space.lg * 2)

    -- fundo: cartao + banner + brilho dourado
    D.fill(self, x, y, w, h, "card", "card")
    local banner = art("banners/ruinas_entardecer")
    if banner then
        local bh = h - 2
        local bw = min(bh * 4, w - 2)
        self:drawTextureScaled(banner, x + w - 1 - bw, y + 1, bw, bh, 0.95, 1, 1, 1)
    end
    local glowH = floor(h * 0.6)
    for i = 0, glowH - 1, 2 do
        D.rect(self, x + 2, y + 2 + i, w - 4, 2, "gold", 0.07 * (1 - i / glowH))
    end
    D.outline(self, x, y, w, h, "card", "gold", 0.35)
    D.accentLine(self, x + T.pad, y, 64)

    -- direita (de cima para baixo): selo do passe, validade, contagem
    local rightX = x + w - T.pad
    local chipW = D.textW(chipText, "meta") + T.space.sm * 2 + 14
    local ry = y + T.space.lg
    D.fill(self, rightX - chipW, ry, chipW, pillH, "chip", "window", 0.85)
    pill(self, rightX - chipW, ry, chipText, chipColor, chipIcon)
    if self.adminBtn then
        local show = state.isAdmin == true
        self.adminBtn:setVisible(show)
        if show then
            self.adminBtn:setX(rightX - chipW - T.space.sm - T.btnH)
            self.adminBtn:setY(ry + floor((pillH - T.btnH) / 2))
        end
    end
    ry = ry + pillH
    local sa, sr, sg, sb = 0.85, 0, 0, 0   -- sombra do texto sobre o banner
    if until_ then
        self:drawTextRight(until_, rightX + 1, ry + 3, sr, sg, sb, sa, T.font.meta)
        D.text(self, until_, rightX, ry + 2, "label", "meta", "right")
        ry = ry + T.fontH.meta + 2
    end
    local countW = 0
    if caption then
        ry = ry + T.space.sm
        self:drawTextRight(caption, rightX + 1, ry + 1, sr, sg, sb, sa, T.font.meta)
        D.text(self, caption, rightX, ry, "label", "meta", "right")
        ry = ry + T.fontH.meta
        local ga, gr, gg, gb = D.comps("gold")
        self:drawTextRight(value, rightX + 2, ry + 2, sr, sg, sb, sa, FONT_HERO)
        self:drawTextRight(value, rightX, ry, gr, gg, gb, ga, FONT_HERO)
        countW = max(getTextManager():MeasureStringX(FONT_HERO, value), D.textW(caption, "meta"))
    end
    countW = max(countW, chipW + (state.isAdmin and (T.btnH + T.space.sm) or 0))

    -- esquerda: brasao + rotulo, nome, linha de datas e barra
    local emblem = art("emblems/temporada")
    local tx = x + T.pad + 4
    if emblem then
        self:drawTextureScaled(emblem, tx, y + floor((h - EMBLEM) / 2), EMBLEM, EMBLEM, 1, 1, 1, 1)
        tx = tx + EMBLEM + T.space.md
    end
    local ty = y + floor((h - leftH) / 2)
    if not emblem and RZUI.Icons then RZUI.Icons.draw(self, "trophy", tx, ty + floor((T.fontH.meta - 12) / 2), 12, "gold") end
    D.text(self, tr("Season_Label", "PASSE DA TEMPORADA"), tx + (emblem and 0 or 16), ty, "gold", "meta")
    ty = ty + T.fontH.meta
    local name = season.valid and tostring(season.name) or tr("Season_None", "Sem temporada")
    local na, nr, ng, nb = D.comps("text")
    self:drawText(name, tx, ty, nr, ng, nb, na, FONT_HERO)
    ty = ty + heroH() + T.space.xs

    local sub, frac
    if status == "invalid" then
        sub, frac = tr("Season_Invalid", "Temporada nao configurada."), 0
    else
        local dates = tr("Season_Dates", "%1 a %2", os.date("%d/%m", season.startEpoch or 0), os.date("%d/%m", season.endEpoch or 0))
        if status == "active" then
            sub = tr("Season_Day", "Dia %1 de %2", season.day or 0, season.length or 0) .. "   |   " .. dates
            local total = max(1, (season.endEpoch or 0) - (season.startEpoch or 0))
            frac = max(0, min(1, (now - (season.startEpoch or 0)) / total))
        elseif status == "ended" then
            sub, frac = tr("Season_Ended", "Temporada encerrada.") .. "   |   " .. dates, 1
        else
            sub, frac = dates .. "   |   " .. tr("Season_Length", "%1 dias", season.length or 0), 0
        end
    end
    D.text(self, sub, tx, ty, "label", "body")
    ty = ty + T.fontH.body + T.space.md

    local barW = max(80, min(floor(w * 0.45), (rightX - countW - T.space.lg * 2) - tx))
    D.fill(self, tx, ty, barW, barH, "chip", "window", 0.9)
    D.bar(self, tx, ty, barW, barH, frac * 100, "gold")
    return y + h
end

-- Regua: um no "DIA N" por coluna, ligados por uma linha que fica dourada ate hoje.
function RZApoWindow:drawRuler(season, days, colX, colW, y)
    local status = seasonStatus(season)
    local today = (status == "active" and (season.day or 0)) or (status == "ended" and math.huge) or 0
    local nodeH = T.snap(T.fontH.meta + 8)
    local midY = y + floor(nodeH / 2)
    local first, last = colX(1) + floor(colW / 2), colX(#days) + floor(colW / 2)
    D.rect(self, first, midY - 1, last - first, 2, "border")

    -- ate onde a linha dourada vai (interpola entre os dias da regua)
    local progX
    if today >= days[#days] then
        progX = last
    elseif today >= days[1] then
        for i = 1, #days - 1 do
            if today >= days[i] and today < days[i + 1] then
                local a, b = colX(i) + floor(colW / 2), colX(i + 1) + floor(colW / 2)
                progX = a + floor((b - a) * (today - days[i]) / (days[i + 1] - days[i]))
                break
            end
        end
    end
    if progX and progX > first then D.rect(self, first, midY - 1, progX - first, 2, "gold", 0.9) end

    for i, day in ipairs(days) do
        local text = tr("Card_Day", "DIA %1", day)
        local nw = D.textW(text, "meta") + T.space.sm * 2
        local nx = colX(i) + floor((colW - nw) / 2)
        local isToday = status == "active" and day == today
        if isToday then
            D.fill(self, nx - 2, y - 2, nw + 4, nodeH + 4, "chip", "gold", 0.25 + 0.2 * pulse())
            D.fill(self, nx, y, nw, nodeH, "chip", "gold")
            D.text(self, text, nx + T.space.sm, y + floor((nodeH - T.fontH.meta) / 2), DARK, "meta")
        elseif day <= today then
            D.fill(self, nx, y, nw, nodeH, "chip", "window")
            D.fill(self, nx, y, nw, nodeH, "chip", "gold", 0.16)
            D.outline(self, nx, y, nw, nodeH, "chip", "gold", 0.8)
            D.text(self, text, nx + T.space.sm, y + floor((nodeH - T.fontH.meta) / 2), "gold", "meta")
        else
            D.fill(self, nx, y, nw, nodeH, "chip", "window")
            D.outline(self, nx, y, nw, nodeH, "chip", "border")
            D.text(self, text, nx + T.space.sm, y + floor((nodeH - T.fontH.meta) / 2), "dim", "meta")
        end
    end
    return y + nodeH
end

local function tileHeight()
    return T.snap(T.space.sm + ICON_BOX + T.space.sm + T.fontH.body * 2 + T.space.xs
        + T.snap(T.fontH.meta + 8) + T.space.sm)
end

-- Um cartao de recompensa (coluna da trilha). Devolve true se for clicavel.
function RZApoWindow:drawTile(reward, cx, cy, cw, ch, claimed, canClaimTrack, season, track, clip)
    local now = serverNow()
    local unlockAt = (season.startEpoch or 0) + (reward.day - 1) * 86400
    local unlocked = season.active and reward.day <= (season.day or 0)
    local available = (not claimed) and unlocked and canClaimTrack
    local passBlocked = (not claimed) and (not canClaimTrack)
    local grand = isGrand(reward, track)
    local inClip = self:isMouseIn(clip.x, clip.y, clip.w, clip.h)
    local hovered = inClip and self:isMouseIn(cx, cy, cw, ch)
    if hovered then self.hoverReward = { reward = reward, x = cx, y = cy, w = cw } end

    -- fundo e contorno por estado
    D.fill(self, cx, cy, cw, ch, "card", hovered and "hover" or "card")
    if available then
        local p = pulse()
        D.fill(self, cx, cy, cw, ch, "card", "gold", 0.06 + 0.04 * p)
        D.outline(self, cx - 2, cy - 2, cw + 4, ch + 4, "card", "gold", 0.15 + 0.25 * p)
        D.outline(self, cx, cy, cw, ch, "card", "gold", 0.7 + 0.3 * p)
    elseif claimed then
        D.outline(self, cx, cy, cw, ch, "card", "good", 0.6)
    elseif grand then
        D.fill(self, cx, cy, cw, ch, "card", "gold", 0.05)
        D.outline(self, cx, cy, cw, ch, "card", "gold", 0.55)
    else
        D.outline(self, cx, cy, cw, ch, "card", track == "pass" and "gold" or "border", track == "pass" and 0.22 or 1)
    end

    -- icone grande no centro
    local fade = available and 1 or (claimed and 0.45 or 0.75)
    local ix, iy = cx + floor((cw - ICON_BOX) / 2), cy + T.space.sm
    local illus = rewardArt(reward, grand)
    local tex = (not illus) and itemTexture(rewardItemType(reward)) or nil
    if illus then
        -- ilustracao propria, sem caixa; um pouco "viva" quando da para resgatar
        local grow = (available and hovered) and 4 or 0
        local tint = claimed and 0.55 or ((available or grand) and 1 or 0.85)
        self:drawTextureScaled(illus, ix - grow / 2, iy - grow / 2, ICON_BOX + grow, ICON_BOX + grow, fade, tint, tint, tint)
    else
        D.fill(self, ix, iy, ICON_BOX, ICON_BOX, "card", "content")
        if track == "pass" or grand then D.fill(self, ix, iy, ICON_BOX, ICON_BOX, "card", "gold", grand and 0.14 or 0.07) end
    end
    if illus then
        -- (desenhada acima)
    elseif tex then
        self:drawTextureScaledAspect(tex, ix + 6, iy + 6, ICON_BOX - 12, ICON_BOX - 12, fade, 1, 1, 1)
    elseif RZUI.Icons then
        RZUI.Icons.draw(self, reward.kind == "voucher" and "coin" or "gift", ix + 12, iy + 12, 24,
            reward.kind == "voucher" and "gold" or "label", fade)
    end
    -- quantidade no canto do icone
    local qty = (reward.kind == "item" and (tonumber(reward.amount) or 1) > 1) and ("x" .. reward.amount)
        or (reward.kind == "voucher" and reward.zPoints and ("+" .. reward.zPoints)) or nil
    if qty then
        local qw = D.textW(qty, "meta") + 8
        local qh = T.fontH.meta + 2
        local qx, qy = ix + ICON_BOX - qw + 4, iy + ICON_BOX - qh + 2
        D.fill(self, qx, qy, qw, qh, "chip", "window")
        D.outline(self, qx, qy, qw, qh, "chip", reward.kind == "voucher" and "gold" or "border", 0.9)
        D.text(self, qty, qx + 4, qy + 1, reward.kind == "voucher" and "gold" or "text", "meta")
    end
    -- selo no canto do cartao
    if claimed and RZUI.Icons then
        D.fill(self, cx + cw - 22, cy + 6, 16, 16, "chip", "good")
        RZUI.Icons.draw(self, "check", cx + cw - 20, cy + 8, 12, DARK)
    elseif passBlocked and RZUI.Icons then
        RZUI.Icons.draw(self, "lock", cx + cw - 20, cy + 8, 12, "warn", 0.9)
    elseif grand and RZUI.Icons then
        RZUI.Icons.draw(self, "star", cx + cw - 22, cy + 6, 16, "gold")
    end

    -- nome em ate 2 linhas, centralizado
    local ny = iy + ICON_BOX + T.space.sm
    local lines = wrapLines(reward.label or "?", cw - T.space.sm * 2, "body", 2)
    local nameColor = available and "text" or (claimed and "dim" or "label")
    if #lines == 1 then ny = ny + floor(T.fontH.body / 2) end
    for i, line in ipairs(lines) do
        D.text(self, line, cx + floor(cw / 2), ny + (i - 1) * T.fontH.body, nameColor, "body", "center")
    end

    -- rodape de estado (botao dourado quando da para resgatar)
    local fh = T.snap(T.fontH.meta + 8)
    local fx, fy, fw = cx + T.space.xs, cy + ch - fh - T.space.xs, cw - T.space.xs * 2
    local text, color, icon, solid
    if claimed then text, color, icon = tr("Card_Claimed", "RESGATADO"), "good", "check"
    elseif available then text, color, icon, solid = tr("Card_Claim", "RESGATAR"), "gold", "gift", true
    elseif passBlocked then text, color, icon = tr("Card_NeedPass", "SO PASSE"), "warn", "lock"
    elseif season.active or now < unlockAt then
        text, color, icon = tr("Card_In", "em %1", formatSpan(unlockAt - now)), "dim", "clock"
    else text, color, icon = tr("Card_Missed", "ENCERRADO"), "dim", "clock" end

    if solid then
        D.fill(self, fx, fy, fw, fh, "chip", "gold", hovered and 1 or 0.88)
    elseif color == "dim" then
        D.fill(self, fx, fy, fw, fh, "chip", "content")
    else
        D.fill(self, fx, fy, fw, fh, "chip", color, 0.13)
    end
    local fg = solid and DARK or color
    text = D.truncate(text, fw - 22, "meta")
    local tw = D.textW(text, "meta") + 16
    local sx = fx + floor((fw - tw) / 2)
    if RZUI.Icons then RZUI.Icons.draw(self, icon, sx, fy + floor((fh - 12) / 2), 12, fg) end
    D.text(self, text, sx + 16, fy + floor((fh - T.fontH.meta) / 2), fg, "meta")
    return available
end

-- Celula vazia (a trilha nao tem premio naquele dia).
function RZApoWindow:drawEmpty(cx, cy, cw, ch)
    D.fill(self, cx, cy, cw, ch, "card", "content", 0.5)
    D.outline(self, cx, cy, cw, ch, "card", "border", 0.35)
    D.text(self, "-", cx + floor(cw / 2), cy + floor((ch - T.fontH.body) / 2), "dim", "body", "center")
end

-- Cabecalho de uma trilha: icone, titulo, selo, contagem e dica.
function RZApoWindow:drawTrackHeader(title, rewards, claimedSet, x, y, w, premium, canClaimTrack)
    local count = 0
    for _, r in ipairs(rewards) do if claimedSet[r.day] then count = count + 1 end end
    local icon = premium and "star" or "gift"
    if RZUI.Icons then RZUI.Icons.draw(self, icon, x, y + floor((T.fontH.section - 16) / 2), 16, premium and "gold" or "label") end
    D.text(self, title, x + 22, y, "text", "section")
    local after = x + 22 + D.textW(title, "section") + T.space.md
    local pillH = T.snap(T.fontH.meta + 8)
    if premium then
        local pw = pill(self, after, y + floor((T.fontH.section - pillH) / 2), tr("Track_Premium", "PREMIUM"), "gold", "star", true)
        after = after + pw + T.space.sm
    end
    local countText = tr("Track_Count", "%1/%2 resgatadas", count, #rewards)
    local cw = D.textW(countText, "meta")
    D.text(self, countText, x + w - cw, y + floor((T.fontH.section - T.fontH.meta) / 2), "label", "meta")
    if premium and not canClaimTrack then
        local hint = D.truncate(tr("Track_PassHint", "Trilha exclusiva de quem tem o Passe da Temporada."),
            x + w - cw - T.space.lg - after, "meta")
        D.text(self, hint, after, y + floor((T.fontH.section - T.fontH.meta) / 2), "warn", "meta")
    end
    return y + T.fontH.section + T.space.sm
end

-- Regua + as duas trilhas, com rolagem horizontal quando nao cabem.
function RZApoWindow:drawTimeline(season, x, y, w)
    local days = seasonDays()
    if #days == 0 then return y end
    local n = #days
    local colW = max(COL_MIN, floor((w - GAP * (n - 1)) / n))
    local totalW = n * colW + GAP * (n - 1)
    self.maxScroll = max(0, totalW - w)
    self.scrollX = max(0, min(self.scrollX or 0, self.maxScroll))
    self.colStep = colW + GAP
    local function colX(i) return x + (i - 1) * (colW + GAP) - self.scrollX end

    local freeSet, passSet = toSet(state.claimedFree), toSet(state.claimedPass)
    local freeBy, passBy = byDay(M.FreeTrack), byDay(M.PassTrack)
    local hasPass = state.hasPass == true

    -- titulo da secao + "N para resgatar" + setas de rolagem
    local ready = 0
    if season.active then
        for _, r in ipairs(M.FreeTrack or {}) do if r.day <= (season.day or 0) and not freeSet[r.day] then ready = ready + 1 end end
        if hasPass then
            for _, r in ipairs(M.PassTrack or {}) do if r.day <= (season.day or 0) and not passSet[r.day] then ready = ready + 1 end end
        end
    end
    D.text(self, tr("Timeline_Title", "RECOMPENSAS DIARIAS"), x, y, "text", "section")
    local after = x + D.textW(tr("Timeline_Title", "RECOMPENSAS DIARIAS"), "section") + T.space.lg
    local pillH = T.snap(T.fontH.meta + 8)
    if ready > 0 then
        pill(self, after, y + floor((T.fontH.section - pillH) / 2), tr("Timeline_Ready", "%1 para resgatar", ready), "gold", "gift", true)
    end
    self.arrows = {}
    if self.maxScroll > 0 then
        local size = pillH
        local ay = y + floor((T.fontH.section - size) / 2)
        local rx = x + w - size
        for _, a in ipairs({ { dir = 1, icon = "chevron_right", x = rx }, { dir = -1, icon = "chevron_left", x = rx - size - T.space.xs } }) do
            local enabled = (a.dir < 0 and self.scrollX > 0) or (a.dir > 0 and self.scrollX < self.maxScroll)
            local hov = enabled and self:isMouseIn(a.x, ay, size, size)
            D.fill(self, a.x, ay, size, size, "chip", hov and "btnHover" or "btn")
            D.outline(self, a.x, ay, size, size, "chip", "border")
            if RZUI.Icons then RZUI.Icons.draw(self, a.icon, a.x + floor((size - 12) / 2), ay + floor((size - 12) / 2), 12, enabled and "text" or "dim") end
            if enabled then self.arrows[#self.arrows + 1] = { x = a.x, y = ay, w = size, h = size, dir = a.dir } end
        end
    end
    y = y + T.fontH.section + T.space.md

    local th = tileHeight()
    local top = y
    local trackHeadH = T.fontH.section + T.space.sm
    local bottom = top + pillH + T.space.md + (trackHeadH + th) * 2 + T.space.md
    local clip = { x = x - 4, y = top - 4, w = w + 8, h = bottom - top + 8 }
    local scrolling = self.maxScroll > 0
    if scrolling then self:setStencilRect(clip.x, clip.y, clip.w, clip.h) end

    y = self:drawRuler(season, days, colX, colW, y) + T.space.md

    -- os titulos das trilhas nao rolam (ficam fora do recorte, redesenhados por cima)
    local freeHeadY = y
    y = y + trackHeadH
    for i, day in ipairs(days) do
        local r = freeBy[day]
        if r then
            if self:drawTile(r, colX(i), y, colW, th, freeSet[day] == true, true, season, "free", clip) then
                self.cards[#self.cards + 1] = { x = colX(i), y = y, w = colW, h = th, track = "free", day = day }
            end
        else
            self:drawEmpty(colX(i), y, colW, th)
        end
    end
    y = y + th + T.space.md

    local passHeadY = y
    y = y + trackHeadH
    for i, day in ipairs(days) do
        local r = passBy[day]
        if r then
            if self:drawTile(r, colX(i), y, colW, th, passSet[day] == true, hasPass, season, "pass", clip) then
                self.cards[#self.cards + 1] = { x = colX(i), y = y, w = colW, h = th, track = "pass", day = day }
            end
        else
            self:drawEmpty(colX(i), y, colW, th)
        end
    end
    y = y + th

    if scrolling then
        self:clearStencilRect()
        if self.clearStentil then self:setStencilRect(0, 0, self:getWidth(), self:getHeight()) end
        -- so vale clique em cartao visivel por inteiro
        local kept = {}
        for _, c in ipairs(self.cards) do
            if c.x >= clip.x and c.x + c.w <= clip.x + clip.w then kept[#kept + 1] = c end
        end
        self.cards = kept
    end
    self.timelineRect = clip

    self:drawTrackHeader(tr("Track_Free", "TRILHA GRATIS"), M.FreeTrack or {}, freeSet, x, freeHeadY, w, false, true)
    self:drawTrackHeader(tr("Track_Pass", "TRILHA DO PASSE"), M.PassTrack or {}, passSet, x, passHeadY, w, true, hasPass)
    return y
end

-- Vitrine do Apoiador: cartoes lado a lado e faixa de chamada no fim.
function RZApoWindow:drawBenefits(x, y, w)
    local benefits = M.Benefits or {}
    local n = #benefits
    local cols = (w >= 900 and n >= 3) and min(4, n) or min(2, max(1, n))
    local cellGap = T.space.sm
    local innerW = w - T.pad * 2
    local cellW = floor((innerW - cellGap * (cols - 1)) / cols)
    local iconBox = 52
    local textW = cellW - T.space.md * 2 - iconBox - T.space.sm

    -- altura das celulas: a maior entre todas (titulo ate 2 linhas, descricao ate 3)
    local maxLines = 1
    for _, b in ipairs(benefits) do
        local tl = #wrapLines(b.title or "", textW, "body", 2)
        local dl = #wrapLines(b.desc or "", textW, "meta", 3)
        b.__lines = { tl, dl }
        maxLines = max(maxLines, tl * T.fontH.body + dl * T.fontH.meta)
    end
    local cellH = T.snap(max(iconBox, maxLines + 2) + T.space.md * 2)
    local rows = math.ceil(n / cols)
    local headH = T.fontH.section + T.space.md
    local hasFooter = M.BenefitsFooter and M.BenefitsFooter ~= ""
    local footH = hasFooter and T.snap(T.fontH.body + T.space.md * 2) or 0
    local h = T.pad * 2 + headH + rows * cellH + max(0, rows - 1) * cellGap + (hasFooter and (T.space.md + footH) or 0)

    D.fill(self, x, y, w, h, "card", "card")
    D.outline(self, x, y, w, h, "card", "border")
    D.accentLine(self, x + T.pad, y, 64)

    local ix, iy = x + T.pad, y + T.pad
    if RZUI.Icons then RZUI.Icons.draw(self, "star", ix, iy + floor((T.fontH.section - 16) / 2), 16, "gold") end
    D.text(self, tr("Benefits_Title", "SEJA APOIADOR"), ix + 22, iy, "text", "section")
    local subtitle = tr("Benefits_Sub", "Ajude o servidor e ganhe vantagens")
    D.text(self, subtitle, x + w - T.pad, iy + floor((T.fontH.section - T.fontH.meta) / 2), "label", "meta", "right")
    iy = iy + headH

    for i, b in ipairs(benefits) do
        local col = (i - 1) % cols
        local row = floor((i - 1) / cols)
        local cx = ix + col * (cellW + cellGap)
        local cy = iy + row * (cellH + cellGap)
        local hov = self:isMouseIn(cx, cy, cellW, cellH)
        D.fill(self, cx, cy, cellW, cellH, "card", hov and "hover" or "content")
        D.outline(self, cx, cy, cellW, cellH, "card", "gold", hov and 0.5 or 0.18)
        D.rect(self, cx + T.space.md, cy, cellW - T.space.md * 2, 2, "gold", 0.6)

        local bx, by = cx + T.space.md, cy + floor((cellH - iconBox) / 2)
        local bart = benefitArt(b)
        if bart then
            local grow = hov and 4 or 0
            self:drawTextureScaled(bart, bx - grow / 2, by - grow / 2, iconBox + grow, iconBox + grow, 1, 1, 1, 1)
        else
            D.fill(self, bx, by, iconBox, iconBox, "card", "gold", 0.14)
            D.outline(self, bx, by, iconBox, iconBox, "card", "gold", 0.4)
            if RZUI.Icons then RZUI.Icons.draw(self, b.icon or "star", bx + 14, by + 14, 24, "gold") end
        end

        local tx = bx + iconBox + T.space.sm
        local ty = cy + T.space.md
        for _, line in ipairs(wrapLines(b.title or "", textW, "body", 2)) do
            D.text(self, line, tx, ty, "text", "body")
            ty = ty + T.fontH.body
        end
        ty = ty + 2
        for _, line in ipairs(wrapLines(b.desc or "", textW, "meta", 3)) do
            D.text(self, line, tx, ty, "label", "meta")
            ty = ty + T.fontH.meta
        end
    end

    if hasFooter then
        local fy = iy + rows * cellH + max(0, rows - 1) * cellGap + T.space.md
        D.fill(self, ix, fy, innerW, footH, "card", "gold", 0.10)
        D.outline(self, ix, fy, innerW, footH, "card", "gold", 0.45)
        local ty = fy + floor((footH - T.fontH.body) / 2)
        if RZUI.Icons then RZUI.Icons.draw(self, "megaphone", ix + T.space.md, fy + floor((footH - 16) / 2), 16, "gold") end
        D.text(self, D.truncate(M.BenefitsFooter, innerW - T.space.md * 2 - 24, "body"), ix + T.space.md + 24, ty, "text", "body")
    end
    return y + h
end

function RZApoWindow:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed then return end
    self.cards = {}
    self.hoverReward = nil

    local cx, cy, cw, ch = self:contentRect()
    if not state then
        D.text(self, tr("Loading", "Carregando..."), cx, cy, "label", "body")
        return
    end

    local season = state.season or {}
    local x, y, w = cx, cy, cw

    y = self:drawHeader(season, x, y, w) + T.space.lg
    y = self:drawTimeline(season, x, y, w) + T.space.lg
    y = self:drawBenefits(x, y, w)

    local wantH = (y - cy) + (self:getHeight() - ch)
    wantH = min(wantH, getCore():getScreenHeight() - 40)
    if math.abs(self:getHeight() - wantH) > 1 then self:setHeight(wantH) end
end

-- Dica ao passar o mouse num cartao: nome completo e, no kit, o que vem dentro.
function RZApoWindow:render()
    RZUI.Window.render(self)
    local hv = self.hoverReward
    if not hv or self.isCollapsed then return end
    local r = hv.reward
    local lines = { { tostring(r.label or "?"), "text", "body" } }
    lines[#lines + 1] = { tr("Card_Day", "DIA %1", r.day), "dim", "meta" }
    if r.kind == "bundle" and r.items then
        for _, it in ipairs(r.items) do
            lines[#lines + 1] = { (tonumber(it.amount) or 1) .. "x " .. itemName(it.item), "label", "meta" }
        end
    elseif r.kind == "item" and r.item then
        lines[#lines + 1] = { (tonumber(r.amount) or 1) .. "x " .. itemName(r.item), "label", "meta" }
    elseif r.kind == "voucher" then
        lines[#lines + 1] = { tr("Tip_Voucher", "%1 zPoints na Loja do Servidor", r.zPoints or 0), "gold", "meta" }
    end
    local tw, th = 0, T.space.sm * 2
    for _, l in ipairs(lines) do
        tw = max(tw, D.textW(l[1], l[3]))
        th = th + T.fontH[l[3]]
    end
    tw = tw + T.space.md * 2
    local tx = hv.x + floor((hv.w - tw) / 2)
    tx = max(4, min(tx, self:getWidth() - tw - 4))
    local ty = hv.y - th - T.space.xs
    D.fill(self, tx, ty, tw, th, "card", "window")
    D.fill(self, tx, ty, tw, th, "card", "title")
    D.outline(self, tx, ty, tw, th, "card", "gold", 0.6)
    local ly = ty + T.space.sm
    for _, l in ipairs(lines) do
        D.text(self, l[1], tx + T.space.md, ly, l[2], l[3])
        ly = ly + T.fontH[l[3]]
    end
end

function RZApoWindow:onMouseWheel(del)
    if (self.maxScroll or 0) > 0 and self.timelineRect then
        local t = self.timelineRect
        if self:isMouseIn(t.x, t.y, t.w, t.h) then
            self.scrollX = max(0, min(self.maxScroll, (self.scrollX or 0) + del * (self.colStep or 120)))
            return true
        end
    end
    return false
end

function RZApoWindow:onMouseUp(x, y)
    ISCollapsableWindow.onMouseUp(self, x, y)
    for _, a in ipairs(self.arrows or {}) do
        if x >= a.x and x <= a.x + a.w and y >= a.y and y <= a.y + a.h then
            self.scrollX = max(0, min(self.maxScroll or 0, (self.scrollX or 0) + a.dir * (self.colStep or 120) * 2))
            getSoundManager():playUISound("UIActivateButton")
            return true
        end
    end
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

-- Aberto pelo menu ESC, a janela precisa ser filha do MainScreen (igual ao
-- Eventos/Server Shop); solta no UIManager, um clique no menu ESC traz o
-- MainScreen para frente e a janela some atras dele.
local function escMenuScreen()
    local screen = MainScreen and MainScreen.instance
    if screen and screen.inGame and screen:getIsVisible() then return screen end
    return nil
end

local function detachWindow(inst)
    if inst.rzapoParent then
        inst.rzapoParent:removeChild(inst)
    else
        inst:removeFromUIManager()
    end
end

function RZApoWindow.toggle()
    local inst = RZApoWindow.instance
    local screen = escMenuScreen()
    if inst and inst.javaObject then
        if inst.rzapoParent == screen then
            inst:setVisible(not inst:getIsVisible())
            if inst:getIsVisible() then inst:bringToTop(); requestState() end
            return inst
        end
        -- Contexto mudou (ESC <-> jogo): recria no pai certo.
        detachWindow(inst)
        RZApoWindow.instance = nil
    end
    local core = getCore()
    local winW = desiredWidth()
    inst = RZApoWindow:new(math.floor((core:getScreenWidth() - winW) / 2), 40, winW)
    inst:initialise()
    inst.rzapoParent = screen
    if screen then
        screen:addChild(inst)
    else
        inst:addToUIManager()
    end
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
    inst.rzapoParent = escMenuScreen()
    if inst.rzapoParent then
        inst.rzapoParent:addChild(inst)
    else
        inst:addToUIManager()
    end
    inst:setVisible(true)
    inst:bringToTop()
    RZApoAdminWindow.instance = inst
end

function RZApoAdminWindow:close()
    ISCollapsableWindow.close(self)
    detachWindow(self)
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
