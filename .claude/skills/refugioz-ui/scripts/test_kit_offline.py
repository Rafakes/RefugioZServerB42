#!/usr/bin/env python3
"""Teste offline do RZ_UIKit, sem abrir o jogo.

Roda o Lua do kit (Lua embutido via `lupa`) sobre um motor de UI SIMULADO (ISUIElement/ISPanel/
ISButton/ISCollapsableWindow minimos, mouse, tempo, PZAPI.ModOptions) e confere:
  1) particao de pixels de D.fill/D.outline (sem sobreposicao nem buraco);
  2) icones: todo nome de Icons.names tem PNG 16 e 24, e nao sobra PNG sem nome;
  3) truncamento UTF-8 nao parte caractere;
  4) janela de demonstracao: abas, botoes, lista virtual (500 itens -> poucas linhas desenhadas,
     roda, clique, arrastar barra), toasts (empilhar, posicao, expirar, fechar), opcoes;
  5) gera previas PNG (texto aproximado; alturas de fonte do PZ sao estimativas).

Requisitos:  pip install lupa pillow
Uso:         python test_kit_offline.py [--out DIR]
Saida:       codigo 1 se algum teste falhar; grava previas em DIR.

Rode sempre que mexer em qualquer arquivo de RZUI/ ou nas texturas. NAO substitui o teste no
jogo (stencil real, fonte real, joypad, split-screen, escala de fonte, posicao dos moodles).
"""
import argparse
import pathlib
import sys
import tempfile

try:
    import lupa
except ImportError:
    sys.exit("falta o pacote lupa: pip install lupa pillow")
from PIL import Image, ImageChops, ImageDraw, ImageFont

REPO = pathlib.Path(__file__).resolve().parents[4]
MOD = REPO / "Contents" / "mods" / "RZ_UIKit" / "42"
CLIENT = MOD / "media" / "lua" / "client"
SCREEN_W, SCREEN_H = 1280, 720

FONT_H = {1: 14, 2: 20, 3: 12}   # Small, Medium, NewSmall (estimativa)
FONT_W = {1: 7, 2: 9, 3: 6}      # largura media por caractere (estimativa)

ops = []
failures = []


def rec(*a):
    ops.append(a)


def check(cond, msg):
    if not cond:
        failures.append(msg)
        print("FALHA:", msg)


lua = lupa.LuaRuntime(unpack_returned_tuples=True)
G = lua.globals()
G.__rec = rec
G.__font_h = lambda f: FONT_H[int(f)]
G.__font_w = lambda f: FONT_W[int(f)]
G.__tex_exists = lambda path: (MOD / path).exists()

