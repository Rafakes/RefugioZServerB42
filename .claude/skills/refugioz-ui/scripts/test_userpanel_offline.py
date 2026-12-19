#!/usr/bin/env python3
"""Teste offline do PAINEL DE UTILIZADOR (RZUI/Skin/UserPanel.lua, opcao skin_panels).

Carrega o Lua REAL do jogo instalado (ISUI/UserPanel/ISUserPanelUI.lua e ISUI/ISTickBox.lua) sobre
o motor de UI simulado, com um botao e uma caixa acrescentados por "mods" (como o ZonesRefugioZ e
o BetterSafehouse fazem), e confere:
  1. ligada: faixa de titulo + linha vermelha, titulo dentro da faixa, todos os botoes vestidos
     (com o icone certo, inclusive o do mod), caixas de selecao com o visto verde do kit e sem a
     textura vanilla do visto;
  2. o clique dos botoes e o da caixa seguem os do vanilla;
  3. desligada: desenho identico ao vanilla (mesmas operacoes);
  4. erro forcado no desenho do kit cai no vanilla sem derrubar o painel;
  5. previas PNG ligada / desligada (com o mouse sobre uma caixa).

Requisitos: pip install lupa pillow. Uso: python test_userpanel_offline.py [--out DIR] [--game DIR]
"""
import argparse
import pathlib
import sys
import tempfile

import test_kit_offline as K

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
DEFAULT_GAME = pathlib.Path(r"C:\Program Files (x86)\Steam\steamapps\common\ProjectZomboid")

ap = argparse.ArgumentParser()
ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
ap.add_argument("--game", type=pathlib.Path, default=DEFAULT_GAME)
ARGS = ap.parse_args()
UI = ARGS.game / "media" / "lua" / "client" / "ISUI"
if not (UI / "UserPanel" / "ISUserPanelUI.lua").exists():
    print(f"jogo nao encontrado em {ARGS.game}; teste pulado (use --game).")
    sys.exit(0)

from PIL import Image  # noqa: E402
_orig_tex = K.tex_img


def _tex_img(path):
    if (K.MOD / path).exists():
        return _orig_tex(path)
    if path not in K.tex_cache:
        K.tex_cache[path] = Image.new("RGBA", (8, 8), (150, 150, 150, 255))
    return K.tex_cache[path]


K.tex_img = _tex_img

PT = {
    "UI_mainscreen_userpanel": "PAINEL DE UTILIZADOR", "UI_userpanel_factionpanel": "Painel da Facção",
    "IGUI_FactionUI_CreateFaction": "Criar Fação", "UI_userpanel_tickets": "Bilhetes",
    "IGUI_AdminPanel_SeeServerOptions": "Ver Opções do Servidor", "IGUI_UserPanel_ShowConnectionInfo": "Exibir info. de ligação",
    "IGUI_UserPanel_ShowServerInfo": "Exibir info. do servidor", "UI_btn_close": "FECHAR",
    "IGUI_SafehouseUI_Safehouse": "Safehouse",
}
lua.globals().__pt = lua.table_from(PT)

