--[[ RZUI/Skin/Character.lua ----------------------------------------------------------------

    Skin `skin_character`: CONTEUDO das 5 abas da janela do personagem (a moldura e as abas sao
    da skin `skin_windows`). Tudo e vestido por cima do vanilla (receita de skin-recipes.md):
    wrap do metodo + troca das chamadas de desenho reconhecidas. Nao reconheceu = vanilla.

      ABAS              aba ativa (e a que esta sob o mouse) mostra icone + nome; as outras so o
                        icone. Assim as 5 cabem (no vanilla em PT-BR elas transbordam).
      INFORMACOES       retrato com fundo de holofote (RZUI.Art "backgrounds/retrato"), icone
                        dourado em cada rotulo, linha vermelha sob o nome, valores no tom `label`,
                        botoes do kit e cartoes de estatistica (arma favorita, zumbis mortos,
                        tempo de sobrevivencia) no lugar das 3 linhas de baixo.
      HABILIDADES       faixa de categoria com icone, divisor fino, setas de multiplicador com
                        o icone do kit e quadradinhos de nivel arredondados (dourado = ganho).
      SAUDE             icone + barra de vida ao lado de "Estado geral", dica com icone e o
                        botao de condicionamento do kit.
      PROTECAO          cabecalho em faixa com icones (mordida / arranhao), linhas zebradas e
                        porcentagens nas cores de estado do kit.
      TEMPERATURA       quadro arredondado, icones nos titulos (temperatura / calor do corpo),
                        linha de selecao dourada, molduras nas barras e botao do kit.

    Desligada (Mod Options) ou depois de 3 falhas: visual vanilla. Larguras de aba voltam ao
    original no proximo quadro (o restaurador abaixo roda mesmo com a skin desligada).
]]

require "ISUI/ISTabPanel"
require "XpSystem/ISUI/ISCharacterScreen"
require "XpSystem/ISUI/ISCharacterInfo"
require "XpSystem/ISUI/ISSkillProgressBar"
require "XpSystem/ISUI/ISHealthPanel"
require "XpSystem/ISUI/ISCharacterProtection"
require "XpSystem/ISUI/ISClothingInsPanel"
require "RZUI/Skin"
require "RZUI/Draw"
require "RZUI/Icons"
require "RZUI/Art"
require "RZUI/SkinButton"

local S = RZUI.Skin
local D = RZUI.Draw
local T = RZUI.T
local I = RZUI.Icons
local A = RZUI.Art

local NAME = "character"
S.define(NAME, "UI_RZUI_Opt_skin_character", "UI_RZUI_Opt_skin_character_tip")

local floor, max, min = math.floor, math.max, math.min

local function fontH(font) return getTextManager():getFontHeight(font or UIFont.Small) end -- rzui-lint: ok (mede como o vanilla)
local function textW(str, font) return getTextManager():MeasureStringX(font or UIFont.Small, tostring(str or "")) end -- rzui-lint: ok (mede como o vanilla)

-- ============================================================ ABAS

local TAB_ICON = {
    ISCharacterScreen = "user",
    ISCharacterInfo = "chart",
    ISHealthPanel = "heart",
    ISCharacterProtection = "shield",
    ISClothingInsPanel = "thermometer",
}
local TAB_ICON_SIZE = 14
local TAB_ICON_GAP = 4

local function tabIcon(viewObject)
    local v = viewObject and viewObject.view
    return v and TAB_ICON[v.Type] or nil
end

--- A aba sob o mouse, pela largura ATUAL (a mesma que o clique usa).
local function hoveredTab(self)
    if not self:isMouseOver() or self:getMouseY() < 0 or self:getMouseY() >= self.tabHeight then return nil end
    local i = self:getTabIndexAtX(self:getMouseX())
    return i and self.viewList[i] or nil
end

local function restoreTabs(self)
    for _, v in ipairs(self.viewList or {}) do
        if v.__rzW0 then v.tabWidth = v.__rzW0; v.__rzW0 = nil; v.__rzCompact = nil end
    end
end

