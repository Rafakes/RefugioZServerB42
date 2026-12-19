# API do RZ_UIKit (Fase 0)

Tudo em `Contents/mods/RZ_UIKit/42/media/lua/client/RZUI/`. Todo arquivo se carrega com `require "RZUI/<Nome>"` (caixa exata). Só cliente.
Cores aceitam **nome de token** (`"card"`) ou tabela `{r,g,b,a}`.

## Tokens — `RZUI.T`

| Símbolo | Descrição |
|---|---|
| `T.color.<nome>` | tabela `{r,g,b,a}` (ver design-tokens.md) |
| `T.rgba(nome, alphaMul)` | devolve `a, r, g, b` na ordem do `drawRect`: `ui:drawRect(x,y,w,h, T.rgba("card"))` |
| `T.font.title/section/body/meta` | `UIFont.*` |
| `T.fontH.title/section/body/meta` | altura da fonte em px |
| `T.space.xs/sm/md/lg`, `T.pad`, `T.padWindow`, `T.rowPad`, `T.btnH` | espaçamentos |
| `T.border`, `T.accentLine`, `T.accentBar` | espessuras |
| `T.snap(n)` | arredonda para cima ao múltiplo de 4 |
| `T.radii`, `T.shape.<forma>` | raios com textura e formas |

## Texturas — `RZUI.Tex`

| Função | Descrição |
|---|---|
| `Tex.corner(kind, radius, pos)` | `kind` "f" (preenchimento) ou "o" (contorno), `pos` "tl/tr/bl/br". nil se o PNG não existir |
| `Tex.fitRadius(maxR)` | maior raio com textura que cabe em `maxR`, ou nil |

## Desenho — `RZUI.Draw` (`ui` = qualquer `ISUIElement`)

| Função | Descrição |
|---|---|
| `D.fill(ui, x, y, w, h, shape, color, alphaMul?)` | preenchimento arredondado; 3 faixas sem sobreposição |
| `D.outline(ui, x, y, w, h, shape, color, alphaMul?)` | contorno de 1 px |
| `D.panel(ui, x, y, w, h, shape, fillColor, borderColor?)` | fill + outline |
| `D.rect(ui, x, y, w, h, color, alphaMul?)` | retângulo reto (barras, divisores) |
| `D.accentLine(ui, x, y, w, color?)` | linha de 2 px vermelha (detalhe) |
| `D.text(ui, str, x, y, colorName?, fontName?, align?, alphaMul?)` | `align`: "left" / "center" / "right" |
| `D.textW(str, fontName?)` | largura em px |
| `D.truncate(str, maxW, fontName?)` | corta com "..." para caber; não parte caractere UTF-8. **Use antes de texto em coluna fixa** |
| `D.comps(color, alphaMul?)` | `a, r, g, b` de um token/tabela |

Degradação: elemento menor que 2×raio encolhe o raio; sem textura desenha reto. Nunca dá erro.

## Janela — `RZUI.Window` (deriva de `ISCollapsableWindow`)

```lua
MinhaJanela = RZUI.Window:derive("MinhaJanela")
function MinhaJanela:new(x, y) return RZUI.Window.new(self, x, y, 480, 320, "Título") end
```

- `W:new(x, y, w, h, title)`: `resizable=false`, `drawFrame=false`, `background=false` (a moldura é do kit).
- `W:titleBarHeight()`: `snap(fontH.title + 12)`.
- `W:contentRect()` → `x, y, w, h` úteis dentro do corpo (padding `T.padWindow`).
- `o.titleIcon = "trophy"` (no `new`): ícone do kit antes do título, na cor do texto.
- `prerender` desenha corpo, barra de título, linha vermelha, título; `render` desenha o contorno. Ao sobrescrever, **chame o do kit primeiro**: `RZUI.Window.prerender(self)`.
- Botões fechar/recolher ficam à direita, quadrados, na barra.
- Debug: `RZUI.openDemo()` ou F8 (modo debug).

## Botão — `RZUI.Button` (deriva de `ISButton`)

```lua
local b = RZUI.Button:new(x, y, 112, RZUI.T.btnH, getText("UI_X_Salvar"), self, self.onSave,
                          { kind = "primary", icon = "check" })
self:addChild(b)
```
- `kind`: `neutral` (padrão) · `primary` (contorno vermelho; um por tela) · `danger` (contorno e texto `bad`) · `ghost` (sem corpo; aparece no hover; ótimo para botão só de ícone).
- Clique, som, tooltip (`b.tooltip = ...`), `setEnable(false)`, `setRepeatWhilePressed` e joypad são os do `ISButton`. Só o desenho é do kit; corpo sempre neutro.
- Título é truncado com "..." se não couber. `b:setKind(k)`, `b:setIcon(nome)`. Botão só de ícone: título `""`.
- **Largura pelo texto:** `RZUI.Button.fitWidth(titulo, icone)` dá a largura que mostra o título inteiro na fonte atual do jogador. Use em barras de botões cujo texto muda com o idioma (em inglês e com fonte grande um botão de largura fixa corta o texto).

## Abas — `RZUI.TabBar` (deriva de `ISPanel`, altura `T.btnH`)

