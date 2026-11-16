#!/usr/bin/env python3
"""Teste offline do PAINEL DE EQUIPAMENTO e do GUARDA-ROUPA (RZUI/Equip/*).

O jogo nao e carregado. O Lua REAL de Catalog/Actions/Outfits/Slot/Panel/Wardrobe roda sobre o motor
simulado de test_kit_offline.py + replicas minimas do que o painel toca (personagem, itens,
containers, hotbar, funcoes do menu de contexto, ISInventoryPage/ISInventoryPane).

Confere:
  1. catalogo: local -> caixa, desconhecido cai em `acc`, ignorados, camadas em ordem, maos, bolsa, soma de protecao;
  2. acoes chamam as funcoes do jogo certas (vestir, tirar, mao com duas maos, trocar, hotbar, chao,
     tirar tudo de fora para dentro e vestir de volta de dentro para fora);
  3. guarda-roupa: salvar (com/sem mochila e cinto), achar por id e por tipo, faltando, vestir so o que
     falta, trocar guardando cada peca onde as da mesma categoria ja ficam, renomear, apagar, modData;
  4. painel: 14 caixas + 2 maos + hotbar; layout sem sobreposicao e dentro da janela em 3 tamanhos de
     fonte; dados nas caixas; arrastar/soltar nos dois sentidos, chao, destino invalido; acoplar segue o
     inventario (esquerda/direita/sem espaco); soltar guarda posicao e tamanho; olho e camisa;
  5. entrada: botao so no inventario do jogador, esconder equipado filtra a lista, opcao desligada;
  6. previas PNG do painel e do guarda-roupa.
Requisitos: pip install lupa pillow. Uso: python test_equip_offline.py [--out DIR]
"""
import argparse
import pathlib
import sys
import tempfile

import test_kit_offline as K

lua, check, failures = K.lua, K.check, K.failures

lua.execute(r'''
local function derive(base, name) return base:derive(name) end
function table.wipe(t) for k in pairs(t) do t[k] = nil end return t end
function instanceof(o, cls) return type(o) == "table" and o._item == true end
function getTextOrNull(k) return nil end
function getText(k, a, b, c)
  local s = k
  if a ~= nil then s = s .. "|" .. tostring(a) end
  if b ~= nil then s = s .. "|" .. tostring(b) end
  if c ~= nil then s = s .. "|" .. tostring(c) end
  return s
end
IsoDirections = { S = "S" }
__fontOpt = 3
function getCore()
  return { getScreenWidth = function() return 1280 end, getScreenHeight = function() return 720 end,
           getOptionFontSizeReal = function() return __fontOpt end }
end
function getMouseX() return __mouse.x end
function getMouseY() return __mouse.y end
__mouseDown = false
function isMouseButtonDown(b) return __mouseDown end
__uis = {}
UIManager.getUI = function() return { size = function() return #__uis end, get = function(_, i) return __uis[i + 1] end } end

-- ItemBodyLocation: objetos unicos por nome (como as constantes do jogo)
ItemBodyLocation = setmetatable({}, { __index = function(t, k)
  local v = { name = k }
  rawset(t, k, v)
  return v
end })

-- arrastar e soltar do jogo
ISMouseDrag = {}
ISInventoryPane = { getActualItems = function(items) return items end }
package.loaded["ISUI/ISInventoryPane"] = true
ISInventoryItem = nil

-- subsistemas que o painel usa
ISUI3DModel = ISUIElement:derive("ISUI3DModel")
function ISUI3DModel:new(x, y, w, h) return ISUIElement.new(self, x, y, w, h) end
function ISUI3DModel:setOutfitName() end
function ISUI3DModel:setState() end
function ISUI3DModel:setDirection() end
function ISUI3DModel:setIsometric() end
function ISUI3DModel:setCharacter(c) self.char = c; __charSets = (__charSets or 0) + 1 end
package.loaded["ISUI/ISUI3DModel"] = true
ISToolTipInv = ISUIElement:derive("ISToolTipInv")
function ISToolTipInv:new(item) local o = ISUIElement.new(self, 0, 0, 10, 10); o.item = item; return o end
function ISToolTipInv:setItem(i) self.item = i end
function ISToolTipInv:setOwner() end
function ISToolTipInv:setCharacter() end
package.loaded["ISUI/ISToolTipInv"] = true
ISTextBox = ISPanel:derive("ISTextBox")
function ISTextBox:new(x, y, w, h, text, default, target, onclick, pn)
  local o = ISPanel.new(self, x, y, w, h); o.target, o.onclick, o.defaultText = target, onclick, default
  __lastTextBox = o
  return o
end
package.loaded["ISUI/ISTextBox"] = true
ISModalDialog = ISPanel:derive("ISModalDialog")
function ISModalDialog:new(x, y, w, h, text, yesno, target, onclick, pn)
  local o = ISPanel.new(self, x, y, w, h); o.target, o.onclick = target, onclick
  __lastModal = o
  return o
end
package.loaded["ISUI/ISModalDialog"] = true
function ISCollapsableWindow:setResizable(v) self.resizable = v end
function ISCollapsableWindow:close() self.visible = false end
function ISCollapsableWindow:removeChild(c)
  for i, x in ipairs(self.children) do if x == c then table.remove(self.children, i) break end end
end
function ISUIElement:getAbsoluteX() return self:absX() end
function ISUIElement:getAbsoluteY() return self:absY() end
function ISUIElement:getRight() return self.x + self.width end
function ISUIElement:isPointOver(x, y)
  return x >= self:absX() and y >= self:absY() and x < self:absX() + self.width and y < self:absY() + self.height
end

-- chamadas as funcoes do jogo ficam registradas
__calls = {}
local function call(name, ...) table.insert(__calls, { name = name, args = { ... } }) end
ISInventoryPaneContextMenu = {
  onWearItems = function(items, pn) call("wear", items[1], pn) end,
  unequipItem = function(item, pn) call("unequip", item, pn) end,
  equipWeapon = function(item, primary, two, pn) call("equipWeapon", item, primary, two, pn) end,
  dropItem = function(item, pn) call("drop", item, pn) end,
  createMenu = function(pn, inv, items, x, y) call("menu", items[1], pn) end,
}
ISTimedActionQueue = { add = function(a) call("queue", a) end }
ISInventoryTransferUtil = { newInventoryTransferAction = function(p, item, src, dest) return { kind = "transfer", item = item, dest = dest } end }

-- itens, containers, personagem
local nextId = 100
function __item(name, o)
  o = o or {}
  nextId = nextId + 1
  local it = { _item = true, id = nextId, name = name, ftype = o.ftype or ("Base." .. name), loc = o.loc, bag = o.bag,
               cat = o.cat or "Clothing", bite = o.bite or 0, scratch = o.scratch or 0, ins = o.ins or 0,
               twoHands = o.twoHands, attach = o.attach, fav = o.fav, hidden = o.hidden }
  function it:getID() return self.id end
  function it:getFullType() return self.ftype end
  function it:getDisplayName() return self.name end
  function it:getName() return self.name end
  function it:getTexture() return { path = "media/ui/RZUI/icons/shirt_24.png" } end
  function it:isHidden() return self.hidden == true end
  function it:IsClothing() return self.loc ~= nil end
  function it:IsInventoryContainer() return self.bag ~= nil end
  function it:canBeEquipped() return self.bag or "" end
  function it:getBodyLocation() return self.loc end
  function it:isFavorite() return self.fav == true end
  function it:isBroken() return false end
  function it:getAttachmentType() return self.attach end
  function it:getContainer() return self.container end
  function it:getDisplayCategory() return self.cat end
  function it:getCategory() return self.cat end
  function it:isRequiresEquippedBothHands() return self.twoHands == true end
  function it:getBiteDefense() return self.bite end
  function it:getScratchDefense() return self.scratch end
  function it:getInsulation() return self.ins end
  return it
end
function __container(name)
  local c = { name = name, list = {}, room = true }
  function c:getItems() local l = self.list; return { size = function() return #l end, get = function(_, i) return l[i + 1] end } end
  function c:add(it) table.insert(self.list, it); it.container = self; return it end
  function c:hasRoomFor() return self.room end
  function c:isInCharacterInventory() return self.mine ~= false end
  return c
end
function __player()
  local p = { pn = 0, worn = {}, primary = nil, secondary = nil, md = {}, inv = __container("inv") }
  function p:getPlayerNum() return self.pn end
  function p:getModData() return self.md end
  function p:isDead() return false end
  function p:getInventory() return self.inv end
  function p:getPrimaryHandItem() return self.primary end
  function p:getSecondaryHandItem() return self.secondary end
  function p:isEquipped(it)
    if it == self.primary or it == self.secondary then return true end
    for _, w in ipairs(self.worn) do if w.item == it then return true end end
    return false
  end
  function p:getWornItems()
    local list = self.worn
    return { size = function() return #list end, get = function(_, i)
      local w = list[i + 1]
      return { getItem = function() return w.item end, getLocation = function() return w.loc end }
    end }
  end
  function p:wear(it) table.insert(self.worn, { item = it, loc = it.loc or ItemBodyLocation.BACK }); self.inv:add(it) end
  return p
end
function __reset()
  __calls = {}
  __player_ = __player()
  _G.__P = __player_
  function getSpecificPlayer(n) return __player_ end
  __hotbar = nil
  function getPlayerHotbar(n) return __hotbar end
  __page = nil
  function getPlayerInventory(n) return __page end
  function getPlayerLoot(n) return nil end
end
__reset()
''')

