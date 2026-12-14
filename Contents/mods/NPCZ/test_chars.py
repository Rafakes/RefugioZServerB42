"""Teste offline dos Personagens do NPCZ (biblioteca, conversa, loja), sem o jogo.

Carrega o Lua REAL de shared/NPCZ_00_Constants, NPCZ_01_Core, NPCZ_05_Lines, NPCZ_40_Chars e
server/NPCZ_40_CharServer sobre stubs minimos do resto do NPCZ (registro, corpos, servidor, inventario)
e de um jogador com inventario de verdade (bolsos, mochila, itens vestidos, favoritos).

Confere: limpeza de texto (acentos, linhas, ids, marcas), saneamento do modelo, permissao de staff,
salvar/duplicar/excluir, colocar no mundo (registro quieto, sem fome, imortal, aparencia), editar
(roupa nova recria o corpo; nome novo so repinta), conversa com escolhas, marcas e condicoes,
loja com item/dinheiro (com troco)/tampinhas/zPoints, compra de joias, limite por jogador, estoque, moeda ausente,
devolucao quando o pagamento falha no meio, saudacao e falas soltas do tick.

Requer:  pip install lupa
Uso:     python test_chars.py
"""
import pathlib
import sys

from lupa import LuaRuntime

ROOT = pathlib.Path(__file__).resolve().parent / "42" / "media" / "lua"
FILES = [
    "shared/NPCZ_00_Constants.lua",
    "shared/NPCZ_01_Core.lua",
    "shared/NPCZ_05_Lines.lua",
    "shared/NPCZ_40_Chars.lua",
    "shared/NPCZ_40_Jewels.lua",
]
SERVER = "server/NPCZ_40_CharServer.lua"

PRELUDE = r"""
next = nil   -- o Kahlua do PZ nao tem next(): qualquer uso quebra aqui tambem
__ms = 1000000
function getTimestampMs() return __ms end
function isClient() return false end
function isServer() return true end
function ZombRand(n) return 0 end
function instanceof(o, cls) return type(o) == "table" and o.__class == cls end
__events = {}
Events = setmetatable({}, { __index = function(t, k)
    local e = { Add = function(fn) __events[k] = __events[k] or {}; table.insert(__events[k], fn) end }
    rawset(t, k, e); return e end })
function fire(name, ...) for _, fn in ipairs(__events[name] or {}) do fn(...) end end
__store = {}
ModData = {
  getOrCreate = function(k) __store[k] = __store[k] or {}; return __store[k] end,
  exists = function(k) return __store[k] ~= nil end,
}
SandboxVars = { NPCZ = { Enabled = true } }
__sentTo = {}
function sendServerCommand(player, module, command, args)
  table.insert(__sentTo, { player = player, module = module, command = command, args = args })
end
function sendRemoveItemFromContainer() end
function sendAddItemToContainer() end
__known = { ["Base.Axe"] = "Machado", ["Base.Nails"] = "Prego", ["Base.Money"] = "Dinheiro",
            ["Base.MoneyBundle"] = "Maco de dinheiro", ["Base.Pistol"] = "Pistola", ["Base.Apple"] = "Maca" }
function getScriptManager()
  return { FindItem = function(_, t) if __known[t] then return { getDisplayName = function() return __known[t] end,
           getIcon = function() return nil end } end return nil end }
end
"""

