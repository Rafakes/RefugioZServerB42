#!/usr/bin/env python3
"""Teste offline da barra de icones do HUD (RZUI.HudDock, RZ_UIKit).

Carrega o Lua REAL do kit + HudDock sobre o motor de UI simulado e confere:

  1. registro: itens em ordem (grupo "main" antes de "events", depois `order`), divisor entre grupos,
     itens com visible() = false ficam de fora, tamanho da barra segue a lista;
  2. clique abre (onClick), arrastar (> 6 px) move a barra toda e NAO abre, posicao salva no modData;
  3. minimizar: um botao so (apps) com a soma dos selos e a pior cor; clique no lancador reabre;
  4. girar: botao direito na alca deixa a barra horizontal; salvo no modData;
  5. canto reservado (CLIENT/ADMIN) e bordas da tela: a barra nunca fica la;
  6. cresce para o centro: na metade de baixo, um item novo empurra a barra para cima (base fixa);
  7. callback com erro nao derruba a barra; opcao "hud_dock" de Mod Options; getItemRect;
  8. os mods do servidor registram o que devem (RankingZ, FactionsZ, NPCZ, TsT: ids e ordem);
  9. previas PNG (aberta, minimizada, horizontal, dica).

Requisitos: pip install lupa pillow. Uso: python test_hud_dock_offline.py [--out DIR]
"""
import argparse
import pathlib
import re
import sys
import tempfile

import test_kit_offline as K   # motor simulado + rasterizador

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
REPO = K.REPO
MODS = REPO / "Contents" / "mods"
from PIL import Image  # noqa: E402

TEX_DIRS = [K.MOD, MODS / "RankingZ" / "42", MODS / "FactionsZ" / "42", MODS / "NPCZ" / "42",
            MODS / "TheSurvivalTriade" / "42"]


def _find(path):
    for d in TEX_DIRS:
        if (d / path).exists():
            return d / path
    return None


def _tex_img(path):
    if path not in K.tex_cache:
        K.tex_cache[path] = Image.open(_find(path)).convert("RGBA")
    return K.tex_cache[path]


K.tex_img = _tex_img
K.G.__tex_exists = lambda path: _find(path) is not None

lua.execute("""
  __modData = {}
  __player = { getModData = function() return __modData end }
  function getPlayer() return __player end
  __ticks = {}
  Events = Events or {}
  Events.OnTick = { Add = function(fn) table.insert(__ticks, fn) end,
                    Remove = function(fn) for i = #__ticks, 1, -1 do if __ticks[i] == fn then table.remove(__ticks, i) end end end }
  __added = {}
  local oldAdd = ISUIElement.addToUIManager
  function ISUIElement:addToUIManager() self.javaObject = true; table.insert(__added, self); oldAdd(self) end
  function ISUIElement:removeFromUIManager() self.removed = true; self.javaObject = nil end
  require "RZUI/HudDock"
""")


def opt(on):
    lua.execute(f'PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("hud_dock").value = {"true" if on else "false"}')


def dock_frame():
    return K.frame([lua.eval("RZUI.HudDock.instance")])


def tick():
    """Um quadro: prerender (layout/posicao) + render."""
    return dock_frame()


def cells(kind=None):
    n = lua.eval("#RZUI.HudDock.instance.cells")
    out = []
    for i in range(1, n + 1):
        c = lua.eval(f"RZUI.HudDock.instance.cells[{i}]")
        if kind is None or c.kind == kind:
            out.append(c)
    return out


lua.execute("getMouseX = function() return __mouse.x end; getMouseY = function() return __mouse.y end")


def mouse(x, y):
    lua.execute(f"__mousemove({{RZUI.HudDock.instance}}, {x}, {y})")


