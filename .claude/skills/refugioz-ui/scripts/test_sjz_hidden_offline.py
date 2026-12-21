#!/usr/bin/env python3
"""Teste offline das habilidades ocultas do Lifestyle (Yoga, Invencao, Ping-pong) no diario.

Multiplayer simulado: servidor e cliente REAIS do SurvivalJournalZ com modData SEPARADO, mensagens
copiadas, e o HSMng.lua REAL do Lifestyle no cliente. Reaproveita o ambiente do
test_sjz_overwrite_offline (tudo antes do primeiro caso).

Requisitos: pip install lupa pillow. Uso: python test_sjz_hidden_offline.py [--game DIR]
"""
import pathlib
import sys

HERE = pathlib.Path(__file__).parent
src = (HERE / "test_sjz_overwrite_offline.py").read_text(encoding="utf-8")
exec(compile(src.split("# 1) sem perda, sem aviso")[0], "sjz_overwrite_setup", "exec"))

HSMNG = (ARGS.game.parents[1] / "workshop/content/108600/3403870858/mods/Lifestyle/common/media/lua/client/Helper/HSMng.lua")
if not HSMNG.exists():
    print("Lifestyle nao instalado; teste pulado.")
    sys.exit(0)

lua.execute(f'''
SandboxVars.SurvivalJournalZ.ExpertRecoveryPercent = 80
SandboxVars.SurvivalJournalZ.ExpertMaxRecoveries = 0
table.insert(__mods, "\\\\LifestyleHobbies")
HaloTextHelper.addTextWithArrow = function() end
getSoundManager = function() return {{ playUISound = function() end }} end
LSSync = {{ updateClientData = function() end }}
dofile("{HSMNG.as_posix()}")
__ups = {{}}
HiddenSkills.onLvlUp_Inventing = function(_, level) table.insert(__ups, level) end
''')
lua.execute('''
local side = "client"
function isClient() return side == "client" end
function isServer() return side == "server" end
local function on(where, f) local old = side; side = where; f(); side = old end
-- so o que a rede aceita
local function copy(v)
  local t = type(v)
  if t == "table" then local r = {}; for k, x in pairs(v) do r[k] = copy(x) end; return r end
  if t == "function" or t == "userdata" then __badpacket = true; return nil end
  return v
end
SJZ = SurvivalJournalZ
function getOnlinePlayers() return { size = function() return 1 end, get = function() return __srv end } end
function sendClientCommand(_, module, command, args)
  args = copy(args)
  on("server", function()
    if module == "LS" then for k, v in pairs(args[1]) do __srv.md[k] = v end
    else SJZ.Server.onClientCommand(module, command, __srv, args) end
  end)
end
function sendServerCommand(_, module, command, args)
  __lastState = command == "state" and args or __lastState
  if command == "state" then for _, r in ipairs(args.skills or {}) do r.perk = nil end end
  args = copy(args)
  on("client", function() C.onServerCommand(module, command, args) end)
end
function __life(d)
  __srv = __newPlayer(d); __cli = __newPlayer(d)
  local none = function() end
  __srv.learnRecipe = none
  on("server", function()
    SJZ.Server.getLedger().pendingNewLife["account:alek"] = true
    SJZ.Server.ensureCharacter(__srv)
  end)
end
function __run(kind)
  if kind == "record" then C.beginRecord(4242) else C.beginRecover(4242) end
  if #__actions > 0 then __finish(); return true end
  return false
end
function __hs(p, n) local e = p.md.LSHiddenSkills and p.md.LSHiddenSkills[n]; return e and (e[1] .. "/" .. e[2] .. "/" .. e[3]) or "-" end
''')
E = lua.eval

# grava: Yoga 6 (XP so no cliente, servidor desatualizado), Invencao 10, Ping-pong 0
lua.execute('__life(1); __cli.md.LSHiddenSkills = { Yoga = {6,150,1750}, Inventing = {10,0,9000}, PingPong = {0,0,100} }')
check(E('__run("record")'), f"nao gravou: {halo()}")
get = lambda n: E(f'(function() for _, j in pairs(__ledger.journals) do return j.skills["LSHidden_{n}"] and j.skills["LSHidden_{n}"].actual end end)()')
check(get("Yoga") == 4000, f"Yoga gravada: {get('Yoga')}")
check(get("Inventing") == 21600, f"Invencao gravada: {get('Inventing')}")
check(get("PingPong") is None, "Ping-pong zerado nao deveria entrar")
print("1) grava o valor atual do cliente")

# morre, le com 80%
lua.execute("__life(2)")
lua.execute("C.requestState(4242)")
names = sorted(E("__lastState.skills[%d].name" % i) for i in range(1, E("#__lastState.skills") + 1))
check(names == ["Invenção", "Yoga"], f"nomes na janela: {names}")
check(E('__run("recover")'), f"nao leu: {halo()}")
# 3200 = nivel 5 (2600) + 600; 17280 = nivel 9 (12600) + 4680
for who in ("__srv", "__cli"):
    check(E(f'__hs({who}, "Yoga")') == "5/600/1250", f"{who} Yoga")
    check(E(f'__hs({who}, "Inventing")') == "9/4680/9000", f"{who} Inventing")
check(E("#__ups == 1 and __ups[1] == 9"), "passo de nivel do Lifestyle deveria rodar uma vez")
check(not E("__badpacket"), "pacote com funcao/objeto")
print("2) le 80%, servidor e cliente iguais, passo de nivel do Lifestyle chamado")

# o Lifestyle segue contando a partir dali
lua.execute('HiddenSkills.addXP(__cli, "Yoga", 700)')
check(E('__hs(__cli, "Yoga")') == "6/50/1750", "Lifestyle nao continuou do valor recuperado")
print("3) o Lifestyle continua do valor recuperado")

# personagem novo com mais que o diario nao perde nada
lua.execute('__life(3); __cli.md.LSHiddenSkills = { Yoga = {8,10,4000}, Inventing = {0,40,100} }')
check(E('__run("recover")'), f"terceira vida nao leu: {halo()}")
check(E('__hs(__cli, "Yoga")') == "8/10/4000" and E('__hs(__cli, "Inventing")') == "9/4680/9000", "leitura nunca pode baixar nem somar por cima")
print("4) nunca baixa o que o personagem ja tem")

# gravar por cima avisa
lua.execute('__life(4); __cli.md.LSHiddenSkills = { Yoga = {1,0,250} }')
lua.execute("C.beginRecord(4242)")
check(E(f"{D} ~= nil") and E("#__actions") == 0, "perder niveis ocultos deveria avisar")
print("5) aviso de gravar por cima cobre as ocultas")

if failures:
    print(f"\n{len(failures)} FALHA(S)")
    for f in failures:
        print(" -", f)
    sys.exit(1)
print("\nTodos os testes das habilidades ocultas passaram.")