STUBS = r"""
-- ---------- um item e um container como o motor ----------
local uid = 0
function mkItem(fullType)
  uid = uid + 1
  local it = { __class = "InventoryItem", _t = fullType, _id = uid, _fav = false }
  function it:getFullType() return self._t end
  function it:isFavorite() return self._fav end
  function it:getContainer() return self._c end
  return it
end
function mkContainer()
  local c = { list = {} }
  function c:getItems()
    local l = self.list
    return { size = function() return #l end, get = function(_, i) return l[i + 1] end }
  end
  function c:AddItem(item)
    if type(item) == "string" then item = mkItem(item) end
    item._c = self; table.insert(self.list, item); return item
  end
  function c:Remove(item)
    for i, v in ipairs(self.list) do if v == item then table.remove(self.list, i); item._c = nil; return end end
  end
  return c
end
function mkBag()
  local bag = mkItem("Base.Bag_Schoolbag")
  bag.__class = "InventoryContainer"
  bag._inv = mkContainer()
  function bag:getInventory() return self._inv end
  return bag
end
function countType(player, fullType)
  local n = 0
  local function walk(c)
    for _, it in ipairs(c.list) do
      if it._t == fullType then n = n + 1 end
      if it._inv then walk(it._inv) end
    end
  end
  walk(player._inv)
  return n
end

function mkPlayer(name, access, x, y)
  local p = { _name = name, _access = access, _inv = mkContainer(), x = x or 100, y = y or 100, z = 0,
              _equipped = {}, md = {} }
  function p:getUsername() return self._name end
  function p:getAccessLevel() return self._access end
  function p:isAccessLevel(l) return self._access == l end
  function p:getInventory() return self._inv end
  function p:getX() return self.x end
  function p:getY() return self.y end
  function p:getZ() return self.z end
  function p:isEquipped(it) return self._equipped[it] == true end
  function p:isEquippedClothing(it) return false end
  function p:isAttachedItem(it) return false end
  function p:getModData() return self.md end
  return p
end
__players = {}

-- ---------- o NPCZ que o modulo usa ----------
NPCZ.players = function() return __players end
NPCZ.Items = { MONEY = { ["Base.Money"] = 1, ["Base.MoneyBundle"] = 100 },
  scriptInfo = function(t) return __known[t] or t end }
NPCZ.Arms = {
  known = function(t) return t == "Base.Pistol" or t == "Base.Shotgun" or t == "Base.Axe" end,
  makeItem = function(t) if __known[t] or t == "Base.Shotgun" then return mkItem(t) end return nil end,
}
NPCZ.Inventory = {
  of = function(rec) rec.inv = rec.inv or { list = { { t = "Base.Bullets9mm", n = 30 } } }; return rec.inv end,
  changed = function() end,
  cashItems = function(d)
    local out = {}
    for _ = 1, math.floor(d / 100) do out[#out + 1] = mkItem("Base.MoneyBundle") end
    for _ = 1, d % 100 do out[#out + 1] = mkItem("Base.Money") end
    return out
  end,
}
__records = {}
__emitted = {}
local seq = 0
NPCZ.Registry = {
  all = function() return __records end,
  get = function(id) return __records[tostring(id or "")] end,
  forOwner = function(owner)
    local out = {}
    for id, r in pairs(__records) do if r.owner == owner then out[id] = r end end
    return out
  end,
  emit = function(event, record, detail) table.insert(__emitted, { event = event, id = record and record.id, detail = detail }) end,
}
__bodies = {}
__dropped = {}
__restamped = {}
NPCZ.Bodies = {
  of = function(id) return __bodies[tostring(id or "")] end,
  drop = function(id, why) __bodies[id] = nil; table.insert(__dropped, id) end,
  restamp = function(rec) table.insert(__restamped, rec.id) end,
}
__said = {}
__toasts = {}
__toPlayer = {}
NPCZ.Server = {
  isStaff = function(p) return p and (p._access == "admin" or p._access == "gm") end,
  toPlayer = function(p, command, payload) table.insert(__toPlayer, { p = p, command = command, args = payload }) end,
  toast = function(p, text) table.insert(__toasts, { p = p, text = text }) end,
  playerNear = function(p, rec) return math.abs(p.x - rec.x) <= 3 and math.abs(p.y - rec.y) <= 3 end,
  npcPos = function(rec) return rec.x, rec.y, rec.z end,
  playersNear = function(x, y, range)
    local out = {}
    for _, p in ipairs(__players) do if math.abs(p.x - x) <= range and math.abs(p.y - y) <= range then out[#out + 1] = p end end
    return out
  end,
  sayText = function(rec, text, tone, force) table.insert(__said, { id = rec.id, text = text, tone = tone }); return true end,
  syncAll = function() end,
}
NPCZ.API = {
  hire = function(spec)
    seq = seq + 1
    local id = "npcz_" .. seq
    local rec = { id = id, name = spec.name, female = spec.female, skin = 1, hair = spec.hair, outfit = spec.outfit,
      role = spec.role, label = spec.label, owner = spec.owner, meta = spec.meta, x = math.floor(spec.x), y = math.floor(spec.y),
      z = spec.z or 0, hp = 3, hpMax = 3, state = "active", weapon = spec.weapon, meleeOnly = spec.meleeOnly }
    __records[id] = rec
    __bodies[id] = { body = true }
    return rec
  end,
  dismiss = function(id, why) local r = __records[id]; if r then r.state = "gone"; r.why = why end; __bodies[id] = nil end,
}

-- ---------- utilitarios do teste ----------
function send(player, command, args) fire("OnClientCommand", "NPCZ", command, player, args or {}) end
function lastTo(player, command)
  for i = #__toPlayer, 1, -1 do
    local m = __toPlayer[i]
    if m.p == player and m.command == command then return m.args end
  end
  return nil
end
function lastToast(player)
  for i = #__toasts, 1, -1 do if __toasts[i].p == player then return __toasts[i].text end end
  return ""
end
function firstChar() for _, def in pairs(NPCZ.CharServer.all()) do return def end end
"""

lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(PRELUDE)
for rel in FILES:
    lua.execute((ROOT / rel).read_text(encoding="utf-8"), )
lua.execute(STUBS)
lua.execute((ROOT / SERVER).read_text(encoding="utf-8"))
G = lua.globals()

failures = []


def check(cond, msg):
    print(("  ok  " if cond else "  FALHOU  ") + msg)
    if not cond:
        failures.append(msg)


def L(src):
    return lua.eval(src)


def run(src):
    lua.execute(src)


