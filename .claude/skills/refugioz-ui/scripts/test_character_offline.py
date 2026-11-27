#!/usr/bin/env python3
"""Teste offline da skin da JANELA DO PERSONAGEM (RZUI/Skin/Character.lua, opcao skin_character).

Onde da, carrega o Lua REAL do jogo instalado (ISCharacterScreen, ISCharacterInfo,
ISSkillProgressBar, ISCharacterProtection) sobre o motor de UI simulado, com um personagem falso;
Saude, Temperatura e a faixa de abas usam REPLICAS das linhas de desenho do vanilla (conferidas
por check_vanilla_skins.py). Confere:
  1. abas: so a ativa mostra o nome; as outras viram icone e tudo cabe; desligada volta as larguras;
  2. informacoes: icone em cada rotulo, retrato com fundo do kit, linha vermelha sob o nome,
     cartoes de estatistica (com os valores) no lugar das 3 linhas e altura que cabe os cartoes;
     xOffset volta ao valor original depois do quadro;
  3. habilidades: faixa com icone por categoria e quadradinhos dourados = nivel do personagem;
  4. saude: coracao + barra de vida; dica com icone;
  5. protecao: icones de mordida/arranhao, porcentagem nas cores do kit e largura ESTAVEL;
  6. temperatura: icones nos titulos e quadro arredondado;
  7. skin desligada: nenhum icone/arte do kit nas abas (vanilla);
  8. previas PNG de cada aba (ligada) e da aba Informacoes desligada.

Requisitos: pip install lupa pillow. Uso: python test_character_offline.py [--out DIR] [--game DIR]
"""
import argparse
import pathlib
import sys
import tempfile

import test_kit_offline as K

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
DEFAULT_GAME = pathlib.Path(r"C:\Program Files (x86)\Steam\steamapps\common\ProjectZomboid")

ap = argparse.ArgumentParser()
ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
ap.add_argument("--game", type=pathlib.Path, default=DEFAULT_GAME)
ARGS = ap.parse_args()
XP = ARGS.game / "media" / "lua" / "client" / "XpSystem" / "ISUI"
if not XP.exists():
    print(f"jogo nao encontrado em {ARGS.game}; teste pulado (use --game).")
    sys.exit(0)

# textura desconhecida (do jogo) = quadrado cinza na previa
from PIL import Image  # noqa: E402
_orig_tex = K.tex_img


def _tex_img(path):
    if (K.MOD / path).exists():
        return _orig_tex(path)
    if path not in K.tex_cache:
        K.tex_cache[path] = Image.new("RGBA", (8, 8), (150, 150, 150, 255))
    return K.tex_cache[path]


K.tex_img = _tex_img

PT = {
    "IGUI_char_Weight": "Peso", "IGUI_char_Traits": "Traços", "IGUI_char_HairStyle": "Cabelo",
    "IGUI_char_BeardStyle": "Barba", "IGUI_char_Favourite_Weapon": "Arma Favorita",
    "IGUI_char_Zombies_Killed": "Zumbis Mortos", "IGUI_char_Survived_For": "Tempo de Sobrevivência",
    "IGUI_char_Age": "Idade", "IGUI_char_Sex": "Sexo", "IGUI_char_Male": "Masculino", "IGUI_char_Female": "Feminino",
    "IGUI_PlayerStats_Change": "Alterar", "IGUI_LiteratureUI_Title": "Receitas e Mídias Descobertas",
    "IGUI_health_Part": "Parte", "IGUI_health_Bite": "Mordida", "IGUI_health_Scratch": "Arranhão",
    "IGUI_health_Overall_Body_Status": "Estado geral do corpo", "IGUI_health_RightClickTreatement": "Clique direito numa parte do corpo para tratar",
    "IGUI_Temp_CoreTemp": "Temperatura corporal", "IGUI_Temp_BodyHeat": "Calor do corpo",
    "ContextMenu_Fitness": "Condicionamento", "IGUI_Temp_AdvView": "Visão avançada",
    "XP_Info": "Informações", "XP_Skills": "Habilidades", "XP_Health": "Saúde", "XP_Protection": "Proteção", "XP_Temperature": "Temperatura",
}
lua.globals().__pt = lua.table_from(PT)