lua.execute(f"""
package.path = "{CLIENT.as_posix()}/?.lua;" .. package.path
UIFont = {{ Small = 1, Medium = 2, NewSmall = 3 }}
Keyboard = {{ KEY_F8 = 66 }}
__now = 1000000
__mouse = {{ x = -1000, y = -1000 }}
__moodle_x = nil
__ticks = {{}}
Events = {{ OnKeyPressed = {{ Add = function() end }}, OnTick = {{ Add = function(f) table.insert(__ticks, f) end }} }}
function getDebug() return false end
function getTimestampMs() return __now end
function getText(k) return k end
function getCore() return {{ getScreenWidth = function() return {SCREEN_W} end, getScreenHeight = function() return {SCREEN_H} end }} end
UIManager = {{ getMoodleUI = function(n)
  if __moodle_x then return {{ getX = function() return __moodle_x end }} end
  return nil
end }}
function getTextManager()
  return {{
    getFontHeight = function(self, f) return __font_h(f) end,
    MeasureStringX = function(self, f, s) return (utf8.len(s) or #s) * __font_w(f) end,
  }}
end
function getTexture(path)
  if __tex_exists(path) then return {{ path = path }} end
  return nil
end

-- PZAPI.ModOptions minimo (mesma forma do vanilla)
PZAPI = {{ ModOptions = {{ Dict = {{}}, Data = {{}} }} }}
local Options = {{}}
Options.__index = Options
function PZAPI.ModOptions:create(id, name)
  local o = setmetatable({{ data = {{}}, dict = {{}}, modOptionsID = id, name = name }}, Options)
  PZAPI.ModOptions.Dict[id] = o
  table.insert(PZAPI.ModOptions.Data, o)   -- ordem das secoes na aba Mods
  return o
end
function PZAPI.ModOptions:getOptions(id) return PZAPI.ModOptions.Dict[id] end
function Options:getOption(id) return self.dict[id] end
function Options:addTickBox(id, name, value, tip)
  local opt = {{ type = "tickbox", id = id, name = name, value = value }}
  opt.getValue = function(self) return self.value end
  opt.setValue = function(self, v) self.value = v end
  table.insert(self.data, opt); self.dict[id] = opt
  return opt
end
function Options:addSlider(id, name, min, max, step, value, tip)
  local opt = {{ type = "slider", id = id, name = name, min = min, max = max, step = step, value = value }}
  opt.getValue = function(self) return self.value end
  opt.setValue = function(self, v) self.value = v end
  table.insert(self.data, opt); self.dict[id] = opt
  return opt
end
function Options:addDescription(text) table.insert(self.data, {{ type = "description", text = getText(text) }}) end
function Options:addTitle(name) table.insert(self.data, {{ type = "title", name = name }}) end

-- Motor de UI simulado ------------------------------------------------------------------------
local function derive(base, name)
  local c = {{ Type = name }}
  c.__index = c
  setmetatable(c, base)
  return c
end

ISUIElement = {{}}
ISUIElement.__index = ISUIElement
function ISUIElement:derive(name) return derive(self, name) end
function ISUIElement:new(x, y, w, h)
  local o = {{ x = x, y = y, width = w, height = h, children = {{}}, visible = true,
             isCollapsed = false, clearStentil = true }}
  setmetatable(o, self); self.__index = self
  return o
end
function ISUIElement:initialise() end
function ISUIElement:createChildren() end
function ISUIElement:prerender() end
function ISUIElement:render() end
function ISUIElement:instantiate()
  if not self.__built then
    self.__built = true
    if self.createChildren then self:createChildren() end
  end
end
function ISUIElement:addToUIManager() self.removed = false; self:instantiate() end
function ISUIElement:removeFromUIManager() self.removed = true end
-- vanilla ISUIElement.lua:1451: addChild instancia o filho (e isso roda o createChildren dele)
function ISUIElement:addChild(c) c.parent = self; table.insert(self.children, c); c:instantiate() end
function ISUIElement:setVisible(v) self.visible = v end
function ISUIElement:getIsVisible() return self.visible end
function ISUIElement:bringToTop() end
function ISUIElement:setAlwaysOnTop() end
function ISUIElement:getX() return self.x end
function ISUIElement:getY() return self.y end
function ISUIElement:setX(v) self.x = v end
function ISUIElement:setY(v) self.y = v end
function ISUIElement:setWidth(v) self.width = v end
function ISUIElement:setHeight(v) self.height = v end
function ISUIElement:getWidth() return self.width end
function ISUIElement:getHeight() return self.height end
function ISUIElement:absX() return (self.parent and self.parent:absX() or 0) + self.x end
function ISUIElement:absY() return (self.parent and self.parent:absY() or 0) + self.y end
function ISUIElement:getAbsoluteX() return self:absX() end
function ISUIElement:getAbsoluteY() return self:absY() end
function ISUIElement:getMouseX() return __mouse.x - self:absX() end
function ISUIElement:getMouseY() return __mouse.y - self:absY() end
function ISUIElement:isMouseOver()
  local mx, my = self:getMouseX(), self:getMouseY()
  return mx >= 0 and my >= 0 and mx < self.width and my < self.height
end
function ISUIElement:update() end
function ISUIElement:setStencilRect(x, y, w, h) __rec("clip", self:absX() + x, self:absY() + y, w, h) end
function ISUIElement:clearStencilRect() __rec("unclip") end
function ISUIElement:drawRect(x, y, w, h, a, r, g, b) __rec("rect", self:absX() + x, self:absY() + y, w, h, a, r, g, b) end
function ISUIElement:drawRectBorder(x, y, w, h, a, r, g, b) __rec("border", self:absX() + x, self:absY() + y, w, h, a, r, g, b) end
function ISUIElement:drawTextureScaled(t, x, y, w, h, a, r, g, b) __rec("tex", t.path, self:absX() + x, self:absY() + y, w, h, a, r, g, b) end
function ISUIElement:drawRectStatic(x, y, w, h, a, r, g, b) __rec("rect", self:absX() + x, self:absY() + y, w, h, a, r, g, b) end
function ISUIElement:drawRectBorderStatic(x, y, w, h, a, r, g, b) __rec("border", self:absX() + x, self:absY() + y, w, h, a, r, g, b) end
function ISUIElement:drawTextureScaledStatic(t, x, y, w, h, a, r, g, b) __rec("tex", t.path, self:absX() + x, self:absY() + y, w, h, a, r, g, b) end
function ISUIElement:drawText(s, x, y, r, g, b, a, f) __rec("text", s, self:absX() + x, self:absY() + y, r, g, b, a, f, "l") end
function ISUIElement:drawTextCentre(s, x, y, r, g, b, a, f) __rec("text", s, self:absX() + x, self:absY() + y, r, g, b, a, f, "c") end
function ISUIElement:drawTextRight(s, x, y, r, g, b, a, f) __rec("text", s, self:absX() + x, self:absY() + y, r, g, b, a, f, "r") end

ISPanel = derive(ISUIElement, "ISPanel")
ISPanel.__index = ISPanel
function ISPanel:new(x, y, w, h)
  local o = ISUIElement.new(self, x, y, w, h)
  o.background = true
  o.backgroundColor = {{ r = 0, g = 0, b = 0, a = 0.8 }}
  o.borderColor = {{ r = 0.4, g = 0.4, b = 0.4, a = 1 }}
  return o
end
package.loaded["ISUI/ISPanel"] = true

ISButton = derive(ISPanel, "ISButton")
ISButton.__index = ISButton
function ISButton:new(x, y, w, h, title, target, onclick)
  local o = ISPanel.new(self, x, y, w, h)
  o.title = title; o.target = target; o.onclick = onclick; o.enable = true
  o.mouseOver = false; o.pressed = false; o.onClickArgs = {{}}; o.font = UIFont.Small
  o.joypadFocused = false
  return o
end
function ISButton:updateTooltip() end
function ISButton:setEnable(b) self.enable = b end
function ISButton:onMouseMove() self.mouseOver = self:isMouseOver() end
function ISButton:onMouseMoveOutside() self.mouseOver = false end
function ISButton:onMouseDown() self.pressed = true; return true end
function ISButton:onMouseUp()
  local p = self.pressed
  self.pressed = false
  if p and self.enable and self.onclick then self.onclick(self.target, self) end
end
function ISButton:onMouseUpOutside() self.pressed = false end
function ISButton:setImage(i) self.image = i end
package.loaded["ISUI/ISButton"] = true

ISCollapsableWindow = derive(ISPanel, "ISCollapsableWindow")
ISCollapsableWindow.__index = ISCollapsableWindow
function ISCollapsableWindow:new(x, y, w, h)
  local o = ISPanel.new(self, x, y, w, h)
  o.resizable = true; o.drawFrame = true; o.pin = true
  return o
end
function ISCollapsableWindow:titleBarHeight() return 16 end
function ISCollapsableWindow:createChildren()
  local th = self:titleBarHeight()
  local function btn(x) local b = ISButton:new(x, 1, th - 2, th - 2, "", self, function() end); self:addChild(b); return b end
  self.closeButton = btn(1); self.infoButton = btn(20); self.pinButton = btn(self.width - 20)
  self.collapseButton = btn(self.width - 20)
  self.pinButton:setVisible(false); self.infoButton:setVisible(false)
end
function ISCollapsableWindow:onMouseDown() self.moving = true; return true end
package.loaded["ISUI/ISCollapsableWindow"] = true

-- Entrega de eventos e quadro --------------------------------------------------------------------
function __hit(el, gx, gy)
  if not el.visible then return nil end
  local lx, ly = gx - el:absX(), gy - el:absY()
  if lx < 0 or ly < 0 or lx >= el.width or ly >= el.height then return nil end
  for i = #el.children, 1, -1 do
    local h = __hit(el.children[i], gx, gy)
    if h then return h end
  end
  return el
end
function __frame(el)
  if not el.visible then return end
  if el.update then el:update() end
  if el.prerender then el:prerender() end
  for _, c in ipairs(el.children) do __frame(c) end
  if el.render then el:render() end
end
function __mousemove(roots, gx, gy)
  __mouse.x, __mouse.y = gx, gy
  local function walk(el)
    if not el.visible then return end
    if el:isMouseOver() then
      if el.onMouseMove then el:onMouseMove(0, 0) end
    else
      if el.onMouseMoveOutside then el:onMouseMoveOutside(0, 0) end
    end
    for _, c in ipairs(el.children) do walk(c) end
  end
  for _, r in ipairs(roots) do walk(r) end
end
""")

