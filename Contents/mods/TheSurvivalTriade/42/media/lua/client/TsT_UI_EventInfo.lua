-- ============================================================
-- TsT_UI_EventInfo.lua - shared, compact body of every event info window
-- (Desafio Global, Torneio de Pesca, Entrega Global, Cacada Global)
-- Mod: The Survival Triade | Build 42
--
-- Every event window used to draw its own tall bordered sections with a
-- Medium heading, 12 px padding and one 28 px row per prize. This module
-- draws the same information as compact cards: an icon beside each heading,
-- the progress first, prizes in a two-column grid and the fine print in the
-- small font. Each function draws one card at `y` and returns the y where the
-- next card starts, so a window's render() is just a list of calls.
--
-- Icons come from RZ_UIKit (RZUI.Icons) when the kit is active; without it the
-- cards are drawn the same way, only without icons.
-- ============================================================

require "TsT_UI_Style"

local S = TsT_Style

TsT_EventInfo = TsT_EventInfo or {}
local E = TsT_EventInfo

-- Layout (grid of 4 px).
E.W = 460          -- window width
E.PAD = 12         -- window side padding (also used by the tab strip)
E.GAP = 8          -- between cards
E.TAB_TOP_GAP = 8
E.TAB_H = 24
local CP = 8       -- card inner padding
local ROW_GAP = 4
local ICON = 16
local ITEM = 24
local BAR_H = 8
local CHIP_GAP = 4

local FONT_HEAD = S.font.title
local FONT_BODY = S.font.body
local FONT_META = S.font.meta

local C = S.c

-- ------------------------------------------------------------ helpers

local fhCache = {}
local function fh(font)
    local h = fhCache[font]
    if h then return h end
    local ok, v = pcall(function() return getTextManager():MeasureStringY(font, "ABCgy") end)
    h = (ok and v and v > 0) and v or 16
    fhCache[font] = h
    return h
end

local function textW(font, s)
    return getTextManager():MeasureStringX(font, tostring(s or ""))
end

function E.wrap(text, font, maxW)
    local lines = {}
    for para in (tostring(text or "") .. "\n"):gmatch("(.-)\n") do
        local cur = nil
        for word in para:gmatch("%S+") do
            local cand = cur and (cur .. " " .. word) or word
            if cur and textW(font, cand) > maxW then
                table.insert(lines, cur)
                cur = word
            else
                cur = cand
            end
        end
        if cur then table.insert(lines, cur) end
    end
    return lines
end

