--[[ RZUI/Skin/AdminPanel.lua -------------------------------------------------------------------

    Painel administrativo do jogo (ISAdminPanelUI) organizado em SECOES. Opcao: skin_admin.

    O vanilla (e cada mod que acrescenta um botao) joga tudo numa grade de 2 colunas em ordem
    alfabetica: botoes do jogo e de mods ficam misturados. Aqui os MESMOS botoes (mesmo clique, mesma
    permissao, mesma dica) sao so reposicionados e vestidos:

        Jogadores | Mundo e zonas | Servidor      <- botoes do jogo, em ordem fixa
        Refugio Z                                 <- mods do servidor
        Outros mods                               <- o resto (qualquer botao nao reconhecido cai aqui)

    COMO: nada e recriado. Os mods acrescentam o botao em momentos diferentes (no create, ou depois),
    e cada um refaz a grade do seu jeito; por isso o layout e feito no PRERENDER e refeito sempre que
    a lista de botoes ou a posicao de algum deles mudar. Os botoes sao reconhecidos pelo `internal`
    (ou, quando o mod deixa `internal = ""`, pelo nome do campo no painel): tabela RULES / FIELDS.

    Outro mod do servidor pode declarar o proprio botao:
        RZUI.AdminPanel.register("MEU_INTERNAL", "refugio", "gear")

    FAVORITOS: cada botao ganha uma estrela a direita (vazada ao passar o mouse; cheia = favorito).
    Clicar na estrela (so nela: a acao do botao NAO dispara) leva o botao para a secao "Favoritos",
    no topo; clicar de novo devolve a secao dele. Dentro de Favoritos, arrastar um botao (apertar,
    mover mais de A.DRAG_PX px, soltar) muda a ordem: o botao original escurece, um "fantasma" segue o
    mouse e uma barra vermelha de 2 px marca onde ele vai cair. Soltar fora da secao cancela; apertar e
    soltar sem mover e um clique normal. A lista fica no arquivo local Zomboid/Lua/RZUI_AdminFavorites.txt
    (uma chave por linha, na ordem: o internal do botao, ou "field:<campo do painel>", ou
    "title:<titulo>"): vale para todos os personagens e servidores. Favorito de botao que nao existe
    mais (mod removido) fica guardado e volta se o botao voltar.

    DESLIGAR a opcao devolve posicoes, tamanhos e desenho originais na hora. Se a skin for desativada
    por erro (3 falhas), o desenho volta ao vanilla mas as posicoes ficam como estao ate reabrir.
    LIMITES: sem joypad proprio (o foco do jogo segue valendo; favoritar e reordenar so com mouse);
    nao visto dentro do jogo.
]]

require "ISUI/ISPanel"
require "ISUI/ISButton"
require "RZUI/Skin"
require "RZUI/Draw"
require "RZUI/SkinButton"
require "RZUI/Icons"

pcall(require, "ISUI/AdminPanel/ISAdminPanelUI")

local S = RZUI.Skin
local T = RZUI.T
local D = RZUI.Draw
local sameColor = S.sameColor
local floor, max, min = math.floor, math.max, math.min

RZUI.AdminPanel = RZUI.AdminPanel or {}
local A = RZUI.AdminPanel

S.define("admin", "UI_RZUI_Opt_skin_admin", "UI_RZUI_Opt_skin_admin_tip")

-- Secoes e regras (DADOS) ---------------------------------------------------------------------------

A.groups = {
    { id = "players", label = "UI_RZUI_Admin_Players" },
    { id = "world",   label = "UI_RZUI_Admin_World" },
    { id = "server",  label = "UI_RZUI_Admin_Server" },
    { id = "refugio", label = "UI_RZUI_Admin_Refugio" },
    { id = "mods",    label = "UI_RZUI_Admin_Mods" },
}
A.fallbackGroup = "mods"
A.fallbackIcon = "chevron_right"

-- secao de favoritos (sempre a primeira; nao recebe botao por regra, so pela estrela)
A.favGroup = { id = "favorites", label = "UI_RZUI_Admin_Favorites", icon = "star", hint = "UI_RZUI_Admin_FavHint" }
A.FAV_FILE = "RZUI_AdminFavorites.txt"
A.DRAG_PX = 6          -- deslocamento minimo (px) para virar arrasto em vez de clique

