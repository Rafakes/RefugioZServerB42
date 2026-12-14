#!/usr/bin/env python3
"""Teste offline da janela do SurvivalJournalZ (diario) no RZ_UIKit.

Carrega os arquivos REAIS do mod (SJZ_Shared, SJZ_Client, SJZ_UIText, SJZ_UI) sobre o motor de UI
simulado do kit (test_kit_offline) e confere:
  1. carrega sobre o kit; a janela deriva de RZUI.Window;
  2. abrir pede o estado ao servidor 1x; 4 abas com icone;
  3. estado chega (caso do print: Primeiros Socorros e Mecanica gravados com bonus x1, lidos com
     x0.25): visao geral com os numeros, Recuperar habilitado e primario, Gravar desabilitado,
     integridade na barra de titulo, nada de preenchimento vermelho grande;
  4. habilidades: lista com icone de categoria, aviso na linha com perda, detalhe com "Perda pelo
     bonus" e a barra; busca sem acento e filtro de categoria; selecao segue a habilidade;
  5. receitas: lista so de leitura e resumo;
  6. recuperar: confirmacao, beginRecover 1x, botoes travados; actionAccepted minimiza e o titulo
     vira o status; actionRejected restaura, mostra o erro e destrava;
  7. minimizar/restaurar pelos botoes da barra; estado invalido mostra erro;
  8. sem o kit, SJZ_UI carrega a janela classica de reserva (o diario nunca fica sem janela);
  9. previas PNG com o texto PT-BR real.

Requisitos: pip install lupa pillow. Uso: python test_sjz_offline.py [--out DIR]
"""
import argparse
import json
import pathlib
import sys
import tempfile

import test_kit_offline as K

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
SJZ_DIR = K.REPO / "Contents" / "mods" / "SurvivalJournalZ" / "42" / "media" / "lua"
CLIENT = SJZ_DIR / "client"
SHARED = SJZ_DIR / "shared"

