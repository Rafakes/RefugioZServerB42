#!/usr/bin/env python3
"""Teste offline do aviso "ATENCAO!" do SurvivalJournalZ (gravar por cima de niveis maiores).

Servidor REAL (SJZ_Server.lua), cliente REAL (SJZ_Client.lua), dialogo REAL e o ISModalDialog do
jogo instalado, ligados um no outro como em jogo local:
  1. diario vazio e mesma vida com mais XP: grava direto, sem aviso;
  2. morreu, personagem novo quase zerado: aviso com os niveis; nada comeca nem e gravado;
  3. Cancelar: diario intacto e botoes da janela liberados;  4. Gravar por cima: ai sim grava;
  5. personagem que ja recuperou tudo nao recebe aviso;  6. receita perdida tambem avisa;
  7. com e sem o kit; textos nos 3 idiomas; nada fora da janela; previas PNG.

Requisitos: pip install lupa pillow. Uso: python test_sjz_overwrite_offline.py [--out DIR] [--game DIR]
"""
import argparse
import json
import pathlib
import sys
import tempfile

ap = argparse.ArgumentParser()
ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
ap.add_argument("--game", type=pathlib.Path,
                default=pathlib.Path("C:/Program Files (x86)/Steam/steamapps/common/ProjectZomboid"))
ARGS = ap.parse_args()
MODAL = ARGS.game / "media" / "lua" / "client" / "ISUI" / "ISModalDialog.lua"
if not MODAL.exists():
    print(f"jogo nao encontrado em {ARGS.game}; teste pulado (use --game).")
    sys.exit(0)

import test_kit_offline as K  # noqa: E402

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
ROOT = K.REPO / "Contents" / "mods" / "SurvivalJournalZ" / "42" / "media" / "lua"

