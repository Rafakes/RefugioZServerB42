#!/usr/bin/env python3
"""Teste offline do Comercio do jogador (ZonesRefugioZ, Fase 1).

Parte A - servidor REAL (ZRZ_Shared + ZRZ_Commerce*.lua do servidor) num Lua isolado, com stubs de
ModData, banco do Survivor Shop, jogadores, tiles do mundo e do nucleo de zonas do ZRZ:
  regras puras (retangulos, custos, validacao de terreno), Zona de Comercio do admin, clamar (custo,
  limite, saldo + dinheiro, desfazer quando o dinheiro falha, fora da zona, predio, construcao, perto de
  outro ponto), expandir (custo, tempo pago convertido, tamanho maximo, longe), pagar manutencao (teto),
  renomear, debito automatico, tolerancia e fechamento, inatividade, lotes do admin (alugar, devolver),
  remover, espelho como zonas do ZRZ (protecao, PvP, faixa; conserto apos edicao; zona alheia intocada),
  persistencia, API para o Survivor Shop, sandbox desligado.

Parte B - telas REAIS do cliente sobre o motor de UI simulado do kit (test_kit_offline):
  Gerenciador (meu ponto, sem ponto, admin; botoes com custo; expandir/pagar/abandonar mandam o pedido),
  menu do chao, protecao do dono, ferramenta de clamar (previa verde/vermelha, confirmacao), pinos e
  cartao do mapa, sem o kit; previas PNG.

Requisitos: pip install lupa pillow. Uso: python test_zrz_commerce_offline.py [--out DIR]
"""
import argparse
import json
import pathlib
import re
import sys
import tempfile

import lupa

REPO = pathlib.Path(__file__).resolve().parents[4]
ZRZ = REPO / "Contents" / "mods" / "ZonesRefugioZ" / "42" / "media" / "lua"
TRANSLATE = ZRZ / "shared" / "Translate"

failures = []


def check(cond, msg):
    if not cond:
        failures.append(msg)
        print("FALHA:", msg)


# =============================================================================== PARTE A: servidor
S = lupa.LuaRuntime(unpack_returned_tuples=True)
S.execute(r'''
package.path = "%s/?.lua;%s/?.lua;" .. package.path
next = nil  -- o Kahlua nao tem next()
unpack = table.unpack
__now = 1000000000
function getTimestampMs() return __now end
function isClient() return false end
function isServer() return true end
function ZombRand(n) return 0 end
function print_(...) end

__store = {}
ModData = { getOrCreate = function(k) __store[k] = __store[k] or {} return __store[k] end }
__events = {}
local function ev(name) return { Add = function(f) __events[name] = __events[name] or {} table.insert(__events[name], f) end } end
Events = setmetatable({}, { __index = function(t, k) local e = ev(k) rawset(t, k, e) return e end })
function fire(name, ...) for _, f in ipairs(__events[name] or {}) do f(...) end end

__sent = {}
function sendServerCommand(player, module, command, args)
  table.insert(__sent, { player = player, module = module, command = command, args = args })
end
function lastSent(player, command)
  for i = #__sent, 1, -1 do
    local s = __sent[i]
    if s.player == player and (command == nil or s.command == command) then return s end
  end
end

__online = {}
function getOnlinePlayers()
  return { size = function() return #__online end, get = function(_, i) return __online[i + 1] end }
end
Player = {}
Player.__index = Player
function newPlayer(name, x, y, opts)
  opts = opts or {}
  local p = setmetatable({ name = name, x = x, y = y, z = 0, staff = opts.staff == true, cash = opts.cash or 0,
    cashFail = false }, Player)
  return p
end
function Player:getUsername() return self.name end
function Player:getX() return self.x end
function Player:getY() return self.y end
function Player:getZ() return self.z end
function Player:getSteamIDString() return "id_" .. self.name end

-- Banco do Survivor Shop
__bal = {}
__ledger = {}
SurvivorShop = { getAccountKey = function(p) return "steam:id_" .. p:getUsername() end }
SurvivorShop.ServerBridge = {
  getBalances = function() return __bal end,
  getBalanceForKey = function(b, k) return b[k] or 0 end,
  debitBalanceForKey = function(k, n)
    local c = __bal[k] or 0
    if c < n then return false, c end
    __bal[k] = c - n
    return true, c - n
  end,
  creditBalanceForKey = function(k, n) __bal[k] = (__bal[k] or 0) + n return __bal[k] end,
  countCashInInventory = function(p) return p.cash end,
  takeCashFromInventory = function(p, n)
    local take = math.min(p.cash, n)
    if p.cashFail then take = math.floor(take / 2) end
    p.cash = p.cash - take
    return take
  end,
  giveCashToPlayer = function(p, n) p.cash = p.cash + n return true end,
  addLedgerEntryForKey = function(k, d) table.insert(__ledger, { key = k, kind = d.kind, amount = d.amount }) end,
  notifyBankAccount = function() end,
  registerPlayerAccount = function() end,
  sendBankSnapshot = function() end,
}
function key(p) return "steam:id_" .. p:getUsername() end

-- Mundo: tudo carregado e livre, salvo excecoes
__tiles = {}
__loadedRadius = 1000000
IsoFlagType = { water = "water", WallN = "WallN", WallW = "WallW", WallNW = "WallNW", WallSE = "WallSE",
  DoorWallN = "DoorWallN", DoorWallW = "DoorWallW", WindowN = "WindowN", WindowW = "WindowW" }
function instanceof(o, class) return o ~= nil and o.class == class end
local Square = {}
Square.__index = Square
function Square:getBuilding() return self.t.building end
function Square:getRoom() return nil end
function Square:Is(flag) return self.t.flags and self.t.flags[flag] == true end
function Square:getObjects()
  local list = self.t.objects or {}
  return { size = function() return #list end, get = function(_, i) return list[i + 1] end }
end
function Square:getX() return self.x end
function Square:getY() return self.y end
function Square:getZ() return self.z end
function getCell()
  return { getGridSquare = function(_, x, y, z)
    if math.abs(x) > __loadedRadius or math.abs(y) > __loadedRadius then return nil end
    return setmetatable({ x = x, y = y, z = z, t = __tiles[x .. ":" .. y] or {} }, Square)
  end }
end
function tile(x, y, t) __tiles[x .. ":" .. y] = t end

SandboxVars = { ZonesRefugioZ = { Enabled = true }, ZonesRefugioZCommerce = {} }
''' % ((ZRZ / "shared").as_posix(), (ZRZ / "server").as_posix()))

# nucleo de zonas do ZRZ: ZRZ_Shared real + um ZRZ.Server minimo
S.execute(r'''
require "ZRZ_Shared"
local ZRZ = ZonesRefugioZ
function ZRZ.log() end
__zrzState = { zones = {} }
__syncs = 0
ZRZ.Server = {
  isReady = function() return true end,
  getZones = function() return __zrzState.zones end,
  getState = function() return __zrzState end,
  persistAndSync = function() __syncs = __syncs + 1 end,
  isStaff = function(p) return p ~= nil and p.staff == true end,
  usernameOf = function(p) return p and p:getUsername() or "unknown" end,
}
require "ZRZ_CommerceServer"
fire("OnInitGlobalModData")
C = ZRZ.Commerce
function cmd(player, command, args) fire("OnClientCommand", C.MODULE, command, player, args or {}) end
function tick() fire("EveryTenMinutes") end
function countKeys(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
function stallsOf(name) local out = {} for _, s in pairs(C.Server.getState().stalls) do
  if s.ownerUser == name then out[#out + 1] = s end end return out end
''')
print("Servidor do comercio carregou sem erro.")

L = S.eval
C = S.eval("C")
DAY = 86400000


def last(player, command=None):
    return S.globals().lastSent(player, command)


def last_code(player):
    s = last(player)
    if s is None:
        return None
    if s.command == "rejected":
        return s.args.code
    return s.command + ":" + str(s.args.messageKey or "")


def cooldown():
    S.execute("__now = __now + 1000")


def zone(zid):
    return S.eval(f'__zrzState.zones["{zid}"]')


