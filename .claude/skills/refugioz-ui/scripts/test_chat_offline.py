#!/usr/bin/env python3
"""Teste offline do RefugioZChat sobre o ISChat REAL do jogo instalado.

  1. silenciar: mensagem de jogador silenciado nao entra em aba nenhuma nem vira balao;
  2. aba Geral: cor da barra e tag seguem o canal de ORIGEM da mensagem;
  3. opcoes da aba Mods (abas, baloes, digitando dos outros, o proprio) agindo na hora;
  4. abas cabem em janela estreita; traducoes completas em PTBR, PT e EN;
  5. sem o RZ_UIKit o chat continua funcionando; previas PNG com e sem o kit.

Requisitos: pip install lupa pillow. Uso: python test_chat_offline.py [--no-kit] [--out DIR] [--game DIR]
(sem --no-kit, roda os dois modos)
"""
import argparse
import json
import pathlib
import subprocess
import sys
import tempfile

ap = argparse.ArgumentParser()
ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
ap.add_argument("--game", type=pathlib.Path,
                default=pathlib.Path("C:/Program Files (x86)/Steam/steamapps/common/ProjectZomboid"))
ap.add_argument("--no-kit", action="store_true")
ARGS = ap.parse_args()
KIT = not ARGS.no_kit
CHAT = ARGS.game / "media" / "lua" / "client" / "Chat" / "ISChat.lua"
if not CHAT.exists():
    print(f"jogo nao encontrado em {ARGS.game}; teste pulado (use --game).")
    sys.exit(0)

import test_kit_offline as K  # noqa: E402

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
ROOT = K.REPO / "Contents" / "mods" / "RefugioZChat" / "42" / "media" / "lua"
ARGS.out.mkdir(parents=True, exist_ok=True)

TR = {l: json.loads((ROOT / "shared/Translate" / l / "UI.json").read_text(encoding="utf-8")) for l in ("PTBR", "PT", "EN")}
check(set(TR["PTBR"]) == set(TR["PT"]) == set(TR["EN"]), "mesmas chaves nos 3 idiomas")
lua.globals().__tr = lua.table_from(TR["PTBR"])
lua.globals().__kit = KIT
CHATMOD = ROOT.parent.parent
lua.globals().__chat_tex = lambda p: (CHATMOD / p).exists()
lua.globals().__chat_root = CHATMOD.as_posix() + "/"

