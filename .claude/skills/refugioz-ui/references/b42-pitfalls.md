# Armadilhas do Build 42 para UI (do que foi verificado)

Versão do jogo no PC do dono: 42.22.2.

## Arquivos e servidor
- O repo tem `.gitattributes` com `* -text`: **nada converte fim de linha**. Escreva Lua em LF.
- Servidor Linux diferencia maiúsculas: `require "RZUI/Tokens"` tem de bater **exatamente** com `RZUI/Tokens.lua`. Pastas de textura idem (`media/ui/RZUI/corners/...`).
- Tudo de UI é client-side (`media/lua/client`). Dados do servidor vêm pelos comandos do mod dono (`sendClientCommand` / `OnServerCommand`).
- `mod.info`: manter o arquivo na raiz do mod **e** em `42/` como os outros mods do repo.

## Desenho
- `ISUIElement:drawTextureScaled(tex, x, y, w, h, a, r, g, b)` tinge a textura por `r,g,b` e multiplica o alfa: por isso as texturas do kit são máscaras brancas.
- Não existe API de 9-slice no `ISUIElement` do vanilla 42.22 (nenhum `9Slice`/`NinePatch` em `media/lua/client/ISUI`). O kit usa 4 cantos + `drawRect`.
- `getTexture(path)` devolve nil se o arquivo não existe: sempre tratar nil (o kit cacheia `false`).
- Altura de fonte: `getTextManager():getFontHeight(UIFont.X)` (vale chamar no escopo do arquivo, como o vanilla faz). Não fixar pixels: o jogador muda o tamanho da fonte nas opções.
- Fundo translúcido: nunca desenhar duas camadas na mesma área (escurece). Por isso `D.fill` particiona em faixas sem sobreposição e `D.outline` evita dobrar o pixel da quina.
- Em `ISCollapsableWindow` com `drawFrame=false` o vanilla não desenha título nem borda, mas **mantém** botões (fechar, recolher, fixar, info) e o resize. O kit reposiciona os botões à direita.
- `ISCollapsableWindow:new` usa `self` como classe, então `RZUI.Window.new(self, ...)` funciona para janelas derivadas.
- `self.pin` do vanilla controla recolher-ao-sair-do-mouse; a janela nasce com `pin = true` (não recolhe).

## Convivência com outros mods de UI
- Nunca copiar arquivos vanilla de `media/lua/client/ISUI` para sobrescrever (último a carregar vence, em silêncio).
- Para skin de janela vanilla: guardar o método original, chamá-lo, depois pintar por cima; usar método de classe, não de instância, quando outros mods também fazem wrap (tooltips, menus).
- Janelas criadas uma vez no spawn (inventário, personagem): gravar cores a cada quadro se a skin puder ser ligada/desligada por opção.

## Achados no primeiro teste no jogo (2026-11-14)
- **Ícone fora do botão:** botões só de ícone menores que `ícone + 2×margem` (os da barra das janelas vanilla têm ~14 px) tinham o ícone empurrado para a margem lateral de 8 px, ou seja, **para fora** do botão. Corrigido em `Button.lua` (ícone centrado e encolhido para caber) e coberto por teste com a correção desligada falhando. **Lição:** teste de layout tem de usar as medidas REAIS do vanilla (aqui 14 px), não as do kit (22–28 px).
- **Janelas de outros mods de UI (ex.: DOTD Client QoL) interceptam as mesmas chamadas de desenho do inventário** (`drawRect` do corpo, textura da barra de título, `backgroundColor`). Com os dois ativos, a ordem de carga decide quem desenha; o resultado pode ser barra sem fundo ou tema misturado. Para avaliar o visual do kit, teste **sem** esses mods. Diagnóstico no console Lua (debug): `RZUI.Skin.status()` mostra, por skin, se a opção está ligada, se foi desativada por erro e quantas falhas houve.

## Lua
- Função aninhada **não enxerga o `...`** da externa (erro de compilação `cannot use '...' outside a vararg function`, que derrubaria o arquivo inteiro no carregamento). Passe `...` como argumento ou guarde em tabela.
- Arquivo sem BOM: o `Set-Content -Encoding utf8` do Windows PowerShell 5.1 **acrescenta BOM**. Para regravar arquivo use a ferramenta Write/Edit ou `[IO.File]::WriteAllText(p, t, (New-Object Text.UTF8Encoding($false)))`. O lint acusa (E004).
- Evite recursos de Lua 5.3+ (o jogo usa Kahlua ≈ 5.1): `goto`, `//`, `<const>`, `table.unpack` (use `unpack`), operadores de bits.

## Mod Options (PZAPI)
- `PZAPI.ModOptions:create(id, nome)` + `opts:addTickBox(id, nome, padrão, dica)`; o valor vivo é `opts:getOption(id):getValue()`. `Options:apply()` do vanilla é um método vazio e não há evento confiável de mudança: o kit lê o valor a cada uso e usa polling (~30 ticks) para `onToggled`.
- O PZAPI grava/lê `ModOptions.ini` por `id` da opção; mudar um `id` já publicado perde a escolha do jogador.

## Toasts e moodles
- A posição da coluna de moodles vem de `UIManager.getMoodleUI(0)` (pode ser nil; o kit usa `pcall`). **Não verificado no jogo.** Se o toast cobrir moodles, ajustar `rightInset()` em `Toast.lua`.

## Dependências existentes no repo
- `RankingZ` declara no `mod.info` que requer **NeatUI_Framework no cliente**. Migrar para o RZ_UIKit (Fase 5) remove essa dependência.

## Teste sem o jogo
- `scripts/test_kit_offline.py` roda o Lua do kit com `lupa` (Lua 5.5, o jogo usa Kahlua/5.1: evitar `goto`, `//`, `<const>`, inteiros de 64 bits) e confere a partição de pixels. Não cobre stencil, fonte real, joypad, split-screen nem escala de fonte.

## Janela recolhida (`isCollapsed`)
- `ISUIElement:drawRect` do jogo **retorna sem desenhar** quando `self.isCollapsed` (ISUIElement.lua). O vanilla só mostra a barra de título recolhida porque ela é uma textura (`drawTextureScaled`) e um `drawRectBorder`, que não têm esse corte. Trocar a textura por `drawRect` deixa a barra transparente ao recolher. As primitivas de `Draw.lua` desviam por `drawTextureScaled(nil, …)` dentro da barra de título (`solid`); desenho próprio com `self:drawRect` na barra de uma janela recolhida precisa do mesmo cuidado. As réplicas dos testes offline não reproduzem esse corte.
