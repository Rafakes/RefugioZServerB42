#!/usr/bin/env python3
"""Teste offline dos LOCAIS de missao do TheSurvivalTriade (objectives.site).

Carrega o Lua REAL do servidor do TsT (shared: fac/itens/missoes/overrides; server: MissionManager,
SiteManager, NpcBridge, AdminManager, Server) sobre um mundo simulado minimo: quadrados, zumbis, itens,
jogadores e um NPCZ.Events de mentira. Nada de UI aqui (isso e o test_tst_offline.py).

  1. definicao: getMissionSite so existe com zona + mortes, e normaliza os valores;
  2. painel admin (buildMissionDef): o local so e guardado com zona; tier de bandido so em cacada de NPC;
  3. zumbis: nada longe do local; ao chegar perto o servidor completa a zona ate as mortes que faltam,
     dentro do circulo, longe dos jogadores, em lotes; repoe os que sairam; respeita o orcamento;
  4. chao nao carregado / jogador em cima de uma zona pequena: nada nasce e nada quebra;
  5. bolsa: cai onde a ultima morte aconteceu, com itens dentro do peso da bolsa, uma vez so por missao
     aceita (abandonar e aceitar de novo nao da outra); entregar a missao libera a proxima;
  6. cacada de NPC: um bando do NPCZ por vez no local, espera entre um e outro, limite por missao aceita;
     morte de bandido conta e solta a bolsa; sem NPCZ nada acontece;
  7. dois jogadores no mesmo local somam as mortes que faltam; zona sem local segue como antes.

Requisitos: pip install lupa. Uso: python test_tst_sites_offline.py
"""
import pathlib
import sys

from lupa import LuaRuntime

REPO = pathlib.Path(__file__).resolve().parents[4]
LUA_DIR = REPO / "Contents" / "mods" / "TheSurvivalTriade" / "42" / "media" / "lua"

lua = LuaRuntime(unpack_returned_tuples=True)
failures = []


def check(cond, label):
    print(("  ok   " if cond else "  FALHA ") + label)
    if not cond:
        failures.append(label)


