-- NPCZ Characters: story characters the staff build in the game.
--
-- A character is a TEMPLATE kept by the server (ModData NPCZ_Chars): who
-- they are (name, title, look), what they say (greeting, idle talk, thanks,
-- goodbye), a conversation with choices (the lore), and a shop (sell, buy,
-- trade). The staff place the same character in the world as many times as
-- they like -- at an event, a gate, a hideout -- and every placed copy
-- follows the template when it is saved again.
--
-- A placed copy is an ordinary NPCZ record (owner "npcz:char:<id>",
-- meta.char = <id>) that never gets hungry (noNeeds), speaks only its own
-- lines (quiet) and, when the template says so, takes no harm (immortal).
--
-- This file is shared: the server cleans every template the staff send with
-- Chars.sanitize, and the editor uses the same limits and the same cleaning,
-- so what the admin sees is what gets saved.
--
--   template = {
--     id, name, title, female, skin (1-5), hair, hairColor (0 = natural), beard, outfit,
--     weapon ("" = unarmed), react ("never" | "defend"), zombies (bool), wander (0 = stands still),
--     immortal (bool),
--     mapIcon ("" = none, or an id of Ch.MAP_ICONS), mapLabel ("" = the name), mapWho ("all" | "staff"),
--     tone, greet = { lines }, idle = { lines }, idleEvery (s), thanks = { lines }, bye = { lines },
--     start = node id, nodes = { { id, text, choices = { { text, go, need, set } } } },
--     shop = { title, offers = { { id, gives = { part }, costs = { part }, limit, stock, need } },
--       jewels = { on, pay, diamond, normal } },          -- see NPCZ_40_Jewels
--   }
--   part = { k = "item", t = "Base.Axe", n = 1 } | { k = "money" | "caps" | "zpoints", n = 25 }
--   choice.go: a node id, "@shop" (opens the shop), "@end" (ends the talk) or
--              "@open:<window>" (ends the talk and opens a window of another mod, Ch.WINDOWS)
--   need: a story flag the player must have ("ajudou_vila") or must NOT have ("!ajudou_vila")
--   set:  a story flag the choice gives the player (kept per player and per character)

NPCZ = NPCZ or {}
NPCZ.Chars = NPCZ.Chars or {}

local Ch = NPCZ.Chars

Ch.STORE_KEY = "NPCZ_Chars"
Ch.OWNER_PREFIX = "npcz:char:"
Ch.ROLE = "clerk"

Ch.MAX_CHARS = 80
Ch.NAME_MAX = 30
Ch.TITLE_MAX = 40
Ch.LINE_MAX = 120
Ch.LINES_MAX = 20
Ch.NODES_MAX = 40
Ch.NODE_ID_MAX = 24
Ch.NODE_TEXT_MAX = 700
Ch.CHOICES_MAX = 6
Ch.CHOICE_MAX = 80
Ch.OFFERS_MAX = 30
Ch.PARTS_MAX = 3
Ch.FLAG_MAX = 32
Ch.COUNT_MAX = 100000
Ch.WANDER_MAX = 12
Ch.IDLE_MIN_S = 20
Ch.IDLE_MAX_S = 900
Ch.IDLE_DEFAULT_S = 60

Ch.GO_SHOP = "@shop"
Ch.GO_END = "@end"
Ch.GO_OPEN = "@open:"

-- Windows of the server's other mods an answer can open (the client knows how:
-- NPCZ_40_CharClient CC.OPENERS). A window whose mod is off says so in a toast.
Ch.WINDOWS = {
    { id = "eventos", label = "Eventos (presentes)", icon = "gift" },
    { id = "passe", label = "Passe do Apoiador", icon = "ticket" },
    { id = "ranking", label = "Ranking", icon = "trophy" },
    { id = "faccoes", label = "Faccoes", icon = "users" },
    { id = "missoes", label = "Missoes (TsT)", icon = "book" },
}

function Ch.window(id)
    for _, window in ipairs(Ch.WINDOWS) do
        if window.id == id then return window end
    end
    return nil
end

