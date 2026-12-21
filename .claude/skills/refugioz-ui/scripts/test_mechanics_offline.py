#!/usr/bin/env python3
"""Teste offline da skin de MECANICA (RZUI/Skin/Mechanics.lua).

O jogo nao e carregado. ISVehicleMechanics e uma REPLICA das partes que a skin toca (new/createChildren/
initParts/doDrawItem/render/prerender/update/doPartContextMenu e as chamadas de desenho copiadas do
vanilla; check_vanilla_skins.py confere que as linhas existem), sobre o motor simulado de test_kit_offline.

Confere:
  1. paleta de condicao: 0 = ruim, 50 = atencao, 100 = bom (tinge desenho do carro, lista e estado geral);
  2. lista: icone por categoria no cabecalho e por peca na linha, % colorida (sem barra) no lugar do " (45%)", peca
     faltando com "Faltando" + alerta, linhas mais altas, janela mais larga;
  3. cartao do carro arredondado, estado geral com barra, barra de progresso/sucesso/falha arredondada;
  4. layout: faixa de acoes dentro da janela e as listas terminam antes dela;
  5. faixa: acoes vindas do menu de clique direito (icone certo, indisponivel apagado com dica), clicar
     executa a acao do jogo, acao com submenu abre o menu completo, menu do jogador aberto nao e tocado,
     nada fica aberto depois de montar, pausado = sem acoes, joypad = faixa escondida, "Mais..." quando nao cabe;
  6. opcao desligada devolve o vanilla (faixa some, cores voltam); erro forcado nao derruba a janela;
  7. previas PNG.
Requisitos: pip install lupa pillow. Uso: python test_mechanics_offline.py [--out DIR]
"""
import argparse
import pathlib
import sys
import tempfile

import test_kit_offline as K

lua, check, failures = K.lua, K.check, K.failures

