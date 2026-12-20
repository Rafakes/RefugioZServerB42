#!/usr/bin/env python3
"""Teste offline da BARRA LATERAL nas cores do kit (RZUI/Skin/Sidebar.lua, opcao skin_sidebar).

Icones redesenhados do servidor (media/ui/RZUI/sidebar, import_sidebar_icons.py) sobre um fundo do
kit; sem o nosso PNG, o icone do jogo tingido. Replica do ISEquippedItem com os campos e o prerender
do jogo (icones vanilla lidos da instalacao). Confere:
  0. os 27 PNGs existem nas 5 larguras, com largura x 0,75 largura;
  1. cada botao e campo de RZUI.Sidebar.buttons / modeFiles ainda existe no ISEquippedItem do jogo;
  2. ligada: fechado = nosso Off + fundo `window`; aberto = nosso On + fundo `hover` + linha vermelha;
     modo do mobiliario = nosso icone do modo; tudo sem tinta; mapa aberto com o mapa-mundi; botao
     escondido sem fundo; reserva sem PNG = icone Off do jogo tingido (`label` / `text`);
  3. desligada: imagem e tinta voltam as do jogo (tinta original, Off/On vanilla, sem fundo);
  4. erro no kit: vanilla restaurado; 3 erros desligam a skin;
  5. previa sidebar_preview.png: vanilla | kit fechado | kit aberto, 48 px.

Requisitos: pip install lupa pillow. Uso: python test_sidebar_offline.py [--out DIR] [--game DIR]
"""
import argparse
import pathlib
import re
import sys
import tempfile

import test_kit_offline as K
from PIL import Image

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
DEFAULT_GAME = pathlib.Path(r"C:\Program Files (x86)\Steam\steamapps\common\ProjectZomboid")

ap = argparse.ArgumentParser()
ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
ap.add_argument("--game", type=pathlib.Path, default=DEFAULT_GAME)
ARGS = ap.parse_args()
ARGS.out.mkdir(parents=True, exist_ok=True)
SIDEBAR = ARGS.game / "media" / "ui" / "Sidebar" / "48"
if not SIDEBAR.exists():
    print(f"jogo nao encontrado em {ARGS.game}; teste pulado (use --game).")
    sys.exit(0)

_orig_tex = K.tex_img


def _tex_img(path):
    if path.startswith("media/ui/Sidebar/"):
        if path not in K.tex_cache:
            K.tex_cache[path] = Image.open(ARGS.game / path).convert("RGBA")
        return K.tex_cache[path]
    return _orig_tex(path)


K.tex_img = _tex_img
K.SCREEN_W, K.SCREEN_H = 400, 800

FILES = {
    "inventoryTexture": "Inventory", "heartIcon": "Heart", "craftingIcon": "Carpentry", "moveableIconBuild": "Build",
    "movableIcon": "Furniture", "searchIcon": "Search", "zoneIcon": "AnimalZone", "mapIcon": "Map",
    "clientIcon": "Client_Icon", "adminIcon": "Admin_Icon", "warIcon": "War",
}
lua.globals().__files = lua.table_from(FILES)

