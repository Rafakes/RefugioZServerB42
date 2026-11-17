--[[ RZUI/Tokens.lua -------------------------------------------------------------------------

    UNICA fonte da verdade do visual do servidor: cores, fontes, espacamento, raios.
    Nenhum outro arquivo de UI do Refugio Z deve ter numero de cor, fonte ou espacamento literal.

    REGRA DO VERMELHO: `accent` so em DETALHES (linha sob o titulo, indicador de aba, barra da
    linha selecionada, borda de foco, badge). Nunca como preenchimento de janela, titulo, botao
    ou cartao. Verde e amarelo (`good`, `warn`) so como estado e sempre junto de icone ou texto.

    Cores sao tabelas {r,g,b,a} de 0 a 1. Use RZUI.T.rgba(nome, alfaMultiplicador) para desenhar.
    Documentacao: .claude/skills/refugioz-ui/references/design-tokens.md
]]

RZUI = RZUI or {}
RZUI.T = RZUI.T or {}
local T = RZUI.T

-- Cores ------------------------------------------------------------------------------------------

T.color = {
    -- superficies (base neutra escura, levemente fria, translucida)
    window    = { r = 0.10, g = 0.10, b = 0.12, a = 0.94 },
    title     = { r = 0.15, g = 0.15, b = 0.17, a = 0.98 },
    content   = { r = 0.07, g = 0.07, b = 0.09, a = 0.65 },
    card      = { r = 0.13, g = 0.13, b = 0.15, a = 0.96 },
    hover     = { r = 0.20, g = 0.20, b = 0.23, a = 1.00 },
    border    = { r = 0.28, g = 0.28, b = 0.31, a = 1.00 },

    -- botoes (corpo neutro; o vermelho do botao primario e so o contorno)
    btn       = { r = 0.19, g = 0.19, b = 0.21, a = 1.00 },
    btnHover  = { r = 0.25, g = 0.25, b = 0.28, a = 1.00 },
    btnDown   = { r = 0.14, g = 0.14, b = 0.16, a = 1.00 },

    -- texto
    text      = { r = 0.94, g = 0.94, b = 0.95, a = 1.00 },
    label     = { r = 0.72, g = 0.72, b = 0.75, a = 1.00 },
    dim       = { r = 0.50, g = 0.50, b = 0.54, a = 1.00 },

    -- detalhe da marca (vermelho): SO em detalhes
    accent    = { r = 0.82, g = 0.14, b = 0.18, a = 1.00 },
    accentHot = { r = 0.95, g = 0.28, b = 0.26, a = 1.00 },

    -- medalhas de podio (ranking): so para numero de posicao 1 / 2 / 3
    gold      = { r = 1.00, g = 0.84, b = 0.30, a = 1.00 },
    silver    = { r = 0.82, g = 0.82, b = 0.86, a = 1.00 },
    bronze    = { r = 0.80, g = 0.55, b = 0.32, a = 1.00 },

    -- raridade de item (loja, recompensas): so em ponto/chip/contorno, SEMPRE junto do nome da
    -- raridade; nunca no nome do item nem em preenchimento. Lendario = gold, Raro = info.
    rarityCommon    = { r = 0.82, g = 0.82, b = 0.86, a = 1.00 },
    rarityUncommon  = { r = 0.45, g = 0.80, b = 0.42, a = 1.00 },
    rarityRare      = { r = 0.40, g = 0.65, b = 0.95, a = 1.00 },
    rarityEpic      = { r = 0.72, g = 0.45, b = 0.95, a = 1.00 },
    rarityLegendary = { r = 1.00, g = 0.84, b = 0.30, a = 1.00 },

    -- informativo (barra de confianca etc.): nao e estado bom/ruim, so uma serie neutra azulada
    info      = { r = 0.40, g = 0.65, b = 0.95, a = 1.00 },

    -- estado (sempre com icone ou texto)
    good      = { r = 0.36, g = 0.78, b = 0.42, a = 1.00 },
    warn      = { r = 0.95, g = 0.78, b = 0.25, a = 1.00 },
    bad       = { r = 0.95, g = 0.28, b = 0.26, a = 1.00 },
}

--- Componentes r,g,b,a de uma cor do token, com o alfa multiplicado por `alphaMul` (padrao 1).
--- Uso: ui:drawRect(x, y, w, h, RZUI.T.rgba("card"))
function T.rgba(name, alphaMul)
    local c = T.color[name]
    if not c then c = T.color.text end
    return (c.a * (alphaMul or 1)), c.r, c.g, c.b
end

-- Fontes -----------------------------------------------------------------------------------------
-- Titulo de janela usa Medium (UIFont.Title/Large sao grandes demais para uma barra de ~32 px).

T.font = {
    title   = UIFont.Medium,
    section = UIFont.Medium,
    body    = UIFont.Small,
    meta    = UIFont.NewSmall,
}

local tm = getTextManager()
T.fontH = {
    title   = tm:getFontHeight(T.font.title),
    section = tm:getFontHeight(T.font.section),
    body    = tm:getFontHeight(T.font.body),
    meta    = tm:getFontHeight(T.font.meta),
}

-- Espacamento e forma ----------------------------------------------------------------------------
-- Grade de 4 px. Para alturas que dependem da fonte use T.snap().

T.space = { xs = 4, sm = 8, md = 12, lg = 16 }
T.pad = 12            -- padding interno padrao
T.padWindow = 16      -- padding do conteudo de uma janela
T.rowPad = 8          -- altura de linha de lista = fonte + rowPad
T.btnH = 28
T.border = 1          -- espessura do contorno (as texturas de canto *_o_* foram geradas para 1 px)
T.accentLine = 2      -- linha de destaque sob o titulo
T.accentBar = 3       -- barra da linha selecionada

--- Arredonda para cima ao multiplo de 4.
function T.snap(n)
    return math.ceil(n / 4) * 4
end

-- Raios com textura de canto gerada (gen_ui_textures.py -> RADII). Manter em sincronia.
T.radii = { 4, 6, 8 }

-- Formas: raio desejado e quais cantos sao arredondados. As abas usam top8 (so o topo).
T.shape = {
    window = { r = 8, tl = true, tr = true,  bl = true,  br = true  },
    top8   = { r = 8, tl = true, tr = true,  bl = false, br = false },
    bot8   = { r = 8, tl = false, tr = false, bl = true,  br = true  },
    card   = { r = 6, tl = true, tr = true,  bl = true,  br = true  },
    btn    = { r = 6, tl = true, tr = true,  bl = true,  br = true  },
    chip   = { r = 4, tl = true, tr = true,  bl = true,  br = true  },
}

return T
