#!/usr/bin/env python3
"""Teste offline do RZ_Padlock (cadeado com senha para portas).

Carrega os arquivos REAIS do mod (Core, Server, Client, CodeWindow, Marker) sobre o motor de UI simulado
do kit (test_kit_offline) e um mundo minimo (porta, barricada, inventario, arquivo em memoria), em modo
singleplayer (cliente e servidor no mesmo Lua: o caminho triggerEvent do Server.lua). Confere:
  1. carga sem erro; janela de senha definida sobre o kit;
  2. menu: sem item nao oferece instalar; com item oferece;
  3. instalar: janela "definir" (minimo de digitos, teclado fisico e botoes), porta trancada com barricada
     invisivel, item consumido, senha SO no arquivo do servidor (nunca no modData da porta);
  4. outro jogador: menu sem as opcoes do jogo, senha errada (tentativas, bloqueio), senha certa destranca,
     servidor lembra quem acertou;
  5. trocar senha invalida quem conhecia a antiga; dono continua autorizado;
  6. vigilancia: barricada removida volta; porta destruida derruba o registro;
  7. registro sobrevive a recarregar o Server.lua (arquivo);
  8. longe da porta / sem item / sem autorizacao: recusado no servidor;
  9. remover devolve o item e limpa a porta;
 10. sem o kit a janela nao e definida (cai na caixa de texto do jogo);
 11. previas PNG da janela e do marcador.

Requisitos: pip install lupa pillow. Uso: python test_padlock_offline.py [--out DIR]
"""
import argparse
import pathlib
import sys
import tempfile

import test_kit_offline as K   # motor simulado + rasterizador

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
PL = K.REPO / "Contents" / "mods" / "RZ_Padlock" / "42" / "media" / "lua"

