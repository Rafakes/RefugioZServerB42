--[[ RZUI/Skin/InventorySearch.lua ----------------------------------------------------------

    Barra de BUSCA no inventario e nas janelas de loot (todas as ISInventoryPage). Opcao: skin_search.

    COMO FUNCIONA
      * Uma caixa de texto (ISTextEntryBox do jogo, com botao de limpar e texto de dica) e criada
        logo abaixo da barra de titulo, ao lado da coluna de mochilas.
      * O painel de itens (ISInventoryPane) desce a altura da caixa. O vanilla RECALCULA a posicao e
        a altura do painel a cada quadro (ISInventoryPage:update), entao o wrap de `update` desfaz o
        deslocamento ANTES de chamar o original e o reaplica DEPOIS: nada acumula.
      * Filtro: `refreshContainer` do painel roda normal e DEPOIS removemos da lista os grupos que
        nao casam (nome ou categoria, sem acento, varios termos = todos). A selecao e salva antes e
        restaurada sobre a lista filtrada. A lista de itens do jogo (inventory:getItems) NAO e
        alterada: so o que e DESENHADO.
      * "Transferir tudo" e "Pegar tudo" passam a agir so nos itens que casam enquanto ha busca
        ativa (copia fiel da logica vanilla com o filtro); sem busca, e o vanilla puro. Assim digitar
        "prego" e clicar em Transferir tudo nao leva o inventario inteiro.

    A busca e por janela (cada inventario/loot tem a sua) e o texto fica ao trocar de container.
    Ligar/desligar a opcao em Mod Options mostra/esconde a caixa e limpa o filtro na hora.

    LIMITES: sem foco/entrada por joypad; a caixa nao aparece quando a janela esta minimizada
    (o jogo recorta o desenho da janela na altura da barra de titulo).
]]

require "ISUI/ISInventoryPage"
require "ISUI/ISInventoryPane"
require "ISUI/ISTextEntryBox"
require "RZUI/Skin"
require "RZUI/Search"
require "RZUI/Opacity"

local S = RZUI.Skin
local T = RZUI.T
local Q = RZUI.Search

S.define("search", "UI_RZUI_Opt_skin_search", "UI_RZUI_Opt_skin_search_tip")

-- Caixa ----------------------------------------------------------------------------------------

local function searchHeight()
    return T.snap(T.fontH.body + 6)
end

local ENTRY_ALPHA = 0.9

local function styleEntry(entry)
    local c, b = T.color.content, T.color.border
    entry.backgroundColor = { r = c.r, g = c.g, b = c.b, a = ENTRY_ALPHA }
    entry.borderColor = { r = b.r, g = b.g, b = b.b, a = 1 }
end

--- Chamado quando o texto da caixa muda: atualiza o filtro do painel e redesenha a lista.
function ISInventoryPage:rzOnSearch(text)
    local pane = self.inventoryPane
    if not pane then return end
    pane.rzSearchTerms = Q.parse(text)
    pane:setYScroll(0)
    pane:refreshContainer()
end

local function createSearch(page)
    if page.rzSearch or not page.inventoryPane then return end
    local th = page:titleBarHeight()
    local entry = ISTextEntryBox:new("", 0, th, page.width - page.buttonSize, searchHeight())
    entry.font = T.font.body
    entry.anchorLeft, entry.anchorRight, entry.anchorTop, entry.anchorBottom = true, true, true, false
    entry:initialise()
    entry:instantiate()
    entry:setPlaceholderText(getText("UI_RZUI_Search_Placeholder"))
    entry:setClearButton(true)
    styleEntry(entry)
    -- O jogo (Java) chama onTextChange a cada tecla: um erro aqui nao pode repetir a cada letra.
    entry.onTextChange = function(box)
        local ok, err = pcall(page.rzOnSearch, page, box:getText())
        if not ok then
            S.fail("search", err)
            if page.inventoryPane then page.inventoryPane.rzSearchTerms = nil end
        end
    end
    page:addChild(entry)
    page.rzSearch = entry
end

S.wrap("search", ISInventoryPage, "createChildren", function(orig, self, ...)
    local r1, r2, r3 = orig(self, ...)
    createSearch(self)
    return r1, r2, r3
end)

-- Layout: o vanilla recalcula y/altura do painel todo quadro (ISInventoryPage.lua:526-533) ------------

S.wrap("search", ISInventoryPage, "update", function(orig, self, ...)
    local entry = self.rzSearch
    local pane = self.inventoryPane
    if not entry or not pane then return orig(self, ...) end

    local th = self:titleBarHeight()
    pane:setY(th)                                -- desfaz o deslocamento do quadro anterior: o vanilla calcula a partir do base
    entry:setY(th)
    local r1, r2, r3 = orig(self, ...)

    -- fundo da caixa acompanha a transparencia do inventario (lido todo quadro: muda ao Aplicar)
    if entry.backgroundColor then
        local f = S.active("inventory") and RZUI.Opacity.mul("inventory") or 1
        entry.backgroundColor.a = ENTRY_ALPHA * f
    end

    local sh = entry:getHeight()
    pane:setY(th + sh)
    pane:setHeight(math.max(10, pane:getHeight() - sh))
    if self.containerButtonPanel then            -- a coluna de mochilas acompanha o painel
        self.containerButtonPanel:setY(pane:getY())
        self.containerButtonPanel:setHeight(pane:getHeight())
    end
    return r1, r2, r3
end)