lua.execute('require "RZUI/Demo"')
lua.execute('require "RZUI/Art"')
print("Lua do kit carregou sem erro (Tokens, Textures, Draw, Icons, Window, Button, TabBar, List, Toast, Options, Demo, Art).")


# ---------- helpers de ops ---------------------------------------------------------------------
def frame(roots_lua):
    ops.clear()
    for r in roots_lua:
        lua.globals().__frame(r)
    return list(ops)


def roots():
    """Janela de demo + toasts vivos, na ordem de desenho."""
    out = [lua.eval("RZUI_Demo.instance")]
    toasts = lua.eval("RZUI.Toast.list")
    for i in range(1, len(toasts) + 1):
        out.append(toasts[i])
    return out


def lua_calc(expr):
    return lua.eval(expr)


# ---------- 1) particao de pixels ----------------------------------------------------------------
def coverage(w, h, call):
    ops.clear()
    lua.execute(call)
    cnt = [[0] * w for _ in range(h)]
    for o in ops:
        if o[0] == "rect":
            _, x, y, ww, hh = o[:5]
        elif o[0] == "tex":
            _, _, x, y, ww, hh = o[:6]
        elif o[0] == "border":
            _, x, y, ww, hh = o[:5]
        else:
            continue
        for yy in range(int(y), int(y + hh)):
            for xx in range(int(x), int(x + ww)):
                if not (0 <= xx < w and 0 <= yy < h):
                    continue
                if o[0] == "border" and not (xx in (x, x + ww - 1) or yy in (y, y + hh - 1)):
                    continue
                cnt[yy][xx] += 1
    return cnt


