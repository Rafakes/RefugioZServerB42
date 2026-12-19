-- REFZ_SemDinheiroLoot
-- Tira Money e MoneyBundle do loot de containers do mundo, mantendo o dinheiro de zumbis.
--
-- O OnFillContainer (ItemPickerJava, 42.x) dispara com estes roomName:
--   "Zombie"      -> inventario do zumbi/corpo            (ignorado)
--   "Zombie Bag"  -> bolsa que o zumbi carrega            (ignorado)
--   "Container"   -> carteira/bolsa gerada DENTRO de outro container; dispara antes
--                    do container de fora, que ja limpa os aninhados   (ignorado)
--   qualquer outro (nome do comodo, "all", ...) -> container do mundo (limpo)
-- Itens que jogadores guardam depois nao passam por aqui: o evento so roda na
-- geracao de loot.

local BLOQUEADOS = {
    ["Base.Money"] = true,
    ["Base.MoneyBundle"] = true,
}

local IGNORAR = {
    ["Zombie"] = true,
    ["Zombie Bag"] = true,
    ["Container"] = true,
}

local function ehDeZumbi(container)
    local tipo = container:getType()
    if tipo == "inventorymale" or tipo == "inventoryfemale" then return true end
    local pai = container:getParent()
    if pai and (instanceof(pai, "IsoDeadBody") or instanceof(pai, "IsoGameCharacter")) then
        return true
    end
    return false
end

local function limpar(container, profundidade)
    if not container or profundidade > 4 then return 0 end
    local itens = container:getItems()
    local remover = {}
    local total = 0
    for i = 0, itens:size() - 1 do
        local item = itens:get(i)
        if BLOQUEADOS[item:getFullType()] then
            remover[#remover + 1] = item
        elseif instanceof(item, "InventoryContainer") then
            total = total + limpar(item:getItemContainer(), profundidade + 1)
        end
    end
    for i = 1, #remover do
        container:Remove(remover[i])
    end
    return total + #remover
end

local function aoPreencher(roomName, containerType, container)
    if not container or IGNORAR[roomName] then return end
    if ehDeZumbi(container) then return end
    limpar(container, 0)
end

Events.OnFillContainer.Add(aoPreencher)
