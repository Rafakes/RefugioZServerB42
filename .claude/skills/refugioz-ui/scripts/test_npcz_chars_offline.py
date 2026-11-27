#!/usr/bin/env python3
"""Teste offline dos Personagens do NPCZ: editor do staff e janela de conversa/loja do jogador.

Carrega o Lua REAL do kit (motor de UI simulado de test_kit_offline), do NPCZ (constantes, core, falas,
NPCZ_40_Chars, client/NPCZ_40_CharClient, NPCZ_41_CharTalkUI, NPCZ_42_CharEditorUI) e do SERVIDOR
(server/NPCZ_40_CharServer) no mesmo motor: cada C.send vai ao OnClientCommand do servidor e cada resposta
volta aos handlers do cliente, como num jogo de verdade (single player). O resto do NPCZ e stub minimo.

  1. carga: classes definidas, sem fonte/cor literal;
  2. editor: abrir pede a biblioteca; Novo cria no servidor e abre o modelo; editar marca "nao salvo";
     Salvar grava e limpa; arma desconhecida nao salva; trocar de personagem com alteracao pede confirmacao;
  3. dialogo: trechos, respostas, destino, renomear um trecho leva as respostas junto, inicio, excluir;
  4. loja: oferta nova, item da mao, quantidade, limite, estoque, marca; nome do item / item desconhecido;
  5. no mundo: colocar onde estou, lista de copias, remover;
  6. janela do jogador: conversa (texto quebrado em linhas, respostas como botoes, marcas), loja (ofertas,
     motivo, saldo), negociar, encerrar fecha, longe demais fecha;
  7. sem o kit: os 3 arquivos de UI saem sem erro;
  8. previas PNG das 5 abas do editor e das 2 abas da janela do jogador.

Requisitos: pip install lupa pillow. Uso: python test_npcz_chars_offline.py [--out DIR]
"""
import argparse
import pathlib
import sys
import tempfile

import test_kit_offline as K

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
REPO = K.REPO
NP = REPO / "Contents" / "mods" / "NPCZ" / "42" / "media" / "lua"
NP_MOD = REPO / "Contents" / "mods" / "NPCZ" / "42"

from PIL import Image  # noqa: E402


def _tex_img(path):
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
package.path = "{(NP / "shared").as_posix()}/?.lua;{(NP / "client").as_posix()}/?.lua;{(NP / "server").as_posix()}/?.lua;" .. package.path
local known = Events
__ev = {{}}
Events = setmetatable(known, {{ __index = function(t, k)
  local e = {{ Add = function(fn) __ev[k] = __ev[k] or {{}}; table.insert(__ev[k], fn) end }}
  rawset(t, k, e); return e end }})
function __fire(name, ...) for _, fn in ipairs(__ev[name] or {{}}) do fn(...) end end
function isServer() return true end
function isClient() return true end
function ZombRand(n) return 0 end
function instanceof(o, cls) return type(o) == "table" and o.__class == cls end
function getMouseX() return 0 end
function getMouseY() return 0 end
__store = {{}}
ModData = {{ getOrCreate = function(k) __store[k] = __store[k] or {{}}; return __store[k] end,
            exists = function(k) return __store[k] ~= nil end }}
SandboxVars = {{ NPCZ = {{ Enabled = true, InteractRange = 3 }} }}
__names = {{ ["Base.Axe"] = "Machado", ["Base.Apple"] = "Maca", ["Base.Money"] = "Dinheiro", ["Base.MoneyBundle"] = "Maco",
            ["Base.Shotgun"] = "Escopeta", ["Base.Nails"] = "Pregos" }}
function getScriptManager()
  return {{ FindItem = function(_, t) if __names[t] then return {{ getDisplayName = function() return __names[t] end,
           getIcon = function() return "x" end }} end return nil end }}
end

-- campos do jogo que o kit ainda nao tem
package.loaded["ISUI/ISTextEntryBox"] = true
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(text, x, y, w, h) local o = ISPanel.new(self, x, y, w, h); o.text = text or ""; o.editable = true; return o end
function ISTextEntryBox:getText() return self.text end
function ISTextEntryBox:setText(t) self.text = t end
function ISTextEntryBox:setMultipleLine(b) self.multi = b end
function ISTextEntryBox:setMaxLines(n) self.maxLines = n end
function ISTextEntryBox:setOnlyNumbers(b) self.numbers = b end
function ISTextEntryBox:setEditable(b) self.editable = b end
function ISTextEntryBox:setPlaceholderText(t) self.placeholder = t end
function ISTextEntryBox:addScrollBars() self.scroll = true end
function ISTextEntryBox:prerender()
  self:drawRect(0, 0, self.width, self.height, 1, 0.05, 0.05, 0.06)
  self:drawRectBorder(0, 0, self.width, self.height, 1, 0.3, 0.3, 0.32)
  local y = 3
  for line in (tostring(self.text) .. "\\n"):gmatch("([^\\n]*)\\n") do
    if y + 14 > self.height then break end
    self:drawText(line, 4, y, 0.9, 0.9, 0.9, 1, UIFont.Small); y = y + 15
  end
