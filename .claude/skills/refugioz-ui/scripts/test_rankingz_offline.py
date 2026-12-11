#!/usr/bin/env python3
"""Teste offline da migracao do RankingZ para o RZ_UIKit (Fase 5, mod piloto).

Carrega o RankingZ_Core.lua REAL e os 3 arquivos de UI REAIS do mod (janela, admin, botao do HUD) sobre
o motor de UI simulado do kit (test_kit_offline) e confere o comportamento que o mod tinha com o NeatUI:
  1. carrega sem NeatUI e sem erro; nenhuma referencia a NeatTool/NIVirtualScrollView sobra;
  2. abrir a janela pede o ranking UMA vez (cooldown espelha o do servidor) e reabrir nao repete;
  3. dados chegam: abas, lista virtual (poucas linhas desenhadas), faixa "sua posicao", rodape;
  4. trocar de aba e local (nenhum comando enviado) e a lista troca de linhas;
  5. Atualizar fica desabilitado no cooldown, habilita depois e envia novo pedido;
  6. botao de admin so aparece para staff (reavaliado por quadro); abre o painel de admin;
  7. painel de admin: filtro por texto, selecao segue o jogador por chave, Aplicar envia AdminSetStats;
  8. botao do HUD: arrastar nao abre a janela e grava a posicao; clique abre/fecha;
  9. sem o kit, a UI se desliga com aviso (servidor segue);
 10. previas PNG da janela e do painel de admin.

Requisitos: pip install lupa pillow. Uso: python test_rankingz_offline.py [--out DIR]
"""
import argparse
import pathlib
import sys
import tempfile

import test_kit_offline as K   # motor simulado + rasterizador

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
REPO = K.REPO
RZ = REPO / "Contents" / "mods" / "RankingZ" / "42"
RZ_CLIENT = RZ / "media" / "lua" / "client"
RZ_SHARED = RZ / "media" / "lua" / "shared"

from PIL import Image  # noqa: E402

_size_cache = {}


def tex_info(path):
    for base in (K.MOD, RZ):
        p = base / path
        if p.exists():
            if path not in _size_cache:
                _size_cache[path] = Image.open(p).size
            return _size_cache[path]
    return None


def tex_exists(path):
    return tex_info(path) is not None


def tex_size(path):
    info = tex_info(path)
    return info[0] if info else 0, info[1] if info else 0


lua.globals().__tex_exists = tex_exists
lua.globals().__tex_size = tex_size

# o rasterizador do kit procura PNGs so no kit; aqui tambem no RankingZ
_orig_tex_img = K.tex_img


def _tex_img(path):
    p = K.MOD / path
    if not p.exists():
        p = RZ / path
    if path not in K.tex_cache:
        K.tex_cache[path] = Image.open(p).convert("RGBA")
    return K.tex_cache[path]


K.tex_img = _tex_img

lua.execute(f'''
package.path = "{RZ_SHARED.as_posix()}/?.lua;{RZ_CLIENT.as_posix()}/?.lua;" .. package.path

-- texturas com tamanho (o watermark do ranking usa getWidth/getHeight)
function getTexture(path)
  if __tex_exists(path) then
    local w, h = __tex_size(path)
    return {{ path = path, getWidth = function() return w end, getHeight = function() return h end }}
  end
  return nil
end

-- addToUIManager marca javaObject (o jogo faz isso; os arquivos do mod testam `instance.javaObject`)
local oldAdd = ISUIElement.addToUIManager
function ISUIElement:addToUIManager() self.javaObject = true; oldAdd(self) end
function ISCollapsableWindow:close() self:setVisible(false) end     -- vanilla: ISCollapsableWindow.lua:134
function ISButton:setDisplayBackground() end
function ISButton:setEnable(b) self.enable = b end

-- ISTextEntryBox minimo
package.loaded["ISUI/ISTextEntryBox"] = true
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(title, x, y, w, h)
  local o = ISPanel.new(self, x, y, w, h)
  o.text = title or ""
  o.backgroundColor = {{ r = 0, g = 0, b = 0, a = 0.5 }}
  o.borderColor = {{ r = 1, g = 1, b = 1, a = 0.3 }}
  return o
end
function ISTextEntryBox:getText() return self.text end
function ISTextEntryBox:setText(t) self.text = t end

-- ambiente do jogador / rede
__access = nil
__sent = {{}}
__modData = {{}}
function getPlayer()
  return {{ getAccessLevel = function() return __access end, getModData = function() return __modData end }}
end
function sendClientCommand(player, module, command, args) table.insert(__sent, {{ module = module, command = command, args = args }}) end
function isAdmin() return false end
function getAccessLevel() return nil end
''')

