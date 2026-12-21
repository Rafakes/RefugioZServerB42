#!/usr/bin/env python3
"""Teste offline do RZ_Agenda (agenda de eventos dos jogadores).

Parte A - SERVIDOR (Lua real de Shared.lua + Server.lua num motor proprio, sem `next`):
  criar valido/invalido, limite de ativos, intervalo, admin sem limite, evento de faccao (sem faccao,
  quem ve), Vou/Talvez/Nao vou com o NOME na lista "going", dono nao sai, vagas cheias, cancelar
  (permissao, aviso a quem ia), Oficial so admin, avisos 30/5 min uma vez so, anuncio de inicio,
  limpeza depois de KeepEndedHours, texto limpo.
Parte B - CLIENTE sobre o motor de UI do kit (test_kit_offline):
  icone na barra do HUD (RZUI.HudDock, id rzagenda) com selo de hoje, janela com 4 abas, calendario
  (clicar no dia), lista de proximos, detalhe com os nomes de quem vai, botao Vou envia rsvp,
  formulario (motivo enquanto falta titulo/ponto, Minha posicao, Criar envia create), eventos
  oficiais do REFZ07_EVE na agenda, Ver no mapa abre o mapa no ponto, escolher ponto no mapa,
  aba Calendario do REFZ07_EVE abre a Agenda; previas PNG com o texto PT-BR.

Requisitos: pip install lupa pillow. Uso: python test_rzagenda_offline.py [--out DIR]
"""
import argparse
import json
import pathlib
import re
import sys
import tempfile

import lupa

import test_kit_offline as K

check, failures = K.check, K.failures
AG = K.REPO / "Contents" / "mods" / "RZ_Agenda" / "42"
AG_LUA = AG / "media" / "lua"
TR = AG_LUA / "shared" / "Translate"

# =============================================================================================
# Parte A - servidor
# =============================================================================================
S = lupa.LuaRuntime(unpack_returned_tuples=True)
S.execute(f'''
next = nil   -- Kahlua nao tem next(): o codigo do mod tem de usar pairs
package.path = "{(AG_LUA / "shared").as_posix()}/?.lua;{(AG_LUA / "server").as_posix()}/?.lua;" .. package.path
__now = 1800000000
local realTime = os.time
os.time = function(t) if t then return realTime(t) end return __now end
function isClient() return false end
function isServer() return true end
SandboxVars = {{ RZAgenda = {{ MaxActivePerPlayer = 2, MaxDaysAhead = 30, CreateCooldownMinutes = 10,
                               KeepEndedHours = 24, AnnounceStart = true }} }}
__md = {{}}
ModData = {{ getOrCreate = function(k) __md[k] = __md[k] or {{}}; return __md[k] end }}
__h = {{}}
Events = setmetatable({{}}, {{ __index = function(t, k) local e = {{ Add = function(f) __h[k] = f end }}; rawset(t, k, e); return e end }})
function triggerEvent() end
__players = {{}}
function mkPlayer(name, faction, admin)
  local p = {{ name = name, faction = faction, admin = admin }}
  function p:getUsername() return self.name end
  function p:isAccessLevel(l) return self.admin == true and l == "Admin" end
  __players[#__players + 1] = p
  return p
end
function getOnlinePlayers()
  return {{ size = function() return #__players end, get = function(_, i) return __players[i + 1] end }}
end
Faction = {{ getPlayerFaction = function(p)
  if type(p) ~= "table" or not p.faction then return nil end
  local f = p.faction
  return {{ getName = function() return f end }}
end }}
__out = {{}}
function sendServerCommand(p, mod, cmd, args) __out[#__out + 1] = {{ to = p.name, cmd = cmd, args = args }} end
function cmd(p, c, args) __h.OnClientCommand("RZAgenda", c, p, args or {{}}) end
function clearOut() __out = {{}} end
function lastResult(name)
  for i = #__out, 1, -1 do local o = __out[i]
    if o.cmd == "result" and (name == nil or o.to == name) then return o.args end end
end
function count(cmdName, name, id)
  local n = 0
  for _, o in ipairs(__out) do
    if o.cmd == cmdName and (name == nil or o.to == name) and (id == nil or o.args.id == id) then n = n + 1 end
  end
  return n
end
function lastSnap(name)
  for i = #__out, 1, -1 do local o = __out[i]
    if o.cmd == "snapshot" and o.to == name then return o.args end end
end
function evById(snap, id) for _, e in ipairs(snap.events) do if e.id == id then return e end end end
function names(list) return table.concat(list, ",") end
require "RZAgenda/Server"
ana = mkPlayer("Ana", "Lobos", false)
bia = mkPlayer("bia", nil, false)
caio = mkPlayer("Caio", "Ursos", false)
adm = mkPlayer("Admin1", nil, true)
function base(over)
  local a = {{ title = "Feira no posto", place = "Posto Muldraugh", desc = "Tragam\\tcomida", type = "comercio",
              start = __now + 3600, dur = 60, x = 10600, y = 9700, z = 0, vis = "all", slots = 0 }}
  for k, v in pairs(over or {{}}) do a[k] = v end
  return a
end
''')