lua.execute(f'''
next = nil
__missing = {{}}
function getText(k, a) if not __tr[k] and k:find("RZChat") then table.insert(__missing, k) end return ((__tr[k] or k):gsub("%%1", tostring(a or ""))) end
if not __kit then RZUI = nil end
function getActivatedMods() local m = __kit and {{ "RefugioZChat", "RZ_UIKit" }} or {{ "RefugioZChat" }}
  return {{ size = function() return #m end, get = function(_, i) return m[i + 1] end }} end
package.path = "{(ROOT / "shared").as_posix()}/?.lua;{(ROOT / "client").as_posix()}/?.lua;" .. package.path
for _, n in ipairs({{ "ISUI/ISScrollingListBox", "ISUI/ISRichTextPanel", "ISUI/ISResizeWidget", "ISUI/ISMouseDrag",
  "ISUI/ISTabPanel", "ISUI/ISTextEntryBox", "ISUI/ISLayoutManager", "defines", "Chat/ISChat", "ISUI/ISButton", "ISUI/ISContextMenu" }}) do package.loaded[n] = true end
local ev = {{}}
__ev = ev
setmetatable(Events, {{ __index = function(t, n) local e = {{ Add = function(f) ev[n] = ev[n] or {{}}; table.insert(ev[n], f) end }}; rawset(t, n, e); return e end }})
for _, n in ipairs({{ "OnTick", "OnKeyPressed", "OnServerCommand", "OnDisconnect" }}) do Events[n] = nil end
function isClient() return true end
function getServerOptions() return {{ getInteger = function() return 200 end }} end
Keyboard = {{}}
KeybindId = {{ TOGGLE_CHAT = "Toggle chat", SWITCH_CHAT_STREAM = "Switch chat stream" }}
__opt = {{}}
local core = getCore()
local C = setmetatable({{}}, {{ __index = function(_, k)
  if type(core[k]) == "function" then return function(_, ...) return core[k](core, ...) end end end }})
function C:isOptionShowChatTimestamp() return false end
function C:isOptionShowChatTitle() return true end
function C:getOptionMinChatOpaque() return 1 end
function C:getOptionMaxChatOpaque() return 1 end
function C:getOptionChatFadeTime() return 0 end
function C:getOptionChatFontSize() return "small" end
function C:getOptionChatOpaqueOnFocus() return true end
function C:getOptionFontSizeReal() return 1 end
function C:getZoom() return 1 end
function C:isKey(b, k) return b == k end
function getCore() return C end
IsoUtils = {{ XToScreenExact = function(x) return x * 32 end, YToScreenExact = function(_, y) return y * 32 end }}
UITransition = {{ new = function() return {{ init = function() end, update = function() end, reset = function() end,
  setIgnoreUpdateTime = function() end, fraction = function() return 1 end }} end }}
local tm0 = getTextManager()
function getTextManager() return {{ getFontHeight = function(_, f) return tm0:getFontHeight(f) end,
  MeasureStringX = function(_, f, s) return tm0:MeasureStringX(f, s) end,
  getFontFromEnum = function(_, f) return {{ getLineHeight = function() return tm0:getFontHeight(f) end }} end }} end
UIFont.Large = UIFont.Large or UIFont.Medium

local newButton = ISButton.new
function ISButton:new(...) local o = newButton(self, ...); o.backgroundColorMouseOver = {{ a = 1 }}; o.textureColor = {{ a = 1 }}; return o end
function ISUIElement:setUIName(n) self.uiname = n end
function ISUIElement:getUIName() return self.uiname end
function ISUIElement:removeChild() end
function ISUIElement:isVisible() return self.visible end
for _, n in ipairs({{ "setAnchorTop", "setAnchorBottom", "setAnchorLeft", "setAnchorRight" }}) do ISUIElement[n] = function() end end
function ISCollapsableWindow:resizeWidgetHeight() return 8 end
function ISCollapsableWindow:setResizable() end
ISCollapsableWindow.widgetTextureColor = {{ a = 1 }}
ISCollapsableWindow.titleBarFont = UIFont.Small
ISResizeWidget = ISPanel:derive("ISResizeWidget")
ISTabPanel = ISPanel:derive("ISTabPanel")
function ISTabPanel:new(...) local o = ISPanel.new(self, ...); o.blinkTabs = {{}}; o.tabHeight = 20; return o end
function ISTabPanel:setEqualTabWidth() end
function ISTabPanel:getWidthOfAllTabs() return 100 end
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(t, x, y, w, h) local o = ISPanel.new(self, x, y, w, h); o.t = t; return o end
function ISTextEntryBox:getText() return self.t end
function ISTextEntryBox:setText(t) self.t = t end
function ISTextEntryBox:getHasFrame() return true end
for _, n in ipairs({{ "setHasFrame", "setMaxLines", "setMaxTextLength", "setFrameAlpha", "focus", "unfocus", "setEditable", "ignoreFirstInput" }}) do ISTextEntryBox[n] = function() end end
function ISTextEntryBox:getFrameAlpha() return 1 end
function ISTextEntryBox:prerender()
  local b, e = self.backgroundColor, self.borderColor
  self:drawRect(0, 0, self.width, self.height, b.a, b.r, b.g, b.b); self:drawRectBorder(0, 0, self.width, self.height, e.a, e.r, e.g, e.b)
  self:drawText(self.t, 5, 5, 1, 1, 1, 1, UIFont.Medium)
end
ISRichTextPanel = ISPanel:derive("ISRichTextPanel")
function ISRichTextPanel:paginate() self.lines = {{ self.text }}; self.lineX = {{ 0 }}; self.lineY = {{ 0 }} end
function ISRichTextPanel:render() if self.text and self.player then
  self:drawText(self.text, self.marginLeft, self.marginTop, 1, 1, 1, self.contentTransparency, self.defaultFont) end end
function ISRichTextPanel:setContentTransparency() end
function ISRichTextPanel:getScrollHeight() return 0 end
ISScrollingListBox = ISPanel:derive("ISScrollingListBox")
function ISScrollingListBox:new(...) local o = ISPanel.new(self, ...); o.items = {{}}; o.ys = 0; return o end
function ISScrollingListBox:addItem(t, i) table.insert(self.items, {{ text = t, item = i }}) end
function ISScrollingListBox:removeItemByIndex(i) table.remove(self.items, i) end
function ISScrollingListBox:getYScroll() return self.ys end
function ISScrollingListBox:setYScroll(v) self.ys = v end
function ISScrollingListBox:getScrollHeight() return self.sh or 0 end
function ISScrollingListBox:isVScrollBarVisible() return false end
function ISScrollingListBox:rowAt(x, y) local y0 = 0
  for i, v in ipairs(self.items) do if y >= y0 and y < y0 + v.height then return i end y0 = y0 + v.height end return -1 end
function ISScrollingListBox:topOfItem(n) local y = 0 for k, v in ipairs(self.items) do if k == n then return y end y = y + v.height end return -1 end
__menu = nil
function __newMenu() local m = {{ opts = {{}}, raised = 0, visible = true }}; m.options = m.opts
  function m:bringToTop() self.raised = self.raised + 1 end
  function m:getIsVisible() return self.visible end
  function m:addOption(name, t, fn) local o = {{ name = name, fn = fn }}; table.insert(self.opts, o); return o end
  function m:getNew() return __newMenu() end
  function m:addSubMenu(o, sub) o.sub = sub end
  function m:setOptionChecked(o, v) o.checked = v end
  return m end
ISContextMenu = {{ get = function() __menu = __newMenu(); return __menu end }}
function getPlayerContextMenu() return __menu end
logTo01 = logTo01 or function(v) return v end
ISToolTip = {{ new = function() return {{ initialise = function() end, setVisible = function() end }} end }}
__textbox = nil
ISTextBox = {{ new = function(_, x, y, w, h, text, def, target, onclick) __textbox = {{ text = text, def = def, onclick = onclick }}
  return {{ initialise = function() end, addToUIManager = function() end }} end }}
__saves = 0
function PZAPI.ModOptions:save() __saves = __saves + 1 end
function getMouseX() return 0 end
function getMouseY() return 0 end
__beeps = 0
function getSoundManager() return {{ playUISound = function() __beeps = __beeps + 1 end }} end
function ISScrollingListBox:prerender() local y = 0; for _, it in ipairs(self.items) do y = self:doDrawItem(y, it, false) end self.sh = y end

function __mkPlayer(name, x) return {{ getUsername = function() return name end, getX = function() return x end, getY = function() return 14 end,
  getZ = function() return 0 end, isAlive = function() return true end, isInvisible = function() return false end, isDead = function() return false end }} end
__me, __bob = __mkPlayer("rafa", 10), __mkPlayer("bob", 14)
function getPlayer() return __me end
function getSpecificPlayer() return __me end
function getPlayerFromUsername(n) return n == "bob" and __bob or nil end
function getOnlinePlayers() local l = {{ __me, __bob }}; return {{ size = function() return 2 end, get = function(_, i) return l[i + 1] end }} end
function isAdmin() return true end
__sent = 0
function sendClientCommand(_, _, cmd) if cmd == "typing" then __sent = __sent + 1 end end
function __msg(kind, author, text) local m = {{ text = text, over = true }}
  function m:getAuthor() return author end
  function m:getText() return self.text end
  function m:setText(t) self.text = t end
  function m:isShowAuthor() return author ~= nil end
  function m:getTextWithPrefix() return self.text end
  function m:setOverHeadSpeech(v) self.over = v end
  function m:getTextColor() return {{ getR = function() return 0.35 end, getG = function() return 0.15 end, getB = function() return 0.55 end }} end
  function m:getChat() return {{ getType = function() return kind end }} end
  return m end

do
  local O = getmetatable(PZAPI.ModOptions:create("__probe", "x"))
  PZAPI.ModOptions.Dict["__probe"] = nil; table.remove(PZAPI.ModOptions.Data)
  function O:addComboBox(id, name, tip)
    local opt = {{ type = "combobox", id = id, name = name, values = {{}}, selected = 1 }}
    function opt:addItem(n, sel) table.insert(self.values, getText(n)); if sel then self.selected = #self.values end end
    function opt:getValue() return self.selected end
    function opt:setValue(v) self.selected = v end
    table.insert(self.data, opt); self.dict[id] = opt
    return opt
  end
  function O:addTextEntry(id, name, value, tip)
    local opt = {{ type = "textentry", id = id, name = name, value = value }}
    function opt:getValue() return self.value end
    function opt:setValue(v) self.value = v end
    table.insert(self.data, opt); self.dict[id] = opt
    return opt
  end
end
__files = {{}}
function getFileWriter(name) local buf = {{}}
  return {{ write = function(_, t) table.insert(buf, t) end, close = function() __files[name] = table.concat(buf) end }} end
function getFileReader(name) local data = __files[name]; if not data then return nil end
  local lines = {{}}; for l in data:gmatch("[^\\n]+") do table.insert(lines, l) end
  local i = 0
  return {{ readLine = function() i = i + 1; return lines[i] end, close = function() end }} end
__out = {{}}
function sendServerCommand(a, b, c, d)
  if type(a) == "string" then table.insert(__out, {{ to = "all", cmd = b, args = c }})
  else table.insert(__out, {{ to = a, cmd = c, args = d }}) end
end
do local orig = getTexture
  function getTexture(p) if p:find("^media/ui/RefugioZChat/") then
    if __chat_tex(p) then return {{ path = __chat_root .. p }} end return nil end return orig(p) end end
-- como no jogo: MeasureStringX ignora os espacos no fim do texto
do local orig = getTextManager
  function getTextManager() local tm = orig(); local m = tm.MeasureStringX
    tm.MeasureStringX = function(self, f, s) return m(self, f, (s:gsub(" +$", ""))) end; return tm end end
dofile("{CHAT.as_posix()}")
require "RefugioZChat_UI"
require "RefugioZChat_WorldChat"
package.path = "{(ROOT / "server").as_posix()}/?.lua;" .. package.path
function isServer() return true end
require "RefugioZChat_Server"
C1 = ISChat:new(40, 200, 500, 320)
C1:initialise(); C1:instantiate()
local tab = {{ tabID = 0, tabTitle = "x", chatTextLines = {{}}, chatMessages = {{}}, setContentTransparency = function() end,
  getScrollHeight = function() return 0 end, getHeight = function() return 1 end, setYScroll = function() end, paginate = function() end,
  setVisible = function() end, chatStreams = {{ ISChat.allChatStreams[1] }}, log = {{}}, logIndex = 0 }}
C1.tabs = {{ tab }}; C1.tabCnt = 1; C1.chatText = tab
function say(...) local m = __msg(...); ISChat.addLineInChat(m, 0); return m end
U, S = RefugioZChat_UI, RefugioZChat
''')

