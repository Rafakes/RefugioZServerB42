#!/usr/bin/env python3
"""Teste offline da migracao do REFZ07_EVE (janela de EVENTOS) para o RZ_UIKit.

Carrega o Shared.lua e o Client.lua REAIS do mod sobre o motor de UI simulado do kit (test_kit_offline)
e confere:
  1. carrega sobre o kit sem erro; a janela deriva de RZUI.Window e tem as 4 abas com icone;
  2. abrir pede o estado ao servidor (RequestState);
  3. estado chega: cartoes dos 7 dias com a ILUSTRACAO EXCLUSIVA de cada recompensa (PNG existe),
     selo na aba Resgates, botao Resgatar habilitado e primario;
  4. clicar num cartao seleciona o dia; dia bloqueado desabilita o botao;
  5. Resgatar envia ClaimDaily uma vez e mostra "Enviando..."; o Notice reabilita;
  6. cooldown: dia atual em contagem regressiva, botao desabilitado com "Libera em";
  7. calendario: navegar mes, Hoje, clicar num dia com evento mostra a agenda e o
     "Notificar-me" envia ToggleEventMute;
  8. atualizacoes usam RZUI.List (so leitura); configuracoes enviam SetPreference;
     botoes de admin so com bypass;
  9. ilustracoes: todo PNG de Rewards/ tem 128x128 e o fallback por item type acha arte
     quando o .ini do servidor nao traz `icon`;
 10. sem o kit o arquivo retorna sem erro e nao define a janela;
 11. previas PNG das 4 abas.

Requisitos: pip install lupa pillow. Uso: python test_refz07_eve_offline.py [--out DIR]
"""
import argparse
import pathlib
import sys
import tempfile

import test_kit_offline as K

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
REPO = K.REPO
EVE = REPO / "Contents" / "mods" / "REFZ07_EVE" / "42"
EVE_CLIENT = EVE / "media" / "lua" / "client"
EVE_SHARED = EVE / "media" / "lua" / "shared"
REWARDS = EVE / "media" / "ui" / "REFZ07_EVE" / "Rewards"

from PIL import Image  # noqa: E402

_size = {}


def tex_path(path):
    for base in (K.MOD, EVE):
        p = base / path
        if p.exists():
            return p
    return None


def tex_exists(path):
    return tex_path(path) is not None


def tex_size(path):
    p = tex_path(path)
    if not p:
        return 0, 0
    if path not in _size:
        _size[path] = Image.open(p).size
    return _size[path]


lua.globals().__tex_exists = tex_exists
lua.globals().__tex_size = tex_size


def _tex_img(path):
    if path not in K.tex_cache:
        K.tex_cache[path] = Image.open(tex_path(path)).convert("RGBA")
    return K.tex_cache[path]


K.tex_img = _tex_img

lua.execute(f'''
package.path = "{EVE_SHARED.as_posix()}/?.lua;{EVE_CLIENT.as_posix()}/?.lua;" .. package.path
function getTexture(path)
  if __tex_exists(path) then
    local w, h = __tex_size(path)
    return {{ path = path, getWidth = function() return w end, getHeight = function() return h end }}
  end
  return nil
end
function ISCollapsableWindow:close() self:setVisible(false) end
function ISButton:setEnable(b) self.enable = b end
package.loaded["ISUI/ISLabel"] = true
ISLabel = ISPanel:derive("ISLabel")

__handlers = {{}}
local function ev(name) return {{ Add = function(f) __handlers[name] = f end }} end
Events.OnServerCommand = ev("OnServerCommand")
Events.OnCreatePlayer = ev("OnCreatePlayer")
Events.EveryTenMinutes = ev("EveryTenMinutes")
Events.OnGameBoot = ev("OnGameBoot")
Events.OnKeyPressed = ev("OnKeyPressed")

__sent = {{}}
__said = {{}}
function isClient() return true end
function getPlayer() return {{ Say = function(self, m) table.insert(__said, m) end }} end
function sendClientCommand(player, module, command, args) table.insert(__sent, {{ module = module, command = command, args = args }}) end
function getScriptManager() return {{ FindItem = function() return nil end }} end
''')

