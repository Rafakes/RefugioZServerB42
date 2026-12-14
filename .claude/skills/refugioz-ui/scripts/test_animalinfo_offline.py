#!/usr/bin/env python3
"""Teste offline do RZ_AnimalInfo (ficha do animal) sobre o motor de UI simulado do kit.

Confere:
  1. definicoes REAIS do jogo instalado (vaca, ovelha, galinha...) carregam e batem com o plano
     (gestacao, idade minima, estacao, intervalo pos-parto);
  2. regras puras (Rules.lua) iguais ao Java: estacao que vira o ano, chance = fM*fF*100,
     sterile/fertile/poorFertility, velhice, checklist da femea e do macho, gestacao e riscos,
     modo do tempo (recupera / parado / com o jogador);
  3. catalogo de doencas (Disorders.lua): toda doenca do jogo tem entrada, nome desconhecido nao
     quebra, caixa ignorada;
  4. janela sobre o kit: 4 abas com icone, cabecalho com chips, conteudo de cada aba, nenhum texto
     sem traducao, vermelho nunca como preenchimento grande, rolagem pela roda, so linhas visiveis;
  5. rede: abrir a ficha de uma femea em MP manda 1 pedido "cooldown"; reler antes de 60 s nao
     manda outro; resposta preenche o checklist; macho/gravida nao pede; SP calcula local;
  6. desempenho: o retrato so e relido 1x/s (prerender nao chama Java);
  7. fecha sozinha quando o animal morre ou fica longe;
  8. menu de clique direito: opcao entra no submenu do animal (wrap do vanilla);
  9. servidor: responde so a quem pediu, limita 1 pedido/2 s por jogador, ignora animal longe;
 10. previas PNG das 4 abas (texto PT-BR real).

Requisitos: pip install lupa pillow. Uso: python test_animalinfo_offline.py [--out DIR] [--game DIR]
"""
import argparse
import json
import pathlib
import sys
import tempfile

import test_kit_offline as K

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
REPO = K.REPO
MOD = REPO / "Contents" / "mods" / "RZ_AnimalInfo" / "42"
LUA_DIR = MOD / "media" / "lua"
GAME_DEFAULT = pathlib.Path(r"C:\Program Files (x86)\Steam\steamapps\common\ProjectZomboid")

lua.execute(f'''
package.path = "{(LUA_DIR / "shared").as_posix()}/?.lua;{(LUA_DIR / "client").as_posix()}/?.lua;" .. package.path
''')


# ---------- 1) definicoes do jogo --------------------------------------------------------------
def load_game_defs(game):
    adir = game / "media" / "lua" / "shared" / "Definitions" / "animal"
    files = sorted(p for p in adir.glob("*Definitions.lua")
                   if p.name not in ("AnimalAvatarDefinition.lua", "AnimalPartsDefinitions.lua", "AnimalTracksDefinitions.lua"))
    if not files:
        print("1) (jogo nao encontrado: usando definicoes minimas)")
        lua.execute('''
          AnimalDefinitions = { animals = {
            cow = { babyType = "cowcalf", minAgeForBaby = 360, pregnantPeriod = 280, timeBeforeNextPregnancy = 70, minBaby = 1, maxBaby = 1, udder = true },
            bull = { mate = "cow", babyType = "cowcalf", minAgeForBaby = 300 },
            ewe = { babyType = "lamb", minAgeForBaby = 210, pregnantPeriod = 147, matingPeriodStart = 9, matingPeriodEnd = 2 },
            ram = { mate = "ewe", babyType = "lamb", minAgeForBaby = 180, matingPeriodStart = 9, matingPeriodEnd = 2 },
            hen = { babyType = "chick", eggsPerDay = 1, fertilizedTimeMax = 72, minAgeForBaby = 120 },
          } }''')
        return
    lua.execute("""
      AnimalDefinitions = AnimalDefinitions or {}; AnimalGenomeDefinitions = AnimalGenomeDefinitions or {}
      -- copyTable do vanilla (shared/luautils): copia profunda
      function copyTable(t)
        if type(t) ~= "table" then return t end
        local o = {}
        for k, v in pairs(t) do o[k] = copyTable(v) end
        return o
      end
    """)
    loaded = 0
    for p in files:
        try:
            lua.execute(p.read_text(encoding="utf-8", errors="replace"))
            loaded += 1
        except Exception as e:   # noqa: BLE001
            print(f"   aviso: {p.name} nao carregou no lupa ({str(e)[:80]})")
    print(f"1) {loaded} arquivos de definicao do jogo carregados de {adir}")


def defs_numbers():
    a = "AnimalDefinitions.animals"
    check(lua.eval(f"{a}.cow.pregnantPeriod") == 280, "vaca: gestacao deveria ser 280 dias (9 meses e 10 dias)")
    check(lua.eval(f"{a}.cow.minAgeForBaby") == 360, "vaca: idade minima 360 dias")
    check(lua.eval(f"{a}.bull.mate") == "cow", "touro cruza com vaca")
    check(lua.eval(f"{a}.ewe.matingPeriodStart") == 9 and lua.eval(f"{a}.ewe.matingPeriodEnd") == 2,
          "ovelha: estacao setembro-fevereiro")
    check(lua.eval(f"{a}.ram.mate") == "ewe", "carneiro cruza com ovelha")
    hen = lua.eval(f"{a}.hen")
    check(hen is not None and (hen["eggsPerDay"] or 0) > 0, "galinha bota ovos")
    print("   numeros conferidos: vaca 280/360, touro->vaca, ovelha set-fev, carneiro->ovelha, galinha poe ovos")


