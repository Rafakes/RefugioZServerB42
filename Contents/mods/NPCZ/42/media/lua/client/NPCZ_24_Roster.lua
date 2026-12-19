-- NPCZ, client: the roster -- every NPC this player may watch, anywhere on
-- the map -- and the HUD button that opens the NPCs panel (NPCZ_25_RosterUI).
--
-- The nearby sync (NPCZ_20_Client) only covers SyncRange; the roster is its
-- own request, answered by the server with whatever the player is allowed to
-- see (staff: all; otherwise who they hired and what owner mods allow, see
-- NPCZ.API.addViewer), plus how long each NPC's food and water last.
--
--   NPCZ.Roster.list()          rows, most urgent first
--   NPCZ.Roster.request(force)  ask now (the server answers at most every 2 s)
--   NPCZ.Roster.urgency(row)    0 fine, 1 running low, 2 hungry, 3 starving
--
-- Polling: every 5 s while the panel is open, every 60 s otherwise (only to
-- keep the button's alert badge honest). A player with nobody to watch asks
-- once at start and then waits for the server's rosterPing (a hire they may
-- watch), with a 10-minute ask as the safety net.

if isServer() and not isClient() then return end

require "ISUI/ISButton"

NPCZ = NPCZ or {}
NPCZ.Roster = NPCZ.Roster or {}

local Roster = NPCZ.Roster
local C = NPCZ.Client

local rows = {}
local staff = false
local receivedAt = nil       -- ms of the last answer, nil before the first
local requestedAt = -1e12
local version = 0            -- bumps on every answer; the panel redraws on change

local OPEN_POLL_MS = 5000
local IDLE_POLL_MS = 60000
-- Nobody to watch: the server says so when that changes (rosterPing, on a
-- hire this player may watch); this slow ask only catches what NPCZ cannot
-- see, like joining a faction that already holds an outpost.
local EMPTY_POLL_MS = 600000
local FIRST_ASK_MS = 4000    -- after game start, once the connection settles
local LOW_HOURS = 24         -- "running low": hungry in less than a game day

-- ----------------------------------------------------------------- data

-- The calibre an NPC shoots, as the player reads it: round name, box name
-- (nil when the weapon takes none, or the box is unknown).
function Roster.ammoNames(weaponType)
    local round, box = NPCZ.Items.ammoFor(weaponType)
    if round == nil then return nil, nil end
    local roundName = NPCZ.Items.scriptInfo(round)
    local boxName = box and NPCZ.Items.scriptInfo(box) or nil
    return roundName, boxName
end

-- The ammo warning for a row: level (0 fine, 1 low, 2 out), text. Nothing
-- with the ammo rule off (the server then sends no `rounds`).
function Roster.ammoWarning(row)
    if row == nil then return 0, nil end
    local roundName, boxName = Roster.ammoNames(row.weapon)
    if roundName == nil then return 0, nil end
    -- Ammo rule off: nothing is spent, but the calibre is still worth knowing.
    if row.rounds == nil then return 0, roundName .. " (infinita)" end
    local what = boxName and (roundName .. " ou " .. boxName) or roundName
    local rounds = tonumber(row.rounds) or 0
    if rounds <= 0 then return 2, "Sem municao: falta " .. what end
    if rounds < NPCZ.LOW_ROUNDS then return 1, "Pouca municao (" .. rounds .. "): falta " .. what end
    return 0, rounds .. " x " .. roundName
end

-- The wallet, with a wage on: level (0 fine, 1 less than a day left, 2
-- unpaid), text. Nothing without a wage.
function Roster.walletWarning(row)
    local wage = tonumber(row and row.wage) or 0
    if wage <= 0 then return 0, nil end
    local wallet = tonumber(row.wallet) or 0
    local days = wallet / wage
    local text = "$" .. wallet .. " - paga " .. string.format("%.1f", days) .. " dia(s) ($" .. wage .. "/dia)"
    if row.unpaid then return 2, "Sem pagamento ($" .. wage .. "/dia): entregue dinheiro vivo" end
    if days < 1 then return 1, text end
    return 0, text
end

