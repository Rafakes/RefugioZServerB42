#!/usr/bin/env python3
"""Teste offline da BARRA DE BUSCA do inventario/loot (RZUI/Search.lua e Skin/InventorySearch.lua).

O vanilla nao e carregado: ISInventoryPage/ISInventoryPane sao REPLICAS das partes que a busca toca
(createChildren, update 526-533, refreshContainer + saveSelection/restoreSelection, lootAll e
transferAll), copiadas do codigo do jogo. check_vanilla_skins.py confere que as linhas existem.

Confere:
  1. busca pura: sem acento, sem caixa, varios termos, categoria, prefixo equipped:/hotbar:;
  2. a caixa e criada sob a barra de titulo, ao lado da coluna de mochilas, com dica e botao limpar;
  3. LAYOUT ESTAVEL: o vanilla recalcula y/altura do painel todo quadro; o painel fica deslocado
     na medida certa e NAO encolhe a cada quadro (50 quadros + redimensionar a janela);
  4. filtro: so os grupos que casam; selecao preservada sobre a lista filtrada; vazio = tudo;
  5. Transferir tudo / Pegar tudo respeitam a busca (e sem busca fazem o vanilla);
  6. desligar a opcao esconde a caixa, limpa o filtro e devolve o layout vanilla; ligar volta;
  7. erro forcado no kit nao quebra a janela.
Requisitos: pip install lupa pillow. Uso: python test_search_offline.py
"""
import sys

import test_kit_offline as K

lua, check, failures = K.lua, K.check, K.failures

