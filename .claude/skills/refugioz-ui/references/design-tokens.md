# Tokens de design — Refúgio Z

Fonte da verdade no código: `Contents/mods/RZ_UIKit/42/media/lua/client/RZUI/Tokens.lua`. Este arquivo explica o porquê; se divergir, o Lua manda.

## Cores (`RZUI.T.color`, formato r,g,b,a de 0 a 1)

| Token | r / g / b / a | Uso |
|---|---|---|
| `window` | 0.10 / 0.10 / 0.12 / 0.94 | corpo da janela |
| `title` | 0.15 / 0.15 / 0.17 / 0.98 | barra de título, aba inativa |
| `content` | 0.07 / 0.07 / 0.09 / 0.65 | área de conteúdo, listas |
| `card` | 0.13 / 0.13 / 0.15 / 0.96 | cartões, aba ativa |
| `hover` | 0.20 / 0.20 / 0.23 / 1 | hover, linha selecionada |
| `border` | 0.28 / 0.28 / 0.31 / 1 | contornos, divisores |
| `btn` / `btnHover` / `btnDown` | 0.19 / 0.25 / 0.14 (cinza) | botões (corpo sempre neutro) |
| `text` / `label` / `dim` | 0.94 / 0.72 / 0.50 | texto principal / rótulo / metadado |
| `gold` / `silver` / `bronze` | 1.00/0.84/0.30 · 0.82/0.82/0.86 · 0.80/0.55/0.32 | medalhas do pódio (só número de posição 1/2/3) |
| `rarityCommon` … `rarityLegendary` | 0.82/0.82/0.86 · 0.45/0.80/0.42 · 0.40/0.65/0.95 · 0.72/0.45/0.95 · 1.00/0.84/0.30 | raridade de item (Server Shop): só ponto/chip/contorno, sempre com o nome da raridade; o nome do item fica `text` |
| `accent` | 0.82 / 0.14 / 0.18 | **vermelho da marca, só detalhes** |
| `accentHot` | 0.95 / 0.28 / 0.26 | hover do detalhe, foco de joypad |
| `good` | 0.36 / 0.78 / 0.42 | ok, concluído, online, lucro |
| `warn` | 0.95 / 0.78 / 0.25 | atenção, cooldown, pendente, quase cheio |
| `bad` | 0.95 / 0.28 / 0.26 | erro, negado, perigo (sempre com ícone/texto) |

Como usar no desenho: `RZUI.Draw.fill(ui, x, y, w, h, "card", "card")` (cor por nome) ou `ui:drawRect(x, y, w, h, RZUI.T.rgba("card"))`.

## Regra do vermelho

Permitido: linha de 2 px sob o título; indicador de 2 px da aba ativa; barra de 3 px da linha selecionada; borda de foco; badge/ponto de notificação; contorno do botão primário; marca do servidor.
Proibido: preencher janela, título, botão, cartão, cabeçalho de tabela ou fundo de linha.
Meta: menos de ~5% dos pixels de uma janela.

**Pendência (decisão do dono):** `accent` e `bad` ficam próximos. Hoje `bad` é mais claro/alaranjado e vem sempre com ícone ou texto; avaliar se precisa de um tom realmente distinto.

## Verde e amarelo

Só para estado e nunca sozinhos (ícone ou texto junto), por contraste e daltonismo.
Exemplos: condição do veículo (verde → amarelo → vermelho), conectado/pronto (verde), cooldown/pendente (amarelo), peso perto do limite (amarelo).

## Fontes (`T.font`, altura em `T.fontH`)

| Papel | Fonte | Observação |
|---|---|---|
| `title` | `UIFont.Medium` | título de janela (Title/Large são grandes demais para barra de ~32 px) |
| `section` | `UIFont.Medium` | título de seção |
| `body` | `UIFont.Small` | corpo, rótulos, listas (padrão, ~80% dos textos) |
| `meta` | `UIFont.NewSmall` | metadados, contadores, timestamps |

Mesma função semântica = mesma fonte na janela inteira. Altura sempre de `T.fontH.*` (o jogador muda o tamanho da fonte).

## Espaço e forma

- Grade de 4 px; `T.space = { xs 4, sm 8, md 12, lg 16 }`.
- `T.pad` 12 (interno), `T.padWindow` 16 (conteúdo de janela), `T.rowPad` 8 (linha de lista = fonte + 8), `T.btnH` 28.
- `T.border` 1 px, `T.accentLine` 2 px, `T.accentBar` 3 px. As texturas de contorno foram geradas para 1 px: mudar `T.border` exige regenerar.
- `T.snap(n)` arredonda para múltiplo de 4 (alturas dependentes da fonte).

## Formas (`T.shape`)

| Forma | Raio | Cantos arredondados | Uso |
|---|---|---|---|
| `window` | 8 | todos | janela inteira, contorno |
| `top8` | 8 | topo | barra de título, **abas** |
| `bot8` | 8 | base | corpo sob a barra de título |
| `card` | 6 | todos | cartões, painéis internos |
| `btn` | 6 | todos | botões |
| `chip` | 4 | todos | chips de estado, swatches, linha selecionada |

Raios com textura: 4, 6, 8 (`T.radii`). Raio novo = rodar `gen_ui_textures.py` com o raio em `RADII` e acrescentar a `T.radii`.

## Camadas de fundo (no máximo 3–4)

1. Janela (`window` + título `title`)
2. Conteúdo/cartão (`card`, `content`)
3. Elemento (botão, chip, linha selecionada: `btn`, `hover`)

Nunca empilhar mais de 4 níveis; achatar a hierarquia.

## Por que as texturas são máscaras brancas

Cada PNG de canto é branco com alfa. A cor vem do token na hora do desenho, então um único conjunto serve a qualquer tema e retematizar é editar `Tokens.lua`. Bordas retas e miolo são `drawRect`: sem textura, sem emendas e sem distorção.
