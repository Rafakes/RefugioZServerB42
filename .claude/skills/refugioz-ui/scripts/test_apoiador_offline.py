#!/usr/bin/env python3
"""Teste offline da janela PASSE E APOIADOR (RZ_Apoiador) sobre o motor de UI simulado do kit.

Confere:
  1. Config + Client carregam sobre o kit e abrir pede o estado (RequestState);
  2. temporada ativa no dia 3: cartoes dos dias liberados e nao resgatados sao clicaveis
     (gratis sempre; passe so com passe), resgatados nao; clicar envia Claim com trilha/dia;
  3. regua com um no por dia da uniao das trilhas;
  4. sem passe nenhum cartao da trilha do passe e clicavel;
  5. tela estreita: a linha do tempo rola (roda do mouse), so cartao visivel inteiro e clicavel;
  6. previas PNG: antes de comecar, ativa com passe, sem passe, encerrada, estreita.

Requisitos: pip install lupa pillow. Uso: python test_apoiador_offline.py [--out DIR]
"""
import argparse
import json
import pathlib
import sys
import tempfile

import test_kit_offline as K

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
REPO = K.REPO
APO = REPO / "Contents" / "mods" / "RZ_Apoiador" / "42"
APO_CLIENT = APO / "media" / "lua" / "client"
APO_SHARED = APO / "media" / "lua" / "shared"

SCREEN = {"w": 1440, "h": 1000}

from PIL import Image  # noqa: E402


def tex_path(path):
    for base in (APO, K.MOD):
        p = base / path
        if p.exists():
            return p
    return None


def _tex_img(path):
    if path not in K.tex_cache:
        K.tex_cache[path] = Image.open(tex_path(path)).convert("RGBA")
    return K.tex_cache[path]


K.tex_img = _tex_img
lua.globals().__tex_exists = lambda path: tex_path(path) is not None
lua.globals().__screen = lua.table_from(SCREEN)

lua.execute(f'''
package.path = "{APO_SHARED.as_posix()}/?.lua;{APO_CLIENT.as_posix()}/?.lua;" .. package.path
function getCore() return {{ getScreenWidth = function() return __screen.w end, getScreenHeight = function() return __screen.h end }} end
function ISCollapsableWindow:close() self:setVisible(false) end
ISCollapsableWindow.onMouseUp = ISCollapsableWindow.onMouseUp or function() end
package.loaded["ISUI/ISTextEntryBox"] = true
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
package.loaded["ISUI/ISLabel"] = true
ISLabel = ISPanel:derive("ISLabel")
__handlers = {{}}
local function ev(name) return {{ Add = function(f) __handlers[name] = f end }} end
Events.OnServerCommand = ev("OnServerCommand")
Events.OnCreatePlayer = ev("OnCreatePlayer")
Events.OnGameBoot = ev("OnGameBoot")
Events.OnKeyPressed = ev("OnKeyPressed")
__sent = {{}}
function isClient() return true end
function isServer() return false end
function getPlayer() return {{}} end
function getSoundManager() return {{ playUISound = function() end }} end
function sendClientCommand(player, module, command, args) table.insert(__sent, {{ module = module, command = command, args = args }}) end
function getScriptManager() return {{ FindItem = function() return nil end }} end
''')

lua.execute('require "RZ_Apoiador/Client"')
check(lua.eval("RZApoWindow ~= nil"), "RZApoWindow nao foi definida sobre o kit")
W = "RZApoWindow.instance"


def sent(command=None):
    n = lua.eval("#__sent")
    out = [(lua.eval(f"__sent[{i}].command"), lua.eval(f"__sent[{i}].args and __sent[{i}].args.track"),
            lua.eval(f"__sent[{i}].args and __sent[{i}].args.day")) for i in range(1, n + 1)]
    return [c for c in out if command is None or c[0] == command]


def frame():
    ops.clear()
    lua.execute(f"__frame({W})")
    return list(ops)


def push_state(day=3, has_pass=True, admin=True, before=False, ended=False, free=(1,), pas=()):
    # temporada de 14 dias; serverTime posicionado no dia pedido
    lua.execute(f"""
      local start = os.time({{ year = 2026, month = 12, day = 1, hour = 0 }})
      local finish = start + 14 * 86400 - 1
      local now = start + ({day} - 1) * 86400 + 3600 * 5
      if {str(before).lower()} then now = start - (5 * 86400 + 12 * 3600) end
      if {str(ended).lower()} then now = finish + 3600 end
      local active = now >= start and now <= finish
      __handlers.OnServerCommand("RZ_Apoiador", "state", {{
        season = {{ valid = true, id = "t01", name = "Temporada 1", active = active,
          started = now >= start, ended = now > finish,
          day = (now >= start) and (math.floor((now - start) / 86400) + 1) or 0, length = 14,
          startEpoch = start, endEpoch = finish }},
        hasPass = {str(has_pass).lower()}, passSource = {'"manual"' if has_pass else 'nil'},
        passExpiresAt = {('finish' if has_pass else 'nil')},
        claimedFree = {{ {",".join(map(str, free))} }}, claimedPass = {{ {",".join(map(str, pas))} }},
        isAdmin = {str(admin).lower()}, serverTime = now,
      }})
    """)


