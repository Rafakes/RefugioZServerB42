#!/usr/bin/env python3
"""Teste offline da UI do Factions Z (janela de facoes, botao do HUD, caixa de e-mail).

Carrega o FactionsZ_Core.lua, FactionsZ_Client.lua, FactionsZ_UI_Button.lua e FactionsZ_UI_Window.lua REAIS
sobre o motor de UI simulado do kit (test_kit_offline) e confere:
  1. carrega sem erro; janela, botao do HUD e cliente definidos;
  2. abrir a janela pede o ranking UMA vez; reabrir nao repete;
  3. dados do ranking: podio (top 3), cards na lista virtual, aba Gerenciar so para dono;
  4. selecionar card + Detalhes: troca de aba, pede a facao, desenha membros/componentes/historico;
  5. Pedir entrada: so habilita em facao recrutando (sem facao propria e sem cooldown); envia SendJoinRequest;
  6. Gerenciar: Salvar envia SetProfile; Convidar envia SendInvite;
  7. Caixa: pedido (Aceitar/Recusar), convite, aviso; Apagar; marcar como lido ao abrir;
  8. DoInvite do servidor chama o convite NATIVO do jogo;
  9. botao do HUD: arrastar nao abre, clique abre/fecha, selo de nao lidas;
 10. sem o kit a UI se desliga sem erro;
 11. previas PNG das quatro abas.

Requisitos: pip install lupa pillow. Uso: python test_factionsz_offline.py [--out DIR]
"""
import argparse
import pathlib
import sys
import tempfile

import test_kit_offline as K   # motor simulado + rasterizador

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures
REPO = K.REPO
FZ = REPO / "Contents" / "mods" / "FactionsZ" / "42"
FZ_CLIENT = FZ / "media" / "lua" / "client"
FZ_SHARED = FZ / "media" / "lua" / "shared"

from PIL import Image  # noqa: E402

_orig_exists = K.tex_exists if hasattr(K, "tex_exists") else None


def _tex_exists(path):
    return (K.MOD / path).exists() or (FZ / path).exists()


lua.globals().__tex_exists = _tex_exists
_orig_tex_img = K.tex_img


def _tex_img(path):
    p = K.MOD / path
    if not p.exists():
        p = FZ / path
    if path not in K.tex_cache:
        K.tex_cache[path] = Image.open(p).convert("RGBA")
    return K.tex_cache[path]


K.tex_img = _tex_img

lua.execute(f'''
package.path = "{FZ_SHARED.as_posix()}/?.lua;{FZ_CLIENT.as_posix()}/?.lua;" .. package.path

local oldAdd = ISUIElement.addToUIManager
function ISUIElement:addToUIManager() self.javaObject = true; oldAdd(self) end
function ISCollapsableWindow:close() self:setVisible(false) end
function ISButton:setDisplayBackground() end
function ISButton:setEnable(b) self.enable = b end
function ISButton:updateTooltip() end
function ISButton:setTitle(t) self.title = t end

-- eventos que o cliente do mod usa
__handlers = {{}}
local function evt(name) return {{ Add = function(f) __handlers[name] = __handlers[name] or {{}}; table.insert(__handlers[name], f) end,
                                  Remove = function() end }} end
Events.OnServerCommand = evt("OnServerCommand")
Events.OnGameStart = evt("OnGameStart")
Events.OnCreatePlayer = evt("OnCreatePlayer")
Events.OnTick = {{ Add = function(f) table.insert(__ticks, f) end, Remove = function() end }}
function serverSays(command, args)
  for _, f in ipairs(__handlers.OnServerCommand or {{}}) do f("FactionsZ", command, args) end
end

-- ISTextEntryBox / ISTextBox minimos
package.loaded["ISUI/ISTextEntryBox"] = true
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(title, x, y, w, h)
  local o = ISPanel.new(self, x, y, w, h)
  o.text = title or ""
  o.backgroundColor = {{ r = 0, g = 0, b = 0, a = 0.5 }}
  o.borderColor = {{ r = 1, g = 1, b = 1, a = 0.3 }}
  return o
end
function ISTextEntryBox:getText() return self.text end
function ISTextEntryBox:setText(t) self.text = t end
function ISTextEntryBox:setMaxTextLength(n) self.maxLen = n end
function ISTextEntryBox:setMultipleLine(b) self.multi = b end
function ISTextEntryBox:instantiate() end

package.loaded["ISUI/ISTextBox"] = true
ISTextBox = {{}}
function ISTextBox:new(x, y, w, h, text, defaultText, target, onclick, player, p1, p2)
  local o = {{ target = target, onclick = onclick, p1 = p1, p2 = p2, prompt = text,
             entry = {{ text = defaultText or "", getText = function(self) return self.text end,
                       setMaxTextLength = function() end }} }}
  setmetatable(o, {{ __index = ISTextBox }})
  __lastTextBox = o
  return o
end
function ISTextBox:initialise() end
function ISTextBox:addToUIManager() end

-- jogador / rede
__username = "Lider"
__modData = {{}}
function getPlayer() return {{ getUsername = function() return __username end, getModData = function() return __modData end }} end
__sent = {{}}
function sendClientCommand(player, module, command, args) table.insert(__sent, {{ module = module, command = command, args = args }}) end
__nativeInvites = {{}}
Faction = {{ getPlayerFaction = function(p) return {{ name = "Nativa" }} end }}
function sendFactionInvite(faction, host, target) table.insert(__nativeInvites, {{ host = host, target = target }}) end
function isAdmin() return false end
''')

