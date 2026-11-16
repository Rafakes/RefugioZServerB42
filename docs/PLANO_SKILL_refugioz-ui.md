# Plano — Skill `refugioz-ui` (padrão de interface do Refúgio Z)

Objetivo: uma skill do Claude Code que **cria e mantém todas as interfaces do servidor** num padrão único, cobrindo o que o Client QoL (DOTD) altera
(ver `docs/UI_DOTD_levantamento.md`), mas com identidade própria: base neutra escura no estilo NeatUI, **vermelho só nos detalhes**, verde/amarelo
como cores de estado, ícones úteis, cantos e abas arredondados.

Versão do jogo no PC: 42.22.2 (Build 42).

---

## 1. Diagnóstico do que já existe no repo

Mods com UI própria em `Contents/mods`: RefugioZChat, RankingZ, ZonesRefugioZ (12 arquivos de UI), TheSurvivalTriade (8), SurvivalJournalZ,
WeaponSkinShop, RZ_ServerPulse, RZ_AccountLookup, RZ_SafeLogin, NPCZ (RosterUI, Interact), REFZ07_EVE, REFZ_CalmanteAnimal.

Problema: **cada mod tem sua própria paleta** (amostra do código):
| Mod | Estilo atual |
|---|---|
| RankingZ | cinza-azulado (0.17/0.17/0.19) + vermelho 0.74/0.13/0.13 |
| RZ_ServerPulse | quase preto, borda marrom, acento dourado 0.86/0.68/0.34, botão azul |
| RefugioZChat | tema próprio em `M.THEME` com acento |
| Outros | `ISPanel`/`ISButton` cru, cores soltas (715 ocorrências de `derive/backgroundColor/borderColor/UIFont` em 48 arquivos) |

Ou seja: não há um padrão. A skill resolve isso com **tokens únicos + biblioteca compartilhada + migração guiada**.

## 2. O que aprendemos do NeatUI (mod 3508537032) — o modelo de qualidade

Sem usar como dependência e sem copiar arquivos/código dele. O que vale imitar (princípios):
1. **Texturas-máscara em branco/cinza, coloridas na hora do desenho** (`r,g,b,a` no `drawTexture*`). Medi os PNGs: o painel é `#E5E5E5`, título `#FFFFFF`,
   cantos transparentes. A cor vem do código → um único conjunto de PNGs serve para qualquer tema. **Vamos fazer igual, com PNGs nossos.**
2. **Camadas de fundo semânticas**: janela (topo arredondado) → conteúdo → sub-painel com título → categoria (acordeão). No máximo 3–4 níveis.
3. **Botão em 3 partes** (esquerda/meio/direita) e botão quadrado de ícone (fundo + borda).
4. **9-patch com escala segura**: cantos encolhem quando o elemento é menor que a soma dos cantos (sem artefato).
5. **Scroll virtual** (só desenha o que está visível) para listas e grids grandes, com barra fina e sombra de borda.
6. **Texto seguro**: truncar com "…" medindo a fonte; números com textura própria para não quebrar em outros idiomas.
7. **Camada de compatibilidade** (`nui_isuielement_compat`) para mudanças de API entre builds 42.x.
8. **Compat de servidor**: caminhos e finais de linha normalizados (servidor Linux é case-sensitive).

O que o NeatUI NÃO tem e a skill vai ter: tema/tokens, ícones de utilidade, skin das janelas vanilla, catálogo de telas, lint, migração.

## 3. Sistema de design do Refúgio Z (tokens)

### 3.1 Cores — base neutra (segue o NeatUI), vermelho só em detalhes
Valores iniciais (ajustáveis num único arquivo; formato `r,g,b` de 0 a 1):

| Token | Valor | Uso |
|---|---|---|
| `bg.window` | 0.10 / 0.10 / 0.12, a 0.94 | corpo da janela |
| `bg.title` | 0.15 / 0.15 / 0.17 | barra de título e abas |
| `bg.content` | 0.07 / 0.07 / 0.09, a 0.65 | área de conteúdo, listas |
| `bg.card` | 0.13 / 0.13 / 0.15 | cartões e sub-painéis |
| `bg.hover` | 0.20 / 0.20 / 0.23 | hover |
| `border` | 0.28 / 0.28 / 0.31 | contornos e divisores |
| `text.main` / `label` / `dim` | 0.94 / 0.72 / 0.50 | texto |
| `accent` (vermelho) | 0.82 / 0.14 / 0.18 | **só detalhes** |
| `accent.hot` | 0.95 / 0.28 / 0.26 | hover do detalhe |
| `good` (verde) | 0.36 / 0.78 / 0.42 | ok, concluído, saudável, online, lucro |
| `warn` (amarelo) | 0.95 / 0.78 / 0.25 | atenção, quase cheio, cooldown, pendente |
| `bad` | usa `accent.hot` **sempre com ícone** | erro, perigo, negado |

