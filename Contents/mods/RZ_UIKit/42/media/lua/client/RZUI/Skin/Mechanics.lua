--[[ RZUI/Skin/Mechanics.lua --------------------------------------------------------------------

    Janela de MECANICA do veiculo (ISVehicleMechanics) no estilo do kit, com icones. Opcao: skin_mechanics.
    A moldura e as abas da janela ja vem de skin_windows e o destaque da linha de skin_lists; esta skin
    cuida do CONTEUDO, vestindo o que o jogo desenha (nada de copiar o arquivo do jogo):

      cores            getConditionRGB passa a ser a paleta do kit (ruim -> atencao -> bom). Isso tinge,
                       de uma vez, o desenho do carro, os numeros da lista e o "estado geral"
      cartao do carro  o retangulo de informacoes vira um cartao arredondado; textos brancos/verde/vermelho
                       do jogo viram os tokens `text` / `good` / `bad`; o estado geral ganha uma barra
      lista de pecas   icone por categoria no cabecalho (com divisor) e por peca na linha, condicao como
                       porcentagem colorida a direita, "Faltando" com icone de alerta; linhas um pouco mais altas
      progresso        barra de acao e o "Sucesso"/"Falha" com barra arredondada
      faixa de acoes   NOVA: sob as listas, a peca selecionada (icone + nome) e os botoes das acoes dela
                       (Instalar, Desinstalar, Reparar, Encher pneu...) com icone. Elas vem do MENU DE
                       CLIQUE DIREITO do proprio jogo (doPartContextMenu), entao opcoes de outros mods
                       aparecem tambem; indisponivel fica apagado com a dica do que falta; acao com
                       submenu (Instalar, Reparar) e "Mais..." abrem o menu completo do jogo.

      tamanho          o canto redimensiona nos dois sentidos (o jogo trava a largura e o minimo de 600 px); a
                       largura escolhida reparte as listas e fica salva no layout. Janela baixa = desenho do
                       carro em escala menor, com a area de clique junto

    LIMITES: sem joypad na faixa (ela some com controle); o menu de clique direito do jogador e usado para
    montar a faixa, entao ela so e montada quando nenhum menu esta aberto; sem abas por carro, sem
    planejador de pecas, sem mapa de pecas proprio (o mapa e o do jogo, so recolorido).
]]

require "ISUI/ISPanel"
require "Vehicles/ISUI/ISVehicleMechanics"
require "RZUI/Skin"
require "RZUI/Draw"
require "RZUI/Icons"
require "RZUI/SkinButton"

local S = RZUI.Skin
local T = RZUI.T
local D = RZUI.Draw
local floor, max, min = math.floor, math.max, math.min

S.define("mechanics", "UI_RZUI_Opt_skin_mechanics", "UI_RZUI_Opt_skin_mechanics_tip")

local NAME_X = 20           -- inicio do nome da peca (igual ao jogo)
local COL_GAP = 10          -- folga entre o nome e a coluna da direita
local SCROLL_W = 18         -- barra de rolagem + margem

-- Icones --------------------------------------------------------------------------------------------

local CAT_ICON = {
    engine = "engine", gastank = "fuel", tire = "tire", brakes = "brake", suspension = "suspension",
    door = "door", bodywork = "car", lights = "bulb", seat = "seat", trunk = "trunk",
    dashboard = "gear", other = "wrench",
}

local PART_ICON = {
    Battery = "battery", Engine = "engine", GasTank = "fuel", Muffler = "exhaust",
    Heater = "gear", GloveBox = "trunk", TruckBed = "trunk", TrunkDoor = "trunk", lightbar = "bulb",
}

local function partIcon(part)
    local icon = PART_ICON[part:getId()]
    if icon then return icon end
    if part:getWindow() then return "window" end
    return CAT_ICON[tostring(part:getCategory() or "other"):lower()] or "wrench"
end

--- Chave da categoria (engine, tire...) a partir do nome ja traduzido do cabecalho.
local function catKeyByName(win, name)
    for key, v in pairs(win.vehiclePart or {}) do
        if v.name == name then return tostring(key):lower() end
    end
    return nil
end

-- Cores de condicao ----------------------------------------------------------------------------------

local function lerp(a, b, t) return a + (b - a) * t end

local function mix(c1, c2, t)
    return { r = lerp(c1.r, c2.r, t), g = lerp(c1.g, c2.g, t), b = lerp(c1.b, c2.b, t) }
