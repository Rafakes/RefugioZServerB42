#!/usr/bin/env python3
"""Teste offline dos icones da BARRA LATERAL (RZUI/Skin/Sidebar.lua, opcao skin_sidebar).

Confere:
  1. PNGs: para cada largura do jogo (48..128) existe cada arquivo de RZUI.Sidebar.fields, com
     largura x 0,75 largura (o tamanho do botao), e o mesmo conjunto para todas as larguras;
  2. cada campo trocado existe no ISEquippedItem:new do jogo instalado (se o jogo estiver la);
  3. ligada: os campos apontam para as nossas texturas (largura certa pela textura vanilla) e o
     prerender vanilla escolhe On/Off como antes; mapa mostra "aberto" com o mapa-mundi na tela;
  4. desligada: campos e imagem do mapa voltam aos do jogo (os mesmos objetos);
  5. erro no codigo do kit: volta ao vanilla, e apos 3 erros a skin desliga;
  6. folha de previa sidebar_preview.png (barra fechada x aberta, 48 px, sobre fundo de grama).

Requisitos: pip install lupa pillow. Uso: python test_sidebar_offline.py [--out DIR] [--game DIR]
"""
import argparse
import pathlib
import re
import sys
import tempfile

import test_kit_offline as K
from PIL import Image

lua, check, failures = K.lua, K.check, K.failures
DEFAULT_GAME = pathlib.Path(r"C:\Program Files (x86)\Steam\steamapps\common\ProjectZomboid")

ap = argparse.ArgumentParser()
ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
ap.add_argument("--game", type=pathlib.Path, default=DEFAULT_GAME)
ARGS = ap.parse_args()
ARGS.out.mkdir(parents=True, exist_ok=True)

# replica minima do ISEquippedItem: campos como no :new do jogo, prerender escolhendo On/Off
lua.execute(r'''
local W = 48
__tex = {}
local realGetTexture = getTexture
function getTexture(p)
  local t = realGetTexture(p)
  if t then
    local w = tonumber(p:match("/sidebar/(%d+)/")) or 0
    t.getWidthOrig = function() return w end
    return t
  end
  if p:find("^media/ui/Sidebar/") then
    local w = tonumber(p:match("/Sidebar/(%d+)/"))
    t = { path = p, getWidthOrig = function() return w end }
    return t
  end
  return nil
end
ISEquippedItem = ISPanel:derive("ISEquippedItem")
local function vt(name) return getTexture("media/ui/Sidebar/" .. W .. "/" .. name .. "_" .. W .. ".png") end
function ISEquippedItem:new(w)
  W = w or 48
  local o = ISPanel.new(self, 0, 0, W, 600)
  o.heartIconOn = vt("Heart_On"); o.heartIconOff = vt("Heart_Off")
  o.craftingIconOn = vt("Carpentry_On"); o.craftingIconOff = vt("Carpentry_Off")
  o.mapIconOn = vt("Map_On"); o.mapIconOff = vt("Map_Off")
  o.clientIconOn = vt("Client_Icon_On"); o.clientIconOff = vt("Client_Icon_Off")
  o.movableIconPickup = vt("Furniture_Pickup")
  o.debugIconOn = vt("Debug_On")
  o.healthBtn = ISButton:new(0, 0, W, W * 0.75, "", o); o.mapBtn = ISButton:new(0, 40, W, W * 0.75, "", o)
  o.clientBtn = ISButton:new(0, 80, W, W * 0.75, "", o)
  o.mapBtn:setImage(o.mapIconOff)
  return o
end
__healthOpen, __userOpen = false, true
function ISEquippedItem:prerender()
  self.healthBtn:setImage(__healthOpen and self.heartIconOn or self.heartIconOff)
  self.clientBtn:setImage(__userOpen and self.clientIconOn or self.clientIconOff)
end
ISWorldMap_instance = nil
''')
lua.execute('require "RZUI/Skin/Sidebar"')
check(lua.eval("RZUI.Sidebar ~= nil and RZUI.Skin.state.sidebar ~= nil"), "Skin/Sidebar nao carregou")

SIDEBAR = K.MOD / "media" / "ui" / "RZUI" / "sidebar"
fields = dict(lua.eval("RZUI.Sidebar.fields").items())
widths = list(lua.eval("RZUI.Sidebar.WIDTHS").values())

# 1) PNGs -------------------------------------------------------------------------------------------
for w in widths:
    for f, name in fields.items():
        p = SIDEBAR / str(w) / f"{name}.png"
        if not p.exists():
            check(False, f"falta {p.relative_to(K.MOD)}")
            continue
        size = Image.open(p).size
        check(size == (w, round(w * 0.75)), f"{p.name} ({w}): tamanho {size}")
sets = {w: sorted(x.name for x in (SIDEBAR / str(w)).glob("*.png")) for w in widths}
check(len({tuple(v) for v in sets.values()}) == 1, "conjunto de PNGs difere entre larguras")