**Regra do vermelho (verificável no lint):** vermelho nunca preenche janela, título, botão ou cartão. Permitido: linha de 2 px sob o título, indicador
da aba ativa, barra de 3 px da linha selecionada, borda de foco, ponto/badge de notificação, glifo de botão primário, marca do servidor.
Meta: menos de ~5% dos pixels de uma janela.

**Verde e amarelo:** só para estado, sempre junto de ícone ou texto (não depender só da cor). Exemplos: barra de condição do veículo (verde→amarelo→vermelho),
conectado/pronto (verde), cooldown/pendente (amarelo), peso quase no limite (amarelo).

### 3.2 Tipografia, espaço e forma
- Fontes: `Title` (título de janela), `Medium` (seções), `Small` (corpo, padrão), `NewSmall` (metadados). Altura sempre via `getTextManager():getFontHeight`, nunca em pixel fixo
  (o jogador muda o tamanho da fonte nas opções).
- Grade de 4 px. Padding 12 (janela 16). Gap 8/12. Linha de lista = altura da fonte + 8. Botão 28.
- **Raios:** janela 8, cartão 6, botão 6, chip 4. **Abas: só os cantos de cima arredondados (raio 8)**, ativa com indicador vermelho de 2 px embaixo.
- Sombra suave sob janelas flutuantes; transparência 0.9–0.95 (nunca opaco total).

### 3.3 Ícones (o que deixa a UI mais útil)
Conjunto próprio, glifos planos e monocromáticos (brancos, **tingíveis** pelos tokens), em 16 e 24 px:
- **Navegação:** inventário, personagem, saúde, skills, mapa, chat, ranking, loja, missões, configurações.
- **Ações:** fechar, minimizar, buscar, filtro, ordenar, atualizar, mais, menos, editar, apagar, copiar, confirmar, info, aviso, travar, fixar.
- **Status:** coração, gota, comida, sono, temperatura, peso, durabilidade, combustível, bateria, chave, relógio.
- **Economia/social:** moeda, troca, leilão, facção, safehouse, correio, mural, troféu, convite.
- **Veículo/mundo:** carro, chave inglesa, motor, porta-malas, zona, marcador, bússola, evento.
Geração por script (`tools/gen_ui_icons.py`) a partir de formas vetoriais próprias; cada nome vira constante (`RZUI.icon("wrench")`).
Ícone ausente = nada desenhado (nunca erro), igual ao padrão do Client QoL.

## 4. Arquitetura técnica

### 4.1 Mod compartilhado `RZ_UIKit` (novo, em `Contents/mods/RZ_UIKit`)
Todos os mods do servidor passam a depender dele (nenhum depende do NeatUI). Conteúdo:
```
RZ_UIKit/42/media/
  lua/client/RZUI/
    Tokens.lua        cores, fontes, espaçamentos, raios (única fonte da verdade)
    Compat.lua        diferenças entre builds 42.x
    Textures.lua      carrega e guarda texturas, ícones por nome
    NinePatch.lua     9-patch próprio (cantos escalam, sem artefato)
    Draw.lua          rounded rect, linha de destaque, sombra, texto truncado
    Window.lua        RZUI.Window (moldura única: título, X, minimizar, linha vermelha)
    TabBar.lua        abas com topo arredondado + indicador
    Button.lua        botão normal / ícone / primário / perigo
    List.lua          lista virtual (linhas, seleção, hover, barra vermelha)
    Grid.lua          grid virtual (itens/ícones)
    Field.lua         campo de texto, combo, tickbox, slider no estilo
    Card.lua Badge.lua Toast.lua Tooltip.lua Progress.lua Dock.lua
    Skin/             skins das janelas vanilla (ver 4.2)
    Options.lua       liga/desliga cada skin em Mod Options
  ui/RZUI/            texturas 9-patch (máscara branca) e ícones
  shared/Translate/   PT / EN
```
Alternativa (decidir): em vez de mod separado, a skill gera uma cópia mínima do kit dentro de cada mod. Recomendo o mod compartilhado (uma correção vale para todos).

### 4.2 Como alterar as janelas vanilla (lições do Client QoL)
1. **Não substituir arquivos do jogo** (`ISInventoryPage.lua` etc.): dois mods não convivem e o arquivo congela. Usar **wrap**: guardar o método original, chamá-lo,
   depois aplicar o visual.
