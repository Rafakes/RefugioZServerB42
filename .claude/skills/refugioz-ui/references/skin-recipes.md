# Receitas de skin (vestir janelas vanilla)

Código: `RZUI/Skin.lua` (infra) e `RZUI/Skin/*.lua` (uma skin por arquivo). Regra de ouro: **vestir, nunca substituir arquivo do jogo**.

## As 4 regras da infra
1. **Wrap, não cópia.** `RZUI.Skin.wrap(nome, Classe, "metodo", function(orig, self, ...) ... end)` guarda o método atual (inclusive wraps de outros mods) e o chama. Outro mod que sobrescreva o arquivo inteiro anula a skin; um que faça wrap convive.
2. **Sobreposição temporária.** `RZUI.Skin.with(nome, self, { drawRect = ..., drawTextureScaled = ... }, orig, self, ...)` instala funções de desenho **na instância** só durante a chamada do vanilla e as remove ao fim (mesmo com erro). Nada persiste: toda skin pode ser desligada ao vivo.
3. **Opção.** `RZUI.Skin.define("nome", labelKey, tipKey)` cria a caixa `skin_<nome>` em Mod Options (padrão ligada). Desligada, o wrapper chama o original direto: visual vanilla idêntico.
4. **Guard.** Erro dentro de um override cai para o método vanilla daquela chamada e conta falha; erro antes de chamar o original roda o vanilla; **3 falhas desativam a skin na sessão** (log `[RZUI] skin 'x' DESATIVADA...` no `console.txt`). Erro nascido dentro do próprio vanilla é repassado intacto e não conta contra a skin.

## Receita: reconhecer a chamada e trocar
O vanilla pinta com chamadas conhecidas (`self:drawRect(0, 0, w, h, bg.a, bg.r, bg.g, bg.b)`). O override recebe os mesmos argumentos e decide:

```lua
RZUI.Skin.wrap("inventory", ISInventoryPage, "prerender", function(orig, self, ...)
    local baseRect = self.drawRect                      -- o que o vanilla chamaria
    return RZUI.Skin.with("inventory", self, {
        drawRect = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and y == 0 and w == s:getWidth() and RZUI.Skin.sameColor(s.backgroundColor, a, r, g, b) then
                RZUI.Draw.fill(s, x, y, w, h, "top8", "window")   -- troca
                return
            end
            return baseRect(s, x, y, w, h, a, r, g, b)            -- não reconheceu: vanilla
        end,
    }, orig, self, ...)
end)
```
- Identifique por **coordenadas + cor literal** (`S.isRGBA(a,r,g,b, 0.20, 1,1,1)`, `S.sameColor(tabela, ...)`). Nunca por ordem de chamada.
- **Não reconheceu = vanilla.** Se uma versão nova do jogo mudar a constante, só aquela chamada volta ao vanilla (visual pela metade, sem erro). Por isso existe `scripts/check_vanilla_skins.py`.
- Texturas fixas do vanilla (ex.: `Panel_TitleBar.png`) não são recoloríveis: reconheça `tex == self.titlebarbkg` e desenhe o equivalente do kit.
- Elementos que desenham fora do scroll usam `drawRectBorderStatic`: pinte com `RZUI.Draw.outline(RZUI.Draw.static(s), ...)`.
- Bordas retas sobrepostas por filhos quadrados (painel de itens, barra de status) limitam o arredondamento: arredonde só o que nada cobre (`top8`).

## ARMADILHA: `...` em função aninhada
Em Lua uma função aninhada **não enxerga** o `...` da função externa (erro de compilação: `cannot use '...' outside a vararg function`). Por isso `S.with` recebe `orig, self, ...` como argumentos extras; **não** escreva `S.with(..., function() return orig(self, ...) end)`.

## Botões vestidos
`RZUI.SkinButton` (em `Skin/Dialogs.lua`) é um `RZUI.Button` que cai no desenho do `ISButton` vanilla se a skin estiver desligada ou o desenho do kit falhar. Para vestir um botão já criado: `setmetatable(btn, RZUI.SkinButton); btn.kind = "primary"`. Continua sendo o mesmo botão (clique, joypad, campos como `internal`).