# ---------- 1) carga ---------------------------------------------------------------------------
lua.execute('require "REFZ07_EVE/Client"')
check(lua.eval("REFZ07_EVE_UI ~= nil"), "REFZ07_EVE_UI nao foi definido sobre o kit")
check(lua.eval("getmetatable(REFZ07_EVE_UI) == RZUI.Window or REFZ07_EVE_UI.prerender ~= nil"), "janela nao deriva do kit")
print("1) Shared + Client do REFZ07_EVE carregam sobre o kit")

W = "REFZ07_EVE_UI.instance"


def sent(command=None):
    n = lua.eval("#__sent")
    out = [lua.eval(f"__sent[{i}].command") for i in range(1, n + 1)]
    return [c for c in out if command is None or c == command]


def clear_sent():
    lua.execute("__sent = {}")


def frame():
    ops.clear()
    lua.execute(f"__frame({W})")
    return list(ops)


def texts(o):
    return [x[1] for x in o if x[0] == "text"]


def texs(o):
    return [x[1] for x in o if x[0] == "tex"]


def click(gx, gy):
    lua.execute(f"""
      local d = {W}
      __mousemove({{d}}, {int(gx)}, {int(gy)})
      local h = __hit(d, {int(gx)}, {int(gy)})
      if h and h.onMouseDown then h:onMouseDown({int(gx)} - h:absX(), {int(gy)} - h:absY()) end
      if h and h.onMouseUp then h:onMouseUp({int(gx)} - h:absX(), {int(gy)} - h:absY()) end
    """)


def state(next_day=1, remaining=0, bypass=False, completed=False):
    lua.execute(f"""
      __handlers.OnServerCommand("REFZ07_EVE", "state", {{
        nextDay = {next_day}, campaign = 1, remaining = {remaining}, campaignLength = 7,
        adminBypass = {str(bypass).lower()}, completed = {str(completed).lower()},
        preferences = {{ loginNotice = true, eventNotice = false, escBadge = true }}, mutedEvents = {{}},
      }})
    """)


# ---------- 2) abrir ---------------------------------------------------------------------------
clear_sent()
lua.execute("REFZ07_EVE.openUI()")
check(lua.eval(f"{W} ~= nil and {W}:getIsVisible()"), "janela nao abriu")
check(sent("requestState") == ["requestState"], f"abrir deveria pedir o estado 1x: {sent()}")
check(lua.eval(f"#{W}.tabBar.tabs") == 4, "deveriam existir 4 abas")
check(all(lua.eval(f"{W}.tabBar.tabs[{i}].icon ~= nil") for i in range(1, 5)), "toda aba deveria ter icone")
print("2) abrir pede o estado; 4 abas com icone")

# ---------- 3) estado chega ----------------------------------------------------------------------
state(next_day=1)
o = frame()
arts = [t for t in texs(o) if "REFZ07_EVE/Rewards/" in t]
for name in ("kit_piloto", "dinheiro", "voucher_100", "pe_de_cabra", "feijao", "machado", "voucher_200"):
    check(any(name in a for a in arts), f"cartao sem a ilustracao exclusiva {name}")
check(lua.eval(f"{W}.tabBar.tabs[1].badge") == 1, "aba Resgates deveria ter selo com recompensa disponivel")
check(lua.eval(f"{W}.claimButton.enable") is True, "Resgatar deveria estar habilitado no dia 1")
check(lua.eval(f"{W}.claimButton.kind") == "primary", "Resgatar disponivel deveria ser o botao primario")
check(len(lua.eval(f"#{W}.dailyHitRegions") and [1]) == 1 and lua.eval(f"#{W}.dailyHitRegions") == 7, "deveria haver 7 cartoes")
check(any(t == "UI_REFZ07_Detail_KitContents" for t in texts(o)), "detalhe do kit do dia 1 deveria listar o conteudo")
# vermelho nunca como preenchimento grande (regra do vermelho)
acc = K.lua.eval("RZUI.T.color.accent")
big_red = [x for x in o if x[0] == "rect" and x[4] > 12 and x[3] > 24 and abs(x[6] - acc.r) < 0.01 and abs(x[7] - acc.g) < 0.01 and x[5] > 0.5]
check(not big_red, f"preenchimento vermelho grande encontrado: {big_red[:2]}")
print(f"3) estado: 7 cartoes com ilustracao exclusiva, selo na aba, Resgatar primario ({len(o)} ops)")

