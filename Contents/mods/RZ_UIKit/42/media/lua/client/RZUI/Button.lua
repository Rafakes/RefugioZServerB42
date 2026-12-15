--[[ RZUI/Button.lua ------------------------------------------------------------------------

    Botao do servidor. Deriva de ISButton, entao clique, som, tooltip, desabilitar, repeticao e
    joypad continuam sendo os do jogo; so o desenho e nosso.

    Tipos (opts.kind):
      "neutral"  corpo cinza, contorno cinza (padrao)
      "primary"  corpo cinza, CONTORNO vermelho (acao principal da tela; um por tela)
      "danger"   corpo cinza, contorno e texto `bad` (acao destrutiva)
      "ghost"    sem corpo; so aparece ao passar o mouse (botao de icone em barras)

    Uso:
        local b = RZUI.Button:new(x, y, 112, RZUI.T.btnH, getText("UI_X"), self, self.onSave,
                                  { kind = "primary", icon = "check" })
        self:addChild(b)
        -- botao so de icone:  RZUI.Button:new(x, y, 28, 28, "", self, self.onClose, { icon = "close", kind = "ghost" })
]]

require "ISUI/ISButton"
require "RZUI/Draw"
require "RZUI/Icons"

RZUI.Button = ISButton:derive("RZUI_Button")
local B = RZUI.Button
local T = RZUI.T
local D = RZUI.Draw

local floor = math.floor

function B:new(x, y, width, height, title, target, onclick, opts)
    opts = opts or {}
    local o = ISButton.new(self, x, y, width, height, title or "", target, onclick)
    o.kind = opts.kind or "neutral"
    o.iconName = opts.icon
    o.font = T.font.body
    o.background = false        -- o fundo vanilla fica desligado; desenhamos o nosso
    return o
end

function B:setKind(kind) self.kind = kind end
function B:setIcon(name) self.iconName = name end

local function iconPx()
    return T.fontH.body > 16 and 24 or 16
end

--- Largura que mostra o titulo inteiro (com o icone, se houver) na fonte atual do jogador.
--- Use para botoes cujo texto muda com o idioma: RZUI.Button.fitWidth(getText("..."), "clock").
function B.fitWidth(title, icon)
    title = title or ""
    local w = T.space.sm * 2 + D.textW(title, "body")
    if icon then
        w = w + iconPx() + (title ~= "" and T.space.xs or 0)
    end
    return math.ceil(w)
end

function B:prerender()
    local w, h = self.width, self.height
    local enabled = self.enable ~= false
    local kind = self.kind

    local fill = "btn"
    if enabled then
        if self.pressed then fill = "btnDown" elseif self.mouseOver then fill = "btnHover" end
    end

    local border, borderAlpha = "border", 1
    if not enabled then
        borderAlpha = 0.5
    elseif kind == "primary" then
        border = (self.mouseOver or self.pressed) and "accentHot" or "accent"
    elseif kind == "danger" then
        border = "bad"
    end

    if kind == "ghost" then
        if enabled and (self.mouseOver or self.pressed) then
            D.fill(self, 0, 0, w, h, "btn", fill)
            D.outline(self, 0, 0, w, h, "btn", "border")
        end
    else
        D.fill(self, 0, 0, w, h, "btn", fill, enabled and 1 or 0.5)
        D.outline(self, 0, 0, w, h, "btn", border, borderAlpha)
    end

    if self.joypadFocused then
        D.outline(self, 0, 0, w, h, "btn", "accentHot")
    end

    self:updateTooltip()
end

function B:render()
    local w, h = self.width, self.height
    local enabled = self.enable ~= false
    local textColor = "text"
    if not enabled then textColor = "dim" elseif self.kind == "danger" then textColor = "bad" end

    local title = self.title or ""
    local icon = self.iconName
    local isz = iconPx()

    -- BOTAO SO DE ICONE (barra de janela, fechar, engrenagem...): o icone e CENTRADO e encolhe para
    -- caber no botao. Os botoes da barra das janelas vanilla tem ~14 px (titulo de 16 px - 2); com
    -- a regra de margem lateral de 8 px abaixo o icone de 16 px era empurrado para FORA do botao.
    if icon and title == "" then
        local fit = math.min(w, h) - 2
        if isz > fit then isz = math.max(8, fit) end
        RZUI.Icons.draw(self, icon, floor((w - isz) / 2), floor((h - isz) / 2), isz, textColor, enabled and 1 or 0.5)
        if self.mouseOver and self.onmouseover then
            self.onmouseover(self.target, self, self:getMouseX(), self:getMouseY())
        end
        return
    end

    local gap = (icon and title ~= "") and T.space.xs or 0
    local iconW = icon and isz or 0
    local edge = T.space.sm
    -- `reserveRight`: px no lado direito guardados para um controle extra desenhado por cima (ex.: a
    -- estrela de favorito do painel de admin). O texto e truncado/centrado no que sobra.
    local avail = w - (self.reserveRight or 0)

    local maxText = avail - 2 * edge - iconW - gap
    local shown = title
    if title ~= "" then shown = D.truncate(title, maxText, "body") end
    local tw = shown ~= "" and D.textW(shown, "body") or 0

    local x = floor((avail - (iconW + gap + tw)) / 2)
    if self.titleLeft or x < edge then x = edge end

    if icon then
        local alpha = enabled and 1 or 0.5
        RZUI.Icons.draw(self, icon, x, floor((h - isz) / 2), isz, textColor, alpha)
        x = x + isz + gap
    end
    if tw > 0 then
        D.text(self, shown, x, floor((h - T.fontH.body) / 2) + (self.yoffset or 0), textColor, "body")
    end

    if self.mouseOver and self.onmouseover then
        self.onmouseover(self.target, self, self:getMouseX(), self:getMouseY())
    end
end

return B
