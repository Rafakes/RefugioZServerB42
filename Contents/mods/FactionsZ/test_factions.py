"""Teste offline da logica do servidor do Factions Z (sem o jogo).

Carrega o Lua REAL de 42/media/lua/{shared,server} num motor simulado (Faction, ModData,
jogadores, outposts) e confere: pontuacao relativa ao lider, pesos renormalizados,
deltas de membro (entrar/morrer/sair), cooldown de 24h e a caixa de e-mail.

Requer:  pip install lupa
Uso:     python test_factions.py
"""
import pathlib
import sys

from lupa import LuaRuntime

ROOT = pathlib.Path(__file__).resolve().parent / "42" / "media" / "lua"
FILES = [
    "shared/FactionsZ_Core.lua",
    "server/FactionsZ_10_Roster.lua",
    "server/FactionsZ_15_Notify.lua",
    "server/FactionsZ_20_Tracker.lua",
    "server/FactionsZ_30_Ranking.lua",
    "server/FactionsZ_40_Mail.lua",
    "server/FactionsZ_45_Seek.lua",
    "server/FactionsZ_50_Server.lua",
]

PRELUDE = r"""
-- ---- motor simulado ----
__clock = 1000000          -- segundos reais
__ms = 0
function getTimestamp() return __clock end
function getTimestampMs() __ms = __ms + 100000; return __ms end   -- sempre fora do cache
function isClient() return false end
__events = {}
Events = setmetatable({}, { __index = function(t, k)
    local e = { Add = function(fn) __events[k] = __events[k] or {}; table.insert(__events[k], fn) end }
    rawset(t, k, e); return e end })
function fire(name, ...) for _, fn in ipairs(__events[name] or {}) do fn(...) end end

__store = {}
ModData = { getOrCreate = function(k) __store[k] = __store[k] or {}; return __store[k] end }

-- Java-like list
local function jlist(t) return { size = function() return #t end, get = function(self, i) return t[i + 1] end } end

__worldHours = 100
function getGameTime() return { getWorldAgeHours = function() return __worldHours end } end

-- facoes nativas
__factions = {}
local function mkFaction(name, owner, members)
    local f = { _n = name, _o = owner, _m = members }
    function f:getName() return self._n end
    function f:getOwner() return self._o end
    function f:getTag() return nil end
    function f:getPlayers() return jlist(self._m) end
    return f
end
function addFaction(name, owner, members) table.insert(__factions, mkFaction(name, owner, members)) end
function clearFactions() __factions = {} end
Faction = { getFactions = function() return jlist(__factions) end }

-- jogadores
__players = {}
function mkPlayer(name, kills, hours)
    local p = { name = name, kills = kills, hours = hours, md = {} }
    function p:getUsername() return self.name end
    function p:getZombieKills() return self.kills end
    function p:getHoursSurvived() return self.hours end
    function p:getModData() return self.md end
    return p
end
function getOnlinePlayers() return jlist(__players) end

-- TsT
TsT = { ProgressionManager = { ensurePlayerData = function(p) return p.tst end } }
function tstWith(n)
    local done = {}
    for i = 1, n do done["m" .. i] = true end
    return { survivorProgress = { completedMissions = done }, advancedProgress = {} }
end

-- ZonesRefugioZ
__zrzFactions = {}
__outposts = {}
__npcs = {}
ZonesRefugioZ = { Outposts = {
    Faction = { listAll = function() return __zrzFactions end },
    Server = { getRuntimeStates = function() return __outposts end },
    NPC = {
        keeperOf = function(id) return (__npcs[id] or {}).keeper end,
        mercOf = function(id) return (__npcs[id] or {}).merc end,
        clerkOf = function(id) return (__npcs[id] or {}).clerk end,
    },
} }

-- rede
__sent = {}
function sendServerCommand(player, module, command, args)
    table.insert(__sent, { to = player and player.name or "?", module = module, command = command, args = args })
end
function lastSent(command) for i = #__sent, 1, -1 do if __sent[i].command == command then return __sent[i] end end end
function clearSent() __sent = {} end
function cmd(player, command, args)
    for _, fn in ipairs(__events.OnClientCommand or {}) do fn("FactionsZ", command, player, args or {}) end
end
"""