def press(cell, dx=0, dy=0, right=False):
    """Clique (ou arrasto de dx,dy) no centro de uma celula, em coordenadas locais da barra."""
    cx, cy = int(cell.x + cell.w / 2), int(cell.y + cell.h / 2)
    ax, ay = lua.eval("RZUI.HudDock.instance:absX()"), lua.eval("RZUI.HudDock.instance:absY()")
    mouse(ax + cx, ay + cy)
    if right:
        lua.execute(f"RZUI.HudDock.instance:onRightMouseUp({cx}, {cy})")
        return
    lua.execute(f"RZUI.HudDock.instance:onMouseDown({cx}, {cy})")
    # Quadros no meio do clique, como no jogo: a lista de celulas e refeita a cada prerender.
    tick()
    if dx or dy:
        steps = 4
        for i in range(1, steps + 1):
            # O jogo move o mouse de verdade; a barra le a posicao absoluta.
            lua.execute(f"__mouse.x, __mouse.y = {ax + cx + dx * i / steps}, {ay + cy + dy * i / steps}")
            lua.execute(f"RZUI.HudDock.instance:onMouseMove({dx / steps}, {dy / steps})")
            tick()
    ux, uy = lua.eval("RZUI.HudDock.instance:getMouseX()"), lua.eval("RZUI.HudDock.instance:getMouseY()")
    lua.execute(f"RZUI.HudDock.instance:onMouseUp({ux}, {uy})")


def reset():
    lua.execute("""
      RZUI.HudDock.remove(); RZUI.HudDock.items = {}
      __modData = {}
      __clicks = {}
      __mousemove({}, -1000, -1000)
    """)
    opt(True)


def register_sample(events=True):
    lua.execute("""
      function __click(id) return function() table.insert(__clicks, id) end end
      local click = __click
      RZUI.HudDock.register({ id = "rankingz", order = 10, texture = "media/ui/RankingZ/RankingZ_Icon.png", inset = 0.16,
                              tooltip = "Ranking Z", onClick = click("rankingz") })
      RZUI.HudDock.register({ id = "factionsz", order = 20, texture = "media/ui/FactionsZ/FactionsZ_Icon.png", inset = 0.14,
                              tooltip = "Faccoes", onClick = click("factionsz"),
                              badge = function() return __unread or 0, "accent" end })
      RZUI.HudDock.register({ id = "npcz", order = 30, texture = "media/ui/NPCZ/NPCZ_RosterIcon.png",
                              tooltip = "NPCs", onClick = click("npcz"), visible = function() return __npcs ~= false end,
                              badge = function() return 9, "warn" end })
      RZUI.HudDock.register({ id = "tst_missions", order = 40, texture = "media/textures/UI/TsT_MissionsIcon.png", inset = 0.05,
                              tooltip = "Missoes (F9)", onClick = click("tst_missions"),
                              attention = function() return __hint ~= false end })
    """)
    if events:
        lua.execute("""
          local click = __click
          RZUI.HudDock.register({ id = "tst_weekend", group = "events", order = 110,
                                  texture = "media/textures/UI/TsT_WeekendIcon.png", inset = 0.06,
                                  tooltip = "PREMIO: DESAFIO DE NATAL\\n23769 / 40000 zumbis",
                                  border = function() return "gold" end,
                                  progress = function() return 23769 / 40000, "gold" end,
                                  onClick = click("tst_weekend"), visible = function() return __event ~= false end })
        """)


# ---------- 1) registro e ordem ------------------------------------------------------------------
reset()
check(lua.eval("RZUI.HudDock.enabled()") is True, "a opcao hud_dock deveria vir ligada")
# ordem de registro embaralhada de proposito
lua.execute("""
  RZUI.HudDock.register({ id = "ev", group = "events", order = 1, icon = "star" })
  RZUI.HudDock.register({ id = "b", order = 20, icon = "shield" })
  RZUI.HudDock.register({ id = "a", order = 10, icon = "trophy" })
""")
tick()
ids = [c["def"].id for c in cells("item")]
check(ids == ["a", "b", "ev"], f"ordem errada: {ids}")
kinds = [c.kind for c in cells()]
check(kinds == ["grip", "item", "item", "sep", "item", "toggle"], f"celulas: {kinds}")
w, h = lua.eval("RZUI.HudDock.instance.width"), lua.eval("RZUI.HudDock.instance.height")
check(w == 44, f"largura da barra vertical deveria ser 44, veio {w}")
expected_h = 4 + 12 + 4 + 3 * 36 + 3 * 4 + 4 + 4 + 16 + 4
check(h == expected_h, f"altura deveria ser {expected_h}, veio {h}")
lua.execute("RZUI.HudDock.items.b.visible = function() return false end")
tick()
check([c["def"].id for c in cells("item")] == ["a", "ev"], "item com visible() = false deveria sumir")
check(lua.eval("RZUI.HudDock.instance.height") < h, "a barra deveria encolher sem o item")
lua.execute("RZUI.HudDock.unregister('a'); RZUI.HudDock.unregister('b'); RZUI.HudDock.unregister('ev')")
o = tick()
check(len(o) == 0, "sem itens a barra nao desenha nada")
print("1) registro: ordem por grupo e order, divisor, visible(), tamanho segue a lista, vazia nao desenha")