end

--- Paleta do kit para 0..100: ruim (0) -> atencao (50) -> bom (100).
local function conditionRGB(cond)
    cond = max(0, min(100, tonumber(cond) or 0))
    if cond <= 50 then return mix(T.color.bad, T.color.warn, cond / 50) end
    return mix(T.color.warn, T.color.good, (cond - 50) / 50)
end

--- Nome de token para uma condicao (barras e porcentagens usam nome, nao tabela).
local function conditionToken(cond)
    cond = tonumber(cond) or 0
    if cond >= 60 then return "good" end
    if cond >= 30 then return "warn" end
    return "bad"
end

S.wrap("mechanics", ISVehicleMechanics, "getConditionRGB", function(orig, self, condition)
    return conditionRGB(condition)
end)

-- Construcao -------------------------------------------------------------------------------------------

local function rowHeight()
    return T.snap(T.fontH.body + 4)
end

local function iconSize(rowH)
    return min(16, rowH - 2)
end

--- Bateria e tanque mostram ": 43% restante" depois do nome; largura reservada para o maior valor.
local function fullChargeWidth()
    return D.textW(": 100% " .. getText("IGUI_invpanel_Remaining"), "body")
end

local function chargeWidth(part)
    local id = part:getId()
    if id ~= "Battery" and id ~= "GasTank" then return 0 end
    return fullChargeWidth()
end

local function missingWidth()
    return iconSize(rowHeight()) + 4 + D.textW(getText("UI_RZUI_Mech_Missing"), "body")
end

--- Largura de lista em que nenhuma linha encosta na coluna da direita (com a peca ou "Faltando").
local function neededListWidth(win)
    local pctW, missW = D.textW("100%", "body"), missingWidth()
    local need = 0
    for _, list in ipairs({ win.listbox, win.bodyworklist }) do
        for _, it in ipairs(list.items) do
            local part = it.item and it.item.part
            if part then
                local rest = chargeWidth(part) + pctW
                if part:getTable("install") then rest = max(rest, missW) end
                need = max(need, NAME_X + D.textW(it.item.name, "body") + COL_GAP + rest + SCROLL_W)
            end
        end
    end
    return need
end

S.wrap("mechanics", ISVehicleMechanics, "initParts", function(orig, self, ...)
    local r1, r2, r3 = orig(self, ...)
    -- o jogo refaz listWidth a cada chamada (inclusive ao reabrir a janela), entao medimos sempre; a janela
    -- cresce junto (updateLayout) ate a largura da tela, e dai em diante o nome e cortado com "..."
    if self.vehicle and self.listWidth and not self.rzW then
        local cap = floor((getCore():getScreenWidth() - self.xCarTexOffset - 30) / 2)
        local want = min(neededListWidth(self), cap)
        if want > self.listWidth then
            self.listWidth = want
            self:updateLayout()
        end
    end
    return r1, r2, r3
end)

-- Tamanho da janela --------------------------------------------------------------------------------------
-- win.rzW = largura escolhida pelo jogador; nil = automatica (cabe o maior nome).

local function stripHeight()
    return T.btnH + 2 * T.space.sm
end

local function minWidth(win)
    local rest = max(missingWidth(), fullChargeWidth() + D.textW("100%", "body"))
    local list = NAME_X + 4 * T.fontH.body + COL_GAP + rest + SCROLL_W
    return win.xCarTexOffset + 30 + 2 * list
end

local function minHeight(win)
    local rh = win.resizable and win:resizeWidgetHeight() or 0
    return win.rectY + win.rectHgt + 10 + 8 * rowHeight() + 8 + stripHeight() + 10 + rh
end

--- Chamada pelo canto de redimensionar com o tamanho pedido (ja limitado ao minimo).
local function onResizeTo(win, w, h)
    win.rzW = max(minWidth(win), min(w, getCore():getScreenWidth() - win:getX()))
    win:setWidth(win.rzW)
    win:setHeight(h)
end

local function armResize(win)
    if not win.resizeWidget or not win.rectY then return end
    win.resizeWidget.yonly = false              -- o jogo so deixa mudar a altura
    win.resizeWidget.resizeFunction = onResizeTo
    win.minimumWidth = minWidth(win)
    win.minimumHeight = minHeight(win)
end

