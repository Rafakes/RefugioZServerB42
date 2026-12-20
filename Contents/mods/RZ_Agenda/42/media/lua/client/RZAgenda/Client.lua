--[[ RZAgenda/Client.lua -------------------------------------------------------------------------

    Lado do cliente da agenda: estado recebido do servidor, pedidos, avisos (toasts) e o icone na
    barra de icones do HUD (RZUI.HudDock, grupo "main", ordem 50). Sem a barra (opcao hud_dock
    desligada) aparece um botao solto de reserva, arrastavel, com a posicao salva.

    Eventos OFICIAIS do servidor: os do REFZ07_EVE (REFZ07_EVE.Events, que aquele mod ja recebe do
    servidor) entram na agenda como tipo "oficial", so leitura (sem Vou/Talvez nem ponto no mapa).
]]

require "RZAgenda/Shared"
require "RZUI/Draw"
require "RZUI/Icons"
require "RZUI/Toast"
require "RZUI/HudDock"
require "ISUI/ISButton"

local A = RZAgenda
local C = A.Commands
local T = RZUI.T
local D = RZUI.Draw
local I = RZUI.Icons

local Client = {
    events = {},        -- eventos dos jogadores (snapshot)
    me = {},
    synced = false,
    offset = 0,         -- relogio do servidor - relogio do PC
    revision = 0,       -- muda a cada snapshot (a janela refaz as listas)
}
A.Client = Client

function A.tr(key, ...)
    return getText("UI_RZAgenda_" .. key, ...)
end
local tr = A.tr

function Client.now()
    return os.time() + (Client.offset or 0)
end

-- Rede ----------------------------------------------------------------------------------------

function Client.send(command, args)
    local player = getPlayer()
    if not player then return end
    if isClient() then
        sendClientCommand(player, A.MOD, command, args or {})
    else
        triggerEvent("OnClientCommand", A.MOD, command, player, args or {})
    end
end

function Client.requestSync()
    Client.send(C.Sync, {})
end

-- Eventos oficiais do REFZ07_EVE ----------------------------------------------------------------

local officialCache = { source = nil, list = {} }

local function endOfDay(epoch)
    local ok, t = pcall(os.date, "*t", epoch)
    if not ok or not t then return epoch + 3600 end
    local okEnd, e = pcall(os.time, { year = t.year, month = t.month, day = t.day, hour = 23, min = 59, sec = 0 })
    return okEnd and e or epoch + 3600
end

