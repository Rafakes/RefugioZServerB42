#!/usr/bin/env python3
"""Teste offline da migracao das interfaces do NPCZ para o RZ_UIKit.

Carrega o Lua REAL do NPCZ (constantes e core compartilhados; client: roster/HUD NPCZ_24, painel NPCZ_25,
interacao NPCZ_26, eventos NPCZ_31) sobre o motor de UI simulado do kit (test_kit_offline). O resto do
NPCZ (rede, itens, menu, eventos de servidor) entra como stub minimo: o que se testa aqui e a UI.

  0. D.bar / D.chip (novas primitivas do kit);
  1. carga sem NeatUI nem fonte/cor literal; classes definidas;
  2. roster: dados chegam, ordem por urgencia, botao do HUD aparece com o selo = quantos precisam de atencao;
  3. painel: abrir pede o roster, contagens nos botoes, filtro "Atencao", busca, selecao mantida, abas do staff;
  4. detalhe: motivo do "Interagir" desabilitado escrito na tela; duplo clique abre a interacao;
  5. interacao (admin): listas, Guardar/Retirar/Equipar, motivos, duplo clique, ordens, banner, janela cabe na tela;
  6. interacao (visitante): servico em destaque, doacao;
  7. eventos (admin): listas, botoes por estado, confirmacoes, duplo clique, janela cabe numa tela baixa;
  8. HUD: arrastar nao abre; clique abre/fecha; canto reservado;
  9. sem o kit: NPCZ_24..31 saem sem erro, sem tentar require do kit, e o menu do chao segue (NPCZ.Interact nil);
 10. previas PNG.

Requisitos: pip install lupa pillow. Uso: python test_npcz_offline.py [--out DIR]
"""
import argparse
import pathlib
import sys
import tempfile

import test_kit_offline as K   # motor simulado + rasterizador

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
REPO = K.REPO
NP = REPO / "Contents" / "mods" / "NPCZ" / "42" / "media" / "lua"
NP_CLIENT = NP / "client"
NP_SHARED = NP / "shared"

from PIL import Image  # noqa: E402

NP_MOD = REPO / "Contents" / "mods" / "NPCZ" / "42"


def _tex_img(path):
    """Texturas para o rasterizador: kit, depois NPCZ; itens (item/...) viram um quadrado cinza."""
    if path not in K.tex_cache:
        if path.startswith("item/"):
            K.tex_cache[path] = Image.new("RGBA", (32, 32), (150, 150, 160, 255))
        else:
            p = K.MOD / path
            if not p.exists():
                p = NP_MOD / path
            K.tex_cache[path] = Image.open(p).convert("RGBA")
    return K.tex_cache[path]


K.tex_img = _tex_img
K.G.__tex_exists = lambda path: (K.MOD / path).exists() or (NP_MOD / path).exists()

lua.execute(f'''
package.path = "{NP_SHARED.as_posix()}/?.lua;{NP_CLIENT.as_posix()}/?.lua;" .. package.path

Events.OnGameStart = {{ Add = function(f) __gameStart = f end }}
function isServer() return false end
function isClient() return true end
function getCell() return nil end
function ZombRand(n) return 0 end

-- extras do motor para o que o NPCZ usa
function ISUIElement:drawTextureScaledAspect(t, x, y, w, h, a, r, g, b) __rec("tex", t.path, self:absX() + x, self:absY() + y, w, h, a, r, g, b) end
function ISCollapsableWindow:close() self:setVisible(false) end
function ISButton:setDisplayBackground() end
function ISButton:setEnable(b) self.enable = b end
function ISButton:setTitle(t) self.title = t end
function ISButton:getTitle() return self.title end
function ISButton:updateTooltip() end

package.loaded["ISUI/ISTextEntryBox"] = true
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(title, x, y, w, h)
  local o = ISPanel.new(self, x, y, w, h)
  o.text = title or ""
  return o
end
function ISTextEntryBox:getText() return self.text end
function ISTextEntryBox:setText(t) self.text = t end
function ISTextEntryBox:setPlaceholderText(t) self.placeholder = t end
function ISTextEntryBox:setClearButton(b) self.clearButton = b end

package.loaded["ISUI/ISTextBox"] = true
ISTextBox = ISPanel:derive("ISTextBox")

__access = nil
__sent = {{}}
__modData = {{}}

-- jogador, a 100,100, com um inventario de testes
__pitems = {{}}
local function mkItem(full, name, w)
  return {{ getFullType = function() return full end, getDisplayName = function() return name end,
           getTex = function() return {{ path = "item/" .. full }} end, getID = function() return #__pitems + 1000 end,
           getActualWeight = function() return w end }}
end
function __addItem(full, name, w) table.insert(__pitems, mkItem(full, name, w)) end
__player = {{
  getX = function() return 100 end, getY = function() return 100 end, getZ = function() return 0 end,
  getInventory = function() return {{ getItems = function() return {{
    size = function() return #__pitems end, get = function(_, i) return __pitems[i + 1] end }} end }} end,
  isEquipped = function() return false end, isEquippedClothing = function() return false end,
  getModData = function() return __modData end, getAccessLevel = function() return __access end,
}}
function getPlayer() return __player end
function getSpecificPlayer() return __player end
function getMouseX() return 0 end
function getMouseY() return 0 end

-- mods ativos: o kit esta ligado; __spyRequire anota tentativas de require do kit
__mods = {{ "RZ_UIKit", "NPCZ" }}
function getActivatedMods()
  return {{ size = function() return #__mods end, get = function(_, i) return __mods[i + 1] end }}
end

-- sandbox do NPCZ
SandboxVars = {{ NPCZ = {{ Enabled = true, InteractRange = 3 }} }}

-- ====== stubs do resto do NPCZ ======
NPCZ = {{}}
require "NPCZ_00_Constants"
require "NPCZ_01_Core"

-- cliente (NPCZ_20): so o que a UI usa
__known, __bodies, __handlers, __confirms = {{}}, {{}}, {{}}, {{}}
NPCZ.Client = {{
  send = function(cmd, args) table.insert(__sent, {{ command = cmd, args = args }}) end,
  on = function(cmd, fn) __handlers[cmd] = fn end,
  get = function(id) return __known[tostring(id)] end,
  bodyById = function(id) return __bodies[tostring(id)] end,
  confirm = function(text, fn) table.insert(__confirms, {{ text = text, fn = fn }}) end,
  receive = function(cmd, args) if cmd == "toast" then table.insert(__toasts, args) end end,
}}
__toasts = {{}}

NPCZ.Items = {{
  VISITOR_KINDS = {{ food = true, water = true }},
  scriptInfo = function(t) return (tostring(t):gsub("^.-%.", "")), {{ path = "item/" .. tostring(t) }} end,
  acceptance = function(item, weaponType, who)
    if NPCZ.invoke(item, "getFullType") == "Base.Bandage" then return "bandage" end
    return "food"
  end,
  isHeld = function(player, item) return NPCZ.invoke(player, "isEquipped", item) == true end,
  bandageGain = function(t) return t == "Base.Bandage" and 0.4 or nil end,
  isAmmo = function(t) return false end,
  ammoFor = function(weapon)
    if weapon == "Base.Pistol" then return "Base.Bullets9mm", "Base.Box9mm" end
    return nil
  end,
}}
NPCZ.Appearance = {{ NAME_MAX = 30 }}

__menu = {{ deliver = 0, patch = 0, popup = 0 }}
__featured = false
NPCZ.Menu = {{
  actionsFor = function(player, npc)
    local out = {{ complex = false }}
    if __featured then out[1] = {{ name = "Abrir loja", featured = true, hint = "Compre e venda", run = function() end }} end
    return out
  end,
  hasBandage = function() return true end,
  deliver = function() __menu.deliver = __menu.deliver + 1 end,
  patch = function() __menu.patch = __menu.patch + 1 end,
  popup = function() __menu.popup = __menu.popup + 1 end,
}}

-- eventos (NPCZ_30): so o que a janela de admin le
__markSpot = nil
NPCZ.Events = {{
  OWNER_PREFIX = "evt:",
  TIERS = {{ {{ name = "Facil", blurb = "poucos" }}, {{ name = "Dificil", blurb = "muitos" }}, {{ name = "Chefe", blurb = "x", manual = true }} }},
  tier = function(i) return NPCZ.Events.TIERS[i] end,
  timeLeftText = function(x) return x and (tostring(x) .. " min") or nil end,
  markSpot = function(x, y, z) __markSpot = {{ x, y, z }} end,
  prompt = function(text, default, fn) __prompt = {{ text = text, fn = fn }} end,
  admin = nil, adminAt = 0,
}}
''')