lua.execute(r'''
local function derive(base, name) return base:derive(name) end

-- globais do jogo usados pelos trechos replicados
function instanceof(o, cls) return type(o) == "table" and o._isItem == true end
ISMouseDrag = {}
luautils = { walkToContainer = function() return true end }
ItemType = { KEY_RING = "keyring" }
ItemTag = { KEY_RING = "keyring" }
function isForceDropHeavyItem() return false end
ISInventoryPaneContextMenu = { equipHeavyItem = function() end }
function getNumActivePlayers() return 1 end
function table.wipe(t) for k in pairs(t) do t[k] = nil end return t end
package.loaded["ISUI/ISTextEntryBox"] = true
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(title, x, y, w, h)
  local o = ISPanel.new(self, x, y, w, h)
  o.text = title or ""
  return o
end
function ISTextEntryBox:instantiate() self.instantiated = true end
function ISTextEntryBox:setPlaceholderText(t) self.placeholder = t end
function ISTextEntryBox:setClearButton(b) self.clearButton = b end
function ISTextEntryBox:getText() return self.text end
function ISTextEntryBox:setText(t) self.text = t end
function ISTextEntryBox:onTextChange() end

-- itens e container simulados
__transferred = {}
local function mkItem(name, cat, opts)
  opts = opts or {}
  local it = { _isItem = true, _name = name, _cat = cat, equipped = opts.equipped or false, favorite = opts.favorite or false }
  function it:getName() return self._name end
  function it:getDisplayCategory() return self._cat end
  function it:getCategory() return self._cat end
  function it:isUnwanted() return false end
  function it:isEquipped() return self.equipped end
  function it:isFavorite() return self.favorite end
  function it:isItemType() return false end
  function it:hasTag() return false end
  function it:getSpriteGrid() return nil end
  function it:CanBeDroppedOnFloor() return true end
  function it:getUnequippedWeight() return 1 end
  return it
end
function __newContainer()
  local items = {
    mkItem("Cartão de Cidadão: Murray", "Literatura - Escrita"), mkItem("Camiseta", "Roupas - Corpo"),
    mkItem("Cinto", "Roupas - Acessório"), mkItem("Cactuar", "Guaxinim"),
    mkItem("Lata de feijão", "Comida"), mkItem("Lata de feijão", "Comida"), mkItem("Pregos", "Ferramentas"),
    mkItem("Chapéu de Guarda Florestal", "Roupas - Cabeça"), mkItem("Martelo", "Ferramentas", { favorite = true }),
  }
  local list = { items = items }
  function list:size() return #self.items end
  function list:get(i) return self.items[i + 1] end
  local inv = { _list = list }
  function inv:getItems() return self._list end
  function inv:getType() return "floor" end
  return inv
end

-- ISInventoryPane: so o que a busca toca (refreshContainer 2039-2208, saveSelection/restoreSelection 1994-2037,
-- lootAll 690-716, transferAll 718-745)
ISInventoryPane = derive(ISPanel, "ISInventoryPane")
package.loaded["ISUI/ISInventoryPane"] = true
ISInventoryPane.MAX_ITEMS_IN_STACK_TO_RENDER = 20
function ISInventoryPane:setYScroll(v) self.yscroll = v end
function ISInventoryPane:updateScrollbars() self.scrollbarCalls = (self.scrollbarCalls or 0) + 1 end
function ISInventoryPane:saveSelection(selected)
  for _, v in pairs(self.selected) do
    if instanceof(v, "InventoryItem") then selected[v] = selected[v] or "item" else selected[v.items[1]] = "group" end
  end
  return selected
end
function ISInventoryPane:restoreSelection(selected)
  local row = 1
  for _, v in ipairs(self.itemslist) do
    local item = v.items[1]
    local isGroup = selected[item] == "group"
    if isGroup then self.selected[row] = v elseif selected[item] == "item" then self.selected[row] = item end
    row = row + 1
    if not self.collapsed[v.name] then
      for j = 2, #v.items do
        local item2 = v.items[j]
        if isGroup or selected[item2] then self.selected[row] = item2 end
        row = row + 1
      end
    end
  end
end
function ISInventoryPane:refreshContainer()
  self.refreshCount = (self.refreshCount or 0) + 1
  self.itemslist = {}
  self.itemindex = {}
  if self.collapsed == nil then self.collapsed = {} end
  if self.selected == nil then self.selected = {} end
  local selected = self:saveSelection({})
  table.wipe(self.selected)
  local it = self.inventory:getItems()
  for i = 0, it:size() - 1 do
    local item = it:get(i)
    local name = item:getName()
    if self.itemindex[name] == nil then self.itemindex[name] = { items = {}, count = 0 } end
    local ind = self.itemindex[name]
    ind.count = ind.count + 1
    ind.items[ind.count] = item
  end
  for k, v in pairs(self.itemindex) do
    table.insert(self.itemslist, v)
    v.name = k
    v.cat = v.items[1]:getDisplayCategory() or v.items[1]:getCategory()
    if self.collapsed[v.name] == nil then self.collapsed[v.name] = true end
  end
  table.sort(self.itemslist, function(a, b) return a.name < b.name end)
  for k, v in ipairs(self.itemslist) do table.insert(v.items, 1, v.items[1]) end   -- cabecalho "dummy" do vanilla
  self:restoreSelection(selected)
  table.wipe(selected)
  self:updateScrollbars()
end
function ISInventoryPane:transferItemsByWeight(items, dest)
  for _, it in ipairs(items) do table.insert(__transferred, it:getName()) end
end
function ISInventoryPane:lootAll()
  local playerObj = getSpecificPlayer(self.player)
  local playerInv = getPlayerInventory(self.player).inventory
  local items = {}
  local heavyItem = nil
  local it = self.inventory:getItems()
  if luautils.walkToContainer(self.inventory, self.player) then
    for i = 0, it:size() - 1 do
      local item = it:get(i)
      if not item:isUnwanted(playerObj) then
        if isForceDropHeavyItem(item) then heavyItem = item else table.insert(items, item) end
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
end
function ISInventoryPane:transferAll()
  local playerObj = getSpecificPlayer(self.player)
  local playerLoot = getPlayerLoot(self.player).inventory
  local hotBar = getPlayerHotbar(self.player)
  local it = self.inventory:getItems()
  local items = {}
  if luautils.walkToContainer(self.inventory, self.player) then
    local toFloor = getPlayerLoot(self.player).inventory:getType() == "floor"
    for i = 0, it:size() - 1 do
      local item = it:get(i)
      local keyRingInInventory = self.inventory == playerObj:getInventory() and (item:isItemType(ItemType.KEY_RING) or item:hasTag(ItemTag.KEY_RING))
      local ok = not item:isEquipped() and not keyRingInInventory and not hotBar:isInHotbar(item)
      if item:isFavorite() then ok = false end
      if toFloor and instanceof(item, "Moveable") and item:getSpriteGrid() == nil and not item:CanBeDroppedOnFloor() then ok = false end
      if ok then table.insert(items, item) end
    end
    self:transferItemsByWeight(items, playerLoot)
  end
  self.selected = {}
  getPlayerLoot(self.player).inventoryPane.selected = {}
  getPlayerInventory(self.player).inventoryPane.selected = {}
end

-- ISInventoryPage: createChildren (68-124, so o painel e a coluna de mochilas) e update (526-533)
ISInventoryPage = derive(ISPanel, "ISInventoryPage")
package.loaded["ISUI/ISInventoryPage"] = true
function ISInventoryPage:titleBarHeight() return 16 end
function ISInventoryPage:createChildren()
  local th = self:titleBarHeight()
  local rh = 10
  local pane = ISInventoryPane:new(0, th, self.width - self.buttonSize, self.height - th - rh - 1)
  pane.anchorBottom, pane.anchorRight, pane.player, pane.inventory = true, true, 0, self.inventory
  pane.selected, pane.collapsed = {}, {}
  pane.inventoryPage = self
  self:addChild(pane)
  self.inventoryPane = pane
  self.controlsUI = ISPanel:new(0, self.height - 34, 100, 24)
  function self.controlsUI:arrange() end
  self:addChild(self.controlsUI)
  self.containerButtonPanel = ISPanel:new(self.width - self.buttonSize, th, self.buttonSize, pane.height)
  self:addChild(self.containerButtonPanel)
  self.resizeWidget = ISPanel:new(self.width - rh, self.height - rh, rh, rh)
  self:addChild(self.resizeWidget)
end
function ISInventoryPage:update()
  if self.controlsUI then
    self.controlsUI:arrange()
    self.inventoryPane:setHeight(self.height - self.inventoryPane.y - self.resizeWidget.height - self.controlsUI.height)
    self.inventoryPane:setY(self:titleBarHeight())
  end
  self.containerButtonPanel:setHeight(self.inventoryPane.height)
  self.containerButtonPanel:setY(self.inventoryPane.y)
end

local pages = {}
function getPlayerInventory(n) return pages.inv end
function getPlayerLoot(n) return pages.loot end
function getSpecificPlayer(n) return { getInventory = function() return pages.inv.inventory end } end
function getPlayerHotbar(n) return { isInHotbar = function() return false end } end
function __newPage(kind, w, h)
  local p = ISInventoryPage:new(0, 0, w, h)
  p.buttonSize, p.inventory, p.player = 32, __newContainer(), 0
  p:addToUIManager()        -- dispara createChildren (o motor simulado chama instantiate)
  pages[kind] = p
  return p
end
function __pages() return pages end
''')