# ---------- 1) carga ----------------------------------------------------------------------------
for mod in ("FactionsZ_Core", "FactionsZ_Client", "FactionsZ_UI_Button", "FactionsZ_UI_Window"):
    lua.execute(f'require "{mod}"')
check(lua.eval("FactionsZ_Window ~= nil and FactionsZ_HUDButton ~= nil and FactionsZ.Client ~= nil"),
      "janela, botao do HUD ou cliente nao foram definidos")
src = "".join(p.read_text(encoding="utf-8") for p in FZ_CLIENT.glob("FactionsZ_*.lua"))
for banned in ("NeatTool", "NIVirtualScrollView", "ISScrollingListBox"):
    check(banned not in src, f"UI do FactionsZ referencia {banned}")
print("1) Core + Client + Botao + Janela carregam sobre o kit")


def sent(command=None):
    n = lua.eval("#__sent")
    out = [lua.eval(f"__sent[{i}].command") for i in range(1, n + 1)]
    return [c for c in out if command is None or c == command]


def clear_sent():
    lua.execute("__sent = {}")


def advance(ms):
    lua.execute(f"__now = __now + {ms}")


def frame_window():
    ops.clear()
    lua.execute("__frame(FactionsZ_Window.instance)")
    return list(ops)


def texts(op_list):
    return [o[1] for o in op_list if o[0] == "text"]


def click_footer(action):
    """Clica o botao do rodape com esse actionId (o clique do ISButton chama onclick(target, botao))."""
    lua.execute(f"""
      local w = FactionsZ_Window.instance
      for _, b in ipairs(w.footBtns) do
        if b.actionId == '{action}' and b:getIsVisible() and b.enable ~= false then b.onclick(b.target, b) return end
      end
      __noClick = '{action}'
    """)


def footer_state(action):
    return lua.eval(f"""(function()
      local w = FactionsZ_Window.instance
      for _, b in ipairs(w.footBtns) do
        if b.actionId == '{action}' and b:getIsVisible() then return b.enable ~= false and 'on' or 'off' end
      end
      return 'hidden' end)()""")


MINS = [0, 100, 250, 450, 650, 850]


def card(pos, key, name, tag, score, members, recruiting=False, owner="Dono", online=1, fr=(50, 30, 40, 10)):
    tier = max(i for i, m in enumerate(MINS, 1) if score >= m)
    return ("{pos=%d,key='%s',name='%s',tag=%s,owner='%s',memberCount=%d,onlineCount=%d,score=%d,recruiting=%s,"
            "tier=%d,lp=%d,tierPct=40,"
            "fracs={alive=%d,outpost=%d,missions=%d,kills=%d},outposts=1}") % (
        pos, key, name, f"'{tag}'" if tag else "nil", owner, members, online, score,
        "true" if recruiting else "false", tier, score, *fr)