lua.execute(f'''
package.path = "{K.CLIENT.as_posix()}/?.lua;" .. package.path
require "RZUI/Equip/Catalog"
require "RZUI/Equip/Actions"
require "RZUI/Equip/Outfits"
require "RZUI/Equip/Slot"
require "RZUI/Equip/Panel"
require "RZUI/Equip/Wardrobe"
''')
print("Lua do painel de equipamento carregou sem erro (Catalog, Actions, Outfits, Slot, Panel, Wardrobe).")


def calls(name=None):
    n = lua.eval("#__calls")
    out = []
    for i in range(1, n + 1):
        c = lua.eval(f"__calls[{i}].name")
        if name is None or c == name:
            out.append(c)
    return out


def reset():
    lua.execute("__reset(); RZUI.Equip.reset(); RZUI.Equip.memory = {}; RZUI.EquipPanel.instances = {};"
                "RZUI.Wardrobe.instances = {}; ISMouseDrag.dragging = nil; ISMouseDrag.draggingFocus = nil;"
                "__mouseDown = false; __uis = {}; __mouse.x, __mouse.y = -1000, -1000")


# ---------- 1) catalogo --------------------------------------------------------------------------
def check_catalog():
    reset()
    check(lua.eval("RZUI.Equip.slotForLocation(ItemBodyLocation.HAT)") == "head", "HAT deveria ir para head")
    check(lua.eval("RZUI.Equip.slotForLocation(ItemBodyLocation.JACKET)") == "jacket", "JACKET -> jacket")
    check(lua.eval("RZUI.Equip.slotForLocation(ItemBodyLocation.SOCKS)") == "socks", "SOCKS -> socks")
    check(lua.eval("RZUI.Equip.slotForLocation(ItemBodyLocation.COISA_NOVA_DE_MOD)") == "acc",
          "local desconhecido deveria cair em acc")
    check(lua.eval("RZUI.Equip.isIgnoredLocation(ItemBodyLocation.BANDAGE)") is True, "BANDAGE deveria ser ignorado")

    ids = [lua.eval(f"RZUI.Equip.SLOTS[{i}].id") for i in range(1, lua.eval("#RZUI.Equip.SLOTS") + 1)]
    check(len(ids) == 14 and len(set(ids)) == 14, f"esperava 14 caixas unicas, veio {ids}")
    check(lua.eval("#RZUI.Equip.slotsOf('L')") == 7 and lua.eval("#RZUI.Equip.slotsOf('R')") == 7, "7 caixas de cada lado")
    # um local nao pode estar em duas caixas
    seen = {}
    dup = lua.eval('''(function()
      local seen, dup = {}, nil
      for _, s in ipairs(RZUI.Equip.SLOTS) do for _, n in ipairs(s.locs) do
        if seen[n] then dup = n end; seen[n] = true end end
      for _, n in ipairs(RZUI.Equip.IGNORED) do if seen[n] then dup = n end end
      return dup end)()''')
    check(dup is None, f"local em duas caixas: {dup}")

    lua.execute('''
      local P = __P
      __shirt = __item("Camisa", { loc = ItemBodyLocation.SHIRT })
      __tshirt = __item("Camiseta", { loc = ItemBodyLocation.TSHIRT, bite = 2, ins = 1 })
      __hat = __item("Bone", { loc = ItemBodyLocation.HAT, scratch = 3 })
      __bag = __item("Mochila", { bag = ItemBodyLocation.BACK, cat = "Container" })
      __band = __item("Curativo", { loc = ItemBodyLocation.BANDAGE })
      __hid = __item("Escondido", { loc = ItemBodyLocation.SHOES, hidden = true })
      P:wear(__tshirt); P:wear(__shirt); P:wear(__hat); P:wear(__bag); P:wear(__band); P:wear(__hid)
    ''')
    lua.execute("__by, __all = RZUI.Equip.collect(__P)")
    check(lua.eval("#__all") == 4, "collect deveria ignorar curativo e escondido (4 pecas)")
    check(lua.eval("#__by.torso") == 2 and lua.eval("__by.torso[1] == __tshirt and __by.torso[2] == __shirt"),
          "camadas do tronco fora de ordem (de dentro para fora)")
    check(lua.eval("__by.head[1] == __hat") and lua.eval("__by.bag[1] == __bag"), "bone/mochila na caixa errada")
    check(lua.eval("RZUI.Equip.slotForItem(__bag)") == "bag", "mochila deveria ser da caixa bag")
    check(lua.eval("RZUI.Equip.isWearable(__bag)") is True, "mochila e vestivel")
    check(lua.eval("RZUI.Equip.isWearable(__item('Pedra', { cat = 'Misc' }))") is False, "pedra nao e vestivel")
    st = lua.eval("RZUI.Equip.stats({ __tshirt, __hat })")
    check(st["bite"] == 2 and st["scratch"] == 3 and st["insulation"] == 1 and st["count"] == 2, "soma de protecao errada")
    lua.execute("__P.primary = __hat; __P.secondary = __hat")
    check(lua.eval("select(3, RZUI.Equip.hands(__P))") is True, "mesmo item nas duas maos = both")
    print("1) catalogo: 14 caixas, local->caixa, camadas, maos, soma de protecao")