# ---------- 2) regras puras --------------------------------------------------------------------
def rules():
    lua.execute('require "RZAnimalInfo/Rules"; require "RZAnimalInfo/Disorders"; R = RZAnimalInfo.Rules')
    ev = lua.eval
    # estacao que vira o ano (inicio 9, fim 2 exclusivo)
    check([ev(f"R.inSeason({m}, 9, 2)") for m in (1, 2, 8, 9, 12)] == [True, False, False, True, True],
          "estacao set-fev deveria valer em jan, set, dez e nao em fev/ago")
    check(ev("R.inSeason(5, 0, 0)") is True, "sem estacao = sempre")
    check(ev("R.monthsUntil(3, 9)") == 6 and ev("R.monthsUntil(10, 9)") == 11, "meses ate a estacao")
    # chance e fertilidade (IsoAnimal.fertilize)
    check(abs(ev("R.chance(0.9, 0.8)") - 72) < 1e-6, "chance = 0.9*0.8*100 = 72")
    check(ev("R.chance(100, 0.8)") == 100, "fertile limita a 100")
    check(ev('R.effectiveFertility(0.9, {"sterile"}, 0)') == 0, "sterile = 0")
    check(ev('R.effectiveFertility(0.9, {"fertile"}, 0)') == 100, "fertile = 100")
    check(ev('R.effectiveFertility(0.9, {"PoorFertility"}, 0)') == 1, "poorFertility = 1.0 como no Java 42.13 (caixa ignorada)")
    check(abs(ev("R.effectiveFertility(0.8, {}, 0.5)") - 0.4) < 1e-6, "velhice reduz a fertilidade")
    check(ev("R.chanceBand(0)") == "None" and ev("R.chanceBand(72)") == "High" and ev("R.chanceBand(20)") == "Low",
          "faixas de chance")

    base = ('{ female = true, babyType = "cowcalf", days = 400, minAgeForBaby = 360, inZone = true, '
            'haveMatingSeason = false, inMatingSeason = true, month = 5, cooldownDays = 0, fertility = 0.9, '
            'disorders = {}, partners = { { adult = true, ready = true, fertility = 0.8, disorders = {} } } }')

    def female(over=""):
        lua.execute(f"S = {base}; {over}; L = R.femaleChecklist(S)")
        return {lua.eval(f"L.items[{i}].id"): lua.eval(f"L.items[{i}].state") for i in range(1, lua.eval("#L.items") + 1)}

    st = female()
    check(lua.eval("L.ready") is True, f"vaca adulta com touro na zona deveria estar apta: {st}")
    check(abs(lua.eval("L.chance") - 72) < 1e-6, "chance da vaca = 0.8 * 0.9 * 100")
    st = female("S.days = 319")
    check(st.get("adult") == "fail" and lua.eval("L.items[1].args[1]") == 41, "vaca de 319 dias: faltam 41 dias")
    st = female("S.partners = {}")
    check(st.get("male") == "fail" and lua.eval("L.ready") is False, "sem touro na zona = nao apta")
    st = female("S.partners = { { adult = false, ready = true, fertility = 0.8 } }")
    check(st.get("male") == "fail", "touro jovem nao conta")
    st = female("S.inZone = false; S.partners = nil")
    check(st.get("zone") == "fail" and st.get("male") == "fail", "fora de zona: zona e macho falham")
    st = female("S.cooldownDays = 12")
    check(st.get("cooldown") == "fail" and lua.eval("L.ready") is False, "intervalo pos-parto bloqueia")
    st = female("S.cooldownDays = nil")
    check(st.get("cooldown") == "unknown" and lua.eval("L.ready") is True, "intervalo desconhecido avisa mas nao bloqueia")
    st = female("S.haveMatingSeason = true; S.inMatingSeason = false; S.matingStart = 9; S.month = 3")
    check(st.get("season") == "fail" and lua.eval("L.items[#L.items].id") == "fertility", "fora de estacao falha")
    st = female('S.disorders = {"sterile"}')
    check(st.get("fertility") == "fail" and lua.eval("L.chance") is None, "esteril: sem chance")
    st = female("S.held = true")
    check(st.get("zone") == "fail", "no colo nao cruza")
    st = female("S.pregnant = true")
    check(st.get("busy") == "ok" and lua.eval("L.ready") is False, "gravida nao fica 'apta' de novo")
    st = female('S.babyType = nil')
    check(st == {"species": "fail"}, "especie sem filhote")
    # galinha: sem intervalo pos-parto, item 'fertilized'
    st = female("S.eggsPerDay = 1; S.fertilized = true; S.cooldownDays = nil")
    check("cooldown" not in st and st.get("busy") == "ok", "galinha: sem intervalo, ja fertilizada")

    lua.execute('M = R.maleChecklist({ female = false, babyType = "cowcalf", mate = "cow", days = 400, minAgeForBaby = 300, '
                'inZone = true, impregnateHours = 0, fertility = 0.9, disorders = {}, '
                'partners = { { adult = true, ready = true, fertility = 0.8 }, { adult = true, ready = false, fertility = 0.8 } } })')
    check(lua.eval("M.ready") is True, "touro descansado com vaca apta")
    labels = {lua.eval(f"M.items[{i}].id"): lua.eval(f"M.items[{i}].args[1]") for i in range(1, lua.eval("#M.items") + 1)}
    check(labels.get("female") == 1, "so 1 vaca apta (a outra nao pode engravidar agora)")
    lua.execute('M = R.maleChecklist({ female = false, babyType = "cowcalf", mate = "cow", days = 400, minAgeForBaby = 300, '
                'inZone = true, impregnateHours = 17, fertility = 0.9, disorders = {}, partners = {} })')
    check(lua.eval("M.ready") is False and lua.eval("M.items[2].key") == "Resting" and lua.eval("M.items[2].args[1]") == 17,
          "touro descansando 17 h")

    lua.execute("P = R.pregnancy({ pregnancyTime = 100, pregnantPeriod = 280, stress = 85, health = 0.4 })")
    check(lua.eval("P.left") == 180 and lua.eval("P.pct") == 35, "gestacao dia 100 de 280: faltam 180 (35%)")
    check(lua.eval("P.risks[1]") == "Stress" and lua.eval("P.risks[2]") == "Health", "riscos: estresse > 80 e saude < 50%")
    check(lua.eval("R.fertilizedWindow({ fertilizedTime = 10, fertilizedTimeMax = 72 }).hoursLeft") == 62, "ovos ferteis por mais 62 h")

    modes = {k: lua.eval(f"R.timeMode({v})") for k, v in {
        "zona": "{ inZone = true }", "selvagem": "{ inZone = true, wild = true }", "sem zona": "{}",
        "casinha": "{ inZone = true, inHutch = true }", "trailer": "{ inVehicle = true }", "colo": "{ held = true, inZone = true }"}.items()}
    check(modes == {"zona": "recovers", "selvagem": "frozen", "sem zona": "frozen", "casinha": "frozen",
                    "trailer": "frozen", "colo": "held"}, f"modo do tempo: {modes}")
    print("2) regras: estacao, chance, doencas de fertilidade, checklists femea/macho, gestacao, tempo")


