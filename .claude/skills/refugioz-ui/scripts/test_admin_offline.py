#!/usr/bin/env python3
"""Teste offline da skin do PAINEL ADMINISTRATIVO (RZUI/Skin/AdminPanel.lua, opcao skin_admin).

O vanilla nao e carregado: ISAdminPanelUI e uma REPLICA do create (17 botoes + grade de 2 colunas em
ordem alfabetica + Fechar) e do render (titulo centralizado). Por cima dela entram botoes de mods do
jeito que os mods reais fazem (no create, com internal proprio; com internal vazio + campo no painel;
e um que entra DEPOIS de a janela ja estar aberta e refaz a grade vanilla).

Confere:
  1. cada botao cai na secao certa; desconhecido cai em "Outros mods"; nenhum botao some;
  2. nenhum botao se sobrepoe a outro, todos dentro do painel, Fechar no rodape;
  3. um titulo de secao por secao com botoes, na ordem definida; titulo do painel sai do centro;
  4. botao que entra depois (e a grade refeita por outro mod) e reorganizado no quadro seguinte;
  5. o clique continua chegando ao mesmo botao (mesmo objeto, mesmo internal);
  6. desligar a opcao devolve posicoes, tamanhos e desenho originais; ligar de novo reorganiza;
  7. gera admin_vanilla.png x admin_skin.png.
Requisitos: pip install lupa pillow. Uso: python test_admin_offline.py [--out DIR]
"""
import argparse
import pathlib
import sys
import tempfile

import test_kit_offline as K

lua, ops, check, failures = K.lua, K.ops, K.check, K.failures