def check_partition():
    shapes = ("window", "top8", "bot8", "card", "btn", "chip")
    sizes = ((200, 60), (64, 32), (28, 28), (16, 10), (9, 9), (5, 40), (3, 3))
    for shape in shapes:
        for (w, h) in sizes:
            pre = f"local u = ISPanel:new(0,0,{w},{h});"
            flat = [v for row in coverage(w, h, pre + f"RZUI.Draw.fill(u,0,0,{w},{h},'{shape}','card')") for v in row]
            check(max(flat) <= 1, f"fill sobrepoe: {shape} {w}x{h}")
            check(not (min(flat) < 1 and min(w, h) >= 8), f"fill com buraco: {shape} {w}x{h}")
            flat = [v for row in coverage(w, h, pre + f"RZUI.Draw.outline(u,0,0,{w},{h},'{shape}','border')") for v in row]
            check(max(flat) <= 1, f"outline sobrepoe: {shape} {w}x{h}")
    print("1) particao de pixels verificada (6 formas x 7 tamanhos)")


# ---------- 2) icones ----------------------------------------------------------------------------
def check_icons():
    names = [lua.eval("RZUI.Icons.names")[i] for i in range(1, len(lua.eval("RZUI.Icons.names")) + 1)]
    folder = MOD / "media" / "ui" / "RZUI" / "icons"
    for n in names:
        for s in (16, 24):
            check((folder / f"{n}_{s}.png").exists(), f"icone sem PNG: {n}_{s}")
    on_disk = {p.name.rsplit("_", 1)[0] for p in folder.glob("*.png")}
    check(on_disk == set(names), f"PNGs sem nome em Icons.names: {sorted(on_disk - set(names))}; "
                                 f"nomes sem PNG: {sorted(set(names) - on_disk)}")
    check(lua.eval('RZUI.Icons.draw(ISPanel:new(0,0,10,10), "nao_existe", 0, 0, 16, "text")') is False,
          "icone inexistente deveria devolver false")
    print(f"2) icones: {len(names)} nomes com PNG 16 e 24")


def check_art():
    from PIL import Image as _Img
    names = [lua.eval("RZUI.Art.names")[i] for i in range(1, len(lua.eval("RZUI.Art.names")) + 1)]
    folder = MOD / "media" / "ui" / "RZUI" / "art"
    for n in names:
        p = folder / f"{n}.png"
        check(p.exists(), f"ilustracao sem PNG: {n}")
        if p.exists():
            want = (1024, 256) if n.startswith("banners/") else (128, 256) if n.startswith("backgrounds/") else (128, 128)
            check(_Img.open(p).size == want, f"{n}: tamanho {_Img.open(p).size}, esperado {want}")
    on_disk = {p.relative_to(folder).with_suffix("").as_posix() for p in folder.rglob("*.png")}
    check(on_disk == set(names), f"PNGs sem nome em Art.names: {sorted(on_disk - set(names))}; "
                                 f"nomes sem PNG: {sorted(set(names) - on_disk)}")
    for item, art in lua.eval("RZUI.Art.items").items():
        check(art in names, f"Art.items[{item}] aponta para ilustracao inexistente: {art}")
    check(lua.eval('RZUI.Art.forVoucher(100)') == "rewards/voucher_100"
          and lua.eval('RZUI.Art.forVoucher(250)') == "rewards/voucher_200"
          and lua.eval('RZUI.Art.forVoucher(50, true)') == "rewards/voucher_300", "forVoucher errado")
    check(lua.eval('RZUI.Art.draw(ISPanel:new(0,0,10,10), "rewards/nao_existe", 0, 0, 16)') is False,
          "ilustracao inexistente deveria devolver false")
    print(f"2b) ilustracoes: {len(names)} nomes com PNG no tamanho certo")