lua.execute(f'''
package.path = "{(PL / "shared").as_posix()}/?.lua;{(PL / "client").as_posix()}/?.lua;{(PL / "server").as_posix()}/?.lua;" .. package.path

-- eventos: qualquer nome, guardando os handlers
__ev = {{}}
Events = setmetatable({{}}, {{ __index = function(t, name)
  local e = {{ Add = function(f) __ev[name] = __ev[name] or {{}}; table.insert(__ev[name], f) end }}
  rawset(t, name, e)
  return e
end }})
function triggerEvent(name, ...)
  for _, f in ipairs(__ev[name] or {{}}) do f(...) end
end

function isClient() return false end
function isServer() return false end
function getTimestamp() return math.floor(__now / 1000) end
function getText(k, a, b) return k .. (a and (":" .. tostring(a)) or "") .. (b and (":" .. tostring(b)) or "") end
function getActivatedMods()
  local mods = __mods or {{ "RZ_UIKit", "RZ_Padlock" }}
  return {{ size = function() return #mods end, get = function(_, i) return mods[i + 1] end }}
end
SandboxVars = {{ RZPadlock = {{}} }}
for d = 0, 9 do Keyboard["KEY_" .. d] = 100 + d; Keyboard["KEY_NUMPAD" .. d] = 200 + d end
Keyboard.KEY_BACK = 14; Keyboard.KEY_RETURN = 28; Keyboard.KEY_NUMPADENTER = 156; Keyboard.KEY_ESCAPE = 1
function ISUIElement:backMost() end
function ISUIElement:setWantKeyEvents(w) self.wantKeyEvents = w end
function ISCollapsableWindow:close() self:setVisible(false) end

local oldCore = getCore
function getCore()
  local c = oldCore()
  c.getZoom = function() return 1 end
  return c
end
function getPlayerScreenLeft() return 0 end
function getPlayerScreenTop() return 0 end
function isoToScreenX(_, x, y, z) return 400 + (x - y) * 32 end
function isoToScreenY(_, x, y, z) return 300 + (x + y - 20) * 16 end

-- arquivos do servidor em memoria
__files = {{}}
function getFileWriter(name)
  local buf = {{}}
  return {{ write = function(_, s) buf[#buf + 1] = s end, close = function() __files[name] = table.concat(buf) end }}
end
function getFileReader(name)
  local content = __files[name]
  if not content then return nil end
  local lines = {{}}
  for line in string.gmatch(content, "[^\\n]+") do lines[#lines + 1] = line end
  local i = 0
  return {{ readLine = function() i = i + 1; return lines[i] end, close = function() end }}
end
function getWorld() return {{ getWorld = function() return "servertest" end }} end

-- mundo
function instanceof(o, name) return type(o) == "table" and o.__class == name end
__squares = {{}}
local function jlist(t) return {{ size = function() return #t end, get = function(_, i) return t[i + 1] end }} end
function __square(x, y, z)
  local key = x .. "," .. y .. "," .. z
  if __squares[key] then return __squares[key] end
  local sq = {{ objs = {{}} }}
  function sq:getX() return x end
  function sq:getY() return y end
  function sq:getZ() return z end
  function sq:getObjects() return jlist(self.objs) end
  function sq:RecalcAllWithNeighbours() end
  function sq:getBuilding() return self.building end
  function sq:transmitRemoveItemFromSquare() end
  function sq:RemoveTileObject(b) if b.door then b.door.barricades[b.side] = nil end end
  __squares[key] = sq
  return sq
end
function getCell() return {{ getGridSquare = function(_, x, y, z) return __squares[x .. "," .. y .. "," .. z] end }} end

IsoBarricade = {{}}
function IsoBarricade.AddBarricadeToObject(door, opposite)
  local side = opposite and "opp" or "same"
  local b = {{ __class = "IsoBarricade", door = door, side = side, sprite = "carpentry_01_metal", health = 100 }}
  function b:addMetal() self.metal = true end
  function b:getSprite() return {{ getName = function() return self.sprite end }} end
  function b:setSpriteFromName(n) self.sprite = n end
  function b:getSquare() return door.sq end
  function b:transmitCompleteItemToClients() end
  function b:setIsThumpable(v) self.thumpable = v end
  function b:getMaxHealth() return 100 end
  function b:setHealth(h) self.health = h end
  door.barricades[side] = b
  return b
end

function __door(x, y, z, north)
  local sq = __square(x, y, z)
  local d = {{ __class = "IsoDoor", md = {{}}, north = north, sq = sq, open = false, barricades = {{}}, transmits = 0 }}
  function d:getModData() return self.md end
  function d:getProperties() return {{ has = function() return false end }} end
  function d:getSquare() return self.sq end
  function d:getNorth() return self.north end
  function d:IsOpen() return self.open end
  function d:ToggleDoor() self.open = not self.open end
  function d:isBarricaded() return self.barricades.same ~= nil or self.barricades.opp ~= nil end
  function d:getBarricadeOnSameSquare() return self.barricades.same end
  function d:getBarricadeOnOppositeSquare() return self.barricades.opp end
  function d:transmitModData() self.transmits = self.transmits + 1 end
  function d:setIsThumpable(v) self.thumpable = v end
  function d:setInvincible(v) self.invincible = v end
  function d:getMaxHealth() return 100 end
  function d:setHealth(h) self.health = h end
  table.insert(sq.objs, d)
  return d
end

-- jogadores
__user = "ana"
__pos = {{ x = 10.5, y = 10.5, z = 0 }}
__access = {{}}
__inv = {{}}
__halo, __sounds = {{}}, {{}}
local function inventory(user)
  __inv[user] = __inv[user] or {{}}
  local items = __inv[user]
  local inv = {{}}
  function inv:getFirstTypeRecurse(t)
    for _, it in ipairs(items) do if it.type == t then return it end end
    return nil
  end
  function inv:AddItem(t)
    local it = {{ type = t, getContainer = function() return inv end, getTex = function() return {{ path = "item" }} end }}
    table.insert(items, it)
    return it
  end
  function inv:Remove(it)
    for i, v in ipairs(items) do if v == it then table.remove(items, i); return end end
  end
  return inv
end
function __count(user) return #(__inv[user] or {{}}) end
function __give(user) inventory(user):AddItem("RZPadlock.CodePadlock") end
function getSpecificPlayer()
  local user = __user
  local p = {{}}
  function p:getUsername() return user end
  function p:getAccessLevel() return __access[user] or "None" end
  function p:getX() return __pos.x end
  function p:getY() return __pos.y end
  function p:getZ() return __pos.z end
  function p:getInventory() return inventory(user) end
  function p:getCurrentSquare() return __square(10, 10, 0) end
  function p:setHaloNote(t) table.insert(__halo, t) end
  function p:playSound(s) table.insert(__sounds, s) end
  return p
end
function getPlayerData() return {{ playerInventory = {{ refreshBackpacks = function() __refreshed = true end }} }} end
function sendRemoveItemFromContainer() end
function sendAddItemToContainer() end
SafeHouse = {{ getSafeHouse = function() return nil end }}

-- rede (singleplayer): o comando do cliente cai direto no handler do servidor
__sent = {{}}
function sendClientCommand(player, module, command, args)
  table.insert(__sent, command)
  triggerEvent("OnClientCommand", module, command, player, args)
end
function sendServerCommand() error("sendServerCommand nao deveria ser usado fora do servidor dedicado") end

-- acoes / menu
ISTimedActionQueue = {{ clear = function() end, add = function() end }}
AdjacentFreeTileFinder = {{ isTileOrAdjacent = function() return true end }}
package.loaded["TimedActions/WalkToTimedAction"] = true
ISWorldObjectContextMenu = {{ addToolTip = function() return {{}} end }}
ISContextMenu = {{}}
function __menu()
  local m = {{ options = {{}}, removed = {{}} }}
  function m:addOption(name, target, fn, p1, p2)
    local o = {{ name = name, target = target, fn = fn, p1 = p1, p2 = p2 }}
    table.insert(self.options, o)
    return o
  end
  function m:removeOptionByName(n) table.insert(self.removed, n) end
  function m:addSubMenu(parent, sub) parent.sub = sub end
  return m
end
function ISContextMenu:getNew() return __menu() end
function __fill(door)
  local m = __menu()
  triggerEvent("OnFillWorldObjectContextMenu", 0, m, {{ door }}, false)
  return m
end
function __names(m)
  local out = {{}}
  for _, o in ipairs(m.options) do
    out[#out + 1] = o.name
    if o.sub then for _, s in ipairs(o.sub.options) do out[#out + 1] = s.name end end
  end
  return table.concat(out, "|")
end
function __tick(n)
  for _ = 1, (n or 1) do triggerEvent("OnTick") end
end
function __win() return RZPadlock_CodeWindow.current end
function __type(code)
  local w = __win()
  for i = 1, #code do w:onKeyRelease(Keyboard["KEY_" .. string.sub(code, i, i)]) end
end
function __clickDigit(d)
  for _, c in ipairs(__win().children) do
    if c.digit == d then c.onclick(c.target, c) end
  end
end

-- avisos: capturar em vez do Toast
__notes = {{}}
''')