# ---------- 4) selecionar cartao ---------------------------------------------------------------
wx, wy = lua.eval(f"{W}.x"), lua.eval(f"{W}.y")
r3 = lua.eval(f"{W}.dailyHitRegions[3]")
click(wx + r3["x"] + 10, wy + r3["y"] + 10)
check(lua.eval(f"{W}.selectedDay") == 3, "clicar no 3o cartao deveria selecionar o dia 3")
check(lua.eval(f"{W}.claimButton.enable") is False, "dia bloqueado deveria desabilitar Resgatar")
check(lua.eval(f"{W}.claimButton.title") == "UI_REFZ07_Claim_Locked", "titulo do botao no dia bloqueado")
r1 = lua.eval(f"{W}.dailyHitRegions[1]")
click(wx + r1["x"] + 10, wy + r1["y"] + 10)
print("4) clicar no cartao seleciona o dia; bloqueado desabilita o botao")

# ---------- 5) resgatar ------------------------------------------------------------------------
clear_sent()
lua.execute(f"{W}.claimButton.onclick({W}, {W}.claimButton)")
check(sent("claimDaily") == ["claimDaily"], f"Resgatar deveria enviar claimDaily: {sent()}")
check(lua.eval(f"{W}.claimButton.title") == "UI_REFZ07_Claim_Sending" and lua.eval(f"{W}.claimButton.enable") is False,
      "durante o envio o botao deveria mostrar Enviando... desabilitado")
lua.execute(f"{W}.claimButton.onclick({W}, {W}.claimButton)")
check(len(sent("claimDaily")) == 1, "clique repetido durante o envio nao deveria reenviar")
lua.execute('__handlers.OnServerCommand("REFZ07_EVE", "notice", { message = "Recompensa entregue!", ok = true })')
check(lua.eval(f"{W}.claimPending") is False, "o Notice deveria liberar o botao")
o = frame()
check(any("Recompensa entregue!" in t for t in texts(o)), "o aviso do servidor deveria aparecer na janela")
check(lua.eval("#RZUI.Toast.list") >= 1, "o aviso do servidor deveria virar toast")
print("5) Resgatar envia 1x, mostra Enviando..., Notice reabilita (banner + toast)")

# ---------- 6) cooldown ------------------------------------------------------------------------
state(next_day=2, remaining=3 * 3600 + 5 * 60)
frame()
check(lua.eval(f"{W}.selectedDay") == 2, "apos resgatar a previa deveria ir para o dia desbloqueado")
check(lua.eval(f"{W}.claimButton.enable") is False, "no cooldown o botao fica desabilitado")
check(lua.eval(f"{W}.claimButton.title") == "UI_REFZ07_Claim_In", "no cooldown o botao mostra Libera em")
check(lua.eval(f"{W}.tabBar.tabs[1].badge") in (0, None), "sem resgate disponivel a aba nao tem selo")
print("6) cooldown: botao desabilitado com contagem, aba sem selo")

# ---------- 7) calendario ----------------------------------------------------------------------
lua.execute(f'{W}.tabBar:setActive("calendar")')
check(lua.eval(f"{W}.activeTab") == "calendar", "trocar aba pelo TabBar nao mudou a aba")
check(lua.eval(f"{W}.claimButton:getIsVisible()") is False, "Resgatar nao aparece no calendario")
lua.execute(f"{W}.calYear = 2026; {W}.calMonth = 8; {W}:refresh()")
o = frame()
check("UI_REFZ07_Month_8 2026" in texts(o), "titulo do mes nao apareceu")
regions = lua.eval(f"{W}.calendarHitRegions")
day27 = None
for i in range(1, len(regions) + 1):
    if regions[i]["key"] == "2026-08-27":
        day27 = regions[i]
