#!/usr/bin/env python3
"""Teste offline da janela do RZ_PerfStorm (monitor de desempenho do servidor via Storm).

Carrega os arquivos Lua REAIS do mod (Client, Window, AdminButton) sobre o motor de UI simulado do kit
(test_kit_offline) e confere:
  1. carrega sem erro; sem permissao o open() avisa e nao abre;
  2. abrir pede a aba ativa UMA vez; 1 s depois pede de novo (poll), nao antes;
  3. sem resposta por 4 s o status vira "sem servidor"; a resposta volta ao "ao vivo";
  4. dados de cada aba (Lua, Comandos, ModData, Quadrados) viram linhas com colunas formatadas;
     ms/s alto vira estado (warn/bad) na coluna certa;
  5. trocar de aba / ordenacao / janela manda pedido novo com os parametros certos;
     Zerar manda reset=true;
  6. aba Servidor esconde lista e botoes de ordenacao e desenha os cartoes;
  7. resposta de outro modulo ou de outra aba e ignorada;
  8. botao no painel de admin: aparece so com permissao e abre a janela;
  9. previas PNG de todas as abas (texto PT-BR real).

Requisitos: pip install lupa pillow. Uso: python test_perfstorm_offline.py [--out DIR]
"""
import argparse
import json
import pathlib
import sys
import tempfile

import test_kit_offline as K   # motor simulado + rasterizador

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
REPO = K.REPO
PS = REPO / "Contents" / "mods" / "RZ_PerfStorm" / "42"
PS_CLIENT = PS / "media" / "lua" / "client"
PTBR = json.loads((PS / "media" / "lua" / "shared" / "Translate" / "PTBR" / "UI.json").read_text(encoding="utf-8"))

lua.globals().__ptbr = lua.table_from(PTBR)

lua.execute(f'''
package.path = "{PS_CLIENT.as_posix()}/?.lua;" .. package.path

function isClient() return true end
local kitGetText = getText
function getText(k, ...)
  local s = __ptbr[k]
  if not s then return kitGetText(k) end
  local args = {{...}}
  for i = 1, #args do s = string.gsub(s, "%%" .. i, tostring(args[i])) end
  return s
end

local oldAdd = ISUIElement.addToUIManager
function ISUIElement:addToUIManager() self.javaObject = true; oldAdd(self) end
function ISCollapsableWindow:close() self:setVisible(false) end
function ISButton:setEnable(b) self.enable = b end
function ISButton:setTitle(t) self.title = t end

-- rede
__sent = {{}}
__onServer = {{}}
Events.OnServerCommand = {{ Add = function(f) table.insert(__onServer, f) end }}
function sendClientCommand(a, b, c, d)
  if type(a) == "string" then table.insert(__sent, {{ module = a, command = b, args = c }})
  else table.insert(__sent, {{ module = b, command = c, args = d }}) end
end
function __server(module, command, args) for _, f in ipairs(__onServer) do f(module, command, args) end end

-- permissao
Capability = {{ GetStatistic = "GetStatistic" }}
__cap = false
function getPlayer()
  return {{
    getRole = function() return {{ hasCapability = function(_, c) return __cap and c == "GetStatistic" end }} end,
    getAccessLevel = function() return __cap and "admin" or "" end,
  }}
end
__toasts = {{}}
RZUI.Toast = RZUI.Toast or {{}}
function RZUI.Toast.show(t, k) table.insert(__toasts, {{ t, k }}) end

-- painel de admin minimo do jogo
package.loaded["ISUI/AdminPanel/ISAdminPanelUI"] = true
ISAdminPanelUI = ISPanel:derive("ISAdminPanelUI")
function ISAdminPanelUI:create()
  self.cancel = ISButton:new(10, 200, 150, 24, "Cancelar", self, ISAdminPanelUI.onOptionMouseDown)
  self.cancel.internal = "CANCEL"
  self:addChild(self.cancel)
end
__vanillaClicks = 0
function ISAdminPanelUI:onOptionMouseDown(button) __vanillaClicks = __vanillaClicks + 1 end
''')