lua.execute(f'''
package.path = "{SHARED.as_posix()}/?.lua;{CLIENT.as_posix()}/?.lua;" .. package.path
package.loaded["SurvivalJournalZ/SJZ_TimedAction"] = true
package.loaded["SurvivalJournalZ/SJZ_ItemTooltip"] = true

__handlers = {{}}
local function ev(name) return {{ Add = function(f) __handlers[name] = f end }} end
for _, n in ipairs({{ "OnServerCommand", "OnFillInventoryObjectContextMenu", "OnCreatePlayer", "OnGameStart" }}) do
  Events[n] = ev(n)
end

__mods = {{ "SurvivalJournalZ", "RZ_UIKit" }}
function getActivatedMods()
  return {{ size = function() return #__mods end, get = function(_, i) return __mods[i + 1] end }}
end

__sent = {{}}
__halo = {{}}
function isClient() return true end
function sendClientCommand(player, module, command, args) table.insert(__sent, {{ command = command, args = args }}) end
HaloTextHelper = {{ addGoodText = function(p, t) table.insert(__halo, t) end, addBadText = function(p, t) table.insert(__halo, t) end }}
ISTimedActionQueue = {{ add = function() end }}
SJZJournalTimedAction = {{ new = function() return {{}} end }}

__player = {{ md = {{}} }}
function __player:getPlayerNum() return 0 end
function __player:getModData() return self.md end
function __player:getOnlineID() return 7 end
function getSpecificPlayer() return __player end
function getPlayer() return __player end
function getNumActivePlayers() return 1 end
__item = {{ getID = function() return 4242 end }}

-- campos vanilla que o kit simulado nao tem
function ISCollapsableWindow:collapse() self.pin = false; self.collapseButton:setVisible(false); self.pinButton:setVisible(true) end
function ISCollapsableWindow:pin() self.pin = true; self.collapseButton:setVisible(true); self.pinButton:setVisible(false) end
function ISUIElement:setMaxDrawHeight(h) self.maxDrawHeight = h end
function ISUIElement:clearMaxDrawHeight() self.maxDrawHeight = nil end
function ISCollapsableWindow:onMouseUp() self.moving = false end
-- O kit pinta a barra da janela RECOLHIDA com drawTextureScaled(nil, ...) (Draw.lua, solid):
-- no jogo isso e um retangulo. O motor simulado so conhecia textura de verdade.
local __drawTex = ISUIElement.drawTextureScaled
function ISUIElement:drawTextureScaled(t, x, y, w, h, a, r, g, b)
  if t == nil then return self:drawRect(x, y, w, h, a, r, g, b) end
  return __drawTex(self, t, x, y, w, h, a, r, g, b)
end

ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(text, x, y, w, h)
  local o = ISPanel.new(self, x, y, w, h); o.text = text; return o
end
function ISTextEntryBox:getText() return self.text end
function ISTextEntryBox:setText(t) self.text = t end
function ISTextEntryBox:setPlaceholderText(t) self.placeholder = t end
function ISTextEntryBox:setClearButton(b) self.clear = b end
function ISTextEntryBox:render() __rec("rect", self:absX(), self:absY(), self.width, self.height, 0.9, 0.07, 0.07, 0.09) end
package.loaded["ISUI/ISTextEntryBox"] = true

ISComboBox = ISPanel:derive("ISComboBox")
function ISComboBox:new(x, y, w, h, target, onchange)
  local o = ISPanel.new(self, x, y, w, h); o.options = {{}}; o.selected = 1; o.target = target; o.onChange = onchange
  o.textColor = {{ r = 1, g = 1, b = 1, a = 1 }}; return o
end
function ISComboBox:addOptionWithData(text, data) table.insert(self.options, {{ text = text, data = data }}) end
function ISComboBox:getOptionData(i) return self.options[i] and self.options[i].data end
function ISComboBox:select(i) self.selected = i; if self.onChange then self.onChange(self.target, self) end end
function ISComboBox:render()
  __rec("rect", self:absX(), self:absY(), self.width, self.height, 0.9, 0.07, 0.07, 0.09)
  __rec("text", self.options[self.selected].text, self:absX() + 10, self:absY() + 6, 0.94, 0.94, 0.95, 1, UIFont.Small, "l")
end
package.loaded["ISUI/ISComboBox"] = true

__modals = {{}}
ISModalDialog = ISPanel:derive("ISModalDialog")
function ISModalDialog:new(x, y, w, h, text, yesno, target, onclick)
  local o = ISPanel.new(self, x, y, w, h); o.text = text; o.target = target; o.onclick = onclick
  table.insert(__modals, o); return o
end
package.loaded["ISUI/ISModalDialog"] = true
''')

lua.execute('require "SurvivalJournalZ/SJZ_UI"')
check(lua.eval("SJZ_JournalWindow ~= nil"), "SJZ_JournalWindow nao foi definida sobre o kit")
check(lua.eval("SJZJournalWindow == nil"), "a janela classica nao deveria existir com o kit ativo")
check(lua.eval("getmetatable(SJZ_JournalWindow) == RZUI.Window"), "janela nao deriva de RZUI.Window")
print("1) SJZ_UI carrega sobre o kit; a classica fica de fora")

W = "SurvivalJournalZ.UI.instance"


def sent(command=None):
    n = lua.eval("#__sent")
    out = [lua.eval(f"__sent[{i}].command") for i in range(1, n + 1)]
    return [c for c in out if command is None or c == command]


def clear_sent():
    lua.execute("__sent = {}")


def frame():
    ops.clear()
    lua.execute(f"__frame({W})")
    return list(ops)


def texts(o):
    return [str(x[1]) for x in o if x[0] == "text"]


def icons(o):
    return [str(x[1]).rsplit("/", 1)[-1].rsplit(".", 1)[0].rsplit("_", 1)[0] for x in o if x[0] == "tex" and "/icons/" in str(x[1])]


def server(command, args_lua):
    lua.execute(f'__handlers.OnServerCommand("SurvivalJournalZ", "{command}", {args_lua})')