ev = lua.eval
n = lambda tab: ev(f"#U.logs['{tab}'].items")
draw = lambda: K.frame([ev("C1")])
texts = lambda: [o[1] for o in ops if o[0] == "text"]


def opt(key, val):
    v = str(val).lower() if isinstance(val, bool) else (f'"{val}"' if isinstance(val, str) else val)
    lua.execute(f'local o = PZAPI.ModOptions:getOptions("RefugioZChat"):getOption("rzchat_{key}"); '
                f'if o.type == "combobox" then o.selected = {v} else o.value = {v} end')

# padrao: nome comum numa cor so (cinza); as variadas ficam na opcao
lab0 = ev("S.THEME.label")
check(ev('S.opt("nick_colors")') is False, "cores variadas desligadas por padrao")
c0 = ev('S.nameColor("qualquer_um")')
check((c0.r, c0.g, c0.b) == (lab0.r, lab0.g, lab0.b), "nome comum na cor unica (cinza claro)")
opt("nick_colors", True)   # o resto do teste cobre as cores variadas


# 1. silenciar
lua.execute('C1:mute("bob"); m = say("say", "bob", "spam")')
check(n("geral") == 0 and n("local") == 0, "silenciado nao entra nas abas")
draw()
check("spam" not in "".join(texts()), "silenciado nao vira balao")
check(ev("m.text") == "* * *", "vanilla ainda troca o texto")
lua.execute('C1:mute("bob"); say("say", "bob", "oi")')
check(n("geral") == 1 and n("local") == 1, "sem silenciar, volta a aparecer")

# 2. origem na Geral
for kind in ("general", "faction", "safehouse", "whisper", "shout", "radio", "server", "admin"):
    lua.execute(f'say("{kind}", "bob", "msg {kind}")')
check(n("geral") == 8, "admin fica fora da Geral com as abas ligadas")
for i, (kind, label) in enumerate([("say", "Local"), ("general", "Global"), ("faction", "Facção"), ("safehouse", "Safehouse"),
                                   ("whisper", "Sussurro"), ("shout", "Local"), ("radio", "Local"), ("server", "Servidor")], 1):
    rec = ev(f"U.logs.geral.items[{i}].item")
    check(rec.channel == kind and rec.label == label, f"origem {kind}: {rec.channel}/{rec.label}")
draw()
for want in ("[Facção]", "[Sussurro]"):
    check(any(want in t for t in texts()), f"tag {want}")
for kind in ("general", "faction", "safehouse", "whisper", "shout", "radio"):
    c = ev(f"S.CHANNEL_COLOR.{kind}")
    check(any(o[0] == "rect" and o[3] == 3 and o[6:9] == (c.r, c.g, c.b) for o in ops), f"barra lateral de {kind}")
check("oi" in "".join(texts()), "balao de fala aparece")
name = "chat_kit.png" if KIT else "chat_sem_kit.png"
lua.execute('for _, i in ipairs({1}) do say("say", "bob", "alguem tem gasolina?") end; typing = nil')
lua.execute('for _, f in ipairs(__ev.OnServerCommand) do f("RefugioZChat", "typing", { u = "bob" }) end')
K.rasterize(draw(), name, ARGS.out, crop=(20, 180, 660, 530))

# 4. janela estreita
for w in (500, 300, 200):
    lua.execute(f"C1:setWidth({w})")
    draw()
    e = ev("U.strip.entries")
    check(e[len(e)].x + e[len(e)].w <= w, f"abas cabem em {w}px")
lua.execute("C1:setWidth(500)")

# digitando: pontos do bob e envio do proprio
lua.execute('ISChat.focused = true; C1.textEntry:setText("ola pessoal"); __now = __now + 5000')
draw()
check(ev("__sent") == 1, "avisa o servidor que esta digitando")