# ---------- 3) truncamento UTF-8 -----------------------------------------------------------------
def check_truncate():
    for w in range(10, 200, 7):
        res = lua.eval(f'RZUI.Draw.truncate("Ação de configuração avançada ñ", {w}, "body")')
        ok = lua.eval(f'utf8.len("{res}") ~= nil') if '"' not in res else True
        check(ok, f"truncate gerou UTF-8 invalido com largura {w}: {res!r}")
    check(lua.eval('RZUI.Draw.truncate("curto", 500, "body")') == "curto", "truncate alterou texto que cabe")
    print("3) truncate UTF-8 ok")


# ---------- 4) janela de demonstracao ------------------------------------------------------------
def click(gx, gy):
    lua.execute(f"""
      local d = RZUI_Demo.instance
      __mousemove({{d}}, {gx}, {gy})
      local h = __hit(d, {gx}, {gy})
      if h and h.onMouseDown then h:onMouseDown({gx} - h:absX(), {gy} - h:absY()) end
      if h and h.onMouseUp then h:onMouseUp({gx} - h:absX(), {gy} - h:absY()) end
    """)


def check_demo():
    d = lua.eval("RZUI.openDemo()")
    check(d is not None, "RZUI.openDemo() nao criou a janela")
    x0, y0 = lua.eval("RZUI_Demo.instance.x"), lua.eval("RZUI_Demo.instance.y")

    ops1 = frame(roots())
    check(len(ops1) > 50, "aba Componentes desenhou poucas operacoes")
    check(lua.eval("RZUI_Demo.instance.list:getIsVisible()") is False, "lista visivel na aba Componentes")

    # abas: clicar em "Lista" (segunda aba)
    cells = lua.eval("RZUI_Demo.instance.tabBar.cells")
    c2 = cells[2]
    tx = int(x0 + lua.eval("RZUI_Demo.instance.tabBar.x") + c2["x"] + c2["w"] / 2)
    ty = int(y0 + lua.eval("RZUI_Demo.instance.tabBar.y") + 10)
    click(tx, ty)
    check(lua.eval("RZUI_Demo.instance.tab") == "lista", "clique na aba Lista nao trocou a aba")
    check(lua.eval("RZUI_Demo.instance.list:getIsVisible()") is True, "lista deveria aparecer na aba Lista")
    check(lua.eval("RZUI_Demo.instance.compWidgets[1]:getIsVisible()") is False, "botoes deveriam sumir na aba Lista")

    # lista virtual: 500 itens, poucas linhas desenhadas
    ops2 = frame(roots())
    count = lua.eval("RZUI_Demo.instance.list.count")
    vis = lua.eval("RZUI_Demo.instance.list.visibleCount")
    check(count == 500 and 5 <= vis <= 30, f"lista virtual: {count} itens, {vis} linhas desenhadas")
    check(len(ops2) < 700, f"aba Lista gerou {len(ops2)} operacoes (esperado < 700)")

    # roda do mouse
    s0 = lua.eval("RZUI_Demo.instance.list.scroll")
    lua.execute("RZUI_Demo.instance.list:onMouseWheel(3)")
    s1 = lua.eval("RZUI_Demo.instance.list.scroll")
    check(s1 > s0, "roda do mouse nao rolou a lista")
    lua.execute("RZUI_Demo.instance.list:onMouseWheel(-100)")
    check(lua.eval("RZUI_Demo.instance.list.scroll") == 0, "scroll nao limita em 0")
    lua.execute("RZUI_Demo.instance.list:onMouseWheel(100000)")
    mx = lua.eval("RZUI_Demo.instance.list:maxScroll()")
    check(lua.eval("RZUI_Demo.instance.list.scroll") == mx, "scroll nao limita no maximo")
    frame(roots())
    check(lua.eval("RZUI_Demo.instance.list.visibleCount") <= 30, "fim da lista desenhou linhas demais")

    # clique em linha: seleciona e dispara toast
    lua.execute("RZUI_Demo.instance.list:setScroll(0)")
    lx = int(x0 + lua.eval("RZUI_Demo.instance.list.x") + 40)
    ly = int(y0 + lua.eval("RZUI_Demo.instance.list.y") + 24 * 5 + 5)   # 6a linha
    before = len(lua.eval("RZUI.Toast.list"))
    click(lx, ly)
    check(lua.eval("RZUI_Demo.instance.list.selected") == 6, "clique nao selecionou a 6a linha")
    check(len(lua.eval("RZUI.Toast.list")) == before + 1, "selecionar linha deveria mostrar um toast")

    # arrastar a barra de rolagem
    lst_x = x0 + lua.eval("RZUI_Demo.instance.list.x")
    lst_y = y0 + lua.eval("RZUI_Demo.instance.list.y")
    lst_w = lua.eval("RZUI_Demo.instance.list.width")
    bar_x = int(lst_x + lst_w - 5)
    lua.execute("RZUI_Demo.instance.list:setScroll(0)")
    lua.execute(f"__mousemove({{RZUI_Demo.instance}}, {bar_x}, {int(lst_y + 8)})")
    lua.execute(f"RZUI_Demo.instance.list:onMouseDown({bar_x - lst_x}, 8)")
    check(lua.eval("RZUI_Demo.instance.list.drag ~= nil"), "mouse down no polegar nao iniciou arraste")
    lua.execute(f"__mousemove({{RZUI_Demo.instance}}, {bar_x}, {int(lst_y + 150)})")
    check(lua.eval("RZUI_Demo.instance.list.scroll") > 0, "arrastar polegar nao rolou a lista")
    lua.execute("RZUI_Demo.instance.list:onMouseUpOutside(0, 0)")
    check(lua.eval("RZUI_Demo.instance.list.drag == nil"), "soltar nao encerrou o arraste")

    print(f"4) demo: abas, lista virtual ({vis} de {count} linhas por quadro), roda, clique e arraste ok")


