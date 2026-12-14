--[[ RZ_Padlock/CodeWindow.lua ------------------------------------------------------------------

    Janela de senha do cadeado no padrao do RZ_UIKit: visor, teclado numerico e Cancelar/Confirmar.
    Aceita tambem o teclado fisico (digitos, Backspace, Enter, Esc).

    mode "set"   -> definir senha: digitos visiveis, confirma e fecha.
    mode "enter" -> digitar senha: digitos ocultos, fica aberta esperando o servidor
                    (RZPadlock.Client fecha no acerto ou chama :setError no erro).

    RZ_UIKit e dependencia SOFT (sem require= no mod.info): sem o kit este arquivo nao define a
    janela e RZPadlock.Client usa a caixa de texto do jogo.
]]

require "RZ_Padlock/Core"

local P = RZPadlock

if P.kitActive() then
    pcall(require, "RZUI/Window")
    pcall(require, "RZUI/Button")
    pcall(require, "RZUI/Icons")
end

if not (RZUI and RZUI.Window and RZUI.Button and RZUI.Draw and RZUI.T) then
    print("[RZ_Padlock] RZ_UIKit nao esta ativo: senha pela caixa de texto do jogo.")
    return
end

local T = RZUI.T
local D = RZUI.Draw
local floor = math.floor

RZPadlock_CodeWindow = RZUI.Window:derive("RZPadlock_CodeWindow")
local Wn = RZPadlock_CodeWindow

-- Medidas (grade de 4 px; alturas saem da fonte) --------------------------------------------------

local GAP = T.space.sm
local KEY_W = 64
local KEY_H = T.snap(T.fontH.section + T.space.lg)
local DISPLAY_H = T.snap(T.fontH.section + T.space.lg)
local DOT = 8
local WIN_W = 2 * T.padWindow + 3 * KEY_W + 2 * GAP

local function layout(win)
    local cx, cy, cw = win:contentRect()
    local L = { x = cx, w = cw }
    L.promptY = cy
    L.displayY = L.promptY + T.fontH.body + T.space.sm
    L.statusY = L.displayY + DISPLAY_H + T.space.xs
    L.keysY = L.statusY + T.fontH.meta + T.space.sm
    L.actionsY = L.keysY + 4 * KEY_H + 3 * GAP + T.space.md
    L.bottom = L.actionsY + T.btnH
    return L
end

-- Teclas fisicas ---------------------------------------------------------------------------------

local KEY_DIGIT = {}
for d = 0, 9 do
    local a, b = Keyboard["KEY_" .. d], Keyboard["KEY_NUMPAD" .. d]
    if a then KEY_DIGIT[a] = tostring(d) end
    if b then KEY_DIGIT[b] = tostring(d) end
end

local function isEnter(key) return key == Keyboard.KEY_RETURN or key == Keyboard.KEY_NUMPADENTER end

-- Janela -----------------------------------------------------------------------------------------

function Wn:new(mode, door, onSubmit)
    local title = getText(mode == "set" and "IGUI_RZPadlock_TitleSet" or "IGUI_RZPadlock_TitleEnter")
    local o = RZUI.Window.new(self, 0, 0, WIN_W, 100, title)
    o.mode = mode
    o.door = door
    o.onSubmit = onSubmit
    o.code = ""
    o.errorText = nil
    o.busy = false
    o.minDigits = (mode == "set") and P.opt("MinDigits") or 1
    o.prompt = getText(mode == "set" and "IGUI_RZPadlock_PromptSet" or "IGUI_RZPadlock_PromptEnter",
                       tostring(P.opt("MinDigits")), tostring(P.MAX_DIGITS))
    o.hint = getText("IGUI_RZPadlock_Hint", tostring(P.opt("MinDigits")), tostring(P.MAX_DIGITS))
    o.wantKeyEvents = true     -- lido no instantiate()
    return o
end

function Wn:createChildren()
    RZUI.Window.createChildren(self)
    local L = layout(self)
    self:setHeight(L.bottom + T.padWindow)

    local function key(col, row, title, onclick, opts)
        local b = RZUI.Button:new(L.x + col * (KEY_W + GAP), L.keysY + row * (KEY_H + GAP), KEY_W, KEY_H,
                                  title, self, onclick, opts)
        b:initialise()
        self:addChild(b)
        return b
    end

    for d = 1, 9 do
        local b = key((d - 1) % 3, floor((d - 1) / 3), tostring(d), Wn.onDigit)
        b.digit = tostring(d)
    end
    local clear = key(0, 3, "", Wn.onClear, { kind = "ghost", icon = "trash" })
    clear.tooltip = getText("IGUI_RZPadlock_Clear")
    key(1, 3, "0", Wn.onDigit).digit = "0"
    local back = key(2, 3, "", Wn.onBackspace, { kind = "ghost", icon = "chevron_left" })
    back.tooltip = getText("IGUI_RZPadlock_Backspace")

    local half = floor((L.w - GAP) / 2)
    self.cancelButton = RZUI.Button:new(L.x, L.actionsY, half, T.btnH, getText("IGUI_RZPadlock_Cancel"), self, Wn.onCancel)
    self.cancelButton:initialise()
    self:addChild(self.cancelButton)
    self.okButton = RZUI.Button:new(L.x + L.w - half, L.actionsY, half, T.btnH,
                                    getText("IGUI_RZPadlock_Confirm"), self, Wn.onConfirm,
                                    { kind = "primary", icon = "check" })
    self.okButton:initialise()
    self:addChild(self.okButton)
    self:refresh()
