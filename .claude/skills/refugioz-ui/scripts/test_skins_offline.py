#!/usr/bin/env python3
"""Teste offline das SKINS de janelas vanilla do RZ_UIKit (Fase 2), sem abrir o jogo.

O vanilla NAO e carregado: o teste define REPLICAS minimas de ISInventoryPage, ISInventoryPane,
ISContextMenu, ISToolTipInv, ISToolTip, ISModalDialog, ISPostDeathUI que fazem as MESMAS chamadas
de desenho do codigo do jogo (copiadas das linhas lidas). Quem garante que as constantes das
replicas batem com o jogo instalado e `check_vanilla_skins.py` (rode os dois).

Confere:
  1. skin DESLIGADA  -> operacoes de desenho IDENTICAS ao vanilla (visual vanilla igual);
  2. skin LIGADA     -> chamadas reconhecidas trocadas por tokens; as nao reconhecidas intactas;
  3. nenhuma sobreposicao temporaria sobra nas instancias (rawget == nil);
  4. erro FORCADO no kit -> cai no vanilla (ops identicas), conta falhas e desativa a skin apos 3;
  5. erro do proprio vanilla e repassado intacto e NAO conta como falha da skin;
  6. dialogos: botoes viram RZUI.Button (primario/neutro) so com a skin ligada;
  7. gera cenas lado a lado: scene_vanilla.png x scene_skin.png.

Requisitos: pip install lupa pillow. Uso: python test_skins_offline.py [--out DIR]
"""
import argparse
import pathlib
import sys
import tempfile

import test_kit_offline as K   # motor de UI simulado + rasterizador (so executa o setup no import)

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures

REPLICAS = r'''
local function tex(p) return { path = p } end
local function derive(base, name) return base:derive(name) end

-- ISButton vanilla: corpo, contorno e titulo centralizado (as cores vem do enableAcceptColor/CancelColor)
function ISButton:prerender()
  local bg = self.backgroundColor or { r = 0, g = 0, b = 0, a = 0 }
  local bd = self.borderColor or { r = 0, g = 0, b = 0, a = 0 }
  self:drawRect(0, 0, self.width, self.height, bg.a, bg.r, bg.g, bg.b)
  self:drawRectBorder(0, 0, self.width, self.height, bd.a, bd.r, bd.g, bd.b)
end
function ISButton:render()
  self:drawTextCentre(self.title, self.width / 2, 4, 1, 1, 1, 1, UIFont.Small)
end
local function vbtn(x, y, w, h, title, internal)
  local b = ISButton:new(x, y, w, h, title, nil, function() end)
  b.internal = internal
  b.backgroundColor = { r = 0.1, g = 0.5, b = 0.1, a = 0.25 }
  b.borderColor = { r = 0.1, g = 0.5, b = 0.1, a = 1 }
  return b
end

-- ISInventoryPage (ISInventoryPage.lua:560-698 e 958-983)
ISInventoryPage = derive(ISPanel, "ISInventoryPage")
package.loaded["ISUI/ISInventoryPage"] = true
function ISInventoryPage:titleBarHeight() return 16 end
function ISInventoryPage:prerender()
  local th = self:titleBarHeight()
  local height = self:getHeight()
  if self.isCollapsed then height = th end
  local bg, bd = self.backgroundColor, self.borderColor
  self:drawRect(0, 0, self:getWidth(), height, bg.a, bg.r, bg.g, bg.b)
  self:drawTextureScaled(self.titlebarbkg, 2, 1, self:getWidth() - 4, th - 2, 1, 1, 1, 1)
  self:drawRectBorder(0, 0, self:getWidth(), th, bd.a, bd.r, bd.g, bd.b)
  if not self.isCollapsed then
    self:drawRect(self:getWidth() - self.buttonSize, th, self.buttonSize, self.inventoryPane.height, bg.a, bg.r, bg.g, bg.b)
  end
  self:drawText(self.title, 6, 1, 1, 1, 1, 1, UIFont.Small)
  self:drawTextRight("12.5 / 15", self:getWidth() - 40, 1, 1, 1, 1, 1, UIFont.Small)
end
function ISInventoryPage:render()
  local th = self:titleBarHeight()
  local rh = 10
  local height = self:getHeight()
  if self.isCollapsed then height = th end
  local bd = self.borderColor
  if not self.isCollapsed then
    self:drawRectBorder(self:getWidth() - self.buttonSize, self.inventoryPane.y, self.buttonSize, self.inventoryPane.height, bd.a, bd.r, bd.g, bd.b)
    self:drawRectBorder(0, height - rh, self:getWidth(), rh, bd.a, bd.r, bd.g, bd.b)
    self:drawTextureScaled(self.statusbarbkg, 1, height - rh + 1, self:getWidth() - 2, rh - 2, 1, 1, 1, 1)
    self:drawTextureScaled(self.resizeimage, self:getWidth() - rh + 1, height - rh + 1, rh - 2, rh - 2, 1, 1, 1, 1)
  end
  self:drawRectBorder(0, 0, self:getWidth(), height, bd.a, bd.r, bd.g, bd.b)
end
function __newPage(x, y, w, h)
  local o = ISInventoryPage:new(x, y, w, h)
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.8 }
  o.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
  o.titlebarbkg, o.statusbarbkg, o.resizeimage = tex("vanilla/titlebar"), tex("vanilla/statusbar"), tex("vanilla/resize")
  o.buttonSize = 32
  o.inventoryPane = { y = 16, height = h - 26 }
  o.title = "Mochila"
  return o
end

-- ISInventoryPane:renderdetails (ISInventoryPane.lua:2212-2603): coluna dos icones, fundos de linha e
-- faixa do cabecalho (as duas Static sao pretas e opacas no vanilla)
ISInventoryPane = derive(ISPanel, "ISInventoryPane")
package.loaded["ISUI/ISInventoryPane"] = true
function ISInventoryPane:renderdetails()
  local h = self.itemHgt
  self:drawRectStatic(0, 0, self.column2, self.height, 0.6, 0, 0, 0)            -- coluna dos icones
  for i, row in ipairs(self.rows) do
    local y = (i - 1) * h + self.headerHgt
    local k = row.kind
    if k == "selected" then self:drawRect(1, y, self:getWidth() - 1, h, 0.20, 1.0, 1.0, 1.0)
    elseif k == "hover" then self:drawRect(1, y, self:getWidth() - 1, h, 0.05, 1.0, 1.0, 1.0)
    elseif k == "normal" then self:drawRect(1, y, self.column4, h, 0.4, 0.0, 0.0, 0.0)
    elseif k == "normal2" then self:drawRect(self.column2, y, self.column4, h, 0.2, 0.0, 0.0, 0.0)
    elseif k == "alt" then self:drawRect(self.column2, y, self.column4, h, 0.02, 1.0, 1.0, 1.0)
    elseif k == "progress" then self:drawRect(1, y, 60, h, 0.2, 0.4, 1.0, 0.3)
    elseif k == "heat" then self:drawRect(1, y, self.column4, h, 0.2, 0.6, 0.0, 0.0)
    elseif k == "nodrop" then self:drawRect(1, y, self:getWidth() - 1, h, 0.20, 1.0, 0.0, 0.0)
    end
    self:drawText(row.name, 8, y + 3, 1, 1, 1, 1, UIFont.Small)
  end
  self:drawRect(1, 2 * h + self.headerHgt - 1, self.column4, 1, 0.2, 1, 1, 1)   -- divisor de equipados
  self:drawRectStatic(1, 0, self.width - 2, self.headerHgt, 1, 0, 0, 0)          -- faixa do cabecalho
end
function __newPane(parent)
  local o = ISInventoryPane:new(0, 16, parent.width - 33, parent.height - 26)
  o.itemHgt, o.headerHgt, o.column2, o.column4 = 18, 16, 24, parent.width - 33
  o.rows = {
    { kind = "normal", name = "Machado" }, { kind = "alt", name = "Faca de cozinha" },
    { kind = "selected", name = "Lata de feijao" }, { kind = "hover", name = "Bandagem" },
    { kind = "normal2", name = "Cantil" }, { kind = "progress", name = "Pao (comendo)" },
    { kind = "heat", name = "Panela quente" }, { kind = "nodrop", name = "Item bloqueado" },
  }
  parent:addChild(o)
  o.parent = parent
  -- botoes do cabecalho (ISInventoryPane:createChildren): ISButton com fundo preto opaco
  local function hbtn(x, w, title)
    local b = ISButton:new(x, 0, w, o.headerHgt, title, nil, function() end)
    b.backgroundColor = { r = 0, g = 0, b = 0, a = 1.0 }
    b.borderColor = { r = 0.7, g = 0.7, b = 0.7, a = 0.2 }
    o:addChild(b); b.parent = o
    return b
  end
  o.filterMenu = hbtn(1, o.headerHgt, "")
  o.nameHeader = hbtn(o.column2, 180, "Tipo")
  o.typeHeader = hbtn(o.column2 + 179, o.column4 - o.column2 - 179, "Categoria")
  return o
end

-- ISContextMenu:render (ISContextMenu.lua:319-566)
ISContextMenu = derive(ISPanel, "ISContextMenu")
package.loaded["ISUI/ISContextMenu"] = true
function ISContextMenu:render()
  local y, dy = 4, 0
  local ys = 0
  self:drawRect(0, dy - ys, self.width, self.height - dy * 2, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b)
  self:drawRect(0, dy - ys, 22, self.height - dy * 2, 0.25, 0.1, 0.1, 0.1)
  self:drawRectBorderStatic(0, dy, self.width, self.height - dy * 2, self.borderColor.a, self.borderColor.r, self.borderColor.g, self.borderColor.b)
  local names = { "Comer", "Equipar", "Inspecionar", "Soltar", "Consertar", "Mais..." }
  for i, name in ipairs(names) do
    if i == 3 then
      self:drawRect(0, y, self.width, 22, 0.8, 0.5, 0.5, 0.5)
      self:drawRectBorder(0, y, self.width, 22, 0.15, 0.9, 0.9, 1)
      self:drawText(name, 26, y + 4, 1, 1, 1, 1, UIFont.Small)
    elseif i == 5 then
      self:drawRect(0, y, self.width, 22, 0.1, 0.05, 0.05, 0.05)
      self:drawRectBorder(0, y, self.width, 22, 0.15, 0.9, 0.9, 1)
      self:drawText(name, 26, y + 4, 0.5, 0.5, 0.5, 0.85, UIFont.Small)
    else
      self:drawText(name, 26, y + 4, 1, 1, 1, 1, UIFont.Small)
    end
    self:drawRect(0, y + 22 - 1, self.width, 1, self.borderColor.a, self.borderColor.r, self.borderColor.g, self.borderColor.b)
    y = y + 22
  end
  self:drawRect(0, 0, self.width, 10, 0.8, 0.1, 0.1, 0.1)   -- indicador de rolagem
end
function __newMenu(x, y)
  local o = ISContextMenu:new(x, y, 190, 140)
  o.backgroundColor = { r = 0.1, g = 0.1, b = 0.1, a = 0.7 }
  o.borderColor = { r = 1, g = 1, b = 1, a = 0.15 }
  return o
end

-- ISToolTipInv:render (ISToolTipInv.lua:103-105) e ISToolTip:render (ISToolTip.lua:99-120)
ISToolTipInv = derive(ISPanel, "ISToolTipInv")
package.loaded["ISUI/ISToolTipInv"] = true
function ISToolTipInv:render()
  self:drawRect(0, 0, self.width, self.height, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b)
  self:drawRectBorder(0, 0, self.width, self.height, self.borderColor.a, self.borderColor.r, self.borderColor.g, self.borderColor.b)
  self:drawText("Machado de lenhador", 6, 4, 1, 1, 1, 1, UIFont.Small)
  self:drawText("Peso: 2.5   Condicao: 80%", 6, 20, 0.8, 0.8, 0.8, 1, UIFont.Small)
end
ISToolTip = derive(ISPanel, "ISToolTip")
package.loaded["ISUI/ISToolTip"] = true
function ISToolTip:render()
  self:drawRect(0, 0, self.width, self.height, 0.7, 0.05, 0.05, 0.05)
  self:drawRectBorder(0, 0, self.width, self.height, 0.5, 0.9, 0.9, 1)
  self:drawText("Dica de botao", 6, 4, 1, 1, 1, 1, UIFont.Small)
end
function __newTips(x, y)
  local a = ISToolTipInv:new(x, y, 210, 40)
  a.backgroundColor = { r = 0, g = 0, b = 0, a = 0.5 }
  a.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
  local b = ISToolTip:new(x, y + 60, 110, 24)
  return a, b
end

-- ISModalDialog (ISModalDialog.lua:9-70) e ISPostDeathUI (ISPostDeathUI.lua:9-50)
ISModalDialog = derive(ISPanel, "ISModalDialog")
package.loaded["ISUI/ISModalDialog"] = true
function ISModalDialog:initialise()
  self.yes = vbtn(self.width / 2 - 105, self.height - 34, 100, 24, "Sim", "YES"); self:addChild(self.yes)
  self.no = vbtn(self.width / 2 + 5, self.height - 34, 100, 24, "Nao", "NO"); self:addChild(self.no)
end
function ISModalDialog:prerender()
  self:drawRect(0, 0, self.width, self.height, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b)
  self:drawRectBorder(0, 0, self.width, self.height, self.borderColor.a, self.borderColor.r, self.borderColor.g, self.borderColor.b)
  self:drawTextCentre("Deseja realmente sair?", self.width / 2, 20, 1, 1, 1, 1, UIFont.Small)
end
function __newModal(x, y)
  local o = ISModalDialog:new(x, y, 280, 110)
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.8 }
  o.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
  o:initialise()
  return o
end
ISPostDeathUI = derive(ISPanel, "ISPostDeathUI")
package.loaded["ISUI/ISPostDeathUI"] = true
function ISPostDeathUI:createChildren()
  self.buttonRespawn = vbtn(0, 0, 150, 24, "Renascer", "R"); self:addChild(self.buttonRespawn)
  self.buttonExit = vbtn(0, 34, 150, 24, "Sair", "E"); self:addChild(self.buttonExit)
  self.buttonQuit = vbtn(0, 68, 150, 24, "Fechar o jogo", "Q"); self:addChild(self.buttonQuit)
end
function __newDeath(x, y)
  local o = ISPostDeathUI:new(x, y, 150, 92)
  o:createChildren()
  return o
end

-- ISCollapsableWindow:prerender/render (ISCollapsableWindow.lua:152-204)
function ISCollapsableWindow:prerender()
  local height = self:getHeight()
  local th = self:titleBarHeight()
  if self.isCollapsed then height = th end
  local bg, bd = self.backgroundColor, self.borderColor
  if self.drawFrame then
    self:drawRect(0, 0, self:getWidth(), th, bg.a, bg.r, bg.g, bg.b)
    self:drawTextureScaled(self.titlebarbkg, 2, 1, self:getWidth() - 4, th - 2, 1, 1, 1, 1)
    self:drawRectBorder(0, 0, self:getWidth(), th, bd.a, bd.r, bd.g, bd.b)
  end
  if self.background and not self.isCollapsed then
    self:drawRect(0, th, self:getWidth(), self.height - th, bg.a, bg.r, bg.g, bg.b)
  end
  if self.title ~= nil and self.drawFrame then
    self:drawTextCentre(self.title, self:getWidth() / 2, 1, 1, 1, 1, 1, UIFont.Small)
  end
end
function ISCollapsableWindow:render()
  local height = self:getHeight()
  local th = self:titleBarHeight()
  if self.isCollapsed then height = th end
  local rh = 10
  local bd = self.borderColor
  if not self.isCollapsed and self.resizable and self.drawFrame then
    self:drawRectBorder(0, height - rh, self:getWidth(), rh, bd.a, bd.r, bd.g, bd.b)
    local c = self.widgetTextureColor
    self:drawTextureScaled(self.statusbarbkg, 1, height - rh + 1, self:getWidth() - 2, rh - 2, c.a, c.r, c.g, c.b)
    self:drawTextureScaled(self.resizeimage, self:getWidth() - rh + 1, height - rh + 1, rh - 2, rh - 2, 1, 1, 1, 1)
  end
  if self.drawFrame then
    self:drawRectBorder(0, 0, self:getWidth(), height, bd.a, bd.r, bd.g, bd.b)
  end
end
function __newWin(x, y, w, h)
  local o = ISCollapsableWindow:new(x, y, w, h)
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.9 }
  o.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
  o.widgetTextureColor = { r = 1, g = 1, b = 1, a = 1 }
  o.titlebarbkg, o.statusbarbkg, o.resizeimage = tex("vanilla/titlebar"), tex("vanilla/statusbar"), tex("vanilla/resize")
  o.title = "Personagem"
  o.resizable = true
  return o
end

-- ISTabPanel:render (ISTabPanel.lua:66-196), so o laco de abas
ISTabPanel = ISPanel:derive("ISTabPanel")
package.loaded["ISUI/ISTabPanel"] = true
ISTabPanel.tabSelected = tex("vanilla/tabSel")
ISTabPanel.tabUnSelected = tex("vanilla/tabUnsel")
function ISTabPanel:render()
  self:drawRect(0, self.tabHeight, self.width, self.height - self.tabHeight, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b)
  self:drawRectBorder(0, self.tabHeight, self.width, self.height - self.tabHeight, self.borderColor.a, self.borderColor.r, self.borderColor.g, self.borderColor.b)
  local x, gap = 1, 1
  for i, v in ipairs(self.viewList) do
    local tw = v.tabWidth
    if v.id == self.activeView.id then
      self:drawTextureScaled(ISTabPanel.tabSelected, x, 0, tw, self.tabHeight - 1, self.tabTransparency, 1, 1, 1)
    else
      self:drawTextureScaled(ISTabPanel.tabUnSelected, x, 0, tw, self.tabHeight - 1, self.tabTransparency, 1, 1, 1)
      self:drawTextureScaled(ISTabPanel.tabSelected, x, 0, tw, self.tabHeight - 1, 0.2 * v.hover, 1, 1, 1)
    end
    self:drawTextCentre(v.name, x + tw / 2, 3, 1, 1, 1, self.textTransparency, UIFont.Small)
    x = x + tw + gap
  end
end
function __newTabs(win)
  local th = win:titleBarHeight()
  local o = ISTabPanel:new(0, th, win.width, win.height - th)
  o.tabHeight, o.tabTransparency, o.textTransparency = 20, 1.0, 1.0
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
  o.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
  o.viewList = {
    { id = "a", name = "Info", tabWidth = 72, hover = 0 }, { id = "b", name = "Habilidades", tabWidth = 96, hover = 0 },
    { id = "c", name = "Saude", tabWidth = 72, hover = 1 }, { id = "d", name = "Protecao", tabWidth = 80, hover = 0.5 },
  }
  o.activeView = o.viewList[2]
  win:addChild(o)
  o.parent = win
  return o
end

-- ISVehicleMechanics:doDrawItem (ISVehicleMechanics.lua:856-863) e ISHealthBodyPartListBox:doDrawItem (ISHealthPanel.lua:570-588)
ISVehicleMechanics = ISCollapsableWindow:derive("ISVehicleMechanics")
package.loaded["Vehicles/ISUI/ISVehicleMechanics"] = true
function ISVehicleMechanics:doDrawItem(y, item, alt)
  if item.itemindex == self.selected then
    self:drawRect(0, y, self:getWidth(), item.height, 0.1, 1.0, 1.0, 1.0)
  elseif item.itemindex == self.mouseoverselected then
    self:drawRect(0, y, self:getWidth(), item.height, 0.05, 1.0, 1.0, 1.0)
  end
  self:drawText(item.name, 20, y + 2, 1, 1, 1, 1, UIFont.Small)
end
ISHealthBodyPartListBox = ISPanel:derive("ISHealthBodyPartListBox")
package.loaded["XpSystem/ISUI/ISHealthPanel"] = true
function ISHealthBodyPartListBox:doDrawItem(y, item, alt)
  if item.itemindex == self.selected then
    self:drawRect(0, y, self:getWidth(), item.height, 0.2, 1.0, 1.0, 1.0)
    if item.linked then self:drawRectBorder(0, y, self:getWidth() - 1, item.height, 1.0, 1.0, 1.0, 1.0) end
  elseif item.itemindex == self.mouseoverselected then
    self:drawRect(0, y, self:getWidth(), item.height, 0.05, 1.0, 1.0, 1.0)
  end
  self:drawText(item.name, 15, y + 2, 1, 1, 1, 1, UIFont.Small)
end
function __newLists(x, y)
  local h = ISHealthBodyPartListBox:new(x, y, 200, 70)
  h.selected, h.mouseoverselected = 1, 2
  local v = ISVehicleMechanics:new(x, y + 90, 200, 70)
  v.selected, v.mouseoverselected = 2, 3
  return h, v
end

-- ISCollapsableWindowJoypad COPIA os campos de ISCollapsableWindow no carregamento (ISCollapsableWindowJoypad.lua:7-9)
ISCollapsableWindowJoypad = ISPanel:derive("ISCollapsableWindowJoypad")
package.loaded["ISUI/ISCollapsableWindowJoypad"] = true
for k, v in pairs(ISCollapsableWindow) do ISCollapsableWindowJoypad[k] = v end
function __newJoy(x, y, w, h)
  local o = ISCollapsableWindowJoypad:new(x, y, w, h)
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.8 }
  o.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
  o.widgetTextureColor = { r = 1, g = 1, b = 1, a = 1 }
  o.titlebarbkg, o.statusbarbkg, o.resizeimage = tex("vanilla/titlebar"), tex("vanilla/statusbar"), tex("vanilla/resize")
  o.title, o.resizable, o.drawFrame, o.background = "Diario", true, true, true
  return o
end

-- ISPanel:prerender (ISPanel.lua:18-23, variantes Static) herdado por ISUserPanelUI
function ISPanel:prerender()
  if self.background then
    self:drawRectStatic(0, 0, self.width, self.height, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b)
    self:drawRectBorderStatic(0, 0, self.width, self.height, self.borderColor.a, self.borderColor.r, self.borderColor.g, self.borderColor.b)
  end
end
ISUserPanelUI = ISPanel:derive("ISUserPanelUI")           -- sem prerender proprio: usa o do ISPanel
function __newUserPanel(x, y)
  local o = ISUserPanelUI:new(x, y, 230, 100)
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.8 }
  o.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
  o.background = true
  return o
end
-- painel com prerender proprio (par corpo+contorno nao estatico): ISFactionUI.lua:235-237
ISFactionUI = ISPanel:derive("ISFactionUI")
function ISFactionUI:prerender()
  self:drawRect(0, 0, self.width, self.height, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b)
  self:drawRectBorder(0, 0, self.width, self.height, self.borderColor.a, self.borderColor.r, self.borderColor.g, self.borderColor.b)
  self:drawText("Faccao Refugio", 8, 6, 1, 1, 1, 1, UIFont.Small)
end
function __newFaction(x, y)
  local o = ISFactionUI:new(x, y, 230, 100)
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.8 }
  o.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
  return o
end
-- ISTextBox (ISTextBox.lua:8-60 e 145-163)
ISTextBox = ISPanel:derive("ISTextBox")
package.loaded["ISUI/ISTextBox"] = true
function ISTextBox:initialise()
  self.yes = vbtn(self.width / 2 - 105, self.height - 34, 100, 24, "Ok", "OK"); self:addChild(self.yes)
  self.no = vbtn(self.width / 2 + 5, self.height - 34, 100, 24, "Cancelar", "CANCEL"); self:addChild(self.no)
end
function ISTextBox:titleBarHeight() return 20 end
function ISTextBox:prerender()
  self.backgroundColor.a = 0.8
  self:drawRect(0, 0, self.width, self.height, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b)
  local th = self:titleBarHeight()
  self:drawTextureScaled(self.titlebarbkg, 2, 1, self:getWidth() - 4, th - 2, 1, 1, 1, 1)
  self:drawRectBorder(0, 0, self.width, self.height, self.borderColor.a, self.borderColor.r, self.borderColor.g, self.borderColor.b)
  self:drawTextCentre("Nome da base", self:getWidth() / 2, 3, 1, 1, 1, 1, UIFont.Small)
end
function __newTextBox(x, y)
  local o = ISTextBox:new(x, y, 290, 110)
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.8 }
  o.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
  o.titlebarbkg = tex("vanilla/titlebar")
  o:initialise()
  return o
end
-- ISModalRichText (ISModalRichText.lua:94-96)
ISModalRichText = ISPanel:derive("ISModalRichText")
function ISModalRichText:prerender()
  self:drawRect(0, 0, self.width, self.height, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b)
  self:drawRectBorder(0, 0, self.width, self.height, self.borderColor.a, self.borderColor.r, self.borderColor.g, self.borderColor.b)
  self:drawText("Texto rico de ajuda", 8, 8, 1, 1, 1, 1, UIFont.Small)
end
function __newRich(x, y)
  local o = ISModalRichText:new(x, y, 200, 100)
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.9 }
  o.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
  return o
end
-- Minimapa: ISMiniMapOuter:prerender (ISMiniMap.lua:462-463, Static) e ISMiniMapTitleBar:prerender (354-357)
ISMiniMapOuter = ISPanel:derive("ISMiniMapOuter")
function ISMiniMapOuter:prerender()
  self:drawRectStatic(0, 0, self.width, self.height, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b)
  self:drawRectBorderStatic(0, 0, self.width, self.height, self.borderColor.a, self.borderColor.r, self.borderColor.g, self.borderColor.b)
end
ISMiniMapTitleBar = ISPanel:derive("ISMiniMapTitleBar")
function ISMiniMapTitleBar:titleBarHeight() return 16 end
function ISMiniMapTitleBar:prerender()
  local th = self:titleBarHeight()
  self:drawTextureScaled(self.titlebarbkg, 1, 1, self:getWidth() - 2, th - 2, 1, 1, 1, 1)
end
function __newMinimap(x, y)
  local o = ISMiniMapOuter:new(x, y, 150, 100)
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.8 }
  o.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
  local bar = ISMiniMapTitleBar:new(0, 0, 150, 16)
  bar.titlebarbkg = tex("vanilla/titlebar")
  o:addChild(bar)
  bar.parent = o
  return o, bar
end

-- originais guardados ANTES de carregar as skins (referencia "vanilla")
__orig = {
  panel = {
    user = ISPanel.prerender, faction = ISFactionUI.prerender, textbox = ISTextBox.prerender,
    rich = ISModalRichText.prerender, minimap = ISMiniMapOuter.prerender, minibar = ISMiniMapTitleBar.prerender,
    textbox_init = ISTextBox.initialise,
  },
  win = { prerender = ISCollapsableWindow.prerender, render = ISCollapsableWindow.render, createChildren = ISCollapsableWindow.createChildren,
          jprerender = ISCollapsableWindowJoypad.prerender, jrender = ISCollapsableWindowJoypad.render,
          jcreateChildren = ISCollapsableWindowJoypad.createChildren },
  tabs = { render = ISTabPanel.render },
  health = { doDrawItem = ISHealthBodyPartListBox.doDrawItem },
  mech = { doDrawItem = ISVehicleMechanics.doDrawItem },
  page = { prerender = ISInventoryPage.prerender, render = ISInventoryPage.render },
  pane = { renderdetails = ISInventoryPane.renderdetails },
  menu = { render = ISContextMenu.render },
  tipinv = { render = ISToolTipInv.render }, tip = { render = ISToolTip.render },
  modal = { initialise = ISModalDialog.initialise, prerender = ISModalDialog.prerender },
  death = { createChildren = ISPostDeathUI.createChildren },
}
'''