lua.execute(r'''
function getText(k, ...) return __pt[k] or k end
local function tex(p, w, h) return { path = p, getWidth = function() return w or 16 end, getHeight = function() return h or 16 end,
  getHeightOrig = function() return h or 18 end } end
__tex = tex
function getTexture(p)
  if __tex_exists(p) then return tex(p) end
  return tex(p)
end
function ISUIElement:drawTexture(t, x, y, a, r, g, b)
  if not t then return end
  __rec("tex", t.path, self:absX() + x, self:absY() + y, t:getWidth(), t:getHeight(), a, r, g, b)
end
function ISUIElement:setWidthAndParentWidth(w) self.width = w end
function ISUIElement:setHeightAndParentHeight(h) self.height = h end
function ISUIElement:getRight() return self.x + self.width end
function ISUIElement:getBottom() return self.y + self.height end
function ISUIElement:setScrollHeight(h) self.scrollHeight = h end
function ISUIElement:getAbsoluteX() return self:absX() end
function ISUIElement:getAbsoluteY() return self:absY() end
function ISUIElement:noBackground() self.background = false end
function ISUIElement:removeChild(c)
  for i = #self.children, 1, -1 do if self.children[i] == c then table.remove(self.children, i) end end
end
function ISUIElement:setMouseOverText() end
function ISButton:setTitle(t) self.title = t end
function getPerformance() return { getFramerate = function() return 60 end, getUIRenderFPS = function() return 60 end } end
luautils = { round = function(v, n) local m = 10 ^ (n or 0); return math.floor(v * m + 0.5) / m end }
function round(v, n) if (n or 0) == 0 then return math.floor(v + 0.5) end local m = 10 ^ n; return math.floor(v * m + 0.5) / m end
function isDebugEnabled() return false end
function isClient() return false end
function instanceof(o, c) return true end
function getSpecificPlayer() return __char end
UIManager.getClock = function() return { isDateVisible = function() return true end } end
UIManager.getMillisSinceLastRender = function() return 16 end
local core = getCore()
function getCore() local c = core; c.getOptionFontSizeReal = function() return 2 end
  c.getGoodHighlitedColor = function() return { getR = function() return 0.4 end, getG = function() return 0.9 end, getB = function() return 0.4 end } end
  c.getBadHighlitedColor = function() return { getR = function() return 0.9 end, getG = function() return 0.3 end, getB = function() return 0.3 end } end
  c.isTutorial = function() return false end
  return c end
Events = setmetatable(Events or {}, { __index = function(t, k) local e = { Add = function() end }; rawset(t, k, e); return e end })
ISPanelJoypad = ISPanel:derive("ISPanelJoypad")
ISUI3DModel = ISPanel:derive("ISUI3DModel")
for _, f in ipairs({ "setOutfitName", "setState", "setDirection", "setIsometric", "setCharacter", "setSurvivorDesc" }) do ISUI3DModel[f] = function() end end
ISImage = ISPanel:derive("ISImage")
function ISImage:new(x, y, w, h, t) local o = ISPanel.new(self, x, y, w, h); o.texture = t; return o end
function ISImage:render() if self.texture then self:drawTextureScaled(self.texture, 0, 0, self.width, self.height, 1, 1, 1, 1) end end
for _, m in ipairs({ "ISUI/ISPanelJoypad", "ISUI/ISUI3DModel", "ISUI/ISPanel", "ISUI/ISButton", "ISUI/ISTabPanel" }) do package.loaded[m] = true end
IsoDirections = { S = 4 }

-- personagem falso (valores do print do dono)
local perkLevels = {}
__char = {
  isFemale = function() return false end,
  getDescriptor = function() return { getForename = function() return "Joe" end, getSurname = function() return "Salgado" end } end,
  getNutrition = function() return { getWeight = function() return 80 end, isIncWeight = function() return false end,
    isIncWeightLot = function() return false end, isDecWeight = function() return false end } end,
  getZombieKills = function() return 307 end,
  getTimeSurvived = function() return "1 mês, 21 dias, 22 horas" end,
  getPerkLevel = function(self, t) return perkLevels[t] or 0 end,
  getXp = function() return {
    getPerkBoost = function(_, t) return t == "Carpentry" and 3 or 1 end,
    getMultiplier = function(_, t) return t == "Sprinting" and 1 or 0 end,
    getXP = function(_, t) return (perkLevels[t] or 0) * 100 + 55 end,
  } end,
  getBodyPartClothingDefense = function(self, i, bite) return ({ 0, 12, 45, 80, 0, 30, 5 })[(i % 7) + 1] * (bite and 1 or 0.6) end,
  getBodyDamage = function() return { getHealth = function() return 62 end } end,
}
__perkLevels = perkLevels
''')