def skill(id_, name, cat, saved, target, recover, writer, yours, cur=0, est=None, xp=0.0):
    est = cur if est is None else est
    return (f'{{ id = "{id_}", name = "{name}", category = "{cat}", currentLevel = {cur}, estimatedLevel = {est}, '
            f'currentXP = {xp}, recordedBase = {saved}, recordedActual = {saved}, targetActual = {target}, '
            f'recoverableXP = {recover}, recordMultiplier = {writer}, currentMultiplier = {yours}, lossReason = "none" }}')


SKILLS = ",".join([
    skill("Woodwork", "Carpintaria", "Crafting", 15200, 15200, 15200, 1, 1, 0, 10),
    skill("Mechanics", "Mecânica", "Crafting", 32775, 8193.75, 8193.75, 1, 0.25, 0, 6),
    skill("Tailoring", "Costura", "Crafting", 31200, 31200, 31200, 1, 1, 0, 9),
    skill("Doctor", "Primeiros Socorros", "Survivalist", 25040, 6260, 6260, 1, 0.25, 0, 6),
    skill("LongBlade", "Lâmina Longa", "Combat", 4200, 4200, 0, 1, 1, 7, 7, 4200),
    skill("Aiming", "Mira", "Firearm", 900, 900, 900, 1, 1, 0, 3),
])
RECIPES = ",".join(
    f'{{ id = "r{i}", name = "{n}", recorded = true, known = {str(k).lower()}, recoverable = {str(not k).lower()} }}'
    for i, (n, k) in enumerate([("Fazer Lança", True), ("Forjar Faca", False), ("Costurar Couro", False),
                                ("Montar Gerador", True), ("Fazer Corda", False)]))


def state(can_record=False, can_recover=True, extra=""):
    server("state", f'''{{ valid = true, itemId = 4242, tier = "Expert", owner = "Alek", ownerMatch = true,
      tierPercent = 100, wearPenalty = 0, effectivePercent = 100, integrity = 100, uses = 0, maxUses = 3,
      recordedSkillCount = 6, recordedRecipeCount = 5, lastRecordedText = "26/11/2026 22:56",
      characterName = "Alek Novo", survivedHours = 1.5, zombieKills = 3,
      traits = {{ "Forte", "Atlético", "Aprendiz Rápido", "Corajoso", "Olhos de Gato", "Organizado", "Sem Sono", "Resistente" }},
      canRecord = {str(can_record).lower()}, canRecover = {str(can_recover).lower()},
      recordableSkillCount = 0, recordableRecipeCount = 0,
      recoverableXP = 61753.75, recoverableSkillCount = 5, recoverableRecipeCount = 3, willDestroy = false,
      recoverRecipesEnabled = true, skills = {{ {SKILLS} }}, recipes = {{ {RECIPES} }} {extra} }}''')


STR = {}


def use_ptbr():
    strings = {}
    for name in ("UI", "Tooltip"):
        strings.update(json.loads((SHARED / "Translate" / "PTBR" / f"{name}.json").read_text(encoding="utf-8")))
    STR.update(strings)
    lua.globals().__ptbr = lua.table_from(strings)
    lua.execute('''
      function getText(k, ...)
        local s = __ptbr[k]
        if not s then return k end
        local args = { ... }
        return (s:gsub("%%(%d)", function(n) return tostring(args[tonumber(n)] or "") end))
      end
    ''')



def S(key):
    return STR["UI_SurvivalJournalZ_" + key]


use_ptbr()

# ---------- 2) abrir ---------------------------------------------------------------------------
clear_sent()
lua.execute("SurvivalJournalZ.UI.open(__player, __item)")
check(lua.eval(f"{W} ~= nil and {W}:getIsVisible()"), "janela nao abriu")
check(sent() == ["requestState"], f"abrir deveria pedir o estado 1x: {sent()}")
check(lua.eval(f"#{W}.tabBar.tabs") == 4, "deveriam existir 4 abas")
check(all(lua.eval(f"{W}.tabBar.tabs[{i}].icon ~= nil") for i in range(1, 5)), "toda aba deveria ter icone")
o = frame()
check(S("Loading") in texts(o), "sem estado deveria mostrar 'carregando'")
print("2) abrir pede o estado 1x; 4 abas com icone; carregando")