lua.execute('require "RZUI/Skin/InventorySearch"')
print("Busca carregada sobre as replicas do inventario.")


def L(expr):
    return lua.eval(expr)


def set_option(on):
    lua.execute(f'PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("skin_search").value = {"true" if on else "false"}')


def tick_options():
    lua.execute("for _ = 1, 31 do for _, f in ipairs(__ticks) do f() end end")


# ---------- 1) busca pura -----------------------------------------------------------------------
def check_pure():
    n = lambda s: L(f'RZUI.Search.normalize("{s}")')
    check(n("Cartão de Cidadão") == "cartao de cidadao", f"normalize minuscula acentuada: {n('Cartão de Cidadão')}")
    check(n("ÁÉÍÓÚ ÇÃÕ Ü") == "aeiou cao u", f"normalize maiuscula acentuada: {n('ÁÉÍÓÚ ÇÃÕ Ü')}")
    check(L('RZUI.Search.parse("   ")') is None and L('RZUI.Search.parse("")') is None, "busca vazia deveria dar nil")
    check(L('#RZUI.Search.parse("  Cart   CID ")') == 2, "parse deveria dar 2 termos")
    m = lambda q, name, cat="": L(f'RZUI.Search.matches(RZUI.Search.parse("{q}"), "{name}", "{cat}")')
    check(m("cartao", "Cartão de Cidadão") is True, "'cartao' deveria achar 'Cartão'")
    check(m("CIDADAO cart", "Cartão de Cidadão") is True, "termos fora de ordem e em maiuscula")
    check(m("cartao feijao", "Cartão de Cidadão") is False, "todos os termos precisam casar")
    check(m("roupas", "Camiseta", "Roupas - Corpo") is True, "deveria casar pela categoria")
    check(m("equipped", "equipped:Cinto", "Roupas") is False, "o prefixo equipped: nao faz parte da busca")
    check(m("cinto", "equipped:Cinto", "Roupas") is True, "prefixo equipped: deveria ser ignorado")
    check(m("hotbar", "hotbar:Faca", "Armas") is False, "prefixo hotbar: nao faz parte da busca")
    check(L('RZUI.Search.matches(nil, "qualquer", "coisa")') is True, "sem termos tudo passa")
    print("1) busca pura: sem acento/caixa, varios termos, categoria, prefixos ignorados")