print("1. limpeza de texto e saneamento")
check(L('NPCZ.Chars.cleanText("Olá, João! Ação\\tfeita", 60)') == "Ola, Joao! Acao feita", "acentos viram letras simples, tab vira espaco")
check(L('NPCZ.Chars.cleanText("linha um  \\n\\n\\n\\nlinha dois", 60, true)') == "linha um\n\nlinha dois", "multilinha: no maximo uma linha em branco")
check(L('NPCZ.Chars.cleanText("abc\\ndef", 60, false)') == "abcdef", "sem multilinha a quebra some")
check(L('NPCZ.Chars.cleanKey("Ajudou a Vila!")') == "ajudou_a_vila", "marca: minusculas, _ no lugar do espaco")
check(L('NPCZ.Chars.cleanNeed("!Viu o Corpo")') == "!viu_o_corpo", "condicao negada mantem o !")
check(L('#NPCZ.Chars.cleanLines("a\\n\\n b \\nc")') == 3, "lista de falas: uma por linha, vazias fora")
run('''
__def = NPCZ.Chars.sanitize({ name = "Zé", title = "Guardião do Portão", skin = 9, beard = "Full", female = true,
  weapon = "Shotgun", nodes = {
    { id = "Início", text = "Bem-vindo.", choices = { { text = "Ir", go = "nao_existe" }, { text = "Loja", go = "@shop" },
      { text = "", go = "@end" } } },
    { id = "início", text = "duplicado" },
  }, shop = { offers = { { gives = { { k = "item", t = "Axe", n = 2 } }, costs = { { k = "money", n = 30 }, { k = "bogus", n = 1 } } },
                        { gives = {}, costs = { { k = "money", n = 1 } } } } } }, "c9")
''')
check(L('__def.name') == "Ze" and L('__def.title') == "Guardiao do Portao", "nome e titulo limpos")
check(L('__def.skin') == 5 and L('__def.beard') == "", "pele limitada a 5; mulher sem barba")
check(L('__def.weapon') == "Base.Shotgun", "tipo sem modulo ganha Base.")
check(L('#__def.nodes') == 1 and L('__def.nodes[1].id') == "inicio", "id de trecho limpo; duplicado descartado")
check(L('__def.nodes[1].choices[1].go') == "@end", "escolha para trecho inexistente encerra")
check(L('#__def.nodes[1].choices') == 2, "escolha sem texto descartada")
check(L('__def.start') == "inicio", "inicio cai no primeiro trecho")
check(L('#__def.shop.offers') == 1 and L('#__def.shop.offers[1].costs') == 1, "oferta sem o que dar sai; parte invalida sai")
check(L('__def.shop.offers[1].gives[1].t') == "Base.Axe", "item da oferta com modulo")

print("2. permissao e biblioteca")
run('''
admin = mkPlayer("adm", "admin", 100, 100); alice = mkPlayer("alice", nil, 101, 100); bob = mkPlayer("bob", nil, 300, 300)
__players = { admin, alice, bob }
send(alice, "charSave", { char = NPCZ.Chars.blank() })
''')
check(L('firstChar()') is None and "permissao" in L('lastToast(alice)').lower(), "jogador comum nao salva")
run('''
local d = NPCZ.Chars.blank()
d.name = "Velho Tobias"; d.title = "Contador de historias"; d.outfit = "Farmer"; d.beard = "Long"; d.hairColor = 7; d.skin = 4
d.greet = { "Chegue, chegue." }; d.idle = { "Ja contei da ponte?" }; d.idleEvery = 30
d.nodes = {
  { id = "inicio", text = "Quer ouvir sobre a ponte?", choices = {
      { text = "Conte.", go = "ponte", set = "ouviu_ponte" },
      { text = "E o segredo?", go = "segredo", need = "ouviu_ponte" },
      { text = "Ver a loja", go = "@shop" },
      { text = "Tchau", go = "@end" } } },
  { id = "ponte", text = "Caiu no inverno de 93.", choices = { { text = "Voltar", go = "inicio" } } },
  { id = "segredo", text = "Ha um bunker sob ela.", choices = { { text = "Voltar", go = "inicio" } } },
}
d.shop = { title = "Bugigangas", offers = {
  { id = "machado", gives = { { k = "item", t = "Base.Axe", n = 1 } }, costs = { { k = "money", n = 250 } }, limit = 1 },
  { id = "pregos", gives = { { k = "caps", n = 5 } }, costs = { { k = "item", t = "Base.Nails", n = 3 } } },
  { id = "zp", gives = { { k = "item", t = "Base.Apple", n = 2 } }, costs = { { k = "zpoints", n = 10 } }, stock = 1 },
  { id = "secreto", gives = { { k = "item", t = "Base.Apple", n = 1 } }, costs = {}, need = "ouviu_ponte" },
} }
send(admin, "charSave", { char = d })
''')
check(L('firstChar() ~= nil and firstChar().id') == "c1", "staff salva; id vem do servidor")
check(L('lastTo(admin, "charLib") ~= nil and #lastTo(admin, "charLib").chars') == 1, "biblioteca enviada ao staff")
run('send(admin, "charSave", { char = { id = "c1", name = "X", weapon = "Base.Lanterna" } })')
check("arma desconhecida" in L('lastToast(admin)').lower() and L('firstChar().name') == "Velho Tobias", "arma desconhecida recusada, nada muda")
run('local d = NPCZ.deepCopy(firstChar()); d.shop.offers[1].gives[1].t = "Base.NaoExiste"; send(admin, "charSave", { char = d })')
check("item desconhecido" in L('lastToast(admin)').lower(), "item desconhecido na loja recusado")