# ---------- 3) estado chega: visao geral -------------------------------------------------------
state()
o = frame()
t = texts(o)
for key in ("Ov_StatusReady", "Ov_RecoverXP", "Ov_RecoverSkills", "SectionJournal", "SectionCharacter", "SectionTraits"):
    check(S(key) in t, f"visao geral sem {key}")
check("61.8k" in t, "XP a recuperar deveria aparecer formatado")
check(any(x.startswith(S("Integrity")) for x in t), "integridade deveria aparecer na barra de titulo")
check(lua.eval(f"{W}.recoverButton.enable") is True and lua.eval(f"{W}.recoverButton.kind") == "primary",
      "Recuperar deveria estar habilitado e primario")
check(lua.eval(f"{W}.recordButton.enable") is False and lua.eval(f"{W}.recordButton.kind") == "neutral",
      "Gravar deveria estar desabilitado e neutro")
for name in ("chart", "star", "book", "shield", "user", "hourglass", "skull", "dna", "check"):
    check(name in icons(o), f"visao geral sem o icone {name}")
acc = lua.eval("RZUI.T.color.accent")
big_red = [x for x in o if x[0] == "rect" and x[4] > 12 and x[3] > 24 and abs(x[6] - acc.r) < 0.01
           and abs(x[7] - acc.g) < 0.01 and x[5] > 0.5]
check(not big_red, f"preenchimento vermelho grande encontrado: {big_red[:2]}")
print(f"3) estado: visao geral com numeros e icones, Recuperar primario, sem vermelho grande ({len(o)} ops)")

# ---------- 3b) horas e zumbis que o diario nao guarda -----------------------------------------
bad = lua.eval("RZUI.T.color.bad")


def bad_texts(o2):
    return [str(x[1]) for x in o2 if x[0] == "text" and abs(x[4] - bad.r) < 0.01 and abs(x[5] - bad.g) < 0.01]


# padrao do mod: RecoverSurvivalTime e RecoverZombieKills desligados
red = bad_texts(o)
check(S("Ov_LostOnDeath") in red, "com as opcoes desligadas deveria aparecer a legenda em vermelho")
check("1h 30m" in red and "3" in red, f"horas e zumbis deveriam ficar em vermelho: {red}")
lua.execute("SandboxVars = { SurvivalJournalZ = { RecoverSurvivalTime = true, RecoverZombieKills = false } }")
red = bad_texts(frame())
check("1h 30m" not in red and "3" in red and S("Ov_LostOnDeath") in red, "so zumbis deveriam ficar em vermelho")
lua.execute("SandboxVars = { SurvivalJournalZ = { RecoverSurvivalTime = true, RecoverZombieKills = true } }")
red = bad_texts(frame())
check(not red, f"com as duas opcoes ligadas nada deveria ficar vermelho: {red}")
lua.execute("SandboxVars = nil")
print("3b) horas/zumbis em vermelho com legenda so quando a opcao do servidor esta desligada")

# ---------- 4) habilidades ---------------------------------------------------------------------
lua.execute(f'{W}.tabBar:setActive("skills")')
check(lua.eval(f"{W}.skillsList:getIsVisible()") and lua.eval(f"{W}.skillsList.count") == 6, "lista deveria ter 6 habilidades")
for i in range(1, 7):
    if lua.eval(f'{W}.skillsList.items[{i}].id') == "Doctor":
        doctor = i
lua.execute(f"{W}.skillsList:setSelected({doctor})")
o = frame()
t = texts(o)
check(S("Tip_LostByBonus") + ": 18.8k" in t, "detalhe deveria mostrar a perda pelo bonus")
check(S("Tip_BonusWarning").split()[0] in " ".join(t), "detalhe deveria explicar o bonus")
check("6.3k (25%)" in t, "detalhe deveria mostrar quanto volta e a porcentagem")
for name in ("sword", "crosshair", "hammer", "leaf", "warning", "chevron_right"):
    check(name in icons(o), f"habilidades sem o icone {name}")
warn = lua.eval("RZUI.T.color.warn")
check(any(x[0] == "rect" and abs(x[6] - warn.r) < 0.01 and abs(x[7] - warn.g) < 0.01 and x[4] == 8 for x in o),
      "barra do detalhe deveria ter o trecho 'fica de fora' em amarelo")