lua.execute(r'''
local function derive(base, name) return base:derive(name) end
function table.wipe(t) for k in pairs(t) do t[k] = nil end return t end
function round(n, d) local m = 10 ^ (d or 0); return math.floor(n * m + 0.5) / m end
function getText(k, a) if a ~= nil then return k .. "|" .. tostring(a) end return k end
function getTextOrNull(k) return nil end
function getDebug() return false end
__fontOpt = 3
function getCore()
  local function col(r, g, b) return { getR = function() return r end, getG = function() return g end, getB = function() return b end } end
  return { getScreenWidth = function() return 1280 end, getScreenHeight = function() return 720 end,
           getOptionFontSizeReal = function() return __fontOpt end,
           getGoodHighlitedColor = function() return col(0.3, 1, 0.3) end,
           getBadHighlitedColor = function() return col(1, 0.3, 0.3) end }
end
JoypadState = { players = {} }
__paused = false
UIManager.getSpeedControls = function() return { getCurrentGameSpeed = function() return __paused and 0 or 1 end } end
UIManager.getMillisSinceLastRender = function() return 16 end

-- menu de clique direito simulado (so o que a mecanica e a faixa usam)
ISContextMenu = {}
ISContextMenu.__index = ISContextMenu
function ISContextMenu:getNew() return setmetatable({ options = {}, numOptions = 1, subs = true }, ISContextMenu) end
__ctx = setmetatable({ options = {}, numOptions = 1, visible = false }, ISContextMenu)
ISContextMenu.get = function(pn, x, y)
  __ctx.options = {}; __ctx.numOptions = 1; __ctx.visible = true; __ctx.gets = (__ctx.gets or 0) + 1
  return __ctx
end
function getPlayerContextMenu(pn) return __ctx end
function ISContextMenu:addOption(name, target, onSelect, p1, p2, p3)
  local o = { name = name, target = target, onSelect = onSelect, param1 = p1, param2 = p2, param3 = p3 }
  self.options[self.numOptions] = o; self.numOptions = self.numOptions + 1
  return o
end
function ISContextMenu:addSubMenu(option, sub) option.subOption = sub end
function ISContextMenu:setVisible(v) self.visible = v end
function ISContextMenu:getIsVisible() return self.visible end
function ISContextMenu:isAnyVisible() return self.visible end
function ISContextMenu:hideAndChildren() self.visible = false end
function ISToolTip_new() return { description = "" } end
ISToolTip = { new = function() return { initialise = function() end, setVisible = function() end, description = "" } end }
FixingManager = { getFixes = function() return { isEmpty = function() return true end } end }
VehicleUtils = { getItems = function() return {} end, RequiredKeyNotFound = function() return false end }
Perks = { Mechanics = 1 }
ItemTag = {}

-- funcoes do jogo que as acoes chamam (a faixa compara a referencia da funcao)
__acts = {}
ISVehiclePartMenu = {
  onUninstallPart = function(p, part) table.insert(__acts, { "uninstall", part.id }) end,
  onInflateTire = function(p, part) table.insert(__acts, { "inflate", part.id }) end,
  onDeflateTire = function(p, part) table.insert(__acts, { "deflate", part.id }) end,
  onSmashWindow = function(p, part) table.insert(__acts, { "smash", part.id }) end,
  onOpenCloseWindow = function(p, part, open) table.insert(__acts, { "openclose", part.id }) end,
}

-- o vanilla desenha com Small quando o texto vem sem fonte
local __drawText = ISUIElement.drawText
function ISUIElement:drawText(s, x, y, r, g, b, a, f) return __drawText(self, s, x, y, r, g, b, a, f or UIFont.Small) end
-- listbox
function ISUIElement:removeChild(c) for i, x in ipairs(self.children) do if x == c then table.remove(self.children, i) break end end end
ISScrollingListBox = ISPanel:derive("ISScrollingListBox")
function ISScrollingListBox:new(x, y, w, h)
  local o = ISPanel.new(self, x, y, w, h)
  o.items = {}; o.selected = 0; o.itemheight = 14
  o.vscroll = { getWidth = function() return 16 end, setX = function() end }
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
  return o
end
function ISScrollingListBox:setAnchorLeft() end
function ISScrollingListBox:setAnchorRight() end
function ISScrollingListBox:setAnchorTop() end
function ISScrollingListBox:setAnchorBottom() end
function ISScrollingListBox:clear() self.items = {} end
function ISScrollingListBox:size() return #self.items end
function ISScrollingListBox:addItem(name, item)
  table.insert(self.items, { text = name, item = item, height = self.itemheight, itemindex = #self.items + 1 })
end
function ISScrollingListBox:getRight() return self.x + self.width end
function ISScrollingListBox:getYScroll() return 0 end
function ISScrollingListBox:rowAt() return 1 end
function ISScrollingListBox:prerender()
  local y = 0
  for i, it in ipairs(self.items) do y = self:doDrawItem(y, it, i % 2 == 0) end
end

-- veiculo e pecas simulados
function __part(id, cat, cond, o)
  o = o or {}
  local p = { id = id, cat = cat, cond = cond, item = (not o.missing) and { n = id, getCurrentUsesFloat = function() return o.charge or 1 end } or nil,
              hasInstall = o.install ~= false, window = o.window, air = o.air }
  function p:getId() return self.id end
  function p:getCategory() return self.cat end
  function p:getCondition() return self.cond end
  function p:getInventoryItem() return self.item end
  function p:getTable(n) if n == "install" and self.hasInstall then return {} end return nil end
  function p:getWindow() return self.window end
  function p:getItemType() return { isEmpty = function() return false end } end
  function p:getContainerContentAmount() return o.amount or 0 end
  function p:getContainerCapacity() return o.cap or 100 end
  function p:isContainer() return o.cap ~= nil end
  return p
end
function __vehicle(parts)
  local v = { parts = parts }
  function v:getPartCount() return #self.parts end
  function v:getPartByIndex(i) return self.parts[i + 1] end
  function v:getX() return 0 end
  function v:getY() return 0 end
  return v
end

-- ISVehicleMechanics: replica das partes tocadas pela skin
ISVehicleMechanics = ISCollapsableWindow:derive("ISVehicleMechanics")
package.loaded["Vehicles/ISUI/ISVehicleMechanics"] = true
function ISVehicleMechanics:resizeWidgetHeight() return 12 end
function ISVehicleMechanics:setResizable(r) self.resizable = r end
function ISVehicleMechanics:titleBarHeight() return 16 end
function ISVehicleMechanics:setInfo() end
function ISVehicleMechanics:new(x, y, character, vehicle)
  local o = ISCollapsableWindow.new(self, x, y, 800, 600)
  o.minimumHeight = 600; o.listWidth = 0; o.chr = character; o.playerNum = 0; o.vehicle = vehicle
  o:setResizable(true)
  o.partCatRGB = { r = 1, g = 1, b = 1, a = 1 }; o.partRGB = { r = 0.8, g = 0.8, b = 0.8, a = 1 }
  o.title = "Mecanica"; o.xCarTexOffset = 300; o.flashTimer = 0; o.flashTimerAlpha = 1
  return o
end
function ISVehicleMechanics:getConditionRGB(c) return { r = 0.5, g = 0.5, b = 0.5 } end
function ISVehicleMechanics:createChildren()
  ISCollapsableWindow.createChildren(self)
  -- ISResizeWidget:resize do jogo
  self.resizeWidget = { yonly = true, target = self, resizeFunction = false, setVisible = function() end }
  function self.resizeWidget:resize(dx, dy)
    local t = self.target
    if t.minimumWidth == nil then t.minimumWidth = 0; t.minimumHeight = 0 end
    local w, h = math.max(t.width + (self.yonly and 0 or dx), t.minimumWidth), math.max(t.height + dy, t.minimumHeight)
    if self.resizeFunction then self.resizeFunction(t, w, h) else t:setWidth(w); t:setHeight(h) end
  end
  self.rectY = self:titleBarHeight() + 10
  self.rectHgt = 5 + 20 + 14 * 5 + 14 + 4
  self.progressY = self.rectY + self.rectHgt - 4 - 14
  local rh = self:resizeWidgetHeight()
  local y = self:titleBarHeight() + 10 + self.rectHgt + 10
  self.listbox = ISScrollingListBox:new(self.xCarTexOffset, y, 220, self.height - rh - 10 - y)
  self.listbox.itemheight = 14
  self.listbox.doDrawItem = ISVehicleMechanics.doDrawItem
  self.listbox.parent = self
  self:addChild(self.listbox)
  self.bodyworklist = ISScrollingListBox:new(self.xCarTexOffset + 240, y, 220, self.height - rh - 10 - y)
  self.bodyworklist.itemheight = 14
  self.bodyworklist.doDrawItem = ISVehicleMechanics.doDrawItem
  self.bodyworklist.parent = self
  self:addChild(self.bodyworklist)
  self:initParts()
end
function ISVehicleMechanics:updateLayout()
  self.listbox:setWidth(self.listWidth); self.bodyworklist:setWidth(self.listWidth)
  self.bodyworklist:setX(self.listbox:getRight() + 20)
  self:setWidth(math.max(800, self.xCarTexOffset + self.listWidth + 20 + self.listWidth + 10))
end
function ISVehicleMechanics:prerender() ISCollapsableWindow.prerender(self); self:updateLayout() end
function ISVehicleMechanics:SaveLayout(name, l) l.width = tostring(self.width); l.height = tostring(self.height) end
function ISVehicleMechanics:RestoreLayout(name, l)
  self.resizeWidget:resize(tonumber(l.width) - self.width, tonumber(l.height) - self.height)
end
function ISVehicleMechanics:isMouseOverPart(x, y, part) return x >= 100 and x <= 180 and y > 480 and y <= 555 end
function ISVehicleMechanics:renderCarOverlay() self:drawTextureScaledUniform("base", 10, 0, 1, 1, 1, 1, 1) end
function ISVehicleMechanics:initParts()
  self.listbox:clear(); self.bodyworklist:clear(); self.vehiclePart = {}
  local gc, total = 0, 0
  for i = 1, self.vehicle:getPartCount() do
    local part = self.vehicle:getPartByIndex(i - 1)
    local category = part:getCategory() or "Other"
    local c = self.vehiclePart[category]
    if not c then c = { parts = {}, name = "Cat:" .. category, cat = category }; self.vehiclePart[category] = c end
    table.insert(c.parts, { name = "Peca:" .. part:getId(), part = part })
    gc = gc + part:getCondition(); total = total + 1
  end
  local maxWidth = (800 - self.xCarTexOffset - 10 - 20) / 2
  for i, v in pairs(self.vehiclePart) do
    local list = self.listbox
    if i == "door" or i == "bodywork" or i == "lights" then list = self.bodyworklist end
    list:addItem(v.name, { name = v.name, cat = true })
    for _, k in ipairs(v.parts) do
      list:addItem(k.name, k)
      maxWidth = math.max(maxWidth, 20 + getTextManager():MeasureStringX(UIFont.Small, k.name) + 2
        + getTextManager():MeasureStringX(UIFont.Small, "(100%)") + 16 + 2)
    end
  end
  self.listWidth = maxWidth
  self:updateLayout()
  self.generalCondition = round(gc / total, 2)
  self.generalCondRGB = self:getConditionRGB(self.generalCondition)
  if self.listbox:size() > 1 then self.listbox.selected = 2 end
end
-- doDrawItem: mesmas chamadas de desenho do vanilla (ISVehicleMechanics.lua:856-894)
function ISVehicleMechanics:doDrawItem(y, item, alt)
  if not item.item.cat then
    if item.itemindex == self.selected then
      self:drawRect(0, y, self:getWidth(), item.height, 0.1, 1.0, 1.0, 1.0)
    end
  end
  if item.item.cat then
    self:drawText(item.item.name, 0, y, self.parent.partCatRGB.r, self.parent.partCatRGB.g, self.parent.partCatRGB.b, self.parent.partCatRGB.a, UIFont.Medium)
    y = y + 5
  else
    if not item.item.part:getInventoryItem() and item.item.part:getTable("install") then
      self:drawText(item.item.name, 20, y, getCore():getBadHighlitedColor():getR(), getCore():getBadHighlitedColor():getG(), getCore():getBadHighlitedColor():getB(), 1, UIFont.Small)
    else
      self:drawText(item.item.name, 20, y, self.parent.partRGB.r, self.parent.partRGB.g, self.parent.partRGB.b, self.parent.partRGB.a, UIFont.Small)
      local charge = ""
      if item.item.part:getId() == "Battery" then
        charge = ": " .. 43 .. "% " .. "restante"
        self:drawText(charge, getTextManager():MeasureStringX(UIFont.Small, item.item.name) + 20, y, 0.8, 0.8, 0.8, 1, UIFont.Small)
      end
      local condition = item.item.part:getCondition()
      local condRGB = self.parent:getConditionRGB(condition)
      self:drawText(" (" .. condition .. "%)", getTextManager():MeasureStringX(UIFont.Small, item.item.name) + getTextManager():MeasureStringX(UIFont.Small, charge) + 22, y, condRGB.r, condRGB.g, condRGB.b, self.parent.partRGB.a, UIFont.Small)
    end
  end
  return y + self.itemheight
end
function ISVehicleMechanics:drawProgressBar(x, y, w, h, f, fg)
  self:drawRect(x, y, w, h, 0.5, 0.2, 0.2, 0.2); self:drawRect(x, y, w * f, h, fg.a, fg.r, fg.g, fg.b)
end
function ISVehicleMechanics:prerender()
  self:drawRect(0, 0, self.width, self.height, 0.94, 0.1, 0.1, 0.12)
  self:updateLayout()
end
function ISVehicleMechanics:render()
  if self.isCollapsed then return end
  local x, y = self.xCarTexOffset, self.rectY
  local rectWidth = self:getWidth() - self.xCarTexOffset - 10
  self:drawRectBorder(x, y, rectWidth, self.rectHgt, 1, 0.4, 0.4, 0.4)
  x = x + 5; y = y + 5
  self:drawTextCentre("Mercury Topaz '94", x + rectWidth / 2, y, self.partCatRGB.r, self.partCatRGB.g, self.partCatRGB.b, 1, UIFont.Medium)
  y = y + 20
  self:drawText("Tipo: Padrao", x, y, self.partCatRGB.r, self.partCatRGB.g, self.partCatRGB.b, 1, UIFont.Small); y = y + 14
  self:drawText("Condicao geral: ", x, y, self.partCatRGB.r, self.partCatRGB.g, self.partCatRGB.b, 1, UIFont.Small)
  self:drawText(self.generalCondition .. "%", x + getTextManager():MeasureStringX(UIFont.Small, "Condicao geral: ") + 2, y,
    self.generalCondRGB.r, self.generalCondRGB.g, self.generalCondRGB.b, 1, UIFont.Small)
  -- detalhe da peca (metade direita): textos brancos e de destaque
  local dx = self.xCarTexOffset + (self.width - 10 - self.xCarTexOffset) / 2
  self:drawText("Item: Motor", dx, self.rectY + 25, 1, 1, 1, 1)
  self:drawText("Faltando", dx, self.rectY + 39, getCore():getBadHighlitedColor():getR(), getCore():getBadHighlitedColor():getG(), getCore():getBadHighlitedColor():getB(), 1)
  local progressY = self.progressY
  if self.progress then
    self:drawProgressBar(x, progressY, rectWidth - 10, 14, self.progress, { r = 0.3, g = 1, b = 0.3, a = 1 })
  end
end
function ISVehicleMechanics:update() end
-- doPartContextMenu: as mesmas opcoes principais do vanilla (ISVehicleMechanics.lua:208-416)
function ISVehicleMechanics:doPartContextMenu(part, x, y)
  if UIManager.getSpeedControls():getCurrentGameSpeed() == 0 then return end
  self.context = ISContextMenu.get(self.playerNum, x, y)
  local o
  if part:getInventoryItem() then
    o = self.context:addOption(getText("IGUI_Uninstall"), self.chr, ISVehiclePartMenu.onUninstallPart, part)
    if part:getId() == "Engine" then
      self.context:addOption(getText("IGUI_TakeEngineParts"), self.chr, ISVehicleMechanics.onTakeEngineParts, part)
      o = self.context:addOption(getText("IGUI_RepairEngine"), self.chr, ISVehicleMechanics.onRepairEngine, part)
      o.notAvailable = true
      o.toolTip = { description = "<BHC> Precisa: <LINE> Pecas de motor 0/1" }
    end
    if part.air then
      self.context:addOption(getText("IGUI_InflateTire"), self.chr, ISVehiclePartMenu.onInflateTire, part)
      o = self.context:addOption(getText("IGUI_DeflateTire"), self.chr, ISVehiclePartMenu.onDeflateTire, part); o.notAvailable = true
    end
    if part.window then
      self.context:addOption(getText("ContextMenu_Smash_window"), self.chr, ISVehiclePartMenu.onSmashWindow, part)
    end
    if part:getCondition() < 50 then
      local fix = self.context:addOption(getText("ContextMenu_Repair"), nil, nil)
      self.context:addSubMenu(fix, ISContextMenu:getNew(self.context))
    end
  elseif part:getTable("install") then
    o = self.context:addOption(getText("IGUI_Install"), self.chr, nil)
    self.context:addSubMenu(o, ISContextMenu:getNew(self.context))
  end
  if self.context.numOptions == 1 then self.context:setVisible(false) end
end
function ISVehicleMechanics.onTakeEngineParts(p, part) table.insert(__acts, { "takeparts", part.id }) end
function ISVehicleMechanics.onRepairEngine(p, part) table.insert(__acts, { "repairengine", part.id }) end
function getPlayerMechanicsUI(n) return __win end

function __mkWindow()
  local parts = {
    __part("Engine", "engine", 72), __part("Battery", "engine", 43, { charge = 0.43 }), __part("GasTank", "gastank", 85, { cap = 60, amount = 20 }),
    __part("TireFrontLeft", "tire", 100, { air = true, cap = 35, amount = 30 }), __part("TireFrontRight", "tire", 12, { air = true, cap = 35, amount = 5 }),
    __part("BrakeFrontLeft", "brakes", 60), __part("DoorFrontLeft", "door", 35, { window = {} }),
    __part("Windshield", "bodywork", 90, { window = {} }), __part("HeadlightLeft", "lights", 0, { missing = true }),
    __part("SeatFrontLeft", "seat", 100),
  }
  local win = ISVehicleMechanics:new(100, 40, { getPlayerNum = function() return 0 end }, __vehicle(parts))
  win:initialise(); win:instantiate(); win:addToUIManager()
  __win = win
  return win
end
''')

