--[[ RZUI/Equip/Entry.lua -----------------------------------------------------------------------

    LIGA o painel de equipamento ao inventario do jogo. Opcao: skin_equip ("Painel de equipamento").

      * Um botao com o boneco (icone `figure`) na barra de titulo do INVENTARIO do jogador (nao nas
        janelas de loot), logo depois do titulo. Clicar abre/fecha o painel (Equip/Panel.lua).
      * O painel reabre sozinho se estava aberto quando o jogador saiu (estado em getModData()).
      * Botao do olho do painel: a lista de itens do inventario esconde o grupo "equipado" (roupa
        vestida e itens nas maos). So esconde o que e DESENHADO; o inventario em si nao muda.

    Segue a infraestrutura de skins do kit: erro 3 vezes desativa na sessao; ligar/desligar em Mod
    Options vale na hora (o painel fecha e o botao some).
]]

require "ISUI/ISInventoryPage"
require "ISUI/ISInventoryPane"
require "RZUI/Skin"
require "RZUI/SkinButton"
require "RZUI/Equip/Panel"

local S = RZUI.Skin
local E = RZUI.Equip
local P = RZUI.EquipPanel

S.define("equip", "UI_RZUI_Opt_equip_panel", "UI_RZUI_Opt_equip_panel_tip")

-- Botao do inventario -----------------------------------------------------------------------------

function ISInventoryPage:rzToggleEquip()
    local player = getSpecificPlayer(self.player)
    if player then P.toggle(player, self) end
end

local function createButton(page)
    if page.rzEquipBtn or not page.onCharacter then return end
    local bh = page:titleBarHeight() - 2
    local btn = ISButton:new(0, 1, bh, bh, "", page, ISInventoryPage.rzToggleEquip)
    btn:initialise()
    btn:instantiate()
    if btn.borderColor then btn.borderColor.a = 0 end
    if btn.backgroundColor then btn.backgroundColor.a = 0 end
    if btn.backgroundColorMouseOver then btn.backgroundColorMouseOver.a = 0.7 end
    RZUI.reskinButton(btn, "equip", "ghost", "figure")
    btn.tooltip = getText("UI_RZUI_Equip_Tip_Open")
    page:addChild(btn)
    page.rzEquipBtn = btn
end

S.wrap("equip", ISInventoryPage, "createChildren", function(orig, self, ...)
    local r1, r2, r3 = orig(self, ...)
    createButton(self)
    return r1, r2, r3
end)

S.wrap("equip", ISInventoryPage, "update", function(orig, self, ...)
    local r1, r2, r3 = orig(self, ...)
    local btn = self.rzEquipBtn
    if btn and self.title then
        -- o jogo desenha o titulo a partir do botao de informacoes; ficamos logo depois dele
        local off = (5 - getCore():getOptionFontSizeReal()) * 2
        local tw = getTextManager():MeasureStringX(self.titleFont, self.title)
        btn:setX(self.infoButton:getRight() + off + tw + 2 * off + 4)
        btn:setVisible(true)
    end
    if btn and not self.rzEquipChecked then
        self.rzEquipChecked = true
        local player = getSpecificPlayer(self.player)
        if player and E.uiState(player).open and not P.instances[self.player] then
            P.open(player, self)
        end
    end
    return r1, r2, r3
end)

-- Esconder o equipado da lista (botao do olho) ------------------------------------------------------

S.wrap("equip", ISInventoryPane, "refreshContainer", function(orig, self, ...)
    local r1, r2, r3 = orig(self, ...)
    local page = self.inventoryPage
    if not (page and page.onCharacter) then return r1, r2, r3 end
    local player = getSpecificPlayer(self.player)
    if not (player and E.uiState(player).hide) then return r1, r2, r3 end

    local kept = {}
    for _, g in ipairs(self.itemslist) do
        if tostring(g.name):sub(1, 9) ~= "equipped:" then kept[#kept + 1] = g end
    end
    self.itemslist = kept
    table.wipe(self.selected)          -- os indices das linhas mudaram
    self:updateScrollbars()
    return r1, r2, r3
end)

-- Opcao ligada/desligada ao vivo ------------------------------------------------------------------------

RZUI.Options.onToggled("skin_equip", function(on)
    local players = (getNumActivePlayers and getNumActivePlayers()) or 1
    for i = 0, players - 1 do
        local page = getPlayerInventory(i)
        if page then
            if on then
                createButton(page)
                if page.rzEquipBtn then page.rzEquipBtn:setVisible(true) end
            else
                if page.rzEquipBtn then page.rzEquipBtn:setVisible(false) end
                local inst = P.instances[i]
                if inst then inst:close() end
                if page.inventoryPane then page.inventoryPane:refreshContainer() end
            end
        end
    end
end)