```lua
local tabs = RZUI.TabBar:new(cx, cy, cw)
tabs:setTabs({ { id = "geral", label = getText("UI_X_Geral"), icon = "home" },
               { id = "alertas", label = getText("UI_X_Alertas"), icon = "bell", badge = 3 } })
tabs:setOnChange(self, function(self, id, tab) ... end)
tabs:setActive("geral")        -- setActive(id, true) = sem disparar onChange
self:addChild(tabs)
```
Só o topo é arredondado; aba ativa = cor `card` + indicador vermelho de 2 px; **ponha um cartão `card` logo abaixo da barra**. `badge > 0` desenha selo vermelho (99+ acima de 99). Larguras se ajustam; em barra estreita as abas encolhem e o rótulo é truncado. `tabs:setBadge(id, n)`. **Modo compacto** (muitas abas): `tabs:setCompact(true)` — aba inativa com ícone mostra só o ícone (rótulo vira dica `ISToolTip` no hover), a ativa mostra ícone + rótulo (usado no RankingZ, 7 abas em 430 px).

## Lista virtual — `RZUI.List` (deriva de `ISPanel`)

```lua
local list = RZUI.List:new(x, y, w, h)
list:setItems({ { label = "Fulano", icon = "user", right = "1200 pts" }, ... })
list:setOnSelect(self, function(self, item, index) ... end)
list:setOnDoubleClick(self, fn)
list:setRowRenderer(function(list, item, index, x, y, w, h, selected, hover) ... end)  -- opcional
list:setEmptyText(getText("UI_X_Vazio"))
list:setEmptyArt("emblems/carta")   -- opcional: ilustracao de RZUI.Art acima do texto (some se a lista for baixa)
self:addChild(list)
```
Só as linhas visíveis são desenhadas (`list.visibleCount`). Seleção = barra vermelha de 3 px + elevação neutra; hover; barra de rolagem fina (arrastar, clicar na trilha); roda do mouse; clique duplo. `setSelectable(false)` = lista só de leitura (ranking): clique não seleciona e não há hover; a barra de rolagem continua. `getSelected()`, `setSelected(i, silent)`, `scrollToIndex(i)`, `setScroll(px)`, `setItems(items, keepScroll)`, `setBackground("card")`. Sem navegação por teclado/joypad nesta versão. Para tabelas com colunas use `setRowRenderer`.

## Ícones — `RZUI.Icons`

`I.draw(ui, nome, x, y, tamanho, cor?, alphaMul?)` → true se desenhou. `I.names` lista os 34 nomes (ver `icons.md`). Tamanho ≤ 16 usa o PNG de 16, acima usa o de 24 (escalado ao `tamanho`).

## Toast — `RZUI.Toast`

`RZUI.Toast.show(texto, kind?, segundos?)` — kinds `info` · `good` · `warn` · `bad`; padrão 5 s; empilha até 5 no canto superior direito (à esquerda da coluna de moodles quando existir); fade; clique fecha; quebra de linha automática (até 4 linhas). Respeita a opção "toasts".

## Opções — `RZUI.Options` (Mod Options)

```lua
RZUI.Options.register("skin_inventory", true, "UI_RZUI_Opt_skin_inventory", "UI_RZUI_Opt_skin_inventory_tip")
if RZUI.Options.enabled("skin_inventory") then ... end        -- valor VIVO, sem cache
RZUI.Options.onToggled("skin_inventory", function(on) ... end) -- polling leve (~30 ticks)
```
Cada mod registra suas chaves (as traduções ficam no mod dono). O kit registra `toasts`.

## Barra de ícones do HUD — `RZUI.HudDock`

```lua
if RZUI.HudDock and RZUI.HudDock.enabled() then          -- opção "hud_dock" (Mod Options), lida ao criar
    RZUI.HudDock.register({
        id = "meumod", order = 50,                          -- grupo "main" (padrão) ou group = "events"
        texture = "media/ui/MeuMod/Icone.png", inset = 0.12, -- ou icon = "trophy"; texture pode ser função
        tooltip = "Meu mod",                                 -- string ou função ("linha 1\nlinha 2")
        onClick = function() MeuMod.toggle() end,
        visible = function() return true end,                -- opcional
        badge = function() return n, "accent" end,           -- opcional: accent | warn | bad
        attention = function() return true end,              -- opcional: ponto vermelho
        progress = function() return 0.6, "gold" end,        -- opcional: barrinha no botão
        border = function() return "gold" end,               -- opcional: contorno de estado
    })
else
    -- botão solto antigo (reserva)
end
```
Botões de 36 px com 4 px de espaço; uma alça arrasta a barra toda (posição, minimizada e vertical/horizontal em `getModData().RZUI_HudDock`); a seta minimiza num botão `apps` com a soma dos selos e a pior cor. `getItemRect(id)` dá o botão na tela (nil oculto/minimizado); `unregister(id)`, `setCollapsed(b)`, `summary()`. Callback com erro é ignorado e avisado uma vez no console.

## Ainda não existe (próximas fases)

`Grid` virtual, `Field` (campo de texto, combo, tickbox, slider), `Card`, `Badge` avulso, `Tooltip`, `Progress`, skins das janelas vanilla. Até lá, desenhe com `Draw` e tokens como faz `Demo.lua`.
