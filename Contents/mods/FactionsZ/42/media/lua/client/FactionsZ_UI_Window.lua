-- ============================================================
-- FactionsZ_UI_Window.lua - Factions window (ranking cards, faction, manage, mail)
-- Mod: Factions Z | Build 42
--
-- Tabs:
--   Ranking   top 3 podium + every faction as a card (score and 4 component bars)
--   Faction   details of the selected faction (yours by default): description,
--             what each component is worth, members, recent history
--             + badges row (hover for the caption) and, for the owner, Promote/Demote officers
--   Board     "Procuro faccao": ads of players without a faction (post / remove / invite)
--   Manage    (owner and officers) description, recruiting flag, invite a player by name;
--             the owner also picks crest and colour (officers only get the recruitment half)
--   Mail      recruitment inbox: join requests (owner/officers) and invitations (everyone)
--
-- Network behaviour (same contract as RankingZ): data is requested when the
-- window opens, when a tab needing fresh data is entered and on refresh. The
-- window never polls.
--
-- Look: the Refugio Z kit (RZ_UIKit). Neutral surfaces, red only as a detail,
-- green/yellow only as state with text. Every colour, font and spacing comes
-- from RZUI.T. Soft dependency on the kit (CLIENT only) - see README.
-- ============================================================

require "ISUI/ISCollapsableWindow"
require "ISUI/ISTextEntryBox"
require "ISUI/ISTextBox"

FactionsZ = FactionsZ or {}

if FactionsZ.isModActive(FactionsZ.UIKIT_ID or "RZ_UIKit") ~= false then
    pcall(require, "RZUI/Window")
    pcall(require, "RZUI/TabBar")
    pcall(require, "RZUI/Button")
    pcall(require, "RZUI/List")
    pcall(require, "RZUI/Icons")
    pcall(require, "RZUI/Toast")
end

if not (RZUI and RZUI.Window and RZUI.TabBar and RZUI.Button and RZUI.List and RZUI.Icons) then
    print("[FactionsZ] RZ_UIKit nao esta ativo: janela de faccoes desativada (o servidor continua normal).")
    return
end

local T = RZUI.T
local D = RZUI.Draw
local txt = FactionsZ.txt

-- ------------------------------------------------------------
-- Layout constants
-- ------------------------------------------------------------
local PAD = T.pad
local CARD_PAD = T.pad
local BTN_H = T.btnH
local WIN_W = 680
local WIN_H = 650
local MIN_CARD_H = 440
local FOOT_BTN_W = 140      -- minimum; buildFooter widens it to the widest label
local FOOT_GAP = 6
local HELP_W = 24
local GAP = T.space.sm

local COMP_LABEL = {
    alive    = { "UI_FactionsZ_Comp_alive", "Vivos" },
    outpost  = { "UI_FactionsZ_Comp_outpost", "Outposts" },
    missions = { "UI_FactionsZ_Comp_missions", "Missoes" },
    kills    = { "UI_FactionsZ_Comp_kills", "Zumbis" },
}

local MEDAL = { [1] = "gold", [2] = "silver", [3] = "bronze" }

local CARD_H = T.snap(GAP + T.fontH.body + 4 + T.fontH.meta + 6 + T.fontH.meta + 2 + 6 + GAP + 6)
local PODIUM_RAISE = 10
local PODIUM_H = T.snap(GAP + T.fontH.body + 4 + T.fontH.section + 4 + T.fontH.body + 4 + T.fontH.meta + GAP) + PODIUM_RAISE
local MAIL_ROW_H = T.snap(GAP + T.fontH.body + 4 + T.fontH.meta + GAP)

local function nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

local function nowS()
    return getTimestamp and getTimestamp() or os.time()
end

local function compLabel(id)
    local l = COMP_LABEL[id]
    return l and txt(l[1], l[2]) or tostring(id)
end

-- ------------------------------------------------------------
-- Text helpers
-- ------------------------------------------------------------

