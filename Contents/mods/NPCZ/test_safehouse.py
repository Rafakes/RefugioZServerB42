"""Teste offline: eventos de NPC longe de safehouse (Lua REAL de Core, EventDefs, Wander e Events).

Requer:  pip install lupa
Uso:     python test_safehouse.py
"""
import pathlib
import sys

from lupa import LuaRuntime

ROOT = pathlib.Path(__file__).resolve().parent / "42" / "media" / "lua"
lua = LuaRuntime(unpack_returned_tuples=True)
failures = []


def check(ok, what):
    print(("ok    " if ok else "FALHA ") + what)
    if not ok:
        failures.append(what)


def load(rel):
    lua.execute((ROOT / rel).read_text(encoding="utf-8"))


lua.execute(r"""
next = nil   -- o Kahlua do PZ nao tem next()
__ms = 1000000
function getTimestampMs() return __ms end
function isClient() return false end
function isServer() return true end
function ZombRand(n) return math.random(0, math.max(0, math.floor(n) - 1)) end
Events = setmetatable({}, { __index = function(t, k) local e = { Add = function() end }; rawset(t, k, e); return e end })
local store = {}
ModData = { getOrCreate = function(k) store[k] = store[k] or {}; return store[k] end }
SandboxVars = { NPCZ = { Enabled = true } }
local square = { isSolid = function() return false end, isSolidTrans = function() return false end,
                 isWater = function() return false end, isFree = function() return true end }
function getCell() return { getGridSquare = function() return __loaded and square or nil end } end
__loaded = true
__houses = {}
function house(x, y, w, h)
  return { getX = function() return x end, getY = function() return y end,
           getW = function() return w end, getH = function() return h end }
end
function setHouses(...) __houses = { ... }; __ms = __ms + 60000 end
SafeHouse = { getSafehouseList = function()
  return { size = function() return #__houses end, get = function(_, i) return __houses[i + 1] end } end }
""")
load("shared/NPCZ_00_Constants.lua")
load("shared/NPCZ_01_Core.lua")
lua.execute(r"""
__records = {}
__hired = {}
NPCZ.clockHours = function() return 100 end
NPCZ.Registry = { get = function(id) return __records[id] end, all = function() return __records end, listen = function() end }
NPCZ.Server = { isStaff = function() return true end, toPlayer = function() end, syncAll = function() end,
  toast = function() end, playersNear = function() return {} end, hostileList = function() return {} end,
  npcPos = function(r) return r.x + 0.5, r.y + 0.5, r.z end }
NPCZ.Bodies = { of = function(id) return __records[id] end, restamp = function() end }
NPCZ.Arms = { makeItem = function() return nil end, profile = function() return {} end, reachOf = function() return 10 end }
NPCZ.Items = { snapshot = function() return nil end }
NPCZ.Inventory = { of = function(r) r.inv = r.inv or {}; return r.inv end, changed = function() end }
NPCZ.API = { addDeathLoot = function() end, addGreeter = function() end, say = function() end,
  setHostile = function() end, setChase = function() end, dismiss = function(id) __records[id] = nil end,
  hire = function(o)
    o.id = "n" .. (#__hired + 1); o.home = { x = o.x, y = o.y, z = o.z }; o.state = "ok"
    __records[o.id] = o; __hired[#__hired + 1] = o; return o end }
function inHouse(x, y)
  for _, h in ipairs(__houses) do
    if x >= h.getX() and x < h.getX() + h.getW() and y >= h.getY() and y < h.getY() + h.getH() then return true end
  end
  return false
end
""")
load("shared/NPCZ_05_Lines.lua")
load("shared/NPCZ_30_EventDefs.lua")
load("server/NPCZ_18_Wander.lua")
load("server/NPCZ_30_Events.lua")
L = lua.eval
run = lua.execute