lua.execute(r'''
function ISUIElement:getChildren() return self.children end
function ISPanel:prerender()
  if self.background then
    local bg, bd = self.backgroundColor, self.borderColor
    self:drawRectStatic(0, 0, self.width, self.height, bg.a, bg.r, bg.g, bg.b)
    self:drawRectBorderStatic(0, 0, self.width, self.height, bd.a, bd.r, bd.g, bd.b)
  end
end
function ISButton:prerender()
  local bg = self.backgroundColor or { r = 0, g = 0, b = 0, a = 1 }
  local bd = self.borderColor or { r = 0.7, g = 0.7, b = 0.7, a = 0.5 }
  self:drawRect(0, 0, self.width, self.height, bg.a, bg.r, bg.g, bg.b)
  self:drawRectBorder(0, 0, self.width, self.height, bd.a, bd.r, bd.g, bd.b)
end
function ISButton:render()
  self:drawTextCentre(self.title, self.width / 2, 3, 1, 1, 1, 1, UIFont.Small)
end

-- ISAdminPanelUI (ISAdminPanelUI.lua: create, render, new)
local FH_S, FH_M = getTextManager():getFontHeight(UIFont.Small), getTextManager():getFontHeight(UIFont.Medium)
local SP, BH = 10, FH_S + 6
ISAdminPanelUI = ISPanel:derive("ISAdminPanelUI")
package.loaded["ISUI/AdminPanel/ISAdminPanelUI"] = true
__clicked = {}
function ISAdminPanelUI:onOptionMouseDown(button) table.insert(__clicked, button.internal) end
function ISAdminPanelUI:render()
  local t = getText("IGUI_AdminPanel_AdminPanel")
  self:drawText(t, self.width / 2 - getTextManager():MeasureStringX(UIFont.Medium, t) / 2, SP + 1, 1, 1, 1, 1, UIFont.Medium)
end
local VANILLA = {
  { "CHECKSTATS", "Ver suas Estatisticas" }, { "ADMINPOWER", "Editar seus Poderes Administrativos" },
  { "ITEMLIST", "Visualizador da Lista de Itens" }, { "SEEOPTIONS", "Ver Opcoes do Servidor" },
  { "NONPVPZONE", "Zona sem PVP" }, { "SEEFACTIONS", "Lista de Faccoes (1)" }, { "SEEROLES", "Lista de Cargos" },
  { "SEEUSERS", "Lista de Usuarios" }, { "SEESAFEHOUSES", "Lista de Bases (0)" }, { "SAFEZONE", "Adicionar Zona Segura" },
  { "SEETICKETS", "Ver Chamados" }, { "MINISCOREBOARD", "Placar Compacto" }, { "SANDBOX", "Opcoes do Sandbox" },
  { "CLIMATE", "Controle Climatico" }, { "STATISTICS", "Mostrar Estatisticas" }, { "PVPLOGTOOL", "Ferramenta de Log PVP" },
  { "ZONE_EDITOR", "Editor de Zonas" },
}
function __vanillaGrid(self)
  local x, y = SP + 1, FH_M + SP * 2 + 1
  local width, buttons = 0, {}
  for _, c in pairs(self:getChildren()) do
    if c ~= self.cancel then width = math.max(width, c:getWidth()); table.insert(buttons, c) end
  end
  table.sort(buttons, function(a, b) return a.title < b.title end)
  local bottom = 0
  for i, c in ipairs(buttons) do
    c:setWidth(width)
    c:setX(x + ((i - 1) % 2) * (width + SP))
    c:setY(y + math.floor((i - 1) / 2) * (BH + SP))
    bottom = math.max(bottom, c:getY() + c:getHeight())
  end
  self:setWidth(x * 2 + width * 2 + SP)
  if self.cancel then
    self.cancel:setX((self:getWidth() - self.cancel:getWidth()) / 2)
    self.cancel:setY(bottom + SP)
    self:setHeight(self.cancel:getY() + self.cancel:getHeight() + SP + 1)
  end
end
function __addButton(self, internal, title, field, tooltip)
  local w = math.max(200, getTextManager():MeasureStringX(UIFont.Small, title) + 10)
  local b = ISButton:new(0, 0, w, BH, title, self, ISAdminPanelUI.onOptionMouseDown)
  b.internal = internal
  b.borderColor = self.buttonBorderColor
  b.tooltip = tooltip
  self:addChild(b)
  if field then self[field] = b end
  return b
end
function ISAdminPanelUI:create()
  for _, v in ipairs(VANILLA) do __addButton(self, v[1], v[2]) end
  __vanillaGrid(self)
  self.cancel = ISButton:new((self.width - 200) / 2, 0, 200, BH, "FECHAR", self, ISAdminPanelUI.onOptionMouseDown)
  self.cancel.internal = "CANCEL"
  self:addChild(self.cancel)
  __vanillaGrid(self)
end
function ISAdminPanelUI:new(x, y, w, h)
  local o = ISPanel.new(self, x, y, w, h)
  o.background = true
  o.borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 }
  o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.8 }
  o.buttonBorderColor = { r = 0.7, g = 0.7, b = 0.7, a = 0.5 }
  ISAdminPanelUI.instance = o
  return o
end

-- mods: mesma tecnica dos reais (wrap do create; internal proprio, ou vazio + campo no painel)
local c0 = ISAdminPanelUI.create
function ISAdminPanelUI:create()
  c0(self)
  __addButton(self, "RZ_ACCOUNTLOOKUP", "Contas por SteamID")
  __addButton(self, "TST_ADMIN", "Survival Triade Admin")
  __addButton(self, "ZRZ_ADMIN", "Zonas Refugio")
  __addButton(self, "ZRZ_OUTPOST_ADMIN", "Admin Postos")
  __addButton(self, "", "Gerenciador de Interior de RV", "rvInteriorManagerBtn")
  __addButton(self, "", "Gerenciador de Paradas", "busStopManagerBtn")
  __addButton(self, "ISO_REGION_DEBUG", "ISO Debug")
  __addButton(self, "ANIMALTOOLS_REMOVE", "Remover Animais")
  __addButton(self, "MOD_DESCONHECIDO", "Botao de Mod Novo")
  __vanillaGrid(self)
end

require "RZUI/Skin/AdminPanel"

function __open()
  local p = ISAdminPanelUI:new(200, 60, 100, 100)
  p:create()
  return p
end
function __groupOf(p, btn)
  -- secao = ultimo titulo de secao acima do botao
  local g
  for _, h in ipairs(p.rzAdmin.headers) do if h.y < btn.y then g = h.label end end
  return g
end
function __byTitle(p, title)
  for _, c in pairs(p:getChildren()) do if c.title == title then return c end end
end
function __setOpt(v) PZAPI.ModOptions:getOptions("RZ_UIKit"):getOption("skin_admin").value = v end
function __poll() for _ = 1, 31 do for _, f in ipairs(__ticks) do f() end end end
''')

