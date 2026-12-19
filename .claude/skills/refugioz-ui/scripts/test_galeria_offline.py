#!/usr/bin/env python3
"""Teste offline do RZ_Galeria, etapa 1 (janela de pintura) sobre o motor de UI simulado do kit.

Confere:
  1. Art (formato): RLE ida e volta, entradas ruins recusadas, hash igual ao djb2 do Python,
     titulo limpo e cortado em 40 caracteres sem partir UTF-8, validate na forma canonica;
  2. Editor: traco sem buracos (Bresenham), balde, conta-gotas, borracha, limpar, desfazer (limite 20);
  6. etapa 2 (cliente e servidor em laco): tela -> quadro, autor/id/data do servidor, Ver pintura
     (mesmo desenho, so leitura, cache, outro jogador), recusas, limite por dia, admin apaga,
     estado "Enviando" e erro/timeout liberando o Salvar;
  3. Janela: abre pelo debug, pinta com o mouse (esquerdo pinta, direito apaga), troca cor e ferramenta,
     Salvar desligado com a tela vazia, Cancelar com desenho pede 2o clique, Salvar grava o rascunho
     e reabrir mostra o MESMO desenho com o mesmo titulo;
  4. desempenho: tela vazia = poucos retangulos (run merging); chaves de texto com traducao PT-BR e EN;
  5. previas PNG: vazia e com desenho.

Requisitos: pip install lupa pillow. Uso: python test_galeria_offline.py [--out DIR]
"""
import argparse
import json
import pathlib
import random
import re
import sys
import tempfile

import test_kit_offline as K

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
REPO = K.REPO
GAL = REPO / "Contents" / "mods" / "RZ_Galeria" / "42"
GAL_CLIENT = GAL / "media" / "lua" / "client"
GAL_SHARED = GAL / "media" / "lua" / "shared"

SCREEN = {"w": 1280, "h": 800}
K.SCREEN_W, K.SCREEN_H = SCREEN["w"], SCREEN["h"]
lua.globals().__screen = lua.table_from(SCREEN)

lua.execute(f'''
package.path = "{GAL_SHARED.as_posix()}/?.lua;{GAL_CLIENT.as_posix()}/?.lua;" .. package.path
function getCore() return {{ getScreenWidth = function() return __screen.w end, getScreenHeight = function() return __screen.h end }} end
if not ISButton.setTitle then function ISButton:setTitle(t) self.title = t end end
ISCollapsableWindow.close = ISCollapsableWindow.close or function(self) self:setVisible(false) end
package.loaded["ISUI/ISTextEntryBox"] = true
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(text, x, y, w, h)
  local o = ISPanel.new(self, x, y, w, h); o.text = text; return o
end
function ISTextEntryBox:getText() return self.text end
function ISTextEntryBox:setText(t) self.text = t end
function ISTextEntryBox:setMaxTextLength(n) self.maxLen = n end
__menu = {{}}
__handlers = {{}}
Events.OnFillWorldObjectContextMenu = {{ Add = function(f) __handlers.world = f end }}
__debug = true
function isDebugEnabled() return __debug end
__held = {{ [0] = false, [1] = false }}
function isMouseButtonDown(b) return __held[b] end
__md = {{}}
__player = {{ getModData = function() return __md end, getAccessLevel = function() return "None" end }}
function getPlayer() return __player end
''')

strings = {lang: json.loads((GAL_SHARED / "Translate" / lang / "UI.json").read_text(encoding="utf-8"))
           for lang in ("PTBR", "EN")}
lua.globals().__ptbr = lua.table_from(strings["PTBR"])
lua.execute('''
function getText(k, ...)
  local s = __ptbr[k]
  if not s then return k end
  local args = { ... }
  return (s:gsub("%%(%d)", function(n) return tostring(args[tonumber(n)] or "") end))
end
''')

lua.execute('require "RZGaleria/Debug"')
check(lua.eval("RZGaleriaPaintWindow ~= nil and RZGaleria.debugPaint ~= nil"), "modulos nao carregaram")
print("Lua do RZ_Galeria carregou (Art, Editor, Widgets, PaintWindow, Debug).")

# ---------------------------------------------------------------------------------------------------
# 1) Art
# ---------------------------------------------------------------------------------------------------
A = "RZGaleria.Art"
check(lua.eval(f'{A}.encode({A}.blank().px)') == "a1024", "tela em branco deveria ser 'a1024'")

rng = random.Random(42)
for trial in range(30):
    px = [rng.choice([1, 1, 1, 2, 5, 16]) for _ in range(1024)]
    lua.globals().__px = lua.table_from(px)
    enc = lua.eval(f"{A}.encode(__px)")
    dec = lua.eval(f"{A}.decode('{enc}', 1024, 16)")
    check(dec is not None and [dec[i] for i in range(1, 1025)] == px, f"RLE ida e volta falhou (tentativa {trial})")
    check(len(enc) <= 4096, "RLE passou do limite")
