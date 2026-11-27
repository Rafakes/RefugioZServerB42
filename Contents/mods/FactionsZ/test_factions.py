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
    "server/FactionsZ_35_Season.lua",
    "server/FactionsZ_38_Vault.lua",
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
    # Os testes antigos recrutam sem limite de vagas; a secao do cofre liga o limite.
    ex("SandboxVars = { FactionsZ = { SlotLimit = false } }")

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
    check("o padrao so sorteia entre os 24 brasoes originais (novos brasoes nao mudam facoes antigas)",
          ev("(function() for i = 1, 400 do local s = FactionsZ.defaultStyle('k' .. i) if s.e < 1 or s.e > 24 then return false end end return true end)()") is True)

    print("== brasoes novos e cor livre (matiz) ==")
    A = "FactionsZ.Tracker.factionRec(FactionsZ.Roster.read().byUser.ana.key).style"
    check("existem 40 brasoes", ev("FactionsZ.Style.emblems") == 40)
    ex("clearSent(); cmd(pAna, 'SetProfile', { emblem = 40, color = 2 })")
    check("o ultimo brasao (40) e aceito", ev(A + ".e") == 40 and ev(A + ".c") == 2 and ev(A + ".h") is None)
    ex("clearSent(); cmd(pAna, 'SetProfile', { emblem = 41, color = 2 })")
    check("brasao 41 nao existe: volta ao padrao", ev(A + ".e") <= 24)
    ex("clearSent(); cmd(pAna, 'SetProfile', { emblem = 33, color = 2, hue = 200 })")
    check("dono escolhe um matiz livre", ev(A + ".h") == 200 and ev(A + ".e") == 33 and ev(A + ".c") == 2)
    check("card leva o matiz ate o cliente", ev("(function() for _, c in ipairs(RK()) do if c.style and c.style.h == 200 then return true end end return false end)()") is True)
    ex("clearSent(); cmd(pAna, 'SetProfile', { emblem = 33, color = 2, hue = 725 })")
    check("matiz maior que 359 da a volta (725 -> 5)", ev(A + ".h") == 5)
    ex("clearSent(); cmd(pAna, 'SetProfile', { emblem = 33, color = 2, hue = -30 })")
    check("matiz negativo da a volta (-30 -> 330)", ev(A + ".h") == 330)
    ex("clearSent(); cmd(pAna, 'SetProfile', { emblem = 33, color = 2, hue = 'lixo' })")
    check("matiz que nao e numero e ignorado", ev(A + ".h") is None)
    ex("clearSent(); cmd(pAna, 'SetProfile', { emblem = 33, color = 2, hue = 0/0 })")
    check("matiz NaN e ignorado", ev(A + ".h") is None)
    ex("clearSent(); cmd(pAna, 'SetProfile', { emblem = 33, color = 2, hue = 1/0 })")
    check("matiz infinito e ignorado", ev(A + ".h") is None)
    ex("clearSent(); cmd(pGus, 'SetProfile', { emblem = 5, color = 5, hue = 90 })")
    check("oficial nao muda o matiz (so o dono)", ev(A + ".h") is None)
    ex("clearSent(); cmd(pAna, 'SetProfile', { emblem = 33, color = 2, hue = 120 })")
    ex("clearSent(); cmd(pAna, 'SetProfile', { emblem = 33, color = 4 })")
    check("escolher a paleta sem matiz apaga o matiz livre", ev(A + ".h") is None and ev(A + ".c") == 4)

    print("== brasao sobre a cabeca (mapa Crests) ==")
    # Mudar o estilo avisa TODOS os clientes (sendServerCommand sem jogador: module = "Crests").
    check("mudar o estilo transmite o mapa a todos",
          ev("(function() for _, s in ipairs(__sent) do if s.module == 'Crests' then return true end end return false end)()") is True)
    ex("clearSent(); cmd(pAna, 'SetProfile', { emblem = 33, color = 4, msg = 'outra' })")
    check("salvar sem mudar o estilo nao transmite",
          ev("(function() for _, s in ipairs(__sent) do if s.module == 'Crests' then return false end end return true end)()") is True)
    ex("clearSent(); cmd(pHal, 'RequestCrests', {})")
    check("RequestCrests responde com o estilo de cada faccao pelo nome",
          ev("(function() local s = lastSent('Crests') if not s then return false end "
             "local name = string.lower(FactionsZ.Roster.read().byUser.ana.name) "
             "local st = s.args.map[name] return st ~= nil and st.e == 33 and st.c == 4 and st.h == nil end)()") is True)
    check("faccao sem estilo escolhido recebe o padrao",
          ev("(function() local s = lastSent('Crests') local n = 0 for _, st in pairs(s.args.map) do "
             "if st.e < 1 or st.e > 40 then return false end n = n + 1 end "
             "return n == #FactionsZ.Roster.read().list end)()") is True)
    check("hsvToRgb: 0=vermelho, 120=verde, 240=azul",
          ev("(function() local r, g, b = FactionsZ.hsvToRgb(0, 1, 1) return r == 1 and g == 0 and b == 0 end)()") is True
          and ev("(function() local r, g, b = FactionsZ.hsvToRgb(120, 1, 1) return r == 0 and g == 1 and b == 0 end)()") is True
          and ev("(function() local r, g, b = FactionsZ.hsvToRgb(240, 1, 1) return r == 0 and g == 0 and b == 1 end)()") is True)
    check("styleColor usa o matiz quando existe e a paleta quando nao",
          ev("FactionsZ.styleColor({ c = 1, h = 120 }).g") > ev("FactionsZ.styleColor({ c = 1, h = 120 }).r")
          and ev("FactionsZ.styleColor({ c = 1 }).r") == ev("FactionsZ.Style.colors[1].r"))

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

    print("== contribuicao por membro ==")
    check("contribuicao pondera horas e zumbis (missoes zeradas ficam de fora)",
          ev("(function() local m = { { hours = 10, missions = 0, kills = 30 }, { hours = 10, missions = 0, kills = 10 } } "
             "FactionsZ.Ranking.applyContribution(m) return m[1].contrib .. ',' .. m[2].contrib end)()") == "56,44")
    check("o maior contribuinte e marcado (so com 2+ membros)",
          ev("(function() local m = { { hours = 1, missions = 0, kills = 5 }, { hours = 1, missions = 0, kills = 1 } } "
             "FactionsZ.Ranking.applyContribution(m) return tostring(m[1].top) .. tostring(m[2].top) end)()") == "truenil"
          and ev("(function() local m = { { hours = 1, missions = 0, kills = 5 } } "
                 "FactionsZ.Ranking.applyContribution(m) return tostring(m[1].top) end)()") == "nil")
    check("faccao sem nada: todos em 0%",
          ev("(function() local m = { { hours = 0, missions = 0, kills = 0 }, { hours = 0, missions = 0, kills = 0 } } "
             "FactionsZ.Ranking.applyContribution(m) return m[1].contrib + m[2].contrib end)()") == 0)

    print("== metas semanais ==")
    ex("""
        __added = {}
        function sendAddItemToContainer(inv, item) table.insert(__added, item.type) end
        local inv = { AddItem = function(self, t) return { type = t } end }
        pIvo.getInventory = function(self) return inv end
        pDan.getInventory = pIvo.getInventory; pUla.getInventory = pIvo.getInventory
        __players = { pIvo, pUla, pNova, pDan }
        pIvo.kills = 0
        FactionsZ.Tracker.refresh(true)
    """)
    gkey = ev("FactionsZ.Roster.read().byUser.ivo.key")
    ex("clearSent(); cmd(pNova, 'SetGoal', { target = 500 })")
    check("so lider/oficial define a meta", code() == "not_manager")
    ex("clearSent(); cmd(pIvo, 'SetGoal', { target = 77 })")
    check("meta fora das opcoes e recusada", code() == "bad_goal")
    ex("clearSent(); cmd(pIvo, 'SetGoal', { target = 500 })")
    check("lider define a meta semanal", code() == "goal_set")
    check("a meta fica guardada", ev(f"FactionsZ.Tracker.factionRec('{gkey}').goal.kills") == 500)
    ex("pIvo.kills = 120; fire('EveryTenMinutes')")
    check("progresso semanal conta os zumbis", ev("FactionsZ.Tracker.data().members.ivo.wk") == 120)
    check("meta ainda nao cumprida", ev("FactionsZ.Tracker.data().members.ivo.wkDone") is None)
    ex("clearSent(); pIvo.kills = 600; fire('EveryTenMinutes')")
    check("meta cumprida marca o membro", ev("FactionsZ.Tracker.data().members.ivo.wkDone") is True)
    check("o proprio jogador recebe o aviso da meta",
          ev("(function() for _, s in ipairs(__sent) do if s.command == 'FactionNotice' and s.to == 'ivo' and s.args.kind == 'goal_self' then return true end end return false end)()") is True)
    ex(f"clearSent(); cmd(pIvo, 'RequestFaction', {{ key = '{gkey}' }})")
    det = ev("lastSent('Faction').args")
    check("detalhe traz a meta, o progresso do jogador e quantos cumpriram",
          det.goal.kills == 500 and det.goal.mine == 600 and det.goal.done == 1 and det.goal.total == 6)
    check("membro mostra a contribuicao e o progresso da semana",
          det.members[1].contrib == 100 and det.members[1].week == 600 and det.members[1].weekDone is True)
    check("o destaque da faccao e marcado", any(m.top is True for m in det.members.values()))
    ex("clearSent(); cmd(pIvo, 'SetGoal', { target = 1000 })")
    check("trocar a meta mantem a semana e reavalia", ev("FactionsZ.Tracker.data().members.ivo.wkDone") is None
          and ev("FactionsZ.Tracker.data().members.ivo.wk") == 600)
    ex("__clock = __clock + 8*86400; RK()")
    check("a semana vira: progresso zera", ev("FactionsZ.Tracker.data().members.ivo.wk") == 0)
    check("a semana encerrada vai ao historico (quantos cumpriram)",
          ev(f"(function() for _, e in ipairs(FactionsZ.Tracker.data().history['{gkey}']) do if e.kind == 'week_end' then return e.who end end end)()") == "0/6")
    ex("clearSent(); cmd(pIvo, 'SetGoal', { target = 0 })")
    check("meta removida", code() == "goal_off" and ev(f"FactionsZ.Tracker.factionRec('{gkey}').goal") is None)

    print("== temporadas e premios ==")
    check("itens de premio sao lidos do texto do sandbox",
          ev("#FactionsZ.parseItems('Base.Money:500, Base.Bandage:5')") == 2
          and ev("FactionsZ.parseItems('Base.Money:500, Base.Bandage:5')[2].amount") == 5
          and ev("#FactionsZ.parseItems('lixo sem modulo')") == 0
          and ev("FactionsZ.parseItems('Base.Axe')[1].amount") == 1)
    ex("""
        SandboxVars = { FactionsZ = { SlotLimit = false, SeasonDays = 10, SeasonMinMemberDays = 3, SeasonTopFactions = 2,
                                      SeasonPrize1 = 'Base.Money:5,Base.Bandage:2', SeasonPrize2 = 'Base.Axe', SeasonPrize3 = '' } }
        local d = FactionsZ.Tracker.data()
        d.season = nil
        for _, m in pairs(d.members) do m.s = { k = 0, m = 0, h = 0 } end
        for _, f in pairs(d.factions) do f.sOutpost = 0 end
        pIvo.kills = 700; pUla.kills = 20
        RK()                                                   -- abre a temporada 1
        fire('EveryTenMinutes')
        pIvo.kills = 750; pUla.kills = 30
        fire('EveryTenMinutes')
        clearSent(); cmd(pIvo, 'RequestRanking')
    """)
    rk = ev("lastSent('Ranking').args")
    check("ranking informa a temporada em andamento", rk.season is not None and rk.season.n == 1 and rk.season.leftS > 9 * 86400)
    ex(f"clearSent(); cmd(pIvo, 'RequestFaction', {{ key = '{gkey}' }})")
    sd = ev("lastSent('Faction').args.season")
    check("detalhe traz a posicao na temporada", sd.pos == 1 and sd.score > 0)
    check("so conta o que foi feito dentro da temporada",
          ev("FactionsZ.Tracker.data().members.ivo.s.k") == 150 and ev("FactionsZ.Tracker.data().members.ivo.gainK") > 150)
    # A liga (Latao..Diamante) e o ranking principal sao permanentes: a temporada nao encosta neles.
    ex(f"clearSent(); cmd(pIvo, 'RequestFaction', {{ key = '{gkey}' }})")
    pre = ev("lastSent('Faction').args")
    pre_k = ev("FactionsZ.Tracker.data().members.ivo.gainK")
    pre_m = ev("FactionsZ.Tracker.data().members.ivo.gainM")
    pre_tier = ev(f"FactionsZ.Tracker.factionRec('{gkey}').tier")
    ex("clearSent(); __clock = __clock + 11*86400; FactionsZ.Tracker.data().members.dan.joinedTs = __clock - 86400; RK()")
    check("a temporada encerra e a seguinte comeca", ev("FactionsZ.Tracker.data().season.n") == 2)
    ex(f"cmd(pIvo, 'RequestFaction', {{ key = '{gkey}' }})")   # sem clearSent: o teste dos avisos de premio vem a seguir
    post = ev("lastSent('Faction').args")
    check("fim da temporada nao muda a liga nem os pontos de liga",
          post.tier == pre.tier and post.lp == pre.lp, f"antes tier={pre.tier} lp={pre.lp}; depois tier={post.tier} lp={post.lp}")
    check("fim da temporada nao muda o tier guardado da faccao",
          ev(f"FactionsZ.Tracker.factionRec('{gkey}').tier") == pre_tier)
    check("fim da temporada nao zera o acumulado permanente (zumbis e missoes)",
          ev("FactionsZ.Tracker.data().members.ivo.gainK") == pre_k and ev("FactionsZ.Tracker.data().members.ivo.gainM") == pre_m
          and pre_k > 0)
    check("fim da temporada nao muda a posicao no ranking principal", post.pos == pre.pos)
    check("fim da temporada nao registra rebaixamento no historico",
          ev(f"(function() for _, e in ipairs(FactionsZ.Tracker.data().history['{gkey}'] or {{}}) do if e.kind == 'demoted' then return true end end return false end)()") is False)
    check("contadores da temporada zeram", ev("FactionsZ.Tracker.data().members.ivo.s.k") == 0)
    check("campea ganha o titulo", ev(f"FactionsZ.Tracker.factionRec('{gkey}').trophies[1].pos") == 1)
    check("membro com dias suficientes tem premio esperando", ev("FactionsZ.Season.pendingCount('ivo')") == 1)
    check("membro com poucos dias na faccao nao ganha", ev("FactionsZ.Season.pendingCount('dan')") == 0)
    check("o 2o lugar tambem e premiado", ev("FactionsZ.Season.pendingCount('ula')") == 1)
    check("membros online sao avisados do premio",
          ev("(function() for _, s in ipairs(__sent) do if s.command == 'FactionNotice' and s.to == 'ivo' and s.args.kind == 'prize' then return true end end return false end)()") is True)
    ex("clearSent(); cmd(pIvo, 'RequestRanking')")
    check("ranking avisa que ha premios", ev("lastSent('Ranking').args.prizes") == 1)
    ex("clearSent(); __added = {}; cmd(pIvo, 'ClaimPrizes')")
    check("premios entregues no inventario", code() == "prizes_claimed"
          and ev("#__added") == 7 and ev("__added[1]") == "Base.Money")
    ex("clearSent(); cmd(pIvo, 'ClaimPrizes')")
    check("nao da para receber duas vezes", code() == "no_prizes")
    ex("clearSent(); __added = {}; cmd(pUla, 'ClaimPrizes')")
    check("o premio do 2o lugar vem do sandbox", ev("#__added") == 1 and ev("__added[1]") == "Base.Axe")
    ex("SandboxVars.FactionsZ.SeasonDays = 0; clearSent(); cmd(pIvo, 'RequestRanking')")
    check("com SeasonDays = 0 as temporadas ficam desligadas", ev("lastSent('Ranking').args.season") is None)
    ex("SandboxVars = { FactionsZ = { SlotLimit = false } }")

    print("== cofre e vagas ==")
    check("dinheiro formatado com separador de milhar",
          ev("FactionsZ.formatMoney(1250)") == "1.250" and ev("FactionsZ.formatMoney(999)") == "999"
          and ev("FactionsZ.formatMoney(1000000)") == "1.000.000")
    check("moeda do sandbox: itens e valores, menor valor primeiro",
          ev("FactionsZ.parseCurrency('Base.MoneyBundle=100, Base.Money=1')[1].item") == "Base.Money"
          and ev("FactionsZ.parseCurrency('Base.MoneyBundle=100, Base.Money=1')[2].value") == 100
          and ev("#FactionsZ.parseCurrency('lixo')") == 0)
    ex("""
        __sentRemoved = 0
        function sendRemoveItemFromContainer(inv, item) __sentRemoved = __sentRemoved + 1 end
        function mkInv()
            local inv = { items = {} }
            function inv:getAllTypeRecurse(t)
                local out = {}
                for _, it in ipairs(self.items) do if it.type == t then out[#out + 1] = it end end
                return { size = function() return #out end, get = function(_, i) return out[i + 1] end }
            end
            function inv:Remove(item) for i, it in ipairs(self.items) do if it == item then table.remove(self.items, i) return end end end
            function inv:AddItem(t)
                local it = { type = t, getContainer = function() return inv end }
                table.insert(self.items, it); return it
            end
            function inv:give(t, n) for _ = 1, n do self:AddItem(t) end end
            function inv:count(t) local n = 0 for _, it in ipairs(self.items) do if it.type == t then n = n + 1 end end return n end
            return inv
        end
        function withInv(p) p._inv = mkInv(); p.getInventory = function(self) return self._inv end; return p end

        SandboxVars = { FactionsZ = { SlotLimit = true, BaseSlots = 3, MaxSlots = 5, SlotUpgradeCost = 100 } }
        clearFactions()
        addFaction('Vega', 'vic', {'vic', 'wes'})
        addFaction('Grande', 'gil', {'gil', 'g1', 'g2', 'g3', 'g4'})   -- ja tinha mais que o minimo
        pVic = withInv(mkPlayer('vic', 0, 0)); pWes = withInv(mkPlayer('wes', 0, 0))
        pGil = withInv(mkPlayer('gil', 0, 0)); pNox = withInv(mkPlayer('nox', 0, 0)); pLiv = withInv(mkPlayer('liv', 0, 0))
        __players = { pVic, pWes, pGil, pNox, pLiv }
        FactionsZ.Roster.invalidate(); fire('EveryTenMinutes')
        vkey = FactionsZ.Roster.read().byUser.vic.key
        gkey2 = FactionsZ.Roster.read().byUser.gil.key
        FactionsZ.Tracker.factionRec(vkey).recruiting = true
        FactionsZ.Tracker.factionRec(gkey2).recruiting = true
    """)
    check("faccao nova comeca com 3 vagas", ev("FactionsZ.Tracker.factionRec(vkey).slots") == 3)
    check("faccao que ja tinha mais que o minimo e aceita (capacidade = tamanho atual)",
          ev("FactionsZ.Tracker.factionRec(gkey2).slots") == 5 and ev("FactionsZ.Vault.hasRoom(FactionsZ.Roster.read().byKey[gkey2])") is False)
    ex("clearSent(); cmd(pVic, 'RequestRanking')")
    cards = {c.name: c for c in ev("lastSent('Ranking').args.cards").values()}
    check("card informa vagas e se esta cheia", cards["Vega"].slots == 3 and cards["Vega"].full is False
          and cards["Grande"].slots == 5 and cards["Grande"].full is True)
    ex("clearSent(); cmd(pNox, 'SendJoinRequest', { key = gkey2, text = 'oi' })")
    check("pedido a faccao cheia e recusado", code() == "faction_full" and ev("lastSent('Result').args.hours") == 5)
    ex("clearSent(); cmd(pNox, 'SendJoinRequest', { key = vkey, text = 'oi' })")
    check("pedido a faccao com vaga passa", code() == "request_sent")

    # lotar a Vega (3/3) e testar os outros caminhos de entrada
    ex("""
        clearFactions()
        addFaction('Vega', 'vic', {'vic', 'wes', 'liv'})
        addFaction('Grande', 'gil', {'gil', 'g1', 'g2', 'g3', 'g4'})
        FactionsZ.Roster.invalidate(); fire('EveryTenMinutes')
        FactionsZ.Tracker.data().cooldown['liv'] = nil
    """)
    ex("clearSent(); cmd(pVic, 'RequestMail')")
    rid = ev("lastSent('Mail').args.items[1].id")
    ex(f"clearSent(); cmd(pVic, 'AnswerRequest', {{ id = {rid}, accept = true }})")
    check("aprovar pedido com a faccao cheia e recusado", code() == "faction_full" and ev("lastSent('Result').args.hours") == 3)
    ex("clearSent(); cmd(pVic, 'SendInvite', { target = 'nox' })")
    check("convidar com a faccao cheia e recusado", code() == "faction_full")
    ex("clearSent(); cmd(pNox, 'SendJoinRequest', { key = vkey, text = 'oi' })")
    check("novo pedido a faccao cheia e recusado", code() == "faction_full")

    print("== cofre: deposito de dinheiro ==")
    ex("pWes._inv:give('Base.Money', 40); pWes._inv:give('Base.MoneyBundle', 1)")
    ex("clearSent(); cmd(pWes, 'RequestVault')")
    vi = ev("lastSent('Vault').args")
    check("cofre informa saldo, vagas, preco e o dinheiro que o jogador carrega",
          vi.balance == 0 and vi.slots == 3 and vi.members == 3 and vi.max == 5 and vi.cost == 100 and vi.cash == 140
          and vi.canBuy is True)
    ex("clearSent(); cmd(pNox, 'Deposit', { amount = 10 })")
    check("quem nao tem facao nao deposita", code() == "no_faction")
    ex("clearSent(); cmd(pWes, 'Deposit', { amount = 0 })")
    check("valor invalido e recusado", code() == "bad_amount")
    ex("clearSent(); cmd(pWes, 'Deposit', { amount = 500 })")
    check("deposito maior que o dinheiro carregado e recusado", code() == "not_enough_money" and ev("FactionsZ.Tracker.factionRec(vkey).vault or 0") == 0)
    ex("clearSent(); cmd(pWes, 'Deposit', { amount = 30 })")
    check("deposito tira as notas do inventario e soma no cofre",
          code() == "deposited" and ev("FactionsZ.Tracker.factionRec(vkey).vault") == 30
          and ev("pWes._inv:count('Base.Money')") == 10 and ev("pWes._inv:count('Base.MoneyBundle')") == 1)
    check("os outros membros online sao avisados do deposito",
          ev("(function() for _, s in ipairs(__sent) do if s.command == 'FactionNotice' and s.to == 'vic' and s.args.kind == 'deposit' and s.args.who == 'wes:30' then return true end end return false end)()") is True)
    check("o depositante nao recebe aviso do proprio deposito",
          ev("(function() for _, s in ipairs(__sent) do if s.command == 'FactionNotice' and s.to == 'wes' then return true end end return false end)()") is False)
    ex("pWes._inv:give('Base.MoneyBundle', 3); clearSent(); cmd(pWes, 'Deposit', { amount = 150 })")
    check("maco maior que o valor devolve o troco em notas",
          code() == "deposited" and ev("FactionsZ.Tracker.factionRec(vkey).vault") == 180
          and ev("pWes._inv:count('Base.Money')") == 60 and ev("pWes._inv:count('Base.MoneyBundle')") == 2)

    print("== cofre: comprar vagas ==")
    ex("clearSent(); cmd(pVic, 'BuySlot')")
    check("qualquer membro compra uma vaga com o saldo do cofre",
          code() == "slot_bought" and ev("lastSent('Result').args.who") == 4
          and ev("FactionsZ.Tracker.factionRec(vkey).slots") == 4 and ev("FactionsZ.Tracker.factionRec(vkey).vault") == 80)
    ex("clearSent(); cmd(pVic, 'BuySlot')")
    check("sem saldo para outra vaga", code() == "not_enough_funds" and ev("lastSent('Result').args.who") == "20")
    ex("pOva = withInv(mkPlayer('ova', 0, 0)); __players = { pVic, pWes, pGil, pNox, pLiv, pOva }")
    ex("clearSent(); cmd(pOva, 'SendJoinRequest', { key = vkey, text = 'oi' })")
    check("com a vaga nova a faccao volta a aceitar", code() == "request_sent")
    ex("pWes._inv:give('Base.Money', 0); clearSent(); cmd(pWes, 'Deposit', { amount = 20 }); clearSent(); cmd(pVic, 'BuySlot')")
    check("segunda vaga comprada (5)", code() == "slot_bought" and ev("FactionsZ.Tracker.factionRec(vkey).slots") == 5)
    ex("clearSent(); cmd(pVic, 'BuySlot')")
    check("limite do sandbox: nao compra alem do maximo", code() == "slots_max")
    ex("clearSent(); cmd(pGil, 'BuySlot')")
    check("faccao que ja estava no maximo nao compra mais", code() == "slots_max")
    ex("clearSent(); cmd(pWes, 'RequestVault')")
    vi = ev("lastSent('Vault').args")
    check("ranking do cofre: quem mais depositou", vi.mine == 200 and vi.donors[1].name == "wes" and vi.donors[1].total == 200)
    check("o historico registra deposito e vaga",
          ev("(function() local k = {} for _, e in ipairs(FactionsZ.Tracker.data().history[vkey]) do k[e.kind] = true end return tostring(k.deposit) .. tostring(k.slot) end)()") == "truetrue")

    print("== cofre: preco dobra a partir de 5 vagas ==")
    ex("SandboxVars = { FactionsZ = { SlotLimit = true, BaseSlots = 3, MaxSlots = 8, SlotUpgradeCost = 100 } }")
    check("a Vega esta com 5 vagas e o cofre vazio",
          ev("FactionsZ.Tracker.factionRec(vkey).slots") == 5 and ev("FactionsZ.Tracker.factionRec(vkey).vault") == 0)
    ex("clearSent(); cmd(pWes, 'RequestVault')")
    check("o cofre mostra o preco dobrado da proxima vaga (200)", ev("lastSent('Vault').args.cost") == 200)
    ex("clearSent(); cmd(pVic, 'BuySlot')")
    check("sem 200 no cofre nao compra a 6a vaga", code() == "not_enough_funds" and ev("lastSent('Result').args.who") == "200")
    ex("clearSent(); cmd(pWes, 'Deposit', { amount = 150 }); clearSent(); cmd(pVic, 'BuySlot')")
    check("150 nao basta: continua em 5 vagas", code() == "not_enough_funds" and ev("lastSent('Result').args.who") == "50"
          and ev("FactionsZ.Tracker.factionRec(vkey).slots") == 5)
    ex("clearSent(); cmd(pWes, 'Deposit', { amount = 50 }); clearSent(); cmd(pVic, 'BuySlot')")
    check("com 200 compra a 6a vaga e gasta 200",
          code() == "slot_bought" and ev("FactionsZ.Tracker.factionRec(vkey).slots") == 6
          and ev("FactionsZ.Tracker.factionRec(vkey).vault") == 0)
    ex("clearSent(); cmd(pWes, 'RequestVault')")
    check("a vaga seguinte continua custando o dobro", ev("lastSent('Vault').args.cost") == 200)
    ex("SandboxVars.FactionsZ.SlotDoubleAfter = 0; clearSent(); cmd(pWes, 'RequestVault')")
    check("SlotDoubleAfter = 0: o preco nunca dobra", ev("lastSent('Vault').args.cost") == 100)
    ex("SandboxVars.FactionsZ.SlotDoubleAfter = 7; clearSent(); cmd(pWes, 'RequestVault')")
    check("SlotDoubleAfter = 7: com 6 vagas ainda custa o preco base", ev("lastSent('Vault').args.cost") == 100)

    print("== premiacao semanal por contribuicao ==")
    ex("""
        SandboxVars = { FactionsZ = { SlotLimit = true, BaseSlots = 3, MaxSlots = 8, SlotUpgradeCost = 100, SlotDoubleAfter = 0, WeeklyPrizeMax = 1000 } }
        pWes._inv:give('Base.MoneyBundle', 20)
        __players = { pVic, pWes, pGil, pNox, pLiv, pOva }
        -- vault limpo: o que sobrou dos testes anteriores sai
        FactionsZ.Tracker.factionRec(vkey).vault = 0
        FactionsZ.Tracker.factionRec(vkey).prize = nil
    """)
    ex("clearSent(); cmd(pWes, 'SetWeeklyPrize', { mode = 1, a1 = 100 })")
    check("membro comum nao define premiacao", code() == "not_manager")
    ex("clearSent(); cmd(pVic, 'SetWeeklyPrize', { mode = 1, a1 = 300 })")
    check("sem saldo no cofre nao permite definir", code() == "prize_funds" and ev("lastSent('Result').args.who") == "300"
          and ev("FactionsZ.Tracker.factionRec(vkey).prize") is None)
    ex("clearSent(); cmd(pWes, 'Deposit', { amount = 700 })")
    check("cofre com 700", ev("FactionsZ.Tracker.factionRec(vkey).vault") == 700)
    ex("clearSent(); cmd(pVic, 'SetWeeklyPrize', { mode = 1, a1 = 5000 })")
    check("limite de premio por lugar vem do sandbox", code() == "prize_max" and ev("lastSent('Result').args.who") == "1.000")
    ex("clearSent(); cmd(pVic, 'SetWeeklyPrize', { mode = 3, a1 = 300, a2 = 200 })")
    check("top 3 exige o valor dos 3 lugares", code() == "bad_amount")
    ex("clearSent(); cmd(pVic, 'SetWeeklyPrize', { mode = 3, a1 = 300, a2 = 200, a3 = 100 })")
    check("lider define o top 3 e o valor fica retido",
          code() == "prize_set" and ev("lastSent('Result').args.who") == "600"
          and ev("FactionsZ.Tracker.factionRec(vkey).vault") == 100 and ev("FactionsZ.Tracker.factionRec(vkey).prize.reserved") == 600)
    ex("clearSent(); cmd(pVic, 'BuySlot')")
    check("o saldo livre ainda compra uma vaga", code() == "slot_bought")
    ex("clearSent(); cmd(pVic, 'BuySlot')")
    check("o dinheiro retido nao pode ser gasto em vagas", code() == "not_enough_funds")
    ex("clearSent(); cmd(pWes, 'RequestVault')")
    vi = ev("lastSent('Vault').args")
    check("cofre informa o premio ativo e o dinheiro retido", vi.prize.mode == 3 and vi.prize.reserved == 600 and vi.balance == 0
          and vi.prize.leftS > 6 * 86400 and vi.canPrize is False and vi.prizeMax == 1000)
    ex("clearSent(); cmd(pVic, 'RequestVault')")
    check("o lider pode editar a premiacao", ev("lastSent('Vault').args.canPrize") is True)

    # trocar o premio devolve o que estava retido antes de reter o novo valor
    ex("clearSent(); cmd(pVic, 'SetWeeklyPrize', { mode = 1, a1 = 250 })")
    check("trocar para so o 1o lugar devolve a diferenca ao cofre",
          code() == "prize_set" and ev("FactionsZ.Tracker.factionRec(vkey).vault") == 350
          and ev("FactionsZ.Tracker.factionRec(vkey).prize.reserved") == 250)
    ex("clearSent(); cmd(pVic, 'SetWeeklyPrize', { mode = 3, a1 = 300, a2 = 200, a3 = 100 })")
    check("voltar ao top 3 reaproveita o valor retido", code() == "prize_set" and ev("FactionsZ.Tracker.factionRec(vkey).vault") == 0)

    # contribuicao da semana: so conta depois que o premio foi definido
    ex("pVic.kills = pVic.kills + 100; pWes.kills = pWes.kills + 300; fire('EveryTenMinutes')")
    ex("clearSent(); cmd(pVic, 'RequestVault')")
    wk = ev("lastSent('Vault').args.weekly")
    check("ranking da semana: quem mais contribuiu lidera e mostra o premio do lugar",
          wk[1].name == "wes" and wk[1].pct == 75 and wk[1].prize == 300 and wk[2].name == "vic" and wk[2].pct == 25
          and wk[2].prize == 200)

    # fechamento da semana: paga os vencedores; o lugar sem vencedor volta ao cofre; sem saldo, encerra
    ex("clearSent(); __clock = __clock + 8*86400; RK()")
    check("vencedores recebem o premio para retirar", ev("FactionsZ.Season.pendingCount('wes')") == 1
          and ev("FactionsZ.Season.pendingCount('vic')") == 1 and ev("FactionsZ.Season.pendingCount('liv')") == 0)
    check("o lugar que ninguem ganhou volta ao cofre", ev("FactionsZ.Tracker.factionRec(vkey).vault") == 100)
    check("sem saldo para a proxima semana a premiacao termina", ev("FactionsZ.Tracker.factionRec(vkey).prize") is None)
    check("historico registra o destaque e o fim da premiacao",
          ev("(function() local k = {} for _, e in ipairs(FactionsZ.Tracker.data().history[vkey]) do k[e.kind] = e.who end return tostring(k.weekly_prize) .. '|' .. tostring(k.prize_end) end)()") == "wes|600")
    check("vencedor online e avisado",
          ev("(function() for _, s in ipairs(__sent) do if s.command == 'FactionNotice' and s.to == 'wes' and s.args.kind == 'wprize' and s.args.who == '1:300' then return true end end return false end)()") is True)
    ex("clearSent(); __added = {}; cmd(pWes, 'ClaimPrizes')")
    check("o premio sai em dinheiro do jogo (macos primeiro)", code() == "prizes_claimed" and ev("#__added") == 3 and ev("__added[1]") == "Base.MoneyBundle")
    ex("clearSent(); __added = {}; cmd(pVic, 'ClaimPrizes')")
    check("o 2o lugar recebe o valor dele (200)", ev("#__added") == 2)

    # renovacao automatica quando o cofre aguenta a semana seguinte
    ex("clearSent(); cmd(pWes, 'Deposit', { amount = 1000 })")
    ex("clearSent(); cmd(pVic, 'SetWeeklyPrize', { mode = 1, a1 = 500 })")
    check("premio de 500 definido com o cofre de 1100", code() == "prize_set" and ev("FactionsZ.Tracker.factionRec(vkey).vault") == 600)
    ex("pVic.kills = pVic.kills + 50; fire('EveryTenMinutes')")
    ex("firstWeek = FactionsZ.Tracker.factionRec(vkey).prize.weekTs; __clock = __clock + 8*86400; RK()")
    check("semana fechada: o vencedor leva 500 e o mesmo premio e retido de novo",
          ev("FactionsZ.Season.pendingCount('vic')") == 1 and ev("FactionsZ.Tracker.factionRec(vkey).prize.reserved") == 500
          and ev("FactionsZ.Tracker.factionRec(vkey).vault") == 100
          and ev("FactionsZ.Tracker.factionRec(vkey).prize.weekTs") == ev("firstWeek") + 7 * 86400)
    ex("clearSent(); cmd(pVic, 'SetWeeklyPrize', { mode = 0 })")
    check("remover a premiacao devolve o dinheiro retido ao cofre",
          code() == "prize_off" and ev("FactionsZ.Tracker.factionRec(vkey).prize") is None
          and ev("FactionsZ.Tracker.factionRec(vkey).vault") == 600)
    ex("SandboxVars.FactionsZ.WeeklyPrizeMax = 0; clearSent(); cmd(pVic, 'SetWeeklyPrize', { mode = 1, a1 = 100 })")
    check("com WeeklyPrizeMax = 0 a premiacao fica desligada", code() == "prize_disabled")
    ex("SandboxVars.FactionsZ.WeeklyPrizeMax = 1000; FactionsZ.Season.claim(pVic)")

    print("== cofre: limite desligado ==")
    ex("SandboxVars = { FactionsZ = { SlotLimit = false } }; clearSent(); cmd(pGil, 'BuySlot')")
    check("com o limite desligado nao ha vagas para comprar", code() == "slots_off")
    check("sem limite sempre ha vaga", ev("FactionsZ.Vault.hasRoom(FactionsZ.Roster.read().byKey[gkey2])") is True
          and ev("FactionsZ.Vault.capacity(FactionsZ.Roster.read().byKey[gkey2])") is None)
    ex("pGil._inv:give('Base.Money', 5); clearSent(); cmd(pGil, 'Deposit', { amount = 5 })")
    check("o cofre continua recebendo dinheiro", code() == "deposited")

    print("== admin: premiacao da temporada configurada no jogo ==")
    ex("""
        function getScriptManager()
            return { FindItem = function(self, t) if t == 'Base.Money' or t == 'Base.Axe' then return { t = t } end return nil end }
        end
        pRoot = withInv(mkPlayer('root', 0, 0)); pRoot.getAccessLevel = function() return 'Admin' end
        pMod = withInv(mkPlayer('mod', 0, 0));   pMod.getAccessLevel = function() return 'Moderator' end
        pVic.getAccessLevel = function() return 'None' end
        __players = { pVic, pWes, pGil, pNox, pLiv, pOva, pRoot, pMod }
        SandboxVars = { FactionsZ = { SlotLimit = false } }
    """)
    check("isAdminLevel: so Admin, sem diferenciar maiuscula",
          ev("FactionsZ.isAdminLevel('Admin')") is True and ev("FactionsZ.isAdminLevel('admin')") is True
          and ev("FactionsZ.isAdminLevel('Moderator')") is False and ev("FactionsZ.isAdminLevel(nil)") is False)
    ex("clearSent(); cmd(pVic, 'RequestAdmin')")
    check("jogador comum nao abre a configuracao", code() == "not_admin" and ev("lastSent('Admin')") is None)
    ex("clearSent(); cmd(pMod, 'RequestAdmin')")
    check("moderador tambem nao", code() == "not_admin")
    ex("clearSent(); cmd(pVic, 'SetSeasonConfig', { days = 1, minDays = 0, top = 1, p1 = 'Base.Money:9' })")
    check("comando admin de um jogador comum e barrado no servidor",
          code() == "not_admin" and ev("FactionsZ.Tracker.data().seasonCfg") is None)
    ex("clearSent(); cmd(pVic, 'RequestRanking')")
    check("o ranking so marca isAdmin para admin", ev("lastSent('Ranking').args.isAdmin") is False)
    ex("clearSent(); cmd(pRoot, 'RequestRanking')")
    check("o ranking do admin traz isAdmin", ev("lastSent('Ranking').args.isAdmin") is True)
    ex("clearSent(); cmd(pRoot, 'RequestAdmin')")
    ai = ev("lastSent('Admin').args")
    check("admin recebe a configuracao em vigor (do sandbox, ainda sem personalizar)",
          ai.days == 30 and ai.minDays == 7 and ai.top == 3 and ai.custom is False and ai.prizes[1] == "Base.Money:500")

    ex("clearSent(); cmd(pRoot, 'SetSeasonConfig', { days = 10, minDays = 0, top = 2, p1 = 'Base.Nope:5', p2 = '', p3 = '' })")
    check("item que nao existe no jogo e recusado", code() == "bad_prize" and ev("lastSent('Result').args.who") == "Base.Nope"
          and ev("lastSent('Result').args.hours") == 1)
    ex("clearSent(); cmd(pRoot, 'SetSeasonConfig', { days = 10, minDays = 0, top = 2, p1 = 'Base.Money:5', p2 = 'lixo sem modulo', p3 = '' })")
    check("texto de premio fora do formato e recusado", code() == "bad_prize" and ev("lastSent('Result').args.hours") == 2)
    check("nada foi salvo nas tentativas invalidas", ev("FactionsZ.Tracker.data().seasonCfg") is None)
    ex("clearSent(); cmd(pRoot, 'SetSeasonConfig', { days = 10, minDays = 0, top = 2, p1 = 'Base.Money:50,Base.Axe', p2 = 'Base.Money:20', p3 = '' })")
    check("admin salva a premiacao da temporada", code() == "season_cfg_saved")
    check("a configuracao do admin vale no lugar do sandbox",
          ev("FactionsZ.Season.options().seasonDays") == 10 and ev("FactionsZ.Season.options().topFactions") == 2
          and ev("FactionsZ.Season.options().prizes[1]") == "Base.Money:50,Base.Axe" and ev("FactionsZ.Season.options().prizes[3]") == "")
    check("o admin recebe a configuracao atualizada", ev("lastSent('Admin').args.custom") is True and ev("lastSent('Admin').args.days") == 10)
    ex("clearSent(); cmd(pRoot, 'SetSeasonConfig', { days = 999, minDays = -5, top = 9, p1 = '', p2 = '', p3 = '' })")
    check("valores fora da faixa sao corrigidos", ev("FactionsZ.Season.options().seasonDays") == 365
          and ev("FactionsZ.Season.options().minMemberDays") == 0 and ev("FactionsZ.Season.options().topFactions") == 3)
    ex("cmd(pRoot, 'SetSeasonConfig', { days = 10, minDays = 0, top = 2, p1 = 'Base.Money:50,Base.Axe', p2 = 'Base.Money:20', p3 = '' })")

    # encerrar na mao paga com o premio configurado
    ex("""
        pVic.kills = pVic.kills + 25; fire('EveryTenMinutes')
        FactionsZ.Tracker.data().prizes = {}
        seasonBefore = FactionsZ.Tracker.data().season.n
    """)
    ex("clearSent(); cmd(pVic, 'EndSeasonNow')")
    check("so admin encerra a temporada", code() == "not_admin")
    ex("clearSent(); cmd(pRoot, 'EndSeasonNow')")
    check("admin encerra a temporada na mao", code() == "season_ended_now"
          and ev("FactionsZ.Tracker.data().season.n") == ev("seasonBefore") + 1)
    check("o premio pago e o que o admin configurou",
          ev("(function() for _, list in pairs(FactionsZ.Tracker.data().prizes) do for _, p in ipairs(list) do if p.items == 'Base.Money:50,Base.Axe' then return true end end end return false end)()") is True)
    ex("clearSent(); cmd(pRoot, 'SetSeasonConfig', { reset = true })")
    check("admin volta ao padrao do sandbox", code() == "season_cfg_reset" and ev("FactionsZ.Tracker.data().seasonCfg") is None
          and ev("FactionsZ.Season.options().seasonDays") == 30)
    ex("SandboxVars = { FactionsZ = { SlotLimit = false, SeasonDays = 0 } }; clearSent(); cmd(pRoot, 'EndSeasonNow')")
    check("sem temporadas nao ha o que encerrar", code() == "season_off")
    ex("SandboxVars = { FactionsZ = { SlotLimit = false } }")

    print("== premios em dinheiro vao para a conta do banco (Survivor Shop) ==")
    check("dinheiro do premio nao tem o teto de 100 unidades (500 paga 500)",
          ev("(FactionsZ.splitPrize('Base.Money:500'))") == 500)
    check("maco de dinheiro vale o que o sandbox diz (2 macos = 200)",
          ev("(FactionsZ.splitPrize('Base.MoneyBundle:2'))") == 200)
    check("itens que nao sao dinheiro continuam com o teto de 100",
          ev("select(2, FactionsZ.splitPrize('Base.Money:5,Base.Axe:300'))[1].amount") == 100
          and ev("#select(2, FactionsZ.splitPrize('Base.Money:5,Base.Axe:300'))") == 1)
    ex("""
        SandboxVars = { FactionsZ = { SlotLimit = false, SeasonDays = 10 } }
        __credits = {}; __ledger = {}; __notified = {}; __registered = 0; __creditFails = false
        SurvivorShop = {
            getAccountKey = function(p) return 'steam:' .. p.name end,
            ServerBridge = {
                creditBalanceForKey = function(key, amount)
                    if __creditFails then return nil end
                    table.insert(__credits, { key = key, amount = amount }); return 9999
                end,
                addLedgerEntryForKey = function(key, data) table.insert(__ledger, { key = key, data = data }) end,
                registerPlayerAccount = function(p) __registered = __registered + 1 end,
                notifyBankAccount = function(key) table.insert(__notified, key) end,
            },
        }
        function queueTest()
            FactionsZ.Tracker.data().prizes.ivo = {
                { n = 5, pos = 1, items = 'Base.Money:500,Base.MoneyBundle:2,Base.Axe', ts = __clock },
                { kind = 'weekly', pos = 2, cash = 300, fname = 'Guardioes', ts = __clock },
            }
        end
        queueTest()
        clearSent(); cmd(pIvo, 'RequestRanking')
    """)
    info = ev("lastSent('Ranking').args.prizeInfo")
    check("o ranking resume o que esta esperando (2 premios, 1000 em dinheiro, para o banco, 1 machado)",
          info is not None and info.count == 2 and info.money == 1000 and info.bank is True
          and info["items"][1].item == "Base.Axe" and info["items"][1].amount == 1)
    check("a temporada avisa o cliente que o dinheiro vai para o banco", ev("lastSent('Ranking').args.season.bank") is True)
    ex("clearSent(); __added = {}; cmd(pIvo, 'ClaimPrizes')")
    check("resgate com banco responde com o valor depositado",
          code() == "prizes_claimed_bank" and ev("lastSent('Result').args.who") == 1000 and ev("lastSent('Result').args.count") == 2)
    check("dinheiro creditado na conta do jogador (700 da temporada + 300 da semana)",
          ev("#__credits") == 2 and ev("__credits[1].amount") == 700 and ev("__credits[2].amount") == 300
          and ev("__credits[1].key") == "steam:ivo")
    check("cada premio vira uma linha no extrato do banco",
          ev("#__ledger") == 2 and ev("__ledger[1].data.kind") == "transfer_in" and ev("__ledger[1].data.amount") == 700
          and "temporada 5" in ev("__ledger[1].data.note") and "semanal" in ev("__ledger[2].data.note"))
    check("so os itens que nao sao dinheiro vao para o inventario", ev("#__added") == 1 and ev("__added[1]") == "Base.Axe")
    check("o banco do jogador e atualizado", ev("#__notified") == 1 and ev("__registered") >= 1)
    check("depois do resgate nao sobra premio", ev("FactionsZ.Season.pendingCount('ivo')") == 0)

    ex("queueTest(); __creditFails = true; __credits = {}; clearSent(); __added = {}; cmd(pIvo, 'ClaimPrizes')")
    check("se o banco recusar, o dinheiro vem em notas (nada se perde)",
          code() == "prizes_claimed" and ev("#__credits") == 0
          and ev("(function() local n = 0 for _, t in ipairs(__added) do if t == 'Base.MoneyBundle' then n = n + 1 end end return n end)()") == 10)
    ex("__creditFails = false")

    ex("queueTest(); SandboxVars.FactionsZ.PrizesToBank = false; __credits = {}; clearSent(); __added = {}; cmd(pIvo, 'ClaimPrizes')")
    check("com PrizesToBank desligado o dinheiro vem em notas", code() == "prizes_claimed" and ev("#__credits") == 0
          and ev("#__added") == 11)
    ex("clearSent(); queueTest(); cmd(pIvo, 'RequestRanking')")
    check("desligado, o resumo diz que o dinheiro nao vai para o banco", ev("lastSent('Ranking').args.prizeInfo.bank") is False)

    ex("SurvivorShop = nil; SandboxVars.FactionsZ.PrizesToBank = true; __credits = {}; clearSent(); __added = {}; cmd(pIvo, 'ClaimPrizes')")
    check("sem o Survivor Shop o dinheiro vem em notas", code() == "prizes_claimed" and ev("#__added") == 11)
    ex("SandboxVars = { FactionsZ = { SlotLimit = false } }")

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
