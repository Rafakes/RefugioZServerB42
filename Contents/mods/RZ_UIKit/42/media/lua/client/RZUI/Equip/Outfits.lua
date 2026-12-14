--[[ RZUI/Equip/Outfits.lua ---------------------------------------------------------------------

    GUARDA-ROUPA: conjuntos de roupa salvos por personagem. Parte sem UI (testavel sem o jogo).

    ONDE FICA: player:getModData().RZUI_Outfits = { next = <id>, list = { outfit, ... } }. O modData
    do jogador e gravado junto com o personagem e acompanha a morte/novo personagem como o jogo
    tratar; nada vai ao servidor.

    outfit = {
      id      = numero unico,
      name    = texto,
      symbol  = nome de icone do kit (RZUI.Icons.names),
      bags    = true/false   o conjunto inclui mochila/bolsa?
      belt    = true/false   inclui cinto (e o que prende nele)?
      pieces  = { { id = <item:getID()>, type = <item:getFullType()>, slot = <id da caixa> }, ... }
    }

    ACHAR UMA PECA: primeiro pelo id do item exato (em qualquer container ao alcance); se nao achar,
    por tipo (outra peca igual que nao esteja em uso). Peca sem equivalente = "faltando".

    GUARDAR O QUE SE TIRA: cada peca tirada vai para um container ao alcance que ja tem coisas da
    mesma categoria e comporta a peca; sem um assim, fica onde esta (o inventario principal).
]]

require "RZUI/Equip/Catalog"
require "RZUI/Equip/Actions"

RZUI.Equip = RZUI.Equip or {}
local E = RZUI.Equip

E.SYMBOLS = { "figure", "shirt", "hanger", "backpack", "star", "heart", "home", "car", "wrench", "trophy",
              "user", "hand", "bell", "map_pin" }

-- Dados -------------------------------------------------------------------------------------------

local function store(player)
    local md = player:getModData()
    local s = md.RZUI_Outfits
    if type(s) ~= "table" then
        s = { next = 1, list = {} }
        md.RZUI_Outfits = s
    end
    if type(s.list) ~= "table" then s.list = {} end
    if type(s.next) ~= "number" then s.next = #s.list + 1 end
    return s
end

function E.outfits(player)
    return store(player).list
end

function E.outfitById(player, id)
    for _, o in ipairs(store(player).list) do
        if o.id == id then return o end
    end
    return nil
end