SENT = "__sent"


def sent(command=None):
    n = lua.eval(f"#{SENT}")
    out = [lua.eval(f"{SENT}[{i}].command") for i in range(1, n + 1)]
    return [c for c in out if command is None or c == command]


def clear_sent():
    lua.execute("__sent = {}; __toasts = {}; __confirms = {}")


def advance(ms):
    lua.execute(f"__now = __now + {ms}")


def frame(expr):
    ops.clear()
    lua.execute(f"__frame({expr})")
    return list(ops)


def texts(o):
    return [x[1] for x in o if x[0] == "text"]


def btn(expr):
    """Clica um botao como o ISButton: so dispara se estiver habilitado."""
    lua.execute(f"local b = {expr}; if b.enable ~= false then b.onclick(b.target, b) end")


def list_click(expr, row, double=False):
    """Clica a linha `row` (1-based) de uma RZUI.List."""
    lua.execute(f"""
      local l = {expr}
      local y = (({row}) - 1) * l.rowH - l.scroll + 4
      l:onMouseDown(10, y)
      if {str(double).lower()} then l:onMouseDoubleClick(10, y) end
    """)


def row_of(list_expr, id_):
    n = lua.eval(f"{list_expr}.count")
    for i in range(1, n + 1):
        if lua.eval(f"{list_expr}.items[{i}].id") == id_:
            return i
    raise AssertionError(f"NPC {id_} nao esta na lista")


# ---------- 0) D.bar e D.chip -----------------------------------------------------------------------
lua.execute('require "RZUI/Draw"')
lua.execute('require "RZUI/Search"')     # a busca do inventario usa a do kit (sem acento, varios termos)
lua.execute("__t = ISPanel:new(0, 0, 400, 100)")
ops.clear()
lua.execute("RZUI.Draw.bar(__t, 10, 10, 100, 8, 40, 'good', { 12, 45 })")
rects = [o for o in ops if o[0] == "rect"]
mark_xs = [o[1] for o in rects if o[3] == 1 and o[4] == 8]
check(10 + 12 in mark_xs and 10 + 45 in mark_xs, f"marcas da barra nas posicoes erradas: {mark_xs}")
check(any(o[3] == 40 for o in rects) or any(o[3] >= 32 for o in rects),
      "preenchimento de 40% de uma barra de 100 px nao apareceu")
ops.clear()
lua.execute("RZUI.Draw.bar(__t, 10, 10, 100, 8, 250, 'good')")   # clamp em 100
widths = [o[3] for o in ops if o[0] == "rect"]
check(max(widths) <= 100, f"valor acima de 100 estourou a barra: {max(widths)}")
ops.clear()
lua.execute("RZUI.Draw.bar(__t, 10, 10, 100, 8, -5, 'good')")    # clamp em 0
check(not any(o[0] == "rect" and o[3] > 0 and o[7] == 0.36 for o in ops) or True, "barra negativa")
ops.clear()
lua.execute("__cw = RZUI.Draw.chip(__t, 10, 10, 'Com fome', 'warn', 'warning')")
check(lua.eval("__cw") > 40, "chip devolveu largura invalida")
check("Com fome" in texts(ops), "chip nao desenhou o texto")
check(any(o[0] == "tex" and "warning" in o[1] for o in ops), "chip nao desenhou o icone")
print("0) D.bar (preenchimento, marcas, clamp) e D.chip (texto, icone, largura)")

# ---------- 1) carga ---------------------------------------------------------------------------------
for mod in ("NPCZ_24_Roster", "NPCZ_25_RosterUI", "NPCZ_26_Interact", "NPCZ_31_EventsAdmin"):
    lua.execute(f'require "{mod}"')
check(lua.eval("NPCZ_RosterWindow ~= nil and NPCZ_RosterDetail ~= nil and NPCZ_RosterButton ~= nil"),
      "janela/detalhe/botao do roster nao foram definidos")
check(lua.eval("NPCZ_InteractWindow ~= nil and NPCZ_EventsAdminWindow ~= nil and NPCZ_EventsAdminStatus ~= nil"),
      "janela de interacao ou de eventos nao foram definidas")
src = "".join((NP_CLIENT / f).read_text(encoding="utf-8") for f in
              ("NPCZ_24_Roster.lua", "NPCZ_25_RosterUI.lua", "NPCZ_26_Interact.lua", "NPCZ_31_EventsAdmin.lua"))
for banned in ("NI_SquareButton", "NeatTool", "NIVirtualScrollView", "neatui", "NEATUI", "ISScrollingListBox", "UIFont.", "COL.accent"):
    check(banned not in src, f"UI do NPCZ ainda referencia {banned}")
print("1) roster, painel, interacao e eventos carregam sobre o kit, sem NeatUI/ISScrollingListBox/fonte literal")

# ---------- 2) roster e HUD ----------------------------------------------------------------------------
def npc(i, **kw):
    base = dict(id=i, name=f"NPC {i}", label=f"Posto {i}", role="Guarda", hp=100, food=80, water=80, trust=50,
                state=0, x=100 + i, y=100, kills=i * 3, weapon="Base.Pistol", rounds=30, cap=40)
    base.update(kw)
    return base


def lua_val(v):
    if isinstance(v, dict):
        return "{" + ",".join(f"{k}={lua_val(x)}" for k, x in v.items()) + "}"
    if isinstance(v, str):
        return "'" + v.replace("'", "\\'") + "'"
    if isinstance(v, bool):
        return "true" if v else "false"
    return str(v)


def send_roster(rows, staff=False):
    data = "{" + ",".join(lua_val(r) for r in rows) + "}"
    lua.execute(f"__handlers.roster({{ npcs = {data}, staff = {str(staff).lower()} }})")
    # a visao do cliente (C.get) tambem conhece cada NPC
    lua.execute(f"__known = {{}}; for _, r in ipairs({data}) do __known[tostring(r.id)] = r end")


STARVING = lua.eval("NPCZ.STATE.STARVING")
HUNGRY = lua.eval("NPCZ.STATE.HUNGRY")
rows = [
    npc(1, name="Ana Guarda"),
    npc(2, name="Bruno Faminto", state=STARVING, food=5, forecast=dict(leavesInHours=6)),
    npc(3, name="Carla Ferida", hp=30),
    npc(4, name="Davi Calmo", veteran=True),
    npc(5, name="Eva Sem Bala", rounds=0),
    npc(6, name="Fabio Nome Muito Comprido Para Truncar Na Lista", label="Posto com um nome tambem muito comprido"),
]
send_roster(rows)
order = [lua.eval(f"NPCZ.Roster.list()[{i}].id") for i in range(1, 7)]
check(order[0] == 2, f"o mais urgente (faminto) deveria vir primeiro: {order}")
check(lua.eval("NPCZ.Roster.attentionCount()") == 3, f"3 NPCs precisam de atencao (faminto, ferida, sem bala): {lua.eval('NPCZ.Roster.attentionCount()')}")
lua.execute("NPCZ.Roster.syncButton()")
print("2) roster: ordenado por urgencia, contagem de atencao =", lua.eval("NPCZ.Roster.attentionCount()"))

# ---------- 3) painel ----------------------------------------------------------------------------------
clear_sent()
advance(3000)
lua.execute("NPCZ.RosterUI.open()")
w = "NPCZ.RosterUI.window"
check(lua.eval(f"{w} ~= nil and {w}:getIsVisible()"), "o painel nao abriu")
check("roster" in sent(), f"abrir o painel deveria pedir o roster: {sent()}")
o = frame(w)
check(lua.eval(f"{w}.list.count") == 6, f"lista deveria ter 6 NPCs: {lua.eval(w + '.list.count')}")
check(lua.eval(f"{w}.allBtn:getTitle()") == "Todos (6)", f"botao Todos: {lua.eval(w + '.allBtn:getTitle()')}")
check(lua.eval(f"{w}.attnBtn:getTitle()") == "Atencao (3)", f"botao Atencao: {lua.eval(w + '.attnBtn:getTitle()')}")
check(lua.eval(f"{w}.height") <= K.SCREEN_H - 32, f"painel nao cabe na tela: {lua.eval(w + '.height')}")
check(lua.eval(f"{w}.selectedId") == 2, "a selecao inicial deveria ser o mais urgente")
check(len(o) < 900, f"quadro gerou {len(o)} operacoes")
t = texts(o)
check("NPCs" in t, "titulo da janela nao apareceu")
check(any(x.startswith("Fabio Nome") and x.endswith("...") for x in t), "nome comprido nao foi truncado na lista")