# ---------- 5) botoes ----------------------------------------------------------------------------
def check_buttons():
    lua.execute('''
      __b = RZUI.Button:new(10, 10, 112, 28, "Salvar", nil, function() __clicked = true end, { kind = "primary", icon = "check" })
      __b.parent = ISPanel:new(0, 0, 400, 300)
    ''')
    ops.clear(); lua.execute("__b:prerender(); __b:render()")
    acc = lua.eval("RZUI.T.color.accent")
    tinted = [o for o in ops if o[0] in ("rect", "tex") and abs(o[-3] - acc["r"]) < 1e-6 and abs(o[-2] - acc["g"]) < 1e-6]
    check(len(tinted) > 0, "botao primario nao desenhou o contorno com a cor accent")
    # corpo nunca vermelho: nenhum fill do botao usa accent com area grande
    big_red = [o for o in tinted if o[0] == "rect" and o[3] > 6 and o[4] > 6]
    check(not big_red, "botao primario tem PREENCHIMENTO vermelho (regra do vermelho)")
    lua.execute("__b.enable = false")
    ops.clear(); lua.execute("__b:prerender(); __b:render()")
    check(any(o[0] == "text" for o in ops), "botao desabilitado nao desenhou o texto")
    # botao so de icone MENOR que icone + margens (barra de janela vanilla: 14 px): o icone fica DENTRO do botao
    for size in (14, 16, 20, 28):
        lua.execute(f'''
          __s = RZUI.Button:new(30, 10, {size}, {size}, "", nil, function() end, {{ icon = "close", kind = "ghost" }})
          __s.parent = ISPanel:new(0, 0, 200, 100)
        ''')
        ops.clear(); lua.execute("__s:prerender(); __s:render()")
        icons = [o for o in ops if o[0] == "tex" and "/icons/" in o[1]]
        check(len(icons) == 1, f"botao de icone {size}px deveria desenhar 1 icone, desenhou {len(icons)}")
        if icons:
            _, _, ix, iy, iw, ih = icons[0][:6]
            inside = ix >= 30 and iy >= 10 and ix + iw <= 30 + size and iy + ih <= 10 + size
            check(inside, f"icone fora do botao {size}px: icone em ({ix},{iy}) {iw}x{ih}, botao em (30,10) {size}x{size}")
            check(abs((ix + iw / 2) - (30 + size / 2)) <= 1 and abs((iy + ih / 2) - (10 + size / 2)) <= 1,
                  f"icone nao esta centrado no botao {size}px")
    print("5) botoes: contorno vermelho so no primario, corpo neutro; icone sempre dentro e centrado do botao (14 a 28 px)")