# ---------- 2b) niveis (modo vanilla) ---------------------------------------------------------
def levels():
    lua.execute("R = RZAnimalInfo.Rules")
    check(lua.eval("R.need(R.levelCfg(false, 0, 7), 'weight')") == 0, "modo desligado: tudo livre")
    check(lua.eval("R.need(R.levelCfg(true, 0, 7), 'breedingStatus')") == 3, "gestacao no nivel 3 (vanilla skillLvl > 2)")
    check(lua.eval("R.need(R.levelCfg(true, 0, 7), 'maleReady')") == 4, "macho pronto no nivel 4 (vanilla > 3)")
    check(lua.eval("R.need(R.levelCfg(true, 0, 7), 'weight')") == 5, "peso no nivel 5 (vanilla > 4)")
    check(lua.eval("R.need(R.levelCfg(true, 0, 6), 'extra')") == 6, "nivel extra vem da sandbox")
    check(lua.eval("R.need(R.levelCfg(false, 0, 7, 4), 'genes')") == 4, "nivel dos genes vale mesmo com o modo vanilla desligado")
    check(lua.eval("R.need(R.levelCfg(false, 0, 7, 0), 'genes')") == 0, "genes 0 = sem nivel")
    check(lua.eval("R.can(R.levelCfg(true, 5, 7), 'checklist')") is True and lua.eval("R.can(R.levelCfg(true, 4, 7), 'checklist')") is False,
          "checklist da femea libera no 5")
    # gestacao como o vanilla: abaixo de 5 so percebe a partir de 20%
    check(lua.eval("R.pregnancyStageVanilla(0.15, 3)") == "No" and lua.eval("R.pregnancyStageVanilla(0.15, 5)") == "Begin",
          "nivel 5 percebe a gestacao mais cedo")
    check(lua.eval("R.pregnancyStageVanilla(0.7, 3)") == "Gestating" and lua.eval("R.pregnancyStageVanilla(0.7, 5)") == "Almost",
          "faixas de gestacao iguais ao ISAnimalUI")
    print("2b) niveis de Cuidados com Animais iguais ao vanilla (3/4/5) + nivel extra")


# ---------- 3) doencas ---------------------------------------------------------------------------
def disorders(game):
    gdef = game / "media" / "lua" / "shared" / "Definitions" / "animal" / "AnimalGenomeDefinitions.lua"
    ids = []
    if gdef.exists():
        import re
        ids = re.findall(r'geneticDisorder\["([A-Za-z]+)"\]', gdef.read_text(encoding="utf-8", errors="replace"))
    missing = [i for i in ids if lua.eval(f'RZAnimalInfo.Disorders.byId["{i.lower()}"]') is None]
    check(not missing, f"doencas do jogo sem entrada no catalogo: {missing}")
    lua.execute('DL = RZAnimalInfo.Disorders.resolve({ "HighStress", "sterile", "sterile", "modX" })')
    check(lua.eval("#DL") == 3 and lua.eval("DL[1].id") == "sterile" and lua.eval("DL[3].raw") == "modX",
          "resolve: sem repetir, ordem do catalogo, desconhecida por ultimo")
    print(f"3) catalogo cobre as {len(ids)} doencas do jogo; nome desconhecido nao quebra")


