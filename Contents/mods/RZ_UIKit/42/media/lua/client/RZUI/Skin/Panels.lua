--[[ RZUI/Skin/Panels.lua ------------------------------------------------------------------

    Janelas-painel do jogo que pintam a PROPRIA moldura (nao derivam o desenho de ISCollapsableWindow):
    painel do usuario, facao, safehouse, tickets, comercio, paineis de admin, dialogos de relogio /
    bomba / sono, caixa de digitar texto, texto rico, e as janelas "Joypad" com prerender proprio
    (diario, simbolos do mapa, midia). Opcao: skin_panels.

    Todas fazem, no prerender, o mesmo par de chamadas sobre o elemento INTEIRO:
        drawRect(0, 0, w, h, backgroundColor)      e      drawRectBorder(0, 0, w, h, borderColor)
    (ISPanel:prerender faz o mesmo com as variantes Static). Reconhecemos o par pelas coordenadas e
    pelas cores e o trocamos por `window` arredondado + contorno `border`. Algumas tambem desenham a
    textura da barra de titulo (titlebarbkg em (2,1) ou (1,1)): vira `title` com topo arredondado e
    linha vermelha de 2 px.

    A lista PANELS e DADOS: a classe e o metodo foram levantados nos arquivos do jogo (ver
    check_vanilla_skins.py, que confere cada um). Classe ausente na instalacao e ignorada.
    `flat = true` desenha corpo reto (o minimapa e coberto pelo mapa interno).

    MINIMAPA: moldura externa (flat) e barra de titulo (a textura vira `title` + linha vermelha).
    Nao ha skin do conteudo do mapa nem do mapa-mundi.

    LIMITES: so o que e o par corpo+contorno (e a textura de titulo). Texto, botoes e listas internas
    seguem vanilla. Joypad: o foco continua sendo desenhado pelo vanilla.
]]

require "ISUI/ISPanel"
require "RZUI/Skin"
require "RZUI/Draw"
require "RZUI/Opacity"

local S = RZUI.Skin
local T = RZUI.T
local D = RZUI.Draw
local P = RZUI.Opacity
local sameColor = S.sameColor

S.define("panels", "UI_RZUI_Opt_skin_panels", "UI_RZUI_Opt_skin_panels_tip")

-- Moldura generica ----------------------------------------------------------------------------

local function panelWrap(flat)
    local shape = "window"
    return function(orig, self, ...)
        local baseRect, baseBorder, baseTex = self.drawRect, self.drawRectBorder, self.drawTextureScaled
        local baseRectS, baseBorderS = self.drawRectStatic, self.drawRectBorderStatic
        local f = P.mul("panels")

        local function isBody(s, x, y, w, h, a, r, g, b)
            return x == 0 and y == 0 and w == s.width and h == s.height and sameColor(s.backgroundColor, a, r, g, b)
        end
        local function isBorder(s, x, y, w, h, a, r, g, b)
            return x == 0 and y == 0 and w == s.width and h == s.height and sameColor(s.borderColor, a, r, g, b)
        end
        local function body(ui, s, x, y, w, h)
            if flat then D.rect(ui, x, y, w, h, "window", f) else D.fill(ui, x, y, w, h, shape, "window", f) end
        end
        local function border(ui, s, x, y, w, h)
            if flat then
                -- contorno reto na cor do token, pela mesma variante (estatica ou nao) que o vanilla chamou
                local ba, br, bg, bb = D.comps("border")
                if ui == s then
                    baseBorder(s, x, y, w, h, ba, br, bg, bb)
                else
                    baseBorderS(s, x, y, w, h, ba, br, bg, bb)
                end
                return
            end
            D.outline(ui, x, y, w, h, shape, "border")
        end

        return S.with("panels", self, {
            drawRect = function(s, x, y, w, h, a, r, g, b)
                if isBody(s, x, y, w, h, a, r, g, b) then return body(s, s, x, y, w, h) end
                return baseRect(s, x, y, w, h, a, r, g, b)
            end,
            drawRectStatic = function(s, x, y, w, h, a, r, g, b)
                if isBody(s, x, y, w, h, a, r, g, b) then return body(D.static(s), s, x, y, w, h) end
                return baseRectS(s, x, y, w, h, a, r, g, b)
            end,
            drawRectBorder = function(s, x, y, w, h, a, r, g, b)
                if isBorder(s, x, y, w, h, a, r, g, b) then return border(s, s, x, y, w, h) end
                return baseBorder(s, x, y, w, h, a, r, g, b)
            end,
            drawRectBorderStatic = function(s, x, y, w, h, a, r, g, b)
                if isBorder(s, x, y, w, h, a, r, g, b) then return border(D.static(s), s, x, y, w, h) end
                return baseBorderS(s, x, y, w, h, a, r, g, b)
            end,
            drawTextureScaled = function(s, tex, x, y, w, h, a, r, g, b)
                -- textura da barra de titulo: (2,1,w-4,th-2) ou (1,1,w-2,th-2)
                if tex ~= nil and tex == s.titlebarbkg and y == 1 and ((x == 2 and w == s.width - 4) or (x == 1 and w == s.width - 2)) then
                    local th = h + 2
                    if flat then
                        D.rect(s, 0, 0, s.width, th, "title", f)
                    else
                        D.fill(s, 0, 0, s.width, th, "top8", "title", f)
                    end
                    D.accentLine(s, 0, th - T.accentLine, s.width)
                    return
                end
                return baseTex(s, tex, x, y, w, h, a, r, g, b)
            end,
        }, orig, self, ...)
    end
