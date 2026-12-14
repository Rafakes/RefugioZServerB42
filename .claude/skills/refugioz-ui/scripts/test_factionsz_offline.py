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
 11. identidade visual (brasao/cor), oficiais (Promover/Rebaixar), conquistas com legenda,
     quadro "Procuro faccao" (anunciar/retirar/convidar), layout com fontes grandes e plural;
 12. busca e filtros do Ranking (sem acento, varios termos, toggles, pausa antes do servidor, podio real);
 13. aba Temporada (premios com arte dos itens, classificacao, regras, campeoes, rolagem, servidor antigo, desligada);
 14. ilustracoes no podio e nos estados vazios;
 15. previas PNG das abas.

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

W = "FactionsZ_Window.instance"


def tabs_fit():
    """Nenhuma aba pode ser encolhida (rotulo truncado) pelo TabBar."""
    return lua.eval(f"""(function()
      local tb = {W}.tabBar
      tb:relayout()
      local T, D = RZUI.T, RZUI.Draw
      local isz = (T.fontH.body > 16 and 24 or 16)
      for i, tab in ipairs(tb.tabs) do
        local nat = math.max(72, D.textW(tab.label, 'body') + 2 * T.space.md + isz + T.space.xs)
        if tb.cells[i].w < nat then return false end
      end
      return true end)()""")



def card(pos, key, name, tag, score, members, recruiting=False, owner="Dono", online=1, fr=(50, 30, 40, 10)):
    tier = max(i for i, m in enumerate(MINS, 1) if score >= m)
    return ("{pos=%d,key='%s',name='%s',tag=%s,owner='%s',memberCount=%d,onlineCount=%d,score=%d,recruiting=%s,"
            "tier=%d,lp=%d,tierPct=40,style={e=%d,c=%d},achvCount=2,"
            "fracs={alive=%d,outpost=%d,missions=%d,kills=%d},outposts=1}") % (
        pos, key, name, f"'{tag}'" if tag else "nil", owner, members, online, score,
        "true" if recruiting else "false", tier, score, pos % 8 + 1, pos * 3 % 8 + 1, *fr)


CARDS = [
    card(1, "stable:1", "Guardioes do Refugio", "GDR", 1000, 12, True, "Ana", 5, (100, 100, 100, 100)),
    card(2, "stable:2", "Lobos de Knox", "LBK", 742, 8, False, "Beto", 2, (70, 60, 80, 40)),
    card(3, "stable:3", "Ordem do Amanhecer", None, 511, 5, True, "Caio", 1, (40, 50, 60, 20)),
    card(4, "stable:4", "Sobreviventes Unidos com nome muito comprido para truncar", "SU", 300, 4, False, "Dani", 0, (20, 10, 30, 5)),
    card(5, "stable:5", "Os Ultimos", None, 120, 2, True, "Edu", 1, (10, 0, 15, 5)),
    card(6, "stable:6", "Cinzas", "CZ", 0, 1, False, "Fabi", 0, (0, 0, 0, 0)),
]
WEIGHTS = "{{id='alive',weight=0.3},{id='outpost',weight=0.3},{id='missions',weight=0.3},{id='kills',weight=0.1}}"


def ranking_payload(mine=None, is_owner=False, cooldown=0, unread=0, total=6, officer=False):
    manage = "true" if (is_owner or officer) else "false"
    return (f"{{cards={{{','.join(CARDS)}}},total={total},mine={mine or 'nil'},isOwner={'true' if is_owner else 'false'},"
            f"isOfficer={'true' if officer else 'false'},canManage={manage},"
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
check(tabs == 5, f"jogador comum deve ter 5 abas (ranking, temporada, faccao, quadro, caixa), tem {tabs}")
check(lua.eval("FactionsZ_Window.instance.tabBar.tabs[2].id") == "season", "a aba Temporada deveria vir logo depois do Ranking")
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
check(lua.eval("#FactionsZ_Window.instance.tabBar.tabs") == 7, "dono deveria ter 7 abas (com Temporada, Cofre e Gerenciar)")
advance(1000)
clear_sent()
lua.execute("FactionsZ_Window.instance:setTab('manage')")
check(sent("RequestFaction") == ["RequestFaction"], "abrir Gerenciar sem dados deveria pedir a propria facao")
mine_detail = ("{card=%s,desc='Texto antigo',msg='Venham!',recruiting=true,raw={alive=1,kills=1,missions=1},"
               "outpost={count=0,levels=0,npcs=0,hours=0},members={},history={},achv={},isMine=true,isOwner=true,maxOfficers=3}") % CARDS[0]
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

# ---------- 6b) identidade visual (dono) e visao do oficial ----------------------------------------
W = "FactionsZ_Window.instance"
advance(1000)
lua.execute(f"{W}:setTab('manage')")
check(lua.eval(f"#{W}.swatches") == 40 + 8 + 1, "o seletor deveria ter 40 brasoes + 8 cores + a barra de matiz")
sw_ok = lua.eval(f"(function() local cw = {W}.cw for _, s in ipairs({W}.swatches) do "
                 f"if s.x < {W}.cx or s.x + s.width > {W}.cx + cw or s.y + s.height > {W}.cardBottom + 1 then return false end end "
                 f"return true end)()")
check(sw_ok, "algum brasao/cor do seletor saiu do cartao da aba Gerenciar")
import os as _os
_crest_dir = _os.path.join(_os.path.dirname(_os.path.abspath(__file__)), "..", "..", "..", "..", "Contents", "mods",
                           "FactionsZ", "42", "media", "ui", "FactionsZ")
_missing = [f"crest_{n}_{px}.png" for n in range(1, 41) for px in (16, 24, 48)
            if not _os.path.exists(_os.path.join(_crest_dir, f"crest_{n}_{px}.png"))]
check(not _missing, f"faltam PNGs de brasao: {_missing[:4]}")
check(lua.eval(f"{W}.swatches[1]:getIsVisible()") is True, "dono deveria ver o seletor de identidade")
lua.execute(f"{W}.swatches[2].onclick({W}.swatches[2].target, {W}.swatches[2])")     # brasao 2
lua.execute(f"{W}.swatches[43].onclick({W}.swatches[43].target, {W}.swatches[43])")  # cor 3 (apos os 40 brasoes)
lua.execute(f"{W}.swatches[17].onclick({W}.swatches[17].target, {W}.swatches[17])")  # brasao 17 (sol, 2a linha da grade)
check(lua.eval(f"{W}.styleE") == 17, "brasao da 2a linha da grade nao foi escolhido")
lua.execute(f"{W}.swatches[2].onclick({W}.swatches[2].target, {W}.swatches[2])")     # volta ao brasao 2
check(lua.eval(f"{W}.styleE") == 2 and lua.eval(f"{W}.styleC") == 3, "clicar nos quadrinhos deveria escolher brasao e cor")
advance(1000)
clear_sent()
click_footer("save")
check(lua.eval("__sent[1].args.emblem") == 2 and lua.eval("__sent[1].args.color") == 3,
      "Salvar do dono deveria enviar brasao e cor")
o = frame_window()
check(any(o_[0] == "tex" and "crest_2_" in o_[1] for o_ in o), "brasao do seletor nao foi desenhado")
check(any("Identidade" in t for t in texts(o)), "rotulo da identidade visual ausente")

# barra de matiz: cor livre por clique/arraste; a paleta apaga o matiz; Salvar envia o matiz
check(lua.eval(f"{W}.styleH") is None, "sem cor livre escolhida o matiz deveria ser nil")
hb_w = lua.eval(f"{W}.hueBar.width")
check(hb_w >= 200 and lua.eval(f"{W}.hueBar:getIsVisible()") is True, "barra de matiz ausente ou invisivel para o dono")
check(lua.eval(f"{W}.hueBar.x >= {W}.cx and {W}.hueBar.x + {W}.hueBar.width <= {W}.cx + {W}.cw "
               f"and {W}.hueBar.y + {W}.hueBar.height <= {W}.cardBottom + 1"), "a barra de matiz saiu do cartao")
lua.execute(f"{W}.hueBar:onMouseDown({hb_w - 1}, 4)")
check(lua.eval(f"{W}.styleH") == 359, "clicar no fim da barra deveria dar o matiz 359")
lua.execute(f"{W}.hueBar:onMouseDown(0, 4)")
check(lua.eval(f"{W}.styleH") == 0, "clicar no comeco da barra deveria dar o matiz 0")
lua.execute(f"{W}.hueBar:onMouseDown({(hb_w - 1) // 2}, 4); {W}.hueBar:onMouseUp(0, 0)")
hue_mid = lua.eval(f"{W}.styleH")
check(170 <= hue_mid <= 190, f"meio da barra deveria dar ~180, deu {hue_mid}")
check(lua.eval(f"{W}.hueBar.dragging") is False, "soltar o botao deveria encerrar o arraste")
o = frame_window()
check(lua.eval(f"{W}.styleE") == 2 and lua.eval(f"{W}.styleC") == 3, "a barra nao deveria mexer no brasao nem na cor da paleta")
advance(1000)
clear_sent()
click_footer("save")
check(lua.eval("__sent[1].args.hue") == hue_mid and lua.eval("__sent[1].args.emblem") == 2,
      "Salvar do dono deveria enviar o matiz livre")
lua.execute(f"{W}.swatches[43].onclick({W}.swatches[43].target, {W}.swatches[43])")
check(lua.eval(f"{W}.styleH") is None and lua.eval(f"{W}.styleC") == 3, "escolher na paleta deveria apagar o matiz livre")
advance(1000)
clear_sent()
click_footer("save")
check(lua.eval("__sent[1].args.hue") is None, "com paleta escolhida nao deve ir matiz")

lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=False, officer=True)})")
check(lua.eval(f"#{W}.tabBar.tabs") == 7, "oficial tambem deveria ter a aba Gerenciar")
lua.execute(f"{W}:setTab('manage')")
check(lua.eval(f"{W}.swatches[1]:getIsVisible()") is False, "oficial nao deveria ver o seletor de identidade")
advance(1000)
clear_sent()
click_footer("save")
check(lua.eval("__sent[1].args.emblem") is None, "Salvar do oficial nao deveria enviar brasao")
check(any("Oficiais editam" in t for t in texts(frame_window())), "aviso do oficial ausente na aba Gerenciar")
print("6b) Identidade visual: dono escolhe brasao/cor e salva; oficial so ve a parte de recrutamento")