# ---------- 1) carga ---------------------------------------------------------------------------
for mod in ("RZ_Padlock/Core", "RZ_Padlock/Server", "RZ_Padlock/Client", "RZ_Padlock/CodeWindow", "RZ_Padlock/Marker"):
    lua.execute(f'require "{mod}"')
lua.execute('''
RZPadlock.Client.notify = function(text, kind) table.insert(__notes, kind .. ":" .. text) end
triggerEvent("OnGameStart")
door = __door(10, 10, 0, true)
''')
check(lua.eval("RZPadlock_CodeWindow ~= nil"), "janela de senha nao foi definida sobre o kit")
check(lua.eval('PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("rzpadlock_marker") ~= nil'),
      "opcao do marcador nao foi registrada em Mod Options")
print("1) Core, Server, Client, CodeWindow e Marker carregam sobre o kit")


def note():
    n = lua.eval("#__notes")
    return lua.eval(f"__notes[{n}]") if n else None


def names():
    return lua.eval("__names(__fill(door))")


# ---------- 2) menu ----------------------------------------------------------------------------
check(names() == "", f"sem o item nao deveria haver opcao: {names()}")
lua.execute('__give("ana")')
check(names() == "ContextMenu_RZPadlock_Install", f"com o item deveria oferecer instalar: {names()}")
print("2) menu: instalar so aparece com o cadeado no inventario")