print("3. colocar no mundo")
run('send(admin, "charPlace", { id = "c1", x = 100, y = 102, z = 0, dir = "S" })')
run('rec = nil; for _, r in pairs(__records) do rec = r end')
check(L('rec ~= nil and rec.meta.char') == "c1" and L('rec.owner') == "npcz:char:c1", "registro com dono e meta.char")
check(L('rec.quiet and rec.noNeeds and rec.immortal') is True, "quieto, sem fome, imortal")
check(L('rec.name') == "Velho Tobias" and L('rec.skin') == 4 and L('rec.beard') == "Long" and L('rec.hairColor') == 7, "aparencia do modelo")
check(L('rec.weapon') == "NPCZ.Unarmed" and L('rec.meleeOnly') is True and L('#rec.inv.list') == 0, "desarmado: maos vazias, inventario vazio")
check(L('rec.order.fire') == "never" and L('rec.order.move') == "hold" and L('rec.wander.off') is True, "nao atira, fica parado")
check(L('#lastTo(admin, "charLib").chars[1].placed') == 1, "a biblioteca lista o colocado")

print("4. editar o modelo")
run('__dropped = {}; __restamped = {}; local d = NPCZ.deepCopy(firstChar()); d.name = "Tobias"; send(admin, "charSave", { char = d })')
check(L('rec.name') == "Tobias" and L('#__dropped') == 0 and L('#__restamped') >= 1, "nome novo: so repinta o corpo")
run('local d = NPCZ.deepCopy(firstChar()); d.outfit = "Priest"; d.weapon = "Base.Shotgun"; d.react = "defend"; d.wander = 4; send(admin, "charSave", { char = d })')
check(L('#__dropped') == 1 and L('rec.outfit') == "Priest", "roupa nova: corpo recriado")
check(L('rec.weapon') == "Base.Shotgun" and L('rec.infiniteAmmo') is True and L('rec.meleeOnly') is None, "armado: arma e municao infinita")
check(L('rec.order.fire') == "defend" and L('rec.wander.radius') == 4, "revida e anda num raio")
run('__bodies[rec.id] = { body = true }')

print("5. conversa")
run('__said = {}; send(alice, "charTalk", { rid = rec.id })')
node = L('lastTo(alice, "charNode")')
check(node is not None and node.node == "inicio" and node.name == "Tobias", "primeiro trecho")
texts = [node.choices[i].text for i in range(1, len(node.choices) + 1)]
check("E o segredo?" not in texts and len(texts) == 3, "escolha com condicao escondida antes da marca")
check(L('#__said') == 1 and L('__said[1].text') == "Chegue, chegue.", "saudacao em balao ao abrir")
run('send(bob, "charTalk", { rid = rec.id })')
check(L('lastTo(bob, "charNode")') is None and "perto" in L('lastToast(bob)'), "longe demais: nao conversa")
run('__ms = __ms + 1000; send(alice, "charTalk", { rid = rec.id, from = "inicio", choice = 1 })')
check(L('lastTo(alice, "charNode").node') == "ponte", "escolha leva ao trecho")
check(L('NPCZ.CharServer.flagsOf("alice", "c1").ouviu_ponte') is True, "a escolha deu a marca")
check(any(e.event == "charFlag" for e in L('__emitted').values()), "evento charFlag emitido")
run('__ms = __ms + 1000; send(alice, "charTalk", { rid = rec.id, from = "ponte", choice = 1 })')
texts = [c.text for c in L('lastTo(alice, "charNode").choices').values()]
check("E o segredo?" in texts, "com a marca a escolha aparece")
run('__ms = __ms + 1000; send(alice, "charTalk", { rid = rec.id, from = "inicio", choice = 2 })')
check(L('lastTo(alice, "charNode").node') == "segredo", "escolha com condicao funciona")
run('__ms = __ms + 1000; send(alice, "charTalk", { rid = rec.id, from = "inicio", choice = 3 })')
check(L('lastTo(alice, "charShop") ~= nil'), "escolha @shop abre a loja")
run('__ms = __ms + 1000; send(alice, "charTalk", { rid = rec.id, from = "inicio", choice = 4 })')
check(L('lastTo(alice, "charNode").done') is True and L('__said[#__said].text') == "Ate mais. Se cuida la fora.", "@end encerra com a despedida")
run('__ms = __ms + 1000; send(bob, "charTalk", { rid = rec.id, from = "inicio", choice = 2 })')
check(L('lastTo(bob, "charNode")') is None, "escolha forjada de longe ignorada")
run('__ms = __ms + 1000; local before = #__toPlayer; send(alice, "charTalk", { rid = rec.id, from = "inicio", choice = 2 }); send(alice, "charTalk", { rid = rec.id, from = "inicio", choice = 2 }); __dbl = #__toPlayer - before')
check(L('__dbl') == 1, "dois cliques no mesmo instante: um so")