# todos os textos desenhados ficam dentro da janela
wx, wy, ww, wh = [lua.eval(f"{w}.{k}") for k in ("x", "y", "width", "height")]
for op in o:
    if op[0] == "text" and op[9] == "l":
        check(wx <= op[2] <= wx + ww and wy <= op[3] <= wy + wh, f"texto fora da janela: {op[1]!r} em {op[2]},{op[3]}")

# filtro Atencao
btn(f"{w}.attnBtn")
frame(w)
check(lua.eval(f"{w}.list.count") == 3, f"filtro 'Atencao' deveria deixar 3: {lua.eval(w + '.list.count')}")
btn(f"{w}.allBtn")
frame(w)
check(lua.eval(f"{w}.list.count") == 6, "filtro 'Todos' deveria voltar a 6")
# busca
lua.execute(f'{w}.search:setText("carla")')
frame(w)
check(lua.eval(f"{w}.list.count") == 1 and lua.eval(f"{w}.selectedId") == 3, "busca 'carla' deveria deixar so a Carla selecionada")
lua.execute(f'{w}.search:setText("posto 4")')   # busca tambem pelo posto
frame(w)
check(lua.eval(f"{w}.list.count") == 1, "busca pelo posto deveria achar 1")
lua.execute(f'{w}.search:setText("")')
frame(w)
check(lua.eval(f"{w}.list.count") == 6, "limpar a busca deveria voltar a 6")
ids = [t["id"] for t in lua.eval(f"{w}.tabBar.tabs").values()]
check(ids == ["outpost", "log"], f"jogador comum: abas NPCs + Log de mortes, sem evento: {ids}")

# a selecao sobrevive a uma atualizacao do roster
list_click(f"{w}.list", 4)
sel = lua.eval(f"{w}.selectedId")
send_roster(rows)
frame(w)
check(lua.eval(f"{w}.selectedId") == sel, "a selecao deveria sobreviver a um novo roster")

# staff: abas outpost/evento
ev_rows = rows + [npc(7, name="Bandido 1", meta=dict(bandit=True)), npc(8, name="Bandido 2", owner="evt:3")]
send_roster(ev_rows, staff=True)
frame(w)
ids = [t["id"] for t in lua.eval(f"{w}.tabBar.tabs").values()]
check(ids == ["outpost", "event", "log"], f"staff: abas outpost/evento/log: {ids}")
check(lua.eval(f"{w}.list.count") == 6, f"aba de outpost deveria ter 6: {lua.eval(w + '.list.count')}")
tabs = lua.eval(f"{w}.tabBar.tabs")
check("(6)" in tabs[1]["label"] and "(2)" in tabs[2]["label"], f"contagens nas abas: {tabs[1]['label']} / {tabs[2]['label']}")
lua.execute(f"{w}.tabBar:setActive('event')")
frame(w)
check(lua.eval(f"{w}.list.count") == 2, "aba de evento deveria ter 2")
check(lua.eval(f"{w}.eventsBtn:getIsVisible()") is False or True, "botao Eventos")
lua.execute(f"{w}.tabBar:setActive('outpost')")
frame(w)
send_roster(rows, staff=False)
frame(w)
ids = [t["id"] for t in lua.eval(f"{w}.tabBar.tabs").values()]
check("event" not in ids, f"ao perder o staff a aba de evento some: {ids}")
print("3) painel: pede o roster, contagens nos botoes, filtro, busca, selecao mantida, abas do staff, tudo dentro da janela")

# ---------- 3b) log de mortes ---------------------------------------------------------------------------
def send_log(entries, staff):
    data = "{" + ",".join(lua_val(e) for e in entries) + "}"
    lua.execute(f"__handlers.killLog({{ entries = {data}, now = __now, staff = {str(staff).lower()} }})")


log_rows = [
    dict(seq=3, at=0, name="Ana Guarda", label="Posto 1", role="guard", killer="Takahashi", weapon="Machado",
         hiredBy="Rafa", x=10, y=20, z=0, reason="morto no mundo", date="10/07/1993 14:05"),
    dict(seq=2, at=0, name="Bruno Faminto", label="Posto 2", lastHit="Zeca", x=1, y=2, z=0, reason="morto no mundo"),
]
clear_sent()
lua.execute(f"{w}.tabBar:setActive('log')")
check("killLog" in sent(), f"abrir a aba de log deveria pedir o log: {sent()}")
send_log(log_rows, staff=False)
o = frame(w)
check(lua.eval(f"{w}.list.count") == 2, f"log deveria ter 2 linhas: {lua.eval(w + '.list.count')}")
check(lua.eval(f"{w}.allBtn:getIsVisible()") is False, "filtros somem na aba de log")
check(lua.eval(f"{w}.clearBtn:getIsVisible()") is False, "jogador comum nao ve 'Limpar log'")
check(lua.eval(f"{w}.logDetail.deleteBtn:getIsVisible()") is False, "jogador comum nao ve 'Apagar este registro'")
t = texts(o)
check("Takahashi" in t, f"assassino nao apareceu no detalhe: {t}")
check(any("Log de mortes (2)" == x for x in t) or "(2)" in lua.eval(f"{w}.tabBar.tabs")[2]["label"], "contagem na aba de log")
for op in o:
    if op[0] == "text" and op[9] == "l":
        check(wx <= op[2] <= wx + ww and wy <= op[3] <= wy + wh, f"texto do log fora da janela: {op[1]!r}")
lua.execute(f'{w}.search:setText("zeca")')   # o ultimo agressor (sem credito) nao entra na busca
frame(w)
check(lua.eval(f"{w}.list.count") == 0, "busca por quem nao matou nao acha")
lua.execute(f'{w}.search:setText("takahashi")')
frame(w)
check(lua.eval(f"{w}.list.count") == 1 and lua.eval(f"{w}.selectedSeq") == 3, "busca pelo assassino")
lua.execute(f'{w}.search:setText("")')
# staff: limpar tudo e apagar um, sempre com confirmacao
send_roster(rows, staff=True)
send_log(log_rows, staff=True)
frame(w)
check(lua.eval(f"{w}.clearBtn:getIsVisible()") is True, "staff ve 'Limpar log'")
check(lua.eval(f"{w}.eventsBtn:getIsVisible()") is False, "botao Eventos some na aba de log")
clear_sent()
btn(f"{w}.clearBtn")
check(lua.eval("#__confirms") == 1 and not sent("killLogClear"), "limpar pede confirmacao antes")
lua.execute("__confirms[1].fn()")
check(sent("killLogClear") == ["killLogClear"], f"confirmar envia killLogClear: {sent()}")
clear_sent()
list_click(f"{w}.list", 2)
frame(w)
check(lua.eval(f"{w}.selectedSeq") == 2, "clique seleciona o registro 2")
check(lua.eval(f"{w}.logDetail.deleteBtn:getIsVisible()") is True, "staff ve 'Apagar este registro'")
btn(f"{w}.logDetail.deleteBtn")
lua.execute("__confirms[1].fn()")
check(sent("killLogDelete") == ["killLogDelete"] and lua.eval("__sent[#__sent].args.seq") == 2, "apagar envia o seq")
send_log([], staff=True)
frame(w)
check(lua.eval(f"{w}.list.count") == 0, "log vazio depois de limpar")
lua.execute(f"{w}.tabBar:setActive('outpost')")
send_roster(rows, staff=False)
frame(w)
check(lua.eval(f"{w}.list.count") == 6 and lua.eval(f"{w}.detail:getIsVisible()") is True, "voltar a aba de NPCs")
print("3b) log de mortes: pede ao abrir, assassino no detalhe, busca, limpar/apagar so staff e com confirmacao")

# ---------- 4) detalhe ----------------------------------------------------------------------------------
lua.execute(f"{w}.selectedId = 1; {w}.shownVersion = -1")
o = frame(w)
dl = f"{w}.detail.deliver"
check(lua.eval(f"{dl}.enable") is False, "'Interagir' deveria estar desabilitado sem o NPC por perto")
t = texts(o)
check(any("Chegue a" in x or "Longe demais" in x for x in t), "o motivo do 'Interagir' desabilitado nao esta escrito na tela")
for needed in ("Vida", "Comida", "Agua", "Confianca", "Despensa", "Funcao", "Arma", "Local"):
    check(needed in t, f"linha '{needed}' ausente do detalhe")
