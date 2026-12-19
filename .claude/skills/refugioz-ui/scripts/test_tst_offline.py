#!/usr/bin/env python3
"""Teste offline da migracao da UI do TheSurvivalTriade (missoes) para o RZ_UIKit.

Carrega o Lua REAL do TsT (shared: fac/itens/missoes; client: estilo, HUD, quadro, boas-vindas, selecao de
foco, monitor) sobre o motor de UI simulado do kit. O que o servidor faria (rede) fica de fora: o que se
confere e a UI.

  1. carga: o estilo liga o kit; nenhuma classe de UI do TsT depende de NeatUI; todos os arquivos compilam;
  2. HUD: o icone proprio (TsT_MissionsIcon) segue sendo desenhado; arrastar nao abre; clique abre;
  3. quadro de missoes (estagio avancado): todas as paginas montam sem erro, nada passa da janela, os botoes
     existem e agem (aceitar envia o comando certo, abandonar e 'danger', botao do monitor);
  4. quadro (estagio sobrevivente): guia + lista; barra lateral so com o que esta liberado;
  5. boas-vindas e selecao de foco: abrem, cartoes selecionaveis, confirmar envia o comando;
  6. monitor HUD: desenha missao ativa com barras; abas quando ha diaria;
  7. sem o kit: o mesmo codigo carrega e desenha no visual antigo (sem erro);
  8. previas PNG.

Requisitos: pip install lupa pillow. Uso: python test_tst_offline.py [--out DIR]
"""
import argparse
import pathlib
import sys
import tempfile

import test_kit_offline as K   # motor simulado + rasterizador

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
REPO = K.REPO
TS = REPO / "Contents" / "mods" / "TheSurvivalTriade" / "42"
LUA_DIR = TS / "media" / "lua"
from PIL import Image  # noqa: E402

NEEDS_ICON = TS / "media" / "ui" / "TsT" / "icons"


def _tex_img(path):
    if path not in K.tex_cache:
        if path.startswith("item/"):
            K.tex_cache[path] = Image.new("RGBA", (32, 32), (150, 150, 160, 255))
        else:
            p = K.MOD / path
            if not p.exists():
                p = TS / path
            K.tex_cache[path] = Image.open(p).convert("RGBA")
    return K.tex_cache[path]


K.tex_img = _tex_img


def _tex_exists(path):
    return (K.MOD / path).exists() or (TS / path).exists()


K.G.__tex_exists = _tex_exists
K.G.__tex_size = lambda path: Image.open(K.MOD / path if (K.MOD / path).exists() else TS / path).size