lua.execute(r'''
local W, H = 48, 36
local realGetTexture = getTexture
function getTexture(p)
  local t = realGetTexture(p)
  if t then
    local w = tonumber(p:match("/sidebar/(%d+)/")) or 48
    t.getWidthOrig = function() return w end
    t.getHeightOrig = function() return math.floor(w * 0.75 + 0.5) end
    return t
  end
  if p:find("^media/ui/Sidebar/") then return { path = p, getWidthOrig = function() return W end, getHeightOrig = function() return H end } end
  return nil
end
function ISUIElement:drawTexture(t, x, y, a, r, g, b)
  __rec("tex", t.path, self:absX() + x, self:absY() + y, t:getWidthOrig(), t:getHeightOrig(), a, r, g, b)
end
-- ISButton:render do jogo (so a parte da imagem: centrada no tamanho original, com textureColor)
local newBtn = ISButton.new
function ISButton:new(...) local o = newBtn(self, ...); o.textureColor = { r = 1, g = 1, b = 1, a = 1 }; return o end
function ISButton:render()
  if self.image then
    self:drawTexture(self.image, self.width / 2 - self.image:getWidthOrig() / 2, self.height / 2 - self.image:getHeightOrig() / 2,
      self.textureColor.a, self.textureColor.r, self.textureColor.g, self.textureColor.b)
  end
end

ISEquippedItem = ISPanel:derive("ISEquippedItem")
local function vt(n) return getTexture("media/ui/Sidebar/48/" .. n .. "_48.png") end
__open = {}
__btns = { "invBtn", "healthBtn", "craftingBtn", "buildBtn", "movableBtn", "searchBtn", "zoneBtn", "mapBtn", "clientBtn", "adminBtn", "warManagerBtn" }
local prefix = { invBtn = "inventoryTexture", healthBtn = "heartIcon", craftingBtn = "craftingIcon", buildBtn = "moveableIconBuild",
  movableBtn = "movableIcon", searchBtn = "searchIcon", zoneBtn = "zoneIcon", mapBtn = "mapIcon", clientBtn = "clientIcon",
  adminBtn = "adminIcon", warManagerBtn = "warIcon" }
function ISEquippedItem:new(x)
  local o = ISPanel.new(self, x or 10, 10, W, 600)
  o.background = false
  for f, n in pairs(__files) do o[f .. "On"] = vt(n .. "_On"); o[f .. "Off"] = vt(n .. "_Off") end
  o.movableIconPickup = vt("Furniture_Pickup")
  local y = 0
  for _, name in ipairs(__btns) do
    local b = ISButton:new(0, y, W, H, "", o); o:addChild(b); o[name] = b
    y = y + H + 8
  end
  o.mapBtn:setImage(o.mapIconOff)
  return o
end
function ISEquippedItem:prerender()
  for name, p in pairs(prefix) do
    if name ~= "mapBtn" then
      local st = __open[name]
      if st == "pickup" then self[name]:setImage(self.movableIconPickup)
      else self[name]:setImage(st and self[p .. "On"] or self[p .. "Off"]) end
    end
  end
end
ISWorldMap_instance = nil
''')
lua.execute('require "RZUI/Skin/Sidebar"')
check(lua.eval("RZUI.Sidebar ~= nil and RZUI.Skin.state.sidebar ~= nil"), "Skin/Sidebar nao carregou")

defs = [dict(d.items()) for d in lua.eval("RZUI.Sidebar.buttons").values()]

# 1) campos existem no jogo -------------------------------------------------------------------------
src = (ARGS.game / "media" / "lua" / "client" / "ISUI" / "ISEquippedItem.lua").read_text(encoding="utf-8", errors="replace")
for d in defs:
    check(re.search(r"self\." + d["btn"] + r"\s*=\s*ISButton:new\(", src) is not None, f"jogo: botao {d['btn']} sumiu")
    for k in ("on", "off"):
        check(re.search(r"o\." + d[k] + r"\s*=\s*getTexture\(", src) is not None, f"jogo: campo {d[k]} sumiu")
check("self.mapBtn:setImage(self.mapIconOff);" in src, "jogo: mapBtn mudou")


def set_skin(on):
    lua.execute(f'PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("skin_sidebar").value = {"true" if on else "false"}')


def frame(expr="__bar"):
    ops.clear()
    lua.execute(f"__frame({expr})")
    return list(ops)


def img(btn):
    return lua.eval(f"__bar.{btn}.image and __bar.{btn}.image.path or 'nil'")


def tint(btn):
    t = lua.eval(f"__bar.{btn}.textureColor")
    return (round(t.r, 2), round(t.g, 2), round(t.b, 2))


LABEL, TEXT = (0.72, 0.72, 0.75), (0.94, 0.94, 0.95)


def accents(o):
    return sum(1 for x in o if x[0] == "rect" and abs(x[6] - 0.82) < 0.01 and abs(x[7] - 0.14) < 0.01)