-- O jogo chama updateLayout a cada quadro e devolve a largura calculada; com largura escolhida, as listas
-- repartem o espaco dela.
S.wrap("mechanics", ISVehicleMechanics, "updateLayout", function(orig, self, ...)
    if not self.rzW then return orig(self, ...) end
    local target = max(self.rzW, minWidth(self))
    self.listWidth = floor((target - self.xCarTexOffset - 30) / 2)
    local base = self.setWidth
    return S.with("mechanics", self, {
        setWidth = function(s, w) return base(s, target) end,
    }, orig, self, ...)
end)

S.wrap("mechanics", ISVehicleMechanics, "SaveLayout", function(orig, self, name, layout)
    orig(self, name, layout)
    layout.rzManual = self.rzW and "true" or "false"
end)

S.wrap("mechanics", ISVehicleMechanics, "RestoreLayout", function(orig, self, name, layout)
    orig(self, name, layout)
    -- o original passa pelo canto de redimensionar: so vale como escolha se foi salva como escolha
    self.rzW = layout.rzManual == "true" and tonumber(layout.width) or nil
end)

local Strip   -- definida abaixo

S.wrap("mechanics", ISVehicleMechanics, "createChildren", function(orig, self, ...)
    local r1, r2, r3 = orig(self, ...)
    -- linhas mais altas (o texto e centrado pelo override); refaz a lista com a altura nova
    local rh = rowHeight()
    self.listbox.itemheight = rh
    self.bodyworklist.itemheight = rh
    self:initParts()
    -- faixa de acoes
    if not self.rzStrip then
        self.rzStrip = Strip:new(self)
        self.rzStrip:initialise()
        self.rzStrip:instantiate()
        self:addChild(self.rzStrip)
    end
    armResize(self)
    return r1, r2, r3
end)

-- Linhas da lista -------------------------------------------------------------------------------------

--- Texto por token DENTRO de um override de drawText: D.text chamaria drawText de novo (o override da
--- instancia) e entraria em laco; por isso o texto a esquerda vai direto ao drawText original.
local function put(s, base, str, x, y, token, fontName, align)
    if align == "right" or align == "center" then
        return D.text(s, str, x, y, token, fontName, align)        -- drawTextRight / drawTextCentre nao sao trocados
    end
    local c = T.color[token] or T.color.text
    return base(s, str, x, y, c.r, c.g, c.b, c.a, T.font[fontName])
end

local CHARGE_PAT = "^: "
local COND_PAT = "^ %(%-?[%d%.]+%%%)$"

S.wrap("mechanics", ISVehicleMechanics, "doDrawItem", function(orig, self, y, item, alt)
    local win = self.parent
    local part = item.item.part
    local rowH = self.itemheight
    local isz = iconSize(rowH)
    local dy = floor((rowH - T.fontH.body) / 2)
    local missing = part ~= nil and not part:getInventoryItem() and part:getTable("install") ~= nil
    local baseText = self.drawText
    local shownEnd = NAME_X     -- fim do nome desenhado (o do jogo supoe o nome inteiro)

    return S.with("mechanics", self, {
        drawText = function(s, str, x, ty, r, g, b, a, font)
            -- cabecalho de categoria (fonte Medium, x = 0)
            if font == T.font.section and x == 0 and not part then
                local key = catKeyByName(win, str)
                local tx = 0
                if key and CAT_ICON[key] then
                    RZUI.Icons.draw(s, CAT_ICON[key], 0, ty + floor((T.fontH.section - 16) / 2), 16, "label")
                    tx = 22
                end
                put(s, baseText, str, tx, ty, "text", "section")
                D.rect(s, 0, ty + T.fontH.section + 1, s:getWidth() - SCROLL_W, 1, "border", 0.7)
                return
            end
            if part and font == T.font.body then
                -- nome da peca (x = 20)
                if x == NAME_X then
                    local icon = partIcon(part)
                    RZUI.Icons.draw(s, icon, 2, ty + floor((rowH - isz) / 2), isz, missing and "bad" or "label")
                    local rest = missing and missingWidth() or (chargeWidth(part) + D.textW("100%", "body"))
                    local shown = D.truncate(str, s:getWidth() - SCROLL_W - rest - COL_GAP - NAME_X, "body")
                    shownEnd = NAME_X + D.textW(shown, "body")
                    put(s, baseText, shown, NAME_X, ty + dy, missing and "bad" or "text", "body")
                    if missing then
                        local right = s:getWidth() - SCROLL_W
                        local label = getText("UI_RZUI_Mech_Missing")
                        D.text(s, label, right, ty + dy, "bad", "body", "right")
                        RZUI.Icons.draw(s, "warning", right - D.textW(label, "body") - isz - 4,
                            ty + floor((rowH - isz) / 2), isz, "bad")
                    end
                    return
                end
                -- ": 43% restante" da bateria / tanque
                if str:find(CHARGE_PAT) then
                    put(s, baseText, str, shownEnd, ty + dy, "label", "body")
                    return
                end
                -- " (45%)": vira porcentagem colorida a direita
                if str:find(COND_PAT) then
                    local cond = part:getCondition()
                    local token = conditionToken(cond)
                    local right = s:getWidth() - SCROLL_W
                    local pct = tostring(cond) .. "%"
                    D.text(s, pct, right, ty + dy, token, "body", "right")
                    return
                end
            end
            return baseText(s, str, x, ty, r, g, b, a, font)      -- nao reconheceu: vanilla
        end,
    }, orig, self, y, item, alt)
end)