# ---------- 3) instalar ------------------------------------------------------------------------
lua.execute("door.open = true; RZPadlock.Client.startInstall(0, door)")
check(lua.eval('__win() ~= nil and __win().mode == "set"'), "instalar deveria abrir a janela no modo definir")
lua.execute('__type("12")')
check(lua.eval("__win().okButton.enable") is False, "confirmar deveria estar desabilitado abaixo do minimo de digitos")
lua.execute('__win():onKeyRelease(Keyboard.KEY_BACK); __clickDigit("2"); __clickDigit("3"); __type("4")')
check(lua.eval("__win().code") == "1234", f"digitos por tecla e por botao: {lua.eval('__win().code')}")
lua.execute('__type("567890")')
check(lua.eval("#__win().code") == 8, "a senha nao pode passar de 8 digitos")
lua.execute('__win():onClear(); __type("1234")')
check(lua.eval("__win():isKeyConsumed(Keyboard.KEY_1)") and not lua.eval("__win():isKeyConsumed(999)"),
      "a janela deve consumir so as teclas que usa")
lua.execute("__win():onKeyRelease(Keyboard.KEY_RETURN)")
check(lua.eval("__win()") is None, "definir senha deveria fechar a janela ao confirmar")
check(lua.eval('door.md.RZPL_State') == "locked" and lua.eval("door.md.RZPL_Owner") == "ana", "porta deveria ficar trancada, dono ana")
check(lua.eval("door:isBarricaded()") and lua.eval("door.barricades.same.sprite") == "invisible_01_0",
      "porta deveria ter a barricada invisivel")
check(lua.eval("door.open") is False, "porta aberta deveria ser fechada ao trancar")
check(lua.eval("door.thumpable") is False and lua.eval("door.invincible") is True, "porta trancada deveria estar protegida")
check(lua.eval('__count("ana")') == 0, "o cadeado deveria sair do inventario")
md = lua.eval('(function() local s = "" for k, v in pairs(door.md) do s = s .. k .. "=" .. tostring(v) .. ";" end return s end)()')
check("1234" not in md, f"a senha nao pode estar no modData da porta: {md}")
check("|1234|ana" in lua.eval('__files["RZPadlock_servertest.txt"]'), "registro com senha deveria estar no arquivo do servidor")
check(note() == "good:IGUI_RZPadlock_Done_install", f"aviso de instalado: {note()}")
print("3) instalar: janela, porta trancada com barricada invisivel, senha so no servidor")

# ---------- 4) outro jogador -------------------------------------------------------------------
lua.execute('__user = "bia"')
m = names()
check(m == "ContextMenu_RZPadlock_Menu|ContextMenu_RZPadlock_Unlock|ContextMenu_RZPadlock_Change|ContextMenu_RZPadlock_Remove",
      f"menu da porta trancada: {m}")