# ---------- 2) clique x arrasto ------------------------------------------------------------------
reset()
register_sample()
lua.execute("RZUI.HudDock.instance:setX(400); RZUI.HudDock.instance:setY(200)")
tick()
items = {c["def"].id: c for c in cells("item")}
press(items["factionsz"])
check(list(lua.eval("__clicks").values()) == ["factionsz"], "clique deveria chamar o onClick do item")
x0, y0 = lua.eval("RZUI.HudDock.instance.x"), lua.eval("RZUI.HudDock.instance.y")
press(items["rankingz"], dx=60, dy=40)
check(len(lua.eval("__clicks")) == 1, "arrastar NAO deveria abrir nada")
x1, y1 = lua.eval("RZUI.HudDock.instance.x"), lua.eval("RZUI.HudDock.instance.y")
check((x1 - x0, y1 - y0) == (60, 40), f"a barra deveria andar 60,40 (andou {x1 - x0},{y1 - y0})")
check(lua.eval("__modData.RZUI_HudDock.x") == 460 and lua.eval("__modData.RZUI_HudDock.y") == 240,
      "posicao deveria ficar salva no modData")
press(items["npcz"], dx=2, dy=1)
check(list(lua.eval("__clicks").values())[-1] == "npcz", "tremida de ate 6 px ainda e clique")
print("2) clique abre, arrastar move a barra toda e salva, tremida pequena conta como clique")

# ---------- 3) minimizar -------------------------------------------------------------------------
lua.execute("__unread = 2")
tick()
press(cells("toggle")[0])
check(lua.eval("RZUI.HudDock.isCollapsed()") is True, "a seta deveria minimizar")
check(lua.eval("__modData.RZUI_HudDock.collapsed") is True, "minimizada deveria ficar salva")
o = tick()
kinds = [c.kind for c in cells()]
check(kinds == ["grip", "launcher", "toggle"], f"minimizada: {kinds}")
check(lua.eval("RZUI.HudDock.instance.height") == 4 + 12 + 4 + 36 + 4 + 16 + 4, "altura minimizada")
total, worst, att = lua.eval("(function() return {RZUI.HudDock.summary()} end)()").values()
check((total, worst, att) == (11, "warn", True), f"resumo deveria ser 11/warn/atencao, veio {total}/{worst}/{att}")
check(any(op[0] == "text" and op[1] == "11" for op in o), "o lancador deveria mostrar a soma dos selos (11)")
press(cells("launcher")[0])
check(lua.eval("RZUI.HudDock.isCollapsed()") is False, "clicar no lancador deveria abrir a barra")
print("3) minimizar: um botao com a soma (11) e a pior cor, salvo; o lancador reabre")

# ---------- 4) girar -----------------------------------------------------------------------------
tick()
press(cells("grip")[0], right=True)
tick()
check(lua.eval("RZUI.HudDock.instance.horizontal") is True, "botao direito na alca deveria girar")
check(lua.eval("__modData.RZUI_HudDock.horizontal") is True, "horizontal deveria ficar salvo")
check(lua.eval("RZUI.HudDock.instance.height") == 44, "horizontal: altura de um botao")
xs = [c.x for c in cells("item")]
check(xs == sorted(xs) and len(set(c.y for c in cells("item"))) == 1, "horizontal: itens lado a lado")
press(cells("grip")[0], right=True)
tick()
check(lua.eval("RZUI.HudDock.instance.horizontal") is False, "girar de novo volta a vertical")
print("4) girar: botao direito na alca alterna vertical/horizontal e salva")