lua.execute(f'''
package.path = "{K.CLIENT.as_posix()}/?.lua;" .. package.path
require "RZUI/Skin/Mechanics"
''')
print("Lua da skin de mecanica carregou sem erro.")


def ev(expr):
    return lua.eval(expr)


def new_window():
    lua.execute("__ctx.visible = false; __paused = false; JoypadState.players = {}; __acts = {}; __fontOpt = 3")
    lua.execute('PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("skin_mechanics").value = true')
    lua.execute("RZUI.Skin.state.mechanics.errors = 0; RZUI.Skin.state.mechanics.disabled = false")
    lua.execute("__mkWindow()")
    lua.execute("__win:prerender(); __win.rzStrip:sync()")
    return ev("__win")


def texts_in(ops):
    return [o[1] for o in ops if o[0] == "text"]


def tex_paths(ops):
    return [o[1] for o in ops if o[0] == "tex"]


def frame_ops():
    return K.frame([ev("__win")])


def check_palette():
    new_window()
    for cond, token in ((0, "bad"), (50, "warn"), (100, "good")):
        got = lua.eval(f"(__win:getConditionRGB({cond}))")
        want = lua.eval(f"RZUI.T.color.{token}")
        check(abs(got["r"] - want["r"]) < 0.01 and abs(got["g"] - want["g"]) < 0.01 and abs(got["b"] - want["b"]) < 0.01,
              f"condicao {cond} deveria ser a cor {token}")
    mid = lua.eval("(__win:getConditionRGB(25))")
    check(0.01 < mid["r"] <= 1 and mid["g"] > lua.eval("RZUI.T.color.bad.g"), "condicao 25 deveria ficar entre ruim e atencao")
    print("1) paleta de condicao: ruim -> atencao -> bom")