# ---------- 2) acoes -----------------------------------------------------------------------------
def check_actions():
    reset()
    lua.execute('''
      __shirt = __item("Camisa", { loc = ItemBodyLocation.SHIRT }); __P.inv:add(__shirt)
      __pants = __item("Calca", { loc = ItemBodyLocation.PANTS }); __P:wear(__pants)
      __axe = __item("Machado", { cat = "Weapon", twoHands = true }); __P.inv:add(__axe)
      __knife = __item("Faca", { cat = "Weapon", attach = "Knife" }); __P.inv:add(__knife)
      __fav = __item("Relogio", { cat = "Weapon", fav = true }); __P.inv:add(__fav)
    ''')
    lua.execute("RZUI.Equip.wear(__P, __shirt)")
    check(calls() == ["wear"] and lua.eval("__calls[1].args[1] == __shirt and __calls[1].args[2] == 0"), "wear deveria chamar onWearItems")
    lua.execute("__calls = {}")
    check(lua.eval("RZUI.Equip.wear(__P, __pants)") is False, "nao veste o que ja esta vestido")
    check(lua.eval("RZUI.Equip.wear(__P, __axe)") is False, "nao veste o que nao e roupa")
    lua.execute("RZUI.Equip.unwear(__P, __pants)")
    check(calls() == ["unequip"], "unwear deveria chamar unequipItem")

    lua.execute("__calls = {}; RZUI.Equip.equipHand(__P, __axe, true)")
    check(lua.eval("__calls[1].args[2] == true and __calls[1].args[3] == true"), "machado: mao principal e duas maos")
    lua.execute("__calls = {}; RZUI.Equip.equipHand(__P, __knife, false)")
    check(lua.eval("__calls[1].args[2] == false and __calls[1].args[3] == false"), "faca: mao secundaria, uma mao")

    lua.execute("__calls = {}; __P.primary = __knife; __P.secondary = __axe; RZUI.Equip.swapHands(__P)")
    check(calls() == ["equipWeapon", "equipWeapon"], "trocar maos = dois equipWeapon")
    check(lua.eval("__calls[1].args[1] == __axe and __calls[1].args[2] == true and __calls[2].args[1] == __knife and __calls[2].args[2] == false"),
          "trocar maos: itens ou maos invertidos")
    lua.execute("__calls = {}; __P.primary = __axe; __P.secondary = __axe")
    check(lua.eval("RZUI.Equip.swapHands(__P)") is False, "item nas duas maos nao troca")

    # chao
    lua.execute("__calls = {}")
    check(lua.eval("RZUI.Equip.drop(__P, __fav)") is False and not calls(), "favorito nao e solto")
    lua.execute("RZUI.Equip.drop(__P, __knife)")
    check(calls() == ["drop"], "drop deveria chamar dropItem")

    # hotbar
    lua.execute('''
      __attached = {}
      __hotbar = { availableSlot = { { slotType = "Back", name = "Back", def = { attachments = { Knife = "knifeModel" } } },
                                     { slotType = "Belt", name = "Belt", def = { attachments = { Hammer = "h" } } } },
                   attachedItems = __attached,
                   canBeAttached = function(self, slot, item) return slot.def.attachments[item:getAttachmentType()] ~= nil end,
                   attachItem = function(self, item, slot, idx, def, anim) table.insert(__calls, { name = "attach", args = { item, slot, idx, anim } }) end,
                   removeItem = function(self, item, anim) table.insert(__calls, { name = "detach", args = { item, anim } }) end,
                   isInHotbar = function(self, item) for _, v in pairs(self.attachedItems) do if v == item then return true end end return false end }
    ''')
    lua.execute("__calls = {}")
    check(lua.eval("RZUI.Equip.canAttach(__P, __knife, 1)") is True, "faca cabe no ponto 1")
    check(lua.eval("RZUI.Equip.canAttach(__P, __knife, 2)") is False, "faca nao cabe no ponto 2")
    lua.execute("RZUI.Equip.attach(__P, __knife, 1)")
    check(calls() == ["attach"] and lua.eval("__calls[1].args[2] == 'knifeModel' and __calls[1].args[3] == 1 and __calls[1].args[4] == true"),
          "attach deveria passar o modelo do slot, o indice e doAnim=true")
    lua.execute("__attached[1] = __knife; __calls = {}; RZUI.Equip.detach(__P, __knife)")
    check(calls() == ["detach"], "detach deveria remover do hotbar")

    # tirar tudo / vestir de volta
    reset()
    lua.execute('''
      __a = __item("Camiseta", { loc = ItemBodyLocation.TSHIRT }); __b = __item("Camisa", { loc = ItemBodyLocation.SHIRT })
      __c = __item("Casaco", { loc = ItemBodyLocation.JACKET })
      __P:wear(__a); __P:wear(__b); __P:wear(__c)
    ''')
    check(lua.eval("RZUI.Equip.isStripped(__P)") is False, "nao esta 'tirado' no inicio")
    lua.execute("RZUI.Equip.toggleStrip(__P)")
    check(calls() == ["unequip", "unequip", "unequip"], "tirar tudo = 3 unequip")
    check(lua.eval("__calls[1].args[1] == __c and __calls[3].args[1] == __a"), "tirar tudo deveria ir de fora para dentro")
    check(lua.eval("RZUI.Equip.isStripped(__P)") is True, "depois de tirar tudo, isStripped")
    # simula o jogo tirando: nada mais vestido; pecas continuam no inventario
    lua.execute("__calls = {}; __P.worn = {}; RZUI.Equip.toggleStrip(__P)")
    check(calls() == ["wear", "wear", "wear"], "vestir de volta = 3 wear")
    check(lua.eval("__calls[1].args[1] == __a and __calls[3].args[1] == __c"), "vestir de volta deveria ir de dentro para fora")
    check(lua.eval("RZUI.Equip.isStripped(__P)") is False, "memoria limpa depois de vestir de volta")
    # peca que sumiu e pulada
    lua.execute("__P.worn = {}; RZUI.Equip.stripAll(__P)")  # nada vestido => false e sem memoria
    check(lua.eval("RZUI.Equip.isStripped(__P)") is False, "sem nada vestido nao ha o que lembrar")
    print("2) acoes: vestir, tirar, maos, trocar, hotbar, chao, tirar tudo / vestir de volta")