lua.execute(f'''
package.path = "{LUA_DIR.as_posix()}/shared/?.lua;{LUA_DIR.as_posix()}/client/?.lua;" .. package.path
unpack = table.unpack
function isClient() return true end
function isServer() return false end
UIFont.Large = 4
Events.OnPlayerUpdate = {{ Add = function() end }}
__svHandlers = {{}}
Events.OnServerCommand = {{ Add = function(fn) table.insert(__svHandlers, fn) end }}
Events.OnCreatePlayer = {{ Add = function() end }}
Events.OnGameStart = {{ Add = function() end }}
Events.OnFillWorldObjectContextMenu = {{ Add = function() end }}
Events.EveryOneMinute = {{ Add = function() end }}
Events.OnConnected = {{ Add = function() end }}
setmetatable(Events, {{ __index = function(t, k) local e = {{ Add = function() end }}; rawset(t, k, e); return e end }})

-- texturas com tamanho
function getTexture(path)
  if __tex_exists(path) then
    local w, h = 32, 32
    return {{ path = path, getWidth = function() return w end, getHeight = function() return h end }}
  end
  return nil
end
function ISUIElement:drawTexture(t, x, y, a, r, g, b) __rec("tex", t.path, self:absX() + x, self:absY() + y, 20, 20, a or 1, r or 1, g or 1, b or 1) end
function ISUIElement:drawTextureScaled(t, x, y, w, h, a, r, g, b) __rec("tex", t.path, self:absX() + x, self:absY() + y, w, h, a or 1, r or 1, g or 1, b or 1) end
function ISUIElement:drawTextureScaledAspect(t, x, y, w, h, a, r, g, b) __rec("tex", t.path, self:absX() + x, self:absY() + y, w, h, a or 1, r or 1, g or 1, b or 1) end
function ISUIElement:clearChildren() for _, c in ipairs(self.children) do c.removed = true end self.children = {{}} end
function ISUIElement:setScrollChildren() end
function ISUIElement:addScrollBars() end
function ISUIElement:setYScroll(v) self.yScroll = v end
function ISUIElement:getYScroll() return self.yScroll or 0 end
function ISUIElement:setScrollHeight() end
function ISUIElement:bringToTop() end
function ISCollapsableWindow:close() self:setVisible(false) end
function ISButton:setDisplayBackground() end
function ISButton:setEnable(b) self.enable = b end
function ISButton:setTitle(t) self.title = t end
function ISButton:getTitle() return self.title end
function ISButton:updateTooltip() end
function ISButton:initialise() ISPanel.initialise(self) end
function ISButton:instantiate() ISUIElement.instantiate(self) end
function ISCollapsableWindow:setResizable() end
function ISCollapsableWindow:titleBarHeight() return 16 end

-- ISLabel e ISScrollingListBox minimos (vanilla: nome, cor, fonte; lista com doDrawItem por linha)
package.loaded["ISUI/ISLabel"] = true
ISLabel = ISUIElement:derive("ISLabel")
function ISLabel:new(x, y, h, name, r, g, b, a, font, left)
  local o = ISUIElement.new(self, x, y, 0, h)
  o.name, o.r, o.g, o.b, o.a, o.font = name, r, g, b, a, font
  o.width = getTextManager():MeasureStringX(font or UIFont.Small, tostring(name))
  return o
end
function ISLabel:render()
  self:drawText(tostring(self.name), 0, 0, self.r, self.g, self.b, self.a, self.font)
end
package.loaded["ISUI/ISScrollingListBox"] = true
ISScrollingListBox = ISPanel:derive("ISScrollingListBox")
function ISScrollingListBox:new(x, y, w, h)
  local o = ISPanel.new(self, x, y, w, h)
  o.items, o.itemheight, o.selected = {{}}, 18, 1
  o.yScroll = 0
  return o
end
function ISScrollingListBox:clear() self.items = {{}} end
function ISScrollingListBox:addItem(name, item)
  local it = {{ text = name, item = item, height = self.itemheight }}
  table.insert(self.items, it)
  return it
end
function ISScrollingListBox:rowAt(x, y)
  local acc = self.yScroll or 0
  for i, it in ipairs(self.items) do
    if y >= acc and y < acc + it.height then return i end
    acc = acc + it.height
  end
  return -1
end
function ISScrollingListBox:prerender() end
function ISScrollingListBox:render()
  self:setStencilRect(0, 0, self.width, self.height)
  local y = self.yScroll or 0
  for i, it in ipairs(self.items) do
    if self.doDrawItem then self.doDrawItem(self, y, it, i % 2 == 0) end
    y = y + it.height
  end
  self:clearStencilRect()
end
function ISScrollingListBox:setYScroll(v) self.yScroll = v end
function ISScrollingListBox:getYScroll() return self.yScroll or 0 end
ISRadioButtons = ISPanel:derive("ISRadioButtons")
package.loaded["ISUI/ISComboBox"] = true
package.loaded["ISUI/ISTextEntryBox"] = true
package.loaded["ISUI/ISContextMenu"] = true
ISContextMenu = ISPanel:derive("ISContextMenu")
function ISContextMenu.get() return {{ addOption = function() end }} end
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(t, x, y, w, h) local o = ISPanel.new(self, x, y, w, h); o.text = t or ""; return o end
function ISTextEntryBox:getText() return self.text end
function ISTextEntryBox:setText(t) self.text = t end
ISComboBox = ISPanel:derive("ISComboBox")
function ISComboBox:new(x, y, w, h) local o = ISPanel.new(self, x, y, w, h); o.options = {{}}; o.selected = 1; return o end
function ISComboBox:addOption(t) table.insert(self.options, {{ text = t }}) end
function ISComboBox:addOptionWithData(t, d) table.insert(self.options, {{ text = t, data = d }}) end
function ISComboBox:clear() self.options = {{}} end
function ISComboBox:select(t) end
function ISComboBox:setSelected(i) self.selected = i end
function ISComboBox:getSelectedText() local o = self.options[self.selected]; return o and o.text or "" end
function ISComboBox:getOptionData(i) local o = self.options[i or self.selected]; return o and o.data end
function ISComboBox:getOptionText(i) local o = self.options[i or self.selected]; return o and o.text or "" end

-- o jogo marca javaObject ao adicionar; o TsT testa `instance.javaObject`
local oldAdd = ISUIElement.addToUIManager
function ISUIElement:addToUIManager() self.javaObject = true; __lastAdded = self; oldAdd(self) end
package.loaded["ISUI/Maps/ISWorldMap"] = true
ISWorldMap = ISPanel:derive("ISWorldMap")
function ISWorldMap:prerender() end
ISMiniMapInner = ISPanel:derive("ISMiniMapInner")
function ISMiniMapInner:prerender() end
package.loaded["ISUI/AdminPanel/ISAdminPanelUI"] = true
ISAdminPanelUI = ISPanel:derive("ISAdminPanelUI")
function ISAdminPanelUI:create() end
function ISAdminPanelUI:onOptionMouseDown() end

__sent, __modData, __halo = {{}}, {{}}, {{}}
function sendClientCommand(player, module, command, args) table.insert(__sent, {{ module = module, command = command, args = args }}) end
__inv = {{ getItems = function() return {{ size = function() return 0 end, get = function() return nil end }} end,
          getCountTypeRecurse = function() return 0 end, getItemCountRecurse = function() return 0 end,
          containsTypeRecurse = function() return false end, getAllTypeRecurse = function() return {{ size = function() return 0 end }} end }}
__player = {{
  getX = function() return 100 end, getY = function() return 100 end, getZ = function() return 0 end,
  getInventory = function() return __inv end,
  getModData = function() return __modData end, getAccessLevel = function() return "" end, getUsername = function() return 'Ana' end,
  HaloText = function(_, text) table.insert(__halo, text) end,
}}
function getPlayer() return __player end
function getSpecificPlayer() return __player end
function getSoundManager() return {{ playUISound = function() end, playSound = function() end }} end
function getMouseX() return 0 end
function getMouseY() return 0 end
function getTimestamp() return 1000000 end
function getGameTime() return {{ getWorldAgeHours = function() return 100 end, getCalender = function() return nil end }} end
function getWorld() return {{ getWorld = function() return nil end }} end
SandboxVars = {{ TheSurvivalTriade = {{}} }}
__mods = {{ "RZ_UIKit", "TheSurvivalTriadeQuest" }}
function getActivatedMods()
  return {{ size = function() return #__mods end, get = function(_, i) return __mods[i + 1] end }}
end
''')