# 3. opcoes
if KIT:
    dots = lambda: sum(1 for o in ops if o[0] == "rect" and o[3] == 4 and o[4] == 4)
    # so linhas de 4x4 dos pontos: cantos de raio 4 do kit sao textura
    ping = lambda: lua.execute('for _, f in ipairs(__ev.OnServerCommand) do f("RefugioZChat", "typing", { u = "bob" }) end')
    ping(); draw(); both = dots()
    opt("typing", False); draw(); only_me = dots()
    opt("typing_self", False); draw(); none = dots()
    opt("typing", True); ping(); draw(); only_bob = dots()
    check((both, only_me, none, only_bob) == (6, 3, 0, 3), f"pontos por opcao: {(both, only_me, none, only_bob)}")
    before = ev("__sent")
    lua.execute('C1.textEntry:setText("outra coisa"); __now = __now + 9000'); draw()
    check(ev("__sent") == before, "opcao desligada: nao avisa o servidor")
    opt("typing_self", True)

    opt("bubbles", False)
    check(ev('say("say", "bob", "sem balao").over') is True, "sem balao: fala original do jogo")
    opt("bubbles", True)
    check(ev('say("say", "bob", "com balao").over') is False, "com balao: some a fala original")

    lua.execute('ISChat.focused = false; C1.textEntry:setText(""); U:pick("faccao")')
    opt("tabs", False); draw()
    check(ev("U.current") == "geral" and not ev("U.strip.visible"), "abas desligadas: lista unica")
    g = n("geral"); lua.execute('say("admin", "bob", "so staff")')
    check(n("geral") == g + 1, "abas desligadas: admin aparece na lista unica")
    lua.execute("U:next()"); draw()
    check(ev("U.current") == "geral" and ev("U.sendTab") == "safehouse", "Tab troca o canal de envio sem trocar a lista")
    opt("mention", False)
    lua.execute('say("general", "bob", "oi rafa")')
    check(not ev("U.logs['geral'].items[#U.logs['geral'].items].item.mention"), "mencao desligada")
    opt("mention", True); opt("nick_colors", False)
    c = ev('S.nameColor("bob")'); lab = ev("S.THEME.label")
    check((c.r, c.g, c.b) == (lab.r, lab.g, lab.b), "cor por jogador desligada: cinza")
    opt("nick_colors", True)
    opt("tabs", True); draw()
    check(ev("U.strip.visible"), "abas voltam na hora")
    lua.execute("U:next()")
    check(ev("U.current") == "local", "Tab volta a trocar de aba")
else:
    check(ev("RZUI") is None and ev("S.tabsOn() and S.bubblesOn() and S.typingOn()"), "sem kit: tudo no padrao")

# 6. pendencias e 1.2.0
lua.execute('C1.showSlowModeFeedback = true; C1.title = "Modo lento (4)"'); draw()
check("Modo lento (4)" in texts() and "REFÚGIO Z" not in texts(), "modo lento aparece no titulo")
lua.execute('C1.showSlowModeFeedback = false; C1.title = nil'); draw()
check("REFÚGIO Z" in texts(), "titulo volta ao normal")

lua.execute('local W = RefugioZChat_WorldChat; W.speak(__bob, "<RGB:1,0,0>verde <3"); __bal = nil')
draw()
check(any("&lt;RGB:1,0,0&gt;verde &lt;3" in t for t in texts()), "codigos do balao viram texto escapado")

lua.execute('ISChat.focused = false; C1.textEntry:setText(""); U:pick("local"); __beeps = 0')
for body, want in (("ei rafa, vem aqui", True), ("RAFA!", True), ("rafael chegou", False), ("@rafa_x", False), ("nada", False)):
    lua.execute(f'say("general", "bob", "{body}")')
    rec = ev("U.logs['geral'].items[#U.logs['geral'].items].item")
    check(bool(rec.mention) == want, f"mencao em '{body}'")
lua.execute('say("whisper", "bob", "psiu")')
check(bool(ev("U.logs['geral'].items[#U.logs['geral'].items].item.mention")), "sussurro recebido conta como mencao")
lua.execute('say("say", "rafa", "eu sou rafa")')
check(not ev("U.logs['geral'].items[#U.logs['geral'].items].item.mention"), "a propria linha nao e mencao")
check(ev("__beeps") == 1, f"um som so para varias mencoes seguidas ({ev('__beeps')})")
check(ev("U.strip.unread.geral") == "mention", "aba marcada como mencao")
lua.execute('U:pick("geral")'); draw(); ops_geral = list(ops)
lua.execute('U:pick("local"); U.strip:markUnread("geral", true)'); draw()
check(any(o[0] in ("rect", "tex") and o[-3:] == tuple(ev("S.THEME.accentHot")[k] for k in "rgb") for o in ops), "ponto de mencao na aba")
hv = ev("S.THEME.hover")
check(any(o[0] == "rect" and o[-3:] == (hv.r, hv.g, hv.b) for o in ops_geral), "linha com mencao destacada")

c1, c2 = ev('S.nameColor("bob")'), ev('S.nameColor("alek")')
check((c1.r, c1.g, c1.b) != (c2.r, c2.g, c2.b), "nomes diferentes, cores diferentes")
c3 = ev('S.nameColor("bob")')
check((c3.r, c3.g, c3.b) == (c1.r, c1.g, c1.b), "mesma cor sempre")
lab = ev("S.THEME.label")
for nm in ("bob", "alek", "zeca", "maria", "Kaio", "x"):
    c = ev(f'S.nameColor("{nm}")')
    check(not (c.r > 0.85 and c.g < 0.6 and c.b < 0.6), f"cor de {nm} nao e vermelha")
import colorsys
for i in range(300):
    c = ev(f'S.nameColor("jogador{i}")')
    hue = colorsys.rgb_to_hsv(c.r, c.g, c.b)[0] * 360
    if not (74 <= hue <= 275):
        check(False, f"nick comum fora da faixa verde-azul-violeta (jogador{i}: {hue:.0f} graus)")
        break
check(any(o[0] == "text" and o[1] == "bob" and o[4:7] == (c1.r, c1.g, c1.b) for o in ops_geral), "nome desenhado na cor do jogador")