# ---------- 1) carga ---------------------------------------------------------------------------
lua.execute('require "RankingZ_Core"')
for mod in ("RankingZ_UI_Window", "RankingZ_UI_AdminWindow", "RankingZ_UI_Button"):
    lua.execute(f'require "{mod}"')
check(lua.eval("RankingZ_Window ~= nil and RankingZ_AdminWindow ~= nil and RankingZ_HUDButton ~= nil"),
      "janela, painel de admin ou botao do HUD nao foram definidos")
src = "".join(p.read_text(encoding="utf-8") for p in RZ_CLIENT.glob("RankingZ_UI_*.lua"))
for banned in ("NeatTool", "NIVirtualScrollView", "NI_SquareButton", "media/ui/NeatUI"):
    check(banned not in src, f"UI do RankingZ ainda referencia {banned}")
print("1) RankingZ_Core + 3 arquivos de UI carregam sobre o kit, sem NeatUI")

NOW0 = lua.eval("__now")


def sent(command=None):
    n = lua.eval("#__sent")
    out = [lua.eval(f"__sent[{i}].command") for i in range(1, n + 1)]
    return [c for c in out if command is None or c == command]


def clear_sent():
    lua.execute("__sent = {}")


def advance(ms):
    lua.execute(f"__now = __now + {ms}")


def frame_window(inst="RankingZ_Window.instance"):
    ops.clear()
    lua.execute(f"__frame({inst})")
    return list(ops)


def make_rows(n, offset=0, me_pos=None):
    rows = []
    for i in range(1, n + 1):
        rows.append({"pos": i, "name": f"Jogador {i + offset:03d} com nome comprido para truncar", "value": 10000 - i * 13,
                     "me": (i == me_pos)})
    return rows


def lua_table(rows):
    parts = []
    for r in rows:
        parts.append("{pos=%d,name='%s',value=%d,me=%s}" % (r["pos"], r["name"], r["value"], "true" if r["me"] else "false"))
    return "{" + ",".join(parts) + "}"


# ---------- 2) abrir pede o ranking uma vez ----------------------------------------------------
clear_sent()
lua.execute("RankingZ_Window.open()")
check(sent("RequestRanking") == ["RequestRanking"], f"abrir deveria pedir o ranking 1x: {sent()}")
lua.execute("RankingZ_Window.instance:close()")
lua.execute("RankingZ_Window.open()")
check(len(sent("RequestRanking")) == 1, "reabrir dentro do cooldown nao deveria pedir de novo (pedido pendente so apos cooldown)")
print("2) abrir pede o ranking uma vez; reabrir logo em seguida nao duplica")

# ---------- 3) dados -----------------------------------------------------------------------------
cats = '{"geral","fama","tempo"}'
rankings = (
    "{geral={ranking=%s,total=60,selfRow={pos=17,name='Voce',value=9779,me=true}},"
    "fama={ranking=%s,total=20},"
    "tempo={ranking={},total=0}}"
) % (lua_table(make_rows(50, 0, me_pos=17)), lua_table(make_rows(20, 100)))
lua.execute(f"RankingZ_Window.onRankingData({{categories={cats}, rankings={rankings}}})")
win_x = lua.eval("RankingZ_Window.instance.x")
win_y = lua.eval("RankingZ_Window.instance.y")
o1 = frame_window()
check(lua.eval("#RankingZ_Window.instance.tabBar.tabs") == 3, "deveriam existir 3 abas")
check(lua.eval("#RankingZ_Window.instance.rows") == 50, "a aba geral deveria ter 50 linhas")
check(lua.eval("#RankingZ_Window.instance.podium") == 3, "o podio deveria ter os 3 primeiros")
check(lua.eval("RankingZ_Window.instance.list.count") == 47, "a lista deveria seguir do 4o lugar (47 linhas)")
vis = lua.eval("RankingZ_Window.instance.list.visibleCount")
check(1 <= vis <= 25, f"lista virtual desenhou {vis} linhas (esperado poucas)")
check(len(o1) < 900, f"quadro gerou {len(o1)} operacoes")
texts = [o[1] for o in o1 if o[0] == "text"]
check(any("Mostrando 50/60" in t for t in texts), "rodape 'Mostrando 50/60' nao apareceu")
check(any(t == "Voce" for t in texts), "faixa 'sua posicao' nao desenhou o nome do jogador")
check(any(t.startswith("Jogador 001") for t in texts), "o podio nao desenhou o 1o lugar")
texs = [o[1] for o in o1 if o[0] == "tex"]
for medal in ("ouro", "prata", "bronze"):
    check(any(f"art/trophies/{medal}" in t for t in texs), f"o podio nao desenhou a taca '{medal}'")