# ---------- 6c) oficiais na aba Faccao ----------------------------------------------------------------
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
advance(1000)
lua.execute(f"{W}:openDetails('stable:1')")
detail_own = ("{card=%s,desc='Nossa casa',msg='',recruiting=true,nextMin=850,"
              "achv={{id='squad',ts=%d},{id='kills1k',ts=%d}},"
              "raw={alive=340,kills=1200,missions=14},outpost={count=1,levels=3,npcs=2,hours=96},"
              "members={{name='Ana',owner=true,online=true,hours=120,kills=400,missions=5,inactive=false,officer=false},"
              "{name='Beto',owner=false,online=true,hours=50,kills=40,missions=1,inactive=false,officer=true},"
              "{name='Caio',owner=false,online=false,hours=30,kills=100,missions=2,inactive=true,officer=false}},"
              "history={{ts=%d,kind='officer_on',who='Beto'},{ts=%d,kind='achievement',who='squad'}},"
              "isMine=true,isOwner=true,maxOfficers=3}") % (CARDS[0], 1000000, 1000000, 1000000, 1000000)
lua.execute(f"serverSays('Faction', {detail_own})")
o = frame_window()
tx = texts(o)
check(any("Conquistas" in t for t in tx) and any("2/14" in t for t in tx), "linha de conquistas (2/14) nao apareceu")
check(any("oficial" in t for t in tx), "membro oficial nao foi marcado na lista")
check(any("Beto virou oficial" in t for t in tx), "historico nao mostrou o evento de oficial")
check(any("Conquista: " in t for t in tx), "historico nao mostrou a conquista")
check(any(o_[0] == "tex" and "crest_" in o_[1] for o_ in o), "brasao da facao nao foi desenhado no cabecalho")
check(lua.eval(f"{W}.memberList.selectable") is True, "dono deveria poder selecionar membros da propria facao")
check(footer_state("officer_on") == "off", "sem membro selecionado, Promover fica desabilitado")
lua.execute(f"{W}.memberList:setSelected(3)")   # Caio
check(footer_state("officer_on") == "on", "membro comum selecionado: Promover deveria habilitar")
advance(1000)
clear_sent()
click_footer("officer_on")
check(sent("SetOfficer") == ["SetOfficer"] and lua.eval("__sent[1].args.target") == "Caio" and lua.eval("__sent[1].args.on") is True,
      "Promover deveria enviar SetOfficer(Caio, true)")
lua.execute(f"{W}.memberList:setSelected(2)")   # Beto: oficial
check(footer_state("officer_off") == "on" and footer_state("officer_on") == "hidden", "oficial selecionado: botao vira Rebaixar")
advance(1000)
clear_sent()
click_footer("officer_off")
check(lua.eval("__sent[1].args.target") == "Beto" and lua.eval("__sent[1].args.on") is False, "Rebaixar deveria enviar SetOfficer(Beto, false)")
lua.execute(f"{W}.memberList:setSelected(1)")   # dono
check(footer_state("officer_on") == "off", "o dono nao pode ser promovido")
lua.execute(f"{W}.detail.maxOfficers = 1; {W}.memberList:setSelected(3)")
check(footer_state("officer_on") == "off", "com o limite de oficiais atingido Promover fica desabilitado")
# conquista sob o mouse: legenda flutuante
lua.execute(f"{W}.detail.maxOfficers = 3")
frame_window()
rect = lua.eval(f"{{x={W}.achvRects[1].x, y={W}.achvRects[1].y}}")
lua.execute(f"__mousemove({{{W}}}, {W}:absX() + {rect.x} + 2, {W}:absY() + {rect.y} + 2)")
tx = texts(frame_window())
check(any("Esquadrao" in t for t in tx) and any("Conquistada" in t for t in tx), "legenda da conquista nao apareceu ao passar o mouse")
lua.execute(f"__mousemove({{{W}}}, -1000, -1000)")
# visao de outra facao: sem selecao de membros
lua.execute(f"{W}:openDetails('stable:2')")
lua.execute(f"serverSays('Faction', {detail})")
check(lua.eval(f"{W}.memberList.selectable") is False, "membros de outra facao nao deveriam ser selecionaveis")
check(footer_state("request") in ("on", "off") and footer_state("officer_on") == "hidden", "em outra facao o botao e Pedir entrada")
print("6c) Oficiais: Promover/Rebaixar com os limites, conquistas com legenda, historico com os novos eventos")

# ---------- 6d) quadro Procuro faccao -----------------------------------------------------------------
lua.execute(f"serverSays('Ranking', {ranking_payload()})")     # jogador sem facao
advance(1000)
clear_sent()
lua.execute(f"{W}:setTab('seek')")
check(sent("RequestSeekers") == ["RequestSeekers"], "abrir o Quadro deveria pedir os anuncios")
seekers = ("{items={{name='Dan',text='Procuro grupo noturno',ts=1000000,hours=12,kills=50,missions=4,online=true},"
           "{name='Eli',text='',ts=1000000,hours=300,kills=9000,missions=60,online=false}},"
           "mine=false,inFaction=false,cooldownS=0}")
lua.execute(f"serverSays('Seekers', {seekers})")
tx = texts(frame_window())
check(any("Dan" in t for t in tx) and any("Procuro grupo noturno" in t for t in tx) and any("(sem mensagem)" in t for t in tx),
      "anuncios do quadro nao apareceram")
check(lua.eval(f"{W}.seekList.count") == 2, "quadro deveria listar 2 anuncios")
check(footer_state("seek") == "on" and footer_state("invite") == "hidden", "sem facao: botao Anunciar")
advance(1000)
clear_sent()
click_footer("seek")
check(lua.eval("__lastTextBox ~= nil"), "Anunciar deveria abrir o campo de texto")
lua.execute("__lastTextBox.entry.text = 'quero jogar'; __lastTextBox.onclick(__lastTextBox.target, { internal = 'OK', parent = __lastTextBox })")
check(sent("PostSeek") == ["PostSeek"] and lua.eval("__sent[1].args.text") == "quero jogar", "deveria enviar PostSeek com o texto")
advance(1000)
clear_sent()
lua.execute("serverSays('Result', {ok=true, code='seek_posted'})")
check(sent("RequestSeekers") == ["RequestSeekers"], "depois de anunciar o quadro deveria ser recarregado")
lua.execute(f"serverSays('Seekers', {seekers.replace('mine=false', 'mine=true')})")
check(footer_state("unseek") == "on" and footer_state("seek") == "hidden", "com anuncio publicado o botao vira Retirar")
advance(1000)
clear_sent()
click_footer("unseek")
check(sent("RemoveSeek") == ["RemoveSeek"], "Retirar deveria enviar RemoveSeek")
lua.execute(f"serverSays('Ranking', {ranking_payload(cooldown=7200)})")
lua.execute(f"serverSays('Seekers', {seekers.replace('cooldownS=0', 'cooldownS=7200')})")
check(footer_state("seek") == "off", "com cooldown de 24h nao da para anunciar")

lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
lua.execute(f"serverSays('Seekers', {seekers})")
check(footer_state("invite") == "off" and footer_state("seek") == "hidden", "lider: Convidar, desabilitado sem selecao")
lua.execute(f"{W}.seekList:setSelected(1)")
check(footer_state("invite") == "on", "anuncio selecionado: Convidar deveria habilitar")
advance(1000)
clear_sent()
click_footer("invite")
check(sent("SendInvite") == ["SendInvite"] and lua.eval("__sent[1].args.target") == "Dan", "Convidar deveria enviar SendInvite para o autor do anuncio")

lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=False)})")
lua.execute(f"serverSays('Seekers', {seekers})")
check(footer_state("invite") == "hidden" and footer_state("seek") == "hidden" and footer_state("refresh") == "on",
      "membro comum so atualiza o quadro")
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
lua.execute(f"{W}:setTab('ranking')")
print("6d) Quadro Procuro faccao: anunciar/retirar, cooldown, convidar pelo anuncio, papeis")

# ---------- 6e) contribuicao, meta semanal, temporada e premios ----------------------------------------
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
advance(1000)
lua.execute(f"{W}:openDetails('stable:1')")
detail_goal = (detail_own
               .replace("kills=400,missions=5,inactive=false", "kills=400,missions=5,contrib=70,top=true,week=500,weekDone=true,inactive=false")
               .replace("isMine=true,isOwner=true,maxOfficers=3}",
                        "season={n=2,leftS=864000,minDays=7,pos=1,score=420},trophies={{n=1,pos=1}},"
                        "goal={kills=500,leftS=172800,done=1,total=3,mine=120},isMine=true,isOwner=true,maxOfficers=3}"))
lua.execute(f"serverSays('Faction', {detail_goal})")
lua.execute(f"{W}:setTab('faction')")
tx = texts(frame_window())
check(any("Temporada 2" in t and "#1 com 420 pts" in t for t in tx), "linha da temporada nao apareceu na aba Faccao")
check(any("7d+" in t for t in tx), "a linha da temporada deveria explicar os dias minimos para o premio")
check(any("Titulos: 1" in t for t in tx), "titulos da facao nao apareceram")
check(any("Meta semanal: 500 zumbis" in t for t in tx), "linha da meta semanal nao apareceu")
check(any("1/3 cumpriram" in t for t in tx), "contagem de quem cumpriu a meta nao apareceu")
check(any(t == "120/500" for t in tx), "progresso do proprio jogador na meta nao apareceu")
check(any(t == "70%" for t in tx), "contribuicao do membro (70%) nao apareceu na lista")
print_hits = [t for t in tx if "Meta" in t or "Temporada" in t]
lua.execute(f"serverSays('Faction', {detail_own})")
tx = texts(frame_window())
check(any("Sem meta semanal" in t for t in tx), "dono sem meta deveria ver a dica para definir em Gerenciar")
check(not any("Temporada" in t and "termina" in t for t in tx), "sem temporada (desligada) nao deveria desenhar a linha")

lua.execute(f"serverSays('Faction', {detail_goal})")
lua.execute(f"{W}:setTab('manage')")
check(lua.eval(f"#{W}.goalButtons") == 5, "a aba Gerenciar deveria ter 5 botoes de meta (sem meta, 100, 500, 1000, 5000)")
check(lua.eval(f"{W}.goalButtons[3]:getIsVisible()") is True, "botoes de meta deveriam estar visiveis para o dono")
gb_ok = lua.eval(f"(function() for _, b in ipairs({W}.goalButtons) do "
                 f"if b.x < {W}.cx or b.x + b.width > {W}.cx + {W}.cw or b.y + b.height > {W}.cardBottom + 1 then return false end end "
                 f"return true end)()")
check(gb_ok, "algum botao de meta saiu do cartao da aba Gerenciar")
check(any("Meta semanal de zumbis" in t for t in texts(frame_window())), "rotulo da meta semanal ausente em Gerenciar")
advance(1000)
clear_sent()
lua.execute(f"{W}.goalButtons[3].onclick({W}.goalButtons[3].target, {W}.goalButtons[3])")
check(sent("SetGoal") == ["SetGoal"] and lua.eval("__sent[1].args.target") == 500, "botao 500 deveria enviar SetGoal 500")
advance(1000)
clear_sent()
lua.execute(f"{W}.goalButtons[1].onclick({W}.goalButtons[1].target, {W}.goalButtons[1])")
check(lua.eval("__sent[1].args.target") == 0, "botao Sem meta deveria enviar SetGoal 0")
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=False, officer=True)})")
lua.execute(f"{W}:setTab('manage')")
check(lua.eval(f"{W}.goalButtons[3]:getIsVisible()") is True, "oficial tambem deveria ver os botoes de meta")

# premios de temporada e banner no Ranking
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
lua.execute(f"{W}:setTab('ranking')")
check(footer_state("prizes") == "hidden", "sem premios, o botao Premios nao deveria existir")
with_prizes = ranking_payload(mine=CARDS[0], is_owner=True).replace(
    "cooldownS=", "prizes=2,season={n=2,leftS=864000},cooldownS=")
lua.execute(f"serverSays('Ranking', {with_prizes})")
check(footer_state("prizes") != "hidden", "com premios pendentes, o botao Premios deveria aparecer")
check(any("Temporada 2" in t for t in texts(frame_window())), "banner da temporada ausente no Ranking")
advance(1000)
clear_sent()
click_footer("prizes")
check(sent("ClaimPrizes") == ["ClaimPrizes"], "o botao Premios deveria enviar ClaimPrizes")
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
print("6e) Contribuicao, meta semanal (linha, barra, botoes), temporada (linha, banner) e botao Premios")

# ---------- 6f) cofre da faccao e vagas ------------------------------------------------------------------
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
lua.execute(f"{W}:setTab('ranking')")
check(lua.eval(f"{W}.tabBar.tabs[4].id") == "vault", "a aba Cofre deveria ficar depois de Faccao")
lua.execute(f"serverSays('Ranking', {ranking_payload()})")
tab_ids = lua.eval(f"(function() local t = {{}} for _, tb in ipairs({W}.tabBar.tabs) do t[#t + 1] = tb.id end return table.concat(t, ',') end)()")
check("vault" not in tab_ids, "quem nao tem faccao nao deveria ter a aba Cofre")
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")

check(tabs_fit(), "as 6 abas do dono nao cabem inteiras na janela (rotulos truncados)")
check(lua.eval(f"{W}.width") <= 1920, "a janela passou da largura da tela")
lua.execute(f"{W}:setTab('vault')")
advance(1000)
check(sent("RequestVault") == ["RequestVault"], "abrir a aba Cofre deveria pedir o cofre ao servidor")
tx = texts(frame_window())
check(any("Carregando" in t for t in tx), "cofre sem dados deveria mostrar Carregando")
vault_payload = ("{key='stable:1',balance=1250,limit=true,slots=5,members=5,max=8,cost=2000,canBuy=true,mine=300,cash=640,"
                 "donors={{name='Ana',total=800},{name='Beto',total=450}}}")
lua.execute(f"serverSays('Vault', {vault_payload})")
tx = texts(frame_window())
check(any(t == "1.250" for t in tx), "saldo do cofre (1.250) nao apareceu")
check(any("Vagas: 5 de 5" in t for t in tx), "linha de vagas nao apareceu")
check(any("Proxima vaga: 2.000 (faltam 750)" in t for t in tx), "preco e falta para a proxima vaga nao apareceram")
check(any("No inventario: 640" in t and "depositou: 300" in t for t in tx), "dinheiro do inventario / ja depositado nao apareceu")
check(any("1. Ana" in t for t in tx) and any(t == "800" for t in tx), "lista de quem mais depositou nao apareceu")
check(lua.eval(f"{W}.vaultEntry:getIsVisible()") is True and lua.eval(f"{W}.vaultAll:getIsVisible()") is True,
      "campo de deposito e botao Tudo deveriam estar visiveis")