# clique no nome
lua.execute("U:pick('geral')"); draw()
log = "U.logs['geral']"
lua.execute(f"__row = #{log}.items; __top = {log}:topOfItem(__row)")
ts = ev("U.logs['geral'].showTitle")
prefix_px = ev(f'getTextManager():MeasureStringX({log}.font, "[Local]")') if ts else 0
lua.execute(f"__menu = nil; {log}:onMouseDown(6 + {prefix_px} + 2, __top + 5)")
check(ev("__menu") is None, "clicar no proprio nome nao abre menu")
lua.execute(f'say("say", "bob", "linha do bob"); __row = #{log}.items; __top = {log}:topOfItem(__row)'); draw()
lua.execute(f"__menu = nil; {log}:onMouseDown(6 + {prefix_px} + 2, __top + 5)")
m = ev("__menu")
check(m and m.opts[1].name == "Sussurrar para bob" and m.opts[2].name == "UI_Scoreboard_Mute", "menu do nome: sussurrar e silenciar")
lua.execute(f"__menu = nil; {log}:onMouseDown(400, __top + 5)")
check(ev("__menu") is None, "clique esquerdo fora do nome nao abre menu")
lua.execute(f"__menu = nil; {log}:onRightMouseUp(400, __top + 5)")
check(ev("__menu") is not None, "clique direito na linha abre menu")
lua.execute("__menu.opts[1].fn()")
check(ev("C1.textEntry:getText()") == "/whisper bob " and ev("U.current") == "whisper", "sussurrar preenche /whisper bob")
lua.execute("ISChat.focused = false; __menu.opts[2].fn()")
check(ev("C1.mutedUsers.bob") is True, "silenciar pelo menu")
lua.execute("C1:mute('bob')")
lua.execute('U:whisper("Big Bob")')
check(ev("C1.textEntry:getText()") == '/whisper "Big Bob" ', "nome com espaco vai entre aspas")
lua.execute('ISChat.focused = false; C1.textEntry:setText(""); U:pick("geral")')

lua.execute('U:pick("geral"); say("general", "alek", "rafa, bora pro posto?"); say("faction", "maria", "trouxe gasolina")')
lua.execute('U.strip:markUnread("faccao", true)')
K.rasterize(draw(), name.replace(".png", "_mencao.png"), ARGS.out, crop=(20, 180, 660, 530))
# 7. 1.3.0 --------------------------------------------------------------------------------------------
ptbr = TR["PTBR"]
sec = ev('PZAPI.ModOptions:getOptions("RefugioZChat")')
check(sec is not None and sec.name == "Refúgio Z - Chat", "secao propria na aba Mods")
items = [sec.data[i] for i in range(1, len(sec.data) + 1)]
check(sum(1 for o in items if o.type == "title") == 7, "7 titulos de secao")
check(all(o.name and not str(o.name).startswith("UI_") for o in items), "todas as opcoes com texto traduzido")

# silenciados salvos
lua.execute('__files = {}; C1:mute("troll"); C1:mute("chato"); C1:mute("chato")')
check(ev('__files["RefugioZChat_Muted.txt"]') == "troll\n", "lista salva ao silenciar/reativar")
lua.execute('C1.mutedUsers = {}; U:loadMuted()')
check(ev("C1.mutedUsers.troll") is True and ev("C1.mutedUsers.chato") is None, "lista volta ao entrar")
if KIT:
    opt("save_muted", False)
    lua.execute('C1.mutedUsers = {}; U:loadMuted(); C1:mute("outro")')
    check(ev("C1.mutedUsers.troll") is None and ev('__files["RefugioZChat_Muted.txt"]') == "troll\n", "opcao desligada: nao le nem grava")
    opt("save_muted", True)
lua.execute('C1.mutedUsers = {}')

# palavras extras
if KIT:
    opt("mention_words", " Lobos , staff,x ")
    for body, want in (("chamando os lobos!", True), ("STAFF aqui?", True), ("x marca o lugar", False), ("lobosfera", False)):
        lua.execute(f'say("general", "bob", "{body}")')
        check(bool(ev("U.logs['geral'].items[#U.logs['geral'].items].item.mention")) == want, f"palavra extra em '{body}'")
    opt("mention_words", "")

# linha de nao lidas
lua.execute('U:pick("faccao"); __frame(C1); U:pick("global"); __frame(C1); say("faction", "bob", "a"); say("faction", "bob", "b")')
fac = "U.logs['faccao'].items"
check(ev(f"{fac}[#{fac} - 1].item.unreadFrom") is True and not ev(f"{fac}[#{fac}].item.unreadFrom"), "linha antes da 1a nao lida")
lua.execute('U:pick("faccao")'); draw()
ac = ev("S.THEME.accent")
check(any(o[0] in ("rect", "tex") and o[-3:] == (ac.r, ac.g, ac.b) and (o[4] if o[0] == "rect" else o[5]) == 1 for o in ops), "linha desenhada")
lua.execute('U:pick("global"); __frame(C1)')
check(not ev(f"{fac}[#{fac} - 1].item.unreadFrom"), "sair da aba apaga a linha")
if KIT:
    opt("unread_line", False); lua.execute('say("faction", "bob", "c"); U:pick("faccao")'); draw()
    check(not any(o[0] == "rect" and o[4] == 1 and o[-3:] == (ac.r, ac.g, ac.b) for o in ops), "linha desligada")
    opt("unread_line", True)

# abas escondidas e filtro da Geral
if KIT:
    lua.execute('U:pick("safehouse")'); opt("tab_safehouse", False); draw()
    ids = [e.id for e in ev("U.strip.entries").values()]
    check("safehouse" not in ids and ev("U.current") == "geral", f"aba escondida some e a vista vai para a Geral ({ids})")
    opt("geral_safehouse", False)
    g = n("geral"); lua.execute('say("safehouse", "bob", "base")')
    check(n("geral") == g + 1, "aba escondida: mensagem continua na Geral mesmo sem a opcao")
    opt("tab_safehouse", True); opt("geral_global", False); draw()
    g, gl = n("geral"), n("global"); lua.execute('say("general", "bob", "spam global")')
    check(n("geral") == g and n("global") == gl + 1, "Global fora da Geral, ainda na aba Global")
    g = n("geral"); lua.execute('say("safehouse", "bob", "so na aba")')
    check(n("geral") == g, "Safehouse fora da Geral com a aba visivel")
    opt("tabs", False); g = n("geral"); lua.execute('say("general", "bob", "sem abas")')
    check(n("geral") == g + 1, "abas desligadas: tudo na Geral")
    opt("tabs", True); opt("geral_global", True); opt("geral_safehouse", True)
    opt("tab_admin", False); lua.execute('U.current = "local"'); draw()
    lua.execute('U:next()'); seen = [ev("U.current")]
    for _ in range(8): lua.execute('U:next()'); seen.append(ev("U.current"))
    check("admin" not in seen and "safehouse" in seen, f"Tab pula a aba escondida ({seen})")
    opt("tab_admin", True)