SKINS = ("inventory", "menu", "tooltip", "dialogs", "windows", "lists", "panels")
OVERRIDE_FIELDS = ("drawRect", "drawRectBorder", "drawTextureScaled", "drawRectBorderStatic", "drawRectStatic")

lua.execute(REPLICAS)
for mod in ("Inventory", "ContextMenu", "Tooltip", "Dialogs", "Windows", "Panels"):
    lua.execute(f'require "RZUI/Skin/{mod}"')
print("Skins carregadas sobre as replicas do vanilla.")


def set_skins(on: bool):
    for s in SKINS:
        lua.execute(f'PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("skin_{s}").value = {"true" if on else "false"}')


def reset_skin_state():
    for s in SKINS:
        lua.execute(f'RZUI.Skin.state["{s}"].errors = 0; RZUI.Skin.state["{s}"].disabled = false')


SCENE = r'''
function __scene(mode)
  local call = function(obj, class, method)
    if mode == "vanilla" then __orig[class][method](obj) else obj[method](obj) end
  end
  local page = __newPage(40, 40, 400, 300)
  local pane = __newPane(page)
  local menu = __newMenu(470, 50)
  local tipInv, tip = __newTips(470, 250)
  local modal = __newModal(700, 50)
  local death = __newDeath(780, 200)
  __objs = { page, pane, menu, tipInv, tip, modal, death }

  -- dialogos: initialise de novo para respeitar o modo (a replica ja rodou 1x em __newModal)
  if mode == "vanilla" then __orig.modal.initialise(modal) end

  call(page, "page", "prerender")
  call(pane, "pane", "renderdetails")
  for _, b in ipairs({ pane.filterMenu, pane.nameHeader, pane.typeHeader }) do
    if mode == "vanilla" then ISButton.prerender(b) else b:prerender() end
    b:render()
  end
  call(page, "page", "render")
  call(menu, "menu", "render")
  call(tipInv, "tipinv", "render")
  call(tip, "tip", "render")
  call(modal, "modal", "prerender")
  for _, b in ipairs({ modal.yes, modal.no }) do b:prerender(); b:render() end
  for _, b in ipairs({ death.buttonRespawn, death.buttonExit, death.buttonQuit }) do b:prerender(); b:render() end

  -- janela do personagem (moldura + abas) e listas de saude / mecanica
  local win = __newWin(40, 350, 400, 190)
  local tabs = __newTabs(win)
  local lbH, lbV = __newLists(470, 350)
  __objs[8], __objs[9], __objs[10], __objs[11] = win, tabs, lbH, lbV
  call(win, "win", "prerender")
  call(tabs, "tabs", "render")
  call(win, "win", "render")
  local rows = { { itemindex = 1, height = 20, name = "Cabeca", linked = true }, { itemindex = 2, height = 20, name = "Torso" },
                 { itemindex = 3, height = 20, name = "Mao esquerda" } }
  for i, item in ipairs(rows) do
    local y = (i - 1) * 22
    if mode == "vanilla" then
      __orig.health.doDrawItem(lbH, y, item, false)
      __orig.mech.doDrawItem(lbV, y, item, false)
    else
      lbH:doDrawItem(y, item, false)
      ISVehicleMechanics.doDrawItem(lbV, y, item, false)
    end
  end
  -- botoes da barra da janela (criados por createChildren) e janela "Joypad" (copia as funcoes)
  if mode == "vanilla" then __orig.win.createChildren(win) else win:createChildren() end
  for _, b in ipairs({ win.closeButton, win.infoButton, win.pinButton, win.collapseButton }) do
    if b.visible then b:prerender(); b:render() end
  end
  local joy = __newJoy(1040, 350, 220, 170)
  __objs[12] = joy
  if mode == "vanilla" then
    __orig.win.jprerender(joy); __orig.win.jrender(joy)
  else
    joy:prerender(); joy:render()
  end

  -- paineis com moldura propria, caixa de texto, texto rico e minimapa
  local userPanel = __newUserPanel(40, 570)
  local faction = __newFaction(290, 570)
  local textBox = __newTextBox(540, 570)
  local rich = __newRich(850, 570)
  local minimap, minibar = __newMinimap(1070, 570)
  __objs[13], __objs[14], __objs[15], __objs[16], __objs[17], __objs[18] = userPanel, faction, textBox, rich, minimap, minibar
  if mode == "vanilla" then
    __orig.panel.user(userPanel); __orig.panel.faction(faction); __orig.panel.textbox(textBox)
    __orig.panel.rich(rich); __orig.panel.minimap(minimap); __orig.panel.minibar(minibar)
  else
    userPanel:prerender(); faction:prerender(); textBox:prerender(); rich:prerender(); minimap:prerender(); minibar:prerender()
  end
  for _, b in ipairs({ textBox.yes, textBox.no }) do b:prerender(); b:render() end
  return modal, death
end
'''
lua.execute(SCENE)


