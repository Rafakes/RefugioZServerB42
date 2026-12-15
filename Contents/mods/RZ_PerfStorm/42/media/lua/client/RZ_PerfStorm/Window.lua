--[[ RZ_PerfStorm/Window.lua ----------------------------------------------------------------------

    Janela de admin "Desempenho do servidor" (RZ_UIKit). Abas:
        Lua        funcoes Lua do servidor por mod e arquivo:linha (tempo, chamadas, maior, total)
        Comandos   sendClientCommand / sendServerCommand por modulo e comando (bytes, pacotes)
        ModData    Global ModData por tag (bytes, pacotes)
        Quadrados  evento LoadGridsquare / MapObjects.loadGridSquare e as funcoes chamadas dentro
        Servidor   TPS, tick medio/maximo, jogadores, zumbis, celulas, memoria

    Pede a aba ativa ao servidor 1x/s enquanto esta visivel; fechada = nada de rede e o servidor
    desliga a medicao sozinho.
]]

if not isClient() then
    return
end

require "RZ_PerfStorm/Client"
pcall(require, "RZUI/Window")
pcall(require, "RZUI/Button")
pcall(require, "RZUI/TabBar")
pcall(require, "RZUI/List")

if not (RZUI and RZUI.Window and RZUI.Button and RZUI.TabBar and RZUI.List) then
    print("[RZ_PerfStorm] RZ_UIKit ausente: janela desativada.")
    return
end

local P = RZPerfStorm
local T = RZUI.T
local D = RZUI.Draw

local WIN_W, WIN_H = 780, 540
local WINDOWS = { 5, 10, 30, 60 }
local NUM_W_MIN = 72      -- largura minima de cada coluna numerica (cresce com a fonte)
local COL1_W = 132        -- coluna "Mod" (abas Lua e Quadrados)
local GRAPH_H = 52

RZPerfStorm_Window = RZUI.Window:derive("RZPerfStorm_Window")
local W = RZPerfStorm_Window

-- ------------------------------------------------------------------------------------------------
-- Formatacao

local function fmtMs(v)
    v = tonumber(v) or 0
    if v < 10 then
        return string.format("%.2f", v)
    elseif v < 100 then
        return string.format("%.1f", v)
    elseif v < 10000 then
        return string.format("%.0f", v)
    end
    return string.format("%.1fk", v / 1000)
end

local function fmtBytes(v)
    v = tonumber(v) or 0
    if v < 1024 then
        return string.format("%d B", math.floor(v))
    elseif v < 1024 * 1024 then
        return string.format("%.1f KB", v / 1024)
    end
    return string.format("%.2f MB", v / (1024 * 1024))
end

local function fmtNum(v)
    v = tonumber(v) or 0
    if v >= 1000000 then
        return string.format("%.1fM", v / 1000000)
    elseif v >= 10000 then
        return string.format("%.1fk", v / 1000)
    end
    return tostring(math.floor(v + 0.5))
end

local function fmtDur(sec)
    sec = math.floor(tonumber(sec) or 0)
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    if h > 0 then
        return string.format("%dh %02dm", h, m)
    elseif m > 0 then
        return string.format("%dm %02ds", m, s)
    end
    return string.format("%ds", s)
end

--- Estado de "ms de Lua por segundo" (1 s = 1000 ms; acima de 20 ms/s uma funcao ja pesa).
local function msPerSecState(v)
    if v >= 20 then
        return "bad"
    elseif v >= 5 then
        return "warn"
    end
    return nil
end

-- ------------------------------------------------------------------------------------------------
-- Colunas (mesma geometria no cabecalho e nas linhas)

--- Cabe o valor mais largo ("888.8 KB") com folga, na fonte do jogador.
local function numW()
    return math.max(NUM_W_MIN, D.textW("888.8 KB", "meta") + T.space.md)
end

--- Largura da 1a coluna: "Mod" nas abas de Lua; nas de rede so "chega"/"sai", entao estreita.
local function col1Width(tab)
    if tab == "cmd" or tab == "moddata" then
        local w = math.max(D.textW(getText("UI_RZPS_Dir_Rx"), "meta"), D.textW(getText("UI_RZPS_Dir_Tx"), "meta"),
            D.textW(getText("UI_RZPS_Col_Dir"), "meta"))
        return w + T.space.md
    end
    return COL1_W
end