# servidor: etiquetas
lua.execute('''
function __srvPlayer(name, role, level)
  local p = __mkPlayer(name, 10)
  p.getRole = function() return { getName = function() return role end } end
  p.getAccessLevel = function() return level or "None" end
  return p
end
__online = { __srvPlayer("rafa", "admin"), __srvPlayer("bob", "Passe"), __srvPlayer("maria", "user"), __srvPlayer("zeca", "user"), __srvPlayer("taka", "Apoiador") }
function getOnlinePlayers() return { size = function() return #__online end, get = function(_, i) return __online[i + 1] end } end
RZ_APOIADOR = { PassRoleNames = { "Passe" } }
__md = { grants = { zeca = { expiresAt = os.time() - 10 } } }
ModData = { exists = function() return true end, get = function() return __md end }
Faction = { getPlayerFaction = function(u) if u == "maria" or u == "bob" then
  return { getTag = function() return "LOBO" end, getName = function() return "Lobos" end,
    getTagColor = function() return { getR = function() return 0.2 end, getG = function() return 0.6 end, getB = function() return 0.9 end } end } end end }
RankingZ = { Categories = { { composite = true } }, Server = { buildRanking = function() return {
  { username = "maria", value = 900 }, { username = "rafa", value = 500 }, { username = "zeca", value = 0 } } end } }
__out = {}
for _, f in ipairs(__ev.OnClientCommand) do f("RefugioZChat", "tags", __online[1], {}) end
''')
out = ev("__out")
check(len(out) == 2 and out[1].to == "all" and out[2].cmd == "tags", f"envia a todos e responde a quem pediu ({len(out)})")
tags = {t.u: t for t in out[2].args.list.values()}
check(set(tags) == {"rafa", "bob", "maria", "taka"}, f"so quem tem etiqueta ({sorted(tags)})")
check(tags["rafa"].s and tags["rafa"].r == 2 and tags["rafa"].c == "staff", "staff + #2: a cor de staff vem primeiro")
check(tags["bob"].a and tags["bob"].f == "LOBO" and tags["bob"].c == "supporter" and not tags["bob"].s, "apoiador pelo cargo + faccao")
check(tags.get("taka") and tags["taka"].a and tags["taka"].c == "supporter", "apoiador pelo cargo Apoiador do jogo")
check(tags["maria"].r == 1 and tags["maria"].c == "gold" and abs(tags["maria"].fb - 0.9) < 1e-6, "#1 ouro com a cor da faccao")
lua.execute('__out = {}; for _, f in ipairs(__ev.OnClientCommand) do f("RefugioZChat", "tags", __online[1], {}) end')
check(len(ev("__out")) == 0, "pedido repetido em menos de 10 s e ignorado")
lua.execute('__out = {}; for _, f in ipairs(__ev.EveryTenMinutes) do f() end')
check(len(ev("__out")) == 0, "sem mudanca, nao reenvia")
lua.execute('__md.grants.zeca.expiresAt = os.time() + 999; __out = {}; for _, f in ipairs(__ev.EveryTenMinutes) do f() end')
check(len(ev("__out")) == 1 and ev("__out[1].to") == "all", "liberacao manual do apoiador entra na proxima rodada")

# cliente: etiquetas no chat e no balao
lua.execute('for _, f in ipairs(__ev.OnServerCommand) do f("RefugioZChat", "tags", __out[1].args) end')
lua.execute('U:pick("geral"); say("general", "maria", "oi gente"); say("general", "zeca", "valeu")'); draw()
tx = texts()
trophies = lambda: [o for o in ops if o[0] == "tex" and "/RefugioZChat/rank_" in o[1]]
for want in ("[Staff] ", "[Apoiador] ", "[LOBO] "):
    if want == "[Staff] ":
        lua.execute('say("general", "rafa", "teste staff")'); draw(); draw(); tx = texts()   # 2 quadros: rolagem do simulador
    check(want in tx, f"etiqueta {want.strip()} no chat")
gold = ev("S.NEON.first")
neon = ev("S.NEON")
check(all(max(neon[k].r, neon[k].g, neon[k].b) - min(neon[k].r, neon[k].g, neon[k].b) >= 0.5 for k in ("first", "bronze", "supporter", "staff")),
      "premios neon bem mais saturados que os nomes comuns (45%)")
halo = [o for o in ops if o[0] == "text" and o[1] == "maria" and o[4:7] == (gold.r, gold.g, gold.b) and o[7] < 1]
check(len(halo) >= 8 and len(halo) % 8 == 0, f"brilho neon em volta do nome premiado ({len(halo)})")
check(not any(o[0] == "text" and o[1] == "alek" and o[7] < 1 for o in ops), "nome comum sem brilho")
stf = ev("S.NEON.staff")
check(any(o[0] == "text" and o[1] == "rafa" and o[4:7] == (stf.r, stf.g, stf.b) and o[7] == 1 for o in ops), "staff com o nome no neon de staff")
check(any(o[0] == "text" and o[1] == "[Staff] " and o[4:7] == (stf.r, stf.g, stf.b) for o in ops), "etiqueta [Staff] no mesmo neon")
sup = ev("S.NEON.supporter")
check(any(o[0] == "text" and o[1] == "[Apoiador] " and o[4:7] == (sup.r, sup.g, sup.b) for o in ops), "etiqueta [Apoiador] no neon do apoiador")
check(any(o[0] == "text" and o[1] == "maria" and o[4:7] == (gold.r, gold.g, gold.b) for o in ops), "nome do #1 em ouro")
tr = trophies()
check(any(o[1].endswith("rank_1_24.png") for o in tr) and any(o[1].endswith("rank_2_24.png") for o in tr), "trofeus do #1 e #2 no chat")
check(not any(t.startswith("#1") or t.startswith("#2") for t in texts()), "top 3 sem o texto #n quando ha trofeu")
xs = {o[1]: (o[2], o[4:7]) for o in ops if o[0] == "text"}
cw = ev("getTextManager():MeasureStringX(C1.chatText and U.logs.geral.font, 'x')")
fh = ev("getTextManager():getFontHeight(U.logs.geral.font)")
t1 = next((o for o in tr if o[1].endswith("rank_1_24.png")), None)
tops = [o for o in ops if o[0] == "text"]
im = next((i for i, o in enumerate(tops) if o[1] == "maria" and o[7] == 1 and i + 1 < len(tops) and tops[i + 1][1] == ": "), None)
if t1 and im is not None and im + 2 < len(tops) and tops[im + 1][1] == ": ":
    name, colon, body = tops[im], tops[im + 1], tops[im + 2]
    check(t1[4] == fh and t1[5] == fh, "trofeu da altura do texto")
    check(name[2] - (t1[2] + t1[4]) >= cw - 0.01, "espaco entre o trofeu e o nome")
    check(body[2] - colon[2] >= 2 * cw - 0.01, "espaco entre ':' e o texto")
    msgs = ("oi gente", "trouxe gasolina", "alguem vende gasolina?")
    check(any(m.startswith(body[1].rstrip()) for m in msgs), f"texto da mensagem sem perder letras depois do trofeu ({body[1]})")
    t = ev("S.THEME.text")
    check(body[4:7] == (t.r, t.g, t.b), "texto na cor do tema, nao na cor escura do jogo")