# ---------- 5) canto reservado e bordas ----------------------------------------------------------
lua.execute("RZUI.HudDock.instance:setX(10); RZUI.HudDock.instance:setY(10)")
tick()
x, y = lua.eval("RZUI.HudDock.instance.x"), lua.eval("RZUI.HudDock.instance.y")
check(x >= 252 or y >= 252, f"a barra nao pode ficar no canto dos botoes CLIENT/ADMIN ({x},{y})")
lua.execute("RZUI.HudDock.instance:setX(5000); RZUI.HudDock.instance:setY(5000)")
tick()
x, y = lua.eval("RZUI.HudDock.instance.x"), lua.eval("RZUI.HudDock.instance.y")
w, h = lua.eval("RZUI.HudDock.instance.width"), lua.eval("RZUI.HudDock.instance.height")
check(x + w <= K.SCREEN_W and y + h <= K.SCREEN_H, "a barra deveria ficar dentro da tela")
# Barra lateral do jogo (ISEquippedItem em x=10, y=10, cresce com os botoes): por cima da nossa,
# tapava a alca e roubava os cliques. A barra tem de sair de baixo dela.
lua.execute("""
  ISEquippedItem = { instance = { javaObject = true,
    isVisible = function() return true end,
    getAbsoluteX = function() return 10 end, getAbsoluteY = function() return 10 end,
    getWidth = function() return 48 end, getHeight = function() return 470 end } }
""")
lua.execute("RZUI.HudDock.instance:setX(10); RZUI.HudDock.instance:setY(440)")
tick()
x, y = lua.eval("RZUI.HudDock.instance.x"), lua.eval("RZUI.HudDock.instance.y")
w, h = lua.eval("RZUI.HudDock.instance.width"), lua.eval("RZUI.HudDock.instance.height")
check(x >= 58 or y >= 480, f"a barra nao pode ficar por baixo da barra lateral do jogo ({x},{y})")
check(x + w <= K.SCREEN_W and y + h <= K.SCREEN_H, "fugindo da barra lateral, continua dentro da tela")
grip = cells("grip")[0]
press(grip, dx=0, dy=-60)
tick()
y2 = lua.eval("RZUI.HudDock.instance.y")
check(x >= 58 or y2 >= 480, "soltar em cima da barra lateral do jogo empurra de volta")
lua.execute("ISEquippedItem = nil")
print("5) canto CLIENT/ADMIN, barra lateral do jogo e bordas da tela respeitados")

# ---------- 6) cresce para o centro --------------------------------------------------------------
lua.execute("__event = false")
tick()
lua.execute("RZUI.HudDock.instance:setX(20); RZUI.HudDock.instance:setY(400)")
tick()
bottom0 = lua.eval("RZUI.HudDock.instance.y + RZUI.HudDock.instance.height")
lua.execute("__event = true")
tick()
bottom1 = lua.eval("RZUI.HudDock.instance.y + RZUI.HudDock.instance.height")
check(bottom0 == bottom1, f"na metade de baixo a base deveria ficar parada ({bottom0} -> {bottom1})")
lua.execute("__event = false")
tick()
lua.execute("RZUI.HudDock.instance:setX(20); RZUI.HudDock.instance:setY(260)")
tick()
top0 = lua.eval("RZUI.HudDock.instance.y")
lua.execute("__event = true")
tick()
check(lua.eval("RZUI.HudDock.instance.y") == top0, "na metade de cima o topo deveria ficar parado")
print("6) cresce para o centro: base fixa embaixo, topo fixo em cima (nao invade o chat)")

# ---------- 7) robustez, opcao, getItemRect -----------------------------------------------------
lua.execute("RZUI.HudDock.items.factionsz.badge = function() error('falhou') end")
o = tick()
check(len(o) > 0, "um callback com erro nao pode derrubar a barra")
lua.execute("RZUI.HudDock.items.factionsz.badge = function() return 0 end")
x, y, w, h = lua.eval("(function() return {RZUI.HudDock.getItemRect('tst_missions')} end)()").values()
ax, ay = lua.eval("RZUI.HudDock.instance.x"), lua.eval("RZUI.HudDock.instance.y")
c = [c for c in cells("item") if c["def"].id == "tst_missions"][0]
check((x, y, w, h) == (ax + c.x, ay + c.y, 36, 36), "getItemRect deveria dar o botao na tela")
lua.execute("RZUI.HudDock.setCollapsed(true)")
tick()
check(lua.eval("RZUI.HudDock.getItemRect('tst_missions')") is None, "minimizada: getItemRect = nil")
lua.execute("RZUI.HudDock.setCollapsed(false)")
opt(False)
check(lua.eval("RZUI.HudDock.enabled()") is False, "opcao desligada")
opt(True)
print("7) callback com erro nao derruba, getItemRect certo (nil minimizada), opcao hud_dock")