EXPECT = {
    "Lista de Usuarios": "UI_RZUI_Admin_Players", "Ver Chamados": "UI_RZUI_Admin_Players",
    "Editar seus Poderes Administrativos": "UI_RZUI_Admin_Players",
    "Lista de Bases (0)": "UI_RZUI_Admin_World", "Editor de Zonas": "UI_RZUI_Admin_World",
    "Controle Climatico": "UI_RZUI_Admin_World",
    "Opcoes do Sandbox": "UI_RZUI_Admin_Server", "Visualizador da Lista de Itens": "UI_RZUI_Admin_Server",
    "Contas por SteamID": "UI_RZUI_Admin_Refugio", "Survival Triade Admin": "UI_RZUI_Admin_Refugio",
    "Zonas Refugio": "UI_RZUI_Admin_Refugio", "Admin Postos": "UI_RZUI_Admin_Refugio",
    "Gerenciador de Interior de RV": "UI_RZUI_Admin_Mods", "Gerenciador de Paradas": "UI_RZUI_Admin_Mods",
    "ISO Debug": "UI_RZUI_Admin_Mods", "Remover Animais": "UI_RZUI_Admin_Mods",
    "Botao de Mod Novo": "UI_RZUI_Admin_Mods",
}


def draw(p):
    return K.frame([p])


def rects(p):
    out = []
    kids = p.children
    for i in range(1, len(kids) + 1):
        c = kids[i]
        out.append((c.title, c.x, c.y, c.width, c.height))
    return out