lua.execute(f'{W}.searchEntry:setText("socorros")')
frame()
check(lua.eval(f"{W}.skillsList.count") == 1, "busca 'socorros' deveria achar 1")
check(lua.eval(f"{W}.skillsList:getSelected().id") == "Doctor", "selecao deveria seguir Primeiros Socorros")
lua.execute(f'{W}.searchEntry:setText("mecanica")')
frame()
check(lua.eval(f"{W}.skillsList.count") == 1, "busca sem acento 'mecanica' deveria achar Mecânica")
lua.execute(f'{W}.searchEntry:setText("")')
frame()
lua.execute(f'{W}.categoryFilter:select(4)')  # Crafting
check(lua.eval(f"{W}.skillsList.count") == 3, "filtro Criacao deveria deixar 3")
lua.execute(f'{W}.categoryFilter:select(1)')
check(lua.eval(f"{W}.skillsList:getSelected().id") == "Doctor", "a selecao deveria voltar para a mesma habilidade")
print("4) habilidades: icones, aviso, detalhe com perda pelo bonus, busca sem acento, filtro, selecao estavel")

# ---------- 5) receitas ------------------------------------------------------------------------
lua.execute(f'{W}.tabBar:setActive("recipes")')
o = frame()
check(lua.eval(f"{W}.recipesList.count") == 5 and lua.eval(f"{W}.recipesList.selectable") is False, "receitas: 5, so leitura")
check(lua.eval(f"{W}.categoryFilter:getIsVisible()") is False, "filtro de categoria so nas habilidades")
check("5 gravadas, 3 recuperáveis" in texts(o), "receitas sem o resumo")
check("minus" in icons(o) and "check" in icons(o), "receitas deveriam usar check/menos")
print("5) receitas: lista so de leitura, resumo, icones")

# ---------- 6) recuperar -----------------------------------------------------------------------
clear_sent()
lua.execute(f"{W}.recoverButton.onclick({W}, {W}.recoverButton)")
check(lua.eval("#__modals") == 1, "Recuperar deveria pedir confirmacao")
lua.execute('__modals[1].onclick(__modals[1].target, { internal = "YES" })')
check(sent() == ["beginRecover"], f"confirmar deveria enviar beginRecover 1x: {sent()}")
check(lua.eval(f"{W}.recoverButton.enable") is False and lua.eval(f"{W}.recordButton.enable") is False,
      "botoes deveriam travar durante a acao")
server("actionAccepted", '{ kind = "recover", token = "t", itemId = 4242, playerOnlineId = 7 }')
check(lua.eval(f"{W}.minimized") is True and lua.eval(f"{W}.isCollapsed") is True, "acao aceita deveria minimizar")
frame()
check(lua.eval(f"{W}.title") == S("ReadingPrevious"), "minimizada, o titulo deveria ser o status")
server("actionRejected", '{ reason = "zombiesNearby", itemId = 4242, playerOnlineId = 7 }')
check(lua.eval(f"{W}.minimized") is False, "rejeicao deveria restaurar a janela")
check(lua.eval(f"{W}.recoverButton.enable") is True, "rejeicao deveria destravar Recuperar")
o = frame()
check(S("Error_zombiesNearby") in texts(o) and "close" in icons(o), "erro deveria aparecer no rodape com icone")
print("6) recuperar: confirma, envia 1x, trava, minimiza com status, rejeicao restaura e mostra erro")

# ---------- 7) minimizar e estado invalido -----------------------------------------------------
lua.execute(f"{W}.collapseButton.onclick({W}, {W}.collapseButton)")
check(lua.eval(f"{W}.minimized") is True, "botao recolher deveria minimizar")
check(lua.eval("__player.md.SurvivalJournalZ_UI.minimized") is True, "minimizar deveria salvar a geometria")
lua.execute(f"{W}.pinButton.onclick({W}, {W}.pinButton)")
check(lua.eval(f"{W}.minimized") is False and lua.eval(f"{W}.isCollapsed") is False, "botao fixar deveria restaurar")
server("state", '{ valid = false, reason = "wrongOwner", itemId = 4242 }')
check(lua.eval(f"{W}.statusError") is True and lua.eval(f"{W}.recoverButton.enable") is False, "estado invalido: erro e botoes travados")
state()
print("7) minimizar/restaurar pelos botoes da barra; estado invalido mostra erro")

