#!/usr/bin/env python3
"""Teste offline do deposito do outpost (ZonesRefugioZ).

Parte A - servidor REAL (ZRZ_Shared + ZRZ_OutpostShared + ZRZ_OutpostNPCShared + server/ZRZ_OutpostDepot.lua)
com stubs do servidor do outpost, jogador, galoes e sucata (mochila inclusa):
  guardar gasolina ate o teto (galao parcialmente esvaziado), sucata ate o teto, deposito cheio, nada a guardar,
  quem nao e da faccao, fora da area, outpost sem dono, tipo invalido; drawFuel/usePart.
Parte B - tendGenerator REAL (recortado de ZRZ_OutpostNPCServer.lua): o encarregado usa o deposito antes do que
  carrega, completa com o que carrega e grava (commit) so quando tirou do deposito.
Parte C - os arquivos alterados compilam; as chaves de texto usadas existem nas 3 linguas.

Requisitos: pip install lupa. Uso: python test_zrz_outpost_depot_offline.py
"""
import json
import pathlib
import re
import sys

import lupa

REPO = pathlib.Path(__file__).resolve().parents[4]
ZRZ = REPO / "Contents" / "mods" / "ZonesRefugioZ" / "42" / "media" / "lua"

failures = []


def check(cond, msg):
    if not cond:
        failures.append(msg)
        print("FALHA:", msg)


L = lupa.LuaRuntime(unpack_returned_tuples=True)
L.execute(r'''
next = nil
unpack = table.unpack
function isClient() return false end
function isServer() return true end
function getTimestampMs() return 0 end
function require() end
Events = setmetatable({}, { __index = function(t, k)
    local e = { Add = function(f) rawset(t, "_" .. k, f) end } rawset(t, k, e) return e end })
SandboxVars = { ZonesRefugioZ = {}, ZonesRefugioZOutposts = { Enabled = true } }

function jlist(t) return { size = function() return #t end, get = function(_, i) return t[i + 1] end } end
function mkContainer()
    local c = { items = {} }
    function c:getItems() return jlist(self.items) end
    function c:Remove(item) for i, it in ipairs(self.items) do if it == item then table.remove(self.items, i) return end end end
    return c
end
function mkCan(litres, fluidName)
    local fc = { amount = litres }
    function fc:getAmount() return self.amount end
    function fc:adjustAmount(v) self.amount = v end
    function fc:getPrimaryFluid() return { getFluidTypeString = function() return fluidName or "Petrol" end } end
    return { fc = fc, getFluidContainer = function() return fc end, getFullType = function() return "Base.PetrolCan" end,
             syncItemFields = function() end }
end
function mkScrap() return { getFullType = function() return "Base.ElectronicsScrap" end } end
function mkBag(inner) return { getFullType = function() return "Base.Bag_Schoolbag" end, getInventory = function() return inner end } end
function mkPlayer(x, y)
    local p = { inv = mkContainer(), x = x, y = y }
    function p:getInventory() return self.inv end
    return p
end

__msgs = {}
__commits = {}
''')
for f in ("shared/ZRZ_Shared.lua", "shared/ZRZ_OutpostConstants.lua", "shared/ZRZ_OutpostShared.lua"):
    L.execute((ZRZ / f).read_text(encoding="utf-8"))
L.execute(r'''
ZonesRefugioZ.Outposts = ZonesRefugioZ.Outposts or {}
function ZonesRefugioZ.getOutpostNPCOptions()
    return { depotMaxFuelLitres = 40, depotMaxScrap = 10, generatorService = true,
             refuelBelowPercent = 30, repairBelowPercent = 60, repairPerScrap = 6 }
end
__def = { id = "op1", areas = { { x1 = 0, y1 = 0, x2 = 10, y2 = 10, minZ = 0, maxZ = 0 } } }
__rt = ZonesRefugioZ.normalizeOutpostRuntimeState(__def, { status = "owned", ownerFactionId = "F1" })
__member = {}
ZonesRefugioZ.Outposts.Server = {
    isReady = function() return true end,
    outpostsEnabled = function() return true end,
    getOutpostState = function(id) if id == "op1" then return __def, __rt end return nil, nil end,
    canPlayerManageOutpost = function(p, rt) return __member[p] == true end,
    playerInsideOutpost = function(p, d) return p.x <= 10 and p.y <= 10 end,
    reject = function(p, code, msg) table.insert(__msgs, "R:" .. code) end,
    info = function(p, msg, key, args) table.insert(__msgs, "I:" .. tostring(key) .. ":" .. table.concat(args or {}, ",")) end,
    commit = function(action, p, id, detail) table.insert(__commits, action .. ":" .. tostring(detail)) end,
}
''')
L.execute((ZRZ / "server" / "ZRZ_OutpostDepot.lua").read_text(encoding="utf-8"))
run = L.eval('function(src) return assert(load(src))() end')