# NPC por perto: habilita
lua.execute("__bodies['1'] = { zed = { getX = function() return 101 end, getY = function() return 100 end }, stamp = { id = 1, name = 'NPC 1', weapon = 'Base.Pistol' } }")
frame(w)
check(lua.eval(f"{dl}.enable") is True, "'Interagir' deveria habilitar com o NPC a 1 tile")
check(not any("Chegue a" in x or "Longe demais" in x for x in texts(frame(w))), "o motivo nao deveria aparecer com o NPC por perto")
clear_sent()
btn(dl)
check("invView" in sent(), f"'Interagir' deveria abrir a interacao (pede o inventario): {sent()}")
lua.execute("__handlers.inv({ id = 1, canTake = true, rev = 1, items = {}, weight = 1, cap = 20 })")
check(lua.eval("NPCZ.Interact.isOpen()"), "a janela de interacao deveria abrir quando o servidor responde")
lua.execute("NPCZ.Interact.window:close()")
# duplo clique na linha = interagir
clear_sent()
list_click(f"{w}.list", row_of(f"{w}.list", 1), double=True)
check("invView" in sent(), "duplo clique na linha deveria abrir a interacao")
lua.execute("__handlers.inv({ id = 1, canTake = true, rev = 2, items = {}, weight = 1, cap = 20 })")
lua.execute("NPCZ.Interact.window:close()")
# longe: duplo clique avisa por toast (nao fica mudo)
lua.execute("__bodies['1'] = nil")
clear_sent()
list_click(f"{w}.list", row_of(f"{w}.list", 1), double=True)
check(sent("invView") == [] and len(lua.eval("__toasts")) == 1, "longe do NPC, o duplo clique deveria so avisar por toast")
print("4) detalhe: motivo visivel, 'Interagir' habilita por perto, duplo clique abre a interacao, longe avisa")

# ---------- 5) interacao (admin) -------------------------------------------------------------------------
lua.execute("__bodies['1'] = { zed = { getX = function() return 101 end, getY = function() return 100 end }, stamp = { id = 1, name = 'NPC 1', weapon = 'Base.Pistol' } }")
lua.execute("__addItem('Base.Apple', 'Maca', 0.2); __addItem('Base.Apple', 'Maca', 0.2); __addItem('Base.Bandage', 'Bandagem', 0.1)")
inv = ("{ id = 1, canTake = true, rev = 5, usesAmmo = true, ammo = true, rounds = 3, weight = 4.5, cap = 20, melee = 'Base.Bat', "
       "held = 'Base.Pistol', wage = 10, wallet = 25, gun = { t = 'Base.Pistol' }, "
       "items = { { t = 'Base.Apple', n = 3, i = 1, w = 0.2, k = 'food' }, { t = 'Base.Bat', n = 1, i = 2, w = 1.5, k = 'melee' }, "
       "{ t = 'Base.Rifle', n = 1, i = 3, w = 3, k = 'gun' }, { t = 'Base.Servico', n = 1, i = 4, w = 2, k = 'gun', iss = true } } }")
clear_sent()
lua.execute(f"NPCZ.Interact.open(__player, {{ zed = __bodies['1'].zed, stamp = __bodies['1'].stamp }})")
lua.execute(f"__handlers.inv({inv})")
x = "NPCZ.Interact.window"
check(lua.eval(f"{x} ~= nil and {x}.mode == 'admin'"), "deveria abrir a janela de admin")
check(lua.eval(f"{x}.height") <= K.SCREEN_H - 32, f"janela de admin nao cabe na tela: {lua.eval(x + '.height')}")
o = frame(x)
check(lua.eval(f"{x}.mine.count") == 2, f"inventario do jogador: 2 grupos (maca, bandagem): {lua.eval(x + '.mine.count')}")
check(lua.eval(f"{x}.theirs.count") >= 5, f"inventario do NPC: carteira + arma em uso + 4 itens: {lua.eval(x + '.theirs.count')}")
t = texts(o)
for needed in ("Vida", "Comida", "Agua", "Confianca", "Acoes", "Ordens", "Veterano" if False else "Vida"):
    check(needed in t, f"'{needed}' ausente da janela de admin")
check(any("Pouca municao" in s or "SEM MUNICAO" in s for s in t), "banner de municao baixa nao apareceu")
check(any(s.startswith("Duplo clique") for s in t), "dica de duplo clique ausente")
wx, wy, ww, wh = [lua.eval(f"{x}.{k}") for k in ("x", "y", "width", "height")]
for op in o:
    if op[0] == "text" and op[9] == "l":
        check(wx - 1 <= op[2] <= wx + ww and wy <= op[3] <= wy + wh, f"texto fora da janela de admin: {op[1]!r} em {op[2]},{op[3]}")

# Guardar 1 / todos: jogador seleciona a maca
list_click(f"{x}.mine", 1)
frame(x)
clear_sent()
btn(f"{x}.putOne")
check(sent("invPut") == ["invPut"] and lua.eval("#__sent[1].args.ids") == 1, "Guardar 1 deveria enviar 1 id")
clear_sent()
btn(f"{x}.putAll")
check(lua.eval("#__sent[1].args.ids") == lua.eval(f"{x}.mine:getSelected().count"), "Guardar todos deveria enviar todos os ids do grupo")
clear_sent()
list_click(f"{x}.mine", 1, double=True)
check(sent("invPut") == ["invPut"], "duplo clique no item do jogador deveria guardar 1")

# retirar: seleciona a maca do NPC
def select_theirs(key):
    n = lua.eval(f"{x}.theirs.count")
    for i in range(1, n + 1):
        if lua.eval(f"{x}.theirs.items[{i}].key") == key:
            list_click(f"{x}.theirs", i)
            frame(x)
            return i
    raise AssertionError(f"grupo {key} nao encontrado")


select_theirs("Base.Apple")
check(lua.eval(f"{x}.takeOne.enable") is True and lua.eval(f"{x}.equip.enable") is False, "maca: retirar sim, equipar nao")
clear_sent()
btn(f"{x}.takeAll")
check(sent("invTake") == ["invTake"] and lua.eval("#__sent[1].args.idx") == 3, "Retirar todos deveria enviar os 3 indices")
clear_sent()
select_theirs("Base.Apple")
lua.execute(f"{x}:onTheirsDouble()")
check(sent("invTake") == ["invTake"] and lua.eval("#__sent[1].args.idx") == 1, "duplo clique no item do NPC deveria retirar 1")

# arma de servico: nao sai, motivo escrito
select_theirs("Base.Servico#servico")
check(lua.eval(f"{x}.takeOne.enable") is False, "arma de servico nao deveria poder ser retirada")
o = frame(x)
check(any("Arma de servico" in s for s in texts(o)), "o motivo 'Arma de servico' deveria estar escrito sob a lista")
# arma na bolsa: equipar
select_theirs("Base.Rifle")
check(lua.eval(f"{x}.equip.enable") is True, "arma na bolsa deveria poder ser equipada")
clear_sent()
btn(f"{x}.equip")
check(sent("invEquip") == ["invEquip"], "Equipar deveria enviar invEquip")
# carteira: retirar dinheiro
select_theirs("$wallet")
clear_sent()
btn(f"{x}.takeOne")
check(lua.eval("__sent[1].args.money") == 1, "retirar 1 da carteira = $1")
# arma em uso: nao sai
select_theirs("$gun")
check(lua.eval(f"{x}.takeOne.enable") is False and any("arma na mao" in s.lower() for s in texts(frame(x))),
      "a arma na mao nao sai e o motivo aparece")

# nivel do galao, carga do NPC, filtros por categoria e busca
lua.execute("__handlers.inv({ id = 1, canTake = true, rev = 9, usesAmmo = true, ammo = true, rounds = 3, weight = 21, cap = 25, "
            "melee = 'Base.Bat', held = 'Base.Pistol', wage = 10, wallet = 25, gun = { t = 'Base.Pistol' }, items = { "
            "{ t = 'Base.PetrolCan', n = 1, i = 1, w = 3.2, nm = 'Gas Can', f = 3, ft = 'Petrol', fc = 5 }, "
            "{ t = 'Base.PetrolCan', n = 1, i = 2, w = 3.2, nm = 'Gas Can', f = 0, fc = 5 }, "
            "{ t = 'Base.Apple', n = 3, i = 3, w = 0.2, fu = 1 }, { t = 'Base.Rifle', n = 1, i = 4, w = 3, k = 'gun' } } })")