sv = S.eval


def res(name):
    r = sv(f'lastResult("{name}")')
    return (r["ok"], r["key"]) if r else (None, None)


# 1) criar valido
S.execute('clearOut(); cmd(ana, "create", base())')
check(res("Ana") == (True, "Ok_Created"), f"criar valido: {res('Ana')}")
check(sv('__md.RZAgenda.events.e1 ~= nil'), "evento e1 nao foi salvo")
check(sv('count("snapshot")') == 4, "criar deveria mandar snapshot a todos os 4 online")
check(sv('names(evById(lastSnap("bia"), "e1").going)') == "Ana", "dono deveria estar na lista de quem vai")
check(sv('__md.RZAgenda.events.e1.desc') == "Tragam comida", "descricao com caractere de controle nao foi limpa")
print("A1) criar: salvo, dono vai, snapshot a todos, texto limpo")

# 2) invalidos
for over, key in (('{ title = "ab" }', "Err_Title"), (f'{{ start = __now + 60 }}', "Err_TooSoon"),
                  ('{ start = __now + 31 * 86400 }', "Err_TooFar"), ('{ type = "oficial" }', "Err_Type"),
                  ('{ x = "nada" }', "Err_Place"), ('{ dur = 5 }', "Err_Duration"), ('{ slots = 7 }', "Err_Invalid")):
    S.execute(f'clearOut(); cmd(caio, "create", base({over}))')
    check(res("Caio") == (False, key), f"{over} deveria dar {key}: {res('Caio')}")
print("A2) pedidos invalidos recusados com o motivo certo")

# 3) intervalo, limite, admin
S.execute('clearOut(); cmd(ana, "create", base({ title = "Outra" }))')
check(res("Ana")[1] == "Err_Cooldown", f"intervalo de criacao: {res('Ana')}")
S.execute('__now = __now + 11 * 60; clearOut(); cmd(ana, "create", base({ title = "Segunda" }))')
check(res("Ana") == (True, "Ok_Created"), f"segundo evento apos o intervalo: {res('Ana')}")
S.execute('__now = __now + 11 * 60; clearOut(); cmd(ana, "create", base({ title = "Terceira" }))')
check(res("Ana")[1] == "Err_MaxActive", f"limite de 2 ativos: {res('Ana')}")
S.execute('clearOut(); for i = 1, 3 do cmd(adm, "create", base({ title = "Adm " .. i })) end')
check(sv('count("result", "Admin1")') == 3 and res("Admin1")[0], "admin deveria criar sem limite e sem intervalo")
print("A3) intervalo, limite de ativos e admin sem limite")

# 4) faccao
S.execute('clearOut(); cmd(bia, "create", base({ vis = "faction" }))')
check(res("bia")[1] == "Err_NoFaction", "sem faccao nao cria evento de faccao")
S.execute('clearOut(); cmd(caio, "create", base({ title = "Reuniao dos Ursos", vis = "faction" }))')
fid = sv('(function() for id, e in pairs(__md.RZAgenda.events) do if e.title == "Reuniao dos Ursos" then return id end end end)()')
check(fid is not None, "evento de faccao nao criado")
check(sv(f'evById(lastSnap("Ana"), "{fid}") == nil'), "Ana (outra faccao) nao deveria ver o evento dos Ursos")
check(sv(f'evById(lastSnap("Caio"), "{fid}") ~= nil') and sv(f'evById(lastSnap("Admin1"), "{fid}") ~= nil'),
      "dono e admin deveriam ver o evento de faccao")
S.execute(f'clearOut(); cmd(ana, "rsvp", {{ id = "{fid}", status = "going" }})')
check(res("Ana")[1] == "Err_NotFound", "quem nao ve o evento nao confirma")
print("A4) evento de faccao: so a faccao, o dono e admin veem")

# 5) participacao
S.execute('clearOut(); cmd(bia, "rsvp", { id = "e1", status = "going" }); cmd(caio, "rsvp", { id = "e1", status = "maybe" })')
e1 = sv('evById(lastSnap("Admin1"), "e1")')
check(sv('names(evById(lastSnap("Admin1"), "e1").going)') == "Ana,bia", "quem confirmou deveria aparecer pelo nome, A-Z")
check(sv('names(evById(lastSnap("Admin1"), "e1").maybe)') == "Caio", "Talvez deveria listar Caio")
S.execute('cmd(caio, "rsvp", { id = "e1", status = "going" })')
check(sv('names(evById(lastSnap("Ana"), "e1").going)') == "Ana,bia,Caio" and sv('#evById(lastSnap("Ana"), "e1").maybe') == 0,
      "Talvez -> Vou deveria mover o nome")