-- Janela: cartao do carro, cores e progresso ----------------------------------------------------------

local function nearRGB(r, g, b, c)
    return math.abs(r - c:getR()) < 0.01 and math.abs(g - c:getG()) < 0.01 and math.abs(b - c:getB()) < 0.01
end

--- Cor do jogo -> nome de token (so os brancos e os destaques bom/ruim; o resto passa).
local function tokenFor(r, g, b)
    if math.abs(r - 1) < 0.01 and math.abs(g - 1) < 0.01 and math.abs(b - 1) < 0.01 then return "text" end
    local core = getCore()
    if nearRGB(r, g, b, core:getGoodHighlitedColor()) then return "good" end
    if nearRGB(r, g, b, core:getBadHighlitedColor()) then return "bad" end
    return nil
end

S.wrap("mechanics", ISVehicleMechanics, "render", function(orig, self, ...)
    -- textos principais do cartao: tokens do kit (o jogo guarda cores brancas/cinza aqui)
    self.partCatRGB = T.color.text
    self.partRGB = T.color.label

    local baseBorder, baseText = self.drawRectBorder, self.drawText
    local cardW = self:getWidth() - self.xCarTexOffset - 10
    local halfEnd = self.xCarTexOffset + floor(cardW / 2) - 8

    return S.with("mechanics", self, {
        drawRectBorder = function(s, x, y, w, h, a, r, g, b)
            if x == s.xCarTexOffset and y == s.rectY and w == cardW and h == s.rectHgt then
                D.fill(s, x, y, w, h, "card", "card")
                D.outline(s, x, y, w, h, "card", "border")
                return
            end
            return baseBorder(s, x, y, w, h, a, r, g, b)
        end,
        drawText = function(s, str, x, y, r, g, b, a, font)
            local token = tokenFor(r, g, b)
            if token then
                local c = T.color[token]
                baseText(s, str, x, y, c.r, c.g, c.b, a, font)
            else
                baseText(s, str, x, y, r, g, b, a, font)
            end
            -- barra do estado geral logo depois de "Condicao geral: 77%"
            if s.generalCondition ~= nil and str == tostring(s.generalCondition) .. "%" and font == T.font.body then
                local bx = x + D.textW(str, "body") + 8
                local bw = min(90, halfEnd - bx)
                if bw >= 30 then
                    D.bar(s, bx, y + 2, bw, max(8, T.fontH.body - 4), s.generalCondition,
                        conditionToken(s.generalCondition))
                end
            end
        end,
        drawProgressBar = function(s, x, y, w, h, fraction, fg)
            local f = tonumber(fraction) or 0
            if f > 1 then f = 1 elseif f < 0 then f = 0 end
            local token = "good"
            if type(fg) == "table" and (fg.r or 0) > (fg.g or 0) then token = "bad" end
            local alpha = (type(fg) == "table" and fg.a) or 1
            D.fill(s, x, y, w, h, "chip", "content")
            local fw = floor(w * f)
            if fw >= 8 then
                D.fill(s, x, y, fw, h, "chip", token, 0.85 * alpha)
            elseif fw > 0 then
                D.rect(s, x, y, fw, h, token, 0.85 * alpha)
            end
            D.outline(s, x, y, w, h, "chip", "border", 0.8)
        end,
    }, orig, self, ...)
end)