function E.ellipsize(text, font, maxW)
    text = tostring(text or "")
    if textW(font, text) <= maxW then return text end
    while #text > 0 and textW(font, text .. "...") > maxW do
        text = text:sub(1, #text - 1)
        -- never leave half of a UTF-8 character behind
        while #text > 0 and text:byte(#text) >= 128 and text:byte(#text) < 192 do text = text:sub(1, #text - 1) end
        if #text > 0 and text:byte(#text) >= 192 then text = text:sub(1, #text - 1) end
    end
    return text .. "..."
end

function E.duration(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    local d = math.floor(seconds / 86400)
    local h = math.floor((seconds % 86400) / 3600)
    local m = math.floor((seconds % 3600) / 60)
    if d > 0 then return d .. "d " .. h .. "h" end
    if h > 0 then return h .. "h" .. string.format("%02d", m) .. "m" end
    return m .. "m"
end

--- Draws an RZUI icon (kit only). Returns the x offset the text should start at.
local function icon(ui, name, x, y, size, color)
    if not (S.kit and name and RZUI and RZUI.Icons) then return 0 end
    if RZUI.Icons.draw(ui, name, x, y, size, color or C.muted) then return size + 6 end
    return 0
end
E.icon = icon

local function text(ui, s, x, y, color, font)
    ui:drawText(tostring(s or ""), x, y, color.r, color.g, color.b, color.a or 1, font or FONT_BODY)
end

local function textRight(ui, s, x, y, color, font)
    ui:drawTextRight(tostring(s or ""), x, y, color.r, color.g, color.b, color.a or 1, font or FONT_BODY)
end

local function innerBox(ui)
    local x = E.PAD
    local w = ui:getWidth() - E.PAD * 2
    return x, w, x + CP, w - CP * 2
end

local function headH()
    return math.max(ICON, fh(FONT_HEAD))
end

--- Heading row: icon + title (+ optional right-aligned text with its own icon).
local function heading(ui, x, y, w, iconName, title, iconColor, right, rightColor, rightIcon)
    local h = headH()
    local ix = icon(ui, iconName, x, y + math.floor((h - ICON) / 2), ICON, iconColor or C.brand)
    text(ui, title, x + ix, y + math.floor((h - fh(FONT_HEAD)) / 2), C.title, FONT_HEAD)
    if right then
        local rc = rightColor or C.muted
        local rw = textW(FONT_BODY, right)
        local ry = y + math.floor((h - fh(FONT_BODY)) / 2)
        textRight(ui, right, x + w, ry, rc, FONT_BODY)
        if rightIcon then icon(ui, rightIcon, x + w - rw - ICON - 4, y + math.floor((h - ICON) / 2), ICON, rc) end
    end
    return h
end

--- Item display name, with a readable fallback for the zPoints vouchers when the
--- item script is not loaded on this client (it showed "Base.zPointsVoucher500").
function E.itemName(fullType)
    local name = (TsT and TsT.getItemDisplayName and TsT.getItemDisplayName(fullType)) or tostring(fullType)
    if name == fullType or name == nil then
        local pts = tostring(fullType or ""):match("zPointsVoucher(%d+)")
        if pts then return "Voucher " .. pts .. " zPoints" end
        name = tostring(fullType or "?"):gsub("^.-%.", "")
    end
    return name
end

local function itemIcon(ui, fullType, x, y, size)
    local tex = TsT and TsT.getItemIconTexture and TsT.getItemIconTexture(fullType)
    if tex then
        ui:drawTextureScaled(tex, x, y, size, size, 1)
    else
        S.quiet(ui, x, y, size, size)
    end
end

-- ------------------------------------------------------------ layout

--- y where the cards start (under the tab strip).
function E.top(ui)
    return S.titleH(ui) + E.TAB_TOP_GAP + E.TAB_H + E.GAP
end

--- The Informacoes / Ranking tab strip, with icons. Returns info, ranking buttons.
function E.makeTabs(ui, onInfo, onRanking)
    local tabY = S.titleH(ui) + E.TAB_TOP_GAP
    local tabW = math.floor((ui:getWidth() - E.PAD * 2 - E.GAP) / 2)
    local a = S.button(E.PAD, tabY, tabW, E.TAB_H, "Informacoes", ui, onInfo, { icon = "info" })
    a:initialise(); a:instantiate(); ui:addChild(a)
    local b = S.button(E.PAD + tabW + E.GAP, tabY, tabW, E.TAB_H, "Ranking", ui, onRanking, { icon = "trophy" })
    b:initialise(); b:instantiate(); ui:addChild(b)
    return a, b
end

--- Last call of render(): window height follows the content.
function E.finish(ui, y)
    local targetH = y - E.GAP + E.PAD
    if math.abs(ui:getHeight() - targetH) > 1 then ui:setHeight(targetH) end
end

-- ------------------------------------------------------------ cards

--- Progress card.
--- o = { icon, value (main figure, e.g. "365.01 kg"), goal (e.g. "/ 600 kg" or nil),
---       frac (0..1, nil = no bar), completed, timeRemaining (nil = no time limit),
---       note (small muted line), self (e.g. "Voce: 5.20 kg  -  #3 de 12") }
function E.progressCard(ui, y, o)
    local x, w, tx, tw = innerBox(ui)
    local lineH = fh(FONT_BODY)
    local hh = headH()
    local noteLines = o.note and E.wrap(o.note, FONT_META, tw) or {}
    local metaH = fh(FONT_META)
    local h = CP + hh + ROW_GAP + math.max(ICON, lineH)
        + (o.frac and (ROW_GAP + BAR_H) or 0)
        + (o.self and (ROW_GAP + lineH) or 0)
        + (#noteLines > 0 and (ROW_GAP + #noteLines * metaH) or 0)
        + CP
    S.frame(ui, x, y, w, h)

    local ty = y + CP
    local right, rightColor
    if o.completed then
        right, rightColor = "Meta atingida", C.green
    elseif o.timeRemaining then
        right = E.duration(o.timeRemaining)
        rightColor = (o.timeRemaining <= 0) and C.red or ((o.timeRemaining < 3600) and C.orange or C.muted)
    end
    heading(ui, tx, ty, tw, "chart", "PROGRESSO", nil, right, rightColor, o.completed and "check" or "clock")
    ty = ty + hh + ROW_GAP

    local valColor = o.completed and C.green or C.gold
    local rowH = math.max(ICON, lineH)
    local ix = icon(ui, o.icon, tx, ty + math.floor((rowH - ICON) / 2), ICON, valColor)
    local vy = ty + math.floor((rowH - lineH) / 2)
    text(ui, o.value, tx + ix, vy, valColor, FONT_BODY)
    if o.goal then
        text(ui, " " .. o.goal, tx + ix + textW(FONT_BODY, o.value), vy, C.muted, FONT_BODY)
    end
    if o.frac then
        local pct = math.floor(math.max(0, math.min(1, o.frac)) * 100 + 0.5) .. "%"
        textRight(ui, pct, tx + tw, vy, C.muted, FONT_BODY)
    end
    ty = ty + rowH

    if o.frac then
        ty = ty + ROW_GAP
        S.bar(ui, tx, ty, tw, BAR_H, o.frac, o.completed and C.green or C.gold)
        ty = ty + BAR_H
    end
    if o.self then
        ty = ty + ROW_GAP
        local sx = icon(ui, "user", tx, ty + math.floor((lineH - ICON) / 2), ICON, C.muted)
        text(ui, o.self, tx + sx, ty, C.text, FONT_BODY)
        ty = ty + lineH
    end
    if #noteLines > 0 then
        ty = ty + ROW_GAP
        for _, line in ipairs(noteLines) do
            text(ui, line, tx, ty, C.muted, FONT_META)
            ty = ty + metaH
        end
    end
    return y + h + E.GAP
end

--- "Como funciona" card: description, then the reward rule and the requirement,
--- each as an icon-led paragraph.
--- o = { description, reward, requirement }
function E.rulesCard(ui, y, o)
    local x, w, tx, tw = innerBox(ui)
    local lineH = fh(FONT_BODY)
    local hh = headH()
    local indent = (S.kit and RZUI and RZUI.Icons) and (ICON + 6) or 0

    local desc = E.wrap(o.description, FONT_BODY, tw)
    local blocks = {}
    if o.reward and o.reward ~= "" then
        table.insert(blocks, { icon = "gift", color = C.gold, lines = E.wrap(o.reward, FONT_BODY, tw - indent) })
    end
    if o.requirement and o.requirement ~= "" then
        table.insert(blocks, { icon = "crosshair", color = C.accent, lines = E.wrap(o.requirement, FONT_BODY, tw - indent) })
    end

    local h = CP + hh + ROW_GAP + #desc * lineH + CP
    for _, b in ipairs(blocks) do h = h + ROW_GAP + #b.lines * lineH end
    S.frame(ui, x, y, w, h)

    local ty = y + CP
    heading(ui, tx, ty, tw, "info", "COMO FUNCIONA")
    ty = ty + hh + ROW_GAP
    for _, line in ipairs(desc) do
        text(ui, line, tx, ty, C.text, FONT_BODY)
        ty = ty + lineH
    end
    for _, b in ipairs(blocks) do
        ty = ty + ROW_GAP
        icon(ui, b.icon, tx, ty + math.floor((lineH - ICON) / 2), ICON, b.color)
        for _, line in ipairs(b.lines) do
            text(ui, line, tx + indent, ty, C.text, FONT_BODY)
            ty = ty + lineH
        end
    end
    return y + h + E.GAP
end

--- Plain text card with an icon heading (warnings and such).
function E.textCard(ui, y, iconName, title, body, color)
    local x, w, tx, tw = innerBox(ui)
    local lineH = fh(FONT_BODY)
    local hh = headH()
    local lines = E.wrap(body, FONT_BODY, tw)
    local h = CP + hh + ROW_GAP + #lines * lineH + CP
    S.frame(ui, x, y, w, h)
    if color then S.outline(ui, x, y, w, h, color) end
    local ty = y + CP
    heading(ui, tx, ty, tw, iconName, title, color)
    ty = ty + hh + ROW_GAP
    for _, line in ipairs(lines) do
        text(ui, line, tx, ty, color or C.text, FONT_BODY)
        ty = ty + lineH
    end
    return y + h + E.GAP
end

--- Prize grid: two columns of item chips; TOP 3 prizes carry a gold trophy.
function E.rewardsCard(ui, y, items, claimHours, eventWord)
    items = items or {}
    if #items == 0 then return y end
    local x, w, tx, tw = innerBox(ui)
    local hh = headH()
    local metaH = fh(FONT_META)
    local lineH = fh(FONT_BODY)
    local chipH = ITEM + 4
    local colW = math.floor((tw - CHIP_GAP) / 2)
    local rows = math.ceil(#items / 2)
    local hasTop = false
    for _, it in ipairs(items) do if it.top3Only then hasTop = true end end

    local note = "Resgate na aba Evento das missoes, ate " .. tostring(claimHours or 48)
        .. "h apos o fim do " .. (eventWord or "evento") .. "."
    local noteLines = E.wrap(note, FONT_META, tw - ICON - 6)
    local h = CP + hh + ROW_GAP + rows * chipH + (rows - 1) * CHIP_GAP
        + ROW_GAP + #noteLines * metaH + CP
    S.frame(ui, x, y, w, h)

    local ty = y + CP
    heading(ui, tx, ty, tw, "gift", "PREMIOS", C.gold,
        hasTop and "TOP 3" or nil, C.gold, hasTop and "trophy" or nil)
    ty = ty + hh + ROW_GAP

    for i, it in ipairs(items) do
        local col = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        local cx = tx + col * (colW + CHIP_GAP)
        local cy = ty + row * (chipH + CHIP_GAP)
        if it.top3Only then
            S.box(ui, cx, cy, colW, chipH, C.gold, 0.08, 0.55)
        else
            S.quiet(ui, cx, cy, colW, chipH)
        end
        itemIcon(ui, it.type, cx + 2, cy + 2, ITEM)

        local rightW = 6
        local count = tonumber(it.count) or 1
        local countTxt = count > 1 and ("x" .. count) or nil
        local trophy = it.top3Only and S.kit and RZUI and RZUI.Icons
        if trophy then
            icon(ui, "trophy", cx + colW - ICON - 4, cy + math.floor((chipH - ICON) / 2), ICON, C.gold)
            rightW = rightW + ICON + 4
        end
        local ny = cy + math.floor((chipH - lineH) / 2)
        if countTxt then
            textRight(ui, countTxt, cx + colW - rightW, ny, C.muted, FONT_BODY)
            rightW = rightW + textW(FONT_BODY, countTxt) + 4
        end
        local name = E.itemName(it.type)
        if it.top3Only and not trophy then name = name .. " (TOP 3)" end
        local nx = cx + ITEM + 8
        text(ui, E.ellipsize(name, FONT_BODY, cx + colW - rightW - nx), nx, ny,
            it.top3Only and C.gold or C.text, FONT_BODY)
    end
    ty = ty + rows * chipH + (rows - 1) * CHIP_GAP + ROW_GAP

    local ix = icon(ui, "hourglass", tx, ty, ICON, C.muted)
    for _, line in ipairs(noteLines) do
        text(ui, line, tx + ix, ty, C.muted, FONT_META)
        ty = ty + metaH
    end
    return y + h + E.GAP
end

--- Item rows with a right-aligned figure (Entrega Global: requested items).
--- rows = { { type, label, right, color } }
function E.itemRowsCard(ui, y, iconName, title, rows)
    if not rows or #rows == 0 then return y end
    local x, w, tx, tw = innerBox(ui)
    local hh = headH()
    local lineH = fh(FONT_BODY)
    local rowH = ITEM + 4
    local h = CP + hh + ROW_GAP + #rows * rowH + (#rows - 1) * 2 + CP
    S.frame(ui, x, y, w, h)
    local ty = y + CP
    heading(ui, tx, ty, tw, iconName, title)
    ty = ty + hh + ROW_GAP
    for _, r in ipairs(rows) do
        S.row(ui, tx, ty, tw, rowH)
        itemIcon(ui, r.type, tx + 2, ty + 2, ITEM)
        local color = r.color or C.text
        local ny = ty + math.floor((rowH - lineH) / 2)
        local rw = textW(FONT_BODY, r.right or "")
        textRight(ui, r.right or "", tx + tw - 6, ny, color, FONT_BODY)
        local nx = tx + ITEM + 8
        text(ui, E.ellipsize(r.label, FONT_BODY, tx + tw - 6 - rw - 8 - nx), nx, ny, color, FONT_BODY)
        ty = ty + rowH + 2
    end
    return y + h + E.GAP
end

--- Records card: rows = { { icon, label, who, what } } - two lines per record.
function E.recordsCard(ui, y, title, rows)
    if not rows or #rows == 0 then return y end
    local x, w, tx, tw = innerBox(ui)
    local hh = headH()
    local lineH = fh(FONT_BODY)
    local indent = (S.kit and RZUI and RZUI.Icons) and (ICON + 6) or 0
    local h = CP + hh + CP + #rows * (ROW_GAP + lineH * 2)
    S.frame(ui, x, y, w, h)
    local ty = y + CP
    heading(ui, tx, ty, tw, "star", title, C.accent)
    ty = ty + hh
    for _, r in ipairs(rows) do
        ty = ty + ROW_GAP
        icon(ui, r.icon, tx, ty + math.floor((lineH - ICON) / 2), ICON, C.accent)
        local label = tostring(r.label) .. "  "
        text(ui, label, tx + indent, ty, C.muted, FONT_BODY)
        local lx = tx + indent + textW(FONT_BODY, label)
        text(ui, E.ellipsize(r.who, FONT_BODY, tx + tw - lx), lx, ty, C.gold, FONT_BODY)
        ty = ty + lineH
        text(ui, E.ellipsize(r.what, FONT_BODY, tw - indent), tx + indent, ty, C.text, FONT_BODY)
        ty = ty + lineH
    end
    return y + h + E.GAP
end

--- Ranking card.
--- o = { title, icon, rows = { { name, value } }, empty, selfRank, total, selfValue, selfEmpty }
function E.rankingCard(ui, y, o)
    local x, w, tx, tw = innerBox(ui)
    local hh = headH()
    local lineH = fh(FONT_BODY)
    local rowH = math.max(ICON, lineH) + 4
    local rows = o.rows or {}
    local n = math.max(1, #rows)
    local h = CP + hh + ROW_GAP + n * rowH + (n - 1) * 2 + ROW_GAP + 1 + ROW_GAP + rowH + CP
    S.frame(ui, x, y, w, h)

    local ty = y + CP
    heading(ui, tx, ty, tw, o.icon or "trophy", o.title or "RANKING", C.gold)
    ty = ty + hh + ROW_GAP

    local player = getPlayer()
    local me = player and player.getUsername and player:getUsername()
    me = me and string.lower(me) or nil
    local placeColor = { C.gold, C.text, C.muted }
    local posW = math.max(ICON, textW(FONT_BODY, "10.")) + 6

    if #rows == 0 then
        local ix = icon(ui, "hourglass", tx, ty + math.floor((rowH - ICON) / 2), ICON, C.muted)
        text(ui, o.empty or "", tx + ix, ty + math.floor((rowH - lineH) / 2), C.muted, FONT_BODY)
        ty = ty + rowH
    else
        for i, r in ipairs(rows) do
            local isMe = me and me == string.lower(tostring(r.name or ""))
            if isMe then S.selectedRow(ui, tx, ty, tw, rowH) else S.row(ui, tx, ty, tw, rowH) end
            local ny = ty + math.floor((rowH - lineH) / 2)
            local drewTrophy = false
            if i <= 3 then
                drewTrophy = icon(ui, "trophy", tx + 4, ty + math.floor((rowH - ICON) / 2), ICON, placeColor[i]) > 0
            end
            if not drewTrophy then
                textRight(ui, tostring(i) .. ".", tx + posW - 2, ny, C.muted, FONT_BODY)
            end
            local color = isMe and C.gold or C.text
            local vw = textW(FONT_BODY, r.value)
            textRight(ui, r.value, tx + tw - 6, ny, color, FONT_BODY)
            local label = tostring(r.name) .. (isMe and " (voce)" or "")
            text(ui, E.ellipsize(label, FONT_BODY, tw - posW - vw - 18), tx + posW + 4, ny, color, FONT_BODY)
            ty = ty + rowH + 2
        end
        ty = ty - 2
    end

    ty = ty + ROW_GAP
    S.divider(ui, tx, ty, tw)
    ty = ty + 1 + ROW_GAP

    local ny = ty + math.floor((rowH - lineH) / 2)
    local ix = icon(ui, "user", tx + 4, ty + math.floor((rowH - ICON) / 2), ICON, o.selfRank and C.gold or C.muted)
    if o.selfRank then
        local label = "Sua posicao: #" .. tostring(o.selfRank) .. " de " .. tostring(o.total or o.selfRank)
        textRight(ui, o.selfValue or "", tx + tw - 6, ny, C.gold, FONT_BODY)
        text(ui, label, tx + 4 + ix, ny, C.gold, FONT_BODY)
    else
        text(ui, E.ellipsize(o.selfEmpty or "", FONT_BODY, tw - ix - 8), tx + 4 + ix, ny, C.muted, FONT_BODY)
    end
    return y + h + E.GAP
end

return E