print("6. loja")
run('''
__ms = __ms + 1000
alice._inv:AddItem("Base.MoneyBundle"); alice._inv:AddItem("Base.MoneyBundle")
for _ = 1, 20 do alice._inv:AddItem("Base.Money") end
send(alice, "charShop", { rid = rec.id })
''')
shop = L('lastTo(alice, "charShop")')
offers = {o.id: o for o in shop.offers.values()}
check(set(offers) == {"machado", "pregos", "zp", "secreto"}, "com a marca a oferta secreta aparece")
check(shop.bal.money == 220, "saldo em dinheiro: 2 macos + 20 notas")
check(offers["machado"].ok is None and "falta $250" in offers["machado"].why, "sem dinheiro suficiente: motivo")
check(shop.bal.caps is None and "indisponivel" in offers["pregos"].why, "tampinhas sem o TsT: indisponivel")
run('__ms = __ms + 1000; alice._inv:AddItem("Base.MoneyBundle"); send(alice, "charBuy", { rid = rec.id, offer = "machado" })')
check(L('countType(alice, "Base.Axe")') == 1, "comprou o machado")
check(L('countType(alice, "Base.MoneyBundle")') == 0 and L('countType(alice, "Base.Money")') == 70, "pagou $250 de $320: troco certo ($70)")
check(any(s.text == "Negocio fechado." for s in L('__said').values()), "agradecimento em balao")
run('__ms = __ms + 1000; for _ = 1, 3 do alice._inv:AddItem("Base.MoneyBundle") end; send(alice, "charBuy", { rid = rec.id, offer = "machado" })')
check(L('countType(alice, "Base.Axe")') == 1 and "maximo" in L('lastToast(alice)'), "limite por jogador respeitado")

# tampinhas com um TsT simulado
run('''
__ms = __ms + 1000
TsT = { getMoney = function(d) return d.money or 0 end, ProgressionManager = {} }
__tst = {}
TsT.ProgressionManager.ensurePlayerData = function(p) __tst[p._name] = __tst[p._name] or { money = 0 }; return __tst[p._name] end
TsT.ProgressionManager.removeMoney = function(p, n) local d = TsT.ProgressionManager.ensurePlayerData(p); if d.money < n then return false end; d.money = d.money - n; return true end
TsT.ProgressionManager.adminSetMoney = function(p, n, mode) local d = TsT.ProgressionManager.ensurePlayerData(p); d.money = d.money + n; return d.money end
__synced = 0
TsT.ProgressionManager.sendSync = function() __synced = __synced + 1 end
local bag = mkBag(); alice._inv:AddItem(bag)
for _ = 1, 2 do bag._inv:AddItem("Base.Nails") end
local worn = alice._inv:AddItem("Base.Nails"); alice._equipped[worn] = true
local fav = alice._inv:AddItem("Base.Nails"); fav._fav = true
send(alice, "charShop", { rid = rec.id })
''')
offers = {o.id: o for o in L('lastTo(alice, "charShop").offers').values()}
check(offers["pregos"].ok is None and offers["pregos"].costs[1].have == 2, "pregos na mao e favoritos nao contam (tem 2 de 3)")
run('__ms = __ms + 1000; alice._inv:AddItem("Base.Nails"); send(alice, "charBuy", { rid = rec.id, offer = "pregos" })')
check(L('__tst.alice.money') == 5 and L('countType(alice, "Base.Nails")') == 2, "troca: 3 pregos (mochila + bolso) por 5 tampinhas; os protegidos ficam")
check(L('__synced') >= 1, "carteira do TsT sincronizada")

# zPoints pelo ModData do Server Shop
run('__ms = __ms + 1000; __store.ServerShopBalance = { alice = 12.5 }; send(alice, "charBuy", { rid = rec.id, offer = "zp" })')
check(L('__store.ServerShopBalance.alice') == 2.5 and L('countType(alice, "Base.Apple")') == 2, "zPoints debitados, itens entregues")
check(any(m.module == "ServerShop" for m in L('__sentTo').values()), "saldo do Server Shop sincronizado")
run('__ms = __ms + 1000; __store.ServerShopBalance.bob = 100; bob.x, bob.y = 100, 101; send(bob, "charBuy", { rid = rec.id, offer = "zp" })')
check(L('countType(bob, "Base.Apple")') == 0 and "esgotado" in L('lastToast(bob)'), "estoque esgotado vale para todos")
run('__ms = __ms + 1000; send(bob, "charBuy", { rid = rec.id, offer = "secreto" })')
check(L('countType(bob, "Base.Apple")') == 0, "oferta com condicao nao sai para quem nao tem a marca")

# pagamento que falha no meio devolve
run('''
__ms = __ms + 1000
local d = NPCZ.deepCopy(firstChar())
table.insert(d.shop.offers, { id = "duplo", gives = { { k = "item", t = "Base.Axe", n = 1 } },
  costs = { { k = "caps", n = 1 }, { k = "zpoints", n = 1 } } })
send(admin, "charSave", { char = d })
__ms = __ms + 1000
__store.ServerShopBalance.alice = 5
local realHave = NPCZ.CharServer.Pay.have
local realTake = NPCZ.CharServer.Pay.take
NPCZ.CharServer.Pay.take = function(p, part) if part.k == "zpoints" then return false end return realTake(p, part) end
send(alice, "charBuy", { rid = rec.id, offer = "duplo" })
NPCZ.CharServer.Pay.take = realTake
''')
check(L('__tst.alice.money') == 5 and L('countType(alice, "Base.Axe")') == 1 and "nada foi cobrado" in L('lastToast(alice)'), "falha no meio: tampinha devolvida, nada entregue")

