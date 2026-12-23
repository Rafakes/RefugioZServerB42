--[[
    RefugioZChat_Style.lua

    Colours, rounded shapes, the player options and the server tags, in one
    place so the other files only ask questions ("is this a mention?", "what
    colour is this name?").

    RZ_UIKit is a SOFT dependency. Without it the chat still works: straight
    rectangles and the literal colours below (same values as the kit tokens).
    The options do not need the kit: they live in their own section of the
    Mods tab ("Refugio Z - Chat"), built on the game's own PZAPI.ModOptions.
--]]

require "RefugioZChat_Shared"
local M = RefugioZChat

local function kitActive()
    local active = false
    pcall(function()
        local mods = getActivatedMods()
        for i = 0, mods:size() - 1 do
            if mods:get(i) == "RZ_UIKit" then active = true end
        end
    end)
    return active
end

-- Checked BEFORE the require: a failed require flags the mod with [ERRORS]
-- even inside a pcall.
if kitActive() then
    pcall(require, "RZUI/Draw")
    pcall(require, "RZUI/Icons")
end
local Draw   = RZUI and RZUI.Draw
local Icons  = RZUI and RZUI.Icons
local tokens = (RZUI and RZUI.T and RZUI.T.color) or {}

-------------------------------------------------------------------------------
-- Palette: kit token when available, otherwise the same colour spelled out.
-------------------------------------------------------------------------------
local FALLBACK = {
    window    = { r = 0.10, g = 0.10, b = 0.12, a = 0.94 },  -- rzui-lint: ok (reserva sem o kit)
    title     = { r = 0.15, g = 0.15, b = 0.17, a = 0.98 },  -- rzui-lint: ok (reserva sem o kit)
    content   = { r = 0.07, g = 0.07, b = 0.09, a = 0.65 },  -- rzui-lint: ok (reserva sem o kit)
    card      = { r = 0.13, g = 0.13, b = 0.15, a = 0.96 },  -- rzui-lint: ok (reserva sem o kit)
    hover     = { r = 0.20, g = 0.20, b = 0.23, a = 1.00 },  -- rzui-lint: ok (reserva sem o kit)
    border    = { r = 0.28, g = 0.28, b = 0.31, a = 1.00 },  -- rzui-lint: ok (reserva sem o kit)
    text      = { r = 0.94, g = 0.94, b = 0.95, a = 1.00 },  -- rzui-lint: ok (reserva sem o kit)
    label     = { r = 0.72, g = 0.72, b = 0.75, a = 1.00 },  -- rzui-lint: ok (reserva sem o kit)
    accent    = { r = 0.82, g = 0.14, b = 0.18, a = 1.00 },  -- rzui-lint: ok (reserva sem o kit)
    accentHot = { r = 0.95, g = 0.28, b = 0.26, a = 1.00 },  -- rzui-lint: ok (reserva sem o kit)
    warn      = { r = 0.95, g = 0.78, b = 0.25, a = 1.00 },  -- rzui-lint: ok (reserva sem o kit)
    gold      = { r = 1.00, g = 0.84, b = 0.30, a = 1.00 },  -- rzui-lint: ok (reserva sem o kit)
    silver    = { r = 0.82, g = 0.82, b = 0.86, a = 1.00 },  -- rzui-lint: ok (reserva sem o kit)
    bronze    = { r = 0.80, g = 0.55, b = 0.32, a = 1.00 },  -- rzui-lint: ok (reserva sem o kit)
    rarityEpic = { r = 0.72, g = 0.45, b = 0.95, a = 1.00 }, -- rzui-lint: ok (reserva sem o kit)
}
M.THEME = {}
for name, color in pairs(FALLBACK) do M.THEME[name] = tokens[name] or color end

-- One colour per vanilla ChatType, for the thin bar beside each message.
M.CHANNEL_COLOR = {
    say       = M.THEME.text,
    general   = M.THEME.accent,
    shout     = { r = 0.95, g = 0.55, b = 0.25 },  -- rzui-lint: ok (identidade do canal)
    radio     = { r = 0.45, g = 0.65, b = 0.55 },  -- rzui-lint: ok (identidade do canal)
    faction   = { r = 0.80, g = 0.66, b = 0.30 },  -- rzui-lint: ok (identidade do canal)
    safehouse = { r = 0.45, g = 0.65, b = 0.95 },  -- rzui-lint: ok (identidade do canal)
    whisper   = { r = 0.72, g = 0.50, b = 0.90 },  -- rzui-lint: ok (identidade do canal)
    admin     = { r = 0.95, g = 0.35, b = 0.60 },  -- rzui-lint: ok (identidade do canal)
}

-- Exclusive colours the server may hand out (by NAME only: a client never
-- receives raw colour values it would have to trust).
-- Neon on purpose: fully saturated, so no name colour from the hash below
-- (soft, 45% saturation) can ever look like a prize.
M.NEON = {
    first     = { r = 0.224, g = 1.00, b = 0.078, a = 1 },  -- rzui-lint: ok (premio neon do chat: 1o lugar, verde)
    silver    = { r = 0.72, g = 0.94, b = 1.00, a = 1 },  -- rzui-lint: ok (premio neon do chat: 2o lugar)
    bronze    = { r = 1.00, g = 0.50, b = 0.12, a = 1 },  -- rzui-lint: ok (premio neon do chat: 3o lugar)
    supporter = { r = 1.00, g = 0.84, b = 0.04, a = 1 },  -- rzui-lint: ok (premio neon do chat: apoiador, dourado)
    staff     = { r = 1.00, g = 0.07, b = 0.16, a = 1 },  -- rzui-lint: ok (premio neon do chat: staff, vermelho vivo)
}
local PRIZE_COLOR = { gold = "first", silver = "silver", bronze = "bronze", supporter = "supporter", staff = "staff" }

-------------------------------------------------------------------------------
-- Drawing. `alpha` multiplies the alpha the colour already has.
-------------------------------------------------------------------------------
local function colorOf(c) return type(c) == "string" and M.THEME[c] or c end

function M.fill(ui, x, y, w, h, shape, color, alpha)
    local c = colorOf(color)
    if Draw then return Draw.fill(ui, x, y, w, h, shape, c, alpha) end
    if w <= 0 or h <= 0 then return end
    ui:drawRect(x, y, w, h, (c.a or 1) * (alpha or 1), c.r, c.g, c.b)
end

function M.outline(ui, x, y, w, h, shape, color, alpha)
    local c = colorOf(color)
    if Draw then return Draw.outline(ui, x, y, w, h, shape, c, alpha) end
    ui:drawRectBorder(x, y, w, h, (c.a or 1) * (alpha or 1), c.r, c.g, c.b)
end

function M.truncate(text, maxW)
    if Draw then return Draw.truncate(text, maxW, "body") end
    return text
end

-- Kit icon, or false when there is no kit (callers fall back to text).
function M.icon(ui, name, x, y, size, color, alpha)
    if not Icons or not Icons.draw then return false end
    local c = colorOf(color or "text")
    Icons.draw(ui, name, x, y, size, { r = c.r, g = c.g, b = c.b, a = (c.a or 1) * (alpha or 1) })
    return true
end
M.hasIcons = Icons ~= nil

-------------------------------------------------------------------------------
-- Player options: section "Refugio Z - Chat" in the Mods tab. Every getter
-- reads the live value, so Apply takes effect at once. Without PZAPI (tests,
-- very old builds) the defaults are used.
-------------------------------------------------------------------------------
M.OPTIONS_ID = "RefugioZChat"
local page
local defaults = {}

local function ensurePage()
    if page ~= nil then return page end
    page = false
    pcall(function()
        if PZAPI and PZAPI.ModOptions then
            page = PZAPI.ModOptions:getOptions(M.OPTIONS_ID)
                or PZAPI.ModOptions:create(M.OPTIONS_ID, getText("UI_RZChat_Options_Title"))
        end
    end)
    return page
end

local function key(k) return "rzchat_" .. k end

-- Same options, in order, for the chat's gear menu (RefugioZChat_UI.lua).
M.LAYOUT = {}
local function remember(item)
    local sec = M.LAYOUT[#M.LAYOUT]
    if sec then sec.items[#sec.items + 1] = item end
end

local function title(k)
    M.LAYOUT[#M.LAYOUT + 1] = { id = k, items = {} }
    local p = ensurePage()
    if p and p.addTitle then p:addTitle(getText("UI_RZChat_Sec_" .. k)) end
end

local function tick(k, default)
    defaults[k] = default
    remember({ k = k, kind = "tick" })
    local p = ensurePage()
    if p then p:addTickBox(key(k), getText("UI_RZChat_Opt_" .. k), default, getText("UI_RZChat_Opt_" .. k .. "_tip")) end
end

local function combo(k, items, default)
    defaults[k] = default
    remember({ k = k, kind = "combo", items = items })
    local p = ensurePage()
    if p and p.addComboBox then
        local box = p:addComboBox(key(k), getText("UI_RZChat_Opt_" .. k), getText("UI_RZChat_Opt_" .. k .. "_tip"))
        for i, item in ipairs(items) do box:addItem("UI_RZChat_Opt_" .. k .. "_" .. item, i == default) end
    end
end

local function slider(k, min, max, step, default, unit)
    defaults[k] = default
    remember({ k = k, kind = "slider", min = min, max = max, step = step, unit = unit or "" })
    local p = ensurePage()
    if p and p.addSlider then
        p:addSlider(key(k), getText("UI_RZChat_Opt_" .. k), min, max, step, default, getText("UI_RZChat_Opt_" .. k .. "_tip"))
    end
end

local function textbox(k, default)
    defaults[k] = default
    remember({ k = k, kind = "text" })
    local p = ensurePage()
    if p and p.addTextEntry then
        p:addTextEntry(key(k), getText("UI_RZChat_Opt_" .. k), default, getText("UI_RZChat_Opt_" .. k .. "_tip"))
    end
end

--- Live value of option `k` (boolean, number or text).
function M.opt(k)
    local p = ensurePage()
    local o = p and p:getOption(key(k))
    if o then
        local v = o:getValue()
        if v ~= nil then return v end
    end
    return defaults[k]
end
local function flag(k) return function() return M.opt(k) == true end end

--- Changes option `k` from outside the Mods tab (the gear menu) and saves it
--- to the same file the Mods tab uses. Returns false if the option is unknown.
function M.setOpt(k, v)
    local p = ensurePage()
    local o = p and p:getOption(key(k))
    if not o or not o.setValue then return false end
    o:setValue(v)
    pcall(function() PZAPI.ModOptions:save() end)
    return true
end

title("window")
tick("tabs", true)
tick("nick_colors", false)
tick("unread_line", true)
tick("save_muted", true)

title("tabs")
M.HIDEABLE_TABS = { "local", "global", "faccao", "safehouse", "whisper", "admin" }
for _, id in ipairs(M.HIDEABLE_TABS) do tick("tab_" .. id, true) end

title("geral")
M.GERAL_CHANNELS = { "local", "global", "faccao", "safehouse", "whisper" }
for _, id in ipairs(M.GERAL_CHANNELS) do tick("geral_" .. id, true) end

title("mention")
tick("mention", true)
tick("mention_sound", true)
textbox("mention_words", "")

title("bubbles")
tick("bubbles", true)
combo("bubble_size", { "small", "medium", "large" }, 2)
slider("bubble_opacity", 30, 100, 5, 90, "%")
combo("bubble_time", { "short", "normal", "long" }, 2)
tick("bubble_shout", true)
tick("bubble_radio", true)

title("typing")
tick("typing", true)
tick("typing_self", true)

title("tags")
tick("tags", true)
tick("tag_staff", true)
tick("tag_supporter", true)
tick("tag_faction", true)
tick("tag_rank", true)
tick("rank_icons", true)
tick("exclusive_colors", true)

M.tabsOn       = flag("tabs")
M.bubblesOn    = flag("bubbles")
M.typingOn     = flag("typing")       -- dots over OTHER players
M.typingSelfOn = flag("typing_self")  -- your own dots, for you and for others
M.mentionOn    = flag("mention")
M.mentionSound = flag("mention_sound")
M.nameColorsOn = flag("nick_colors")
M.unreadLineOn = flag("unread_line")
M.saveMutedOn  = flag("save_muted")

function M.tabShown(id)
    if id == "geral" then return true end
    return M.opt("tab_" .. id) ~= false
end

-- Does channel `id` also show in Geral? A channel whose own tab is hidden (or
-- all tabs off) always does, or its messages would have nowhere to go.
function M.inGeral(id)
    if not M.tabsOn() or not M.tabShown(id) then return true end
    if id == "admin" then return false end
    return M.opt("geral_" .. id) ~= false
end

local FONTS = { UIFont.Small, UIFont.Medium, UIFont.Large }
function M.bubbleFont(bigger)
    local i = tonumber(M.opt("bubble_size")) or 2
    if bigger then i = i + 1 end
    return FONTS[math.max(1, math.min(3, i))]
end
function M.bubbleAlpha() return (tonumber(M.opt("bubble_opacity")) or 90) / 100 end
function M.bubbleTime()
    local i = tonumber(M.opt("bubble_time")) or 2
    return ({ 0.6, 1, 1.7 })[i] or 1
end

-------------------------------------------------------------------------------
-- Tags from the server: username -> { s = staff, a = supporter, f = faction
-- tag, fr/fg/fb = its colour, r = Top Jogadores position, c = prize colour }.
-------------------------------------------------------------------------------
M.tags = {}
M.tagsVersion = 0

function M.setTags(list)
    local fresh = {}
    for _, t in ipairs(list or {}) do
        if type(t) == "table" and t.u then fresh[t.u] = t end
    end
    M.tags = fresh
    M.tagsVersion = M.tagsVersion + 1
end

-- A string that changes whenever the tag text in front of names would.
function M.prefixSig()
    return table.concat({ tostring(M.tagsVersion), tostring(M.opt("tags")), tostring(M.opt("tag_staff")),
        tostring(M.opt("tag_supporter")), tostring(M.opt("tag_faction")), tostring(M.opt("tag_rank")), tostring(M.opt("rank_icons")) }, ",")
end

--- Segments { text, color } drawn before `name`, in order.
function M.tagSegments(name)
    local t = name and M.tags[name]
    if not t or not M.opt("tags") then return {} end
    local out = {}
    if t.s and M.opt("tag_staff") then out[#out + 1] = { "[" .. getText("UI_RZChat_Tag_staff") .. "]", M.NEON.staff } end
    if t.a and M.opt("tag_supporter") then out[#out + 1] = { "[" .. getText("UI_RZChat_Tag_supporter") .. "]", M.NEON.supporter } end
    if t.f and t.f ~= "" and M.opt("tag_faction") then
        local fc = (t.fr and { r = t.fr, g = t.fg, b = t.fb }) or M.THEME.label
        out[#out + 1] = { "[" .. t.f .. "]", fc }
    end
    if t.r and M.opt("tag_rank") then
        local rc = ({ M.NEON.first, M.NEON.silver, M.NEON.bronze })[t.r] or M.THEME.label
        -- top 3: trophy picture in the chat (RefugioZChat_Log), "#n" elsewhere
        out[#out + 1] = { "#" .. tostring(t.r), rc, rank = (t.r <= 3 and M.opt("rank_icons")) and t.r or nil }
    end
    for _, seg in ipairs(out) do seg[1] = seg[1] .. " " end
    return out
end

--- Trophy of place 1..3 for a line `size` px tall (24 or 48 px art), or nil.
local rankTex = {}
function M.rankTexture(place, size)
    local file = "media/ui/RefugioZChat/rank_" .. tostring(place) .. "_" .. ((size or 0) > 26 and "48" or "24") .. ".png"
    if rankTex[file] == nil then rankTex[file] = getTexture(file) or false end
    return rankTex[file] or nil
end

--- Exclusive colour of `name` (server-given), or nil. Has its own option: the
--- colours stay when the tags before the name are switched off.
function M.prizeColor(name)
    local t = name and M.tags[name]
    if not t or not t.c or not M.opt("exclusive_colors") then return nil end
    local key = PRIZE_COLOR[t.c]
    return key and M.NEON[key] or nil
end

-------------------------------------------------------------------------------
-- One steady colour per player name, so a conversation is easy to follow.
-- Hue comes from the name itself (same name = same colour on every client);
-- reds are skipped so a name never looks like the server's accent. A prize
-- colour from the server wins.
-------------------------------------------------------------------------------
local nameColors = {}

local function hsv(h, s, v)
    local i = math.floor(h / 60) % 6
    local f = h / 60 - math.floor(h / 60)
    local p, q, t = v * (1 - s), v * (1 - f * s), v * (1 - (1 - f) * s)
    if i == 0 then return v, t, p elseif i == 1 then return q, v, p
    elseif i == 2 then return p, v, t elseif i == 3 then return p, q, v
    elseif i == 4 then return t, p, v end
    return v, p, q
end

function M.nameColor(name)
    if not name or name == "" then return M.THEME.label end
    local prize = M.prizeColor(name)
    if prize then return prize end
    if not M.nameColorsOn() then return M.THEME.label end
    local c = nameColors[name]
    if c then return c end
    local hash = 7
    for i = 1, #name do hash = (hash * 31 + name:byte(i)) % 1000003 end
    -- 75..274 (green, cyan, blue, violet): no red (the server's accent), and
    -- no gold, orange or magenta, which belong to the neon prizes above.
    local hue = 75 + hash % 200
    local r, g, b = hsv(hue, 0.45, 0.95)       -- light and soft: readable on the dark window
    c = { r = r, g = g, b = b, a = 1 }
    nameColors[name] = c
    return c
end

-------------------------------------------------------------------------------
-- Does a message call for the local player's attention? A whisper someone
-- sent you always does; any other line does when it has your username, or
-- one of the extra words from the options, as a whole word (any case). Your
-- own lines never do.
-------------------------------------------------------------------------------
local function isWordChar(ch)
    return ch ~= "" and (ch:match("[%w_]") ~= nil or ch:byte() >= 128)
end

local function hasWord(text, word)
    local from = 1
    while true do
        local s, e = text:find(word, from, true)
        if not s then return false end
        if not isWordChar(text:sub(s - 1, s - 1)) and not isWordChar(text:sub(e + 1, e + 1)) then return true end
        from = s + 1
    end
end

local wordsRaw, wordsList = nil, {}
function M.mentionWords()
    local raw = tostring(M.opt("mention_words") or "")
    if raw ~= wordsRaw then
        wordsRaw, wordsList = raw, {}
        for part in raw:gmatch("[^,;]+") do
            local w = part:match("^%s*(.-)%s*$"):lower()
            if #w >= 2 then wordsList[#wordsList + 1] = w end
        end
    end
    return wordsList
end

function M.isMention(author, body, streamName)
    if not M.mentionOn() then return false end
    local me = getSpecificPlayer(0)
    local mine = me and me:getUsername()
    if not mine or mine == "" or author == mine then return false end
    if streamName == "whisper" and author and author ~= "" then return true end
    local text = (body or ""):lower()
    if #mine >= 3 and hasWord(text, mine:lower()) then return true end
    for _, w in ipairs(M.mentionWords()) do
        if hasWord(text, w) then return true end
    end
    return false
end

local lastBeep = 0
function M.beep()
    if not M.mentionSound() then return end
    local now = getTimestampMs()
    if now - lastBeep < 2000 then return end   -- a burst of mentions makes one sound
    lastBeep = now
    pcall(function() getSoundManager():playUISound("UIActivateTab") end)
end

-------------------------------------------------------------------------------
-- Which channel a vanilla ChatType belongs to, as text for the [tag] prefix.
-------------------------------------------------------------------------------
function M.channelLabel(def)
    return getText("UI_RZChat_Tab_" .. def.id)
end

function M.streamLabel(streamName)
    if streamName == "server" then return getText("UI_RZChat_Tag_server") end
    for _, def in ipairs(M.CHANNELS) do
        if def.match and def.match[streamName] then return M.channelLabel(def) end
    end
    return nil
end

return M