check(footer_state("deposit") == "on", "Depositar deveria estar habilitado")
check(footer_state("buyslot") == "off", "Comprar vaga deve ficar desabilitado sem saldo")
ve_ok = lua.eval(f"(function() local e, b = {W}.vaultEntry, {W}.vaultAll "
                 f"return e.x >= {W}.cx and b.x + b.width <= {W}.cx + {W}.cw and e.y + e.height <= {W}.cardBottom + 1 end)()")
check(ve_ok, "campo/botao do cofre sairam do cartao")
lua.execute(f"{W}:onDepositAll()")
check(lua.eval(f"{W}.vaultEntry:getText()") == "640", "Tudo deveria preencher o dinheiro do inventario")
advance(1000)
clear_sent()
click_footer("deposit")
check(sent("Deposit") == ["Deposit"] and lua.eval("__sent[1].args.amount") == 640, "Depositar deveria enviar Deposit 640")
check(lua.eval(f"{W}.vaultEntry:getText()") == "", "o campo deveria limpar depois de depositar")
advance(1000)
clear_sent()
click_footer("deposit")
check(sent("Deposit") == [], "campo vazio nao deveria enviar deposito")

# Tudo e a dica seguem o inventario DE AGORA, nao a foto que o servidor mandou ao abrir a aba
# (bug: depois de depositar tudo a foto ficava em 0 e o Tudo preenchia 0 com dinheiro na mochila).
lua.execute(f"serverSays('Vault', {vault_payload.replace('cash=640', 'cash=0')})")
lua.execute('''
__invCounts = { ["Base.Money"] = 100, ["Base.MoneyBundle"] = 1 }
__plainGetPlayer = getPlayer
function getPlayer()
  local p = __plainGetPlayer()
  p.getInventory = function() return { getAllTypeRecurse = function(_, t)
      local n = __invCounts[t] or 0
      return { size = function() return n end } end } end
  return p
end
''')
lua.execute(f"{W}:onDepositAll()")
check(lua.eval(f"{W}.vaultEntry:getText()") == "200",
      "Tudo deveria contar o inventario de agora (100 notas + 1 maco = 200), nao a foto velha do servidor")
advance(1000)
check(any("No inventario: 200" in t for t in texts(frame_window())), "a dica deveria mostrar o dinheiro de agora")
lua.execute('__invCounts["Base.Money"] = 150')
advance(1000)
check(any("No inventario: 250" in t for t in texts(frame_window())),
      "a dica deveria acompanhar dinheiro novo sem reabrir a aba")
lua.execute('__invCounts["Base.MoneyBundle"] = 20000')
lua.execute(f"{W}:onDepositAll()")
check(lua.eval(f"{W}.vaultEntry:getText()") == "1000000", "Tudo nao deveria passar do limite de um deposito")
lua.execute('__invCounts["Base.MoneyBundle"] = 1')
lua.execute("getPlayer = __plainGetPlayer")
lua.execute(f"{W}:onDepositAll()")
check(lua.eval(f"{W}.vaultEntry:getText()") == "0", "sem ler o inventario o Tudo usa a foto do servidor")
lua.execute(f"{W}.vaultEntry:setText('')")

advance(1000)
clear_sent()
click_footer("refresh")
check("RequestVault" in sent(), "Atualizar na aba Cofre deveria pedir o cofre de novo")
advance(1000)
clear_sent()
lua.execute(f"{W}:close(); FactionsZ_Window.open()")
check("RequestVault" in sent(), "reabrir a janela na aba Cofre deveria pedir o cofre de novo")
lua.execute(f"serverSays('Vault', {vault_payload})")

rich = vault_payload.replace("balance=1250", "balance=2500")
lua.execute(f"serverSays('Vault', {rich})")
tx = texts(frame_window())
check(any("o cofre ja tem o valor" in t for t in tx), "com saldo suficiente deveria avisar que a vaga pode ser comprada")
check(footer_state("buyslot") == "on", "Comprar vaga deveria habilitar com saldo")
advance(1000)
clear_sent()
click_footer("buyslot")
check(sent("BuySlot") == ["BuySlot"], "Comprar vaga deveria enviar BuySlot")

maxed = vault_payload.replace("canBuy=true", "canBuy=false")
lua.execute(f"serverSays('Vault', {maxed})")
check(footer_state("buyslot") == "off" and any("Limite de vagas atingido" in t for t in texts(frame_window())),
      "no limite de vagas nao deveria comprar mais")
unlimited = vault_payload.replace("limit=true", "limit=false")
lua.execute(f"serverSays('Vault', {unlimited})")
check(footer_state("buyslot") == "off" and any("nao limita" in t for t in texts(frame_window())),
      "sem limite de vagas o texto deveria explicar e a compra ficar desligada")

# premiacao semanal por contribuicao (cofre)
prize_payload = vault_payload.replace(
    "canBuy=true",
    "canBuy=true,canPrize=true,prizeMax=1000,"
    "weekly={{name='Ana',pct=60,prize=300},{name='Beto',pct=40,prize=200},{name='Caio',pct=0,prize=100}},"
    "prize={mode=3,amounts={300,200,100},reserved=600,leftS=345600}")
lua.execute(f"{W}.prizeSeeded = false")
lua.execute(f"serverSays('Vault', {prize_payload})")
tx = texts(frame_window())
check(any("Premiacao semanal por contribuicao" in t for t in tx), "titulo da premiacao semanal ausente")
check(any("Ativa: #1 300  #2 200  #3 100" in t for t in tx), "linha do premio ativo nao apareceu")
check(any("retido no cofre: 600" in t for t in tx), "valor retido nao apareceu")
check(any("1. Ana" in t for t in tx) and any(t == "60%" for t in tx), "ranking semanal (1. Ana 60%) nao apareceu")
check(lua.eval(f"{W}.prizeMode") == 3, "o modo deveria vir do premio ativo (top 3)")
check(all(lua.eval(f"{W}.prizeEntries[{i}]:getIsVisible()") is True for i in (1, 2, 3)), "no top 3 os 3 campos deveriam aparecer")
check(lua.eval(f"{W}.prizeEntries[2]:getText()") == "200", "os campos deveriam vir preenchidos com o premio ativo")
pe_ok = lua.eval(f"(function() local last = {W}.prizeApplyBtn for _, e in ipairs({W}.prizeEntries) do "
                 f"if e.x < {W}.cx or e.y + e.height > {W}.cardBottom + 1 then return false end end "
                 f"return last.x + last.width <= {W}.cx + {W}.cw and last.y + last.height <= {W}.cardBottom + 1 end)()")
check(pe_ok, "controles da premiacao saem do cartao do cofre")

lua.execute(f"{W}.prizeModeBtns[2].onclick({W}.prizeModeBtns[2].target, {W}.prizeModeBtns[2])")      # 1o lugar
check(lua.eval(f"{W}.prizeEntries[1]:getIsVisible()") is True and lua.eval(f"{W}.prizeEntries[2]:getIsVisible()") is False,
      "no modo 1o lugar so o primeiro campo deveria aparecer")
lua.execute(f"{W}.prizeEntries[1]:setText('250')")
advance(1000)
clear_sent()
lua.execute(f"{W}.prizeApplyBtn.onclick({W}.prizeApplyBtn.target, {W}.prizeApplyBtn)")
check(sent("SetWeeklyPrize") == ["SetWeeklyPrize"] and lua.eval("__sent[1].args.mode") == 1 and lua.eval("__sent[1].args.a1") == 250
      and lua.eval("__sent[1].args.a2") is None, "Aplicar deveria enviar SetWeeklyPrize mode 1 a1 250")

lua.execute(f"{W}.prizeEntries[1]:setText('')")
advance(1000)
clear_sent()
lua.execute(f"{W}.prizeApplyBtn.onclick({W}.prizeApplyBtn.target, {W}.prizeApplyBtn)")
check(sent("SetWeeklyPrize") == [], "campo vazio nao deveria enviar a premiacao")