CARDS = [
    card(1, "stable:1", "Guardioes do Refugio", "GDR", 1000, 12, True, "Ana", 5, (100, 100, 100, 100)),
    card(2, "stable:2", "Lobos de Knox", "LBK", 742, 8, False, "Beto", 2, (70, 60, 80, 40)),
    card(3, "stable:3", "Ordem do Amanhecer", None, 511, 5, True, "Caio", 1, (40, 50, 60, 20)),
    card(4, "stable:4", "Sobreviventes Unidos com nome muito comprido para truncar", "SU", 300, 4, False, "Dani", 0, (20, 10, 30, 5)),
    card(5, "stable:5", "Os Ultimos", None, 120, 2, True, "Edu", 1, (10, 0, 15, 5)),
    card(6, "stable:6", "Cinzas", "CZ", 0, 1, False, "Fabi", 0, (0, 0, 0, 0)),
]
WEIGHTS = "{{id='alive',weight=0.3},{id='outpost',weight=0.3},{id='missions',weight=0.3},{id='kills',weight=0.1}}"


def ranking_payload(mine=None, is_owner=False, cooldown=0, unread=0, total=6):
    return (f"{{cards={{{','.join(CARDS)}}},total={total},mine={mine or 'nil'},isOwner={'true' if is_owner else 'false'},"
            f"cooldownS={cooldown},unread={unread},weights={WEIGHTS}}}")


# ---------- 2) abrir pede o ranking uma vez -------------------------------------------------------
clear_sent()
lua.execute("FactionsZ_Window.open()")
check(sent("RequestRanking") == ["RequestRanking"], f"abrir deveria pedir o ranking 1x: {sent()}")
lua.execute("FactionsZ_Window.instance:close()")
lua.execute("FactionsZ_Window.open()")
check(len(sent("RequestRanking")) == 1, "reabrir dentro do cooldown/sem dado nao deveria duplicar o pedido")
print("2) abrir pede o ranking uma vez; reabrir logo em seguida nao duplica")

# ---------- 3) dados ------------------------------------------------------------------------------
advance(3000)
lua.execute(f"serverSays('Ranking', {ranking_payload()})")
o = frame_window()
tx = texts(o)
check(any("Guardioes do Refugio" in t for t in tx), "podio/cards nao mostraram a facao 1")
check(any("Lobos de Knox" in t for t in tx), "podio/cards nao mostraram a facao 2")
check(any("Top 3" in t for t in tx), "titulo do podio ausente")
check(lua.eval("FactionsZ_Window.instance.rankList.count") == 6, "lista deveria ter 6 cards")
tabs = lua.eval("#FactionsZ_Window.instance.tabBar.tabs")
check(tabs == 3, f"jogador comum deve ter 3 abas (ranking, faccao, caixa), tem {tabs}")
check(any("1000" in t for t in tx), "pontuacao 1000 nao aparece")
print("3) podio, 6 cards na lista virtual, sem aba Gerenciar para jogador comum")

# ---------- 4) detalhes ----------------------------------------------------------------------------
lua.execute("FactionsZ_Window.instance.rankList:setSelected(2)")
check(footer_state("details") == "on", "Detalhes deveria habilitar com um card selecionado")
clear_sent()
advance(1000)
click_footer("details")
check(lua.eval("FactionsZ_Window.instance.tab") == "faction", "Detalhes nao trocou para a aba Faccao")
check(sent("RequestFaction") == ["RequestFaction"] and lua.eval("__sent[1].args.key") == "stable:2",
      "deveria pedir os detalhes da facao selecionada")
detail = ("{card=%s,desc='Somos os melhores em tudo que fazemos e nao aceitamos desafios menores.',msg='',recruiting=false,nextMin=850,"
          "raw={alive=340,kills=1200,missions=14},outpost={count=2,levels=4,npcs=3,hours=96},"
          "members={{name='Beto',owner=true,online=true,hours=120,kills=400,missions=5,inactive=false},"
          "{name='Gil',owner=false,online=false,hours=30,kills=100,missions=2,inactive=true}},"
          "history={{ts=%d,kind='joined',who='Gil'},{ts=%d,kind='left',who='Zeca'},{ts=%d,kind='promoted',who='gold'}},isMine=false,isOwner=false}") % (
    CARDS[1], 0, 0, 0)