for f in ("ISSkillProgressBar", "ISCharacterScreen", "ISCharacterInfo", "ISCharacterProtection"):
    lua.execute(f'dofile([[{(XP / (f + ".lua")).as_posix()}]])')
    lua.execute(f'package.loaded["XpSystem/ISUI/{f}"] = true')

# replicas: Saude, Temperatura e faixa de abas (mesmas chamadas de desenho do vanilla)
lua.execute(r'''
ISHealthPanel = ISPanelJoypad:derive("ISHealthPanel")
package.loaded["XpSystem/ISUI/ISHealthPanel"] = true
function ISHealthPanel:createChildren()
  self.healthPanel = ISPanel:new(11, 11, 123, 302); self:addChild(self.healthPanel)
  self.fitness = ISButton:new(self.healthPanel:getRight() + 10, 11, 120, 20, getText("ContextMenu_Fitness"), self, nil)
  self.fitness:initialise(); self:addChild(self.fitness)
end
function ISHealthPanel:getPatient() return __char end
-- ISHealthPanel.lua:431-463
function ISHealthPanel:render()
  local fontHgt = getTextManager():getFontHeight(UIFont.Small)
  local y = self.healthPanel.y
  self.fitness:setY(y)
  y = y + 10 + fontHgt + 6
  self:drawText(getText("IGUI_health_Overall_Body_Status"), self.healthPanel:getRight() + 10, y, 1.0, 1.0, 1.0, 1.0, UIFont.Small)
  y = y + fontHgt
  local t = math.max((100 - 62) / 100, 0.2)
  self:drawText("Ferido levemente", self.healthPanel:getRight() + 10, y, 1.0, 1.0 - t, 1.0 - t, 1.0, UIFont.Small)
  self:drawText(getText("IGUI_health_RightClickTreatement"), 10, self.height - 10 - fontHgt, 1, 1, 1, 1, UIFont.Small)
end

ISLabel = ISPanel:derive("ISLabel")
function ISLabel:new(x, y, h, name, r, g, b, a, font, left)
  local o = ISPanel.new(self, x, y, 0, h); o.name = name; o.font = font; o.r, o.g, o.b, o.a = r, g, b, a; o.left = left; return o
end
function ISLabel:prerender()
  local fh = getTextManager():getFontHeight(self.font)
  if self.center then self:drawTextCentre(self.name, 0, (self.height - fh) / 2, self.r, self.g, self.b, self.a, self.font)
  else self:drawText(self.name, 0, (self.height - fh) / 2, self.r, self.g, self.b, self.a, self.font) end
end

ISClothingInsPanel = ISPanelJoypad:derive("ISClothingInsPanel")
package.loaded["XpSystem/ISUI/ISClothingInsPanel"] = true
function ISClothingInsPanel:createChildren()
  self.bodyOutline = __tex("defense/base", 123, 302)
  self.coreRectangleX = 123 + 21
  self.coreRectangleW = self.width - self.coreRectangleX - 11
  self.bpAnchorX, self.bpAnchorY, self.bpPanelY = 123, 50, 11
  local c = { r = 1, g = 1, b = 1, a = 1 }
  local cx = self.coreRectangleX + self.coreRectangleW / 2
  self.labelCoreTemp = ISLabel:new(cx, 20, 20, getText("IGUI_Temp_CoreTemp") .. " (36.6)", 1, 1, 1, 1, UIFont.Small, true)
  self.labelCoreTemp.center = true; self:addChild(self.labelCoreTemp)
  self.coreTemperatureBar = ISPanel:new(self.coreRectangleX + 11, 64, self.coreRectangleW - 22, 10)
  self.coreTemperatureBar.render = function(p) p:drawRect(0, 0, p.width, p.height, 1, 0.9, 0.5, 0.2) end
  self:addChild(self.coreTemperatureBar)
  self.labelCoreHeat = ISLabel:new(cx, 90, 20, getText("IGUI_Temp_BodyHeat") .. " (real: 1.2)", 1, 1, 1, 1, UIFont.Small, true)
  self.labelCoreHeat.center = true; self:addChild(self.labelCoreHeat)
  self.coreHeatBar = ISPanel:new(self.coreRectangleX + 11, 134, self.coreRectangleW - 22, 10)
  self.coreHeatBar.render = function(p) p:drawRect(0, 0, p.width, p.height, 1, 0.9, 0.5, 0.2) end
  self:addChild(self.coreHeatBar)
  self.coreRectangleH = 160
  self.toggleAdvBtn = ISButton:new(11, 330, self.width - 22, 20, getText("IGUI_Temp_AdvView"), self, nil)
  self.toggleAdvBtn:initialise(); self:addChild(self.toggleAdvBtn)
end
function ISClothingInsPanel:prerender() ISPanel.prerender(self) end
-- ISClothingInsPanel.lua:693-700
function ISClothingInsPanel:render()
  self:drawRectBorder(self.coreRectangleX, 10 + 1, self.width - self.coreRectangleX - 10 - 1, self.coreRectangleH, 1.0, 0.5, 0.5, 0.5)
  self:drawRect(self.bpAnchorX, self.bpPanelY + self.bpAnchorY - 1, self.coreRectangleX - self.bpAnchorX, 3, 1.0, 0.0, 0.0, 0.0)
  self:drawRect(self.bpAnchorX, self.bpPanelY + self.bpAnchorY, self.coreRectangleX - self.bpAnchorX, 1, 1.0, 1.0, 1.0, 1.0)
end

-- faixa de abas (ISTabPanel.lua:95-166, so o laco)
ISTabPanel = ISPanel:derive("ISTabPanel")
ISTabPanel.tabSelected = __tex("vanilla/tabSel"); ISTabPanel.tabUnSelected = __tex("vanilla/tabUnsel")
function ISTabPanel:getTabIndexAtX(mx)
  local x = 1
  for i, v in ipairs(self.viewList) do
    if mx >= x and mx < x + v.tabWidth then return i end
    x = x + v.tabWidth + 1
  end
  return #self.viewList + 1
end
function ISTabPanel:render()
  local x = 1
  for i, v in ipairs(self.viewList) do
    local tw = v.tabWidth
    if v.id == self.activeView.id then
      self:drawTextureScaled(ISTabPanel.tabSelected, x, 0, tw, self.tabHeight - 1, self.tabTransparency, 1, 1, 1)
    else
      self:drawTextureScaled(ISTabPanel.tabUnSelected, x, 0, tw, self.tabHeight - 1, self.tabTransparency, 1, 1, 1)
    end
    self:drawTextCentre(v.name, x + tw / 2, 3, 1, 1, 1, self.textTransparency, UIFont.Small)
    x = x + tw + 1
  end
end
''')