check(lua.eval("#__fill(door).removed") == 5, "as 5 opcoes do jogo (abrir/fechar/trancar/destrancar/desbarricar) deveriam sair")
lua.execute('RZPadlock.Client.startSecured(0, door, "unlock")')
check(lua.eval('__win() ~= nil and __win().mode == "enter"'), "quem nao conhece a senha deveria ver a janela de digitar")
lua.execute('__type("0000"); __win():onConfirm()')
check(lua.eval("__win().errorText") == "IGUI_RZPadlock_Wrong:4" and lua.eval("__win().code") == "",
      f"senha errada: {lua.eval('__win().errorText')}")
check(lua.eval("door.md.RZPL_State") == "locked", "senha errada nao pode destrancar")
for _ in range(4):
    lua.execute('__type("0000"); __win():onConfirm()')
check(lua.eval("__win().errorText") == "IGUI_RZPadlock_Wait:120", f"5 erros deveriam bloquear: {lua.eval('__win().errorText')}")
lua.execute('__type("1234"); __win():onConfirm()')
check(lua.eval("door.md.RZPL_State") == "locked", "durante o bloqueio nem a senha certa vale")
lua.execute('__now = __now + 121000; __type("1234"); __win():onConfirm()')
check(lua.eval("__win()") is None and lua.eval("door.md.RZPL_State") == "open", "senha certa deveria destrancar e fechar a janela")
check(not lua.eval("door:isBarricaded()"), "destrancada: sem barricada")
m = names()
check(m.startswith("ContextMenu_RZPadlock_Menu|ContextMenu_RZPadlock_Lock"), f"menu da porta destrancada: {m}")
lua.execute("RZPadlock.Client.startLock(0, door)")
check(lua.eval("door.md.RZPL_State") == "locked" and lua.eval("door:isBarricaded()"), "trancar de novo")
lua.execute('RZPadlock.Client.startSecured(0, door, "unlock")')
check(lua.eval("__win()") is None and lua.eval("door.md.RZPL_State") == "open", "o servidor deveria lembrar quem ja acertou a senha")
lua.execute("RZPadlock.Client.startLock(0, door)")
print("4) outro jogador: senha errada, bloqueio por tentativas, senha certa, lembrar quem acertou")

# ---------- 5) trocar senha --------------------------------------------------------------------
lua.execute('__user = "caio"; RZPadlock.Client.startSecured(0, door, "unlock"); __type("1234"); __win():onConfirm()')
lua.execute("RZPadlock.Client.startLock(0, door)")
lua.execute('__user = "bia"; RZPadlock.Client.startSecured(0, door, "change")')
check(lua.eval('__win() ~= nil and __win().mode == "set"'), "trocar senha (autorizado) deveria abrir a janela de definir")
lua.execute('__type("98765"); __win():onConfirm()')
check(note() == "good:IGUI_RZPadlock_Done_change", f"aviso de senha trocada: {note()}")
lua.execute('__user = "caio"; RZPadlock.Client.startSecured(0, door, "unlock")')
check(lua.eval('__win() ~= nil and __win().mode == "enter"'), "depois da troca, quem conhecia a antiga precisa da nova")
lua.execute('__type("1234"); __win():onConfirm()')
check(lua.eval("door.md.RZPL_State") == "locked", "a senha antiga nao pode mais abrir")
lua.execute('__type("98765"); __win():onConfirm()')
check(lua.eval("door.md.RZPL_State") == "open", "a senha nova deveria abrir")
lua.execute('RZPadlock.Client.startLock(0, door); __user = "ana"; RZPadlock.Client.startSecured(0, door, "unlock")')
check(lua.eval("__win()") is None and lua.eval("door.md.RZPL_State") == "open", "o dono continua autorizado sem digitar")
lua.execute("RZPadlock.Client.startLock(0, door)")
print("5) trocar senha invalida quem conhecia a antiga; dono segue autorizado")

# ---------- 6) vigilancia ----------------------------------------------------------------------
lua.execute("door.barricades = {}; __now = __now + 4000; __tick()")
check(lua.eval("door:isBarricaded()") and lua.eval("door.barricades.same.sprite") == "invisible_01_0",
      "barricada arrancada deveria voltar (porta indestrutivel)")