lua.execute(r'''
unpack = unpack or table.unpack
function isClient() return false end
function isServer() return true end

Events = setmetatable({}, { __index = function(t, k)
    local e = { handlers = {} }
    e.Add = function(f) table.insert(e.handlers, f) end
    e.Remove = function() end
    rawset(t, k, e)
    return e
end })

__now = 1000000
function getTimestampMs() return __now end

local seed = 20261116
function ZombRand(a, b)
    seed = (seed * 1103515245 + 12345) % 2147483648
    local lo, hi = 0, a
    if b then lo, hi = a, b end
    if hi <= lo then return lo end
    return lo + (math.floor(seed / 65536) % (hi - lo))
end
function ZombRandFloat(a, b) return a + (b - a) * (ZombRand(1000) / 1000) end

__sent = {}
function sendServerCommand(player, module, command, args)
    table.insert(__sent, { player = player, module = module, command = command, args = args })
end

local modData = {}
ModData = { getOrCreate = function(key) modData[key] = modData[key] or {} return modData[key] end }

local function javaList(items)
    return { size = function() return #items end, get = function(_, i) return items[i + 1] end }
end

-- ------------------------------------------------------------ world
World = { zombies = {}, players = {}, squares = {}, loaded = true, blocked = {}, unknownItems = {}, spawnCalls = 0 }

local function squareFor(x, y, z)
    local key = x .. "," .. y .. "," .. z
    local sq = World.squares[key]
    if not sq then
        sq = { x = x, y = y, z = z, items = {} }
        function sq:getX() return self.x end
        function sq:getY() return self.y end
        function sq:getZ() return self.z end
        function sq:isSolid() return false end
        function sq:isSolidTrans() return false end
        function sq:isFree() return World.blocked[self.x .. "," .. self.y] ~= true end
        function sq:AddWorldInventoryItem(item) table.insert(self.items, item) return item end
        World.squares[key] = sq
    end
    return sq
end

local cell = {}
function cell:getGridSquare(x, y, z)
    if World.loaded ~= true then return nil end
    return squareFor(math.floor(x), math.floor(y), math.floor(z or 0))
end
function cell:getZombieList() return javaList(World.zombies) end
function getCell() return cell end

function World.addZombie(x, y, z)
    local zed = { x = x, y = y, z = z or 0, dead = false }
    function zed:getX() return self.x end
    function zed:getY() return self.y end
    function zed:getZ() return self.z end
    function zed:isDead() return self.dead end
    function zed:getAttackedBy() return self.killer end
    table.insert(World.zombies, zed)
    return zed
end

function addZombiesInOutfit(x, y, z, count)
    World.spawnCalls = World.spawnCalls + 1
    local made = {}
    for _ = 1, count do made[#made + 1] = World.addZombie(x + 0.5, y + 0.5, z) end
    return javaList(made)
end

-- Kills a zombie the way the game reports it: marks it dead and fires OnZombieDead.
function World.kill(zed, killer)
    zed.dead = true
    zed.killer = killer
    for _, handler in ipairs(Events.OnZombieDead.handlers) do handler(zed) end
    for i, other in ipairs(World.zombies) do
        if other == zed then table.remove(World.zombies, i) break end
    end
end

function World.aliveIn(zone)
    local list = {}
    for _, zed in ipairs(World.zombies) do
        local dx, dy = zed.x - zone.x, zed.y - zone.y
        if not zed.dead and dx * dx + dy * dy <= zone.radius * zone.radius then list[#list + 1] = zed end
    end
    return list
end

function World.reset()
    World.zombies, World.squares, World.blocked, World.unknownItems = {}, {}, {}, {}
    World.loaded, World.spawnCalls = true, 0
    World.players = {}
    __sent = {}
    modData = {}
end

-- ------------------------------------------------------------ items
local BAG_CAPACITY = { ["Base.Bag_Schoolbag"] = 15, ["Base.Bag_NormalHikingBag"] = 22, ["Base.Bag_BigHikingBag"] = 28 }
function instanceItem(fullType)
    if World.unknownItems[fullType] then return nil end
    local item = { fullType = fullType, weight = 0.5 }
    function item:getFullType() return self.fullType end
    function item:getActualWeight() return self.weight end
    if BAG_CAPACITY[fullType] then
        local inner = { items = {}, capacity = BAG_CAPACITY[fullType] }
        function inner:getCapacity() return self.capacity end
        function inner:AddItem(it) table.insert(self.items, it) return it end
        function item:getInventory() return inner end
    end
    return item
end
function getScriptManager() return { FindItem = function() return nil end } end

-- ------------------------------------------------------------ players
function getOnlinePlayers() return javaList(World.players) end
function instanceof(obj, class) return class == "IsoPlayer" and type(obj) == "table" and obj.isPlayer == true end

function World.addPlayer(name, x, y)
    local p = { isPlayer = true, name = name, x = x, y = y, z = 0, saves = 0 }
    function p:getUsername() return self.name end
    function p:getX() return self.x end
    function p:getY() return self.y end
    function p:getZ() return self.z end
    function p:getAccessLevel() return "" end
    function p:getCurrentSquare() return cell:getGridSquare(self.x, self.y, self.z) end
    local inv = { added = {} }
    function inv:AddItem(t) table.insert(self.added, t) return { type = t } end
    function p:getInventory() return inv end
    table.insert(World.players, p)
    return p
end
''')

for name in ("TsT_Factions", "TsT_Items", "TsT_Missions", "TsT_AdminOverrides"):
    lua.execute((LUA_DIR / "shared" / f"{name}.lua").read_text(encoding="utf-8"))

lua.execute(r'''
-- The progression store, reduced to what the mission code asks of it.
TsT.ProgressionManager = {
    ensurePlayerData = function(player)
        if not player.data then
            player.data = TsT.createDefaultData()
            player.data.stage = "advanced"
        end
        return player.data
    end,
    savePlayerData = function(player) player.saves = (player.saves or 0) + 1 end,
    jaConcluiu = function(player, missionId) return TsT.isMissionCompleted(player.data, missionId) end,
    addRecentHistoryEntry = function() end,
}
TsT.EventManager = { contribuirKills = function() end, syncEventToOnlinePlayers = function() end }
''')

for name in ("TsT_MissionManager", "TsT_SiteManager", "TsT_NpcBridge", "TsT_AdminManager", "TsT_Server"):
    lua.execute((LUA_DIR / "server" / f"{name}.lua").read_text(encoding="utf-8"))