lua.execute('require "RZ_PerfStorm/Client"')
lua.execute('require "RZ_PerfStorm/Window"')
lua.execute('require "RZ_PerfStorm/AdminButton"')
check(lua.eval("RZPerfStorm ~= nil and RZPerfStorm_Window ~= nil and ISAdminPanelUI._rzPerfStormHooked == true"),
      "Client/Window/AdminButton nao carregaram")
print("1) Client, Window e AdminButton carregam sobre o kit")


def nsent():
    return lua.eval("#__sent")


def last(field):
    return lua.eval(f"__sent[#__sent].args.{field}")


def advance(ms):
    lua.execute(f"__now = __now + {ms}")


def frame():
    ops.clear()
    lua.execute("__frame(RZPerfStorm_Window.instance)")
    return list(ops)


W = "RZPerfStorm_Window.instance"

# ---------- 1b) sem permissao ------------------------------------------------------------------
lua.execute("RZPerfStorm.open()")
check(lua.eval("RZPerfStorm_Window.instance == nil"), "abriu sem permissao")
check(lua.eval("#__toasts") == 1 and lua.eval("__toasts[1][2]") == "bad", "sem permissao nao avisou com toast 'bad'")

# ---------- 2) abrir e poll --------------------------------------------------------------------
lua.execute("__cap = true")
lua.execute("RZPerfStorm.open()")
check(lua.eval(f"{W} ~= nil and {W}:getIsVisible()"), "janela nao abriu")
check(nsent() == 1, f"abrir deveria mandar 1 pedido, mandou {nsent()}")
check(lua.eval("__sent[1].module") == "RZPerfStorm" and lua.eval("__sent[1].command") == "req", "pedido com modulo/comando errado")
check(last("tab") == "lua" and last("sort") == 1 and last("win") == 10 and last("reset") is None, "parametros do 1o pedido")
frame()
check(nsent() == 1, "frame logo depois nao deveria pedir de novo")
advance(1000)
frame()
check(nsent() == 2, "depois de 1 s deveria pedir de novo")
print("2) abrir pede 1x; poll a cada 1 s")

# ---------- 3) sem servidor ---------------------------------------------------------------------
check(lua.eval("RZPerfStorm.linkState()") == "waiting", "estado inicial deveria ser waiting")
advance(4000)
frame()
check(lua.eval("RZPerfStorm.linkState()") == "noserver", "sem resposta por 4 s deveria virar noserver")
frame_ops = frame()
texts = [o[1] for o in frame_ops if o and o[0] == "text"] if frame_ops and isinstance(frame_ops[0], tuple) else []


def lua_rows_lua(n, hot=False):
    rows = []
    for i in range(1, n + 1):
        v = 300.0 if (hot and i == 1) else 60.0 / i
        rows.append(f'{{mod="Mod{i:02d}", where="server/Mod{i:02d}/Arquivo_com_nome_comprido_{i}.lua:{i * 10}", v={v}, n={i * 30}, m={v / 5}, t={v * 40}, tn={i * 900}}}')
    return "{" + ",".join(rows) + "}"


def hist(n=60, base=5):
    return "{" + ",".join(str(base + (i % 7)) for i in range(n)) + "}"


lua.execute(f'__server("RZPerfStorm", "res", {{tab="lua", on=true, since=125000, win=10, sort=1, winMs=420.5, winN=8000, keys=312, hist={hist()}, rows={lua_rows_lua(25, hot=True)}}})')
check(lua.eval("RZPerfStorm.linkState()") == "ok", "resposta deveria voltar para ok")
print("3) sem resposta -> aviso; resposta -> ao vivo")

# ---------- 4) linhas -----------------------------------------------------------------------------
check(lua.eval(f"#{W}.items") == 25, "aba Lua deveria ter 25 linhas")
check(lua.eval(f"{W}.items[1].c1") == "Mod01", "coluna Mod")
check(lua.eval(f"{W}.items[1].n[2]") == "30.0", f"ms/s da linha 1 (300/10) = {lua.eval(W + '.items[1].n[2]')}")
check(lua.eval(f"{W}.items[1].state[2]") == "bad", "30 ms/s deveria ser 'bad'")
check(lua.eval(f"{W}.items[2].state[2]") is None, "3 ms/s nao deveria ter estado")
lua.execute(f'__server("RZPerfStorm", "res", {{tab="lua", win=10, rows={{{{mod="A", where="x.lua:1", v=80, n=1, m=80, t=80, tn=1}}}}}})')
check(lua.eval(f"{W}.items[1].state[2]") == "warn", "8 ms/s deveria ser 'warn'")
lua.execute(f'__server("RZPerfStorm", "res", {{tab="lua", on=true, since=125000, win=10, sort=1, winMs=420.5, winN=8000, keys=312, hist={hist()}, rows={lua_rows_lua(25, hot=True)}}})')
print("4) linhas e estados das colunas")

