--[[ RZUI/Icons.lua -------------------------------------------------------------------------

    Icones do kit: glifos planos brancos (16 e 24 px) tingidos pela cor do token na hora do
    desenho. Gerados por .claude/skills/refugioz-ui/scripts/gen_ui_icons.py.

    Uso:  RZUI.Icons.draw(ui, "wrench", x, y, 16, "label")
    Icone ausente (nome errado ou PNG faltando) = nada e desenhado e a funcao devolve false.
    Nunca erro: a interface so fica sem o desenho.

    Para um icone novo: funcao em gen_ui_icons.py + nome em `Icons.names` abaixo + rodar o script.
]]

require "RZUI/Tokens"
require "RZUI/Draw"

RZUI.Icons = RZUI.Icons or {}
local I = RZUI.Icons

-- Mantenha em sincronia com ICONS de gen_ui_icons.py (o teste offline confere).
I.names = {
    "close", "minus", "plus", "check", "info", "warning", "search", "filter", "sort", "refresh",
    "edit", "trash", "lock", "pin", "chevron_up", "chevron_down", "chevron_left", "chevron_right",
    "heart", "drop", "clock", "coin", "user", "users", "home", "map_pin", "wrench", "gear", "bell",
    "mail", "star", "star_o", "grip", "apps", "trophy", "car", "chat",
    "figure", "hanger", "shirt", "eye", "eye_off", "link", "unlink", "hand", "backpack", "swap",
    "engine", "battery", "tire", "fuel", "door", "window", "bulb", "seat", "trunk", "brake", "suspension", "exhaust",
    "gift", "calendar", "megaphone", "radio", "ticket",
    "shield", "thermometer", "skull", "hourglass", "scale", "dna", "scissors", "razor", "book", "axe",
    "run", "sword", "hammer", "crosshair", "leaf", "dumbbell", "tooth", "claw", "flame", "chart",
    "paw", "bottle", "egg", "milk", "wool", "male", "female",
}
I.sizes = { 16, 24 }

local PATH = "media/ui/RZUI/icons/"
local cache = {}

--- Textura do icone para o tamanho pedido (16 se size <= 16, senao 24), ou nil.
function I.get(name, size)
    local px = (size or 16) <= 16 and 16 or 24
    local key = name .. "_" .. px
    local t = cache[key]
    if t == nil then
        t = getTexture(PATH .. key .. ".png") or false
        cache[key] = t
    end
    return t or nil
end

--- Desenha o icone `name` em (x, y) com lado `size`, na cor do token. Devolve true se desenhou.
function I.draw(ui, name, x, y, size, color, alphaMul)
    local tex = I.get(name, size)
    if not tex then return false end
    -- Janela recolhida: o jogo esconde texto e retangulos do conteudo, mas nao texturas. Sem
    -- este corte os icones do corpo ficavam soltos na tela. Na barra de titulo seguem visiveis.
    if ui.isCollapsed and ui.titleBarHeight and (y < 0 or y + size > ui:titleBarHeight()) then
        return false
    end
    local a, r, g, b = RZUI.Draw.comps(color or "text", alphaMul)
    ui:drawTextureScaled(tex, x, y, size, size, a, r, g, b)
    return true
end

return I