def run_scene(mode):
    ops.clear()
    lua.execute(f'__scene("{mode}")')
    return list(ops)


def norm(op_list):
    return [tuple(round(v, 4) if isinstance(v, float) else v for v in o) for o in op_list]


def check_off_equals_vanilla():
    set_skins(False)
    reset_skin_state()
    # com a skin desligada, os botoes dos dialogos nao mudam de metatable
    v = norm(run_scene("vanilla"))
    w = norm(run_scene("wrapped"))
    check(v == w, "skin DESLIGADA nao reproduz o vanilla (ops diferentes)")
    print(f"1) skins desligadas: {len(v)} operacoes, identicas ao vanilla")
    return v


def count(op_list, pred):
    return sum(1 for o in op_list if pred(o))


def check_on_replaces(vanilla):
    set_skins(True)
    reset_skin_state()
    s = norm(run_scene("wrapped"))
    check(s != vanilla, "skin LIGADA nao mudou nada")
    acc = K.lua.eval("RZUI.T.color.accent")
    ar, ag, ab = round(acc["r"], 4), round(acc["g"], 4), round(acc["b"], 4)

    def is_accent(o):
        return o[0] == "rect" and (o[6], o[7], o[8]) == (ar, ag, ab)

    # vanilla: linha selecionada branca 0.20 existe; skin: some e vira barra vermelha de 3 px.
    # (o divisor de equipados, branco 0.2 de 1 px de altura, nao e linha e continua vanilla)
    sel = lambda o: o[0] == "rect" and o[5:9] == (0.2, 1.0, 1.0, 1.0) and o[4] > 1
    check(count(vanilla, sel) >= 1 and count(s, sel) == 0, "linha selecionada vanilla (branco 0.20) nao foi trocada")
    check(count(s, lambda o: o[0] == "rect" and o[5:9] == (0.2, 1.0, 1.0, 1.0) and o[4] == 1) == 1,
          "o divisor de equipados deveria ficar vanilla")
    check(count(s, lambda o: is_accent(o) and o[3] == 3) >= 2, "faltam barras vermelhas de 3 px (selecao da lista e do menu)")
    check(count(s, lambda o: is_accent(o) and o[4] == 2) >= 2, "faltam linhas vermelhas de 2 px (titulo e dialogo)")
    # nao reconhecidas seguem vanilla: calor (0.2, 0.6, 0, 0) e 'nao pode soltar' (0.20, 1, 0, 0)
    check(count(s, lambda o: o[0] == "rect" and o[5:9] == (0.2, 0.6, 0.0, 0.0)) == 1, "linha de calor deveria ficar vanilla")
    check(count(s, lambda o: o[0] == "rect" and o[5:9] == (0.2, 1.0, 0.0, 0.0)) == 1, "linha 'nao pode soltar' deveria ficar vanilla")
    # menu: borda de linha (0.15, 0.9, 0.9, 1) some
    check(count(s, lambda o: o[0] == "border" and o[5:9] == (0.15, 0.9, 0.9, 1.0)) == 0, "borda de linha do menu deveria sumir")
    # nenhum desenho vanilla das texturas de barra de titulo e de status
    check(count(s, lambda o: o[0] == "tex" and o[1].startswith("vanilla/titlebar")) == 0, "textura da barra de titulo vanilla ainda desenhada")
    check(count(s, lambda o: o[0] == "tex" and o[1].startswith("vanilla/statusbar")) == 0, "textura da barra de status vanilla ainda desenhada")
    check(count(s, lambda o: o[0] == "tex" and o[1].startswith("vanilla/resize")) == 3, "icones de redimensionar (inventario, janela e janela Joypad) deveriam ficar vanilla")
    # abas: texturas vanilla de aba somem; ha 1 aba ativa + indicador, e as de hover viram fill do kit
    check(count(vanilla, lambda o: o[0] == "tex" and o[1].startswith("vanilla/tab")) >= 6, "replica de abas nao desenhou o esperado")
    check(count(s, lambda o: o[0] == "tex" and o[1].startswith("vanilla/tab")) == 0, "texturas vanilla de aba ainda desenhadas")
    # listas: linhas selecionadas/hover do vanilla (0.1 / 0.2 / 0.05 brancos) somem
    check(count(s, lambda o: o[0] == "rect" and o[5:9] == (0.1, 1.0, 1.0, 1.0)) == 0, "linha selecionada da mecanica nao foi trocada")
    check(count(s, lambda o: o[0] == "rect" and o[5:9] == (0.05, 1.0, 1.0, 1.0)) == 0, "linha sob o mouse das listas nao foi trocada")
    check(count(s, lambda o: o[0] == "border" and o[5:9] == (1.0, 1.0, 1.0, 1.0)) == 0, "contorno branco da parte selecionada nao foi trocado")
    # paineis (Fase 4): corpos e contornos de painel inteiro trocados, inclusive os que herdam ISPanel:prerender
    # (variante Static), a caixa de texto, o texto rico, o minimapa e a janela Joypad (copia das funcoes)
    big_body = lambda o: o[0] == "rect" and o[5:9] == (0.8, 0.0, 0.0, 0.0) and o[3] >= 100 and o[4] >= 60
    check(count(vanilla, big_body) >= 5 and count(s, big_body) == 0, "corpos de painel (preto 0.8) nao foram trocados")
    gray_border = lambda o: o[0] == "border" and o[5:9] == (1.0, 0.4, 0.4, 0.4)
    check(count(vanilla, gray_border) >= 8 and count(s, gray_border) == 0, "contornos cinza 0.4 de painel/janela nao foram trocados")
    check(lua.eval("getmetatable(__objs[8].closeButton) == RZUI.SkinButton and __objs[8].closeButton.kind == 'ghost' "
                   "and __objs[8].closeButton.iconName == 'close'"), "botao fechar da barra nao virou SkinButton ghost com icone")
    check(lua.eval("getmetatable(__objs[15].yes) == RZUI.SkinButton and __objs[15].yes.kind == 'primary'"),
          "botao Ok da caixa de texto nao virou primario")
    # botoes da barra (14 px na replica = titulo de 16 px - 2, como no vanilla): o icone tem de ficar DENTRO de cada botao
    for name in ("closeButton", "collapseButton"):
        bx, by = lua.eval(f"__objs[8].{name}:absX()"), lua.eval(f"__objs[8].{name}:absY()")
        bw, bh = lua.eval(f"__objs[8].{name}.width"), lua.eval(f"__objs[8].{name}.height")
        icons = [o for o in s if o[0] == "tex" and "/icons/" in o[1] and bx <= o[2] < bx + bw + 20 and by - 2 <= o[3] <= by + bh]
        mine = [o for o in icons if bx - 1 <= o[2] and o[2] + o[4] <= bx + bw + 1 and by - 1 <= o[3] and o[3] + o[5] <= by + bh + 1]
        check(len(mine) >= 1, f"icone do botao {name} ({bw}x{bh}) esta fora do botao: {icons}")
    # janela: moldura vanilla de titulo trocada (barra de titulo dos dois tipos de janela)
    check(count(vanilla, lambda o: o[0] == "tex" and o[1].startswith("vanilla/titlebar")) == 5, "replica deveria ter 5 texturas de titulo")
    # cantos arredondados do kit apareceram
    check(count(s, lambda o: o[0] == "tex" and "RZUI/corners" in o[1]) >= 20, "cantos arredondados do kit nao apareceram")
    # texto nao e tocado
    nonempty = lambda o: o[0] == "text" and o[1] != ""   # os 4 botoes da barra (titulo vazio) nao desenham texto\n    check(count(s, nonempty) == count(vanilla, nonempty), "skin alterou a quantidade de textos")
    # dialogos viram RZUI.Button
    check(lua.eval("getmetatable(__objs[6].yes) == RZUI.SkinButton"), "botao Sim nao virou RZUI.SkinButton")
    check(lua.eval('__objs[6].yes.kind') == "primary" and lua.eval('__objs[6].no.kind') == "neutral", "tipos dos botoes do dialogo errados")
    check(lua.eval('getmetatable(__objs[7].buttonRespawn) == RZUI.SkinButton and __objs[7].buttonRespawn.kind == "primary"'),
          "botao Renascer nao virou primario")
    print(f"2) skins ligadas: {len(s)} operacoes; selecao/titulo/dialogo/menu trocados, calor e 'nao soltar' intactos")
    return s