S.execute('cmd(caio, "rsvp", { id = "e1", status = "none" })')
check(sv('names(evById(lastSnap("Ana"), "e1").going)') == "Ana,bia", "Nao vou deveria tirar o nome")
S.execute('clearOut(); cmd(ana, "rsvp", { id = "e1", status = "none" })')
check(res("Ana")[1] == "Err_OwnerStays", "dono nao sai da lista")
S.execute('__now = __now + 11 * 60; clearOut(); cmd(bia, "create", base({ title = "Corrida 2 vagas", type = "corrida", slots = 2 }))')
rid = sv('(function() for id, e in pairs(__md.RZAgenda.events) do if e.title == "Corrida 2 vagas" then return id end end end)()')
S.execute(f'cmd(ana, "rsvp", {{ id = "{rid}", status = "going" }}); clearOut(); cmd(caio, "rsvp", {{ id = "{rid}", status = "going" }})')
check(res("Caio")[1] == "Err_Full", "vagas cheias deveria recusar")
print("A5) Vou/Talvez/Nao vou com nomes; dono fica; vagas cheias")

# 6) cancelar / oficial
S.execute('clearOut(); cmd(caio, "cancel", { id = "e1" })')
check(res("Caio")[1] == "Err_NoPermission", "so o dono cancela")
S.execute('clearOut(); cmd(caio, "setOfficial", { id = "e1", on = true })')
check(res("Caio")[1] == "Err_NoPermission", "so admin marca oficial")
S.execute('clearOut(); cmd(adm, "setOfficial", { id = "e1", on = true })')
check(sv('evById(lastSnap("bia"), "e1").official') is True, "admin marca oficial")
S.execute('clearOut(); cmd(ana, "cancel", { id = "e1" })')
check(res("Ana") == (True, "Ok_Cancelled") and sv('__md.RZAgenda.events.e1 == nil'), "dono cancela")
check(res("bia") == (False, "Info_CancelledFor"), "quem ia deveria ser avisado do cancelamento")
print("A6) cancelar (dono/admin) avisa quem ia; Oficial so admin")

# 7) avisos e limpeza
S.execute(f'''
  clearOut()
  local e = __md.RZAgenda.events["{rid}"]
  local id = e.id
  __now = e.start - 29 * 60; RZAgenda.Server.tick(__now)
  r30 = count("remind", nil, id); __now = e.start - 28 * 60; RZAgenda.Server.tick(__now); r30b = count("remind", nil, id)
  __now = e.start - 4 * 60; RZAgenda.Server.tick(__now); r5 = count("remind", nil, id)
  __now = e.start + 30; RZAgenda.Server.tick(__now); st = count("started", nil, id)
  RZAgenda.Server.tick(__now); st2 = count("started", nil, id)
  __now = e.start + e.dur * 60 + 25 * 3600; RZAgenda.Server.tick(__now)
''')
check(sv("r30") == 2 and sv("r30b") == 2, f"aviso de 30 min a bia e Ana, uma vez: {sv('r30')}/{sv('r30b')}")
check(sv("r5") == 4, f"aviso de 5 min: {sv('r5')}")
check(sv("st") >= 2 and sv("st") == sv("st2"), "anuncio de inicio uma vez so")
check(sv(f'__md.RZAgenda.events["{rid}"] == nil'), "evento encerrado ha mais de 24 h deveria sumir")
print("A7) avisos 30/5 min uma vez, inicio anunciado, limpeza")

# 8) validate puro: textos longos cortados
long = sv('RZAgenda.validate(base({ title = string.rep("x", 90), place = string.rep("y", 90) }), __now, RZAgenda.config())')[0]
check(len(long["title"]) == 40 and len(long["place"]) == 40, "titulo/local acima do limite deveriam ser cortados")
print("A8) textos cortados no limite")