def sent(command=None):
    n = lua.eval("#__sent")
    out = [lua.eval(f"__sent[{i}].command") for i in range(1, n + 1)]
    return [c for c in out if command is None or c == command]


def clear_sent():
    lua.execute("__sent = {}; __halo = {}")


def frame(expr):
    ops.clear()
    lua.execute(f"__frame({expr})")
    return list(ops)


def texts(o):
    return [x[1] for x in o if x[0] == "text"]


def btn(expr):
    lua.execute(f"local b = {expr}; if b.enable ~= false then b.onclick(b.target, b) end")


def walk_buttons(expr):
    """Lista (titulo, x, y, w, h, kind) de todos os botoes visiveis sob `expr`."""
    lua.execute(f"""
      __btns = {{}}
      local function walk(el)
        if not el.visible then return end
        if el.onclick and el.title ~= nil and el.removed ~= true then
          table.insert(__btns, {{ title = el.title, x = el:absX(), y = el:absY(), w = el.width, h = el.height, kind = el.tstKind or el.kind, enable = el.enable ~= false }})
        end
        for _, c in ipairs(el.children) do walk(c) end
      end
      walk({expr})
    """)
    out = []
    for i in range(1, lua.eval("#__btns") + 1):
        out.append({k: lua.eval(f"__btns[{i}].{k}") for k in ("title", "x", "y", "w", "h", "kind", "enable")})
    return out


# ---------- 1) carga -------------------------------------------------------------------------------------------
for mod in ("TsT_Factions", "TsT_Items", "TsT_Missions", "TsT_AdminOverrides"):
    lua.execute(f'require "{mod}"')
lua.execute('TsT.MissionManager = TsT.MissionManager or {}; TsT.ProgressionManager = TsT.ProgressionManager or {}')
for mod in ("TsT_UI_Style", "TsT_Client", "TsT_UI_MissionMonitor", "TsT_UI_MissionBoard", "TsT_UI_Welcome", "TsT_UI_PathSelect",
            "TsT_ZoneMarker", "TsT_UI_WeekendEvent", "TsT_UI_FishingEvent", "TsT_UI_AdminPanel"):
    try:
        lua.execute(f'require "{mod}"')
    except Exception as e:  # noqa: BLE001
        check(False, f"{mod} nao carregou: {str(e)[:300]}")
check(lua.eval("TsT_Style.kit") is True, "o estilo deveria ligar o kit (RZ_UIKit ativo)")
check(lua.eval("TsT_MissionBoard ~= nil and TsT_Welcome ~= nil and TsT_PathSelect ~= nil and TsT_MissionMonitor ~= nil and TsT_AdminWindow ~= nil"),
      "janelas do TsT nao foram definidas")
src = "".join(p.read_text(encoding="utf-8") for p in (LUA_DIR / "client").glob("TsT_*.lua"))
for banned in ("NI_SquareButton", "NeatTool", "neatui", "NIVirtualScrollView"):
    check(banned not in src, f"UI do TsT referencia {banned}")
print("1) estilo, HUD, quadro, boas-vindas, foco, monitor, eventos e admin carregam sobre o kit")


# ---------- jogador de teste -------------------------------------------------------------------------------------
def make_player(stage="advanced", active=False, daily=False):
    lua.execute("__modData = {}")
    lua.execute(f"""
      local pos = TsT.initModData(__player)
      pos.stage = '{stage}'
      pos.welcomeSeen = true
      pos.money = 250
      pos.currentPath = 'combatant'
    """)
    if stage == "advanced":
        lua.execute("""
          local pos = TsT.getModData(__player)
          for _, id in ipairs(TsT.AdvancedPathIds) do
            local d = TsT.getAdvancedData(pos, id)
            d.fame = 120
          end
        """)
    if active:
        lua.execute("""
          local pos = TsT.getModData(__player)
          local mission
          for _, m in ipairs(TsT.Missions) do
            if m.pathId == (pos.stage == 'advanced' and 'combatant' or 'survivor') and (m.type == 'KILL' or m.type == 'MIXED') then mission = m break end
          end
          if mission then pos.activeMission = mission.id; pos.activeMissionData = { killsRealizados = 3 } end
        """)


# ---------- 2) HUD -------------------------------------------------------------------------------------------------
make_player()
# Icone solto (barra do kit desligada em Mod Options); a barra e conferida em 2b.
lua.execute('PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("hud_dock").value = false')
lua.execute("TsT.Client.criarHUD()")
hud = "__lastAdded"
check(lua.eval(f"{hud} ~= nil and {hud}.Type ~= nil") or lua.eval(f"{hud} ~= nil"), "o icone do HUD nao foi criado")
o = frame(hud)
check(any(op[0] == "tex" and "TsT_MissionsIcon" in op[1] for op in o), "o icone proprio das missoes (TsT_MissionsIcon) deveria seguir desenhado")
check(any(op[0] == "text" and op[1] == "Clique aqui!" for op in o), "a dica 'Clique aqui!' deveria aparecer no inicio")
check(lua.eval("TsT.Client.getHUDIconRect() ~= nil"), "retangulo do HUD")
lua.execute(f"{hud}:onMouseDown(5, 5); {hud}:onMouseMove(6, 0); {hud}:onMouseUp(5, 5)")
check(not lua.eval("TsT_MissionBoard.instance ~= nil"), "arrastar o HUD nao deveria abrir o quadro")
print("2) HUD: icone proprio mantido, dica, arrastar nao abre")