-- Greedy word wrap to at most `maxLines`; the last line ends in "..." if cut.
local function wrap(text, maxW, font, maxLines)
    local lines, line, cut = {}, "", false
    for word in tostring(text or ""):gmatch("%S+") do
        local try = (line == "") and word or (line .. " " .. word)
        if line == "" or D.textW(try, font) <= maxW then
            line = try
        else
            lines[#lines + 1] = line
            line = word
            if #lines >= maxLines then cut = true; line = ""; break end
        end
    end
    if line ~= "" then
        if #lines < maxLines then lines[#lines + 1] = line else cut = true end
    end
    for i, l in ipairs(lines) do lines[i] = D.truncate(l, maxW, font) end
    if cut and #lines > 0 then
        lines[#lines] = D.truncate(lines[#lines] .. "...", maxW, font)
    end
    return lines
end

local function ageText(ts)
    local age = math.max(0, nowS() - (tonumber(ts) or 0))
    if age < 60 then return txt("UI_FactionsZ_Age_now", "agora") end
    if age < 3600 then return txt("UI_FactionsZ_Age_min", "ha %1 min", math.floor(age / 60)) end
    if age < 86400 then return txt("UI_FactionsZ_Age_h", "ha %1 h", math.floor(age / 3600)) end
    return txt("UI_FactionsZ_Age_d", "ha %1 d", math.floor(age / 86400))
end

-- League emblems (media/ui/FactionsZ/tier_<id>_<16|24|48>.png, see gen_tier_icons.py).
-- A missing texture just draws nothing; the tier name is always written next to it.
local TIER_TEX = {}

local function tierId(index)
    local t = FactionsZ.League.tiers[tonumber(index) or 1]
    return t and t.id or FactionsZ.League.tiers[1].id
end

local function tierNameById(id)
    return FactionsZ.tierName(id)
end

local function tierName(index)
    return tierNameById(tierId(index))
end

-- Faction crests (media/ui/FactionsZ/crest_<n>_<16|24|48>.png): white silhouettes tinted
-- with the colour the owner picked (see gen_crest_icons.py).
local CREST_TEX = {}

-- 24 px next to bigger fonts, 16 px otherwise.
local function crestSize()
    return T.fontH.body > 16 and 24 or 16
end

local function styleOf(style, key)
    local s = FactionsZ.cleanStyle(style, key)
    return s, FactionsZ.styleColor(s)
end

local function drawCrest(ui, style, key, x, y, size, e)
    local s, color = styleOf(style, key)
    local px = size <= 16 and 16 or (size <= 24 and 24 or 48)
    local id = (e or s.e) .. "_" .. px
    local tex = CREST_TEX[id]
    if tex == nil then
        tex = getTexture("media/ui/FactionsZ/crest_" .. id .. ".png") or false
        CREST_TEX[id] = tex
    end
    if not tex then return false end
    ui:drawTextureScaled(tex, x, y, size, size, 1, color.r, color.g, color.b)
    return true
end

-- Text in the faction colour (the kit's draw helpers only know token names).
local function drawStyledText(ui, text, x, y, style, key, fontName)
    local _, color = styleOf(style, key)
    ui:drawText(text, x, y, color.r, color.g, color.b, 1, T.font[fontName or "meta"] or T.font.meta)
end

local FOOT_ACTIONS = {
    refresh     = { "UI_FactionsZ_Refresh", "Atualizar", "refresh", "neutral" },
    details     = { "UI_FactionsZ_Details", "Detalhes", "users", "neutral" },
    request     = { "UI_FactionsZ_Request", "Pedir entrada", "mail", "primary" },
    save        = { "UI_FactionsZ_Save", "Salvar", "check", "primary" },
    accept      = { "UI_FactionsZ_Accept", "Aceitar", "check", "primary" },
    decline     = { "UI_FactionsZ_Decline", "Recusar", "close", "danger" },
    delete      = { "UI_FactionsZ_Delete", "Apagar", "trash", "neutral" },
    seek        = { "UI_FactionsZ_Seek", "Anunciar", "pin", "primary" },
    unseek      = { "UI_FactionsZ_Unseek", "Retirar", "close", "neutral" },
    invite      = { "UI_FactionsZ_Invite", "Convidar", "mail", "primary" },
    officer_on  = { "UI_FactionsZ_OfficerOn", "Promover", "star", "primary" },
    officer_off = { "UI_FactionsZ_OfficerOff", "Rebaixar", "close", "neutral" },
    prizes      = { "UI_FactionsZ_Prizes", "Premios", "star", "primary" },
    deposit     = { "UI_FactionsZ_Deposit", "Depositar", "check", "primary" },
    buyslot     = { "UI_FactionsZ_BuySlot", "Comprar vaga", "home", "primary" },
    admin_save  = { "UI_FactionsZ_AdminSave", "Salvar", "check", "primary" },
    admin_reset = { "UI_FactionsZ_AdminReset", "Padrao", "refresh", "neutral" },
    admin_end   = { "UI_FactionsZ_AdminEnd", "Encerrar agora", "close", "danger" },
}

-- "5/8 membros" when the faction has a slot limit, "5 membros" otherwise.
local function membersLabel(c)
    local n = c.memberCount or 0
    if c.slots then return txt("UI_FactionsZ_MembersCap", "%1/%2 membros", n, c.slots) end
    return FactionsZ.membersText(n)
end

-- Time left as a short text, from a server-sent "seconds left" and the moment (ms)
-- the client received it.
local function leftText(seconds, recvMs)
    local s = (tonumber(seconds) or 0) - (recvMs and (nowMs() - recvMs) / 1000 or 0)
    s = math.max(0, s)
    if s >= 86400 then return math.ceil(s / 86400) .. "d" end
    if s >= 3600 then return math.ceil(s / 3600) .. "h" end
    return math.max(1, math.ceil(s / 60)) .. "min"
end

-- Footer button width: wide enough for the longest label (the kit button shows icon + text
-- and truncates; larger fonts made "Pedir entrada" lose its end).
local function footButtonWidth()
    local widest = 0
    for _, a in pairs(FOOT_ACTIONS) do
        widest = math.max(widest, D.textW(txt(a[1], a[2]), "body"))
    end
    local iconW = T.fontH.body > 16 and 24 or 16
    local need = widest + T.space.sm * 2 + iconW + T.space.xs + 6
    return math.max(FOOT_BTN_W, math.min(need, 196))
end

-- Size of the league emblem next to a body line plus a meta line (it used to be 16/24 px
-- and read as a speck): between 24 and 32 px, scaled from the 48 px art.
local function tierIconSize()
    return math.max(24, math.min(32, T.fontH.body + 4 + T.fontH.meta))
end

local function drawTier(ui, index, x, y, size)
    local px = size <= 16 and 16 or (size <= 24 and 24 or 48)
    local key = tierId(index) .. "_" .. px
    local tex = TIER_TEX[key]
    if tex == nil then
        tex = getTexture("media/ui/FactionsZ/tier_" .. key .. ".png") or false
        TIER_TEX[key] = tex
    end
    if not tex then return false end
    ui:drawTextureScaled(tex, x, y, size, size, 1, 1, 1, 1)
    return true
end

local function rulesText(weights)
    local parts = {}
    for _, w in ipairs(weights or {}) do
        parts[#parts + 1] = compLabel(w.id) .. " " .. math.floor((w.weight or 0) * 100 + 0.5) .. "%"
    end
    local tiers = {}
    for i, tier in ipairs(FactionsZ.League.tiers) do
        tiers[#tiers + 1] = tierName(i) .. " " .. tier.min
    end
    local ranking = txt("UI_FactionsZ_Rules",
        "Pontuacao de 0 a 1000. Cada item e medido contra a faccao lider do servidor: %1. Outposts = tempo ativo, nivel e NPCs. Vivos = horas dos personagens atuais dos membros. Missoes e zumbis contam so depois que o jogador entrou na faccao. Itens que ninguem pontuou ainda sao ignorados.",
        table.concat(parts, ", "))
    local league = txt("UI_FactionsZ_RulesLeague",
        "Liga: pontos de 0 a 1000 contra metas fixas, sem depender das outras faccoes. %1.",
        table.concat(tiers, " - "))
    return ranking .. " " .. league
end

-- ------------------------------------------------------------
-- Faction card (ranking list row)
-- ------------------------------------------------------------

local function drawFactionCard(ui, c, x, y, w, h, selected, hover, mine)
    if not c then return end
    local ix, iy, iw, ih = x + 3, y + 3, w - 6, h - 6
    if not (selected or hover) then
        D.fill(ui, ix, iy, iw, ih, "card", "card")
        D.outline(ui, ix, iy, iw, ih, "card", "border")
    end
    if mine then D.rect(ui, ix, iy + 4, T.accentBar, ih - 8, "accent") end

    local px = ix + GAP + (mine and T.accentBar or 0)
    local right = ix + iw - GAP
    local y1 = iy + GAP

    -- Line 1: position, name [tag], score.
    D.text(ui, "#" .. tostring(c.pos or 0), px, y1, MEDAL[c.pos] or "dim", "body")
    local tsz = tierIconSize()
    local emblemX = px + 34
    local nameX = emblemX + tsz + 4
    drawTier(ui, c.tier, emblemX, y1 + math.floor((T.fontH.body + 4 + T.fontH.meta - tsz) / 2), tsz)
    local scoreText = tostring(c.score or 0) .. " " .. txt("UI_FactionsZ_Pts", "pts")
    local scoreW = D.textW(scoreText, "body")
    D.text(ui, scoreText, right, y1, "text", "body", "right")
    -- Crest in the faction colour, then the name and the [tag] in the same colour.
    local cs = crestSize()
    drawCrest(ui, c.style, c.key, nameX, y1 + math.floor((T.fontH.body - cs) / 2), cs)
    local textX = nameX + cs + 4
    local nameMax = right - scoreW - 12 - textX
    local name = D.truncate(tostring(c.name or "?"), nameMax, "body")
    D.text(ui, name, textX, y1, "text", "body")
    if c.tag and c.tag ~= "" then
        local tagX = textX + D.textW(name, "body") + 6
        if tagX + D.textW(c.tag, "meta") < right - scoreW - 12 then
            drawStyledText(ui, "[" .. c.tag .. "]", tagX, y1 + 1, c.style, c.key, "meta")
        end
    end

    -- Line 2: members / online / leader, recruiting badge on the right.
    local y2 = y1 + T.fontH.body + 4
    local recruitW = 0
    if c.recruiting then
        local label = txt("UI_FactionsZ_Recruiting", "Recrutando")
        recruitW = D.textW(label, "meta") + 22
        RZUI.Icons.draw(ui, "mail", right - recruitW, y2 - 1, 16, "good")
        D.text(ui, label, right, y2, "good", "meta", "right")
    end
    local info = tierName(c.tier) .. " - " .. txt("UI_FactionsZ_CardInfo", "%1 - %2 online - Lider: %3",
        membersLabel(c), c.onlineCount or 0, c.owner or "?")
    D.text(ui, D.truncate(info, right - recruitW - nameX - 6, "meta"), nameX, y2, "label", "meta")

    -- Line 3: the four component bars (fraction of the server leader).
    local y3 = y2 + T.fontH.meta + 6
    local gap = GAP
    local colW = math.floor((iw - GAP * 2 - gap * 3) / 4)
    local order = { "alive", "outpost", "missions", "kills" }
    for i, id in ipairs(order) do
        local cx = ix + GAP + (i - 1) * (colW + gap)
        local frac = math.max(0, math.min(100, (c.fracs and c.fracs[id]) or 0))
        D.text(ui, D.truncate(compLabel(id), colW - 30, "meta"), cx, y3, "dim", "meta")
        D.text(ui, frac .. "%", cx + colW, y3, "dim", "meta", "right")
        local by = y3 + T.fontH.meta + 2
        D.rect(ui, cx, by, colW, 6, "hover")
        if frac > 0 then D.rect(ui, cx, by, math.max(2, math.floor(colW * frac / 100)), 6, "info") end
    end
end

-- ------------------------------------------------------------
-- Window
-- ------------------------------------------------------------

FactionsZ_Window = RZUI.Window:derive("FactionsZ_Window")
FactionsZ_Window.instance = nil

local lastWindowX, lastWindowY = nil, nil

-- Every tab the window can show (an owner sees all six). The kit's TabBar squeezes
-- and truncates the labels ("Ranki...", "Co...") when they do not fit, so the window
-- is made as wide as the REAL labels need (translation, font size, unread-badge room).
local ALL_TABS = {
    { "UI_FactionsZ_Tab_ranking", "Ranking" },
    { "UI_FactionsZ_Tab_faction", "Faccao" },
    { "UI_FactionsZ_Tab_vault", "Cofre" },
    { "UI_FactionsZ_Tab_seek", "Quadro" },
    { "UI_FactionsZ_Tab_manage", "Gerenciar" },
    { "UI_FactionsZ_Tab_mail", "Caixa", "     " },
}

-- Is this client an admin? Only decides whether the tab is drawn: the server checks again.
local function clientIsAdmin()
    local ok, v = pcall(function() return isAdmin and isAdmin() end)
    if ok and v then return true end
    ok, v = pcall(function() return getPlayer() and FactionsZ.isAdminLevel(getPlayer():getAccessLevel()) end)
    return ok and v == true
end

local function windowWidth()
    local pad, gap = T.space.md, T.space.xs
    local iconW = (T.fontH.body > 16 and 24 or 16) + gap
    local total = 0
    local tabs = {}
    for _, t in ipairs(ALL_TABS) do tabs[#tabs + 1] = t end
    if clientIsAdmin() then tabs[#tabs + 1] = { "UI_FactionsZ_Tab_admin", "Admin" } end
    for _, t in ipairs(tabs) do
        local label = txt(t[1], t[2]) .. (t[3] or "")
        total = total + math.max(72, D.textW(label, "body") + 2 * pad + iconW) + gap
    end
    local need = total - gap + PAD * 2 + 4
    local screen = getCore():getScreenWidth() - 40
    local width = math.min(screen, math.max(WIN_W, math.ceil(need)))
    -- Logged so a truncated tab bar can be diagnosed from the console.txt alone.
    print("[FactionsZ] largura da janela: " .. width .. " (abas precisam de " .. math.ceil(need) .. ", tela " .. screen .. ")")
    return width
end

function FactionsZ_Window:new(x, y)
    local o = RZUI.Window.new(self, x, y, windowWidth(), WIN_H, txt("UI_FactionsZ_Window_Title", "Faccoes"))
    o.tab = "ranking"
    o.waiting = true
    o.ranking = nil
    o.detail = nil
    o.mail = nil
    o.focusKey = nil
    o.selectedKey = nil
    o.selectedMail = nil
    o.selectedMember = nil
    o.selectedSeek = nil
    o.seek = nil
    o.styleE, o.styleC, o.styleH = 1, 1, nil
    o.lastSent = {}
    return o
end

-- ---- networking -------------------------------------------------------

function FactionsZ_Window:send(command, args)
    local player = getPlayer()
    if not player then return false end
    local now = nowMs()
    if (now - (self.lastSent[command] or 0)) < (FactionsZ.COMMAND_COOLDOWN_MS or 500) then return false end
    self.lastSent[command] = now
    sendClientCommand(player, FactionsZ.MODULE, command, args or {})
    return true
end

function FactionsZ_Window:requestRanking()
    if not self.ranking then self.waiting = true end
    return self:send("RequestRanking", {})
end

function FactionsZ_Window:requestIfStale()
    if self.ranking and self.fetchedAt and (nowMs() - self.fetchedAt) < (FactionsZ.BUNDLE_TTL_MS or 30000) then
        return false
    end
    return self:requestRanking()
end

function FactionsZ_Window:requestFaction(key)
    if key then self:send("RequestFaction", { key = key }) end
end

function FactionsZ_Window:requestMail()
    self:send("RequestMail", {})
end

function FactionsZ_Window:requestSeekers()
    self:send("RequestSeekers", {})
end

function FactionsZ_Window:requestVault()
    self:send("RequestVault", {})
end

-- ---- construction -------------------------------------------------------

function FactionsZ_Window:tabSpec()
    local tabs = {
        { id = "ranking", label = txt("UI_FactionsZ_Tab_ranking", "Ranking"), icon = "trophy" },
        { id = "faction", label = txt("UI_FactionsZ_Tab_faction", "Faccao"), icon = "users" },
    }
    -- The vault belongs to the player's own faction.
    if self.ranking and self.ranking.mine then
        tabs[#tabs + 1] = { id = "vault", label = txt("UI_FactionsZ_Tab_vault", "Cofre"), icon = "home" }
    end
    tabs[#tabs + 1] = { id = "seek", label = txt("UI_FactionsZ_Tab_seek", "Quadro"), icon = "search" }
    -- Owner and officers manage (an officer gets the recruitment half of the tab).
    if self.ranking and (self.ranking.canManage or self.ranking.isOwner) then
        tabs[#tabs + 1] = { id = "manage", label = txt("UI_FactionsZ_Tab_manage", "Gerenciar"), icon = "gear" }
    end
    -- Server admins only (the server sends isAdmin in the ranking reply).
    if self.ranking and self.ranking.isAdmin then
        tabs[#tabs + 1] = { id = "admin", label = txt("UI_FactionsZ_Tab_admin", "Admin"), icon = "wrench" }
    end
    tabs[#tabs + 1] = {
        -- Trailing spaces: the kit centres the label but draws the unread badge at the
        -- right edge without reserving room, so pad the label to keep them apart.
        id = "mail", label = txt("UI_FactionsZ_Tab_mail", "Caixa") .. "     ", icon = "mail",
        badge = FactionsZ.Client and FactionsZ.Client.unread or 0,
    }
    return tabs
end

function FactionsZ_Window:refreshTabs()
    if not self.tabBar then return end
    local tabs = self:tabSpec()
    local found = false
    for _, t in ipairs(tabs) do if t.id == self.tab then found = true end end
    if not found then self.tab = "ranking" end
    self.tabBar:setTabs(tabs)
    self.tabBar:setActive(self.tab, true)
    self:applyTabVisibility()
end

local function newEntry(parent, x, y, w, h, maxLen, multi)
    local e = ISTextEntryBox:new("", x, y, w, h)
    e:initialise()
    e:instantiate()
    if maxLen then e:setMaxTextLength(maxLen) end
    if multi then e:setMultipleLine(true) end
    parent:addChild(e)
    return e
end

-- ---- layout metrics ------------------------------------------------------------
-- Every vertical offset below is relative to the top of the card content and is
-- computed from the REAL font heights: with larger UI fonts the "Faction" tab no
-- longer fits the old fixed height (labels overlapped the member list), so the
-- window now grows to the height these metrics ask for.

local function swatchSize()
    return T.snap(math.max(28, crestSize() + 8))
end

local function factionMetrics(memberRows, histLines)
    local m = {}
    local y = 0
    m.header = y;  y = y + T.fontH.section + 2
    m.sub = y;     y = y + T.fontH.meta + 6
    m.league = y;  m.leagueH = T.snap(T.fontH.body + T.fontH.meta + 12); y = y + m.leagueH + 6
    m.achv = y;    m.achvIcon = crestSize(); m.achvH = m.achvIcon + 4; y = y + m.achvH + 6
    m.lineH = T.fontH.meta + 4
    m.season = y;  y = y + m.lineH
    m.goal = y;    y = y + m.lineH + 4
    m.desc = y;    m.descLines = 2; y = y + m.descLines * T.fontH.body + 6
    m.comp = y;    m.compRowH = T.snap(T.fontH.meta + 8); y = y + 4 * m.compRowH + 4
    m.membersLabel = y; y = y + T.fontH.meta + 4
    m.members = y
    m.rowH = T.snap(T.fontH.body + T.rowPad)
    m.membersMin = m.rowH * memberRows
    m.histLines = histLines
    m.histH = T.fontH.meta * (1 + histLines) + 8
    m.need = CARD_PAD + m.members + m.membersMin + m.histH + CARD_PAD
    return m
end

local SWATCH_GAP = 6

-- Crest grid: as many swatches per row as the card width allows, then one row of colours.
local function swatchRows(cw, size)
    local perRow = math.max(1, math.floor((cw + SWATCH_GAP) / (size + SWATCH_GAP)))
    return perRow, math.ceil(FactionsZ.Style.emblems / perRow)
end

local function manageMetrics(cw)
    local m = {}
    local y = 0
    m.descLabel = y; y = y + T.fontH.meta + 4
    m.descH = T.fontH.body * 3 + 10
    m.descEntry = y; y = y + m.descH + GAP
    m.msgLabel = y;  y = y + T.fontH.meta + 4
    m.msgEntry = y;  y = y + BTN_H + GAP
    m.recruit = y;   y = y + BTN_H + GAP * 2
    m.sep = y;       y = y + GAP
    m.inviteLabel = y; y = y + T.fontH.meta + 4
    m.invite = y;    y = y + BTN_H + 6
    m.hint = y;      m.hintLines = 2; y = y + m.hintLines * T.fontH.meta + GAP
    m.styleLabel = y; y = y + T.fontH.meta + 4
    m.swSize = swatchSize()
    m.style = y
    m.perRow, m.emblemRows = swatchRows(cw, m.swSize)
    -- crest rows, then the colour presets, then the free-colour (hue) bar
    m.hue = m.style + m.emblemRows * (m.swSize + SWATCH_GAP) + m.swSize + SWATCH_GAP
    m.hueH = T.snap(math.max(18, T.fontH.meta + 6))
    m.hueW = math.min(cw, 480)
    y = m.hue + m.hueH + GAP
    m.goalLabel = y; y = y + T.fontH.meta + 4
    m.goalBtns = y;  y = y + BTN_H
    m.need = CARD_PAD + y + CARD_PAD
    return m
end

local function adminMetrics(cw)
    local m = {}
    local y = 0
    m.title = y;     y = y + T.fontH.section + 4
    m.status = y;    y = y + T.fontH.meta + GAP
    m.numLabel = y;  y = y + T.fontH.meta + 4
    m.numEntry = y;  y = y + BTN_H + GAP
    m.prize = {}
    for i = 1, 3 do
        m.prize[i] = { label = y }
        y = y + T.fontH.meta + 4
        m.prize[i].entry = y
        y = y + BTN_H + GAP
    end
    m.hint = y;      m.hintLines = 3; y = y + m.hintLines * T.fontH.meta
    m.need = CARD_PAD + y + CARD_PAD
    return m
end

local function vaultMetrics()
    local m = {}
    local y = 0
    m.header = y;    y = y + T.fontH.section + 6
    m.slots = y;     y = y + T.fontH.body + 4
    m.slotsBar = y;  y = y + 10
    m.cost = y;      y = y + T.fontH.meta + GAP + 4
    m.sep = y;       y = y + GAP
    m.depLabel = y;  y = y + T.fontH.meta + 4
    m.depEntry = y;  y = y + BTN_H + 4
    m.depHint = y;   y = y + T.fontH.meta + GAP * 2
    m.donorLabel = y; y = y + T.fontH.meta + 4
    m.donors = y;    m.donorRows = 3; y = y + m.donorRows * (T.fontH.meta + 2) + GAP
    m.prizeSep = y;  y = y + GAP
    m.prizeLabel = y; y = y + T.fontH.meta + 4
    m.prizeStatus = y; y = y + T.fontH.meta + 4
    m.weekRows = y;  m.weekN = 3; y = y + m.weekN * (T.fontH.meta + 2) + GAP
    m.prizeModes = y; y = y + BTN_H + 4
    m.prizeEntries = y; y = y + BTN_H + 4
    m.prizeHint = y; y = y + T.fontH.meta
    m.need = CARD_PAD + y + CARD_PAD
    return m
end

function FactionsZ_Window:createChildren()
    RZUI.Window.createChildren(self)
    -- A leaderboard window must not auto-collapse when the mouse leaves it.
    self.collapseButton:setVisible(false)
    self.pinButton:setVisible(false)

    local innerX, innerW = PAD, self.width - PAD * 2
    local tabsY = self:titleBarHeight() + PAD

    self.tabBar = RZUI.TabBar:new(innerX, tabsY, innerW)
    self.tabBar:setTabs(self:tabSpec())
    self.tabBar:setOnChange(self, function(owner, id) owner:setTab(id) end)
    self:addChild(self.tabBar)

    self.cardX, self.cardY, self.cardW = innerX, tabsY + BTN_H, innerW
    local cx, cw = self.cardX + CARD_PAD, self.cardW - CARD_PAD * 2
    self.cx, self.cw = cx, cw

    -- Height: the card absorbs the difference, but never below what the tabs need
    -- (member list rows, history, manage fields). On a short screen the Faction tab
    -- settles for fewer rows rather than a window taller than the display.
    local chrome = self.cardY + 8 + BTN_H + PAD
    local maxCard = getCore():getScreenHeight() - 40 - chrome
    local fm = factionMetrics(3, 2)
    if fm.need > maxCard then fm = factionMetrics(2, 1) end
    local mm = manageMetrics(cw)
    local vm = vaultMetrics()
    local am = adminMetrics(cw)
    local minCard = math.max(MIN_CARD_H, fm.need, mm.need, vm.need, am.need)

    local cardH = self.height - PAD - BTN_H - 8 - self.cardY
    if cardH < minCard then
        self:setHeight(self.height + (minCard - cardH))
        cardH = minCard
    end
    self.cardH = cardH
    self.footerY = self.cardY + cardH + 8
    self:setHeight(self.footerY + BTN_H + PAD)
    self.cardBottom = self.cardY + cardH - CARD_PAD
    self.fm, self.mm, self.vm, self.am = fm, mm, vm, am

    self:buildRanking()
    self:buildFaction()
    self:buildSeek()
    self:buildVault()
    self:buildAdmin()
    self:buildManage()
    self:buildMail()
    self:buildFooter()
    self:applyTabVisibility()
end

function FactionsZ_Window:buildRanking()
    local headerY = self.cardY + CARD_PAD
    self.rk = { headerY = headerY }
    self.helpButton = RZUI.Button:new(self.cx + self.cw - HELP_W, headerY, HELP_W, HELP_W, "", nil, nil, { icon = "info" })
    self:addChild(self.helpButton)

    self.rk.podiumY = headerY + HELP_W + 6
    self.rk.listY = self.rk.podiumY + PODIUM_H + GAP
    local listH = self.cardBottom - self.rk.listY
    self.rankList = RZUI.List:new(self.cx, self.rk.listY, self.cw, listH)
    self.rankList.rowH = CARD_H
    self.rankList:setBackground("content")
    self.rankList:setEmptyText(txt("UI_FactionsZ_Empty", "Nenhuma faccao no servidor ainda."))
    self.rankList:setRowRenderer(function(list, item, index, x, y, w, h, selected, hover)
        local mine = self.ranking and self.ranking.mine and item and self.ranking.mine.key == item.key
        drawFactionCard(list, item, x, y, w, h, selected, hover, mine)
    end)
    self.rankList:setOnSelect(self, function(owner, item)
        owner.selectedKey = item and item.key or nil
        owner:updateFooter()
    end)
    self.rankList:setOnDoubleClick(self, function(owner, item)
        if item then owner:openDetails(item.key) end
    end)
    self:addChild(self.rankList)
end

function FactionsZ_Window:buildFaction()
    local y0 = self.cardY + CARD_PAD
    local m = self.fm
    local f = { m = m }
    f.headerY = y0 + m.header
    f.subY = y0 + m.sub
    f.leagueY = y0 + m.league
    f.leagueH = m.leagueH
    f.achvY = y0 + m.achv
    f.seasonY = y0 + m.season
    f.goalY = y0 + m.goal
    f.lineH = m.lineH
    f.descY = y0 + m.desc
    f.descLines = m.descLines
    f.compY = y0 + m.comp
    f.compRowH = m.compRowH
    f.membersLabelY = y0 + m.membersLabel
    f.membersY = y0 + m.members
    f.histH = m.histH
    f.histLines = m.histLines
    self.fl = f

    self.memberList = RZUI.List:new(self.cx, f.membersY, self.cw, self.cardBottom - f.membersY - f.histH)
    self.memberList.rowH = m.rowH
    self.memberList:setSelectable(false)
    self.memberList:setBackground("content")
    self.memberList:setEmptyText(txt("UI_FactionsZ_NoMembers", "Sem dados de membros."))
    self.memberList:setOnSelect(self, function(owner, item)
        owner.selectedMember = item
        owner:updateFooter()
    end)
    self.memberList:setRowRenderer(function(list, item, index, x, y, w, h, selected, hover)
        if not item then return end
        if index % 2 == 0 then D.rect(list, x, y, w, h, "hover", 0.25) end
        local ty = y + math.floor((h - T.fontH.body) / 2)
        local nx = x + GAP
        local isz = crestSize()
        if item.owner then
            RZUI.Icons.draw(list, "star", nx, ty - 1, isz, "gold")
            nx = nx + isz + 4
        elseif item.officer then
            RZUI.Icons.draw(list, "pin", nx, ty - 1, isz, "info")
            nx = nx + isz + 4
        end
        if item.top then
            RZUI.Icons.draw(list, "trophy", nx, ty - 1, isz, "gold")
            nx = nx + isz + 4
        end
        -- Contribution of the member to the faction (share of hours alive, missions
        -- and zombies), then the raw numbers. Hovering a row of a faction with a
        -- weekly goal swaps the numbers for the member's progress in the week.
        local goal = self:currentDetail() and self:currentDetail().goal or nil
        local pct = tostring(item.contrib or 0) .. "%"
        local pctW = D.textW("100%", "meta")
        D.text(list, pct, x + w - GAP, ty + 1, (item.contrib or 0) > 0 and "text" or "dim", "meta", "right")
        local stat
        if goal and hover then
            stat = txt("UI_FactionsZ_MemberWeek", "Semana: %1/%2 zumbis", item.week or 0, goal.kills)
        else
            stat = txt("UI_FactionsZ_MemberStat", "%1 vivo - %2 zumbis - %3 missoes",
                FactionsZ.formatHours(item.hours), item.kills or 0, item.missions or 0)
        end
        local statW = D.textW(stat, "meta") + pctW + GAP
        D.text(list, stat, x + w - GAP - pctW - GAP, ty + 1, (goal and hover) and "info" or "dim", "meta", "right")
        -- Weekly goal progress: a thin line along the bottom of the row.
        if goal and goal.kills > 0 then
            local frac = math.max(0, math.min(1, (item.week or 0) / goal.kills))
            D.rect(list, x + GAP, y + h - 3, w - GAP * 2, 2, "border")
            if frac > 0 then
                D.rect(list, x + GAP, y + h - 3, math.max(2, math.floor((w - GAP * 2) * frac)), 2,
                    item.weekDone and "good" or "info")
            end
        end
        local state, color = "", "dim"
        if item.online then
            state = txt("UI_FactionsZ_Online", "online"); color = "good"
        elseif item.inactive then
            state = txt("UI_FactionsZ_Inactive", "inativo"); color = "warn"
        end
        if item.officer then
            local label = txt("UI_FactionsZ_Officer", "oficial")
            state = (state ~= "") and (label .. " - " .. state) or label
            if color == "dim" then color = "info" end
        end
        local stateW = state ~= "" and (D.textW(state, "meta") + 10) or 0
        local nameMax = w - (nx - x) - statW - stateW - GAP * 3
        local name = D.truncate(tostring(item.name or "?"), nameMax, "body")
        D.text(list, name, nx, ty, "text", "body")
        if state ~= "" then D.text(list, state, nx + D.textW(name, "body") + 8, ty + 1, color, "meta") end
    end)
    self:addChild(self.memberList)
end

-- "Procuro faccao" board: ads of players without a faction.
function FactionsZ_Window:buildSeek()
    local sk = {}
    sk.hintY = self.cardY + CARD_PAD
    sk.hintLines = 2
    sk.listY = sk.hintY + sk.hintLines * T.fontH.meta + GAP
    self.sk = sk

    self.seekList = RZUI.List:new(self.cx, sk.listY, self.cw, self.cardBottom - sk.listY)
    self.seekList.rowH = T.snap(GAP + T.fontH.body + 4 + T.fontH.meta + 2 + T.fontH.meta + GAP)
    self.seekList:setBackground("content")
    self.seekList:setEmptyText(txt("UI_FactionsZ_SeekEmpty", "Ninguem anunciando no momento."))
    self.seekList:setRowRenderer(function(list, item, index, x, y, w, h)
        if not item then return end
        local px = x + GAP
        local right = x + w - GAP
        local y1 = y + GAP
        local ageStr = ageText(item.ts)
        D.text(list, ageStr, right, y1 + 1, "dim", "meta", "right")
        local nameMax = right - D.textW(ageStr, "meta") - px - 12
        local name = D.truncate(tostring(item.name or "?"), nameMax, "body")
        D.text(list, name, px, y1, "text", "body")
        if item.online then
            local label = txt("UI_FactionsZ_Online", "online")
            local lx = px + D.textW(name, "body") + 8
            if lx + D.textW(label, "meta") < right - D.textW(ageStr, "meta") - 8 then
                D.text(list, label, lx, y1 + 1, "good", "meta")
            end
        end
        local y2 = y1 + T.fontH.body + 4
        local stat = txt("UI_FactionsZ_MemberStat", "%1 vivo - %2 zumbis - %3 missoes",
            FactionsZ.formatHours(item.hours), item.kills or 0, item.missions or 0)
        D.text(list, D.truncate(stat, w - GAP * 2, "meta"), px, y2, "label", "meta")
        local y3 = y2 + T.fontH.meta + 2
        local hasText = item.text and item.text ~= ""
        local body = hasText and item.text or txt("UI_FactionsZ_NoMessage", "(sem mensagem)")
        D.text(list, D.truncate(body, w - GAP * 2, "meta"), px, y3, hasText and "text" or "dim", "meta")
    end)
    self.seekList:setOnSelect(self, function(owner, item)
        owner.selectedSeek = item
        owner:updateFooter()
    end)
    self:addChild(self.seekList)
end

-- Swatch button: one crest (kind "emblem") or one colour (kind "color") of the
-- identity picker in the Manage tab.
FactionsZ_Swatch = ISButton:derive("FactionsZ_Swatch")

function FactionsZ_Swatch:new(x, y, size, kind, index, target, onclick)
    local o = ISButton.new(self, x, y, size, size, "", target, onclick)
    o.background = false
    o.kind = kind
    o.index = index
    return o
end

function FactionsZ_Swatch:prerender()
    local owner = self.target
    -- A free hue (the bar) overrides the palette: then no preset is marked as chosen.
    local selected = (self.kind == "emblem" and owner.styleE == self.index)
        or (self.kind == "color" and owner.styleH == nil and owner.styleC == self.index)
    D.fill(self, 0, 0, self.width, self.height, "card", (self.mouseOver and "btnHover") or "btn")
    D.outline(self, 0, 0, self.width, self.height, "card", selected and "accent" or "border")
    if self.kind == "emblem" then
        local color = FactionsZ.styleColor({ c = owner.styleC, h = owner.styleH })
        local pad = 4
        local size = self.width - pad * 2
        local px = size <= 16 and 16 or (size <= 24 and 24 or 48)
        local id = self.index .. "_" .. px
        local tex = CREST_TEX[id]
        if tex == nil then
            tex = getTexture("media/ui/FactionsZ/crest_" .. id .. ".png") or false
            CREST_TEX[id] = tex
        end
        if tex then self:drawTextureScaled(tex, pad, pad, size, size, 1, color.r, color.g, color.b) end
    else
        local color = FactionsZ.Style.colors[self.index]
        local pad = 6
        if color then self:drawRect(pad, pad, self.width - pad * 2, self.height - pad * 2, 1, color.r, color.g, color.b) end
    end
end

function FactionsZ_Swatch:render() end

-- Free-colour bar of the identity picker: the whole hue spectrum (at the same saturation and
-- brightness the faction colour gets), click or drag to pick. Calls target:onHuePick(hue).
FactionsZ_HueBar = ISPanel:derive("FactionsZ_HueBar")

local HUE_STEP = 3          -- px per drawn slice

function FactionsZ_HueBar:new(x, y, w, h, target)
    local o = ISPanel.new(self, x, y, w, h)
    o.background = false
    o.target = target
    o.dragging = false
    return o
end

-- Hue 0..359 under local x.
function FactionsZ_HueBar:hueAt(x)
    local t = math.max(0, math.min(1, (tonumber(x) or 0) / math.max(1, self.width - 1)))
    return math.floor(t * 359 + 0.5)
end

function FactionsZ_HueBar:pick(x)
    local h = self:hueAt(x)
    if self.target and self.target.onHuePick then self.target:onHuePick(h) end
end

function FactionsZ_HueBar:onMouseDown(x, y)
    self.dragging = true
    if self.setCapture then pcall(function() self:setCapture(true) end) end
    self:pick(x)
    return true
end

function FactionsZ_HueBar:onMouseMove(dx, dy)
    if self.dragging and self.getMouseX then self:pick(self:getMouseX()) end
end

FactionsZ_HueBar.onMouseMoveOutside = FactionsZ_HueBar.onMouseMove

function FactionsZ_HueBar:onMouseUp(x, y)
    self.dragging = false
    if self.setCapture then pcall(function() self:setCapture(false) end) end
    return true
end

FactionsZ_HueBar.onMouseUpOutside = FactionsZ_HueBar.onMouseUp

function FactionsZ_HueBar:prerender()
    local w, h = self.width, self.height
    local style = FactionsZ.Style
    local x = 0
    while x < w do
        local sw = math.min(HUE_STEP, w - x)
        local r, g, b = FactionsZ.hsvToRgb((x + sw / 2) / w * 360, style.hueSat, style.hueVal)
        self:drawRect(x, 0, sw, h, 1, r, g, b)
        x = x + sw
    end
    D.outline(self, 0, 0, w, h, "card", "border")
    local owner = self.target
    if owner and owner.styleH ~= nil then
        local mx = math.floor(owner.styleH / 359 * (w - 1))
        mx = math.max(2, math.min(w - 5, mx))
        self:drawRect(mx - 2, 0, 1, h, 1, 0, 0, 0)
        self:drawRect(mx - 1, 0, 3, h, 1, 1, 1, 1)
        self:drawRect(mx + 2, 0, 1, h, 1, 0, 0, 0)
    end
end

function FactionsZ_HueBar:render() end

-- Admin tab: season length / minimum days / rewarded factions and the prize of each place.
function FactionsZ_Window:buildAdmin()
    local am = self.am
    local y0 = self.cardY + CARD_PAD
    local colW = math.floor(self.cw / 3)
    self.adminNum = {}
    for i = 1, 3 do
        local e = newEntry(self, self.cx + (i - 1) * colW, y0 + am.numEntry, math.min(110, colW - GAP), BTN_H, 3, false)
        pcall(function() e:setOnlyNumbers(true) end)
        self.adminNum[i] = e
    end
    self.adminPrize = {}
    for i = 1, 3 do
        self.adminPrize[i] = newEntry(self, self.cx, y0 + am.prize[i].entry, self.cw, BTN_H, 200, false)
    end
end

function FactionsZ_Window:applyAdmin(args)
    self.admin = args
    self.adminRecvMs = nowMs()
    if self.adminNum then
        self.adminNum[1]:setText(tostring(args.days or 0))
        self.adminNum[2]:setText(tostring(args.minDays or 0))
        self.adminNum[3]:setText(tostring(args.top or 1))
        for i = 1, 3 do self.adminPrize[i]:setText((args.prizes and args.prizes[i]) or "") end
    end
    self:updateFooter()
end

function FactionsZ_Window:requestAdmin()
    self:send("RequestAdmin", {})
end

function FactionsZ_Window:onAdminSave()
    local n = {}
    for i = 1, 3 do n[i] = math.floor(tonumber(self.adminNum[i]:getText() or "") or 0) end
    self:send("SetSeasonConfig", {
        days = n[1], minDays = n[2], top = n[3],
        p1 = self.adminPrize[1]:getText() or "", p2 = self.adminPrize[2]:getText() or "", p3 = self.adminPrize[3]:getText() or "",
    })
end

-- Ending a season pays the prizes for real, so it takes two clicks.
function FactionsZ_Window:onAdminEnd()
    local armed = self.adminEndArmedAt and (nowMs() - self.adminEndArmedAt) < 6000
    if armed then
        self.adminEndArmedAt = nil
        self:send("EndSeasonNow", {})
    else
        self.adminEndArmedAt = nowMs()
        if FactionsZ.Client and FactionsZ.Client.toast then
            FactionsZ.Client.toast(txt("UI_FactionsZ_AdminEndConfirm",
                "Clique de novo em 6 s para encerrar a temporada e pagar os premios agora."), "warn")
        end
    end
    self:updateFooter()
end

-- Faction vault: the deposit field and its "all" shortcut (the rest is drawn).
function FactionsZ_Window:buildVault()
    local vm = self.vm
    local y0 = self.cardY + CARD_PAD
    self.vaultEntry = newEntry(self, self.cx, y0 + vm.depEntry, 200, BTN_H, 9, false)
    pcall(function() self.vaultEntry:setOnlyNumbers(true) end)
    local label = txt("UI_FactionsZ_DepositAll", "Tudo")
    local bw = D.textW(label, "body") + 28
    self.vaultAll = RZUI.Button:new(self.cx + 200 + GAP, y0 + vm.depEntry, bw, BTN_H, label, self,
        FactionsZ_Window.onDepositAll, {})
    self:addChild(self.vaultAll)
    self:buildPrizeControls()
end

-- Weekly prize controls (owner / officers): mode buttons, one amount field per place
-- and the apply button. They only show for managers, in the Vault tab.
function FactionsZ_Window:buildPrizeControls()
    local vm = self.vm
    local y0 = self.cardY + CARD_PAD
    self.prizeMode = 0
    local modes = {
        { 0, txt("UI_FactionsZ_PrizeModeNone", "Sem premio") },
        { 1, txt("UI_FactionsZ_PrizeMode1", "1o lugar") },
        { 3, txt("UI_FactionsZ_PrizeMode3", "Top 3") },
    }
    local widest = 0
    for _, m in ipairs(modes) do widest = math.max(widest, D.textW(m[2], "body")) end
    local bw = widest + 28
    self.prizeModeBtns = {}
    for i, m in ipairs(modes) do
        local b = RZUI.Button:new(self.cx + (i - 1) * (bw + SWATCH_GAP), y0 + vm.prizeModes, bw, BTN_H, m[2], self,
            FactionsZ_Window.onPrizeMode, {})
        b.modeValue = m[1]
        self:addChild(b)
        self.prizeModeBtns[i] = b
    end

    local labelW = D.textW("#3", "body") + 6
    local entryW = 92
    self.prizeEntries = {}
    for i = 1, 3 do
        local ex = self.cx + (i - 1) * (labelW + entryW + GAP * 2) + labelW
        local e = newEntry(self, ex, y0 + vm.prizeEntries, entryW, BTN_H, 7, false)
        pcall(function() e:setOnlyNumbers(true) end)
        self.prizeEntries[i] = e
    end
    self.prizeLabelW, self.prizeEntryW = labelW, entryW
    local applyX = self.cx + 3 * (labelW + entryW + GAP * 2)
    local applyLabel = txt("UI_FactionsZ_PrizeApply", "Aplicar")
    self.prizeApplyBtn = RZUI.Button:new(applyX, y0 + vm.prizeEntries,
        math.max(90, D.textW(applyLabel, "body") + 28), BTN_H, applyLabel, self, FactionsZ_Window.onPrizeApply, {})
    self:addChild(self.prizeApplyBtn)
end

function FactionsZ_Window:onPrizeMode(button)
    if not (button and button.modeValue ~= nil) then return end
    self.prizeMode = button.modeValue
    self:updatePrizeControls()
end

-- Shows only what the mode needs: the amounts of the places that are paid.
function FactionsZ_Window:updatePrizeControls()
    local v = self.vault
    local on = self.tab == "vault" and v ~= nil and v.canPrize == true
    local mode = self.prizeMode or 0
    for _, b in ipairs(self.prizeModeBtns or {}) do
        b:setVisible(on)
        b:setKind(b.modeValue == mode and "primary" or "neutral")
    end
    for i, e in ipairs(self.prizeEntries or {}) do e:setVisible(on and i <= mode) end
    if self.prizeApplyBtn then
        local hasPrize = v ~= nil and v.prize ~= nil
        self.prizeApplyBtn:setVisible(on and (mode > 0 or hasPrize))
        self.prizeApplyBtn:setTitle(mode > 0 and txt("UI_FactionsZ_PrizeApply", "Aplicar")
            or txt("UI_FactionsZ_PrizeRemove", "Remover"))
    end
end

function FactionsZ_Window:onPrizeApply()
    local mode = self.prizeMode or 0
    local args = { mode = mode }
    for i = 1, mode do
        local n = math.floor(tonumber(self.prizeEntries[i]:getText() or "") or 0)
        if n <= 0 then
            if FactionsZ.Client and FactionsZ.Client.toast then
                FactionsZ.Client.toast(txt("UI_FactionsZ_R_bad_amount", "Valor invalido."), "warn")
            end
            return
        end
        args["a" .. i] = n
    end
    self:send("SetWeeklyPrize", args)
end

function FactionsZ_Window:onDepositAll()
    local v = self.vault
    if v and self.vaultEntry then self.vaultEntry:setText(tostring(math.floor(v.cash or 0))) end
end

function FactionsZ_Window:buildManage()
    local m = {}
    local mm = self.mm
    local y0 = self.cardY + CARD_PAD
    m.descLabelY = y0 + mm.descLabel
    self.descEntry = newEntry(self, self.cx, y0 + mm.descEntry, self.cw, mm.descH, FactionsZ.TEXT_MAX.desc, true)
    m.msgLabelY = y0 + mm.msgLabel
    self.msgEntry = newEntry(self, self.cx, y0 + mm.msgEntry, self.cw, BTN_H, FactionsZ.TEXT_MAX.msg, false)
    self.recruitButton = RZUI.Button:new(self.cx, y0 + mm.recruit, 240, BTN_H, "", self, FactionsZ_Window.onToggleRecruiting, { icon = "mail" })
    self:addChild(self.recruitButton)
    m.sepY = y0 + mm.sep
    m.inviteLabelY = y0 + mm.inviteLabel
    local btnW = footButtonWidth()
    self.inviteEntry = newEntry(self, self.cx, y0 + mm.invite, self.cw - btnW - GAP, BTN_H, 32, false)
    self.inviteButton = RZUI.Button:new(self.cx + self.cw - btnW, y0 + mm.invite, btnW, BTN_H,
        txt("UI_FactionsZ_Invite", "Convidar"), self, FactionsZ_Window.onInvite, { icon = "mail" })
    self:addChild(self.inviteButton)
    m.hintY = y0 + mm.hint
    m.hintLines = mm.hintLines
    m.styleLabelY = y0 + mm.styleLabel

    -- Identity picker (owner): a grid of crests, then one row of colours below it.
    self.swatches = {}
    local size, gap = mm.swSize, SWATCH_GAP
    for i = 1, FactionsZ.Style.emblems do
        local col, row = (i - 1) % mm.perRow, math.floor((i - 1) / mm.perRow)
        local s = FactionsZ_Swatch:new(self.cx + col * (size + gap), y0 + mm.style + row * (size + gap), size,
            "emblem", i, self, FactionsZ_Window.onPickStyle)
        self:addChild(s)
        self.swatches[#self.swatches + 1] = s
    end
    local colorY = y0 + mm.style + mm.emblemRows * (size + gap)
    for i = 1, #FactionsZ.Style.colors do
        local s = FactionsZ_Swatch:new(self.cx + (i - 1) * (size + gap), colorY, size, "color", i, self,
            FactionsZ_Window.onPickStyle)
        self:addChild(s)
        self.swatches[#self.swatches + 1] = s
    end
    self.hueBar = FactionsZ_HueBar:new(self.cx, y0 + mm.hue, mm.hueW, mm.hueH, self)
    self:addChild(self.hueBar)
    self.swatches[#self.swatches + 1] = self.hueBar

    -- Weekly goal (owner and officers): "no goal" and the preset kill counts.
    m.goalLabelY = y0 + mm.goalLabel
    self.goalButtons = {}
    local values = { 0 }
    for _, v in ipairs(FactionsZ.GOAL_OPTIONS) do values[#values + 1] = v end
    local labels, widest = {}, 0
    for i, v in ipairs(values) do
        labels[i] = (v == 0) and txt("UI_FactionsZ_GoalNone", "Sem meta") or tostring(v)
        widest = math.max(widest, D.textW(labels[i], "body"))
    end
    local gbw = widest + 28
    for i, v in ipairs(values) do
        local b = RZUI.Button:new(self.cx + (i - 1) * (gbw + SWATCH_GAP), y0 + mm.goalBtns, gbw, BTN_H, labels[i],
            self, FactionsZ_Window.onGoalClick, {})
        b.goalValue = v
        self:addChild(b)
        self.goalButtons[i] = b
    end
    self.mg = m
    self.recruiting = false
end

function FactionsZ_Window:onGoalClick(button)
    if not (button and button.goalValue ~= nil) then return end
    self:send("SetGoal", { target = button.goalValue })
end

-- Highlights the goal that is active in the loaded faction.
function FactionsZ_Window:updateGoalButtons()
    local d = self.detail
    local mine = self.ranking and self.ranking.mine
    local current = 0
    if d and mine and d.card.key == mine.key and d.goal then current = d.goal.kills or 0 end
    for _, b in ipairs(self.goalButtons or {}) do
        b:setKind(b.goalValue == current and "primary" or "neutral")
    end
end

function FactionsZ_Window:buildMail()
    local detailLines = 4
    local detailH = T.snap(T.fontH.body * detailLines + T.fontH.meta + GAP * 2)
    local ml = { detailH = detailH, detailLines = detailLines }
    ml.listY = self.cardY + CARD_PAD
    ml.listH = self.cardBottom - ml.listY - detailH - GAP
    ml.detailY = ml.listY + ml.listH + GAP
    self.ml = ml

    self.mailList = RZUI.List:new(self.cx, ml.listY, self.cw, ml.listH)
    self.mailList.rowH = MAIL_ROW_H
    self.mailList:setBackground("content")
    self.mailList:setEmptyText(txt("UI_FactionsZ_MailEmpty", "Caixa de entrada vazia."))
    self.mailList:setRowRenderer(function(list, item, index, x, y, w, h, selected, hover)
        if not item then return end
        local ICON = { request = { "user", "text" }, invite = { "mail", "text" }, accepted = { "check", "good" },
                       declined = { "close", "bad" }, info = { "info", "text" } }
        local ic = ICON[item.kind] or ICON.info
        local ix = x + GAP
        RZUI.Icons.draw(list, ic[1], ix, y + math.floor((h - 16) / 2), 16, ic[2])
        local tx = ix + 24
        local right = x + w - GAP
        local ageStr = ageText(item.ts)
        D.text(list, ageStr, right, y + GAP, "dim", "meta", "right")
        local rightW = D.textW(ageStr, "meta") + 8
        if not item.read then
            local nl = txt("UI_FactionsZ_New", "novo")
            local nw = D.textW(nl, "meta") + 8
            D.fill(list, right - rightW - nw, y + GAP - 1, nw, T.fontH.meta + 2, "chip", "accent")
            D.text(list, nl, right - rightW - nw + math.floor(nw / 2), y + GAP, "text", "meta", "center")
            rightW = rightW + nw + 6
        end
        D.text(list, D.truncate(self:mailTitle(item), right - rightW - tx, "body"), tx, y + GAP, "text", "body")
        local preview = item.text ~= "" and item.text or ""
        if item.box == "faction" and item.kind == "request" then
            preview = (preview ~= "") and preview or txt("UI_FactionsZ_NoMessage", "(sem mensagem)")
        end
        D.text(list, D.truncate(preview, right - tx, "meta"), tx, y + GAP + T.fontH.body + 4, "label", "meta")
    end)
    self.mailList:setOnSelect(self, function(owner, item)
        owner.selectedMail = item
        owner:updateFooter()
    end)
    self:addChild(self.mailList)
end

function FactionsZ_Window:mailTitle(item)
    if item.kind == "request" then
        if item.pre then return txt("UI_FactionsZ_Mail_request_pre", "%1 aceitou seu convite", item.from or "?") end
        if item.by and item.by ~= "" then
            return txt("UI_FactionsZ_Mail_request_by", "%1 quer entrar (aprovado por %2)", item.from or "?", item.by)
        end
        return txt("UI_FactionsZ_Mail_request", "%1 quer entrar na faccao", item.from or "?")
    elseif item.kind == "invite" then
        return txt("UI_FactionsZ_Mail_invite", "%1 convidou voce", item.fname or "?")
    elseif item.kind == "accepted" then
        return txt("UI_FactionsZ_Mail_accepted", "%1 aceitou seu pedido", item.fname or "?")
    elseif item.kind == "declined" then
        return txt("UI_FactionsZ_Mail_declined", "%1 recusou seu pedido", item.fname or "?")
    end
    return item.text or ""
end

-- Footer: three slots, right to left. What they do depends on the tab.
function FactionsZ_Window:buildFooter()
    self.footBtns = {}
    local bw = footButtonWidth()
    for i = 1, 3 do
        local x = self.width - PAD - i * bw - (i - 1) * FOOT_GAP
        local b = RZUI.Button:new(x, self.footerY, bw, BTN_H, "", self, FactionsZ_Window.onFootClick, {})
        b.slot = i
        self:addChild(b)
        self.footBtns[i] = b
    end
end

-- ---- tabs -------------------------------------------------------------------

function FactionsZ_Window:applyTabVisibility()
    local tab = self.tab
    local function vis(w, on) if w then w:setVisible(on) end end
    vis(self.helpButton, tab == "ranking")
    vis(self.rankList, tab == "ranking")
    vis(self.memberList, tab == "faction")
    vis(self.seekList, tab == "seek")
    for _, w in ipairs(self.adminNum or {}) do vis(w, tab == "admin") end
    for _, w in ipairs(self.adminPrize or {}) do vis(w, tab == "admin") end
    vis(self.vaultEntry, tab == "vault")
    vis(self.vaultAll, tab == "vault")
    self:updatePrizeControls()
    for _, w in ipairs({ self.descEntry, self.msgEntry, self.recruitButton, self.inviteEntry, self.inviteButton }) do
        vis(w, tab == "manage")
    end
    -- The identity picker belongs to the owner only.
    local owner = self.ranking and self.ranking.isOwner
    for _, w in ipairs(self.swatches or {}) do vis(w, tab == "manage" and owner == true) end
    local manages = self.ranking and (self.ranking.canManage or self.ranking.isOwner)
    for _, w in ipairs(self.goalButtons or {}) do vis(w, tab == "manage" and manages == true) end
    vis(self.mailList, tab == "mail")
    self:updateFooter()
end

function FactionsZ_Window:setTab(id)
    if self.tab == id then return end
    self.tab = id
    if self.tabBar then self.tabBar:setActive(id, true) end
    self:applyTabVisibility()
    if id == "faction" then
        local key = self.focusKey or (self.ranking and self.ranking.mine and self.ranking.mine.key)
        self.focusKey = key
        if key and (not self.detail or self.detail.card.key ~= key) then self:requestFaction(key) end
    elseif id == "seek" then
        self:requestSeekers()
    elseif id == "vault" then
        self:requestVault()
    elseif id == "admin" then
        self:requestAdmin()
    elseif id == "manage" then
        self:fillManage()
    elseif id == "mail" then
        self:requestMail()
    end
end

function FactionsZ_Window:openDetails(key)
    if not key then return end
    self.focusKey = key
    if self.detail and self.detail.card.key ~= key then self.detail = nil; self:applyDetail() end
    self:setTab("faction")
    if self.detail == nil or self.detail.card.key ~= key then self:requestFaction(key) end
end

-- ---- footer actions ----------------------------------------------------------

function FactionsZ_Window:selectedCard()
    if not (self.ranking and self.selectedKey) then return nil end
    for _, c in ipairs(self.ranking.cards or {}) do
        if c.key == self.selectedKey then return c end
    end
    return nil
end

-- Can the player ask to join `card`? -> ok, reason (already translated)
function FactionsZ_Window:canRequest(card)
    if not card then return false, nil end
    local r = self.ranking
    if not r then return false, nil end
    if r.mine then
        if r.mine.key == card.key then return false, txt("UI_FactionsZ_Why_own", "Esta e a sua faccao.") end
        return false, txt("UI_FactionsZ_Why_inFaction", "Voce ja esta em uma faccao.")
    end
    if (r.cooldownS or 0) > 0 then
        return false, txt("UI_FactionsZ_Why_cooldown", "Aguarde %1 h para entrar em outra faccao.", math.max(1, math.ceil(r.cooldownS / 3600)))
    end
    if not card.recruiting then return false, txt("UI_FactionsZ_Why_notRecruiting", "Esta faccao nao esta recrutando.") end
    if card.full then return false, txt("UI_FactionsZ_Why_full", "Faccao cheia (sem vagas).") end
    return true, nil
end

function FactionsZ_Window:footerSpec()
    local tab = self.tab
    local r = self.ranking
    local hasPrizes = r and (r.prizes or 0) > 0
    if tab == "ranking" then
        if hasPrizes then return { "prizes", "details", "refresh" } end
        return { "request", "details", "refresh" }
    end
    if tab == "faction" then
        local d = self:currentDetail()
        if d and d.isMine and d.isOwner then
            local m = self.selectedMember
            local spec = { (m and m.officer) and "officer_off" or "officer_on", "refresh" }
            if hasPrizes then table.insert(spec, 1, "prizes") end
            return spec
        end
        if hasPrizes then return { "prizes", "request", "refresh" } end
        return { "request", "refresh" }
    end
    if tab == "vault" then return { "deposit", "buyslot", "refresh" } end
    if tab == "admin" then return { "admin_save", "admin_reset", "admin_end" } end
    if tab == "seek" then
        if r and r.canManage then return { "invite", "refresh" } end
        if r and r.mine then return { "refresh" } end
        return { (self.seek and self.seek.mine) and "unseek" or "seek", "refresh" }
    end
    if tab == "manage" then return { "save" } end
    if tab == "mail" then
        local m = self.selectedMail
        if m and (m.kind == "request" or m.kind == "invite") then return { "accept", "decline", "delete" } end
        return { "delete" }
    end
    return {}
end

function FactionsZ_Window:actionState(id)
    if id == "request" then
        local card = (self.tab == "faction") and (self:currentDetail() and self:currentDetail().card) or self:selectedCard()
        local ok, why = self:canRequest(card)
        if not card then return false, txt("UI_FactionsZ_Why_pick", "Selecione uma faccao.") end
        return ok, why
    elseif id == "details" then
        return self.selectedKey ~= nil, nil
    elseif id == "seek" then
        local r = self.ranking
        if r and r.mine then return false, txt("UI_FactionsZ_Why_inFaction", "Voce ja esta em uma faccao.") end
        if r and (r.cooldownS or 0) > 0 then
            return false, txt("UI_FactionsZ_Why_cooldown", "Aguarde %1 h para entrar em outra faccao.", math.max(1, math.ceil(r.cooldownS / 3600)))
        end
        return true, nil
    elseif id == "unseek" or id == "prizes" then
        return true, nil
    elseif id == "admin_save" or id == "admin_reset" or id == "admin_end" then
        if not self.admin then return false, txt("UI_FactionsZ_Loading", "Carregando...") end
        return true, nil
    elseif id == "deposit" then
        if not self.vault then return false, txt("UI_FactionsZ_Loading", "Carregando...") end
        return true, nil
    elseif id == "buyslot" then
        local v = self.vault
        if not v then return false, txt("UI_FactionsZ_Loading", "Carregando...") end
        if not v.limit then return false, txt("UI_FactionsZ_Why_noLimit", "O limite de vagas esta desligado.") end
        if not v.canBuy then return false, txt("UI_FactionsZ_Why_maxSlots", "A faccao ja tem o maximo de %1 vagas.", v.slots) end
        if (v.balance or 0) < v.cost then
            return false, txt("UI_FactionsZ_Why_funds", "O cofre precisa de mais %1.", FactionsZ.formatMoney(v.cost - v.balance))
        end
        return true, nil
    elseif id == "invite" then
        if not self.selectedSeek then return false, txt("UI_FactionsZ_Why_pickSeeker", "Selecione um jogador no quadro.") end
        return true, nil
    elseif id == "officer_on" or id == "officer_off" then
        local m, d = self.selectedMember, self:currentDetail()
        if not m then return false, txt("UI_FactionsZ_Why_pickMember", "Selecione um membro.") end
        if m.owner then return false, txt("UI_FactionsZ_Why_ownerRow", "O lider ja manda em tudo.") end
        if id == "officer_on" then
            local count = 0
            for _, other in ipairs(d and d.members or {}) do if other.officer then count = count + 1 end end
            local max = (d and d.maxOfficers) or FactionsZ.MAX_OFFICERS
            if count >= max then
                return false, txt("UI_FactionsZ_Why_maxOfficers", "Limite de %1 oficiais atingido.", max)
            end
        end
        return true, nil
    elseif id == "delete" then
        return self.selectedMail ~= nil, nil
    elseif id == "accept" or id == "decline" then
        return self.selectedMail ~= nil, nil
    end
    return true, nil
end

function FactionsZ_Window:updateFooter()
    if not self.footBtns then return end
    local spec = self:footerSpec()
    for i, b in ipairs(self.footBtns) do
        local id = spec[i]
        if not id then
            b:setVisible(false)
        else
            local a = FOOT_ACTIONS[id]
            local enabled, why = self:actionState(id)
            b.actionId = id
            local title = txt(a[1], a[2])
            if id == "admin_end" and self.adminEndArmedAt and (nowMs() - self.adminEndArmedAt) < 6000 then
                title = txt("UI_FactionsZ_AdminConfirm", "Confirmar?")
            end
            b:setTitle(title)
            b:setIcon(a[3])
            b:setKind(a[4])
            b:setEnable(enabled)
            b.tooltip = (not enabled) and why or nil
            b:setVisible(true)
        end
    end
end

function FactionsZ_Window:onFootClick(button)
    local id = button and button.actionId
    if id == "refresh" then
        if self.tab == "faction" and self.focusKey then self:requestFaction(self.focusKey) end
        if self.tab == "seek" then self:requestSeekers() end
        self:requestRanking()
    elseif id == "seek" then
        self:askSeekText()
    elseif id == "unseek" then
        self:send("RemoveSeek", {})
    elseif id == "prizes" then
        self:send("ClaimPrizes", {})
    elseif id == "deposit" then
        local amount = math.floor(tonumber(self.vaultEntry:getText() or "") or 0)
        if amount <= 0 then
            if FactionsZ.Client and FactionsZ.Client.toast then
                FactionsZ.Client.toast(txt("UI_FactionsZ_R_bad_amount", "Valor invalido."), "warn")
            end
            return
        end
        if self:send("Deposit", { amount = amount }) then self.vaultEntry:setText("") end
    elseif id == "buyslot" then
        self:send("BuySlot", {})
    elseif id == "admin_save" then
        self:onAdminSave()
    elseif id == "admin_reset" then
        self:send("SetSeasonConfig", { reset = true })
    elseif id == "admin_end" then
        self:onAdminEnd()
    elseif id == "invite" then
        local ad = self.selectedSeek
        if ad then self:send("SendInvite", { target = ad.name, text = "" }) end
    elseif id == "officer_on" or id == "officer_off" then
        local m = self.selectedMember
        if m and not m.owner then self:send("SetOfficer", { target = m.name, on = (id == "officer_on") }) end
    elseif id == "details" then
        self:openDetails(self.selectedKey)
    elseif id == "request" then
        local card = (self.tab == "faction") and (self:currentDetail() and self:currentDetail().card) or self:selectedCard()
        if card and self:canRequest(card) then self:askRequestText(card) end
    elseif id == "save" then
        self:onSaveProfile()
    elseif id == "accept" or id == "decline" then
        local m = self.selectedMail
        if not m then return end
        local accept = (id == "accept")
        if m.kind == "request" then
            self:send("AnswerRequest", { id = m.id, accept = accept })
        elseif m.kind == "invite" then
            self:send("AnswerInvite", { id = m.id, accept = accept })
        end
    elseif id == "delete" then
        local m = self.selectedMail
        if m then self:send("DeleteMail", { id = m.id, box = m.box }) end
    end
end

-- Optional message that travels with the join request (vanilla text prompt).
function FactionsZ_Window:askRequestText(card)
    local w, h = 320, 170
    local modal = ISTextBox:new(
        math.floor((getCore():getScreenWidth() - w) / 2), math.floor((getCore():getScreenHeight() - h) / 2), w, h,
        txt("UI_FactionsZ_RequestPrompt", "Mensagem para o lider (opcional):"), "", self,
        FactionsZ_Window.onRequestText, nil, card.key)
    modal:initialise()
    modal:addToUIManager()
    modal.entry:setMaxTextLength(FactionsZ.TEXT_MAX.request)
end

function FactionsZ_Window:onRequestText(button, key)
    if button.internal ~= "OK" then return end
    local text = ""
    if button.parent and button.parent.entry then text = button.parent.entry:getText() or "" end
    self:send("SendJoinRequest", { key = key, text = text })
end

-- Text of the player's own ad on the "Procuro faccao" board.
function FactionsZ_Window:askSeekText()
    local w, h = 360, 170
    local modal = ISTextBox:new(
        math.floor((getCore():getScreenWidth() - w) / 2), math.floor((getCore():getScreenHeight() - h) / 2), w, h,
        txt("UI_FactionsZ_SeekPrompt", "O que voce procura? (opcional)"), "", self,
        FactionsZ_Window.onSeekText, nil)
    modal:initialise()
    modal:addToUIManager()
    modal.entry:setMaxTextLength(FactionsZ.TEXT_MAX.seek)
end

function FactionsZ_Window:onSeekText(button)
    if button.internal ~= "OK" then return end
    local text = ""
    if button.parent and button.parent.entry then text = button.parent.entry:getText() or "" end
    self:send("PostSeek", { text = text })
end

function FactionsZ_Window:onPickStyle(button)
    if not button then return end
    if button.kind == "emblem" then
        self.styleE = button.index
    else
        self.styleC = button.index
        self.styleH = nil               -- a preset replaces the free hue
    end
end

-- The hue bar was clicked/dragged: the free colour wins over the palette.
function FactionsZ_Window:onHuePick(hue)
    self.styleH = hue
end

-- ---- manage tab --------------------------------------------------------------

function FactionsZ_Window:fillManage()
    local d = self.detail
    local mine = self.ranking and self.ranking.mine
    if d and mine and d.card.key == mine.key then
        self.descEntry:setText(d.desc or "")
        self.msgEntry:setText(d.msg or "")
        self.recruiting = d.recruiting == true
        local s = FactionsZ.cleanStyle(d.card.style, d.card.key)
        self.styleE, self.styleC, self.styleH = s.e, s.c, s.h
    elseif mine and not self.managedLoaded then
        self:requestFaction(mine.key)
    end
    -- An officer only edits the recruitment half: the description stays read-only.
    local owner = self.ranking and self.ranking.isOwner == true
    pcall(function()
        if self.descEntry.setEditable then self.descEntry:setEditable(owner) end
    end)
    self:updateRecruitButton()
    self:updateGoalButtons()
end

function FactionsZ_Window:updateRecruitButton()
    if not self.recruitButton then return end
    local label = self.recruiting
        and txt("UI_FactionsZ_RecruitingOn", "Recrutando: SIM")
        or txt("UI_FactionsZ_RecruitingOff", "Recrutando: NAO")
    self.recruitButton:setTitle(label)
    self.recruitButton:setKind(self.recruiting and "primary" or "neutral")
end

function FactionsZ_Window:onToggleRecruiting()
    self.recruiting = not self.recruiting
    self:updateRecruitButton()
end

function FactionsZ_Window:onSaveProfile()
    local args = {
        desc = self.descEntry:getText() or "",
        msg = self.msgEntry:getText() or "",
        recruiting = self.recruiting == true,
    }
    -- Only the owner's picks count (the server ignores them from an officer).
    if self.ranking and self.ranking.isOwner then
        args.emblem, args.color, args.hue = self.styleE, self.styleC, self.styleH
    end
    self:send("SetProfile", args)
end

function FactionsZ_Window:onInvite()
    local name = self.inviteEntry:getText() or ""
    if name == "" then return end
    if self:send("SendInvite", { target = name, text = "" }) then self.inviteEntry:setText("") end
end

-- ---- data from the server -----------------------------------------------------

function FactionsZ_Window:applyRanking(args)
    self.waiting = false
    self.ranking = args
    self.fetchedAt = nowMs()
    self.rankingRecvMs = self.fetchedAt
    if self.rankList then self.rankList:setItems(args.cards or {}, true) end
    if not self.focusKey and args.mine then self.focusKey = args.mine.key end
    self:refreshTabs()
    self:updateFooter()
end

function FactionsZ_Window:applyFaction(detail)
    if not (detail and detail.card) then return end
    if detail.card.key ~= self.focusKey and not (self.ranking and self.ranking.mine and detail.card.key == self.ranking.mine.key) then
        return
    end
    self.detail = detail
    self.detailRecvMs = nowMs()
    if detail.isMine then self.managedLoaded = true end
    self:applyDetail()
    if self.tab == "manage" then self:fillManage() end
    self:updateFooter()
end

-- The detail only counts while it belongs to the faction being looked at (the
-- manage tab can load the player's own faction while another one is focused).
function FactionsZ_Window:currentDetail()
    local d = self.detail
    if d and d.card and d.card.key == self.focusKey then return d end
    return nil
end

function FactionsZ_Window:applyDetail()
    if not self.memberList then return end
    local d = self:currentDetail()
    self.memberList:setItems(d and d.members or {})
    -- Members can be picked (to appoint officers) only in the owner's own faction.
    self.memberList:setSelectable(d ~= nil and d.isMine == true and d.isOwner == true)
    self.memberList:setSelected(nil)
    self.selectedMember = nil
    local f = self.fl
    local reserve = (d and d.history) and f.histH or 0
    self.memberList:setHeight(self.cardBottom - f.membersY - reserve)
    self:updateFooter()
end

function FactionsZ_Window:applyVault(args)
    self.vault = args
    self.vaultRecvMs = nowMs()
    -- Load the current prize into the controls once (and again after it was changed).
    if not self.prizeSeeded and self.prizeEntries then
        local prize = args.prize
        self.prizeMode = prize and prize.mode or 0
        for i, e in ipairs(self.prizeEntries) do
            e:setText(prize and prize.amounts[i] and tostring(prize.amounts[i]) or "")
        end
        self.prizeSeeded = true
    end
    self:updatePrizeControls()
    self:updateFooter()
end

function FactionsZ_Window:applySeekers(args)
    self.seek = args
    if self.seekList then
        self.seekList:setItems(args.items or {})
        self.seekList:setSelected(nil)
    end
    self.selectedSeek = nil
    self:updateFooter()
end

function FactionsZ_Window:applyMail(args)
    self.mail = args
    local keepId = self.selectedMail and self.selectedMail.id
    self.mailList:setItems(args.items or {})
    self.selectedMail = nil
    if keepId then
        for i, item in ipairs(args.items or {}) do
            if item.id == keepId then self.mailList:setSelected(i, true); self.selectedMail = item end
        end
    end
    -- Opening the tab reads the mail: tell the server and drop the badge.
    if self.tab == "mail" and (args.unread or 0) > 0 then
        self:send("MarkRead", {})
        if FactionsZ.Client then FactionsZ.Client.unread = 0 end
        self:updateBadge()
    end
    self:updateFooter()
end

function FactionsZ_Window:updateBadge()
    if self.tabBar then self.tabBar:setBadge("mail", FactionsZ.Client and FactionsZ.Client.unread or 0) end
end

-- A reply to something the player did: refresh whatever it changed.
local MAIL_CODES = { invite_sent = true, declined = true, mail_deleted = true, invite_accepted_wait = true,
                     invite_accepted_queued = true, applicant_in_faction = true, mail_gone = true,
                     approved_queued = true, applicant_offline = false }

function FactionsZ_Window:onResultReply(args)
    local code = args.code
    if args.ok and (code == "profile_saved") then
        self.fetchedAt = nil
        self.managedLoaded = nil
        local mine = self.ranking and self.ranking.mine
        if mine then self:requestFaction(mine.key) end
        self:requestRanking()
    elseif args.ok and (code == "officer_set" or code == "officer_removed" or code == "goal_set" or code == "goal_off") then
        local mine = self.ranking and self.ranking.mine
        if mine then self:requestFaction(mine.key) end
    elseif args.ok and (code == "prize_set" or code == "prize_off") then
        self.prizeSeeded = false
        self:requestVault()
    elseif args.ok and (code == "deposited" or code == "slot_bought") then
        self.fetchedAt = nil
        self:requestVault()
        self:requestRanking()
    elseif code == "prizes_claimed" or code == "no_prizes" then
        self.fetchedAt = nil
        self:requestRanking()
    elseif args.ok and (code == "seek_posted" or code == "seek_removed") then
        self:requestSeekers()
    elseif args.ok and code == "request_sent" then
        self.fetchedAt = nil
    elseif MAIL_CODES[code] and self.tab == "mail" then
        self:requestMail()
    end
end

function FactionsZ_Window:onMailNoticeReply()
    self:updateBadge()
    if self.tab == "mail" then self:requestMail() end
end

-- A faction event (member in/out, league, badge, officer) just changed the data:
-- mark what the window holds as stale so the next open/refresh fetches it.
function FactionsZ_Window:onFactionNoticeReply()
    self.fetchedAt = nil
    self.managedLoaded = nil
end

-- ---- drawing -----------------------------------------------------------------

function FactionsZ_Window:drawPodium()
    local r = self.ranking
    local cards = r and r.cards or {}
    local gap = GAP
    -- Visual order 2 - 1 - 3 (the winner in the middle, wider and taller).
    local avail = self.cw - gap * 2
    local sideW = math.floor(avail * 0.29)
    local widths = { sideW, avail - sideW * 2, sideW }
    local slots = { 2, 1, 3 }
    local cursor = self.cx
    for col, pos in ipairs(slots) do
        local w3 = widths[col]
        local x = cursor
        cursor = cursor + w3 + gap
        local raise = (pos == 1) and 0 or PODIUM_RAISE
        local y = self.rk.podiumY + raise
        local h = PODIUM_H - raise
        local c = cards[pos]
        local color = MEDAL[pos]
        D.fill(self, x, y, w3, h, "card", "card")
        D.outline(self, x, y, w3, h, "card", c and color or "border")
        local ty = y + GAP
        RZUI.Icons.draw(self, "trophy", x + GAP, ty, 16, c and color or "dim")
        D.text(self, "#" .. pos, x + GAP + 22, ty, c and color or "dim", "body")
        if c then
            local scoreText = tostring(c.score) .. " " .. txt("UI_FactionsZ_Pts", "pts")
            D.text(self, scoreText, x + w3 - GAP, ty, "text", "body", "right")
            ty = ty + T.fontH.body + 4
            D.text(self, D.truncate(c.name, w3 - GAP * 2, "section"), x + GAP, ty, "text", "section")
            ty = ty + T.fontH.section + 4
            -- Crest + [tag] in the faction colour on the left, league emblem on the right.
            local cs = crestSize()
            drawCrest(self, c.style, c.key, x + GAP, ty + math.floor((T.fontH.body - cs) / 2), cs)
            local sub = c.tag and c.tag ~= "" and ("[" .. c.tag .. "]") or ""
            local subX = x + GAP + cs + 4
            local tsz = tierIconSize()
            drawStyledText(self, D.truncate(sub, w3 - GAP * 2 - tsz - 6 - cs - 4, "body"), subX, ty, c.style, c.key, "body")
            drawTier(self, c.tier, x + w3 - GAP - tsz, ty - 1, tsz)
            ty = ty + T.fontH.body + 4
            D.text(self, D.truncate(FactionsZ.membersText(c.memberCount), w3 - GAP * 3 - tsz, "meta"),
                x + GAP, ty, "dim", "meta")
        else
            D.text(self, "-", x + w3 / 2, ty + T.fontH.body + 4, "dim", "section", "center")
        end
    end
end

function FactionsZ_Window:drawBar(x, y, w, frac, color)
    D.rect(self, x, y, w, 6, "hover")
    frac = math.max(0, math.min(1, frac or 0))
    if frac > 0 then D.rect(self, x, y, math.max(2, math.floor(w * frac)), 6, color or "info") end
end

-- Outpost line of the Faction tab: the longest wording that fits, with the
-- accumulated hours always visible (they used to be cut off).
local function outpostText(d, maxW)
    local o = d.outpost
    local hours = FactionsZ.formatHours(o.hours)
    if (o.count or 0) == 0 then
        if (o.hours or 0) <= 0 then return txt("UI_FactionsZ_OutpostNever", "Nenhum outpost") end
        return txt("UI_FactionsZ_OutpostNone", "Sem outposts agora - historico %1", hours)
    end
    local full
    if o.count == 1 then
        full = txt("UI_FactionsZ_OutpostStat1", "%1 outpost - nv %2 - %3 NPCs - %4", o.count, o.levels, o.npcs, hours)
    else
        full = txt("UI_FactionsZ_OutpostStat", "%1 outposts - nv %2 - %3 NPCs - %4", o.count, o.levels, o.npcs, hours)
    end
    if D.textW(full, "meta") <= maxW then return full end
    return txt("UI_FactionsZ_OutpostStatShort", "%1 - nv %2 - %3 NPCs - %4", o.count, o.levels, o.npcs, hours)
end

local HIST_KINDS = {
    joined      = { "UI_FactionsZ_Hist_joined", "%1 entrou" },
    left        = { "UI_FactionsZ_Hist_left", "%1 saiu" },
    promoted    = { "UI_FactionsZ_Hist_promoted", "Subiu para %1" },
    demoted     = { "UI_FactionsZ_Hist_demoted", "Caiu para %1" },
    officer_on  = { "UI_FactionsZ_Hist_officer_on", "%1 virou oficial" },
    officer_off = { "UI_FactionsZ_Hist_officer_off", "%1 deixou de ser oficial" },
    achievement = { "UI_FactionsZ_Hist_achievement", "Conquista: %1" },
    goal_set    = { "UI_FactionsZ_Hist_goal_set", "Meta semanal: %1 zumbis" },
    goal_off    = { "UI_FactionsZ_Hist_goal_off", "Meta semanal removida" },
    goal_done   = { "UI_FactionsZ_Hist_goal_done", "%1 cumpriu a meta semanal" },
    week_end    = { "UI_FactionsZ_Hist_week_end", "Semana encerrada: %1 cumpriram" },
    season      = { "UI_FactionsZ_Hist_season", "Temporada encerrada: %1o lugar" },
    deposit     = { "UI_FactionsZ_Hist_deposit", "%1 depositou %2 no cofre" },
    slot        = { "UI_FactionsZ_Hist_slot", "Vaga comprada: %1 membros" },
    prize_set   = { "UI_FactionsZ_Hist_prize_set", "Premiacao semanal definida: %1" },
    prize_off   = { "UI_FactionsZ_Hist_prize_off", "Premiacao semanal removida" },
    prize_end   = { "UI_FactionsZ_Hist_prize_end", "Premiacao semanal encerrada: sem saldo (%1)" },
    weekly_prize = { "UI_FactionsZ_Hist_weekly_prize", "Destaque da semana: %1" },
}

function FactionsZ_Window:drawFactionTab()
    local d = self:currentDetail()
    local f = self.fl
    local x, w = self.cx, self.cw
    self.achvRects = nil
    if not d then
        local msg = self.focusKey and txt("UI_FactionsZ_Loading", "Carregando...")
            or txt("UI_FactionsZ_PickFaction", "Selecione uma faccao no ranking para ver os detalhes.")
        D.text(self, msg, self.width / 2, self.cardY + math.floor(self.cardH / 2), "dim", "body", "center")
        return
    end
    local c = d.card

    -- Header: crest, name [tag], position and score.
    local hs = T.fontH.section >= 20 and 24 or 16
    drawCrest(self, c.style, c.key, x, f.headerY + math.floor((T.fontH.section - hs) / 2), hs)
    local nameX = x + hs + 6
    local scoreText = "#" .. c.pos .. "  " .. c.score .. " " .. txt("UI_FactionsZ_Pts", "pts")
    D.text(self, scoreText, x + w, f.headerY, MEDAL[c.pos] or "text", "section", "right")
    local nameMax = w - D.textW(scoreText, "section") - 12 - (nameX - x)
    local name = D.truncate(c.name, nameMax, "section")
    D.text(self, name, nameX, f.headerY, "text", "section")
    if c.tag and c.tag ~= "" then
        drawStyledText(self, "[" .. c.tag .. "]", nameX + D.textW(name, "section") + 8, f.headerY + 4, c.style, c.key, "meta")
    end

    -- Sub line: members / online / leader, recruiting badge.
    local recruitW = 0
    if d.recruiting then
        local label = txt("UI_FactionsZ_Recruiting", "Recrutando")
        recruitW = D.textW(label, "meta") + 22
        RZUI.Icons.draw(self, "mail", x + w - recruitW, f.subY - 2, 16, "good")
        D.text(self, label, x + w, f.subY, "good", "meta", "right")
    end
    local info = txt("UI_FactionsZ_CardInfo", "%1 - %2 online - Lider: %3",
        membersLabel(c), c.onlineCount, c.owner or "?")
    D.text(self, D.truncate(info, w - recruitW - 8, "meta"), x, f.subY, "label", "meta")

    -- League strip: emblem, tier name, points and progress to the next tier.
    drawTier(self, c.tier, x, f.leagueY, 32)
    local lx = x + 40
    D.text(self, tierName(c.tier), lx, f.leagueY, "text", "body")
    local leagueLine
    if d.nextMin then
        leagueLine = txt("UI_FactionsZ_LeagueNext", "%1 / %2 pts para %3", c.lp or 0, d.nextMin, tierName((c.tier or 1) + 1))
    else
        leagueLine = txt("UI_FactionsZ_LeagueMax", "%1 pts - liga maxima", c.lp or 0)
    end
    D.text(self, D.truncate(leagueLine, w - 40, "meta"), lx, f.leagueY + T.fontH.body, "label", "meta")
    self:drawBar(lx, f.leagueY + T.fontH.body + T.fontH.meta + 4, w - 40, (c.tierPct or 0) / 100, "info")

    -- Achievements: every badge in a row, earned ones lit (hover for name and text).
    local isz = f.m.achvIcon
    local earned, got = {}, 0
    for _, a in ipairs(d.achv or {}) do earned[a.id] = a.ts; got = got + 1 end
    local total = #FactionsZ.Achievements
    local label = txt("UI_FactionsZ_AchLabel", "Conquistas")
    local labelY = f.achvY + math.floor((f.m.achvH - T.fontH.meta) / 2)
    D.text(self, label, x, labelY, "dim", "meta")
    local countText = got .. "/" .. total
    D.text(self, countText, x + w, labelY, got > 0 and "text" or "dim", "meta", "right")
    local ix = x + D.textW(label, "meta") + GAP * 2
    local room = (x + w) - D.textW(countText, "meta") - GAP * 2 - ix
    local step = math.max(isz, math.min(isz + 8, math.floor(room / total)))
    self.achvRects = {}
    for i, a in ipairs(FactionsZ.Achievements) do
        local ax, ay = ix + (i - 1) * step, f.achvY + 2
        local has = earned[a.id] ~= nil
        RZUI.Icons.draw(self, a.icon, ax, ay, isz, has and "gold" or "dim", has and 1 or 0.35)
        self.achvRects[#self.achvRects + 1] = { x = ax, y = ay, s = isz, id = a.id, ts = earned[a.id] }
    end

    -- Season line: number, time left and the standing of this faction in it.
    local season = d.season
    if season then
        local line = txt("UI_FactionsZ_SeasonLine", "Temporada %1 - termina em %2 - #%3 com %4 pts",
            season.n, leftText(season.leftS, self.detailRecvMs), season.pos or "-", season.score or 0)
        local rightText, rightW = nil, 0
        if #(d.trophies or {}) > 0 then
            rightText = txt("UI_FactionsZ_Trophies", "Titulos: %1", #d.trophies)
            rightW = D.textW(rightText, "meta") + GAP * 2
            D.text(self, rightText, x + w, f.seasonY, "gold", "meta", "right")
        end
        -- The prize rule is a bonus: it goes in only when the whole line still fits.
        if d.isMine and (season.minDays or 0) > 0 then
            local full = line .. " - " .. txt("UI_FactionsZ_SeasonMin", "premio para quem tem %1d+ na faccao", season.minDays)
            if D.textW(full, "meta") <= w - rightW then line = full end
        end
        D.text(self, D.truncate(line, w - rightW, "meta"), x, f.seasonY, "info", "meta")
    end

    -- Weekly goal line: the target, the viewer's own progress (when a member) and
    -- how many members already made it.
    local goal = d.goal
    if goal then
        local label = txt("UI_FactionsZ_GoalLabel", "Meta semanal: %1 zumbis", goal.kills)
        local rightText = txt("UI_FactionsZ_GoalProgress", "%1/%2 cumpriram - %3", goal.done, goal.total,
            leftText(goal.leftS, self.detailRecvMs))
        local rightW = D.textW(rightText, "meta")
        D.text(self, rightText, x + w, f.goalY, "label", "meta", "right")
        local labelW = D.textW(label, "meta")
        D.text(self, D.truncate(label, w - rightW - GAP * 2, "meta"), x, f.goalY, "text", "meta")
        if goal.mine ~= nil then
            local mineText = goal.mine .. "/" .. goal.kills
            local mineW = D.textW(mineText, "meta")
            local barX = x + labelW + GAP * 2
            local barW = (x + w) - rightW - GAP * 3 - mineW - GAP - barX
            if barW >= 40 then
                self:drawBar(barX, f.goalY + math.floor((f.lineH - 6) / 2), barW, math.min(1, goal.mine / goal.kills),
                    goal.mine >= goal.kills and "good" or "info")
                D.text(self, mineText, barX + barW + GAP, f.goalY, goal.mine >= goal.kills and "good" or "text", "meta")
            end
        end
    elseif d.isMine and self.ranking and self.ranking.canManage then
        D.text(self, D.truncate(txt("UI_FactionsZ_GoalHint", "Sem meta semanal - defina em Gerenciar."), w, "meta"),
            x, f.goalY, "dim", "meta")
    end

    -- Description (wrapped to 2 lines).
    local desc = d.desc ~= "" and d.desc or nil
    local lines = wrap(desc or txt("UI_FactionsZ_NoDesc", "Esta faccao ainda nao escreveu uma descricao."), w, "body", f.descLines)
    for i, line in ipairs(lines) do
        D.text(self, line, x, f.descY + (i - 1) * T.fontH.body, desc and "text" or "dim", "body")
    end

    -- Component rows: label, bar (fraction of the leader), raw value. The value
    -- column is as wide as its longest text so nothing is cut.
    local order = { "alive", "outpost", "missions", "kills" }
    local labelW = 0
    for _, id in ipairs(order) do labelW = math.max(labelW, D.textW(compLabel(id), "meta")) end
    labelW = labelW + 12
    local valueCap = math.floor(w * 0.62)
    local values = {
        alive = FactionsZ.formatHours(d.raw.alive),
        outpost = outpostText(d, valueCap),
        missions = tostring(d.raw.missions),
        kills = tostring(d.raw.kills),
    }
    local valueW = 0
    for _, id in ipairs(order) do valueW = math.max(valueW, D.textW(values[id], "meta")) end
    valueW = math.min(valueW, valueCap)
    for i, id in ipairs(order) do
        local ry = f.compY + (i - 1) * f.compRowH
        local ty = ry + math.floor((f.compRowH - T.fontH.meta) / 2)
        D.text(self, compLabel(id), x, ty, "label", "meta")
        local barX = x + labelW
        local barW = w - labelW - valueW - GAP * 2
        self:drawBar(barX, ry + math.floor((f.compRowH - 6) / 2), barW, (c.fracs[id] or 0) / 100)
        D.text(self, D.truncate(values[id], valueW, "meta"), x + w, ty, "text", "meta", "right")
    end

    D.text(self, txt("UI_FactionsZ_MembersLabel", "Membros"), x, f.membersLabelY, "dim", "meta")
    if d.isMine and d.isOwner then
        local hint = txt("UI_FactionsZ_OfficerHint", "Selecione um membro para promover a oficial ou rebaixar")
        local hx = x + D.textW(txt("UI_FactionsZ_MembersLabel", "Membros"), "meta") + GAP * 2
        D.text(self, D.truncate(hint, x + w - hx, "meta"), x + w, f.membersLabelY, "dim", "meta", "right")
    end

    -- History (own faction only).
    if d.history then
        local hy = self.cardBottom - f.histH + 4
        D.text(self, txt("UI_FactionsZ_HistoryLabel", "Historico recente"), x, hy, "dim", "meta")
        if #d.history == 0 then
            D.text(self, txt("UI_FactionsZ_HistoryEmpty", "Nada registrado ainda."), x, hy + T.fontH.meta, "label", "meta")
        end
        for i = 1, math.min(f.histLines, #d.history) do
            local ev = d.history[i]
            local k = HIST_KINDS[ev.kind] or HIST_KINDS.left
            local who = ev.who
            if ev.kind == "promoted" or ev.kind == "demoted" then who = tierNameById(ev.who)
            elseif ev.kind == "achievement" then who = FactionsZ.achName(ev.who)
            elseif ev.kind == "season" then who = tostring(ev.who):match(":(%d+)$") or ev.who
            elseif ev.kind == "prize_set" or ev.kind == "prize_end" then who = FactionsZ.formatMoney(ev.who) end
            local line
            if ev.kind == "deposit" then
                local name, amount = tostring(ev.who):match("^(.-):(%d+)$")
                line = txt(k[1], k[2], name or ev.who, FactionsZ.formatMoney(amount)) .. " - " .. ageText(ev.ts)
            else
                line = txt(k[1], k[2], who) .. " - " .. ageText(ev.ts)
            end
            D.text(self, D.truncate(line, w, "meta"), x, hy + T.fontH.meta * i, "label", "meta")
        end
    end
end

-- Floating caption of the badge under the mouse (drawn in render(), on top of
-- everything, and above the row so the member list never covers it).
function FactionsZ_Window:drawAchievementTip()
    if self.tab ~= "faction" or not self.achvRects then return end
    local mx, my = self:getMouseX(), self:getMouseY()
    local hit
    for _, r in ipairs(self.achvRects) do
        if mx >= r.x and mx <= r.x + r.s and my >= r.y and my <= r.y + r.s then hit = r; break end
    end
    if not hit then return end
    local boxW = 340
    local lines = wrap(FactionsZ.achDesc(hit.id), boxW - GAP * 2, "meta", 2)
    local status = hit.ts and txt("UI_FactionsZ_AchEarned", "Conquistada %1", ageText(hit.ts))
        or txt("UI_FactionsZ_AchLocked", "Ainda nao conquistada")
    local boxH = GAP * 2 + T.fontH.body + 2 + #lines * T.fontH.meta + T.fontH.meta + 2
    local bx = math.max(self.cx, math.min(hit.x - 4, self.cx + self.cw - boxW))
    local by = hit.y - boxH - 4
    if by < self.cardY then by = hit.y + hit.s + 4 end
    D.fill(self, bx, by, boxW, boxH, "card", "btnHover")
    D.outline(self, bx, by, boxW, boxH, "card", hit.ts and "gold" or "border")
    local ty = by + GAP
    D.text(self, D.truncate(FactionsZ.achName(hit.id), boxW - GAP * 2, "body"), bx + GAP, ty, hit.ts and "gold" or "text", "body")
    ty = ty + T.fontH.body + 2
    for _, line in ipairs(lines) do
        D.text(self, line, bx + GAP, ty, "label", "meta")
        ty = ty + T.fontH.meta
    end
    D.text(self, status, bx + GAP, ty + 2, hit.ts and "good" or "dim", "meta")
end

function FactionsZ_Window:drawManageTab()
    local m = self.mg
    local x, w = self.cx, self.cw
    local owner = self.ranking and self.ranking.isOwner == true
    local manages = self.ranking and (self.ranking.canManage or owner)
    D.text(self, txt("UI_FactionsZ_DescLabel", "Descricao publica da faccao"), x, m.descLabelY, "label", "meta")
    D.text(self, txt("UI_FactionsZ_MsgLabel", "Mensagem de recrutamento"), x, m.msgLabelY, "label", "meta")
    D.rect(self, x, m.sepY, w, 1, "border")
    D.text(self, txt("UI_FactionsZ_InviteLabel", "Convidar jogador pelo nome"), x, m.inviteLabelY, "label", "meta")
    local hint = txt("UI_FactionsZ_InviteHint",
        "O jogador recebe o convite na caixa dele. Se aceitar, o jogo envia o convite oficial da faccao. Quem saiu de uma faccao espera 24 h.")
    for i, line in ipairs(wrap(hint, w, "meta", m.hintLines)) do
        D.text(self, line, x, m.hintY + (i - 1) * T.fontH.meta, "dim", "meta")
    end
    if owner then
        D.text(self, txt("UI_FactionsZ_StyleLabel", "Identidade visual: brasao e cor"), x, m.styleLabelY, "label", "meta")
    elseif manages then
        D.text(self, D.truncate(txt("UI_FactionsZ_OfficerManageNote",
            "Oficiais editam so a mensagem de recrutamento e o botao Recrutando."), w, "meta"),
            x, m.styleLabelY, "warn", "meta")
    end
    if manages then
        D.text(self, D.truncate(txt("UI_FactionsZ_GoalManageLabel",
            "Meta semanal de zumbis por membro (a semana comeca ao definir a meta)"), w, "meta"),
            x, m.goalLabelY, "label", "meta")
    end
    if not manages then
        D.text(self, txt("UI_FactionsZ_NotOwner", "Somente o lider ou os oficiais de uma faccao usam esta aba."),
            self.width / 2, self.cardBottom - T.fontH.body, "warn", "body", "center")
    end
end

function FactionsZ_Window:drawAdminTab()
    local a, am = self.admin, self.am
    local x, w = self.cx, self.cw
    local y0 = self.cardY + CARD_PAD
    D.text(self, txt("UI_FactionsZ_AdminTitle", "Administracao - temporadas e premios"), x, y0 + am.title, "text", "section")
    if not a then
        D.text(self, txt("UI_FactionsZ_Loading", "Carregando..."), self.width / 2,
            self.cardY + math.floor(self.cardH / 2), "dim", "body", "center")
        return
    end
    local status
    if a.season then
        status = txt("UI_FactionsZ_AdminStatus", "Temporada %1 - termina em %2", a.season.n, leftText(a.season.leftS, self.adminRecvMs))
    else
        status = txt("UI_FactionsZ_AdminStatusOff", "Temporadas desligadas (duracao 0).")
    end
    local source = a.custom and txt("UI_FactionsZ_AdminCustom", "valores definidos aqui (valem no lugar do Sandbox)")
        or txt("UI_FactionsZ_AdminSandbox", "valores do Sandbox")
    D.text(self, D.truncate(status .. " - " .. source, w, "meta"), x, y0 + am.status, a.custom and "gold" or "info", "meta")

    local colW = math.floor(w / 3)
    local labels = {
        txt("UI_FactionsZ_AdminDays", "Duracao (dias reais, 0 = off)"),
        txt("UI_FactionsZ_AdminMinDays", "Dias minimos na faccao"),
        txt("UI_FactionsZ_AdminTop", "Faccoes premiadas (1-3)"),
    }
    for i, label in ipairs(labels) do
        D.text(self, D.truncate(label, colW - GAP, "meta"), x + (i - 1) * colW, y0 + am.numLabel, "label", "meta")
    end
    for i = 1, 3 do
        D.text(self, txt("UI_FactionsZ_AdminPrize", "Premio do #%1 (itens: Modulo.Item:qtd, separados por virgula)", i),
            x, y0 + am.prize[i].label, "label", "meta")
    end
    local hint = txt("UI_FactionsZ_AdminHint",
        "Exemplo: Base.Money:500,Base.Bandage:5. Vazio = sem premio nesse lugar. Os nomes dos itens sao conferidos no servidor. Salvar vale ja para a temporada em andamento; Padrao volta ao Sandbox; Encerrar agora paga os premios e abre a proxima temporada.")
    for i, line in ipairs(wrap(hint, w, "meta", am.hintLines)) do
        D.text(self, line, x, y0 + am.hint + (i - 1) * T.fontH.meta, "dim", "meta")
    end
end

function FactionsZ_Window:drawVaultTab()
    local v, vm = self.vault, self.vm
    local x, w = self.cx, self.cw
    local y0 = self.cardY + CARD_PAD
    if not v then
        D.text(self, txt("UI_FactionsZ_Loading", "Carregando..."), self.width / 2,
            self.cardY + math.floor(self.cardH / 2), "dim", "body", "center")
        return
    end
    local money = FactionsZ.formatMoney

    D.text(self, txt("UI_FactionsZ_VaultTitle", "Cofre da faccao"), x, y0 + vm.header, "text", "section")
    D.text(self, money(v.balance), x + w, y0 + vm.header, "gold", "section", "right")

    if v.limit then
        local line = txt("UI_FactionsZ_SlotsLine", "Vagas: %1 de %2 ocupadas", v.members, v.slots)
        D.text(self, line, x, y0 + vm.slots, "text", "body")
        D.text(self, txt("UI_FactionsZ_SlotsMax", "maximo %1", v.max), x + w, y0 + vm.slots + 2, "dim", "meta", "right")
        self:drawBar(x, y0 + vm.slotsBar, w, math.min(1, v.members / math.max(1, v.slots)),
            v.members >= v.slots and "warn" or "info")
        local costLine, color
        if not v.canBuy then
            costLine = txt("UI_FactionsZ_SlotsMaxed", "Limite de vagas atingido (%1).", v.slots); color = "dim"
        elseif (v.balance or 0) >= v.cost then
            costLine = txt("UI_FactionsZ_NextSlotReady", "Proxima vaga: %1 - o cofre ja tem o valor.", money(v.cost)); color = "good"
        else
            costLine = txt("UI_FactionsZ_NextSlot", "Proxima vaga: %1 (faltam %2)", money(v.cost), money(v.cost - v.balance)); color = "label"
        end
        D.text(self, D.truncate(costLine, w, "meta"), x, y0 + vm.cost, color, "meta")
    else
        D.text(self, txt("UI_FactionsZ_NoSlotLimit", "Este servidor nao limita os membros da faccao."), x, y0 + vm.slots, "dim", "body")
    end

    D.rect(self, x, y0 + vm.sep, w, 1, "border")
    D.text(self, txt("UI_FactionsZ_DepositLabel", "Depositar dinheiro (notas e macos do inventario)"), x, y0 + vm.depLabel, "label", "meta")
    local hint = txt("UI_FactionsZ_DepositHint", "No inventario: %1 - voce ja depositou: %2", money(v.cash), money(v.mine))
    D.text(self, D.truncate(hint, w, "meta"), x, y0 + vm.depHint, "dim", "meta")

    D.text(self, txt("UI_FactionsZ_DonorsLabel", "Quem mais depositou"), x, y0 + vm.donorLabel, "dim", "meta")
    if #(v.donors or {}) == 0 then
        D.text(self, txt("UI_FactionsZ_NoDonors", "Ninguem depositou ainda."), x, y0 + vm.donors, "label", "meta")
    end
    for i, donor in ipairs(v.donors or {}) do
        local ry = y0 + vm.donors + (i - 1) * (T.fontH.meta + 2)
        D.text(self, D.truncate(i .. ". " .. tostring(donor.name), w - 120, "meta"), x, ry, i == 1 and "gold" or "text", "meta")
        D.text(self, money(donor.total), x + w, ry, "text", "meta", "right")
    end

    -- Weekly contribution prize: what is set, who leads this week, and (managers) the controls.
    D.rect(self, x, y0 + vm.prizeSep, w, 1, "border")
    D.text(self, txt("UI_FactionsZ_PrizeTitle", "Premiacao semanal por contribuicao"), x, y0 + vm.prizeLabel, "label", "meta")
    local prize = v.prize
    if prize then
        D.text(self, txt("UI_FactionsZ_PrizeHeld", "retido no cofre: %1", money(prize.reserved)),
            x + w, y0 + vm.prizeLabel, "gold", "meta", "right")
        local parts = {}
        for place, amount in ipairs(prize.amounts) do parts[#parts + 1] = "#" .. place .. " " .. money(amount) end
        local line = txt("UI_FactionsZ_PrizeActive", "Ativa: %1 - fecha em %2", table.concat(parts, "  "),
            leftText(prize.leftS, self.vaultRecvMs))
        D.text(self, D.truncate(line, w, "meta"), x, y0 + vm.prizeStatus, "good", "meta")
    elseif (v.prizeMax or 0) <= 0 then
        D.text(self, txt("UI_FactionsZ_PrizeOff", "A premiacao semanal esta desligada neste servidor."), x, y0 + vm.prizeStatus, "dim", "meta")
    else
        D.text(self, txt("UI_FactionsZ_PrizeNone", "Nenhuma premiacao semanal definida."), x, y0 + vm.prizeStatus, "dim", "meta")
    end
    local any = false
    for i, row in ipairs(v.weekly or {}) do
        if (row.pct or 0) > 0 then any = true end
        local ry = y0 + vm.weekRows + (i - 1) * (T.fontH.meta + 2)
        local paid = row.prize ~= nil and (row.pct or 0) > 0
        D.text(self, D.truncate(i .. ". " .. tostring(row.name), w - 200, "meta"), x, ry, i == 1 and "gold" or "text", "meta")
        local right = x + w
        if row.prize then
            D.text(self, money(row.prize), right, ry, paid and "gold" or "dim", "meta", "right")
            right = right - D.textW(money(row.prize), "meta") - GAP * 2
        end
        D.text(self, (row.pct or 0) .. "%", right, ry, "text", "meta", "right")
    end
    if not any then
        D.text(self, txt("UI_FactionsZ_WeekNobody", "Ninguem contribuiu ainda nesta semana."), x, y0 + vm.weekRows, "label", "meta")
    end
    if v.canPrize then
        local mode = self.prizeMode or 0
        for i = 1, mode do
            local lx = x + (i - 1) * (self.prizeLabelW + self.prizeEntryW + GAP * 2)
            D.text(self, "#" .. i, lx, y0 + vm.prizeEntries + math.floor((BTN_H - T.fontH.body) / 2), "text", "body")
        end
        D.text(self, D.truncate(txt("UI_FactionsZ_PrizeHint",
            "O valor sai do cofre agora e fica retido ate a semana fechar (maximo %1 por lugar).", money(v.prizeMax)), w, "meta"),
            x, y0 + vm.prizeHint, "dim", "meta")
    end
end

function FactionsZ_Window:drawSeekTab()
    local sk = self.sk
    local hint = txt("UI_FactionsZ_SeekHint",
        "Jogadores sem faccao procurando um grupo. Se a sua faccao recruta, selecione um jogador e convide. Os anuncios somem em 7 dias.")
    for i, line in ipairs(wrap(hint, self.cw, "meta", sk.hintLines)) do
        D.text(self, line, self.cx, sk.hintY + (i - 1) * T.fontH.meta, "dim", "meta")
    end
    if not self.seek then
        D.text(self, txt("UI_FactionsZ_Loading", "Carregando..."), self.width / 2,
            sk.listY + math.floor(self.seekList.height / 2), "dim", "body", "center")
    end
end

function FactionsZ_Window:drawMailTab()
    local ml = self.ml
    local x, w = self.cx, self.cw
    D.fill(self, x, ml.detailY, w, ml.detailH, "card", "content")
    D.outline(self, x, ml.detailY, w, ml.detailH, "card", "border")
    local m = self.selectedMail
    local ty = ml.detailY + GAP
    if not m then
        D.text(self, txt("UI_FactionsZ_MailPick", "Selecione uma mensagem."), x + GAP, ty, "dim", "body")
        return
    end
    D.text(self, D.truncate(self:mailTitle(m), w - GAP * 2, "body"), x + GAP, ty, "text", "body")
    ty = ty + T.fontH.body + 2
    local body = m.text
    if body == nil or body == "" then
        if m.kind == "accepted" then
            body = txt("UI_FactionsZ_Body_accepted", "O lider vai enviar o convite oficial da faccao. Aceite-o na tela do jogo para entrar.")
        elseif m.kind == "declined" then
            body = txt("UI_FactionsZ_Body_declined", "Seu pedido nao foi aceito desta vez.")
        else
            body = txt("UI_FactionsZ_NoMessage", "(sem mensagem)")
        end
    end
    for i, line in ipairs(wrap(body, w - GAP * 2, "body", ml.detailLines - 1)) do
        D.text(self, line, x + GAP, ty + (i - 1) * T.fontH.body, "label", "body")
    end
    local box = m.box == "faction" and txt("UI_FactionsZ_Box_faction", "Caixa da faccao") or txt("UI_FactionsZ_Box_me", "Sua caixa")
    D.text(self, box .. " - " .. ageText(m.ts), x + GAP, ml.detailY + ml.detailH - T.fontH.meta - 4, "dim", "meta")
    if (self.mail and self.mail.cooldownS or 0) > 0 and m.kind == "invite" then
        D.text(self, txt("UI_FactionsZ_Why_cooldown", "Aguarde %1 h para entrar em outra faccao.",
            math.max(1, math.ceil(self.mail.cooldownS / 3600))), x + w - GAP, ml.detailY + ml.detailH - T.fontH.meta - 4,
            "warn", "meta", "right")
    end
end

function FactionsZ_Window:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed or not self.cardY then return end

    D.fill(self, self.cardX, self.cardY, self.cardW, self.cardH, "card", "card")
    D.outline(self, self.cardX, self.cardY, self.cardW, self.cardH, "card", "border")

    local tab = self.tab
    if tab == "ranking" then
        local total = self.ranking and self.ranking.total or 0
        local title = txt("UI_FactionsZ_Top3", "Top 3 do servidor")
        if total > 0 then title = title .. "  -  " .. FactionsZ.factionsText(total) end
        local titleY = self.rk.headerY + math.floor((HELP_W - T.fontH.body) / 2)
        D.text(self, title, self.cx, titleY, "text", "body")
        -- Season banner, to the left of the help button.
        local season = self.ranking and self.ranking.season
        if season then
            local banner = txt("UI_FactionsZ_SeasonBanner", "Temporada %1 - %2", season.n, leftText(season.leftS, self.rankingRecvMs))
            local bx = self.cx + self.cw - HELP_W - GAP
            local room = bx - (self.cx + D.textW(title, "body") + GAP * 2)
            if room > 60 then
                D.text(self, D.truncate(banner, room, "meta"), bx, titleY + 1, "info", "meta", "right")
            end
        end
        self:drawPodium()
        if self.waiting then
            D.text(self, txt("UI_FactionsZ_Loading", "Carregando..."), self.width / 2,
                self.rk.listY + math.floor(self.rankList.height / 2), "dim", "body", "center")
        end
        if self.helpButton and self.ranking then self.helpButton.tooltip = rulesText(self.ranking.weights) end
    elseif tab == "faction" then
        self:drawFactionTab()
    elseif tab == "seek" then
        self:drawSeekTab()
    elseif tab == "vault" then
        self:drawVaultTab()
    elseif tab == "admin" then
        self:drawAdminTab()
    elseif tab == "manage" then
        self:drawManageTab()
    elseif tab == "mail" then
        self:drawMailTab()
    end

    -- Refresh button: the same cooldown the server enforces.
    local ready = (nowMs() - (self.lastSent.RequestRanking or 0)) >= (FactionsZ.COMMAND_COOLDOWN_MS or 500)
    for _, b in ipairs(self.footBtns or {}) do
        if b.actionId == "refresh" and b:getIsVisible() then b:setEnable(ready) end
    end
end

function FactionsZ_Window:render()
    RZUI.Window.render(self)
    if not self.isCollapsed then self:drawAchievementTip() end
end

function FactionsZ_Window:close()
    ISCollapsableWindow.close(self)
    lastWindowX, lastWindowY = self:getX(), self:getY()
end

-- ---- public entry points -----------------------------------------------------

function FactionsZ_Window.open()
    local instance = FactionsZ_Window.instance
    if not instance or not instance.javaObject then
        local x = lastWindowX or math.floor((getCore():getScreenWidth() - windowWidth()) / 2)
        local y = lastWindowY or math.floor((getCore():getScreenHeight() - WIN_H) / 2)
        instance = FactionsZ_Window:new(x, y)
        instance:initialise()
        instance:addToUIManager()
        FactionsZ_Window.instance = instance
    end
    instance:setVisible(true)
    instance:bringToTop()
    instance:requestIfStale()
end

function FactionsZ_Window.toggle()
    local instance = FactionsZ_Window.instance
    if instance and instance.javaObject and instance:getIsVisible() then
        instance:close()
        return
    end
    FactionsZ_Window.open()
end

local function withInstance(fn)
    return function(...)
        local instance = FactionsZ_Window.instance
        if instance and instance.javaObject then return fn(instance, ...) end
    end
end

FactionsZ_Window.onRanking = withInstance(function(w, args) w:applyRanking(args) end)
FactionsZ_Window.onFaction = withInstance(function(w, args) w:applyFaction(args) end)
FactionsZ_Window.onMail = withInstance(function(w, args) w:applyMail(args) end)
FactionsZ_Window.onSeekers = withInstance(function(w, args) w:applySeekers(args) end)
FactionsZ_Window.onVault = withInstance(function(w, args) w:applyVault(args) end)
FactionsZ_Window.onAdmin = withInstance(function(w, args) w:applyAdmin(args) end)
FactionsZ_Window.onFactionNotice = withInstance(function(w) w:onFactionNoticeReply() end)
FactionsZ_Window.onResult = withInstance(function(w, args) w:onResultReply(args) end)
FactionsZ_Window.onMailNotice = withInstance(function(w) w:onMailNoticeReply() end)
FactionsZ_Window.onUnreadChanged = withInstance(function(w) w:updateBadge() end)