def check_pure():
    r = C.baseRect(10, 10, 0, 4)
    check((r.x1, r.y1, r.x2, r.y2) == (9, 9, 12, 12), f"baseRect 4x4 centrado: {r.x1},{r.y1},{r.x2},{r.y2}")
    out, strip = C.expandRect(r, "north", 1)
    check(out.y1 == 8 and strip.y1 == 8 and strip.y2 == 8 and strip.x1 == 9 and strip.x2 == 12, "expandRect norte")
    out, strip = C.expandRect(r, "east", 1)
    check(out.x2 == 13 and strip.x1 == 13 and strip.x2 == 13, "expandRect leste")
    st = C.settings()
    check(st.baseSize == 4 and st.maxSize == 12 and st.claimCost == 500, "padroes do sandbox")
    check(C.upkeepPerDay(r, st) == 32, "manutencao 4x4 = 32/dia")
    check(C.expandCost(r, "east", st) == 200, "expandir leste 4 tiles x 50 = 200")
    a = S.eval("{ x1 = 0, y1 = 0, x2 = 3, y2 = 3, z = 0 }")
    b = S.eval("{ x1 = 4, y1 = 0, x2 = 7, y2 = 3, z = 0 }")
    check(not C.rectsNear(a, b, 0) and C.rectsNear(a, b, 1), "colados: so passam sem distancia minima")
    b = S.eval("{ x1 = 5, y1 = 0, x2 = 8, y2 = 3, z = 0 }")
    check(not C.rectsNear(a, b, 1) and C.rectsNear(a, b, 2), "1 tile livre entre eles: passa com distancia 1")
    check(C.normalizeName("  Loja\tdo Ze  ") == "Lojado Ze", "nome sem caractere de controle")
    check(C.normalizeKind("xx") == "shop" and C.normalizeKind("food") == "food", "tipo invalido vira loja")


def check_validation():
    S.execute('''
      __vd = { d1 = { id = "d1", rect = { x1 = 0, y1 = 0, x2 = 49, y2 = 49, z = 0 } } }
      __vs = { s9 = { id = "s9", rect = { x1 = 30, y1 = 30, x2 = 33, y2 = 33, z = 0 } } }
    ''')
    v = lambda rect, extra="": S.eval(f"{{ C.validateRect({rect}, {{ districts = __vd, stalls = __vs {extra} }}) }}")
    res = v("{ x1 = 5, y1 = 5, x2 = 8, y2 = 8, z = 0 }")
    check(res[1] is True, f"area livre dentro da zona passa: {res[2]}")
    res = v("{ x1 = 60, y1 = 5, x2 = 63, y2 = 8, z = 0 }")
    check(res[2] == "outside_zone", "fora da zona de comercio recusa")
    res = v("{ x1 = 5, y1 = 5, x2 = 7, y2 = 7, z = 0 }")
    check(res[2] == "too_small", "3x3 menor que o base recusa")
    res = v("{ x1 = 26, y1 = 30, x2 = 29, y2 = 33, z = 0 }")
    check(res[2] == "near_stall", "colado (1 tile) em outro ponto recusa")
    S.execute('tile(6, 6, { building = true })')
    res = v("{ x1 = 5, y1 = 5, x2 = 8, y2 = 8, z = 0 }")
    check(res[2] == "building" and len(res[3]) == 1 and res[3][1].x == 6, "tile de predio recusa e aponta o tile")
    S.execute('tile(6, 6, nil); tile(7, 7, { objects = { { class = "IsoThumpable" } } })')
    res = v("{ x1 = 5, y1 = 5, x2 = 8, y2 = 8, z = 0 }")
    check(res[2] == "construction", "construcao de jogador recusa")
    S.execute('''tile(7, 7, { objects = { { class = "IsoObject", getProperties = function()
        return { Is = function(_, f) return f == "WallW" end } end } } })''')
    res = v("{ x1 = 5, y1 = 5, x2 = 8, y2 = 8, z = 0 }")
    check(res[2] == "construction", "parede do mapa recusa")
    S.execute('tile(7, 7, { flags = { water = true } })')
    res = v("{ x1 = 5, y1 = 5, x2 = 8, y2 = 8, z = 0 }")
    check(res[2] == "water", "agua recusa")
    res = v("{ x1 = 5, y1 = 5, x2 = 8, y2 = 8, z = 0 }", ", admin = true")
    check(res[1] is True, "admin ignora terreno")
    S.execute('tile(7, 7, nil); __loadedRadius = 6')
    res = v("{ x1 = 5, y1 = 5, x2 = 8, y2 = 8, z = 0 }")
    check(res[2] == "not_loaded", "tile fora da memoria recusa")
    S.execute('__loadedRadius = 1000000')
    res = v("{ x1 = 5, y1 = 5, x2 = 8, y2 = 9, z = 0 }", ", checkRect = { x1 = 5, y1 = 9, x2 = 8, y2 = 9, z = 0 }")
    check(res[1] is True, "expansao confere so a faixa nova")