# ---------- 2b) barra de icones do kit (RZUI.HudDock) ------------------------------------------------------------
lua.execute('''
  PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("hud_dock").value = true
  package.loaded["TsT_Client"] = nil; require "TsT_Client"
  RZUI.HudDock.remove(); RZUI.HudDock.items = {}
  TsT_MissionBoard.instance = nil
  TsT.Client.criarHUD()
''')
check(lua.eval("RZUI.HudDock.has('tst_missions')"), "com a barra ligada as missoes deveriam se registrar nela")
check(lua.eval("RZUI.HudDock.instance ~= nil"), "a barra deveria existir")
dock = "RZUI.HudDock.instance"
o = frame(dock)
check(any(op[0] == "tex" and "TsT_MissionsIcon" in op[1] for op in o), "o icone das missoes deveria aparecer na barra")
check(not any(op[0] == "text" and op[1] == "Clique aqui!" for op in o), "na barra o balao 'Clique aqui!' vira um ponto, sem texto")
check(lua.eval("RZUI.HudDock.items.tst_missions.attention()") is True, "ponto de atencao antes do primeiro clique")
rect = lua.eval("(function() local x, y, w, h = TsT.Client.getHUDIconRect(); return x ~= nil and w == 36 end)()")
check(rect, "getHUDIconRect deveria apontar o botao na barra")
# espiao no lugar do quadro: abrir o quadro de verdade aqui mudaria o estado que a secao 3 espera
lua.execute("""
  __toggled = 0; __realToggle = TsT_MissionBoard.togglePanel
  TsT_MissionBoard.togglePanel = function() __toggled = __toggled + 1 end
  RZUI.HudDock.items.tst_missions.onClick()
  TsT_MissionBoard.togglePanel = __realToggle
""")
check(lua.eval("__toggled") == 1, "clicar no botao da barra deveria abrir o quadro")
check(lua.eval("RZUI.HudDock.items.tst_missions.attention()") is False, "o ponto some depois do primeiro clique")
lua.execute('''
  RZUI.HudDock.remove(); RZUI.HudDock.items = {}
  PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("hud_dock").value = false
  package.loaded["TsT_Client"] = nil; require "TsT_Client"
''')
print("2b) barra do kit: missoes registradas, ponto no lugar do balao, clique abre o quadro")

# ---------- 3) quadro, estagio avancado --------------------------------------------------------------------------
B = "TsT_MissionBoard.instance"


def open_board():
    lua.execute("if TsT_MissionBoard.instance then TsT_MissionBoard.instance:close() end")
    lua.execute("TsT_MissionBoard.instance = nil")
    lua.execute("TsT_MissionBoard:openPanel()")


def check_inside(expr, label):
    wx, wy, ww, wh = [lua.eval(f"{expr}.{k}") for k in ("x", "y", "width", "height")]
    o = frame(expr)
    clip = None
    for op in o:
        if op[0] == "clip":
            clip = (op[1], op[2], op[3], op[4])
            check(op[1] >= wx - 1 and op[2] >= wy - 1 and op[1] + op[3] <= wx + ww + 1 and op[2] + op[4] <= wy + wh + 1,
                  f"{label}: area recortada passa da janela {clip}")
        elif op[0] == "unclip":
            clip = None
        elif op[0] == "text" and op[9] == "l":
            if clip is not None and not (clip[0] <= op[2] <= clip[0] + clip[2] and clip[1] <= op[3] <= clip[1] + clip[3]):
                continue   # o jogo recorta (stencil): fora da area visivel nao aparece
            check(wx - 1 <= op[2] <= wx + ww and wy - 1 <= op[3] <= wy + wh + 1,
                  f"{label}: texto fora da janela {op[1]!r} em {op[2]},{op[3]} (janela {wx},{wy},{ww},{wh})")
    for b in walk_buttons(expr):
        check(b["x"] >= wx - 1 and b["x"] + b["w"] <= wx + ww + 1 and b["y"] >= wy - 1 and b["y"] + b["h"] <= wy + wh + 1,
              f"{label}: botao {b['title']!r} passa da janela")
    return o


NAV_JS = """
  local function walk(el, out) if el.navLabel ~= nil then table.insert(out, el) end for _, c in ipairs(el.children) do walk(c, out) end end
  __navs = {}; walk(%s, __navs)
"""


def nav_labels(expr):
    lua.execute(NAV_JS % expr)
    return [lua.eval(f"__navs[{i}].navLabel") for i in range(1, lua.eval("#__navs") + 1)]


def click_nav(expr, label):
    labels = nav_labels(expr)
    if label not in labels:
        check(False, f"item {label} ausente da barra lateral: {labels}")
        return False
    lua.execute(f"local b = __navs[{labels.index(label) + 1}]; b.onclick(b.target, b)")
    return True


make_player("advanced", active=True)
open_board()
check(lua.eval(f"{B} ~= nil and {B}:getIsVisible()"), "o quadro nao abriu")
check(lua.eval(f"{B}.height") <= K.SCREEN_H, f"quadro mais alto que a tela: {lua.eval(B + '.height')}")
o = check_inside(B, "quadro/missoes")
t = texts(o)
check("Survival Triade" in t, "titulo da janela ausente")
check(any(op[0] == "tex" and "icons/" in op[1] for op in o), "os icones do TsT (media/ui/TsT/icons) deveriam seguir desenhados")
btns = walk_buttons(B)
titles = [b["title"] for b in btns]
check("FECHAR" in titles, f"botao FECHAR ausente: {titles}")
check(any(b["title"].upper() in ("CONCLUIR", "ENTREGAR") for b in btns), "o botao de acao principal (CONCLUIR/ENTREGAR) deveria existir")
check(not any(b["kind"] == "primary" and b["title"].upper() in ("CONCLUIR", "ENTREGAR") for b in btns),
      "com o objetivo incompleto a acao principal fica desabilitada (neutra), nao primaria")