-- The window a choice opens ("@open:eventos" -> the entry), or nil.
function Ch.windowOf(go)
    go = tostring(go or "")
    if string.sub(go, 1, #Ch.GO_OPEN) ~= Ch.GO_OPEN then return nil end
    return Ch.window(string.sub(go, #Ch.GO_OPEN + 1))
end

-- What a player can pay with, or be paid in. "item" is any item by full type.
Ch.KINDS = { "item", "money", "caps", "zpoints" }
Ch.KIND_LABEL = { item = "Item", money = "Dinheiro", caps = "Tampinhas", zpoints = "zPoints" }

-- The icon on the world map and the minimap (NPCZ_43_CharMap), like the
-- outposts': what it stands for and the kit glyph drawn on the plate.
Ch.MAP_ICONS = {
    { id = "story", label = "Historia", glyph = "book" },
    { id = "shop", label = "Comercio", glyph = "coin" },
    { id = "quest", label = "Missao", glyph = "star" },
    { id = "event", label = "Evento", glyph = "megaphone" },
    { id = "medic", label = "Medico", glyph = "heart" },
    { id = "guard", label = "Guarda", glyph = "shield" },
    { id = "info", label = "Informacao", glyph = "info" },
    { id = "person", label = "Pessoa", glyph = "user" },
}
Ch.MAP_LABEL_MAX = 30

function Ch.mapIcon(id)
    for _, icon in ipairs(Ch.MAP_ICONS) do
        if icon.id == id then return icon end
    end
    return nil
end

Ch.TONES = { "calm", "happy", "warn", "angry", "sad" }
Ch.TONE_LABEL = { calm = "Neutro", happy = "Alegre", warn = "Alerta", angry = "Bravo", sad = "Triste" }

-- ------------------------------------------------------------ hair colours
--
-- A small palette of natural colours and a few dyed ones. Index 0 = leave
-- the colour the engine rolled. NPCZ_04_Body paints the hair (and beard).
NPCZ.Appearance = NPCZ.Appearance or {}
NPCZ.Appearance.HAIR_COLORS = {
    { "Preto", 0.08, 0.07, 0.07 },
    { "Castanho escuro", 0.23, 0.15, 0.10 },
    { "Castanho", 0.38, 0.25, 0.15 },
    { "Ruivo", 0.62, 0.27, 0.12 },
    { "Loiro escuro", 0.62, 0.48, 0.28 },
    { "Loiro", 0.86, 0.74, 0.48 },
    { "Grisalho", 0.55, 0.55, 0.55 },
    { "Branco", 0.88, 0.88, 0.86 },
    { "Azul (tingido)", 0.18, 0.32, 0.72 },
    { "Verde (tingido)", 0.20, 0.55, 0.28 },
    { "Rosa (tingido)", 0.85, 0.40, 0.62 },
    { "Roxo (tingido)", 0.45, 0.22, 0.62 },
}

function NPCZ.Appearance.hairColor(index)
    local n = math.floor(tonumber(index) or 0)
    local entry = NPCZ.Appearance.HAIR_COLORS[n]
    if entry == nil then return nil end
    return { entry[2], entry[3], entry[4] }
end

-- ---------------------------------------------------------------- text

-- Plain letters for the accented ones of Portuguese (and a few of Spanish
-- and French): the game's fonts draw ASCII. Keys are the Unicode code points
-- U+00C0..U+00FF. In Kahlua a string is a Java string, so string.byte gives
-- that code point directly; a UTF-8 string (a test outside the game) gives
-- 0xC3 followed by the second byte, handled below.
local PLAIN = {}
do
    local map = {
        [0xC0] = "A", [0xC1] = "A", [0xC2] = "A", [0xC3] = "A", [0xC4] = "A", [0xC5] = "A",
        [0xC7] = "C", [0xC8] = "E", [0xC9] = "E", [0xCA] = "E", [0xCB] = "E",
        [0xCC] = "I", [0xCD] = "I", [0xCE] = "I", [0xCF] = "I", [0xD1] = "N",
        [0xD2] = "O", [0xD3] = "O", [0xD4] = "O", [0xD5] = "O", [0xD6] = "O",
        [0xD9] = "U", [0xDA] = "U", [0xDB] = "U", [0xDC] = "U", [0xDD] = "Y",
        [0xE0] = "a", [0xE1] = "a", [0xE2] = "a", [0xE3] = "a", [0xE4] = "a", [0xE5] = "a",
        [0xE7] = "c", [0xE8] = "e", [0xE9] = "e", [0xEA] = "e", [0xEB] = "e",
        [0xEC] = "i", [0xED] = "i", [0xEE] = "i", [0xEF] = "i", [0xF1] = "n",
        [0xF2] = "o", [0xF3] = "o", [0xF4] = "o", [0xF5] = "o", [0xF6] = "o",
        [0xF9] = "u", [0xFA] = "u", [0xFB] = "u", [0xFC] = "u", [0xFD] = "y", [0xFF] = "y",
        [0xAA] = "a", [0xBA] = "o",
    }
    for code, letter in pairs(map) do PLAIN[code] = letter end
end

-- Text the staff typed, made safe to keep, to send and to draw: printable
-- ASCII plus the accented letters made plain; a tab is a space; newlines
-- kept only when `multiline` (at most two in a row); spaces squeezed; cut
-- at `max` characters.
function Ch.cleanText(text, max, multiline)
    text = tostring(text or "")
    local out, n = {}, 0
    local limit = math.min(#text, (max or 200) * 3 + 16)
    local index = 1
    local newlines = 0
    while index <= limit do
        local code = string.byte(text, index)
        local char = nil
        if code == 0xC3 then
            local nextCode = string.byte(text, index + 1)
            if nextCode and nextCode >= 0x80 and nextCode <= 0xBF then
                char = PLAIN[nextCode + 0x40]
                index = index + 1
            else
                char = PLAIN[code]
            end
        elseif code == 0xC2 then
            local nextCode = string.byte(text, index + 1)
            if nextCode and nextCode >= 0x80 and nextCode <= 0xBF then
                char = PLAIN[nextCode]
                index = index + 1
            end
        elseif code and code >= 32 and code <= 126 then
            char = string.char(code)
        elseif code and PLAIN[code] then
            char = PLAIN[code]
        elseif code == 9 then
            char = " "
        elseif code == 10 and multiline then
            char = "\n"
        elseif code == 13 then
            char = nil
        end
        if char == "\n" then
            -- no space before a newline, at most one blank line
            while n > 0 and out[n] == " " do out[n] = nil; n = n - 1 end
            if n > 0 and newlines < 2 then
                n = n + 1; out[n] = "\n"
                newlines = newlines + 1
            end
        elseif char == " " then
            if n > 0 and out[n] ~= " " and out[n] ~= "\n" then n = n + 1; out[n] = " " end
        elseif char then
            n = n + 1; out[n] = char
            newlines = 0
        end
        if n >= (max or 200) then break end
        index = index + 1
    end
    while n > 0 and (out[n] == " " or out[n] == "\n") do out[n] = nil; n = n - 1 end
    return table.concat(out)
end

-- An id or a story flag: lower-case letters, digits and "_", at most `max`.
function Ch.cleanKey(text, max)
    local plain = string.lower(Ch.cleanText(text, (max or Ch.FLAG_MAX) * 2, false))
    plain = string.gsub(plain, "[%s%-]+", "_")
    plain = string.gsub(plain, "[^%w_]", "")
    return string.sub(plain, 1, max or Ch.FLAG_MAX)
end

-- A need: a flag, or "!flag" (the player must NOT have it).
function Ch.cleanNeed(text)
    text = NPCZ.trim(text, Ch.FLAG_MAX + 4)
    local negate = string.sub(text, 1, 1) == "!"
    local key = Ch.cleanKey(negate and string.sub(text, 2) or text, Ch.FLAG_MAX)
    if key == "" then return nil end
    return (negate and "!" or "") .. key
end

-- A list of lines: a table of strings or one text with a line per entry.
function Ch.cleanLines(value, maxLines, maxLen)
    local source = {}
    if type(value) == "table" then
        for _, line in ipairs(value) do source[#source + 1] = tostring(line) end
    elseif value ~= nil then
        for line in string.gmatch(tostring(value) .. "\n", "([^\n]*)\n") do source[#source + 1] = line end
    end
    local out = {}
    for _, line in ipairs(source) do
        local clean = Ch.cleanText(line, maxLen or Ch.LINE_MAX, false)
        if clean ~= "" and #out < (maxLines or Ch.LINES_MAX) then out[#out + 1] = clean end
    end
    return out
end

function Ch.linesToText(lines)
    if type(lines) ~= "table" then return "" end
    return table.concat(lines, "\n")
end

-- ---------------------------------------------------------------- parts

local function cleanType(value)
    local text = NPCZ.trim(value, 96)
    text = string.gsub(text, "[^%w%._%-]", "")
    if text ~= "" and not string.find(text, "%.") then text = "Base." .. text end
    return text
end
Ch.cleanType = cleanType

local KIND_SET = {}
for _, kind in ipairs(Ch.KINDS) do KIND_SET[kind] = true end

local function cleanPart(part)
    if type(part) ~= "table" then return nil end
    local kind = tostring(part.k or "")
    if not KIND_SET[kind] then return nil end
    local n = math.floor(NPCZ.clamp(part.n, 1, Ch.COUNT_MAX, 1))
    if kind == "item" then
        local fullType = cleanType(part.t)
        if fullType == "" then return nil end
        return { k = "item", t = fullType, n = math.min(n, 500) }
    end
    return { k = kind, n = n }
end

local function cleanParts(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for _, part in ipairs(list) do
        local clean = cleanPart(part)
        if clean and #out < Ch.PARTS_MAX then out[#out + 1] = clean end
    end
    return out
end
Ch.cleanParts = cleanParts

-- "3x Machado", "$25", "40 tampinhas", "15 zPoints". itemName(fullType)
-- gives the item's name (NPCZ.Items.scriptInfo when there is one).
function Ch.partText(part, itemName)
    if type(part) ~= "table" then return "?" end
    local n = math.floor(tonumber(part.n) or 1)
    if part.k == "money" then return "$" .. n end
    if part.k == "caps" then return n .. (n == 1 and " tampinha" or " tampinhas") end
    if part.k == "zpoints" then return n .. " zPoints" end
    local name = itemName and itemName(part.t) or nil
    if name == nil or name == "" then
        name = tostring(part.t or "?")
        name = string.match(name, "%.([^%.]+)$") or name
    end
    return (n > 1 and (n .. "x ") or "") .. name
end

function Ch.partsText(parts, itemName, empty)
    if type(parts) ~= "table" or #parts == 0 then return empty or "nada" end
    local out = {}
    for _, part in ipairs(parts) do out[#out + 1] = Ch.partText(part, itemName) end
    return table.concat(out, " + ")
end

-- ------------------------------------------------------------- template

function Ch.blank(id)
    return {
        id = id,
        name = "Novo Personagem",
        title = "Sobrevivente",
        female = false,
        skin = 1,
        hair = "Short",
        hairColor = 0,
        beard = "",
        outfit = "Generic01",
        weapon = "",
        react = "never",
        zombies = false,
        wander = 0,
        immortal = true,
        mapIcon = "",
        mapLabel = "",
        mapWho = "all",
        tone = "calm",
        greet = { "Ola, sobrevivente." },
        idle = {},
        idleEvery = Ch.IDLE_DEFAULT_S,
        thanks = { "Negocio fechado." },
        bye = { "Ate mais. Se cuida la fora." },
        start = "inicio",
        nodes = {
            { id = "inicio", text = "Ola. Em que posso ajudar?", choices = {
                { text = "Quem e voce?", go = "quem" },
                { text = "Tchau.", go = Ch.GO_END },
            } },
            { id = "quem", text = "So mais alguem tentando sobreviver por aqui.", choices = {
                { text = "Entendi.", go = "inicio" },
            } },
        },
        shop = { title = "", offers = {}, jewels = Ch.cleanJewels() },
        seq = 0,
    }
end

-- Ready-made templates the editor offers under "Novo".
Ch.PRESETS = {
    { id = "blank", label = "Em branco" },
    { id = "guide", label = "Guia de iniciantes" },
    { id = "trader", label = "Comerciante" },
}

function Ch.preset(id)
    local def = Ch.blank(nil)
    if id == "guide" then
        def.name = "Guia do Refugio"
        def.title = "Guia de Iniciantes"
        def.outfit = "Ranger"
        def.hair = "CrewCut"
        def.immortal = true
        def.react = "never"
        def.zombies = false
        def.wander = 0
        def.mapIcon = "info"
        def.mapLabel = "Guia de iniciantes"
        def.greet = { "Ei, novato! Chega aqui que eu te explico.", "Recem-chegado? Fala comigo!" }
        def.idle = { "Primeira vez por aqui? Vem falar comigo.", "Antes de sair por ai, passa aqui." }
        def.idleEvery = 90
        def.bye = { "Bom jogo e bem-vindo ao Refugio Z!" }
        def.thanks = {}
        def.start = "inicio"
        def.nodes = {
            { id = "inicio", text = "Ola! Voce esta numa area de iniciantes: aqui nao da para fazer uma base.\n\n"
                .. "Porem e o local ideal para fazer um loot e partir para o proximo local.", choices = {
                { text = "Quero recolher meus presentes", go = Ch.GO_OPEN .. "eventos" },
                { text = "Me fala mais do servidor", go = "servidor" },
                { text = "Valeu, bom jogo!", go = Ch.GO_END },
            } },
            { id = "servidor", text = "O Refugio Z tem eventos, faccoes, missoes e postos avancados.\n\n"
                .. "Abra o mapa: os icones mostram onde ha gente para conversar. "
                .. "Volte aqui sempre que quiser recolher seus presentes.", choices = {
                { text = "Recolher meus presentes", go = Ch.GO_OPEN .. "eventos" },
                { text = "Voltar", go = "inicio" },
                { text = "Valeu, bom jogo!", go = Ch.GO_END },
            } },
        }
    elseif id == "trader" then
        def.name = "Mercador"
        def.title = "Comerciante"
        def.outfit = "Generic02"
        def.mapIcon = "shop"
        def.greet = { "Chega mais, tenho de tudo um pouco." }
        def.thanks = { "Negocio fechado.", "Volte sempre." }
        def.nodes = {
            { id = "inicio", text = "Precisando de alguma coisa? Da uma olhada no que eu tenho.", choices = {
                { text = "Ver o que voce tem", go = Ch.GO_SHOP },
                { text = "Hoje nao, obrigado.", go = Ch.GO_END },
            } },
        }
        def.shop = { title = "Mercadorias", jewels = Ch.cleanJewels(), offers = {
            { id = "o1", gives = { { k = "item", t = "Base.Apple", n = 2 } }, costs = { { k = "money", n = 10 } } },
        } }
    end
    return def
end

local function cleanNodes(list)
    local out, seen = {}, {}
    if type(list) ~= "table" then return out end
    for _, node in ipairs(list) do
        if type(node) == "table" and #out < Ch.NODES_MAX then
            local id = Ch.cleanKey(node.id, Ch.NODE_ID_MAX)
            if id ~= "" and not seen[id] then
                seen[id] = true
                local choices = {}
                for _, choice in ipairs(type(node.choices) == "table" and node.choices or {}) do
                    if type(choice) == "table" and #choices < Ch.CHOICES_MAX then
                        local text = Ch.cleanText(choice.text, Ch.CHOICE_MAX, false)
                        if text ~= "" then
                            local go = tostring(choice.go or "")
                            if go ~= Ch.GO_SHOP and go ~= Ch.GO_END and not Ch.windowOf(go) then
                                go = Ch.cleanKey(go, Ch.NODE_ID_MAX)
                                if go == "" then go = Ch.GO_END end
                            end
                            choices[#choices + 1] = {
                                text = text, go = go,
                                need = Ch.cleanNeed(choice.need),
                                set = (Ch.cleanKey(choice.set, Ch.FLAG_MAX) ~= "") and Ch.cleanKey(choice.set, Ch.FLAG_MAX) or nil,
                            }
                        end
                    end
                end
                out[#out + 1] = {
                    id = id,
                    text = Ch.cleanText(node.text, Ch.NODE_TEXT_MAX, true),
                    choices = choices,
                }
            end
        end
    end
    -- A choice that leads to a node that no longer exists ends the talk.
    for _, node in ipairs(out) do
        for _, choice in ipairs(node.choices) do
            if choice.go ~= Ch.GO_SHOP and choice.go ~= Ch.GO_END and not Ch.windowOf(choice.go) and not seen[choice.go] then
                choice.go = Ch.GO_END
            end
        end
    end
    return out
end

local function cleanOffers(list)
    local out, seen = {}, {}
    if type(list) ~= "table" then return out end
    for _, offer in ipairs(list) do
        if type(offer) == "table" and #out < Ch.OFFERS_MAX then
            local gives = cleanParts(offer.gives)
            local costs = cleanParts(offer.costs)
            if #gives > 0 then
                local id = Ch.cleanKey(offer.id, 16)
                if id == "" or seen[id] then
                    local n = #out + 1
                    repeat id = "o" .. n; n = n + 1 until not seen[id]
                end
                seen[id] = true
                local stock = tonumber(offer.stock)
                out[#out + 1] = {
                    id = id,
                    gives = gives,
                    costs = costs,
                    -- times each player may take it (0 = no limit)
                    limit = math.floor(NPCZ.clamp(offer.limit, 0, 1000, 0)),
                    -- times anyone may take it, across every placed copy (nil = no limit)
                    stock = (stock and stock >= 0) and math.floor(NPCZ.clamp(stock, 0, Ch.COUNT_MAX, 0)) or nil,
                    need = Ch.cleanNeed(offer.need),
                }
            end
        end
    end
    return out
end

-- The template as it may be kept: every field checked, every text cleaned.
-- `id` is the server's (a client never picks the id of what it saves).
function Ch.sanitize(def, id)
    if type(def) ~= "table" then return nil end
    local clean = {
        id = id or Ch.cleanKey(def.id, 24),
        name = Ch.cleanText(def.name, Ch.NAME_MAX, false),
        title = Ch.cleanText(def.title, Ch.TITLE_MAX, false),
        female = def.female == true,
        skin = math.floor(NPCZ.clamp(def.skin, 1, 5, 1)),
        hair = NPCZ.trim(def.hair, 40),
        hairColor = math.floor(NPCZ.clamp(def.hairColor, 0, #NPCZ.Appearance.HAIR_COLORS, 0)),
        beard = def.female == true and "" or NPCZ.trim(def.beard, 40),
        outfit = NPCZ.trim(def.outfit, 60),
        weapon = cleanType(def.weapon),
        react = def.react == "defend" and "defend" or "never",
        zombies = def.zombies == true,
        wander = math.floor(NPCZ.clamp(def.wander, 0, Ch.WANDER_MAX, 0)),
        immortal = def.immortal ~= false,
        mapIcon = Ch.mapIcon(tostring(def.mapIcon or "")) and tostring(def.mapIcon) or "",
        mapLabel = Ch.cleanText(def.mapLabel, Ch.MAP_LABEL_MAX, false),
        mapWho = def.mapWho == "staff" and "staff" or "all",
        tone = NPCZ.Lines and NPCZ.Lines.TONE and NPCZ.Lines.TONE[tostring(def.tone or "")] and tostring(def.tone) or "calm",
        greet = Ch.cleanLines(def.greet),
        idle = Ch.cleanLines(def.idle),
        idleEvery = math.floor(NPCZ.clamp(def.idleEvery, Ch.IDLE_MIN_S, Ch.IDLE_MAX_S, Ch.IDLE_DEFAULT_S)),
        thanks = Ch.cleanLines(def.thanks),
        bye = Ch.cleanLines(def.bye),
        nodes = cleanNodes(def.nodes),
        shop = {
            title = Ch.cleanText(type(def.shop) == "table" and def.shop.title or "", Ch.TITLE_MAX, false),
            offers = cleanOffers(type(def.shop) == "table" and def.shop.offers or nil),
            jewels = Ch.cleanJewels(type(def.shop) == "table" and def.shop.jewels or nil),
        },
        seq = math.floor(NPCZ.clamp(def.seq, 0, 1e9, 0)),
    }
    if clean.id == "" then return nil end
    if string.len(clean.name) < 2 then clean.name = "Sem Nome" end
    if clean.outfit == "" then clean.outfit = "Generic01" end
    -- The conversation starts at the node asked for, or the first one.
    local start = Ch.cleanKey(def.start, Ch.NODE_ID_MAX)
    local found = false
    for _, node in ipairs(clean.nodes) do if node.id == start then found = true end end
    clean.start = found and start or (clean.nodes[1] and clean.nodes[1].id or nil)
    return clean
end

function Ch.node(def, id)
    if type(def) ~= "table" or type(def.nodes) ~= "table" then return nil end
    for _, node in ipairs(def.nodes) do
        if node.id == id then return node end
    end
    return nil
end

function Ch.offer(def, id)
    local offers = type(def) == "table" and type(def.shop) == "table" and def.shop.offers or nil
    for _, offer in ipairs(offers or {}) do
        if offer.id == id then return offer end
    end
    return nil
end

function Ch.hasShop(def)
    if type(def) ~= "table" or type(def.shop) ~= "table" then return false end
    return #(def.shop.offers or {}) > 0 or Ch.jewelsOf(def) ~= nil
end

-- Does a player with these flags ({ [flag] = true }) meet `need`?
function Ch.meets(flags, need)
    if need == nil or need == "" then return true end
    flags = flags or {}
    if string.sub(need, 1, 1) == "!" then return flags[string.sub(need, 2)] ~= true end
    return flags[need] == true
end

-- The character a summary / record belongs to (nil: an ordinary NPC).
function Ch.idOf(summary)
    local meta = type(summary) == "table" and summary.meta or nil
    if type(meta) ~= "table" or meta.char == nil then return nil end
    return tostring(meta.char)
end