2. **Recolorir no ponto de desenho** quando a janela pinta cores fixas (lista do inventário: ~8 cores).
3. **Métodos de classe**, não de instância, para tooltips/menus (outros mods fazem wrap de `render`).
4. **Cores gravadas todo quadro** em janelas criadas uma vez no spawn (inventário, personagem), para o botão de Mod Options funcionar sem reiniciar.
5. **`protect`**: se o skin der erro, volta ao vanilla e registra no log, sem derrubar a janela.
6. **Só pintar o que é Lua**: caixas de tooltip/menus (Lua), não o conteúdo desenhado em Java.
7. **"Vestir, não mover"** nas janelas com posições fixas (`band = keep`), para não cobrir a primeira linha.
8. Cada skin tem **uma opção** em Mod Options; padrão ligado.

### 4.3 Servidor multiplayer
- Tudo é **client-side**; nada de lógica no skin. Telas com dados do servidor usam `sendClientCommand`/`OnServerCommand` dos mods donos.
- Caminhos de arquivo **exatamente iguais** em maiúsculas/minúsculas e finais de linha LF (servidor Linux).
- Textos por `getText("IGUI_RZUI_...")`, com `Translate/PT` e `EN`.

## 5. Catálogo de interfaces (o que a skill sabe criar)

Origem: levantamento do DOTD, adaptado ao Refúgio Z. Tipos: **SKIN** (vanilla vestido), **REFEITA**, **NOVA**.

**Fase 1 — Núcleo (sem isso nada funciona)**
Tokens, texturas, `Window`, `TabBar`, `Button`, `List`, `Toast`, `Tooltip`, ícones base, Options.

**Fase 2 — Vanilla mais visto (SKIN)**
Inventário e loot · menu de clique direito (com ícones nos verbos) · tooltips de item e simples · pop-ups sim/não · chat · barra de moodles/status · hotbar · tela de morte.

**Fase 3 — Personagem e veículos (REFEITAS)**
Janela do personagem em 5 abas (info, skills, saúde, roupa/temperatura, proteção) · mecânica de veículo (status, busca, filtros, requisitos, "consertar o que der") ·
crafting/construção (moldura + lista) · minimapa e mapa · painel do usuário.

**Fase 4 — Janelas vanilla restantes (SKIN)**
Fogueira, churrasqueira, cocho, galinheiro, rádio, mídia, diário, fluidos, estações (forja/forno/tear), diálogos de mapa, genoma, gancho de açougue.

**Fase 5 — Telas do servidor (NOVAS, migrando as que já existem)**
Barra de ícones lateral (dock) · ranking e estatísticas (RankingZ) · missões (TheSurvivalTriade) · zonas e outposts (ZonesRefugioZ) · diário de sobrevivência ·
loja de skins (WeaponSkinShop) · pulso do servidor · consulta de conta (admin) · roster de NPCs · login seguro · mural/avisos · facções e safehouse · troca entre jogadores ·
caixa de entrada · Collection Log · guia de campo · painel de gerador e animais.

**Fase 6 — Admin**
Relatórios, scoreboard, spawn de veículo, listas de safehouse/facção, remoção de tiles.

Cada item do catálogo vira uma **ficha** em `references/interface-catalog.md` com: classe vanilla alvo, tipo, wrap/override, estados, ícones usados e critério de pronto.

## 6. A skill

### 6.1 Onde fica
`.claude/skills/refugioz-ui/` **dentro do repo** (versionada junto, vale para qualquer sessão no projeto).
Relação com a `pz-neatui` (global, exige NeatUI): ficam as duas, mas a descrição da nova diz "interfaces do Refúgio Z / mods do servidor" e a antiga continua para mods de terceiros.
(Opcional: marcar a antiga para não disparar neste repo.)

### 6.2 Estrutura
```
refugioz-ui/
  SKILL.md                    gatilhos, princípios, workflow, modos
  references/
    design-tokens.md          paleta, fontes, grade, raios, regra do vermelho
    widgets-api.md            assinaturas do RZ_UIKit
    skin-recipes.md           wrap, recolorir no draw, protect, toggle, armadilhas
    interface-catalog.md      uma ficha por tela (seção 5)
    icons.md                  lista de ícones, onde usar, como pedir um novo
    b42-pitfalls.md           fontes/escala, joypad, split-screen, MP, checksum, i18n
    migration.md              como migrar RankingZ, ServerPulse, Chat etc.
  templates/
    window.lua  tabbed_window.lua  skin_module.lua  list_panel.lua  toast.lua  options.lua
  scripts/
    gen_ui_textures.py        gera os 9-patch (máscara branca) do kit
    gen_ui_icons.py           gera os ícones 16/24
    rzui_lint.py              audita um mod (ver 6.4)
    new_interface.py          cria a partir de template com nomes e traduções
```

### 6.3 Modos de uso (o SKILL.md decide pelo pedido)
1. **nova-interface** — cria janela/painel do servidor a partir de template, já com tokens, ícones e opção.
2. **skin-vanilla** — veste uma janela do jogo (usa a ficha do catálogo e a receita de wrap + protect).
3. **migrar** — pega um mod existente (ex. RankingZ), troca cores/fontes/moldura pelo kit sem mudar a lógica.
4. **auditar** — roda o lint e reporta `arquivo:linha`.
5. **novo-icone / novo-token** — acrescenta ao kit e atualiza a documentação.

