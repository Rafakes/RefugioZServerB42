#!/usr/bin/env python3
"""Confere se o jogo INSTALADO ainda tem as chamadas de desenho que as skins do RZ_UIKit reconhecem.

As skins (RZUI/Skin/*.lua) trocam chamadas do vanilla identificando-as por coordenadas e cores
literais (ex.: drawRect(..., 0.20, 1.0, 1.0, 1.0)). Se uma versao nova do jogo mudar uma dessas
constantes, a skin deixa de reconhecer ESSA chamada e ela volta a ser desenhada como vanilla (falha
branda, sem erro), mas o visual fica pela metade. Este script avisa ANTES: rode a cada atualizacao
do jogo e sempre que mexer numa skin. Tambem valida as replicas de test_skins_offline.py.

Uso:
  python check_vanilla_skins.py                 # procura o jogo no caminho padrao da Steam
  python check_vanilla_skins.py --game "D:\\...\\ProjectZomboid"
Saida: uma linha por verificacao (OK / MUDOU); codigo 1 se algo mudou.
Compara texto normalizado (espacos colapsados); nao interpreta Lua.
"""
import argparse
import pathlib
import re
import sys

DEFAULT_GAME = pathlib.Path(r"C:\Program Files (x86)\Steam\steamapps\common\ProjectZomboid")
UI = "media/lua/client/ISUI/"

