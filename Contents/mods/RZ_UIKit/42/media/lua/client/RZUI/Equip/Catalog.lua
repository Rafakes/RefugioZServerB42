--[[ RZUI/Equip/Catalog.lua -------------------------------------------------------------------

    Painel de EQUIPAMENTO do kit (opcao `equip_panel`). Este arquivo e a parte PURA: nada de UI, so
    "qual peca vai em qual caixa" e leitura do que o personagem veste. Testavel sem o jogo.

    CAIXAS. O jogo tem ~110 locais de corpo (ItemBodyLocation). Agrupamos em 14 caixas, 7 de cada
    lado do boneco. Varias pecas podem ocupar a mesma caixa (camisa + casaco): a caixa mostra a de
    cima (a ultima vestida) e as demais viram "camadas". Local que nao esta na lista cai em `acc`.
    Local que nao deve aparecer (curativo, ferida, dano de zumbi) e ignorado.

    Constantes do jogo (ItemBodyLocation.X) que nao existirem nesta versao sao puladas em silencio.
]]

RZUI = RZUI or {}
RZUI.Equip = RZUI.Equip or {}
local E = RZUI.Equip

-- side: "L" esquerda, "R" direita; ordem = de cima para baixo.
E.SLOTS = {
    { id = "head",   side = "L", locs = { "HAT", "FULL_HAT", "FULL_SUIT_HEAD", "FULL_SUIT_HEAD_SCBA", "SCBA",
                                          "SWEATER_HAT", "JACKET_HAT", "JACKET_HAT_BULKY" } },
    { id = "face",   side = "L", locs = { "MASK", "MASK_EYES", "MASK_FULL", "EYES", "LEFT_EYE", "RIGHT_EYE", "NOSE",
                                          "EARS", "EAR_TOP", "MAKE_UP_FULL_FACE", "MAKE_UP_EYES",
                                          "MAKE_UP_EYES_SHADOW", "MAKE_UP_LIPS" } },
    { id = "neck",   side = "L", locs = { "SCARF", "NECK", "NECK_TEXTURE", "NECKLACE", "NECKLACE_LONG", "GORGET" } },
    { id = "torso",  side = "L", locs = { "UNDERWEAR_TOP", "UNDERWEAR", "UNDERWEAR_EXTRA1", "UNDERWEAR_EXTRA2",
                                          "TANK_TOP", "TSHIRT", "SHORT_SLEEVE_SHIRT", "SHIRT", "TORSO1",
                                          "TORSO1LEGS1", "SWEATER", "JERSEY", "VEST_TEXTURE", "BODY_COSTUME",
                                          "FULL_TOP", "FULL_SUIT", "BOILERSUIT", "FULL_ROBE", "DRESS",
                                          "LONG_DRESS", "BATH_ROBE", "RIGHT_ARM", "LEFT_ARM", "BELLY_BUTTON" } },
    { id = "jacket", side = "L", locs = { "JACKET", "JACKET_DOWN", "JACKET_BULKY", "JACKET_SUIT" } },
    { id = "vest",   side = "L", locs = { "TORSO_EXTRA", "TORSO_EXTRA_VEST", "TORSO_EXTRA_VEST_BULLET", "CUIRASS",
                                          "WEBBING", "AMMO_STRAP", "SHOULDER_HOLSTER", "SPORT_SHOULDERPAD",
                                          "SPORT_SHOULDERPAD_ON_TOP", "SHOULDERPAD_LEFT", "SHOULDERPAD_RIGHT" } },
    { id = "hands",  side = "L", locs = { "HANDS", "HANDS_LEFT", "HANDS_RIGHT", "FORE_ARM_LEFT", "FORE_ARM_RIGHT",
                                          "ELBOW_LEFT", "ELBOW_RIGHT" } },

    { id = "bag",    side = "R", locs = { "BACK", "SATCHEL", "FANNY_PACK_FRONT", "FANNY_PACK_BACK", "SCBANOTANK" } },
    { id = "belt",   side = "R", locs = { "BELT", "BELT_EXTRA", "ANKLE_HOLSTER" } },
    { id = "legs",   side = "R", locs = { "UNDERWEAR_BOTTOM", "LEGS1", "PANTS_SKINNY", "PANTS", "SHORTS_SHORT",
                                          "SHORT_PANTS", "SKIRT", "LONG_SKIRT", "PANTS_EXTRA", "CODPIECE", "LEGS5" } },
    { id = "armor",  side = "R", locs = { "KNEE_LEFT", "KNEE_RIGHT", "CALF_LEFT", "CALF_RIGHT", "THIGH_LEFT",
                                          "THIGH_RIGHT" } },
    { id = "socks",  side = "R", locs = { "SOCKS" } },
    { id = "shoes",  side = "R", locs = { "SHOES", "GAITER_LEFT", "GAITER_RIGHT", "CALF_LEFT_TEXTURE",
                                          "CALF_RIGHT_TEXTURE" } },
    { id = "acc",    side = "R", locs = { "LEFT_WRIST", "RIGHT_WRIST", "RIGHT_MIDDLE_FINGER", "LEFT_MIDDLE_FINGER",
                                          "LEFT_RING_FINGER", "RIGHT_RING_FINGER", "TAIL" } },
}

