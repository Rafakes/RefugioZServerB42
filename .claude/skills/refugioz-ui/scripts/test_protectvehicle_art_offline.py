#!/usr/bin/env python3
"""Teste offline das ilustracoes do kit (RZUI.Art) dentro do ProtectVehicle.

O ProtectVehicle e outro repositorio (Workshop/ProtectVehicle, ao lado deste); sem ele o teste
so avisa e sai. Carrega PV_UIStyle + PV_UIShared + PV_SlotsWindow + PV_UserManagerMain REAIS
sobre o motor de UI simulado do kit e confere:
  1. com o kit: S.art desenha; a janela de slots mostra a garagem no cartao "Seu limite" e a
     chave quando nao ha aluguel; o texto do limite encolhe para nao passar sob a garagem;
  2. janela principal: lista vazia (vaga vazia + titulo + dica), previa sem selecao (escudo +
     pedido) e selo do titulo (documento + chip) quando um titulo esta selecionado;
  3. sem o kit (RZUI.Art ausente): S.art devolve false, nada de arte e os textos continuam;
  4. previas PNG.

Requisitos: pip install lupa pillow. Uso: python test_protectvehicle_art_offline.py [--out DIR]
"""
import argparse
import json
import pathlib
import sys
import tempfile

import test_kit_offline as K

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
PV_ROOT = K.REPO.parent / "ProtectVehicle" / "Contents" / "mods" / "ProtectVehicle" / "42.20"
PV_CLIENT = PV_ROOT / "media" / "lua" / "client"
PV_SHARED = PV_ROOT / "media" / "lua" / "shared"

if not PV_CLIENT.exists():
    print(f"ProtectVehicle nao encontrado em {PV_ROOT}; teste pulado.")
    sys.exit(0)

strings = {}
for lang in ("PTBR",):
    for f in ("UI.json", "IG_UI.json"):
        strings.update(json.loads((PV_SHARED / "Translate" / lang / f).read_text(encoding="utf-8")))
lua.globals().__ptbr = lua.table_from(strings)

lua.execute(f'''
package.path = "{PV_CLIENT.as_posix()}/?.lua;" .. package.path
function getText(k, ...)
  local s = __ptbr[k]
  if not s then return k end
  local args = {{ ... }}
  return (s:gsub("%%(%d)", function(n) return tostring(args[tonumber(n)] or "") end))
end
function isClient() return true end
function isServer() return false end
function getTimestamp() return 1000000 end
function getPlayer() return nil end
function ISButton:setEnable(b) self.enable = b end
function ISUIElement:removeChild(c)
  for i = #self.children, 1, -1 do if self.children[i] == c then table.remove(self.children, i) end end
end
function ISButton:setTitle(t) self.title = t end
function ISCollapsableWindow:close() self:setVisible(false) end
PV = PV or {{}}
PV.getUIFontScale = function() return 1 end
''')

lua.execute('require "UI/PV_UIShared"')
lua.execute('require "UI/PV_SlotsWindow"')
check(lua.eval("PV.UI.S.kit == true"), "PV deveria detectar o kit")
check(lua.eval("PV.UI.S.hasArt('vehicles/garagem')") is True, "S.hasArt deveria achar a garagem")

W = "PV.UI.SlotsInstance"


def frame(expr):
    ops.clear()
    lua.execute(f"__frame({expr})")
    return list(ops)


def texs(o):
    return [x[1] for x in o if x[0] == "tex"]


def set_slots(rentals):
    lua.execute(f"""
      PV.mySlots = {{ enabled = true, base = 2, rented = {len(rentals) and 2 or 0}, grace = 0, used = 3,
        supporter = false, tierBase = 2, tierSupporter = 5, maxRented = 4, currency = "zPoints",
        balance = 1250, days = 7, graceHours = 24, claimTimeoutHours = 336,
        packs = {{ {{ slots = 1, price = 300 }}, {{ slots = 2, price = 550 }} }},
        rentals = {{ {",".join("{ slots = 1, expires = 1000000 + 86400 * 3 }" for _ in rentals)} }} }}
    """)