# (arquivo, trecho esperado, para que a skin usa)
CHECKS = [
    # --- ISInventoryPage (skin inventory) ---
    (UI + "ISInventoryPage.lua", "function ISInventoryPage:prerender()", "wrap do prerender"),
    (UI + "ISInventoryPage.lua", "function ISInventoryPage:render()", "wrap do render"),
    (UI + "ISInventoryPage.lua", "function ISInventoryPage:titleBarHeight(", "altura da barra de titulo"),
    (UI + "ISInventoryPage.lua", "self:drawRect(0, 0, self:getWidth(), height, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b);", "corpo da janela"),
    (UI + "ISInventoryPage.lua", "self:drawTextureScaled(self.titlebarbkg, 2, 1, self:getWidth() - 4, titleBarHeight - 2, 1, 1, 1, 1);", "textura da barra de titulo"),
    (UI + "ISInventoryPage.lua", "self:drawRectBorder(0, 0, self:getWidth(), titleBarHeight, self.borderColor.a", "contorno da barra de titulo"),
    (UI + "ISInventoryPage.lua", "self:drawRect(self:getWidth()-self.buttonSize, titleBarHeight, self.buttonSize, self.inventoryPane.height, self.backgroundColor.a", "coluna de mochilas"),
    (UI + "ISInventoryPage.lua", "self:drawTextureScaled(self.statusbarbkg, 1, height-rh+1, self:getWidth() - 2, rh-2, 1, 1, 1, 1);", "barra de status"),
    (UI + "ISInventoryPage.lua", "self:drawRectBorder(0, 0, self:getWidth(), height, self.borderColor.a", "contorno externo"),
    (UI + "ISInventoryPage.lua", "o.titlebarbkg = getTexture(\"media/ui/Panel_TitleBar.png\");", "campo titlebarbkg"),
    # --- ISInventoryPane (skin inventory) ---
    (UI + "ISInventoryPane.lua", "function ISInventoryPane:renderdetails(", "wrap do renderdetails"),
    (UI + "ISInventoryPane.lua", "self:getWidth()-1, self.itemHgt, 0.20, 1.0, 1.0, 1.0);", "linha selecionada (0.20 branco)"),
    (UI + "ISInventoryPane.lua", "self:getWidth()-1, self.itemHgt, 0.05, 1.0, 1.0, 1.0);", "linha sob o mouse (0.05 branco)"),
    (UI + "ISInventoryPane.lua", "self.column4, self.itemHgt, 0.4, 0.0, 0.0, 0.0);", "fundo normal (0.4 preto)"),
    (UI + "ISInventoryPane.lua", "self.column4, self.itemHgt, 0.2, 0.0, 0.0, 0.0);", "fundo (0.2 preto)"),
    (UI + "ISInventoryPane.lua", "self.column4, self.itemHgt, 0.02, 1.0, 1.0, 1.0);", "fundo alternado (0.02 branco)"),
    (UI + "ISInventoryPane.lua", "self.itemHgt, 0.2, 0.4, 1.0, 0.3);", "progresso de acao (verde)"),
    (UI + "ISInventoryPane.lua", "self.itemHgt, 0.20, 1.0, 0.0, 0.0);", "'nao pode soltar' (fica vanilla)"),
    # --- ISContextMenu (skin menu) ---
    (UI + "ISContextMenu.lua", "function ISContextMenu:render()", "wrap do render"),
    (UI + "ISContextMenu.lua", "self:drawRect(0, dy - self:getYScroll(), self.width, self.height - dy * 2, self.backgroundColor.a", "corpo do menu"),
    (UI + "ISContextMenu.lua", "iconSize + iconShiftX*2, self.height - dy * 2, 0.25, 0.1, 0.1, 0.1);", "faixa dos icones"),
    (UI + "ISContextMenu.lua", "self:drawRectBorderStatic(0, dy, self.width, self.height - dy * 2, self.borderColor.a", "contorno estatico"),
    (UI + "ISContextMenu.lua", "self.width, self.itemHgt, 0.8, 0.5, 0.5, 0.5);", "linha sob o mouse"),
    (UI + "ISContextMenu.lua", "self.width, self.itemHgt, 0.1, 0.05, 0.05, 0.05);", "linha desabilitada sob o mouse"),
    (UI + "ISContextMenu.lua", "self.width, self.itemHgt, 0.15, 0.9, 0.9, 1);", "borda de linha (removida)"),
    (UI + "ISContextMenu.lua", "self:drawRect(0, y + self.itemHgt - 1, self.width, 1, self.borderColor.a", "separador"),
    (UI + "ISContextMenu.lua", "self.scrollIndicatorHgt, 0.8, 0.1, 0.1, 0.1);", "indicador de rolagem"),
    (UI + "ISContextMenu.lua", "o.borderColor = {r=1, g=1, b=1, a=0.15};", "borderColor padrao"),
    (UI + "ISContextMenu.lua", "o.backgroundColor = {r=0.1, g=0.1, b=0.1, a=0.7};", "backgroundColor padrao"),
    # --- Tooltips (skin tooltip) ---
    (UI + "ISToolTipInv.lua", "function ISToolTipInv:render()", "wrap do render"),
    (UI + "ISToolTipInv.lua", "self:drawRect(0, 0, self.width, self.height, self.backgroundColor.a", "caixa do tooltip de item"),
    (UI + "ISToolTipInv.lua", "self:drawRectBorder(0, 0, self.width, self.height, self.borderColor.a", "contorno do tooltip de item"),
    (UI + "ISToolTip.lua", "function ISToolTip:render()", "wrap do render"),
    (UI + "ISToolTip.lua", "self:drawRect(0, 0, self.width, self.height, 0.7, 0.05, 0.05, 0.05)", "caixa do tooltip simples"),
    (UI + "ISToolTip.lua", "self:drawRectBorder(0, 0, self.width, self.height, 0.5, 0.9, 0.9, 1)", "contorno do tooltip simples"),
    # --- Dialogos (skin dialogs) ---
    (UI + "ISModalDialog.lua", "function ISModalDialog:initialise()", "wrap do initialise (botoes)"),
    (UI + "ISModalDialog.lua", "self.yes = ISButton:new(", "botao Sim"),
    (UI + "ISModalDialog.lua", "self.no = ISButton:new(", "botao Nao"),
    (UI + "ISModalDialog.lua", "self.ok = ISButton:new(", "botao OK"),
    (UI + "ISModalDialog.lua", "function ISModalDialog:prerender()", "wrap do prerender"),
    (UI + "ISModalDialog.lua", "self:drawRect(0, 0, self.width, self.height, self.backgroundColor.a", "corpo do dialogo"),
    (UI + "ISModalDialog.lua", "self:drawRectBorder(0, 0, self.width, self.height, self.borderColor.a", "contorno do dialogo"),
    (UI + "ISPostDeathUI.lua", "function ISPostDeathUI:createChildren()", "wrap do createChildren"),
    (UI + "ISPostDeathUI.lua", "self.buttonRespawn = button", "botao Renascer"),
    (UI + "ISPostDeathUI.lua", "self.buttonExit = button", "botao Sair"),
    (UI + "ISPostDeathUI.lua", "self.buttonQuit = button", "botao Fechar o jogo"),
    # --- Moldura generica (skin windows) ---
    (UI + "ISCollapsableWindow.lua", "function ISCollapsableWindow:prerender()", "wrap do prerender"),
    (UI + "ISCollapsableWindow.lua", "function ISCollapsableWindow:render()", "wrap do render"),
    (UI + "ISCollapsableWindow.lua", "function ISCollapsableWindow:titleBarHeight()", "altura da barra de titulo"),
    (UI + "ISCollapsableWindow.lua", "self:drawRect(0, 0, self:getWidth(), th, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b);", "barra de titulo"),
    (UI + "ISCollapsableWindow.lua", "self:drawTextureScaled(self.titlebarbkg, 2, 1, self:getWidth() - 4, th - 2, 1, 1, 1, 1);", "textura da barra de titulo"),
    (UI + "ISCollapsableWindow.lua", "self:drawRectBorder(0, 0, self:getWidth(), th, self.borderColor.a", "contorno da barra de titulo"),
    (UI + "ISCollapsableWindow.lua", "self:drawRect(0, th, self:getWidth(), self.height - th, self.backgroundColor.a", "corpo da janela"),
    (UI + "ISCollapsableWindow.lua", "self:drawRectBorder(0, height-rh, self:getWidth(), rh, self.borderColor.a", "contorno da area de redimensionar"),
    (UI + "ISCollapsableWindow.lua", "self:drawTextureScaled(self.statusbarbkg, 1, height-rh+1, self:getWidth() - 2, rh-2, a, r, g, b);", "barra de status"),
    (UI + "ISCollapsableWindow.lua", "self:drawRectBorder(0, 0, self:getWidth(), height, self.borderColor.a", "contorno externo"),
    # --- Abas (skin windows) ---
    (UI + "ISTabPanel.lua", "function ISTabPanel:render()", "wrap do render"),
    (UI + "ISTabPanel.lua", "self:drawRect(0, self.tabHeight, self.width, self.height - self.tabHeight, self.backgroundColor.a", "fundo da area das vistas"),
    (UI + "ISTabPanel.lua", "self:drawRectBorder(0, self.tabHeight, self.width, self.height - self.tabHeight, self.borderColor.a", "contorno da area das vistas"),
    (UI + "ISTabPanel.lua", "self:drawTextureScaled(ISTabPanel.tabSelected, x, 0, tabWidth, self.tabHeight - 1, self.tabTransparency,1,1,1);", "aba ativa"),
    (UI + "ISTabPanel.lua", "self:drawTextureScaled(ISTabPanel.tabUnSelected, x, 0, tabWidth, self.tabHeight - 1, self.tabTransparency,1,1,1);", "aba inativa"),
    (UI + "ISTabPanel.lua", "tabWidth, self.tabHeight - 1, 0.2 * viewObject.fade:fraction(),1,1,1);", "hover de aba"),
    # --- Listas (skin lists) ---
    ("media/lua/client/Vehicles/ISUI/ISVehicleMechanics.lua", "ISVehicleMechanics = ISCollapsableWindow:derive(\"ISVehicleMechanics\");", "mecanica deriva de ISCollapsableWindow"),
    ("media/lua/client/Vehicles/ISUI/ISVehicleMechanics.lua", "function ISVehicleMechanics:doDrawItem(y, item, alt)", "wrap do doDrawItem"),
    ("media/lua/client/Vehicles/ISUI/ISVehicleMechanics.lua", "self:drawRect(0, y, self:getWidth(), item.height, 0.1, 1.0, 1.0, 1.0);", "linha selecionada da mecanica"),
    ("media/lua/client/Vehicles/ISUI/ISVehicleMechanics.lua", "self:drawRect(0, y, self:getWidth(), item.height, 0.05, 1.0, 1.0, 1.0);", "linha sob o mouse da mecanica"),
    ("media/lua/client/Vehicles/ISUI/ISVehicleMechanics.lua", "self.listbox.doDrawItem = ISVehicleMechanics.doDrawItem;", "lista copia doDrawItem na criacao"),
    ("media/lua/client/XpSystem/ISUI/ISHealthPanel.lua", "ISHealthBodyPartListBox = ISScrollingListBox:derive(\"ISHealthBodyPartListBox\")", "lista de saude"),
    ("media/lua/client/XpSystem/ISUI/ISHealthPanel.lua", "function ISHealthBodyPartListBox:doDrawItem(y, item, alt)", "wrap do doDrawItem"),
    ("media/lua/client/XpSystem/ISUI/ISHealthPanel.lua", "self:drawRect(0, y, self:getWidth(), item.height, 0.2, 1.0, 1.0, 1.0);", "linha selecionada da saude"),
    ("media/lua/client/XpSystem/ISUI/ISHealthPanel.lua", "self:drawRect(0, y, self:getWidth(), item.height, 0.05,1.0,1.0,1.0);", "linha sob o mouse da saude"),
    ("media/lua/client/XpSystem/ISUI/ISHealthPanel.lua", "self:drawRectBorder(0, y, self:getWidth() - 1, item.height, 1.0, 1.0, 1.0, 1.0);", "contorno de parte selecionada"),
    ("media/lua/client/XpSystem/ISUI/ISCharacterInfoWindow.lua", "ISCharacterInfoWindow = ISCollapsableWindow:derive(\"ISCharacterInfoWindow\");", "janela do personagem deriva de ISCollapsableWindow"),
    ("media/lua/client/XpSystem/ISUI/ISCharacterInfoWindow.lua", "self.panel = ISTabPanel:new(", "janela do personagem usa ISTabPanel"),
    ("media/lua/client/ISUI/Building/ISBuildWindow.lua", "ISCollapsableWindow", "construcao usa ISCollapsableWindow"),
    ("media/lua/client/ISUI/Crafting/ISHandcraftWindow.lua", "ISCollapsableWindow", "crafting usa ISCollapsableWindow"),
    # --- Botoes da barra e copia do Joypad (Fase 4) ---
    (UI + "ISCollapsableWindow.lua", "self.closeButton = ISButton:new(", "botao fechar"),
    (UI + "ISCollapsableWindow.lua", "self.infoButton = ISButton:new(", "botao info"),
    (UI + "ISCollapsableWindow.lua", "self.pinButton = ISButton:new(", "botao fixar"),
    (UI + "ISCollapsableWindow.lua", "self.collapseButton = ISButton:new(", "botao recolher"),
    (UI + "ISCollapsableWindowJoypad.lua", "for k,v in pairs(ISCollapsableWindow) do", "Joypad COPIA os campos da base (por isso tambem e embrulhada)"),
    # --- Paineis com moldura propria (skin panels): parte fixa; a lista de classes e conferida em check_panels() ---
    (UI + "ISPanel.lua", "self:drawRectStatic(0, 0, self.width, self.height, self.backgroundColor.a", "ISPanel:prerender corpo (Static)"),
    (UI + "ISPanel.lua", "self:drawRectBorderStatic(0, 0, self.width, self.height, self.borderColor.a", "ISPanel:prerender contorno (Static)"),
    (UI + "ISTextBox.lua", "self:drawTextureScaled(self.titlebarbkg, 2, 1, self:getWidth() - 4, th - 2, 1, 1, 1, 1);", "ISTextBox textura de titulo"),
    (UI + "ISTextBox.lua", "self.yes = ISButton:new(", "ISTextBox botao Ok"),
    (UI + "ISTextBox.lua", "self.no = ISButton:new(", "ISTextBox botao Cancelar"),
    (UI + "ISTextBox.lua", "function ISTextBox:initialise()", "wrap do initialise (botoes)"),
    (UI + "Maps/ISMiniMap.lua", "function ISMiniMapOuter:prerender()", "minimapa: moldura externa"),
    (UI + "Maps/ISMiniMap.lua", "self:drawRectStatic(0, 0, self.width, self.height, self.backgroundColor.a", "minimapa: corpo (Static)"),
    (UI + "Maps/ISMiniMap.lua", "self:drawRectBorderStatic(0, 0, self.width, self.height, self.borderColor.a", "minimapa: contorno (Static)"),
    (UI + "Maps/ISMiniMap.lua", "function ISMiniMapTitleBar:prerender()", "minimapa: barra de titulo"),
    (UI + "Maps/ISMiniMap.lua", "self:drawTextureScaled(self.titlebarbkg, 1, 1, self:getWidth() - 2, th - 2, 1, 1, 1, 1)", "minimapa: textura da barra"),
    # --- Barra de busca do inventario/loot (skin search) ---
    (UI + "ISInventoryPage.lua", "function ISInventoryPage:createChildren()", "wrap do createChildren (cria a caixa)"),
    (UI + "ISInventoryPage.lua", "self.inventoryPane = panel2;", "o painel de itens e guardado em inventoryPane"),
    (UI + "ISInventoryPage.lua", "local panel2 = ISInventoryPane:new(0, titleBarHeight, self.width-self.buttonSize,", "painel nasce em y = titleBarHeight"),
    (UI + "ISInventoryPage.lua", "function ISInventoryPage:update()", "wrap do update (layout)"),
    (UI + "ISInventoryPage.lua", "self.inventoryPane:setHeight(self.height - self.inventoryPane.y - self.resizeWidget.height - self.controlsUI.height)", "o vanilla RECALCULA a altura do painel todo quadro"),
    (UI + "ISInventoryPage.lua", "self.inventoryPane:setY(self:titleBarHeight())", "o vanilla RESETA o y do painel todo quadro"),
    (UI + "ISInventoryPage.lua", "self.containerButtonPanel:setHeight(self.inventoryPane.height)", "coluna de mochilas segue a altura do painel"),
    (UI + "ISInventoryPage.lua", "self.containerButtonPanel:setY(self.inventoryPane.y)", "coluna de mochilas segue o y do painel"),
    (UI + "ISInventoryPane.lua", "function ISInventoryPane:refreshContainer()", "wrap do refreshContainer (filtro)"),
    (UI + "ISInventoryPane.lua", "local selected = self:saveSelection({})", "refreshContainer salva a selecao"),
    (UI + "ISInventoryPane.lua", "self:restoreSelection(selected)", "refreshContainer restaura a selecao"),
    (UI + "ISInventoryPane.lua", "table.sort(self.itemslist, self.itemSortFunc );", "itemslist e montada e ordenada antes do filtro"),
    (UI + "ISInventoryPane.lua", "v.name = k", "grupo tem .name"),
    (UI + "ISInventoryPane.lua", "v.cat = v.items[1]:getDisplayCategory() or v.items[1]:getCategory();", "grupo tem .cat"),
    (UI + "ISInventoryPane.lua", "itemName = \"equipped:\"..itemName", "prefixo equipped:"),
    (UI + "ISInventoryPane.lua", "itemName = \"hotbar:\"..itemName", "prefixo hotbar:"),
    (UI + "ISInventoryPane.lua", "itemName = \"keyring:\"..itemName", "prefixo keyring:"),
    (UI + "ISInventoryPane.lua", "function ISInventoryPane:lootAll()", "lootAll (copia fiel com filtro)"),
    (UI + "ISInventoryPane.lua", "ISInventoryPaneContextMenu.equipHeavyItem(playerObj, heavyItem)", "lootAll: item pesado"),
    (UI + "ISInventoryPane.lua", "self:transferItemsByWeight(items, playerInv)", "lootAll transfere por peso"),
    (UI + "ISInventoryPane.lua", "function ISInventoryPane:transferAll()", "transferAll (copia fiel com filtro)"),
    (UI + "ISInventoryPane.lua", "local ok = not item:isEquipped() and not keyRingInInventory and not hotBar:isInHotbar(item)", "transferAll: protecoes"),
    (UI + "ISInventoryPane.lua", "self:transferItemsByWeight(items, playerLoot)", "transferAll transfere por peso"),
    (UI + "ISTextEntryBox.lua", "function ISTextEntryBox:setClearButton(hasButton)", "botao de limpar"),
    (UI + "ISTextEntryBox.lua", "function ISTextEntryBox:setPlaceholderText(str)", "texto de dica"),
    (UI + "ISTextEntryBox.lua", "function ISTextEntryBox:onTextChange()", "evento de texto alterado"),
    (UI + "ISTextEntryBox.lua", "function ISTextEntryBox:instantiate()", "instantiate antes de configurar"),
    # --- Primitivas usadas pelo kit ---
    (UI + "ISUIElement.lua", "function ISUIElement:drawRectStatic(", "drawRectStatic"),
    (UI + "ISUIElement.lua", "function ISUIElement:drawTextureScaledStatic(", "drawTextureScaledStatic"),
    (UI + "ISUIElement.lua", "function ISUIElement:drawRectBorderStatic(", "drawRectBorderStatic"),
]