L = lua.eval
G = lua.globals()
Site = G.TsT.SiteManager


def run(code):
    return lua.execute(code)


def tick(times=1, step=5000):
    """Passes of the site clock, CHECK_MS apart."""
    for _ in range(times):
        G.__now = G.__now + step
        Site.update(G.__now)


def sent(command):
    return [m for m in list(G.__sent.values()) if m.command == command]


run(r'''
function addTestMission(def)
    def.pathId = def.pathId or "cacador"
    def.tier = 1
    def.type = "KILL"
    def.title = def.id
    def.description = ""
    def.rewards = { money = 5, fame = 5, items = {} }
    table.insert(TsT.Missions, def)
    return def
end
ZONE = { x = 5000, y = 5000, radius = 30, name = "Posto" }
addTestMission({ id = "site_clear", objectives = { kills = 30, zone = ZONE, site = { spawn = true, lootBag = 2 } } })
addTestMission({ id = "site_plain", objectives = { kills = 5, zone = ZONE } })
addTestMission({ id = "site_small", objectives = { kills = 10, zone = { x = 9000, y = 9000, radius = 8 }, site = { spawn = true } } })
addTestMission({ id = "site_hunt", objectives = { kills = 3, killTarget = "npc", zone = ZONE, site = { spawn = true, npcTier = 2, lootBag = 1 } } })
''')

# ------------------------------------------------------------------ 1
print("1. definicao do local")
check(L('TsT.getMissionSite({ objectives = { kills = 5, site = { spawn = true } } })') is None, "sem zona nao ha local")
check(L('TsT.getMissionSite({ objectives = { zone = ZONE, site = { spawn = true } } })') is None, "sem mortes nao ha local")
check(L('TsT.getMissionSite({ objectives = { kills = 5, zone = ZONE, site = { spawn = false, lootBag = 0 } } })') is None,
      "tudo desligado nao e local")
s = L('TsT.getMissionSite({ objectives = { kills = 5, zone = ZONE, site = { spawn = true, lootBag = 9, npcTier = 7 } } })')
check(s.spawn is True and s.lootBag == 3 and s.npcTier == 0, "bolsa limitada a 3 e tier invalido vira aleatorio (0)")
check(L('TsT.getMissionLootBagType(TsT.getMissionById("site_clear"))') == "Base.Bag_NormalHikingBag", "bolsa do tier 2 e a mochila media")
check(L('TsT.getMissionLootBagType(TsT.getMissionById("site_plain"))') is None, "zona sem local nao tem bolsa")
check(L('TsT.missionSpawnsTargets(TsT.getMissionById("site_clear"))') is True
      and L('TsT.missionSpawnsTargets(TsT.getMissionById("site_plain"))') is False, "missionSpawnsTargets")

# ------------------------------------------------------------------ 2
print("2. painel admin")
run(r'''
BASE = { pathId = "cacador", title = "Teste", type = "KILL", kills = 20, tier = 1 }
function buildWith(extra)
    local payload = {}
    for k, v in pairs(BASE) do payload[k] = v end
    for k, v in pairs(extra or {}) do payload[k] = v end
    return (TsT.AdminManager.buildMissionDef(payload))
end
''')
d = L('buildWith({ zone = { x = 100, y = 200, radius = 40, name = "A" }, site = { spawn = true, lootBag = 2, npcTier = 3 } })')
check(d is not None and d.objectives.site is not None and d.objectives.site.spawn is True and d.objectives.site.lootBag == 2,
      "local guardado junto da zona")
check(d.objectives.site.npcTier is None, "tier de bandido descartado quando o alvo sao zumbis")
d = L('buildWith({ killTarget = "npc", zone = { x = 100, y = 200, radius = 40 }, site = { spawn = true, npcTier = 3 } })')
check(d.objectives.site.npcTier == 3, "tier de bandido guardado em cacada de NPC")
d = L('buildWith({ site = { spawn = true, lootBag = 2 } })')
check(d is not None and d.objectives.site is None, "sem zona o local e descartado")
d = L('buildWith({ zone = { x = 100, y = 200, radius = 40 }, site = { spawn = false, lootBag = 0 } })')
check(d.objectives.site is None, "local todo desligado nao e guardado")
d = L('buildWith({ zone = { x = 100, y = 200, radius = 40 }, site = { spawn = false, lootBag = 99 } })')
check(d.objectives.site.lootBag == 3 and d.objectives.site.spawn is False, "so a bolsa (sem criar alvos), limitada a 3")