# ---------- 3) guarda-roupa ------------------------------------------------------------------------
def check_outfits():
    reset()
    lua.execute('''
      __bagInv = __container("mochila"); __P.inv.bagContainer = __bagInv
      __a = __item("Camiseta", { loc = ItemBodyLocation.TSHIRT, ftype = "Base.Tshirt" })
      __b = __item("Calca", { loc = ItemBodyLocation.PANTS, ftype = "Base.Pants" })
      __belt = __item("Cinto", { loc = ItemBodyLocation.BELT, ftype = "Base.Belt" })
      __bag = __item("Mochila", { bag = ItemBodyLocation.BACK, ftype = "Base.Bag", cat = "Container" })
      __P:wear(__a); __P:wear(__b); __P:wear(__belt); __P:wear(__bag)
    ''')
    lua.execute('__o1 = RZUI.Equip.saveOutfit(__P, "Dia a dia", "star", false, false)')
    check(lua.eval("#__o1.pieces") == 2, "sem mochila e sem cinto: 2 pecas")
    lua.execute('__o2 = RZUI.Equip.saveOutfit(__P, "Tudo", "hanger", true, true)')
    check(lua.eval("#__o2.pieces") == 4, "com mochila e cinto: 4 pecas")
    check(lua.eval("__P.md.RZUI_Outfits.list[2] == __o2 and #__P.md.RZUI_Outfits.list == 2"), "modData nao guardou os conjuntos")
    check(lua.eval("__o1.id ~= __o2.id"), "ids repetidos")

    # achar por id e por tipo
    lua.execute('''
      __st, __rows = RZUI.Equip.outfitStatus(__P, __o1)
    ''')
    check(lua.eval("__st.found == 2 and __st.worn == 2 and __st.missing == 0"), "status do conjunto vestido")
    # tira a calca (continua no inventario) e troca a camiseta por outra do mesmo tipo
    lua.execute('''
      __P.worn = { __P.worn[1] }                      -- so a camiseta vestida
      __a2 = __item("Camiseta 2", { loc = ItemBodyLocation.TSHIRT, ftype = "Base.Tshirt" })
      __P.inv:add(__a2)
      __P.worn = {}                                   -- ninguem vestido
      __st = RZUI.Equip.outfitStatus(__P, __o1)
    ''')
    check(lua.eval("__st.found == 2 and __st.worn == 0"), "pecas no inventario devem ser achadas, nao vestidas")
    lua.execute("__calls = {}; __n = RZUI.Equip.wearOutfit(__P, __o1)")
    check(lua.eval("__n") == 2 and calls() == ["wear", "wear"], "wearOutfit deveria vestir as 2 pecas")
    # peca que sumiu = faltando
    lua.execute('''
      table.remove(__P.inv.list, 2)     -- some a calca
      __st = RZUI.Equip.outfitStatus(__P, __o1)
    ''')
    check(lua.eval("__st.missing") == 1 and lua.eval("__st.found") == 1, "calca sumiu: 1 faltando")

    # achar pelo id exato antes do tipo
    lua.execute('''
      __twin = __item("Gemea", { loc = ItemBodyLocation.TSHIRT, ftype = "Base.Tshirt" }); __P.inv:add(__twin)
      __r = RZUI.Equip.resolve(__P, __o1)
    ''')
    check(lua.eval("__r[1].item == __a"), "deveria achar a peca exata (mesmo id) antes de uma do mesmo tipo")

    # trocar: tira o que nao e do conjunto e guarda onde a categoria ja fica
    reset()
    lua.execute('''
      __bagInv = __container("mochila")
      __P.inv.items2 = nil
      __shirt = __item("Camisa", { loc = ItemBodyLocation.SHIRT, ftype = "Base.Shirt" })
      __pants = __item("Calca", { loc = ItemBodyLocation.PANTS, ftype = "Base.Pants" })
      __coat = __item("Casaco", { loc = ItemBodyLocation.JACKET, ftype = "Base.Coat" })
      __P:wear(__shirt); __P:wear(__pants)
      __o = RZUI.Equip.saveOutfit(__P, "Casual", "figure", false, false)
      __P:wear(__coat)
      __bagInv:add(__item("Outro casaco", { loc = ItemBodyLocation.JACKET, ftype = "Base.Coat2" }))
      __getBags = RZUI.Equip.reachContainers
      RZUI.Equip.reachContainers = function(p) return { p:getInventory(), __bagInv } end
      __calls = {}
    ''')
    lua.execute("RZUI.Equip.switchToOutfit(__P, __o)")
    names = calls()
    check(names.count("unequip") == 1, f"trocar: so o casaco sai (veio {names})")
    check(lua.eval("__calls[1].args[1] == __coat"), "trocar tirou a peca errada")
    check("queue" in names, "peca tirada deveria ser guardada na mochila que ja tem casacos")
    check(lua.eval("__calls[2].args[1].dest == __bagInv"), "a peca deveria ir para a mochila dos casacos")
    lua.execute("RZUI.Equip.reachContainers = __getBags")

    # renomear / simbolo / atualizar / apagar
    lua.execute('RZUI.Equip.renameOutfit(__o, "Novo nome", "car"); RZUI.Equip.renameOutfit(__o, "", nil)')
    check(lua.eval("__o.name == 'Novo nome' and __o.symbol == 'car'"), "renomear: nome vazio nao pode apagar o nome")
    lua.execute("__before = #__o.pieces; RZUI.Equip.updateOutfit(__P, __o)")
    check(lua.eval("#__o.pieces") == 3, "atualizar deveria regravar com o que veste agora (3 pecas)")
    check(lua.eval("RZUI.Equip.deleteOutfit(__P, __o.id)") is True and lua.eval("#RZUI.Equip.outfits(__P)") == 0, "apagar")
    check(lua.eval("RZUI.Equip.deleteOutfit(__P, 9999)") is False, "apagar id inexistente")
    print("3) guarda-roupa: salvar, achar (id/tipo), faltando, vestir, trocar e guardar, renomear, apagar")