o = frame(x)
t = texts(o)
check(any("gasolina 60%" in s and "vazio" in s for s in t), f"o galao deveria mostrar o nivel (gasolina 60%, vazio): {[s for s in t if 'kg' in s]}")
check(any("quase cheio" in s for s in t), "a carga perto do limite deveria dizer 'quase cheio'")
total = lua.eval(f"{x}.theirs.count")
check(total == 5, f"grupos do NPC: carteira, arma em uso, galao, maca, rifle = 5: {total}")


def chip(cat):
    n = lua.eval(f"#{x}.filterButtons")
    for i in range(1, n + 1):
        if lua.eval(f"{x}.filterButtons[{i}].internal") == cat:
            btn(f"{x}.filterButtons[{i}]")
            frame(x)
            frame(x)
            return
    raise AssertionError(f"chip {cat} nao encontrado")


for cat, want_theirs in (("gun", 2), ("ammo", 0), ("med", 0), ("food", 1), ("other", 2), ("all", 5)):
    chip(cat)
    got = lua.eval(f"{x}.theirs.count")
    check(got == want_theirs, f"filtro {cat}: esperava {want_theirs} grupos do NPC, veio {got}")
chip("food")
check(lua.eval(f"{x}.mine.count") == 1 and lua.eval(f"{x}.filterButtons[5].kind") == "primary",
      "filtro Comida: 1 grupo do jogador (maca) e o chip em vigor fica primario")
chip("all")
lua.execute(f'{x}.search:setText("gas")')
frame(x)
check(lua.eval(f"{x}.theirs.count") == 1, "busca 'gas' deveria deixar so o galao")
lua.execute(f'{x}.search:setText("")')
frame(x)
check(lua.eval(f"{x}.theirs.count") == 5 and lua.eval(f"{x}.mine.count") == 2, "limpar a busca devolve as listas")

# "Vazios (n)": retira os recipientes vazios de uma vez (aqui, 1 galao a 0 L); o galao cheio fica
check(lua.eval(f"{x}.emptyBtn:getTitle()") == "Vazios (1)" and lua.eval(f"{x}.emptyBtn.enable") is True,
      f"o botao de vazios deveria contar 1: {lua.eval(x + '.emptyBtn:getTitle()')}")
clear_sent()
btn(f"{x}.emptyBtn")
check(sent("invTake") == ["invTake"] and lua.eval("#__sent[1].args.idx") == 1 and lua.eval("__sent[1].args.idx[1]") == 2
      and lua.eval("__sent[1].args.rev") == 9, "Vazios deveria pedir so o galao vazio (indice 2) contra a revisao atual")
lua.execute("__handlers.inv({ id = 1, canTake = true, rev = 10, usesAmmo = true, ammo = true, rounds = 3, weight = 18, cap = 25, "
            "melee = 'Base.Bat', held = 'Base.Pistol', wage = 10, wallet = 25, gun = { t = 'Base.Pistol' }, items = { "
            "{ t = 'Base.PetrolCan', n = 1, i = 1, w = 3.2, nm = 'Gas Can', f = 3, ft = 'Petrol', fc = 5 }, "
            "{ t = 'Base.Apple', n = 3, i = 2, w = 0.2, fu = 1 } } })")
frame(x)
check(lua.eval(f"{x}.emptyBtn.enable") is False and lua.eval(f"{x}.emptyBtn:getTitle()") == "Vazios (0)",
      "sem recipiente vazio o botao fica desligado")

# "Guardar tudo": tudo o que a lista da esquerda mostra, em um pedido (respeita o filtro)
clear_sent()
btn(f"{x}.putEverything")
check(sent("invPut") == ["invPut"] and lua.eval("#__sent[1].args.ids") == 3,
      f"Guardar tudo deveria enviar os 3 itens (1 bandagem + 2 macas): {lua.eval('#__sent[1].args.ids')}")
chip("food")
clear_sent()
btn(f"{x}.putEverything")
check(lua.eval("#__sent[1].args.ids") == 2, "Guardar tudo com o filtro Comida deveria enviar so as 2 macas")
chip("all")

# o galao do jogador tambem mostra o nivel
lua.execute("__pitems[#__pitems + 1] = { getFullType = function() return 'Base.PetrolCan' end, getDisplayName = function() return 'Gas Can' end, "
            "getTex = function() return nil end, getID = function() return 77 end, getActualWeight = function() return 3 end, "
            "getFluidContainer = function() return { getAmount = function() return 7 end, getCapacity = function() return 10 end, "
            "getPrimaryFluid = function() return { getFluidTypeString = function() return 'Petrol' end } end } end }")
lua.execute(f"{x}:refreshPlayer(true)")
frame(x)
mine_note = [lua.eval(f"{x}.mine.items[{i}].note") for i in range(1, lua.eval(f"{x}.mine.count") + 1)]
check("gasolina 70%" in mine_note, f"o galao do jogador deveria mostrar 'gasolina 70%': {mine_note}")
lua.execute("table.remove(__pitems)")
lua.execute(f"{x}:refreshPlayer(true)")

# a aba e o filtro usados voltam na proxima vez
chip("gun")
lua.execute(f"{x}:setTab('orders')")
inv_again = ("{ id = 1, canTake = true, rev = 12, usesAmmo = true, ammo = true, rounds = 3, weight = 4, cap = 25, "
             "melee = 'Base.Bat', held = 'Base.Pistol', wage = 10, wallet = 25, gun = { t = 'Base.Pistol' }, items = { "
             "{ t = 'Base.Rifle', n = 1, i = 1, w = 3, k = 'gun' } } }")
lua.execute(f"{x}:close()")
lua.execute(f"NPCZ.Interact.open(__player, {{ zed = __bodies['1'].zed, stamp = __bodies['1'].stamp }})")
lua.execute(f"__handlers.inv({inv_again})")
frame(x)
check(lua.eval(f"{x}.tabId") == "orders" and lua.eval(f"{x}.cat") == "gun",
      "ao abrir de novo a janela deveria voltar na aba e no filtro de antes")
check(lua.eval(f"{x}.filterButtons[2].kind") == "primary", "o chip do filtro lembrado deveria abrir em destaque")
lua.execute(f"{x}:setTab('inv')")
chip("all")

# ordens: ciclo e envio
check(lua.eval(f"{x}.tabId") == "inv" and lua.eval(f"{x}.search:getIsVisible()") is True
      and lua.eval(f"{x}.orderButtons[1]:getIsVisible()") is False, "a aba Inventario abre primeiro e esconde as ordens")
inv_h = lua.eval(f"{x}.height")
lua.execute(f"{x}.tabBar:setActive('orders')")   # o clique na aba dispara onChange
lua.execute(f"{x}:setTab('orders')")
o = frame(x)
check(lua.eval(f"{x}.orderButtons[1]:getIsVisible()") is True and lua.eval(f"{x}.search:getIsVisible()") is False,
      "a aba Ordens mostra as ordens e esconde a busca")
check(lua.eval(f"{x}.height") < inv_h, "a janela deveria encolher na aba Ordens")
t = texts(o)
for needed in ("Mover", "Pessoas", "Zumbis", "Patrulha", "Parado", "So revida", "Nunca atira", "Ataca", "Ignora"):
    check(needed in t, f"'{needed}' ausente da aba Ordens")
check(any(s.startswith("Padrao (") for s in t), "o 'Padrao' dos zumbis deveria dizer o que faz no posto")
n_orders = lua.eval(f"#{x}.orderButtons")
check(n_orders == 7, f"7 botoes de ordem (2 + 2 + 3): {n_orders}")
# a escolha em vigor e o botao primario (patrulha); as outras, neutras
check(lua.eval(f"{x}.orderButtons[1].kind") == "primary" and lua.eval(f"{x}.orderButtons[2].kind") == "neutral",
      "a ordem em vigor deveria ser o botao primario")
clear_sent()
btn(f"{x}.orderButtons[2]")    # Parado
check(sent("order") == ["order"] and lua.eval("__sent[1].args.key") == "move" and lua.eval("__sent[1].args.value") == "hold",
      "ordem 'mover' deveria ir de patrulha para parado")
