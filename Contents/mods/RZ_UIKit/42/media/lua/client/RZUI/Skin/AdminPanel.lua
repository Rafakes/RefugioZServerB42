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

    DESLIGAR a opcao devolve posicoes, tamanhos e desenho originais na hora. Se a skin for desativada
    por erro (3 falhas), o desenho volta ao vanilla mas as posicoes ficam como estao ate reabrir.
    LIMITES: sem joypad proprio (o foco do jogo segue valendo); nao visto dentro do jogo.
]]

require "ISUI/ISPanel"
require "ISUI/ISButton"
require "RZUI/Skin"
require "RZUI/Draw"
require "RZUI/SkinButton"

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
        meta = getmetatable(btn), font = btn.font,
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

    -- separa por secao
    local byGroup = {}
    local widest = 0
    for _, btn in ipairs(buttons) do
        remember(btn)
        local rule = ruleFor(panel, btn)
        local gid = rule and rule[1] or A.fallbackGroup
        local icon = rule and rule[2] or A.fallbackIcon
        byGroup[gid] = byGroup[gid] or {}
        table.insert(byGroup[gid], { btn = btn, order = rule and rule[3] or 1000, title = tostring(btn.title) })
        RZUI.reskinButton(btn, "admin", "neutral", icon)
        btn.titleLeft = true
        widest = max(widest, D.textW(tostring(btn.title), "body"))
    end
    -- secao declarada mas inexistente cai em "outros mods" (nunca some botao)
    local known = {}
    for _, g in ipairs(A.groups) do known[g.id] = true end
    for gid, list in pairs(byGroup) do
        if not known[gid] then
            byGroup[A.fallbackGroup] = byGroup[A.fallbackGroup] or {}
            for _, e in ipairs(list) do table.insert(byGroup[A.fallbackGroup], e) end
            byGroup[gid] = nil
        end
    end

    -- largura do botao e numero de colunas
    local btnW = T.snap(max(168, widest + iconPx() + T.space.xs + 2 * T.space.sm + T.space.sm))
    local screenW = getCore():getScreenWidth()
    local cols = 3
    while cols > 1 and 2 * m.pad + cols * btnW + (cols - 1) * m.gap > screenW - 2 * m.pad do
        cols = cols - 1
    end
    local width = 2 * m.pad + cols * btnW + (cols - 1) * m.gap

    local state = { placed = {}, headers = {}, count = #buttons, th = m.th, m = m }
    local y = m.th + m.pad
    for _, g in ipairs(A.groups) do
        local list = byGroup[g.id]
        if list and #list > 0 then
            table.sort(list, function(a, b)
                if a.order ~= b.order then return a.order < b.order end
                return a.title:lower() < b.title:lower()
            end)
            table.insert(state.headers, { y = y, label = g.label })
            y = y + m.headH
            for i, e in ipairs(list) do
                local col = (i - 1) % cols
                local row = floor((i - 1) / cols)
                place(state, e.btn, m.pad + col * (btnW + m.gap), y + row * (m.btnH + m.gap), btnW, m.btnH)
            end
            local rows = floor((#list - 1) / cols) + 1
            y = y + rows * (m.btnH + m.gap) - m.gap + m.secGap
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
            child.titleLeft, child.iconName, child.kind, child.skinName = nil, nil, nil, nil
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

    -- titulos de secao: texto + fio ate a borda
    for _, h in ipairs(st.headers) do
        local label = getText(h.label)
        local ty = h.y + floor((m.headH - T.fontH.body) / 2) - 2
        D.text(self, label, m.pad, ty, "label", "body")
        local lx = m.pad + D.textW(label, "body") + T.space.sm
        D.rect(self, lx, ty + floor(T.fontH.body / 2), self.width - m.pad - lx, T.border, "border", 0.7)
    end
    return r1, r2, r3
end)

RZUI.Options.onToggled("skin_admin", function(on)
    if not on then A.restore(ISAdminPanelUI.instance) end
end)

return A