lua.execute(r'''
function getText(k, ...) return __pt[k] or k end
local realGetTexture = getTexture
function getTexture(p)
  return realGetTexture(p) or { path = p, getWidth = function() return 16 end, getHeight = function() return 16 end }
end
function ISUIElement:getChildren() return self.children end
function ISButton:setWidthToTitle() end
function ISButton:setTitle(t) self.title = t end
function getSoundManager() return { playUISound = function() end } end
local core = getCore()
function getCore() local c = core
  c.getGoodHighlitedColor = function() return { getR = function() return 0.4 end, getG = function() return 0.9 end, getB = function() return 0.4 end } end
  c.getOptionFontSizeReal = function() return 2 end
  return c end
Faction = { isAlreadyInFaction = function() return false end, canCreateFaction = function() return true end }
SafeHouse = { hasSafehouse = function() return nil end }
function getServerOptions() return { getBoolean = function() return true end, getInteger = function() return 0 end } end
Capability = { SeePublicServerOptions = 1 }
function getPlayer() return { getRole = function() return { hasCapability = function() return true end } end } end
__conn, __srv = false, true
function isShowConnectionInfo() return __conn end
function isShowServerInfo() return __srv end
function setShowConnectionInfo(v) __conn = v end
function setShowServerInfo(v) __srv = v end
ISToolTip = { new = function() error("dica nao esperada no teste") end }

-- ISPanel:prerender real (ISPanel.lua): par corpo + contorno, variantes Static
function ISPanel:prerender()
  if self.background then
    self:drawRectStatic(0, 0, self.width, self.height, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b)
    self:drawRectBorderStatic(0, 0, self.width, self.height, self.borderColor.a, self.borderColor.r, self.borderColor.g, self.borderColor.b)
  end
end
''')
for f in ("ISTickBox.lua", "UserPanel/ISUserPanelUI.lua"):
    lua.execute(f'dofile([[{(UI / f).as_posix()}]])')
# ISTickBox:new monta a tabela na mao (sem ISPanel.new): no jogo o objeto Java cuida de visivel/filhos
lua.execute(r'''
local tickNew = ISTickBox.new
function ISTickBox:new(...)
  local o = tickNew(self, ...)
  o.visible = true; o.children = {}
  return o
end
''')
lua.execute('package.loaded["ISUI/ISTickBox"] = true; package.loaded["ISUI/UserPanel/ISUserPanelUI"] = true')

# "mods": botao sem internal num campo (como o ZonesRefugioZ) e uma caixa a mais (como o BetterSafehouse)
lua.execute(r'''
local origCreate = ISUserPanelUI.create
function ISUserPanelUI:create()
  origCreate(self)
  local y = self.cancel.y
  local btn = ISButton:new(self.cancel.x, y, self.cancel.width, self.cancel.height, "Informações dos Outposts", self, function() __outposts = true end)
  btn:initialise(); btn:instantiate(); self:addChild(btn); self.zrzOutpostInfoButton = btn
  y = y + self.cancel.height + 10
  local tick = ISTickBox:new(self.cancel.x, y, self.cancel.width, self.cancel.height, "", self, function() end)
  tick:initialise(); tick:instantiate(); tick:addOption("Show safehouse area"); tick.enable = false
  self:addChild(tick); self.bsTick = tick
  y = y + self.cancel.height + 10
  self.cancel:setY(y)
  self:setHeight(y + self.cancel.height + 11)
end
''')

lua.execute('require "RZUI/Skin/UserPanel"')
check(lua.eval('RZUI.UserPanel ~= nil'), "Skin/UserPanel nao carregou")

lua.execute(r'''
__up = ISUserPanelUI:new(40, 40, 200, 350, {})
__up:initialise(); __up:addToUIManager()
''')


def set_skin(on):
    lua.execute(f'PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("skin_panels").value = {"true" if on else "false"}')


def frame():
    ops.clear()
    lua.execute("__frame(__up)")
    return list(ops)


def texs(o):
    return [x[1] for x in o if x[0] == "tex"]


def icons(o):
    return {p.split("/")[-1].rsplit("_", 1)[0] for p in texs(o) if "/RZUI/icons/" in p}


def shot(name, pad=6):
    o = frame()
    x, y = lua.eval("__up.x"), lua.eval("__up.y")
    w, h = lua.eval("__up.width"), lua.eval("__up.height")
    K.rasterize(o, name, ARGS.out, crop=(int(x) - pad, int(y) - pad, int(x + w) + pad, int(y + h) + pad), scale=1)
    return o


ARGS.out.mkdir(parents=True, exist_ok=True)

# ---------- 3) desligada = vanilla (antes de qualquer quadro ligado: nada foi vestido ainda) -----
set_skin(False)
lua.execute("__mousemove({__up}, -1000, -1000)")
vanilla = frame()
check(not icons(vanilla), "desligada: icones do kit apareceram")
check(any(x[0] == "tex" and "Tickbox_Tick" in x[1] for x in vanilla), "vanilla: visto do jogo nao foi desenhado")