for ic in ("trophy", "star", "hourglass", "user", "users"):
    check(any(f"/icons/{ic}_" in t for t in texs), f"icone '{ic}' nao foi desenhado (abas/cabecalho/faixa/rodape)")
tcells = lua.eval("RankingZ_Window.instance.tabBar.cells")
check(tcells[1]["w"] > tcells[2]["w"], "abas compactas: a ativa deveria ser mais larga que as so-icone")
print(f"3) dados: 3 abas com icone (compactas), podio com as tacas, 47 itens na lista ({vis} desenhados), faixa e rodape ok")

# ---------- 4) trocar de aba e local -----------------------------------------------------------
clear_sent()
cells = lua.eval("RankingZ_Window.instance.tabBar.cells")
c2 = cells[2]
tbx = win_x + lua.eval("RankingZ_Window.instance.tabBar.x") + c2["x"] + c2["w"] / 2
tby = win_y + lua.eval("RankingZ_Window.instance.tabBar.y") + 8
lua.execute(f"""
  local d = RankingZ_Window.instance
  __mousemove({{d}}, {int(tbx)}, {int(tby)})
  local h = __hit(d, {int(tbx)}, {int(tby)})
  if h and h.onMouseDown then h:onMouseDown({int(tbx)} - h:absX(), {int(tby)} - h:absY()) end
""")
check(lua.eval("RankingZ_Window.instance.scope") == "fama", "clicar na 2a aba nao trocou o escopo")
check(lua.eval("RankingZ_Window.instance.list.count") == 17, "a lista nao trocou para as 20 linhas de 'fama' (3 no podio)")
frame_window()  # a barra refaz as larguras no quadro seguinte
tcells = lua.eval("RankingZ_Window.instance.tabBar.cells")
check(tcells[2]["w"] > tcells[1]["w"], "abas compactas: a nova ativa deveria abrir o rotulo")
check(sent() == [], "trocar de aba nao deveria enviar comando")
print("4) trocar de aba e local (nenhum comando enviado) e troca a lista")

# ---------- 5) Atualizar -----------------------------------------------------------------------
advance(100)
frame_window()
check(lua.eval("RankingZ_Window.instance.refreshButton.enable") is False, "Atualizar deveria estar desabilitado dentro do cooldown")
advance(2000)
frame_window()   # o pedido que ficou pendente (reabrir no cooldown, passo 2) e enviado aqui; o botao segue desabilitado
check(sent("RequestRanking"), "o pedido pendente deveria ser enviado assim que o cooldown acabar")
advance(1000)
frame_window()
check(lua.eval("RankingZ_Window.instance.refreshButton.enable") is True, "Atualizar deveria habilitar apos o cooldown")
clear_sent()
lua.execute("RankingZ_Window.instance.refreshButton.onclick(RankingZ_Window.instance, RankingZ_Window.instance.refreshButton)")
check(sent("RequestRanking") == ["RequestRanking"], "clicar em Atualizar deveria enviar o pedido")
print("5) Atualizar: desabilitado no cooldown, habilita depois, envia o pedido")

# ---------- 6) admin ---------------------------------------------------------------------------
advance(2000)
check(lua.eval("RankingZ_Window.instance.adminButton:getIsVisible()") is False, "botao de admin nao deveria aparecer para jogador comum")
lua.execute('__access = "admin"')
frame_window()
check(lua.eval("RankingZ_Window.instance.adminButton:getIsVisible()") is True, "botao de admin deveria aparecer depois que o nivel de acesso chega")
clear_sent()
lua.execute("RankingZ_Window.instance.adminButton.onclick(RankingZ_Window.instance, RankingZ_Window.instance.adminButton)")
check(lua.eval("RankingZ_AdminWindow.instance ~= nil and RankingZ_AdminWindow.instance:getIsVisible()"), "painel de admin nao abriu")
check(sent("RequestAdminStats") == ["RequestAdminStats"], "abrir o painel de admin deveria pedir as estatisticas")
print("6) botao de admin: oculto para jogador, aparece com o nivel de acesso, abre o painel e pede os dados")