else:
    check(False, f"linha da maria nao achada: {t1} {[o[1] for o in tops]}")
if KIT:
    opt("tag_faction", False); draw()
    check("[LOBO] " not in texts() and trophies(), "etiqueta de faccao desligada")
    opt("rank_icons", False); draw()
    check(not trophies() and "#1 " in texts(), "trofeu desligado: volta o #1 em texto")
    opt("rank_icons", True)
    opt("exclusive_colors", False); draw()
    check(not any(o[0] == "text" and o[1] == "maria" and o[4:7] == (gold.r, gold.g, gold.b) for o in ops), "cores exclusivas desligadas")
    opt("tags", False); draw()
    check(not any(t in texts() for t in ("[Staff] ", "#1 ", "[Apoiador] ")) and not trophies(), "etiquetas desligadas")
    opt("tags", True); opt("tag_faction", True); opt("exclusive_colors", True)

# baloes
if KIT:
    W = "RefugioZChat_WorldChat"
    lua.execute(f'{W}.speak(__bob, "AAAH", "shout", "bob")')
    opt("bubble_size", 1); lua.execute(f'{W}.speak(__bob, "baixo", "say", "bob"); __b1 = nil')
    draw()
    small = [o for o in ops if o[0] == "text" and o[1] == "baixo"]
    check(small and small[0][8] == ev("UIFont.Small"), "tamanho pequeno")
    opt("bubble_size", 2); lua.execute(f'{W}.speak(__bob, "AAAH", "shout", "bob")'); draw()
    sh = [o for o in ops if o[0] == "text" and o[1] == "AAAH"]
    check(sh and sh[0][8] == ev("UIFont.Large"), "grito um tamanho maior")
    acc = ev("S.THEME.accent")
    bob_x = ev("__bob:getX()") * 32
    check(any(o[0] in ("rect", "tex", "border") and o[-3:] == (acc.r, acc.g, acc.b) and o[1 if o[0] != "tex" else 2] > 300 for o in ops), "grito com borda vermelha")
    opt("bubble_shout", False); lua.execute(f'{W}.speak(__bob, "AAAH2", "shout", "bob")'); draw()
    sh = [o for o in ops if o[0] == "text" and o[1] == "AAAH2"]
    check(sh and sh[0][8] == ev("UIFont.Medium"), "grito igual a fala com a opcao desligada")
    opt("bubble_shout", True)
    opt("bubble_opacity", 40); lua.execute(f'{W}.speak(__bob, "transp", "say", "bob")'); draw()
    win_c = ev("S.THEME.window")
    alphas = [o[5] for o in ops if o[0] == "rect" and o[-3:] == (win_c.r, win_c.g, win_c.b) and o[1] > 300]
    check(any(abs(a - win_c.a * 0.4) < 0.02 for a in alphas) and not any(abs(a - win_c.a * 0.9) < 0.02 for a in alphas), f"opacidade 40% ({alphas[:3]})")
    opt("bubble_opacity", 90)
    opt("bubble_time", 3); lua.execute(f'{W}.speak(__bob, "longo", "say", "bob")')
    lua.execute('__now = __now + 5000'); draw()
    check("longo" in texts(), "duracao longa ainda na tela apos 5 s (normal: 3,5 s)")
    opt("bubble_time", 1); lua.execute(f'{W}.speak(__bob, "curto", "say", "bob")')
    lua.execute('__now = __now + 4000'); draw()
    check("curto" not in texts(), "duracao curta some antes de 4 s")
    opt("bubble_time", 2)
    # radio: autor longe -> balao sobre mim, com icone
    lua.execute('__far = __mkPlayer("longe", 200); local g = getPlayerFromUsername; function getPlayerFromUsername(n) if n == "longe" then return __far end return g(n) end')
    lua.execute('say("radio", "longe", "cambio")'); draw()
    rt = [t for t in texts() if "cambio" in t]
    check(rt and rt[0].startswith("longe:"), f"radio: balao com o nome de quem falou ({rt})")
    check(any(o[0] == "tex" and "radio_" in o[1] for o in ops), "radio: icone do kit")
    me_x = ev("__me:getX()") * 32
    check(any(o[0] == "text" and "cambio" in o[1] and abs(o[2] - me_x) < 200 for o in ops), "radio: sobre mim quando o autor esta longe")
    opt("bubble_radio", False); lua.execute('say("radio", "longe", "cambio2")'); draw()
    check(not any("cambio2" in t for t in texts()), "radio desligado: sem balao")
    opt("bubble_radio", True)
    lua.execute('U:pick("geral"); U.logs.geral.items = {}; U.logs.geral.ys = 0; C1.showTimestamp = false')
    lua.execute('say("general", "maria", "alguem vende gasolina?"); say("faction", "bob", "rafa, bora pro posto"); '
                'say("general", "rafa", "chego em 5 min"); say("say", "zeca", "valeu, pessoal")')
    draw()
    K.rasterize(draw(), "chat_kit_etiquetas.png", ARGS.out, crop=(20, 100, 760, 530))