check(any(b["kind"] == "danger" and "ABANDON" in b["title"].upper() for b in btns), "ABANDONAR deveria ser 'danger'")
check(lua.eval(f"{B}.closeButton ~= nil"), "o botao de fechar da barra (kit) deveria existir")
labels = nav_labels(B)
check(len(labels) >= 9, f"barra lateral: 6 especializacoes + paginas, achei {labels}")
print("3a) quadro avancado/missoes: abre, cabe na tela, textos dentro, icones do TsT, primario e 'danger', barra lateral")

for want in ("Loja", "Status", "Ranking", "Evento"):
    if click_nav(B, want):
        check(lua.eval(f"{B} ~= nil"), "o quadro sumiu ao navegar")
        check_inside(B, f"quadro/{want}")
print("3b) todas as paginas (Loja, Status, Ranking, Evento) montam e cabem na janela")

lua.execute("""
  TsT_MissionBoard.onRankingData({ pathId = 'combatant', ranking = { { pos = 1, username = 'Ana', fame = 900 }, { pos = 2, username = 'Bruno', fame = 700 },
      { pos = 3, username = 'Carla', fame = 500 }, { pos = 4, username = 'Davi', fame = 100 } }, total = 4, totalPages = 1 })
""")
click_nav(B, "Ranking")
o = check_inside(B, "quadro/ranking com dados")
check("#1" in texts(o), "medalha do 1o lugar ausente no ranking")

make_player("advanced", active=False)
open_board()
click_nav(B, "Combatente")
btns = walk_buttons(B)
accept = [b for b in btns if "ACEITAR" in b["title"].upper()]
check(len(accept) == 1 and accept[0]["kind"] == "primary", f"deveria haver um ACEITAR primario: {[b['title'] for b in btns]}")
clear_sent()
lua.execute("""
  local function walk(el, out) if el.onclick and el.title and string.upper(el.title):find('ACEITAR') then table.insert(out, el) end for _, c in ipairs(el.children) do walk(c, out) end end
  local out = {}; walk(TsT_MissionBoard.instance, out); local b = out[1]; b.onclick(b.target, b)
""")
check(sent("acceptMission") or sent("acceptDailyMission"), f"ACEITAR deveria enviar acceptMission: {sent()}")
print("3c) ranking com medalhas e aceitar missao enviam o comando certo")

# ---------- 4) estagio sobrevivente -------------------------------------------------------------------------------------
make_player("survivor", active=True)
open_board()
o = check_inside(B, "quadro/sobrevivente")
t = texts(o)
check(any("Camila" in x for x in t), "a guia Camila deveria aparecer no estagio sobrevivente")
check(len(nav_labels(B)) <= 3, f"sobrevivente so ve a rota + paginas abertas: {nav_labels(B)}")
print("4) estagio sobrevivente: guia Camila, barra lateral enxuta")

# ---------- 5) boas-vindas e selecao de foco --------------------------------------------------------------------------
lua.execute("TsT_Welcome:openPanel()")
w = "TsT_Welcome.instance"
check_inside(w, "boas-vindas")
check(any("COMEC" in b["title"].upper() for b in walk_buttons(w)), "botao COMECAR ausente")
clear_sent()
lua.execute(f"""
  local function walk(el, out) if el.onclick and el.title and el.title:upper():find('COMEC') then table.insert(out, el) end for _, c in ipairs(el.children) do walk(c, out) end end
  local out = {{}}; walk({w}, out); out[1].onclick(out[1].target, out[1])
""")
check("markWelcomeSeen" in sent(), f"COMECAR deveria enviar markWelcomeSeen: {sent()}")
make_player("advanced")
lua.execute("TsT_PathSelect:openPanel(false)")
ps = "TsT_PathSelect.instance"
check_inside(ps, "selecao de foco")
check(lua.eval(f"{ps}.cards['fazendeiro'] ~= nil and {ps}.cards['cacador'] ~= nil"), "cartoes das especializacoes ausentes")
btn_confirm = [b for b in walk_buttons(ps) if "DEFINIR" in b["title"]]
check(len(btn_confirm) == 1 and btn_confirm[0]["kind"] == "primary", "DEFINIR FOCO deveria ser primario")
clear_sent()
lua.execute(f"local c = {ps}.cards['fazendeiro']; c.button.onclick(c.button.target, c.button)")
check(lua.eval(f"{ps}.cards['fazendeiro'].panel.tstSelected") is True, "selecionar deveria marcar o cartao")
lua.execute(f"""
  local function walk(el, out) if el.onclick and el.title == 'DEFINIR FOCO' then table.insert(out, el) end for _, c in ipairs(el.children) do walk(c, out) end end
  local out = {{}}; walk({ps}, out); out[1].onclick(out[1].target, out[1])
""")
cmds = sent()
check(("chooseAdvancedPath" in cmds or "changeAdvancedPath" in cmds) and lua.eval("__sent[1].args.pathId") == "fazendeiro",
      f"DEFINIR FOCO deveria enviar o foco escolhido: {cmds}")
print("5) boas-vindas e selecao de foco: abrem, cabem, escolher marca o cartao e confirmar envia o comando")

# ---------- 6) monitor ----------------------------------------------------------------------------------------------------
make_player("advanced", active=True)
lua.execute("TsT.MissionMonitor.setEnabled(true)")
mon = "TsT_MissionMonitor.instance"
check(lua.eval(f"{mon} ~= nil"), "o monitor deveria aparecer com uma missao ativa")
o = frame(mon)
check(any(op[0] == "rect" for op in o), "o monitor deveria desenhar corpo e barras")
t = texts(o)
check("Missao Ativa" in t, f"titulo do monitor ausente: {t[:6]}")
lua.execute(f"{mon}.compact = true")
o2 = frame(mon)
check(len(o2) > 3, "monitor compacto nao desenhou")
print("6) monitor HUD: missao ativa, barras de progresso e modo compacto")