# 0) PNGs ----------------------------------------------------------------------------------------------
OURS = K.MOD / "media" / "ui" / "RZUI" / "sidebar"
files = dict(lua.eval("RZUI.Sidebar.files").items())
modes = dict(lua.eval("RZUI.Sidebar.modeFiles").items())
names = [f"{n}_{st}" for n in files.values() for st in ("Off", "On")] + list(modes.values())
check(len(names) == 27, f"esperava 27 PNGs, a skin pede {len(names)}")
for w in lua.eval("RZUI.Sidebar.WIDTHS").values():
    for n in names:
        f = OURS / str(w) / f"{n}.png"
        check(f.exists() and Image.open(f).size == (w, round(w * 0.75)), f"PNG ausente ou tamanho errado: {w}/{n}.png")
for field in modes:
    check(re.search(r"o\." + field + r"\s*=\s*getTexture\(", src) is not None, f"jogo: campo {field} sumiu")

NEUTRAL = (1, 1, 1)

# 2) ligada ---------------------------------------------------------------------------------------------
lua.execute("__bar = ISEquippedItem:new(10)")
set_skin(True)
lua.execute('__open = { healthBtn = true, clientBtn = true, movableBtn = "pickup" }')
o = frame()
check(img("healthBtn") == "media/ui/RZUI/sidebar/48/Heart_On.png", f"aberto devia usar o nosso On: {img('healthBtn')}")
check(img("craftingBtn") == "media/ui/RZUI/sidebar/48/Carpentry_Off.png", f"fechado devia usar o nosso Off: {img('craftingBtn')}")
check(img("movableBtn") == "media/ui/RZUI/sidebar/48/Furniture_Pickup.png", f"modo do mobiliario: {img('movableBtn')}")
check(all(tint(b) == NEUTRAL for b in ("healthBtn", "craftingBtn", "movableBtn", "clientBtn")), "os nossos icones nao levam tinta")
check(accents(o) == 3, f"esperava 3 linhas vermelhas (saude, CLIENT, mobiliario), achei {accents(o)}")
tex_ops = [x for x in o if x[0] == "tex" and "/sidebar/" in x[1].lower()]
check(len(tex_ops) == 11 and all("/RZUI/sidebar/" in x[1] for x in tex_ops), f"esperava 11 icones nossos desenhados: {[x[1] for x in tex_ops]}")
first_tex = next(i for i, x in enumerate(o) if x[0] == "tex" and "/RZUI/sidebar/" in x[1])
check(any(x[0] == "rect" for x in o[:first_tex]), "fundo nao foi pintado antes dos icones")
lua.execute("ISWorldMap_instance = { isVisible = function() return true end }")
o = frame()
check(img("mapBtn") == "media/ui/RZUI/sidebar/48/Map_On.png" and accents(o) == 4, "mapa aberto nao aparece aberto")
lua.execute("ISWorldMap_instance = nil")
lua.execute("__bar.adminBtn:setVisible(false)")
n_bg = len([x for x in frame() if x[0] == "rect"])
lua.execute("__bar.adminBtn:setVisible(true)")
check(n_bg < len([x for x in frame() if x[0] == "rect"]), "botao escondido ainda ganhou fundo")

# reserva: sem o nosso PNG, icone do jogo tingido
lua.execute('__saveTex = RZUI.Sidebar.tex; RZUI.Sidebar.tex = function() return nil end')
lua.execute('__open = { healthBtn = true, movableBtn = "pickup" }')
frame()
check(img("healthBtn").endswith("Heart_Off_48.png") and tint("healthBtn") == TEXT, "reserva aberta: icone Off do jogo tingido text")
check(img("craftingBtn").endswith("Carpentry_Off_48.png") and tint("craftingBtn") == LABEL, "reserva fechada: icone Off do jogo tingido label")
check(img("movableBtn").endswith("Furniture_Pickup_48.png") and tint("movableBtn") == NEUTRAL, "reserva do modo: icone do jogo sem tinta")
lua.execute('RZUI.Sidebar.tex = __saveTex; __open = { healthBtn = true, clientBtn = true, movableBtn = "pickup" }')
frame()


# transparencia do fundo: regiao propria, padrao 60%, ate 100% (so o contorno)
def set_op(v):
    lua.execute(f'PZAPI.ModOptions:getOptions("RZ_UIKit_Opacity"):getOption("opacity_sidebar").value = {v}')