# ---------- animal falso -----------------------------------------------------------------------
lua.execute('''
__calls = 0
local function jlist(t) return { size = function() return #t end, get = function(_, i) return t[i + 1] end } end
__jlist = jlist
function __makeAnimal(o)
  o = o or {}
  local a, d = {}, {}
  local function v(name, default) if o[name] == nil then return default end return o[name] end
  local function cnt(f) return function(...) __calls = __calls + 1; return f(...) end end
  d.getDaysSurvived = cnt(function() return v("days", 400) end)
  d.getAge = function() return v("days", 400) end
  d.getBreed = function() return { getName = function() return v("breed", "holstein") end } end
  d.getGeriatricPercentage = function() return v("geriatricPct", 0) end
  d.getWeight = function() return v("weight", 612.4) end
  d.isPregnant = function() return v("pregnant", false) end
  d.getPregnancyTime = function() return v("pregnancyTime", 0) end
  d.getPregnantPeriod = function() return v("pregnantPeriod", 280) end
  d.isFertilized = function() return v("fertilized", false) end
  d.getFertilizedTime = function() return 0 end
  d.getLastImpregnatePeriod = function() return v("impregnate", -1) end
  d.canBePregnant = function() return v("canBePregnant", true) end
  d.getMilkQuantity = function() return 3.5 end
  d.getMaxMilkActual = function() return 10 end
  d.canHaveMilk = function() return v("canHaveMilk", true) end
  d.getWoolQuantity = function() return 0 end
  d.getMaxWool = function() return 0 end
  d.getLastPregnancyPeriod = function() return v("cooldownLocal", nil) end
  a.getData = function() return d end
  a.getAnimalType = function() return v("type", "cow") end
  a.getAnimalID = function() return v("id", 7001) end
  a.getOnlineID = function() return v("onlineID", 31) end
  a.getFullName = function() return v("name", "Mimosa") end
  a.getCustomName = function() return nil end
  a.getInventoryIconTexture = function() return nil end
  a.isFemale = function() return v("female", true) end
  a.isBaby = function() return false end
  a.isWild = function() return v("wild", false) end
  a.isGeriatric = function() return false end
  a.isHeld = function() return false end
  a.getHutch = function() return nil end
  a.getVehicle = function() return nil end
  a.getDZone = function() return o.zone end
  a.getHealthText = function(_, cheat, lvl) return lvl < 5 and "Saudável" or "Saudável!" end
  a.getStressTxt = function(_, cheat, lvl) return lvl < 4 and "Calmo" or "Calmo!" end
  a.getAgeText = function(_, cheat, lvl) return lvl < 4 and "Adulto" or "Adulto!" end
  a.getHealth = function() return v("health", 0.92) end
  a.getHunger = function() return v("hunger", 0.35) end
  a.getThirst = function() return v("thirst", 0.12) end
  a.getStress = function() return v("stress", 22) end
  a.getMinAgeForBaby = function() return v("minAge", 360) end
  a.getBabyType = function() return v("babyType", "cowcalf") end
  a.getMate = function() return v("mate", nil) end
  a.getEggsPerDay = function() return 0 end
  a.getFertilizedTimeMax = function() return 0 end
  a.getBabies = function() return jlist({}) end
  a.haveMatingSeason = function() return false end
  a.isInMatingSeason = function() return true end
  a.getUsedGene = function(_, n) return { getCurrentValue = function() return n == "fertility" and 0.9 or 0.6 end } end
  a.getGeneticDisorder = function() return jlist(o.disorders or { "highStress" }) end
  a.getFullGenomeList = function()
    local genes = {}
    for _, n in ipairs({ "fertility", "maxMilk", "meatRatio", "ageToGrow", "maxWeight", "lifeExpectancy",
                          "resistance", "strength", "aggressiveness", "thirstResistance", "hungerResistance",
                          "milkInc", "stress", "maxSize" }) do
      genes[#genes + 1] = { getName = function() return n end }
    end
    return jlist(genes)
  end
  a.isExistInTheWorld = function() return v("inWorld", true) end
  a.getCurrentSquare = function() return { DistToProper = function() return v("dist", 2) end } end
  return a
end
function __makeZone(animals)
  return { getName = function() return "Pasto Norte" end, getAnimalsConnected = function() return __jlist(animals) end }
end
function getGameTime() return { getMonth = function() return 4 end } end
SandboxVars = { AnimalMatingSeason = true, RZAnimalInfo = { VanillaSkill = false, ExtraSkill = 7, GenesSkill = 0, ShowExactChance = false, ShowGenes = true } }
Perks = { Husbandry = "Husbandry" }
__skill = 3
__player = { getPerkLevel = function() return __skill end, getCurrentSquare = function() return {} end }
function getPlayer() return __player end
function getSpecificPlayer() return __player end
__isClient = true
function isClient() return __isClient end
__sent = {}
function sendClientCommand(p, module, command, args) table.insert(__sent, { module = module, command = command, args = args }) end
__handlers = {}
Events.OnServerCommand = { Add = function(f) __handlers.OnServerCommand = f end }
package.loaded["ISUI/Animal/ISAnimalContextMenu"] = true
AnimalContextMenu = {
  doMenu = function(player, context, animal, test)
    local sub = { options = {}, numOptions = 1 }
    function sub:addOption(name, target, fn) local opt = { name = name, target = target, onSelect = fn }; self.options[self.numOptions] = opt; self.numOptions = self.numOptions + 1; return opt end
    local parent = context:addOption("Mimosa", nil, nil)
    parent.subOption = 1; parent.onHighlightParams = { animal }
    context.__sub = sub
  end,
  doInventoryMenu = function() end,
}
''')


def new_context():
    lua.execute('''
      CTX = { options = {}, numOptions = 1 }
      function CTX:addOption(name, target, fn) local opt = { name = name, target = target, onSelect = fn }; self.options[self.numOptions] = opt; self.numOptions = self.numOptions + 1; return opt end
      function CTX:getSubMenu(i) return self.__sub end
    ''')


W = "RZAI_W"


def frame():
    ops.clear()
    lua.execute(f"__frame({W})")
    return list(ops)


def texts(o):
    return [x[1] for x in o if x[0] == "text"]