# ---------- 6) toasts ----------------------------------------------------------------------------
def check_toasts():
    lua.execute("for i = #RZUI.Toast.list, 1, -1 do RZUI.Toast.remove(RZUI.Toast.list[i]) end")
    for i in range(7):
        lua.execute(f'RZUI.Toast.show("Mensagem de teste numero {i} com texto um pouco mais longo para quebrar linha", "warn")')
    toasts = lua.eval("RZUI.Toast.list")
    n = len(toasts)
    check(n == 5, f"pilha de toasts deveria limitar em 5, ficou {n}")
    ys = [toasts[i]["y"] for i in range(1, n + 1)]
    check(ys == sorted(ys) and len(set(ys)) == n, "toasts nao empilham para baixo")
    rights = [toasts[i]["x"] + toasts[i]["width"] for i in range(1, n + 1)]
    check(all(r <= SCREEN_W - 16 for r in rights), "toast ultrapassa a margem direita")
    # coluna de moodles a esquerda empurra os toasts
    lua.execute("__moodle_x = 1200; RZUI.Toast.relayout()")
    r2 = lua.eval("RZUI.Toast.list[1].x + RZUI.Toast.list[1].width")
    check(r2 <= 1200, "toast nao respeitou a coluna de moodles")
    lua.execute("__moodle_x = nil; RZUI.Toast.relayout()")
    # clicar fecha
    lua.execute("RZUI.Toast.list[1]:onMouseDown(1, 1); RZUI.Toast.list[1]:update()")
    check(len(lua.eval("RZUI.Toast.list")) == 4, "clicar no toast nao o fechou")
    # expira com o tempo
    lua.execute("__now = __now + 6000; for i = #RZUI.Toast.list, 1, -1 do RZUI.Toast.list[i]:update() end")
    check(len(lua.eval("RZUI.Toast.list")) == 0, "toasts nao expiraram apos 6 s")
    print("6) toasts: limite 5, pilha, margem/moodles, clique e expiracao ok")


# ---------- 7) opcoes ----------------------------------------------------------------------------
def check_options():
    check(lua.eval('RZUI.Options.enabled("toasts")') is True, "opcao toasts deveria nascer ligada")
    lua.execute('PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("toasts").value = false')
    check(lua.eval('RZUI.Options.enabled("toasts")') is False, "opcao desligada nao foi lida ao vivo")
    lua.execute('RZUI.Toast.show("nao deve aparecer", "info")')
    check(len(lua.eval("RZUI.Toast.list")) == 0, "toast apareceu com a opcao desligada")
    lua.execute('__fired = nil; RZUI.Options.onToggled("toasts", function(on) __fired = on end)')
    lua.execute('PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("toasts").value = true')
    lua.execute("for _ = 1, 31 do for _, f in ipairs(__ticks) do f() end end")
    check(lua.eval("__fired") is True, "onToggled nao foi avisado da mudanca")
    print("7) opcoes: leitura ao vivo, toast respeita a opcao, onToggled avisa")


# ---------- 8) TabBar estreita -------------------------------------------------------------------
def check_tabbar_narrow():
    lua.execute('''
      __tb = RZUI.TabBar:new(0, 0, 150)
      __tb:setTabs({ { id = "a", label = "Componentes muito longos", icon = "gear" },
                     { id = "b", label = "Lista" }, { id = "c", label = "Icones", badge = 120 } })
      __tb:relayout()
    ''')
    cells = lua.eval("__tb.cells")
    last = cells[3]
    check(last["x"] + last["w"] <= 150 + 12, "abas estreitas passam muito da largura da barra")
    ops.clear(); lua.execute("__tb:prerender()")
    check(any(o[0] == "text" and o[1] == "99+" for o in ops), "badge > 99 deveria mostrar 99+")
    print("8) TabBar: encolhe em largura curta, badge 99+ ok")


# ---------- previas ------------------------------------------------------------------------------
tex_cache = {}


def tex_img(path):
    if path not in tex_cache:
        tex_cache[path] = Image.open(MOD / path).convert("RGBA")
    return tex_cache[path]