def use_ptbr():
    strings = json.loads((APO_SHARED / "Translate" / "PTBR" / "UI.json").read_text(encoding="utf-8"))
    lua.globals().__ptbr = lua.table_from(strings)
    lua.execute('''
      function getText(k, ...)
        local s = __ptbr[k]
        if not s then return k end
        local args = { ... }
        return (s:gsub("%%(%d)", function(n) return tostring(args[tonumber(n)] or "") end))
      end
    ''')
    import re
    src = (APO_CLIENT / "RZ_Apoiador" / "Client.lua").read_text(encoding="utf-8")
    missing = sorted({k for k in re.findall(r'tr\("([A-Za-z_]+)"', src) if "UI_RZAPO_" + k not in strings})
    check(not missing, f"chaves sem traducao PT-BR: {missing}")


use_ptbr()

# 1) abrir
lua.execute("__sent = {}")
lua.execute("RZApoWindow.toggle()")
check(lua.eval(f"{W} ~= nil and {W}:getIsVisible()"), "janela nao abriu")
check([c[0] for c in sent()] == ["requestState"], f"abrir deveria pedir o estado 1x: {sent()}")
print("1) abre e pede o estado")

# 2) ativa, dia 3, com passe: gratis 2,3 + passe 1,2,3 clicaveis
push_state(day=3, has_pass=True, free=(1,), pas=())
frame(); frame()
cards = sorted((lua.eval(f"{W}.cards[{i}].track"), lua.eval(f"{W}.cards[{i}].day"))
               for i in range(1, lua.eval(f"#{W}.cards") + 1))
check(cards == [("free", 2), ("free", 3), ("pass", 1), ("pass", 2), ("pass", 3)], f"cartoes clicaveis errados: {cards}")
lua.execute("__sent = {}")
lua.execute(f"local c = {W}.cards[1]; {W}:onMouseUp(c.x + 4, c.y + 4)")
s = sent("claim")
check(len(s) == 1 and s[0][1] is not None and s[0][2] is not None, f"clique deveria enviar 1 Claim: {s}")
print("2) dia 3 com passe: 5 cartoes clicaveis; clique envia Claim", s)

# 3) regua
o = frame()
day_nodes = [x[1] for x in o if x[0] == "text" and str(x[1]).startswith("DIA ")]
check(len(day_nodes) >= 9, f"regua deveria ter os 9 dias: {day_nodes}")
print("3) regua com", len(set(day_nodes)), "dias distintos")

# 4) sem passe
push_state(day=3, has_pass=False, admin=False, free=(1,), pas=())
frame()
tracks = {lua.eval(f"{W}.cards[{i}].track") for i in range(1, lua.eval(f"#{W}.cards") + 1)}
check(tracks == {"free"}, f"sem passe so a trilha gratis e clicavel: {tracks}")
print("4) sem passe: so a trilha gratis")


# 6) previas
def shot(name, outdir):
    lua.execute(f"__mousemove({{{W}}}, -1000, -1000)")
    frame(); frame()
    o2 = frame()
    wx, wy = lua.eval(f"{W}:getX()"), lua.eval(f"{W}:getY()")
    ww, wh = lua.eval(f"{W}.width"), lua.eval(f"{W}.height")
    K.rasterize(o2, name, outdir, crop=(int(wx) - 8, int(wy) - 8, int(wx + ww) + 8, int(wy + wh) + 8), scale=1)


def hover_shot(name, outdir):
    lua.execute(f"local c = {W}.cards[1]; if c then __mousemove({{{W}}}, {W}:getX() + c.x + 10, {W}:getY() + c.y + 10) end")
    frame()
    o2 = frame()
    wx, wy = lua.eval(f"{W}:getX()"), lua.eval(f"{W}:getY()")
    ww, wh = lua.eval(f"{W}.width"), lua.eval(f"{W}.height")
    K.rasterize(o2, name, outdir, crop=(int(wx) - 8, int(wy) - 8, int(wx + ww) + 8, int(wy + wh) + 8), scale=1)


def reopen():
    lua.execute(f"if {W} then {W}:removeFromUIManager() end RZApoWindow.instance = nil; RZApoWindow.toggle()")


def previews(outdir):
    K.SCREEN_W, K.SCREEN_H = SCREEN["w"], SCREEN["h"]
    reopen()
    push_state(before=True, has_pass=True)
    shot("apoiador_antes.png", outdir)
    push_state(day=3, has_pass=True, free=(1,), pas=(1,))
    shot("apoiador_ativa_passe.png", outdir)
    hover_shot("apoiador_hover.png", outdir)
    push_state(day=8, has_pass=False, admin=False, free=(1, 2, 3, 5), pas=())
    shot("apoiador_sem_passe.png", outdir)
    push_state(ended=True, has_pass=True, free=(1, 2, 3, 5, 7, 10, 14), pas=(1, 2, 3, 5, 7))
    shot("apoiador_encerrada.png", outdir)

    # 5) tela estreita: rola
    SCREEN["w"] = 900
    lua.globals().__screen = lua.table_from(SCREEN)
    reopen()
    push_state(day=3, has_pass=True, free=(1,), pas=())
    frame()
    check(lua.eval(f"{W}.maxScroll") > 0, "tela estreita deveria rolar")
    before = lua.eval(f"#{W}.cards")
    t = f"{W}.timelineRect"
    lua.execute(f"__mousemove({{{W}}}, {W}:getX() + {t}.x + 20, {W}:getY() + {t}.y + 60); {W}:onMouseWheel(3)")
    frame()
    check(lua.eval(f"{W}.scrollX") > 0, "roda do mouse deveria rolar")
    print("5) tela estreita rola; cartoes clicaveis", before, "->", lua.eval(f"#{W}.cards"))
    lua.execute(f"{W}.scrollX = 0")
    shot("apoiador_estreita.png", outdir)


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
    print("\nTodos os testes do RZ_Apoiador passaram.")


if __name__ == "__main__":
    main()