def check_rows():
    new_window()
    rh = ev("__win.listbox.itemheight")
    check(rh == ev("RZUI.T.snap(RZUI.T.fontH.body + 4)"), "linhas deveriam ter a altura do kit")
    check(ev("__win.width") >= 800 and ev("__win.listbox.width") >= 220, "lista/janela menores que as do jogo")
    ops = frame_ops()
    paths = tex_paths(ops)
    for icon in ("engine", "battery", "fuel", "tire", "brake", "door", "window", "bulb", "seat"):
        check(any(f"/icons/{icon}_" in p for p in paths), f"icone {icon} nao foi desenhado na lista")
    txt = texts_in(ops)
    check(not any(t.startswith(" (") and t.endswith("%)") for t in txt), "o ' (NN%)' do vanilla nao deveria aparecer")
    for pct in ("72%", "43%", "12%", "100%"):
        check(pct in txt, f"porcentagem {pct} deveria aparecer")
    check("UI_RZUI_Mech_Missing" in txt, "peca faltando deveria mostrar 'Faltando'")
    check(any("/icons/warning_" in p for p in paths), "peca faltando deveria ter icone de alerta")
    check(any(t.startswith(": 43%") for t in txt), "o ': 43% restante' da bateria deveria continuar")
    # cabecalhos com divisor e sem o texto na cor do jogo (cor do token text)
    head = [o for o in ops if o[0] == "text" and o[1] == "Cat:engine"]
    check(head and abs(head[0][4] - lua.eval("RZUI.T.color.text.r")) < 0.01, "cabecalho deveria usar a cor do token text")
    # sem barra nas linhas (so a condicao geral tem): nenhum trilho de 4 px de altura
    bars = [o for o in ops if o[0] == "rect" and o[4] == 4 and o[3] == 40]
    check(len(bars) == 0, f"linhas de peca nao deveriam ter barra ({len(bars)})")
    print("2) lista: icones de categoria e de peca, % sem barra, 'Faltando', linhas altas")