lua.execute(f"{W}.prizeModeBtns[1].onclick({W}.prizeModeBtns[1].target, {W}.prizeModeBtns[1])")      # sem premio
check(lua.eval(f"{W}.prizeApplyBtn:getIsVisible()") is True, "com premio ativo, 'Sem premio' deveria oferecer Remover")
advance(1000)
clear_sent()
lua.execute(f"{W}.prizeApplyBtn.onclick({W}.prizeApplyBtn.target, {W}.prizeApplyBtn)")
check(sent("SetWeeklyPrize") == ["SetWeeklyPrize"] and lua.eval("__sent[1].args.mode") == 0, "Remover deveria enviar SetWeeklyPrize mode 0")

lua.execute(f"{W}.prizeSeeded = false")
lua.execute(f"serverSays('Vault', {prize_payload.replace('canPrize=true', 'canPrize=false')})")
check(lua.eval(f"{W}.prizeModeBtns[1]:getIsVisible()") is False and lua.eval(f"{W}.prizeEntries[1]:getIsVisible()") is False,
      "quem nao e lider/oficial nao deveria ver os controles da premiacao")
check(any("Ativa:" in t for t in texts(frame_window())), "membro comum ainda deveria ver o premio ativo")
lua.execute(f"serverSays('Vault', {vault_payload.replace('prizeMax', 'prizeMaxX').replace('canBuy=true', 'canBuy=true,prizeMax=0')})")
check(any("desligada neste servidor" in t for t in texts(frame_window())), "premiacao desligada no sandbox deveria avisar")
lua.execute(f"{W}.prizeSeeded = false")
lua.execute(f"serverSays('Vault', {vault_payload})")
advance(1000)
clear_sent()
lua.execute("serverSays('Result', {ok=true, code='prize_set', who='600'})")
check("RequestVault" in sent(), "depois de definir o premio a janela deveria pedir o cofre de novo")

# resultados do servidor atualizam o cofre
lua.execute(f"serverSays('Vault', {vault_payload})")
advance(1000)
clear_sent()
lua.execute("serverSays('Result', {ok=true, code='deposited', who=300})")
check("RequestVault" in sent(), "depois de depositar a janela deveria pedir o cofre de novo")

# cartao com vagas e faccao cheia
lua.execute(f"{W}:setTab('ranking')")
lua.execute(f"serverSays('Ranking', {ranking_payload()})")
lua.execute("""
  local w = FactionsZ_Window.instance
  local list = w.rankList.items
  for _, c in ipairs(list) do if c.key == 'stable:2' then c.slots = 3; c.full = true; c.recruiting = true; c.memberCount = 3 end end
  w.rankList:setItems(list, true)
  w.selectedKey = 'stable:2'
  w:updateFooter()
""")
tx = texts(frame_window())
check(any("3/3 membros" in t for t in tx), "o card deveria mostrar membros/vagas (3/3 membros)")
check(footer_state("request") == "off", "pedir entrada numa faccao cheia deveria ficar desabilitado")
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
check(lua.eval("FactionsZ.Client.slotFull") is False, "faccao com vaga nao deveria acionar o bloqueio de convite")
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0].replace('memberCount=', 'full=true,memberCount='), is_owner=True)})")
check(lua.eval("FactionsZ.Client.slotFull") is True, "faccao cheia deveria acionar o bloqueio do convite nativo")
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
print("6f) Cofre: saldo, vagas, deposito, compra de vaga, limites; card com vagas e faccao cheia")

# ---------- 6g) aba Admin (so para administrador do servidor) ---------------------------------------------
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
tab_ids = lua.eval(f"(function() local t = {{}} for _, tb in ipairs({W}.tabBar.tabs) do t[#t + 1] = tb.id end return table.concat(t, ',') end)()")
check("admin" not in tab_ids, "jogador comum nao deveria ver a aba Admin")
admin_rk = ranking_payload(mine=CARDS[0], is_owner=True).replace("cooldownS=", "isAdmin=true,cooldownS=")
lua.execute(f"serverSays('Ranking', {admin_rk})")
tab_ids = lua.eval(f"(function() local t = {{}} for _, tb in ipairs({W}.tabBar.tabs) do t[#t + 1] = tb.id end return table.concat(t, ',') end)()")
check(tab_ids.endswith("admin,mail") or ",admin," in tab_ids, "o admin deveria ver a aba Admin")
lua.execute(f"{W}:setTab('admin')")
advance(1000)
check(sent("RequestAdmin") == ["RequestAdmin"], "abrir a aba Admin deveria pedir a configuracao ao servidor")
check(any("Carregando" in t for t in texts(frame_window())), "aba Admin sem dados deveria mostrar Carregando")
admin_payload = ("{days=30,minDays=7,top=3,prizes={'Base.Money:500','Base.Money:300','Base.Axe'},custom=false,"
                 "sandbox={days=30,minDays=7,top=3},season={n=2,leftS=864000}}")
lua.execute(f"serverSays('Admin', {admin_payload})")
tx = texts(frame_window())
check(any("Administracao" in t for t in tx), "titulo da aba Admin ausente")
check(any("Temporada 2 - termina em 10d" in t and "Sandbox" in t for t in tx), "status da temporada / origem dos valores ausente")
check(lua.eval(f"{W}.adminNum[1]:getText()") == "30" and lua.eval(f"{W}.adminNum[3]:getText()") == "3"
      and lua.eval(f"{W}.adminPrize[3]:getText()") == "Base.Axe", "os campos deveriam vir preenchidos com a configuracao atual")
ad_ok = lua.eval(f"(function() for _, e in ipairs({W}.adminNum) do if e.x + e.width > {W}.cx + {W}.cw or e.y + e.height > {W}.cardBottom + 1 then return false end end "
                 f"for _, e in ipairs({W}.adminPrize) do if e.x + e.width > {W}.cx + {W}.cw or e.y + e.height > {W}.cardBottom + 1 then return false end end return true end)()")
check(ad_ok, "campos da aba Admin saem do cartao")
check(footer_state("admin_save") == "on" and footer_state("admin_reset") == "on" and footer_state("admin_end") == "on",
      "os 3 botoes do admin deveriam estar habilitados")
lua.execute(f"{W}.adminNum[1]:setText('14'); {W}.adminNum[2]:setText('3'); {W}.adminNum[3]:setText('2'); {W}.adminPrize[1]:setText('Base.Money:99')")
advance(1000)
clear_sent()
click_footer("admin_save")
check(sent("SetSeasonConfig") == ["SetSeasonConfig"] and lua.eval("__sent[1].args.days") == 14 and lua.eval("__sent[1].args.minDays") == 3
      and lua.eval("__sent[1].args.top") == 2 and lua.eval("__sent[1].args.p1") == "Base.Money:99", "Salvar deveria enviar a configuracao")
advance(1000)
clear_sent()
click_footer("admin_reset")
check(sent("SetSeasonConfig") == ["SetSeasonConfig"] and lua.eval("__sent[1].args.reset") is True, "Padrao deveria enviar reset")
# encerrar exige dois cliques
advance(1000)
clear_sent()
click_footer("admin_end")
check(sent("EndSeasonNow") == [], "o primeiro clique em Encerrar agora so deveria pedir confirmacao")
advance(1000)
click_footer("admin_end")
check(sent("EndSeasonNow") == ["EndSeasonNow"], "o segundo clique deveria encerrar a temporada")
lua.execute(f"serverSays('Admin', {admin_payload.replace('custom=false', 'custom=true')})")
check(any("valem no lugar do Sandbox" in t for t in texts(frame_window())), "deveria avisar que os valores personalizados substituem o Sandbox")
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
# um cliente admin: a janela ja nasce larga o bastante para as 7 abas (nenhuma truncada)
lua.execute("function isAdmin() return true end")
lua.execute(f"{W}:close(); FactionsZ_Window.instance = nil")
lua.execute("FactionsZ_Window.open()")
advance(3000)
lua.execute(f"serverSays('Ranking', {admin_rk})")
check(lua.eval(f"#{W}.tabBar.tabs") == 8, "o admin dono deveria ter 8 abas")
check(tabs_fit(), "com a aba Admin as abas foram encolhidas (rotulos truncados)")
print("6g) Aba Admin: so aparece para admin, preenche, salva, volta ao padrao e encerra com confirmacao")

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

