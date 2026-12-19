#!/usr/bin/env python3
"""Teste offline da protecao do outpost por faccao dona (ZonesRefugioZ).

Carrega ZRZ_Shared + ZRZ_OutpostShared + client/ZRZ_OutpostProtection.lua REAIS num Lua isolado,
com stubs das acoes vanilla (moveis, transferencia, pegar do chao, marreta), e confere:
  dono e staff mexem; estranho e bloqueado em moveis, conteineres, chao e marreta;
  livres: proprio inventario, largar no chao, veiculo, corpo, fora da area, outpost sem dono,
  sandbox desligado; outpost conhecido so pelo painel (snapshot.definitions) tambem protege;
  chao so com ProtectFloorItems; estranho nao constroi (BlockOutsiderBuilding); a faccao dona
  passa pelas regras de zona de construir/destruir/moveis no proprio posto (OwnerCanBuild).

Requisitos: pip install lupa. Uso: python test_zrz_outpost_protection_offline.py
"""
import pathlib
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
function isClient() return true end
function isServer() return false end
function getTimestampMs() return 0 end
function require() end
__events = {}
Events = setmetatable({}, { __index = function(t, k)
    local e = { Add = function(f) __events[k] = __events[k] or {} table.insert(__events[k], f) end }
    rawset(t, k, e) return e end })
SandboxVars = { ZonesRefugioZ = {}, ZonesRefugioZOutposts = { Enabled = true, OwnerOnlyInteraction = true } }
function getText(key, a) if key == "UI_ZRZ_OutpostProtected" then return "PROT " .. tostring(a) end return key end
function instanceof(o, cls) return type(o) == "table" and o.__class == cls end

function mkSquare(x, y, z) return { getX = function() return x end, getY = function() return y end, getZ = function() return z or 0 end } end
function mkPlayer(name, level)
    local p = { name = name, level = level or "", halo = nil }
    p.inv = { getType = function() return "none" end }
    function p:getUsername() return self.name end
    function p:getInventory() return self.inv end
    function p:isAccessLevel(l) return self.level == l end
    function p:getAccessLevel() return self.level end
    function p:setHaloNote(t) self.halo = t end
    return p
end
function mkContainer(square, kind, parent)
    local c = { kind = kind or "crate" }
    function c:getType() return self.kind end
    function c:getSourceGrid() return parent == nil and square or nil end
    function c:getParent() return parent end
    function c:isInCharacterInventory() return false end
    return c
end
function mkWorldItem(square)
    local wi = { getSquare = function() return square end }
    return { getWorldItem = function() return wi end, getSquare = function() return square end }
end

local function action(name)
    local cls = {}
    cls.__index = cls
    function cls.isValid(self) return true end
    _G[name] = cls
    return cls
end
action("ISMoveablesAction"); action("ISInventoryTransferAction"); action("ISGrabItemAction"); action("ISDestroyStuffAction")
action("ISBuildingObject"); action("ISBuildIsoEntity")
function ISBuildingObject.tryBuild(self, x, y, z) return true end
__players = {}
function getSpecificPlayer(i) return __players[i] end
function getCell() return { getGridSquare = function(_, x, y, z) return mkSquare(x, y, z) end } end
function newAct(cls, t) return setmetatable(t, cls) end
''')
for f in ("shared/ZRZ_Shared.lua", "shared/ZRZ_Constants.lua", "shared/ZRZ_Geometry.lua",
          "shared/ZRZ_OutpostConstants.lua", "shared/ZRZ_OutpostShared.lua"):
    p = ZRZ / f
    if p.exists():
        L.execute(p.read_text(encoding="utf-8"))
L.execute(r'''
ZonesRefugioZ.Outposts = ZonesRefugioZ.Outposts or {}
__snap = {
    enabled = true, playerFactionId = "F1",
    localOutpostId = "op1",
    localDefinition = { id = "op1", enabled = true, areas = { { x1 = 100, y1 = 100, x2 = 120, y2 = 120, minZ = 0, maxZ = 1 } } },
    localRuntime = { id = "op1", status = "owned", ownerFactionId = "F1", ownerFactionNameCached = "Lobos" },
    definitions = {
        op2 = { id = "op2", enabled = true, areas = { { x1 = 200, y1 = 200, x2 = 210, y2 = 210, minZ = 0, maxZ = 0 } } },
        op3 = { id = "op3", enabled = true, areas = { { x1 = 300, y1 = 300, x2 = 310, y2 = 310, minZ = 0, maxZ = 0 } } },
    },
    outposts = {
        op2 = { id = "op2", status = "owned", ownerFactionId = "F9", ownerFactionNameCached = "Corvos" },
        op3 = { id = "op3", status = "free" },
    },
}
ZonesRefugioZ.Outposts.Client = { getSnapshot = function() return __snap end }
''')
L.execute((ZRZ / "client" / "ZRZ_OutpostProtection.lua").read_text(encoding="utf-8"))
L.execute('for _, f in ipairs(__events.OnGameStart or {}) do f() end')

run = L.eval(r'''function(src)
    local f = assert(load(src))
    return f()