lua.execute('require "RZUI/Skin/Character"')
check(lua.eval('RZUI.Skin.state.character ~= nil'), "skin_character nao foi definida")


def frame(expr):
    ops.clear()
    lua.execute(f"__frame({expr})")
    return list(ops)


def texs(o):
    return [x[1] for x in o if x[0] == "tex"]


def texts(o):
    return [x[1] for x in o if x[0] == "text"]


def icons(o):
    return {p.split("/")[-1].rsplit("_", 1)[0] for p in texs(o) if "/RZUI/icons/" in p}


def set_skin(on):
    lua.execute(f'PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("skin_character").value = {"true" if on else "false"}')


def shot(expr, name, pad=6):
    lua.execute(f"__mousemove({{{expr}}}, -1000, -1000)")
    frame(expr)
    o = frame(expr)
    x, y = lua.eval(f"{expr}:getX()"), lua.eval(f"{expr}:getY()")
    w, h = lua.eval(f"{expr}.width"), lua.eval(f"{expr}.height")
    K.rasterize(o, name, ARGS.out, crop=(int(x) - pad, int(y) - pad, int(x + w) + pad, int(y + h) + pad), scale=1)
    return o


ARGS.out.mkdir(parents=True, exist_ok=True)
K.SCREEN_W, K.SCREEN_H = 1280, 720