def use_ptbr():
    strings = json.loads((LUA_DIR / "shared" / "Translate" / "PTBR" / "UI.json").read_text(encoding="utf-8"))
    en = json.loads((LUA_DIR / "shared" / "Translate" / "EN" / "UI.json").read_text(encoding="utf-8"))
    check(set(en) == set(strings), "EN e PTBR com chaves diferentes")
    strings["IGUI_Breed_holstein"] = "Holandesa"
    lua.globals().__ptbr = lua.table_from(strings)
    lua.execute('''
      function getText(k, ...)
        local s = __ptbr[k]
        if not s then return k end
        local args = { ... }
        return (s:gsub("%%(%d)", function(n) return tostring(args[tonumber(n)] or "") end))
      end
    ''')


def window():
    use_ptbr()
    lua.execute('require "RZAnimalInfo/Entry"')
    check(lua.eval("RZAnimalInfoWindow ~= nil and RZAnimalInfo.open ~= nil"), "Entry/Window nao carregaram")
    lua.execute('''
      BULL = __makeAnimal({ id = 7002, onlineID = 32, type = "bull", female = false, mate = "cow", name = "Touro", impregnate = 0, disorders = {} })
      COW2 = __makeAnimal({ id = 7003, onlineID = 33, name = "Estrela" })
      ZONE = __makeZone({})
      COW = __makeAnimal({ zone = ZONE })
      ZONE.getAnimalsConnected = function() return __jlist({ COW, BULL, COW2 }) end
      __sent = {}
      RZAI_W = RZAnimalInfo.open(COW, __player)
    ''')
    check(lua.eval(f"{W} ~= nil and {W}:getIsVisible()"), "a ficha nao abriu")
    check(lua.eval(f"#{W}.tabBar.tabs") == 4 and all(lua.eval(f"{W}.tabBar.tabs[{i}].icon ~= nil") for i in range(1, 5)),
          "4 abas, todas com icone")
    check(lua.eval(f"RZAnimalInfo.open(COW, __player) == {W}"), "reabrir o mesmo animal reaproveita a janela")

    # 5) rede: 1 pedido para a femea em MP
    sent = lambda: [lua.eval(f"__sent[{i}].command") for i in range(1, lua.eval("#__sent") + 1)]  # noqa: E731
    check(sent() == ["cooldown"] and lua.eval("__sent[1].args.onlineID") == 31, f"abrir a femea deveria pedir 'cooldown' 1x: {sent()}")
    lua.execute(f"__now = __now + 1500; {W}:update()")
    check(len(sent()) == 1, "reler antes de 60 s nao manda outro pedido")

    # 6) desempenho: prerender nao chama Java; releitura so 1x/s
    lua.execute("__calls = 0")
    frame(); frame(); frame()
    check(lua.eval("__calls") == 0, "prerender/update dentro do mesmo segundo nao deveriam reler o animal")
    lua.execute("__now = __now + 1001")
    frame()
    check(lua.eval("__calls") > 0, "depois de 1 s a ficha deveria reler o animal")

    o = frame()
    tx = texts(o)
    check(any("Mimosa" in t for t in tx), "nome no cabecalho")
    check(any(t == "1 doença(s)" for t in tx), "chip de doencas no cabecalho")
    raw = [t for t in tx if t.startswith("UI_RZAI_") or t.startswith("IGUI_")]
    check(not raw, f"texto sem traducao na aba Status: {raw[:5]}")
    check(any(t == "Saúde" for t in tx) and any(t == "92%" for t in tx), "barra de saude com %")
    acc = lua.eval("RZUI.T.color.accent")
    big_red = [x for x in o if x[0] == "rect" and x[3] > 24 and x[4] > 12 and abs(x[6] - acc.r) < 0.01 and abs(x[7] - acc.g) < 0.01 and x[5] > 0.5]
    check(not big_red, f"preenchimento vermelho grande: {big_red[:2]}")

    # aba Reproducao: checklist com touro na zona e intervalo ainda desconhecido
    lua.execute(f'{W}.tabBar:setActive("breeding")')
    tx = texts(frame())
    check(any("Consultando" in t or "consultando" in t for t in tx), "intervalo pos-parto aparece como 'consultando'")
    check(any("1 macho(s) adulto(s)" in t for t in tx), f"touro adulto da zona deveria aparecer: {tx}")
    check(any(t == "Alta" for t in tx), "chance qualitativa (ShowExactChance desligado)")
    check(any(t == "Atenção: servidor dedicado" for t in tx), "aba Reproducao: aviso do servidor dedicado")
    lua.execute('__handlers.OnServerCommand("RZAnimalInfo", "cooldown", { animalID = 7001, days = 12 })')
    tx = texts(frame())
    check(any("faltam 12 dias" in t for t in tx), f"resposta do servidor deveria aparecer no checklist: {tx}")
    lua.execute("SandboxVars.RZAnimalInfo.ShowExactChance = true; __now = __now + 1001")
    tx = texts(frame())
    check(any(t == "81%" for t in tx), "chance exata com a opcao ligada: 0.9 (vaca) * 0.9 (touro) * 100 = 81%")
    raw = [t for t in tx if t.startswith("UI_RZAI_")]
    check(not raw, f"texto sem traducao na aba Reproducao: {raw[:5]}")

    # aba Genetica: doenca + genes + rolagem
    lua.execute(f'{W}.tabBar:setActive("genetics")')
    o = frame()
    tx = texts(o)
    check(any(t == "Nervoso" for t in tx), "doenca highStress traduzida")
    check(any(t == "Fertilidade" for t in tx), "gene traduzido")
    total, visible = lua.eval(f"{W}.rowsHeight"), lua.eval(f"select(4, {W}:cardRect())")
    drawn_before = len(tx)
    lua.execute(f"{W}:onMouseWheel(3)")
    check(lua.eval(f"{W}.scroll") > 0 if total > visible else True, "roda rola quando o conteudo passa da altura")
    raw = [t for t in texts(frame()) if t.startswith("UI_RZAI_")]
    check(not raw, f"texto sem traducao na aba Genetica: {raw[:5]}")
    check(drawn_before < 80, f"so linhas visiveis deveriam ser desenhadas ({drawn_before} textos)")

    # aba Tempo
    lua.execute(f'{W}.tabBar:setActive("time")')
    tx = texts(frame())
    check(any("Recupera o tempo" in t for t in tx), "vaca na zona: 'recupera o tempo quando alguem volta'")
    o = frame()
    bad = lua.eval("RZUI.T.color.bad")
    warn_txt = [x for x in o if x[0] == "text" and x[1] == "Atenção: servidor dedicado"]
    check(len(warn_txt) == 1 and abs(warn_txt[0][4] - bad.r) < 0.01 and abs(warn_txt[0][5] - bad.g) < 0.01,
          "aba Tempo: aviso do servidor dedicado em vermelho (token bad)")
    check(any(x[0] == "tex" and "warning" in x[1] for x in o), "aviso do servidor dedicado com icone")
    raw = [t for t in tx if t.startswith("UI_RZAI_")]
    check(not raw, f"texto sem traducao na aba Tempo: {raw[:5]}")
    print("4-6) janela: abas, chips, checklist, resposta do servidor, chance, genes, tempo; 1 pedido; releitura 1x/s")

    # macho: nao pede cooldown; SP calcula local
    lua.execute('__sent = {}; RZAI_B = RZAnimalInfo.open(BULL, __player)')
    check(lua.eval("#__sent") == 0, "ficha do macho nao manda comando")
    lua.execute('__isClient = false; SPCOW = __makeAnimal({ id = 7009, cooldownLocal = "5" }); RZAnimalInfo.open(SPCOW, __player)')
    check(lua.eval("#__sent") == 0 and lua.eval("RZAnimalInfo.Snapshot.cooldownCache[7009].days") == 5,
          "single player: intervalo calculado localmente, sem comando")
    lua.execute("__isClient = true")
    print("5b) macho nao pede; single player calcula local")

    # 7) fechar sozinha
    lua.execute(f'{W}.animal = __makeAnimal({{ health = 0 }}); {W}:update()')
    check(lua.eval(f"{W}:getIsVisible()") is False and lua.eval("RZAnimalInfoWindow.instances[7001]") is None,
          "animal morto fecha a ficha")
    lua.execute('FAR = RZAnimalInfo.open(__makeAnimal({ id = 7010, dist = 20 }), __player); FAR:update()')
    check(lua.eval("FAR:getIsVisible()") is False, "animal longe fecha a ficha")
    print("7) fecha quando o animal morre ou fica longe")

    # 7b) modo vanilla: cadeados e dica
    lua.execute('''
      for id, w in pairs(RZAnimalInfoWindow.instances) do w:close() end
      SandboxVars.RZAnimalInfo.VanillaSkill = true; __skill = 2
      LZONE = __makeZone({})
      LCOW = __makeAnimal({ id = 7020, zone = LZONE, pregnant = true, pregnancyTime = 30 })
      LZONE.getAnimalsConnected = function() return __jlist({ LCOW, BULL }) end
      RZAI_L = RZAnimalInfo.open(LCOW, __player)
    ''')
    L = "RZAI_L"
    def lframe():
        ops.clear(); lua.execute(f"__frame({L})"); return list(ops)
    tx = texts(lframe())
    check(any(t == "Requer Cuidados com Animais 5" for t in tx), f"nivel 2: peso com cadeado 'Requer ... 5': {tx}")
    check(any(t == "Saudável" for t in tx) and not any(t == "92%" for t in tx), "nivel 2: saude como texto do jogo, sem %")
    check(not any(t == "Grávida" for t in tx), "nivel 2: chip de gravida escondido")
    check(not any("doença" in t for t in tx), "nivel 2: chip de doencas escondido")
    lua.execute(f'{L}.tabBar:setActive("breeding")')
    tx = texts(lframe())
    check(any("nível 3" in t for t in tx), f"nivel 2: gestacao bloqueada pedindo nivel 3: {tx}")
    lua.execute(f'{L}.tabBar:setActive("genetics")')
    tx = texts(lframe())
    check(any(t.endswith("nível 7 para ver as") for t in tx), f"doencas pedem o nivel extra (7): {tx}")
    check(any(t == "Fertilidade" for t in tx), "genes so dependem do GenesSkill (0 aqui), nao do nivel extra")
    # dica ao passar o mouse sobre o cadeado
    lua.execute(f'{L}.tabBar:setActive("status")')
    lframe()
    hit = lua.eval(f"{L}.lockHits[1]")
    check(hit is not None, "linhas bloqueadas registram area da dica")
    ax, ay = lua.eval(f"{L}:absX()"), lua.eval(f"{L}:absY()")
    lua.execute(f"__mousemove({L}, {ax + hit.x + 5}, {ay + hit.y + 3})")
    tx = texts(lframe())
    check(lua.eval(f"{L}.tipShown ~= nil") and any("Você está no nível 2." in t for t in tx),
          f"dica mostra o que libera e o nivel atual: {tx[-6:]}")
    lua.execute(f"__mousemove({L}, -1000, -1000)")
    # nivel 3, gestacao em 30/280 (~11%): o vanilla ainda nao percebe abaixo do nivel 5
    lua.execute(f'__skill = 3; __now = __now + 1001; {L}.tabBar:setActive("breeding")')
    tx = texts(lframe())
    check(not any(t == "Gestação" for t in tx) and any("nível 5" in t for t in tx),
          f"nivel 3 com gestacao em 11%: nao percebe e o checklist pede nivel 5: {tx}")
    lua.execute(f'__skill = 5; __now = __now + 1001; {L}:update()')
    tx = texts(lframe())
    check(any(t == "Gestação" for t in tx) and any(t == "Começando" or "Gest" in t for t in tx), "nivel 5 percebe a gestacao em 11%")
    check(any(t == "Requer Cuidados com Animais 7" for t in tx), "dias exatos da gestacao pedem o nivel extra")
    lua.execute(f'__skill = 10; __now = __now + 1001; {L}:update()')
    tx = texts(lframe())
    check(not any(t.startswith("Requer") for t in tx), "nivel 10: nada bloqueado")
    raw = [t for t in tx if t.startswith("UI_RZAI_")]
    check(not raw, f"texto sem traducao (modo vanilla): {raw[:5]}")
    lua.execute(f"{L}:close(); SandboxVars.RZAnimalInfo.VanillaSkill = false; __skill = 3")
    print("7b) modo vanilla: niveis 3/4/5, nivel extra, cadeado com nivel e dica no mouse")

    # 7a) padroes sem sandbox salva: modo vanilla ligado, genes no 6
    lua.execute('''
      __saveSB = SandboxVars.RZAnimalInfo; SandboxVars.RZAnimalInfo = nil
      RZAI_D = RZAnimalInfo.open(__makeAnimal({ id = 7040 }), __player)
      __dcfg = RZAI_D:cfg()
      RZAI_D:close(); SandboxVars.RZAnimalInfo = __saveSB
    ''')
    check(lua.eval("__dcfg.on") is True and lua.eval("__dcfg.genes") == 6 and lua.eval("__dcfg.extra") == 7,
          "padrao: modo vanilla ligado, genes no 6, extra no 7")
    sb = (LUA_DIR.parent / "sandbox-options.txt").read_text(encoding="utf-8")
    import re as _re
    def sbdef(name):
        m = _re.search(r"option RZAnimalInfo\." + name + r"\s*\{[^}]*default\s*=\s*(\w+)", sb)
        return m and m.group(1)
    check(sbdef("VanillaSkill") == "true" and sbdef("GenesSkill") == "6" and sbdef("ExtraSkill") == "7",
          "sandbox-options.txt com os mesmos padroes do Lua")
    print("7a) padroes: vanilla ligado, genes no nivel 6 (sandbox e Lua iguais)")

    # 7c) nivel proprio dos genes (sem o modo vanilla)
    lua.execute('''
      SandboxVars.RZAnimalInfo.GenesSkill = 4; __skill = 3
      RZAI_G = RZAnimalInfo.open(__makeAnimal({ id = 7030 }), __player)
      RZAI_G.tabBar:setActive("genetics")
    ''')
    ops.clear(); lua.execute("__frame(RZAI_G)"); tx = texts(list(ops))
    check(any(t == "Nervoso" for t in tx), "doencas continuam visiveis (modo vanilla desligado)")
    check(not any(t == "Fertilidade" for t in tx) and any("nível 4 para ver os genes" in t for t in tx),
          f"genes pedem o nivel 4 configurado: {tx}")
    lua.execute('__skill = 4; __now = __now + 1001; RZAI_G:update()')
    ops.clear(); lua.execute("__frame(RZAI_G)"); tx = texts(list(ops))
    check(any(t == "Fertilidade" for t in tx), "no nivel 4 os genes aparecem")
    lua.execute("RZAI_G:close(); SandboxVars.RZAnimalInfo.GenesSkill = 0; __skill = 3")
    print("7c) nivel dos genes (GenesSkill): cadeado com o nivel e libera ao alcancar")

    # 8) menu
    new_context()
    lua.execute("AnimalContextMenu.doMenu(0, CTX, COW, false)")
    check(lua.eval("CTX.__sub.options[1] ~= nil and CTX.__sub.options[1].name") == "Ficha do animal",
          "opcao 'Ficha do animal' no submenu do animal")
    lua.execute("AnimalContextMenu.doMenu(0, CTX, COW, true)")
    print("8) menu de clique direito: opcao no submenu do animal")


