--[[ RZUI/SkinButton.lua --------------------------------------------------------------------

    Botao VESTIDO: um ISButton do jogo que passa a usar o desenho do kit sem deixar de ser o mesmo
    botao (clique, som, joypad, campos como `internal`). Troca-se o metatable da instancia:

        RZUI.reskinButton(btn, "dialogs", "primary", "check")

    O desenho do kit so vale enquanto a skin `skinName` estiver ligada (e sem ter sido desativada por
    erro); caso contrario, ou se o desenho do kit der erro, cai no desenho do ISButton vanilla. Isso
    vale AO VIVO, tambem para janelas ja abertas. Erro conta como falha da skin (Skin.fail).
]]

require "ISUI/ISButton"
require "RZUI/Skin"
require "RZUI/Button"

local S = RZUI.Skin
local T = RZUI.T

RZUI.SkinButton = RZUI.Button:derive("RZUI_SkinButton")
local SB = RZUI.SkinButton

local function gate(self) return self.skinName or "dialogs" end

function SB:prerender()
    local name = gate(self)
    if S.active(name) then
        local ok, err = pcall(RZUI.Button.prerender, self)
        if ok then return end
        S.fail(name, err)
    end
    return ISButton.prerender(self)
end

function SB:render()
    local name = gate(self)
    if S.active(name) then
        local ok, err = pcall(RZUI.Button.render, self)
        if ok then return end
        S.fail(name, err)
    end
    return ISButton.render(self)
end

--- Veste um ISButton ja criado. kind: neutral | primary | danger | ghost. icon: nome de icone ou nil.
function RZUI.reskinButton(btn, skinName, kind, icon)
    if not btn then return end
    setmetatable(btn, SB)
    btn.skinName = skinName
    btn.kind = kind
    btn.iconName = icon
    btn.font = T.font.body
end

return SB