-- Filtro ---------------------------------------------------------------------------------------

S.wrap("search", ISInventoryPane, "refreshContainer", function(orig, self, ...)
    local terms = self.rzSearchTerms
    if not terms then return orig(self, ...) end

    local saved = self:saveSelection({})         -- selecao por item, antes do vanilla refazer a lista
    local r1, r2, r3 = orig(self, ...)

    self.itemslist = Q.filterGroups(terms, self.itemslist)
    table.wipe(self.selected)
    self:restoreSelection(saved)                 -- reaplica a selecao sobre a lista filtrada
    self:updateScrollbars()
    return r1, r2, r3
end)

-- "Transferir tudo" / "Pegar tudo" so nos itens que casam com a busca -----------------------------

local function itemMatches(terms, item, playerObj)
    return Q.matches(terms, item:getName(playerObj), item:getDisplayCategory() or item:getCategory())
end

-- Copia da logica de ISInventoryPane:lootAll (ISInventoryPane.lua:690-716) com o filtro.
S.wrap("search", ISInventoryPane, "lootAll", function(orig, self, ...)
    local terms = self.rzSearchTerms
    if not terms then return orig(self, ...) end

    local playerObj = getSpecificPlayer(self.player)
    local playerInv = getPlayerInventory(self.player).inventory
    local items = {}
    local heavyItem = nil
    local it = self.inventory:getItems()
    if luautils.walkToContainer(self.inventory, self.player) then
        for i = 0, it:size() - 1 do
            local item = it:get(i)
            if not item:isUnwanted(playerObj) and itemMatches(terms, item, playerObj) then
                if isForceDropHeavyItem(item) then
                    heavyItem = item
                else
                    table.insert(items, item)
                end
            end
        end
        if heavyItem and it:size() == 1 then
            ISInventoryPaneContextMenu.equipHeavyItem(playerObj, heavyItem)
            return
        end
        self:transferItemsByWeight(items, playerInv)
    end
    self.selected = {}
    getPlayerLoot(self.player).inventoryPane.selected = {}
    getPlayerInventory(self.player).inventoryPane.selected = {}
end)

-- Copia da logica de ISInventoryPane:transferAll (ISInventoryPane.lua:718-745) com o filtro.
S.wrap("search", ISInventoryPane, "transferAll", function(orig, self, ...)
    local terms = self.rzSearchTerms
    if not terms then return orig(self, ...) end

    local playerObj = getSpecificPlayer(self.player)
    local playerLoot = getPlayerLoot(self.player).inventory
    local hotBar = getPlayerHotbar(self.player)
    local it = self.inventory:getItems()
    local items = {}
    if luautils.walkToContainer(self.inventory, self.player) then
        local toFloor = getPlayerLoot(self.player).inventory:getType() == "floor"
        for i = 0, it:size() - 1 do
            local item = it:get(i)
            local keyRingInInventory = self.inventory == playerObj:getInventory()
                and (item:isItemType(ItemType.KEY_RING) or item:hasTag(ItemTag.KEY_RING))
            local ok = not item:isEquipped() and not keyRingInInventory and not hotBar:isInHotbar(item)
            if item:isFavorite() then
                ok = false
            end
            if toFloor and instanceof(item, "Moveable") and item:getSpriteGrid() == nil and not item:CanBeDroppedOnFloor() then
                ok = false
            end
            if ok and itemMatches(terms, item, playerObj) then
                table.insert(items, item)
            end
        end
        self:transferItemsByWeight(items, playerLoot)
    end
    self.selected = {}
    getPlayerLoot(self.player).inventoryPane.selected = {}
    getPlayerInventory(self.player).inventoryPane.selected = {}
end)

-- Opcao ligada/desligada ao vivo ------------------------------------------------------------------

RZUI.Options.onToggled("skin_search", function(on)
    local players = (getNumActivePlayers and getNumActivePlayers()) or 1
    for i = 0, players - 1 do
        for _, page in ipairs({ getPlayerInventory(i), getPlayerLoot(i) }) do
            if page and page.inventoryPane then
                if on then
                    createSearch(page)
                    if page.rzSearch then page.rzSearch:setVisible(true) end
                elseif page.rzSearch then
                    page.rzSearch:setVisible(false)
                    page.rzSearch:setText("")
                    page.inventoryPane.rzSearchTerms = nil
                    page.inventoryPane:refreshContainer()
                end
            end
        end
    end
end)