# ---------- 6b) painel de admin ---------------------------------------------------------------------------------------------
lua.execute("TsT_AdminWindow:openPanel()")
adm = "TsT_AdminWindow.instance"
check(lua.eval(f"{adm} ~= nil and {adm}:getIsVisible()"), "o painel de admin nao abriu")
tabs_titles = [b["title"] for b in walk_buttons(adm) if b["y"] < lua.eval(f"{adm}.y") + 90]
check(len(tabs_titles) >= 4, f"abas do painel de admin: {tabs_titles}")
for title in tabs_titles:
    lua.execute(f"""
      local function walk(el, out) if el.onclick and el.title == '{title}' and el.y < 90 then table.insert(out, el) end for _, c in ipairs(el.children) do walk(c, out) end end
      local out = {{}}; walk({adm}, out); if out[1] then out[1].onclick(out[1].target, out[1]) end
    """)
    frame(adm)
check("FECHAR" in [b["title"] for b in walk_buttons(adm)], "botao FECHAR do admin ausente")
print("6b) painel de admin: abre e cada aba monta e desenha sem erro")


# ---------- 6d) sub-aba Agenda dos desafios ----------------------------------------------------------------------------
def click_title(expr, title):
    lua.execute(f"""
      local function walk(el) if el.onclick and el.title == '{title}' and el.enable ~= false then return el end
        for _, c in ipairs(el.children) do local r = walk(c); if r then return r end end end
      local b = walk({expr}); __clicked = b ~= nil; if b then b.onclick(b.target, b) end
    """)
    return lua.eval("__clicked")


check(click_title(adm, "Desafios Globais"), "aba Desafios Globais ausente")
clear_sent()
check(click_title(adm, "Agenda"), "sub-aba Agenda ausente")
check("RequestSchedule" in sent(), f"abrir a Agenda nao pediu a agenda ao servidor: {sent()}")
check("Carregando agenda do servidor..." in texts(frame(adm)), "Agenda sem dados nao mostrou o carregando")
lua.execute("""
  local payload = { serverNow = "2026-11-27 21:45", entries = {
    { typeId = "weekend", label = "Zumbis", title = "PREMIO: DESAFIO DE ZPOINTS!", active = true, completed = false,
      lastStart = "2026-11-27 21:39", scheduledStart = "2026-12-04 19:00", repeatDays = 7, timeLimitHours = 52,
      upcoming = { "2026-12-04 19:00", "2026-12-11 19:00", "2026-12-18 19:00", "2026-12-25 19:00" } },
    { typeId = "fishing", label = "Pesca", title = "Torneio de Pesca", active = false, completed = false,
      lastStart = "", scheduledStart = "2026-12-01 20:00", repeatDays = 0, timeLimitHours = 0, upcoming = { "2026-12-01 20:00" } },
    { typeId = "delivery", label = "Entrega", title = "Entrega Global", active = false, completed = false,
      lastStart = "", scheduledStart = "", repeatDays = 0, timeLimitHours = 0, upcoming = {} },
    { typeId = "npchunt", label = "NPCs", title = "Cacada Global", active = false, completed = false,
      lastStart = "", scheduledStart = "", repeatDays = 0, timeLimitHours = 0, upcoming = {} },
  } }
  for _, fn in ipairs(__svHandlers) do fn("TsT_Schedule", "Schedule", payload) end
""")
t = texts(frame(adm))
check(any("Horario do servidor agora: 2026-11-27 21:45" in x for x in t), "Agenda sem o horario do servidor")
check(t.index("2026-12-01 20:00") < t.index("2026-12-04 19:00"), "linha do tempo fora de ordem")
check(any("repete a cada 7 dia(s)" in x for x in t), "resumo da repeticao ausente")
bs = walk_buttons(adm)
saves = [b for b in bs if b["title"] == "Salvar agenda"]
check(len(saves) == 4, f"esperava 4 'Salvar agenda', veio {len(saves)}")
clears = [b for b in bs if b["title"] == "Cancelar agenda"]
check([b["enable"] for b in clears] == [True, True, False, False], f"'Cancelar agenda' habilitado errado: {[b['enable'] for b in clears]}")
check(any(b["title"] == "Pular proxima" for b in bs) and any(b["title"] == "Reiniciar agora" for b in bs), "botoes da agenda ausentes")
clear_sent()
check(click_title(adm, "Salvar agenda"), "nao clicou Salvar agenda")
check(sent() == ["AdminSetSchedule"] and lua.eval("__sent[1].module") == "TsT_Schedule"
      and lua.eval("__sent[1].args.typeId") == "weekend" and lua.eval("__sent[1].args.scheduledStart") == "2026-12-04 19:00"
      and lua.eval("__sent[1].args.repeatDays") == 7, f"Salvar agenda mandou errado: {sent()}")
clear_sent()
click_title(adm, "Pular proxima")
check(sent() == ["AdminSkipNext"], f"Pular proxima mandou {sent()}")
cw = lua.eval(f"{adm}.width")
for b in bs:
    check(b["x"] + b["w"] <= lua.eval(f"{adm}.x") + cw, f"botao '{b['title']}' sai da janela")