# =============================================================================================
# Parte B - cliente sobre o kit
# =============================================================================================
lua = K.lua
lua.execute(f'''
package.path = "{(AG_LUA / "shared").as_posix()}/?.lua;{(AG_LUA / "client").as_posix()}/?.lua;" .. package.path
package.loaded["ISUI/ISTextEntryBox"] = true
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(t, x, y, w, h) local o = ISPanel.new(self, x, y, w, h); o.text = t or ""; return o end
function ISTextEntryBox:getText() return self.text end
function ISTextEntryBox:setText(t) self.text = t end
function ISTextEntryBox:setMaxTextLength(n) self.maxLen = n end
function ISTextEntryBox:instantiate() end
package.loaded["ISUI/ISModalDialog"] = true
ISModalDialog = ISPanel:derive("ISModalDialog")
function ISModalDialog:new(x, y, w, h, text, yesno, target, onclick)
  local o = ISPanel.new(self, x, y, w, h); o.target, o.onclick, o.text = target, onclick, text; __lastModal = o; return o
end
function ISCollapsableWindow:close() self:setVisible(false) end
function ISButton:setEnable(b) self.enable = b end
package.loaded["ISUI/Maps/ISWorldMap"] = true
ISWorldMap = ISPanel:derive("ISWorldMap")
function ISWorldMap.IsAllowed() return true end
__mapShown = nil
function ISWorldMap:render() end
function ISWorldMap:onMouseUp() self.dragging = false; return true end
function ISWorldMap:onRightMouseDown() return true end
function ISWorldMap:onRightMouseUp() return true end
function ISWorldMap:close() self:setVisible(false); __mapClosed = (__mapClosed or 0) + 1 end
function ISWorldMap.ShowWorldMap(pn, x, y, z)
  __mapShown = {{ x = x, y = y }}
  ISWorldMap_instance = ISWorldMap_instance or ISWorldMap:new(0, 0, 1600, 900)
  ISWorldMap_instance.mapAPI = {{
    uiToWorldX = function(_, ux, uy) return 10000 + ux end, uiToWorldY = function(_, ux, uy) return 9000 + uy end,
    worldToUIX = function(_, wx, wy) return wx - 10000 end, worldToUIY = function(_, wx, wy) return wy - 9000 end }}
  ISWorldMap_instance:setVisible(true)
end
__evh = {{}}
local function ev(name) return {{ Add = function(f) __evh[name] = f end, Remove = function() end }} end
for _, n in ipairs({{ "OnServerCommand", "OnCreatePlayer", "OnTick", "OnGameStart" }}) do Events[n] = ev(n) end
__sent = {{}}
function isClient() return true end
function isServer() return false end
__pmd = {{}}
__player = {{ getUsername = function() return "bia" end, getX = function() return 10601.6 end, getY = function() return 9702.2 end,
             getZ = function() return 0 end, getModData = function() return __pmd end }}
function getPlayer() return __player end
function getSpecificPlayer() return __player end
function sendClientCommand(p, mod, c, args) table.insert(__sent, {{ mod = mod, command = c, args = args }}) end
function getSoundManager() return {{ playUISound = function() end }} end
''')
lua.execute('require "RZAgenda/Client"; require "RZAgenda/Window"; require "RZAgenda/MapLayer"')
check(lua.eval("RZAgenda_Window ~= nil and RZAgenda.Map ~= nil"), "janela/mapa nao carregaram sobre o kit")

lua.execute('__evh.OnCreatePlayer(0)')
check(lua.eval("RZUI.HudDock.items.rzagenda ~= nil"), "icone nao entrou na barra de icones do HUD")
check(lua.eval("RZUI.HudDock.items.rzagenda.icon") == "calendar", "icone da barra deveria ser o calendario do kit")
print("B1) icone 'calendar' registrado na barra do HUD (RZUI.HudDock)")


def sent(command=None):
    n = lua.eval("#__sent")
    return [lua.eval(f"__sent[{i}].command") for i in range(1, n + 1)
            if command is None or lua.eval(f"__sent[{i}].command") == command]


def snapshot(admin=False):
    lua.execute(f'''
      local now = os.time()
      local t = os.date("*t", now)
      local today20 = os.time({{ year = t.year, month = t.month, day = t.day, hour = 23, min = 30 }})
      if today20 <= now + 600 then today20 = now + 1800 end
      __evh.OnServerCommand("RZAgenda", "snapshot", {{
        now = now,
        events = {{
          {{ id = "e1", title = "Feira no posto", place = "Posto Muldraugh", desc = "Tragam comida enlatada e municao para trocar.",
            type = "comercio", start = today20, dur = 90, x = 10600, y = 9700, z = 0, vis = "all", slots = 10,
            owner = "Ana", official = false, going = {{ "Ana", "Caio", "Duda", "Edu" }}, maybe = {{ "Fabi" }} }},
          {{ id = "e2", title = "Corrida ate Louisville", place = "Ponte", desc = "", type = "corrida",
            start = now + 3 * 86400, dur = 120, x = 11000, y = 9100, z = 0, vis = "all", slots = 2,
            owner = "bia", official = true, going = {{ "bia", "Ana" }}, maybe = {{}} }},
          {{ id = "e3", title = "Reuniao dos Lobos", place = "", desc = "", type = "encontro",
            start = now + 600, dur = 60, x = 10650, y = 9750, z = 0, vis = "faction", slots = 0,
            owner = "Gui", official = false, going = {{ "Gui", "bia" }}, maybe = {{}} }},
        }},
        me = {{ username = "bia", admin = {str(admin).lower()}, hasFaction = true, active = 1, maxActive = 3,
               maxDays = 30, cooldownLeft = 0 }},
      }})
    ''')