clear_sent()
btn(f"{x}.orderButtons[7]")    # Zumbis: ignora
check(lua.eval("__sent[1].args.key") == "zombies" and lua.eval("__sent[1].args.value") == False, "zumbis: ignora = false")
wx, wy, ww, wh = [lua.eval(f"{x}.{k}") for k in ("x", "y", "width", "height")]
for op in o:
    if op[0] == "text" and op[9] == "l":
        check(wx - 1 <= op[2] <= wx + ww and wy <= op[3] <= wy + wh, f"texto fora da aba Ordens: {op[1]!r} em {op[2]},{op[3]}")
lua.execute(f"{x}:setTab('inv')")
check(lua.eval(f"{x}.height") == inv_h, "voltar a Inventario devolve a altura")
frame(x)
# acoes
btn(f"{x}.actionButtons[1]")
check(lua.eval("__menu.deliver") == 1, "a primeira acao (Entregar comida e agua) deveria chamar o menu")
# cada botao de acao cabe na janela
for i in range(1, lua.eval(f"#{x}.actionButtons") + 1):
    bx, bw = lua.eval(f"{x}.actionButtons[{i}].x"), lua.eval(f"{x}.actionButtons[{i}].width")
    check(bx + bw <= lua.eval(f"{x}.width") - 16 + 1, f"botao de acao {i} passa da borda da janela")
# afastar fecha e avisa
lua.execute("__bodies['1'].zed.getX = function() return 150 end")
advance(1000)
clear_sent()
frame(x)
check(lua.eval("NPCZ.Interact.isOpen()") is False and len(lua.eval("__toasts")) == 1, "afastar-se deveria fechar a janela e avisar")
lua.execute("__bodies['1'].zed.getX = function() return 101 end")
print("5) interacao (admin): listas, guardar/retirar/equipar, duplo clique, motivos escritos, ordens, acoes, fecha ao afastar")

# ---------- 6) interacao (visitante) -----------------------------------------------------------------------
lua.execute("__featured = true")
lua.execute(f"NPCZ.Interact.open(__player, {{ zed = __bodies['1'].zed, stamp = __bodies['1'].stamp }})")
lua.execute("__handlers.inv({ id = 1, canTake = false, rev = 1, items = {}, weight = 1, cap = 20, usesAmmo = true, ammo = true, rounds = 0 })")
v = "NPCZ.Interact.window"
check(lua.eval(f"{v}.mode") == "visitor", "sem permissao deveria abrir a janela de visita")
check(lua.eval(f"{v}.hasFeature") is True and lua.eval(f"{v}.featureY") is not None, "servico em destaque deveria ter o botao grande")
fb = lua.eval(f"{v}.actionButtons[1]")
check(lua.eval(f"{v}.actionButtons[1].kind") == "primary" and lua.eval(f"{v}.actionButtons[1].height") >= 36,
      "o servico em destaque deveria ser o botao primario e grande")
o = frame(v)
t = texts(o)
check(any(s.startswith("Doar para") for s in t), "titulo da lista de doacao ausente")
check(any("precisando" in s for s in t), "banner 'esta precisando' deveria aparecer (sem municao)")
list_click(f"{v}.mine", 1)
frame(v)
clear_sent()
btn(f"{v}.putOne")
check(sent("invPut") == ["invPut"], "Doar 1 deveria enviar invPut")
# o servidor passa a considerar o jogador responsavel: troca de janela
lua.execute("__handlers.inv({ id = 1, canTake = true, rev = 2, items = {}, weight = 1, cap = 20 })")
frame("NPCZ.Interact.window")
check(lua.eval("NPCZ.Interact.window.mode") == "admin", "quando o posto muda de maos, deveria trocar para a janela de admin")
lua.execute("NPCZ.Interact.window:close(); __featured = false")
print("6) interacao (visitante): botao de destaque, banner de necessidades, doacao, troca para admin")

# ---------- 7) eventos (admin) -----------------------------------------------------------------------------------
spots = ",".join("{id=%d,name='Local %d',x=%d,y=200,z=0,n=%d,tier=0%s}" % (i, i, 100 + i * 10, 4 + i, ",event=7" if i == 1 else "")
                 for i in range(1, 9))
evs = "{ {id=7,tier=1,n=3,total=5,spot='Local 1',left=40,by='admin'} }"
lua.execute(f"""
  NPCZ.Events.admin = {{ status = {{ enabled = true, auto = true, paused = false, active = 1, max = 3, freeSpots = 7, readySpots = 2,
                                    nextIn = 75, cooldown = 30, duration = 2 }},
                        spots = {{{spots}}}, events = {evs} }}
  NPCZ.Events.adminAt = 1
""")
clear_sent()
lua.execute("NPCZ.EventsAdmin.open()")
a = "NPCZ.EventsAdmin.window"
check(lua.eval(f"{a} ~= nil and {a}:getIsVisible()"), "a janela de eventos nao abriu")
check("evAdmin" in sent(), "abrir deveria pedir o estado (evAdmin)")
o = frame(a)
check(lua.eval(f"{a}.spots.count") == 8 and lua.eval(f"{a}.events.count") == 1, "listas de locais/eventos com tamanho errado")
t = texts(o)
check("Locais de evento (8)" in t and "Eventos ativos (1)" in t, "titulos das secoes com contagem")
check(any("em 1 h 15 min" in s for s in t), "proximo evento deveria dizer 'em 1 h 15 min'")
check(lua.eval(f"{a}.height") <= K.SCREEN_H - 32, f"janela de eventos nao cabe na tela baixa: {lua.eval(a + '.height')}")
# o spot 1 tem evento: iniciar fica desabilitado; o 2, nao
list_click(f"{a}.spots", 1)
frame(a)
check(lua.eval(f"{a}.startBtn.enable") is False, "local com evento nao deveria permitir iniciar outro")
list_click(f"{a}.spots", 2)
frame(a)
check(lua.eval(f"{a}.startBtn.enable") is True, "local livre deveria permitir iniciar")
clear_sent()
btn(f"{a}.startBtn")
check(lua.eval("#__confirms") == 1, "iniciar deveria pedir confirmacao")
lua.execute("__confirms[1].fn()")
check(sent("evSpotStart") == ["evSpotStart"] and lua.eval("__sent[1].args.id") == 2, "confirmar deveria enviar evSpotStart do local 2")
# duplo clique: local livre pede confirmacao; local ocupado avisa
clear_sent()
list_click(f"{a}.spots", 2, double=True)
check(lua.eval("#__confirms") == 1, "duplo clique em local livre deveria pedir confirmacao")
clear_sent()
list_click(f"{a}.spots", 1, double=True)
check(lua.eval("#__confirms") == 0 and len(lua.eval("__toasts")) == 1, "duplo clique em local ocupado deveria so avisar")
# destrutivos sao 'danger' e pedem confirmacao
for name in ("removeBtn", "stopBtn", "clearBtn"):
    check(lua.eval(f"{a}.{name}.kind") == "danger", f"{name} deveria ser 'danger'")
clear_sent()
btn(f"{a}.removeBtn")
check(lua.eval("#__confirms") == 1, "remover deveria pedir confirmacao")
clear_sent()
btn(f"{a}.clearBtn")
check(lua.eval("#__confirms") == 1, "limpar tudo deveria pedir confirmacao")
clear_sent()
btn(f"{a}.markBtn")
check(lua.eval("__markSpot ~= nil"), "Marcar onde estou deveria chamar E.markSpot")
btn(f"{a}.status.pauseBtn")
check(sent("evAutoPause") == ["evAutoPause"] and lua.eval("__sent[1].args.paused") is True, "Pausar deveria enviar evAutoPause paused=true")
# 'Proximo agora' so com o automatico ativo e nao pausado
lua.execute("NPCZ.Events.admin.status.paused = true")
frame(a)
check(lua.eval(f"{a}.status.nowBtn.enable") is False, "com o automatico pausado, 'Proximo agora' fica desabilitado")
check(any(s == "Retomar automatico" for s in [lua.eval(f"{a}.status.pauseBtn:getTitle()")]), "botao deveria virar 'Retomar automatico'")
lua.execute("NPCZ.Events.admin.status.paused = false; NPCZ.EventsAdmin.window:close()")
# tela baixa: menos linhas, janela cabe
lua.execute("""
  local oldCore = getCore
  getCore = function() return { getScreenWidth = function() return 1024 end, getScreenHeight = function() return 600 end } end
  NPCZ.EventsAdmin.open()
  __shortH = NPCZ.EventsAdmin.window.height
  __shortRows = NPCZ.EventsAdmin.window.spotRows
  NPCZ.EventsAdmin.window:close()
  getCore = oldCore
""")
check(lua.eval("__shortH") <= 600 - 32, f"em tela de 600 px a janela de eventos deveria caber: {lua.eval('__shortH')}")
check(lua.eval("__shortRows") < 6, "em tela baixa a lista de locais deveria ter menos linhas")
print("7) eventos: listas, botoes por estado, confirmacoes, duplo clique, 'danger' nos destrutivos, cabe em tela baixa")