def check_long_names():
    """Nomes longos nao encostam na coluna da direita: ao abrir, ao reabrir (initParts de novo) e sem espaco."""
    def overlaps():
        bad = []
        for lst in ("listbox", "bodyworklist"):
            for part in ("Front Right Window Armor", "GasTank", "Battery"):
                r = lua.eval("""function(lst, id)
                    local l = __win[lst]
                    for _, it in ipairs(l.items) do
                        local p = it.item.part
                        if p and p:getId() == id then
                            local e, left = 0, l:getWidth()
                            local ot, dr, di = l.drawText, l.drawTextRight, RZUI.Icons.draw
                            l.drawText = function(s, str, x) e = math.max(e, x + RZUI.Draw.textW(str, "body")) end
                            l.drawTextRight = function(s, str, x) left = math.min(left, x - RZUI.Draw.textW(str, "body")) end
                            RZUI.Icons.draw = function(s, n, x) if n == "warning" then left = math.min(left, x) end end
                            l:doDrawItem(0, it, false)
                            l.drawText, l.drawTextRight, RZUI.Icons.draw = ot, dr, di
                            return e, left
                        end
                    end
                end""")(lst, part)
                if r:
                    seen.add(part)
                    if r[0] >= r[1]:
                        bad.append((part, r[0], r[1]))
        return bad

    seen = set()
    new_window()
    lua.execute("""
      table.insert(__win.vehicle.parts, __part("Front Right Window Armor", "bodywork", 0, { missing = true }))
      __win:initParts()
    """)
    w1 = ev("__win.listWidth")
    check(not overlaps(), f"texto sobre a coluna da direita: {overlaps()}")
    lua.execute("__win:initParts(); __win:initParts()")
    check(ev("__win.listWidth") == w1, "reabrir a janela nao pode mudar a largura da lista")
    check(not overlaps(), f"sobreposicao ao reabrir: {overlaps()}")
    lua.execute("__win.listbox:setWidth(200); __win.bodyworklist:setWidth(200)")
    check(not overlaps(), f"lista estreita deveria cortar o nome: {overlaps()}")
    check({"Front Right Window Armor", "GasTank", "Battery"} <= seen, f"linhas nao encontradas: {seen}")
    print("2b) nomes longos: sem sobreposicao ao abrir, reabrir e em lista estreita")