clear_sent()
check(click_title(adm, "Editar desafio"), "nao clicou Editar desafio")
check("Salvar configuracao" in [b["title"] for b in walk_buttons(adm)], "Editar desafio nao abriu o formulario do desafio")
print("6d) Agenda: carregando, linha do tempo, cartoes, botoes e comandos ao servidor")


# ---------- 6c) folga sob o titulo e recompensas sem invadir o botao ---------------------------------------------------
def first_panel(expr, field):
    lua.execute(f"""
      local function walk(el) if rawget(el, '{field}') ~= nil then return el end
        for _, c in ipairs(el.children) do local r = walk(c); if r then return r end end end
      __found = walk({expr})
    """)
    return "__found" if lua.eval("__found ~= nil") else None


def check_title_clearance():
    """A faixa 'Missoes' nao pode encostar na linha vermelha do titulo, com titulo de qualquer altura."""
    make_player("advanced")
    base_body = None
    for fh in (20, 28, 36):           # fonte do titulo: normal, grande, enorme
        lua.execute(f"__savedTitleFont = RZUI.T.fontH.title; RZUI.T.fontH.title = {fh}")
        open_board()
        th = lua.eval(f"{B}:titleBarHeight()")
        header = first_panel(B, "leftText")
        check(header is not None, "faixa de cabecalho nao encontrada")
        if header:
            gap = lua.eval(f"{header}.y") - th
            check(gap >= 8, f"titulo de {th}px: a faixa 'Missoes' comeca a {gap}px da linha do titulo (minimo 8)")
            body = lua.eval(f"{B}.height") - lua.eval(f"{header}.y") - 28
            if base_body is None:
                base_body = body
            check(abs(body - base_body) <= 1, f"titulo de {th}px: o corpo mudou de altura ({body} contra {base_body})")
        check(lua.eval(f"{B}.height") <= K.SCREEN_H, f"titulo de {th}px: janela mais alta que a tela")
        check_inside(B, f"quadro com titulo {th}px")
        lua.execute("RZUI.T.fontH.title = __savedTitleFont")
    open_board()


RELOAD_BOARD = """
  for _, m in ipairs({ "RZUI/Tokens", "TsT_UI_Style", "TsT_UI_MissionBoard" }) do package.loaded[m] = nil end
  require "RZUI/Tokens"; require "TsT_UI_Style"; require "TsT_UI_MissionBoard"
"""


def check_reward_clearance():
    """Muitas recompensas, com a fonte do jogador no normal e GRANDE (o quadro mede a fonte ao carregar):
    as fichas nunca passam por baixo do botao ACEITAR/CONCLUIR."""
    for body_h in (14, 18, 22):
        old = dict(K.FONT_H)
        K.FONT_H[1], K.FONT_H[3] = body_h, body_h - 2
        lua.execute(RELOAD_BOARD)
        reward_clearance_case(body_h)
        K.FONT_H.clear()
        K.FONT_H.update(old)
    lua.execute(RELOAD_BOARD)


def reward_clearance_case(body_h):
    make_player("advanced")
    lua.execute("""
      __savedRewards, __savedObjectives = {}, {}
      for _, m in ipairs(TsT.Missions) do
        __savedRewards[m] = m.rewards
        __savedObjectives[m] = m.objectives
        -- objetivos demais (mata + 3 entregas): o pior caso para o espaco do painel
        m.objectives = { kills = 150, items = { { name = 'Base.RippedSheets', count = 10 }, { name = 'Base.Nails', count = 20 }, { name = 'Base.Plank', count = 5 } } }
        m.rewards = { money = 120, fame = 30, items = { { type = 'Base.Bandage', count = 2 }, { type = 'Base.Pills', count = 1 },
                                                         { type = 'Base.Hammer', count = 1 }, { type = 'Base.Screwdriver', count = 3 } } }
      end
    """)
    open_board()
    # seleciona uma missao comum (a diaria, que vem primeiro, tem outras recompensas)
    lua.execute(f"""
      local function find(el) if rawget(el, 'selectedKey') ~= nil then return el end
        for _, c in ipairs(el.children) do local r = find(c); if r then return r end end end
      local list = find({B})
      local target, y, acc = nil, 0, 0
      for i, it in ipairs(list.items) do
        local row = it.item
        if row and not row.isHeader and not row.isInfo and row.key and row.kind == 'mission' and row.state == 'available' then target, y = i, acc end
        acc = acc + it.height
      end
      if target then list.onMouseDown(list, 5, y + 1) end
    """)
    seen = 0
    for _ in range(3):
        pane = first_panel(B, "chips")
        if pane:
            seen += 1
            bottom = lua.eval(f"{pane}:absY() + {pane}.rewardsY + {pane}.labelH") + max(
                [lua.eval(f"{pane}.chips[{i}].y") for i in range(1, lua.eval(f"#{pane}.chips") + 1)] or [0]) + 22
            for b in walk_buttons(B):
                if b["title"].upper() in ("ACEITAR", "CONCLUIR", "ENTREGAR"):
                    print(f"   fonte {body_h}: painel {lua.eval(pane + '.height')}px, fichas ate {bottom}, botao em {b['y']}, linhas de ficha {lua.eval('#' + pane + '.chips')} fichas, ocultas {lua.eval(pane + '.chips.hidden') or 0}")
                    check(bottom + 4 <= b["y"], f"fonte {body_h}: fichas de recompensa ({bottom}) invadem o botao {b['title']} ({b['y']})")
            check(lua.eval(f"{pane}.noteY") + 0 <= lua.eval(f"{pane}.height"), "a nota passa do fim do painel de detalhe")
        break
    check(seen > 0, "nenhum painel de detalhe com recompensas foi encontrado")
    lua.execute("for m, r in pairs(__savedRewards) do m.rewards = r end; for m, o in pairs(__savedObjectives) do m.objectives = o end")