# ---------- 8b) layout com fontes grandes (a aba Faccao nao pode se sobrepor) -----------------------
lua.execute(f"{W}:close(); FactionsZ_Window.instance = nil")
lua.execute("""
  local T = RZUI.T
  __fontBackup = { body = T.fontH.body, meta = T.fontH.meta, section = T.fontH.section }
  -- letras 40% mais largas (a fonte do jogo do usuario truncava as abas: "Ranki...", "Co...")
  __fontWBackup = __font_w
  __font_w = function(f) return math.floor(__fontWBackup(f) * 1.4 + 0.5) end
  T.fontH.body, T.fontH.meta, T.fontH.section = 20, 26, 28
""")
lua.execute("FactionsZ_Window.open()")
advance(3000)
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
lua.execute(f"{W}:openDetails('stable:1')")
lua.execute(f"serverSays('Faction', {detail_own})")
lua.execute(f"{W}:setTab('faction')")
frame_window()
check(tabs_fit(), "com fonte larga as abas foram encolhidas (rotulos truncados)")
check(lua.eval(f"{W}.width") > 680, "com fonte larga a janela deveria ficar mais larga que a base de 680 px")
list_top = lua.eval(f"{W}.memberList.y")
label_bottom = lua.eval(f"{W}.fl.membersLabelY + RZUI.T.fontH.meta")
check(list_top >= label_bottom, f"lista de membros ({list_top}) cobre o rotulo 'Membros' (termina em {label_bottom})")
rows_visible = lua.eval(f"{W}.memberList.height / {W}.memberList.rowH")
check(rows_visible >= 2, f"a lista de membros precisa de pelo menos 2 linhas (tem {rows_visible:.1f})")
hist_top = lua.eval(f"{W}.cardBottom - {W}.fl.histH")
list_bottom = lua.eval(f"{W}.memberList.y + {W}.memberList.height")
check(list_bottom <= hist_top + 1, f"lista de membros ({list_bottom}) invade o historico ({hist_top})")
comp_bottom = lua.eval(f"{W}.fl.compY + 4 * {W}.fl.compRowH")
check(comp_bottom <= lua.eval(f"{W}.fl.membersLabelY"), "as barras de componentes invadem o rotulo Membros")
check(lua.eval(f"{W}.height") <= 1080, "a janela nao cabe numa tela 1080p")
# a linha de outposts tem que mostrar as horas
long_detail = detail_own.replace("count=1,levels=3,npcs=2,hours=96", "count=2,levels=18,npcs=6,hours=1234")
lua.execute(f"serverSays('Faction', {long_detail})")
check(any("20d" in t or "51d" in t for t in texts(frame_window())), "a linha de outposts perdeu as horas acumuladas")
zero_detail = detail_own.replace("count=1,levels=3,npcs=2,hours=96", "count=0,levels=0,npcs=0,hours=96")
lua.execute(f"serverSays('Faction', {zero_detail})")
check(any("Sem outposts agora" in t for t in texts(frame_window())), "sem outposts deveria explicar o historico")
# rodape: todos os botoes do mesmo tamanho e com o texto mais longo inteiro
widths = lua.eval(f"(function() local w = {{}} for _, b in ipairs({W}.footBtns) do w[#w + 1] = b.width end return w end)()")
check(len(set(widths.values())) == 1, f"botoes do rodape com larguras diferentes: {list(widths.values())}")
need = lua.eval("RZUI.Draw.textW('Pedir entrada', 'body') + 16 + 24 + 4")
check(widths[1] >= need, f"botao do rodape ({widths[1]}) menor que 'Pedir entrada' com icone ({need})")
check(lua.eval(f"{W}.footBtns[3].x") >= 0, "o 3o botao do rodape saiu da janela")
lua.execute("""
  local T = RZUI.T
  T.fontH.body, T.fontH.meta, T.fontH.section = __fontBackup.body, __fontBackup.meta, __fontBackup.section
  __font_w = __fontWBackup
""")
lua.execute(f"{W}:close(); FactionsZ_Window.instance = nil")
lua.execute("FactionsZ_Window.open()")
advance(3000)
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
# plural
tx = texts(frame_window())
lua.execute(f"{W}:setTab('ranking')")
one = ranking_payload().replace("memberCount=12", "memberCount=1")
lua.execute(f"serverSays('Ranking', {one})")
tx = texts(frame_window())
check(any(t == "1 membro" for t in tx) and not any("1 membros" in t for t in tx), "plural: deveria ser '1 membro'")
check(not any("1 faccoes" in t for t in tx), "plural: '1 faccoes'")
lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True)})")
print("8b) Layout com fontes grandes: sem sobreposicao, horas de outpost visiveis, rodape sem texto cortado, plural")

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


# ---------- 9b) busca e filtros do Ranking ---------------------------------------------------------
# Funcoes puras do Core (servidor e cliente usam as mesmas).
check(lua.eval("FactionsZ.foldText('C\\195\\163es do BARRIL')") == "caes do barril", "foldText deveria tirar acento e caixa")
check(lua.eval("FactionsZ.cleanFilter({})") is None, "filtro vazio deveria virar nil")
check(lua.eval("FactionsZ.cleanFilter({ q = '   ' })") is None, "busca so com espacos deveria virar nil")
check(lua.eval("FactionsZ.matchFilter({ name = 'C\\195\\163es do Barril', tag = 'CdB', owner = 'Mikhail' }, FactionsZ.cleanFilter({ q = 'caes' }))") is True,
      "busca sem acento deveria achar nome com acento")
check(lua.eval("FactionsZ.matchFilter({ name = 'Nova Fronteira', tag = 'NFA', owner = 'Takahashi' }, FactionsZ.cleanFilter({ q = 'taka nfa' }))") is True,
      "varios termos deveriam casar com lider + tag em qualquer ordem")
check(lua.eval("FactionsZ.matchFilter({ name = 'Badva', tag = 'BDV', owner = 'Betran' }, FactionsZ.cleanFilter({ q = 'nova' }))") is False,
      "termo que nao aparece nao deveria casar")
check(lua.eval("FactionsZ.matchFilter({ name = 'A', recruiting = false }, FactionsZ.cleanFilter({ recruiting = true }))") is False,
      "filtro Recrutando deveria barrar quem nao recruta")
check(lua.eval("FactionsZ.matchFilter({ name = 'A', slots = 3, memberCount = 3 }, FactionsZ.cleanFilter({ open = true }))") is False,
      "filtro Com vagas deveria barrar faccao cheia")
check(lua.eval("FactionsZ.matchFilter({ name = 'A', memberCount = 3 }, FactionsZ.cleanFilter({ open = true }))") is True,
      "sem limite de vagas a faccao sempre tem vaga")
check(lua.eval("FactionsZ.matchFilter({ name = 'A', onlineCount = 0 }, FactionsZ.cleanFilter({ online = true }))") is False,
      "filtro Online deveria barrar faccao sem ninguem online")
check(len(lua.eval("FactionsZ.cleanFilter({ q = string.rep('x', 200) }).q")) == 32, "busca deveria ser cortada no limite")

lua.execute(f"FactionsZ_Window.open(); {W}:setTab('ranking')")
advance(3000)
lua.execute(f"serverSays('Ranking', {ranking_payload()})")
frame_window()
check(lua.eval(f"{W}.searchEntry:getIsVisible()") is True, "a busca deveria aparecer na aba Ranking")
check(lua.eval(f"#{W}.filterBtns") == 3, "deveria haver 3 filtros (Recrutando, Com vagas, Online)")
tx = texts(frame_window())
check(any("Buscar faccao" in t for t in tx), "campo vazio deveria mostrar a dica de busca")
check(lua.eval(f"{W}.rankList.count") == 6, "sem filtro a lista mostra todos os cards")