# ---------- 7) ignorados --------------------------------------------------------------------------
lua.execute('__server("OutroMod", "res", {tab="lua", rows={}})')
lua.execute('__server("RZPerfStorm", "res", {tab="cmd", win=10, rows={{name="X", sub="y", dir="rx", v=10, n=1, m=10, t=10, tn=1}}})')
check(lua.eval(f"#{W}.items") == 25, "resposta de outro modulo/aba nao deveria mexer na lista")
print("7) outro modulo / outra aba ignorados")

# ---------- 5) controles ---------------------------------------------------------------------------
lua.execute("__sent = {}")
lua.execute(f"{W}.tabs:setActive('cmd')")
check(lua.eval(f"{W}.tab") == "cmd" and nsent() == 1 and last("tab") == "cmd", "trocar de aba deveria pedir a aba nova")
check(lua.eval(f"#{W}.items") == 1 and lua.eval(f"{W}.items[1].c2") == "X / y", "aba Comandos deveria usar o cache da resposta anterior")
lua.execute(f"{W}:onSort({W}.sortButtons[3])")
check(last("sort") == 3, "ordenar por chamadas deveria pedir sort=3")
check(lua.eval(f"{W}.sortButtons[3].kind") == "primary" and lua.eval(f"{W}.sortButtons[1].kind") == "neutral",
      "so o botao de ordenacao ativo deveria ser primary")
lua.execute(f"{W}:onWindow()")
check(last("win") == 30, "trocar janela deveria pedir win=30")
lua.execute(f"{W}:onReset()")
check(last("reset") is True, "Zerar deveria mandar reset=true")
print("5) aba, ordenacao, janela e zerar mandam os parametros certos")

# ---------- 6) Servidor -------------------------------------------------------------------------
lua.execute(f"{W}.tabs:setActive('world')")
check(not lua.eval(f"{W}.list:getIsVisible()"), "aba Servidor deveria esconder a lista")
check(not lua.eval(f"{W}.sortButtons[1]:getIsVisible()"), "aba Servidor deveria esconder ordenacao")
lua.execute(f'__server("RZPerfStorm", "res", {{tab="world", win=30, since=5000, tps=8.4, tickAvg=119.0, tickMax=480.0, hist={hist(60, 4)}, players=37, zombies=4210, cells=58, memUsed=9123, memTotal=12000, memMax=16384, uptime=93784, luaMsPerSec=41.2, cmdBytesPerSec=88000, cmdPerSec=120}})')
o = frame()
check(len(o) > 0, "aba Servidor nao desenhou")
lua.execute(f"{W}.tabs:setActive('lua')")
check(lua.eval(f"{W}.list:getIsVisible()") and lua.eval(f"{W}.sortButtons[1]:getIsVisible()"), "voltar para Lua deveria mostrar lista e botoes")
print("6) aba Servidor: cartoes, sem lista")

# ---------- 8) painel de admin -------------------------------------------------------------------
lua.execute("__cap = false; __ap = ISAdminPanelUI:new(0, 0, 340, 240); __ap:create()")
check(lua.eval("__ap.rzPerfStormBtn == nil"), "botao nao deveria aparecer sem permissao")
lua.execute("__cap = true; __ap2 = ISAdminPanelUI:new(0, 0, 340, 240); __ap2:create()")
check(lua.eval("__ap2.rzPerfStormBtn ~= nil"), "botao deveria aparecer com permissao")
check(lua.eval("__ap2.cancel:getY() > __ap2.rzPerfStormBtn:getY()"), "Cancelar deveria ficar abaixo do botao novo")
lua.execute(f"{W}:setVisible(false)")
lua.execute("__ap2:onOptionMouseDown(__ap2.rzPerfStormBtn, 0, 0)")
check(lua.eval(f"{W}:getIsVisible()") and lua.eval("__vanillaClicks") == 0, "clicar no botao deveria abrir a janela sem cair no vanilla")
lua.execute("__ap2:onOptionMouseDown(__ap2.cancel, 0, 0)")
check(lua.eval("__vanillaClicks") == 1, "outros botoes seguem no vanilla")
print("8) botao no painel de admin")