-- The standing orders as short phrases, for the panels.
function Roster.ordersText(row)
    local order = type(row and row.order) == "table" and row.order or {}
    local out = {}
    out[#out + 1] = order.move == "hold" and "parado no posto" or "patrulhando"
    out[#out + 1] = order.fire == "never" and "nunca atira em pessoas" or "atira em quem atacar"
    if Roster.shootsZombies(row) then
        out[#out + 1] = "atira em zumbis"
    else
        out[#out + 1] = "ignora zumbis"
    end
    return table.concat(out, ", ")
end

-- Does this NPC shoot walkers, all rules and orders counted?
function Roster.shootsZombies(row)
    if row == nil then return false end
    local order = type(row.order) == "table" and row.order or {}
    return NPCZ.shootsWalkers({ defend = row.defend, zorder = order.zombies })
end

Roster.VETERAN_COL = { r = 0.95, g = 0.8, b = 0.3 }   -- rzui-lint: ok (dado; o painel usa o token gold)

-- Trust as a sentence: "42 - consome 21% menos".
function Roster.trustText(row)
    local trust = math.floor(tonumber(row and row.trust) or 0)
    local saving = math.floor(tonumber(row and row.trustSaving) or 0)
    if saving <= 0 then return tostring(trust) end
    return trust .. " - consome " .. saving .. "% menos"
end

function Roster.urgency(row)
    if row == nil then return 0 end
    if row.state == NPCZ.STATE.STARVING then return 3 end
    if row.unpaid then return 3 end
    if row.state == NPCZ.STATE.HUNGRY then return 2 end
    local ammo = Roster.ammoWarning(row)
    if ammo >= 2 then return 2 end
    if ammo == 1 then return 1 end
    if Roster.walletWarning(row) == 1 then return 1 end
    local forecast = row.forecast
    if forecast and forecast.hungryInHours and forecast.hungryInHours < LOW_HOURS then return 1 end
    if (tonumber(row.hp) or 100) < 50 then return 1 end
    return 0
end

function Roster.stateText(row)
    if row == nil then return "" end
    if row.state == NPCZ.STATE.STARVING then
        local leaves = row.forecast and row.forecast.leavesInHours
        if leaves then return "Faminto: vai embora em " .. Roster.hoursText(leaves) end
        return "Faminto"
    end
    if row.unpaid then
        local leaves = row.forecast and row.forecast.leavesInHours
        if leaves then return "Sem pagamento: vai embora em " .. Roster.hoursText(leaves) end
        return "Sem pagamento"
    end
    if row.state == NPCZ.STATE.HUNGRY then return "Com fome" end
    return "Trabalhando"
end

-- Game hours as "~5h", "~2d 3h"; nil is "sem limite" (a need rate of 0).
function Roster.hoursText(hours)
    if hours == nil then return "sem limite" end
    hours = math.max(0, math.floor(hours + 0.5))
    if hours < 1 then return "menos de 1h" end
    if hours < 48 then return "~" .. hours .. "h" end
    local days = math.floor(hours / 24)
    local rest = hours - days * 24
    if rest == 0 then return "~" .. days .. "d" end
    return "~" .. days .. "d " .. rest .. "h"
end

local function sortRows(list)
    table.sort(list, function(a, b)
        local ua, ub = Roster.urgency(a), Roster.urgency(b)
        if ua ~= ub then return ua > ub end
        local ha = a.forecast and a.forecast.hungryInHours or 1e9
        local hb = b.forecast and b.forecast.hungryInHours or 1e9
        if ha ~= hb then return ha < hb end
        return tostring(a.name or "") < tostring(b.name or "")
    end)
end

function Roster.list() return rows end
function Roster.isStaff() return staff end
function Roster.version() return version end
function Roster.receivedAt() return receivedAt end

function Roster.get(id)
    if id == nil then return nil end
    local key = tostring(id)
    for index = 1, #rows do
        if tostring(rows[index].id) == key then return rows[index] end
    end
    return nil
end

-- The worst urgency on the list, and how many NPCs there are.
function Roster.worst()
    local worst = 0
    for index = 1, #rows do
        local u = Roster.urgency(rows[index])
        if u > worst then worst = u end
    end
    return worst, #rows
end

function Roster.request(force)
    local now = NPCZ.msNow()
    if not force and now - requestedAt < 1500 and now >= requestedAt then return end
    requestedAt = now
    C.send("roster", {})
end

C.on("roster", function(args)
    local fresh = {}
    for _, row in ipairs(args.npcs or {}) do
        if type(row) == "table" and row.id then fresh[#fresh + 1] = row end
    end
    sortRows(fresh)
    rows = fresh
    staff = args.staff == true
    receivedAt = NPCZ.msNow()
    version = version + 1
end)

-- Somebody this player may watch was just hired: ask now instead of
-- waiting out the slow poll.
C.on("rosterPing", function()
    Roster.request(false)
end)

-- --------------------------------------------------------------- polling

local startedAt = nil

local function panelOpen()
    return NPCZ.RosterUI ~= nil and NPCZ.RosterUI.isOpen ~= nil and NPCZ.RosterUI.isOpen()
end

local function poll()
    if not NPCZ.enabled() or startedAt == nil then return end
    local now = NPCZ.msNow()
    if now - startedAt < FIRST_ASK_MS then return end
    local gap = IDLE_POLL_MS
    if panelOpen() then
        gap = OPEN_POLL_MS
    elseif receivedAt ~= nil and #rows == 0 and not staff then
        gap = EMPTY_POLL_MS
    end
    if now - requestedAt >= gap or now < requestedAt then Roster.request(true) end
    Roster.syncButton()
end

-- ------------------------------------------------------------ HUD button

-- Asks the game whether a mod is active WITHOUT requiring anything: a failed
-- require() is logged and flags the whole mod with "[ERRORS]" in the pause-menu
-- list even inside pcall (see RankingZ's README). nil = could not tell.
-- Shared with the other NPCZ client files (the panels load the same kit).
function NPCZ.isModActive(modId)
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

-- RZ_UIKit (the server's UI kit) is a SOFT dependency, client only: without it
-- there is no button and no panel (the ground menu keeps working).
NPCZ.UIKIT_ID = "RZ_UIKit"
if NPCZ.isModActive(NPCZ.UIKIT_ID) ~= false then
    pcall(require, "RZUI/Draw")
    pcall(require, "RZUI/HudDock")
end
Roster.kit = RZUI ~= nil and RZUI.Draw ~= nil and RZUI.T ~= nil

--- How many NPCs need attention (urgency > 0): the number in the HUD badge.
function Roster.attentionCount()
    local n = 0
    for _, row in ipairs(rows) do
        if Roster.urgency(row) > 0 then n = n + 1 end
    end
    return n
end

Events.OnGameStart.Add(function() startedAt = NPCZ.msNow() end)
Events.OnTick.Add(poll)

if not Roster.kit then
    print("[NPCZ] RZ_UIKit nao esta ativo: botao e paineis de NPC desativados (o menu do chao continua).")
    function Roster.syncButton() end
    return
end

local T = RZUI.T
local D = RZUI.Draw

-- 42 px = the same size as TheSurvivalTriade's mission icon (TsT_Client.lua ICON_SIZE)
-- and RankingZ's HUD button, so the three HUD icons line up. The default spot, the
-- reserved corner and the icon size all derive from this value.
local BUTTON_SIZE = 42
local ICON_PATH = "media/ui/NPCZ/NPCZ_RosterIcon.png"
local ICON_INSET = math.floor(BUTTON_SIZE * 0.12)
local iconTexture
-- The vanilla admin/debug toggles own the top-left corner and eat clicks
-- there; the button is kept out of it (same reasoning as RankingZ's).
local RESERVED = BUTTON_SIZE * 6

-- Urgency of the worst NPC -> state colour of the badge. The number inside is
-- the cue that does not depend on colour.
local BADGE = { [1] = "warn", [2] = "warn", [3] = "bad" }

local function keepOut(x, y)
    if x >= RESERVED or y >= RESERVED then return x, y end
    if RESERVED - x <= RESERVED - y then return RESERVED, y end
    return x, RESERVED
end

local function savedPosition()
    local player = getPlayer and getPlayer()
    if player == nil then return nil end
    local ok, saved = pcall(function() return player:getModData().NPCZ_hudPos end)
    if not ok or type(saved) ~= "table" then return nil end
    return tonumber(saved.x), tonumber(saved.y)
end

local function savePosition(x, y)
    local player = getPlayer and getPlayer()
    if player == nil then return end
    pcall(function() player:getModData().NPCZ_hudPos = { x = math.floor(x), y = math.floor(y) } end)
end

local function startPosition()
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local x, y = savedPosition()
    if x == nil or y == nil then
        -- Above the chat, one slot right of RankingZ's default spot, so the
        -- two icons never start on top of each other.
        if ISChat and ISChat.instance then
            local chat = ISChat.instance
            x = chat:getX() + (BUTTON_SIZE + 16) * 2
            y = chat:getY() - BUTTON_SIZE - 12
        else
            x, y = 15 + (BUTTON_SIZE + 16) * 2, sh - 400 - BUTTON_SIZE - 12
        end
    end
    x = math.max(0, math.min(sw - BUTTON_SIZE, x))
    y = math.max(0, math.min(sh - BUTTON_SIZE, y))
    return keepOut(x, y)
end

NPCZ_RosterButton = ISButton:derive("NPCZ_RosterButton")

function NPCZ_RosterButton:new(x, y)
    local o = ISButton.new(self, x, y, BUTTON_SIZE, BUTTON_SIZE, "", nil, nil)
    o:setDisplayBackground(false)          -- the body is drawn in render()
    o.dragging = false
    o.moved = false
    o.tooltip = "NPCs - clique para abrir, arraste para mover"
    return o
end

function NPCZ_RosterButton:prerender()
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local x = math.max(0, math.min(sw - BUTTON_SIZE, self:getX()))
    local y = math.max(0, math.min(sh - BUTTON_SIZE, self:getY()))
    x, y = keepOut(x, y)
    self:setX(x)
    self:setY(y)
end

function NPCZ_RosterButton:render()
    local hovered = self.mouseOver or self.dragging
    local fill = self.pressed and "btnDown" or (hovered and "btnHover" or "btn")
    D.fill(self, 0, 0, BUTTON_SIZE, BUTTON_SIZE, "btn", fill)
    -- The red is a DETAIL: only the outline lights up on hover.
    D.outline(self, 0, 0, BUTTON_SIZE, BUTTON_SIZE, "btn", hovered and "accentHot" or "border")

    if not iconTexture then iconTexture = getTexture(ICON_PATH) or false end
    if iconTexture then
        local size = BUTTON_SIZE - 2 * ICON_INSET
        self:drawTextureScaled(iconTexture, ICON_INSET, ICON_INSET, size, size, 1, 1, 1, 1)
    else
        D.text(self, "NPC", BUTTON_SIZE / 2, math.floor((BUTTON_SIZE - T.fontH.body) / 2),
            hovered and "accentHot" or "accent", "body", "center")
    end

    -- The alert badge, top right: the number of NPCs that need attention, in the
    -- colour of the worst one.
    local colorName = BADGE[Roster.worst()]
    if colorName then
        local count = Roster.attentionCount()
        local text = count > 9 and "9+" or tostring(count)
        local bw = math.max(16, D.textW(text, "meta") + 8)
        local bh = 16
        local bx, by = BUTTON_SIZE - bw + 4, -4
        D.fill(self, bx, by, bw, bh, "chip", colorName)
        D.outline(self, bx, by, bw, bh, "chip", "window")
        D.text(self, text, bx + math.floor(bw / 2), by + math.floor((bh - T.fontH.meta) / 2), "window", "meta", "center")
    end

    -- This render replaces ISButton:render wholesale, which is where the vanilla
    -- tooltip pump lives, so drive it by hand.
    self:updateTooltip()
end

function NPCZ_RosterButton:onMouseDown(x, y)
    self:bringToTop()
    self.pressed = true
    self.dragging = true
    self.moved = false
end

function NPCZ_RosterButton:onMouseMove(dx, dy)
    self.mouseOver = self:isMouseOver()
    if not self.dragging then return end
    if math.abs(dx) + math.abs(dy) > 0 then self.moved = true end
    self:setX(self:getX() + dx)
    self:setY(self:getY() + dy)
end

function NPCZ_RosterButton:onMouseMoveOutside(dx, dy)
    self.mouseOver = false
    if self.dragging then self:onMouseMove(dx, dy) end
end

function NPCZ_RosterButton:onMouseUp(x, y)
    local moved = self.moved
    self.pressed, self.dragging, self.moved = false, false, false
    if moved then
        savePosition(self:getX(), self:getY())
    elseif NPCZ.RosterUI then
        NPCZ.RosterUI.toggle()
    end
end

function NPCZ_RosterButton:onMouseUpOutside(x, y)
    local moved = self.moved
    self.pressed, self.dragging, self.moved = false, false, false
    if moved then savePosition(self:getX(), self:getY()) end
end

local button = nil
local docked = false

local function buttonWanted()
    return NPCZ.enabled() and (#rows > 0 or staff) and true or false
end

-- With the kit's HUD bar (RZUI.HudDock) the NPCs button joins the shared bar: it is
-- registered once and its `visible` callback does what syncButton does below (shown
-- only while there is somebody to watch, or for staff).
local function dockAvailable()
    return RZUI.HudDock ~= nil and RZUI.HudDock.enabled()
end

local function registerInDock()
    RZUI.HudDock.register({
        id = "npcz_roster",
        order = 30,
        texture = ICON_PATH,
        inset = 0.12,
        fallback = "NPC",
        tooltip = "NPCs",
        visible = buttonWanted,
        badge = function()
            local colorName = BADGE[Roster.worst()]
            if not colorName then return 0 end
            return Roster.attentionCount(), colorName
        end,
        onClick = function()
            if NPCZ.RosterUI then NPCZ.RosterUI.toggle() end
        end,
    })
    docked = true
end

-- Shown while there is somebody to watch (or the player is staff); hidden
-- otherwise, so a player with no NPCs never sees it.
function Roster.syncButton()
    if docked then return end
    if dockAvailable() then
        registerInDock()
        return
    end
    local wanted = buttonWanted()
    if wanted and button == nil then
        local x, y = startPosition()
        button = NPCZ_RosterButton:new(x, y)
        button:initialise()
        button:addToUIManager()
    elseif not wanted and button ~= nil then
        button:removeFromUIManager()
        button = nil
    end
end