# ---------- 2/3) caixa e layout estavel ---------------------------------------------------------
def check_entry_and_layout():
    lua.execute('__pages().inv = nil; __page = __newPage("inv", 420, 300); __newPage("loot", 420, 300)')
    page = "__pages().inv"
    e = f"{page}.rzSearch"
    check(L(f"{e} ~= nil") is True, "a caixa de busca nao foi criada")
    check(L(f"{e}.y") == 16 and L(f"{e}.x") == 0, "a caixa deveria ficar logo abaixo da barra de titulo (y = titleBarHeight)")
    check(L(f"{e}.width") == 420 - 32, "a caixa deveria ocupar a largura da janela menos a coluna de mochilas")
    check(L(f"{e}.anchorRight") is True, "a caixa deveria ancorar a direita (acompanha o redimensionar)")
    check(L(f"{e}.placeholder") == "UI_RZUI_Search_Placeholder" or "Buscar" in str(L(f"{e}.placeholder")), "texto de dica ausente")
    check(L(f"{e}.clearButton") is True, "botao de limpar deveria estar ligado")
    check(L(f"{e}.instantiated") is True, "a caixa deveria ser instanciada (javaObject) antes de configurar")

    sh = L(f"{e}.height")
    th = 16
    base_h = 300 - th - 10 - 24 - 0   # vanilla: height - pane.y(=th) - resize(10) - controls(24) - th
    # vanilla puro (pagina sem a busca) para comparar
    lua.execute('''
      RZUI.Skin.state["search"].disabled = true
      __vanilla = __newPage("tmp", 420, 300)
      RZUI.Skin.state["search"].disabled = false
    ''')
    lua.execute("__vanilla:update()")
    vanilla_h = L("__vanilla.inventoryPane.height")
    vanilla_y = L("__vanilla.inventoryPane.y")
    check(L("__vanilla.rzSearch") is None, "com a skin desativada nao deveria criar a caixa")

    heights = set()
    for _ in range(50):
        lua.execute(f"{page}:update()")
        heights.add((L(f"{page}.inventoryPane.y"), L(f"{page}.inventoryPane.height"), L(f"{page}.containerButtonPanel.y")))
    check(len(heights) == 1, f"o painel muda de posicao/altura entre quadros (acumula): {sorted(heights)[:5]}")
    y, h, ry = next(iter(heights))
    check(y == vanilla_y + sh, f"painel deveria descer a altura da caixa ({sh}): y={y}, vanilla={vanilla_y}")
    check(h == vanilla_h - sh, f"painel deveria perder a altura da caixa: h={h}, esperado {vanilla_h - sh}")
    check(ry == y, "a coluna de mochilas deveria acompanhar o painel")
    # redimensionar a janela: continua consistente
    lua.execute(f"{page}:setHeight(400); {page}.controlsUI:setY(400 - 34)")
    for _ in range(5):
        lua.execute(f"{page}:update()")
    lua.execute("__vanilla:setHeight(400); __vanilla:update()")
    check(L(f"{page}.inventoryPane.height") == L("__vanilla.inventoryPane.height") - sh, "apos redimensionar, a altura do painel nao ficou coerente")
    lua.execute(f"{page}:setHeight(300); __vanilla:setHeight(300)")
    print(f"2/3) caixa criada (y=titulo, largura-coluna, ancorada, dica, limpar); layout estavel por 50 quadros (painel desce {sh}px) e ao redimensionar")