end
package.loaded["ISUI/ISComboBox"] = true
ISComboBox = ISPanel:derive("ISComboBox")
function ISComboBox:new(x, y, w, h, target, onChange) local o = ISPanel.new(self, x, y, w, h); o.options = {{}}; o.selected = 0; o.target = target; o.onChange = onChange; return o end
function ISComboBox:clear() self.options = {{}}; self.selected = 0 end
function ISComboBox:addOptionWithData(text, data) table.insert(self.options, {{ text = text, data = data }}) end
function ISComboBox:getOptionData(i) local o = self.options[i]; return o and o.data end
function __pick(combo, data)
  for i, o in ipairs(combo.options) do if o.data == data then combo.selected = i end end
  if combo.onChange then combo.onChange(combo.target, combo) end
end
function ISComboBox:prerender()
  self:drawRect(0, 0, self.width, self.height, 1, 0.16, 0.16, 0.18)
  self:drawRectBorder(0, 0, self.width, self.height, 1, 0.3, 0.3, 0.32)
  local o = self.options[self.selected]
  if o then self:drawText(tostring(o.text), 6, 6, 0.9, 0.9, 0.9, 1, UIFont.Small) end
end
package.loaded["ISUI/ISTickBox"] = true
ISTickBox = ISPanel:derive("ISTickBox")
function ISTickBox:new(x, y, w, h) local o = ISPanel.new(self, x, y, w, h); o.opts = {{}}; o.sel = {{}}; return o end
function ISTickBox:addOption(t) table.insert(self.opts, t) end
function ISTickBox:setSelected(i, b) self.sel[i] = b end
function ISTickBox:isSelected(i) return self.sel[i] == true end
function ISTickBox:prerender()
  self:drawRectBorder(0, 6, 14, 14, 1, 0.6, 0.6, 0.6)
  if self.sel[1] then self:drawRect(3, 9, 8, 8, 1, 0.9, 0.9, 0.9) end
  self:drawText(tostring(self.opts[1] or ""), 20, 6, 0.9, 0.9, 0.9, 1, UIFont.Small)
end
function ISCollapsableWindow:close() self:setVisible(false) end
function ISUIElement:removeChild(c)
  for i, v in ipairs(self.children) do if v == c then table.remove(self.children, i); c.parent = nil; return end end
end
function ISButton:setTitle(t) self.title = t end
function ISButton:getTitle() return self.title end
ISUIElement.drawTextureScaledAspect = function(self, t, x, y, w, h, a, r, g, b) __rec("tex", t.path, self:absX() + x, self:absY() + y, w, h, a, r, g, b) end

-- jogadores e itens
local uid = 0
function mkItem(t) uid = uid + 1; local it = {{ __class = "InventoryItem", _t = t }}
  function it:getFullType() return self._t end
  function it:isFavorite() return false end
  function it:getContainer() return self._c end
  return it end