# ------------------------------------------------------------------ 3
print("3. zumbis no local")
run('World.reset(); P = World.addPlayer("rafa", 5000, 5300)')
ok, msg = L('TsT.MissionManager.aceitarMissao(P, "site_clear")')
check(ok is True, f"missao de local aceita ({msg})")
tick(3)
check(len(G.World.zombies) == 0, "jogador longe (270 tiles): nada nasce")

run('P.x, P.y = 5000, 5070')   # 40 tiles da borda
tick(1)
zs = list(G.World.zombies.values())
check(len(zs) == 20, f"ao chegar perto nasce um lote de 20 (nasceram {len(zs)})")
check(all((z.x - 5000) ** 2 + (z.y - 5000) ** 2 <= 30 ** 2 for z in zs), "todos dentro do circulo da zona, pela posicao exata")
check(all((z.x - 5000) ** 2 + (z.y - 5070) ** 2 >= 12 ** 2 for z in zs), "nenhum a menos de 12 tiles do jogador")
tick(1)
check(len(G.World.zombies) == 30, f"segundo lote completa as 30 mortes pedidas ({len(G.World.zombies)})")
tick(5)
check(len(G.World.zombies) == 30, "zona cheia: nada mais nasce")
check(L('P.data.activeMissionData.siteSpawned') == 30, "orcamento da missao registra os 30 criados")

run('for i = 1, 10 do World.kill(World.aliveIn(ZONE)[1], P) end')
check(L('P.data.activeMissionData.killsRealizados') == 10, "10 mortes na zona contadas")
tick(2)
check(len(G.World.zombies) == 20, "faltam 20 e ha 20 vivos: nada nasce")

run('for i = 1, 5 do table.remove(World.zombies, 1) end')   # sairam / sumiram
tick(1)
check(len(G.World.zombies) == 20, "os 5 que sumiram sao repostos")

# orcamento: 30 mortes x 3 = 90 criados no maximo, por mais que sumam
for _ in range(40):
    run('for i = 1, 10 do table.remove(World.zombies, 1) end')
    tick(1)
check(L('P.data.activeMissionData.siteSpawned') == 90, f"orcamento para em 90 ({L('P.data.activeMissionData.siteSpawned')})")
before = G.World.spawnCalls
run('World.zombies = {}')
tick(3)
check(G.World.spawnCalls == before, "orcamento esgotado: nada mais nasce")

# ------------------------------------------------------------------ 4
print("4. chao nao carregado e zona pequena")
run('World.reset(); P = World.addPlayer("rafa", 5000, 5060); TsT.MissionManager.aceitarMissao(P, "site_clear"); World.loaded = false')
tick(3)
check(len(G.World.zombies) == 0 and Site.lastError is None, "chao nao carregado: nada nasce, sem erro")
run('World.loaded = true')
tick(1)
check(len(G.World.zombies) == 20, "chao carregado: nasce no passo seguinte")

run('World.reset(); P = World.addPlayer("rafa", 9000, 9000); TsT.MissionManager.aceitarMissao(P, "site_small")')
tick(3)
check(len(G.World.zombies) == 0, "jogador no centro de uma zona de raio 8: nada nasce em cima dele")
run('P.x = 9030')
tick(1)
check(len(G.World.zombies) == 10, "ao se afastar 30 tiles, a zona pequena enche")

run('World.reset(); P = World.addPlayer("rafa", 5000, 5060); TsT.MissionManager.aceitarMissao(P, "site_clear")')
run('for x = 4960, 5040 do for y = 4960, 5040 do World.blocked[x .. "," .. y] = true end end')
tick(2)
check(len(G.World.zombies) == 0, "zona sem nenhum tile livre: nada nasce")