# ----------------------------------------------------------------- Parte A
check(run('return __rt.depot.fuel == 0 and __rt.depot.parts == 0'), "runtime padrao ja tem o deposito zerado")
run('''ana = mkPlayer(5, 5) __member[ana] = true
can1 = mkCan(25) can2 = mkCan(30) water = mkCan(10, "Water")
bag = mkContainer() table.insert(bag.items, can2)
table.insert(ana.inv.items, can1) table.insert(ana.inv.items, water) table.insert(ana.inv.items, mkBag(bag))
for i = 1, 14 do table.insert(ana.inv.items, mkScrap()) end''')
check(run('return ZonesRefugioZ.Outposts.Depot.carried(ana, "fuel")') == 55, "conta 55 L (agua fora, mochila dentro)")
run('ZonesRefugioZ.Outposts.Depot.deposit(ana, { outpostId = "op1", kind = "fuel" })')
check(abs(run('return __rt.depot.fuel') - 40) < 1e-6, "gasolina para no teto de 40 L")
check(run('return can1.fc.amount') == 0 and abs(run('return can2.fc.amount') - 15) < 1e-6, "galao da mochila fica com o resto (15 L)")
check(run('return water.fc.amount') == 10, "agua nao entra")
check(run('return __msgs[#__msgs]') == "I:UI_ZRZ_Depot_GotFuel:40.0,40.0,40.0", "aviso de guardado com os litros")
check(run('return __commits[#__commits]') == "depot_deposit_fuel:40.0", "commit da gasolina")
run('ZonesRefugioZ.Outposts.Depot.deposit(ana, { outpostId = "op1", kind = "fuel" })')
check(run('return __msgs[#__msgs]') == "R:depot_full_fuel", "deposito cheio de gasolina recusa")

run('ZonesRefugioZ.Outposts.Depot.deposit(ana, { outpostId = "op1", kind = "parts" })')
check(run('return __rt.depot.parts') == 10, "sucata para no teto de 10")
check(run('return ZonesRefugioZ.Outposts.Depot.carried(ana, "parts")') == 4, "sobram 4 sucatas com o jogador")
run('ZonesRefugioZ.Outposts.Depot.deposit(ana, { outpostId = "op1", kind = "parts" })')
check(run('return __msgs[#__msgs]') == "R:depot_full_parts", "deposito cheio de sucata recusa")

run('__rt.depot.parts = 0 bob = mkPlayer(5, 5)')
run('ZonesRefugioZ.Outposts.Depot.deposit(bob, { outpostId = "op1", kind = "parts" })')
check(run('return __msgs[#__msgs]') == "R:not_outpost_owner", "quem nao e da faccao nao guarda")
run('__member[bob] = true ZonesRefugioZ.Outposts.Depot.deposit(bob, { outpostId = "op1", kind = "parts" })')
check(run('return __msgs[#__msgs]') == "R:depot_no_parts", "sem sucata: recusa")
run('far = mkPlayer(50, 50) __member[far] = true table.insert(far.inv.items, mkScrap())')
run('ZonesRefugioZ.Outposts.Depot.deposit(far, { outpostId = "op1", kind = "parts" })')
check(run('return __msgs[#__msgs]') == "R:player_not_in_outpost", "fora da area: recusa")
run('__rt.status = "free" ZonesRefugioZ.Outposts.Depot.deposit(ana, { outpostId = "op1", kind = "parts" }) __rt.status = "owned"')
check(run('return __msgs[#__msgs]') == "R:not_outpost_owner", "outpost sem dono: recusa")
n = run('return #__msgs')
run('ZonesRefugioZ.Outposts.Depot.deposit(ana, { outpostId = "op1", kind = "ouro" })')
check(run('return #__msgs') == n, "tipo invalido e ignorado")

run('__rt.depot.fuel = 12 __rt.depot.parts = 1')
check(run('return ZonesRefugioZ.Outposts.Depot.drawFuel(__rt, 20)') == 12 and run('return __rt.depot.fuel') == 0, "drawFuel tira so o que tem")
check(run('return ZonesRefugioZ.Outposts.Depot.usePart(__rt)') is True and run('return ZonesRefugioZ.Outposts.Depot.usePart(__rt)') is False, "usePart ate acabar")