# ---------- 4) painel ------------------------------------------------------------------------------
def open_panel(font_h=None):
    reset()
    lua.execute('''
      __page = ISPanel:new(600, 40, 400, 500)
      __page.isCollapsed = false
      function __page:getAbsoluteX() return self.x end
      function __page:getAbsoluteY() return self.y end
      __uis = { __page }
      __shirt = __item("Camisa", { loc = ItemBodyLocation.SHIRT }); __jacket = __item("Casaco", { loc = ItemBodyLocation.JACKET })
      __hat = __item("Bone", { loc = ItemBodyLocation.HAT }); __bag = __item("Mochila", { bag = ItemBodyLocation.BACK, cat = "Container" })
      __tee = __item("Camiseta", { loc = ItemBodyLocation.TSHIRT })
      __P:wear(__tee); __P:wear(__shirt); __P:wear(__jacket); __P:wear(__hat); __P:wear(__bag)
      __knife = __item("Faca", { cat = "Weapon", attach = "Knife" }); __P.inv:add(__knife); __P.primary = __knife
      __pants = __item("Calca", { loc = ItemBodyLocation.PANTS }); __P.inv:add(__pants)
      __hotbar = { availableSlot = { { slotType = "Back", name = "Costas", def = { attachments = { Knife = "k" } } },
                                     { slotType = "Belt", name = "Cinto", def = { attachments = { Hammer = "h" } } } },
                   attachedItems = {},
                   canBeAttached = function(self, slot, item) return slot.def.attachments[item:getAttachmentType()] ~= nil end,
                   attachItem = function(self, item, slot, idx, def, anim) table.insert(__calls, { name = "attach", args = { item, slot, idx, anim } }) end,
                   removeItem = function(self, item, anim) table.insert(__calls, { name = "detach", args = { item } }) end,
                   isInHotbar = function(self, item) return false end, doMenu = function(self, i) table.insert(__calls, { name = "hotbarMenu", args = { i } }) end }
      __panel = RZUI.EquipPanel.open(__P, __page)
    ''')
    return lua.eval("__panel")


def slot_rects(panel_expr="__panel"):
    return lua.eval(f'''(function()
      local out = {{}}
      for id, s in pairs({panel_expr}.slots) do out[#out + 1] = {{ id = id, x = s.x, y = s.y, w = s.width, h = s.height }} end
      for k, s in pairs({panel_expr}.hands) do out[#out + 1] = {{ id = "hand_" .. k, x = s.x, y = s.y, w = s.width, h = s.height }} end
      for i, s in ipairs({panel_expr}.hotbarSlots) do out[#out + 1] = {{ id = "hotbar" .. i, x = s.x, y = s.y, w = s.width, h = s.height }} end
      local a = {panel_expr}.avatar
      out[#out + 1] = {{ id = "avatar", x = a.x, y = a.y, w = a.width, h = a.height }}
      out[#out + 1] = {{ id = "swap", x = {panel_expr}.btnSwap.x, y = {panel_expr}.btnSwap.y, w = {panel_expr}.btnSwap.width, h = {panel_expr}.btnSwap.height }}
      local f = {panel_expr}.floorRect
      out[#out + 1] = {{ id = "floor", x = f.x, y = f.y, w = f.w, h = f.h }}
      return out end)()''')


def rects_list(rs):
    return [(rs[i]["id"], rs[i]["x"], rs[i]["y"], rs[i]["w"], rs[i]["h"]) for i in range(1, len(rs) + 1)]


def check_layout(tag):
    p = open_panel()
    w, h = lua.eval("__panel.width"), lua.eval("__panel.height")
    rl = rects_list(slot_rects())
    check(len([r for r in rl if r[0].startswith("hand_")]) == 2, "faltam as 2 maos")
    check(len([r for r in rl if r[0].startswith("hotbar")]) == 2, "hotbar deveria ter 2 pontos")
    check(len([r for r in rl if not r[0].startswith(("hand_", "hotbar", "avatar", "swap", "floor"))]) == 14, "faltam caixas de roupa")
    for (id_, x, y, ww, hh) in rl:
        check(x >= 0 and y >= 0 and x + ww <= w and y + hh <= h, f"[{tag}] {id_} fora da janela ({x},{y},{ww},{hh}) em {w}x{h}")
    for i in range(len(rl)):
        for j in range(i + 1, len(rl)):
            a, b = rl[i], rl[j]
            if a[0] == "swap" and b[0].startswith("avatar") or b[0] == "swap" and a[0] == "avatar":
                continue            # o botao de trocar fica por cima do boneco, entre as maos
            if a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]:
                check(False, f"[{tag}] {a[0]} e {b[0]} se sobrepoem")
    return p


