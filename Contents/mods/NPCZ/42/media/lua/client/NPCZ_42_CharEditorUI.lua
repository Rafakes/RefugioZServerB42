-- NPCZ Characters, client: the staff's editor.
--
-- Opened from the NPCs panel ("Personagens"), the ground menu ("NPCZ (admin)
-- > Personagens") or the NPC's own menu ("Editar personagem"). Staff only: the
-- server checks every command again (NPCZ_40_CharServer).
--
-- Left: the library (new, duplicate, delete). Right, one tab each:
--   * Aparencia: name, title, sex, skin, hair, hair colour, beard, outfit,
--     weapon and how they behave (stand or walk, shoot back or never,
--     walkers, immortal);
--   * Falas: the greeting, the idle lines, the thanks after a trade and the
--     goodbye -- one line per row, the NPC picks one;
--   * Dialogo: the conversation. Each part (node) is what the NPC says and
--     up to six answers; an answer leads to another part, to the shop or to
--     the end, may need a story flag ("!flag" = must not have it) and may
--     give one;
--   * Loja: offers -- what the player gets and what they pay (items, cash,
--     tampinhas, zPoints), a limit per player, a stock, a flag needed;
--   * Joias: whether the character buys jewels, what they pay with and the
--     price with and without a diamond (NPCZ_40_Jewels);
--   * No mundo: the map icon (kind, label, who sees it); where the copies
--     stand; put one where I am, take them away, start the story over.
-- "Salvar" sends the whole template (charSave); the server cleans it
-- (NPCZ.Chars.sanitize) and every copy in the world follows it.
--
-- Fields are the game's own (ISTextEntryBox, ISComboBox, ISTickBox: the kit
-- has none yet); frame, lists, tabs and buttons are the RZ_UIKit's.

if isServer() and not isClient() then return end

local UI = NPCZ and NPCZ.RosterUI
if not (RZUI and RZUI.Window and RZUI.Button and RZUI.List and RZUI.TabBar and UI) then return end

require "ISUI/ISTextEntryBox"
require "ISUI/ISComboBox"
require "ISUI/ISTickBox"

NPCZ.CharEditor = NPCZ.CharEditor or {}

local E = NPCZ.CharEditor
local C = NPCZ.Client
local CC = NPCZ.CharClient
local Ch = NPCZ.Chars
local T = RZUI.T
local D = RZUI.Draw

-- ------------------------------------------------------------ constants

local PAD = T.padWindow
local CARD_PAD = T.pad
local GAP = T.space.md
local SMALL_GAP = T.space.xs

local FH_BODY = T.fontH.body
local FH_META = T.fontH.meta
local FH_TITLE = T.fontH.title

local function up4(n) return math.ceil(n / 4) * 4 end
local function buttonW(text, icon) return up4(D.textW(text, "body") + 24 + (icon and 20 or 0)) end

local WIN_W = 1000
local WIN_H = 640
local LIST_W = 240
local BTN_H = math.max(T.btnH, up4(FH_BODY + 10))
local FIELD_H = BTN_H
local LABEL_H = FH_BODY + 2
local ROW_STEP = LABEL_H + FIELD_H + GAP
local ROW_H = math.max(36, up4(FH_BODY + FH_META + 10))
local TAB_H = T.btnH
local LINE_H = FH_BODY + 4
local CHOICE_ROW = FIELD_H + SMALL_GAP

local WANDER_CHOICES = {
    { "Fica parado no lugar", 0 },
    { "Anda bem perto (3 tiles)", 3 },
    { "Anda por perto (6 tiles)", 6 },
    { "Anda pela area (10 tiles)", 10 },
}

local TABS = {
    { id = "look", label = "Aparencia", icon = "user" },
    { id = "lines", label = "Falas", icon = "chat" },
    { id = "talk", label = "Dialogo", icon = "book" },
    { id = "shop", label = "Loja", icon = "coin" },
    { id = "jewels", label = "Joias", icon = "star" },
    { id = "world", label = "No mundo", icon = "map_pin" },
}

local PART_KINDS = { { "-", "" }, { "Item", "item" }, { "Dinheiro ($)", "money" }, { "Tampinhas", "caps" }, { "zPoints", "zpoints" } }
local PAY_LABEL = { money = "Dinheiro ($)", caps = "Tampinhas", zpoints = "zPoints" }

-- ------------------------------------------------------------- helpers

local function me() return getSpecificPlayer and getSpecificPlayer(0) or nil end