S.wrap(NAME, ISTabPanel, "render", function(orig, self, ...)
    local list = self.viewList or {}
    local any = false
    for _, v in ipairs(list) do if tabIcon(v) then any = true; break end end
    if not any or self.equalTabWidth then return orig(self, ...) end

    -- larguras: expandida = original + icone; compacta = so o icone
    local hover = hoveredTab(self)
    for _, v in ipairs(list) do
        if tabIcon(v) then
            v.__rzW0 = v.__rzW0 or v.tabWidth
            local expanded = (self.activeView == v) or (hover == v)
            v.__rzCompact = not expanded
            v.tabWidth = expanded and (v.__rzW0 + TAB_ICON_SIZE + TAB_ICON_GAP) or (TAB_ICON_SIZE + (self.tabPadX or 10) * 2)
        end
    end

    local byName = {}
    for _, v in ipairs(list) do if tabIcon(v) then byName[v.name] = v end end
    local baseText = self.drawText
    return S.with(NAME, self, {
        drawTextCentre = function(s, str, cx, y, r, g, b, a, font)
            local v = byName[str]
            if not v or y ~= 3 then
                return ISUIElement.drawTextCentre(s, str, cx, y, r, g, b, a, font)
            end
            local active = s.activeView == v
            local color = active and "gold" or "label"
            local iy = y + floor((fontH(font) - TAB_ICON_SIZE) / 2)
            if v.__rzCompact then                                -- compacta: so o icone
                I.draw(s, tabIcon(v), floor(cx - TAB_ICON_SIZE / 2), iy, TAB_ICON_SIZE, color, a)
                return
            end
            local w = TAB_ICON_SIZE + TAB_ICON_GAP + textW(str, font)
            local x0 = floor(cx - w / 2)
            I.draw(s, tabIcon(v), x0, iy, TAB_ICON_SIZE, color, a)
            baseText(s, str, x0 + TAB_ICON_SIZE + TAB_ICON_GAP, y, r, g, b, a, font)
        end,
    }, orig, self, ...)
end)

-- Restaurador: com a skin desligada (ou desativada por erro) o wrap acima nao roda, entao as
-- larguras compactas ficariam presas. Este roda SEMPRE e devolve as larguras originais.
do
    local inner = ISTabPanel.render
    ISTabPanel.render = function(self, ...)
        if not S.active(NAME) then restoreTabs(self) end
        return inner(self, ...)
    end
end

-- ============================================================ INFORMACOES

local ICON_COL = 22          -- coluna de icones a esquerda dos rotulos
local LABEL_ICON = {}        -- texto do rotulo -> icone (montado tarde: getText precisa do jogo)
local STAT_KEYS = {}         -- rotulos que viram cartoes
local labelsReady = false    -- (o Kahlua do jogo NAO tem `next`: use flag, nunca next(tabela))

local function infoLabels()
    if labelsReady then return end
    labelsReady = true
    LABEL_ICON[getText("IGUI_char_Weight")] = "scale"
    LABEL_ICON[getText("IGUI_char_Traits")] = "dna"
    LABEL_ICON[getText("IGUI_char_HairStyle")] = "scissors"
    LABEL_ICON[getText("IGUI_char_BeardStyle")] = "razor"
    STAT_KEYS[getText("IGUI_char_Favourite_Weapon")] = { icon = "axe", order = 1 }
    STAT_KEYS[getText("IGUI_char_Zombies_Killed")] = { icon = "skull", order = 2, gold = true }
    STAT_KEYS[getText("IGUI_char_Survived_For")] = { icon = "hourglass", order = 3, wide = true }
end

--- Largura para icone + texto inteiro no botao do kit (o ISButton vanilla deixa o texto vazar
--- para fora; o do kit corta com "..."). `minW` iguala botoes irmaos.
local function fitButton(btn, minW)
    if not btn then return 0 end
    local need = D.textW(btn.title or "", "body") + 2 * T.space.sm + 16 + T.space.xs + 2
    need = max(need, minW or 0)
    if btn.width < need then btn:setWidth(need) end
    return btn.width
end

S.wrap(NAME, ISCharacterScreen, "create", function(orig, self, ...)
    local a, b, c = orig(self, ...)
    RZUI.reskinButton(self.hairButton, NAME, "neutral", "scissors")
    RZUI.reskinButton(self.beardButton, NAME, "neutral", "razor")
    RZUI.reskinButton(self.literatureButton, NAME, "ghost", "book")
    local w = max(fitButton(self.hairButton), fitButton(self.beardButton))
    fitButton(self.hairButton, w); fitButton(self.beardButton, w)
    fitButton(self.literatureButton)
    return a, b, c
end)