# ---------- 1) abas ------------------------------------------------------------------------------
lua.execute(r'''
__tabs = ISTabPanel:new(20, 20, 490, 30); __tabs:initialise()
__tabs.tabHeight = 20; __tabs.tabTransparency = 1; __tabs.textTransparency = 1; __tabs.tabPadX = 10
__tabs.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }; __tabs.borderColor = { r = 0, g = 0, b = 0, a = 0 }
__tabs.viewList = {}
local defs = { { "XP_Info", "ISCharacterScreen" }, { "XP_Skills", "ISCharacterInfo" }, { "XP_Health", "ISHealthPanel" },
  { "XP_Protection", "ISCharacterProtection" }, { "XP_Temperature", "ISClothingInsPanel" } }
for i, d in ipairs(defs) do
  local name = getText(d[1])
  table.insert(__tabs.viewList, { id = i, name = name, view = { Type = d[2] },
    tabWidth = getTextManager():MeasureStringX(UIFont.Small, name) + 10 })
end
__tabs.activeView = __tabs.viewList[1]
__tabs:addToUIManager()
''')
w0 = [lua.eval(f"__tabs.viewList[{i}].tabWidth") for i in range(1, 6)]
o = shot("__tabs", "char_abas.png")
w1 = [lua.eval(f"__tabs.viewList[{i}].tabWidth") for i in range(1, 6)]
check(w1[0] > w0[0] and all(w < 40 for w in w1[1:]), f"so a ativa deveria expandir: {w0} -> {w1}")
check(sum(w1) + 5 <= 490, f"as 5 abas deveriam caber em 490 px: {sum(w1)}")
check({"user", "chart", "heart", "shield", "thermometer"} <= icons(o), f"icones das abas: {icons(o)}")
check(PT["XP_Info"] in texts(o) and PT["XP_Skills"] not in texts(o), "so a aba ativa deveria mostrar o nome")
set_skin(False)
frame("__tabs")
w2 = [lua.eval(f"__tabs.viewList[{i}].tabWidth") for i in range(1, 6)]
check(w2 == w0, f"desligada deveria voltar as larguras originais: {w2} != {w0}")
set_skin(True)
lua.execute("__tabs:removeFromUIManager()")
print("1) abas: ativa = icone + nome, outras = icone; cabem; desligada restaura as larguras")

# ---------- 2) informacoes -----------------------------------------------------------------------
lua.execute(r'''
ISCharacterScreen.loadTraits = function(self)
  self.traits = {}
  for i = 1, 5 do
    local img = ISImage:new(0, 0, 18, 18, __tex("trait" .. i, 18, 18)); img:initialise(); self:addChild(img)
    img.getTexture = function() return __tex("trait", 18, 18) end
    table.insert(self.traits, img)
  end
end
ISCharacterScreen.loadProfession = function(self) self.profession = "Profissão Personalizada"; self.professionTexture = nil end
ISCharacterScreen.traitsChanged = function() return false end
ISCharacterScreen.loadBeardAndHairStyle = function(self) self.hairStyle = "Corte Militar"; self.beardStyle = "Cheia" end
ISCharacterScreen.loadFavouriteWeapon = function(self) self.favouriteWeapon = "Mãos nuas" end
getHairStylesInstance = function() return { FindMaleStyle = function() return { getLevel = function() return 1 end } end,
  FindFemaleStyle = function() return { getLevel = function() return 1 end } end } end
getBeardStylesInstance = function() return { FindStyle = function() return { getLevel = function() return 1 end } end } end
__char.getHumanVisual = function() return { getHairModel = function() return "x" end, getBeardModel = function() return "y" end } end
__info = ISCharacterScreen:new(20, 20, 470, 400, 0)
__info:initialise()   -- o initialise do jogo ja chama create()
__info:addToUIManager()
''')
x0 = lua.eval("__info.xOffset")
o = shot("__info", "char_informacoes.png")
check(lua.eval("__info.xOffset") == x0, "xOffset deveria voltar ao original depois do quadro")
ic = icons(o)
check({"scale", "dna", "scissors", "razor"} <= ic, f"icones dos rotulos: {ic}")
check({"axe", "skull", "hourglass"} <= ic, f"icones dos cartoes: {ic}")
check(any("backgrounds/retrato" in t for t in texs(o)), "retrato sem o fundo do kit")
check("307" in texts(o) and "1 mês, 21 dias, 22 horas" in texts(o), "cartoes sem os valores")
check(PT["IGUI_char_Zombies_Killed"] in texts(o), "cartao sem o rotulo de zumbis")
h_info = lua.eval("__info.height")
tiles_bottom = max(x[2] + x[4] for x in o if x[0] == "rect") - lua.eval("__info:absY()")
check(h_info >= tiles_bottom - 2, f"altura {h_info} deveria cobrir os cartoes ({tiles_bottom})")
acc = [x for x in o if x[0] == "rect" and x[4] == 2 and abs(x[6] - 0.82) < 0.01]
check(acc, "linha vermelha sob o nome ausente")
set_skin(False)
o_off = shot("__info", "char_informacoes_vanilla.png")
check(not any("/RZUI/" in t for t in texs(o_off)), "desligada nao deveria desenhar nada do kit")
check(PT["IGUI_char_Zombies_Killed"] in texts(o_off), "desligada deveria ter o rotulo vanilla")
set_skin(True)
lua.execute("__info:removeFromUIManager()")
print("2) informacoes: icones, retrato, linha sob o nome, cartoes com valores, altura; desligada = vanilla")