def no_overlap(p, label):
    rs = rects(p)
    for i, a in enumerate(rs):
        check(a[1] >= 0 and a[2] >= 0 and a[1] + a[3] <= p.width and a[2] + a[4] <= p.height,
              f"{label}: botao '{a[0]}' fora do painel")
        for b in rs[i + 1:]:
            hit = a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]
            check(not hit, f"{label}: '{a[0]}' sobrepoe '{b[0]}'")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "rzui_preview")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    G = lua.globals()

    # vanilla (opcao desligada)
    G.__setOpt(False)
    pv = G.__open()
    before = rects(pv)
    K.rasterize(draw(pv), "admin_vanilla.png", args.out, crop=(pv.x - 8, pv.y - 8, pv.width + 16, pv.height + 16))
    check(pv.rzAdmin is None, "skin desligada mexeu no painel")
    check(rects(pv) == before, "skin desligada mudou posicoes")
    print("0) opcao desligada: painel vanilla intacto")

    # skin ligada
    G.__setOpt(True)
    p = G.__open()
    n_before = len(p.children)
    frame_ops = draw(p)
    check(p.rzAdmin is not None, "layout nao foi feito no primeiro quadro")
    check(len(p.children) == n_before, "numero de botoes mudou")
    for title, group in EXPECT.items():
        b = G.__byTitle(p, title)
        check(b is not None, f"botao '{title}' sumiu")
        if b is not None:
            got = G.__groupOf(p, b)
            check(got == group, f"'{title}' em {got}, esperado {group}")
    print("1) secoes: jogo (3), Refugio Z, Outros mods; desconhecido em Outros mods; nenhum botao sumiu")

    no_overlap(p, "skin")
    cancel = p.cancel
    check(all(c[2] + c[4] <= cancel.y for c in rects(p) if c[0] != "FECHAR"), "Fechar nao esta no rodape")
    print("2) sem sobreposicao, tudo dentro do painel, Fechar no rodape")

    heads = [h.label for h in p.rzAdmin.headers.values()]
    check(heads == ["UI_RZUI_Admin_Players", "UI_RZUI_Admin_World", "UI_RZUI_Admin_Server",
                    "UI_RZUI_Admin_Refugio", "UI_RZUI_Admin_Mods"], f"secoes fora de ordem: {heads}")
    texts = [o for o in frame_ops if o[0] == "text"]
    for h in heads:
        check(sum(1 for t in texts if t[1] == h) == 1, f"titulo de secao {h} nao desenhado 1 vez")
    title_ops = [t for t in texts if t[1] == "IGUI_AdminPanel_AdminPanel"]
    check(len(title_ops) == 1 and title_ops[0][2] < p.x + 40, "titulo do painel nao foi para a esquerda da barra")
    players = sorted((c for c in rects(p) if G.__groupOf(p, G.__byTitle(p, c[0])) == "UI_RZUI_Admin_Players"),
                     key=lambda c: (c[2], c[1]))
    check(players[0][0] == "Lista de Usuarios", f"ordem fixa do jogo nao respeitada: {players[0][0]}")
    print("3) um titulo por secao, na ordem; titulo do painel na barra; ordem fixa nos botoes do jogo")

    # botao que entra depois + outro mod refaz a grade vanilla
    lua.execute('__late = __addButton(ISAdminPanelUI.instance, "SERVERSHOP_ADMIN", "Loja do Servidor"); __vanillaGrid(ISAdminPanelUI.instance)')
    draw(p)
    late = G.__byTitle(p, "Loja do Servidor")
    check(G.__groupOf(p, late) == "UI_RZUI_Admin_Mods", "botao tardio nao foi para Outros mods")
    no_overlap(p, "apos botao tardio")
    stable = rects(p)
    for _ in range(20):
        draw(p)
    check(rects(p) == stable, "layout nao ficou estavel entre quadros")
    print("4) botao tardio + grade refeita por outro mod: reorganizado e estavel por 20 quadros")

    lua.execute("__clicked = {}; local b = __byTitle(ISAdminPanelUI.instance, 'Zonas Refugio'); b.onclick(b.target, b)")
    check(list(G.__clicked.values()) == ["ZRZ_ADMIN"], "clique nao chegou ao botao certo")
    print("5) clique chega ao mesmo botao")

    K.rasterize(draw(p), "admin_skin.png", args.out, crop=(p.x - 8, p.y - 8, p.width + 16, p.height + 16))

    # desligar devolve o vanilla; ligar reorganiza
    lua.execute("__vref = __open(); __vanillaGrid(__vref)")           # painel de referencia, opcao ligada mas nunca desenhado
    G.__setOpt(False)
    G.__poll()
    inst = lua.eval("ISAdminPanelUI.instance")
    check(inst.rzAdmin is None, "desligar nao restaurou o painel aberto (instance)")
    G.__setOpt(True)
    G.__poll()
    p2 = G.__open()
    orig = rects(p2)
    ow, oh = p2.width, p2.height
    draw(p2)
    check(rects(p2) != orig, "skin ligada nao reorganizou")
    G.__setOpt(False)
    G.__poll()
    check(rects(p2) == orig and (p2.width, p2.height) == (ow, oh), "desligar nao devolveu posicoes/tamanhos originais")
    off_ops = draw(p2)
    check(not any(o[0] == "text" and str(o[1]).startswith("UI_RZUI_Admin_") for o in off_ops), "titulo de secao com skin desligada")
    G.__setOpt(True)
    G.__poll()
    draw(p2)
    check(p2.rzAdmin is not None, "ligar de novo nao reorganizou")
    print("6) desligar devolve o vanilla exato; ligar de novo reorganiza")

    print(f"   previas: admin_vanilla.png, admin_skin.png em {args.out}")
    if failures:
        print(f"\n{len(failures)} FALHA(S)")
        sys.exit(1)
    print("\nTodos os testes do painel administrativo passaram.")


if __name__ == "__main__":
    main()