door2 = "door2 = __door(12, 10, 0, false); __give('ana'); RZPadlock.Client.startInstall(0, door2); __type('4321'); __win():onConfirm()"
lua.execute(door2)
check(lua.eval("door2.md.RZPL_State") == "locked", "segunda porta (oeste) deveria trancar")
lua.execute("door2.sq.objs = {}")
for _ in range(3):
    lua.execute("__now = __now + 4000; __tick()")
check("12,10,0,W" not in lua.eval('__files["RZPadlock_servertest.txt"]'), "porta destruida deveria derrubar o registro")
check("10,10,0,N" in lua.eval('__files["RZPadlock_servertest.txt"]'), "a outra porta continua registrada")
lua.execute("SandboxVars.RZPadlock.Indestructible = false; door.barricades = {}; __now = __now + 4000; __tick()")
check(lua.eval("door.md.RZPL_State") is None, "sem 'indestrutivel', arrombar a barricada quebra o cadeado")
lua.execute("SandboxVars.RZPadlock.Indestructible = true")
print("6) vigilancia: barricada reposta, porta destruida e arrombamento tratados")

# ---------- 7) persistencia --------------------------------------------------------------------
lua.execute('''
__give("ana"); RZPadlock.Client.startInstall(0, door); __type("2468"); __win():onConfirm()
__user = "bia"; RZPadlock.Client.startSecured(0, door, "unlock"); __type("2468"); __win():onConfirm()
RZPadlock.Client.startLock(0, door)
table.remove(__ev.OnClientCommand, 1); table.remove(__ev.OnTick, 1)   -- handlers do Server (1o a carregar)
package.loaded["RZ_Padlock/Server"] = nil
require "RZ_Padlock/Server"
RZPadlock.Client.startSecured(0, door, "unlock")
''')
check(lua.eval("__win()") is None and lua.eval("door.md.RZPL_State") == "open",
      "depois de recarregar o servidor, o registro (e quem acertou) deveria vir do arquivo")
lua.execute("RZPadlock.Client.startLock(0, door)")
print("7) registro sobrevive a reiniciar o servidor")

# ---------- 8) recusas no servidor -------------------------------------------------------------
lua.execute('__user = "dani"; triggerEvent("OnClientCommand", "RZPadlock", "unlock", getSpecificPlayer(), RZPadlock.doorArgs(door))')
check(note() == "bad:IGUI_RZPadlock_Err_denied" and lua.eval("door.md.RZPL_State") == "locked", f"sem autorizacao: {note()}")
lua.execute('triggerEvent("OnClientCommand", "RZPadlock", "remove", getSpecificPlayer(), RZPadlock.doorArgs(door))')
check(note() == "bad:IGUI_RZPadlock_Err_denied" and lua.eval('__count("dani")') == 0, "remover sem autorizacao nao pode dar o item")
lua.execute('__pos.x = 30.5; __user = "ana"; triggerEvent("OnClientCommand", "RZPadlock", "unlock", getSpecificPlayer(), RZPadlock.doorArgs(door))')
check(note() == "bad:IGUI_RZPadlock_Err_far", f"longe da porta: {note()}")
lua.execute('''__pos.x = 10.5
door3 = __door(10, 11, 0, true)
local a = RZPadlock.doorArgs(door3); a.code = "1111"
triggerEvent("OnClientCommand", "RZPadlock", "install", getSpecificPlayer(), a)''')
check(note() == "bad:IGUI_RZPadlock_Err_noitem" and lua.eval("door3.md.RZPL_State") is None, f"instalar sem item: {note()}")
lua.execute('''__give("ana"); local a = RZPadlock.doorArgs(door3); a.code = "12a"
triggerEvent("OnClientCommand", "RZPadlock", "install", getSpecificPlayer(), a)''')
check(note() == "bad:IGUI_RZPadlock_Err_code" and lua.eval('__count("ana")') == 1, f"senha invalida nao consome o item: {note()}")
lua.execute('__access.dani = "Admin"; __user = "dani"; RZPadlock.Client.startSecured(0, door, "unlock")')
check(lua.eval("__win()") is None and lua.eval("door.md.RZPL_State") == "open", "admin deveria destrancar sem senha")
lua.execute('RZPadlock.Client.startLock(0, door); __user = "ana"')
lua.execute("""
shop = __door(20, 10, 0, true)
shop.sq.building = { isResidential = function() return false end }
house = __door(22, 10, 0, true)
__square(22, 9, 0).building = { isResidential = function() return true end }
__pos.x = 21.5
__user = "bia"; __give("bia")
function __try(d)
  local a = RZPadlock.doorArgs(d); a.code = "1111"
  triggerEvent("OnClientCommand", "RZPadlock", "install", getSpecificPlayer(), a)
end
""")
check(lua.eval("__fill(shop).options[1].notAvailable") is True, "em local comercial a opcao de instalar deveria vir desabilitada")
lua.execute("__try(shop)")
check(note() == "bad:IGUI_RZPadlock_Err_commercial" and lua.eval("shop.md.RZPL_State") is None and lua.eval('__count("bia")') == 1,
      f"jogador comum nao instala em local comercial: {note()}")