# ---------- 7) painel de admin ----------------------------------------------------------------
stats = ",".join("{key='k%d',username='Jogador%02d',kills=%d,hours=%d}" % (i, i, i * 10, i) for i in range(1, 31))
lua.execute(f"RankingZ_AdminWindow.onStatsData({{list={{{stats}}}}})")
adm = "RankingZ_AdminWindow.instance"
check(lua.eval(f"{adm}.list.count") == 30, "lista de admin deveria ter 30 jogadores")
ax, ay = lua.eval(f"{adm}.x"), lua.eval(f"{adm}.y")
# seleciona o 5o jogador pelo clique na lista
lx = ax + lua.eval(f"{adm}.list.x") + 20
ly = ay + lua.eval(f"{adm}.list.y") + lua.eval(f"{adm}.list.rowH") * 4 + 4
lua.execute(f"""
  local d = {adm}
  __mousemove({{d}}, {int(lx)}, {int(ly)})
  local h = __hit(d, {int(lx)}, {int(ly)})
  if h and h.onMouseDown then h:onMouseDown({int(lx)} - h:absX(), {int(ly)} - h:absY()) end
""")
check(lua.eval(f"{adm}.selectedKey") == "k5", f"clique deveria selecionar k5, ficou {lua.eval(adm + '.selectedKey')}")
check(lua.eval(f"{adm}.killsEntry:getText()") == "50" and lua.eval(f"{adm}.hoursEntry:getText()") == "5",
      "campos de zumbis/horas deveriam receber 50 e 5")
# filtro por texto: a selecao segue o jogador (por chave), nao a posicao
lua.execute(f'{adm}.searchEntry:setText("jogador05"); {adm}:prerender()')
check(lua.eval(f"{adm}.list.count") == 1, "filtro 'jogador05' deveria deixar 1 linha")
check(lua.eval(f"{adm}.list.selected") == 1, "a selecao deveria seguir o jogador filtrado (indice 1)")
clear_sent()
lua.execute(f'{adm}.killsEntry:setText("77"); {adm}.hoursEntry:setText("9"); {adm}.applyButton.onclick({adm}, {adm}.applyButton)')
check(sent("AdminSetStats") == ["AdminSetStats"], "Aplicar deveria enviar AdminSetStats")
check(lua.eval("__sent[1].args.key") == "k5" and lua.eval("__sent[1].args.kills") == 77 and lua.eval("__sent[1].args.hours") == 9,
      "AdminSetStats com chave/valores errados")
lua.execute(f"RankingZ_AdminWindow.onStatsResult({{ok=true,key='k5',username='Jogador05',kills=77,hours=9}})")
check(lua.eval(f"{adm}.statusIsError") is False and "77" in lua.eval(f"{adm}.statusText"), "resultado ok nao atualizou o status")
print("7) admin: selecao por clique, filtro mantem a selecao pela chave, Aplicar envia os valores certos")

# ---------- 8) botao do HUD ---------------------------------------------------------------------
lua.execute("RankingZ.createHUDButton()")
lua.execute("RankingZ_Window.instance:close()")
hb = "RankingZ_HUDButton"
lua.execute(f"""
  __hud = {hb}:new(400, 400)
  __hud:initialise()
  __hud:addToUIManager()
""")
before_vis = lua.eval("RankingZ_Window.instance:getIsVisible()")
lua.execute("__hud:onMouseDown(5, 5); __hud:onMouseMove(6, 0); __hud:onMouseUp(5, 5)")   # arrasto
check(lua.eval("RankingZ_Window.instance:getIsVisible()") == before_vis, "arrastar o botao nao deveria abrir a janela")
check(lua.eval("__modData.RankingZ ~= nil and __modData.RankingZ.buttonPosition ~= nil"), "posicao do botao nao foi gravada apos arrastar")
lua.execute("__hud:onMouseDown(5, 5); __hud:onMouseUp(5, 5)")                         # clique
check(lua.eval("RankingZ_Window.instance:getIsVisible()") is True, "clique no botao deveria abrir a janela")
lua.execute("__hud:onMouseDown(5, 5); __hud:onMouseUp(5, 5)")
check(lua.eval("RankingZ_Window.instance:getIsVisible()") is False, "segundo clique deveria fechar a janela")
# canto reservado do admin vanilla
lua.execute("__hud:setX(10); __hud:setY(10); __hud:prerender()")
check(lua.eval("__hud:getX() >= 192 or __hud:getY() >= 192"), "botao nao saiu do canto reservado do painel admin vanilla")
ops.clear()
lua.execute("__hud:render()")
check(any(o[0] == "tex" and "RankingZ_Icon" in o[1] for o in ops), "botao do HUD nao desenhou o icone do RankingZ")
print("8) HUD: arrastar grava posicao sem abrir; clique abre e fecha; respeita o canto reservado; desenha o icone")