snapshot()
check(lua.eval("RZAgenda.Client.todayCount()") >= 1, "selo deveria contar o evento de hoje")
check(lua.eval("RZAgenda.Client.attention()") is True, "evento em que vou comeca em 10 min: ponto de atencao")
print("B2) snapshot: selo com os eventos de hoje e ponto de atencao")

W = "RZAgenda_Window.instance"
lua.execute("__sent = {}; RZAgenda.openWindow()")
check(lua.eval(f"{W} ~= nil and {W}:getIsVisible()"), "janela nao abriu")
check("sync" in sent(), "abrir deveria pedir a agenda")
check(lua.eval(f"#{W}.tabBar.tabs") == 4, "deveriam ser 4 abas")


def frame():
    K.ops.clear()
    lua.execute(f"__frame({W})")
    return list(K.ops)


def texts(o):
    return [x[1] for x in o if x[0] == "text"]


def click_btn(name):
    lua.execute(f"local b = {W}.{name}; if b.enable ~= false then b.onclick(b.target, b) end")


o = frame()
check(any("Feira no posto" in t for t in texts(o)), "calendario deveria mostrar o evento de hoje na grade")
hit = lua.eval(f"{W}.calHits[2]")
lua.execute(f"{W}:onMouseDown({hit['x']} + 4, {hit['y']} + 4)")
check(lua.eval(f"{W}.selectedDate") == hit["key"], "clicar no dia deveria seleciona-lo")
lua.execute(f"{W}:goToday()")
check(lua.eval(f"#{W}.dayList.items") >= 1, "lista do dia de hoje deveria ter o evento")
print("B3) calendario: evento na grade, clicar no dia, lista do dia")

lua.execute(f'{W}.tabBar:setActive("upcoming")')
check(lua.eval(f"{W}.activeTab") == "upcoming" and lua.eval(f"#{W}.mainList.items") == 3, "proximos deveria listar 3")
lua.execute(f'{W}:selectEvent("e1")')
o = frame()
tx = " | ".join(texts(o))
for name in ("Ana", "Caio", "Duda", "Edu", "Fabi"):
    check(name in tx, f"detalhe deveria mostrar {name} nas listas Vao/Talvez")
check(lua.eval(f"{W}.goBtn:getIsVisible()") and lua.eval(f"{W}.goBtn.enable") is True, "Vou deveria estar habilitado")
lua.execute("__sent = {}")
click_btn("goBtn")
check(sent("rsvp") == ["rsvp"] and lua.eval("__sent[1].args.status") == "going", "Vou deveria enviar rsvp going")
print("B4) detalhe lista os nomes de quem vai e de quem talvez; Vou envia rsvp")

lua.execute(f'{W}:selectEvent("e2")')
frame()
check(lua.eval(f"{W}.cancelBtn:getIsVisible()"), "dono deveria ver Cancelar evento")
check(lua.eval(f"{W}.noBtn.enable") is False, "dono nao pode marcar Nao vou")
check(not lua.eval(f"{W}.officialBtn:getIsVisible()"), "botoes de admin escondidos para quem nao e admin")
lua.execute("__mapShown = nil")
click_btn("mapBtn")
check(lua.eval("__mapShown and __mapShown.x") == 11000, "Ver no mapa deveria abrir o mapa no ponto do evento")
lua.execute("ISWorldMap_instance:close()")
print("B5) dono: Cancelar; Ver no mapa centra no ponto")

# REFZ07_EVE oficial
lua.execute('''
REFZ07_EVE = { parseIso8601 = function(s)
  local y, mo, d, h, mi = tostring(s):match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+)")
  if not y then return nil end
  return os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi) })
end }
local t = os.date("*t", os.time() + 86400)
REFZ07_EVE.Events = { { id = "xp", kind = "evento", title = "EVENTO XP DOBRO", description = "XP em dobro.",
  startsAt = string.format("%04d-%02d-%02dT00:00:00", t.year, t.month, t.day),
  endsAt = string.format("%04d-%02d-%02dT23:59:00", t.year, t.month, t.day), location = "TODO O MAPA" } }
''')
check(lua.eval('RZAgenda.Client.find("srv:xp") ~= nil and RZAgenda.Client.find("srv:xp").official'),
      "evento oficial do REFZ07_EVE deveria entrar na agenda")