# comando do admin
run("setHouses(house(100, 100, 20, 20)); ev, why = NPCZ.Events.start(110, 110, 0, 1, 'adm')")
check(L("ev") is None and "safehouse" in L("why") and L("#__hired") == 0, "dentro da safehouse: recusado, ninguem criado")
run("ev, why = NPCZ.Events.start(124, 110, 0, 1, 'adm')")
check(L("ev") is None, "ao lado da safehouse (acampamento a alcancaria): recusado")
run("ev, why = NPCZ.Events.start(128, 110, 0, 1, 'adm')")
check(L("ev") is not None, "logo fora do alcance do acampamento: abre")
check(L("(function() for _, r in ipairs(__hired) do if inHouse(r.x, r.y) then return false end end return true end)()"), "ninguem nasce dentro")

# patrulha: a safehouse esta no raio de passeio, mas nunca e destino
run(r"""
bad, walks = 0, 0
for _ = 1, 2000 do
  local r = __hired[1]
  local x, y = NPCZ.Wander.pickSpot(r, r.home.x, r.home.y, true)
  if x then walks = walks + 1; if inHouse(x, y) then bad = bad + 1 end end
end
other, otherIn = { x = 121, y = 110, z = 0, home = { x = 121, y = 110, z = 0 }, wander = { radius = 9 } }, 0
for _ = 1, 500 do local x, y = NPCZ.Wander.pickSpot(other, 121, 110, true); if x and inHouse(x, y) then otherIn = otherIn + 1 end end
""")
check(L("walks") > 0 and L("bad") == 0, "patrulha do bandido nunca entra na safehouse")
check(L("otherIn") > 0, "NPC que nao e de evento continua passeando como antes")

# bandido que ja esta dentro sai
run(r"""
r = __hired[1]; r.x, r.y = 118, 110; r.home = { x = 118, y = 110, z = 0 }; r.wander = { radius = 9 }
for _ = 1, 40 do __ms = __ms + 600000; NPCZ.Wander.tick(__ms) end
""")
check(not L("inHouse(r.x, r.y)"), "bandido que ja estava dentro caminha para fora")

# local marcado antes da safehouse existir, com o chao descarregado
run(r"""
NPCZ.Events.clearAll("t"); setHouses(); 
sp = NPCZ.Events.addSpot(500, 500, 0, "Casa", "adm")
sp2 = NPCZ.Events.addSpot(900, 900, 0, "Livre", "adm")
setHouses(house(505, 495, 10, 10)); __loaded = false
ev, why = NPCZ.Events.startAtSpot(sp, "adm")
st = NPCZ.Events.adminState()
""")
check(L("ev") is None and "safehouse" in L("why"), "local antigo com safehouse nova: recusado")
check(L("st.status.readySpots") == 1, "painel: so 1 local pronto")
check(L("(function() for _, r in ipairs(st.spots) do if r.name == 'Casa' then return r.safehouse == true end end end)()"), "painel: local marcado como safehouse")
run(r"""
only = true
for _ = 1, 40 do
  NPCZ.Events.clearAll("t"); ModData.getOrCreate("NPCZ_Events").nextAutoH = 0
  NPCZ.Events.schedule(100)
  local n = 0
  for _, e in pairs(ModData.getOrCreate("NPCZ_Events").list) do n = n + 1; if e.spotId ~= sp2.id then only = false end end
  if n ~= 1 then only = false end
end
__loaded = true
sp3, why3 = NPCZ.Events.addSpot(503, 500, 0, "x", "adm")
""")
check(L("only"), "agendador so usa o local sem safehouse")
check(L("sp3") is None and "safehouse" in L("why3"), "marcar local junto de safehouse: recusado")
run("SafeHouse = nil; __ms = __ms + 60000")
check(L("NPCZ.safehouseNear(503, 500, 5)") is False, "sem a API SafeHouse: nao quebra")

if failures:
    print(f"{len(failures)} FALHA(S)")
    sys.exit(1)
print("tudo certo")