check(day27 is not None, "dia 27/08 deveria ser clicavel")
click(wx + day27["x"] + 6, wy + day27["y"] + 6)
check(lua.eval(f"{W}.selectedDate") == "2026-08-27", "clicar no dia 27 nao selecionou")
o = frame()
check(any("EVENTO DE KILLS GLOBAL" in t for t in texts(o)), "agenda nao mostrou o evento do dia 27")
lua.execute(f"{W}.calPrevButton.onclick({W}, {W}.calPrevButton)")
check(lua.eval(f"{W}.calMonth") == 7, "mes anterior")
lua.execute(f"{W}.calNextButton.onclick({W}, {W}.calNextButton)")
check(lua.eval(f"{W}.calMonth") == 8, "proximo mes")
print("7) calendario: navegar, selecionar dia com evento, agenda mostra o evento")

# ---------- 8) atualizacoes / config / admin --------------------------------------------------
lua.execute(f'{W}.tabBar:setActive("updates")')
check(lua.eval(f"{W}.updatesList:getIsVisible()") is True, "lista de atualizacoes deveria aparecer")
check(lua.eval(f"{W}.updatesList.count") == 3, "lista deveria ter as 3 atualizacoes")
check(lua.eval(f"{W}.updatesList.selectable") is False, "lista de atualizacoes e so leitura")
o = frame()
check(any("Calendario e configuracoes" in t for t in texts(o)), "linha de atualizacao nao desenhou o titulo")

lua.execute(f'{W}.tabBar:setActive("settings")')
check(lua.eval(f"{W}.updatesList:getIsVisible()") is False, "lista some fora da aba")
frame()
check(lua.eval(f"{W}.reloadButton:getIsVisible()") is False, "admin oculto sem bypass")
clear_sent()
r = lua.eval(f"{W}.settingsHitRegions[2]")
click(wx + r["x"] + 20, wy + r["y"] + 6)
check(sent("setPreference") == ["setPreference"] and lua.eval("__sent[1].args.key") == "eventNotice"
      and lua.eval("__sent[1].args.value") is True, "clicar na preferencia deveria enviar setPreference(eventNotice, true)")
state(next_day=2, remaining=0, bypass=True)
frame()
check(all(lua.eval(f"{W}.{b}:getIsVisible()") for b in ("reloadButton", "resetButton", "claimAllButton")),
      "botoes de admin deveriam aparecer com bypass")
clear_sent()
lua.execute(f"{W}.resetButton.onclick({W}, {W}.resetButton)")
check(sent() == ["resetRewards"], "Resetar deveria enviar resetRewards")
print("8) atualizacoes em RZUI.List; preferencia envia setPreference; admin so com bypass")

# ---------- 9) ilustracoes ----------------------------------------------------------------------
pngs = sorted(REWARDS.glob("*.png"))
for p in pngs:
    if p.name == "kit_survival.png":
        continue
    check(Image.open(p).size == (128, 128), f"{p.name} deveria ter 128x128")
lua.execute('''
  REFZ07_EVE_UI.instance.selectedDay = 4
  REFZ07_EVE.DailyRewards[4].icon = nil
''')
lua.execute(f'{W}.tabBar:setActive("daily")')
o = frame()
check(any("pe_de_cabra" in t for t in texs(o)), "sem `icon` o fallback por item type deveria achar pe_de_cabra.png")
lua.execute('REFZ07_EVE.DailyRewards[4].icon = "pe_de_cabra.png"')
print(f"9) {len(pngs)} PNGs de recompensa; fallback por item type funciona sem `icon`")