S.wrap(NAME, ISCharacterScreen, "prerender", function(orig, self, ...)
    local ax, ay, aw, ah = self.avatarX, self.avatarY, self.avatarWidth, self.avatarHeight
    return S.with(NAME, self, {
        drawRectBorder = function(s, x, y, w, h, a, r, g, b)
            if ax and x == ax - 2 and y == ay - 2 and w == aw + 4 and h == ah + 4 then
                D.outline(s, x, y, w, h, "card", "gold", 0.45)
                return
            end
            return ISUIElement.drawRectBorder(s, x, y, w, h, a, r, g, b)
        end,
        drawTextureScaled = function(s, tex, x, y, w, h, a, r, g, b)
            if tex ~= nil and tex == s.avatarBackgroundTexture then
                if not A.draw(s, "backgrounds/retrato", x, y, w, h) then
                    D.fill(s, x, y, w, h, "card", "content")
                end
                return
            end
            return ISUIElement.drawTextureScaled(s, tex, x, y, w, h, a, r, g, b)
        end,
    }, orig, self, ...)
end)

--- Cartoes de estatistica: arma favorita + zumbis lado a lado, tempo de sobrevivencia embaixo.
local function statTiles(self, stats, y0)
    table.sort(stats, function(p, q) return p.order < q.order end)
    local pad = 10
    local w = self.width - pad * 2
    local tileH = T.snap(T.fontH.meta + T.fontH.body + T.space.sm * 2 + 2)
    local gap = T.space.sm
    local rows, row = {}, {}
    for _, st in ipairs(stats) do
        if st.wide then
            if #row > 0 then rows[#rows + 1] = row; row = {} end
            rows[#rows + 1] = { st }
        else
            row[#row + 1] = st
        end
    end
    if #row > 0 then rows[#rows + 1] = row end

    local y = y0
    for _, r in ipairs(rows) do
        local cw = floor((w - gap * (#r - 1)) / #r)
        for i, st in ipairs(r) do
            local x = pad + (i - 1) * (cw + gap)
            D.fill(self, x, y, cw, tileH, "card", "card")
            D.outline(self, x, y, cw, tileH, "card", st.gold and "gold" or "border", st.gold and 0.5 or 1)
            local ib = 32
            local ix, iy = x + T.space.sm, y + floor((tileH - ib) / 2)
            D.fill(self, ix, iy, ib, ib, "card", "gold", 0.12)
            I.draw(self, st.icon, ix + 4, iy + 4, 24, "gold")
            local tx = ix + ib + T.space.sm
            local tw = x + cw - T.space.sm - tx
            local ty = y + floor((tileH - T.fontH.meta - T.fontH.body - 2) / 2)
            D.text(self, D.truncate(st.label, tw, "meta"), tx, ty, "dim", "meta")
            D.text(self, D.truncate(st.value or "", tw, "body"), tx, ty + T.fontH.meta + 2, st.gold and "gold" or "text", "body")
        end
        y = y + tileH + gap
    end
    return y - gap
end

S.wrap(NAME, ISCharacterScreen, "render", function(orig, self, ...)
    infoLabels()
    local stats, byY = {}, {}
    local pendingH
    self.xOffset = self.xOffset + ICON_COL          -- abre a coluna dos icones (so neste quadro)
    local ok, err = pcall(S.with, NAME, self, {
        drawTextRight = function(s, str, x, y, r, g, b, a, font)
            local st = STAT_KEYS[str]
            if st then                                      -- vira cartao: guarda e nao desenha
                local rec = { label = str, icon = st.icon, order = st.order, gold = st.gold, wide = st.wide, y = y }
                stats[#stats + 1] = rec
                byY[y] = rec
                return
            end
            local icon = LABEL_ICON[str]
            if icon then
                local fh = fontH(font)
                I.draw(s, icon, x - textW(str, font) - 20, y + floor((fh - 16) / 2), 16, "gold")
                local ta, tr, tg, tb = D.comps("text")
                return ISUIElement.drawTextRight(s, str, x, y, tr, tg, tb, ta, font)
            end
            return ISUIElement.drawTextRight(s, str, x, y, r, g, b, a, font)
        end,
        drawText = function(s, str, x, y, r, g, b, a, font)
            local rec = byY[y]
            if rec and S.isRGBA(a, r, g, b, 0.5, 1, 1, 1) then      -- valor de um cartao
                rec.value = tostring(str)
                return
            end
            if S.isRGBA(a, r, g, b, 0.5, 1, 1, 1) then              -- valores: tom `label`
                local la, lr, lg, lb = D.comps("label")
                return ISUIElement.drawText(s, str, x, y, lr, lg, lb, la, font)
            end
            return ISUIElement.drawText(s, str, x, y, r, g, b, a, font)
        end,
        drawRect = function(s, x, y, w, h, a, r, g, b)
            if h == 1 and S.sameColor(s.borderColor, a, r, g, b) and x > (s.avatarX or 0) then
                D.accentLine(s, x, y, w)                    -- linha sob o nome
                return
            end
            return ISUIElement.drawRect(s, x, y, w, h, a, r, g, b)
        end,
        setHeightAndParentHeight = function(s, h)
            pendingH = h                                    -- aplicada depois, com os cartoes
        end,
    }, orig, self, ...)
    self.xOffset = self.xOffset - ICON_COL
    if not ok then
        if pendingH then ISUIElement.setHeightAndParentHeight(self, pendingH) end
        error(err, 0)
    end
    local bottom = pendingH
    if #stats > 0 then
        local y0 = stats[1].y
        for _, st in ipairs(stats) do y0 = min(y0, st.y) end
        bottom = max(pendingH or 0, statTiles(self, stats, y0) + 10)
    end
    if bottom then self:setHeightAndParentHeight(bottom) end
end)

-- ============================================================ HABILIDADES

local CATEGORY_ICON = {
    agility = "run", combat = "sword", firearm = "crosshair", crafting = "hammer",
    survivalist = "leaf", passiv = "dumbbell", farming = "leaf", fitness = "dumbbell",
}

local function categoryIcon(perk)
    local id = ""
    pcall(function() id = (perk.getId and perk:getId()) or tostring(perk:getType()) end)
    id = string.lower(tostring(id or ""))
    for key, icon in pairs(CATEGORY_ICON) do
        if string.find(id, key, 1, true) then return icon end
    end
    return "star"
end

S.wrap(NAME, ISCharacterInfo, "render", function(orig, self, ...)
    local parents = {}
    for _, p in ipairs(self.sorted or {}) do parents[p:getName()] = p end
    local scrollW = 13
    return S.with(NAME, self, {
        drawText = function(s, str, x, y, r, g, b, a, font)
            local p = parents[str]
            if p and S.isRGBA(a, r, g, b, 1, 1, 1, 1) then
                local fh = fontH(font)
                local bandY = y - 3
                local bandH = fh + 6
                local bx = x - 4
                D.fill(s, bx, bandY, s.width - bx - scrollW - 6, bandH, "chip", "card")
                D.rect(s, bx, bandY + bandH - 1, s.width - bx - scrollW - 6, 1, "gold", 0.35)
                I.draw(s, categoryIcon(p), x, y + floor((fh - 16) / 2), 16, "gold")
                local ta, tr, tg, tb = D.comps("text")
                return ISUIElement.drawText(s, str, x + 22, y, tr, tg, tb, ta, font)
            end
            return ISUIElement.drawText(s, str, x, y, r, g, b, a, font)
        end,
        drawTexture = function(s, tex, x, y, a, r, g, b)
            if tex ~= nil and tex == s.SkillBarSeparator then
                D.rect(s, 30, y, s.width - 30 - scrollW - 10, 1, "border", 0.7)
                return
            end
            if tex ~= nil and (tex == s.disabledArrow or tex == s.arrow) then
                local on = tex == s.arrow
                I.draw(s, "chevron_right", x + 2, y + 2, 12, on and "gold" or "dim", on and 1 or 0.6)
                return
            end
            return ISUIElement.drawTexture(s, tex, x, y, a, r, g, b)
        end,
    }, orig, self, ...)
end)

-- Quadradinho de nivel: reconhecido pela textura + cor que o vanilla usa em cada estado.
S.wrap(NAME, ISSkillProgressBar, "renderPerkRect", function(orig, self, ...)
    return S.with(NAME, self, {
        drawTextureScaled = function(s, tex, x, y, w, h, a, r, g, b)
            local fill, border = s.SkillUnitFilled, s.SkillUnitBorder
            if tex == nil or (tex ~= fill and tex ~= border) then
                return ISUIElement.drawTextureScaled(s, tex, x, y, w, h, a, r, g, b)
            end
            local grey4 = S.near(r, 0.4) and S.near(g, 0.4) and S.near(b, 0.4)
            local grey2 = S.near(r, 0.2) and S.near(g, 0.2) and S.near(b, 0.2)
            local white = S.near(r, 1) and S.near(g, 1) and S.near(b, 1)
            if tex == border then
                if grey2 then                                  -- nivel ainda nao alcancado
                    D.fill(s, x, y, w, h, "chip", "content")
                    D.outline(s, x, y, w, h, "chip", "border", 0.8)
                elseif grey4 then                              -- nivel em progresso (trilho)
                    D.fill(s, x, y, w, h, "chip", "content")
                    D.outline(s, x, y, w, h, "chip", "gold", 0.5)
                elseif white then                              -- pronto para subir
                    D.outline(s, x, y, w, h, "chip", "text")
                end
                return                                         -- borda de nivel ganho: o preenchimento basta
            end
            if grey4 then                                      -- progresso parcial
                if w >= 1 then D.fill(s, x, y, w, h, "chip", "gold", 0.55) end
                return
            end
            D.fill(s, x, y, w, h, "chip", { r = r, g = g, b = b, a = 1 })   -- ganho (dourado do jogo / brilho ao subir)
        end,
    }, orig, self, ...)
end)

-- ============================================================ SAUDE

local function healthColor(h)
    if h >= 70 then return "good" elseif h >= 35 then return "warn" end
    return "bad"
end

S.wrap(NAME, ISHealthPanel, "createChildren", function(orig, self, ...)
    local a, b, c = orig(self, ...)
    if self.fitness then RZUI.reskinButton(self.fitness, NAME, "neutral", "dumbbell"); fitButton(self.fitness) end
    return a, b, c
end)

S.wrap(NAME, ISHealthPanel, "render", function(orig, self, ...)
    local overall = getText("IGUI_health_Overall_Body_Status")
    local hint1 = getText("IGUI_health_RightClickTreatement")
    return S.with(NAME, self, {
        drawText = function(s, str, x, y, r, g, b, a, font)
            if str == overall then
                local fh = fontH(font)
                I.draw(s, "heart", x, y + floor((fh - 16) / 2), 16, "bad")
                local ta, tr, tg, tb = D.comps("text")
                ISUIElement.drawText(s, str, x + 20, y, tr, tg, tb, ta, font)
                local health = 100
                pcall(function() health = s:getPatient():getBodyDamage():getHealth() end)
                local bx = x + 20 + textW(str, font) + T.space.sm
                local bw = s.width - bx - T.space.md
                if bw >= 40 then
                    D.bar(s, bx, y + floor((fh - 8) / 2), bw, 8, health, healthColor(health))
                end
                return
            end
            if str == hint1 then
                local fh = fontH(font)
                I.draw(s, "info", x, y + floor((fh - 16) / 2), 16, "dim")
                local da, dr, dg, db = D.comps("dim")
                return ISUIElement.drawText(s, str, x + 20, y, dr, dg, db, da, font)
            end
            return ISUIElement.drawText(s, str, x, y, r, g, b, a, font)
        end,
    }, orig, self, ...)
end)

-- ============================================================ PROTECAO

local PROT_SHIFT = 18        -- espaco para o icone antes de "Mordida" e de "Arranhao"

local function protColor(v)
    v = tonumber(v) or 0
    if v <= 0 then return "dim" elseif v < 30 then return "warn" end
    return "good"
end

S.wrap(NAME, ISCharacterProtection, "render", function(orig, self, ...)
    local labelPart = getText("IGUI_health_Part")
    local labelBite = getText("IGUI_health_Bite")
    local labelScratch = getText("IGUI_health_Scratch")
    local fh = fontH(UIFont.Small) -- rzui-lint: ok (mesma fonte do vanilla)
    -- mesmas contas do vanilla, com a coluna de mordida PROT_SHIFT mais para a direita
    local partX = (self.bodyOutline and self.bodyOutline:getWidth() or 0) + 11 + 10
    local biteX = partX + (self.maxLabelWidth or 0) + PROT_SHIFT + 10
    local scratchX = biteX + textW(labelBite) + 10
    local headerY = 11
    local row = 0
    self.maxLabelWidth = (self.maxLabelWidth or 0) + PROT_SHIFT
    local ok, err = pcall(S.with, NAME, self, {
        drawText = function(s, str, x, y, r, g, b, a, font)
            if y == headerY and (str == labelPart or str == labelBite or str == labelScratch) then
                if str == labelPart then
                    local right = scratchX + PROT_SHIFT + textW(labelScratch) + 6
                    D.fill(s, x - 6, y - 3, right - x + 6, fh + 6, "chip", "card")
                    D.rect(s, x - 6, y + fh + 2, right - x + 6, 1, "gold", 0.35)
                end
                local dx = (str == labelScratch) and PROT_SHIFT or 0
                local icon = (str == labelBite and "tooth") or (str == labelScratch and "claw") or nil
                if icon then I.draw(s, icon, x + dx - PROT_SHIFT + 1, y + floor((fh - 14) / 2), 14, "gold") end
                local ga, gr, gg, gb = D.comps("label")
                return ISUIElement.drawText(s, str, x + dx, y, gr, gg, gb, ga, font)
            end
            if x == partX and y > headerY then                       -- nova linha: zebra
                row = row + 1
                if row % 2 == 0 then
                    D.fill(s, x - 6, y, scratchX + PROT_SHIFT + textW(labelScratch) + 6 - x + 6, fh, "chip", "hover", 0.35)
                end
                local ta, tr, tg, tb = D.comps("label")
                return ISUIElement.drawText(s, str, x, y, tr, tg, tb, ta, font)
            end
            if (x == biteX or x == scratchX) and string.sub(tostring(str), -1) == "%" then
                local v = tonumber(string.sub(tostring(str), 1, -2))
                local ca, cr, cg, cb = D.comps(protColor(v))
                local dx = (x == scratchX) and PROT_SHIFT or 0
                return ISUIElement.drawText(s, str, x + dx, y, cr, cg, cb, ca, font)
            end
            return ISUIElement.drawText(s, str, x, y, r, g, b, a, font)
        end,
        setWidthAndParentWidth = function(s, w)
            -- largura que a coluna de arranhao deslocada precisa (estavel quadro a quadro)
            return ISUIElement.setWidthAndParentWidth(s, max(w, scratchX + PROT_SHIFT + textW(labelScratch) + 11))
        end,
    }, orig, self, ...)
    self.maxLabelWidth = self.maxLabelWidth - PROT_SHIFT
    if not ok then error(err, 0) end
end)

-- ============================================================ TEMPERATURA

S.wrap(NAME, ISClothingInsPanel, "createChildren", function(orig, self, ...)
    local a, b, c = orig(self, ...)
    if self.toggleAdvBtn then RZUI.reskinButton(self.toggleAdvBtn, NAME, "neutral", "eye") end
    return a, b, c
end)

-- Fundo do quadro no prerender (antes dos filhos: os widgets ficam por cima).
S.wrap(NAME, ISClothingInsPanel, "prerender", function(orig, self, ...)
    local a, b, c = orig(self, ...)
    if self.coreRectangleX and self.coreRectangleH then
        D.fill(self, self.coreRectangleX, 11, self.width - self.coreRectangleX - 11, self.coreRectangleH, "card", "card")
    end
    return a, b, c
end)

local function labelIcon(self, label, icon)
    if not (label and label:getIsVisible()) then return end
    local name = label.name or ""
    local w = textW(name, label.font)
    local lx = label.center and (label:getX() - floor(w / 2)) or label:getX()
    I.draw(self, icon, lx - 20, label:getY() + floor((label:getHeight() - 16) / 2), 16, "gold")
end

local function barFrame(self, bar)
    if not (bar and bar:getIsVisible()) then return end
    D.outline(self, bar:getX() - 2, bar:getY() - 2, bar:getWidth() + 4, bar:getHeight() + 4, "chip", "border")
end

S.wrap(NAME, ISClothingInsPanel, "render", function(orig, self, ...)
    local r1 = S.with(NAME, self, {
        drawRectBorder = function(s, x, y, w, h, a, r, g, b)
            if x == s.coreRectangleX and S.isRGBA(a, r, g, b, 1, 0.5, 0.5, 0.5) then
                D.outline(s, x, y, w, h, "card", "border")
                return
            end
            return ISUIElement.drawRectBorder(s, x, y, w, h, a, r, g, b)
        end,
        drawRect = function(s, x, y, w, h, a, r, g, b)
            if x == s.bpAnchorX and h == 3 and S.isRGBA(a, r, g, b, 1, 0, 0, 0) then
                return ISUIElement.drawRect(s, x, y, w, h, 0.6, 0, 0, 0)
            end
            if x == s.bpAnchorX and h == 1 and S.isRGBA(a, r, g, b, 1, 1, 1, 1) then
                return D.rect(s, x, y, w, h, "gold")
            end
            return ISUIElement.drawRect(s, x, y, w, h, a, r, g, b)
        end,
    }, orig, self, ...)
    labelIcon(self, self.labelCoreTemp, "thermometer")
    labelIcon(self, self.labelCoreHeat, "flame")
    barFrame(self, self.coreTemperatureBar)
    barFrame(self, self.coreHeatBar)
    return r1
end)