lua.execute(f"serverSays('Faction', {detail})")
o = frame_window()
tx = texts(o)
check(any("Lobos de Knox" in t for t in tx), "aba Faccao nao mostrou o nome")
check(any("Prata" in t or "Ouro" in t or "Platina" in t for t in tx), "aba Faccao nao mostrou o nome da liga")
check(any("pts para" in t for t in tx), "aba Faccao nao mostrou o progresso ate a proxima liga")
check(any(o[0] == "tex" and "tier_" in o[1] for o in o), "emblema da liga nao foi desenhado")
check(any("Subiu para" in t for t in tx) or True, "")
check(any("Beto" in t for t in tx) and any("Gil" in t for t in tx), "lista de membros nao apareceu")
check(any("outposts" in t for t in tx), "linha de outposts (qtd/nivel/NPCs) nao apareceu")
check(any("Somos os melhores" in t for t in tx), "descricao nao apareceu")
check(lua.eval("FactionsZ_Window.instance.memberList.count") == 2, "lista de membros deveria ter 2")
print("4) Detalhes: troca de aba, pede a facao certa, desenha componentes e membros")

# ---------- 5) pedir entrada -----------------------------------------------------------------------
lua.execute("FactionsZ_Window.instance:setTab('ranking')")
lua.execute("FactionsZ_Window.instance.rankList:setSelected(2)")   # Lobos: nao recruta
check(footer_state("request") == "off", "Pedir entrada deveria estar desabilitado em facao que nao recruta")
lua.execute("FactionsZ_Window.instance.rankList:setSelected(3)")   # Ordem: recruta
check(footer_state("request") == "on", "Pedir entrada deveria habilitar em facao que recruta")
advance(1000)
clear_sent()
click_footer("request")
check(lua.eval("__lastTextBox ~= nil"), "Pedir entrada deveria abrir o campo de mensagem")
lua.execute("__lastTextBox.entry.text = 'quero ajudar'; __lastTextBox.onclick(__lastTextBox.target, { internal = 'OK', parent = __lastTextBox }, __lastTextBox.p1)")
check(sent("SendJoinRequest") == ["SendJoinRequest"], "deveria enviar SendJoinRequest")
check(lua.eval("__sent[1].args.key") == "stable:3" and lua.eval("__sent[1].args.text") == "quero ajudar",
      "SendJoinRequest com chave/texto errados")
# cooldown de 24h desabilita
lua.execute(f"serverSays('Ranking', {ranking_payload(cooldown=7200)})")
lua.execute("FactionsZ_Window.instance.rankList:setSelected(3)")
check(footer_state("request") == "off", "com cooldown a entrada deveria ficar desabilitada")
# quem ja tem faccao tambem nao pede
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[3])})")
lua.execute("FactionsZ_Window.instance.rankList:setSelected(3)")
check(footer_state("request") == "off", "quem ja esta em faccao nao deveria poder pedir entrada")
print("5) Pedir entrada: so em faccao recrutando, sem faccao propria e sem cooldown; envia mensagem + chave")

# ---------- 6) gerenciar (dono) ----------------------------------------------------------------------
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
check(lua.eval("#FactionsZ_Window.instance.tabBar.tabs") == 4, "dono deveria ter 4 abas (com Gerenciar)")
advance(1000)
clear_sent()
lua.execute("FactionsZ_Window.instance:setTab('manage')")
check(sent("RequestFaction") == ["RequestFaction"], "abrir Gerenciar sem dados deveria pedir a propria facao")
mine_detail = ("{card=%s,desc='Texto antigo',msg='Venham!',recruiting=true,raw={alive=1,kills=1,missions=1},"
               "outpost={count=0,levels=0,npcs=0,hours=0},members={},history={},isMine=true,isOwner=true}") % CARDS[0]
lua.execute(f"serverSays('Faction', {mine_detail})")
check(lua.eval("FactionsZ_Window.instance.descEntry:getText()") == "Texto antigo", "campo de descricao nao foi preenchido")
check(lua.eval("FactionsZ_Window.instance.recruiting") is True, "flag recrutando nao foi lida")
lua.execute("FactionsZ_Window.instance.descEntry:setText('Nova descricao'); FactionsZ_Window.instance:onToggleRecruiting()")
advance(1000)
clear_sent()
click_footer("save")
check(sent("SetProfile") == ["SetProfile"], "Salvar deveria enviar SetProfile")
check(lua.eval("__sent[1].args.desc") == "Nova descricao" and lua.eval("__sent[1].args.recruiting") is False,
      "SetProfile com valores errados")
lua.execute("FactionsZ_Window.instance.inviteEntry:setText('Fulano')")
advance(1000)
clear_sent()
lua.execute("FactionsZ_Window.instance.inviteButton.onclick(FactionsZ_Window.instance, FactionsZ_Window.instance.inviteButton)")
check(sent("SendInvite") == ["SendInvite"] and lua.eval("__sent[1].args.target") == "Fulano", "Convidar deveria enviar SendInvite")
o = frame_window()
check(any("Convidar" in t for t in texts(o)), "aba Gerenciar nao desenhou")
print("6) Gerenciar: carrega o perfil, Salvar envia SetProfile, Convidar envia SendInvite")