def shot(expr, name, outdir, pad=8):
    lua.execute(f"__mousemove({{{expr}}}, -1000, -1000)")
    frame(expr)
    o = frame(expr)
    x, y = lua.eval(f"{expr}:getX()"), lua.eval(f"{expr}:getY()")
    w, h = lua.eval(f"{expr}.width"), lua.eval(f"{expr}.height")
    K.rasterize(o, name, outdir, crop=(int(x) - pad, int(y) - pad, int(x + w) + pad, int(y + h) + pad), scale=1)
    return o


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    # 1) janela de slots, sem aluguel e com aluguel
    set_slots([])
    lua.execute("PV.UI.OpenSlots()")
    check(lua.eval(f"{W} ~= nil"), "janela de slots nao abriu")
    lua.execute(f"{W}:refreshAll(); {W}:rebuildRentalRows()")
    o = shot(W, "pv_slots_vazio.png", args.out)
    arts = texs(o)
    check(any("art/vehicles/garagem" in t for t in arts), "cartao Seu limite sem a garagem")
    check(any("art/vehicles/chave" in t for t in arts), "sem aluguel deveria mostrar a chave")
    # o texto do limite nao pode entrar na area da garagem
    gx = min(x[2] for x in o if x[0] == "tex" and "garagem" in x[1])
    gy0 = min(x[3] for x in o if x[0] == "tex" and "garagem" in x[1])
    texts = [x for x in o if x[0] == "text" and gy0 - 30 <= x[3] <= gy0 + 90 and x[2] < gx]
    over = [t[1] for t in texts if t[2] + K.FONT_W[int(t[8])] * len(t[1]) > gx + 1]
    check(not over, f"texto do limite passa sob a garagem: {over}")
    print("1) slots: garagem no limite, chave sem aluguel, texto nao invade a imagem")

    set_slots([1, 1])
    lua.execute(f"{W}:refreshAll(); {W}:rebuildRentalRows()")
    o = shot(W, "pv_slots_alugueis.png", args.out)
    check(not any("art/vehicles/chave" in t for t in texs(o)), "com aluguel nao deveria mostrar a chave")

    # 2) estados vazios da janela principal (sem montar a janela inteira: paineis de amostra)
    lua.execute("""
      for _, m in ipairs({ "ISScrollingListBox", "ISTextEntryBox", "ISModalDialog", "ISTextBox", "ISUI3DScene" }) do
        package.loaded["ISUI/" .. m] = true
        _G[m] = _G[m] or ISPanel:derive(m)
      end
    """)
    lua.execute('require "UI/PV_UserManagerMain"')
    lua.execute("""
      __list = ISPanel:new(80, 120, 280, 240); __list:initialise(); __list.items = {}; __list.selected = 0
      __list.prerender = function(p) PV.UI.S.fill(p, 0, 0, p.width, p.height, "card", "content") end
      __list.render = function(p) PV.UI.UserManagerMain.drawEmptyVehicles({}, p) end
      __list:addToUIManager()
      __card = PV.UI.CardPanel:new(400, 120, 420, 240, getText("UI_PV_Section_Preview"))
      __card:initialise()
      __card.render = function(p) PV.UI.UserManagerMain.drawPreviewEmpty({}, p) end
      __card:addToUIManager()
    """)
    o1 = shot("__list", "pv_lista_vazia.png", args.out)
    check(any("art/vehicles/vaga_vazia" in t for t in texs(o1)), "lista vazia sem a vaga vazia")
    check(any(x[0] == "text" and x[1] == strings["UI_PV_User_EmptyTitle"] for x in o1), "lista vazia sem o titulo")
    o2 = shot("__card", "pv_previa_vazia.png", args.out)
    check(any("art/vehicles/protegido" in t for t in texs(o2)), "previa sem selecao sem o escudo")
    lua.execute("__card.render = function(p) PV.UI.UserManagerMain.drawPreviewDocBadge({}, p) end")
    o4 = shot("__card", "pv_previa_titulo.png", args.out)
    check(any("art/vehicles/titulo" in t for t in texs(o4)), "titulo selecionado sem o selo do documento")
    tag = strings["IGUI_PV_DocTag"].strip("[]")
    check(any(x[0] == "text" and x[1] == tag for x in o4), f"selo do titulo sem o texto {tag!r}")
    print("2) janela principal: lista vazia, previa sem selecao e selo do titulo")

    # 3) sem o kit: S.art false e os textos seguem
    lua.execute("__artBackup = RZUI.Art; RZUI.Art = nil")
    check(lua.eval("PV.UI.S.art(__list, 'vehicles/garagem', 0, 0, 40)") is False, "sem RZUI.Art S.art deveria dar false")
    o3 = frame("__list")
    check(not any("art/" in t for t in texs(o3)), "sem o kit nao deveria desenhar arte")
    check(any(x[0] == "text" and x[1] == strings["UI_PV_User_EmptyTitle"] for x in o3), "sem o kit o texto deveria ficar")
    lua.execute("RZUI.Art = __artBackup")
    print("3) sem RZUI.Art: nada de arte, textos mantidos")

    print(f"imagens em {args.out}")
    if failures:
        print(f"\n{len(failures)} FALHA(S)")
        sys.exit(1)
    print("\nTodos os testes de arte do ProtectVehicle passaram.")


if __name__ == "__main__":
    main()