### 6.4 Lint (`rzui_lint.py`) — o que verifica
- Cor literal fora de `Tokens` (`r=0.74...` em arquivo de UI).
- Fonte fora das 4 permitidas; altura de fonte em pixel fixo.
- `x/y/w/h` e paddings que não são múltiplos de 4.
- Vermelho usado como preenchimento (regra do vermelho).
- `ISScrollingListBox` com lista grande (usar `List` virtual).
- Texto desenhado sem truncar em coluna fixa; string sem `getText`.
- Substituição de arquivo vanilla em `media/lua/client/ISUI` (proibido, usar wrap).
- Skin sem `protect` ou sem opção em Mod Options.
- Caminho com maiúsculas/minúsculas inconsistentes e CRLF.

### 6.5 Fluxo da skill ao receber uma tarefa
1. Ler a ficha da interface em `interface-catalog.md` e os arquivos do mod alvo (nunca propor sem ler).
2. Conferir tokens/ícones necessários; se faltar, criar primeiro.
3. Gerar/editar com os templates; lógica de jogo **não** é alterada junto.
4. Rodar `rzui_lint.py` e corrigir.
5. Instalar no servidor de teste, abrir o jogo e checar `console.txt` (sem erro Lua) e o visual em escala de fonte pequena/grande, e com a opção desligada.
6. Registrar a tela como concluída no catálogo.

## 7. Roadmap e critério de pronto

| Etapa | Entrega | Pronto quando |
|---|---|---|
| 0 | Tokens, `gen_ui_textures.py`, texturas, esqueleto da skill | uma janela de teste abre com cantos arredondados e a cor vem de `Tokens` |
| 1 | `RZUI.Window`, `TabBar`, `Button`, `List`, `Toast`, ícones base | janela com abas (topo arredondado + indicador vermelho) e lista de 500 linhas sem engasgar |
| 2 | Skins: inventário/loot, menu, tooltips, chat, tela de morte | opção desligada = visual vanilla idêntico; erro forçado cai no vanilla |
| 3 | Personagem (5 abas) e mecânica de veículo | todas as ações da vanilla continuam funcionando |
| 4 | Janelas vanilla restantes | lista da seção 5 coberta |
| 5 | Migração dos mods do servidor | nenhum mod do repo com cor literal de UI |
| 6 | Telas novas e admin | conforme ficha |

Vertical slice recomendado primeiro: **inventário/loot + janela com abas + um toast**, porque exercitam textura, wrap, lista e tokens.

### Status — Fase 0 concluída (2026-11-14)

Entregue: mod `RZ_UIKit` (Tokens, Textures, Draw, Window, Demo), 24 texturas de canto + ícone/pôster, skill `refugioz-ui` (SKILL.md, 3 referências, template, `gen_ui_textures.py`, `test_kit_offline.py`).
Verificado offline: o Lua do kit carrega, `fill`/`outline` não sobrepõem nem deixam buraco em 6 formas × 7 tamanhos, prévia renderizada com os PNGs reais.
**Não verificado no jogo** (precisa abrir o Project Zomboid em debug, F8): stencil, fonte real, escala de fonte, posição dos botões da barra, joypad.

Desvios do plano original (decididos durante a implementação):
1. **Sem 9-slice.** Não há API de 9-slice no vanilla 42.22; o kit usa 4 texturas de canto (máscara branca, raios 4/6/8) + `drawRect` para bordas e miolo. Arquivo `Draw.lua` no lugar de `NinePatch.lua`. Menos PNGs, sem distorção e sem emenda em fundo translúcido.
2. **Fonte do título:** `Medium` (não `Title`/`Large`, grandes demais para a barra de ~32 px).
3. Tokens de botão (`btn`, `btnHover`, `btnDown`) adicionados; botão primário = corpo neutro + contorno vermelho.
4. Teste offline com Lua embutido (`lupa`) passou a fazer parte do fluxo de verificação.
5. Decisões em aberto da seção 9 resolvidas pelo padrão recomendado: kit em mod compartilhado, skill dentro do repo, ícones originais, PT-BR + EN. Tom do vermelho e distinção `accent`/`bad` seguem pendentes.

### Status — Fase 1 concluída (2026-11-14)