end

function Wn:refresh()
    if self.okButton then
        self.okButton:setEnable((not self.busy) and string.len(self.code) >= self.minDigits)
    end
end

function Wn:push(digit)
    if self.busy or string.len(self.code) >= P.MAX_DIGITS then return end
    self.code = self.code .. digit
    self.errorText = nil
    self:refresh()
end

function Wn:onDigit(button) self:push(button.digit) end

function Wn:onBackspace()
    if self.busy then return end
    self.code = string.sub(self.code, 1, -2)
    self:refresh()
end

function Wn:onClear()
    if self.busy then return end
    self.code = ""
    self:refresh()
end

function Wn:onCancel() self:close() end

function Wn:onConfirm()
    if self.busy or string.len(self.code) < self.minDigits then return end
    local code = self.code
    if self.mode == "set" then
        self:close()
        self.onSubmit(code)
    else
        self.busy = true          -- espera a resposta do servidor (setError ou close)
        self:refresh()
        self.onSubmit(code)
    end
end

--- Senha recusada: mostra o motivo e libera nova tentativa.
function Wn:setError(text)
    self.errorText = text
    self.code = ""
    self.busy = false
    self:refresh()
end

function Wn:close()
    self:setVisible(false)
    self:removeFromUIManager()
    if Wn.current == self then Wn.current = nil end
end

-- Teclado fisico: so consome as teclas que usa (o resto continua indo para o jogo).
function Wn:isKeyConsumed(key)
    return KEY_DIGIT[key] ~= nil or key == Keyboard.KEY_BACK or key == Keyboard.KEY_ESCAPE or isEnter(key)
end

function Wn:onKeyRelease(key)
    if KEY_DIGIT[key] then
        self:push(KEY_DIGIT[key])
    elseif key == Keyboard.KEY_BACK then
        self:onBackspace()
    elseif key == Keyboard.KEY_ESCAPE then
        self:close()
    elseif isEnter(key) then
        self:onConfirm()
    end
end

function Wn:prerender()
    -- jogador saiu de perto da porta (ou ela sumiu): fecha
    local player = getSpecificPlayer(0)
    local sq = self.door and self.door:getSquare()
    if not player or not sq or math.abs(player:getX() - sq:getX()) > P.REACH + 1
       or math.abs(player:getY() - sq:getY()) > P.REACH + 1 then
        self:close()
        return
    end

    RZUI.Window.prerender(self)
    if self.isCollapsed then return end
    local L = layout(self)

    D.text(self, D.truncate(self.prompt, L.w, "body"), L.x, L.promptY, "label", "body")

    -- visor
    D.panel(self, L.x, L.displayY, L.w, DISPLAY_H, "card", "card", "border")
    local n = string.len(self.code)
    if n == 0 then
        D.text(self, getText("IGUI_RZPadlock_Empty"), L.x + floor(L.w / 2),
               L.displayY + floor((DISPLAY_H - T.fontH.body) / 2), "dim", "body", "center")
    elseif self.mode == "set" then
        D.text(self, self.code, L.x + floor(L.w / 2),
               L.displayY + floor((DISPLAY_H - T.fontH.section) / 2), "text", "section", "center")
    else
        local total = n * DOT + (n - 1) * GAP
        local x = L.x + floor((L.w - total) / 2)
        local y = L.displayY + floor((DISPLAY_H - DOT) / 2)
        for _ = 1, n do
            D.fill(self, x, y, DOT, DOT, "chip", "text")
            x = x + DOT + GAP
        end
    end

    -- linha de estado: erro (icone + texto) ou dica
    if self.errorText then
        local size = 16
        local drawn = RZUI.Icons and RZUI.Icons.draw(self, "warning", L.x, L.statusY + floor((T.fontH.meta - size) / 2), size, "bad")
        local tx = L.x + (drawn and (size + T.space.xs) or 0)
        D.text(self, D.truncate(self.errorText, L.w - (tx - L.x), "meta"), tx, L.statusY, "bad", "meta")
    elseif self.busy then
        D.text(self, getText("IGUI_RZPadlock_Checking"), L.x, L.statusY, "dim", "meta")
    else
        D.text(self, D.truncate(self.hint, L.w, "meta"), L.x, L.statusY, "dim", "meta")
    end
end

function Wn:render()
    RZUI.Window.render(self)
end

--- Abre (substituindo a anterior) centrada na tela.
function Wn.open(mode, door, onSubmit)
    if Wn.current then Wn.current:close() end
    local win = Wn:new(mode, door, onSubmit)
    win:initialise()
    win:addToUIManager()
    local core = getCore()
    win:setX(floor((core:getScreenWidth() - win:getWidth()) / 2))
    win:setY(floor((core:getScreenHeight() - win:getHeight()) / 2))
    win:setVisible(true)
    win:bringToTop()
    Wn.current = win
    return win
end