-- A list the engine gives (ArrayList) as a Lua list of strings.
local function javaList(list)
    local out = {}
    local size = list and NPCZ.invoke(list, "size") or 0
    for index = 0, (size or 0) - 1 do
        local value = NPCZ.invoke(list, "get", index)
        if value ~= nil then out[#out + 1] = tostring(value) end
    end
    return out
end

local function translated(key, fallback)
    if getText then
        local ok, text = pcall(getText, key)
        if ok and text and text ~= key then return text end
    end
    return fallback
end

local function hairStyles(female)
    local list = {}
    if getAllHairStyles then
        local ok, styles = pcall(getAllHairStyles, female == true)
        if ok then list = javaList(styles) end
    end
    if #list == 0 then
        list = female and { "Bob", "Bun", "PonyTail", "Back", "Kate", "ShortCurly", "CentreParting", "Rachel", "Braids", "Cornrows" }
            or { "Short", "CrewCut", "CentreParting", "FlatTop", "GreasedBack", "Recede", "Messy", "Picard", "Bald", "Cornrows" }
    end
    local out = {}
    for _, id in ipairs(list) do
        if id ~= "" then out[#out + 1] = { translated("IGUI_Hair_" .. id, id), id } end
    end
    return out
end

local function beardStyles()
    local list = {}
    if getAllBeardStyles then
        local ok, styles = pcall(getAllBeardStyles)
        if ok then list = javaList(styles) end
    end
    if #list == 0 then list = { "", "Full", "Long", "Goatee", "Moustache", "Chops" } end
    local out = { { "Sem barba", "" } }
    for _, id in ipairs(list) do
        if id ~= "" then out[#out + 1] = { translated("IGUI_Beard_" .. id, id), id } end
    end
    return out
end

local function outfits(female, filter)
    local list = {}
    if getAllOutfits then
        local ok, names = pcall(getAllOutfits, female == true)
        if ok then list = javaList(names) end
    end
    if #list == 0 then
        list = { "Generic01", "Generic02", "Farmer", "Doctor", "Police", "Priest", "Chef", "ArmyCamoGreen", "Ranger", "Hunter" }
    end
    table.sort(list, function(a, b) return string.lower(a) < string.lower(b) end)
    filter = string.lower(NPCZ.trim(filter or "", 40))
    local out = {}
    for _, name in ipairs(list) do
        if filter == "" or string.find(string.lower(name), filter, 1, true) then out[#out + 1] = { name, name } end
    end
    return out
end

-- A stable text for any value: two equal templates give the same text.
local function signature(value, depth)
    depth = depth or 0
    local kind = type(value)
    if kind ~= "table" then return tostring(value) end
    if depth > 8 then return "{}" end
    local keys = {}
    for key in pairs(value) do
        if key ~= "placed" then keys[#keys + 1] = key end
    end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, key in ipairs(keys) do out[#out + 1] = tostring(key) .. "=" .. signature(value[key], depth + 1) end
    return "{" .. table.concat(out, ",") .. "}"
end

-- ------------------------------------------------------------- fields

local function fillCombo(combo, options, data)
    combo:clear()
    local chosen = nil
    for index, option in ipairs(options) do
        combo:addOptionWithData(option[1], option[2])
        if chosen == nil and option[2] == data then chosen = index end
    end
    combo.selected = chosen or (#options > 0 and 1 or 0)
end

local function comboData(combo)
    if combo == nil or (combo.selected or 0) < 1 then return nil end
    local option = combo.options and combo.options[combo.selected]
    if type(option) == "table" then return option.data end
    return combo:getOptionData(combo.selected)
end

local function selectData(combo, data)
    for index, option in ipairs(combo.options or {}) do
        if type(option) == "table" and option.data == data then
            combo.selected = index
            return true
        end
    end
    return false
end

local function entryText(entry) return entry and tostring(entry:getText() or "") or "" end

-- -------------------------------------------------------------- window

NPCZ_CharEditorWindow = RZUI.Window:derive("NPCZ_CharEditorWindow")

function NPCZ_CharEditorWindow:new(x, y, height)
    local o = RZUI.Window.new(self, x, y, WIN_W, height, "Personagens")
    o.tab = "look"
    o.kids = {}
    o.labels = {}
    o.draft = nil
    o.savedSig = nil
    o.selectedId = nil
    o.nodeIndex = nil
    o.offerIndex = nil
    o.shownLibAt = nil
    return o
end

-- --- building blocks: every child belongs to one tab (or "all")

function NPCZ_CharEditorWindow:keep(tab, child)
    self.kids[tab] = self.kids[tab] or {}
    table.insert(self.kids[tab], child)
    self:addChild(child)
    return child
end

function NPCZ_CharEditorWindow:label(tab, text, x, y, color, font)
    self.labels[tab] = self.labels[tab] or {}
    table.insert(self.labels[tab], { text = text, x = x, y = y, color = color or "label", font = font or "body" })
end

function NPCZ_CharEditorWindow:button(tab, x, y, text, handler, opts, w)
    local b = RZUI.Button:new(x, y, w or buttonW(text, opts and opts.icon), BTN_H, text, self, handler, opts)
    b:initialise()
    b:instantiate()
    return self:keep(tab, b)
end

function NPCZ_CharEditorWindow:entry(tab, x, y, w, h, opts)
    opts = opts or {}
    local e = ISTextEntryBox:new("", x, y, w, h or FIELD_H)
    e.font = T.font.body
    e:initialise()
    e:instantiate()
    if opts.lines then
        e:setMultipleLine(true)
        e:setMaxLines(opts.lines)
        if e.addScrollBars then pcall(e.addScrollBars, e) end
    end
    if opts.numbers and e.setOnlyNumbers then e:setOnlyNumbers(true) end
    if opts.tooltip then e.tooltip = opts.tooltip end
    return self:keep(tab, e)
end

function NPCZ_CharEditorWindow:combo(tab, x, y, w, onChange)
    local c = ISComboBox:new(x, y, w, FIELD_H, self, onChange)
    c:initialise()
    return self:keep(tab, c)
end

function NPCZ_CharEditorWindow:tick(tab, x, y, w, text)
    local t = ISTickBox:new(x, y, w, FIELD_H, "", self, nil)
    t:initialise()
    t:instantiate()
    t:addOption(text)
    return self:keep(tab, t)
end

function NPCZ_CharEditorWindow:makeList(tab, x, y, w, h, renderer, empty, onSelect, onDouble)
    local list = RZUI.List:new(x, y, w, h)
    list:setBackground("content")
    list.rowH = ROW_H
    list:setRowRenderer(renderer)
    list:setEmptyText(empty)
    if onSelect then list:setOnSelect(self, onSelect) end
    if onDouble then list:setOnDoubleClick(self, onDouble) end
    return self:keep(tab, list)
end

-- --- rows

local function twoLines(list, x, y, w, main, meta, tag, tagColor)
    local tagW = tag and (D.textW(tag, "meta") + 12) or 0
    D.text(list, D.truncate(main, w - 20 - tagW, "body"), x + 10, y + 5, "text", "body")
    if tag then D.text(list, tag, x + w - 8, y + 5 + FH_BODY - FH_META, tagColor or "label", "meta", "right") end
    D.text(list, D.truncate(meta or "", w - 20, "meta"), x + 10, y + 5 + FH_BODY + 1, "label", "meta")
end

local function drawCharRow(list, def, index, x, y, w, h)
    local placed = #(def.placed or {})
    twoLines(list, x, y, w, def.name, def.title ~= "" and def.title or "Sobrevivente",
        placed > 0 and (placed .. " no mundo") or nil, "good")
end

local function drawNodeRow(list, node, index, x, y, w, h)
    local window = list.window
    local start = window and window.draft and window.draft.start == node.id
    local preview = string.gsub(tostring(node.text or ""), "\n", " ")
    twoLines(list, x, y, w, node.id, preview ~= "" and preview or "(sem texto)", start and "inicio" or nil, "gold")
end

local function drawOfferRow(list, offer, index, x, y, w, h)
    twoLines(list, x, y, w, Ch.partsText(offer.gives, CC.itemName, "(nada)"),
        "por " .. Ch.partsText(offer.costs, CC.itemName, "gratis"),
        offer.limit and offer.limit > 0 and ("max " .. offer.limit) or nil, "label")
end

local function drawPlacedRow(list, spot, index, x, y, w, h)
    local player = me()
    local meta = tostring(spot.x) .. ", " .. tostring(spot.y) .. (spot.z and spot.z > 0 and (", andar " .. spot.z) or "")
    if player then
        local d = math.floor(math.sqrt(NPCZ.distance2(NPCZ.invoke(player, "getX") or 0, NPCZ.invoke(player, "getY") or 0, spot.x, spot.y)))
        meta = meta .. "   a " .. d .. " m"
    end
    if spot.by then meta = meta .. "   por " .. tostring(spot.by) end
    twoLines(list, x, y, w, tostring(spot.rid), meta, spot.body and "presente" or "longe", spot.body and "good" or "dim")
end

-- ----------------------------------------------------------- layout

function NPCZ_CharEditorWindow:createChildren()
    RZUI.Window.createChildren(self)
    local top = self:titleBarHeight() + PAD
    local bottom = self.height - PAD

    -- Left: the library.
    self.libTitleY = top
    local listY = top + FH_TITLE + SMALL_GAP
    local buttonsY = bottom - BTN_H * 2 - SMALL_GAP
    self.charList = self:makeList("all", PAD, listY, LIST_W, buttonsY - GAP - listY, drawCharRow,
        "Nenhum personagem ainda. Clique em Novo.", NPCZ_CharEditorWindow.onPickChar)
    local half = math.floor((LIST_W - SMALL_GAP) / 2)
    self.newBtn = self:button("all", PAD, buttonsY, "Novo", NPCZ_CharEditorWindow.onNew, { icon = "plus" }, half)
    self.dupBtn = self:button("all", PAD + half + SMALL_GAP, buttonsY, "Duplicar", NPCZ_CharEditorWindow.onDuplicate,
        { icon = "swap" }, LIST_W - half - SMALL_GAP)
    self.delBtn = self:button("all", PAD, buttonsY + BTN_H + SMALL_GAP, "Excluir", NPCZ_CharEditorWindow.onDelete,
        { icon = "trash", kind = "danger" }, LIST_W)

    -- Right: tabs, the card, the save bar.
    local rx = PAD + LIST_W + GAP
    local rw = self.width - rx - PAD
    self.rx, self.rw = rx, rw
    self.tabs = RZUI.TabBar:new(rx, top, rw)
    self.tabs:setTabs(TABS)
    self.tabs:setOnChange(self, NPCZ_CharEditorWindow.onTab)
    self.tabs:initialise()
    self:addChild(self.tabs)
    self.cardY = top + TAB_H
    local barY = bottom - BTN_H
    self.cardH = barY - GAP - self.cardY
    self.barY = barY
    local saveW = buttonW("Salvar", "check")
    self.saveBtn = self:button("all", rx + rw - saveW, barY, "Salvar", NPCZ_CharEditorWindow.onSave,
        { kind = "primary", icon = "check" }, saveW)
    local revertW = buttonW("Descartar", "refresh")
    self.revertBtn = self:button("all", rx + rw - saveW - SMALL_GAP - revertW, barY, "Descartar",
        NPCZ_CharEditorWindow.onRevert, { icon = "refresh" }, revertW)
    self.saveBtn.tooltip = "Salva o personagem. Todos os que estao no mundo mudam junto."
    self.revertBtn.tooltip = "Volta para o que esta salvo."

    local cx, cy, cw, ch = rx + CARD_PAD, self.cardY + CARD_PAD, rw - CARD_PAD * 2, self.cardH - CARD_PAD * 2
    self:buildLook(cx, cy, cw, ch)
    self:buildLines(cx, cy, cw, ch)
    self:buildTalk(cx, cy, cw, ch)
    self:buildShop(cx, cy, cw, ch)
    self:buildJewels(cx, cy, cw, ch)
    self:buildWorld(cx, cy, cw, ch)
    self:showTab("look")
    self:setEditing(false)
end

function NPCZ_CharEditorWindow:buildLook(x, y, w, h)
    local col = math.floor((w - GAP) / 2)
    local x2 = x + col + GAP
    local rowY = function(n) return y + (n - 1) * ROW_STEP end
    local fy = function(n) return rowY(n) + LABEL_H end

    self:label("look", "Nome", x, rowY(1))
    self.nameEntry = self:entry("look", x, fy(1), col)
    self:label("look", "Titulo (aparece abaixo do nome)", x, rowY(2))
    self.titleEntry = self:entry("look", x, fy(2), col)
    self:label("look", "Sexo", x, rowY(3))
    local third = math.floor((col - SMALL_GAP) / 2)
    self.sexCombo = self:combo("look", x, fy(3), third, NPCZ_CharEditorWindow.onSexChanged)
    fillCombo(self.sexCombo, { { "Homem", false }, { "Mulher", true } }, false)
    self:label("look", "Tom de pele", x + third + SMALL_GAP, rowY(3))
    self.skinCombo = self:combo("look", x + third + SMALL_GAP, fy(3), col - third - SMALL_GAP)
    fillCombo(self.skinCombo, { { "1 (mais claro)", 1 }, { "2", 2 }, { "3", 3 }, { "4", 4 }, { "5 (mais escuro)", 5 } }, 1)
    self:label("look", "Cabelo", x, rowY(4))
    self.hairCombo = self:combo("look", x, fy(4), third)
    self:label("look", "Cor do cabelo", x + third + SMALL_GAP, rowY(4))
    self.hairColorCombo = self:combo("look", x + third + SMALL_GAP, fy(4), col - third - SMALL_GAP)
    local colors = { { "Natural (sorteada)", 0 } }
    for index, entry in ipairs(NPCZ.Appearance.HAIR_COLORS) do colors[#colors + 1] = { entry[1], index } end
    fillCombo(self.hairColorCombo, colors, 0)
    self:label("look", "Barba", x, rowY(5))
    self.beardCombo = self:combo("look", x, fy(5), col)
    self.immortalTick = self:tick("look", x, fy(6), col, "Imortal (nao leva dano nem morre)")
    self.immortalTick.tooltip = "Desligado, o personagem pode ser ferido e morto como qualquer NPC."

    -- Right column: clothes, weapon, behaviour.
    self:label("look", "Roupa (conjunto do jogo)", x2, rowY(1))
    local filterW = math.floor(col * 0.38)
    self.outfitFilter = self:entry("look", x2, fy(1), filterW, nil, { tooltip = "Filtrar a lista de roupas" })
    if self.outfitFilter.setPlaceholderText then self.outfitFilter:setPlaceholderText("filtrar...") end
    self.outfitCombo = self:combo("look", x2 + filterW + SMALL_GAP, fy(1), col - filterW - SMALL_GAP)
    self:label("look", "Arma (vazio = desarmado)", x2, rowY(2))
    local handW = buttonW("Da mao", "hand")
    self.weaponEntry = self:entry("look", x2, fy(2), col - handW - SMALL_GAP, nil,
        { tooltip = "Tipo completo, ex.: Base.Shotgun, Base.Pistol, Base.Axe" })
    self:button("look", x2 + col - handW, fy(2), "Da mao", NPCZ_CharEditorWindow.onWeaponFromHand, { icon = "hand" }, handW)
    self:label("look", "Movimento", x2, rowY(3))
    self.wanderCombo = self:combo("look", x2, fy(3), col)
    local wander = {}
    for _, choice in ipairs(WANDER_CHOICES) do wander[#wander + 1] = { choice[1], choice[2] } end
    fillCombo(self.wanderCombo, wander, 0)
    self:label("look", "Se alguem atacar", x2, rowY(4))
    self.reactCombo = self:combo("look", x2, fy(4), col)
    fillCombo(self.reactCombo, { { "Nunca atira em pessoas", "never" }, { "Revida quem atacar", "defend" } }, "never")
    self.zombiesTick = self:tick("look", x2, fy(5), col, "Ataca zumbis por perto (precisa de arma)")
    self:label("look", "Trocar o sexo ou a roupa recria o corpo dos que estao no mundo.", x2, fy(6) + 4, "dim", "meta")
    self.lookHintY = fy(7)
end

function NPCZ_CharEditorWindow:buildLines(x, y, w, h)
    local col = math.floor((w - GAP) / 2)
    local x2 = x + col + GAP
    local bottomRow = FH_META + SMALL_GAP + LABEL_H + FIELD_H
    local boxH = math.floor((h - bottomRow - GAP * 2 - LABEL_H * 2) / 2)
    local lines = math.max(3, math.floor((boxH - 8) / (FH_BODY + 2)))
    local y2 = y + LABEL_H + boxH + GAP
    self:label("lines", "Saudacao (quando alguem chega perto)", x, y)
    self.greetBox = self:entry("lines", x, y + LABEL_H, col, boxH, { lines = lines })
    self:label("lines", "Falas soltas (enquanto ha alguem por perto)", x2, y)
    self.idleBox = self:entry("lines", x2, y + LABEL_H, col, boxH, { lines = lines })
    self:label("lines", "Agradecimento (depois de negociar)", x, y2)
    self.thanksBox = self:entry("lines", x, y2 + LABEL_H, col, boxH, { lines = lines })
    self:label("lines", "Despedida (ao encerrar a conversa)", x2, y2)
    self.byeBox = self:entry("lines", x2, y2 + LABEL_H, col, boxH, { lines = lines })
    local y3 = y2 + LABEL_H + boxH + GAP
    self:label("lines", "Uma fala por linha; o NPC sorteia uma. Ate " .. Ch.LINES_MAX .. " falas de "
        .. Ch.LINE_MAX .. " letras. Acentos viram letras simples.", x, y3, "dim", "meta")
    local y4 = y3 + FH_META + SMALL_GAP
    self:label("lines", "Intervalo das falas soltas (segundos)", x, y4)
    self.idleEvery = self:entry("lines", x, y4 + LABEL_H, math.floor(col / 2), nil, { numbers = true,
        tooltip = "De " .. Ch.IDLE_MIN_S .. " a " .. Ch.IDLE_MAX_S .. " segundos." })
    self:label("lines", "Tom do balao", x2, y4)
    self.toneCombo = self:combo("lines", x2, y4 + LABEL_H, math.floor(col / 2))
    local tones = {}
    for _, tone in ipairs(Ch.TONES) do tones[#tones + 1] = { Ch.TONE_LABEL[tone], tone } end
    fillCombo(self.toneCombo, tones, "calm")
end

function NPCZ_CharEditorWindow:buildTalk(x, y, w, h)
    local listW = 200
    local buttonsH = BTN_H * 2 + SMALL_GAP
    self:label("talk", "Trechos", x, y, "text", "body")
    self.nodeList = self:makeList("talk", x, y + LABEL_H, listW, h - LABEL_H - GAP - buttonsH, drawNodeRow,
        "Sem conversa: o NPC so cumprimenta e mostra a loja.", NPCZ_CharEditorWindow.onPickNode)
    self.nodeList.window = self
    local by = y + h - buttonsH
    local half = math.floor((listW - SMALL_GAP) / 2)
    self.nodeAddBtn = self:button("talk", x, by, "Trecho", NPCZ_CharEditorWindow.onAddNode, { icon = "plus" }, half)
    self.nodeDelBtn = self:button("talk", x + half + SMALL_GAP, by, "Excluir", NPCZ_CharEditorWindow.onDelNode,
        { icon = "trash", kind = "danger" }, listW - half - SMALL_GAP)
    self.nodeStartBtn = self:button("talk", x, by + BTN_H + SMALL_GAP, "Comecar por este", NPCZ_CharEditorWindow.onStartNode,
        { icon = "star" }, listW)

    local ex = x + listW + GAP
    local ew = w - listW - GAP
    self.nodeEditX = ex
    self:label("talk", "ID do trecho", ex, y)
    self.nodeIdEntry = self:entry("talk", ex, y + LABEL_H, math.floor(ew * 0.4), nil,
        { tooltip = "Nome curto, sem espaco (ex.: ponte, segredo_2). As respostas apontam para ele." })
    local textY = y + LABEL_H + FIELD_H + GAP
    self:label("talk", "O que o NPC diz", ex, textY)
    local textH = 5 * (FH_BODY + 2) + 10
    self.nodeText = self:entry("talk", ex, textY + LABEL_H, ew, textH, { lines = 14 })
    local cy = textY + LABEL_H + textH + GAP
    local goW = math.floor(ew * 0.24)
    local flagW = math.floor(ew * 0.16)
    local textW = ew - goW - flagW * 2 - SMALL_GAP * 3
    self.choiceCols = { text = ex, go = ex + textW + SMALL_GAP, need = ex + textW + goW + SMALL_GAP * 2,
        set = ex + textW + goW + flagW + SMALL_GAP * 3 }
    self:label("talk", "Respostas do jogador", ex, cy)
    self:label("talk", "Leva para", self.choiceCols.go, cy)
    self:label("talk", "Requer", self.choiceCols.need, cy)
    self:label("talk", "Da marca", self.choiceCols.set, cy)
    self.choiceRows = {}
    local ry = cy + LABEL_H
    for index = 1, Ch.CHOICES_MAX do
        local row = {}
        row.text = self:entry("talk", self.choiceCols.text, ry, textW)
        row.go = self:combo("talk", self.choiceCols.go, ry, goW)
        row.need = self:entry("talk", self.choiceCols.need, ry, flagW, nil,
            { tooltip = "Marca que o jogador precisa ter para ver esta resposta. Com ! na frente: precisa NAO ter." })
        row.set = self:entry("talk", self.choiceCols.set, ry, flagW, nil,
            { tooltip = "Marca que o jogador ganha ao escolher (guardada por jogador)." })
        self.choiceRows[index] = row
        ry = ry + CHOICE_ROW
    end
    self:label("talk", "Resposta vazia nao aparece. Marcas: letras, numeros e _. Elas ficam salvas por jogador.",
        ex, ry + SMALL_GAP, "dim", "meta")
end

function NPCZ_CharEditorWindow:buildShop(x, y, w, h)
    local listW = 230
    self:label("shop", "Nome da loja (aba do jogador)", x, y)
    self.shopTitle = self:entry("shop", x, y + LABEL_H, listW)
    local ly = y + LABEL_H + FIELD_H + GAP
    local buttonsH = BTN_H
    self.offerList = self:makeList("shop", x, ly, listW, y + h - ly - GAP - buttonsH, drawOfferRow,
        "Sem ofertas.", NPCZ_CharEditorWindow.onPickOffer)
    local half = math.floor((listW - SMALL_GAP) / 2)
    self.offerAddBtn = self:button("shop", x, y + h - BTN_H, "Oferta", NPCZ_CharEditorWindow.onAddOffer, { icon = "plus" }, half)
    self.offerDelBtn = self:button("shop", x + half + SMALL_GAP, y + h - BTN_H, "Excluir", NPCZ_CharEditorWindow.onDelOffer,
        { icon = "trash", kind = "danger" }, listW - half - SMALL_GAP)

    local ex = x + listW + GAP
    local ew = w - listW - GAP
    local kindW = 108
    local nW = 52
    local handW = buttonW("", "hand") + 4
    local typeW = math.floor((ew - kindW - nW - handW - SMALL_GAP * 4) * 0.5)
    self.partCols = { kind = ex, t = ex + kindW + SMALL_GAP, hand = ex + kindW + SMALL_GAP + typeW + SMALL_GAP,
        n = ex + kindW + typeW + handW + SMALL_GAP * 3 }
    self.partNameX = self.partCols.n + nW + SMALL_GAP
    self.partNameW = ex + ew - self.partNameX
    self.partRows = {}
    local ry = y
    for _, side in ipairs({ "gives", "costs" }) do
        self:label("shop", side == "gives" and "O jogador recebe" or "O jogador paga (vazio = gratis)", ex, ry, "text", "body")
        ry = ry + LABEL_H
        self.partRows[side] = {}
        for index = 1, Ch.PARTS_MAX do
            local row = { y = ry }
            row.kind = self:combo("shop", self.partCols.kind, ry, kindW)
            local kinds = {}
            for _, kind in ipairs(PART_KINDS) do kinds[#kinds + 1] = { kind[1], kind[2] } end
            fillCombo(row.kind, kinds, "")
            row.t = self:entry("shop", self.partCols.t, ry, typeW, nil, { tooltip = "Tipo completo do item, ex.: Base.Axe" })
            row.hand = self:button("shop", self.partCols.hand, ry, "", function() self:onPartFromHand(side, index) end,
                { icon = "hand", kind = "ghost" }, handW)
            row.hand.tooltip = "Usar o item que esta na sua mao"
            row.n = self:entry("shop", self.partCols.n, ry, nW, nil, { numbers = true, tooltip = "Quantidade" })
            self.partRows[side][index] = row
            ry = ry + CHOICE_ROW
        end
        ry = ry + GAP
    end
    local third = math.floor((ew - SMALL_GAP * 2) / 3)
    self:label("shop", "Limite por jogador", ex, ry)
    self.offerLimit = self:entry("shop", ex, ry + LABEL_H, third, nil, { numbers = true, tooltip = "0 = sem limite" })
    self:label("shop", "Estoque total", ex + third + SMALL_GAP, ry)
    self.offerStock = self:entry("shop", ex + third + SMALL_GAP, ry + LABEL_H, third, nil,
        { numbers = true, tooltip = "Vazio = sem fim. Vale para todos os jogadores e todas as copias." })
    self:label("shop", "Requer marca", ex + (third + SMALL_GAP) * 2, ry)
    self.offerNeed = self:entry("shop", ex + (third + SMALL_GAP) * 2, ry + LABEL_H, third, nil,
        { tooltip = "Marca da historia que o jogador precisa ter (! = nao pode ter)." })
    self.shopNoteY = ry + LABEL_H + FIELD_H + GAP
    self.shopEditX = ex
    self.shopEditW = ew
end

function NPCZ_CharEditorWindow:buildJewels(x, y, w, h)
    self.jewelTick = self:tick("jewels", x, y, w, "Este personagem compra joias")
    self.jewelTick.tooltip = "Ligado, a loja dele ganha a linha 'Vender suas joias' (mesmo sem nenhuma oferta)."
    local col = math.floor((w - GAP * 2) / 3)
    local ry = y + FIELD_H + GAP
    self:label("jewels", "Paga em", x, ry)
    self.jewelPay = self:combo("jewels", x, ry + LABEL_H, col)
    local pays = {}
    for _, kind in ipairs(Ch.JEWEL_PAY) do pays[#pays + 1] = { PAY_LABEL[kind], kind } end
    fillCombo(self.jewelPay, pays, "money")
    local priceTip = "De 0 a " .. Ch.JEWEL_PRICE_MAX .. ". 0 = nao compra esse grupo."
    self:label("jewels", "Preco: joia com diamante", x + col + GAP, ry)
    self.jewelDiamond = self:entry("jewels", x + col + GAP, ry + LABEL_H, col, nil, { numbers = true, tooltip = priceTip })
    self:label("jewels", "Preco: as outras joias", x + (col + GAP) * 2, ry)
    self.jewelNormal = self:entry("jewels", x + (col + GAP) * 2, ry + LABEL_H, col, nil, { numbers = true, tooltip = priceTip })
    ry = ry + ROW_STEP + SMALL_GAP
    self.jewelSummaryY = ry
    ry = ry + LINE_H * 2 + GAP
    local lines = {
        { "O que entra na lista", "text", "body" },
        { "Com diamante (" .. Ch.JEWEL_COUNT.diamond .. " itens): aneis, brincos, colares, piercings e o diamante solto.", "label" },
        { "Outras (" .. Ch.JEWEL_COUNT.normal .. " itens): aneis, brincos, colares, piercings, pulseiras e as pedras soltas.", "label" },
        { "Ficam de fora: relogios, pecas de osso, dente ou caveira, plaquinhas, pulseira da amizade,", "dim" },
        { "medalhao e gravatas. Joias de outros mods tambem nao entram.", "dim" },
        { "O jogador vende tudo de uma vez (ate " .. Ch.JEWEL_BATCH .. " por venda). Joia vestida, na mao,", "dim" },
        { "no cinto ou favorita nunca e levada. Sem limite por jogador nem estoque.", "dim" },
    }
    for _, line in ipairs(lines) do
        local font = line[3] or "meta"
        self:label("jewels", line[1], x, ry, line[2], font)
        ry = ry + (font == "body" and LINE_H or (FH_META + SMALL_GAP))
    end
    self.jewelX, self.jewelW = x, w
end

function NPCZ_CharEditorWindow:buildWorld(x, y, w, h)
    -- The map icon, like the outposts' (NPCZ_43_CharMap).
    local third = math.floor((w - GAP * 2) / 3)
    self:label("world", "Icone no mapa", x, y)
    self.mapIconCombo = self:combo("world", x, y + LABEL_H, third)
    local icons = { { "Sem icone", "" } }
    for _, icon in ipairs(Ch.MAP_ICONS) do icons[#icons + 1] = { icon.label, icon.id } end
    fillCombo(self.mapIconCombo, icons, "")
    self:label("world", "Nome no mapa (vazio = o nome)", x + third + GAP, y)
    self.mapLabelEntry = self:entry("world", x + third + GAP, y + LABEL_H, third, nil,
        { tooltip = "O que aparece ao lado do icone. Ex.: Capela de Celeste." })
    self:label("world", "Quem ve o icone", x + (third + GAP) * 2, y)
    self.mapWhoCombo = self:combo("world", x + (third + GAP) * 2, y + LABEL_H, w - (third + GAP) * 2)
    fillCombo(self.mapWhoCombo, { { "Todos os jogadores", "all" }, { "So a staff", "staff" } }, "all")
    y = y + LABEL_H + FIELD_H + GAP
    h = h - LABEL_H - FIELD_H - GAP

    self:label("world", "Copias deste personagem no mundo", x, y, "text", "body")
    local by = y + h - BTN_H
    self.placedList = self:makeList("world", x, y + LABEL_H, w, by - GAP - FH_META - SMALL_GAP - y - LABEL_H, drawPlacedRow,
        "Nenhuma copia no mundo. Use \"Colocar onde estou\" ou o menu do chao (NPCZ (admin) > Personagens).")
    self.worldNoteY = by - GAP - FH_META
    local bx = x
    self.placeBtn = self:button("world", bx, by, "Colocar onde estou", NPCZ_CharEditorWindow.onPlaceHere, { icon = "map_pin" })
    bx = bx + self.placeBtn.width + SMALL_GAP
    self.unplaceBtn = self:button("world", bx, by, "Remover", NPCZ_CharEditorWindow.onUnplace, { icon = "close", kind = "danger" })
    bx = bx + self.unplaceBtn.width + SMALL_GAP
    self.unplaceAllBtn = self:button("world", bx, by, "Remover todos", NPCZ_CharEditorWindow.onUnplaceAll,
        { icon = "trash", kind = "danger" })
    local resetW = buttonW("Zerar historia", "refresh")
    self.resetBtn = self:button("world", x + w - resetW, by, "Zerar historia", NPCZ_CharEditorWindow.onResetStory,
        { icon = "refresh", kind = "danger" }, resetW)
    self.resetBtn.tooltip = "Apaga as marcas da historia e os limites da loja deste personagem para todos os jogadores."
end

-- ----------------------------------------------------------- tabs

function NPCZ_CharEditorWindow:onTab(id) self:showTab(id) end

function NPCZ_CharEditorWindow:showTab(id)
    self:commitSub()
    self.tab = id
    for tab, list in pairs(self.kids) do
        if tab ~= "all" then
            for _, child in ipairs(list) do child:setVisible(tab == id and self.draft ~= nil) end
        end
    end
    self.tabs:setActive(id, true)
end

function NPCZ_CharEditorWindow:setEditing(on)
    for _, child in ipairs(self.kids.all or {}) do
        if child == self.saveBtn or child == self.revertBtn or child == self.dupBtn or child == self.delBtn then
            child:setEnable(on)
        end
    end
    self:showTab(self.tab)
end

-- ------------------------------------------------------ draft in / out

function NPCZ_CharEditorWindow:fillLookCombos(female, def)
    fillCombo(self.hairCombo, hairStyles(female), def and def.hair or nil)
    if female then
        fillCombo(self.beardCombo, { { "Sem barba", "" } }, "")
    else
        fillCombo(self.beardCombo, beardStyles(), def and def.beard or "")
    end
    self:fillOutfits(female, def and def.outfit or comboData(self.outfitCombo))
end

function NPCZ_CharEditorWindow:fillOutfits(female, current)
    local options = outfits(female, entryText(self.outfitFilter))
    -- The one the template wears stays in the list, filter or not.
    local found = false
    for _, option in ipairs(options) do if option[2] == current then found = true end end
    if current and current ~= "" and not found then table.insert(options, 1, { current, current }) end
    fillCombo(self.outfitCombo, options, current)
end

function NPCZ_CharEditorWindow:load(def)
    self.draft = NPCZ.deepCopy(def)
    self.draft.placed = nil
    self.selectedId = def.id
    local d = self.draft
    self.nameEntry:setText(d.name or "")
    self.titleEntry:setText(d.title or "")
    selectData(self.sexCombo, d.female == true)
    selectData(self.skinCombo, d.skin or 1)
    self:fillLookCombos(d.female == true, d)
    selectData(self.hairColorCombo, d.hairColor or 0)
    self.weaponEntry:setText(d.weapon or "")
    if not selectData(self.wanderCombo, d.wander or 0) then
        self.wanderCombo:addOptionWithData("Anda (" .. tostring(d.wander) .. " tiles)", d.wander)
        selectData(self.wanderCombo, d.wander)
    end
    selectData(self.reactCombo, d.react or "never")
    self.zombiesTick:setSelected(1, d.zombies == true)
    self.immortalTick:setSelected(1, d.immortal ~= false)
    selectData(self.mapIconCombo, d.mapIcon or "")
    self.mapLabelEntry:setText(d.mapLabel or "")
    selectData(self.mapWhoCombo, d.mapWho or "all")

    self.greetBox:setText(Ch.linesToText(d.greet))
    self.idleBox:setText(Ch.linesToText(d.idle))
    self.thanksBox:setText(Ch.linesToText(d.thanks))
    self.byeBox:setText(Ch.linesToText(d.bye))
    self.idleEvery:setText(tostring(d.idleEvery or Ch.IDLE_DEFAULT_S))
    selectData(self.toneCombo, d.tone or "calm")

    d.nodes = d.nodes or {}
    d.shop = d.shop or { title = "", offers = {} }
    d.shop.offers = d.shop.offers or {}
    self.shopTitle:setText(d.shop.title or "")
    d.shop.jewels = Ch.cleanJewels(d.shop.jewels)
    self.jewelTick:setSelected(1, d.shop.jewels.on)
    selectData(self.jewelPay, d.shop.jewels.pay)
    self.jewelDiamond:setText(tostring(d.shop.jewels.diamond))
    self.jewelNormal:setText(tostring(d.shop.jewels.normal))
    self.nodeIndex = nil
    self.offerIndex = nil
    self:refreshNodes(#d.nodes > 0 and 1 or nil)
    self:refreshOffers(#d.shop.offers > 0 and 1 or nil)
    self.savedSig = signature(Ch.sanitize(self:collect(), d.id))
    self:setEditing(true)
end

-- What the fields say, into the draft (the open node and offer included).
function NPCZ_CharEditorWindow:collect()
    local d = self.draft
    if d == nil then return nil end
    self:commitSub()
    d.name = entryText(self.nameEntry)
    d.title = entryText(self.titleEntry)
    d.female = comboData(self.sexCombo) == true
    d.skin = comboData(self.skinCombo) or 1
    d.hair = comboData(self.hairCombo) or d.hair
    d.hairColor = comboData(self.hairColorCombo) or 0
    d.beard = d.female and "" or (comboData(self.beardCombo) or "")
    d.outfit = comboData(self.outfitCombo) or d.outfit
    d.weapon = NPCZ.trim(entryText(self.weaponEntry), 96)
    d.wander = comboData(self.wanderCombo) or 0
    d.react = comboData(self.reactCombo) or "never"
    d.zombies = self.zombiesTick:isSelected(1) == true
    d.immortal = self.immortalTick:isSelected(1) == true
    d.mapIcon = comboData(self.mapIconCombo) or ""
    d.mapLabel = entryText(self.mapLabelEntry)
    d.mapWho = comboData(self.mapWhoCombo) or "all"
    d.greet = Ch.cleanLines(entryText(self.greetBox))
    d.idle = Ch.cleanLines(entryText(self.idleBox))
    d.thanks = Ch.cleanLines(entryText(self.thanksBox))
    d.bye = Ch.cleanLines(entryText(self.byeBox))
    d.idleEvery = tonumber(entryText(self.idleEvery)) or Ch.IDLE_DEFAULT_S
    d.tone = comboData(self.toneCombo) or "calm"
    d.shop.title = entryText(self.shopTitle)
    d.shop.jewels = self:readJewels()
    return d
end

-- The "Joias" tab as the template keeps it.
function NPCZ_CharEditorWindow:readJewels()
    return Ch.cleanJewels({
        on = self.jewelTick:isSelected(1) == true,
        pay = comboData(self.jewelPay),
        diamond = tonumber(entryText(self.jewelDiamond)),
        normal = tonumber(entryText(self.jewelNormal)),
    })
end

-- The open node and offer, back into the draft.
function NPCZ_CharEditorWindow:commitSub()
    if self.draft == nil then return end
    self:commitNode()
    self:commitOffer()
end

-- ------------------------------------------------------------- nodes

local function goOptions(nodes)
    local out = {}
    for _, node in ipairs(nodes) do out[#out + 1] = { "> " .. node.id, node.id } end
    out[#out + 1] = { "Abrir a loja", Ch.GO_SHOP }
    out[#out + 1] = { "Encerrar conversa", Ch.GO_END }
    for _, window in ipairs(Ch.WINDOWS) do out[#out + 1] = { "Abrir: " .. window.label, Ch.GO_OPEN .. window.id } end
    return out
end

function NPCZ_CharEditorWindow:refreshNodes(select)
    local nodes = self.draft and self.draft.nodes or {}
    self.nodeList:setItems(nodes, true)
    if select then
        self.nodeList:setSelected(select, true)
        self:loadNode(select)
    elseif self.nodeIndex and nodes[self.nodeIndex] then
        self.nodeList:setSelected(self.nodeIndex, true)
    else
        self:loadNode(nil)
    end
end

function NPCZ_CharEditorWindow:loadNode(index)
    local node = index and self.draft and self.draft.nodes[index] or nil
    self.nodeIndex = node and index or nil
    local options = goOptions(self.draft and self.draft.nodes or {})
    self.nodeIdEntry:setText(node and node.id or "")
    self.nodeText:setText(node and node.text or "")
    for i, row in ipairs(self.choiceRows) do
        local choice = node and node.choices and node.choices[i] or nil
        row.text:setText(choice and choice.text or "")
        fillCombo(row.go, options, choice and choice.go or Ch.GO_END)
        row.need:setText(choice and choice.need or "")
        row.set:setText(choice and choice.set or "")
    end
    local on = node ~= nil
    for _, child in ipairs({ self.nodeIdEntry, self.nodeText }) do child:setEditable(on) end
end

function NPCZ_CharEditorWindow:commitNode()
    local node = self.nodeIndex and self.draft and self.draft.nodes[self.nodeIndex] or nil
    if node == nil then return end
    local newId = Ch.cleanKey(entryText(self.nodeIdEntry), Ch.NODE_ID_MAX)
    if newId ~= "" and newId ~= node.id then
        local taken = false
        for _, other in ipairs(self.draft.nodes) do if other ~= node and other.id == newId then taken = true end end
        if not taken then
            -- Every answer that led here follows the new name.
            for _, other in ipairs(self.draft.nodes) do
                for _, choice in ipairs(other.choices or {}) do
                    if choice.go == node.id then choice.go = newId end
                end
            end
            if self.draft.start == node.id then self.draft.start = newId end
            node.id = newId
        end
    end
    node.text = Ch.cleanText(entryText(self.nodeText), Ch.NODE_TEXT_MAX, true)
    local choices = {}
    for _, row in ipairs(self.choiceRows) do
        local text = entryText(row.text)
        if NPCZ.trim(text) ~= "" then
            choices[#choices + 1] = {
                text = text,
                go = comboData(row.go) or Ch.GO_END,
                need = Ch.cleanNeed(entryText(row.need)),
                set = Ch.cleanKey(entryText(row.set)) ~= "" and Ch.cleanKey(entryText(row.set)) or nil,
            }
        end
    end
    node.choices = choices
end

function NPCZ_CharEditorWindow:onPickNode(node, index)
    self:commitNode()
    self:loadNode(index)
    self:refreshNodes()
end

function NPCZ_CharEditorWindow:onAddNode()
    if self.draft == nil then return end
    self:commitNode()
    local nodes = self.draft.nodes
    if #nodes >= Ch.NODES_MAX then return UI.toast("Limite de " .. Ch.NODES_MAX .. " trechos.", "warn") end
    local n = #nodes + 1
    local id
    repeat
        id = "trecho_" .. n
        n = n + 1
        local taken = false
        for _, node in ipairs(nodes) do if node.id == id then taken = true end end
    until not taken
    nodes[#nodes + 1] = { id = id, text = "", choices = { { text = "Voltar", go = self.draft.start or Ch.GO_END } } }
    if self.draft.start == nil then self.draft.start = id end
    self.nodeIndex = nil
    self:refreshNodes(#nodes)
end

function NPCZ_CharEditorWindow:onDelNode()
    local index = self.nodeIndex
    if self.draft == nil or index == nil then return end
    local removed = table.remove(self.draft.nodes, index)
    for _, node in ipairs(self.draft.nodes) do
        for _, choice in ipairs(node.choices or {}) do
            if choice.go == removed.id then choice.go = Ch.GO_END end
        end
    end
    if self.draft.start == removed.id then self.draft.start = self.draft.nodes[1] and self.draft.nodes[1].id or nil end
    self.nodeIndex = nil
    self:refreshNodes(#self.draft.nodes > 0 and math.min(index, #self.draft.nodes) or nil)
end

function NPCZ_CharEditorWindow:onStartNode()
    if self.draft == nil or self.nodeIndex == nil then return end
    self:commitNode()
    self.draft.start = self.draft.nodes[self.nodeIndex].id
end

-- ------------------------------------------------------------- offers

function NPCZ_CharEditorWindow:refreshOffers(select)
    local offers = self.draft and self.draft.shop.offers or {}
    self.offerList:setItems(offers, true)
    if select then
        self.offerList:setSelected(select, true)
        self:loadOffer(select)
    elseif self.offerIndex and offers[self.offerIndex] then
        self.offerList:setSelected(self.offerIndex, true)
    else
        self:loadOffer(nil)
    end
end

function NPCZ_CharEditorWindow:loadOffer(index)
    local offer = index and self.draft and self.draft.shop.offers[index] or nil
    self.offerIndex = offer and index or nil
    for _, side in ipairs({ "gives", "costs" }) do
        for i, row in ipairs(self.partRows[side]) do
            local part = offer and offer[side] and offer[side][i] or nil
            selectData(row.kind, part and part.k or "")
            row.t:setText(part and part.k == "item" and part.t or "")
            row.n:setText(part and tostring(part.n or 1) or "")
        end
    end
    self.offerLimit:setText(offer and tostring(offer.limit or 0) or "")
    self.offerStock:setText(offer and offer.stock and tostring(offer.stock) or "")
    self.offerNeed:setText(offer and offer.need or "")
end

local function readParts(rows)
    local out = {}
    for _, row in ipairs(rows) do
        local kind = comboData(row.kind)
        if kind and kind ~= "" then
            local n = math.floor(tonumber(entryText(row.n)) or 1)
            local part = { k = kind, n = math.max(1, n) }
            if kind == "item" then part.t = Ch.cleanType(entryText(row.t)) end
            if kind ~= "item" or part.t ~= "" then out[#out + 1] = part end
        end
    end
    return out
end

function NPCZ_CharEditorWindow:commitOffer()
    local offer = self.offerIndex and self.draft and self.draft.shop.offers[self.offerIndex] or nil
    if offer == nil then return end
    offer.gives = readParts(self.partRows.gives)
    offer.costs = readParts(self.partRows.costs)
    offer.limit = math.max(0, math.floor(tonumber(entryText(self.offerLimit)) or 0))
    local stock = NPCZ.trim(entryText(self.offerStock))
    offer.stock = stock ~= "" and math.max(0, math.floor(tonumber(stock) or 0)) or nil
    offer.need = Ch.cleanNeed(entryText(self.offerNeed))
end

function NPCZ_CharEditorWindow:onPickOffer(offer, index)
    self:commitOffer()
    self:loadOffer(index)
    self:refreshOffers()
end

function NPCZ_CharEditorWindow:onAddOffer()
    if self.draft == nil then return end
    self:commitOffer()
    local offers = self.draft.shop.offers
    if #offers >= Ch.OFFERS_MAX then return UI.toast("Limite de " .. Ch.OFFERS_MAX .. " ofertas.", "warn") end
    local n = #offers + 1
    local id
    repeat
        id = "o" .. n
        n = n + 1
        local taken = false
        for _, offer in ipairs(offers) do if offer.id == id then taken = true end end
    until not taken
    offers[#offers + 1] = { id = id, gives = { { k = "item", t = "Base.Apple", n = 1 } }, costs = { { k = "money", n = 10 } }, limit = 0 }
    self.offerIndex = nil
    self:refreshOffers(#offers)
end

function NPCZ_CharEditorWindow:onDelOffer()
    local index = self.offerIndex
    if self.draft == nil or index == nil then return end
    table.remove(self.draft.shop.offers, index)
    self.offerIndex = nil
    local offers = self.draft.shop.offers
    self:refreshOffers(#offers > 0 and math.min(index, #offers) or nil)
end

local function handType()
    local player = me()
    local item = player and NPCZ.invoke(player, "getPrimaryHandItem")
    return item and NPCZ.invoke(item, "getFullType") or nil
end

function NPCZ_CharEditorWindow:onPartFromHand(side, index)
    local fullType = handType()
    if fullType == nil then return UI.toast("Segure o item na mao primeiro.", "warn") end
    local row = self.partRows[side][index]
    selectData(row.kind, "item")
    row.t:setText(fullType)
    if entryText(row.n) == "" then row.n:setText("1") end
end

function NPCZ_CharEditorWindow:onWeaponFromHand()
    local fullType = handType()
    if fullType == nil then return UI.toast("Segure a arma na mao primeiro.", "warn") end
    self.weaponEntry:setText(fullType)
end

function NPCZ_CharEditorWindow:onSexChanged()
    local female = comboData(self.sexCombo) == true
    self:fillLookCombos(female, { hair = comboData(self.hairCombo), beard = comboData(self.beardCombo),
        outfit = comboData(self.outfitCombo) })
end

-- --------------------------------------------------------- library

-- The template as the fields have it now, as a stable text.
function NPCZ_CharEditorWindow:currentSig()
    if self.draft == nil then return nil end
    local ok, current = pcall(function() return signature(Ch.sanitize(NPCZ.deepCopy(self:collect()), self.draft.id)) end)
    return ok and current or nil
end

function NPCZ_CharEditorWindow:dirty()
    if self.draft == nil then return false end
    local now = NPCZ.msNow()
    if self.dirtyAt and now - self.dirtyAt < 400 and now >= self.dirtyAt then return self.dirtyCache end
    self.dirtyAt = now
    local current = self:currentSig()
    self.dirtyCache = current ~= nil and current ~= self.savedSig or false
    return self.dirtyCache
end

-- The server's library changed: the list follows; the open template is
-- read again unless it has changes not saved yet.
function NPCZ_CharEditorWindow:rebuild()
    if CC.libAt == nil or self.shownLibAt == CC.libAt then return end
    self.shownLibAt = CC.libAt
    local chars = CC.lib and CC.lib.chars or {}
    local want = self.pendingId or self.selectedId
    local keep = nil
    for index, def in ipairs(chars) do
        if def.id == want then keep = index end
    end
    self.charList:setItems(chars, true)
    self.charList:setSelected(keep, true)
    if keep then
        local def = chars[keep]
        local saving = self.pendingId ~= nil and self.draft ~= nil and self.draft.id == def.id and self.sentSig ~= nil
        if saving and self:currentSig() ~= self.sentSig then
            -- Typed on while the save was on its way: those edits stay, and
            -- "not saved" now compares them with what the server kept.
            self.pendingId = nil
            -- The server cleans with the same Chars.sanitize: what it kept is what was sent.
            self.savedSig = self.sentSig
            self.sentSig = nil
            self.dirtyAt = nil
        elseif self.pendingId or self.draft == nil or not self:dirty() then
            self.pendingId = nil
            self.sentSig = nil
            self:load(def)
        end
        self.placedList:setItems(def.placed or {}, true)
    else
        self.pendingId = nil
        if self.selectedId then
            self.draft = nil
            self.selectedId = nil
            self:setEditing(false)
        end
        self.placedList:setItems({}, true)
    end
end

function NPCZ_CharEditorWindow:onPickChar(def, index)
    if def == nil or def.id == self.selectedId then return end
    local function go()
        self:load(def)
        self.placedList:setItems(def.placed or {}, true)
    end
    if self:dirty() then
        local back = self.selectedId
        -- Keep the old row highlighted until they answer.
        for i, other in ipairs(CC.lib and CC.lib.chars or {}) do
            if other.id == back then self.charList:setSelected(i, true) end
        end
        C.confirm("Descartar as alteracoes de " .. tostring(self.draft.name) .. "?", function()
            for i, other in ipairs(CC.lib and CC.lib.chars or {}) do
                if other.id == def.id then self.charList:setSelected(i, true) end
            end
            go()
        end)
        return
    end
    go()
end

-- "Novo": a small menu of ready-made templates (Ch.PRESETS) -- blank, the
-- beginners' guide, a trader -- created on the server at once.
function NPCZ_CharEditorWindow:onNew()
    local count = #(CC.lib and CC.lib.chars or {})
    if count >= (CC.lib and CC.lib.max or Ch.MAX_CHARS) then return UI.toast("Limite de personagens atingido.", "warn") end
    local context = ISContextMenu.get(0, getMouseX(), getMouseY())
    for _, preset in ipairs(Ch.PRESETS) do
        context:addOption(preset.label, nil, function() E.create(preset.id) end)
    end
end

function E.create(presetId)
    CC.save(Ch.preset(presetId))
end

function NPCZ_CharEditorWindow:onDuplicate()
    if self.selectedId then CC.duplicate(self.selectedId) end
end

function NPCZ_CharEditorWindow:onDelete()
    local def = self.draft
    if def == nil then return end
    local placed = 0
    local saved = CC.def(def.id)
    if saved then placed = #(saved.placed or {}) end
    C.confirm("Excluir " .. tostring(def.name) .. "?\n\n" .. (placed > 0 and (placed .. " copia(s) no mundo vao embora. ") or "")
        .. "A historia (marcas dos jogadores) tambem e apagada.", function()
        CC.delete(def.id)
    end)
end

function NPCZ_CharEditorWindow:onSave()
    local def = self:collect()
    if def == nil then return end
    if def.weapon ~= "" and NPCZ.Arms and NPCZ.Arms.known and not NPCZ.Arms.known(Ch.cleanType(def.weapon)) then
        return UI.toast("Arma desconhecida: " .. def.weapon .. ".", "bad")
    end
    -- The server answers charSaved (then the library) on success, a toast
    -- on failure: the draft stays as it is until charSaved comes.
    self.savingAt = NPCZ.msNow()
    self.sentSig = self:currentSig()
    CC.save(NPCZ.deepCopy(def))
end

function NPCZ_CharEditorWindow:onRevert()
    local saved = self.selectedId and CC.def(self.selectedId)
    if saved then self:load(saved) end
end

-- -------------------------------------------------------------- world

function NPCZ_CharEditorWindow:onPlaceHere()
    local player = me()
    if player == nil or self.selectedId == nil then return end
    if self:dirty() then UI.toast("Vai para o mundo o que esta SALVO. Salve antes para levar as alteracoes.", "warn") end
    CC.place(self.selectedId, math.floor(NPCZ.invoke(player, "getX") or 0), math.floor(NPCZ.invoke(player, "getY") or 0),
        math.floor(NPCZ.invoke(player, "getZ") or 0), CC.facing(player))
end

function NPCZ_CharEditorWindow:onUnplace()
    local spot = self.placedList:getSelected()
    if spot == nil then return end
    C.confirm("Tirar " .. tostring(spot.rid) .. " do mundo?", function() CC.unplace(spot.rid) end)
end

function NPCZ_CharEditorWindow:onUnplaceAll()
    if self.selectedId == nil then return end
    C.confirm("Tirar TODAS as copias de " .. tostring(self.draft and self.draft.name) .. " do mundo?\n\nO modelo continua salvo.",
        function() CC.unplaceAll(self.selectedId) end)
end

function NPCZ_CharEditorWindow:onResetStory()
    if self.selectedId == nil then return end
    C.confirm("Zerar a historia de " .. tostring(self.draft and self.draft.name) .. " para TODOS os jogadores?\n\n"
        .. "As marcas ganhas nas conversas e os limites da loja voltam ao comeco.", function()
        CC.resetStory(self.selectedId)
    end)
end

-- ------------------------------------------------------------ frame

function NPCZ_CharEditorWindow:update()
    RZUI.Window.update(self)
    self:rebuild()
    local editing = self.draft ~= nil
    local dirty = editing and self:dirty()
    self.saveBtn:setEnable(editing and dirty)
    self.revertBtn:setEnable(editing and dirty)
    self.nodeDelBtn:setEnable(self.nodeIndex ~= nil)
    self.nodeStartBtn:setEnable(self.nodeIndex ~= nil)
    self.offerDelBtn:setEnable(self.offerIndex ~= nil)
    local saved = editing and CC.def(self.selectedId)
    self.placeBtn:setEnable(saved ~= nil and saved ~= false)
    self.unplaceBtn:setEnable(self.placedList:getSelected() ~= nil)
    self.unplaceAllBtn:setEnable(saved and #(saved.placed or {}) > 0 or false)
    self.resetBtn:setEnable(saved ~= nil and saved ~= false)
    -- Typing in the outfit filter narrows the list.
    local filter = entryText(self.outfitFilter)
    if filter ~= self.shownFilter then
        self.shownFilter = filter
        if editing then self:fillOutfits(comboData(self.sexCombo) == true, comboData(self.outfitCombo)) end
    end
end

function NPCZ_CharEditorWindow:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed then return end
    D.fill(self, self.rx, self.cardY, self.rw, self.cardH, "card", "card")
    D.outline(self, self.rx, self.cardY, self.rw, self.cardH, "card", "border")
end

function NPCZ_CharEditorWindow:render()
    RZUI.Window.render(self)
    if self.isCollapsed then return end
    local chars = CC.lib and CC.lib.chars or nil
    D.text(self, "Personagens" .. (chars and (" (" .. #chars .. "/" .. tostring(CC.lib.max or Ch.MAX_CHARS) .. ")") or ""),
        PAD, self.libTitleY, "text", "title")

    local cx, cy = self.rx + CARD_PAD, self.cardY + CARD_PAD
    if chars == nil then
        D.text(self, "Carregando a biblioteca...", cx, cy, "dim", "body")
        return
    end
    if self.draft == nil then
        D.text(self, "Escolha um personagem na lista ou crie um novo.", cx, cy, "dim", "body")
        return
    end
    for _, label in ipairs(self.labels[self.tab] or {}) do
        D.text(self, label.text, label.x, label.y, label.color, label.font)
    end

    -- The save bar: what is going on.
    local status, color = "Tudo salvo.", "dim"
    if self:dirty() then status, color = "Alteracoes nao salvas.", "warn" end
    local now = NPCZ.msNow()
    if self.pendingId or (self.savingAt and now - self.savingAt < 1500 and now >= self.savingAt) then
        status, color = "Salvando...", "label"
    end
    D.text(self, status, self.rx, self.barY + math.floor((BTN_H - FH_BODY) / 2), color, "body")

    if self.tab == "look" then
        local weapon = NPCZ.trim(entryText(self.weaponEntry))
        if weapon ~= "" and NPCZ.Arms and NPCZ.Arms.known and not NPCZ.Arms.known(Ch.cleanType(weapon)) then
            D.text(self, "Arma desconhecida: nao vai salvar.", self.weaponEntry:getX(), self.weaponEntry:getY() + FIELD_H + 2, "bad", "meta")
        end
    elseif self.tab == "talk" then
        if self.nodeIndex == nil then
            D.text(self, "Escolha um trecho a esquerda ou crie um.", self.nodeEditX, cy + LABEL_H + FIELD_H + GAP + LABEL_H, "dim", "body")
        end
    elseif self.tab == "shop" then
        for _, side in ipairs({ "gives", "costs" }) do
            for _, row in ipairs(self.partRows[side]) do
                local kind = comboData(row.kind)
                local text, col = "", "label"
                if kind == "item" then
                    local fullType = Ch.cleanType(entryText(row.t))
                    if fullType ~= "" then
                        local name = CC.itemName(fullType)
                        if name == fullType then text, col = "item desconhecido", "bad" else text = name end
                    end
                elseif kind == "caps" and CC.lib and not CC.lib.caps then
                    text, col = "TsT nao esta ativo", "warn"
                elseif kind == "zpoints" and CC.lib and not CC.lib.zpoints then
                    text, col = "Server Shop nao achado", "warn"
                end
                if text ~= "" then
                    D.text(self, D.truncate(text, self.partNameW, "meta"), self.partNameX,
                        row.y + math.floor((FIELD_H - FH_META) / 2), col, "meta")
                end
            end
        end
        if self.offerIndex == nil then
            D.text(self, "Escolha uma oferta a esquerda ou crie uma.", self.shopEditX, self.shopNoteY, "dim", "body")
        else
            D.text(self, D.truncate("Dinheiro: notas e macos da mochila, com troco.", self.shopEditW, "meta"),
                self.shopEditX, self.shopNoteY, "dim", "meta")
            D.text(self, D.truncate("Tampinhas: carteira do TsT. zPoints: saldo do Server Shop.", self.shopEditW, "meta"),
                self.shopEditX, self.shopNoteY + FH_META + 2, "dim", "meta")
        end
    elseif self.tab == "jewels" then
        local jewels = self:readJewels()
        local text, col = "Desligado: este personagem nao compra joias.", "dim"
        local warn = nil
        if jewels.on then
            if jewels.diamond <= 0 and jewels.normal <= 0 then
                text, col = "Com os dois precos em 0 ele nao compra nada.", "warn"
            else
                local function price(n) return n > 0 and Ch.partText({ k = jewels.pay, n = n }) or "nao compra" end
                text = "Com diamante: " .. price(jewels.diamond) .. ".   Outras: " .. price(jewels.normal) .. "."
                col = "good"
            end
            if jewels.pay == "caps" and CC.lib and not CC.lib.caps then
                warn = "O TsT nao esta ativo: a venda fica indisponivel."
            elseif jewels.pay == "zpoints" and CC.lib and not CC.lib.zpoints then
                warn = "Server Shop nao achado: a venda fica indisponivel."
            end
        end
        D.text(self, D.truncate(text, self.jewelW, "body"), self.jewelX, self.jewelSummaryY, col, "body")
        if warn then D.text(self, D.truncate(warn, self.jewelW, "body"), self.jewelX, self.jewelSummaryY + LINE_H, "warn", "body") end
    elseif self.tab == "world" then
        D.text(self, "Colocar usa o que esta salvo. Editar e salvar atualiza todas as copias (e o icone no mapa).",
            self.rx + CARD_PAD, self.worldNoteY, "dim", "meta")
    end
end

function NPCZ_CharEditorWindow:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    if E.window == self then E.window = nil end
end

-- ------------------------------------------------------------------ api

function E.changed()
    if E.window then E.window.shownLibAt = nil end
end

function E.saved(id)
    if E.window and id then
        E.window.pendingId = id
        E.window.shownLibAt = nil
    end
end

-- Open the editor (on `id` when given).
function E.open(id)
    if E.window == nil then
        local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
        local height = math.min(WIN_H, sh - 32)
        E.window = NPCZ_CharEditorWindow:new(math.max(0, math.floor((sw - WIN_W) / 2)), math.max(16, math.floor((sh - height) / 2)), height)
        E.window:initialise()
        E.window:addToUIManager()
    end
    E.window:setVisible(true)
    E.window:bringToTop()
    if id then
        E.window.pendingId = tostring(id)
        E.window.shownLibAt = nil
    end
    CC.requestLib()
end

function E.toggle()
    if E.window and E.window:getIsVisible() then E.window:close() else E.open() end
end