print("7. tick: saudacao e falas soltas")
run('__said = {}; bob.x, bob.y = 300, 300; admin.x, admin.y = 400, 400; __ms = __ms + 10 * 60 * 1000; NPCZ.CharServer.tick(__ms)')
check(L('#__said') == 1 and L('__said[1].text') == "Chegue, chegue.", "saudacao a quem chega perto")
run('NPCZ.CharServer.tick(__ms + 1000)')
check(L('#__said') == 1, "nao repete a saudacao logo depois")
run('for i = 1, 200 do NPCZ.CharServer.tick(__ms + i * 1000) end')
check(any(s.text == "Ja contei da ponte?" for s in L('__said').values()), "fala solta no intervalo")
run('alice.x, alice.y = 500, 500; admin.x, admin.y = 500, 500; local n = #__said; for i = 201, 400 do NPCZ.CharServer.tick(__ms + i * 1000) end; __quiet = #__said - n')
check(L('__quiet') == 0, "sem ninguem perto, calado")

print("8. icone no mapa")
run('alice.x, alice.y = 101, 100; admin.x, admin.y = 100, 100; local d = NPCZ.deepCopy(firstChar()); d.mapIcon = "shop"; d.mapLabel = "Bazar da Ponte"; send(admin, "charSave", { char = d })')
pins = L('lastTo(alice, "charMap").pins')
check(len(pins) == 1 and pins[1].label == "Bazar da Ponte" and pins[1].icon == "shop", "salvar manda o icone para todos")
check(pins[1].x == 100 and pins[1].y == 102 and pins[1].title == "Contador de historias", "icone no ponto onde foi colocado, com o titulo")
run('local d = NPCZ.deepCopy(firstChar()); d.mapWho = "staff"; send(admin, "charSave", { char = d })')
check(len(L('lastTo(alice, "charMap").pins')) == 0, "so a staff: jogador comum nao recebe")
check(L('lastTo(admin, "charMap").pins[1].staffOnly') is True, "so a staff: a staff recebe, marcado")
run('local d = NPCZ.deepCopy(firstChar()); d.mapWho = "all"; d.mapIcon = "xyz"; send(admin, "charSave", { char = d })')
check(L('firstChar().mapIcon') == "" and len(L('lastTo(alice, "charMap").pins')) == 0, "icone invalido vira sem icone")
run('local d = NPCZ.deepCopy(firstChar()); d.mapIcon = "story"; d.mapLabel = ""; send(admin, "charSave", { char = d })')
check(L('lastTo(alice, "charMap").pins[1].label') == "Tobias", "nome no mapa vazio usa o nome")
run('__toPlayer = {}; bob.x, bob.y = 900, 900; send(bob, "charMapAsk", {}); send(bob, "charMapAsk", {})')
check(len([m for m in L('__toPlayer').values() if m.command == "charMap"]) == 1, "jogador longe pede o mapa e recebe (uma vez a cada 2 s)")
run('send(admin, "charPlace", { id = "c1", x = 500, y = 500, z = 0 })')
check(len(L('lastTo(alice, "charMap").pins')) == 2, "copia nova aparece no mapa de todos")

print("9. guia de iniciantes e janelas de outros mods")
run('__guide = NPCZ.Chars.sanitize(NPCZ.Chars.preset("guide"), "g1")')
check(L('__guide.nodes[1].choices[1].go') == "@open:eventos", "modelo guia: resposta abre a janela de eventos")
check(L('__guide.immortal') is True and L('__guide.react') == "never" and L('__guide.wander') == 0 and L('__guide.mapIcon') == "info",
      "modelo guia: imortal, nunca atira, parado, icone de informacao")
check("area de iniciantes" in L('__guide.nodes[1].text') and L('__guide.bye[1]') == "Bom jogo e bem-vindo ao Refugio Z!", "modelo guia: falas do servidor")
check(L('NPCZ.Chars.sanitize({ nodes = { { id = "a", text = "x", choices = { { text = "y", go = "@open:naoexiste" } } } } }, "z").nodes[1].choices[1].go') == "@end",
      "janela desconhecida vira encerrar")
run('send(admin, "charSave", { char = NPCZ.Chars.preset("guide") })')
run('__g = nil; for _, d in pairs(NPCZ.CharServer.all()) do if d.name == "Guia do Refugio" then __g = d end end')
run('send(admin, "charPlace", { id = __g.id, x = 100, y = 100, z = 0 }); __grec = nil; for _, r in pairs(__records) do if r.meta.char == __g.id then __grec = r end end')
run('__ms = __ms + 1000; send(alice, "charTalk", { rid = __grec.id }); __ms = __ms + 1000; send(alice, "charTalk", { rid = __grec.id, from = "inicio", choice = 1 })')
node = L('lastTo(alice, "charNode")')
check(node.done is True and node.open == "eventos", "escolher 'presentes' encerra e manda abrir a janela de eventos")
run('__ms = __ms + 1000; send(alice, "charTalk", { rid = __grec.id })')
check(L('lastTo(alice, "charNode").choices[1].open') == "eventos", "a resposta chega ao cliente marcada com a janela")