# ------------------------------------------------------------------ 5
print("5. bolsa de loot")
run('World.reset(); P = World.addPlayer("rafa", 5000, 5060); TsT.MissionManager.aceitarMissao(P, "site_clear")')
tick(2)
run('for i = 1, 29 do World.kill(World.aliveIn(ZONE)[1], P) end')
check(len(sent("SiteCleared")) == 0, "29/30: nenhuma bolsa ainda")
run('LAST = World.aliveIn(ZONE)[1]; LASTX, LASTY = math.floor(LAST.x), math.floor(LAST.y); __sent = {}; World.kill(LAST, P)')
cleared = sent("SiteCleared")
check(len(cleared) == 1 and cleared[0].args.bagTier == 2, "ultima morte: aviso de local limpo, bolsa tier 2")
progress = sent("MissionKillProgress")
check(len(progress) == 1 and progress[0].args.activeKills == 30, "a ultima morte e enviada na hora (30/30)")
run('SQ = getCell():getGridSquare(LASTX, LASTY, 0); BAGS = {} for _, it in ipairs(SQ.items) do if it.getInventory then BAGS[#BAGS + 1] = it end end')
check(L('#BAGS') == 1 and L('BAGS[1].fullType') == "Base.Bag_NormalHikingBag", "a bolsa esta no tile onde o ultimo zumbi morreu")
inside = L('#BAGS[1]:getInventory().items')
check(inside >= 8, f"bolsa com loot dentro ({inside} itens)")
check(inside * 0.5 <= 22, "o que foi guardado cabe na capacidade da bolsa")
check(cleared[0].args.x == L('LASTX') and cleared[0].args.y == L('LASTY'), "o aviso leva a posicao da bolsa")

# abandonar e aceitar de novo nao da outra bolsa
run('TsT.MissionManager.abandonarMissao(P, "site_clear"); TsT.MissionManager.aceitarMissao(P, "site_clear"); __sent = {}')
tick(2)
run('for i = 1, 30 do World.kill(World.aliveIn(ZONE)[1], P) end')
check(L('P.data.activeMissionData.killsRealizados') == 30 and len(sent("SiteCleared")) == 0,
      "abandonar e refazer: mortes contam, segunda bolsa nao cai")
ok, msg = L('TsT.MissionManager.completarMissao(P, "site_clear")')
check(ok is True, f"missao entregue ({msg})")
check(L('P.data.siteBags["site_clear"]') is None, "entregar a missao limpa a marca da bolsa")

# item desconhecido nesta versao do jogo: custa uma rolagem, nao um erro
run('World.reset(); P = World.addPlayer("ana", 5000, 5060); TsT.MissionManager.aceitarMissao(P, "site_clear")')
run('for _, pool in pairs(TsT.SiteManager.LOOT_POOLS) do World.unknownItems[pool[1][1]] = true end')
tick(2)
run('for i = 1, 30 do World.kill(World.aliveIn(ZONE)[1], P) end')
check(len(sent("SiteCleared")) == 1, "itens desconhecidos sao pulados e a bolsa cai mesmo assim")

# o tipo da propria bolsa nao existe: nada e marcado, o jogador nao perde a vez
run('World.reset(); P = World.addPlayer("bia", 5000, 5060); TsT.MissionManager.aceitarMissao(P, "site_clear"); World.unknownItems["Base.Bag_NormalHikingBag"] = true')
tick(2)
run('for i = 1, 30 do World.kill(World.aliveIn(ZONE)[1], P) end')
check(len(sent("SiteCleared")) == 0 and L('P.data.siteBags and P.data.siteBags["site_clear"]') is None,
      "bolsa impossivel de criar: sem aviso e sem marcar como entregue")

# zona sem local: como antes
run('World.reset(); P = World.addPlayer("rafa", 5000, 5060); TsT.MissionManager.aceitarMissao(P, "site_plain")')
tick(3)
check(len(G.World.zombies) == 0, "zona sem local: o servidor nao cria nada")
run('for i = 1, 5 do World.kill(World.addZombie(5001, 5001, 0), P) end')
check(L('P.data.activeMissionData.killsRealizados') == 5 and len(sent("SiteCleared")) == 0, "zona sem local: conta as mortes, sem bolsa")