def check_no_residue():
    leftovers = lua.execute(f'''
      local out = {{}}
      for i, o in ipairs(__objs) do
        for _, f in ipairs({{ "drawRect", "drawRectBorder", "drawTextureScaled", "drawRectBorderStatic", "drawRectStatic" }}) do
          if rawget(o, f) ~= nil then table.insert(out, i .. ":" .. f) end
        end
      end
      return table.concat(out, ",")
    ''')
    check(leftovers == "", f"sobreposicoes temporarias ficaram nas instancias: {leftovers}")
    print("3) nenhuma sobreposicao temporaria sobrou nas instancias")


def check_forced_error(vanilla):
    set_skins(True)
    reset_skin_state()
    # o kit passa a falhar em TODA primitiva de desenho
    lua.execute('''
      __saved = { fill = RZUI.Draw.fill, outline = RZUI.Draw.outline, rect = RZUI.Draw.rect, line = RZUI.Draw.accentLine }
      local boom = function() error("erro forcado do kit") end
      RZUI.Draw.fill, RZUI.Draw.outline, RZUI.Draw.rect, RZUI.Draw.accentLine = boom, boom, boom, boom
      RZUI.Skin.log = {}
    ''')
    try:
        # os botoes dos dialogos vem de initialise (nao usa D.*), entao so comparamos o desenho dos paineis
        s = norm(run_scene("wrapped"))
    finally:
        lua.execute('''
          RZUI.Draw.fill, RZUI.Draw.outline, RZUI.Draw.rect, RZUI.Draw.accentLine =
            __saved.fill, __saved.outline, __saved.rect, __saved.line
        ''')
    n_err = lua.eval("#RZUI.Skin.log")
    check(n_err > 0, "o erro forcado nao foi registrado em Skin.log")
    states = {s_: (lua.eval(f'RZUI.Skin.state["{s_}"].errors'), lua.eval(f'RZUI.Skin.state["{s_}"].disabled')) for s_ in SKINS}
    for name, (errs, dis) in states.items():
        check(errs >= 3 and dis is True, f"skin '{name}' deveria estar desativada apos erros forcados (erros={errs}, desativada={dis})")
    # segundo quadro: skins desativadas -> wrappers chamam o original direto. Os botoes dos dialogos
    # sao criados em initialise (ja desativado => ISButton vanilla), entao a cena toda deve ser vanilla.
    lua.execute("RZUI.Skin.log = {}")
    s2 = norm(run_scene("wrapped"))
    check(s2 == vanilla, "com as skins desativadas por erro, a cena nao voltou ao vanilla identico")
    check(lua.eval("#RZUI.Skin.log") == 0, "skins desativadas ainda registraram erros")
    reset_skin_state()
    print(f"4) erro forcado: {n_err} falha(s) registradas, as {len(SKINS)} skins se desativaram apos {lua.eval('RZUI.Skin.MAX_ERRORS')} erros "
          f"e o visual voltou ao vanilla")