-- Fundo atras do desenho do carro e layout da faixa -----------------------------------------------------

--- Posiciona a faixa e encolhe as listas para ela (o vanilla so calcula a altura no createChildren).
local function layout(win)
    local strip = win.rzStrip
    if not strip then return end
    local rh = win.resizable and win:resizeWidgetHeight() or 0
    local sh = stripHeight()
    local sy = win.height - rh - 10 - sh
    strip:setX(10); strip:setY(sy)
    strip:setWidth(win.width - 20); strip:setHeight(sh)
    for _, list in ipairs({ win.listbox, win.bodyworklist }) do
        list:setHeight(max(40, sy - 8 - list:getY()))
    end
end

S.wrap("mechanics", ISVehicleMechanics, "prerender", function(orig, self, ...)
    local r1, r2, r3 = orig(self, ...)
    if self.isCollapsed then return r1, r2, r3 end
    armResize(self)
    layout(self)
    -- painel escuro atras do carro (o desenho do jogo e transparente)
    local x, y = 10, self.rectY
    local w = self.xCarTexOffset - 20
    local h = (self.rzStrip and self.rzStrip:getY() or self.height) - 8 - y
    D.fill(self, x, y, w, h, "card", "content")
    D.outline(self, x, y, w, h, "card", "border", 0.6)
    return r1, r2, r3
end)

-- Desenho do carro em escala ------------------------------------------------------------------------------
-- As imagens do jogo ocupam sempre y 45..560 da janela, com centro em x = 143. Sem altura para isso, encolhem.

local CAR_TOP, CAR_BOTTOM, CAR_CX = 45, 560, 143

--- Devolve escala e topo do desenho (1, CAR_TOP = igual ao jogo).
local function carScale(win)
    local strip = win.rzStrip
    if not strip or not win.rectY then return 1, CAR_TOP end
    local top = max(CAR_TOP, win.rectY + 4)
    local bottom = strip:getY() - 8 - 4
    return max(0.3, min(1, (bottom - top) / (CAR_BOTTOM - CAR_TOP))), top
end

S.wrap("mechanics", ISVehicleMechanics, "renderCarOverlay", function(orig, self, ...)
    local k, top = carScale(self)
    if k == 1 and top == CAR_TOP then return orig(self, ...) end
    local base = self.drawTextureScaledUniform
    return S.with("mechanics", self, {
        drawTextureScaledUniform = function(s, tex, x, y, scale, a, r, g, b)
            return base(s, tex, CAR_CX + (x - CAR_CX) * k, top + (y - CAR_TOP) * k, scale * k, a, r, g, b)
        end,
    }, orig, self, ...)
end)

-- clique, clique direito e dica: o mouse volta para as coordenadas do desenho original
S.wrap("mechanics", ISVehicleMechanics, "isMouseOverPart", function(orig, self, x, y, part)
    local k, top = carScale(self)
    return orig(self, CAR_CX + (x - CAR_CX) / k, CAR_TOP + (y - top) / k, part)
end)

S.wrap("mechanics", ISVehicleMechanics, "update", function(orig, self, ...)
    local r1, r2, r3 = orig(self, ...)
    local strip = self.rzStrip
    if strip and self:getIsVisible() then
        local ok, err = pcall(strip.sync, strip)
        if not ok then S.fail("mechanics", err) end
    end
    return r1, r2, r3
end)

-- Faixa de acoes ----------------------------------------------------------------------------------------

Strip = ISPanel:derive("RZUI_MechStrip")
RZUI.MechStrip = Strip

local function selectedPart(win)
    for _, list in ipairs({ win.listbox, win.bodyworklist }) do
        local it = list.items and list.items[list.selected]
        if it and it.item and it.item.part then return it.item.part end
    end
    return nil
end

function Strip:new(win)
    local o = ISPanel.new(self, 0, 0, 100, stripHeight())
    o.background = false
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.win = win
    o.actions = {}
    o.buttons = {}
    o.tick = 0
    o.dirty = true
    return o
end

--- Texto simples de uma dica rica do jogo (tira as marcas <LINE>, <GHC>, <RGB:...>).
local function plain(desc)
    if not desc then return nil end
    local s = tostring(desc):gsub("<LINE>", " | "):gsub("<[^>]*>", ""):gsub("%s+", " ")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then return nil end
    return s
end