-- internal -> { secao, icone, ordem }. Sem ordem = alfabetico, depois dos ordenados.
A.rules = A.rules or {
    -- jogo: jogadores
    SEEUSERS          = { "players", "users", 1 },
    CHECKSTATS        = { "players", "heart", 2 },
    ADMINPOWER        = { "players", "star", 3 },
    SEEROLES          = { "players", "lock", 4 },
    SEETICKETS        = { "players", "mail", 5 },
    MINISCOREBOARD    = { "players", "trophy", 6 },
    -- jogo: mundo e zonas
    SEESAFEHOUSES     = { "world", "home", 1 },
    SEEFACTIONS       = { "world", "users", 2 },
    SAFEZONE          = { "world", "plus", 3 },
    NONPVPZONE        = { "world", "map_pin", 4 },
    ZONE_EDITOR       = { "world", "edit", 5 },
    CLIMATE           = { "world", "clock", 6 },
    -- jogo: servidor
    SEEOPTIONS        = { "server", "gear", 1 },
    SANDBOX           = { "server", "wrench", 2 },
    STATISTICS        = { "server", "info", 3 },
    PVPLOGTOOL        = { "server", "filter", 4 },
    ITEMLIST          = { "server", "backpack", 5 },
    -- mods do servidor
    RZ_ACCOUNTLOOKUP  = { "refugio", "search" },
    SERVERPULSE       = { "refugio", "bell" },
    TST_ADMIN         = { "refugio", "star" },
    ZRZ_ADMIN         = { "refugio", "map_pin" },
    ZRZ_OUTPOST_ADMIN = { "refugio", "coin" },
    -- mods de terceiros conhecidos (so o icone; a secao ja seria "mods")
    SERVERSHOP_ADMIN   = { "mods", "coin" },
    ANIMALTOOLS_REMOVE = { "mods", "trash" },
    ISO_REGION_DEBUG   = { "mods", "info" },
}

-- campo do painel -> regra, para mods que criam o botao com internal vazio
A.fields = A.fields or {
    rvInteriorManagerBtn = { "mods", "car" },
    busStopManagerBtn    = { "mods", "pin" },
}

--- Declara o botao de um mod: `key` e o `internal` do botao (ou o nome do campo no painel, com
--- byField = true). group: players | world | server | refugio | mods.
function A.register(key, group, icon, order, byField)
    local rule = { group, icon, order }
    if byField then A.fields[key] = rule else A.rules[key] = rule end
end

-- Medidas -------------------------------------------------------------------------------------------

local function iconPx() return T.fontH.body > 16 and 24 or 16 end

-- espaco a direita do botao guardado para a estrela (o texto e truncado antes dela)
local function starReserve() return iconPx() + T.space.xs end

local function metrics()
    local m = {}
    m.pad = T.padWindow
    m.gap = T.space.sm
    m.th = T.snap(T.fontH.title + 12)                     -- barra de titulo
    m.headH = T.snap(T.fontH.body + 8)                    -- titulo de secao
    m.btnH = max(T.btnH, T.snap(T.fontH.body + 8))
    m.secGap = T.space.md                                 -- respiro entre secoes
    return m
end

-- Levantamento dos botoes ------------------------------------------------------------------------------

local function ruleFor(panel, btn)
    local internal = btn.internal
    if internal ~= nil and internal ~= "" and A.rules[internal] then return A.rules[internal] end
    for field, rule in pairs(A.fields) do
        if panel[field] == btn then return rule end
    end
    return nil
end

--- Chave estavel do botao para a lista de favoritos.
local function favKey(panel, btn)
    local internal = btn.internal
    if internal ~= nil and internal ~= "" then return internal end
    for field in pairs(A.fields) do
        if panel[field] == btn then return "field:" .. field end
    end
    for k, v in pairs(panel) do
        if v == btn and type(k) == "string" then return "field:" .. k end
    end
    return "title:" .. tostring(btn.title)
end
A.favKey = favKey

local function trim(str) return (str:gsub("^%s+", ""):gsub("%s+$", "")) end