check(lua.eval("__fill(house).options[1].notAvailable") is None, "em residencia a opcao fica liberada")
lua.execute("__try(house)")
check(lua.eval("house.md.RZPL_State") == "locked", "em residencia o jogador comum instala")
lua.execute('__user = "dani"; __give("dani")')
check(lua.eval("__fill(shop).options[1].notAvailable") is None, "para admin a opcao em local comercial fica liberada")
lua.execute("__try(shop)")
check(lua.eval("shop.md.RZPL_State") == "locked", "admin instala em local comercial")
lua.execute("""
shop3 = __door(21, 12, 0, true); shop3.sq.building = shop.sq.building
__base = { playerAllowed = function(_, p) return p:getUsername() == "bia" end }
SafeHouse.getSafeHouse = function(sq) if sq == shop3.sq then return __base end return nil end
__user = "bia"; __give("bia")
""")
check(lua.eval("__fill(shop3).options[1].notAvailable") is None, "local comercial dentro da propria safehouse fica liberado")
lua.execute("__try(shop3)")
check(lua.eval("shop3.md.RZPL_State") == "locked", "membro instala em local comercial que e a sua safehouse")
lua.execute('SandboxVars.RZPadlock.SafehouseOnly = true; __give("bia"); shop5 = __door(22, 12, 0, true); shop5.sq.building = shop.sq.building')
lua.execute("__try(shop5)")
check(note() == "bad:IGUI_RZPadlock_Err_onlysafe", f"com 'so na safehouse', comercial fora da base cai na regra de safehouse: {note()}")
lua.execute('__user = "caio"; __give("caio"); shop4 = __door(19, 12, 0, true); shop4.sq.building = shop.sq.building')
lua.execute('SafeHouse.getSafeHouse = function(sq) if sq == shop3.sq or sq == shop4.sq then return __base end return nil end; __try(shop4)')
check(note() == "bad:IGUI_RZPadlock_Err_safehouse", f"safehouse de outro jogador continua proibida: {note()}")
lua.execute('SandboxVars.RZPadlock.SafehouseOnly = nil; SafeHouse.getSafeHouse = function() return nil end; __user = "bia"')
lua.execute('SandboxVars.RZPadlock.BlockCommercial = false; shop2 = __door(20, 12, 0, true); shop2.sq.building = shop.sq.building; __user = "bia"; __give("bia")')
check(lua.eval("__fill(shop2).options[1].notAvailable") is None, "com a opcao de sandbox desligada, local comercial fica liberado")
lua.execute('SandboxVars.RZPadlock.BlockCommercial = nil; __pos.x = 10.5; __user = "ana"')
print("8b) local comercial: bloqueado fora da base, liberado na propria safehouse, residencia liberada, admin livre")
print("8) servidor recusa: sem autorizacao, longe, sem item, senha invalida; admin passa")