lua.execute(f'''
next = nil -- o Kahlua do jogo nao tem next()
package.path = "{(ROOT / "shared").as_posix()}/?.lua;{(ROOT / "client").as_posix()}/?.lua;{(ROOT / "server").as_posix()}/?.lua;" .. package.path
for _, n in ipairs({{ "SurvivalJournalZ/SJZ_TimedAction", "SurvivalJournalZ/SJZ_ItemTooltip", "Logs/ISLogSystem",
    "ISUI/ISPanelJoypad", "ISUI/ISModalDialog", "ISUI/ISTextBox", "ISUI/ISPostDeathUI" }}) do package.loaded[n] = true end
for _, n in ipairs({{ "OnServerCommand", "OnFillInventoryObjectContextMenu", "OnCreatePlayer", "OnGameStart",
    "OnClientCommand", "AddXP", "OnTick", "EveryOneMinute", "OnServerStarted", "OnPlayerDeath" }}) do
  Events[n] = {{ Add = function() end }}
end
function ISButton:setTitle(t) self.title = t end
function ISButton:enableAcceptColor() self.look = "accept" end
function ISButton:enableCancelColor() self.look = "cancel" end
ISPanelJoypad = ISPanel:derive("ISPanelJoypad")
ISTextBox = ISPanel:derive("ISTextBox"); ISPostDeathUI = ISPanel:derive("ISPostDeathUI")
function setJoypadFocus() end
MainScreen = {{}}
UIManager = {{ setShowPausedMessage = function() end, getSpeedControls = function() return nil end }}
function string:split() return {{ self }} end
dofile("{MODAL.as_posix()}")

__mods = {{ "SurvivalJournalZ", "RZ_UIKit" }}
function getActivatedMods() return {{ size = function() return #__mods end, get = function(_, i) return __mods[i + 1] end }} end
function isClient() return false end
function isServer() return false end
__now = 1000000
function getTimestampMs() return __now end
function ZombRand(n) return math.random(0, n - 1) end
function getGameTime() return {{ getWorldAgeHours = function() return 100 end }} end
function instanceof() return true end
ItemTag = {{ WRITE = "write" }}
__ledger = {{}}
ModData = {{ getOrCreate = function() return __ledger end, get = function() return __ledger end, exists = function() return true end }}
__halo = {{}}
HaloTextHelper = {{ addGoodText = function(_, t) table.insert(__halo, t) end, addBadText = function(_, t) table.insert(__halo, t) end }}
__actions = {{}}
ISTimedActionQueue = {{ add = function(a) table.insert(__actions, a) end }}
SJZJournalTimedAction = {{ new = function(_, player, itemId, toolId, kind, token, seconds)
  return {{ player = player, itemId = itemId, kind = kind, token = token, seconds = seconds }} end }}
SandboxVars = {{ SurvivalJournalZ = {{ BlockUseNearZombies = false, EnableAuditLog = false, NormalizeCharacterBonuses = false,
  ExpertRecoveryPercent = 100, WritingToolUses = 0 }} }}

-- habilidades de mentira com a curva de XP do jogo (75, 225, 525...)
local TOTAL = {{ 75, 225, 525, 1275, 2775, 5775, 10275, 16275, 23775, 32775 }}
local function perk(id, name, parent)
  return {{ getId = function() return id end, getName = function() return name end, isPassiv = function() return false end,
    getParent = function() return parent end, getTotalXpForLevel = function(_, l) return TOTAL[l] end }}
end
local craft = perk("Crafting", "Crafting")
local list = {{}}
for i, n in ipairs({{ "Carpintaria", "Mecânica", "Costura", "Culinária", "Eletricidade", "Soldagem", "Cerâmica", "Alvenaria", "Entalhe", "Forja" }}) do
  list[i] = perk("P" .. i, n, craft)
end
PerkFactory = {{ PerkList = {{ size = function() return #list end, get = function(_, i) return list[i + 1] end }} }}

__journal = {{ md = {{}} }}
function __journal:getID() return 4242 end
function __journal:getFullType() return "SurvivalJournalZ.ExpertJournal" end
function __journal:getDisplayName() return "Diario" end
function __journal:getModData() return self.md end
local pen = {{ md = {{}}, getID = function() return 9 end }}
function pen:getModData() return self.md end
local function none() return nil end
function __newPlayer(descriptor)
  local p = {{ md = {{}}, xp = {{}}, recipes = {{}} }}
  local xp = {{ getXP = function(_, k) return p.xp[k:getId()] or 0 end, getPerkBoost = function() return 1 end }}
  function p:getXp() return xp end
  function p:getPlayerNum() return 0 end
  function p:getModData() return self.md end
  function p:getOnlineID() return 7 end
  function p:getUsername() return "alek" end
  function p:getDisplayName() return "Alek" end
  function p:getDescriptor() return {{ getID = function() return descriptor end, getForename = none, getSurname = none }} end
  function p:getHoursSurvived() return 1 end
  function p:getPerkLevel() return 0 end
  function p:getNutrition() return nil end
  function p:getZombieKills() return 0 end
  function p:isDead() return false end
  function p:tooDarkToRead() return false end
  function p:getInventory() return {{ getItemWithID = function(_, id) return id == 4242 and __journal or nil end,
      getFirstTagRecurse = function() return pen end }} end
  function p:getKnownRecipes() return {{ size = function() return #p.recipes end, get = function(_, i) return p.recipes[i + 1] end }} end
  __player = p
  return p
end
function getSpecificPlayer() return __player end
function getPlayer() return __player end
function getNumActivePlayers() return 1 end
''')


def translations(lang):
    return json.loads((ROOT / "shared" / "Translate" / lang / "UI.json").read_text(encoding="utf-8"))


def use(lang):
    lua.globals().__tr = lua.table_from(translations(lang))
    lua.execute('''function getText(k, ...)
      local s, args = __tr[k], { ... }
      if not s then return k end
      return (s:gsub("%%(%d)", function(n) return tostring(args[tonumber(n)] or "") end))
    end''')
    return {k.replace("UI_SurvivalJournalZ_", ""): v for k, v in translations(lang).items()}