function mkContainer() local c = {{ list = {{}} }}
  function c:getItems() local l = self.list; return {{ size = function() return #l end, get = function(_, i) return l[i + 1] end }} end
  function c:AddItem(it) if type(it) == "string" then it = mkItem(it) end; it._c = self; table.insert(self.list, it); return it end
  function c:Remove(it) for i, v in ipairs(self.list) do if v == it then table.remove(self.list, i); return end end end
  return c end
__hand = nil
__me = {{ x = 100, y = 100, z = 0, _inv = mkContainer() }}
function __me:getUsername() return "adm" end
function __me:getAccessLevel() return "admin" end
function __me:isAccessLevel(l) return l == "admin" end
function __me:getX() return self.x end
function __me:getY() return self.y end
function __me:getZ() return self.z end
function __me:getInventory() return self._inv end
function __me:isEquipped() return false end
function __me:isEquippedClothing() return false end
function __me:isAttachedItem() return false end
function __me:getPrimaryHandItem() return __hand end
function __me:getDir() return {{ name = function() return "N" end }} end
function __me:getPlayerNum() return 0 end
function __me:getModData() return {{}} end
function getSpecificPlayer() return __me end
function getPlayer() return __me end

NPCZ = {{}}
require "NPCZ_00_Constants"
require "NPCZ_01_Core"
NPCZ.Items = {{ MONEY = {{ ["Base.Money"] = 1, ["Base.MoneyBundle"] = 100 }},
  scriptInfo = function(t) return __names[t] or t, __names[t] and {{ path = "item/" .. t }} or nil end }}
NPCZ.Arms = {{ known = function(t) return t == "Base.Pistol" or t == "Base.Shotgun" end,
  makeItem = function(t) if __names[t] then return mkItem(t) end return nil end }}
require "NPCZ_05_Lines"
require "NPCZ_40_Chars"
require "NPCZ_40_Jewels"
NPCZ.players = function() return {{ __me }} end
NPCZ.Inventory = {{ of = function(r) r.inv = r.inv or {{ list = {{}} }}; return r.inv end, changed = function() end,
  cashItems = function(d) local out = {{}}; for _ = 1, d do out[#out + 1] = mkItem("Base.Money") end; return out end }}

-- registro / corpos / API (o minimo, como em NPCZ/test_chars.py)
__records = {{}}
local seq = 0
NPCZ.Registry = {{ all = function() return __records end, get = function(id) return __records[tostring(id or "")] end,
  forOwner = function(owner) local out = {{}}; for id, r in pairs(__records) do if r.owner == owner then out[id] = r end end; return out end,
  emit = function() end }}
__bodiesS = {{}}
NPCZ.Bodies = {{ of = function(id) return __bodiesS[tostring(id or "")] end, drop = function(id) __bodiesS[id] = nil end, restamp = function() end }}
NPCZ.API = {{
  hire = function(spec) seq = seq + 1; local id = "npcz_" .. seq
    local r = {{ id = id, name = spec.name, owner = spec.owner, meta = spec.meta, x = math.floor(spec.x), y = math.floor(spec.y),
      z = spec.z or 0, hp = 3, hpMax = 3, state = "active", label = spec.label, female = spec.female, outfit = spec.outfit }}
    __records[id] = r; __bodiesS[id] = true; return r end,
  dismiss = function(id) local r = __records[id]; if r then r.state = "gone" end; __bodiesS[id] = nil end,
}}
__toasts = {{}}
__confirms = {{}}
__handlers = {{}}
NPCZ.Server = {{
  isStaff = function(p) return true end,
  toPlayer = function(p, command, payload)
    for _, fn in ipairs(__handlers[command] or {{}}) do fn(payload) end
    if command == "toast" then table.insert(__toasts, payload.text) end
  end,
  toast = function(p, text) table.insert(__toasts, text) end,
  playerNear = function(p, r) return math.abs(p.x - r.x) <= 3 and math.abs(p.y - r.y) <= 3 end,
  npcPos = function(r) return r.x, r.y, r.z end,
  playersNear = function() return {{ __me }} end,
  sayText = function() return true end,
  syncAll = function() end,
}}
__sent = {{}}
NPCZ.Client = {{
  send = function(cmd, args) table.insert(__sent, cmd); __fire("OnClientCommand", "NPCZ", cmd, __me, args or {{}}) end,
  on = function(cmd, fn) __handlers[cmd] = __handlers[cmd] or {{}}; table.insert(__handlers[cmd], fn) end,
  get = function(id) return nil end,
  bodyById = function(id)
    local r = __records[tostring(id)]
    if r == nil or __bodiesS[tostring(id)] == nil then return nil end
    return {{ zed = {{ getX = function() return r.x end, getY = function() return r.y end }}, stamp = {{ id = r.id, name = r.name }} }}
  end,
  confirm = function(text, fn) table.insert(__confirms, {{ text = text, fn = fn }}) end,
  bodyNear = function(x, y, z, range)
    for id, r in pairs(__records) do
      if __bodiesS[id] and math.abs(r.x - x) <= range and math.abs(r.y - y) <= range then
        return {{ zed = {{ getX = function() return r.x end, getY = function() return r.y end }}, stamp = {{ id = r.id, name = r.name }} }}
      end
    end
  end,
}}
NPCZ.Client.get = function(id) local r = __records[tostring(id)]; return r and {{ id = r.id, name = r.name, meta = r.meta, label = r.label }} or nil end
__uiToasts = {{}}
function __mkContext()
  local ctx = {{ options = {{}}, numOptions = 1 }}
  function ctx:addOption(name, target, onSelect, ...)
    local o = {{ name = name, target = target, onSelect = onSelect, params = {{ ... }} }}
    self.options[self.numOptions] = o; self.numOptions = self.numOptions + 1
    return o
  end
  function ctx:getNew() return __mkContext() end
  function ctx:addSubMenu(o, sub) o.sub = sub end
  return ctx
end
ISContextMenu = {{ get = function() __ctx = __mkContext(); return __ctx end, getNew = function(_, parent) return __mkContext() end }}
package.loaded["ISUI/ISWorldObjectContextMenu"] = true
__opened = {{}}
NPCZ.RosterUI = {{ toast = function(text, kind) table.insert(__uiToasts, {{ text, kind }}) end }}
require "RZUI/Window"
require "RZUI/TabBar"
require "RZUI/Button"
require "RZUI/List"
require "RZUI/Icons"
require "NPCZ_40_CharServer"
require "NPCZ_21_Menu"
require "NPCZ_40_CharClient"
require "NPCZ_41_CharTalkUI"
require "NPCZ_42_CharEditorUI"
require "NPCZ_43_CharMap"
''')


def frame(expr):
    ops.clear()
    lua.execute(f"__frame({expr})")
    return list(ops)


def texts(o):
    return [x[1] for x in o if x[0] == "text"]


def btn(expr):
    lua.execute(f"local b = {expr}; if b.enable ~= false then b.onclick(b.target, b) end")


def enabled(expr):
    return lua.eval(f"({expr}).enable ~= false")


def list_click(expr, row):
    lua.execute(f"""
      local l = {expr}
      local y = (({row}) - 1) * l.rowH - l.scroll + 4
      l:onMouseDown(10, y)
    """)


def advance(ms):
    lua.execute(f"__now = __now + {ms}")


W = "NPCZ.CharEditor.window"
TK = "NPCZ.CharTalk.window"

# ---------- 1) carga --------------------------------------------------------------------------------
check(lua.eval("NPCZ_CharEditorWindow ~= nil and NPCZ_CharTalkWindow ~= nil and NPCZ.CharClient ~= nil"),
      "janelas ou cliente dos personagens nao foram definidos")
src = "".join((NP / "client" / f).read_text(encoding="utf-8") for f in
              ("NPCZ_40_CharClient.lua", "NPCZ_41_CharTalkUI.lua", "NPCZ_42_CharEditorUI.lua"))
for banned in ("UIFont.", "NeatTool", "ISScrollingListBox", "r = 0.", "drawRect("):
    check(banned not in src, f"UI dos personagens usa {banned} (fonte/cor/desenho fora do kit)")
print("1) editor, janela do jogador e cliente carregam sobre o kit, sem fonte/cor literal")

# ---------- 2) editor -------------------------------------------------------------------------------
lua.execute("NPCZ.CharEditor.open()")
check("charLib" in lua.eval("__sent").values(), "abrir o editor deveria pedir a biblioteca")
o = frame(W)
check("Escolha um personagem na lista ou crie um novo." in texts(o), "editor vazio deveria orientar")
check(lua.eval(f"{W}.height") <= K.SCREEN_H, "editor nao cabe na tela")
btn(f"{W}.newBtn")
lua.execute("__ctx.options[1].onSelect()")      # "Em branco"
frame(W)
check(lua.eval(f"{W}.selectedId") == "c1", "Novo > Em branco deveria criar c1 no servidor e abrir o modelo")
check(lua.eval(f"{W}.nameEntry:getText()") == "Novo Personagem", "campos carregados do modelo")
check(not lua.eval(f"{W}:dirty()"), "recem-carregado nao tem alteracao")
check(not enabled(f"{W}.saveBtn"), "Salvar desligado sem alteracao")
lua.execute(f"{W}.nameEntry:setText('Irmã Celeste'); {W}.titleEntry:setText('Guardiã da Capela')")
lua.execute(f"__pick({W}.sexCombo, true)")
lua.execute(f"__pick({W}.outfitCombo, 'Priest')")
lua.execute(f"__pick({W}.hairColorCombo, 8)")
advance(1000)
o = frame(W)
check(lua.eval(f"{W}:dirty()") is True and "Alteracoes nao salvas." in texts(o), "edicao marca 'nao salvo'")
check(enabled(f"{W}.saveBtn"), "Salvar ligado com alteracao")
check(lua.eval(f"{W}.beardCombo.options[1].data") == "" and lua.eval(f"#{W}.beardCombo.options") == 1, "mulher: barba so 'Sem barba'")
lua.execute(f"{W}.greetBox:setText('Paz, viajante.\\nA capela te protege.')")
lua.execute(f"{W}.idleBox:setText('Os sinos nao tocam mais...')")
btn(f"{W}.saveBtn")
advance(2000)
o = frame(W)
d = lua.eval('NPCZ.CharServer.get("c1")')
check(d.name == "Irma Celeste" and d.title == "Guardia da Capela" and d.female is True and d.outfit == "Priest", "salvo no servidor, acentos limpos")
check(d.hairColor == 8 and len(list(d.greet.values())) == 2, "cor do cabelo e saudacao salvas")
check(not lua.eval(f"{W}:dirty()") and "Tudo salvo." in texts(o), "depois de salvar: tudo salvo")
check(any("Irma Celeste" in t for t in texts(o)), "lista mostra o nome novo")
lua.execute(f"{W}.weaponEntry:setText('Base.Lanterna')")
advance(1000)
o = frame(W)
check("Arma desconhecida: nao vai salvar." in texts(o), "arma desconhecida avisada no campo")
btn(f"{W}.saveBtn")
check(lua.eval('NPCZ.CharServer.get("c1").weapon') == "", "arma desconhecida nao foi salva")
btn(f"{W}.revertBtn")
check(lua.eval(f"{W}.weaponEntry:getText()") == "", "Descartar volta ao salvo")
print("2) editor: Novo, editar, nao salvo, Salvar (acentos limpos), arma desconhecida, Descartar")

# ---------- 3) dialogo ------------------------------------------------------------------------------
lua.execute(f"{W}.tabs:setActive('talk')")
frame(W)
check(lua.eval(f"{W}.nodeList.count") == 2, "dois trechos do modelo em branco")
check(lua.eval(f"{W}.choiceRows[1].text:getText()") == "Quem e voce?", "respostas do trecho 1 carregadas")
btn(f"{W}.nodeAddBtn")
check(lua.eval(f"{W}.nodeList.count") == 3 and lua.eval(f"{W}.nodeIndex") == 3, "trecho novo selecionado")
lua.execute(f"{W}.nodeIdEntry:setText('Sino Quebrado'); {W}.nodeText:setText('O sino caiu na primeira noite.\\nNinguem subiu la desde entao.')")
lua.execute(f"{W}.choiceRows[1].text:setText('E o que tem la em cima?'); {W}.choiceRows[1].set:setText('Ouviu do Sino')")
lua.execute(f"__pick({W}.choiceRows[1].go, '@shop')")
list_click(f"{W}.nodeList", 1)                      # volta ao trecho 1 (grava o 3)
lua.execute(f"{W}.choiceRows[3].text:setText('Me fala do sino'); __pick({W}.choiceRows[3].go, 'sino_quebrado')")
list_click(f"{W}.nodeList", 3)
lua.execute(f"{W}.nodeIdEntry:setText('sino')")
list_click(f"{W}.nodeList", 1)
check(lua.eval(f"{W}.draft.nodes[3].id") == "sino", "id do trecho renomeado")
check(lua.eval(f"{W}.draft.nodes[1].choices[3].go") == "sino", "a resposta que levava ao trecho acompanhou o nome novo")
check(lua.eval(f"{W}.draft.nodes[3].choices[1].set") == "ouviu_do_sino", "marca limpa")
btn(f"{W}.saveBtn")
lua.execute(f"{W}.titleEntry:setText('Guardia da Capela Velha')")   # digitou antes da biblioteca voltar
advance(1000)
frame(W)
check(lua.eval(f"{W}.titleEntry:getText()") == "Guardia da Capela Velha" and lua.eval(f"{W}:dirty()") is True,
      "edicao feita enquanto o salvar ia ao servidor nao se perde")
lua.execute(f"{W}.titleEntry:setText('Guardia da Capela')")
advance(1000)
frame(W)
check(not lua.eval(f"{W}:dirty()"), "voltando ao que o servidor tem: tudo salvo")
d = lua.eval('NPCZ.CharServer.get("c1")')
check(len(list(d.nodes.values())) == 3 and d.nodes[3].choices[1].go == "@shop", "dialogo salvo no servidor")
print("3) dialogo: trecho novo, texto, respostas, destino, marca, renomear leva as respostas junto")

# ---------- 4) loja ---------------------------------------------------------------------------------
lua.execute(f"{W}.tabs:setActive('shop')")
btn(f"{W}.offerAddBtn")
check(lua.eval(f"{W}.offerList.count") == 1, "oferta nova")
lua.execute("__hand = mkItem('Base.Axe')")
btn(f"{W}.partRows.gives[1].hand")
check(lua.eval(f"{W}.partRows.gives[1].t:getText()") == "Base.Axe", "item da mao preenche o tipo")
lua.execute(f"__pick({W}.partRows.costs[1].kind, 'money'); {W}.partRows.costs[1].n:setText('25')")
lua.execute(f"__pick({W}.partRows.costs[2].kind, 'item'); {W}.partRows.costs[2].t:setText('Nails'); {W}.partRows.costs[2].n:setText('3')")
lua.execute(f"__pick({W}.partRows.costs[3].kind, 'item'); {W}.partRows.costs[3].t:setText('Base.Inexistente')")
lua.execute(f"{W}.offerLimit:setText('1'); {W}.offerStock:setText('5'); {W}.shopTitle:setText('Esmolas da Capela')")
advance(1000)
o = frame(W)
t = texts(o)
check("Machado" in t and "Pregos" in t and "item desconhecido" in t, "nome do item ao lado da linha; desconhecido avisado")
lua.execute(f"{W}.partRows.costs[3].t:setText(''); __pick({W}.partRows.costs[3].kind, '')")
advance(1000)
frame(W)
check(any(x.startswith("Machado") for x in texts(frame(W))), "a linha da oferta acompanha a edicao")
btn(f"{W}.saveBtn")
d = lua.eval('NPCZ.CharServer.get("c1")')
offer = d.shop.offers[1]
check(offer is not None and offer.gives[1].t == "Base.Axe" and offer.costs[1].k == "money" and offer.costs[1].n == 25
      and offer.costs[2].t == "Base.Nails" and offer.limit == 1 and offer.stock == 5, "oferta salva com limite e estoque")
check(d.shop.title == "Esmolas da Capela", "nome da loja salvo")
print("4) loja: oferta, item da mao, dinheiro + item, limite, estoque, nome do item, desconhecido")

# ---------- 5) no mundo -----------------------------------------------------------------------------
lua.execute(f"{W}.tabs:setActive('world')")
btn(f"{W}.placeBtn")
frame(W)
check(lua.eval(f"{W}.placedList.count") == 1, "copia colocada aparece na lista")
RID = lua.eval(f"{W}.placedList.items[1].rid")
check(lua.eval(f'__records["{RID}"].meta.char') == "c1", "registro do personagem no mundo")
lua.execute(f"__pick({W}.mapIconCombo, 'story'); {W}.mapLabelEntry:setText('Capela de Celeste')")
advance(1000)
frame(W)
btn(f"{W}.saveBtn")
check(lua.eval('NPCZ.CharServer.get("c1").mapIcon') == "story", "icone no mapa salvo")
check(lua.eval("#NPCZ.CharMap.pins") == 1 and lua.eval("NPCZ.CharMap.pins[1].label") == "Capela de Celeste",
      "o cliente recebeu o icone do servidor")
# um mapa de mentira: 2 px por tile, origem em (0, 0) do mundo
lua.execute("""
  __map = ISPanel:new(0, 0, 400, 300)
  __map.mapAPI = { worldToUIX = function(_, x, y) return (x - 20) * 2 end, worldToUIY = function(_, x, y) return (y - 30) * 2 end }
  function __map:prerender() self:drawRect(0, 0, self.width, self.height, 1, 0.78, 0.74, 0.62) end
  function __map:render() NPCZ.CharMap.draw(self, false) end
""")
o = frame("__map")
check(any(x[0] == "tex" and "book" in x[1] for x in o), "icone (livro = historia) desenhado no mapa")
check("Capela de Celeste" in texts(o), "nome ao lado do icone com o mapa perto")
check(lua.eval("#NPCZ.CharMap.hits") == 1 and abs(lua.eval("NPCZ.CharMap.hits[1].x") - 161) < 1, "icone no ponto do mundo")
lua.execute("__mouse.x, __mouse.y = 161, 141")
o = frame("__map")
check("fale com ele" in " ".join(texts(o)) and "Guardia da Capela" in texts(o), "cartao com nome, titulo e tipo ao passar o mouse")
lua.execute("__mouse.x, __mouse.y = -1000, -1000; __map.mapAPI.worldToUIX = function(_, x, y) return (x - 20) * 0.1 end")
o = frame("__map")
check("Capela de Celeste" not in texts(o) and any(x[0] == "tex" and "book" in x[1] for x in o), "mapa longe: so o icone, sem nome")
lua.execute("__map.mapAPI.worldToUIX = function(_, x, y) return (x - 20) * 2 end")
print("5) no mundo: colocar onde estou, lista de copias, icone no mapa (desenho, nome, cartao)")

# ---------- 6) janela do jogador --------------------------------------------------------------------
lua.execute(f'NPCZ.CharTalk.open(__me, {{ stamp = {{ id = "{RID}", name = "Irma Celeste" }} }})')
o = frame(TK)
t = texts(o)
check(lua.eval(f"{TK} ~= nil"), "janela de conversa abriu")
check("Ola. Em que posso ajudar?" in t, "texto do trecho inicial")
check(lua.eval(f"#{TK}.choiceButtons") == 3, "tres respostas como botoes")
check(lua.eval(f"{TK}.hasShopTab") is True, "aba da loja (tem ofertas)")
advance(1000)
btn(f"{TK}.choiceButtons[3]")                         # "Me fala do sino"
o = frame(TK)
t = texts(o)
check("O sino caiu na primeira noite." in t and "Ninguem subiu la desde entao." in t, "trecho seguinte, quebrado em paragrafos")
advance(1000)
btn(f"{TK}.choiceButtons[1]")                         # leva a loja e da a marca
o = frame(TK)
check(lua.eval(f"{TK}.tab") == "shop", "a resposta abriu a loja")
check(lua.eval('NPCZ.CharServer.flagsOf("adm", "c1").ouviu_do_sino') is True, "marca dada ao escolher")
t = texts(o)
check(any(x.startswith("Machado") for x in t) and any("falta pagamento" == x for x in t), "oferta e motivo na lista")
check(any(x.startswith("Voce tem: $0") for x in t), "saldo do jogador")
check(not enabled(f"{TK}.buyBtn"), "Negociar desligado sem dinheiro")
lua.execute("for _ = 1, 30 do __me._inv:AddItem('Base.Money') end; for _ = 1, 3 do __me._inv:AddItem('Base.Nails') end")
advance(1000)
lua.execute(f"{TK}:onTab('shop')")
frame(TK)
check(enabled(f"{TK}.buyBtn"), "Negociar ligado com o pagamento")
advance(1000)
btn(f"{TK}.buyBtn")
advance(1000)
o = frame(TK)
axes = lua.eval("(function() local n = 0; for _, it in ipairs(__me._inv.list) do if it._t == 'Base.Axe' then n = n + 1 end end; return n end)()")
check(axes == 1, "negociou: machado no inventario")
check(any("restam 0 para voce" in x for x in texts(o)), "limite por jogador mostrado")
btn(f"{TK}.backBtn")
check(lua.eval(f"{TK}.tab") == "talk", "Voltar a conversa")
advance(1000)
lua.execute(f'NPCZ.CharClient.talk("{RID}")')      # de volta ao comeco da conversa
advance(1000)
btn(f"{TK}.choiceButtons[2]")                         # "Tchau." -> @end
check(lua.eval(f"{TK}") is None, "encerrar fecha a janela")
lua.execute(f'NPCZ.CharTalk.open(__me, {{ stamp = {{ id = "{RID}", name = "Irma Celeste" }} }})')
lua.execute("__me.x = 140")
advance(1000)
frame(TK)
check(lua.eval(f"{TK}") is None, "longe demais: a janela fecha")
lua.execute("__me.x = 100")
print("6) jogador: conversa, respostas, marca, loja, saldo, negociar, limite, encerrar, longe fecha")

# ---------- 6b) guia de iniciantes, janela de outro mod, menu agrupado --------------------------------
lua.execute(f"{W}:setVisible(true)")
btn(f"{W}.newBtn")
labels = [lua.eval(f"__ctx.options[{i}].name") for i in range(1, lua.eval("__ctx.numOptions"))]
check(labels == ["Em branco", "Guia de iniciantes", "Comerciante"], f"Novo oferece os modelos prontos: {labels}")
lua.execute("__ctx.options[2].onSelect()")
advance(1000)
frame(W)
check(lua.eval(f"{W}.draft and {W}.draft.name") == "Guia do Refugio", "modelo guia criado e aberto no editor")
lua.execute(f"{W}.tabs:setActive('talk')")
list_click(f"{W}.nodeList", 1)
check(lua.eval(f"{W}.choiceRows[1].go.options[{W}.choiceRows[1].go.selected].text") == "Abrir: Eventos (presentes)",
      "editor mostra o destino 'Abrir: Eventos (presentes)'")
lua.execute(f"{W}.tabs:setActive('world')")
frame(W)
btn(f"{W}.placeBtn")
advance(1000)
frame(W)
GID = lua.eval(f"{W}.placedList.items[1].rid")
# o mod de eventos (REFZ07_EVE) presente
lua.execute("REFZ07_EVE = { openUI = function() table.insert(__opened, 'eventos') end }")
lua.execute(f'NPCZ.CharTalk.open(__me, {{ stamp = {{ id = "{GID}", name = "Guia do Refugio" }} }})')
o = frame(TK)
check(any("area de iniciantes" in x for x in texts(o)), "o guia fala da area de iniciantes")
check(any(x[0] == "tex" and "gift" in x[1] for x in o), "resposta dos presentes com o icone de presente")
advance(1000)
btn(f"{TK}.choiceButtons[1]")
check(lua.eval(f"{TK}") is None and list(lua.eval("__opened").values()) == ["eventos"], "presentes: a conversa fecha e abre a janela de Eventos")
lua.execute("REFZ07_EVE = nil")
advance(1000)
lua.execute(f'NPCZ.CharTalk.open(__me, {{ stamp = {{ id = "{GID}", name = "Guia do Refugio" }} }})')
advance(1000)
btn(f"{TK}.choiceButtons[1]")
check(any("nao esta disponivel" in t[1] for t in lua.eval("__uiToasts").values()), "sem o mod de eventos: aviso, sem erro")


def menu_for(x, y):
    lua.execute(f"""
      local sq = {{ getX = function() return {x} end, getY = function() return {y} end, getZ = function() return 0 end }}
      __ctx = __mkContext()
      __fire("OnFillWorldObjectContextMenu", 0, __ctx, {{ {{ getSquare = function() return sq end }} }}, false)
    """)
    return [lua.eval(f"__ctx.options[{i}].name") for i in range(1, lua.eval("__ctx.numOptions"))]


top = menu_for(100, 100)
check(len(top) == 2 and top[1] == "NPCZ (admin)", f"staff: um item para o NPC e um para o NPCZ: {top}")
sub = [lua.eval(f"__ctx.options[1].sub.options[{i}].name") for i in range(1, lua.eval("__ctx.options[1].sub.numOptions"))]
check(sub[0].startswith("Falar com") and "Editar personagem" in sub, f"submenu do NPC: falar, editar: {sub}")
adm = [lua.eval(f"__ctx.options[2].sub.options[{i}].name") for i in range(1, lua.eval("__ctx.options[2].sub.numOptions"))]
check(adm == ["Personagens"], f"admin do NPCZ agrupado num item so: {adm}")
top2 = menu_for(100, 100)
check(top2.count("NPCZ (admin)") == 1, "abrir o menu de novo nao duplica o item do NPCZ")
lua.execute("__me.getAccessLevel = function() return nil end; __me.isAccessLevel = function() return false end")
top3 = menu_for(100, 100)
check(len(top3) == 1 and top3[0].startswith("Falar com"), f"jogador: um item so, 'Falar com': {top3}")
lua.execute("__me.getAccessLevel = function() return 'admin' end; __me.isAccessLevel = function(_, l) return l == 'admin' end")
print("6b) guia de iniciantes: modelo pronto, presentes abrem Eventos (sem o mod, aviso); menu: um item por NPC e um 'NPCZ (admin)'")

# ---------- 6c) compra de joias: aba do editor e linha da loja ----------------------------------------
lua.execute('__names["Base.Diamond"] = "Diamante"; __names["Base.Ruby"] = "Rubi"')
lua.execute(f"{W}:setVisible(true)")
list_click(f"{W}.charList", 1)
if lua.eval(f"{W}.selectedId") != "c1":
    lua.execute(f"{W}:load(NPCZ.CharClient.def('c1'))")
lua.execute(f"{W}.tabs:setActive('jewels'); {W}:showTab('jewels')")
advance(1000)
o = frame(W)
check("Desligado: este personagem nao compra joias." in texts(o), "aba Joias desligada por padrao")
check(lua.eval(f"{W}.jewelDiamond:getText()") == "2" and lua.eval(f"{W}.jewelNormal:getText()") == "1", "precos 2 e 1 ja preenchidos")
check(not lua.eval(f"{W}:dirty()"), "abrir a aba Joias nao suja o modelo")
lua.execute(f"{W}.jewelTick:setSelected(1, true)")
advance(1000)
o = frame(W)
check("Com diamante: $2.   Outras: $1." in texts(o) and lua.eval(f"{W}:dirty()") is True, "resumo dos precos e 'nao salvo'")
lua.execute(f"__pick({W}.jewelPay, 'caps')")
advance(1000)
check("O TsT nao esta ativo: a venda fica indisponivel." in texts(frame(W)), "tampinhas sem o TsT: aviso no editor")
lua.execute(f"__pick({W}.jewelPay, 'money')")
btn(f"{W}.saveBtn")
advance(2000)
frame(W)
j = lua.eval('NPCZ.CharServer.get("c1").shop.jewels')
check(j.on is True and j.pay == "money" and j.diamond == 2 and j.normal == 1, "compra de joias salva no servidor")
check(not lua.eval(f"{W}:dirty()"), "depois de salvar: tudo salvo")
lua.execute(f"{W}:setVisible(false)")
lua.execute("__me.x = 100; __me._inv.list = {}")
lua.execute("for _, t in ipairs({ 'Base.Diamond', 'Base.Diamond', 'Base.Ruby' }) do __me._inv:AddItem(t) end")
advance(1000)
lua.execute(f'NPCZ.CharTalk.open(__me, {{ stamp = {{ id = "{RID}", name = "Irma Celeste" }} }})')
advance(1000)
lua.execute(f"{TK}:onTab('shop')")
advance(10)
o = frame(TK)
lua.execute(f"{TK}:update()")
o = frame(TK)
t = texts(o)
check("Vender suas joias: $5" in t, f"linha das joias no topo da loja")
check("com diamante: 2 x $2   -   outras: 1 x $1" in t, "detalhe: quantas e quanto cada")
check(any(x.startswith("Voce entrega 3 joias e recebe $5.") for x in t), "resumo da venda")
check(lua.eval(f"{TK}.buyBtn.title") == "Vender tudo" and enabled(f"{TK}.buyBtn"), "botao vira 'Vender tudo'")
list_click(f"{TK}.list", 2)
lua.execute(f"{TK}:update()")
check(lua.eval(f"{TK}.buyBtn.title") == "Negociar", "numa oferta o botao volta a 'Negociar'")
list_click(f"{TK}.list", 1)
lua.execute(f"{TK}:update()")
jewel_shot = frame(TK)
advance(1000)
btn(f"{TK}.buyBtn")
advance(1000)
lua.execute(f"{TK}:update()")
t = texts(frame(TK))
money = lua.eval("(function() local n = 0; for _, it in ipairs(__me._inv.list) do if it._t == 'Base.Money' then n = n + 1 end end; return n end)()")
check(money == 5, f"vendeu: $5 no inventario ({money})")
check("Vender suas joias" in t and "sem joias" in t and not enabled(f"{TK}.buyBtn"), "sem mais joias: linha desligada")
lua.execute(f"{TK}:close()")
lua.execute("for _, t in ipairs({ 'Base.Diamond', 'Base.Ruby' }) do __me._inv:AddItem(t) end")
print("6c) joias: aba do editor (precos, moeda, salvar), linha 'Vender suas joias', Vender tudo, pagamento")

# ---------- 7) sem o kit ----------------------------------------------------------------------------
lua.execute("""
  local saved = { RZUI = RZUI, t = NPCZ.CharTalk, e = NPCZ.CharEditor, tw = NPCZ_CharTalkWindow, ew = NPCZ_CharEditorWindow }
  RZUI = nil; NPCZ.CharTalk = nil; NPCZ.CharEditor = nil; NPCZ_CharTalkWindow = nil; NPCZ_CharEditorWindow = nil
  package.loaded["NPCZ_41_CharTalkUI"] = nil; package.loaded["NPCZ_42_CharEditorUI"] = nil
  __noKit1 = pcall(require, "NPCZ_41_CharTalkUI")
  __noKit2 = pcall(require, "NPCZ_42_CharEditorUI")
  __noKitClean = NPCZ_CharTalkWindow == nil and NPCZ_CharEditorWindow == nil and NPCZ.CharTalk == nil
  RZUI = saved.RZUI; NPCZ.CharTalk = saved.t; NPCZ.CharEditor = saved.e; NPCZ_CharTalkWindow = saved.tw; NPCZ_CharEditorWindow = saved.ew
""")
check(lua.eval("__noKit1 and __noKit2 and __noKitClean") is True, "sem o kit os arquivos de UI saem sem erro e sem definir nada")
print("7) sem o RZ_UIKit: arquivos de UI saem sem erro")


# ---------- 8) previas ------------------------------------------------------------------------------
def previews(outdir):
    def shot(expr, name, pad=12):
        wx, wy = lua.eval(f"{expr}.x"), lua.eval(f"{expr}.y")
        ww, wh = lua.eval(f"{expr}.width"), lua.eval(f"{expr}.height")
        o = frame(expr)
        K.rasterize(o, name, outdir, crop=(int(wx) - pad, int(wy) - pad, int(wx + ww) + pad, int(wy + wh) + pad), scale=1)

    lua.execute(f"{W}:setVisible(true); {W}:setX(20); {W}:setY(20)")
    for tab, name in (("look", "chars_aparencia"), ("lines", "chars_falas"), ("talk", "chars_dialogo"),
                      ("shop", "chars_loja"), ("jewels", "chars_joias"), ("world", "chars_mundo")):
        lua.execute(f"{W}.tabs:setActive('{tab}')")
        if tab == "talk":
            list_click(f"{W}.nodeList", 1)
        if tab == "shop":
            list_click(f"{W}.offerList", 1)
        shot(W, name + ".png")
    lua.execute("__map:setX(20); __map:setY(20); __map.width, __map.height = 360, 220")
    lua.execute("__mouse.x, __mouse.y = 181, 161")
    shot("__map", "chars_mapa.png")
    lua.execute("__mouse.x, __mouse.y = -1000, -1000")
    lua.execute(f"{W}:close()")
    lua.execute(f'NPCZ.CharTalk.open(__me, {{ stamp = {{ id = "{RID}", name = "Irma Celeste" }} }})')
    lua.execute(f"{TK}:setX(40); {TK}:setY(20)")
    advance(1000)
    shot(TK, "chars_conversa.png")
    advance(1000)
    lua.execute(f"{TK}:onTab('shop')")
    shot(TK, "chars_conversa_loja.png")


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
    print("\nTodos os testes dos personagens passaram.")


if __name__ == "__main__":
    main()