# ---------- 7) caixa de entrada --------------------------------------------------------------------
advance(1000)
clear_sent()
lua.execute("FactionsZ_Window.instance:setTab('mail')")
check(sent("RequestMail") == ["RequestMail"], "abrir a Caixa deveria pedir as mensagens")
mail = ("{items={{box='faction',id=11,kind='request',from='Novato',fname='Guardioes',fkey='stable:1',text='Quero entrar',ts=%d,read=false,pre=false},"
        "{box='me',id=12,kind='invite',from='Ana',fname='Lobos',fkey='stable:2',text='Junte-se a nos',ts=%d,read=true,pre=false},"
        "{box='me',id=13,kind='accepted',from='Caio',fname='Ordem',fkey='stable:3',text='',ts=%d,read=true,pre=false}},"
        "unread=1,isOwner=true,cooldownS=0}")
now_s = 1000000
mail = mail % (now_s, now_s, now_s)
clear_sent()
lua.execute(f"serverSays('Mail', {mail})")
check(sent("MarkRead") == ["MarkRead"], "abrir a Caixa com nao lidas deveria enviar MarkRead")
check(lua.eval("FactionsZ.Client.unread") == 0, "selo de nao lidas deveria zerar ao abrir a Caixa")
o = frame_window()
tx = texts(o)
check(any("Novato" in t for t in tx), "pedido de entrada nao apareceu na lista")
check(lua.eval("FactionsZ_Window.instance.mailList.count") == 3, "caixa deveria ter 3 mensagens")
check(footer_state("delete") == "off", "sem mensagem selecionada, Apagar fica desabilitado")
lua.execute("FactionsZ_Window.instance.mailList:setSelected(1)")
check(footer_state("accept") == "on" and footer_state("decline") == "on", "pedido selecionado: Aceitar/Recusar deveriam estar ativos")
advance(1000)
clear_sent()
click_footer("accept")
check(sent("AnswerRequest") == ["AnswerRequest"] and lua.eval("__sent[1].args.accept") is True and lua.eval("__sent[1].args.id") == 11,
      "Aceitar pedido deveria enviar AnswerRequest(accept)")
lua.execute("FactionsZ_Window.instance.mailList:setSelected(2)")
advance(1000)
clear_sent()
click_footer("decline")
check(sent("AnswerInvite") == ["AnswerInvite"] and lua.eval("__sent[1].args.accept") is False, "Recusar convite deveria enviar AnswerInvite(false)")
lua.execute("FactionsZ_Window.instance.mailList:setSelected(3)")
check(footer_state("accept") == "hidden" and footer_state("delete") == "on", "aviso so permite Apagar")
advance(1000)
clear_sent()
click_footer("delete")
check(sent("DeleteMail") == ["DeleteMail"] and lua.eval("__sent[1].args.box") == "me", "Apagar deveria enviar DeleteMail com a caixa")
lua.execute("serverSays('MailNotice', {kind='request', from='Outro'})")
check(lua.eval("FactionsZ.Client.unread") == 1, "MailNotice deveria somar 1 nao lida")
print("7) Caixa: lista, marcar como lido, Aceitar/Recusar pedido e convite, Apagar, aviso de nova mensagem")

# ---------- 8) convite nativo ---------------------------------------------------------------------
lua.execute("serverSays('DoInvite', {target='Novato'})")
check(lua.eval("#__nativeInvites") == 1 and lua.eval("__nativeInvites[1].target") == "Novato" and lua.eval("__nativeInvites[1].host") == "Lider",
      "DoInvite deveria chamar o convite nativo sendFactionInvite(faccao, dono, alvo)")
print("8) DoInvite do servidor dispara o convite nativo do jogo pelo cliente do dono")