# ---------- 4) filtro ---------------------------------------------------------------------------
def names():
    n = L("#__pages().inv.inventoryPane.itemslist")
    return [L(f"__pages().inv.inventoryPane.itemslist[{i}].name") for i in range(1, n + 1)]


def type_text(text):
    lua.execute(f'local e = __pages().inv.rzSearch; e:setText("{text}"); e:onTextChange()')
    # o motor chama onTextChange do jogo; aqui o wrapper do kit foi colocado como campo da instancia
    lua.execute(f'local e = __pages().inv.rzSearch; e.onTextChange(e)')


def check_filter():
    lua.execute("__pages().inv.inventoryPane:refreshContainer()")
    all_names = names()
    check(len(all_names) == 8, f"sem busca deveriam existir 8 grupos: {all_names}")
    type_text("cartao")
    check(names() == ["Cartão de Cidadão: Murray"], f"'cartao' deveria achar so o cartao: {names()}")
    type_text("lata")
    check(names() == ["Lata de feijão"], f"'lata' deveria achar o grupo de latas: {names()}")
    type_text("roupas")
    check(sorted(names()) == sorted(["Camiseta", "Cinto", "Chapéu de Guarda Florestal"]), f"busca por categoria 'roupas': {names()}")
    type_text("ca")      # Cartao, Camiseta, Cactuar, Chapeu...? (so os que contem "ca" no nome/categoria)
    got = names()
    check("Martelo" not in got, f"'ca' nao deveria achar Martelo: {got}")
    type_text("")
    check(len(names()) == 8, "limpar a busca deveria mostrar tudo de novo")
    check(L("__pages().inv.inventoryPane.rzSearchTerms") is None, "limpar deveria remover os termos")

    # selecao preservada sobre a lista filtrada
    lua.execute("""
      local pane = __pages().inv.inventoryPane
      pane:refreshContainer()
      for row, g in ipairs(pane.itemslist) do if g.name == "Cinto" then pane.selected[row] = g.items[2] end end   -- item real do grupo
    """)
    type_text("cinto")
    check(names() == ["Cinto"], f"filtro por 'cinto': {names()}")
    sel_ok = L("""(function()
        local pane = __pages().inv.inventoryPane
        local g = pane.itemslist[1]
        return pane.selected[1] ~= nil and (pane.selected[1] == g.items[2] or pane.selected[1] == g)
      end)()""")
    check(sel_ok, "a selecao do item 'Cinto' deveria ser restaurada na linha 1 da lista filtrada")
    type_text("")
    print("4) filtro: nome, categoria, sem acento, varios termos; vazio mostra tudo; selecao preservada")


# ---------- 5) transferir tudo / pegar tudo -------------------------------------------------------
def check_transfer():
    def run(fn):
        lua.execute("__transferred = {}")
        lua.execute(f"__pages().inv.inventoryPane:{fn}()")
        n = L("#__transferred")
        return sorted(L(f"__transferred[{i}]") for i in range(1, n + 1))

    type_text("")
    all_t = run("transferAll")
    check(len(all_t) == 8, f"sem busca, Transferir tudo deveria mandar 8 itens (o favorito fica): {all_t}")
    check("Martelo" not in all_t, "item favorito nao pode ser transferido")
    all_l = run("lootAll")
    check(len(all_l) == 9, f"sem busca, Pegar tudo deveria pegar os 9 itens: {all_l}")

    type_text("lata")
    t = run("transferAll")
    check(t == ["Lata de feijão", "Lata de feijão"], f"com busca 'lata', Transferir tudo deveria mandar so as latas: {t}")
    l = run("lootAll")
    check(l == ["Lata de feijão", "Lata de feijão"], f"com busca 'lata', Pegar tudo deveria pegar so as latas: {l}")
    type_text("martelo")
    t = run("transferAll")
    check(t == [], f"com busca 'martelo' (favorito), Transferir tudo nao deveria mandar nada: {t}")
    type_text("ferramentas")
    l = run("lootAll")
    check(l == ["Martelo", "Pregos"], f"Pegar tudo com busca por categoria: {l}")
    type_text("")
    print("5) Transferir tudo / Pegar tudo: sem busca = vanilla; com busca so os itens que casam (favoritos continuam protegidos)")