lua.execute(f'{W}:onData(); {W}:selectEvent("srv:xp")')
frame()
check(not lua.eval(f"{W}.goBtn:getIsVisible()"), "evento oficial do servidor e so leitura (sem Vou)")
print("B6) eventos oficiais do REFZ07_EVE na agenda, so leitura")

# formulario
lua.execute(f'{W}.tabBar:setActive("create")')
check(lua.eval(f"{W}.createBtn.enable") is False, "sem titulo Criar deveria estar desabilitado")
check(lua.eval(f"{W}:formProblem()") == "UI_RZAgenda_Err_Title", "motivo deveria ser o titulo")
lua.execute(f'{W}.titleEntry:setText("Mutirao da muralha")')
check(lua.eval(f"{W}:formProblem()") == "UI_RZAgenda_Err_Place", "sem ponto o motivo deveria ser o ponto")
click_btn("hereBtn")
check(lua.eval(f"{W}.form.x") == 10601 and lua.eval(f"{W}.form.y") == 9702, "Minha posicao deveria preencher X/Y")
lua.execute(f'{W}.form.typeIdx = 5; {W}.form.dayOffset = 2; {W}.form.hour = 20; {W}.form.minute = 30; {W}:refreshWidgets()')
check(lua.eval(f"{W}.createBtn.enable") is True, f"formulario completo deveria habilitar Criar: {lua.eval(W + ':formProblem()')}")
lua.execute("__sent = {}")
click_btn("createBtn")
check(sent("create") == ["create"], "Criar deveria enviar create")
args = lua.eval("__sent[1].args")
check(args["type"] == "construcao" and args["x"] == 10601 and args["dur"] == 60 and args["vis"] == "all", f"campos do pedido: {dict(args)}")
check(lua.eval(f'os.date("*t", __sent[1].args.start).hour') == 20, "inicio deveria ser as 20:30 locais")
lua.execute(f'__evh.OnServerCommand("RZAgenda", "result", {{ ok = true, key = "Ok_Created", args = {{ "Mutirao" }} }})')
check(lua.eval(f"{W}.activeTab") == "mine" and lua.eval(f"{W}.titleEntry:getText()") == "", "criado: limpa e vai para Meus eventos")
print("B7) formulario: motivo, Minha posicao, Criar envia o pedido certo, depois limpa")

# escolher no mapa
lua.execute(f'{W}.tabBar:setActive("create")')
click_btn("pickBtn")
check(not lua.eval(f"{W}:getIsVisible()") and lua.eval("RZAgenda.Map.pick ~= nil"), "escolher no mapa esconde a janela e entra no modo")
lua.execute("ISWorldMap_instance.dragging = true; ISWorldMap_instance.dragMoved = false; ISWorldMap_instance:onMouseUp(321, 123)")
check(lua.eval(f"{W}.form.x") == 10321 and lua.eval(f"{W}.form.y") == 9123, "clique no mapa deveria preencher o ponto")
check(lua.eval(f"{W}:getIsVisible()") and lua.eval("RZAgenda.Map.pick == nil"), "depois de escolher a janela volta")
click_btn("pickBtn")
lua.execute("ISWorldMap_instance:onRightMouseUp(1, 1)")
check(lua.eval(f"{W}.form.x") == 10321 and lua.eval(f"{W}:getIsVisible()"), "botao direito cancela sem mudar o ponto")
print("B8) escolher ponto no mapa: clique escolhe, botao direito cancela")

# mapa: marcadores
K.ops.clear()
lua.execute("ISWorldMap_instance:render()")
check(any(x[0] == "text" and "Reuniao dos Lobos" in str(x[1]) for x in K.ops), "evento em que vou (comeca em 10 min) deveria ter marcador")
check(not any(x[0] == "text" and "Corrida" in str(x[1]) for x in K.ops), "evento daqui a 3 dias nao deveria ter marcador ainda")
print("B9) marcador no mapa so perto do horario (1 h antes)")

# REFZ07_EVE: aba Calendario abre a Agenda
lua.execute(f'''
  local fake = {{ activeTab = "daily", tabBar = {{ setActive = function(self, id) self.a = id end }} }}
  RZAgenda_Window.instance:setVisible(false)
  REFZ07_UI_selectTab = nil
''')
eve = (K.REPO / "Contents/mods/REFZ07_EVE/42/media/lua/client/REFZ07_EVE/Client.lua").read_text(encoding="utf-8")
check('RZAgenda.openWindow("calendar")' in eve, "REFZ07_EVE deveria abrir a Agenda na aba Calendario")


