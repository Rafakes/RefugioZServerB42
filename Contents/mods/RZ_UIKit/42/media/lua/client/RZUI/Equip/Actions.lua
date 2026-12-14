--[[ RZUI/Equip/Actions.lua ---------------------------------------------------------------------

    O que o painel de equipamento FAZ. Nao ha logica de jogo nova: tudo passa pelas funcoes e acoes
    cronometradas do proprio jogo (ISInventoryPaneContextMenu.wearItem / unequipItem / equipWeapon /
    dropItem, ISHotbar:attachItem / removeItem), entao tempo, animacao, validacao e multiplayer sao
    os do vanilla.

    Cada funcao aceita `player` (IsoPlayer) e devolve true se enfileirou algo. Nada dispara erro:
    chamada invalida devolve false.
]]

require "RZUI/Equip/Catalog"

RZUI.Equip = RZUI.Equip or {}
local E = RZUI.Equip
E.memory = E.memory or {}       -- playerNum -> { items = {pecas tiradas por "tirar tudo"} }

local function pnum(player) return player:getPlayerNum() end

local function ctx() return ISInventoryPaneContextMenu end

-- Vestir / tirar --------------------------------------------------------------------------------

function E.wear(player, item)
    if not E.isWearable(item) or player:isEquipped(item) then return false end
    ctx().onWearItems({ item }, pnum(player))
    return true
end

function E.unwear(player, item)
    if not item or not player:isEquipped(item) then return false end
    ctx().unequipItem(item, pnum(player))
    return true
end

-- Maos ------------------------------------------------------------------------------------------

local function bothHands(item)
    if item.isRequiresEquippedBothHands and item:isRequiresEquippedBothHands() then return true end
    if item.isTwoHandWeapon and item:isTwoHandWeapon() then return true end
    return false
end

--- Poe o item na mao (primary = true: mao principal; false: secundaria).
function E.equipHand(player, item, primary)
    if not item then return false end
    ctx().equipWeapon(item, primary and true or false, bothHands(item), pnum(player))
    return true
end

--- Troca o que esta em cada mao.
function E.swapHands(player)
    local p, s, both = E.hands(player)
    if both or (not p and not s) then return false end
    if p and s then
        ctx().equipWeapon(s, true, false, pnum(player))
        ctx().equipWeapon(p, false, false, pnum(player))
    elseif p then
        ctx().equipWeapon(p, false, false, pnum(player))
    else
        ctx().equipWeapon(s, true, false, pnum(player))
    end
    return true
end

-- Hotbar ----------------------------------------------------------------------------------------

function E.hotbar(player)
    if not getPlayerHotbar then return nil end
    return getPlayerHotbar(pnum(player))
end

--- Caixas do hotbar: lista de { index, slot, item } (item = o que esta preso la, ou nil).
function E.hotbarSlots(player)
    local hb = E.hotbar(player)
    local out = {}
    if not hb or not hb.availableSlot then return out, nil end
    for i = 1, #hb.availableSlot do
        out[#out + 1] = { index = i, slot = hb.availableSlot[i], item = hb.attachedItems and hb.attachedItems[i] }
    end
    return out, hb
end

function E.canAttach(player, item, index)
    local hb = E.hotbar(player)
    if not hb or not item or not item:getAttachmentType() or item:isBroken() then return false end
    local slot = hb.availableSlot and hb.availableSlot[index]
    return slot ~= nil and hb:canBeAttached(slot, item)
end

function E.attach(player, item, index)
    if not E.canAttach(player, item, index) then return false end
    local hb = E.hotbar(player)
    local slot = hb.availableSlot[index]
    hb:attachItem(item, slot.def.attachments[item:getAttachmentType()], index, slot.def, true)
    return true
end

function E.detach(player, item)
    local hb = E.hotbar(player)
    if not hb or not item or not hb:isInHotbar(item) then return false end
    hb:removeItem(item, true)
    return true
end

-- Chao ------------------------------------------------------------------------------------------

function E.drop(player, item)
    if not item or item:isFavorite() then return false end
    ctx().dropItem(item, pnum(player))
    return true
end

-- Tirar tudo / vestir de volta ------------------------------------------------------------------

function E.isStripped(player)
    local m = E.memory[pnum(player)]
    return m ~= nil and #m.items > 0
end

--- Tira todas as pecas (de fora para dentro) e lembra quais eram.
function E.stripAll(player)
    local _, all = E.collect(player)
    if #all == 0 then return false end
    local keep = {}
    for i = 1, #all do keep[i] = all[i] end
    E.memory[pnum(player)] = { items = keep }
    for i = #all, 1, -1 do
        ctx().unequipItem(all[i], pnum(player))
    end
    return true
end

--- Veste de volta o que "tirar tudo" tirou (de dentro para fora). Pecas que sumiram sao puladas.
function E.redress(player)
    local m = E.memory[pnum(player)]
    E.memory[pnum(player)] = nil
    if not m then return false end
    local did = false
    for _, item in ipairs(m.items) do
        local c = item:getContainer()
        if c and c:isInCharacterInventory(player) and not player:isEquipped(item) then
            ctx().onWearItems({ item }, pnum(player))
            did = true
        end
    end
    return did
end

--- Botao "camisa": tira tudo, ou veste de volta se ja tirou.
function E.toggleStrip(player)
    if E.isStripped(player) then return E.redress(player) end
    return E.stripAll(player)
end

-- Onde estao as coisas ----------------------------------------------------------------------------

--- Containers ao alcance (inventario, mochilas e o que estiver aberto no loot).
function E.reachContainers(player)
    local out, seen = {}, {}
    local function add(c)
        if c and not seen[c] then seen[c] = true; out[#out + 1] = c end
    end
    add(player:getInventory())
    local n = pnum(player)
    for _, getter in ipairs({ getPlayerInventory, getPlayerLoot }) do
        local page = getter and getter(n)
        if page and page.backpacks then
            for _, b in ipairs(page.backpacks) do add(b.inventory) end
        end
    end
    return out
end

--- Procura uma peca pelo tipo completo (item:getFullType()) no que esta ao alcance, ignorando as ja
--- vestidas e as listadas em `taken`. Devolve o item ou nil.
function E.findByType(player, fullType, taken)
    for _, c in ipairs(E.reachContainers(player)) do
        local items = c:getItems()
        for i = 0, items:size() - 1 do
            local it = items:get(i)
            if it:getFullType() == fullType and not player:isEquipped(it) and not (taken and taken[it]) then
                return it
            end
        end
    end
    return nil
end

return E