check(lua.eval('(RZUI.Opacity.limits("sidebar"))') == 100 and lua.eval('select(2, RZUI.Opacity.limits("sidebar"))') == 60,
      "regiao sidebar deveria ir ate 100 com padrao 60")
lua.execute('__open = {}')
fills = lambda o: [x for x in o if x[0] == "rect" and abs(x[6] - 0.10) < 0.01 and abs(x[7] - 0.10) < 0.01]
set_op(0)
a0 = max(x[5] for x in fills(frame()))
set_op(60)
a60 = max(x[5] for x in fills(frame()))
check(abs(a60 - a0 * 0.4) < 0.01, f"60% deveria deixar o fundo com 40% do alfa ({a0} -> {a60})")
set_op(100)
o = frame()
check(not fills(o) and any(x[0] == "tex" and "/RZUI/corners/" in x[1] for x in o), "100%: fundo devia sumir e o contorno ficar")
set_op(60)

# ops para a previa (antes de desligar)
lua.execute('__open = {}')
off_ops = frame()
lua.execute('__open = { invBtn = true, healthBtn = true, craftingBtn = true, buildBtn = true, movableBtn = true, searchBtn = true, zoneBtn = true, clientBtn = true, adminBtn = true, warManagerBtn = true }')
lua.execute("ISWorldMap_instance = { isVisible = function() return true end }")
on_ops = frame()
lua.execute("ISWorldMap_instance = nil")

# 3) desligada ------------------------------------------------------------------------------------------
set_skin(False)
lua.execute('__open = {}')
van_ops = frame()
lua.execute('__open = { healthBtn = true }')
o = frame()
check(img("healthBtn").endswith("Heart_On_48.png") and tint("healthBtn") == (1, 1, 1), "desligada: saude nao voltou ao vanilla")
check(tint("craftingBtn") == (1, 1, 1), "desligada: tinta nao voltou")
check(not [x for x in o if x[0] == "rect"], "desligada: fundos ainda pintados")
check(lua.eval("rawget(__bar.healthBtn, '_rzuiSideTint') == nil"), "desligada: estado salvo ficou no botao")

# 4) erro ---------------------------------------------------------------------------------------------
set_skin(True)
frame()
lua.execute('__saveState = RZUI.Sidebar.state; RZUI.Sidebar.state = function() error("boom") end')
for _ in range(3):
    ok = lua.eval("(function() return pcall(__bar.prerender, __bar) end)()")
    check(ok, "erro do kit derrubou a barra")
check(tint("healthBtn") == (1, 1, 1), "com erro: tinta devia voltar ao vanilla")
check(lua.eval("RZUI.Skin.state.sidebar.disabled == true"), "3 erros nao desativaram a skin")
lua.execute('RZUI.Sidebar.state = __saveState; RZUI.Skin.state.sidebar.disabled = false; RZUI.Skin.state.sidebar.errors = 0')

# 5) previa: tres colunas lado a lado ---------------------------------------------------------------
cols = []
for name, op_list in (("van", van_ops), ("off", off_ops), ("on", on_ops)):
    K.rasterize(op_list, f"_sidebar_{name}.png", ARGS.out, crop=(2, 4, 66, 18 + 11 * 44), scale=1)
    cols.append(Image.open(ARGS.out / f"_sidebar_{name}.png").copy())
    (ARGS.out / f"_sidebar_{name}.png").unlink()
sheet = Image.new("RGB", (sum(c.width for c in cols) + 20, cols[0].height), (40, 40, 40))
x = 0
for c in cols:
    sheet.paste(c, (x, 0))
    x += c.width + 10
sheet = sheet.resize((sheet.width * 2, sheet.height * 2), Image.NEAREST)
sheet.save(ARGS.out / "sidebar_preview.png")
print(f"   previa: {ARGS.out / 'sidebar_preview.png'} (vanilla | kit fechado | kit aberto)")

if failures:
    print(f"\n{len(failures)} FALHA(S)")
    sys.exit(1)
print("\nOK: barra lateral")