def norm(s: str) -> str:
    return re.sub(r"\s+", " ", s)


PANEL_BODY = "self:drawRect(0, 0, self.width, self.height, self.backgroundColor.a"
PANEL_BORDER = "self:drawRectBorder(0, 0, self.width, self.height, self.borderColor.a"


def check_panels(game: pathlib.Path) -> int:
    """Confere cada classe da lista PANELS de Skin/Panels.lua: existe, tem prerender proprio com o par
    corpo+contorno do elemento inteiro, ou herda ISPanel/ISPanelJoypad:prerender."""
    repo = pathlib.Path(__file__).resolve().parents[4]
    src_path = repo / "Contents" / "mods" / "RZ_UIKit" / "42" / "media" / "lua" / "client" / "RZUI" / "Skin" / "Panels.lua"
    src = src_path.read_text(encoding="utf-8")
    block = re.search(r"local PANELS = \{(.*?)\n\}", src, re.S)
    if not block:
        print("MUDOU  Panels.lua: nao achei a lista PANELS")
        return 1, 1
    names = re.findall(r'"(IS\w+)"', block.group(1))

    index = {}   # classe -> (texto bruto, base)
    for p in (game / "media" / "lua" / "client").rglob("*.lua"):
        raw = p.read_text(encoding="utf-8", errors="replace")
        for m in re.finditer(r"^(\w+)\s*=\s*(\w+):derive\(", raw, re.M):
            index.setdefault(m.group(1), (raw, m.group(2)))

    bad = 0
    for name in names:
        if name not in index:
            print(f"MUDOU  PANELS: classe {name} nao existe nesta versao do jogo")
            bad += 1
            continue
        raw, base = index[name]
        text = norm(raw)
        own = f"function {name}:prerender(" in text
        if own and PANEL_BODY in text and PANEL_BORDER in text:
            ok = True
        elif not own and base in ("ISPanel", "ISPanelJoypad"):
            ok = True          # herda ISPanel:prerender (variantes Static)
        elif own and name in ("ISMiniMapTitleBar",):
            ok = True
        else:
            ok = False
        if ok:
            print(f"OK     PANELS: {name} ({'prerender proprio' if own else 'herda ' + base})")
        else:
            print(f"MUDOU  PANELS: {name} perdeu o par corpo+contorno no prerender")
            bad += 1
    return bad, len(names)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--game", type=pathlib.Path, default=DEFAULT_GAME)
    args = ap.parse_args()
    if not args.game.exists():
        sys.exit(f"jogo nao encontrado em {args.game}; use --game")

    cache = {}
    changed = 0
    for rel, needle, what in CHECKS:
        path = args.game / rel
        if rel not in cache:
            cache[rel] = norm(path.read_text(encoding="utf-8", errors="replace")) if path.exists() else None
        text = cache[rel]
        if text is None:
            print(f"MUDOU  {rel}: arquivo ausente ({what})")
            changed += 1
        elif norm(needle) in text:
            print(f"OK     {rel.split('/')[-1]}: {what}")
        else:
            print(f"MUDOU  {rel.split('/')[-1]}: {what}  <- nao achei: {needle[:80]}")
            changed += 1
    panel_bad, panel_total = check_panels(args.game)
    total = len(CHECKS) + panel_total
    bad = changed + panel_bad
    ver = args.game / "version.txt"
    print(f"\n{total - bad}/{total} verificacoes OK ({len(CHECKS)} fixas + {panel_total} classes de PANELS)"
          + (f" (jogo {ver.read_text(errors='replace').strip().splitlines()[0]})" if ver.exists() else ""))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