def check_server_flow():
    S.execute('''
      admin = newPlayer("Admin", 500, 500, { staff = true })
      ana = newPlayer("Ana", 105, 105, { cash = 0 })
      bia = newPlayer("Bia", 130, 105, { cash = 200 })
      caio = newPlayer("Caio", 300, 300, { cash = 0 })
      __online = { admin, ana, bia, caio }
      __bal[key(ana)] = 1000
      __bal[key(bia)] = 100
    ''')
    G = S.globals()
    admin, ana, bia, caio = G.admin, G.ana, G.bia, G.caio

    cmd = G.cmd
    cmd(ana, "adminCreateDistrict", S.eval("{ name = 'Feira', rect = { x1 = 100, y1 = 100, x2 = 199, y2 = 159, z = 0 } }"))
    check(last_code(ana) == "admin_required", f"jogador comum nao cria zona: {last_code(ana)}")
    cmd(admin, "adminCreateDistrict", S.eval("{ name = 'Feira', rect = { x1 = 100, y1 = 100, x2 = 199, y2 = 159, z = 0 } }"))
    check(S.eval("countKeys(C.Server.getState().districts)") == 1, "zona de comercio criada")
    dz = zone("rzc_district_d1")
    check(dz is not None and dz.ownership.source == "commerce_district", "zona de comercio espelhada no ZRZ")
    check(dz is not None and dz.rules.presentation.showOnMap is True and dz.rules.presentation.showMapFill is True,
          "zona de comercio pintada no mapa")

    # clamar: 500 + 3 dias x 32 = 596, so do banco
    cooldown()
    cmd(ana, "claim", S.eval("{ x = 105, y = 105, name = 'Bazar da Ana', kind = 'food' }"))
    check(last_code(ana) == "info:UI_ZRZ_Commerce_Msg_Claimed", f"Ana clama: {last_code(ana)}")
    check(S.eval("__bal[key(ana)]") == 404, f"cobrou 596 do banco: {S.eval('__bal[key(ana)]')}")
    st = S.eval("stallsOf('Ana')[1]")
    check(st is not None and st.name == "Bazar da Ana" and st.kind == "food" and st.districtId == "d1", "ponto da Ana gravado")
    check(st.paidUntil == S.eval("__now") + 3 * DAY, "3 dias pagos")
    sz = zone("rzc_stall_" + st.id)
    check(sz is not None and sz.ownership.source == "commerce", "ponto espelhado como zona")
    check(sz.rules.protection.noBuilding is True and sz.rules.protection.noDestruction is True
          and sz.rules.protection.noSafehouse is True and sz.rules.protection.noPlacing is False,
          "zona do ponto: sem construir/destruir/safehouse; colocar moveis fica com a protecao do dono")
    check(sz.rules.pvp.state == "disabled" and sz.rules.pvp.allowed is False, "zona do ponto sem PvP")
    check(sz.rules.presentation.title == "Bazar da Ana" and "Restaurante de Ana" == sz.rules.presentation.subtitle,
          f"faixa de entrada: {sz.rules.presentation.subtitle}")
    check(sz.priority > dz.priority, "ponto ganha da zona de comercio")
    check(S.eval("#__ledger") >= 1 and S.eval("__ledger[#__ledger].kind") == "commerce_fee", "extrato do banco registrado")

    cooldown()
    cmd(ana, "claim", S.eval("{ x = 150, y = 150 }"))
    check(last_code(ana) == "limit_reached", "limite de 1 ponto por jogador")

    # Bia: banco 100 + bolso 200 < 596
    cooldown()
    cmd(bia, "claim", S.eval("{ x = 130, y = 105 }"))
    check(last_code(bia) == "insufficient_funds", f"sem dinheiro recusa: {last_code(bia)}")
    check(S.eval("__bal[key(bia)]") == 100 and S.eval("bia.cash") == 200, "recusa nao mexe no dinheiro")
    # dinheiro do bolso falha no meio: tudo volta
    S.execute("__bal[key(bia)] = 300; bia.cash = 400; bia.cashFail = true")
    cooldown()
    cmd(bia, "claim", S.eval("{ x = 130, y = 105 }"))
    check(last_code(bia) == "insufficient_funds", "falha ao tirar do bolso recusa")
    check(S.eval("__bal[key(bia)]") == 300 and S.eval("bia.cash") == 400, "desfaz banco e bolso quando o bolso falha")
    S.execute("bia.cashFail = false")
    cooldown()
    cmd(bia, "claim", S.eval("{ x = 130, y = 105 }"))
    check(last_code(bia) == "info:UI_ZRZ_Commerce_Msg_Claimed", f"Bia clama com banco + bolso: {last_code(bia)}")
    check(S.eval("__bal[key(bia)]") == 0 and S.eval("bia.cash") == 104, "banco primeiro, resto do bolso")
    bst = S.eval("stallsOf('Bia')[1]")
    check(bst.name == "Loja de Bia", "nome padrao quando vazio")

    # regras do lugar
    S.execute('caio.x, caio.y = 300, 300; __bal[key(caio)] = 5000')
    cooldown()
    cmd(caio, "claim", S.eval("{ x = 300, y = 300 }"))
    check(last_code(caio) == "outside_zone", "fora da zona recusa no servidor")
    S.execute('caio.x, caio.y = 160, 140')
    cooldown()
    cmd(caio, "claim", S.eval("{ x = 120, y = 300 }"))
    check(last_code(caio) == "too_far", "longe do local recusa")
    S.execute('tile(160, 140, { building = true })')
    cooldown()
    cmd(caio, "claim", S.eval("{ x = 160, y = 140 }"))
    s = last(caio)
    check(s.args.code == "building" and len(s.args.badTiles) >= 1, "predio recusa e manda os tiles")
    S.execute('tile(160, 140, nil)')
    S.execute('caio.x, caio.y = 109, 105')
    cooldown()
    cmd(caio, "claim", S.eval("{ x = 109, y = 105 }"))
    check(last_code(caio) == "near_stall", f"colado no ponto da Ana recusa: {last_code(caio)}")

    # expandir: Ana dentro do ponto
    S.execute('ana.x, ana.y = 105, 105')
    paid_before = st.paidUntil
    now = S.eval("__now")
    cooldown()
    cmd(ana, "expand", S.eval(f"{{ stallId = '{st.id}', direction = 'east' }}"))
    check(last_code(ana) == "info:UI_ZRZ_Commerce_Msg_Expanded", f"expandir leste: {last_code(ana)}")
    st = S.eval("stallsOf('Ana')[1]")
    w, h = C.rectSize(st.rect)
    check((w, h) == (5, 4), f"ponto 5x4: {w}x{h}")
    check(S.eval("__bal[key(ana)]") == 404 - 200, "expandir cobrou 200")
    t = S.eval("__now")
    expected = t + int((paid_before - t) * 32 / 40)
    check(abs(st.paidUntil - expected) <= 1, "tempo pago convertido para a manutencao maior")
    check(zone("rzc_stall_" + st.id).areas[1].x2 == st.rect.x2, "zona acompanha a expansao")
    S.execute('ana.x, ana.y = 140, 140')
    cooldown()
    cmd(ana, "expand", S.eval(f"{{ stallId = '{st.id}', direction = 'east' }}"))
    check(last_code(ana) == "stand_inside", "expandir longe do ponto recusa")
    S.execute('ana.x, ana.y = 105, 105; SandboxVars.ZonesRefugioZCommerce.MaxSize = 5')
    cooldown()
    cmd(ana, "expand", S.eval(f"{{ stallId = '{st.id}', direction = 'east' }}"))
    check(last_code(ana) == "too_big", "passar do tamanho maximo recusa")
    S.execute('SandboxVars.ZonesRefugioZCommerce.MaxSize = nil')
    cooldown()
    cmd(bia, "expand", S.eval(f"{{ stallId = '{st.id}', direction = 'south' }}"))
    check(last_code(bia) == "not_owner", "outro jogador nao expande")

    # pagar manutencao: 1 dia = 40
    S.execute('__bal[key(ana)] = 5000')
    before = S.eval("stallsOf('Ana')[1].paidUntil")
    cooldown()
    cmd(ana, "payUpkeep", S.eval(f"{{ stallId = '{st.id}', days = 1 }}"))
    check(S.eval("__bal[key(ana)]") == 4960 and S.eval("stallsOf('Ana')[1].paidUntil") == before + DAY, "pagou 1 dia")
    cooldown()
    cmd(ana, "payUpkeep", S.eval(f"{{ stallId = '{st.id}', days = 365 }}"))
    paid = S.eval("stallsOf('Ana')[1].paidUntil")
    check(paid <= S.eval("__now") + 30 * DAY and paid > S.eval("__now") + 29 * DAY, "pagamento limitado a 30 dias")
    cooldown()
    cmd(ana, "payUpkeep", S.eval(f"{{ stallId = '{st.id}', days = 1 }}"))
    check(last_code(ana) == "prepaid_full", "com 30 dias pagos recusa")

    # renomear e tipo
    cooldown()
    cmd(ana, "update", S.eval(f"{{ stallId = '{st.id}', name = 'Mercadinho', kind = 'trade', autopay = false }}"))
    st = S.eval("stallsOf('Ana')[1]")
    check(st.name == "Mercadinho" and st.kind == "trade" and st.autopay is False, "renomear, tipo e debito")
    check(zone("rzc_stall_" + st.id).rules.presentation.title == "Mercadinho", "faixa usa o nome novo")

    # cota de pedidos: dois pedidos no mesmo instante, o segundo some
    n = S.eval("#__sent")
    cmd(ana, "update", S.eval(f"{{ stallId = '{st.id}', name = 'X' }}"))
    check(S.eval("#__sent") == n, "pedido em menos de 400 ms e ignorado")

    # manutencao automatica e tolerancia (ponto da Bia: pago 3 dias, banco 0)
    S.execute('__now = __now + 3 * 86400000 + 1')
    S.eval("C.Server.runUpkeep()")
    check(S.eval("#stallsOf('Bia')") == 1, "vencido, dentro da tolerancia, continua")
    S.execute('__bal[key(bia)] = 32')
    S.eval("C.Server.runUpkeep()")
    bst = S.eval("stallsOf('Bia')[1]")
    check(S.eval("__bal[key(bia)]") == 0 and bst.paidUntil > S.eval("__now"), "debito automatico pagou 1 dia")
    bid = bst.id
    S.execute('__now = __now + 86400000 + 2 * 86400000 + 10')
    S.eval("C.Server.runUpkeep()")
    check(S.eval("#stallsOf('Bia')") == 0, "sem saldo apos a tolerancia, o ponto fecha")
    check(zone("rzc_stall_" + bid) is None, "zona do ponto fechado sai do ZRZ")
    s = last(S.globals().bia, "info")
    check(s is not None and s.args.messageKey == "UI_ZRZ_Commerce_Msg_Closed_unpaid", "dono avisado do fechamento")

    # inatividade: Ana offline por mais de 14 dias (com dias pagos)
    closed = []
    S.globals().__closedHook = lambda stall, reason: closed.append(reason)
    S.execute('C.API.onStallClosed(function(s, r) __closedHook(s, r) end)')
    S.execute('__online = { admin, caio }; __bal[key(ana)] = 999999')
    S.execute('stallsOf("Ana")[1].paidUntil = __now + 400 * 86400000')
    S.execute('__now = __now + 15 * 86400000')
    S.eval("C.Server.runUpkeep()")
    check(S.eval("#stallsOf('Ana')") == 0, "dono inativo perde o ponto")
    check("inactive" in closed, "API avisa o Survivor Shop do fechamento")

    # lote do admin
    S.execute('__online = { admin, caio }')
    cooldown()
    cmd(admin, "adminCreateLot", S.eval("{ name = 'Box 1', rect = { x1 = 400, y1 = 400, x2 = 405, y2 = 405, z = 0 }, rentPrice = 100 }"))
    lot = None
    for k, v in S.eval("C.Server.getState().stalls").items():
        if v.origin == "admin":
            lot = v
    check(lot is not None and lot.ownerUser is None and lot.rentPrice == 100, "lote vago criado fora de zona")
    lz = zone("rzc_stall_" + lot.id)
    check(lz is not None and lz.rules.presentation.subtitle == "Lote para alugar", "lote vago espelhado")
    S.execute('caio.x, caio.y = 402, 402; __bal[key(caio)] = 316')
    cooldown()
    cmd(caio, "rentLot", S.eval(f"{{ stallId = '{lot.id}' }}"))
    check(last_code(caio) == "info:UI_ZRZ_Commerce_Msg_Rented", f"Caio aluga: {last_code(caio)}")
    check(S.eval("__bal[key(caio)]") == 0, "aluguel 100 + 3 dias x 72 = 316")
    cooldown()
    cmd(admin, "rentLot", S.eval(f"{{ stallId = '{lot.id}' }}"))
    check(last_code(admin) == "lot_taken", "lote ocupado recusa")
    S.execute('__bal[key(caio)] = 1000')
    cooldown()
    cmd(caio, "expand", S.eval(f"{{ stallId = '{lot.id}', direction = 'north' }}"))
    check(last_code(caio) == "info:UI_ZRZ_Commerce_Msg_Expanded", f"lote do admin cresce fora de zona: {last_code(caio)}")
    cooldown()
    cmd(caio, "release", S.eval(f"{{ stallId = '{lot.id}' }}"))
    lot = S.eval(f"C.Server.getState().stalls['{lot.id}']")
    check(lot is not None and lot.ownerUser is None and lot.name == "Box 1", "devolver: lote volta vago com o nome dele")
    check(zone("rzc_stall_" + lot.id).rules.presentation.subtitle == "Lote para alugar", "faixa volta para lote vago")

    # zonas: conserto apos edicao e zona alheia
    zid = "rzc_stall_" + lot.id
    S.execute(f'__zrzState.zones["{zid}"].areas[1].x2 = 999')
    S.execute(f'__zrzState.zones["rzc_district_d1"] = nil')
    G.tick()
    check(zone(zid).areas[1].x2 == lot.rect.x2, "zona editada volta ao registro")
    check(zone("rzc_district_d1") is not None, "zona apagada e recriada")
    S.execute('__zrzState.zones["rzc_stall_s999"] = { id = "rzc_stall_s999", ownership = { source = "admin" }, areas = {} }')
    G.tick()
    check(zone("rzc_stall_s999") is not None, "zona de outro sistema com o mesmo prefixo fica intocada")
    S.execute('__zrzState.zones["rzc_stall_s998"] = { id = "rzc_stall_s998", ownership = { source = "commerce" }, areas = {} }')
    G.tick()
    check(zone("rzc_stall_s998") is None, "zona orfa do comercio e apagada")

    # remover
    cooldown()
    cmd(admin, "adminRemoveStall", S.eval(f"{{ stallId = '{lot.id}' }}"))
    check(S.eval(f"C.Server.getState().stalls['{lot.id}']") is None and zone(zid) is None, "admin remove o lote")

    # persistencia: recarregar do ModData
    count = S.eval("countKeys(C.Server.getState().stalls)")
    districts = S.eval("countKeys(C.Server.getState().districts)")
    S.execute('fire("OnInitGlobalModData")')
    check(S.eval("countKeys(C.Server.getState().stalls)") == count
          and S.eval("countKeys(C.Server.getState().districts)") == districts, "estado volta igual do ModData")

    # API
    S.execute('caio.x, caio.y = 120, 120; __bal[key(caio)] = 5000; __online = { admin, caio }')
    cooldown()
    cmd(caio, "claim", S.eval("{ x = 120, y = 120, name = 'Oficina do Caio', kind = 'service' }"))
    api = S.eval("C.API")
    st = api.getStallAt(121, 121, 0)
    check(st is not None and st.name == "Oficina do Caio" and st.ownerKey == "steam:id_Caio", "API.getStallAt")
    check(api.isInsideStall(S.globals().caio, st.id) is True, "API.isInsideStall")
    check(len(api.listStallsOf("caio")) == 1 and api.ownerOf(st.id) == "Caio", "API.listStallsOf / ownerOf")
    st.name = "hack"
    check(api.getStall(st.id).name == "Oficina do Caio", "API devolve copia")

    # snapshot nao vaza a chave do banco e so mostra o vencimento ao dono
    cooldown()
    cmd(admin, "requestSnapshot")
    snap = last(admin, "snapshot").args
    some = snap.stalls[st.id]
    check(some.ownerKey is None, "snapshot sem a chave do banco")
    S.execute('ze = newPlayer("Ze", 0, 0); __online = { admin, caio, ze }')
    cooldown()
    cmd(S.globals().ze, "requestSnapshot")
    snap = last(S.globals().ze, "snapshot").args
    check(snap.stalls[st.id].paidUntil is None, "outro jogador nao ve o vencimento")

    # sandbox desligado
    S.execute('SandboxVars.ZonesRefugioZCommerce.Enabled = false')
    G.tick()
    check(S.eval('(function() for id, z in pairs(__zrzState.zones) do if id:find("^rzc_") and z.ownership.source ~= "admin" then return false end end return true end)()'),
          "comercio desligado tira as zonas espelhadas")
    cooldown()
    cmd(S.globals().caio, "update", S.eval(f"{{ stallId = '{st.id}', name = 'Y' }}"))
    check(last_code(S.globals().caio) == "disabled", "comercio desligado recusa pedidos")
    S.execute('SandboxVars.ZonesRefugioZCommerce.Enabled = true')
    G.tick()
    check(zone("rzc_stall_" + st.id) is not None, "religar devolve as zonas")