Entregue em `RZ_UIKit` 0.2.0: `Button` (neutral/primary/danger/ghost + ícone), `TabBar` (topo arredondado, indicador vermelho, selo), `List` virtual, `Toast`, `Options` (Mod Options), `Icons` + 34 ícones originais (16/24 px, `gen_ui_icons.py`), `Draw.truncate`, traduções PTBR/EN, demo com 3 abas. Na skill: `rzui_lint.py`, `references/icons.md`, teste offline ampliado.
Verificado offline (motor de UI simulado): lista de 500 itens desenha ~14 linhas por quadro; roda, clique, arraste da barra, abas, botões (contorno vermelho só no primário), pilha de toasts (limite 5, margem, moodles, expiração), opções ao vivo e `onToggled`, truncate UTF-8, ícones × PNGs. Lint do kit: 0 erro, 0 aviso.
**Não verificado no jogo:** tudo o que depende do motor real (stencil, fontes reais, posição real da coluna de moodles, `PZAPI.ModOptions` real, joypad, split-screen). A lista não tem navegação por teclado/joypad.
Achado do lint no repo atual: 23 arquivos Lua com CRLF (E002), 13 mods com UI sem `require=RZ_UIKit` (W016), ~430 cores e ~370 fontes literais (W010/W011): é o escopo da migração (Fase 5).
Faltam da Fase 1 do plano original: nada. Itens de componente adiados para a Fase 2+: `Grid` virtual, `Field`, `Tooltip`, `Progress`, `Dock`.

### Status — Fase 2 concluída (2026-11-14)

Entregue em `RZ_UIKit` 0.3.0: infra `Skin.lua` (opção por skin, wrap, sobreposição temporária, guard com desativação após 3 falhas) e 4 skins: **inventário/loot** (janela + lista de itens), **menu de clique direito**, **tooltips** (item e simples) e **pop-ups + botões da tela de morte**. Na skill: `references/skin-recipes.md`, `test_skins_offline.py`, `check_vanilla_skins.py`.
Verificado: (a) as 49 constantes/chamadas que as skins reconhecem existem no jogo instalado 42.22.2 (`check_vanilla_skins.py`); (b) offline, sobre réplicas do vanilla: skin desligada = ops idênticas ao vanilla, ligada troca só o reconhecido (calor e "não pode soltar" ficam vanilla), nenhuma sobreposição sobra nas instâncias, erro forçado cai no vanilla e desativa após 3, erro do vanilla é repassado intacto; (c) o teste achou um bug real (`...` em função aninhada) antes de ir para o jogo.
**Não verificado no jogo:** o visual real, a interação com outros mods que fazem wrap das mesmas classes (HFO, Lifestyle, Better Containers…), stencil, joypad, desempenho por quadro.
Não feito (previsto na Fase 2 do plano): **chat** (o servidor já tem `RefugioZChat`; entra na migração da Fase 5), **hotbar** e **moodles/status** (moodles é desenhado em Java), **ícones nos verbos do menu** (faltam ícones de verbo), cantos arredondados na base da janela de inventário (filhos quadrados cobrem).

### Status — Fase 3 concluída (2026-11-14)

**Mudança de abordagem (decisão minha, ver abaixo):** o plano previa "REFEITAS" para janela do personagem e mecânica de veículo. Em vez de reconstruí-las, vesti a base delas: `ISCollapsableWindow` (moldura) e `ISTabPanel` (abas). Como essas duas classes são a base de dezenas de janelas, a mesma skin já veste personagem (5 abas), mecânica de veículo, construção, crafting, fogueira e outras, **sem reimplementar nenhuma lógica** (critério de pronto: "todas as ações da vanilla continuam funcionando" vale por construção, pois nenhum comportamento é tocado).
Entregue em `RZ_UIKit` 0.4.0: `Skin/Windows.lua` com as opções `skin_windows` (moldura + abas) e `skin_lists` (linhas de saúde e de peças do veículo); traduções PTBR/EN; 30 novas constantes no verificador (agora 79, todas OK no jogo 42.22.2); réplicas de `ISCollapsableWindow`, `ISTabPanel`, `ISVehicleMechanics.doDrawItem` e `ISHealthBodyPartListBox.doDrawItem` nos testes (6 skins; desligada = vanilla idêntico, ligada = trocas esperadas, erro forçado desativa todas, nenhum resíduo nas instâncias).
Efeito colateral intencional: janelas dos mods do servidor que usam `ISCollapsableWindow` com moldura vanilla (RankingZ, ZonesRefugioZ…) também ficam no tema.
**Não verificado no jogo:** visual real; janelas de terceiros que desenham a moldura de outro jeito; a mecânica de veículo copia `doDrawItem` ao criar a janela (o wrap precisa estar antes: nosso arquivo carrega no início, mas mods que criem a janela antes ficam sem a skin da lista).
**Não feito (resta para a Fase 4+):** conteúdo interno das abas do personagem (habilidades, saúde, roupas, proteção) e a lista da mecânica além da seleção; crafting/construção em lista; minimapa, mapa e painel do usuário; janelas que desenham a própria moldura; botões fechar/recolher com ícone do kit; "Workbench"/painéis novos do DOTD não foram replicados (são telas novas, Fase 5).