--- Monta a lista de acoes da peca usando o menu de clique direito do jogo. Devolve (lista) ou nil se o
--- menu nao pode ser montado agora.
local function harvest(win, part)
    if not part then return {} end
    win.context = nil           -- o jogo desiste cedo (pausado, no carro) sem tocar nisto: nao ler menu velho
    local ok = pcall(win.doPartContextMenu, win, part, 0, 0)
    local ctx = win.context
    local list = {}
    if ok and ctx and ctx.options then
        for i = 1, (ctx.numOptions or 1) - 1 do
            local o = ctx.options[i]
            if o and o.name then
                list[#list + 1] = {
                    name = o.name, onSelect = o.onSelect, target = o.target, hasSub = o.subOption ~= nil,
                    p1 = o.param1, p2 = o.param2, p3 = o.param3, p4 = o.param4, p5 = o.param5,
                    p6 = o.param6, p7 = o.param7, p8 = o.param8, p9 = o.param9, p10 = o.param10,
                    unavailable = o.notAvailable == true or o.isDisabled == true,
                    tip = plain(o.toolTip and o.toolTip.description),
                }
            end
        end
    end
    if ctx and ctx.hideAndChildren then ctx:hideAndChildren() end    -- nada fica aberto na tela
    return list
end

local function actionIcon(a)
    local PM = ISVehiclePartMenu
    local fn = a.onSelect
    if fn then
        if PM then
            if fn == PM.onUninstallPart then return "minus" end
            if fn == PM.onInflateTire then return "chevron_up" end
            if fn == PM.onDeflateTire then return "chevron_down" end
            if fn == PM.onSmashWindow then return "warning" end
            if fn == PM.onOpenCloseWindow then return "window" end
        end
        if fn == ISVehicleMechanics.onTakeEngineParts then return "hand" end
        if fn == ISVehicleMechanics.onRepairEngine or fn == ISVehicleMechanics.onRepairLightbar then return "wrench" end
    end
    if a.name == getText("IGUI_Install") then return "plus" end
    if a.name == getText("ContextMenu_Repair") then return "wrench" end
    if a.name == getText("ContextMenu_PartInfo") then return "info" end
    return "gear"
end

local function actionKind(a)
    local PM = ISVehiclePartMenu
    if PM and a.onSelect and a.onSelect == PM.onSmashWindow then return "danger" end
    return "neutral"
end

function Strip:clearButtons()
    for _, b in ipairs(self.buttons) do self:removeChild(b) end
    self.buttons = {}
end

--- Abre o menu completo do jogo para a peca selecionada, ao lado do botao.
function Strip:openFull(btn)
    local part = self.part
    if part then self.win:doPartContextMenu(part, self:getX() + btn:getX(), self:getY() + btn:getY() - 4) end
    self.dirty = true
end

function Strip:onAction(btn)
    local a = btn.rzAction
    if not a then return end
    if a.hasSub or not a.onSelect then
        self:openFull(btn)
        return
    end
    local ok, err = pcall(a.onSelect, a.target, a.p1, a.p2, a.p3, a.p4, a.p5, a.p6, a.p7, a.p8, a.p9, a.p10)
    if not ok then S.fail("mechanics", err) end
    self.dirty = true
    self.tick = 0
end

function Strip:labelWidth()
    return min(180, floor(self.width * 0.28))
end