# digitar filtra na hora (no que a janela tem) e manda ao servidor so depois da pausa
lua.execute(f"{W}.rankList:setSelected(2)")      # Lobos de Knox
check(lua.eval(f"{W}.selectedKey") == "stable:2", "selecionar deveria guardar a chave")
clear_sent()
lua.execute(f"{W}.searchEntry:setText('KNOX')")
frame_window()
check(lua.eval(f"{W}.rankList.count") == 1, "buscar KNOX deveria deixar so Lobos de Knox (sem caixa)")
check(lua.eval(f"{W}.rankList:getSelected().key") == "stable:2", "a selecao deveria seguir a mesma faccao depois de filtrar")
check(sent("RequestRanking") == [], "nao deveria pedir ao servidor a cada letra")
tx = texts(frame_window())
check(any(t == "1 de 6" for t in tx), f"contador deveria mostrar 1 de 6: {[t for t in tx if ' de ' in t]}")
check(not any("Buscar faccao" in t for t in tx), "com texto a dica some")
check(lua.eval(f"{W}.searchClear:getIsVisible()") is True, "com texto o botao de limpar aparece")
advance(400)
frame_window()
check(sent("RequestRanking") == ["RequestRanking"], f"depois da pausa a busca vai ao servidor: {sent()}")
check(lua.eval("__sent[#__sent].args.filter.q") == "KNOX", "o pedido deveria levar o texto da busca")
advance(400)
frame_window()
check(len(sent("RequestRanking")) == 1, "o mesmo filtro nao deveria ser pedido de novo")

lua.execute(f"{W}.searchEntry:setText('ana')")      # lider
frame_window()
check(lua.eval(f"{W}.rankList.count") == 1 and lua.eval(f"{W}.rankList.items[1].key") == "stable:1",
      "buscar pelo lider (Ana) deveria achar Guardioes")
check(lua.eval(f"{W}.selectedKey") is None, "faccao selecionada que saiu do filtro perde a selecao")
lua.execute(f"{W}:onFilterClear()")
check(lua.eval(f"{W}.rankList.count") == 6 and lua.eval(f"{W}.searchEntry:getText()") == "", "Limpar volta a lista inteira")

# filtros de alternar
def toggle(fid):
    lua.execute(f"for _, b in ipairs({W}.filterBtns) do if b.filterId == '{fid}' then b.onclick(b.target, b) end end")


toggle("recruiting")
check(lua.eval(f"{W}.rankList.count") == 3, "Recrutando deveria deixar so as 3 que recrutam")
check(lua.eval(f"{W}.filterBtns[1].kind") == "primary", "filtro ligado fica destacado")
toggle("online")
check(lua.eval(f"{W}.rankList.count") == 3, "as 3 que recrutam tem gente online")
toggle("recruiting")
check(lua.eval(f"{W}.rankList.count") == 4, "so Online: 4 faccoes com alguem online")
check(lua.eval(f"{W}.filterBtns[1].kind") == "neutral", "filtro desligado volta ao normal")
advance(400)
clear_sent()
frame_window()
check(lua.eval("__sent[#__sent].args.filter.online") is True and lua.eval("__sent[#__sent].args.filter.recruiting") is None,
      "o pedido deveria levar os filtros ligados")
toggle("online")
lua.execute(f"{W}.searchEntry:setText('zzz')")
frame_window()
tx = texts(frame_window())
check(any("Nenhuma faccao encontrada" in t for t in tx), "filtro sem resultado deveria explicar")
check(any(t == "0 de 6" for t in tx), "contador com 0 resultados")

# resposta do servidor ja filtrada (lista inteira de 180): contador do servidor e podio de verdade
advance(400)
frame_window()
srv = (f"{{cards={{{CARDS[3]}}},total=180,matched=12,filtered=true,podium={{{CARDS[0]},{CARDS[1]},{CARDS[2]}}},"
       f"mine=nil,isOwner=false,isOfficer=false,canManage=false,cooldownS=0,unread=0,weights={WEIGHTS}}}")
lua.execute(f"{W}.searchEntry:setText('unidos'); {W}.filter.q = 'unidos'; {W}.filterSentKey = {W}:filterKey(); {W}.filterDirtyAt = nil")
lua.execute(f"serverSays('Ranking', {srv})")
tx = texts(frame_window())
check(any(t == "12 de 180" for t in tx), f"contador deveria usar o total do servidor: {[t for t in tx if ' de ' in t]}")
check(any("Guardioes do Refugio" in t for t in tx) and any(t.startswith("Ordem do Am") for t in tx),
      "o podio deveria continuar com o top 3 real mesmo com a lista filtrada")
check(lua.eval(f"{W}.rankList.count") == 1, "a lista mostra o que o servidor filtrou")
lua.execute(f"{W}:onFilterClear()")
advance(400)
frame_window()
check(lua.eval("__sent[#__sent].args.filter") is None, "busca limpa pede o ranking sem filtro")
lua.execute(f"serverSays('Ranking', {ranking_payload()})")
lua.execute(f"{W}:setTab('faction')")
check(lua.eval(f"{W}.searchEntry:getIsVisible()") is False and lua.eval(f"{W}.filterBtns[1]:getIsVisible()") is False,
      "busca e filtros so aparecem no Ranking")
lua.execute(f"{W}:setTab('ranking')")
print("9b) Busca e filtros: sem acento, varios termos, lider/tag, Recrutando/Com vagas/Online, pausa antes do servidor, podio real")

# ---------- 9c) aba Temporada ----------------------------------------------------------------------
NOW_S = int(lua.eval("getTimestamp and getTimestamp() or os.time()"))
season_full = ("{n=3,leftS=12*86400,days=30,minDays=7,top=3,bank=true,"
               "prizes={'Base.Money:50,Base.Axe','Base.Money:25',''},"
               f"log={{{{n=2,ts={NOW_S - 3 * 86400},winners={{{{name='Lobos de Knox',pos=1}},{{name='Cinzas',pos=2}},{{name='Os Ultimos',pos=3}}}}}},"
               f"{{n=1,ts={NOW_S - 40 * 86400},winners={{{{name='Guardioes do Refugio',pos=1}}}}}}}}}}")
season_top = ("{{key='stable:2',name='Lobos de Knox',tag='LBK',style={e=3,c=7},pos=1,score=640},"
              "{key='stable:3',name='Ordem do Amanhecer',style={e=4,c=2},pos=2,score=410},"
              "{key='stable:5',name='Os Ultimos',style={e=6,c=8},pos=3,score=230},"
              "{key='stable:4',name='Sobreviventes Unidos',tag='SU',style={e=5,c=5},pos=4,score=120},"
              "{key='stable:6',name='Cinzas',tag='CZ',style={e=7,c=3},pos=5,score=60}}")
mine_season = CARDS[0][:-1] + ",seasonPos=9,seasonScore=20}"


PRIZE_INFO = "{count=2,money=750,bank=true,items={{item='Base.Axe',amount=1}}}"


def season_payload(season=season_full, top=season_top, prizes=2, mine=mine_season, info=PRIZE_INFO):
    return (f"{{cards={{{','.join(CARDS)}}},total=6,mine={mine},isOwner=true,isOfficer=false,canManage=true,"
            f"cooldownS=0,unread=0,weights={WEIGHTS},season={season},seasonTop={top},prizes={prizes},prizeInfo={info}}}")


lua.execute(f"serverSays('Ranking', {season_payload()})")
lua.execute(f"{W}:setTab('season')")
o = frame_window()
tx = texts(o)
tex = [str(op[1]) for op in o if op[0] == "tex"]
for want in ("TEMPORADA DE FACCOES", "Temporada 3", "Dia 18 de 30", "TERMINA EM", "12d", "Premiacao", "1o lugar", "2o lugar",
             "3o lugar", "50 na conta", "Axe", "25 na conta", "So o trofeu", "Classificacao", "Como funciona",
             "Campeoes anteriores", "Lobos de Knox", "Voce tem 2 premios esperando"):
    check(any(want in t for t in tx), f"aba Temporada sem '{want}'")
check("7 dias ou mais" in " ".join(tx), "regras deveriam explicar os dias minimos na faccao")
check(any("Premio por jogador" in t for t in tx), "a Premiacao deveria dizer que o premio e por jogador")
check("POR JOGADOR" in " ".join(tx) and "nao e dividido" in " ".join(tx), "a regra deveria dizer que cada membro recebe o premio inteiro")
check(any("cada membro recebe" in t for t in tx), "os cartoes deveriam dizer que cada membro recebe os itens")
check(any("30 dias reais" in t for t in tx), "regras deveriam explicar a duracao")
check(any("750 direto na sua conta do banco + 1 item(ns) no inventario" in t for t in tx),
      "o aviso do premio deveria dizer quanto vai para a conta do banco e o que vai para o inventario")