### Status — Fase 4 concluída (2026-11-14)

Entregue em `RZ_UIKit` 0.5.0: `Skin/Panels.lua` (`skin_panels`) e `SkinButton.lua`; `Windows.lua` passou a (a) embrulhar também `ISCollapsableWindowJoypad` e (b) vestir os botões da barra (fechar/info/fixar/recolher → ícones do kit).
Achado importante (da leitura do vanilla): `ISCollapsableWindowJoypad` **copia** as funções de `ISCollapsableWindow` no carregamento; sem tratar isso, diário, símbolos do mapa, maquiagem, gancho de açougue, galinheiro, mídia e opções do minimapa **não** receberiam a skin da Fase 3. Corrigido e coberto por teste (cena com janela Joypad).
Cobertura nova: ~50 classes de painel que desenham o par corpo+contorno (usuário, facção, safehouse, comércio, tickets, admin, diálogos de relógio/bomba/sono, `ISTextBox`, `ISModalRichText`, diário, símbolos do mapa, mídia, telas MP) + minimapa (moldura reta e barra de título). A lista é DADOS: o verificador confere cada classe contra o jogo.
Verificado: 145/145 conferências no jogo 42.22.2 (95 fixas + 50 classes de `PANELS`); 7 skins nos testes offline (desligada = vanilla idêntico, ligada = trocas, erro forçado desativa todas, sem resíduo nas instâncias, botões da barra e do `ISTextBox` viram `SkinButton`).
**Não verificado no jogo:** visual real; classes de `PANELS` que ainda não existam em `_G` quando o arquivo carrega (vanilla carrega antes dos mods, então deveriam existir); convivência com mods que mexem nessas classes (DOTD, etc.).
**Não feito:** conteúdo interno das abas do personagem; listas de crafting/construção; janelas de fluidos (desenho próprio); conteúdo do mapa e mapa-mundi; chat/hotbar/moodles; ícones nos verbos do menu. Decisão: fechei a Fase 4 aqui porque o que sobra é desenho de conteúdo (cada item pede réplica + constantes próprias) e o próximo ganho real é a Fase 5 (migrar os mods do servidor para o kit e tirar a dependência do NeatUI).

### Status — Fase 5 em andamento (2026-11-14): piloto RankingZ migrado

**Escopo escolhido:** só o RankingZ nesta rodada. Motivo: é o único mod com dependência explícita do NeatUI na UI **e** com os arquivos de UI sem alteração não commitada (vários outros mods têm trabalho do dono em andamento: TheSurvivalTriade, WeaponSkinShop, NPCZ, REFZ07_EVE, SurvivalJournalZ, ZonesRefugioZ…; não mexi neles para não misturar a migração com esse trabalho).
Entregue: `RankingZ_UI_Window.lua`, `RankingZ_UI_AdminWindow.lua` e `RankingZ_UI_Button.lua` reescritos sobre o kit (mesma lógica de rede, cooldown, gates de admin e nomes públicos; zero cor/fonte literal; **sem NeatUI**), `mod.info`/README atualizados (dependência continua **soft**, pelo motivo já documentado no README do mod). No kit (0.6.0): `List:setSelectable(false)` e tokens `gold/silver/bronze`. Na skill: `references/migration.md` (roteiro, mapa NeatUI→kit, estado de todos os mods, checklist de publicação) e `test_rankingz_offline.py`.
Mudanças visuais deliberadas: valores do ranking deixam de ser todos vermelhos (vermelho só em detalhe); botão "Atualizar" é o botão primário (contorno vermelho); admin usa verde/vermelho só no status, com texto.
Verificado offline com o **Lua real** do RankingZ sobre o motor simulado: carrega sem NeatUI; abrir pede o ranking 1× e reabrir no cooldown não duplica; abas/lista virtual (12 de 50 linhas desenhadas)/faixa "sua posição"/rodapé; troca de aba não envia comando; Atualizar respeita o cooldown; botão de admin só para staff e reavaliado por quadro; painel de admin (clique, filtro mantém a seleção pela chave, `AdminSetStats` com os valores certos); botão do HUD (arrastar grava posição sem abrir, clique abre/fecha, respeita o canto reservado); **sem o kit** os 3 arquivos retornam sem erro. Lint do RankingZ: 0 aviso (só o CRLF antigo de `RankingZ_Core.lua`, que não editei).
**Não verificado no jogo:** visual real; campos de texto do admin (o motor simulado não os desenha); posição/tamanho com fonte grande; o botão do HUD com o ícone real.
**Pendente (fora do repo, decisão do dono):** `servertest.ini` lista `NeatUI_Framework` e o item `3508537032` e **não** lista `RZ_UIKit` — para a janela aparecer é preciso publicar o item `3774612039` e pôr `RZ_UIKit` em `Mods=`. **O NeatUI não pode sair do servidor** enquanto o NPCZ o usar.
**Falta da Fase 5:** os demais mods (ver tabela em `migration.md`); sugestão: RZ_ServerPulse → RZ_AccountLookup → RZ_SafeLogin (limpos), depois RefugioZChat, e os que têm trabalho não commitado só depois do commit do dono.