function Strip:rebuild()
    self:clearButtons()
    local x = T.space.sm + self:labelWidth() + T.space.md
    local limit = self.width - T.space.sm
    local moreW = T.btnH
    local overflow = false
    local n = #self.actions
    for i, a in ipairs(self.actions) do
        local label = a.name
        local w = min(170, D.textW(label, "body") + 16 + T.space.xs + 2 * T.space.sm)
        -- o ultimo botao pode usar o lugar do "Mais"; os outros precisam deixar lugar para ele
        local need = (i < n) and (w + T.space.xs + moreW) or w
        if x + need > limit then
            overflow = true
            break
        end
        local b = RZUI.SkinButton:new(x, T.space.sm, w, T.btnH, label, self, self.onAction,
            { kind = actionKind(a), icon = actionIcon(a) })
        b:setWidth(w)                   -- ISButton.new alarga para o texto inteiro e invadiria o vizinho
        b.skinName = "mechanics"        -- erro de desenho conta como falha da skin e cai no botao do jogo
        b.rzAction = a
        b:setEnable(not a.unavailable)
        b.tooltip = a.tip
        b:initialise()
        b:instantiate()
        self:addChild(b)
        self.buttons[#self.buttons + 1] = b
        x = x + w + T.space.xs
    end
    if overflow then
        local b = RZUI.SkinButton:new(x, T.space.sm, moreW, T.btnH, "", self, self.onMore, { kind = "ghost", icon = "chevron_down" })
        b.skinName = "mechanics"
        b.tooltip = getText("UI_RZUI_Mech_More")
        b:initialise()
        b:instantiate()
        self:addChild(b)
        self.buttons[#self.buttons + 1] = b
    end
end

function Strip:onMore(btn)
    self:openFull(btn)
end

function Strip:sync()
    local win = self.win
    if not S.active("mechanics") or win.isCollapsed then
        self:setVisible(false)
        return
    end
    -- com joypad o jogo usa o foco do menu: a faixa nao participa
    if JoypadState and JoypadState.players and JoypadState.players[win.playerNum + 1] then
        self:setVisible(false)
        return
    end
    self:setVisible(true)

    self.tick = self.tick + 1
    local part = selectedPart(win)
    local key = part and (tostring(part:getId()) .. ":" .. tostring(part:getInventoryItem() ~= nil) .. ":"
        .. tostring(part:getCondition())) or ""
    if win.resizeWidget and win.resizeWidget.resizing then      -- arrastando: so reposiciona os botoes
        if self.width ~= self.builtW then
            self.builtW = self.width
            self:rebuild()
        end
        return
    end
    if not (key ~= self.key or self.dirty or self.tick % 90 == 0 or self.width ~= self.builtW) then return end

    -- nao mexe no menu de clique direito enquanto o jogador usa um
    local menu = getPlayerContextMenu and getPlayerContextMenu(win.playerNum)
    if menu and menu:isAnyVisible() then return end

    self.key, self.dirty, self.builtW = key, false, self.width
    self.part = part
    self.actions = harvest(win, part)
    self:rebuild()
end

function Strip:prerender()
    local ok, err = pcall(function()
        D.fill(self, 0, 0, self.width, self.height, "card", "card")
        D.outline(self, 0, 0, self.width, self.height, "card", "border")
    end)
    if not ok then S.fail("mechanics", err) end
end

function Strip:render()
    local ok, err = pcall(self.drawContent, self)
    if not ok then S.fail("mechanics", err) end
end

function Strip:drawContent()
    local part = self.part
    local x = T.space.sm
    local ty = floor((self.height - T.fontH.body) / 2)
    if not part then
        D.text(self, D.truncate(getText("UI_RZUI_Mech_NoPart"), self.width - 2 * x, "body"), x, ty, "dim", "body")
        return
    end
    RZUI.Icons.draw(self, partIcon(part), x, floor((self.height - 16) / 2), 16, "label")
    local name = getText("IGUI_VehiclePart" .. part:getId())
    D.text(self, D.truncate(name, self:labelWidth() - 20, "body"), x + 20, ty, "text", "body")
end

-- Opcao ligada/desligada ao vivo ---------------------------------------------------------------------------

local function restore(win)
    if win.rzStrip then win.rzStrip:setVisible(false) end
    if win.resizeWidget then
        win.resizeWidget.yonly = true
        win.resizeWidget.resizeFunction = false
    end
    win.rzW, win.minimumWidth, win.minimumHeight = nil, nil, 600
    if win.height < 600 then win:setHeight(600) end
    if win.vehicle then win:initParts() end
    local rh = win.resizable and win:resizeWidgetHeight() or 0
    for _, list in ipairs({ win.listbox, win.bodyworklist }) do
        if list then list:setHeight(win.height - rh - 10 - list:getY()) end
    end
    win.partCatRGB = { r = 1, g = 1, b = 1, a = 1 }   -- rzui-lint: ok (valores vanilla de volta)
    win.partRGB = { r = 0.8, g = 0.8, b = 0.8, a = 1 }   -- rzui-lint: ok (valores vanilla de volta)
end

RZUI.Options.onToggled("skin_mechanics", function(on)
    if on then return end
    local players = (getNumActivePlayers and getNumActivePlayers()) or 1
    for i = 0, players - 1 do
        local win = getPlayerMechanicsUI and getPlayerMechanicsUI(i)
        if win then restore(win) end
    end
end)