check_title_clearance()
check_reward_clearance()
print("6c) folga sob o titulo (3 alturas de titulo) e recompensas sem invadir o botao")

# ---------- 7) sem o kit --------------------------------------------------------------------------------------------------
lua.execute("""
  local mods = { "TsT_UI_Style", "TsT_UI_MissionBoard", "TsT_UI_Welcome", "TsT_UI_PathSelect", "TsT_UI_MissionMonitor", "TsT_Client" }
  __saved = { RZUI = RZUI, mods = __mods }
  for _, m in ipairs(mods) do package.loaded[m] = nil end
  for _, m in ipairs({ "RZUI/Window", "RZUI/Button", "RZUI/Icons", "RZUI/Draw", "RZUI/Tokens" }) do package.loaded[m] = nil end
  RZUI = nil
  __mods = { "TheSurvivalTriadeQuest" }
  __kitReq = 0
  local real = require
  require = function(n) if n:find("^RZUI/") then __kitReq = __kitReq + 1; error("sem kit") end return real(n) end
  TsT_Style = nil
  local ok1 = pcall(real, "TsT_UI_Style")
  local ok2 = pcall(real, "TsT_UI_MissionBoard")
  __noKit = { ok1, ok2, TsT_Style and TsT_Style.kit }
  require = real
""")
check(lua.eval("__kitReq") == 0, "sem o kit ativo nao se deve nem tentar require (um require que falha marca o mod com [ERRORS])")
check(lua.eval("__noKit[1]") is True and lua.eval("__noKit[2]") is True, "sem o kit os arquivos deveriam carregar")
check(lua.eval("__noKit[3]") is False, "sem o kit TsT_Style.kit deve ser false")
lua.execute("TsT_MissionBoard.instance = nil")
make_player("advanced", active=True)
lua.execute("TsT_MissionBoard:openPanel()")
check_inside(B, "quadro sem kit")
check("FECHAR" in [b["title"] for b in walk_buttons(B)], "sem o kit o botao FECHAR do quadro deveria existir")
check(lua.eval(f"{B}.closeButton") is None, "sem o kit a janela e a vanilla (sem botoes do kit)")
print("7) sem o RZ_UIKit: carrega sem tentar require e o quadro desenha no visual antigo")


# ---------- 8) previas -------------------------------------------------------------------------------------------------------
def previews(outdir):
    lua.execute("""
      RZUI = __saved.RZUI; __mods = __saved.mods
      for _, m in ipairs({ "TsT_UI_Style", "TsT_UI_MissionBoard", "TsT_UI_Welcome", "TsT_UI_PathSelect", "TsT_UI_MissionMonitor", "TsT_Client" }) do package.loaded[m] = nil end
      for _, m in ipairs({ "RZUI/Window", "RZUI/Button", "RZUI/Icons", "RZUI/Draw", "RZUI/Tokens" }) do package.loaded[m] = nil end
      require "RZUI/Window"; require "RZUI/Button"; require "RZUI/Icons"
      require "TsT_UI_Style"; require "TsT_UI_MissionBoard"; require "TsT_UI_Welcome"; require "TsT_UI_PathSelect"
    """)

    def shot(expr, name, pad=16):
        wx, wy = lua.eval(f"{expr}.x"), lua.eval(f"{expr}.y")
        ww, wh = lua.eval(f"{expr}.width"), lua.eval(f"{expr}.height")
        o = frame(expr)
        K.rasterize(o, name, outdir, crop=(int(wx) - pad, int(wy) - pad, int(wx + ww) + pad, int(wy + wh) + pad), scale=1)

    lua.execute("__mousemove({}, -1000, -1000)")
    make_player("advanced", active=True)
    lua.execute("TsT_MissionBoard.instance = nil; TsT_MissionBoard:openPanel()")
    lua.execute(f"{B}:setX(10); {B}:setY(10)")
    shot(B, "tst_quadro_missoes.png")
    click_nav(B, "Status")
    shot(B, "tst_quadro_status.png")
    click_nav(B, "Ranking")
    shot(B, "tst_quadro_ranking.png")
    lua.execute("TsT_PathSelect.instance = nil; TsT_PathSelect:openPanel(false)")
    lua.execute("TsT_PathSelect.instance:setX(10); TsT_PathSelect.instance:setY(10)")
    lua.execute("local c = TsT_PathSelect.instance.cards['cacador']; c.button.onclick(c.button.target, c.button)")
    shot("TsT_PathSelect.instance", "tst_foco.png")
    lua.execute("TsT_Welcome.instance = nil; TsT_Welcome:openPanel()")
    lua.execute("TsT_Welcome.instance:setX(10); TsT_Welcome.instance:setY(10)")
    shot("TsT_Welcome.instance", "tst_boasvindas.png")
    lua.execute("TsT.MissionMonitor.setEnabled(true)")
    lua.execute("TsT_MissionMonitor.instance:setX(20); TsT_MissionMonitor.instance:setY(20)")
    shot("TsT_MissionMonitor.instance", "tst_monitor.png", pad=8)
    lua.execute("if TsT_AdminWindow.instance then TsT_AdminWindow.instance:close() end; TsT_AdminWindow:openPanel()")
    lua.execute(f"{adm}:setX(10); {adm}:setY(10)")
    click_title(adm, "Desafios Globais")
    click_title(adm, "Agenda")
    shot(adm, "tst_admin_agenda.png")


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
    print("\nTodos os testes do TsT passaram.")


if __name__ == "__main__":
    main()