# ---------- 9) previas -------------------------------------------------------------------------------
def previews(outdir):
    wx, wy = lua.eval(f"{W}.x"), lua.eval(f"{W}.y")
    ww, wh = lua.eval(f"{W}.width"), lua.eval(f"{W}.height")
    crop = (int(wx) - 16, int(wy) - 16, int(wx + ww) + 16, int(wy + wh) + 16)
    shots = [
        ("lua", None),
        ("cmd", '{tab="cmd", since=60000, win=30, winB=1250000, winN=3600, keys=48, hist=' + hist(60, 20000) + ', rows={'
         + ",".join(f'{{name="Modulo{i}", sub="comandoMuitoComprido{i}", dir="{"rx" if i % 2 else "tx"}", v={200000 // i}, n={300 // i}, m={9000 // i}, t={4000000 // i}, tn={9000 // i}}}' for i in range(1, 21))
         + '}}'),
        ("moddata", '{tab="moddata", since=60000, win=30, winB=420000, winN=90, keys=12, hist=' + hist(60, 9000) + ', rows={'
         + ",".join(f'{{name="Tag_{i}", dir="tx", v={90000 // i}, n={30 // i + 1}, m={6000 // i}, t={900000 // i}, tn={500 // i}}}' for i in range(1, 13))
         + '}}'),
        ("lgs", '{tab="lgs", since=60000, win=30, evMs=840, evN=5200, evMax=12.5, moMs=120, hist=' + hist(60, 30) + ', rows=' + lua_rows_lua(15) + '}'),
        ("world", None),
    ]
    for tab, payload in shots:
        lua.execute(f"{W}.tabs:setActive('{tab}')")
        if payload:
            lua.execute(f'__server("RZPerfStorm", "res", {payload})')
        frame()
        o = frame()
        K.rasterize(o, f"perfstorm_{tab}.png", outdir, crop=crop, scale=2)
    # estado "sem servidor"
    advance(10000)
    lua.execute("RZPerfStorm.firstReqAt = __now - 9000; RZPerfStorm.lastResAt = 0")
    lua.execute(f"{W}.tabs:setActive('lua')")
    o = frame()
    K.rasterize(o, "perfstorm_semservidor.png", outdir, crop=crop, scale=2)


# ---------- 10) ingles + fonte grande (como no servidor de verdade) ----------------------------------
EN = json.loads((PS / "media" / "lua" / "shared" / "Translate" / "EN" / "UI.json").read_text(encoding="utf-8"))