--- Pecas vestidas agora que entram num conjunto com essas opcoes (bags / belt).
function E.currentPieces(player, bags, belt)
    local _, all = E.collect(player)
    local out = {}
    for _, item in ipairs(all) do
        local slot = E.slotForItem(item) or "acc"
        local skip = (slot == "bag" and not bags) or (slot == "belt" and not belt)
        if not skip then
            out[#out + 1] = { id = item:getID(), type = item:getFullType(), slot = slot }
        end
    end
    return out
end

--- Salva um conjunto novo com o que o personagem veste. Devolve o outfit.
function E.saveOutfit(player, name, symbol, bags, belt)
    local s = store(player)
    local o = {
        id = s.next, name = name, symbol = symbol or E.SYMBOLS[1],
        bags = bags and true or false, belt = belt and true or false,
        pieces = E.currentPieces(player, bags, belt),
    }
    s.next = s.next + 1
    s.list[#s.list + 1] = o
    return o
end

--- Troca as pecas de um conjunto salvo pelo que o personagem veste agora (nome e simbolo ficam).
function E.updateOutfit(player, outfit)
    outfit.pieces = E.currentPieces(player, outfit.bags, outfit.belt)
    return outfit
end

function E.renameOutfit(outfit, name, symbol)
    if name and name ~= "" then outfit.name = name end
    if symbol then outfit.symbol = symbol end
end

function E.deleteOutfit(player, id)
    local list = store(player).list
    for i, o in ipairs(list) do
        if o.id == id then
            table.remove(list, i)
            return true
        end
    end
    return false
end

-- Achar as pecas -----------------------------------------------------------------------------------

local function findExact(player, id)
    for _, c in ipairs(E.reachContainers(player)) do
        local items = c:getItems()
        for i = 0, items:size() - 1 do
            local it = items:get(i)
            if it:getID() == id then return it end
        end
    end
    return nil
end

--- Para cada peca do conjunto: { piece = , item = (item real ou nil), worn = bool }.
function E.resolve(player, outfit)
    local out, taken = {}, {}
    for _, p in ipairs(outfit.pieces) do
        local it = findExact(player, p.id)
        if not it then it = E.findByType(player, p.type, taken) end
        if it then taken[it] = true end
        out[#out + 1] = { piece = p, item = it, worn = (it ~= nil and player:isEquipped(it)) }
    end
    return out
end

--- Resumo para a lista: { total, found, worn, missing }.
function E.outfitStatus(player, outfit)
    local r = E.resolve(player, outfit)
    local st = { total = #r, found = 0, worn = 0, missing = 0 }
    for _, e in ipairs(r) do
        if e.item then st.found = st.found + 1 else st.missing = st.missing + 1 end
        if e.worn then st.worn = st.worn + 1 end
    end
    return st, r
end

--- Pecas reais de um conjunto (so as encontradas), na ordem salva.
function E.outfitItems(player, outfit)
    local items = {}
    for _, e in ipairs(E.resolve(player, outfit)) do
        if e.item then items[#items + 1] = e.item end
    end
    return items
end

-- Guardar o que se tira ---------------------------------------------------------------------------------

local function category(item)
    return item:getDisplayCategory() or item:getCategory()
end

--- Container ao alcance (nao o que esta vestido junto com a peca) que ja guarda itens da mesma
--- categoria e tem lugar. nil se nao houver.
function E.putAwayTarget(player, item)
    local cat = category(item)
    for _, c in ipairs(E.reachContainers(player)) do
        local items = c:getItems()
        local match = false
        for i = 0, items:size() - 1 do
            local it = items:get(i)
            if it ~= item and category(it) == cat and not player:isEquipped(it) then match = true; break end
        end
        if match and c:hasRoomFor(player, item) then return c end
    end
    return nil
end

--- Tira a peca e guarda no lugar certo. Devolve true se enfileirou algo.
function E.takeOffAndStore(player, item)
    if not E.unwear(player, item) then return false end
    local dest = E.putAwayTarget(player, item)
    if dest and dest ~= item:getContainer() and ISInventoryTransferUtil then
        ISTimedActionQueue.add(ISInventoryTransferUtil.newInventoryTransferAction(
            player, item, player:getInventory(), dest))
    end
    return true
end

-- Vestir um conjunto ---------------------------------------------------------------------------------------

--- Veste as pecas do conjunto que ainda nao estao vestidas. Devolve quantas enfileirou.
function E.wearOutfit(player, outfit)
    local n = 0
    for _, e in ipairs(E.resolve(player, outfit)) do
        if e.item and not e.worn and E.wear(player, e.item) then n = n + 1 end
    end
    return n
end

--- "Trocar": tira o que esta vestido e nao faz parte do conjunto (guardando cada peca) e veste o conjunto.
function E.switchToOutfit(player, outfit)
    local resolved = E.resolve(player, outfit)
    local keep = {}
    for _, e in ipairs(resolved) do
        if e.item then keep[e.item] = true end
    end
    local _, all = E.collect(player)
    for i = #all, 1, -1 do
        local item = all[i]
        local slot = E.slotForItem(item) or "acc"
        local protected = (slot == "bag" and not outfit.bags) or (slot == "belt" and not outfit.belt)
        if not keep[item] and not protected then
            E.takeOffAndStore(player, item)
        end
    end
    return E.wearOutfit(player, outfit)
end

return E