## Skins existentes
| Opção | Alvo | O que troca | Limites |
|---|---|---|---|
| `skin_inventory` | `ISInventoryPage` prerender/render, `ISInventoryPane` renderdetails | corpo, barra de título + linha vermelha, coluna de mochilas, contornos, barra de status; linhas (selecionada = hover + barra vermelha 3 px, hover, fundo, alternada, progresso) | base da janela reta; sem skin do modo "ícones"; calor, "não pode soltar" e destaque piscante seguem vanilla |
| `skin_menu` | `ISContextMenu` render | corpo arredondado, faixa de ícones, linha sob o mouse (+ barra vermelha), separador, contorno, rolagem | sem ícones nos verbos (faltam ícones novos) |
| `skin_tooltip` | `ISToolTipInv` e `ISToolTip` render | só a caixa (arredondada, raio 4) | conteúdo é Java / texto rico; mods que desenham a própria caixa não são trocados |
| `skin_dialogs` | `ISModalDialog` initialise/prerender, `ISPostDeathUI` createChildren | corpo, linha vermelha, botões (Sim/OK primários, Não neutro; Renascer primário) | vale para diálogos criados com a skin ligada; texto e faixa preta da tela de morte seguem vanilla |

| `skin_windows` | `ISCollapsableWindow` prerender/render, `ISTabPanel` render | **moldura de TODA janela derivada** (personagem com as 5 abas, mecânica de veículo, construção, crafting, fogueira e outras, inclusive de mods) + abas (topo arredondado, ativa = `card` + indicador vermelho, hover) | base reta; botões fechar/recolher mantêm ícones vanilla; conteúdo das abas (habilidades, saúde, roupas, proteção) segue vanilla; janela que não quer o tema deve usar `drawFrame = false` |
| `skin_lists` | `ISVehicleMechanics:doDrawItem`, `ISHealthBodyPartListBox:doDrawItem` | linha selecionada (`hover` + barra vermelha), hover, contorno de parte selecionada | só essas duas listas; o resto do conteúdo das janelas segue vanilla |

| `skin_panels` | `prerender` de ~50 classes de painel (lista `PANELS` em `Skin/Panels.lua`): usuário, facção, safehouse, comércio, tickets, admin, diálogos de relógio/bomba/sono, `ISTextBox`, `ISModalRichText`, diário, símbolos do mapa, mídia, MP do menu; `ISMiniMapOuter` e `ISMiniMapTitleBar` | o par **corpo (0,0,w,h) + contorno** do elemento inteiro (inclusive as variantes `Static` de `ISPanel:prerender`) e a **textura da barra de título** (vira `title` + linha vermelha) | só o par e a textura de título; texto, botões e listas internas seguem vanilla; minimapa = moldura reta, sem skin do conteúdo do mapa |

| `skin_mechanics` | `ISVehicleMechanics` getConditionRGB / initParts / createChildren / doDrawItem / render / prerender / update | paleta de condição do kit (tinge carro, lista, estado geral); cartão do carro arredondado + barra do estado geral; ícone por categoria e por peça, barra + % no lugar de " (NN%)", "Faltando" com alerta; barra de progresso arredondada; **faixa de ações** nova sob as listas (peça selecionada + botões com ícone, montados a partir do `doPartContextMenu` do jogo) | sem joypad na faixa; a faixa usa o menu de clique direito do jogador (só monta com nenhum menu aberto); sem abas por carro/planejador; altura das linhas e largura da janela não voltam ao vanilla até reabrir a janela |

| `skin_character` | `ISTabPanel` render (só abas das 5 views do personagem), `ISCharacterScreen` create/prerender/render, `ISCharacterInfo` render, `ISSkillProgressBar` renderPerkRect, `ISHealthPanel` createChildren/render, `ISCharacterProtection` render, `ISClothingInsPanel` createChildren/prerender/render | abas compactas (ícone; ativa e sob o mouse com nome); Informações: retrato com `backgrounds/retrato`, ícones nos rótulos (coluna aberta com `xOffset` + 22 só durante o quadro), linha vermelha sob o nome, botões do kit (largura cabe o texto), arma/zumbis/tempo viram cartões (altura aplicada depois do vanilla); Habilidades: faixa + ícone por categoria, divisor, setas, níveis (cor do vanilla identifica o estado); Saúde: coração + barra de vida, dica; Proteção: coluna de mordida + 18 px (via `maxLabelWidth` só no quadro), arranhão deslocado, zebra, cores de estado; Temperatura: quadro (fundo no prerender), ícones nos títulos, linha de seleção dourada, botão | larguras de aba persistem entre quadros (o clique usa as mesmas); um restaurador SEMPRE ativo devolve as originais com a skin desligada; diagrama do corpo, lista de ferimentos, barras de gradiente e visão avançada seguem vanilla; categorias desconhecidas (mods) ganham `star` |