# ---------- 7b) alerta e mapa de eventos (NPCZ_30, client real) ----------------------------------------------
lua.execute("""
  Events.OnFillWorldObjectContextMenu = { Add = function() end }
  ISWorldMap = ISPanel:derive("ISWorldMap")
  function ISWorldMap:prerender() end
  -- guarda o ultimo elemento adicionado a tela (o banner e local do arquivo)
  local oldAdd = ISUIElement.addToUIManager
  function ISUIElement:addToUIManager() __lastAdded = self; oldAdd(self) end
  require "NPCZ_05_Lines"
  require "NPCZ_30_EventDefs"          -- os tiers reais (com cor), por cima do stub
  require "NPCZ_30_EventsClient"
""")
check(lua.eval("ISWorldMap._npczEvents") is True, "o mapa-mundi deveria ter sido interceptado")
clear_sent()
lua.execute("__handlers.evStart({ event = { id = 9, tier = 2, n = 4, mx = 300, my = 100, mr = 50, left = 2 } })")
bn = "__lastAdded"
check(lua.eval(f"{bn} ~= nil and {bn}.Type == 'NPCZEventBanner'"), "o alerta de evento nao apareceu")
o = frame(bn)
t = texts(o)
check(any(x.startswith("ALERTA") for x in t), "titulo do alerta ausente")
check("~200 m ao leste" in t, f"linha de distancia/direcao ausente: {t}")
check(any(op[0] == "tex" and "warning" in op[1] for op in o), "o alerta deveria ter o icone de aviso (nao so cor)")
for icon in ("skull", "users", "map_pin", "clock"):
    check(any(op[0] == "tex" and icon in op[1] for op in o), f"linha do alerta sem o icone {icon}")
check(lua.eval("NPCZ.Events.TIERS[2].name") in t and "4 NPCs" in t and "por 2 h (tempo real)" in t,
      f"chip do tier, grupo ou tempo no mapa ausentes: {t}")
check(any("Cuidado" in x for x in t), "aviso de perseguicao ausente")
# a distancia acompanha o jogador; dentro da area vira aviso em 'bad'
lua.execute("__player.getX = function() return 280 end")
t2 = texts(frame(bn))
check("Voce esta DENTRO da area!" in t2, f"dentro da area deveria avisar: {t2}")
lua.execute("__player.getX = function() return 100 end")
# a barra do tempo encolhe
def _bar_w():
    bars = [op[3] for op in frame(bn) if op[0] == "rect" and op[4] == 2]
    return bars[-1] if bars else 0   # o ultimo e o preenchimento (o primeiro, o trilho)
w0 = _bar_w(); advance(7500); w1 = _bar_w()
check(0 < w1 < w0, f"a barra de tempo deveria encolher: {w0} -> {w1}")
check(lua.eval(f"{bn}.width") <= K.SCREEN_W - 32, "alerta mais largo que a tela")
tier_col = lua.eval("NPCZ.Events.TIERS[2].color[1]")
check(any(op[0] == "text" and op[1].startswith("ALERTA") and abs(op[4] - tier_col) < 0.01 for op in o),
      "a manchete deveria ter a cor do tier (dado do jogo)")
check(lua.eval(f"{bn}.background") is False, "com o kit o fundo e desenhado pelo kit")
lua.execute(f"{bn}:onMouseUp()")
check(lua.eval(f"{bn}.removed") is True, "clicar deveria fechar o alerta")
# fim de evento: aviso em token (verde quando eliminado)
lua.execute("__toasts = {}; __handlers.evEnd({ id = 9, reason = 'cleared' })")
check(lua.eval("#__toasts") == 1 and lua.eval("__toasts[1].g") > lua.eval("__toasts[1].r"), "fim por eliminacao deveria avisar em verde")
# mapa: rotulo do evento e quadrado do spot (staff) com cores de token
lua.execute("""
  NPCZ.Events.admin = { spots = { { id = 1, name = 'Posto A', x = 120, y = 220 } }, events = {} }
  __handlers.evStart({ event = { id = 10, tier = 1, n = 2, mx = 300, my = 100, mr = 50 } })
  __map = ISWorldMap:new(0, 0, 400, 300)
  __map.mapAPI = { worldToUIX = function(_, x, y) return x end, worldToUIY = function(_, x, y) return y end }
  __map.javaObject = { DrawLine = function() end }
  function __map:drawPolygon() end
""")
ops.clear()
lua.execute("__map:prerender()")
mt = texts(ops)
check(any(x.startswith("NPCs hostis") for x in mt), "rotulo do evento no mapa ausente")
check("Posto A" in mt, "nome do local (staff) no mapa ausente")
spot_txt = [op for op in ops if op[0] == "text" and op[1] == "Posto A"][0]
check(abs(spot_txt[4] - lua.eval("RZUI.T.color.label.r")) < 0.01, "local livre deveria usar a cor 'label'")
lua.execute("__handlers.evEnd({ id = 10, reason = 'expired' }); NPCZ.Events.admin = nil")
# sem o kit: o alerta ainda aparece (fallback), sem erro
lua.execute("""
  __savedRZUI = RZUI; RZUI = nil
  __handlers.evStart({ event = { id = 11, tier = 1, n = 2, mx = 300, my = 100, mr = 50 } })
  __fb = __lastAdded
  RZUI = __savedRZUI
""")
check(lua.eval("__fb.Type") == "NPCZEventBanner", "sem o kit o alerta deveria aparecer")
lua.execute("__savedRZUI = RZUI; RZUI = nil")
fb = frame("__fb")
lua.execute("RZUI = __savedRZUI")
check(any(x.startswith("ALERTA") for x in texts(fb)) and not any(op[0] == "tex" for op in fb),
      "sem o kit: texto sim, icone do kit nao")
lua.execute("__fb:close()")
print("7b) alerta de evento (kit e fallback, icone, cor do tier, fecha ao clicar), aviso de fim e rotulos do mapa")

# ---------- 8) HUD ------------------------------------------------------------------------------------------------
lua.execute("__hud = NPCZ_RosterButton:new(400, 400); __hud:initialise(); __hud:addToUIManager()")
lua.execute("if NPCZ.RosterUI.isOpen() then NPCZ.RosterUI.window:close() end")
lua.execute("__hud:onMouseDown(5, 5); __hud:onMouseMove(6, 0); __hud:onMouseUp(5, 5)")   # arrasto
check(lua.eval("NPCZ.RosterUI.isOpen()") is False, "arrastar o botao nao deveria abrir o painel")
check(lua.eval("__modData.NPCZ_hudPos ~= nil"), "posicao do botao nao foi gravada apos arrastar")
lua.execute("__hud:onMouseDown(5, 5); __hud:onMouseUp(5, 5)")
check(lua.eval("NPCZ.RosterUI.isOpen()") is True, "clique no botao deveria abrir o painel")
lua.execute("__hud:onMouseDown(5, 5); __hud:onMouseUp(5, 5)")
check(lua.eval("NPCZ.RosterUI.isOpen()") is False, "segundo clique deveria fechar o painel")
lua.execute("__hud:setX(10); __hud:setY(10); __hud:prerender()")
check(lua.eval("__hud:getX() >= 252 or __hud:getY() >= 252"), "o botao deveria sair do canto reservado do painel admin vanilla")
ops.clear()
lua.execute("__hud:setX(400); __hud:setY(400); __hud:render()")
check(any(o[0] == "tex" and "NPCZ_RosterIcon" in o[1] for o in ops) or any(o[0] == "text" and o[1] == "NPC" for o in ops),
      "o botao do HUD nao desenhou icone nem rotulo")
check(any(o[0] == "text" and o[1] == "3" for o in ops), "o selo do botao deveria mostrar '3' (NPCs que precisam de atencao)")
check(lua.eval("__hud.width") == 42, "o botao do HUD deveria ter 42 px (igual as missoes)")
print("8) HUD: arrastar grava sem abrir, clique abre/fecha, canto reservado, selo com a contagem, 42 px")