# ---------- 3) habilidades -----------------------------------------------------------------------
lua.execute(r'''
local function perk(id, name, parent) return { getId = function() return id end, getType = function() return id end,
  getName = function() return name end, getXpForLevel = function() return 100 end,
  getXp1 = function() return 100 end, getXp2 = function() return 100 end, getXp3 = function() return 100 end,
  getXp4 = function() return 100 end, getXp5 = function() return 100 end, getXp6 = function() return 100 end,
  getXp7 = function() return 100 end, getXp8 = function() return 100 end, getXp9 = function() return 100 end,
  getXp10 = function() return 100 end, isPassiv = function() return parent == "Passiv" end } end
local cats = {
  { perk("Passiv", "Físico"), { perk("Fitness", "Condicionamento", "Passiv"), perk("Strength", "Força", "Passiv") } },
  { perk("Agility", "Agilidade"), { perk("Sprinting", "Corrida"), perk("Sneak", "Furtividade") } },
  { perk("Combat", "Combate"), { perk("Axe", "Machado"), perk("LongBlade", "Lâmina longa") } },
  { perk("Crafting", "Fabricação"), { perk("Carpentry", "Carpintaria"), perk("Cooking", "Culinária") } },
}
__perkLevels.Fitness = 5; __perkLevels.Strength = 5; __perkLevels.Sprinting = 2; __perkLevels.Axe = 4
__perkLevels.Carpentry = 7; __perkLevels.Cooking = 1
__skills = ISPanelJoypad.new(ISCharacterInfo, 20, 20, 470, 400)
__skills.arrow = getTexture("media/ui/ArrowRight.png"); __skills.disabledArrow = getTexture("media/ui/ArrowRight_Disabled.png")
__skills.SkillBarSeparator = getTexture("media/ui/XpSystemUI/SkillBarSeparator.png")
__skills.createChildren = function() end   -- o real monta botoes a partir do PerkFactory do jogo
__skills.char = __char; __skills.playerNum = 0
__skills.sorted, __skills.perks, __skills.buttonList, __skills.collapse, __skills.progressBars = {}, {}, {}, {}, {}
__skills.txtLen = 110; __skills.lastLevelUpTime = 0
for i, c in ipairs(cats) do
  table.insert(__skills.sorted, c[1]); __skills.perks[c[1]:getType()] = c[2]
  local b = ISButton:new(10, 0, 20, 20, "", nil, nil); b:initialise(); __skills:addChild(b); __skills.buttonList[i] = b
end
__skills:addToUIManager()
''')
o = shot("__skills", "char_habilidades.png")
ic = icons(o)
check({"dumbbell", "run", "sword", "hammer"} <= ic, f"icones de categoria: {ic}")
check("chevron_right" in ic, "seta de multiplicador deveria virar o icone do kit")
gold = [x for x in o if x[0] in ("rect", "tex") and abs(x[-3] - 1) < 0.01 and abs(x[-2] - 0.89) < 0.01 and abs(x[-1] - 0.38) < 0.01]
check(len(gold) > 0, "niveis ganhos deveriam ser dourados")
check(not any("SkillUnit_" in t for t in texs(o)), "quadradinhos vanilla nao deveriam ser desenhados")
lua.execute("__skills:removeFromUIManager()")
print("3) habilidades: faixa + icone por categoria, setas do kit, niveis dourados arredondados")

