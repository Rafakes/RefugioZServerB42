--[[ RZUI/Opacity.lua -------------------------------------------------------------------------

    TRANSPARENCIA do fundo por regiao da interface, escolhida pelo jogador na aba Mods (secao
    "Refugio Z - Transparencia"): um controle deslizante por regiao, de 0 (fundo sem transparencia; padrao P.DEFAULT)
    ate P.MAX (%), em passos de P.STEP.

        local f = RZUI.Opacity.mul("inventory")       -- 1 = padrao ... 0.1 = 90% transparente
        D.fill(ui, x, y, w, h, "top8", "window", f)   -- multiplica o alfa da SUPERFICIE

    O QUE MUDA: so superficies (corpo da janela, barra de titulo, coluna de mochilas, fundo das linhas,
    cabecalho, faixas). Texto, icones, contornos, a linha vermelha, a linha selecionada / sob o mouse e
    as cores de estado NAO mudam: continuam legiveis com qualquer valor.

    Le o valor vivo a cada chamada (sem cache): muda assim que o jogador clica em Aplicar.
    Vale onde a skin da regiao esta ligada (skin desligada = desenho vanilla, sem transparencia).

    NOVA REGIAO: acrescente o nome em P.REGIONS (a ordem e a da aba Mods), a chave de traducao
    UI_RZUI_Opt_opacity_<regiao> (PTBR e EN) e passe RZUI.Opacity.mul("<regiao>") nas superficies.
]]

require "RZUI/Options"

RZUI.Opacity = RZUI.Opacity or {}
local P = RZUI.Opacity

P.MAX = 90      -- teto: o fundo nunca some de todo (texto direto sobre o mundo fica ilegivel); excecoes em P.LIMITS
P.STEP = 5
P.DEFAULT = 5   -- padrao de todas as regioes (%): um leve toque de transparencia ja de saida

-- inventory: inventario, loot, painel de equipamento e guarda-roupa
-- windows:   moldura e abas das janelas do jogo (ISCollapsableWindow / ISTabPanel)
-- panels:    paineis com moldura propria (usuario, faccao, safehouse, admin, minimapa...)
-- kit:       janelas do proprio servidor (RZUI.Window: eventos, ranking, missoes...)
-- sidebar:   fundo dos botoes da barra lateral do jogo (Skin/Sidebar.lua)
P.REGIONS = { "inventory", "windows", "panels", "menu", "tooltip", "dialogs", "kit", "sidebar" }

-- Regioes com faixa propria. A barra lateral pode sumir de todo (100%): os icones do jogo ja se leem
-- sozinhos sobre o mundo (o vanilla nao tem fundo) e o contorno continua marcando cada botao.
P.LIMITS = {
    sidebar = { max = 100, default = 60 },
}

--- Teto e padrao (%) da regiao.
function P.limits(region)
    local l = P.LIMITS[region]
    return (l and l.max) or P.MAX, (l and l.default) or P.DEFAULT
end

local function key(region) return "opacity_" .. region end

for _, region in ipairs(P.REGIONS) do
    local max, default = P.limits(region)
    RZUI.Options.registerSlider(key(region), default, 0, max, P.STEP, "UI_RZUI_Opt_opacity_" .. region)
end

--- Transparencia escolhida para a regiao, em % (0..P.MAX).
function P.percent(region)
    return tonumber(RZUI.Options.value(key(region))) or 0
end

--- Multiplicador de alfa das superficies da regiao: 1 = padrao; 1 - teto/100 no maximo.
function P.mul(region)
    local t = P.percent(region)
    if t <= 0 then return 1 end
    local max = P.limits(region)
    if t > max then t = max end
    return 1 - t / 100
end

return P