# ---------- 6) ligar/desligar ---------------------------------------------------------------------
def check_toggle():
    type_text("lata")
    check(len(names()) == 1, "pre-condicao: filtro ativo")
    set_option(False)
    tick_options()
    check(L("__pages().inv.rzSearch:getIsVisible()") is False, "desligar a opcao deveria esconder a caixa")
    check(L("__pages().inv.inventoryPane.rzSearchTerms") is None, "desligar deveria limpar o filtro")
    check(len(names()) == 8, "desligar deveria mostrar todos os itens de novo")
    check(L('__pages().inv.rzSearch.text') == "", "desligar deveria limpar o texto da caixa")
    # layout vanilla de volta: o update do vanilla roda direto (wrapper inativo)
    for _ in range(3):
        lua.execute("__pages().inv:update(); __vanilla:update()")
    check(L("__pages().inv.inventoryPane.y") == L("__vanilla.inventoryPane.y"), "com a busca desligada o painel deveria voltar ao y vanilla")
    check(L("__pages().inv.inventoryPane.height") == L("__vanilla.inventoryPane.height"), "com a busca desligada a altura deveria voltar ao vanilla")
    set_option(True)
    tick_options()
    check(L("__pages().inv.rzSearch:getIsVisible()") is True, "ligar a opcao deveria mostrar a caixa")
    for _ in range(3):
        lua.execute("__pages().inv:update()")
    check(L("__pages().inv.inventoryPane.y") == L("__vanilla.inventoryPane.y") + L("__pages().inv.rzSearch.height"), "ligar deveria deslocar o painel de novo")
    print("6) opcao: desligar esconde a caixa, limpa o filtro e devolve o layout vanilla; ligar volta")


# ---------- 7) erro forcado ---------------------------------------------------------------------
def check_error():
    lua.execute("RZUI.Skin.state['search'].errors = 0; RZUI.Skin.state['search'].disabled = false")
    lua.execute('__savedParse = RZUI.Search.parse; RZUI.Search.parse = function() error("erro forcado da busca") end')
    try:
        # o jogo (Java) chama onTextChange a cada tecla: o erro nao pode escapar nem se repetir sem controle
        escaped = lua.eval('(function() local e = __pages().inv.rzSearch; local ok = pcall(e.onTextChange, e); return not ok end)()')
        check(escaped is False, "o erro da busca escapou do onTextChange (o jogo registraria um erro Lua a cada tecla)")
        lua.execute("__pages().inv:update(); __pages().inv.inventoryPane:refreshContainer()")
    finally:
        lua.execute("RZUI.Search.parse = __savedParse")
    check(L("RZUI.Skin.state['search'].errors") >= 1, "o erro da busca deveria ser contado como falha da skin")
    check(len(names()) == 8, "apos erro no kit a lista deveria continuar completa")
    check(L("__pages().inv.inventoryPane.rzSearchTerms") is None, "apos erro o filtro deveria ser descartado")
    lua.execute("RZUI.Skin.state['search'].errors = 0")
    print("7) erro no kit: contado como falha, nao escapa do onTextChange, filtro descartado, janela segue")

check_pure()
check_entry_and_layout()
check_filter()
check_transfer()
check_toggle()
check_error()

if failures:
    print(f"\n{len(failures)} FALHA(S)")
    sys.exit(1)
print("\nTodos os testes da busca passaram.")