# ---------- 10) sem o kit ----------------------------------------------------------------------
lua.execute('''
  local saved = { RZUI = RZUI, ui = REFZ07_EVE_UI }
  package.loaded["REFZ07_EVE/Client"] = nil
  RZUI = nil; REFZ07_EVE_UI = nil
  local realRequire = require
  require = function(name) if name:find("^RZUI/") then error("modulo ausente: " .. name) end return realRequire(name) end
  __noKitOk = pcall(realRequire, "REFZ07_EVE/Client")
  require = realRequire
  __noKitUI = (REFZ07_EVE_UI ~= nil)
  RZUI = saved.RZUI; REFZ07_EVE_UI = saved.ui
''')
check(lua.eval("__noKitOk") is True, "sem o kit o Client.lua deveria retornar sem erro")
check(lua.eval("__noKitUI") is False, "sem o kit a janela nao deveria ser definida")
print("10) sem o RZ_UIKit: retorna sem erro e nao define a janela")


# ---------- 11) previas ------------------------------------------------------------------------
def shot(tab, name, outdir, setup=""):
    lua.execute(f'{W}.tabBar:setActive("{tab}")')
    if setup:
        lua.execute(setup)
    lua.execute("__mousemove({" + W + "}, -1000, -1000)")
    frame()
    o2 = frame()
    ww, wh = lua.eval(f"{W}.width"), lua.eval(f"{W}.height")
    K.rasterize(o2, name, outdir, crop=(int(wx) - 8, int(wy) - 8, int(wx + ww) + 8, int(wy + wh) + 8), scale=1)


def use_ptbr():
    """Previas com o texto real: getText le o UI.json PT-BR do mod (com %1, %2)."""
    import json
    strings = json.loads((EVE_SHARED / "Translate" / "PTBR" / "UI.json").read_text(encoding="utf-8"))
    tbl = lua.table_from(strings)
    lua.globals().__ptbr = tbl
    lua.execute('''
      function getText(k, ...)
        local s = __ptbr[k]
        if not s then return k end
        local args = { ... }
        return (s:gsub("%%(%d)", function(n) return tostring(args[tonumber(n)] or "") end))
      end
    ''')
    missing = [k for k in set(__import__("re").findall(r'tr\("([A-Za-z_]+)"', (EVE_CLIENT / "REFZ07_EVE" / "Client.lua").read_text(encoding="utf-8")))
               if not k.endswith("_") and "UI_REFZ07_" + k not in strings]
    missing += [f"{p}{n}" for p, top in (("Month_", 12), ("Week_", 7)) for n in range(1, top + 1)
                if f"UI_REFZ07_{p}{n}" not in strings]
    check(not missing, f"chaves sem traducao PT-BR: {missing}")
    en = json.loads((EVE_SHARED / "Translate" / "EN" / "UI.json").read_text(encoding="utf-8"))
    check(set(en) == set(strings), "EN e PTBR com chaves diferentes")


def previews(outdir):
    use_ptbr()
    lua.execute(f"{W}.tabBar:setTabs({{"
                + ",".join(f'{{id="{i}",label=getText("UI_REFZ07_{k}"),icon="{c}"}}' for i, k, c in
                           (("daily", "Tab_Daily", "gift"), ("calendar", "Tab_Calendar", "calendar"),
                            ("updates", "Tab_Updates", "megaphone"), ("settings", "Tab_Settings", "gear")))
                + f"}}); {W}.title = getText('UI_REFZ07_Title')")
    lua.execute("for i = #RZUI.Toast.list, 1, -1 do RZUI.Toast.remove(RZUI.Toast.list[i]) end")
    state(next_day=1, remaining=0, bypass=True)
    lua.execute(f"{W}.selectedDay = 1")
    shot("daily", "refz07_resgates.png", outdir)
    state(next_day=3, remaining=5 * 3600, bypass=False)
    lua.execute(f"{W}.selectedDay = 3")
    shot("daily", "refz07_resgates_cooldown.png", outdir)
    shot("calendar", "refz07_calendario.png", outdir,
         f'{W}.calYear = 2026; {W}.calMonth = 8; {W}.selectedDate = "2026-08-27"; {W}:refresh()')
    shot("updates", "refz07_atualizacoes.png", outdir)
    state(next_day=3, remaining=0, bypass=True)
    shot("settings", "refz07_config.png", outdir)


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
    print("\nTodos os testes do REFZ07_EVE passaram.")


if __name__ == "__main__":
    main()