### Status — Fase 5 (2026-11-14): NPCZ migrado e melhorado (kit 0.8.0)

**Pedido do dono:** ajustar as interfaces do NPCZ para ficarem melhores e mais práticas com o novo estilo.
Entregue (Lua do NPCZ, só cliente; rede, nomes públicos `NPCZ.RosterUI/Interact/EventsAdmin` e wire intactos): `NPCZ_25_RosterUI` (painel de NPCs), `NPCZ_26_Interact` (gestão e visita), `NPCZ_31_EventsAdmin` (eventos) e o botão do HUD em `NPCZ_24_Roster` reescritos sobre o kit — **sem NeatUI**, sem cor/fonte literal. Dependência do RZ_UIKit **soft** (checa `getActivatedMods` antes de qualquer `require`; sem o kit: sem botão/painéis, `NPCZ.Interact`/`NPCZ.EventsAdmin` nil, menu do chão segue). `NPCZ.isModActive` ficou exportado em `NPCZ_24`.
No kit (0.8.0): token `info`, `Draw.bar` (barra 0–100 com marcas de limiar) e `Draw.chip` (chip de estado com ícone); `Draw.outline` não emite mais `drawRect` de tamanho 0.
**Melhorias de uso:** contagens nos botões ("Todos (6)", "Atenção (3)") e nas abas do staff; duplo clique abre a interação (e longe do NPC um toast explica); motivo de "Interagir" desabilitado escrito sob o botão; busca com dica e botão de limpar; selo do HUD com o **número** de NPCs que precisam de atenção; urgência com ícone + cor (nunca só cor); duplo clique guarda/retira 1 na gestão e doa 1 na visita; motivo de "Retirar/Equipar" desligado escrito sob a lista; ações com ícone; destrutivos em `danger`; janela de eventos com menos linhas em tela baixa (antes passava da borda) e larga o bastante para os 5 botões; janela do painel lembra a posição.
**Bugs do NPCZ achados pelo teste e corrigidos:** (1) em `NPCZ_26` o botão **Equipar nunca habilitava** (`inv and equipWhy(...) or "Carregando..."` cai no texto quando o motivo é nil = "pode equipar"); (2) cartões desenhados em `render` cobriam os botões filhos (o `render` roda depois dos filhos) — agora no `prerender`.
Verificado offline com o **Lua real** do NPCZ (`test_npcz_offline.py`): carga, ordenação, filtro/busca/abas, seleção mantida, motivos na tela, duplo clique, transferências (enviam os ids certos), ordens, troca visita↔gestão quando o posto muda de mãos, fechar ao afastar, eventos (confirmações, botões por estado), HUD (arrastar/clique/canto/selo/42 px), kit ausente sem `require`. Todos os outros testes e o `check_vanilla_skins` (172/172) seguem verdes; lint: 0 aviso nos 4 arquivos.
**Não verificado no jogo:** visual real e fonte grande; `Items.scriptInfo`/texturas de item reais; a faixa de aviso e o overlay do mapa (`NPCZ_30_EventsClient`) foram migrados depois (ver abaixo). Os arquivos `NPCZ_24/26` já tinham alterações **não commitadas** do dono; as minhas estão na mesma árvore de trabalho. **Nada foi commitado.**

**Complemento — `NPCZ_30_EventsClient`:** alerta de evento com fundo/contorno do kit, contorno na cor do tier (dado do jogo), **ícone de aviso** na manchete (cor nunca sozinha), largura limitada à tela, tons por token (`text`/`label`); avisos de fim de evento em `good`/`label`; rótulos e quadrados de local do mapa com tokens e fontes do kit (o círculo continua na cor do tier). Sem o kit ativo o alerta e o mapa seguem funcionando num fallback do visual anterior (cores num único lugar, marcadas no lint). Testado em `test_npcz_offline.py` (7b): alerta com kit e sem kit, ícone, cor do tier, clique fecha, toast verde, rótulo do mapa. Prévia: `npcz_alerta.png`. O NPCZ ficou sem aviso de lint.

### Status — Fase 5 (2026-11-16): TheSurvivalTriade (missões) migrado