def check_phase3():
    """Fase 3: socios, Kit de Banca e feiras."""
    S.execute('''
      Inv = {}
      Inv.__index = Inv
      function newInv() return setmetatable({ list = {} }, Inv) end
      function Inv:getItems() local l = self.list return { size = function() return #l end, get = function(_, i) return l[i + 1] end } end
      __itemId = 5000
      function Inv:AddItem(ft)
        __itemId = __itemId + 1
        local it = { id = __itemId, ft = ft }
        function it:getFullType() return self.ft end
        function it:getID() return self.id end
        table.insert(self.list, it)
        return it
      end
      function Inv:Remove(it) for i, o in ipairs(self.list) do if o == it then table.remove(self.list, i) return end end end
      function Inv:count(ft) local n = 0 for _, o in ipairs(self.list) do if o.ft == ft then n = n + 1 end end return n end
      function Player:getInventory() self.inv = self.inv or newInv() return self.inv end
      admin3 = newPlayer("Admin3", 1050, 1050, { staff = true })
      dono = newPlayer("Dono", 1005, 1005)
      socia = newPlayer("Socia", 1006, 1006)
      fora = newPlayer("Fora", 1007, 1007)
      __online = { admin3, dono, socia, fora }
      __bal[key(dono)] = 5000
      SandboxVars.ZonesRefugioZCommerce.MaxPartners = 1
    ''')
    G = S.globals()
    cmd = G.cmd
    admin3, dono, socia, fora = G.admin3, G.dono, G.socia, G.fora
    cooldown()
    cmd(admin3, "adminCreateDistrict", S.eval("{ name = 'Praca', rect = { x1 = 1000, y1 = 1000, x2 = 1099, y2 = 1099, z = 0 } }"))
    did = S.eval("(function() for id, d in pairs(C.Server.getState().districts) do if d.name == 'Praca' then return id end end end)()")
    cooldown()
    cmd(dono, "claim", S.eval("{ x = 1005, y = 1005, name = 'Armazem' }"))
    st = S.eval("stallsOf('Dono')[1]")
    check(st is not None, f"dono clama na praca: {last_code(dono)}")

    # socios
    cooldown()
    cmd(socia, "addPartner", S.eval(f"{{ stallId = '{st.id}', username = 'Fora' }}"))
    check(last_code(socia) == "not_owner", "so o dono chama socio")
    cooldown()
    cmd(dono, "addPartner", S.eval(f"{{ stallId = '{st.id}', username = 'Ninguem' }}"))
    check(last_code(dono) == "partner_not_found", "socio precisa estar online")
    cooldown()
    cmd(dono, "addPartner", S.eval(f"{{ stallId = '{st.id}', username = 'socia' }}"))
    check(last_code(dono) == "info:UI_ZRZ_Commerce_Msg_PartnerAdded", f"socia entra: {last_code(dono)}")
    check(last_code(socia) == "info:UI_ZRZ_Commerce_Msg_PartnerInvited", "socia avisada")
    api = S.eval("C.API")
    check(api.canWork(st.id, "Socia") is True and api.canWork(st.id, "Fora") is False, "API.canWork")
    check(api.getStall(st.id).partners[1].user == "Socia", "API copia os socios")
    cooldown()
    cmd(dono, "addPartner", S.eval(f"{{ stallId = '{st.id}', username = 'Fora' }}"))
    check(last_code(dono) == "partner_limit", "limite de socios")
    cooldown()
    cmd(socia, "expand", S.eval(f"{{ stallId = '{st.id}', direction = 'east' }}"))
    check(last_code(socia) == "not_owner", "socio nao expande")
    cooldown()
    cmd(socia, "removePartner", S.eval(f"{{ stallId = '{st.id}', username = 'Socia' }}"))
    check(last_code(socia) == "info:UI_ZRZ_Commerce_Msg_PartnerLeft", "socio pode sair")
    check(S.eval(f"#C.Server.getState().stalls['{st.id}'].partners") == 0, "saiu da lista")
    cooldown()
    cmd(dono, "addPartner", S.eval(f"{{ stallId = '{st.id}', username = 'Socia' }}"))
    S.execute("__store = __store")  # persistiu: recarregar mantem
    check(S.eval(f"__store[C.STORE_KEY].stalls['{st.id}'].partners[1].user") == "Socia", "socios salvos no ModData")

    # Kit de Banca
    cooldown()
    cmd(fora, "placeKit", S.eval("{ x = 1030, y = 1030 }"))
    check(last_code(fora) == "kit_missing", "sem kit no inventario recusa")
    S.execute("fora:getInventory():AddItem(C.KIT_ITEM)")
    S.execute("fora.x, fora.y = 1300, 1300")
    cooldown()
    cmd(fora, "placeKit", S.eval("{ x = 1300, y = 1300 }"))
    check(last_code(fora) == "info:UI_ZRZ_Commerce_Msg_KitPlaced", f"KitAnywhere: banca fora da zona: {last_code(fora)}")
    check(S.eval("fora:getInventory():count(C.KIT_ITEM)") == 0, "kit saiu do inventario")
    kit = S.eval("stallsOf('Fora')[1]")
    check(kit.origin == "kit" and kit.expiresAt == S.eval("__now") + 24 * 3600000, "banca de 24h")
    check(S.eval("C.countOwnedBy(C.Server.getState().stalls, 'Fora')") == 0, "banca nao conta no limite de pontos")
    S.execute("fora:getInventory():AddItem(C.KIT_ITEM)")
    cooldown()
    cmd(fora, "placeKit", S.eval("{ x = 1320, y = 1320 }"))
    check(last_code(fora) == "kit_one", "uma banca por vez")
    cooldown()
    cmd(fora, "expand", S.eval(f"{{ stallId = '{kit.id}', direction = 'east' }}"))
    check(last_code(fora) == "kit_fixed", "banca nao expande")
    # desmontar devolve o kit e comeca a espera
    cooldown()
    cmd(fora, "release", S.eval(f"{{ stallId = '{kit.id}' }}"))
    check(S.eval("fora:getInventory():count(C.KIT_ITEM)") == 2, "desmontar devolve o kit")
    check(S.eval("#stallsOf('Fora')") == 0, "banca desmontada sumiu")
    cooldown()
    cmd(fora, "placeKit", S.eval("{ x = 1300, y = 1300 }"))
    check(last_code(fora) == "kit_cooldown", f"espera entre bancas: {last_code(fora)}")
    # vence sozinha
    S.execute("__now = __now + 13 * 3600000")
    cooldown()
    cmd(fora, "placeKit", S.eval("{ x = 1300, y = 1300 }"))
    check(last_code(fora) == "info:UI_ZRZ_Commerce_Msg_KitPlaced", "depois da espera, monta de novo")
    S.execute("__closed = {}; C.API.onStallClosed(function(st, reason) table.insert(__closed, reason) end)")
    S.execute("__now = __now + 25 * 3600000")
    S.globals().C.Server.runUpkeep()
    check(S.eval("#stallsOf('Fora')") == 0 and S.eval("__closed[#__closed]") == "expired",
          f"banca vence e fecha (aviso {S.eval('__closed[#__closed]')})")
    check(S.eval("fora:getInventory():count(C.KIT_ITEM)") == 1, "vencer nao devolve o kit")

    # feiras
    S.execute(f"__bal[key(dono)] = 0; C.Server.getState().stalls['{st.id}'].autopay = false")
    paid_before = S.eval(f"C.Server.getState().stalls['{st.id}'].paidUntil")
    cooldown()
    cmd(dono, "adminStartFair", S.eval(f"{{ districtId = '{did}', hours = 3 }}"))
    check(last_code(dono) == "admin_required", "so admin abre feira")
    cooldown()
    cmd(admin3, "adminStartFair", S.eval(f"{{ districtId = '{did}', hours = 3, name = 'Feira de Sabado' }}"))
    check(last_code(socia) == "info:UI_ZRZ_Commerce_Msg_FairStarted", "todos online recebem o aviso da feira")
    check(api.fairOfStall(st.id) is not None and api.fairOfStall(st.id).name == "Feira de Sabado", "API.fairOfStall")
    S.execute("__now = __now + 2 * 3600000")
    S.globals().C.Server.runUpkeep()
    paid_after = S.eval(f"C.Server.getState().stalls['{st.id}'].paidUntil")
    check(paid_after - paid_before >= 2 * 3600000 - 10, f"feira empurra o vencimento ({(paid_after - paid_before) / 3600000:.2f}h)")
    # banca na feira: sem espera e dura ate o fim da feira
    S.execute("fora.x, fora.y = 1060, 1060; __itemId = __itemId; C.Server.getState().kitCooldown['fora'] = __now + 99 * 3600000")
    cooldown()
    cmd(fora, "placeKit", S.eval("{ x = 1060, y = 1060 }"))
    check(last_code(fora) == "info:UI_ZRZ_Commerce_Msg_KitPlaced", f"na feira, banca sem espera: {last_code(fora)}")
    cooldown()
    cmd(socia, "requestSnapshot")
    snap = last(socia, "snapshot").args
    check(snap.fairs[did] is not None, "snapshot leva as feiras")
    S.execute("__now = __now + 2 * 3600000")
    S.globals().C.Server.expireFairs()
    check(S.eval(f"C.Server.getState().fairs['{did}']") is None, "feira vence sozinha")
    check(last(socia, "info").args.messageKey == "UI_ZRZ_Commerce_Msg_FairEnded", "aviso de fim da feira")