def check_resize():
    """O canto muda largura e altura, o tamanho fica entre quadros, ao reabrir e no layout salvo."""
    new_window()
    auto = ev("__win.width")
    frames = "for _ = 1, 3 do __win:prerender(); __win.rzStrip:sync() end"
    def size():
        return ev("__win.width"), ev("__win.height")
    def inside(when):
        check(ev("__win.bodyworklist:getRight() <= __win.width - 9 and __win.listbox:getRight() < __win.bodyworklist.x"),
              f"{when}: listas fora da janela")
        check(ev("__win.listbox.y + __win.listbox.height <= __win.rzStrip.y"), f"{when}: lista sobre a faixa")
        check(ev("(function() for _, b in ipairs(__win.rzStrip.buttons) do if b.x + b.width > __win.rzStrip.width then return false end end return true end)()"),
              f"{when}: botao fora da faixa")
    # nao passa da borda direita da tela
    lua.execute("__win.resizeWidget:resize(5000, 0)")
    check(ev("__win.x + __win.width") <= ev("getCore():getScreenWidth()"), "janela passou da tela")
    lua.execute("__win.rzW = nil; __win:initParts()")
    lua.execute(f"__win.resizeWidget:resize(60, 60); {frames}")
    check(size() == (auto + 60, 660), f"aumentar: {size()}")
    inside("maior")
    lua.execute(f"__win:initParts(); {frames}")
    check(size() == (auto + 60, 660), f"reabrir deveria manter o tamanho: {size()}")
    lua.execute("__lay = {}; __win:SaveLayout('m', __lay)")
    # diminuir ate o minimo
    lua.execute(f"__win.resizeWidget:resize(-2000, -2000); {frames}")
    w, h = size()
    check(w == ev("__win.minimumWidth") and w < auto, f"largura minima: {w}")
    check(h == ev("__win.minimumHeight") and h < 600, f"altura minima: {h}")
    inside("menor")
    # carro encolhe para dentro do painel e o clique acompanha
    lua.execute("""
      __tex = nil
      __win.drawTextureScaledUniform = function(s, t, x, y, k) __tex = { x = x, y = y, k = k } end
      __win:renderCarOverlay()
      __win.drawTextureScaledUniform = nil
    """)
    x, y, k = ev("__tex.x"), ev("__tex.y"), ev("__tex.k")
    check(k < 1 and y + 560 * k <= ev("__win.rzStrip.y") - 8, f"carro deveria caber: y={y} k={k}")
    check(ev(f"(__win:isMouseOverPart({x + 130 * k}, {y + 520 * k}, nil))"), "clique deveria acertar a peca encolhida")
    check(not ev(f"(__win:isMouseOverPart({x + 130 * k}, {y + 400 * k}, nil))"), "clique fora da peca nao deveria acertar")
    # layout salvo: escolhido volta, automatico continua automatico
    new_window()
    lua.execute(f"__win:RestoreLayout('m', __lay); {frames}")
    check(size() == (auto + 60, 660), f"layout salvo: {size()}")
    new_window()
    lua.execute(f"__lay = {{}}; __win:SaveLayout('m', __lay); __win:RestoreLayout('m', __lay); {frames}")
    check(ev("__win.rzW") is None and ev("__win.width") == auto, "layout automatico nao pode virar tamanho escolhido")
    # desligar a skin devolve o comportamento do jogo
    lua.execute("__win.resizeWidget:resize(0, -2000)")
    lua.execute('PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("skin_mechanics").value = false')
    print("2c) redimensionar: aumenta, diminui, mantem ao reabrir, salva no layout, carro em escala")


def check_card():
    new_window()
    lua.execute("__win.progress = 0.5")
    ops = frame_ops()
    txt = texts_in(ops)
    name = [o for o in ops if o[0] == "text" and o[1].startswith("Mercury")]
    check(name and abs(name[0][4] - lua.eval("RZUI.T.color.text.r")) < 0.01, "nome do carro com cor do token")
    # cartao: nao ha contorno cru (border) no retangulo do cartao
    cx = ev("__win.x + __win.xCarTexOffset")
    raw = [o for o in ops if o[0] == "border" and int(o[1]) == int(cx) and int(o[3]) == int(ev("__win.width - __win.xCarTexOffset - 10"))]
    check(not raw, "o contorno cru do cartao deveria ter sido trocado")
    check(any(o[0] == "tex" and "/corners/c6_f" in o[1] for o in ops), "cartao deveria ter cantos arredondados")
    # estado geral: barra depois do texto
    gc = ev("__win.generalCondition")
    gen = [o for o in ops if o[0] == "text" and o[1] == f"{gc}%"]
    check(gen, "estado geral deveria aparecer")
    # textos brancos / destaque -> tokens
    item = [o for o in ops if o[0] == "text" and o[1] == "Item: Motor"][0]
    check(abs(item[4] - lua.eval("RZUI.T.color.text.r")) < 0.01 and abs(item[5] - lua.eval("RZUI.T.color.text.g")) < 0.01,
          "texto branco do jogo deveria virar o token text")
    bad = [o for o in ops if o[0] == "text" and o[1] == "Faltando" and o[4] > 0.9]
    check(bad and abs(bad[0][5] - lua.eval("RZUI.T.color.bad.g")) < 0.01, "destaque ruim do jogo deveria virar o token bad")
    # progresso arredondado (cantos), nao drawRect cru de 14 px de altura com fracao
    check(any(o[0] == "tex" and "/corners/c4_f" in o[1] for o in ops), "barra de progresso deveria ter cantos arredondados")
    print("3) cartao do carro arredondado, tokens de texto, estado geral e progresso")