-- Nao aparecem no painel (modelos de curativo/ferida/dano, nao sao roupa de verdade).
E.IGNORED = { "BANDAGE", "WOUND", "ZED_DMG" }

--- Caixas de um lado ("L" ou "R"), na ordem de desenho.
function E.slotsOf(side)
    local out = {}
    for _, s in ipairs(E.SLOTS) do
        if s.side == side then out[#out + 1] = s end
    end
    return out
end

function E.slotById(id)
    for _, s in ipairs(E.SLOTS) do
        if s.id == id then return s end
    end
    return nil
end

local locToSlot, ignored

local function build()
    locToSlot, ignored = {}, {}
    local IBL = ItemBodyLocation
    if not IBL then return end
    for _, s in ipairs(E.SLOTS) do
        for _, name in ipairs(s.locs) do
            local loc = IBL[name]
            if loc ~= nil then locToSlot[loc] = s.id end
        end
    end
    for _, name in ipairs(E.IGNORED) do
        local loc = IBL[name]
        if loc ~= nil then ignored[loc] = true end
    end
end

--- Forca a releitura das constantes do jogo (testes).
function E.reset() locToSlot, ignored = nil, nil end

--- Id da caixa para um local de corpo. Desconhecido = "acc".
function E.slotForLocation(loc)
    if not locToSlot then build() end
    return locToSlot[loc] or "acc"
end

function E.isIgnoredLocation(loc)
    if not locToSlot then build() end
    return ignored[loc] == true
end

--- true se o item pode ser vestido (roupa, ou mochila/bolsa com local de uso).
function E.isWearable(item)
    if not item then return false end
    if item:IsClothing() then return true end
    if item:IsInventoryContainer() then
        local c = item:canBeEquipped()
        return c ~= nil and c ~= ""
    end
    return false
end

--- Local de corpo do item vestivel (roupa: getBodyLocation; bolsa: canBeEquipped).
function E.itemLocation(item)
    if not item then return nil end
    if item:IsClothing() then return item:getBodyLocation() end
    if item:IsInventoryContainer() then
        local c = item:canBeEquipped()
        if c ~= nil and c ~= "" then return c end
    end
    return nil
end

--- Caixa onde o item vestivel cabe (ou nil se nao for vestivel).
function E.slotForItem(item)
    local loc = E.itemLocation(item)
    if loc == nil then return nil end
    return E.slotForLocation(loc)
end

--- O que o personagem veste, agrupado por caixa.
---   bySlot[id] = { item1, item2, ... }   (de dentro para fora: ordem em que foram vestidas)
---   all        = todas as pecas na mesma ordem
function E.collect(player)
    local bySlot, all = {}, {}
    local worn = player and player:getWornItems()
    if not worn then return bySlot, all end
    for i = 0, worn:size() - 1 do
        local w = worn:get(i)
        local item = w and w:getItem()
        if item and not item:isHidden() then
            local loc = w:getLocation()
            if not E.isIgnoredLocation(loc) then
                local id = E.slotForLocation(loc)
                local list = bySlot[id]
                if not list then list = {}; bySlot[id] = list end
                list[#list + 1] = item
                all[#all + 1] = item
            end
        end
    end
    return bySlot, all
end

--- Itens nas maos: primaria, secundaria, e `both` se for o mesmo item nas duas.
function E.hands(player)
    local p = player:getPrimaryHandItem()
    local s = player:getSecondaryHandItem()
    return p, s, (p ~= nil and p == s)
end

-- Estatisticas ---------------------------------------------------------------------------------

local function num(item, method)
    local f = item[method]
    if type(f) ~= "function" then return 0 end
    local ok, v = pcall(f, item)
    if ok and type(v) == "number" then return v end
    return 0
end

--- Soma de protecao e calor das pecas. Valores brutos do jogo (por peca); a soma e uma comparacao
--- entre conjuntos, nao um numero que o jogo mostre.
function E.stats(items)
    local st = { bite = 0, scratch = 0, bullet = 0, insulation = 0, wind = 0, count = 0 }
    for _, item in ipairs(items or {}) do
        st.count = st.count + 1
        st.bite = st.bite + num(item, "getBiteDefense")
        st.scratch = st.scratch + num(item, "getScratchDefense")
        st.bullet = st.bullet + num(item, "getBulletDefense")
        st.insulation = st.insulation + num(item, "getInsulation")
        st.wind = st.wind + num(item, "getWindresistance")
    end
    return st
end

return E