# =============================================================================== PARTE B: telas
def run_ui(outdir):
    import test_kit_offline as K
    from PIL import Image
    lua, ops = K.lua, K.ops

    texts = json.loads((TRANSLATE / "PTBR" / "UI.json").read_text(encoding="utf-8"))
    ZMOD = REPO / "Contents" / "mods" / "ZonesRefugioZ" / "42"
    lua.globals().__zrz_text = lambda k: texts.get(k, k)
    lua.globals().__tex_exists = lambda path: (K.MOD / path).exists() or (ZMOD / path).exists()

    def tex_img(path):
        if path not in K.tex_cache:
            src = K.MOD / path
            K.tex_cache[path] = Image.open(src if src.exists() else ZMOD / path).convert("RGBA")
        return K.tex_cache[path]
    K.tex_img = tex_img

    lua.execute(r'''
package.path = "%s/?.lua;%s/?.lua;" .. package.path
function isServer() return false end
function isClient() return true end
unpack = unpack or table.unpack
function getText(k, ...)
  local s = __zrz_text(k)
  local args = { ... }
  for i, v in ipairs(args) do s = string.gsub(s, "%%%%" .. i, function() return tostring(v) end) end
  return s
end
Keyboard.KEY_ESCAPE = 1
local function addEv(name) Events[name] = Events[name] or { Add = function(f) __ev = __ev or {} __ev[name] = __ev[name] or {} table.insert(__ev[name], f) end } end
for _, n in ipairs({ "OnServerCommand", "OnGameStart", "OnFillWorldObjectContextMenu", "OnFillInventoryObjectContextMenu", "OnNewFire" }) do addEv(n) end
function fireUi(name, ...) for _, f in ipairs((__ev or {})[name] or {}) do f(...) end end

__cmds = {}
function sendClientCommand(module, command, args) table.insert(__cmds, { module = module, command = command, args = args }) end
__me = { name = "Ana", x = 105, y = 105, z = 0, staff = false }
local P = {}
P.__index = P
function P:getUsername() return self.name end
function P:getX() return self.x end
function P:getY() return self.y end
function P:getZ() return self.z end
function P:getPlayerNum() return 0 end
function P:isAccessLevel(l) return self.staff end
function P:getAccessLevel() return self.staff and "admin" or "none" end
function P:setHaloNote(t) __halo = t end
function P:getInventory() return self.inv end
function P:getSquare() return { getX = function() return self.x end, getY = function() return self.y end, getZ = function() return 0 end } end
setmetatable(__me, P)
__me.inv = { isInCharacterInventory = function() return true end }
function getPlayer() return __me end
function getSpecificPlayer() return __me end
function getActivatedMods() return { contains = function(_, id) return __kitOn ~= false end } end
__highlights = {}
function addAreaHighlightForPlayer(n, x1, y1, x2, y2, z, r, g, b, a) table.insert(__highlights, { x1, y1, x2, y2, r, g, b }) end
__iso = { x = 105, y = 105 }
function screenToIsoX() return __iso.x end
function screenToIsoY() return __iso.y end
function getMouseX() return 0 end
function getMouseY() return 0 end
function instanceof() return false end
function getCell() return { getGridSquare = function(_, x, y, z)
  return { getBuilding = function() return nil end, getRoom = function() return nil end, Is = function() return false end,
           getObjects = function() return { size = function() return 0 end } end,
           getX = function() return x end, getY = function() return y end, getZ = function() return z end } end } end

package.loaded["ISUI/ISTextEntryBox"] = true
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(title, x, y, w, h) local o = ISPanel.new(self, x, y, w, h) o.text = title or "" return o end
function ISTextEntryBox:getText() return self.text end
function ISTextEntryBox:setText(t) self.text = t end
function ISTextEntryBox:prerender() self:drawRect(0, 0, self.width, self.height, 1, 0.05, 0.05, 0.06) self:drawText(self.text, 6, 6, 1, 1, 1, 1, UIFont.Small) end
function ISButton:setTitle(t) self.title = t end
function ISCollapsableWindow:close() self:setVisible(false) end
package.loaded["ISUI/ISModalDialog"] = true
__modals = {}
ISModalDialog = ISPanel:derive("ISModalDialog")
function ISModalDialog:new(x, y, w, h, text, yesno, target, onclick) local o = ISPanel.new(self, x, y, w, h) o.text = text o.onclick = onclick table.insert(__modals, o) return o end
function answer(yes) local m = table.remove(__modals) m.onclick(nil, { internal = yes and "YES" or "NO" }) end
package.loaded["ISUI/ISWorldObjectContextMenu"] = true
ISWorldObjectContextMenu = { disableWorldMenu = false, addToolTip = function() return {} end }
package.loaded["Moveables/ISMoveablesAction"] = true
ISMoveablesAction = {}
function ISMoveablesAction:isValid() return true end
ISInventoryTransferAction = {}
function ISInventoryTransferAction:isValid() return true end
ISGrabItemAction = {}
function ISGrabItemAction:isValid() return true end
package.loaded["ISUI/Maps/ISWorldMap"] = true
ISWorldMap = ISUIElement:derive("ISWorldMap")
function ISWorldMap.ShowWorldMap(n, x, y, z) __shownMap = { x, y, z } end
ISContextMenu = {}
local Menu = {}
Menu.__index = Menu
function newMenu() return setmetatable({ options = {} }, Menu) end
function Menu:addOption(name, target, fn, ...) local o = { name = name, target = target, fn = fn, args = { ... } } table.insert(self.options, o) return o end
function Menu:addSubMenu(o, sub) o.sub = sub end
function ISContextMenu:getNew() return newMenu() end
ZonesRefugioZ = ZonesRefugioZ or {}
require "ZRZ_Shared"
require "ZRZ_CommerceClient"
require "ZRZ_CommerceProtection"
require "ZRZ_CommerceClaimTool"
require "ZRZ_CommerceManager"
require "ZRZ_CommerceContextMenu"
require "ZRZ_CommerceMap"
ISInventoryPaneContextMenu = { addToolTip = function() return {} end }
require "ZRZ_CommerceKitClient"
C = ZonesRefugioZ.Commerce
function feed(snap) fireUi("OnServerCommand", C.MODULE, "snapshot", snap) end
''' % ((ZRZ / "shared").as_posix(), (ZRZ / "client").as_posix()))
    print("Telas do comercio carregaram sem erro.")

    lua.execute('''
      __now = 2000000000
      __snap = { revision = 3, enabled = true, serverNow = __now, bankAvailable = true,
        districts = { d1 = { id = "d1", name = "Feira Central", rect = { x1 = 100, y1 = 100, x2 = 199, y2 = 159, z = 0 } } },
        stalls = {
          s2 = { id = "s2", name = "Bazar da Ana", kind = "food", origin = "player", ownerUser = "Ana", ownerName = "Ana",
                 rect = { x1 = 103, y1 = 103, x2 = 107, y2 = 106, z = 0 }, districtId = "d1",
                 paidUntil = __now + 2 * 86400000 + 5 * 3600000, autopay = true },
          s3 = { id = "s3", name = "Loja de Bia", kind = "shop", origin = "player", ownerUser = "Bia", ownerName = "Bia",
                 rect = { x1 = 128, y1 = 103, x2 = 131, y2 = 106, z = 0 }, districtId = "d1" },
          s4 = { id = "s4", name = "Box 1", kind = "trade", origin = "admin", rect = { x1 = 150, y1 = 120, x2 = 155, y2 = 125, z = 0 },
                 districtId = "d1", rentPrice = 100 },
        } }
      feed(__snap)
    ''')
    check(lua.eval("C.Client.isSynchronized()") is True, "cliente recebe o estado")

    # Dono e socios constroem no proprio ponto (excecao na protecao do ZRZ)
    can = lua.eval("""function(name, x, y, key, staff)
        local p = setmetatable({ name = name, staff = staff == true }, getmetatable(getPlayer()))
        local saved = __me.staff
        __me.staff = staff == true
        local r = false
        for _, fn in ipairs(ZonesRefugioZ.Protection.exceptions) do
            if fn(p, x, y, 0, key) then r = true end
        end
        __me.staff = saved
        return r
    end""")
    check(can("Ana", 104, 104, "noBuilding") is True, "dono constroi no proprio ponto")
    check(can("Ana", 104, 104, "noDestruction") is True, "dono usa a marreta no proprio ponto")
    check(can("Bia", 104, 104, "noBuilding") is False, "outro jogador nao constroi no ponto da Ana")
    check(can("Ana", 129, 104, "noBuilding") is False, "dono nao constroi no ponto de outro")
    check(can("Ana", 151, 121, "noBuilding") is False, "ninguem constroi em lote vago")
    check(can("Ana", 104, 104, "noSafehouse") is False, "excecao nao libera safehouse")
    lua.execute('__snap.stalls.s2.partners = { { user = "Caio", name = "Caio" } }; feed(__snap)')
    check(can("Caio", 104, 104, "noBuilding") is True, "socio constroi no ponto")
    lua.execute('SandboxVars = SandboxVars or {}; SandboxVars.ZonesRefugioZCommerce = SandboxVars.ZonesRefugioZCommerce or {}; SandboxVars.ZonesRefugioZCommerce.OwnerCanBuild = false')
    check(can("Ana", 104, 104, "noBuilding") is False, "opcao desligada: dono nao constroi")
    lua.execute('SandboxVars.ZonesRefugioZCommerce.OwnerCanBuild = nil; __snap.stalls.s2.partners = nil; feed(__snap)')

    # Gerenciador: meu ponto
    win = lua.eval("C.Manager.open()")
    check(win is not None, "Gerenciador abre com o kit")
    check(win.stallId == "s2", "abre no ponto do jogador")
    titles = [b.title for b in win.expandBtns.values()]
    check(titles[2] == "Oeste  $200" and titles[0] == "Norte  $250", f"botoes de expandir com custo: {titles}")
    pays = [b.title for b in win.payBtns.values()]
    check(pays[0] == "+1d  $40" and pays[2] == "Encher  $1200", f"botoes de pagar: {pays}")
    check(win.adminList.visible is False and win.claimBtn.visible is False, "aba Meu ponto sem itens de admin")
    K.ops.clear()
    K.frame([win])
    texts_drawn = [o[1] for o in K.ops if o[0] == "text"]
    check(any("Pago por mais 2d 5h" in str(t) for t in texts_drawn), "situacao do pagamento na tela")
    check(any("$40 por dia" in str(t) for t in texts_drawn), "manutencao por dia na tela")
    K.rasterize(list(K.ops), "commerce_manager_stall.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))

    lua.execute("__cmds = {}")
    lua.eval("function(w) w:onExpand(w.expandBtns[1]) end")(win)
    check(lua.eval("#__modals") == 1, "expandir pede confirmacao")
    lua.execute("answer(true)")
    c = lua.eval("__cmds[#__cmds]")
    check(c is not None and c.command == "expand" and c.args.direction == "north" and c.args.stallId == "s2", "confirmar manda expand")
    lua.eval("function(w) w:onPay(w.payBtns[2]) end")(win)
    c = lua.eval("__cmds[#__cmds]")
    check(c.command == "payUpkeep" and c.args.days == 7, "pagar 7 dias")
    lua.eval("function(w) w:onKind() w.nameEntry:setText('Novo Nome') w:onSave() end")(win)
    c = lua.eval("__cmds[#__cmds]")
    check(c.command == "update" and c.args.name == "Novo Nome" and c.args.kind == "shop", "salvar nome e proximo tipo")
    lua.eval("function(w) w:onRelease() end")(win)
    lua.execute("answer(false)")
    check(lua.eval("__cmds[#__cmds]").command == "update", "recusar abandonar nao manda nada")
    lua.eval("function(w) w:onMap() end")(win)
    check(lua.eval("__shownMap") is not None and lua.eval("__shownMap[1]") == 105.5, "ver no mapa centra no ponto")

    # mensagens do servidor
    lua.execute('fireUi("OnServerCommand", C.MODULE, "rejected", { code = "insufficient_funds", messageKey = "UI_ZRZ_Commerce_Err_insufficient_funds", messageArgs = { "596" } })')
    toasts = lua.eval("RZUI.Toast and RZUI.Toast.items or nil")
    halo = lua.eval("__halo")
    check(halo is None or "596" in str(halo), "mensagem de erro traduzida")

    # sem ponto (Caio)
    lua.execute('__me.name = "Caio"; feed(__snap)')
    win.stallId = None
    win.loadedStallId = None
    win.refresh(win)
    check(win.claimBtn.visible is True and win.expandBtns[1].visible is False, "sem ponto: so o botao de montar")
    K.ops.clear()
    K.frame([win])
    K.rasterize(list(K.ops), "commerce_manager_empty.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))

    # socios (Ana dona do s2 com uma socia; Bia socia do s2)
    lua.execute('''
      __me.name = "Ana"
      __snap.stalls.s2.partners = { { user = "Davi", name = "Davi" } }
      feed(__snap)
    ''')
    win.stallId = "s2"
    win.loadedStallId = None
    lua.eval("function(w) w.tab = 'partners' w:refresh() end")(win)
    check(win.partnerList.visible is True and win.partnerAddBtn.visible is True and win.partnerLeaveBtn.visible is False,
          "dono ve a aba Socios com adicionar")
    check(win.partnerList.count == 1, f"lista com a socia: {win.partnerList.count}")
    K.ops.clear()
    K.frame([win])
    K.rasterize(list(K.ops), "commerce_manager_partners.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))
    lua.eval("function(w) w.partnerEntry:setText('Caio') w:onPartnerAdd() end")(win)
    c = lua.eval("__cmds[#__cmds]")
    check(c.command == "addPartner" and c.args.username == "Caio" and c.args.stallId == "s2", "adicionar socio manda o pedido")
    lua.execute('__me.name = "Davi"; feed(__snap)')
    win.stallId = None
    lua.eval("function(w) w.tab = 'partners' w:refresh() end")(win)
    check(win.partnerLeaveBtn.visible is True and win.partnerAddBtn.visible is False, "socia so pode sair")
    lua.execute('__me.name = "Ana"; __snap.stalls.s2.partners = nil; feed(__snap)')

    # banca do kit (Caio)
    lua.execute('''
      __snap.stalls.k9 = { id = "k9", name = "Banca do Caio", kind = "shop", origin = "kit", ownerUser = "Caio", ownerName = "Caio",
        rect = { x1 = 170, y1 = 140, x2 = 173, y2 = 143, z = 0 }, districtId = "d1", expiresAt = __now + 5 * 3600000,
        paidUntil = __now + 5 * 3600000 }
      __me.name = "Caio"
      feed(__snap)
    ''')
    win.stallId = "k9"
    win.loadedStallId = None
    lua.eval("function(w) w.tab = 'stall' w:refresh() end")(win)
    check(win.expandBtns[1].visible is False and win.payBtns[1].visible is False and win.releaseBtn.title == "Desmontar",
          "banca: sem expandir/pagar, botao Desmontar")
    K.ops.clear()
    K.frame([win])
    texts_drawn = [str(o[1]) for o in K.ops if o[0] == "text"]
    check(any("desmonta em 5h" in t for t in texts_drawn), f"banca mostra quando desmonta")
    K.rasterize(list(K.ops), "commerce_manager_kit.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))

    # kit no inventario: clique direito
    lua.execute('''
      __kitItem = { getFullType = function() return C.KIT_ITEM end, getID = function() return 77 end,
                    getContainer = function() return "main" end }
      function getSpecificPlayer() return { getInventory = function() return "main" end } end
      __snap.stalls.k9 = nil
      feed(__snap)
      __ictx = newMenu()
      fireUi("OnFillInventoryObjectContextMenu", 0, __ictx, { __kitItem })
    ''')
    opt = lua.eval("__ictx.options[1]")
    check(opt is not None and opt.name == "Montar banca aqui" and not opt.notAvailable, "menu do kit no inventario")
    lua.execute("__ictx.options[1].fn(__ictx.options[1].target)")
    tool = lua.eval("C.ClaimTool.active")
    check(tool is not None and tool.opts.kit is True, "kit abre a ferramenta no modo banca")
    lua.execute('__iso.x, __iso.y = 300, 300')
    tool.evaluate(tool)
    check(tool.result.ok is True and tool.result.cost == 0, f"banca vale fora da zona e sem custo: {tool.result.code}")
    K.ops.clear()
    K.frame([tool])
    K.rasterize(list(K.ops), "commerce_kit_tool.png", outdir, crop=(tool.x, tool.y, tool.x + tool.width, tool.y + tool.height))
    lua.execute('C.ClaimTool.active:onMouseDownOutside(0, 0)')
    lua.execute("answer(true)")
    c = lua.eval("__cmds[#__cmds]")
    check(c.command == "placeKit" and c.args.itemId == 77 and c.args.x == 300, "confirmar manda placeKit")

    # admin
    lua.execute('__me.staff = true; __me.name = "Admin"')
    lua.eval("function(w) w.tab = 'admin' w:refresh() end")(win)
    check(win.adminList.visible is True and len(win.adminRows) == 4, f"admin lista zona + 3 pontos: {len(win.adminRows)}")
    lua.eval("function(w) w.adminList:setSelected(1, true) w.adminPrice:setText('3') w:onAdminFair() end")(win)
    lua.execute("answer(true)")
    c = lua.eval("__cmds[#__cmds]")
    check(c.command == "adminStartFair" and c.args.districtId == "d1" and c.args.hours == 3, "abrir feira na zona escolhida")
    lua.execute('__snap.fairs = { d1 = { districtId = "d1", name = "Feira de Sabado", startsAt = __now - 1, endsAt = __now + 3 * 3600000 } }; feed(__snap)')
    lua.eval("function(w) w.adminPrice:setText('') w:refresh() end")(win)
    check("FEIRA" in str(win.adminRows[1].right), f"lista marca a feira: {win.adminRows[1].right}")
    K.ops.clear()
    K.frame([win])
    K.rasterize(list(K.ops), "commerce_manager_admin.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))
    lua.eval("function(w) w.adminName:setText('Feira Nova') w:onDrawDistrict() end")(win)
    tool = lua.eval("C.ClaimTool.active")
    check(tool is not None and tool.mode == "drag", "desenhar zona abre o modo arrastar")
    lua.execute('__iso.x, __iso.y = 300, 300; C.ClaimTool.active:onMouseDownOutside(0, 0); __iso.x, __iso.y = 340, 320; C.ClaimTool.active:onMouseMoveOutside(); C.ClaimTool.active:onMouseUpOutside()')
    lua.execute("answer(true)")
    c = lua.eval("__cmds[#__cmds]")
    check(c.command == "adminCreateDistrict" and c.args.name == "Feira Nova" and c.args.rect.x2 == 340 and c.args.rect.y2 == 320,
          "arrastar e confirmar cria a zona")
    lua.execute('__me.staff = false; __me.name = "Ana"')
    win.close(win)

    # menu do chao
    def menu_at(x, y):
        lua.execute(f'__ctx = newMenu(); fireUi("OnFillWorldObjectContextMenu", 0, __ctx, {{ {{ getSquare = function() return {{ getX = function() return {x} end, getY = function() return {y} end, getZ = function() return 0 end }} end }} }}, false)')
        root = lua.eval("__ctx.options[1]")
        return [o.name for o in root.sub.options.values()] if root else []
    names = menu_at(105, 105)
    check('Gerenciar "Bazar da Ana"' in names, f"menu no proprio ponto: {names}")
    names = menu_at(152, 122)
    check("Alugar este lote" in names, f"menu no lote vago: {names}")
    names = menu_at(129, 104)
    check(any("Loja de Bia de Bia" == n for n in names) and not any(n.startswith("Gerenciar \"") for n in names), f"menu no ponto alheio: {names}")
    names = menu_at(180, 150)
    check("Montar ponto comercial" in names and "Gerenciador do Comércio" in names, f"menu no chao livre: {names}")

    # protecao
    sq = lambda x, y: lua.eval(f"{{ getX = function() return {x} end, getY = function() return {y} end, getZ = function() return 0 end }}")
    act = lua.eval("function(sq) return ISMoveablesAction.isValid({ square = sq, character = __me }) end")
    check(act(sq(129, 104)) is False, "nao mexe em movel no ponto alheio")
    check(act(sq(104, 104)) is True, "dono mexe no proprio ponto")
    check(act(sq(152, 122)) is False, "ninguem mexe no lote vago")
    check(act(sq(180, 150)) is True, "fora de ponto segue o jogo")
    xfer = lua.eval("""function(sq) local c = { getSourceGrid = function() return sq end, isInCharacterInventory = function() return false end }
        return ISInventoryTransferAction.isValid({ character = __me, srcContainer = c, destContainer = __me.inv }) end""")
    check(xfer(sq(129, 104)) is False and xfer(sq(104, 104)) is True, "conteiner do ponto so para o dono")
    grab = lua.eval("function(sq) return ISGrabItemAction.isValid({ character = __me, item = { getSquare = function() return sq end } }) end")
    check(grab(sq(129, 104)) is False, "item no chao do ponto alheio protegido")

    # ferramenta de clamar
    lua.execute('__me.name = "Caio"; feed(__snap); C.ClaimTool.open(); __iso.x, __iso.y = 180, 150')
    tool = lua.eval("C.ClaimTool.active")
    tool.evaluate(tool)
    check(tool.result.ok is True and tool.result.cost == 596, f"previa livre na zona, custo 596: {tool.result.code}")
    K.ops.clear()
    lua.execute("__highlights = {}")
    K.frame([tool])
    check(lua.eval("#__highlights") >= 3, "pinta zona, pontos e o quadrado no chao")
    K.rasterize(list(K.ops), "commerce_claim_tool.png", outdir, crop=(tool.x, tool.y, tool.x + tool.width, tool.y + tool.height))
    lua.execute('__iso.x, __iso.y = 300, 300')
    tool.evaluate(tool)
    check(tool.result.ok is False and tool.result.code == "outside_zone", "previa vermelha fora da zona")
    lua.execute('__iso.x, __iso.y = 180, 150; C.ClaimTool.active:onMouseDownOutside(0, 0)')
    lua.execute("answer(true)")
    c = lua.eval("__cmds[#__cmds]")
    check(c.command == "claim" and c.args.x == 180 and c.args.y == 150, "confirmar manda claim")
    check(lua.eval("C.ClaimTool.active") is None, "ferramenta fecha depois de confirmar")

    # mapa
    lua.execute('''
      __map = ISWorldMap:new(0, 0, 640, 400)
      __map.mapAPI = { uiToWorldX = function(_, x) return 60 + x / 4 end, uiToWorldY = function(_, x, y) return 80 + y / 4 end,
                       worldToUIX = function(_, x) return (x - 60) * 4 end, worldToUIY = function(_, x, y) return (y - 80) * 4 end }
      __layers = ZonesRefugioZ.Outposts.Map
    ''')
    check(lua.eval("#__layers.overlays") >= 1 and lua.eval("#__layers.pickers") >= 1, "pinos entram como camada do mapa")
    lua.execute('__me.name = "Ana"')
    K.ops.clear()
    lua.execute("__layers.overlays[#__layers.overlays](__map)")
    pins = [o for o in K.ops if o[0] == "tex" and "Commerce/glyph_" in str(o[1])]
    check(len(pins) == 3, f"3 pinos desenhados: {len(pins)}")
    plates = sorted(str(o[1]).split("plate_")[1] for o in K.ops if o[0] == "tex" and "plate_" in str(o[1]))
    check(plates == ["free.png", "mine.png", "owned.png"], f"estados dos pinos: {plates}")
    K.rasterize(list(K.ops), "commerce_map_pins.png", outdir, crop=(0, 0, 640, 400))
    model = lua.eval("__layers.pickers[#__layers.pickers]((105.5 - 60) * 4, (105 - 80) * 4)")
    check(model is not None and model.title == "Bazar da Ana" and model.state == "mine", "cartao do pino do proprio ponto")
    model = lua.eval("__layers.pickers[#__layers.pickers]((153 - 60) * 4, (123 - 80) * 4)")
    check(model is not None and model.state == "free" and "Aluguel: $100" in [model.lines[i].text for i in range(1, len(model.lines) + 1)],
          "cartao do lote vago com aluguel")

    # sem o kit
    lua.execute("__kitOn = false; __halo = nil; C.Manager.instance = nil")
    inst = lua.eval("C.Manager.open()")
    check(inst is None, "sem o kit o Gerenciador nao abre")
    lua.execute("__kitOn = nil")

    # traducoes: toda chave usada existe nos 3 idiomas
    used = set()
    for f in (ZRZ / "client").glob("ZRZ_Commerce*.lua"):
        used |= set(re.findall(r'"(UI_ZRZ_Commerce_\w+)"', f.read_text(encoding="utf-8")))
    for lang in ("PTBR", "PT", "EN"):
        data = json.loads((TRANSLATE / lang / "UI.json").read_text(encoding="utf-8"))
        missing = sorted(k for k in used if k not in data and not k.endswith("_"))  # prefixos concatenados
        check(not missing, f"{lang}: faltam {missing[:5]}")
        sb = json.loads((TRANSLATE / lang / "Sandbox.json").read_text(encoding="utf-8"))
        check("Sandbox_ZRZ_Commerce_UpkeepPerTilePerDay" in sb, f"{lang}: opcoes de sandbox")
    opts = (ZRZ.parent / "sandbox-options.txt").read_text(encoding="utf-8")
    for name in S.eval("C.DEFAULTS").keys():
        check(f"option ZonesRefugioZCommerce.{name}" in opts, f"sandbox-options.txt sem {name}")
    return K


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "zrz_commerce_previews")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    check_pure()
    check_validation()
    check_server_flow()
    check_phase3()
    run_ui(args.out)
    if failures:
        print(f"\n{len(failures)} falha(s).")
        sys.exit(1)
    print(f"\nComercio: tudo OK. Previas em {args.out}")


if __name__ == "__main__":
    main()