S = use("PTBR")
lua.execute('require "RZUI/Skin/Dialogs"')
lua.execute('require "SurvivalJournalZ/SJZ_Client"; require "SurvivalJournalZ/SJZ_Server"')
lua.execute('''
  C = SurvivalJournalZ.Client
  __window = { itemId = 4242 }
  function __window:restoreButtonState() self.restored = (self.restored or 0) + 1 end
  function __window:setStatus(t) self.status = t end
  function __window:applyState(s) self.state = s end
  function __window:onMinimize() self.minimized = not self.minimized end
  SurvivalJournalZ.UI = { instance = __window }
  require "SurvivalJournalZ/SJZ_OverwriteDialog"
  -- termina a acao em andamento, como a barra de progresso faria
  function __finish()
    local a = table.remove(__actions)
    __now = __now + a.seconds * 1000 + 1000
    C.commitAction(a.kind, a.token, a.player, a.itemId)
  end
  function __saved(id)
    for _, j in pairs(__ledger.journals) do return j.skills[id] and j.skills[id].actual or 0 end
  end
''')
D = "SJZ_OverwriteDialog.instance"


def record():
    lua.execute("C.beginRecord(4242)")


def answer(which):
    lua.execute(f"{D}:onClick({D}.{which})")


def actions():
    return lua.eval("#__actions")


def halo():
    n = lua.eval("#__halo")
    return lua.eval(f"__halo[{n}]") if n else None


def saved(i):
    return lua.eval(f'__saved("P{i}")')


def new_life(descriptor):
    lua.execute(f"SurvivalJournalZ.Server.getLedger().pendingNewLife['account:alek'] = true; __newPlayer({descriptor})")
    lua.execute("SurvivalJournalZ.Server.ensureCharacter(__player)")


# 1) sem perda, sem aviso
new_life(1)
lua.execute('for i = 1, 10 do __player.xp["P" .. i] = 3000 * i end; __player.recipes = { "Lanca" }')
record()
check(lua.eval(f"{D} == nil") and actions() == 1, f"diario vazio deveria gravar direto ({halo()})")
lua.execute("__finish()")
check(saved(10) == 30000, f"primeira gravacao nao salvou: {saved(10)}")
lua.execute('__player.xp.P1 = 15200')
record()
check(lua.eval(f"{D} == nil") and actions() == 1, "mesma vida com mais XP nao deveria avisar")
lua.execute("__finish()")
check(saved(1) == 15200, "regravacao normal deveria salvar")
print("1) diario vazio e atualizacao normal: gravam direto, sem aviso")

# 2) o caso relatado
new_life(2)
lua.execute('__player.xp.P1 = 80')
record()
check(lua.eval(f"{D} ~= nil") and actions() == 0, f"personagem novo deveria receber o aviso antes de gravar ({halo()})")
check(saved(1) == 15200 and saved(10) == 30000, "o aviso nao pode alterar o diario")


def dialog_texts():
    ops.clear()
    lua.execute(f"__frame({D})")
    o = list(ops)
    return o, [str(x[1]) for x in o if x[0] == "text"]


def check_inside(o, label):
    x0, y0, w, h = (lua.eval(f"{D}.{k}") for k in ("x", "y", "width", "height"))
    btn_y = y0 + lua.eval(f"{D}.yes.y")
    titles = (lua.eval(f"{D}.yes.title"), lua.eval(f"{D}.no.title"))
    for x in o:
        if x[0] != "text":
            continue
        tw = lua.eval("getTextManager()").MeasureStringX(lua.eval("getTextManager()"), x[8], x[1])
        left = x[2] - (tw / 2 if x[9] == "c" else 0)
        check(left >= x0 and left + tw <= x0 + w, f"{label}: texto fora da janela: {x[1]}")
        if str(x[1]) not in titles:
            check(x[3] + 14 <= btn_y, f"{label}: texto sobre os botoes: {x[1]}")
    # O ISButton simulado nao desenha titulo; so o botao do kit da para conferir.
    if label != "sem kit":
        check(all(t in [str(x[1]) for x in o] for t in titles), f"{label}: titulo de botao cortado")