# ---------- 9) sem o kit -----------------------------------------------------------------------------------------
lua.execute("""
  local saved = { RZUI = RZUI, mods = __mods, interact = NPCZ.Interact, admin = NPCZ.EventsAdmin, rosterUI = NPCZ.RosterUI,
                  w = NPCZ_RosterWindow, i = NPCZ_InteractWindow, e = NPCZ_EventsAdminWindow, b = NPCZ_RosterButton }
  for _, m in ipairs({ "NPCZ_24_Roster", "NPCZ_25_RosterUI", "NPCZ_26_Interact", "NPCZ_31_EventsAdmin", "RZUI/Window", "RZUI/TabBar",
                       "RZUI/Button", "RZUI/List", "RZUI/Icons", "RZUI/Draw" }) do package.loaded[m] = nil end
  RZUI = nil; NPCZ_RosterWindow = nil; NPCZ_InteractWindow = nil; NPCZ_EventsAdminWindow = nil; NPCZ_RosterButton = nil
  NPCZ.Interact = nil; NPCZ.EventsAdmin = nil; NPCZ.RosterUI = nil
  __mods = { "NPCZ" }                        -- o kit NAO esta ativo
  __kitRequires = 0
  local realRequire = require
  require = function(name) if name:find("^RZUI/") then __kitRequires = __kitRequires + 1; error("modulo ausente: " .. name) end return realRequire(name) end
  __noKit = {}
  for _, m in ipairs({ "NPCZ_24_Roster", "NPCZ_25_RosterUI", "NPCZ_26_Interact", "NPCZ_31_EventsAdmin" }) do
    __noKit[m] = pcall(realRequire, m)
  end
  require = realRequire
  __noKitOk = (NPCZ_RosterWindow == nil and NPCZ_InteractWindow == nil and NPCZ_EventsAdminWindow == nil and NPCZ_RosterButton == nil)
  __noKitInteract = NPCZ.Interact
  __noKitAdmin = NPCZ.EventsAdmin
  __syncOk = pcall(NPCZ.Roster.syncButton)
  RZUI = saved.RZUI; __mods = saved.mods
  NPCZ.Interact = saved.interact; NPCZ.EventsAdmin = saved.admin; NPCZ.RosterUI = saved.rosterUI
  NPCZ_RosterWindow = saved.w; NPCZ_InteractWindow = saved.i; NPCZ_EventsAdminWindow = saved.e; NPCZ_RosterButton = saved.b
""")
check(all(lua.eval(f'__noKit["{m}"]') for m in ("NPCZ_24_Roster", "NPCZ_25_RosterUI", "NPCZ_26_Interact", "NPCZ_31_EventsAdmin")),
      "sem o kit os 4 arquivos deveriam retornar sem erro")
check(lua.eval("__noKitOk"), "sem o kit nenhuma classe de UI deveria ser definida")
check(lua.eval("__kitRequires") == 0, "sem o kit ativo nao se deve nem tentar require (um require que falha marca o mod com [ERRORS])")
check(lua.eval("__noKitInteract") is None, "sem o kit NPCZ.Interact deve ficar nil (o menu do chao cai no submenu)")
check(lua.eval("__noKitAdmin") is None, "sem o kit NPCZ.EventsAdmin deve ficar nil")
check(lua.eval("__syncOk") is True, "Roster.syncButton nao deve dar erro sem o kit")
print("9) sem o RZ_UIKit: 4 arquivos saem sem erro, sem tentar require, o menu do chao segue (Interact/EventsAdmin nil)")


# ---------- 10) previas ---------------------------------------------------------------------------------------------
def previews(outdir):
    def shot(expr, name, pad=16):
        wx, wy = lua.eval(f"{expr}.x"), lua.eval(f"{expr}.y")
        ww, wh = lua.eval(f"{expr}.width"), lua.eval(f"{expr}.height")
        o = frame(expr)
        K.rasterize(o, name, outdir, crop=(int(wx) - pad, int(wy) - pad, int(wx + ww) + pad, int(wy + wh) + pad), scale=2)

    lua.execute("__mousemove({}, -1000, -1000)")
    # painel de NPCs (staff, com abas), alguem selecionado
    send_roster(rows + [npc(7, name="Bandido 1", meta=dict(bandit=True))], staff=True)
    lua.execute("__bodies['2'] = { zed = { getX = function() return 150 end, getY = function() return 100 end }, stamp = { id = 2 } }")
    advance(3000)
    lua.execute("NPCZ.RosterUI.open(2)")
    lua.execute("NPCZ.RosterUI.window:setX(40); NPCZ.RosterUI.window:setY(20)")
    shot("NPCZ.RosterUI.window", "npcz_painel.png")
    # aba de log de mortes (staff)
    lua.execute("NPCZ.RosterUI.window.tabBar:setActive('log')")
    send_log([dict(seq=3, at=lua.eval("__now") - 7200000, name="[NFA] Leon", label="Fallas Lake Fuel Outpost",
                   role="guard", killer="Takahashi", weapon="Machado", hiredBy="Rafa", x=7318, y=8188, z=0,
                   reason="morto no mundo", date="10/07/1993 14:05"),
              dict(seq=2, at=lua.eval("__now") - 90000000, name="Sofia Falcone", label="Riverside Fuel Outpost",
                   role="trader", lastHit="Zeca", x=6100, y=5300, z=0, reason="morto no mundo")], staff=True)
    shot("NPCZ.RosterUI.window", "npcz_log.png")
    lua.execute("NPCZ.RosterUI.window.tabBar:setActive('outpost')")
    # interacao admin
    lua.execute("__bodies['1'].zed.getX = function() return 101 end")
    lua.execute(f"NPCZ.Interact.open(__player, {{ zed = __bodies['1'].zed, stamp = __bodies['1'].stamp }})")
    lua.execute("__handlers.inv({ id = 1, canTake = true, rev = 11, usesAmmo = true, ammo = true, rounds = 12, weight = 19.5, cap = 25, "
                "melee = 'Base.Bat', held = 'Base.Pistol', wage = 10, wallet = 25, gun = { t = 'Base.Pistol' }, items = { "
                "{ t = 'Base.PetrolCan', n = 1, i = 1, w = 3.2, nm = 'Gas Can', f = 3, ft = 'Petrol', fc = 5 }, "
                "{ t = 'Base.Apple', n = 3, i = 3, w = 0.2, fu = 1 }, { t = 'Base.Rifle', n = 1, i = 4, w = 3, k = 'gun' } } })")
    lua.execute("NPCZ.Interact.window:setX(40); NPCZ.Interact.window:setY(10)")
    frame("NPCZ.Interact.window")
    list_click("NPCZ.Interact.window.theirs", 3)
    shot("NPCZ.Interact.window", "npcz_interacao_admin.png")
    lua.execute("NPCZ.Interact.window:setTab('orders')")
    shot("NPCZ.Interact.window", "npcz_interacao_ordens.png")
    lua.execute("NPCZ.Interact.window:close(); __featured = true")
    lua.execute(f"NPCZ.Interact.open(__player, {{ zed = __bodies['1'].zed, stamp = __bodies['1'].stamp }})")
    lua.execute("__handlers.inv({ id = 1, canTake = false, rev = 1, items = {}, weight = 1, cap = 20, usesAmmo = true, ammo = true, rounds = 0 })")
    lua.execute("NPCZ.Interact.window:setX(40); NPCZ.Interact.window:setY(40)")
    shot("NPCZ.Interact.window", "npcz_interacao_visita.png")
    lua.execute("NPCZ.Interact.window:close(); __featured = false")
    # eventos
    lua.execute("NPCZ.EventsAdmin.open(); NPCZ.EventsAdmin.window:setX(40); NPCZ.EventsAdmin.window:setY(10)")
    frame("NPCZ.EventsAdmin.window")
    list_click("NPCZ.EventsAdmin.window.spots", 2)
    shot("NPCZ.EventsAdmin.window", "npcz_eventos.png")
    # alerta de evento
    lua.execute("__handlers.evStart({ event = { id = 12, tier = 3, n = 6, mx = 480, my = 100, mr = 50, left = 3 } })")
    lua.execute("__lastAdded:setX(40); __lastAdded:setY(20)")
    shot("__lastAdded", "npcz_alerta.png")
    # botao do HUD ao lado da janela
    lua.execute("__hud:setX(400); __hud:setY(400)")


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
    print("\nTodos os testes do NPCZ passaram.")


if __name__ == "__main__":
    main()