# ---------- 8) sem o kit ------------------------------------------------------------------------
lua.execute('''
  __saved = { RZUI = RZUI, UI = SurvivalJournalZ.UI, mods = __mods }
  RZUI = nil
  __mods = { "SurvivalJournalZ" }
  SurvivalJournalZ.UIText.kitChecked = false
  SurvivalJournalZ.UI = nil
  package.loaded["SurvivalJournalZ/SJZ_UI"] = nil
  package.loaded["SurvivalJournalZ/SJZ_UI_Classic"] = nil
  for _, n in ipairs({ "ISUI/ISPanelJoypad", "ISUI/ISScrollingListBox", "ISUI/ISResizeWidget" }) do package.loaded[n] = true end
  ISPanelJoypad = ISPanel:derive("ISPanelJoypad")
  __noKitOk, __noKitErr = pcall(require, "SurvivalJournalZ/SJZ_UI")
''')
check(lua.eval("__noKitOk") is True, f"sem o kit SJZ_UI deu erro: {lua.eval('__noKitErr')}")
check(lua.eval("SJZJournalWindow ~= nil and SurvivalJournalZ.UI and SurvivalJournalZ.UI.open ~= nil"),
      "sem o kit deveria carregar a janela classica")
lua.execute('''
  RZUI = __saved.RZUI; SurvivalJournalZ.UI = __saved.UI; __mods = __saved.mods
  SurvivalJournalZ.UIText.kitChecked = true; SurvivalJournalZ.UIText.kitReady = true
''')
print("8) sem o kit: a janela classica de reserva carrega (o diario nunca fica sem janela)")


# ---------- 9) previas -------------------------------------------------------------------------
def shot(name, outdir, setup=""):
    if setup:
        lua.execute(setup)
    lua.execute("__mousemove({" + W + "}, -1000, -1000)")
    frame()
    o2 = frame()
    wx, wy, ww, wh = (lua.eval(f"{W}.{k}") for k in ("x", "y", "width", "height"))
    if lua.eval(f"{W}.isCollapsed"):
        wh = lua.eval(f"{W}:titleBarHeight()")
    K.rasterize(o2, name, outdir, crop=(int(wx) - 8, int(wy) - 8, int(wx + ww) + 8, int(wy + wh) + 8), scale=1)


def previews(outdir):
    lua.execute(f"{W}:close()")
    lua.execute("SurvivalJournalZ.UI.open(__player, __item)")
    state()
    shot("sjz_visao_geral.png", outdir)
    lua.execute(f'{W}.tabBar:setActive("skills")')
    for i in range(1, 7):
        if lua.eval(f'{W}.skillsList.items[{i}].id') == "Doctor":
            lua.execute(f"{W}.skillsList:setSelected({i})")
    shot("sjz_habilidades.png", outdir)
    for i in range(1, 7):
        if lua.eval(f'{W}.skillsList.items[{i}].id') == "LongBlade":
            lua.execute(f"{W}.skillsList:setSelected({i})")
    shot("sjz_habilidade_coberta.png", outdir)
    shot("sjz_receitas.png", outdir, f'{W}.tabBar:setActive("recipes")')
    shot("sjz_ajuda.png", outdir, f'{W}.tabBar:setActive("help")')
    shot("sjz_minimizada.png", outdir,
         f'{W}.activeActionKind = "recover"; {W}:setStatus(getText("UI_SurvivalJournalZ_ReadingPrevious"), false); {W}:onMinimize()')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    previews(args.out)
    print(f"imagens em {args.out}")
    if failures:
        print(f"\n{len(failures)} FALHA(S)")
        for f in failures:
            print(" -", f)
        sys.exit(1)
    print("\nTodos os testes do SurvivalJournalZ passaram.")


if __name__ == "__main__":
    main()