def check_panel():
    check_layout("fonte padrao")
    # outros tamanhos de fonte
    for fh, label in ((20, "fonte grande"), (12, "fonte pequena")):
        lua.execute(f"__saved = RZUI.T.fontH.body; RZUI.T.fontH.body = {fh}")
        check_layout(label)
        lua.execute("RZUI.T.fontH.body = __saved")

    open_panel()
    # dados nas caixas
    check(lua.eval("#__panel.slots.torso.items") == 2 and lua.eval("__panel.slots.torso:topItem() == __shirt"), "tronco: 2 camadas, a de cima e a camisa")
    check(lua.eval("__panel.slots.head:topItem() == __hat and __panel.slots.bag:topItem() == __bag"), "bone/mochila nas caixas")
    check(lua.eval("__panel.hands.primary:topItem() == __knife"), "faca na mao principal")
    check(lua.eval("__panel.slots.legs:topItem() == nil"), "pernas vazias")

    # abre a lista de camadas ao clicar nos chips (lado esquerdo = chips a esquerda)
    lua.execute("__panel:openLayers(__panel.slots.torso)")
    check(lua.eval("__panel.layers ~= nil and #__panel.layers.items == 2 and __panel.layers.items[1] == __shirt"),
          "lista de camadas: de cima para baixo")
    lua.execute("__calls = {}; __panel.layers:onMouseUp(10, 8)")
    check(calls() == ["unequip"] and lua.eval("__calls[1].args[1] == __shirt") and lua.eval("__panel.layers") is None,
          "clicar numa camada tira so ela e fecha a lista")

    # --- soltar do painel de itens numa caixa ---
    lua.execute("__calls = {}; ISMouseDrag.dragging = { __pants }; ISMouseDrag.draggingFocus = { onMouseUp = function() end }")
    lua.execute("__panel.slots.legs:onMouseUp(5, 5)")
    check(calls() == ["wear"] and lua.eval("__calls[1].args[1] == __pants"), "soltar calca na caixa pernas deveria vestir")
    lua.execute("__calls = {}; ISMouseDrag.dragging = { __pants }; ISMouseDrag.draggingFocus = { onMouseUp = function() end }")
    lua.execute("__panel.slots.head:onMouseUp(5, 5)")
    check(not calls(), "calca na caixa cabeca nao pode vestir")
    # faca no ponto do hotbar / na mao secundaria
    lua.execute("__calls = {}; ISMouseDrag.dragging = { __knife }; ISMouseDrag.draggingFocus = { onMouseUp = function() end }")
    lua.execute("__panel.hotbarSlots[1]:onMouseUp(5, 5)")
    check(calls() == ["attach"], "faca no ponto 1 do hotbar prende")
    lua.execute("__calls = {}; ISMouseDrag.dragging = { __knife }; ISMouseDrag.draggingFocus = { onMouseUp = function() end }")
    lua.execute("__panel.hotbarSlots[2]:onMouseUp(5, 5)")
    check(not calls(), "faca no ponto 2 (so martelo) nao prende")
    lua.execute("__calls = {}; ISMouseDrag.dragging = { __pants }; ISMouseDrag.draggingFocus = { onMouseUp = function() end }")
    lua.execute("__panel.hands.secondary:onMouseUp(5, 5)")
    check(calls() == ["equipWeapon"] and lua.eval("__calls[1].args[2] == false"), "item na mao esquerda")

    # --- arrastar de uma caixa ---
    lua.execute("ISMouseDrag.dragging = nil; ISMouseDrag.draggingFocus = nil; __calls = {}")
    lua.execute("local s = __panel.slots.head; s:onMouseDown(10, 10); __mouse.x, __mouse.y = s:absX() + 30, s:absY() + 30; s:onMouseMove(0, 0)")
    check(lua.eval("ISMouseDrag.dragging ~= nil and ISMouseDrag.dragging[1] == __hat and ISMouseDrag.draggingFocus == __panel.slots.head"),
          "arrastar uma caixa deveria abrir o arrasto do jogo")
    # solta fora de toda janela => chao
    lua.execute("__uis = {}; __mouse.x, __mouse.y = 5, 5; __mouseDown = false; __panel:update()")
    check(calls() == ["drop"] and lua.eval("__calls[1].args[1] == __hat"), "soltar fora de tudo deveria jogar no chao")
    check(lua.eval("ISMouseDrag.dragging") is None and lua.eval("__panel.dragFrom") is None, "arrasto deveria terminar")

    # solta sobre uma janela (ex.: outra parte do painel sem caixa) => cancela
    lua.execute("ISMouseDrag.dragging = nil; ISMouseDrag.draggingFocus = nil; __calls = {}")
    lua.execute("local s = __panel.slots.head; s:onMouseDown(10, 10); __mouse.x, __mouse.y = s:absX() + 30, s:absY() + 30; s:onMouseMove(0, 0)")
    lua.execute("__uis = { __panel }; __mouse.x, __mouse.y = __panel.x + 5, __panel.y + 5; __mouseDown = false; __panel:update()")
    check(not calls() and lua.eval("ISMouseDrag.dragging") is None, "soltar sobre area morta do painel cancela sem soltar no chao")

    # solta na faixa do chao
    lua.execute("ISMouseDrag.dragging = nil; ISMouseDrag.draggingFocus = nil; __calls = {}")
    lua.execute("local s = __panel.slots.head; s:onMouseDown(10, 10); __mouse.x, __mouse.y = s:absX() + 30, s:absY() + 30; s:onMouseMove(0, 0)")
    lua.execute("__panel:onMouseUp(__panel.floorRect.x + 5, __panel.floorRect.y + 5)")
    check(calls() == ["drop"], "soltar na faixa do chao deveria soltar")

    # solta numa outra caixa nossa
    lua.execute("ISMouseDrag.dragging = nil; ISMouseDrag.draggingFocus = nil; __calls = {}")
    lua.execute("local s = __panel.hands.primary; s:onMouseDown(10, 10); __mouse.x, __mouse.y = s:absX() + 30, s:absY() + 30; s:onMouseMove(0, 0)")
    lua.execute("__panel.hands.secondary:onMouseUp(5, 5)")
    check(calls() == ["equipWeapon"] and lua.eval("ISMouseDrag.dragging") is None,
          "arrastar da mao direita para a esquerda passa o item e limpa o arrasto")

    # clique duplo tira; botao direito abre menu; clique simples nao tira
    lua.execute("__calls = {}; __panel.slots.head:onMouseDoubleClick(10, 10)")
    check(calls() == ["unequip"], "clique duplo tira")
    lua.execute("__calls = {}; __panel.slots.head:onRightMouseUp(10, 10)")
    check(calls() == ["menu"], "botao direito abre o menu do item")
    lua.execute("__calls = {}; __panel.slots.head:onMouseDown(10, 10); __panel.slots.head:onMouseUp(10, 10)")
    check(not calls(), "clique simples nao faz nada")

    # --- acoplar ---
    open_panel()
    lua.execute("__panel:update()")
    check(lua.eval("__panel.x") == 600 - lua.eval("__panel.width") and lua.eval("__panel.y") == 40, "acoplado: grudado a esquerda do inventario")
    lua.execute('__page.x = 300; PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("equip_dock_right").value = true; __panel:update()')
    check(lua.eval("__panel.x") == 700, "opcao 'direita': grudado a direita do inventario")
    lua.execute('__page.x = 1100; __panel:update()')
    check(lua.eval("__panel.x + __panel.width") <= 1280, "sem espaco a direita: vira para a esquerda")
    lua.execute('__page.x = 100; PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("equip_dock_right").value = false; __panel:update()')
    check(lua.eval("__panel.x") >= 0, "sem espaco a esquerda: vai para a direita (nao sai da tela)")
    lua.execute('PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("equip_dock_right").value = false; __page.x = 600; __panel:update()')
    lua.execute("__page.isCollapsed = true; __panel:update()")
    check(lua.eval("__panel:getIsVisible()") is False, "inventario recolhido esconde o painel")
    lua.execute("__page.isCollapsed = false; __panel:update()")

    # soltar: guarda posicao/tamanho e fica movel
    lua.execute("__panel:onToggleDock()")
    check(lua.eval("__panel.stateUI.docked") is False and lua.eval("__panel.moveWithMouse") is True and lua.eval("__panel.resizable") is True,
          "soltar: movel e redimensionavel")
    lua.execute("__panel:setX(50); __panel:setY(60); __panel:setWidth(__panel.width + 40); __panel:update(); __panel.tick = 4; __panel:update()")
    check(lua.eval("__panel.x") == 50 and lua.eval("__panel.y") == 60, "solto: nao segue mais o inventario")
    w2 = lua.eval("__panel.width")
    check(lua.eval("__panel.stateUI.w") == w2, "solto: largura guardada")
    rl = rects_list(slot_rects())
    check(all(r[1] + r[3] <= w2 and r[2] + r[4] <= lua.eval("__panel.height") for r in rl), "redimensionado: caixas dentro da janela")
    lua.execute("__panel:close()")
    check(lua.eval("RZUI.EquipPanel.instances[0]") is None and lua.eval("__P.md.RZUI_EquipUI.open") is False, "fechar limpa a instancia e grava open=false")
    lua.execute("RZUI.EquipPanel.open(__P, __page)")
    check(lua.eval("RZUI.EquipPanel.instances[0].width") == w2, "reabre com o tamanho guardado")

    # olho e camisa
    open_panel()
    lua.execute("__panel:onToggleHide()")
    check(lua.eval("__P.md.RZUI_EquipUI.hide") is True and lua.eval("__panel.btnHide.iconName") == "eye_off", "olho liga 'esconder'")
    lua.execute("__calls = {}; __panel:onToggleStrip()")
    check(calls().count("unequip") == 5, "camisa tira as 5 pecas vestidas")
    check("Redress" in lua.eval("__panel.btnStrip.tooltip") if (lua.eval("__panel:syncButtons()") or True) else False,
          "depois de tirar, a dica vira 'vestir de volta'")

    # personagem trocou (morreu): painel se fecha
    lua.execute("function getSpecificPlayer(n) return {} end; __panel:update()")
    check(lua.eval("RZUI.EquipPanel.instances[0]") is None, "painel de personagem antigo deve fechar")
    print("4) painel: layout (3 fontes), dados, arrastar/soltar, chao, acoplar/soltar, olho, camisa, troca de personagem")