# ---------- 4) saude ------------------------------------------------------------------------------
lua.execute("__health = ISHealthPanel:new(20, 20, 470, 400); __health:initialise(); __health:instantiate(); __health:addToUIManager()")
o = shot("__health", "char_saude.png")
ic = icons(o)
check({"heart", "info", "dumbbell"} <= ic, f"icones da saude: {ic}")
check(lua.eval("getmetatable(__health.fitness) == RZUI.SkinButton"), "botao de condicionamento deveria ser do kit")
lua.execute("__health:removeFromUIManager()")
print("4) saude: coracao + barra de vida, dica com icone, botao do kit")

# ---------- 5) protecao ---------------------------------------------------------------------------
lua.execute(r'''
BodyPartType = { MAX = 7 }
local names = { "Mão esquerda", "Mão direita", "Antebraço esquerdo", "Antebraço direito", "Cabeça", "Pescoço", "Tronco" }
function BodyPartType.ToIndex(v) return v end
function BodyPartType.FromIndex(i) return i end
function BodyPartType.ToString(i) return "P" .. i end
function BodyPartType.getDisplayName(i) return names[(i % 7) + 1] end
ISCharacterProtection.initTextures = function(self) self.bparts = {}; for i = 0, 6 do self.bparts["P" .. i] = true end end
__prot = ISCharacterProtection:new(20, 20, 300, 300, 0)
__prot:initialise(); __prot:create()
__prot.bodyPartPanel = { setValue = function() end, getRgbForValue = function(_, v) return 1, 1, 1 end }
__prot.createChildren = function() end   -- o real cria o diagrama do corpo (objeto do motor)
__prot:addToUIManager()
''')
o = shot("__prot", "char_protecao.png")
ic = icons(o)
check({"tooth", "claw"} <= ic, f"icones da protecao: {ic}")
widths = [lua.eval("__prot.width")]
for _ in range(3):
    frame("__prot")
    widths.append(lua.eval("__prot.width"))
check(len(set(widths)) == 1, f"largura da protecao deveria ser estavel: {widths}")
pct = [x for x in o if x[0] == "text" and str(x[1]).endswith("%")]
check(pct and all(not (abs(x[4] - 1) < 0.01 and abs(x[5] - 1) < 0.01 and abs(x[6] - 1) < 0.01) for x in pct),
      "porcentagens deveriam usar as cores do kit")
lua.execute("__prot:removeFromUIManager()")
print("5) protecao: icones de mordida/arranhao, cores do kit, largura estavel", widths[0])

# ---------- 6) temperatura -----------------------------------------------------------------------
lua.execute("__temp = ISClothingInsPanel:new(20, 20, 470, 360); __temp:initialise(); __temp:instantiate(); __temp:addToUIManager()")
o = shot("__temp", "char_temperatura.png")
ic = icons(o)
check({"thermometer", "flame", "eye"} <= ic, f"icones da temperatura: {ic}")
lua.execute("__temp:removeFromUIManager()")
print("6) temperatura: icones nos titulos, quadro, botao do kit")

print(f"\n7) desligada conferida nos itens 1 e 2; falhas da skin: {lua.eval('RZUI.Skin.state.character.errors')}")
check(lua.eval("RZUI.Skin.state.character.errors") == 0, "a skin nao deveria ter falhado: " + str(list(lua.eval("RZUI.Skin.log").values())[-3:]))
print(f"imagens em {ARGS.out}")
if failures:
    print(f"\n{len(failures)} FALHA(S)")
    sys.exit(1)
print("\nTodos os testes da janela do personagem passaram.")