print("10. duplicar, zerar historia, excluir")
run('send(admin, "charDup", { id = "c1" })')
check(L('(function() for _, d in pairs(NPCZ.CharServer.all()) do if d.name == "Tobias (copia)" then return d.id end end end)()') is not None,
      "duplicado com nome novo")
run('send(admin, "charResetFlags", { id = "c1" })')
check(L('NPCZ.CharServer.flagsOf("alice", "c1").ouviu_ponte') is None, "historia zerada")
check(L('NPCZ.CharServer.load().sold["c1|machado"]') is None, "limites da loja zerados")
run('send(admin, "charDel", { id = "c1" })')
check(L('NPCZ.CharServer.get("c1")') is None and L('rec.state') == "gone" and L('#rec.inv.list') == 0, "excluido: copias saem sem deixar nada")
check(L('#lastTo(admin, "charLib").chars') == 2, "biblioteca atualizada (o guia e a copia ficam)")
check(all(p.label != "Tobias" for p in L('lastTo(alice, "charMap").pins').values())
      and len(L('lastTo(alice, "charMap").pins')) == 1, "excluido: some do mapa (fica so o guia)")

print("11. compra de joias")
run('''
NPCZ.CharServer.load().chars = {}; __records = {}; __bodies = {}; __emitted = {}; __said = {}; TsT = nil
alice = mkPlayer("alice", nil, 101, 100); admin.x, admin.y = 100, 100; __players = { admin, alice }
__ms = __ms + 100000
local d = NPCZ.Chars.blank(); d.name = "Joalheiro"; d.shop.jewels = { on = true }
send(admin, "charSave", { char = d })
jid = firstChar().id
send(admin, "charPlace", { id = jid, x = 100, y = 102, z = 0 })
jrec = nil; for _, r in pairs(__records) do jrec = r end
__ms = __ms + 1000; send(alice, "charTalk", { rid = jrec.id })
''')
check(L('NPCZ.Chars.JEWEL_COUNT.diamond') == 20 and L('NPCZ.Chars.JEWEL_COUNT.normal') == 76, "lista: 20 com diamante, 76 outras")
check(L('firstChar().shop.jewels.pay') == "money" and L('firstChar().shop.jewels.diamond') == 2 and L('firstChar().shop.jewels.normal') == 1,
      "padrao: dinheiro, diamante 2, outras 1")
check(L('NPCZ.Chars.cleanJewels({ on = "sim", pay = "item", diamond = -5, normal = 99999 }).on') is False
      and L('NPCZ.Chars.cleanJewels({ pay = "item" }).pay') == "money"
      and L('NPCZ.Chars.cleanJewels({ diamond = -5 }).diamond') == 0 and L('NPCZ.Chars.cleanJewels({ normal = 99999 }).normal') == 1000,
      "limpeza: moeda e precos forjados corrigidos")
check(L('lastTo(alice, "charNode").shop') is True, "so com joias (sem ofertas) o NPC ja tem loja")
run('__ms = __ms + 1000; send(alice, "charShop", { rid = jrec.id })')
row = L('lastTo(alice, "charShop").jewels')
check(row.ok is None and row.total == 0 and "nao tem joias" in row.why, "sem joias: linha indisponivel com o motivo")
run('''
local bag = mkBag(); alice._inv:AddItem(bag)
alice._inv:AddItem("Base.Ring_Left_RingFinger_GoldDiamond")
bag._inv:AddItem("Base.Diamond"); bag._inv:AddItem("Base.Necklace_SilverDiamond")
for _ = 1, 4 do bag._inv:AddItem("Base.Earring_Stud_Gold") end
alice._inv:AddItem("Base.Ruby")
__worn = alice._inv:AddItem("Base.Necklace_GoldDiamond"); alice._equipped[__worn] = true
__fav = alice._inv:AddItem("Base.Ring_Right_RingFinger_Gold"); __fav._fav = true
alice._inv:AddItem("Base.WristWatch_Left_Expensive"); alice._inv:AddItem("Base.Locket")
__ms = __ms + 1000; send(alice, "charShop", { rid = jrec.id })
''')
row = L('lastTo(alice, "charShop").jewels')
check(row.ok is True and row.nDiamond == 3 and row.nNormal == 5 and row.total == 11, "3 com diamante + 5 outras = $11")
run('__ms = __ms + 1000; send(alice, "charJewels", { rid = jrec.id, nd = 3, nn = 4, total = 10 })')
check("mudaram" in L('lastToast(alice)') and L('countType(alice, "Base.Diamond")') == 1 and L('countType(alice, "Base.Money")') == 0,
      "numeros diferentes dos da mochila: nada vendido")
run('__ms = __ms + 1000; send(alice, "charJewels", { rid = jrec.id })')
check(L('countType(alice, "Base.Diamond")') == 1, "comando sem os numeros: nada vendido")
run('__ms = __ms + 1000; __emitted = {}; send(alice, "charJewels", { rid = jrec.id, nd = 3, nn = 5, total = 11 })')
check(L('countType(alice, "Base.Money")') == 11, "recebeu $11")
check(L('countType(alice, "Base.Diamond")') == 0 and L('countType(alice, "Base.Earring_Stud_Gold")') == 0
      and L('countType(alice, "Base.Ruby")') == 0 and L('countType(alice, "Base.Ring_Left_RingFinger_GoldDiamond")') == 0,
      "joias soltas do bolso e da mochila foram levadas")