--- Lista ordenada de chaves favoritas (lida do arquivo local uma vez por sessao).
function A.loadFavorites()
    if A.favs then return A.favs end
    local list, seen = {}, {}
    if getFileReader then
        local ok, err = pcall(function()
            local r = getFileReader(A.FAV_FILE, false)
            if not r then return end
            while true do
                local line = r:readLine()
                if line == nil then break end
                line = trim(line)
                if line ~= "" and not seen[line] then
                    seen[line] = true
                    list[#list + 1] = line
                end
            end
            r:close()
        end)
        if not ok then print("[RZUI] favoritos do painel de admin: erro ao ler (" .. tostring(err) .. ")") end
    end
    A.favs = list
    return list
end

function A.saveFavorites()
    if not (A.favs and getFileWriter) then return end
    local ok, err = pcall(function()
        local w = getFileWriter(A.FAV_FILE, true, false)
        if not w then return end
        for _, key in ipairs(A.favs) do w:write(key .. "\n") end
        w:close()
    end)
    if not ok then print("[RZUI] favoritos do painel de admin: erro ao gravar (" .. tostring(err) .. ")") end
end

local function favIndex(key)
    for i, k in ipairs(A.loadFavorites()) do
        if k == key then return i end
    end
    return nil
end

function A.isFavorite(key) return favIndex(key) ~= nil end

local function markDirty(panel)
    if panel and panel.rzAdmin then panel.rzAdmin.dirty = true end
end

--- Liga/desliga o favorito do botao (vai para o fim de Favoritos ou volta para a secao dele).
function A.toggleFavorite(btn)
    local key = btn and btn.rzFavKey
    if not key then return end
    local favs = A.loadFavorites()
    local i = favIndex(key)
    if i then table.remove(favs, i) else favs[#favs + 1] = key end
    A.saveFavorites()
    markDirty(btn.rzAdminPanel)
end

--- Move o favorito `key` para a posicao `pos` (1..n+1, antes do favorito que hoje esta em `pos`)
--- entre os favoritos presentes no painel. Favoritos de botoes ausentes vao para o fim da lista.
--- Devolve true se a ordem mudou.
function A.moveFavorite(panel, key, pos)
    local st = panel and panel.rzAdmin
    if not (st and st.favSlots) then return false end
    local present, from = {}, nil
    for i, slot in ipairs(st.favSlots) do
        present[i] = slot.key
        if slot.key == key then from = i end
    end
    if not from then return false end
    table.remove(present, from)
    if pos > from then pos = pos - 1 end
    pos = max(1, min(pos, #present + 1))
    table.insert(present, pos, key)

    local isPresent, out = {}, {}
    for _, k in ipairs(present) do isPresent[k] = true; out[#out + 1] = k end
    local old = A.loadFavorites()
    for _, k in ipairs(old) do
        if not isPresent[k] then out[#out + 1] = k end
    end
    local changed = #out ~= #old
    for i = 1, #out do
        if out[i] ~= old[i] then changed = true end
    end
    A.favs = out
    if changed then
        A.saveFavorites()
        markDirty(panel)
    end
    return changed
end

--- Onde o favorito arrastado cairia com o mouse onde esta: { pos, slot, after } ou nil (fora da secao).
function A.dropTarget(panel)
    local st = panel and panel.rzAdmin
    if not (st and st.favSlots and #st.favSlots > 0 and st.favArea) then return nil end
    local mx, my = panel:getMouseX(), panel:getMouseY()
    local a = st.favArea
    if mx < a.x0 or mx > a.x1 or my < a.y0 or my > a.y1 then return nil end
    local best, bestD
    for i, slot in ipairs(st.favSlots) do
        local dx = mx - (slot.x + slot.w / 2)
        local dy = (my - (slot.y + slot.h / 2)) * 3      -- peso maior na vertical: fica na mesma linha
        local d = dx * dx + dy * dy
        if not bestD or d < bestD then best, bestD = i, d end
    end
    local slot = st.favSlots[best]
    local after = mx >= slot.x + slot.w / 2
    return { pos = after and best + 1 or best, slot = slot, after = after }
end

-- Botao do painel (estrela + arrasto) -------------------------------------------------------------------
-- Deriva do botao vestido: sem a skin ativa (desligada ou desativada por erro) tudo cai no ISButton.

A.Button = RZUI.SkinButton:derive("RZUI_AdminButton")
local AB = A.Button
local SB = RZUI.SkinButton

local function live() return S.active("admin") end

--- true se (x, y), local ao botao, esta na area da estrela.
function AB:starHit(x, y)
    if not live() or x == nil or y == nil then return false end
    return x >= self.width - T.space.sm - iconPx() - T.space.xs and x < self.width and y >= 0 and y < self.height
end

local function dragging(btn)
    local d = btn.rzDrag
    return d ~= nil and d.active
end

local function updateDrag(self)
    local d = self.rzDrag
    local p = self.rzAdminPanel
    if not d or d.active or not p then return end
    local dx, dy = p:getMouseX() - d.x0, p:getMouseY() - d.y0
    if math.abs(dx) + math.abs(dy) >= A.DRAG_PX then
        d.active = true
        self.pressed = false        -- virou arrasto: soltar nao dispara a acao do botao
    end
end

-- Termina o arrasto (se havia). Devolve true se era um arrasto de verdade (o soltar nao e clique).
local function finishDrag(self)
    local d = self.rzDrag
    self.rzDrag = nil
    if not (d and d.active) then return false end
    self.pressed = false
    local p = self.rzAdminPanel
    if live() and p and p.rzAdmin then
        local t = A.dropTarget(p)
        if t then A.moveFavorite(p, self.rzFavKey, t.pos) end
    end
    return true
end

function AB:onMouseDown(x, y)
    if live() then
        if self:starHit(x, y) then
            self.rzStarDown = true          -- so a estrela: nao "aperta" o botao
            return
        end
        if self.rzFav and self.rzAdminPanel then
            local p = self.rzAdminPanel
            self.rzDrag = { ox = x, oy = y, x0 = p:getMouseX(), y0 = p:getMouseY(), active = false }
        end
    end
    return SB.onMouseDown(self, x, y)
end

function AB:onMouseMove(dx, dy)
    SB.onMouseMove(self, dx, dy)
    if self.rzDrag then updateDrag(self) end
end

function AB:onMouseMoveOutside(dx, dy)
    SB.onMouseMoveOutside(self, dx, dy)
    if self.rzDrag then updateDrag(self) end
end

function AB:onMouseUp(x, y)
    if self.rzStarDown then
        self.rzStarDown = false
        if self:starHit(x, y) then
            if getSoundManager and self.sounds and self.sounds.activate then
                getSoundManager():playUISound(self.sounds.activate)
            end
            A.toggleFavorite(self)
        end
        return
    end
    if finishDrag(self) then return end
    return SB.onMouseUp(self, x, y)
end

function AB:onMouseUpOutside(x, y)
    self.rzStarDown = false
    if finishDrag(self) then return end
    return SB.onMouseUpOutside(self, x, y)
end

function AB:prerender()
    if live() then
        -- sobre a estrela, a dica do botao vira "Adicionar/Remover dos favoritos" (e volta ao sair)
        local overStar = self.mouseOver and self:starHit(self:getMouseX(), self:getMouseY())
        if overStar then
            if not self.rzTipSwapped then self.rzTipSaved, self.rzTipSwapped = self.tooltip, true end
            self.tooltip = getText(self.rzFav and "UI_RZUI_Admin_FavRemove" or "UI_RZUI_Admin_FavAdd")
        elseif self.rzTipSwapped then
            self.tooltip, self.rzTipSaved, self.rzTipSwapped = self.rzTipSaved, nil, false
        end
    end
    return SB.prerender(self)
end

local function drawExtras(self)
    local isz = iconPx()
    local x = self.width - T.space.sm - isz
    local y = floor((self.height - isz) / 2)
    local overStar = self.mouseOver and self:starHit(self:getMouseX(), self:getMouseY())
    if self.rzFav then
        RZUI.Icons.draw(self, "star", x, y, isz, overStar and "text" or "label")
    elseif self.mouseOver then
        RZUI.Icons.draw(self, "star_o", x, y, isz, overStar and "text" or "dim")
    end
    if dragging(self) then
        D.fill(self, 0, 0, self.width, self.height, "btn", "window", 0.75)   -- lugar de origem, apagado
    end
end

function AB:render()
    if not live() then return SB.render(self) end
    -- favorito sob o mouse: o icone vira a alca de arrastar
    local icon = self.iconName
    if self.rzFav and self.mouseOver and not dragging(self) then self.iconName = "grip" end
    local ok, err = pcall(SB.render, self)
    self.iconName = icon
    if not ok then error(err, 0) end
    local ok2, err2 = pcall(drawExtras, self)
    if not ok2 then S.fail("admin", err2) end
end

local function collect(panel)
    local list = {}
    for _, child in pairs(panel:getChildren()) do
        if child ~= panel.cancel and child.internal ~= nil and child.title ~= nil then
            list[#list + 1] = child
        end
    end
    return list
end

local function remember(btn)
    if btn.rzAdminOrig then return end
    btn.rzAdminOrig = {
        x = btn:getX(), y = btn:getY(), w = btn:getWidth(), h = btn:getHeight(),
        meta = getmetatable(btn), font = btn.font, tooltip = btn.tooltip,
    }
end

local function place(state, btn, x, y, w, h)
    btn:setX(x); btn:setY(y); btn:setWidth(w); btn:setHeight(h)
    state.placed[btn] = { x = x, y = y, w = w, h = h }
end

-- Layout ------------------------------------------------------------------------------------------------

local function layout(panel)
    local m = metrics()
    local buttons = collect(panel)

    if not panel.rzAdminOrig then
        panel.rzAdminOrig = { w = panel:getWidth(), h = panel:getHeight() }
    end

    -- separa por secao (favorito vai para a secao de favoritos, na ordem da lista)
    local favPos = {}
    for i, key in ipairs(A.loadFavorites()) do favPos[key] = favPos[key] or i end
    local byGroup = {}
    local widest = 0
    for _, btn in ipairs(buttons) do
        remember(btn)
        local rule = ruleFor(panel, btn)
        local key = favKey(panel, btn)
        local fav = favPos[key]
        local gid = fav and A.favGroup.id or (rule and rule[1] or A.fallbackGroup)
        local icon = rule and rule[2] or A.fallbackIcon
        byGroup[gid] = byGroup[gid] or {}
        table.insert(byGroup[gid], { btn = btn, order = fav or (rule and rule[3]) or 1000, title = tostring(btn.title) })
        RZUI.reskinButton(btn, "admin", "neutral", icon)
        setmetatable(btn, AB)
        btn.titleLeft = true
        btn.reserveRight = starReserve()
        btn.rzFavKey, btn.rzFav, btn.rzAdminPanel = key, fav ~= nil, panel
        widest = max(widest, D.textW(tostring(btn.title), "body"))
    end
    -- secao declarada mas inexistente cai em "outros mods" (nunca some botao)
    local groups = { A.favGroup }
    for _, g in ipairs(A.groups) do groups[#groups + 1] = g end
    local known = {}
    for _, g in ipairs(groups) do known[g.id] = true end
    for gid, list in pairs(byGroup) do
        if not known[gid] then
            byGroup[A.fallbackGroup] = byGroup[A.fallbackGroup] or {}
            for _, e in ipairs(list) do table.insert(byGroup[A.fallbackGroup], e) end
            byGroup[gid] = nil
        end
    end

    -- largura do botao e numero de colunas
    local btnW = T.snap(max(168, widest + iconPx() + T.space.xs + 2 * T.space.sm + T.space.sm + starReserve()))
    local screenW = getCore():getScreenWidth()
    local cols = 3
    while cols > 1 and 2 * m.pad + cols * btnW + (cols - 1) * m.gap > screenW - 2 * m.pad do
        cols = cols - 1
    end
    local width = 2 * m.pad + cols * btnW + (cols - 1) * m.gap

    local state = { placed = {}, headers = {}, count = #buttons, th = m.th, m = m }
    local y = m.th + m.pad
    for _, g in ipairs(groups) do
        local list = byGroup[g.id]
        if list and #list > 0 then
            table.sort(list, function(a, b)
                if a.order ~= b.order then return a.order < b.order end
                return a.title:lower() < b.title:lower()
            end)
            local headY = y
            table.insert(state.headers, { y = y, label = g.label, icon = g.icon,
                                          hint = (g.hint and #list >= 2) and g.hint or nil })
            y = y + m.headH
            for i, e in ipairs(list) do
                local col = (i - 1) % cols
                local row = floor((i - 1) / cols)
                place(state, e.btn, m.pad + col * (btnW + m.gap), y + row * (m.btnH + m.gap), btnW, m.btnH)
            end
            local rows = floor((#list - 1) / cols) + 1
            y = y + rows * (m.btnH + m.gap) - m.gap
            if g == A.favGroup then
                -- vagas dos favoritos (ordem atual) e area onde soltar um arrastado
                state.favSlots = {}
                for i, e in ipairs(list) do
                    local p = state.placed[e.btn]
                    state.favSlots[i] = { btn = e.btn, key = e.btn.rzFavKey, x = p.x, y = p.y, w = p.w, h = p.h }
                end
                state.favArea = { x0 = 0, x1 = width, y0 = headY, y1 = y + floor(m.btnH / 2) }
            end
            y = y + m.secGap
        end
    end

    -- rodape: Fechar a direita
    local cancel = panel.cancel
    if cancel then
        remember(cancel)
        RZUI.reskinButton(cancel, "admin", "neutral", "close")
        local cw = T.snap(max(112, D.textW(tostring(cancel.title), "body") + iconPx() + T.space.xs + 2 * T.space.md))
        y = y + T.space.xs
        place(state, cancel, width - m.pad - cw, y, cw, m.btnH)
        y = y + m.btnH
    end
    local height = y + m.pad

    panel:setWidth(width)
    panel:setHeight(height)
    state.w, state.h = width, height

    -- nao deixar a janela sair da tela depois de crescer
    local screenH = getCore():getScreenHeight()
    if panel:getX() + width > screenW then panel:setX(max(0, screenW - width)) end
    if panel:getY() + height > screenH then panel:setY(max(0, screenH - height)) end

    panel.rzAdmin = state
end

A.layout = layout

local function needsLayout(panel)
    local st = panel.rzAdmin
    if not st then return true end
    if st.dirty then return true end                                 -- favorito mudou
    if panel.width ~= st.w or panel.height ~= st.h then return true end
    local n = 0
    for _, child in pairs(panel:getChildren()) do
        if child.internal ~= nil and child.title ~= nil then
            local p = st.placed[child]
            if not p then return true end                            -- botao novo
            if child.x ~= p.x or child.y ~= p.y or child.width ~= p.w or child.height ~= p.h then
                return true                                          -- outro mod refez a grade
            end
            if child ~= panel.cancel then n = n + 1 end
        end
    end
    return n ~= st.count
end

--- Devolve posicoes, tamanhos e desenho originais (opcao desligada).
function A.restore(panel)
    if not panel or not panel.rzAdmin then return end
    for _, child in pairs(panel:getChildren()) do
        local o = child.rzAdminOrig
        if o then
            child:setX(o.x); child:setY(o.y); child:setWidth(o.w); child:setHeight(o.h)
            if o.meta then setmetatable(child, o.meta) end
            child.font = o.font
            if child.rzTipSwapped then child.tooltip = child.rzTipSaved end
            child.titleLeft, child.iconName, child.kind, child.skinName = nil, nil, nil, nil
            child.reserveRight, child.rzFavKey, child.rzFav, child.rzAdminPanel = nil, nil, nil, nil
            child.rzDrag, child.rzStarDown, child.rzTipSaved, child.rzTipSwapped = nil, nil, nil, nil
            child.rzAdminOrig = nil
        end
    end
    local po = panel.rzAdminOrig
    if po then
        panel:setWidth(po.w); panel:setHeight(po.h)
        panel.rzAdminOrig = nil
    end
    panel.rzAdmin = nil
end

-- Desenho -------------------------------------------------------------------------------------------------

if not ISAdminPanelUI then
    print("[RZUI] skin 'admin': ISAdminPanelUI ausente; ignorada")
    return A
end

S.wrap("admin", ISAdminPanelUI, "prerender", function(orig, self, ...)
    if needsLayout(self) then layout(self) end
    local th = self.rzAdmin.th
    local baseRectS, baseBorderS = self.drawRectStatic, self.drawRectBorderStatic

    return S.with("admin", self, {
        drawRectStatic = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and y == 0 and w == s.width and h == s.height and sameColor(s.backgroundColor, a, r, g, b) then
                local st = D.static(s)
                D.fill(st, 0, 0, w, h, "window", "window")                -- corpo
                D.fill(st, 0, 0, w, th, "top8", "title")                  -- barra de titulo
                D.accentLine(st, 0, th - T.accentLine, w)
                return
            end
            return baseRectS(s, x, y, w, h, a, r, g, b)
        end,
        drawRectBorderStatic = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and y == 0 and w == s.width and h == s.height and sameColor(s.borderColor, a, r, g, b) then
                D.outline(D.static(s), 0, 0, w, h, "window", "border")    -- contorno
                return
            end
            return baseBorderS(s, x, y, w, h, a, r, g, b)
        end,
    }, orig, self, ...)
end)

S.wrap("admin", ISAdminPanelUI, "render", function(orig, self, ...)
    local st = self.rzAdmin
    if not st then return orig(self, ...) end
    local baseText = self.drawText
    local title = getText("IGUI_AdminPanel_AdminPanel")
    local m = st.m

    local r1, r2, r3 = S.with("admin", self, {
        drawText = function(s, str, x, y, r, g, b, a, font)
            if str == title and font == UIFont.Medium then   -- rzui-lint: ok (reconhece a chamada vanilla)
                -- titulo centralizado do vanilla -> a esquerda, na barra
                -- (pelo baseText: D.text chamaria s:drawText, que e esta mesma sobreposicao)
                local ca, cr, cg, cb = D.comps("text")
                baseText(s, str, m.pad, floor((st.th - T.accentLine - T.fontH.title) / 2), cr, cg, cb, ca, T.font.title)
                return
            end
            return baseText(s, str, x, y, r, g, b, a, font)
        end,
    }, orig, self, ...)

    -- titulos de secao: [icone] texto + fio ate a borda (+ dica a direita, em Favoritos)
    for _, h in ipairs(st.headers) do
        local label = getText(h.label)
        local ty = h.y + floor((m.headH - T.fontH.body) / 2) - 2
        local lx = m.pad
        if h.icon then
            RZUI.Icons.draw(self, h.icon, lx, ty + floor((T.fontH.body - 16) / 2), 16, "label")
            lx = lx + 16 + T.space.xs
        end
        D.text(self, label, lx, ty, "label", "body")
        lx = lx + D.textW(label, "body") + T.space.sm
        local rx = self.width - m.pad
        if h.hint then
            local hint = getText(h.hint)
            D.text(self, hint, rx, ty + floor((T.fontH.body - T.fontH.meta) / 2), "dim", "meta", "right")
            rx = rx - D.textW(hint, "meta") - T.space.sm
        end
        D.rect(self, lx, ty + floor(T.fontH.body / 2), rx - lx, T.border, "border", 0.7)
    end

    -- arrasto de um favorito: barra de onde vai cair + "fantasma" do botao seguindo o mouse
    local dragged
    for _, slot in ipairs(st.favSlots or {}) do
        if dragging(slot.btn) then dragged = slot break end
    end
    if dragged then
        local d = dragged.btn.rzDrag
        local gx, gy = self:getMouseX() - d.ox, self:getMouseY() - d.oy
        D.fill(self, gx, gy, dragged.w, dragged.h, "btn", "btnHover", 0.97)
        D.outline(self, gx, gy, dragged.w, dragged.h, "btn", "accent")          -- borda de foco
        local isz = iconPx()
        local ix = gx + T.space.sm
        RZUI.Icons.draw(self, "grip", ix, gy + floor((dragged.h - isz) / 2), isz, "text")
        local tx = ix + isz + T.space.xs
        local shown = D.truncate(tostring(dragged.btn.title), dragged.w - (tx - gx) - T.space.sm, "body")
        D.text(self, shown, tx, gy + floor((dragged.h - T.fontH.body) / 2), "text", "body")
        -- barra de onde vai cair: por cima do fantasma, para nunca ficar escondida
        local t = A.dropTarget(self)
        if t then
            local s = t.slot
            local lx = t.after and (s.x + s.w + floor(m.gap / 2) - 1) or (s.x - floor(m.gap / 2) - 1)
            D.rect(self, lx, s.y, T.accentLine, s.h, "accent")                  -- detalhe de 2 px
        end
    end
    return r1, r2, r3
end)

RZUI.Options.onToggled("skin_admin", function(on)
    if not on then A.restore(ISAdminPanelUI.instance) end
end)

return A