def check_vanilla_error_propagates():
    set_skins(True)
    reset_skin_state()
    lua.execute('''
      __Boom = ISPanel:derive("Boom")
      function __Boom:render() error("vanilla boom") end
    ''')
    lua.execute('RZUI.Skin.wrap("tooltip", __Boom, "render", function(orig, self, ...) return orig(self, ...) end)')
    before = lua.eval('RZUI.Skin.state["tooltip"].errors')
    res =lua.eval('(function() local o = __Boom:new(0,0,10,10); local ok, e = pcall(function() o:render() end); return tostring(e) end)()')
    check("vanilla boom" in res, f"erro do vanilla nao foi repassado intacto: {res}")
    check(lua.eval('RZUI.Skin.state["tooltip"].errors') == before, "erro do vanilla foi contado como falha da skin")
    print("5) erro do proprio vanilla repassado intacto e nao contado contra a skin")


def check_dialog_buttons_when_off():
    set_skins(False)
    reset_skin_state()
    run_scene("wrapped")
    check(lua.eval("getmetatable(__objs[6].yes) == ISButton"), "com a skin desligada o botao nao deveria mudar de metatable")
    set_skins(True)
    print("6) dialogos: com a skin desligada os botoes continuam ISButton vanilla")


def _standin_tex_img(path):
    """Texturas vanilla simuladas na previa (cinza escuro, como as barras do jogo); resto = do kit."""
    from PIL import Image
    if path.startswith("vanilla/"):
        color = {"vanilla/titlebar": (58, 58, 58), "vanilla/statusbar": (46, 46, 46),
                 "vanilla/tabSel": (96, 96, 96), "vanilla/tabUnsel": (40, 40, 40)}.get(path, (140, 140, 140))
        return Image.new("RGBA", (8, 8), color + (255,))
    return _real_tex_img(path)


_real_tex_img = K.tex_img


def previews(outdir):
    K.tex_img = _standin_tex_img
    crop = (20, 20, 1260, 700)
    set_skins(False)
    reset_skin_state()
    K.rasterize(run_scene("wrapped"), "scene_vanilla.png", outdir, crop=crop, scale=1)
    set_skins(True)
    reset_skin_state()
    K.rasterize(run_scene("wrapped"), "scene_skin.png", outdir, crop=crop, scale=1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    vanilla = check_off_equals_vanilla()
    check_on_replaces(vanilla)
    check_no_residue()
    check_forced_error(vanilla)
    check_vanilla_error_propagates()
    check_dialog_buttons_when_off()
    previews(args.out)
    print(f"imagens em {args.out}")
    if failures:
        print(f"\n{len(failures)} FALHA(S)")
        sys.exit(1)
    print("\nTodos os testes de skins passaram.")


if __name__ == "__main__":
    main()