def rasterize(op_list, name, outdir, crop=None, scale=2):
    canvas = Image.new("RGBA", (SCREEN_W, SCREEN_H), (58, 66, 58, 255))
    try:
        fonts = {1: ImageFont.truetype("arial.ttf", 13), 2: ImageFont.truetype("arialbd.ttf", 16),
                 3: ImageFont.truetype("arial.ttf", 11)}
    except OSError:
        fonts = {1: ImageFont.load_default(), 2: ImageFont.load_default(), 3: ImageFont.load_default()}
    clip = None
    for o in op_list:
        kind = o[0]
        if kind == "clip":
            clip = (int(o[1]), int(o[2]), int(o[1] + o[3]), int(o[2] + o[4]))
            continue
        if kind == "unclip":
            clip = None
            continue
        layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
        if kind == "rect":
            _, x, y, w, h, a, r, g, b = o
            ImageDraw.Draw(layer).rectangle((x, y, x + w - 1, y + h - 1),
                                            fill=(round(r * 255), round(g * 255), round(b * 255), round(a * 255)))
        elif kind == "border":
            _, x, y, w, h, a, r, g, b = o
            ImageDraw.Draw(layer).rectangle((x, y, x + w - 1, y + h - 1),
                                            outline=(round(r * 255), round(g * 255), round(b * 255), round(a * 255)))
        elif kind == "tex":
            _, path, x, y, w, h, a, r, g, b = o
            t = tex_img(path).resize((max(1, int(w)), max(1, int(h))), Image.BILINEAR)
            alpha = t.getchannel("A").point(lambda v: round(v * a))
            tint = Image.new("RGB", t.size, (round(r * 255), round(g * 255), round(b * 255)))
            solid = ImageChops.multiply(t.convert("RGB"), tint).convert("RGBA")   # cor da textura x tinta
            solid.putalpha(alpha)
            layer.paste(solid, (int(x), int(y)))
        elif kind == "text":
            _, s, x, y, r, g, b, a, f, al = o
            d = ImageDraw.Draw(layer)
            tw = d.textlength(s, font=fonts[int(f)])
            tx = x - (tw / 2 if al == "c" else tw if al == "r" else 0)
            d.text((tx, y), s, font=fonts[int(f)],
                   fill=(round(r * 255), round(g * 255), round(b * 255), round(a * 255)))
        if clip:
            m = Image.new("L", canvas.size, 0)
            ImageDraw.Draw(m).rectangle((clip[0], clip[1], clip[2] - 1, clip[3] - 1), fill=255)
            layer.putalpha(ImageChops.multiply(layer.getchannel("A"), m))
        canvas = Image.alpha_composite(canvas, layer)
    img = canvas.convert("RGB")
    if crop:
        img = img.crop(crop)
    img = img.resize((img.width * scale, img.height * scale), Image.NEAREST if scale > 1 else Image.LANCZOS)
    img.save(outdir / name)
    print("   previa:", name)


def previews(outdir):
    # estado limpo, tab Componentes, hover no botao Primario, um toast de cada tipo
    lua.execute("for i = #RZUI.Toast.list, 1, -1 do RZUI.Toast.remove(RZUI.Toast.list[i]) end")
    lua.execute('PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("toasts").value = true')
    lua.execute('RZUI_Demo.instance.tabBar:setActive("comp")')
    wx, wy = lua.eval("RZUI_Demo.instance.x"), lua.eval("RZUI_Demo.instance.y")
    win_crop = (int(wx) - 16, int(wy) - 16, int(wx) + 560 + 16, int(wy) + 448 + 16)

    b2x = wx + lua.eval("RZUI_Demo.instance.compWidgets[2].x") + 40
    b2y = wy + lua.eval("RZUI_Demo.instance.compWidgets[2].y") + 10
    lua.execute(f"__mousemove({{RZUI_Demo.instance}}, {int(b2x)}, {int(b2y)})")
    for kind, msg in (("good", "Salvo com sucesso. Seu progresso foi gravado no servidor."),
                      ("warn", "Atencao: o cooldown desta acao termina em 30 segundos."),
                      ("bad", "Acao negada: voce nao tem permissao para fazer isso agora."),
                      ("info", "Aviso informativo: tudo certo por aqui.")):
        lua.execute(f'RZUI.Toast.show("{msg}", "{kind}", 60)')
    lua.execute("__now = __now + 400")   # passa o fade-in (alfa 0 no instante do nascimento)
    rasterize(frame(roots()), "demo_componentes.png", outdir, crop=win_crop)
    rasterize(ops, "demo_tela_cheia.png", outdir, scale=1)

    lua.execute("for i = #RZUI.Toast.list, 1, -1 do RZUI.Toast.remove(RZUI.Toast.list[i]) end")
    lua.execute('RZUI_Demo.instance.tabBar:setActive("lista"); RZUI_Demo.instance.list:setSelected(7, true); '
                'RZUI_Demo.instance.list:setScroll(24 * 3 + 9)')
    ly = wy + lua.eval("RZUI_Demo.instance.list.y") + 24 * 3
    lua.execute(f"__mousemove({{RZUI_Demo.instance}}, {int(wx + 200)}, {int(ly)})")
    rasterize(frame(roots()), "demo_lista.png", outdir, crop=win_crop)

    lua.execute('RZUI_Demo.instance.tabBar:setActive("icons")')
    lua.execute("__mousemove({RZUI_Demo.instance}, -1000, -1000)")
    rasterize(frame(roots()), "demo_icones.png", outdir, crop=win_crop)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    check_partition()
    check_icons()
    check_art()
    check_truncate()
    check_demo()
    check_buttons()
    check_toasts()
    check_options()
    check_tabbar_narrow()
    previews(args.out)
    print(f"imagens em {args.out}")
    if failures:
        print(f"\n{len(failures)} FALHA(S)")
        sys.exit(1)
    print("\nTodos os testes offline passaram.")


if __name__ == "__main__":
    main()