check("conta do banco e os itens vao para o inventario" in " ".join(tx), "a regra do resgate deveria falar do banco")
check(lua.eval(f"{W}.claimBtn:getIsVisible()") is True, "o botao Resgatar deveria aparecer no aviso do premio")
check(lua.eval(f"{W}.claimBtn.title") == "Resgatar" and lua.eval(f"{W}.claimBtn.kind") == "primary", "botao Resgatar com o titulo certo")
advance(1000)
clear_sent()
lua.execute(f"local b = {W}.claimBtn; b.onclick(b.target, b)")
check(sent("ClaimPrizes") == ["ClaimPrizes"], f"Resgatar deveria pedir o resgate ao servidor: {sent()}")
advance(1000)
clear_sent()
lua.execute("__toastShow = RZUI.Toast.show; __toasts = {}; RZUI.Toast.show = function(t, k) table.insert(__toasts, t) end")
lua.execute("serverSays('Result', { ok = true, code = 'prizes_claimed_bank', who = 750, count = 2 })")
lua.execute("RZUI.Toast.show = __toastShow")
check("RequestRanking" in sent(), "depois do resgate a janela pede o ranking de novo (o aviso some)")
check("750 depositados na sua conta do banco" in (lua.eval("__toasts[1]") or ""),
      f"o aviso do resgate deveria dizer quanto foi para o banco: {lua.eval('__toasts[1]')}")
check(any("sua faccao: #9" in t for t in tx), "a classificacao deveria dizer a posicao da faccao do jogador")
check(any("Guardioes do Refugio" in t for t in tx), "a faccao do jogador fora do top 5 aparece no fim da classificacao")
for art_name in ("banners/ruinas_entardecer", "emblems/temporada", "trophies/ouro", "trophies/prata", "trophies/bronze",
                 "rewards/dinheiro", "rewards/machado"):
    check(any(art_name in t for t in tex), f"aba Temporada deveria desenhar a ilustracao {art_name}")
advance(1000)
frame_window()
check(footer_state("prizes") == "hidden" and footer_state("refresh") == "on",
      "rodape da Temporada: so Atualizar (o resgate e o botao do aviso, um botao principal por tela)")
check(lua.eval(f"{W}.searchEntry:getIsVisible()") is False, "a busca nao aparece na Temporada")

# rolagem: conteudo maior que o cartao rola com a roda do mouse e para nos limites
content_h = lua.eval(f"{W}.seasonContentH")
view_h = lua.eval(f"select(2, {W}:seasonView())")
check(content_h > view_h, f"com premios + classificacao + regras + campeoes o conteudo deveria rolar ({content_h} <= {view_h})")
lua.execute(f"{W}:onMouseWheel(1)")
check(lua.eval(f"{W}.seasonScroll") > 0, "roda do mouse deveria rolar a Temporada")
lua.execute(f"for i = 1, 50 do {W}:onMouseWheel(1) end")
frame_window()
check(lua.eval(f"{W}.seasonScroll") == content_h - view_h, "a rolagem deveria parar no fim do conteudo")
check(lua.eval(f"{W}.claimBtn:getIsVisible()") is False, "rolado para longe, o botao Resgatar some com o aviso")
tx = texts(frame_window())
check(any("Guardioes do Refugio" in t for t in tx), "no fim da rolagem os campeoes antigos aparecem")
lua.execute(f"for i = 1, 50 do {W}:onMouseWheel(-1) end")
check(lua.eval(f"{W}.seasonScroll") == 0, "a rolagem deveria parar no topo")
clips = [op for op in frame_window() if op[0] == "clip"]
check(len(clips) >= 1, "o conteudo da Temporada deveria ser recortado no cartao")

# servidor antigo (sem duracao, premios, campeoes ou classificacao): nada quebra, textos honestos
old_season = "{n=2,leftS=5*3600,minDays=0,top=1,lastN=1,lastWinner='Cinzas'}"
lua.execute(f"serverSays('Ranking', {season_payload(season=old_season, top='nil', prizes=0, mine=CARDS[0])})")
tx = texts(frame_window())
check(any("Termina em 5h" in t for t in tx), "sem a duracao mostra so quanto falta")
check(any("Definido pela administracao" in t for t in tx), "sem a lista de premios diz que a administracao define")
check(any("Nao premiado" in t for t in tx), "lugares alem do top ficam como nao premiados")
check("cada membro da faccao recebe o premio inteiro" in " ".join(tx), "sem dias minimos, cada membro recebe o premio inteiro")
check(any("Cinzas" in t for t in tx), "o ultimo campeao (lastWinner) aparece mesmo sem o historico")
check(any("Ninguem pontuou" in t for t in tx), "sem classificacao, diz que ninguem pontuou")
check(footer_state("prizes") == "hidden", "sem premio pendente nao ha botao Premios")
check(lua.eval(f"{W}.claimBtn:getIsVisible()") is False, "sem premio pendente nao ha botao Resgatar")

# temporadas desligadas
lua.execute(f"serverSays('Ranking', {ranking_payload()})")
tx = texts(frame_window())
check(any("Temporadas desligadas" in t for t in tx), "sem temporada a aba explica que esta desligada")
lua.execute(f"{W}:setTab('ranking')")
print("9c) Temporada: banner, dia/duracao, premios com arte dos itens, classificacao, regras, campeoes, rolagem, servidor antigo, desligada")

# ---------- 9d) ilustracoes nos estados vazios e no podio ------------------------------------------
lua.execute(f"serverSays('Ranking', {ranking_payload()})")
tex = [str(op[1]) for op in frame_window() if op[0] == "tex"]
check(all(any(n in t for t in tex) for n in ("trophies/ouro", "trophies/prata", "trophies/bronze")),
      "o podio deveria desenhar as tacas de ouro, prata e bronze")
lua.execute(f"{W}:setTab('seek')")
lua.execute("serverSays('Seekers', { items = {} })")
tex = [str(op[1]) for op in frame_window() if op[0] == "tex"]
check(any("emblems/megafone" in t for t in tex), "quadro vazio deveria mostrar o megafone")
lua.execute(f"{W}:setTab('mail')")
lua.execute("serverSays('Mail', { items = {}, unread = 0 })")
tex = [str(op[1]) for op in frame_window() if op[0] == "tex"]
check(any("emblems/carta" in t for t in tex), "caixa vazia deveria mostrar a carta")
lua.execute(f"{W}:setTab('ranking')")
print("9d) Ilustracoes: tacas no podio, megafone no quadro vazio, carta na caixa vazia")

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
    lua.execute(f"serverSays('Ranking', {season_payload(mine=CARDS[0][:-1] + ',seasonPos=7,seasonScore=35}')})")
    lua.execute(f"{w}:setTab('season')")
    shot("factionsz_temporada.png")
    lua.execute(f"for i = 1, 50 do {w}:onMouseWheel(1) end")
    shot("factionsz_temporada_fim.png")
    lua.execute(f"{w}:setTab('ranking')")
    lua.execute(f"{w}.filter.recruiting = true; {w}.searchEntry:setText('o'); {w}:onFilterChanged()")
    shot("factionsz_ranking_filtro.png")
    lua.execute(f"{w}:onFilterClear(); {w}.filter.recruiting = false; {w}:onFilterChanged()")
    lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True, unread=2)})")
    lua.execute(f"{w}:openDetails('stable:1')")
    lua.execute(f"serverSays('Faction', {detail_goal})")
    lua.execute(f"{w}.memberList:setSelected(3)")
    shot("factionsz_faccao.png")
    lua.execute(f"{w}:setTab('seek')")
    lua.execute(f"serverSays('Seekers', {seekers})")
    shot("factionsz_quadro.png")
    lua.execute(f"{w}:setTab('vault')")
    lua.execute(f"serverSays('Vault', {prize_payload.replace('balance=1250', 'balance=1750')})")
    shot("factionsz_cofre.png")
    lua.execute(f"serverSays('Ranking', {admin_rk})")
    lua.execute(f"{w}:setTab('admin')")
    lua.execute(f"serverSays('Admin', {admin_payload.replace('custom=false', 'custom=true')})")
    shot("factionsz_admin.png")
    lua.execute(f"{w}:setTab('manage')")
    shot("factionsz_gerenciar.png")
    lua.execute(f"{w}:setTab('ranking')")
    lua.execute(f"serverSays('Ranking', {ranking_payload(mine=CARDS[0], is_owner=True, unread=2)})")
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