check(L('countType(alice, "Base.Necklace_GoldDiamond")') == 1 and L('countType(alice, "Base.Ring_Right_RingFinger_Gold")') == 1
      and L('countType(alice, "Base.WristWatch_Left_Expensive")') == 1 and L('countType(alice, "Base.Locket")') == 1,
      "vestida, favorita, relogio e medalhao ficam")
ev = [e for e in L('__emitted').values() if e.event == "charTrade"]
check(len(ev) == 1 and ev[0].detail.offer == "@jewels" and ev[0].detail.total == 11 and ev[0].detail.diamond == 3, "evento charTrade da venda")
run('__ms = __ms + 1000; send(alice, "charJewels", { rid = jrec.id, nd = 3, nn = 5, total = 11 })')
check(L('countType(alice, "Base.Money")') == 11, "repetir o comando nao paga de novo")

# preco 0 num grupo, outra moeda, preco trocado com a loja aberta
run('''
__ms = __ms + 1000; alice._inv:AddItem("Base.Diamond"); alice._inv:AddItem("Base.Emerald")
local d = NPCZ.deepCopy(firstChar()); d.shop.jewels = { on = true, pay = "zpoints", diamond = 7, normal = 0 }
send(admin, "charSave", { char = d })
__store.ServerShopBalance = { alice = 1 }
__ms = __ms + 1000; send(alice, "charShop", { rid = jrec.id })
''')
row = L('lastTo(alice, "charShop").jewels')
check(row.nDiamond == 1 and row.nNormal == 0 and row.total == 7 and row.pay == "zpoints", "preco 0: o grupo nao e comprado")
run('__ms = __ms + 1000; send(alice, "charJewels", { rid = jrec.id, nd = 1, nn = 0, total = 2 })')
check(L('countType(alice, "Base.Diamond")') == 1 and L('__store.ServerShopBalance.alice') == 1, "preco diferente do que o jogador viu: nada vendido")
run('__ms = __ms + 1000; send(alice, "charJewels", { rid = jrec.id, nd = 1, nn = 0, total = 7 })')
check(L('__store.ServerShopBalance.alice') == 8 and L('countType(alice, "Base.Diamond")') == 0 and L('countType(alice, "Base.Emerald")') == 1,
      "pago em zPoints; a esmeralda fica")

# moeda sem o mod, e pagamento que falha devolve
run('''
__ms = __ms + 1000
local d = NPCZ.deepCopy(firstChar()); d.shop.jewels = { on = true, pay = "caps", diamond = 2, normal = 1 }
send(admin, "charSave", { char = d })
__ms = __ms + 1000; send(alice, "charShop", { rid = jrec.id })
''')
row = L('lastTo(alice, "charShop").jewels')
check(row.ok is None and "indisponivel" in row.why, "tampinhas sem o TsT: indisponivel")
run('__ms = __ms + 1000; send(alice, "charJewels", { rid = jrec.id, nd = 0, nn = 1, total = 1 })')
check(L('countType(alice, "Base.Emerald")') == 1, "moeda ausente: nada e levado")
run('''
__ms = __ms + 1000
local d = NPCZ.deepCopy(firstChar()); d.shop.jewels = { on = true }
send(admin, "charSave", { char = d })
local realGive = NPCZ.CharServer.Pay.give
NPCZ.CharServer.Pay.give = function() return false end
__ms = __ms + 1000; send(alice, "charJewels", { rid = jrec.id, nd = 0, nn = 1, total = 1 })
NPCZ.CharServer.Pay.give = realGive
''')
check(L('countType(alice, "Base.Emerald")') == 1 and "continuam com voce" in L('lastToast(alice)'), "pagamento falhou: a joia volta")

# limite por venda, os com diamante primeiro
run('''
__ms = __ms + 1000
for _ = 1, 250 do alice._inv:AddItem("Base.NoseStud_Gold") end
alice._inv:AddItem("Base.Diamond")
send(alice, "charShop", { rid = jrec.id })
''')
row = L('lastTo(alice, "charShop").jewels')
check(row.nDiamond == 1 and row.nNormal == 199 and row.total == 201 and row.more == 52, "ate 200 por venda, diamante primeiro, sobra avisada")

# desligado
run('''
__ms = __ms + 1000
local d = NPCZ.deepCopy(firstChar()); d.shop.jewels.on = false
send(admin, "charSave", { char = d })
__ms = __ms + 1000; send(alice, "charJewels", { rid = jrec.id, nd = 1, nn = 199, total = 201 })
''')
check("nao compra mais" in L('lastToast(alice)') and L('countType(alice, "Base.Diamond")') == 1, "desligado: nada vendido")
check(L('lastTo(alice, "charShop").jewels') is None and L('NPCZ.Chars.hasShop(firstChar())') is False, "desligado: sem linha de joias nem loja")
check(L('NPCZ.Chars.jewelsOf({ shop = { offers = {} } })') is None, "modelo antigo (sem joias salvas): nao compra")

print()
if failures:
    print(f"{len(failures)} FALHA(S)")
    sys.exit(1)
print("tudo certo")