# ---------- 9) servidor -----------------------------------------------------------------------
def server():
    import lupa
    s = lupa.LuaRuntime(unpack_returned_tuples=True)
    s.execute('''
      __now = 0; __out = {}
      function getTimestampMs() return __now end
      function isClient() return false end
      Events = { OnClientCommand = { Add = function(f) __h = f end }, OnPlayerDisconnect = { Add = function() end } }
      local function animal(x, y) return { getX = function() return x end, getY = function() return y end,
        getAnimalID = function() return 7001 end,
        getData = function() return { getLastPregnancyPeriod = function() return "12" end } end } end
      __animals = { [31] = animal(105, 100), [40] = animal(300, 300) }
      function getAnimal(id) return __animals[id] end
      function sendServerCommand(p, m, c, a) table.insert(__out, { to = p:getUsername(), module = m, command = c, args = a }) end
      function mk(name) return { getUsername = function() return name end, getOnlineID = function() return 1 end,
        getX = function() return 100 end, getY = function() return 100 end } end
      A, B = mk("ana"), mk("bia")
    ''')
    s.execute((LUA_DIR / "server" / "RZAnimalInfo" / "Server.lua").read_text(encoding="utf-8"))
    s.execute('__h("RZAnimalInfo", "cooldown", A, { onlineID = 31 })')
    check(s.eval("#__out") == 1 and s.eval("__out[1].to") == "ana" and s.eval("__out[1].args.days") == 12
          and s.eval("__out[1].args.animalID") == 7001, "servidor responde so a quem pediu, com os dias")
    s.execute('__now = 500; __h("RZAnimalInfo", "cooldown", A, { onlineID = 31 })')
    check(s.eval("#__out") == 1, "2o pedido em menos de 2 s e ignorado")
    s.execute('__h("RZAnimalInfo", "cooldown", B, { onlineID = 31 })')
    check(s.eval("#__out") == 2, "o limite e por jogador")
    s.execute('__now = 5000; __h("RZAnimalInfo", "cooldown", A, { onlineID = 40 })')
    check(s.eval("#__out") == 2, "animal a mais de 15 quadrados e ignorado")
    s.execute('__now = 9000; __h("RZAnimalInfo", "cooldown", A, { onlineID = 99 }); __h("Outro", "cooldown", A, {})')
    check(s.eval("#__out") == 2, "animal inexistente / outro modulo: nada")
    print("9) servidor: resposta individual, 1 pedido/2 s por jogador, distancia, id invalido")