else:
    lua.execute('say("radio", "bob", "cambio")'); draw()
    check(any("[Rádio] bob: cambio" in t for t in texts()), "sem kit: radio com [Radio] em texto")

# --- engrenagem: "Personalizar chat" -------------------------------------------------------------
def find(menu, name):
    for i in range(1, ev(f"#{menu}.opts") + 1):
        if ev(f"{menu}.opts[{i}].name") == name:
            return f"{menu}.opts[{i}]"
    return None
lua.execute("__menu = nil; C1.gearButton = C1.gearButton or {{ getY = function() return 0 end }}")
ok_gear, err_gear = lua.eval("{ pcall(ISChat.onGearButtonClick, C1) }")[1], lua.eval("select(2, pcall(ISChat.onGearButtonClick, C1))")
check(ok_gear is True and ev("__menu") is not None, f"engrenagem: menu do jogo abre ({err_gear})")
root = find("__menu", "Personalizar chat")
check(root is not None, "engrenagem: tem 'Personalizar chat'")
check(ev(f"#__menu.opts") > 1 and ev("__menu.opts[1].name") != "Personalizar chat", "engrenagem: opcoes do jogo continuam antes")
if root:
    secs = f"{root}.sub"
    names = [ev(f"{secs}.opts[{i}].name") for i in range(1, ev(f"#{secs}.opts") + 1)]
    check(names[:3] == ["Janela do chat", "Abas visíveis", "O que aparece na aba Geral"] and len(names) == 7, f"engrenagem: 7 secoes na ordem da aba Mods ({names})")
    win_ = f"{find(secs, 'Janela do chat')}.sub"
    tabs = find(win_, "Abas por canal")
    check(tabs and ev(f"{tabs}.checked") is True and ev(f"{tabs}.toolTip") is not None, "engrenagem: caixa marcada e com dica")
    saves = ev("__saves")
    lua.execute(f"{tabs}.fn()")
    check(ev('S.opt("tabs")') is False and ev("__saves") == saves + 1, "engrenagem: desmarcar muda a opcao e salva")
    lua.execute("ISChat.onGearButtonClick(C1)")
    win_ = f"{find(find('__menu', 'Personalizar chat') + '.sub', 'Janela do chat')}.sub"
    check(ev(f"{find(win_, 'Abas por canal')}.checked") is False, "engrenagem: reabrir mostra desmarcada")
    lua.execute(f"{find(win_, 'Abas por canal')}.fn()")
    check(ev('S.opt("tabs")') is True, "engrenagem: marcar de novo")
    bal = f"{find(find('__menu', 'Personalizar chat') + '.sub', 'Balões de fala')}.sub"
    size = find(bal, "Tamanho do texto")
    check(size and ev(f"#{size}.sub.opts") == 3 and ev(f"{size}.sub.opts[2].checked") is True, "engrenagem: tamanho com 3 escolhas, Medio marcado")
    lua.execute(f"{size}.sub.opts[3].fn()")
    check(ev('S.opt("bubble_size")') == 3, "engrenagem: escolher Grande")
    opa = find(bal, "Opacidade do fundo (%)")
    vals = [ev(f"{opa}.sub.opts[{i}].name") for i in range(1, ev(f"#{opa}.sub.opts") + 1)] if opa else []
    check(vals == ["30%", "40%", "50%", "60%", "70%", "80%", "90%", "100%"] and ev(f"{opa}.sub.opts[7].checked") is True, f"engrenagem: opacidade 30-100% ({vals})")
    lua.execute(f"{opa}.sub.opts[3].fn()")
    check(abs(ev("S.bubbleAlpha()") - 0.5) < 1e-6, "engrenagem: opacidade 50%")
    opt("bubble_size", 2); opt("bubble_opacity", 90)
    men = f"{find(find('__menu', 'Personalizar chat') + '.sub', 'Menções')}.sub"
    words = [ev(f"{men}.opts[{i}].name") for i in range(1, ev(f"#{men}.opts") + 1)]
    wopt = next((f"{men}.opts[{i + 1}]" for i, w in enumerate(words) if w.endswith("...")), None)
    check(wopt is not None, f"engrenagem: campo de palavras abre caixa de texto ({words})")
    if wopt:
        lua.execute(f"{wopt}.fn()")
        check(ev("__textbox") is not None, "engrenagem: caixa de texto aberta")
        lua.execute('__textbox.onclick(nil, { internal = "OK", parent = { entry = { getText = function() return "lobo, staff" end } } })')
        check(ev('S.opt("mention_words")') == "lobo, staff", "engrenagem: OK grava as palavras")
        lua.execute('__textbox.onclick(nil, { internal = "CANCEL", parent = { entry = { getText = function() return "x" end } } })')
        check(ev('S.opt("mention_words")') == "lobo, staff", "engrenagem: Cancelar nao muda")
        opt("mention_words", "")

# The menu must come back on top of the chat after it opens (gear and name).
def pre_ui(n):
    for _ in range(n):
        lua.execute("for _, f in ipairs(__ev.OnPreUIDraw or {}) do f() end")
lua.execute("ISChat.onGearButtonClick(C1)")
pre_ui(5)
check(ev("__menu.raised") >= 1, "engrenagem: menu volta para a frente do chat")
lua.execute("__menu.raised = 0"); pre_ui(3)
check(ev("__menu.raised") == 0, "engrenagem: depois de alguns quadros para de puxar o menu")
lua.execute('RefugioZChat.onNameClicked("maria")')
pre_ui(5)
check(ev("__menu.raised") >= 1, "nome: menu volta para a frente do chat")
lua.execute("ISChat.onGearButtonClick(C1); __menu.visible = false; __menu.raised = 0")
pre_ui(5)
check(ev("__menu.raised") == 0, "engrenagem: menu fechado nao volta")

miss = ev("__missing")
check(len(miss) == 0, "sem chave sem traducao: " + ", ".join(miss.values()))

print(f"modo {'com' if KIT else 'SEM'} kit: {'ok' if not failures else str(len(failures)) + ' FALHA(S)'}")
code = 1 if failures else 0
if KIT:
    code |= subprocess.call([sys.executable, __file__, "--no-kit", "--out", str(ARGS.out), "--game", str(ARGS.game)])
sys.exit(code)