def big_font_english(outdir):
    """Recria a janela em ingles com a fonte maior: nada cortado, nada encavalado."""
    K.FONT_H.update({1: 20, 2: 26, 3: 18})
    K.FONT_W.update({1: 10, 2: 12, 3: 9})
    lua.globals().__ptbr = lua.table_from(EN)
    lua.execute("""
      local tm = getTextManager()
      RZUI.T.fontH = { title = tm:getFontHeight(RZUI.T.font.title), section = tm:getFontHeight(RZUI.T.font.section),
                       body = tm:getFontHeight(RZUI.T.font.body), meta = tm:getFontHeight(RZUI.T.font.meta) }
      RZPerfStorm_Window.instance:setVisible(false)
      RZPerfStorm_Window.instance:removeFromUIManager()
      RZPerfStorm_Window.instance = nil
      RZPerfStorm_Window.toggle(true)
    """)
    # botoes: o texto cabe inteiro e nenhum encosta no proximo
    buttons = lua.eval(f"""(function()
      local w = {W}
      local out = {{}}
      local list = {{ w.sortButtons[1], w.sortButtons[2], w.sortButtons[3], w.winButton, w.resetButton }}
      local icons = {{ "clock", "chart", "sort", "hourglass", "refresh" }}
      for i, b in ipairs(list) do
        out[i] = {{ x = b:getX(), w = b:getWidth(), need = RZUI.Button.fitWidth(b.title, icons[i]), title = b.title }}
      end
      return out
    end)()""")
    bl = [buttons[i] for i in range(1, 6)]
    for b in bl:
        check(b.w >= b.need, f"botao '{b.title}' cortado com fonte grande ({b.w} < {b.need})")
    for a, b in zip(bl, bl[1:]):
        check(a.x + a.w <= b.x, f"botao '{a.title}' encosta em '{b.title}'")

    # colunas numericas: "maior" e "total" (alinhados a direita) nao encostam
    lua.execute(f"{W}.tabs:setActive('cmd')")
    lua.execute('__server("RZPerfStorm", "res", {tab="cmd", since=60000, win=10, winB=237000, winN=710, keys=92, hist='
                + hist(60, 20000) + ', rows={{name="EVHalloweenItems", sub="LongCommandName", dir="tx", v=105900, n=432, m=252, t=922000, tn=9000}}})')
    frame()
    o = frame()
    texts = [op for op in o if op[0] == "text"]
    cells = {op[1]: op for op in texts if op[1] in ("252 B", "900.4 KB")}
    check(len(cells) == 2, "linha de comandos deveria mostrar maior e total (%s)" % sorted(cells))
    if len(cells) == 2:
        tw = lua.eval('function(s) return RZUI.Draw.textW(s, "meta") end')
        right_max = cells["252 B"][2]
        left_total = cells["900.4 KB"][2] - tw("900.4 KB")
        check(left_total - right_max >= 4, "colunas maior/total encostadas (%s px)" % (left_total - right_max))
    lua.execute(f"{W}.tabs:setActive('world')")
    o_cmd = o

    # aba Servidor com a meta do Storm (20 TPS): rotulo e estado relativos a ela
    lua.execute('__server("RZPerfStorm", "res", {tab="world", win=10, since=141000, tps=16.3, tpsTarget=20, tickAvg=61.3, tickMax=719, hist='
                + hist(60, 16) + ', players=23, zombies=2564, cells=165, memUsed=10547, memTotal=12000, memMax=22528, uptime=93784, luaMsPerSec=435, cmdBytesPerSec=70656, cmdPerSec=62})')
    frame()
    o = frame()
    texts = [op for op in o if op[0] == "text"]
    check(any("target: 20" in str(op[1]) for op in texts), "grafico de TPS deveria mostrar a meta 20")
    check(any(op[1] == "warning" for op in texts), "16.3 TPS com meta 20 deveria ser 'warning'")
    check(any(op[1] == "bad" for op in texts), "tick de 719 ms deveria ser 'bad'")
    # a nota do rodape nao pode cair em cima dos cartoes
    note = [op for op in texts if str(op[1]).startswith("Times include")]
    last_value_y = max(op[3] for op in texts if op[1] in ("23", "2564", "165"))
    if note:
        check(note[0][3] > last_value_y + 20, "nota do rodape por cima dos cartoes")

    wx, wy = lua.eval(f"{W}.x"), lua.eval(f"{W}.y")
    ww, wh = lua.eval(f"{W}.width"), lua.eval(f"{W}.height")
    crop = (int(wx) - 16, int(wy) - 16, int(wx + ww) + 16, int(wy + wh) + 16)
    K.rasterize(o, "perfstorm_en_grande_world.png", outdir, crop=crop, scale=2)
    K.rasterize(o_cmd, "perfstorm_en_grande_cmd.png", outdir, crop=crop, scale=2)
    print("10) ingles + fonte grande: botoes inteiros, colunas e cartoes sem encavalar, meta de TPS do servidor")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    previews(args.out)
    big_font_english(args.out)
    print(f"imagens em {args.out}")
    if failures:
        print(f"\n{len(failures)} FALHA(S)")
        sys.exit(1)
    print("\nTodos os testes do RZ_PerfStorm passaram.")


if __name__ == "__main__":
    main()