# ---------- 1) ligada --------------------------------------------------------------------------
set_skin(True)
frame()                    # 1o quadro veste os filhos
on = frame()
ic = icons(on)
for want in ("users", "mail", "gear", "close", "check"):
    check(want in ic, f"ligada: icone {want} ausente ({sorted(ic)})")
check(not any("Tickbox_Tick" in p for p in texs(on)), "ligada: visto vanilla ainda desenhado")
check(lua.eval("__up.zrzOutpostInfoButton.iconName") is None,
      "texto longo: o botao do mod devia ficar sem icone para o titulo caber")
check(not any(o[0] == "text" and o[1].endswith("...") for o in on), "ligada: algum titulo foi truncado")
n_btn = lua.eval('''(function() local n = 0
  for _, c in ipairs(__up.children) do if c.onclick and getmetatable(c) == RZUI.SkinButton then n = n + 1 end end
  return n end)()''')
check(n_btn == 5, f"ligada: esperava 5 botoes vestidos, achei {n_btn}")
band = lua.eval("RZUI.UserPanel.bandH()")
x0, y0 = lua.eval("__up.x"), lua.eval("__up.y")
accent = [o for o in on if o[0] == "rect" and abs(o[6] - 0.82) < 0.01 and o[4] == 2]
check(any(o[2] == y0 + band - 2 for o in accent), "ligada: linha vermelha sob o titulo ausente")
title = [o for o in on if o[0] == "text" and o[1] == "PAINEL DE UTILIZADOR"]
check(len(title) == 1 and title[0][3] + K.FONT_H[2] <= y0 + band - 2 and title[0][9] == "c",
      f"ligada: titulo fora da faixa ({title})")
first_btn_y = lua.eval("__up.factionBtn.y")
check(band <= first_btn_y, f"faixa ({band}) invade o 1o botao (y={first_btn_y})")
check(lua.eval("__up.factionBtn.title") == "Criar Fação", "titulo do botao mudou")

# ---------- 2) cliques -------------------------------------------------------------------------
lua.execute("__up.zrzOutpostInfoButton.pressed = true; __up.zrzOutpostInfoButton:onMouseUp(1, 1)")
check(lua.eval("__outposts == true"), "clique do botao do mod se perdeu")
lua.execute("__up.showConnectionInfo.mouseOverOption = 1; __up.showConnectionInfo:onMouseDown(1, 1); __up.showConnectionInfo:onMouseUp(1, 1)")
check(lua.eval("__conn == true"), "clique da caixa nao chamou o vanilla")
lua.execute("__up.showConnectionInfo.mouseOverOption = 0")

# ---------- 3b) desligar com o painel ja vestido volta ao vanilla ----------------------------------
set_skin(False)
again = frame()
check(not icons(again), "desligada depois de vestida: icones do kit")
check(any(x[0] == "tex" and "Tickbox_Tick" in x[1] for x in again), "desligada depois de vestida: visto vanilla sumiu")
set_skin(True)

# ---------- 4) erro forcado ----------------------------------------------------------------------
lua.execute('__saveIcon = RZUI.Icons.draw; RZUI.Icons.draw = function() error("boom") end')
ok = lua.eval('(function() return pcall(__frame, __up) end)()')
check(ok, "erro do kit derrubou o painel")
lua.execute('RZUI.Icons.draw = __saveIcon; RZUI.Skin.state.panels.errors = 0; RZUI.Skin.state.panels.disabled = false')

# ---------- 5) previas ---------------------------------------------------------------------------
lua.execute("__mousemove({__up}, __up.x + 20, __up.showServerInfo:absY() + 8)")
lua.execute("__up.showServerInfo.mouseOverOption = 1")
shot("userpanel_skin.png")
set_skin(False)
shot("userpanel_vanilla.png")
set_skin(True)

print(f"previas em {ARGS.out}")
if failures:
    print(f"\n{len(failures)} FALHA(S)")
    sys.exit(1)
print("\nOK: painel de utilizador")