end

-- Classes com prerender proprio (par corpo + contorno), levantadas no jogo 42.22.
local PANELS = {
    -- usuario / facao / safehouse / comercio / tickets
    "ISUserPanelUI", "ISFactionUI", "ISSafehouseUI", "ISCreateFactionUI", "ISCreateFactionTagUI",
    "ISFactionAddPlayerUI", "ISSafehouseAddPlayerUI", "ISTicketsUI", "ISTradingUIHistorical", "ISTradingUI",
    -- admin
    "ISAddNonPvpZoneUI", "ISAddSafeZoneUI", "ISAdminMessage", "ISAdminPowerUI", "ISAdminTicketsUI",
    "ISBannedIPViewer", "ISBannedSteamIDViewer", "ISFactionsList", "ISItemsListViewer", "ISMiniScoreboardUI",
    "ISModalEditRole", "ISPVPLogToolUI", "ISPvpZonePanel", "ISRolesList", "ISSafehousesList", "ISUsersList",
    "ISPlayerStatsManageInvUI", "ISWarManagerUI",
    -- animais
    "ISAddDesignationAnimalZoneUI", "ISAnimalZoneFirstInfo", "ISDesignationZoneAnimalZoneUI",
    -- dialogos e caixas
    "ISAlarmClockDialog", "ISBombTimerDialog", "ISSleepDialog", "ISDigitalCode", "ISServerSavingMessage",
    "ISTextBox", "ISModalRichText", "ISCollapsableModalRichText", "ISRichTextBox", "ISTermsOfServiceUI",
    -- multiplayer (menu principal)
    "ISMPEditAccount", "ISMPEditServer", "ISMPEnterPassword", "ISMPEnterServerPwd", "ISMPSelectAccount",
    -- janelas "Joypad" com prerender proprio
    "ISUIWriteJournal", "ISMapSymbolDialog", "ISTextBoxMap", "ISMediaInfo",
}

local installed, missing = 0, {}
for _, name in ipairs(PANELS) do
    local class = _G[name]
    if class and S.wrap("panels", class, "prerender", panelWrap(false)) then
        installed = installed + 1
    else
        table.insert(missing, name)
    end
end

-- Minimapa --------------------------------------------------------------------------------------
if ISMiniMapOuter and S.wrap("panels", ISMiniMapOuter, "prerender", panelWrap(true)) then installed = installed + 1 end
if ISMiniMapTitleBar and S.wrap("panels", ISMiniMapTitleBar, "prerender", panelWrap(true)) then installed = installed + 1 end

RZUI.Skin.panelsInstalled = installed
RZUI.Skin.panelsMissing = missing