end''')

# Moveis
run('''member = mkPlayer("ana") stranger = mkPlayer("bob") admin = mkPlayer("adm", "admin")
inside = mkSquare(110, 110, 0) outside = mkSquare(150, 150, 0) other = mkSquare(205, 205, 0) free = mkSquare(305, 305, 0)''')


def as_stranger(code):
    return run('__snap.playerFactionId = "F7" local r = (function() %s end)() __snap.playerFactionId = "F1" return r' % code)


mov = 'return ISMoveablesAction.isValid(newAct(ISMoveablesAction, { character = %s, square = %s, mode = "pickup" }))'
check(run(mov % ("member", "inside")) is True, "membro deve pegar movel no proprio outpost")
check(as_stranger(mov % ("stranger", "inside")) is False, "estranho nao deve pegar movel")
check(run('return stranger.halo') == "PROT Lobos", "aviso com o nome da faccao")
check(as_stranger(mov % ("admin", "inside")) is True, "staff deve mexer")
check(as_stranger(mov % ("stranger", "outside")) is True, "fora da area e livre")
check(run(mov % ("member", "other")) is False, "outpost de outra faccao (so no painel) protege")
check(run(mov % ("member", "free")) is True, "outpost sem dono e livre")

tr = ('return ISInventoryTransferAction.isValid(newAct(ISInventoryTransferAction, '
      '{ character = %s, item = %s, srcContainer = %s, destContainer = %s }))')
check(as_stranger(tr % ("stranger", "{}", "mkContainer(inside)", "stranger:getInventory()")) is False,
      "estranho nao tira do conteiner")
check(as_stranger(tr % ("stranger", "{}", "stranger:getInventory()", "mkContainer(inside)")) is False,
      "estranho nao guarda no conteiner")
check(run(tr % ("member", "{}", "mkContainer(inside)", "member:getInventory()")) is True, "membro tira do conteiner")
run('SandboxVars.ZonesRefugioZOutposts.ProtectFloorItems = true')
check(as_stranger(tr % ("stranger", "mkWorldItem(inside)", 'mkContainer(nil, "floor")', "stranger:getInventory()")) is False,
      "estranho nao pega do chao por transferencia")
check(as_stranger(tr % ("stranger", "{}", "stranger:getInventory()", 'mkContainer(nil, "floor")')) is True,
      "largar no chao e livre")
check(as_stranger(tr % ("stranger", "{}", 'mkContainer(inside, "TruckBed", { __class = "BaseVehicle", getSquare = function() return inside end })',
                        "stranger:getInventory()")) is True, "porta-malas de veiculo e livre")
check(as_stranger(tr % ("stranger", "{}", 'mkContainer(inside, "none", { __class = "IsoDeadBody", getSquare = function() return inside end })',
                        "stranger:getInventory()")) is True, "corpo e livre")

grab = 'return ISGrabItemAction.isValid(newAct(ISGrabItemAction, { character = %s, item = mkWorldItem(%s) }))'
check(as_stranger(grab % ("stranger", "inside")) is False, "estranho nao pega item do chao")
check(run(grab % ("member", "inside")) is True, "membro pega item do chao")

check(as_stranger(grab % ("stranger", "inside")) is False, "chao protegido com a opcao ligada")
run('SandboxVars.ZonesRefugioZOutposts.ProtectFloorItems = nil')
check(as_stranger(grab % ("stranger", "inside")) is True, "chao livre com a opcao desligada (padrao)")

des = 'return ISDestroyStuffAction.isValid(newAct(ISDestroyStuffAction, { character = %s, item = { getSquare = function() return %s end } }))'
check(as_stranger(des % ("stranger", "inside")) is False, "estranho nao usa marreta")
check(run(des % ("member", "inside")) is True, "membro usa marreta")

# Construir: quem e de fora nao constroi; dono e staff constroem
bld = 'return ISBuildingObject.isValid(newAct(ISBuildingObject, { player = 0 }), %s)'
iso = 'return ISBuildIsoEntity.isValid(newAct(ISBuildIsoEntity, { player = 0 }), %s)'
tb = 'return ISBuildingObject.tryBuild(newAct(ISBuildingObject, { player = 0 }), 110, 110, 0)'
run('__players[0] = member')
check(run(bld % "inside") is True and run(iso % "inside") is True and run(tb) is True, "dono constroi no proprio posto")
run('__players[0] = stranger')
check(as_stranger(bld % "inside") is False, "estranho nao constroi (ISBuildingObject)")
check(as_stranger(iso % "inside") is False, "estranho nao constroi (ISBuildIsoEntity)")
check(as_stranger(tb) is False, "estranho nao constroi (tryBuild)")
check(as_stranger(bld % "outside") is True and as_stranger(bld % "free") is True, "fora do posto ou posto livre: constroi")
run('__players[0] = admin')
check(as_stranger(iso % "inside") is True, "staff constroi")
run('__players[0] = stranger; SandboxVars.ZonesRefugioZOutposts.BlockOutsiderBuilding = false')
check(as_stranger(iso % "inside") is True, "opcao desligada: estranho constroi")
run('SandboxVars.ZonesRefugioZOutposts.BlockOutsiderBuilding = nil')

# Excecao nas regras de zona: dono libera construir/destruir/moveis no proprio posto
exc = 'return ZonesRefugioZ.Outposts.Protection.ownerException(%s, %d, %d, 0, "%s")'
check(run('local n = 0 for _, f in ipairs(ZonesRefugioZ.Protection.exceptions) do if f == ZonesRefugioZ.Outposts.Protection.ownerException then n = n + 1 end end return n') == 1,
      "posto cadastrado uma vez nas excecoes de zona")
for key in ("noBuilding", "noDestruction", "noPickup", "noPlacing", "noScrap"):
    check(run(exc % ("member", 110, 110, key)) is True, "dono passa pela regra " + key)
check(run(exc % ("member", 110, 110, "noSafehouse")) is False, "outras regras continuam valendo para o dono")
check(as_stranger(exc % ("stranger", 110, 110, "noBuilding")) is False, "estranho nao ganha excecao")
check(as_stranger(exc % ("admin", 110, 110, "noBuilding")) is True, "staff ganha excecao")
check(run(exc % ("member", 150, 150, "noBuilding")) is False, "fora do posto nao ha excecao")
check(run(exc % ("member", 305, 305, "noBuilding")) is False, "posto sem dono nao da excecao")
check(run(exc % ("member", 205, 205, "noBuilding")) is False, "posto de outra faccao nao da excecao")
run('SandboxVars.ZonesRefugioZOutposts.OwnerCanBuild = false')
check(run(exc % ("member", 110, 110, "noBuilding")) is False, "opcao desligada: sem excecao")
run('SandboxVars.ZonesRefugioZOutposts.OwnerCanBuild = nil')

run('SandboxVars.ZonesRefugioZOutposts.OwnerOnlyInteraction = false')
check(as_stranger(mov % ("stranger", "inside")) is True, "sandbox desligado libera")
run('SandboxVars.ZonesRefugioZOutposts.OwnerOnlyInteraction = true')
run('__snap.playerFactionId = nil')
check(run(mov % ("stranger", "inside")) is False, "sem faccao e bloqueado")

print("OK" if not failures else f"{len(failures)} falha(s)")
sys.exit(1 if failures else 0)