# ---------- 8) os mods registram ----------------------------------------------------------------
EXPECT = {
    MODS / "RankingZ/42/media/lua/client/RankingZ_UI_Button.lua": [("rankingz", 10)],
    MODS / "FactionsZ/42/media/lua/client/FactionsZ_UI_Button.lua": [("factionsz", 20)],
    MODS / "NPCZ/42/media/lua/client/NPCZ_24_Roster.lua": [("npcz_roster", 30)],
    MODS / "TheSurvivalTriade/42/media/lua/client/TsT_Client.lua": [("tst_missions", 40)],
    MODS / "TheSurvivalTriade/42/media/lua/client/TsT_UI_WeekendEvent.lua": [("tst_weekend", 110)],
    MODS / "TheSurvivalTriade/42/media/lua/client/TsT_UI_FishingEvent.lua": [("tst_fishing", 120)],
    MODS / "TheSurvivalTriade/42/media/lua/client/TsT_UI_DeliveryEvent.lua": [("tst_delivery", 130)],
    MODS / "TheSurvivalTriade/42/media/lua/client/TsT_UI_NpcHuntEvent.lua": [("tst_npchunt", 140)],
}
for path, pairs in EXPECT.items():
    src = path.read_text(encoding="utf-8")
    for ident, order in pairs:
        ok = re.search(r'id = "' + ident + r'"', src) or re.search(r'DOCK_ID = "' + ident + r'"', src)
        check(ok, f"{path.name}: deveria registrar o id {ident}")
        check(re.search(r"order = " + str(order) + r"\b", src), f"{path.name}: {ident} com order {order}")
    check("HudDock" in src, f"{path.name}: deveria usar RZUI.HudDock")
    check(b"\r\n" not in path.read_bytes(), f"{path.name}: deveria estar em LF")
print("8) RankingZ, FactionsZ, NPCZ e os 5 do TsT registram ids e ordem certos (fallback mantido)")


# ---------- 9) previas ---------------------------------------------------------------------------
def previews(outdir):
    def shot(name, pad=12, extra_right=0):
        o = dock_frame()
        x, y = lua.eval("RZUI.HudDock.instance.x"), lua.eval("RZUI.HudDock.instance.y")
        w, h = lua.eval("RZUI.HudDock.instance.width"), lua.eval("RZUI.HudDock.instance.height")
        K.rasterize(o, name, outdir, crop=(int(x) - pad, int(y) - pad, int(x + w) + pad + extra_right, int(y + h) + pad), scale=2)

    reset()
    register_sample()
    lua.execute("__unread = 2; __event = true; __hint = true")
    lua.execute("RZUI.HudDock.instance:setX(300); RZUI.HudDock.instance:setY(280)")
    tick(); tick()
    shot("hud_dock_aberta.png")
    c = [c for c in cells("item") if c["def"].id == "tst_weekend"][0]
    mouse(lua.eval("RZUI.HudDock.instance.x") + c.x + 10, lua.eval("RZUI.HudDock.instance.y") + c.y + 10)
    tick()
    shot("hud_dock_dica.png", extra_right=260)
    mouse(-1000, -1000)
    lua.execute("RZUI.HudDock.setCollapsed(true)")
    tick(); tick()
    shot("hud_dock_minimizada.png")
    lua.execute("RZUI.HudDock.setCollapsed(false); RZUI.HudDock.instance.horizontal = true")
    lua.execute("RZUI.HudDock.instance:setX(300); RZUI.HudDock.instance:setY(200)")
    tick(); tick()
    shot("hud_dock_horizontal.png")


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
    print("\nTodos os testes da barra de icones passaram.")


if __name__ == "__main__":
    main()