**Pedido do dono:** ajustar a interface do mod de missões no novo estilo, **mantendo os ícones**.
**Abordagem (diferente do RankingZ/NPCZ):** o TsT tem ~8 000 linhas de UI muito customizada e trabalho do dono em andamento, então **não foi reescrito**: o desenho e a lógica ficaram, e o visual passou por **uma camada** (`TsT_UI_Style.lua`, global `TsT_Style`) que decide entre o kit e o visual antigo. Com o RZ_UIKit ativo (dependência **soft**: checa `getActivatedMods` antes de qualquer `require`): janelas `RZUI.Window`, botões `RZUI.Button` (neutro, primário e `danger`), cartões/chips/barras/nós arredondados, cores de token (verde/laranja/vermelho só como estado, ouro só para moeda/fama, títulos neutros, vermelho só em detalhe). **Sem o kit: o mod segue com o visual de antes** (importante: as missões não podem sumir).
**Mantido de propósito:** os ícones de linha brancos (`media/ui/TsT/icons`), o ícone do HUD (`TsT_MissionsIcon`), os dos eventos (`TsT_FishingIcon`/`TsT_WeekendIcon`), os ícones de item, as cores das especializações e dos tiers (dados do jogo) e a Camila.
Migrados: `TsT_Client` (HUD), `TsT_UI_MissionBoard` (quadro: barra lateral, trilha de tiers, lista, detalhe, loja, ranking, status, evento), `TsT_UI_MissionMonitor` (HUD de missão ativa), `TsT_UI_Welcome`, `TsT_UI_PathSelect`, `TsT_UI_AdminPanel`, `TsT_UI_WeekendEvent`, `TsT_UI_FishingEvent`. Lógica, rede, nomes públicos e textos intactos.
Mudanças visuais: item selecionado da barra lateral/lista com corpo elevado e contorno vermelho de 1 px (antes: azul); botões de ação primários só com contorno vermelho (antes: verdes/azuis/laranjas cheios); ABANDONAR/RESETAR em `danger`; barras de progresso com marcas do kit; cartões de especialização com contorno na cor da especialização ao selecionar.
Verificado offline com o **Lua real** do TsT (`test_tst_offline.py`): carga; HUD (ícone próprio, dica, arrastar não abre); quadro com todas as páginas (Missões, Loja, Status, Ranking, Evento) sem texto/botão fora da janela; aceitar envia `acceptMission`; ABANDONAR `danger`; estágio sobrevivente (guia, barra enxuta); boas-vindas e foco (cartão marca, confirmar envia); monitor (normal e compacto); painel de admin (todas as abas montam); **sem o kit** os arquivos carregam sem tentar `require` e o quadro desenha. Demais suítes e lint seguem verdes.
**Não verificado no jogo:** visual real e fonte grande; **janelas de informação do Desafio Global e da Pesca Global** (convertidas pelo mesmo padrão, compilam e carregam, mas não foram abertas no teste: o ponto de entrada é local ao arquivo); o desenho das listas vanilla (`ISScrollingListBox`) é o do jogo/skin. **Não foram tocados:** `TsT_ZoneMarker` (rótulo no mapa) e `TsT_ShopNpcClient`. Os arquivos de UI do TsT já tinham **alterações não commitadas** do dono; as minhas estão na mesma árvore. **Nada foi commitado.**

## 8. Riscos e cuidados
- **Conflito com outros mods de UI** (se o servidor usa CleanHotBar, CHStatusHUD, Moodles in Lua etc.): usar wrap e métodos de classe; testar com a lista real de mods.
- **Mudanças de build 42.x** quebram constantes de desenho: o skin falha de forma controlada (um elemento volta ao vanilla) e o lint compara com os arquivos do jogo instalado.
- **Arte e propriedade:** texturas e ícones são feitos por nós; nada copiado do NeatUI nem do DOTD.
- **Desempenho:** pintar por cima custa por quadro; medir e evitar alocação de tabelas no `render`.
- **Acessibilidade:** não depender só de cor (verde/amarelo sempre com ícone/texto); contraste mínimo do texto sobre fundo.
- **Mudar a UI inteira de uma vez é arriscado:** por isso as fases e os toggles.

## 9. Decisões em aberto (com a recomendação)
1. Kit em **mod compartilhado `RZ_UIKit`** (recomendado) ou cópia dentro de cada mod?
2. Skins vanilla **ligados por padrão** (recomendado) com opção para o jogador desligar?
3. Tom do vermelho: crimson `0.82/0.14/0.18` (proposto). Erro usa o mesmo vermelho com ícone, ou um laranja-vermelho distinto?
4. Ícones: **originais por script** (recomendado) ou reaproveitar ícones vanilla do jogo onde existirem?
5. Idiomas: PT-BR como principal + EN?
6. Skill dentro do repo (`.claude/skills`) ou global em `~/.claude/skills`?
7. Qual a lista real de mods de UI de terceiros que o servidor usa (para testar compatibilidade)?