# ----------------------------------------------------------------- Parte B
src = (ZRZ / "server" / "ZRZ_OutpostNPCServer.lua").read_text(encoding="utf-8")
m = re.search(r"local function tendGenerator\(.*?\nend\n", src, re.S)
check(m is not None, "tendGenerator encontrado")
L.execute(r'''
ZRZ = ZonesRefugioZ
N = { GENERATOR_FLUID = "Petrol", GENERATOR_PART = "Base.ElectronicsScrap" }
__said, __told = {}, {}
function warnShort(API, rt, rec, field, hours, line) table.insert(__said, line) end
function tellOwners(rt, text) table.insert(__told, text) end
function auditGenerator() end
''')
tend = L.eval('function(src) local f = assert(load(src .. "\\nreturn tendGenerator")) return f() end')(m.group(0))
L.globals().tendGen = tend
run(r'''
gen = { fuel = 5, max = 100, cond = 40 }
function gen:getFuel() return self.fuel end
function gen:getMaxFuel() return self.max end
function gen:setFuel(v) self.fuel = v end
function gen:getCondition() return self.cond end
function gen:setCondition(v) self.cond = v end
function gen:sync() end
S2 = { findLinkedGenerator = function() return gen, true end,
       commit = function(a, p, id, d) table.insert(__commits, a .. ":" .. tostring(d)) end }
carriedFuel, carriedParts = 50, 2
API = { drawFluid = function(id, fluid, want) local t = math.min(want, carriedFuel) carriedFuel = carriedFuel - t return t end,
        useCarried = function() if carriedParts > 0 then carriedParts = carriedParts - 1 return true end return false end,
        say = function() end }
rec = { id = 1, name = "Zé", meta = {} }
opts = ZonesRefugioZ.getOutpostNPCOptions()
__rt.depot.fuel = 40 __rt.depot.parts = 5 __commits = {}
tendGen(S2, API, "op1", __rt, rec, opts, 100)
''')
check(abs(run('return gen.fuel') - 95) < 1e-6, "gerador: 5 + 40 do deposito + 50 carregados = 95 L")
check(run('return __rt.depot.fuel') == 0, "deposito de gasolina usado primeiro")
check(abs(run('return carriedFuel')) < 1e-6, "completa com o que carrega")
check(run('return gen.cond') == 82, "conserto: 40 + 7 sucatas x 6 = 82")
check(run('return __rt.depot.parts') == 0 and run('return carriedParts') == 0, "5 sucatas do deposito e 2 carregadas")
check(run('return __commits[1]') == "depot_npc_fuel:40.00" and run('return __commits[2]') == "depot_npc_parts:5", "commit do que saiu do deposito")
run('__commits = {} gen.fuel = 90 gen.cond = 90 tendGen(S2, API, "op1", __rt, rec, opts, 101)')
check(run('return #__commits') == 0, "sem precisar, nao mexe nem grava")

# ----------------------------------------------------------------- Parte C
for f in ("client/ZRZ_OutpostManager.lua", "server/ZRZ_OutpostNPCServer.lua", "server/ZRZ_OutpostServer.lua",
          "shared/ZRZ_OutpostNPCShared.lua", "server/ZRZ_OutpostDepot.lua"):
    code = (ZRZ / f).read_text(encoding="utf-8")
    ok = L.eval('function(src) return load(src) ~= nil end')(code)
    check(ok, "compila: " + f)

used = set()
for f in ("client/ZRZ_OutpostManager.lua", "server/ZRZ_OutpostDepot.lua"):
    used |= set(re.findall(r'"(UI_ZRZ_(?:OPM_(?:TabDepot|Depot\w*|Deposit\w*|TipDeposit\w*|WhyDepot\w*|WhyNo(?:Fuel|Parts))|Depot_\w+))"',
                           (ZRZ / f).read_text(encoding="utf-8")))
used |= {"UI_ZRZ_Server_depot_full_fuel", "UI_ZRZ_Server_depot_full_parts", "UI_ZRZ_Server_depot_no_fuel", "UI_ZRZ_Server_depot_no_parts"}
for lang in ("EN", "PT", "PTBR"):
    ui = json.loads((ZRZ / "shared" / "Translate" / lang / "UI.json").read_text(encoding="utf-8"))
    sb = json.loads((ZRZ / "shared" / "Translate" / lang / "Sandbox.json").read_text(encoding="utf-8"))
    for key in sorted(used):
        check(key in ui, f"{lang}: falta {key}")
    for key in ("DepotMaxFuelLitres", "DepotMaxScrap"):
        check(f"Sandbox_ZRZ_Outposts_{key}" in sb, f"{lang}: falta sandbox {key}")
opts_txt = (ZRZ.parent / "sandbox-options.txt").read_text(encoding="utf-8")
check("ZonesRefugioZOutposts.DepotMaxFuelLitres" in opts_txt and "ZonesRefugioZOutposts.DepotMaxScrap" in opts_txt, "opcoes no sandbox-options")

print("OK" if not failures else f"{len(failures)} falha(s)")
sys.exit(1 if failures else 0)