def check_layout():
    new_window()
    w, h = ev("__win.width"), ev("__win.height")
    sy, sh = ev("__win.rzStrip.y"), ev("__win.rzStrip.height")
    check(sy + sh <= h - 12 and ev("__win.rzStrip.x") >= 0 and ev("__win.rzStrip.x + __win.rzStrip.width") <= w,
          "faixa fora da janela")
    for name in ("listbox", "bodyworklist"):
        check(ev(f"__win.{name}.y + __win.{name}.height") <= sy, f"{name} invade a faixa")
        check(ev(f"__win.{name}.height") >= 40, f"{name} ficou pequena demais")
    # fonte grande
    lua.execute("__saved = RZUI.T.fontH.body; RZUI.T.fontH.body = 20; __win:prerender()")
    check(ev("__win.listbox.y + __win.listbox.height") <= ev("__win.rzStrip.y"), "fonte grande: lista invade a faixa")
    lua.execute("RZUI.T.fontH.body = __saved")
    print("4) layout: faixa dentro da janela, listas terminam antes dela")


def select_part(pid):
    lua.execute(f'''
      local lb = __win.listbox
      for i, it in ipairs(lb.items) do if it.item.part and it.item.part:getId() == "{pid}" then lb.selected = i end end
      for i, it in ipairs(__win.bodyworklist.items) do if it.item.part and it.item.part:getId() == "{pid}" then lb.selected = 0; __win.bodyworklist.selected = i end end
      __ctx.visible = false
      __win.rzStrip.tick = 0
      __win.rzStrip:sync()
    ''')


def labels():
    n = ev("#__win.rzStrip.buttons")
    return [ev(f"__win.rzStrip.buttons[{i}].title") for i in range(1, n + 1)]


def check_strip():
    new_window()
    check(ev("__win.rzStrip:getIsVisible()") is True, "faixa deveria estar visivel")
    check(ev("#__win.rzStrip.actions") >= 0, "faixa sem lista de acoes")

    # motor: desinstalar, pegar pecas, reparar (indisponivel, com dica)
    select_part("Engine")
    check(labels()[:3] == ["IGUI_Uninstall", "IGUI_TakeEngineParts", "IGUI_RepairEngine"], f"acoes do motor: {labels()}")
    check(ev("__win.rzStrip.buttons[1].iconName") == "minus", "desinstalar = icone minus")
    check(ev("__win.rzStrip.buttons[2].iconName") == "hand", "pegar pecas = icone hand")
    check(ev("__win.rzStrip.buttons[3].iconName") == "wrench", "reparar motor = icone wrench")
    check(ev("__win.rzStrip.buttons[3].enable") is False, "reparar sem pecas deveria estar apagado")
    tip = ev("__win.rzStrip.buttons[3].tooltip")
    check(tip and "<" not in tip and "Precisa" in tip, f"dica deveria ser texto simples, veio {tip!r}")
    check(ev("__ctx.visible") is False, "o menu do jogo nao pode ficar aberto depois de montar a faixa")

    # clicar executa a acao do jogo, com o alvo e a peca certos
    lua.execute("__acts = {}; local b = __win.rzStrip.buttons[1]; b.onclick(b.target, b)")
    check(ev("#__acts") == 1 and ev("__acts[1][1]") == "uninstall" and ev("__acts[1][2]") == "Engine", "clicar em Desinstalar")
    lua.execute("__acts = {}; local b = __win.rzStrip.buttons[2]; b.onclick(b.target, b)")
    check(ev("__acts[1][1]") == "takeparts", "clicar em Pegar pecas")

    # pneu: encher / esvaziar com chevrons
    select_part("TireFrontRight")
    check("IGUI_InflateTire" in labels() and ev("__win.rzStrip.buttons[2].iconName") == "chevron_up", "encher = chevron_up")
    check(ev("__win.rzStrip.buttons[3].iconName") == "chevron_down" and ev("__win.rzStrip.buttons[3].enable") is False,
          "esvaziar = chevron_down, apagado")
    # janela: quebrar = perigo
    select_part("Windshield")
    smash = [i for i, t in enumerate(labels(), 1) if t == "ContextMenu_Smash_window"]
    check(smash and ev(f"__win.rzStrip.buttons[{smash[0]}].kind") == "danger", "quebrar janela = botao de perigo")

    # acao com submenu: o botao abre o menu completo do jogo
    select_part("HeadlightLeft")
    check(labels() == ["IGUI_Install"] and ev("__win.rzStrip.buttons[1].iconName") == "plus", "instalar = plus")
    lua.execute("local b = __win.rzStrip.buttons[1]; b.onclick(b.target, b)")
    check(ev("__ctx.visible") is True and ev("#__ctx.options") >= 1, "acao com submenu deveria abrir o menu completo")
    # com o menu do jogador aberto a faixa nao monta nada (nao fecha o menu)
    gets = ev("__ctx.gets")
    lua.execute("__win.rzStrip.dirty = true; __win.rzStrip.tick = 90; __win.rzStrip:sync(); __win.rzStrip:sync()")
    check(ev("__ctx.gets") == gets and ev("__ctx.visible") is True, "faixa nao pode tocar no menu aberto do jogador")
    lua.execute("__ctx.visible = false; __win.rzStrip:sync()")
    check(ev("__ctx.gets") > gets, "menu fechado: a faixa remonta")

    # sem peca selecionada
    lua.execute("__win.listbox.selected = 0; __win.bodyworklist.selected = 0; __win.rzStrip.dirty = true; __win.rzStrip:sync()")
    check(ev("#__win.rzStrip.buttons") == 0, "sem peca: sem botoes")
    ops = frame_ops()
    check("UI_RZUI_Mech_NoPart" in texts_in(ops), "sem peca: dica de selecionar")

    # pausado: o jogo nao monta menu => sem acoes (e sem ler menu velho)
    select_part("Engine")
    lua.execute("__paused = true; __win.rzStrip.dirty = true; __win.rzStrip:sync()")
    check(ev("#__win.rzStrip.buttons") == 0, "pausado: sem acoes (nada de menu velho)")
    lua.execute("__paused = false")

    # muitos botoes: 'Mais...' quando nao cabe (janela estreita)
    select_part("Engine")
    lua.execute("__win.rzStrip:setWidth(330); __win.rzStrip.dirty = true; __win.rzStrip:sync()")
    n = ev("#__win.rzStrip.buttons")
    check(ev(f"__win.rzStrip.buttons[{n}].iconName") == "chevron_down" and ev(f"__win.rzStrip.buttons[{n}].tooltip") == "UI_RZUI_Mech_More",
          "faixa estreita deveria terminar com o botao 'Mais'")
    check(ev(f"__win.rzStrip.buttons[{n}].x + __win.rzStrip.buttons[{n}].width") <= 330, "botao 'Mais' fora da faixa")
    # joypad
    lua.execute("JoypadState.players = { true }; __win.rzStrip:sync()")
    check(ev("__win.rzStrip:getIsVisible()") is False, "com joypad a faixa some")
    print("5) faixa de acoes: icones, dicas, executar, submenu, menu aberto intacto, pausado, 'Mais', joypad")