function Client.officialEvents()
    local M = REFZ07_EVE
    local src = M and M.Events or nil
    if src == officialCache.source then return officialCache.list end
    local list = {}
    if type(src) == "table" and M.parseIso8601 then
        for _, ev in ipairs(src) do
            local start = M.parseIso8601(ev.startsAt)
            if start then
                local finish = M.parseIso8601(ev.endsAt)
                list[#list + 1] = {
                    id = "srv:" .. tostring(ev.id or #list + 1),
                    title = tostring(ev.title or ""),
                    place = tostring(ev.location or ""),
                    desc = tostring(ev.description or ""),
                    type = A.OFFICIAL_TYPE.id,
                    start = start,
                    finish = (finish and finish >= start) and finish or endOfDay(start),
                    official = true,
                    server = true,       -- so leitura
                    notice = ev.kind == "aviso",
                    going = {}, maybe = {},
                }
            end
        end
    end
    officialCache.source, officialCache.list = src, list
    return list
end

--- Todos os eventos (jogadores + oficiais), ordenados pelo inicio.
function Client.allEvents()
    local out = {}
    for _, e in ipairs(Client.events) do out[#out + 1] = e end
    for _, e in ipairs(Client.officialEvents()) do out[#out + 1] = e end
    table.sort(out, function(a, b)
        if a.start ~= b.start then return (a.start or 0) < (b.start or 0) end
        return tostring(a.id) < tostring(b.id)
    end)
    return out
end

function Client.find(id)
    for _, e in ipairs(Client.allEvents()) do
        if e.id == id then return e end
    end
    return nil
end

local function contains(list, name)
    if not list or not name then return false end
    for _, v in ipairs(list) do if v == name then return true end end
    return false
end

--- "going" | "maybe" | nil para o jogador local.
function Client.myRsvp(e)
    local me = Client.me.username
    if contains(e.going, me) then return "going" end
    if contains(e.maybe, me) then return "maybe" end
    return nil
end

function Client.isMine(e)
    return e.owner ~= nil and e.owner == Client.me.username
end

--- Eventos de hoje que ainda nao terminaram (selo da barra).
function Client.todayCount()
    local t = Client.now()
    local key = A.dayKey(t)
    local n = 0
    for _, e in ipairs(Client.allEvents()) do
        if A.dayKey(e.start) == key and A.status(e, t) ~= "ended" then n = n + 1 end
    end
    return n
end

--- Um evento em que eu vou comeca em ate 30 min (ou ja comecou)?
function Client.attention()
    local t = Client.now()
    for _, e in ipairs(Client.events) do
        if Client.myRsvp(e) then
            local st = A.status(e, t)
            if st == "live" or (st == "soon" and e.start - t <= 30 * 60) then return true end
        end
    end
    return false
end

-- Avisos --------------------------------------------------------------------------------------

local function toast(text, kind, seconds)
    if RZUI.Toast and RZUI.Toast.show then
        RZUI.Toast.show(text, kind, seconds)
    else
        print("[RZ_Agenda] " .. tostring(text))
    end
end

local function refreshUI()
    Client.revision = Client.revision + 1
    if RZAgenda_Window and RZAgenda_Window.instance then
        pcall(function() RZAgenda_Window.instance:onData() end)
    end
end
Client.refreshUI = refreshUI

local handlers = {}

handlers[C.Snapshot] = function(args)
    local first = not Client.synced
    Client.events = type(args.events) == "table" and args.events or {}
    Client.me = type(args.me) == "table" and args.me or {}
    if tonumber(args.now) then Client.offset = tonumber(args.now) - os.time() end
    Client.synced = true
    refreshUI()
    if first then
        local n = Client.todayCount()
        if n > 0 then toast(tr("Toast_Today", tostring(n)), "info", 8) end
    end
end

handlers[C.Result] = function(args)
    local key = tostring(args.key or "")
    local a = type(args.args) == "table" and args.args or {}
    local text
    if a[2] ~= nil then text = tr(key, tostring(a[1]), tostring(a[2]))
    elseif a[1] ~= nil then text = tr(key, tostring(a[1]))
    else text = tr(key) end
    local kind = args.ok and "good" or (key:sub(1, 5) == "Info_" and "warn" or "bad")
    toast(text, kind)
    if RZAgenda_Window and RZAgenda_Window.instance then
        pcall(function() RZAgenda_Window.instance:onResult(args.ok == true, key) end)
    end
end

handlers[C.Remind] = function(args)
    toast(tr("Toast_Remind", tostring(args.title or ""), A.formatDuration(args.left)), "warn", 10)
    if getSoundManager then pcall(function() getSoundManager():playUISound("UIActivateButton") end) end
end

handlers[C.Started] = function(args)
    local key = args.mine and "Toast_StartedMine" or "Toast_Started"
    toast(tr(key, tostring(args.title or "")), args.mine and "good" or "info", 10)
end

local function onServerCommand(module, command, args)
    if module ~= A.MOD then return end
    local h = handlers[command]
    if h then
        local ok, err = pcall(h, type(args) == "table" and args or {})
        if not ok then print("[RZ_Agenda] erro em " .. tostring(command) .. ": " .. tostring(err)) end
    end
end

-- Botao solto (reserva sem a barra do HUD) ------------------------------------------------------

local BTN = 36

RZAgenda_HUDButton = ISButton:derive("RZAgenda_HUDButton")

local function savedPos()
    local p = getPlayer()
    local md = p and p:getModData() or nil
    local s = md and md.RZAgenda_Button or nil
    if s and tonumber(s.x) and tonumber(s.y) then return tonumber(s.x), tonumber(s.y) end
    local core = getCore()
    return core:getScreenWidth() - BTN - 260, 12
end

local function savePos(x, y)
    local p = getPlayer()
    if p then p:getModData().RZAgenda_Button = { x = x, y = y } end
end

function RZAgenda_HUDButton:new(x, y)
    local o = ISButton.new(self, x, y, BTN, BTN, "", nil, nil)
    o.tooltip = tr("Dock_Tooltip")
    return o
end

function RZAgenda_HUDButton:render()
    local hovered = self.mouseOver or self._dragging
    D.fill(self, 0, 0, BTN, BTN, "btn", self.pressed and "btnDown" or (hovered and "btnHover" or "btn"))
    D.outline(self, 0, 0, BTN, BTN, "btn", hovered and "accentHot" or "border")
    I.draw(self, "calendar", 6, 6, BTN - 12, "text")
    local n = Client.todayCount()
    if n > 0 then
        local s = n > 9 and "9+" or tostring(n)
        local w = math.max(14, D.textW(s, "meta") + 6)
        D.fill(self, BTN - w, 0, w, 14, "chip", "accent")
        D.text(self, s, BTN - w / 2, math.floor((14 - T.fontH.meta) / 2), "text", "meta", "center")
    end
    self:updateTooltip()
end

function RZAgenda_HUDButton:onMouseDown()
    self.pressed, self._dragging, self._moved = true, true, false
end

function RZAgenda_HUDButton:onMouseMove(dx, dy)
    self.mouseOver = self:isMouseOver()
    if not self._dragging then return end
    if math.abs(dx) + math.abs(dy) > 0 then self._moved = true end
    local core = getCore()
    self:setX(math.max(0, math.min(core:getScreenWidth() - BTN, self:getX() + dx)))
    self:setY(math.max(0, math.min(core:getScreenHeight() - BTN, self:getY() + dy)))
end

function RZAgenda_HUDButton:onMouseMoveOutside(dx, dy)
    self.mouseOver = false
    if self._dragging then self:onMouseMove(dx, dy) end
end

function RZAgenda_HUDButton:onMouseUp()
    local moved = self._moved
    self.pressed, self._dragging, self._moved = false, false, false
    if moved then savePos(self:getX(), self:getY()) else A.toggleWindow() end
end

function RZAgenda_HUDButton:onMouseUpOutside()
    if self._moved then savePos(self:getX(), self:getY()) end
    self.pressed, self._dragging, self._moved = false, false, false
end

-- Abrir a janela --------------------------------------------------------------------------------

function A.toggleWindow()
    if RZAgenda_Window then RZAgenda_Window.toggle() end
end

function A.openWindow(tab, eventId)
    if RZAgenda_Window then RZAgenda_Window.open(tab, eventId) end
end

-- Icone ---------------------------------------------------------------------------------------

local hudButton = nil

function Client.createButton()
    if RZUI.HudDock and RZUI.HudDock.enabled() then
        RZUI.HudDock.register({
            id = "rzagenda",
            order = 50,
            icon = "calendar",
            fallback = "AG",
            tooltip = function()
                local n = Client.todayCount()
                if n > 0 then return tr("Dock_Tooltip") .. "\n" .. tr("Dock_Today", tostring(n)) end
                return tr("Dock_Tooltip")
            end,
            badge = function() return Client.todayCount(), "accent" end,
            attention = function() return Client.attention() end,
            onClick = function() A.toggleWindow() end,
        })
        return
    end
    if hudButton and hudButton.javaObject then return end
    local x, y = savedPos()
    hudButton = RZAgenda_HUDButton:new(x, y)
    hudButton:initialise()
    hudButton:addToUIManager()
end

-- Ciclo de vida -------------------------------------------------------------------------------

local syncAt = nil

local function onCreatePlayer(playerIndex)
    if playerIndex ~= nil and playerIndex ~= 0 then return end
    Client.createButton()
    syncAt = os.time() + 2     -- deixa o servidor terminar de carregar o jogador
end

local function onTick()
    if syncAt and os.time() >= syncAt then
        syncAt = nil
        Client.requestSync()
    end
end

Events.OnServerCommand.Add(onServerCommand)
Events.OnCreatePlayer.Add(onCreatePlayer)
Events.OnTick.Add(onTick)