# ---------- 5) guarda-roupa (janela) ------------------------------------------------------------------
def check_wardrobe():
    open_panel()
    lua.execute("__panel:onWardrobe()")
    check(lua.eval("RZUI.Wardrobe.instances[0] ~= nil"), "cabide deveria abrir o guarda-roupa")
    w = "RZUI.Wardrobe.instances[0]"
    check(lua.eval(f"{w}.avatar:getIsVisible()") is True and lua.eval(f"{w}.btnSave:getIsVisible()") is True, "modo novo: boneco e Salvar")
    check(lua.eval(f"{w}.btnWear:getIsVisible()") is False, "modo novo: sem Vestir")
    lua.execute(f"{w}:onSave()")
    check(lua.eval("__lastTextBox ~= nil"), "Salvar deveria pedir o nome")
    lua.execute('''
      local b = { internal = "OK", parent = { entry = { getText = function() return "Meu conjunto" end } } }
      __lastTextBox.onclick(__lastTextBox.target, b)
    ''')
    check(lua.eval("#RZUI.Equip.outfits(__P)") == 1 and lua.eval("RZUI.Equip.outfits(__P)[1].name") == "Meu conjunto", "conjunto salvo com o nome")
    check(lua.eval(f"{w}.sel") is not None and lua.eval(f"{w}.btnWear:getIsVisible()") is True, "depois de salvar, abre o conjunto")
    check(lua.eval(f"#{w}.list.items") == 2, "lista: 'Novo' + 1 conjunto")
    # cancelar nome vazio nao salva
    lua.execute(f"{w}.sel = nil; {w}:syncMode(); {w}:onSave()")
    lua.execute('__lastTextBox.onclick(__lastTextBox.target, { internal = "CANCEL", parent = { entry = { getText = function() return "x" end } } })')
    check(lua.eval("#RZUI.Equip.outfits(__P)") == 1, "cancelar nao salva")

    # selecionar pela lista e vestir
    lua.execute(f"{w}.list:setSelected(2); __calls = {{}}")
    lua.execute(f"{w}:onWear()")
    check(calls() == [], "tudo ja vestido: Vestir nao enfileira nada")
    lua.execute(f"__P.worn = {{}}; __calls = {{}}; {w}:onWear()")
    check(calls().count("wear") == 4, "Vestir enfileira as 4 pecas (sem mochila: o conjunto nao a inclui)")
    # desenhar nao pode dar erro nos dois modos
    K.frame([lua.eval(w)])
    lua.execute(f"{w}.sel = nil; {w}:syncMode()")
    K.frame([lua.eval(w)])
    # apagar
    lua.execute(f"{w}.list:setSelected(2); {w}:onDelete()")
    lua.execute('__lastModal.onclick(__lastModal.target, { internal = "YES" })')
    check(lua.eval("#RZUI.Equip.outfits(__P)") == 0, "excluir apaga o conjunto")
    lua.execute("__panel:close()")
    check(lua.eval("RZUI.Wardrobe.instances[0]") is None, "fechar o painel fecha o guarda-roupa")
    print("5) guarda-roupa (janela): abrir, salvar com nome, cancelar, vestir, desenhar, excluir")