# ------------------------------------------------------------------ 6
print("6. cacada de NPC")
run(r'''
World.reset()
NPCZ = { Events = { running = {}, calls = {}, on = true, fail = nil, nextId = 1 }, API = {} }
function NPCZ.Events.enabled() return NPCZ.Events.on end
function NPCZ.Events.get(id) return NPCZ.Events.running[id] end
function NPCZ.Events.start(x, y, z, tier, by)
    if NPCZ.Events.fail then return nil, NPCZ.Events.fail end
    local ev = { id = "ev" .. NPCZ.Events.nextId, x = x, y = y, tier = tier, by = by }
    NPCZ.Events.nextId = NPCZ.Events.nextId + 1
    NPCZ.Events.running[ev.id] = ev
    table.insert(NPCZ.Events.calls, ev)
    return ev
end
function NPCZ.API.position(record) return record.x, record.y, 0 end
function NPCZ.isBody() return false end
P = World.addPlayer("rafa", 5000, 5300)
TsT.MissionManager.aceitarMissao(P, "site_hunt")
''')
tick(2)
check(L('#NPCZ.Events.calls') == 0, "longe do local: nenhum bando")
run('P.y = 5060; NPCZ.Events.fail = "chao nao carregado"')
tick(2)
check(L('#NPCZ.Events.calls') == 0 and L('P.data.activeMissionData.siteGroups') is None, "NPCZ recusou: nada gasto")
run('NPCZ.Events.fail = nil')
tick(1)
c = L('NPCZ.Events.calls[1]')
check(L('#NPCZ.Events.calls') == 1 and c.x == 5000 and c.y == 5000 and c.tier == 2, "bando iniciado no centro da zona, no tier pedido")
tick(5)
check(L('#NPCZ.Events.calls') == 1 and len(G.World.zombies) == 0, "bando vivo: nao inicia outro, e nao cria zumbis")
run('NPCZ.Events.running = {}')
tick(3)   # 15 s depois
check(L('#NPCZ.Events.calls') == 1, "bando eliminado: espera antes do proximo")
tick(1, step=130000)
check(L('#NPCZ.Events.calls') == 2, "depois da espera, o proximo bando")
for _ in range(6):
    run('NPCZ.Events.running = {}')
    tick(1, step=130000)
check(L('#NPCZ.Events.calls') == 3, f"limite de bandos por missao aceita: 3 mortes -> 3 bandos ({L('#NPCZ.Events.calls')})")

run('__sent = {}; for i = 1, 3 do TsT.NpcBridge.onNpcEvent("died", { x = 5004, y = 5003, meta = { bandit = true } }, { killer = "rafa" }) end')
check(L('P.data.activeMissionData.killsRealizados') == 3, "mortes de bandido contam para a cacada")
check(len(sent("SiteCleared")) == 1 and sent("SiteCleared")[0].args.bagTier == 1, "cacada limpa: bolsa tier 1")
check(L('#getCell():getGridSquare(5004, 5003, 0).items') >= 1, "a bolsa cai onde o ultimo bandido morreu")

run('World.reset(); NPCZ.Events.calls = {}; NPCZ.Events.running = {}; NPCZ.Events.on = false; P = World.addPlayer("rafa", 5000, 5060); TsT.MissionManager.aceitarMissao(P, "site_hunt")')
tick(3)
check(L('#NPCZ.Events.calls') == 0, "eventos do NPCZ desligados: nenhum bando")
run('NPCZ = nil')
tick(3)
check(Site.lastError is None, "sem NPCZ: nada acontece e nada quebra")

# ------------------------------------------------------------------ 7
print("7. dois jogadores no mesmo local")
run('''World.reset()
A = World.addPlayer("ana", 5000, 5060); B = World.addPlayer("bia", 5060, 5000)
TsT.MissionManager.aceitarMissao(A, "site_clear"); TsT.MissionManager.aceitarMissao(B, "site_clear")''')
tick(4)
check(len(G.World.zombies) == 60, f"30 + 30 mortes pedidas: 60 zumbis no local ({len(G.World.zombies)})")
check(L('A.data.activeMissionData.siteSpawned') == 30 and L('B.data.activeMissionData.siteSpawned') == 30,
      "o orcamento e dividido entre os dois (30 cada)")
run('B.x = 6000')   # um deles vai embora
run('for i = 1, 30 do World.kill(World.aliveIn(ZONE)[1], A) end')
tick(3)
check(len(G.World.zombies) == 30, "quem ficou terminou: sobra so o que ja estava la, nada novo nasce")

print()
if failures:
    print(f"{len(failures)} FALHA(S):")
    for f in failures:
        print("  - " + f)
    sys.exit(1)
print("Tudo certo.")