def build():
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(PRELUDE)
    for rel in FILES:
        src = (ROOT / rel).read_text(encoding="utf-8")
        try:
            lua.execute(src)
        except Exception as exc:  # noqa: BLE001
            print(f"FALHOU ao carregar {rel}: {exc}")
            sys.exit(1)
    lua.execute("function RK() return (FactionsZ.Ranking.build(true)) end")
    return lua


FAILS = 0


def check(name, cond, extra=""):
    global FAILS
    if cond:
        print(f"  ok   {name}")
    else:
        FAILS += 1
        print(f"  FAIL {name} {extra}")


def run():
    lua = build()
    ev = lua.eval
    ex = lua.execute

    print("== ranking: zero progresso = zero ==")
    ex("""
        addFaction('Alpha', 'ana', {'ana', 'bia'})
        addFaction('Beta',  'caio', {'caio'})
        pAna = mkPlayer('ana', 10, 5); pBia = mkPlayer('bia', 0, 2); pCaio = mkPlayer('caio', 3, 1)
        __players = { pAna, pBia, pCaio }
        fire('EveryTenMinutes')          -- 1o scan: membros existentes
    """)
    rows = ev("RK()")
    check("2 faccoes listadas", ev("#RK()") == 2)
    check("kills/missoes comecam em 0 (baseline, nao herdados)",
          ev("FactionsZ.Tracker.data().members.ana.gainK") == 0 and ev("FactionsZ.Tracker.data().members.ana.gainM") == 0)

    print("== deltas: kills e missoes contam so DEPOIS de entrar ==")
    ex("""
        pAna.kills = 30; pAna.tst = tstWith(2)
        pBia.kills = 5
        pCaio.kills = 4
        fire('EveryTenMinutes')
        pAna.kills = 40; pAna.tst = tstWith(5)
        fire('EveryTenMinutes')
    """)
    d = ev("FactionsZ.Tracker.data().members.ana")
    check("kills desde a baseline (40-10=30)", d.gainK == 30, f"got {d.gainK}")
    check("missoes: 1o reading e baseline, depois +3", d.gainM == 3, f"got {d.gainM}")

    print("== pontuacao relativa ao lider + renormalizacao ==")
    # missoes: so Alpha tem -> componente ativo, Alpha lidera
    rows = ev("RK()")
    top = ev("RK()[1]")
    check("lider e Alpha", top.name == "Alpha")
    check("lider chega a 1000 (pesos renormalizados)", top.score == 1000, f"got {top.score}")
    second = ev("RK()[2]")
    check("segunda < lider", second.score < 1000)

    print("== morte zera o tempo vivo, mas nao os zumbis ==")
    ex("pAna.hours = 50; fire('EveryTenMinutes')")
    alive_before = ev("FactionsZ.Tracker.data().members.ana.hours - FactionsZ.Tracker.data().members.ana.base")
    check("tempo vivo cresce", alive_before > 0, f"got {alive_before}")
    ex("fire('OnPlayerDeath', pAna); pAna.hours = 0; pAna.kills = 2; fire('EveryTenMinutes')")
    m = ev("FactionsZ.Tracker.data().members.ana")
    check("tempo vivo volta a 0", (m.hours - m.base) == 0, f"got {m.hours - m.base}")
    check("zumbis ganhos nao somem na morte", m.gainK >= 30, f"got {m.gainK}")

    print("== saida da faccao => cooldown de 24h ==")
    ex("""
        clearFactions()
        addFaction('Alpha', 'ana', {'ana'})          -- bia saiu
        addFaction('Beta',  'caio', {'caio'})
        FactionsZ.Roster.invalidate()
        fire('EveryTenMinutes')
    """)
    left = ev("FactionsZ.Mail.cooldownRemaining('bia')")
    check("bia com cooldown ~24h", 86000 < left <= 86400, f"got {left}")
    check("registro de membro removido", ev("FactionsZ.Tracker.data().members.bia") is None)
    check("historico registra 'left'", ev("FactionsZ.Tracker.data().history[FactionsZ.Roster.read().byUser.ana.key][1].kind") == "left")
    ex("__clock = __clock + 90000")
    check("cooldown expira", ev("FactionsZ.Mail.cooldownRemaining('bia')") == 0)
    ex("__clock = __clock - 90000")

    print("== lista vazia logo apos boot nao apaga dados (roster nao confiavel) ==")
    ex("""
        local saved = __factions; clearFactions(); FactionsZ.Roster.invalidate()
        fire('EveryTenMinutes')
        __factions = saved; FactionsZ.Roster.invalidate()
    """)
    check("membro ana preservado", ev("FactionsZ.Tracker.data().members.ana") is not None)

    print("== outposts: horas, nivel e NPCs ==")
    ex("""
        __zrzFactions = { { id = 'stable:1', name = 'Alpha' }, { id = 'stable:2', name = 'Beta' } }
        __outposts = {
            o1 = { status = 'owned', ownerFactionId = 'stable:1', level = 3 },
            o2 = { status = 'owned', ownerFactionId = 'stable:1', level = 1 },
            o3 = { status = 'free' },
        }
        __npcs = { o1 = { keeper = {}, merc = {} }, o2 = { clerk = {} } }
        FactionsZ.Roster.invalidate(); fire('EveryTenMinutes')   -- ancora o relogio
        __worldHours = __worldHours + 2
        FactionsZ.Roster.invalidate(); fire('EveryTenMinutes')
    """)
    a = ev("(function() for _, r in ipairs(RK()) do if r.name == 'Alpha' then return r end end end)()")
    check("2 outposts", a.outpost.count == 2, f"got {a.outpost.count}")
    check("niveis somados = 4", a.outpost.levels == 4, f"got {a.outpost.levels}")
    check("3 NPCs", a.outpost.npcs == 3, f"got {a.outpost.npcs}")
    check("horas acumuladas: 2h x 2 outposts = 4", abs(a.outpost.hours - 4) < 1e-6, f"got {a.outpost.hours}")
    check("chave estavel usa o id do ZRZ", a.key == "stable:1", f"got {a.key}")

    print("== liga (Latao -> Diamante): pontos absolutos, promocao imediata, rebaixamento com margem ==")
    check("0 pts = Latao (1)", ev("FactionsZ.tierForPoints(0)") == 1)
    check("99 pts = Latao", ev("FactionsZ.tierForPoints(99)") == 1)
    check("100 pts = Bronze (2)", ev("FactionsZ.tierForPoints(100)") == 2)
    check("849 pts = Platina (5)", ev("FactionsZ.tierForPoints(849)") == 5)
    check("1000 pts = Diamante (6)", ev("FactionsZ.tierForPoints(1000)") == 6)
    check("promove na hora (Bronze com 300 -> Prata)", ev("FactionsZ.resolveTier(2, 300)") == 3)
    check("margem: Prata com 240 (min 250) continua Prata", ev("FactionsZ.resolveTier(3, 240)") == 3)
    check("rebaixa abaixo da margem: Prata com 220 -> Bronze", ev("FactionsZ.resolveTier(3, 220)") == 2)
    a = ev("(function() for _, r in ipairs(FactionsZ.Ranking.build(true)) do if r.name == 'Alpha' then return r end end end)()")
    check("faccao pequena comeca no Latao mesmo sendo 1a (liga e absoluta)", a.tier == 1 and a.pos == 1, f"tier={a.tier} pos={a.pos}")
    ex("""
        __goals = { alive = FactionsZ.League.goals.alive, kills = FactionsZ.League.goals.kills,
                    missions = FactionsZ.League.goals.missions, oh = FactionsZ.League.goals.outpostHours,
                    ol = FactionsZ.League.goals.outpostLevels, on = FactionsZ.League.goals.outpostNpcs }
        local g = FactionsZ.League.goals
        g.alive, g.kills, g.missions, g.outpostHours, g.outpostLevels, g.outpostNpcs = 1, 1, 1, 1, 1, 1
    """)
    a = ev("(function() for _, r in ipairs(FactionsZ.Ranking.build(true)) do if r.name == 'Alpha' then return r end end end)()")
    check("metas baixas: so os outposts pontuam (30%) => 300 pts = Prata", a.tier == 3 and a.lp == 300, f"tier={a.tier} lp={a.lp}")
    check("promocao registrada no historico", ev("(function() local h = FactionsZ.Tracker.data().history[FactionsZ.Roster.read().byUser.ana.key] for _, e in ipairs(h) do if e.kind == 'promoted' and e.who == 'silver' then return true end end return false end)()") is True)
    ex("""
        local g = FactionsZ.League.goals
        g.alive, g.kills, g.missions, g.outpostHours, g.outpostLevels, g.outpostNpcs =
            __goals.alive, __goals.kills, __goals.missions, __goals.oh, __goals.ol, __goals.on
    """)
    card = ev("FactionsZ.Ranking.card((function() for _, r in ipairs(FactionsZ.Ranking.build(true)) do if r.name == 'Alpha' then return r end end end)())")
    check("card leva tier, lp e progresso", card.tier is not None and card.lp is not None and card.tierPct is not None)

    print("== pesos somam 1 ==")
    total = ev("(function() local s = 0 for _, c in ipairs(FactionsZ.Components) do s = s + c.weight end return s end)()")
    check("componentes = 1.0", abs(total - 1.0) < 1e-9, f"got {total}")
    total = ev("(function() local s = 0 for _, c in ipairs(FactionsZ.OutpostParts) do s = s + c.weight end return s end)()")
    check("partes do outpost = 1.0", abs(total - 1.0) < 1e-9, f"got {total}")

    print("== caixa de e-mail ==")
    ex("""
        clearFactions()
        addFaction('Alpha', 'ana', {'ana'}); addFaction('Beta', 'caio', {'caio'})
        pDan = mkPlayer('dan', 0, 0)
        __players = { pAna, pCaio, pDan }
        FactionsZ.Roster.invalidate(); fire('EveryTenMinutes')
    """)
    akey = ev("FactionsZ.Roster.read().byUser.ana.key")
    ex(f"clearSent(); cmd(pDan, 'SendJoinRequest', {{ key = '{akey}', text = 'oi' }})")
    check("pedido recusado: faccao nao recruta", ev("lastSent('Result').args.code") == "not_recruiting")

    ex("clearSent(); cmd(pAna, 'SetProfile', { desc = 'Somos bons\\nde guerra', msg = 'venha', recruiting = true })")
    check("perfil salvo", ev("lastSent('Result').args.code") == "profile_saved")
    check("quebra de linha removida da descricao", "\n" not in ev("FactionsZ.Tracker.factionRec(FactionsZ.Roster.read().byUser.ana.key).desc"))

    ex("clearSent(); cmd(pCaio, 'SetProfile', { recruiting = true })")  # outro dono, so a propria faccao
    ex(f"clearSent(); cmd(pDan, 'SendJoinRequest', {{ key = '{akey}', text = 'quero entrar' }})")
    check("pedido enviado", ev("lastSent('Result').args.code") == "request_sent")
    check("dono notificado", ev("lastSent('MailNotice').to") == "ana")
    ex(f"clearSent(); cmd(pDan, 'SendJoinRequest', {{ key = '{akey}' }})")
    check("pedido duplicado barrado", ev("lastSent('Result').args.code") == "duplicate")

    ex("clearSent(); cmd(pDan, 'RequestMail')")
    check("jogador comum nao ve caixa da faccao", ev("#lastSent('Mail').args.items") == 0)
    ex("clearSent(); cmd(pAna, 'RequestMail')")
    check("dono ve 1 pedido", ev("#lastSent('Mail').args.items") == 1)
    mid = ev("lastSent('Mail').args.items[1].id")

    ex(f"clearSent(); cmd(pDan, 'AnswerRequest', {{ id = {mid}, accept = true }})")
    check("quem nao e dono nem oficial nao responde", ev("lastSent('Result').args.code") == "not_manager")

    ex(f"clearSent(); cmd(pAna, 'AnswerRequest', {{ id = {mid}, accept = true }})")
    check("aceitar manda DoInvite ao dono", ev("lastSent('DoInvite').to") == "ana" and ev("lastSent('DoInvite').args.target") == "dan")
    ex("clearSent(); cmd(pDan, 'RequestMail')")
    check("candidato recebe aviso de aceite", ev("lastSent('Mail').args.items[1].kind") == "accepted")

    print("== convite de recrutamento ==")
    ex("pEli = mkPlayer('eli', 0, 0); __players = { pAna, pCaio, pDan, pEli }")
    ex("clearSent(); cmd(pAna, 'SendInvite', { target = 'eli', text = 'junte-se' })")
    check("convite enviado", ev("lastSent('Result').args.code") == "invite_mailed")
    ex("clearSent(); cmd(pAna, 'SendInvite', { target = 'eli' })")
    check("convite duplicado barrado", ev("lastSent('Result').args.code") == "duplicate")
    ex("clearSent(); cmd(pEli, 'RequestMail')")
    iid = ev("lastSent('Mail').args.items[1].id")
    ex(f"clearSent(); cmd(pEli, 'AnswerInvite', {{ id = {iid}, accept = true }})")
    check("aceite com dono online -> DoInvite", ev("lastSent('DoInvite').args.target") == "eli")

    print("== oficiais ==")
    ex("""
        pGus = mkPlayer('gus', 0, 0); pHal = mkPlayer('hal', 0, 0); pZed = mkPlayer('zed', 0, 0)
        clearFactions()
        addFaction('Alpha', 'ana', {'ana', 'gus', 'hal'}); addFaction('Beta', 'caio', {'caio'})
        __players = { pAna, pGus, pHal, pCaio, pDan, pEli, pZed }
        FactionsZ.Roster.invalidate(); fire('EveryTenMinutes')
    """)
    code = lambda: ev("lastSent('Result').args.code")  # noqa: E731
    akey = ev("FactionsZ.Roster.read().byUser.ana.key")
    ex("clearSent(); cmd(pGus, 'SetOfficer', { target = 'hal', on = true })")
    check("so o dono nomeia oficial", code() == "not_owner")
    ex("clearSent(); cmd(pAna, 'SetOfficer', { target = 'ana', on = true })")
    check("o dono nao vira oficial", code() == "not_member")
    ex("clearSent(); cmd(pAna, 'SetOfficer', { target = 'dan', on = true })")
    check("so membro vira oficial", code() == "not_member")
    ex("clearSent(); cmd(pAna, 'SetOfficer', { target = 'gus', on = true })")
    check("gus virou oficial", code() == "officer_set")
    check("membros avisados do novo oficial", ev("lastSent('FactionNotice').args.kind") == "officer_on")
    check("historico guarda officer_on",
          ev("(function() local h = FactionsZ.Tracker.data().history[FactionsZ.Roster.read().byUser.ana.key] return h[#h].kind end)()") == "officer_on")
    ex("clearSent(); cmd(pGus, 'RequestRanking')")
    check("oficial: canManage, nao dono", ev("lastSent('Ranking').args.canManage") is True and ev("lastSent('Ranking').args.isOwner") is False)
    ex("clearSent(); cmd(pHal, 'RequestRanking')")
    check("membro comum: sem canManage", ev("lastSent('Ranking').args.canManage") is False)

    ex("clearSent(); cmd(pAna, 'SetProfile', { recruiting = true, msg = 'venha', desc = 'Somos bons' })")
    ex(f"clearSent(); cmd(pDan, 'SendJoinRequest', {{ key = '{akey}', text = 'oi' }})")
    check("pedido enviado a facao com oficial", code() == "request_sent")
    check("dono E oficial avisados do pedido",
          ev("(function() local n = 0 for _, s in ipairs(__sent) do if s.command == 'MailNotice' then n = n + 1 end end return n end)()") == 2)
    ex("clearSent(); cmd(pGus, 'RequestMail')")
    check("oficial le a caixa da facao", ev("#lastSent('Mail').args.items") == 1)
    rid = ev("lastSent('Mail').args.items[1].id")
    ex(f"clearSent(); cmd(pHal, 'AnswerRequest', {{ id = {rid}, accept = true }})")
    check("membro comum nao responde pedido", code() == "not_manager")
    ex(f"clearSent(); cmd(pGus, 'AnswerRequest', {{ id = {rid}, accept = true }})")
    check("oficial aprova -> convite oficial sai pelo cliente do DONO",
          ev("lastSent('DoInvite').to") == "ana" and ev("lastSent('DoInvite').args.target") == "dan")

    ex("__players = { pGus, pHal, pCaio, pDan, pEli, pZed }")
    ex(f"clearSent(); cmd(pEli, 'SendJoinRequest', {{ key = '{akey}', text = 'tambem' }})")
    ex("clearSent(); cmd(pGus, 'RequestMail')")
    rid = ev("lastSent('Mail').args.items[1].id")
    ex(f"clearSent(); cmd(pGus, 'AnswerRequest', {{ id = {rid}, accept = true }})")
    check("dono offline: aprovacao fica pre-aprovada", code() == "approved_queued" and ev("lastSent('DoInvite')") is None)
    ex("__players = { pAna, pGus, pHal, pCaio, pDan, pEli, pZed }; clearSent(); cmd(pAna, 'RequestMail')")
    check("dono ve quem aprovou", ev("lastSent('Mail').args.items[1].by") == "gus")

    ex("clearSent(); cmd(pHal, 'SendInvite', { target = 'zed' })")
    check("membro comum nao convida", code() == "not_manager")
    ex("clearSent(); cmd(pGus, 'SendInvite', { target = 'zed' })")
    check("oficial convida pelo nome", code() == "invite_mailed")

    ex("clearSent(); cmd(pGus, 'SetProfile', { desc = 'hack', msg = 'novo', recruiting = false, emblem = 2, color = 3 })")
    check("oficial salva so msg/recrutando",
          code() == "profile_saved"
          and ev("FactionsZ.Tracker.factionRec(FactionsZ.Roster.read().byUser.ana.key).desc") == "Somos bons"
          and ev("FactionsZ.Tracker.factionRec(FactionsZ.Roster.read().byUser.ana.key).msg") == "novo"
          and ev("FactionsZ.Tracker.factionRec(FactionsZ.Roster.read().byUser.ana.key).style") is None)

    print("== identidade visual ==")
    ex("clearSent(); cmd(pAna, 'SetProfile', { desc = 'ok', msg = 'x', recruiting = true, emblem = 3, color = 5 })")
    check("dono escolhe brasao e cor",
          ev("FactionsZ.Tracker.factionRec(FactionsZ.Roster.read().byUser.ana.key).style.e") == 3
          and ev("FactionsZ.Tracker.factionRec(FactionsZ.Roster.read().byUser.ana.key).style.c") == 5)
    check("card carrega o estilo", ev("RK()[1].style.e") == 3 or ev("RK()[2].style.e") == 3)
    ex("clearSent(); cmd(pAna, 'SetProfile', { emblem = 99, color = -4 })")
    st = ev("FactionsZ.Tracker.factionRec(FactionsZ.Roster.read().byUser.ana.key).style")
    check("valores fora da faixa viram o padrao", 1 <= st.e <= 24 and 1 <= st.c <= 8, f"{st.e},{st.c}")
    d1 = ev("FactionsZ.defaultStyle('stable:9')")
    d2 = ev("FactionsZ.defaultStyle('stable:9')")
    check("estilo padrao e estavel", d1.e == d2.e and d1.c == d2.c)

    print("== limite e remocao de oficiais ==")
    ex("FactionsZ.MAX_OFFICERS = 1; clearSent(); cmd(pAna, 'SetOfficer', { target = 'hal', on = true })")
    check("limite de oficiais", code() == "too_many_officers")
    ex("FactionsZ.MAX_OFFICERS = 3; clearSent(); cmd(pAna, 'SetOfficer', { target = 'gus', on = false })")
    check("oficial removido", code() == "officer_removed")
    ex("clearSent(); cmd(pGus, 'RequestRanking')")
    check("ex-oficial perde canManage", ev("lastSent('Ranking').args.canManage") is False)
    ex("clearSent(); cmd(pAna, 'SetOfficer', { target = 'gus', on = true })")
    ex("""
        clearFactions()
        addFaction('Alpha', 'ana', {'ana', 'hal'}); addFaction('Beta', 'caio', {'caio'})   -- gus saiu
        FactionsZ.Roster.invalidate(); fire('EveryTenMinutes')
    """)
    check("quem sai da facao perde o cargo de oficial",
          ev("FactionsZ.Tracker.factionRec(FactionsZ.Roster.read().byUser.ana.key).officers.gus") is None)

    print("== avisos aos membros ==")
    ex("""
        clearFactions()
        addFaction('Alpha', 'ana', {'ana', 'hal', 'zed'}); addFaction('Beta', 'caio', {'caio'})   -- zed entrou
        clearSent()
        FactionsZ.Roster.invalidate(); fire('EveryTenMinutes')
    """)
    check("entrada avisa os outros membros",
          ev("lastSent('FactionNotice').args.kind") == "joined" and ev("lastSent('FactionNotice').args.who") == "zed")
    check("o novato nao recebe o proprio aviso",
          ev("(function() for _, s in ipairs(__sent) do if s.command == 'FactionNotice' and s.to == 'zed' then return true end end return false end)()") is False)
    check("outra facao nao recebe aviso",
          ev("(function() for _, s in ipairs(__sent) do if s.command == 'FactionNotice' and s.to == 'caio' then return true end end return false end)()") is False)

    print("== conquistas ==")
    ex("""
        clearFactions()
        addFaction('Gama', 'ivo', {'ivo', 'j1', 'j2', 'j3'}); addFaction('Delta', 'ula', {'ula'})
        pIvo = mkPlayer('ivo', 0, 0); pUla = mkPlayer('ula', 0, 0)
        __players = { pIvo, pUla }
        FactionsZ.Roster.invalidate(); fire('EveryTenMinutes')
        FactionsZ.Ranking.build(true)            -- 1a avaliacao: tudo silencioso
        clearSent()
    """)
    gkey = ev("FactionsZ.Roster.read().byUser.ivo.key")
    check("1a avaliacao nao dispara aviso",
          ev("(function() for _, s in ipairs(__sent) do if s.command == 'FactionNotice' then return true end end return false end)()") is False)
    check("ainda sem 'esquadrao' (4 membros)", ev(f"FactionsZ.Tracker.factionRec('{gkey}').achv.squad") is None)
    ex("""
        clearFactions()
        addFaction('Gama', 'ivo', {'ivo', 'j1', 'j2', 'j3', 'j4'}); addFaction('Delta', 'ula', {'ula'})
        FactionsZ.Roster.invalidate(); fire('EveryTenMinutes')
        clearSent(); FactionsZ.Ranking.build(true)
    """)
    check("5 membros => conquista 'squad'", ev(f"FactionsZ.Tracker.factionRec('{gkey}').achv.squad") is not None)
    check("membros recebem o aviso da conquista",
          ev("lastSent('FactionNotice').args.kind") == "achievement" and ev("lastSent('FactionNotice').args.who") == "squad")
    ex("clearSent(); FactionsZ.Ranking.build(true)")
    check("conquista nao repete aviso", ev("lastSent('FactionNotice')") is None)
    ex(f"clearSent(); cmd(pIvo, 'RequestFaction', {{ key = '{gkey}' }})")
    det = ev("lastSent('Faction').args")
    check("detalhe lista a conquista", any(a.id == "squad" for a in det.achv.values()))
    check("detalhe marca o dono na lista", det.members[1].owner is True)

    print("== quadro Procuro faccao ==")
    ex("""
        pDan.kills = 50; pDan.hours = 12; pDan.tst = tstWith(4)
        __players = { pIvo, pUla, pDan }
        clearSent(); cmd(pDan, 'PostSeek', { text = 'Procuro grupo\\nque jogue de noite' })
    """)
    check("anuncio publicado", code() == "seek_posted")
    ex("clearSent(); cmd(pIvo, 'PostSeek', { text = 'x' })")
    check("quem tem facao nao anuncia", code() == "already_in_faction")
    ex("clearSent(); cmd(pIvo, 'RequestSeekers')")
    seek = ev("lastSent('Seekers').args")
    check("quadro lista 1 anuncio", len(seek["items"]) == 1)
    ad = seek["items"][1]
    check("anuncio traz numeros ao vivo e esta online",
          ad.name == "dan" and ad.kills == 50 and ad.hours == 12 and ad.missions == 4 and ad.online is True)
    check("quebra de linha removida do texto", "\n" not in ad.text and ad.text.startswith("Procuro grupo"))
    ex("clearSent(); cmd(pDan, 'RequestSeekers')")
    check("o proprio jogador sabe que tem anuncio", ev("lastSent('Seekers').args.mine") is True)
    ex("FactionsZ.Tracker.data().cooldown['eli'] = __clock + 3600; clearSent(); cmd(pEli, 'PostSeek', { text = 'x' })")
    check("cooldown de 24h tambem vale para anunciar", code() == "cooldown")
    ex("clearSent(); cmd(pDan, 'RemoveSeek')")
    check("anuncio retirado", code() == "seek_removed")
    ex("clearSent(); cmd(pDan, 'PostSeek', { text = 'de novo' }); __clock = __clock + 8*86400; clearSent(); cmd(pIvo, 'RequestSeekers')")
    check("anuncio expira em 7 dias", len(ev("lastSent('Seekers').args.items")) == 0)
    ex("__clock = __clock - 8*86400; clearSent(); cmd(pDan, 'PostSeek', { text = 'outra vez' })")
    ex("""
        clearFactions()
        addFaction('Gama', 'ivo', {'ivo', 'j1', 'j2', 'j3', 'j4', 'dan'}); addFaction('Delta', 'ula', {'ula'})
        FactionsZ.Roster.invalidate(); fire('EveryTenMinutes')
    """)
    check("entrar numa facao apaga o anuncio", ev("FactionsZ.Seek.has('dan')") is False)
    ex("""
        for i = 1, 45 do
            FactionsZ.Tracker.data().seekers['x' .. i] = { name = 'x' .. i, ts = __clock - i, text = '', hours = 0, kills = 0, missions = 0 }
        end
        pNova = mkPlayer('nova', 0, 0)
        __players = { pIvo, pUla, pNova }
        cmd(pNova, 'PostSeek', { text = 'cheio' })
    """)
    check("quadro limitado a 40 anuncios",
          ev("(function() local n = 0 for _ in pairs(FactionsZ.Tracker.data().seekers) do n = n + 1 end return n end)()") == 40)
    check("o anuncio novo sobrevive ao corte", ev("FactionsZ.Seek.has('nova')") is True)

    print("== textos ==")
    check("plural: 1 membro", ev("FactionsZ.membersText(1)") == "1 membro")
    check("plural: 5 membros", ev("FactionsZ.membersText(5)") == "5 membros")
    check("plural: 1 faccao", ev("FactionsZ.factionsText(1)") == "1 faccao")
    check("todas as conquistas tem texto de reserva",
          ev("(function() for _, a in ipairs(FactionsZ.Achievements) do if not FactionsZ.AchFallback[a.id] then return false end end return true end)()") is True)

    print("== limites ==")
    ex("""
        for i = 1, 40 do FactionsZ.Mail.add('u:zed', { kind = 'info', from = 'x', text = 'm' .. i }) end
    """)
    check("caixa limitada a 30", ev("#FactionsZ.Tracker.data().mail['u:zed']") == 30)
    ex("__clock = __clock + 15*86400")
    check("correio expira em 14 dias", ev("FactionsZ.Mail.listFor('zed', nil)") is not None and ev("#FactionsZ.Mail.listFor('zed', nil)") == 0)

    ex("clearSent(); cmd(pDan, 'Foo')")
    check("comando desconhecido nao quebra", ev("#__sent") == 0)

    print()
    if FAILS:
        print(f"{FAILS} FALHA(S)")
        sys.exit(1)
    print("TUDO OK")


if __name__ == "__main__":
    run()
