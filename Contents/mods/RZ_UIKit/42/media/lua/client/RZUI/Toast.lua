--[[ RZUI/Toast.lua ------------------------------------------------------------------------

    Avisos temporarios no canto superior direito, empilhados para baixo, ao lado da coluna de
    moodles quando ela existir. Barra lateral na cor do estado, icone do estado, texto com quebra
    de linha, some sozinho (fade) e fecha ao clicar.

        RZUI.Toast.show(getText("UI_X_Salvo"), "good")            -- kinds: info | good | warn | bad
        RZUI.Toast.show(msg, "warn", 8)                           -- 8 segundos

    Respeita a opcao "toasts" de Mod Options. Cor so por estado e sempre com icone.
]]

require "ISUI/ISPanel"
require "RZUI/Draw"
require "RZUI/Icons"
require "RZUI/Options"

RZUI.Toast = RZUI.Toast or {}
local Toast = RZUI.Toast
local T = RZUI.T
local D = RZUI.Draw

local floor, max, min = math.floor, math.max, math.min

local KIND = {
    info = { color = "label", icon = "info" },
    good = { color = "good",  icon = "check" },
    warn = { color = "warn",  icon = "warning" },
    bad  = { color = "bad",   icon = "close" },
}

local MARGIN = 16
local FADE_MS = 250
local MAX_LINES = 4
local MAX_STACK = 5

Toast.list = Toast.list or {}

-- Cartao -----------------------------------------------------------------------------------------

RZUI_ToastCard = ISPanel:derive("RZUI_ToastCard")
local Card = RZUI_ToastCard

local function wrap(text, maxW)
    local tm = getTextManager()
    local font = T.font.body
    local lines, line = {}, ""
    for word in string.gmatch(text, "%S+") do
        local try = (line == "") and word or (line .. " " .. word)
        if tm:MeasureStringX(font, try) <= maxW or line == "" then
            line = try
        else
            table.insert(lines, line)
            line = word
        end
    end
    if line ~= "" then table.insert(lines, line) end
    if #lines > MAX_LINES then
        lines[MAX_LINES] = D.truncate(lines[MAX_LINES] .. " ...", maxW, "body")
        for i = #lines, MAX_LINES + 1, -1 do lines[i] = nil end
    end
    return lines
end

function Card:new(text, kind, seconds)
    local k = KIND[kind] or KIND.info
    local pad = T.pad
    local isz = 16
    local width = max(280, T.fontH.body * 22)
    local textX = T.accentBar + pad + isz + T.space.sm
    local lines = wrap(text, width - textX - pad)
    local height = T.snap(2 * pad + #lines * T.fontH.body)
    local o = ISPanel.new(self, 0, 0, width, height)
    o.background = false
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.kindDef = k
    o.lines = lines
    o.textX = textX
    o.born = getTimestampMs()
    o.expireAt = o.born + floor((seconds or 5) * 1000)
    o.alwaysOnTop = true
    return o
end

function Card:alphaNow()
    local now = getTimestampMs()
    local a = 1
    if now - self.born < FADE_MS then a = (now - self.born) / FADE_MS end
    local left = self.expireAt - now
    if left < FADE_MS then a = min(a, max(0, left / FADE_MS)) end
    return a
end

function Card:update()
    if getTimestampMs() >= self.expireAt then
        Toast.remove(self)
    end
end

function Card:onMouseDown(x, y)
    self.expireAt = getTimestampMs()
    return true
end

function Card:prerender()
    local w, h = self.width, self.height
    local a = self:alphaNow()
    local k = self.kindDef
    D.fill(self, 0, 0, w, h, "card", "card", a)
    D.outline(self, 0, 0, w, h, "card", "border", a)
    D.rect(self, 0, 6, T.accentBar, h - 12, k.color, a)

    local pad = T.pad
    RZUI.Icons.draw(self, k.icon, T.accentBar + pad, pad, 16, k.color, a)
    for i, line in ipairs(self.lines) do
        D.text(self, line, self.textX, pad + (i - 1) * T.fontH.body, "text", "body", "left", a)
    end
end

-- Gerenciador ------------------------------------------------------------------------------------

--- Distancia da borda direita da tela ate a esquerda da coluna de moodles (se existir).
local function rightInset()
    local inset = MARGIN
    local ok, moodles = pcall(function() return UIManager.getMoodleUI(0) end)
    if ok and moodles then
        local ok2, x = pcall(function() return moodles:getX() end)
        if ok2 and x and x > 0 then
            inset = max(inset, getCore():getScreenWidth() - x + T.space.sm)
        end
    end
    return inset
end

function Toast.relayout()
    local screenW = getCore():getScreenWidth()
    local right = screenW - rightInset()
    local y = MARGIN
    for _, card in ipairs(Toast.list) do
        card:setX(right - card.width)
        card:setY(y)
        y = y + card.height + T.space.sm
    end
end

function Toast.remove(card)
    for i, c in ipairs(Toast.list) do
        if c == card then
            table.remove(Toast.list, i)
            break
        end
    end
    card:removeFromUIManager()
    Toast.relayout()
end

--- Mostra um aviso. kind: "info" (padrao) | "good" | "warn" | "bad". seconds: duracao (padrao 5).
function Toast.show(text, kind, seconds)
    if not text or text == "" then return end
    if not RZUI.Options.enabled("toasts") then return end
    while #Toast.list >= MAX_STACK do
        Toast.remove(Toast.list[1])
    end
    local card = Card:new(text, kind, seconds)
    card:initialise()
    card:addToUIManager()
    card:setAlwaysOnTop(true)
    table.insert(Toast.list, card)
    Toast.relayout()
    return card
end

return Toast