o, t = dialog_texts()
check(S["Overwrite_Title"] == "ATENÇÃO!" and S["Overwrite_Title"] in t, "sem o titulo ATENCAO!")
check("Nível 7 (15.2k XP)" in t and "Nível 1 (80.0 XP)" in t, f"sem os niveis antes/depois: {t}")
check(any("Você ainda não recuperou" in x for x in t), "deveria lembrar de recuperar antes")
check(S["Overwrite_More"].replace("%1", "2") in t, "10 habilidades: 8 na lista e 'mais 2'")
check(any(S["Overwrite_Recipes"].replace("%1", "1") == x for x in t), "receita perdida deveria aparecer")
check(lua.eval(f'{D}.yes.kind == "danger" and {D}.no.kind == "primary"'), "Cancelar deveria ser o botao em destaque")
check(sum("/icons/warning" in str(x[1]) for x in o if x[0] == "tex") >= 2, "titulo sem icone de aviso")
check_inside(o, "PTBR")
print("2) morreu e tentou gravar: aviso com niveis, receitas e lembrete de recuperar; nada gravado")


def shot(name):
    frame, _ = dialog_texts()
    x, y, w, h = (int(lua.eval(f"{D}.{k}")) for k in ("x", "y", "width", "height"))
    K.rasterize(frame, name, ARGS.out, crop=(x - 8, y - 8, x + w + 8, y + h + 8), scale=1)


ARGS.out.mkdir(parents=True, exist_ok=True)
shot("sjz_atencao.png")

# 3) cancelar
answer("no")
check(lua.eval(f"{D} == nil") and actions() == 0 and saved(1) == 15200, "cancelar nao pode gravar")
check(lua.eval("__window.restored == 1") and lua.eval("__window.status") == S["Overwrite_Cancelled"],
      "cancelar deveria liberar os botoes e avisar")
print("3) Cancelar: diario intacto, botoes liberados")

# 7) idiomas e sem o kit (com o aviso ainda aplicavel)
for lang in ("EN", "PT", "PTBR"):
    s = use(lang)
    missing = [k for k in S if k not in s]
    check(not missing, f"{lang} sem {missing}")
    record()
    o, t = dialog_texts()
    check(s["Overwrite_Title"] in t and not any("UI_Surv" in x for x in t), f"{lang}: texto sem traducao")
    check_inside(o, lang)
    answer("no")
lua.execute("SurvivalJournalZ.UIText.kitReady = false; __RZUI = RZUI; RZUI.Skin.active = function() return false end")
record()
o, t = dialog_texts()
check(S["Overwrite_Title"] in t, "sem o kit o aviso deveria aparecer igual")
check(lua.eval(f'{D}.yes.look == "cancel" and {D}.no.look == "accept"'), "sem o kit: vermelho no gravar, verde no cancelar")
check_inside(o, "sem kit")
answer("no")
lua.execute("SurvivalJournalZ.UIText.kitReady = true")
print("7) EN/PT/PT-BR sem chave faltando; sem o kit o aviso tambem aparece")

# 5) recuperou tudo: nao ha o que perder
lua.execute('''
  for i = 1, 10 do __player.xp["P" .. i] = 3000 * i end
  __player.xp.P1 = 15200; __player.recipes = { "Lanca", "Corda" }
''')
record()
check(lua.eval(f"{D} == nil") and actions() == 1, "com tudo recuperado nao deveria avisar")
lua.execute("C.cancelAction(__actions[1].kind, __actions[1].token, __player, 4242); __actions = {}")
print("5) personagem que ja tem tudo: sem aviso")

# 6) so receita perdida
lua.execute('__player.recipes = { "Corda" }')
record()
check(lua.eval(f"{D} ~= nil and {D}.layoutOps ~= nil"), "perder so uma receita tambem deveria avisar")
answer("no")
print("6) receita perdida tambem avisa")

# 4) aceitar
new_life(3)
lua.execute('__player.xp.P1 = 80')
record()
check(lua.eval(f"{D} ~= nil") and actions() == 0, "terceira vida deveria receber o aviso")
answer("yes")
check(lua.eval(f"{D} == nil") and actions() == 1, "aceitar deveria iniciar a gravacao")
check(saved(1) == 15200, "aceitar so inicia; o diario muda no fim da acao")
lua.execute("__finish()")
check(saved(1) == 80 and saved(10) == 0, "depois de aceitar e terminar deveria gravar")
print("4) Gravar por cima: so depois do aceite")

if failures:
    print(f"\n{len(failures)} FALHA(S)")
    for f in failures:
        print(" -", f)
    sys.exit(1)
print("\nTodos os testes do aviso de sobrescrever passaram.")