# tamanho da janela, com a fonte do jogador e em telas diferentes
def check_resize(outdir):
    """Fonte grande (26 px, como na tela do dono): nada cortado, nada sobreposto, tamanho lembrado."""
    lua.execute('''
      __files = {}
      __core = getCore
      getCore = function() return { getScreenWidth = function() return 2560 end, getScreenHeight = function() return 1440 end } end
      function getFileReader(n) local t = __files[n]; if not t then return nil end
        return { readLine = function() local r = t; t = nil; return r end, close = function() end } end
      function getFileWriter(n) return { write = function(_, s) __files[n] = s:gsub("\\n", "") end, close = function() end } end
    ''')
    old = (dict(K.FONT_H), dict(K.FONT_W))
    for (hs, hm, hn, ws, wm, wn) in ((old[0][1], old[0][2], old[0][3], old[1][1], old[1][2], old[1][3]),
                                     (26, 32, 26, 11, 13, 11)):
        K.FONT_H.update({1: hs, 2: hm, 3: hn}); K.FONT_W.update({1: ws, 2: wm, 3: wn})
        lua.execute(f"RZUI.T.fontH.title={hm}; RZUI.T.fontH.section={hm}; RZUI.T.fontH.body={hs}; RZUI.T.fontH.meta={hn}")
        lua.execute(f"if {W} then {W}:removeFromUIManager() end; {W} = nil; __files = {{}}; RZAgenda.openWindow()")
        snapshot(admin=True)
        check(lua.eval(f"{W}.resizable") is True, "janela deveria ser redimensionavel")
        lua.execute(f'''for _, e in ipairs(RZAgenda.Client.allEvents()) do if e.id == "e1" then
          e.title = "ENCONTRO DE CARROS (CORRIDA CLANDESTINA)"; e.place = "PISTA DE CORRIDAS IRVINGTON"
          e.desc = string.rep("VENHA PARTICIPAR DO ENCONTRO ", 6) end end''')
        sizes = {"min": (lua.eval(f"{W}.minimumWidth"), lua.eval(f"{W}.minimumHeight")),
                 "padrao": (lua.eval(f"{W}.width"), lua.eval(f"{W}.height")), "grande": (1500, 860)}
        for name, (w, h) in sizes.items():
            check(w >= sizes["min"][0] and h >= sizes["min"][1], f"{name} menor que o minimo")
            lua.execute(f"{W}:setX(10); {W}:setY(10); {W}:setWidth({w}); {W}:setHeight({h})")
            for tab in ("calendar", "upcoming", "create"):
                lua.execute(f'{W}.tabBar:setActive("{tab}"); {W}.titleEntry:setText("")')
                if tab == "calendar":
                    lua.execute(f'{W}:goToday(); {W}:selectEvent("e1", true)')
                elif tab == "upcoming":
                    lua.execute(f'{W}:selectEvent("e1")')
                frame()
                o = frame()
                where = f"fonte {hs}, {name} {w}x{h}, aba {tab}"
                n = lua.eval(f"#{W}.children")
                boxes = []
                for i in range(1, n + 1):
                    c = lua.eval(f"{W}.children[{i}]")
                    if not c.visible or c is lua.eval(f"{W}.tabBar") or c.y < lua.eval(f"{W}:titleBarHeight()"):
                        continue
                    boxes.append((c.x, c.y, c.width, c.height, c.title))
                    if c.title:
                        need = lua.eval("RZUI.Button.fitWidth")(c.title, c.iconName)
                        check(c.width >= need, f"{where}: botao cortado {c.title} ({c.width} < {need})")
                for i, a in enumerate(boxes):
                    check(a[0] >= 0 and a[1] >= 0 and a[0] + a[2] <= w and a[1] + a[3] <= h, f"{where}: fora da janela {a}")
                    for b in boxes[i + 1:]:
                        check(a[0] + a[2] <= b[0] or b[0] + b[2] <= a[0] or a[1] + a[3] <= b[1] or b[1] + b[3] <= a[1],
                              f"{where}: sobrepostos {a} {b}")
                if tab == "create":
                    tx = [(x[2], x[3], len(x[1]) * K.FONT_W[int(x[8])], K.FONT_H[int(x[8])], x[1])
                          for x in o if x[0] == "text" and x[9] == "l"]
                    hint = [t for t in tx if t[4].startswith("Data e hora")]
                    warn = [t for t in tx if "pelo menos 3 letras" in t[4]]
                    check(len(hint) == 1 and len(warn) == 1, f"{where}: dica e aviso deveriam aparecer")
                    for i, a in enumerate(tx):
                        for b in tx[i + 1:]:
                            check(a[0] + a[2] <= b[0] or b[0] + b[2] <= a[0] or a[1] + a[3] <= b[1] or b[1] + b[3] <= a[1],
                                  f"{where}: textos sobrepostos {a[4]!r} / {b[4]!r}")
                else:
                    if tab == "calendar":
                        check(any(x[0] == "text" and re.match(r"\d\d:\d\d( |$)", x[1]) for x in o), f"{where}: hora cortada")
                    v = f"{W}.detailView"
                    lua.execute(f"{v}:setScroll(1e9)")
                    o = frame()
                    names = [x for x in o if x[0] == "text" and "Fabi" in x[1]]
                    bottom = lua.eval(f"{v}:absY() + {v}.height")
                    check(len(names) == 1 and names[0][3] + hs <= bottom + 2, f"{where}: rolar deveria mostrar o fim do detalhe")
                    lua.execute(f"{v}:setScroll(0)")
                    o = frame()
                if hs == 26:
                    K.SCREEN_W, K.SCREEN_H = 1600, 900
                    K.rasterize(o, f"fonte26_{name}_{tab}.png", outdir, crop=(0, 0, int(w) + 20, int(h) + 20), scale=1)
        # tamanho lembrado depois de recriar
        lua.execute(f"{W}:setWidth(1400); {W}:setHeight(820); {W}:close(); {W}:removeFromUIManager(); {W} = nil; RZAgenda.openWindow()")
        check((lua.eval(f"{W}.width"), lua.eval(f"{W}.height")) == (1400, 820), "tamanho deveria ser lembrado")
    # tela baixa com fonte grande: a dica some, o aviso fica
    lua.execute(f'{W}:setHeight(600); {W}.tabBar:setActive("create"); {W}.titleEntry:setText("")')
    tx = texts(frame())
    check(any("pelo menos 3 letras" in t for t in tx) and not any("Data e hora" in t for t in tx), "tela baixa: so o aviso")
    lua.execute("getCore = __core")
    K.FONT_H.update(old[0]); K.FONT_W.update(old[1])
    print("B10) redimensionar: minimo, padrao e grande com 2 fontes; sem corte nem sobreposicao; tamanho lembrado")