# 2) campos existem no jogo ---------------------------------------------------------------------------
src_file = ARGS.game / "media" / "lua" / "client" / "ISUI" / "ISEquippedItem.lua"
if src_file.exists():
    src = src_file.read_text(encoding="utf-8", errors="replace")
    for f, name in fields.items():
        check(re.search(r"o\." + f + r"\s*=\s*getTexture\(", src) is not None, f"jogo: campo {f} sumiu do ISEquippedItem:new")
        check(f'"/{name}_"' in src, f"jogo: textura {name} nao e mais usada")
    check("self.mapBtn:setImage(self.mapIconOff);" in src, "jogo: mapBtn mudou")
else:
    print("jogo nao encontrado: verificacao dos campos pulada")


def set_skin(on):
    lua.execute(f'PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("skin_sidebar").value = {"true" if on else "false"}')


def path(expr):
    return lua.eval(f"({expr}) and ({expr}).path or 'nil'")


# 3) ligada --------------------------------------------------------------------------------------------
for w in widths:
    lua.execute(f"__bar = ISEquippedItem:new({w}); __van = __bar.heartIconOff; __vanMap = __bar.mapIconOff")
    set_skin(True)
    lua.execute("__bar:prerender()")
    check(path("__bar.heartIconOff") == f"media/ui/RZUI/sidebar/{w}/Heart_Off.png", f"{w}: heartIconOff = {path('__bar.heartIconOff')}")
    check(path("__bar.healthBtn.image") == f"media/ui/RZUI/sidebar/{w}/Heart_Off.png", f"{w}: botao de saude sem a nossa textura")
    check(path("__bar.clientBtn.image") == f"media/ui/RZUI/sidebar/{w}/Client_Icon_On.png", f"{w}: CLIENT aberto sem a nossa textura")
    check("/Sidebar/" in path("__bar.debugIconOn"), f"{w}: debug nao devia mudar")
check(path("__bar.mapBtn.image").endswith("Map_Off.png") and "RZUI" in path("__bar.mapBtn.image"), "mapa fechado errado")
lua.execute("ISWorldMap_instance = { isVisible = function() return true end }; __bar:prerender()")
check(path("__bar.mapBtn.image").endswith("Map_On.png"), "mapa aberto nao mostra On")
lua.execute("ISWorldMap_instance = nil")

# 4) desligada ----------------------------------------------------------------------------------------
set_skin(False)
lua.execute("__bar:prerender()")
check(lua.eval("__bar.heartIconOff == __van"), "desligada: heartIconOff nao voltou ao objeto vanilla")
check(lua.eval("__bar.mapBtn.image == __vanMap"), "desligada: mapa nao voltou")
check("/Sidebar/" in path("__bar.healthBtn.image"), "desligada: botao de saude ainda com a nossa textura")
set_skin(True)
lua.execute("__bar:prerender()")
check("RZUI" in path("__bar.heartIconOff"), "religada: nao voltou a nossa")

# 5) erro ----------------------------------------------------------------------------------------------
lua.execute('__saveW = RZUI.Sidebar.widthFor; RZUI.Sidebar.widthFor = function() error("boom") end')
lua.execute("__bar2 = ISEquippedItem:new(64)")
for _ in range(3):
    ok = lua.eval("(function() return pcall(__bar2.prerender, __bar2) end)()")
    check(ok, "erro do kit derrubou a barra")
check("/Sidebar/" in path("__bar2.heartIconOff"), "com erro: devia ficar com a textura vanilla")
check(lua.eval("RZUI.Skin.state.sidebar.disabled == true"), "3 erros nao desativaram a skin")
lua.execute("__bar:prerender()")
check(lua.eval("__bar.heartIconOff == __van"), "skin desativada: a barra ja vestida nao voltou ao vanilla")
lua.execute('RZUI.Sidebar.widthFor = __saveW; RZUI.Skin.state.sidebar.disabled = false; RZUI.Skin.state.sidebar.errors = 0')

# 6) previa ------------------------------------------------------------------------------------------
order = ["Heart", "Carpentry", "Build", "Furniture", "Search", "AnimalZone", "Map", "Client_Icon", "Admin_Icon"]
gap = 14
h = 36
sheet = Image.new("RGBA", (48 * 2 + 60, len(order) * (h + gap) + gap), (64, 84, 52, 255))
for i, n in enumerate(order):
    for j, st in enumerate(("Off", "On")):
        im = Image.open(SIDEBAR / "48" / f"{n}_{st}.png").convert("RGBA")
        sheet.alpha_composite(im, (20 + j * 68, gap + i * (h + gap)))
sheet = sheet.resize((sheet.width * 2, sheet.height * 2), Image.NEAREST)
sheet.save(ARGS.out / "sidebar_preview.png")
print(f"   previa: {ARGS.out / 'sidebar_preview.png'}")

if failures:
    print(f"\n{len(failures)} FALHA(S)")
    sys.exit(1)
print("\nOK: barra lateral")