Botões da barra (`skin_windows`): fechar / info / fixar / recolher viram `RZUI.SkinButton` "ghost" com os ícones `close`, `info`, `pin`, `chevron_up`. Caixa de texto: Ok primário / Cancelar neutro (`skin_dialogs`).

**ARMADILHA `ISCollapsableWindowJoypad`:** ela **copia** os campos de `ISCollapsableWindow` no carregamento (`for k,v in pairs(ISCollapsableWindow)`), guardando as funções ORIGINAIS. Diário, simbolos do mapa, maquiagem, gancho de açougue, galinheiro, mídia e opções do minimapa herdam dela e não passariam pelo wrap da base. Por isso `Windows.lua` embrulha a cópia também (e pula se ela já for a nossa função). **Regra geral:** antes de fazer wrap numa classe, procure `for k,v in pairs(` e atribuições `x.metodo = Classe.metodo` que copiem o método.

**Wrap em método herdado:** `S.wrap(nome, ISUserPanelUI, "prerender", ...)` funciona mesmo quando `prerender` vem de `ISPanel`: lê o método herdado e grava o wrapper só na classe derivada, sem afetar `ISPanel`.

| `skin_search` | `ISInventoryPage` createChildren/update, `ISInventoryPane` refreshContainer/lootAll/transferAll | **barra de busca** (`ISTextEntryBox` com dica e botão de limpar) sob a barra de título de TODO inventário e loot; filtra por nome ou categoria, sem acento, vários termos = todos; "Transferir tudo"/"Pegar tudo" agem só nos itens que casam quando há busca | não é skin (adiciona UI): painel desce a altura da caixa (o vanilla recalcula y/altura todo quadro, então o wrap de `update` desfaz antes e reaplica depois); sem joypad; só filtra o que é DESENHADO (não mexe em `inventory:getItems()`); `lootAll`/`transferAll` filtrados são **cópia fiel** da lógica vanilla (conferida por `check_vanilla_skins.py`) |

**Efeito colateral intencional:** `skin_windows` veste também as janelas dos mods do servidor que usam `ISCollapsableWindow` com moldura vanilla (RankingZ, ZonesRefugioZ…). Isso já é o padrão; quem não quiser coloca `drawFrame = false` e desenha a própria moldura (como `RZUI.Window`).

**Instâncias que copiam o método:** a mecânica faz `self.listbox.doDrawItem = ISVehicleMechanics.doDrawItem` ao criar a janela. O wrap tem de existir **antes** disso (nosso arquivo carrega no início do jogo, antes de qualquer janela existir). Se um mod criar a janela antes, ela usa o método vanilla sem skin.

## Ainda sem skin
Chat (já existe `RefugioZChat`, migrar na Fase 5), hotbar, barra de moodles/status (é Java), conteúdo do mapa e mapa-mundi, diagrama do corpo e lista de ferimentos da saúde (motor/Java), barras de gradiente e visão avançada da temperatura, listas de crafting/construção, janelas de fluidos (`ISFluidInfoUI`/`ISFluidTransferUI`: desenho próprio), ícones nos verbos do menu, painéis com moldura que não segue o par corpo+contorno.

## Como adicionar uma skin
1. Ler o vanilla em `media/lua/client/ISUI/` (jogo instalado) e anotar as chamadas de desenho do método (grep `drawRect|drawTexture|drawRectBorder`).
2. Criar `RZUI/Skin/Nome.lua` com `require` do módulo vanilla, `S.define`, `S.wrap`/`S.with`.
3. Acrescentar as constantes reconhecidas em `check_vanilla_skins.py` (`CHECKS`) e rodar: precisa dar `OK` em tudo.
4. Acrescentar a replica do método (mesmas chamadas) em `test_skins_offline.py` e o caso no cenário; rodar: desligada = vanilla idêntico, ligada = trocas esperadas, erro forçado = cai no vanilla.
5. Textos de opção em `Translate/PTBR` e `EN` (`UI_RZUI_Opt_skin_nome` e `_tip`).
6. Testar no jogo (única verificação real): ligar/desligar em Mod Options, fonte pequena e grande, `console.txt` sem erro.