# ---------- 6) entrada (inventario) -----------------------------------------------------------------
def check_entry():
    reset()
    lua.execute('''
      ISInventoryPage = ISPanel:derive("ISInventoryPage")
      package.loaded["ISUI/ISInventoryPage"] = true
      function ISInventoryPage:titleBarHeight() return 16 end
      function ISInventoryPage:createChildren()
        self.infoButton = ISButton:new(17, 1, 14, 14, "", self, function() end); self:addChild(self.infoButton)
        self.inventoryPane = ISInventoryPane:new(0, 16, self.width, self.height - 16)
        self.inventoryPane.inventoryPage = self
      end
      function ISInventoryPage:update() end
      ISInventoryPane = ISPanel:derive("ISInventoryPane")
      ISInventoryPane.getActualItems = function(items) return items end
      function ISInventoryPane:updateScrollbars() end
      function ISInventoryPane:refreshContainer()
        self.itemslist = { { name = "equipped:Camisa" }, { name = "Lata" }, { name = "keyring:Chaves" }, { name = "hotbar:Faca" } }
        self.selected = { 1 }
      end
      function __mkPage(onCharacter)
        local p = ISInventoryPage:new(0, 0, 400, 300); p.onCharacter = onCharacter; p.player = 0
        p.title = "Inventario"; p.titleFont = UIFont.Small
        p:createChildren(); return p
      end
    ''')
    # recarrega o Entry com as replicas (o Skin.wrap embrulha o metodo que existe na hora)
    lua.execute('package.loaded["RZUI/Equip/Entry"] = nil; require "RZUI/Equip/Entry"')
    lua.execute("__pp = __mkPage(true); __lp = __mkPage(false)")
    check(lua.eval("__pp.rzEquipBtn ~= nil"), "inventario do jogador deveria ter o botao do boneco")
    check(lua.eval("__lp.rzEquipBtn") is None, "janela de loot nao tem o botao")
    check(lua.eval("__pp.rzEquipBtn.iconName") == "figure", "o botao usa o icone figure")
    lua.execute("__pp:update()")
    check(lua.eval("__pp.rzEquipBtn.x") > lua.eval("__pp.infoButton:getRight()"), "botao fica depois do botao de informacoes/titulo")

    # esconder o equipado
    lua.execute("function getSpecificPlayer(n) return __P end; __pane = __pp.inventoryPane; __pane.player = 0")
    lua.execute("__pane:refreshContainer()")
    check(lua.eval("#__pane.itemslist") == 4, "sem 'esconder': lista inteira")
    lua.execute("RZUI.Equip.uiState(__P).hide = true; __pane:refreshContainer()")
    check(lua.eval("#__pane.itemslist") == 3 and lua.eval("__pane.itemslist[1].name") == "Lata", "esconder tira so o grupo 'equipped:'")
    check(lua.eval("next(__pane.selected)") is None, "selecao limpa porque as linhas mudaram")
    # janela de loot nunca filtra
    lua.execute("__lp.inventoryPane.player = 0; __lp.inventoryPane:refreshContainer()")
    check(lua.eval("#__lp.inventoryPane.itemslist") == 4, "loot nao filtra o equipado")
    # reabre sozinho se estava aberto
    lua.execute('''
      RZUI.EquipPanel.instances = {}
      RZUI.Equip.uiState(__P).open = true
      __page = __pp; __uis = { __pp }
      function getPlayerInventory(n) return __pp end
      __pp.rzEquipChecked = nil
      function __pp:getAbsoluteX() return self.x end
      function __pp:getAbsoluteY() return self.y end
      __pp.x = 700
      __pp:update()
    ''')
    check(lua.eval("RZUI.EquipPanel.instances[0] ~= nil"), "estado open=true reabre o painel ao carregar")
    # desligar a opcao
    lua.execute('PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("skin_equip").value = false; RZUI.Options.poll()')
    check(lua.eval("RZUI.EquipPanel.instances[0]") is None and lua.eval("__pp.rzEquipBtn:getIsVisible()") is False,
          "opcao desligada fecha o painel e esconde o botao")
    lua.execute('PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("skin_equip").value = true; RZUI.Options.poll()')
    check(lua.eval("__pp.rzEquipBtn:getIsVisible()") is True, "opcao ligada mostra o botao")
    print("5b) entrada: botao so no inventario do jogador, esconder equipado, reabrir, opcao liga/desliga")


# ---------- previas ----------------------------------------------------------------------------------
def previews(outdir):
    p = open_panel()
    lua.execute('__panel:update(); __panel.tick = 4; __panel:update()')
    lua.execute('__mouse.x, __mouse.y = -1000, -1000')
    px, py = lua.eval("__panel.x"), lua.eval("__panel.y")
    w, h = lua.eval("__panel.width"), lua.eval("__panel.height")
    K.rasterize(K.frame([lua.eval("__panel")]), "equip_painel.png", outdir,
                crop=(int(px) - 12, int(py) - 12, int(px) + int(w) + 12, int(py) + int(h) + 12))
    # com arrasto sobre a caixa de pernas
    lua.execute('''
      ISMouseDrag.dragging = { __pants }; ISMouseDrag.draggingFocus = { onMouseUp = function() end }
      local s = __panel.slots.legs
      __mouse.x, __mouse.y = s:absX() + 20, s:absY() + 20
    ''')
    K.rasterize(K.frame([lua.eval("__panel")]), "equip_painel_arrasto.png", outdir,
                crop=(int(px) - 12, int(py) - 12, int(px) + int(w) + 12, int(py) + int(h) + 12))
    lua.execute("ISMouseDrag.dragging = nil; ISMouseDrag.draggingFocus = nil; __mouse.x, __mouse.y = -1000, -1000")
    lua.execute("__panel:openLayers(__panel.slots.torso)")
    K.rasterize(K.frame([lua.eval("__panel")]), "equip_painel_camadas.png", outdir,
                crop=(int(px) - 12, int(py) - 12, int(px) + int(w) + 12, int(py) + int(h) + 12))
    lua.execute("__panel:closeLayers()")

    # guarda-roupa com um conjunto salvo
    lua.execute('''
      RZUI.Equip.saveOutfit(__P, "Dia a dia", "star", false, false)
      RZUI.Equip.saveOutfit(__P, "Expedicao", "backpack", true, true)
      __panel:onWardrobe()
      local w = RZUI.Wardrobe.instances[0]
      w.list:setItems((function() w:reloadList(); return w.list.items end)(), true)
    ''')
    wx, wy = lua.eval("RZUI.Wardrobe.instances[0].x"), lua.eval("RZUI.Wardrobe.instances[0].y")
    ww, wh = lua.eval("RZUI.Wardrobe.instances[0].width"), lua.eval("RZUI.Wardrobe.instances[0].height")
    crop = (int(wx) - 12, int(wy) - 12, int(wx) + int(ww) + 12, int(wy) + int(wh) + 12)
    K.rasterize(K.frame([lua.eval("RZUI.Wardrobe.instances[0]")]), "equip_guarda_roupa_novo.png", outdir, crop=crop)
    lua.execute("local w = RZUI.Wardrobe.instances[0]; w.list:setSelected(2); __P.worn = { __P.worn[1], __P.worn[2] }")
    K.rasterize(K.frame([lua.eval("RZUI.Wardrobe.instances[0]")]), "equip_guarda_roupa_conjunto.png", outdir, crop=crop)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    check_catalog()
    check_actions()
    check_outfits()
    check_panel()
    check_wardrobe()
    check_entry()
    previews(args.out)
    print(f"imagens em {args.out}")
    if failures:
        print(f"\n{len(failures)} FALHA(S)")
        sys.exit(1)
    print("\nTodos os testes offline do painel de equipamento passaram.")


if __name__ == "__main__":
    main()