# ---------- 9) sem o kit -----------------------------------------------------------------------
lua.execute('''
  local saved = { RZUI = RZUI, win = RankingZ_Window, adm = RankingZ_AdminWindow, hud = RankingZ_HUDButton }
  for _, m in ipairs({ "RankingZ_UI_Window", "RankingZ_UI_AdminWindow", "RankingZ_UI_Button", "RZUI/Window", "RZUI/TabBar",
                       "RZUI/Button", "RZUI/List", "RZUI/Draw" }) do package.loaded[m] = nil end
  RZUI = nil; RankingZ_Window = nil; RankingZ_AdminWindow = nil; RankingZ_HUDButton = nil
  -- instala um require que falha para os modulos do kit, como se o mod nao estivesse instalado
  local realRequire = require
  require = function(name) if name:find("^RZUI/") then error("modulo ausente: " .. name) end return realRequire(name) end
  __noKit = {}
  for _, m in ipairs({ "RankingZ_UI_Window", "RankingZ_UI_AdminWindow", "RankingZ_UI_Button" }) do
    local ok, err = pcall(realRequire, m)
    __noKit[m] = ok
  end
  require = realRequire
  __noKitWindow = (RankingZ_Window ~= nil)
  RZUI = saved.RZUI; RankingZ_Window = saved.win; RankingZ_AdminWindow = saved.adm; RankingZ_HUDButton = saved.hud
''')
check(lua.eval("__noKitWindow") is False, "sem o kit a janela nao deveria ser definida")
check(all(lua.eval(f'__noKit["{m}"]') for m in ("RankingZ_UI_Window", "RankingZ_UI_AdminWindow", "RankingZ_UI_Button")),
      "sem o kit os arquivos de UI deveriam retornar sem erro (servidor segue)")
print("9) sem o RZ_UIKit: os 3 arquivos retornam sem erro e nao definem a UI (o servidor segue normal)")

# ---------- 10) previas -------------------------------------------------------------------------


def previews(outdir):
    # janela do ranking com dados, aba geral, mouse sobre o botao Atualizar
    lua.execute("RankingZ_Window.open()")
    lua.execute('__access = "admin"')
    advance(3000)
    clear_sent()
    cats7 = '{"geral","fama","missoes","kills","npcs","comercio","tempo"}'
    rankings7 = rankings[:-1] + ",missoes={ranking={},total=0},kills={ranking={},total=0},npcs={ranking={},total=0},comercio={ranking={},total=0}}"
    lua.execute(f"RankingZ_Window.onRankingData({{categories={cats7}, rankings={rankings7}}})")
    lua.execute("RankingZ_Window.instance.tabBar:setActive('geral'); RankingZ_Window.instance:selectScope('geral')")
    lua.execute("RankingZ_Window.instance.list:setScroll(RankingZ_Window.instance.list.rowH * 12)")
    wx, wy = lua.eval("RankingZ_Window.instance.x"), lua.eval("RankingZ_Window.instance.y")
    ww, wh = lua.eval("RankingZ_Window.instance.width"), lua.eval("RankingZ_Window.instance.height")
    bx = wx + lua.eval("RankingZ_Window.instance.refreshButton.x") + 30
    by = wy + lua.eval("RankingZ_Window.instance.refreshButton.y") + 10
    lua.execute(f"__mousemove({{RankingZ_Window.instance}}, {int(bx)}, {int(by)})")
    frame_window()
    ops1 = frame_window()
    K.rasterize(ops1, "rankingz_janela.png", outdir, crop=(int(wx) - 16, int(wy) - 16, int(wx + ww) + 16, int(wy + wh) + 16), scale=2)

    # painel de admin
    lua.execute("RankingZ_AdminWindow.instance:setVisible(true)")
    ax2, ay2 = lua.eval("RankingZ_AdminWindow.instance.x"), lua.eval("RankingZ_AdminWindow.instance.y")
    aw, ah = lua.eval("RankingZ_AdminWindow.instance.width"), lua.eval("RankingZ_AdminWindow.instance.height")
    lua.execute("RankingZ_AdminWindow.instance.searchEntry:setText('')")
    lua.execute(f"RankingZ_AdminWindow.onStatsData({{list={{{stats}}}}})")
    lua.execute("__mousemove({RankingZ_AdminWindow.instance}, -1000, -1000)")
    ops.clear()
    lua.execute("__frame(RankingZ_AdminWindow.instance)")
    K.rasterize(list(ops), "rankingz_admin.png", outdir, crop=(int(ax2) - 16, int(ay2) - 16, int(ax2 + aw) + 16, int(ay2 + ah) + 16), scale=2)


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
    print("\nTodos os testes do RankingZ passaram.")


if __name__ == "__main__":
    main()