local function columns(x, w, c1w)
    c1w = c1w or COL1_W
    local nums = {}
    local nw = numW()
    local right = x + w - T.space.sm
    for i = 5, 1, -1 do
        nums[i] = right
        right = right - nw
    end
    local c1 = x + T.accentBar + T.space.sm
    local c2 = c1 + c1w
    return { c1 = c1, c2 = c2, c2w = (nums[1] - nw) - c2 - T.space.sm, nums = nums }
end

--- Corta pelo COMECO ("...Arquivo.lua:123"): em arquivo:linha o que importa e o fim.
local function truncateHead(str, maxW, font)
    if D.textW(str, font) <= maxW then
        return str
    end
    local dots = "..."
    local i = 1
    local n = #str
    while i < n and D.textW(dots .. string.sub(str, i), font) > maxW do
        i = i + 1
    end
    return dots .. string.sub(str, i)
end

local function rowRenderer(list, item, index, x, y, w, h, selected, hover)
    if not item then
        return
    end
    local c1w = list.col1W or COL1_W
    local cols = columns(x, w, c1w)
    local ty = y + math.floor((h - T.fontH.body) / 2)
    local my = y + math.floor((h - T.fontH.meta) / 2)
    D.text(list, D.truncate(item.c1 or "", c1w - T.space.sm, "meta"), cols.c1, my, "dim", "meta")
    local c2 = item.c2 or ""
    c2 = item.headTrunc and truncateHead(c2, cols.c2w, "body") or D.truncate(c2, cols.c2w, "body")
    D.text(list, c2, cols.c2, ty, selected and "text" or "label", "body")
    for i = 1, 5 do
        local v = item.n and item.n[i] or ""
        local color = (item.state and item.state[i]) or "text"
        D.text(list, v, cols.nums[i], my, color, "meta", "right")
    end
end

-- ------------------------------------------------------------------------------------------------

function W:new(x, y)
    local o = RZUI.Window.new(self, x, y, WIN_W, WIN_H, getText("UI_RZPS_Title"))
    o.titleIcon = "chart"
    o.tab = "lua"
    o.sort = 1
    o.winIdx = 2
    o.lastPoll = 0
    o.items = {}
    return o
end