# pior caso: xadrez
lua.globals().__px = lua.table_from([1 + ((i + i // 32) % 2) for i in range(1024)])
worst = lua.eval(f"{A}.encode(__px)")
check(len(worst) == 1024, f"xadrez deveria ter 1024 letras: {len(worst)}")
# 52 cores
lua.globals().__px = lua.table_from([(i % 52) + 1 for i in range(1024)])
enc52 = lua.eval(f"{A}.encode(__px)")
dec52 = lua.eval(f"{A}.decode('{enc52}', 1024, 52)")
check(dec52 is not None and dec52[52] == 52 and dec52[27] == 27, "cores 27-52 (A-Z) falharam")

bad = {"": "px_vazio", "a1023": "px_falta", "a1025": "px_sobra", "q1024": "px_cor", "a01024": "px_zero",
       "a1000#24": "px_letra", "a000001024": "px_zero", "a1000000": "px_trecho"}
for s, want in bad.items():
    got = lua.eval(f"select(2, {A}.decode('{s}', 1024, 16))")
    check(got == want, f"decode('{s}') deveria recusar com {want}, deu {got}")
check(lua.eval(f"select(2, {A}.decode(string.rep('a', 5000), 1024, 16))") == "px_grande", "px > 4096 deveria ser recusado")


def djb2(s):
    v = 5381
    for b in s.encode("utf-8"):
        v = (v * 33 + b) % 4294967296
    return f"{v:08x}"


for pxs in ("a1024", worst, enc52[:200]):
    got = lua.eval(f"{A}.hash(32, 32, 1, '{pxs}')")
    check(got == djb2(f"32|32|1|{pxs}"), f"hash difere do djb2 do Python: {got}")

check(lua.eval(f'{A}.cleanTitle("  Pôr \\t do\\n  sol  ")') == "Pôr do sol", "titulo nao foi limpo")
long_t = lua.eval(f'{A}.cleanTitle(string.rep("é", 50))')
check(long_t == "é" * 40, f"titulo deveria ter 40 'é' inteiros: {len(long_t)}")

v = lua.eval(f'{A}.validate({{ w = 32, h = 32, pal = 1, px = "a512a512", titulo = " Teste " }})')
check(v is not None and v.px == "a1024" and v.titulo == "Teste" and v.hash == djb2("32|32|1|a1024"),
      "validate deveria canonizar 'a512a512' -> 'a1024'")
for args, want in (("w = 64, h = 64, pal = 1, px = 'a4096'", "tamanho"), ("w = 32, h = 16, pal = 1, px = 'a512'", "tamanho"),
                   ("w = 32, h = 32, pal = 9, px = 'a1024'", "paleta"), ("w = 32, h = 32, pal = 1, px = 'b1023'", "px_falta")):
    got = lua.eval(f"select(2, {A}.validate({{ {args} }}))")
    check(got == want, f"validate({args}) deveria dar {want}, deu {got}")
print("1) formato: RLE, recusas, hash djb2, titulo e validate")

# ---------------------------------------------------------------------------------------------------
# 2) Editor
# ---------------------------------------------------------------------------------------------------
lua.execute("__ed = RZGaleria.Editor.new()")
E = "__ed"
lua.execute(f"{E}:beginStroke(1, 1); {E}:dragTo(10, 4); {E}:endStroke()")
painted = lua.eval(f"(function() local n = 0 for i = 1, #{E}.px do if {E}.px[i] == 2 then n = n + 1 end end return n end)()")
check(painted == 10, f"traco (1,1)-(10,4) deveria pintar 10 celulas, pintou {painted}")
check(lua.eval(f"{E}:get(10, 4)") == 2 and lua.eval(f"{E}:get(1, 1)") == 2, "pontas do traco")
check(lua.eval(f"#{E}.undoStack") == 1, "um traco = um passo de desfazer")

# fecha um quadrado e enche por dentro com o balde
lua.execute(f"""
{E}:setColor(5)
{E}:beginStroke(20, 20); {E}:dragTo(25, 20); {E}:dragTo(25, 25); {E}:dragTo(20, 25); {E}:dragTo(20, 20); {E}:endStroke()
{E}:setColor(7); {E}:setTool("bucket"); {E}:beginStroke(22, 22)
""")
check(lua.eval(f"{E}:get(22, 22)") == 7 and lua.eval(f"{E}:get(24, 24)") == 7, "balde nao encheu o quadrado")
check(lua.eval(f"{E}:get(19, 22)") == 1, "balde vazou para fora do quadrado")
# conta-gotas pega a cor e volta ao pincel
lua.execute(f'{E}:setTool("picker"); {E}:beginStroke(20, 20)')
check(lua.eval(f"{E}.color") == 5 and lua.eval(f"{E}.tool") == "brush", "conta-gotas deveria pegar a cor 5 e voltar ao pincel")
# botao direito = borracha
lua.execute(f'{E}:beginStroke(20, 20, "eraser"); {E}:endStroke()')
check(lua.eval(f"{E}:get(20, 20)") == 1, "borracha (direito) nao apagou")
# desfazer volta a borracha
lua.execute(f"{E}:undo()")
check(lua.eval(f"{E}:get(20, 20)") == 5, "desfazer nao voltou o pixel apagado")
# clique sem mudar nada nao gasta passo
n0 = lua.eval(f"#{E}.undoStack")
lua.execute(f"{E}:setColor(5); {E}:beginStroke(20, 20); {E}:endStroke()")
check(lua.eval(f"#{E}.undoStack") == n0, "traco que nao muda nada nao deveria entrar no desfazer")
# limite de 20
lua.execute(f"for i = 1, 30 do {E}:setColor((i % 15) + 2); {E}:beginStroke(i, 30); {E}:endStroke() end")
check(lua.eval(f"#{E}.undoStack") == 20, "pilha de desfazer deveria parar em 20")
lua.execute(f"{E}:clear()")
check(lua.eval(f"{E}:isBlank()"), "limpar deveria deixar a tela em branco")
lua.execute(f"{E}:undo()")
check(not lua.eval(f"{E}:isBlank()"), "desfazer o limpar deveria trazer o desenho")
print("2) editor: traco sem buracos, balde, conta-gotas, borracha, desfazer (20), limpar")

# ---------------------------------------------------------------------------------------------------
# 3) Janela
# ---------------------------------------------------------------------------------------------------
WIN = "RZGaleriaPaintWindow.instance"


def frame():
    ops.clear()
    lua.execute(f"__frame({WIN})")
    return list(ops)


def frame_el(expr):
    ops.clear()
    lua.execute(f"__frame({expr})")
    return list(ops)


def win_xy():
    return lua.eval(f"{WIN}:getX()"), lua.eval(f"{WIN}:getY()")


def cell_center(cx, cy):
    """Ponto global no meio da celula (cx, cy) da tela."""
    ax = lua.eval(f"{WIN}.canvas:absX()")
    ay = lua.eval(f"{WIN}.canvas:absY()")
    c = lua.eval(f"{WIN}.canvas.cell")
    return ax + 1 + (cx - 1) * c + c // 2, ay + 1 + (cy - 1) * c + c // 2


def press(gx, gy, right=False):
    lua.execute(f"__mousemove({{{WIN}}}, {gx}, {gy})")
    lua.execute(f"__held[{1 if right else 0}] = true")
    lua.execute(f"""
      local h = __hit({WIN}, {gx}, {gy})
      __pressed = h
      if h then
        if {str(right).lower()} then if h.onRightMouseDown then h:onRightMouseDown({gx} - h:absX(), {gy} - h:absY()) end
        elseif h.onMouseDown then h:onMouseDown({gx} - h:absX(), {gy} - h:absY()) end
      end""")


def move(gx, gy):
    lua.execute(f"__mousemove({{{WIN}}}, {gx}, {gy})")


def release(right=False):
    lua.execute(f"__held[{1 if right else 0}] = false")
    lua.execute(f"""
      local h = __pressed
      if h then
        if {str(right).lower()} then if h.onRightMouseUp then h:onRightMouseUp(0, 0) end
        elseif h.onMouseUp then h:onMouseUp(0, 0) end
      end""")


def click_el(path):
    lua.execute(f"local b = {path}; b:onMouseDown(1, 1); b:onMouseUp(1, 1)")


def pixel(x, y):
    return lua.eval(f"{WIN}.editor:get({x}, {y})")


# entrada no menu de clique direito (debug)
lua.execute("""
__menuOpts = {}
local ctx = { addOption = function(self, name, target, fn) table.insert(__menuOpts, { name = name, fn = fn }) end }
__handlers.world(0, ctx, {}, false)
""")
check(lua.eval("#__menuOpts") == 1 and lua.eval("__menuOpts[1].name") == strings["PTBR"]["UI_RZGaleria_Debug_Menu"],
      "menu de debug deveria ter 1 opcao")
lua.execute("__debug = false; __menuOpts = {}; __handlers.world(0, { addOption = function() table.insert(__menuOpts, 1) end }, {}, false); __debug = true")
check(lua.eval("#__menuOpts") == 0, "sem debug e sem admin o menu nao deveria aparecer")

lua.execute("__menuOpts = {}; __handlers.world(0, { addOption = function(s, n, t, f) table.insert(__menuOpts, f) end }, {}, false); __menuOpts[1]()")
check(lua.eval(f"{WIN} ~= nil and {WIN}:getIsVisible()"), "janela nao abriu pelo menu")
frame()
check(not lua.eval(f"{WIN}.saveBtn.enable"), "Salvar deveria estar desligado com a tela vazia")
check(not lua.eval(f"{WIN}.undoBtn.enable"), "Desfazer deveria estar desligado no inicio")

# desempenho: tela vazia
o = frame()
canvas_ax, canvas_ay = lua.eval(f"{WIN}.canvas:absX()"), lua.eval(f"{WIN}.canvas:absY()")
cw = lua.eval(f"{WIN}.canvas.width")
in_canvas = [x for x in o if x[0] == "rect" and canvas_ax <= x[1] < canvas_ax + cw and canvas_ay <= x[2] < canvas_ay + cw]
check(len(in_canvas) <= 32 + 62 + 4 + 8, f"tela vazia deveria ter ~100 retangulos (32 linhas + grade): {len(in_canvas)}")
print(f"   tela vazia: {len(in_canvas)} retangulos na tela (com grade)")

# pinta uma linha com o mouse
x0, y0 = cell_center(4, 6)
x1, y1 = cell_center(14, 6)
press(x0, y0); move(x1, y1); frame(); release()
check(all(pixel(x, 6) == 2 for x in range(4, 15)), "arrastar o mouse deveria pintar a linha 4..14")
check(lua.eval(f"{WIN}.saveBtn.enable") and lua.eval(f"{WIN}.undoBtn.enable"), "Salvar/Desfazer deveriam ligar")

# botao direito apaga
press(*cell_center(5, 6), right=True); release(right=True)
check(pixel(5, 6) == 1, "botao direito deveria apagar")

# soltar fora sem aviso: update fecha o traco
press(*cell_center(4, 10)); lua.execute("__held[0] = false"); frame()
check(not lua.eval(f"{WIN}.editor:isStroking()"), "traco deveria fechar quando o botao nao esta mais apertado")

# trocar cor pela paleta e ferramenta pelo botao
pal_ax, pal_ay = lua.eval(f"{WIN}.palette:absX()"), lua.eval(f"{WIN}.palette:absY()")
lua.execute(f"local x, y = {WIN}.palette:swatchRect(11); __sw = {{ x = x, y = y }}")
press(pal_ax + lua.eval("__sw.x") + 4, pal_ay + lua.eval("__sw.y") + 4); release()
check(lua.eval(f"{WIN}.editor.color") == 11, "clicar na amostra 11 deveria escolher a cor 11")
click_el(f"{WIN}.toolButtons.bucket")
check(lua.eval(f"{WIN}.editor.tool") == "bucket", "botao do balde nao trocou a ferramenta")
press(*cell_center(30, 30)); release()
check(pixel(30, 30) == 11 and pixel(1, 32) == 11 and pixel(4, 6) == 2, "balde deveria pintar o fundo e manter a linha")
click_el(f"{WIN}.undoBtn")
check(pixel(30, 30) == 1, "Desfazer deveria tirar o balde")
click_el(f"{WIN}.gridBtn")
check(not lua.eval(f"{WIN}.canvas.showGrid"), "botao da grade deveria esconder a grade")
click_el(f"{WIN}.gridBtn")

# Cancelar com desenho: 1o clique pede confirmacao
click_el(f"{WIN}.cancelBtn")
check(lua.eval(f"{WIN} ~= nil") and lua.eval(f"{WIN}.cancelBtn.title") == strings["PTBR"]["UI_RZGaleria_Descartar"],
      "1o Cancelar com desenho deveria pedir 'Descartar?'")
press(*cell_center(20, 20)); release()          # mexer de novo desarma
check(lua.eval(f"{WIN}.cancelBtn.title") == strings["PTBR"]["UI_RZGaleria_Cancelar"], "mexer no desenho deveria desarmar o Descartar")

# desenho de referencia: um sol
lua.execute(f"""
local ed = {WIN}.editor
ed:setTool("brush"); ed:setColor(7)
for y = 3, 9 do for x = 22, 28 do if (x - 25) ^ 2 + (y - 6) ^ 2 <= 9 then ed:set(x, y, 7) end end end
ed:setColor(9); for x = 1, 32 do for y = 26, 32 do ed:set(x, y, 9) end end
ed.dirty = true
""")
expected = [lua.eval(f"{WIN}.editor.px[{i}]") for i in range(1, 1025)]
lua.execute(f'{WIN}.titleEntry:setText("  Pôr do sol  ")')
click_el(f"{WIN}.saveBtn")
check(lua.eval(f"{WIN} == nil"), "Salvar deveria fechar a janela")
draft = lua.eval('__md.RZGaleria_Rascunho')
check(draft is not None and draft.titulo == "Pôr do sol" and draft.w == 32, "rascunho nao foi gravado no modData")
print(f"   rascunho: {len(draft.px)} bytes de RLE, hash {draft.hash}")
check(len(draft.px) < 4096, "rascunho grande demais")

# reabrir = mesmo desenho
lua.execute("RZGaleria.debugPaint()")
again = [lua.eval(f"{WIN}.editor.px[{i}]") for i in range(1, 1025)]
check(again == expected, "reabrir deveria mostrar o MESMO desenho")
check(lua.eval(f"{WIN}.titleEntry:getText()") == "Pôr do sol", "reabrir deveria trazer o titulo")
check(not lua.eval(f"{WIN}.editor.dirty"), "reabrir sem mexer nao deveria marcar alterado")
click_el(f"{WIN}.cancelBtn")
check(lua.eval(f"{WIN} == nil"), "Cancelar sem alteracao deveria fechar na hora")
print("3) janela: menu debug, pintar/apagar com o mouse, paleta, balde, desfazer, grade, cancelar, salvar e reabrir")

# ---------------------------------------------------------------------------------------------------
# 4) Traducoes
# ---------------------------------------------------------------------------------------------------
keys = set()
for f in GAL_CLIENT.rglob("*.lua"):
    keys |= {k for k in re.findall(r'"(UI_RZGaleria_[A-Za-z_]+)"', f.read_text(encoding="utf-8")) if not k.endswith("_")}
# motivos de erro: todo codigo que o servidor ou o validate devolve precisa de texto
srv = (GAL / "media" / "lua" / "server" / "RZGaleria" / "Server.lua").read_text(encoding="utf-8")
art = (GAL_SHARED / "RZGaleria" / "Art.lua").read_text(encoding="utf-8")
codes = set(re.findall(r'fail\(player, "\w+", "(\w+)"\)', srv)) | set(re.findall(r'return nil, "(\w+)"', art))
codes = {"px" if c.startswith("px_") else c for c in codes}
check(len(codes) >= 10, f"deveria achar os motivos de erro: {codes}")
keys |= {"UI_RZGaleria_Motivo_" + c for c in codes}
for lang, table in strings.items():
    missing = sorted(k for k in keys if k not in table)
    check(not missing, f"chaves sem traducao {lang}: {missing}")
check(set(strings["PTBR"]) == set(strings["EN"]), "PTBR e EN com chaves diferentes")
print(f"4) {len(keys)} chaves de texto com PT-BR e EN")


# ---------------------------------------------------------------------------------------------------
# 6) Etapa 2: itens + servidor + "Ver pintura" (cliente e servidor ligados em laco, como jogo solo)
# ---------------------------------------------------------------------------------------------------
GAL_SERVER = GAL / "media" / "lua" / "server"
lua.execute(f'''
package.path = "{GAL_SERVER.as_posix()}/?.lua;" .. package.path
function isClient() return false end
function isServer() return false end
function instanceof(o, cls) return type(o) == "table" and o.__item == true and cls == "InventoryItem" end
SandboxVars = {{ RZGaleria = {{ MaxPorDia = 5 }} }}
__moddata = {{}}
ModData = {{ getOrCreate = function(k) __moddata[k] = __moddata[k] or {{}}; return __moddata[k] end }}
Events.OnClientCommand = {{ Add = function(f) __handlers.clientCmd = f end }}
Events.OnServerCommand = {{ Add = function(f) __handlers.serverCmd = f end }}
Events.OnFillInventoryObjectContextMenu = {{ Add = function(f) __handlers.invMenu = f end }}

__nextId = 100
function __newItem(ft)
  __nextId = __nextId + 1
  local it = {{ __item = true, id = __nextId, ft = ft, md = {{}} }}
  function it:getID() return self.id end
  function it:getFullType() return self.ft end
  function it:getModData() return self.md end
  function it:getContainer() return self.container end
  function it:setName(n) self.name = n end
  function it:setCustomName(b) self.custom = b end
  return it
end
function __newContainer()
  local c = {{ items = {{}} }}
  function c:AddItem(ft) local it = __newItem(ft); it.container = self; table.insert(self.items, it); return it end
  function c:Remove(it) for i, v in ipairs(self.items) do if v == it then table.remove(self.items, i); it.container = nil; return end end end
  function c:getItemWithIDRecursiv(id) for _, v in ipairs(self.items) do if v.id == id then return v end end return nil end
  function c:count(ft) local n = 0 for _, v in ipairs(self.items) do if v.ft == ft then n = n + 1 end end return n end
  function c:first(ft) for _, v in ipairs(self.items) do if v.ft == ft then return v end end return nil end
  return c
end
local function newPlayer(name, admin)
  local p = {{ name = name, admin = admin, inv = __newContainer(), md = {{}} }}
  function p:getUsername() return self.name end
  function p:getInventory() return self.inv end
  function p:getModData() return self.md end
  function p:getAccessLevel() return self.admin and "Admin" or "None" end
  function p:isAccessLevel(l) return self.admin and (l == "Admin") or false end
  return p
end
__player = newPlayer("Ana", false)
__player2 = newPlayer("Beto", false)
__admin = newPlayer("Chefe", true)
__queue = nil              -- nil = entrega na hora; tabela = segura os comandos (servidor lento)
__replies = {{}}
function sendClientCommand(p, module, cmd, args)
  if __queue then table.insert(__queue, {{ p, module, cmd, args }}) return end
  __handlers.clientCmd(module, cmd, p, args)
end
function sendServerCommand(p, module, cmd, args)
  table.insert(__replies, {{ who = p:getUsername(), cmd = cmd, args = args }})
  if p == getPlayer() then __handlers.serverCmd(module, cmd, args) end
end
function __flush()
  local q = __queue; __queue = nil
  for _, c in ipairs(q or {{}}) do __handlers.clientCmd(c[2], c[3], c[1], c[4]) end
end
function __menuFor(item)
  local opts = {{}}
  local ctx = {{ addOption = function(self, name, target, fn) table.insert(opts, {{ name = name, target = target, fn = fn }}) end }}
  __handlers.invMenu(0, ctx, {{ {{ items = {{ item, item }} }} }})
  return opts
end
function __lastReply(who) for i = #__replies, 1, -1 do if __replies[i].who == who then return __replies[i] end end end
''')
lua.execute('require "RZGaleria/Server"; require "RZGaleria/Client"')
lua.execute("RZGaleria.Server.SAVE_COOLDOWN_MS = 0; RZGaleria.Server.VIEW_COOLDOWN_MS = 0")
lua.execute("__listened = {}; RZGaleria.Server.addListener(function(obra, p) table.insert(__listened, obra.id) end)")
P = strings["PTBR"]


def menu_names(item_expr):
    lua.execute(f"__opts = __menuFor({item_expr})")
    return [lua.eval(f"__opts[{i}].name") for i in range(1, lua.eval("#__opts") + 1)]


def menu_pick(name):
    lua.execute(f'for _, o in ipairs(__opts) do if o.name == "{name}" then o.fn(o.target) end end')


def last(who="Ana"):
    r = lua.eval(f'__lastReply("{who}")')
    return (r.cmd, r.args) if r else (None, None)


def paint_sun(title):
    lua.execute(f"""
      local ed = {WIN}.editor
      for y = 3, 9 do for x = 22, 28 do if (x - 25) ^ 2 + (y - 6) ^ 2 <= 9 then ed:set(x, y, 7) end end end
      for x = 1, 32 do for y = 26, 32 do ed:set(x, y, 9) end end
      ed.dirty = true
      {WIN}:refreshButtons()
      {WIN}.titleEntry:setText("{title}")
    """)


# a) pintar pela tela em branco
lua.execute(f'__tela = __player.inv:AddItem("RZGaleria.TelaEmBranco")')
check(menu_names("__tela") == [P["UI_RZGaleria_Menu_Pintar"]], f"menu da tela: {menu_names('__tela')}")
menu_pick(P["UI_RZGaleria_Menu_Pintar"])
check(lua.eval(f"{WIN} ~= nil"), "Pintar deveria abrir a janela")
paint_sun("Pôr do sol")
sun_px = [lua.eval(f"{WIN}.editor.px[{i}]") for i in range(1, 1025)]
lua.execute("__queue = {}")                         # servidor "lento": ver o estado Enviando
click_el(f"{WIN}.saveBtn")
check(lua.eval(f"{WIN} ~= nil and {WIN}.busy"), "depois de Salvar a janela deveria esperar o servidor")
check(not lua.eval(f"{WIN}.saveBtn.enable") and lua.eval(f"{WIN}.saveBtn.title") == P["UI_RZGaleria_Enviando"],
      "Salvar deveria ficar desligado mostrando 'Enviando...'")
click_el(f"{WIN}.saveBtn")
check(lua.eval("#__queue") == 1, "clicar de novo enquanto espera nao deveria mandar outro comando")
lua.execute("__flush()")
check(lua.eval(f"{WIN} == nil"), "resposta 'salvo' deveria fechar a janela")
cmd, args = last()
check(cmd == "salvo", f"servidor deveria responder salvo: {cmd} {args and args.motivo}")
check(lua.eval('__player.inv:count("RZGaleria.TelaEmBranco")') == 0 and lua.eval('__player.inv:count("RZGaleria.QuadroPintado")') == 1,
      "a tela deveria virar 1 quadro pintado")
lua.execute('__quadro = __player.inv:first("RZGaleria.QuadroPintado")')
art_id = lua.eval("__quadro.md.rzArtId")
check(art_id and art_id.startswith("srv-") and lua.eval("__quadro.name") == "Pôr do sol" and lua.eval("__quadro.md.rzAutor") == "Ana",
      "quadro deveria ter id do servidor, nome = titulo e autor")
obra = lua.eval(f'__moddata.RZGaleria.obras["{art_id}"]')
check(obra.autor == "Ana" and obra.hash and obra.data and len(obra.px) < 200, "obra gravada no ModData global")
check(lua.eval("#__listened") == 1 and lua.eval("__listened[1]") == art_id, "gancho da etapa 3 deveria ser chamado")
print(f"6a) tela -> quadro: id {art_id}, {len(obra.px)} bytes no servidor; item guarda so o id")

# b) ver pintura (pede ao servidor, depois usa o cache)
check(menu_names("__quadro") == [P["UI_RZGaleria_Menu_Ver"]], f"menu do quadro (sem admin): {menu_names('__quadro')}")
n_before = lua.eval("#__replies")
menu_pick(P["UI_RZGaleria_Menu_Ver"])
V = "RZGaleriaViewWindow.instance"
check(lua.eval(f"{V} ~= nil"), "Ver pintura deveria abrir a janela de visualizacao")
check([lua.eval(f"{V}.editor.px[{i}]") for i in range(1, 1025)] == sun_px, "a obra vista deveria ser o MESMO desenho")
check(lua.eval(f"{V}.title") == "Pôr do sol", "titulo da janela = titulo da obra")
menu_pick(P["UI_RZGaleria_Menu_Ver"])
check(lua.eval("#__replies") == n_before + 1, "2a vez deveria usar o cache, sem pedir de novo")
lua.execute(f"__mousemove({{{V}}}, {V}.canvas:absX() + 20, {V}.canvas:absY() + 20)")
before = lua.eval(f"{V}.editor.px[1]")
lua.execute(f"{V}.canvas:onMouseDown(20, 20); {V}.canvas:onRightMouseDown(20, 20)")
check(lua.eval(f"{V}.editor.px[1]") == before and lua.eval(f"#{V}.editor.undoStack") == 0, "janela de ver nao pode editar")

# c) outro jogador ve a mesma obra
lua.execute(f'RZGaleria.Server.ver(__player2, {{ id = "{art_id}" }})')
cmd, args = last("Beto")
check(cmd == "obra" and args.px == obra.px and args.autor == "Ana", "outro jogador deveria receber a mesma obra")
print("6b) Ver pintura: mesma imagem, so leitura, cache; outro jogador recebe a mesma obra")

# d) recusas do servidor
def salvar(extra, who="__player"):
    lua.execute(f'RZGaleria.Server.salvar({who}, {{ {extra} }})')
    return last(lua.eval(f"{who}:getUsername()"))


lua.execute('__t2 = __player.inv:AddItem("RZGaleria.TelaEmBranco")')
good = 'w = 32, h = 32, pal = 1, px = "a512b512"'
check(salvar(f'itemId = 99999, {good}')[1].motivo == "item", "item que nao esta com o jogador")
check(salvar(f'itemId = __quadro.id, {good}')[1].motivo == "item", "quadro pintado nao pode ser pintado de novo")
check(salvar('itemId = __t2.id, w = 32, h = 32, pal = 1, px = "a1024"')[1].motivo == "vazio", "tela vazia")
check(salvar('itemId = __t2.id, w = 32, h = 32, pal = 1, px = "zz"')[1].motivo.startswith("px_"), "px adulterado")
check(salvar('itemId = __t2.id, w = 64, h = 64, pal = 1, px = "a4096"')[1].motivo == "tamanho", "tamanho")
cmd, args = salvar(f'itemId = __t2.id, {good}, autor = "Hacker", data = 1, id = "srv-falso", titulo = "x"')
check(cmd == "salvo" and args.id != "srv-falso", "id deve vir do servidor")
forged = lua.eval(f'__moddata.RZGaleria.obras["{args.id}"]')
check(forged.autor == "Ana" and forged.data != 1, "autor e data devem vir do servidor, nao do cliente")
lua.execute('__t3 = __player2.inv:AddItem("RZGaleria.TelaEmBranco")')
check(salvar(f'itemId = __t3.id, {good}')[1].motivo == "item", "nao pode pintar a tela de OUTRO jogador")

# e) limite por dia
lua.execute("SandboxVars.RZGaleria.MaxPorDia = 2")
lua.execute('__t4 = __player.inv:AddItem("RZGaleria.TelaEmBranco")')
check(salvar(f'itemId = __t4.id, {good}')[1].motivo == "limite", "Ana ja fez 2 hoje: deveria bater no limite")
check(lua.eval('__player.inv:count("RZGaleria.TelaEmBranco")') == 1, "recusa nao pode tirar a tela")
lua.execute('__ta = __admin.inv:AddItem("RZGaleria.TelaEmBranco"); __ta2 = __admin.inv:AddItem("RZGaleria.TelaEmBranco"); __ta3 = __admin.inv:AddItem("RZGaleria.TelaEmBranco")')
for t in ("__ta", "__ta2", "__ta3"):
    check(salvar(f'itemId = {t}.id, {good}', "__admin")[0] == "salvo", "admin nao tem limite")
lua.execute("SandboxVars.RZGaleria.MaxPorDia = 0")
check(salvar(f'itemId = __t4.id, {good}')[0] == "salvo", "0 = sem limite")
lua.execute("SandboxVars.RZGaleria.MaxPorDia = 5")
print("6c) recusas: item alheio/ausente, quadro, vazio, px, tamanho, autor/id/data forjados, limite por dia, admin")

# f) erro com a janela aberta: volta a deixar salvar e mostra o motivo
lua.execute('__t5 = __player.inv:AddItem("RZGaleria.TelaEmBranco")')
lua.execute("RZGaleria.Client.paint(__t5)")
paint_sun("Outro")
lua.execute("__queue = {}")
click_el(f"{WIN}.saveBtn")
lua.execute('__player.inv:Remove(__t5)')     # largou a tela antes do servidor processar
lua.execute("RZUI.Toast.list = {}")
lua.execute("__flush()")
check(lua.eval(f"{WIN} ~= nil and not {WIN}.busy and {WIN}.saveBtn.enable"), "erro do servidor deveria liberar o Salvar de novo")
check(lua.eval(f"{WIN}.saveBtn.title") == P["UI_RZGaleria_Salvar"], "titulo do botao deveria voltar a Salvar")
toasts = [" ".join(lua.eval(f"RZUI.Toast.list[{i}].lines[{j}]") for j in range(1, lua.eval(f"#RZUI.Toast.list[{i}].lines") + 1))
          for i in range(1, lua.eval("#RZUI.Toast.list") + 1)]
check(P["UI_RZGaleria_Motivo_item"] in toasts, f"deveria avisar o motivo: {toasts}")
# sem resposta: o botao volta sozinho
lua.execute(f"{WIN}:setBusy(true); {WIN}.busyAt = __now - 20000; {WIN}:update()")
check(lua.eval(f"not {WIN}.busy"), "sem resposta em 15 s o botao deveria voltar")
lua.execute(f"{WIN}:destroy()")
print("6d) erro do servidor e falta de resposta liberam o Salvar, com aviso")

# g) admin apaga
check(lua.eval(f'(function() RZGaleria.Server.apagar(__player, {{ id = "{art_id}" }}); return __lastReply("Ana").args.motivo end)()') == "sem_permissao",
      "jogador comum nao pode apagar")
lua.execute("getPlayer = function() return __admin end")
check(P["UI_RZGaleria_Menu_Apagar"] in menu_names("__quadro"), "admin deveria ver 'Apagar obra'")
lua.execute(f'RZGaleria.Client.cache["{art_id}"] = {{ id = "{art_id}" }}')
menu_pick(P["UI_RZGaleria_Menu_Apagar"])
check(last("Chefe")[0] == "apagada" and lua.eval(f'RZGaleria.Client.cache["{art_id}"] == nil'), "admin apagou e o cache limpou")
gone = lua.eval(f'__moddata.RZGaleria.obras["{art_id}"]')
check(gone.apagada and gone.px is None and gone.autor == "Ana" and gone.apagadaPor == "Chefe", "registro fica, desenho some")
lua.execute(f'RZGaleria.Server.ver(__player2, {{ id = "{art_id}" }})')
check(last("Beto")[1].motivo == "apagada", "ver obra apagada deveria recusar")
lua.execute("getPlayer = function() return __player end")
print("6e) admin apaga (registro fica, desenho some); jogador comum nao pode")


# ---------------------------------------------------------------------------------------------------
# 5) Previas
# ---------------------------------------------------------------------------------------------------
def shot(name, outdir):
    o2 = frame()
    wx, wy = win_xy()
    ww, wh = lua.eval(f"{WIN}.width"), lua.eval(f"{WIN}.height")
    K.rasterize(o2, name, outdir, crop=(int(wx) - 8, int(wy) - 8, int(wx + ww) + 8, int(wy + wh) + 8), scale=1)


def previews(outdir):
    lua.execute("__md.RZGaleria_Rascunho = nil; RZGaleria.debugPaint()")
    move(-1000, -1000)
    shot("galeria_vazia.png", outdir)
    lua.execute("RZGaleria.debugPaint()")   # sem rascunho -> vazia de novo
    lua.execute(f"""
      __md.RZGaleria_Rascunho = {{ w = 32, h = 32, pal = 1, px = '{draft.px}', titulo = 'Pôr do sol' }}
      RZGaleria.debugPaint()
      {WIN}.editor:setTool("bucket")
    """)
    move(*cell_center(12, 14))
    shot("galeria_desenho.png", outdir)
    lua.execute(f"{WIN}.canvas.showGrid = false; {WIN}.editor:setTool('brush'); {WIN}.editor:setColor(5)")
    move(*cell_center(12, 14))
    shot("galeria_sem_grade.png", outdir)
    lua.execute(f"{WIN}:destroy()")
    lua.execute(f"""RZGaleriaViewWindow.open({{ id = "x", w = 32, h = 32, pal = 1, px = '{draft.px}',
                     titulo = "Pôr do sol", autor = "Ana" }})""")
    o2 = frame_el("RZGaleriaViewWindow.instance")
    vx, vy = lua.eval("RZGaleriaViewWindow.instance:getX()"), lua.eval("RZGaleriaViewWindow.instance:getY()")
    vw, vh = lua.eval("RZGaleriaViewWindow.instance.width"), lua.eval("RZGaleriaViewWindow.instance.height")
    K.rasterize(o2, "galeria_ver.png", outdir, crop=(int(vx) - 8, int(vy) - 8, int(vx + vw) + 8, int(vy + vh) + 8), scale=1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    previews(args.out)
    print(f"imagens em {args.out}")
    if failures:
        print(f"\n{len(failures)} FALHA(S)")
        sys.exit(1)
    print("\nTodos os testes do RZ_Galeria passaram.")


if __name__ == "__main__":
    main()