# ---------- 10) previas ------------------------------------------------------------------------
def previews(outdir):
    lua.execute('''
      SandboxVars.RZAnimalInfo.ShowExactChance = false
      for id, w in pairs(RZAnimalInfoWindow.instances) do w:close() end
      PZONE = __makeZone({})
      PCOW = __makeAnimal({ id = 8001, zone = PZONE, pregnant = true, pregnancyTime = 196, stress = 84, disorders = { "highStress", "poorMilk", "fertile" } })
      PBULL = __makeAnimal({ id = 8002, type = "bull", female = false, mate = "cow", impregnate = 0, disorders = {} })
      PZONE.getAnimalsConnected = function() return __jlist({ PCOW, PBULL }) end
      RZAI_W = RZAnimalInfo.open(PCOW, __player)
      __handlers.OnServerCommand("RZAnimalInfo", "cooldown", { animalID = 8001, days = 0 })
    ''')
    wx, wy = lua.eval(f"{W}.x"), lua.eval(f"{W}.y")
    ww, wh = lua.eval(f"{W}.width"), lua.eval(f"{W}.height")
    crop = (int(wx) - 8, int(wy) - 8, int(wx + ww) + 8, int(wy + wh) + 8)
    for tab, name in (("status", "animalinfo_status.png"), ("breeding", "animalinfo_reproducao.png"),
                      ("genetics", "animalinfo_genetica.png"), ("time", "animalinfo_tempo.png")):
        lua.execute(f'{W}.tabBar:setActive("{tab}")')
        lua.execute("__mousemove({" + W + "}, -1000, -1000)")
        frame()
        K.rasterize(frame(), name, outdir, crop=crop, scale=1)
    # femea nao gravida (checklist completo)
    lua.execute('''
      RZAI_W:close()
      QZONE = __makeZone({})
      QCOW = __makeAnimal({ id = 8003, zone = QZONE, days = 330 })
      QZONE.getAnimalsConnected = function() return __jlist({ QCOW, PBULL }) end
      RZAI_W = RZAnimalInfo.open(QCOW, __player)
      __handlers.OnServerCommand("RZAnimalInfo", "cooldown", { animalID = 8003, days = 0 })
      RZAI_W.tabBar:setActive("breeding")
    ''')
    frame()
    K.rasterize(frame(), "animalinfo_reproducao_checklist.png", outdir, crop=crop, scale=1)
    # modo vanilla, nivel 2: cadeados + dica sobre o primeiro cadeado
    lua.execute('''
      SandboxVars.RZAnimalInfo.VanillaSkill = true; __skill = 2; __now = __now + 1001
      RZAI_W:update(); RZAI_W.tabBar:setActive("status")
    ''')
    frame()
    hit = lua.eval(f"{W}.lockHits[1]")
    lua.execute(f"__mousemove({W}, {lua.eval(f'{W}:absX()') + hit.x + 5}, {lua.eval(f'{W}:absY()') + hit.y + 3})")
    frame()
    K.rasterize(frame(), "animalinfo_nivel_status.png", outdir, crop=crop, scale=1)
    lua.execute(f"__mousemove({W}, -1000, -1000)")
    lua.execute(f'{W}.tabBar:setActive("breeding")')
    frame()
    K.rasterize(frame(), "animalinfo_nivel_reproducao.png", outdir, crop=crop, scale=1)
    lua.execute("SandboxVars.RZAnimalInfo.VanillaSkill = false; SandboxVars.RZAnimalInfo.GenesSkill = 4; __now = __now + 1001")
    lua.execute(f'{W}:update(); {W}.tabBar:setActive("genetics")')
    frame()
    K.rasterize(frame(), "animalinfo_nivel_genes.png", outdir, crop=crop, scale=1)
    lua.execute("SandboxVars.RZAnimalInfo.GenesSkill = 0; __skill = 3")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
    ap.add_argument("--game", type=pathlib.Path, default=GAME_DEFAULT)
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    load_game_defs(args.game)
    defs_numbers()
    rules()
    levels()
    disorders(args.game)
    window()
    server()
    previews(args.out)
    print(f"imagens em {args.out}")
    if failures:
        print(f"\n{len(failures)} FALHA(S)")
        sys.exit(1)
    print("\nTodos os testes do RZ_AnimalInfo passaram.")


if __name__ == "__main__":
    main()