# ---------- 11) previas (antes de remover) -----------------------------------------------------
def previews(outdir):
    lua.execute('__user = "eva"; RZPadlock.Client.startSecured(0, door, "unlock"); __type("77"); __win():onConfirm(); __type("123")')
    for name in ("padlock_senha_erro.png", "padlock_definir.png"):
        if name == "padlock_definir.png":
            lua.execute('__win():close(); __user = "ana"; RZPadlock.Client.startSecured(0, door, "change"); __type("204815")')
        ops.clear()
        lua.execute("__frame(__win())")
        x, y, w, h = (int(lua.eval(f"__win().{k}")) for k in ("x", "y", "width", "height"))
        check(len(ops) > 20, "a janela deveria desenhar")
        K.rasterize(list(ops), name, outdir, crop=(x - 16, y - 16, x + w + 16, y + h + 16), scale=2)
    lua.execute("__win():close()")
    ops.clear()
    lua.execute("__tick(60)")    # varredura: enche RZPadlock.Client.doors
    check(lua.eval("#RZPadlock.Client.doors") == 4, f"a varredura deveria achar as 4 portas com cadeado: {lua.eval('#RZPadlock.Client.doors')}")
    ops.clear()
    lua.execute("for _, f in ipairs(__markers) do f:render() end")
    check(any(o[0] == "tex" and "lock" in str(o[1]) for o in ops), "o marcador deveria desenhar o icone de cadeado")


lua.execute('__markers = {}')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    # o marcador e local ao arquivo: recriar um para desenhar no teste
    lua.execute('''
    local saved = ISUIElement.addToUIManager
    function ISUIElement:addToUIManager() table.insert(__markers, self); saved(self) end
    __ev.OnGameStart = nil
    package.loaded["RZ_Padlock/Marker"] = nil
    require "RZ_Padlock/Marker"
    triggerEvent("OnGameStart")
    ISUIElement.addToUIManager = saved
    ''')
    previews(args.out)
    print(f"11) previas em {args.out}")

    # ---------- 9) remover ---------------------------------------------------------------------
    before = lua.eval('__count("ana")')
    lua.execute('__user = "ana"; RZPadlock.Client.startSecured(0, door, "remove")')
    check(lua.eval("door.md.RZPL_State") is None and not lua.eval("door:isBarricaded()"), "remover deveria limpar a porta")
    check(lua.eval('__count("ana")') == before + 1, "remover deveria devolver o cadeado")
    check("10,10,0,N" not in lua.eval('__files["RZPadlock_servertest.txt"]'), "remover deveria apagar o registro")
    check(lua.eval("door.thumpable") is True and lua.eval("door.invincible") is False, "porta sem cadeado volta a ser quebravel")
    print("9) remover devolve o item e limpa porta e registro")

    # ---------- 10) sem o kit ------------------------------------------------------------------
    lua.execute('''
    __mods = { "RZ_Padlock" }
    __savedKit, RZUI = RZUI, nil
    RZPadlock_CodeWindow = nil
    package.loaded["RZ_Padlock/CodeWindow"] = nil
    require "RZ_Padlock/CodeWindow"
    __noKit = (RZPadlock_CodeWindow == nil)
    RZUI = __savedKit
    ''')
    check(lua.eval("__noKit"), "sem o kit a janela nao deveria ser definida")
    print("10) sem o kit a janela se desliga (o cliente usa a caixa de texto do jogo)")

    if failures:
        print(f"\n{len(failures)} FALHA(S)")
        sys.exit(1)
    print("\nTodos os testes offline do RZ_Padlock passaram.")


if __name__ == "__main__":
    main()