def check_toggle_and_errors():
    new_window()
    select_part("Engine")
    lua.execute('PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("skin_mechanics").value = false; RZUI.Options.poll()')
    check(ev("__win.rzStrip:getIsVisible()") is False, "opcao desligada esconde a faixa")
    check(ev("__win.partCatRGB.r") == 1 and ev("__win.partRGB.r") == 0.8, "opcao desligada devolve as cores do jogo")
    rh = ev("__win:resizeWidgetHeight()")
    check(ev("__win.listbox.y + __win.listbox.height") == ev(f"__win.height - {rh} - 10"), "opcao desligada devolve a altura das listas")
    ops = frame_ops()
    txt = texts_in(ops)
    check(any(t.startswith(" (") and t.endswith("%)") for t in txt), "desligada: volta o ' (NN%)' do jogo")
    check(not any("/icons/engine_" in p for p in tex_paths(ops)), "desligada: sem icones na lista")
    lua.execute('PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("skin_mechanics").value = true; RZUI.Options.poll()')

    # erro forcado: icones quebrados nao derrubam a janela e contam falha
    new_window()
    before = ev("RZUI.Skin.state.mechanics.errors")
    lua.execute("__oldIcons = RZUI.Icons.draw; RZUI.Icons.draw = function() error('boom') end")
    try:
        frame_ops()
        crashed = False
    except Exception as e:  # noqa: BLE001
        crashed = True
        print("   erro escapou:", e)
    check(not crashed, "erro dentro da skin derrubou a janela")
    check(ev("RZUI.Skin.state.mechanics.errors") > before, "erro da skin deveria contar como falha")
    lua.execute("RZUI.Icons.draw = __oldIcons")
    # doPartContextMenu quebrado: faixa vazia, sem erro
    new_window()
    lua.execute("__win.doPartContextMenu = function() error('menu quebrado') end; __win.rzStrip.dirty = true; __win.rzStrip.key = nil")
    select_part("Engine")
    check(ev("#__win.rzStrip.buttons") == 0, "menu quebrado: faixa sem botoes, sem erro")
    print("6) opcao liga/desliga devolve o vanilla; erro forcado nao derruba a janela")


def previews(outdir):
    new_window()
    lua.execute("__win.progress = 0.6")
    select_part("Engine")
    lua.execute("__mouse.x, __mouse.y = -1000, -1000")
    w, h = ev("__win.width"), ev("__win.height")
    x, y = ev("__win.x"), ev("__win.y")
    crop = (int(x) - 12, int(y) - 12, int(x) + int(w) + 12, int(y) + int(h) + 12)
    K.rasterize(frame_ops(), "mecanica_motor.png", outdir, crop=crop, scale=1)
    select_part("TireFrontRight")
    K.rasterize(frame_ops(), "mecanica_pneu.png", outdir, crop=crop, scale=1)
    select_part("HeadlightLeft")
    K.rasterize(frame_ops(), "mecanica_faltando.png", outdir, crop=crop, scale=1)
    lua.execute("__win.resizeWidget:resize(-2000, -2000); __win:prerender(); __win.rzStrip:sync()")
    K.rasterize(frame_ops(), "mecanica_minima.png", outdir, crop=crop, scale=1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    check_palette()
    check_rows()
    check_long_names()
    check_resize()
    check_card()
    check_layout()
    check_strip()
    check_toggle_and_errors()
    previews(args.out)
    print(f"imagens em {args.out}")
    if failures:
        print(f"\n{len(failures)} FALHA(S)")
        sys.exit(1)
    print("\nTodos os testes offline da mecanica passaram.")


if __name__ == "__main__":
    main()