# previas
def previews(outdir):
    strings = json.loads((TR / "PTBR" / "UI.json").read_text(encoding="utf-8"))
    en = json.loads((TR / "EN" / "UI.json").read_text(encoding="utf-8"))
    pt = json.loads((TR / "PT" / "UI.json").read_text(encoding="utf-8"))
    check(set(en) == set(strings) == set(pt), "PTBR, PT e EN com chaves diferentes")
    lua.globals().__ptbr = lua.table_from(strings)
    lua.execute('''
      function getText(k, ...)
        local s = __ptbr[k]
        if not s then return k end
        local args = { ... }
        return (s:gsub("%%(%d)", function(n) return tostring(args[tonumber(n)] or "") end))
      end
    ''')
    lua.execute(f"{W}:removeFromUIManager(); RZAgenda_Window.instance = nil; RZAgenda.openWindow()")
    lua.execute("for i = #RZUI.Toast.list, 1, -1 do RZUI.Toast.remove(RZUI.Toast.list[i]) end")
    snapshot(admin=True)
    wx, wy = lua.eval(f"{W}.x"), lua.eval(f"{W}.y")
    ww, wh = lua.eval(f"{W}.width"), lua.eval(f"{W}.height")

    def shot(name, setup):
        lua.execute(setup)
        lua.execute("__mousemove({" + W + "}, -1000, -1000)")
        frame()
        o2 = frame()
        K.rasterize(o2, name, outdir, crop=(int(wx) - 8, int(wy) - 8, int(wx + ww) + 8, int(wy + wh) + 8), scale=1)

    shot("agenda_calendario.png", f'{W}.tabBar:setActive("calendar"); {W}:goToday()')
    shot("agenda_calendario_detalhe.png", f'{W}:selectEvent("e1", true)')
    shot("agenda_proximos.png", f'{W}.tabBar:setActive("upcoming"); {W}:selectEvent("e1")')
    shot("agenda_meus_admin.png", f'{W}.tabBar:setActive("mine"); {W}:selectEvent("e2")')
    shot("agenda_criar.png", f'{W}.tabBar:setActive("create"); {W}.titleEntry:setText("Feira de sabado"); {W}:useMyPosition()')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    previews(a.out)
    check_resize(a.out)
    print(f"imagens em {a.out}")
    if failures:
        print(f"\n{len(failures)} FALHA(S)")
        sys.exit(1)
    print("\nTodos os testes do RZ_Agenda passaram.")


if __name__ == "__main__":
    main()