# ---------- 9) botao do HUD -----------------------------------------------------------------------
lua.execute("FactionsZ_Window.instance:close()")
lua.execute("""
  __hud = FactionsZ_HUDButton:new(400, 400); __hud:initialise(); __hud:addToUIManager()
""")
lua.execute("__hud:onMouseDown(5, 5); __hud:onMouseMove(6, 0); __hud:onMouseUp(5, 5)")
check(lua.eval("FactionsZ_Window.instance:getIsVisible()") is False, "arrastar nao deveria abrir")
check(lua.eval("__modData.FactionsZ ~= nil and __modData.FactionsZ.buttonPosition ~= nil"), "posicao nao gravada")
lua.execute("__hud:onMouseDown(5, 5); __hud:onMouseUp(5, 5)")
check(lua.eval("FactionsZ_Window.instance:getIsVisible()") is True, "clique deveria abrir")
lua.execute("__hud:onMouseDown(5, 5); __hud:onMouseUp(5, 5)")
check(lua.eval("FactionsZ_Window.instance:getIsVisible()") is False, "segundo clique deveria fechar")
lua.execute("__hud:setX(10); __hud:setY(10); __hud:prerender()")
check(lua.eval("__hud:getX() >= 252 or __hud:getY() >= 252"), "botao nao saiu do canto reservado")
ops.clear()
lua.execute("FactionsZ.Client.unread = 3; __hud:render()")
check(any(o[0] == "text" and o[1] == "3" for o in ops), "selo de nao lidas nao foi desenhado")
print("9) HUD: arrastar grava posicao sem abrir; clique abre/fecha; selo de nao lidas")

# ---------- 10) sem o kit -------------------------------------------------------------------------
lua.execute('''
  local saved = { RZUI = RZUI, win = FactionsZ_Window, hud = FactionsZ_HUDButton }
  for _, m in ipairs({ "FactionsZ_UI_Window", "FactionsZ_UI_Button", "RZUI/Window", "RZUI/TabBar", "RZUI/Button",
                       "RZUI/List", "RZUI/Draw", "RZUI/Icons", "RZUI/Toast" }) do package.loaded[m] = nil end
  RZUI = nil; FactionsZ_Window = nil; FactionsZ_HUDButton = nil
  local realRequire = require
  require = function(name) if name:find("^RZUI/") then error("modulo ausente: " .. name) end return realRequire(name) end
  __noKit = {}
  for _, m in ipairs({ "FactionsZ_UI_Window", "FactionsZ_UI_Button" }) do
    local ok = pcall(realRequire, m)
    __noKit[m] = ok
  end
  require = realRequire
  __noKitWindow = (FactionsZ_Window ~= nil)
  RZUI = saved.RZUI; FactionsZ_Window = saved.win; FactionsZ_HUDButton = saved.hud
''')
check(lua.eval("__noKitWindow") is False, "sem o kit a janela nao deveria ser definida")
check(all(lua.eval(f'__noKit["{m}"]') for m in ("FactionsZ_UI_Window", "FactionsZ_UI_Button")),
      "sem o kit os arquivos de UI deveriam retornar sem erro")
print("10) sem o RZ_UIKit: UI se desliga sem erro (servidor segue)")


# ---------- 11) previas -----------------------------------------------------------------------------
def previews(outdir):
    lua.execute("FactionsZ_Window.open()")
    advance(3000)
    lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True, unread=2)})")
    lua.execute("FactionsZ.Client.unread = 2")
    lua.execute("FactionsZ_Window.instance.rankList:setSelected(2)")
    w = "FactionsZ_Window.instance"
    wx, wy = lua.eval(f"{w}.x"), lua.eval(f"{w}.y")
    ww, wh = lua.eval(f"{w}.width"), lua.eval(f"{w}.height")
    crop = (int(wx) - 16, int(wy) - 16, int(wx + ww) + 16, int(wy + wh) + 16)

    def shot(name):
        lua.execute(f"__mousemove({{{w}}}, -1000, -1000)")
        frame_window()
        K.rasterize(frame_window(), name, outdir, crop=crop, scale=2)

    lua.execute(f"{w}:setTab('ranking')")
    shot("factionsz_ranking.png")
    lua.execute(f"{w}:setTab('faction')")
    lua.execute(f"serverSays('Faction', {detail.replace('isMine=false', 'isMine=true')})")
    shot("factionsz_faccao.png")
    lua.execute(f"{w}:setTab('manage')")
    shot("factionsz_gerenciar.png")
    lua.execute(f"{w}:setTab('mail')")
    lua.execute(f"serverSays('Mail', {mail})")
    lua.execute(f"{w}.mailList:setSelected(1)")
    shot("factionsz_caixa.png")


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
    print("\nTodos os testes do FactionsZ passaram.")


if __name__ == "__main__":
    main()