function W:createChildren()
    RZUI.Window.createChildren(self)
    if self.pinButton then
        self.pinButton:setVisible(false)
    end

    local cx, cy, cw, ch = self:contentRect()
    self.tabs = RZUI.TabBar:new(cx, cy, cw)
    self.tabs:setTabs({
        { id = "lua", label = getText("UI_RZPS_Tab_Lua"), icon = "flame" },
        { id = "cmd", label = getText("UI_RZPS_Tab_Cmd"), icon = "swap" },
        { id = "moddata", label = getText("UI_RZPS_Tab_ModData"), icon = "book" },
        { id = "lgs", label = getText("UI_RZPS_Tab_Lgs"), icon = "map_pin" },
        { id = "world", label = getText("UI_RZPS_Tab_World"), icon = "gear" },
    })
    self.tabs:setOnChange(self, function(owner, id)
        owner:setTab(id)
    end)
    self.tabs:setActive("lua", true)
    self:addChild(self.tabs)

    local y = cy + T.btnH + T.pad
    local x = cx + T.pad
    self.sortButtons = {}
    local sorts = {
        { 1, "UI_RZPS_Sort_Window", "clock" },
        { 2, "UI_RZPS_Sort_Total", "chart" },
        { 3, "UI_RZPS_Sort_Count", "sort" },
    }
    for _, s in ipairs(sorts) do
        local label = getText(s[2])
        local bw = math.max(80, RZUI.Button.fitWidth(label, s[3]))
        local b = RZUI.Button:new(x, y, bw, T.btnH, label, self, W.onSort, { icon = s[3] })
        b.internal = s[1]
        b.tooltip = getText("UI_RZPS_SortTip")
        self:addChild(b)
        table.insert(self.sortButtons, b)
        x = x + bw + T.space.xs
    end
    x = x + T.space.sm
    self.winX = x
    -- largura do rotulo mais comprido ("Janela: 60 s")
    local winW = RZUI.Button.fitWidth(getText("UI_RZPS_Window", tostring(WINDOWS[#WINDOWS])), "hourglass")
    self.winButton = RZUI.Button:new(x, y, math.max(120, winW), T.btnH, "", self, W.onWindow, { icon = "hourglass" })
    self.winButton.tooltip = getText("UI_RZPS_WindowTip")
    self:addChild(self.winButton)

    local resetW = math.max(96, RZUI.Button.fitWidth(getText("UI_RZPS_Reset"), "refresh"))
    self.resetButton = RZUI.Button:new(cx + cw - T.pad - resetW, y, resetW, T.btnH, getText("UI_RZPS_Reset"), self,
        W.onReset, { kind = "danger", icon = "refresh" })
    self.resetButton.tooltip = getText("UI_RZPS_ResetTip")
    self:addChild(self.resetButton)

    -- resumo + grafico + cabecalho ficam no prerender; a lista ocupa o resto
    self.toolbarBottom = y + T.btnH
    local listY = self:listTop()
    self.list = RZUI.List:new(cx + T.pad, listY, cw - T.pad * 2, (cy + ch) - listY - T.pad)
    self.list:setRowRenderer(rowRenderer)
    self.list:setSelectable(false)
    self.list:setEmptyText(getText("UI_RZPS_Waiting"))
    self:addChild(self.list)

    self:refreshControls()
end

--- y do topo da lista: barra de botoes, resumo, rotulo + grafico, cabecalho das colunas.
function W:listTop()
    local y = self.toolbarBottom + T.space.sm
    y = y + T.fontH.body + T.space.sm                -- resumo
    y = y + T.fontH.meta + T.space.xs + GRAPH_H      -- grafico
    y = y + T.space.sm + T.fontH.meta + T.space.xs   -- cabecalho
    return y
end

function W:refreshControls()
    for _, b in ipairs(self.sortButtons) do
        b:setKind(b.internal == self.sort and "primary" or "neutral")
        b:setVisible(self.tab ~= "world")
    end
    self.winButton:setTitle(getText("UI_RZPS_Window", tostring(WINDOWS[self.winIdx])))
    -- na aba Servidor nao ha ordenacao: o botao da janela vai para o inicio da barra
    local cx = self:contentRect()
    self.winButton:setX(self.tab == "world" and (cx + T.pad) or self.winX)
    self.list:setVisible(self.tab ~= "world")
    self.list.col1W = col1Width(self.tab)
end

function W:setTab(id)
    self.tab = id
    self:refreshControls()
    local cached = P.data[id]
    self.items = {}
    if cached then
        self:onData(id, cached)
    else
        self.list:setItems({})
    end
    self:poll(true)
end

function W:onSort(button)
    self.sort = button.internal
    self:refreshControls()
    self:poll(true)
end

function W:onWindow()
    self.winIdx = (self.winIdx % #WINDOWS) + 1
    self:refreshControls()
    self:poll(true)
end

function W:onReset()
    P.request(self.tab, self.sort, WINDOWS[self.winIdx], true)
    self.lastPoll = P.now()
end

function W:poll(force)
    local now = P.now()
    if force or now - self.lastPoll >= P.POLL_MS then
        self.lastPoll = now
        P.request(self.tab, self.sort, WINDOWS[self.winIdx], false)
    end
end

function W:update()
    if RZUI.Window.update then
        RZUI.Window.update(self)
    end
    if self:getIsVisible() and not self.isCollapsed then
        self:poll(false)
    end
end

-- ------------------------------------------------------------------------------------------------
-- Dados

function W:onData(tab, data)
    if tab ~= self.tab then
        return
    end
    local win = tonumber(data.win) or WINDOWS[self.winIdx]
    local items = {}
    for _, r in ipairs(P.seq(data.rows)) do
        if tab == "lua" or tab == "lgs" then
            local perSec = (tonumber(r.v) or 0) / win
            table.insert(items, {
                c1 = tostring(r.mod or "?"),
                c2 = tostring(r.where or "?"),
                headTrunc = true,
                n = { fmtMs(r.v), fmtMs(perSec), fmtNum(r.n), fmtMs(r.m), fmtMs(r.t) },
                state = { nil, msPerSecState(perSec), nil, nil, nil },
            })
        elseif tab == "cmd" or tab == "moddata" then
            local dir = r.dir == "rx" and getText("UI_RZPS_Dir_Rx") or getText("UI_RZPS_Dir_Tx")
            local name = tostring(r.name or "?")
            if tab == "cmd" and r.sub and r.sub ~= "" then
                name = name .. " / " .. tostring(r.sub)
            end
            table.insert(items, {
                c1 = dir,
                c2 = name,
                n = { fmtBytes(r.v), fmtBytes((tonumber(r.v) or 0) / win), fmtNum(r.n), fmtBytes(r.m), fmtBytes(r.t) },
            })
        end
    end
    self.items = items
    self.data = data
    self.list:setEmptyText(getText("UI_RZPS_Empty"))
    self.list:setItems(items, true)
end

-- ------------------------------------------------------------------------------------------------
-- Desenho

function W:headerLabels()
    if self.tab == "cmd" then
        return getText("UI_RZPS_Col_Dir"), getText("UI_RZPS_Col_Module"),
            { getText("UI_RZPS_Col_Bytes"), "/s", getText("UI_RZPS_Col_Packets"), getText("UI_RZPS_Col_Max"), getText("UI_RZPS_Col_Total") }
    elseif self.tab == "moddata" then
        return getText("UI_RZPS_Col_Dir"), getText("UI_RZPS_Col_Tag"),
            { getText("UI_RZPS_Col_Bytes"), "/s", getText("UI_RZPS_Col_Packets"), getText("UI_RZPS_Col_Max"), getText("UI_RZPS_Col_Total") }
    end
    return getText("UI_RZPS_Col_Mod"), getText("UI_RZPS_Col_Where"),
        { getText("UI_RZPS_Col_Ms"), getText("UI_RZPS_Col_MsPerSec"), getText("UI_RZPS_Col_Calls"), getText("UI_RZPS_Col_Max"), getText("UI_RZPS_Col_Total") }
end

function W:summaryText(d)
    local win = tonumber(d.win) or 1
    if self.tab == "lua" then
        return getText("UI_RZPS_Sum_Lua", fmtMs((tonumber(d.winMs) or 0) / win), fmtNum((tonumber(d.winN) or 0) / win), fmtNum(d.keys))
    elseif self.tab == "lgs" then
        return getText("UI_RZPS_Sum_Lgs", fmtMs((tonumber(d.evMs) or 0) / win), fmtNum((tonumber(d.evN) or 0) / win),
            fmtMs(d.evMax), fmtMs((tonumber(d.moMs) or 0) / win))
    elseif self.tab == "cmd" or self.tab == "moddata" then
        return getText("UI_RZPS_Sum_Bytes", fmtBytes((tonumber(d.winB) or 0) / win), fmtNum((tonumber(d.winN) or 0) / win), fmtNum(d.keys))
    end
    return ""
end

--- Meta de TPS do servidor (10 no vanilla; o Storm.ServerFps muda).
local function tpsTarget(d)
    local t = d and tonumber(d.tpsTarget) or 0
    return t > 0 and t or 10
end

--- Estado do TPS relativo a meta: abaixo de 90% atencao, abaixo de 70% ruim.
local function tpsState(v, target)
    if v < target * 0.7 then return "bad" end
    if v < target * 0.9 then return "warn" end
    return "good"
end

function W:graphLabel()
    if self.tab == "lua" then
        return getText("UI_RZPS_Graph_Lua")
    elseif self.tab == "lgs" then
        return getText("UI_RZPS_Graph_Lgs")
    elseif self.tab == "world" then
        local d = self.data or P.data[self.tab]
        return getText("UI_RZPS_Graph_Tps", fmtNum(tpsTarget(d)))
    end
    return getText("UI_RZPS_Graph_Bytes")
end

--- 60 barras; ultima em destaque. Na aba Servidor a escala parte da meta de TPS e a cor e o estado.
function W:drawGraph(x, y, w, h, hist, target)
    D.fill(self, x, y, w, h, "card", "content")
    local values = P.seq(hist)
    local n = #values
    if n == 0 then
        return
    end
    local maxV = 0
    for i = 1, n do
        maxV = math.max(maxV, tonumber(values[i]) or 0)
    end
    local isTps = self.tab == "world"
    if isTps then
        maxV = math.max(maxV, target or 10)
    end
    if maxV <= 0 then
        return
    end
    local gap = 1
    local bw = math.max(1, math.floor((w - 4 - gap * (n - 1)) / n))
    local bx = x + w - 2 - (bw + gap) * n + gap
    for i = 1, n do
        local v = tonumber(values[i]) or 0
        local bh = math.floor((h - 4) * v / maxV + 0.5)
        local color = i == n and "text" or "label"
        if isTps and i < n then
            local st = tpsState(v, target or 10)
            color = st == "good" and "label" or st
        end
        if bh > 0 then
            D.rect(self, bx, y + h - 2 - bh, bw, bh, color, i == n and 1 or 0.6)
        end
        bx = bx + bw + gap
    end
end

--- Texto do topo da escala do grafico ("max 42.0 ms"), alinhado a direita do rotulo.
function W:graphMax(hist)
    local values = P.seq(hist)
    if #values == 0 then
        return nil
    end
    local maxV = 0
    for i = 1, #values do
        maxV = math.max(maxV, tonumber(values[i]) or 0)
    end
    local s
    if self.tab == "world" then
        local d = self.data or P.data[self.tab]
        s = fmtNum(math.max(maxV, tpsTarget(d)))
    elseif self.tab == "cmd" or self.tab == "moddata" then
        s = fmtBytes(maxV)
    else
        s = fmtMs(maxV) .. " ms"
    end
    return getText("UI_RZPS_GraphMax", s)
end

--- Status curto na barra; a explicacao longa (sem servidor / erro) vai na linha de resumo.
function W:statusInfo()
    local state = P.linkState()
    if state == "noserver" then
        return getText("UI_RZPS_NoServerShort"), "bad", "warning", getText("UI_RZPS_NoServer")
    elseif state == "waiting" then
        return getText("UI_RZPS_Waiting"), "warn", "hourglass", nil
    end
    local d = self.data or P.data[self.tab]
    if d and d.error then
        return getText("UI_RZPS_ErrorShort"), "bad", "warning", getText("UI_RZPS_Error", tostring(d.error))
    end
    local since = d and tonumber(d.since) or 0
    return getText("UI_RZPS_Live", fmtDur(since / 1000)), "good", "check", nil
end

function W:drawStatus(x, y, w)
    local text, color, icon = self:statusInfo()
    local iconSize = 16
    RZUI.Icons.draw(self, icon, x, y + math.floor((T.fontH.meta - iconSize) / 2), iconSize, color)
    D.text(self, D.truncate(text, w - iconSize - T.space.xs, "meta"), x + iconSize + T.space.xs, y, color, "meta")
end

local STATE_TEXT = { good = "UI_RZPS_State_Good", warn = "UI_RZPS_State_Warn", bad = "UI_RZPS_State_Bad" }

--- Desenha os cartoes da aba Servidor; devolve o y logo abaixo deles.
function W:drawWorld(x, y, w, d)
    local tps = tonumber(d.tps) or 0
    local tickAvg = tonumber(d.tickAvg) or 0
    local tickMax = tonumber(d.tickMax) or 0
    local target = tpsTarget(d)
    local function stateTps(v)
        local st = tpsState(v, target)
        return st, STATE_TEXT[st]
    end
    -- tick = tempo entre dois passos do servidor (1000 / meta ms). Mesmos cortes do TPS (90% e 70%).
    local function stateTickAvg(v)
        local budget = 1000 / target
        if v > budget / 0.7 then return "bad", "UI_RZPS_State_Bad" end
        if v > budget / 0.9 then return "warn", "UI_RZPS_State_Warn" end
        return "good", "UI_RZPS_State_Good"
    end
    -- o pior tick da janela: um engasgo de meio segundo ja e sentido pelos jogadores
    local function stateTickMax(v)
        if v >= 500 then return "bad", "UI_RZPS_State_Bad" end
        if v >= 250 then return "warn", "UI_RZPS_State_Warn" end
        return "good", "UI_RZPS_State_Good"
    end
    local function fmtMem(mb)
        return string.format("%.1f", (tonumber(mb) or 0) / 1024)
    end
    local tiles = {
        { "UI_RZPS_W_Tps", string.format("%.1f", tps), stateTps(tps) },
        { "UI_RZPS_W_TickAvg", fmtMs(tickAvg) .. " ms", stateTickAvg(tickAvg) },
        { "UI_RZPS_W_TickMax", fmtMs(tickMax) .. " ms", stateTickMax(tickMax) },
        { "UI_RZPS_W_Players", fmtNum(d.players) },
        { "UI_RZPS_W_Zombies", fmtNum(d.zombies) },
        { "UI_RZPS_W_Cells", fmtNum(d.cells) },
        { "UI_RZPS_W_Mem", string.format("%s / %s GB", fmtMem(d.memUsed), fmtMem(d.memMax)) },
        { "UI_RZPS_W_Lua", fmtMs(d.luaMsPerSec) .. " ms/s" },
        { "UI_RZPS_W_Cmd", fmtBytes(d.cmdBytesPerSec) .. "/s" },
        { "UI_RZPS_W_Uptime", fmtDur(d.uptime) },
    }
    local perRow = 4
    local gap = T.space.sm
    local tw = math.floor((w - gap * (perRow - 1)) / perRow)
    local th = T.snap(T.fontH.meta + T.fontH.section + T.space.sm * 2 + T.space.xs)
    for i, t in ipairs(tiles) do
        local col = (i - 1) % perRow
        local row = math.floor((i - 1) / perRow)
        local tx = x + col * (tw + gap)
        local ty = y + row * (th + gap)
        D.panel(self, tx, ty, tw, th, "card", "card", "border")
        D.text(self, D.truncate(getText(t[1]), tw - T.space.sm * 2, "meta"), tx + T.space.sm, ty + T.space.sm, "dim", "meta")
        local vy = ty + T.space.sm + T.fontH.meta + T.space.xs
        D.text(self, t[2], tx + T.space.sm, vy, "text", "section")
        if t[3] then
            -- estado: cor + texto, nunca so a cor
            local label = getText(t[4])
            D.text(self, label, tx + tw - T.space.sm, vy + math.floor((T.fontH.section - T.fontH.meta) / 2), t[3], "meta", "right")
        end
    end
    local rows = math.ceil(#tiles / perRow)
    return y + rows * th + (rows - 1) * gap
end

function W:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed then
        return
    end
    local cx, cy, cw, ch = self:contentRect()
    local top = cy + T.btnH
    D.fill(self, cx, top, cw, cy + ch - top, "card", "card")

    local x = cx + T.pad
    local w = cw - T.pad * 2

    -- status a direita do botao da janela
    local statusX = self.winButton:getX() + self.winButton:getWidth() + T.space.md
    local statusW = self.resetButton:getX() - T.space.md - statusX
    self:drawStatus(statusX, self.toolbarBottom - T.btnH + math.floor((T.btnH - T.fontH.meta) / 2), statusW)

    local d = self.data or P.data[self.tab]
    local y = self.toolbarBottom + T.space.sm

    local _, color, _, longText = self:statusInfo()
    if longText then
        D.text(self, D.truncate(longText, w, "body"), x, y, color, "body")
    elseif self.tab ~= "world" then
        D.text(self, D.truncate(d and self:summaryText(d) or "", w, "body"), x, y, "text", "body")
    end
    y = y + T.fontH.body + T.space.sm

    D.text(self, self:graphLabel(), x, y, "dim", "meta")
    local gmax = self:graphMax(d and d.hist)
    if gmax then
        D.text(self, gmax, x + w, y, "dim", "meta", "right")
    end
    y = y + T.fontH.meta + T.space.xs
    self:drawGraph(x, y, w, GRAPH_H, d and d.hist, tpsTarget(d))
    y = y + GRAPH_H + T.space.sm

    if self.tab == "world" then
        local bottom = y
        if d then
            bottom = self:drawWorld(x, y, w, d)
        end
        -- a nota fica no rodape, mas so se nao cair em cima dos cartoes (fonte grande)
        local noteY = cy + ch - T.pad - T.fontH.meta
        if noteY >= bottom + T.space.sm then
            D.text(self, D.truncate(getText("UI_RZPS_Note"), w, "meta"), x, noteY, "dim", "meta")
        end
        return
    end

    -- cabecalho das colunas, alinhado com as linhas da lista
    local c1, c2, nums = self:headerLabels()
    local cols = columns(self.list:getX(), self.list:getWidth(), self.list.col1W)
    D.text(self, c1, cols.c1, y, "dim", "meta")
    D.text(self, c2, cols.c2, y, "dim", "meta")
    for i = 1, 5 do
        D.text(self, nums[i], cols.nums[i], y, "dim", "meta", "right")
    end
end

function W:render()
    RZUI.Window.render(self)
end

-- ------------------------------------------------------------------------------------------------

function W.toggle(forceOpen)
    local inst = W.instance
    if inst then
        local show = forceOpen or not inst:getIsVisible()
        inst:setVisible(show)
        if show then
            inst:bringToTop()
            inst:poll(true)
        end
        return inst
    end
    local core = getCore()
    inst = W:new(math.floor((core:getScreenWidth() - WIN_W) / 2), math.floor((core:getScreenHeight() - WIN_H) / 2))
    inst:initialise()
    inst:addToUIManager()
    inst:setVisible(true)
    W.instance = inst
    inst:poll(true)
    return inst
end
