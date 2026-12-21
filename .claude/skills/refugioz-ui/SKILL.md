---
name: refugioz-ui
description: Criar, migrar e auditar interfaces (UI) dos mods do servidor Refúgio Z de Project Zomboid Build 42 usando o kit próprio RZ_UIKit (tokens de cor, cantos arredondados, janela padrão, skins das janelas vanilla). Use quando o pedido for sobre interface/janela/painel/HUD/menu/tooltip/aba/ícone dos mods do Refúgio Z (RankingZ, TheSurvivalTriade, ZonesRefugioZ, RefugioZChat, WeaponSkinShop, RZ_*, NPCZ etc.), "padrão do servidor", "RZUI", "deixar a interface do servidor consistente" ou "alterar a interface vanilla do jogo". Base escura neutra, vermelho SÓ em detalhes, verde e amarelo como cor de estado. NÃO usar NeatUI como dependência (para mods de terceiros com NeatUI use a skill pz-neatui).
---

# refugioz-ui — padrão de interface do Refúgio Z

Plano completo: `docs/PLANO_SKILL_refugioz-ui.md`. Levantamento do mod de referência (DOTD): `docs/UI_DOTD_levantamento.md`.
Estado atual (Fase 5 em andamento: **RankingZ migrado**; demais mods em `references/migration.md`): **Fases 0 a 4 concluídas** (kit, widgets, ícones, lint, testes offline e 7 skins vanilla: inventário/loot, menu de clique direito, tooltips, pop-ups e caixas de texto, tela de morte, **moldura + abas + botões da barra de toda janela** (personagem, mecânica, construção, crafting, fogueira, diário, mapa…), listas de saúde/mecânica, **~50 painéis com moldura própria** (usuário, facção, safehouse, comércio, admin, minimapa…) e o **conteúdo das 5 abas do personagem**). Faltam listas de crafting, conteúdo do mapa, janelas de fluidos (Fase 5+) e a migração dos mods do servidor para o kit (Fase 5). **Nada disto foi testado dentro do jogo ainda** (só offline + conferência das constantes contra os arquivos do jogo instalado).

## Regras que valem sempre

1. **Tokens são a única fonte da verdade** (`RZUI/Tokens.lua`). Nenhum arquivo de UI do servidor tem cor, fonte ou espaçamento literal; use `RZUI.T`.
2. **Regra do vermelho:** `accent` só em detalhes (linha sob o título, indicador de aba, barra da linha selecionada, borda de foco, badge, contorno do botão primário). Nunca preenchimento de janela, título, botão ou cartão.
3. **Verde (`good`) e amarelo (`warn`) só como estado**, sempre junto de ícone ou texto. Erro usa `bad` (também com ícone/texto).
4. **Cantos arredondados** pelas primitivas do kit (`RZUI.Draw.fill/outline`), não por `drawRect` cru. Abas: só o topo arredondado (`top8`), ativa com indicador vermelho de 2 px.
5. **Grade de 4 px.** Alturas que dependem da fonte passam por `RZUI.T.snap()`. Fontes só as de `T.font` (title/section = Medium, body = Small, meta = NewSmall). Nunca altura de fonte em pixel fixo (o jogador muda o tamanho da fonte).
6. **Alterar janela vanilla = vestir, não substituir.** Wrap do método original + visual por cima; nunca copiar `ISInventoryPage.lua` e similares. Cada skin com opção em Mod Options e proteção que volta ao vanilla em caso de erro. (Fases 2+; receita em construção.)
7. **Não alterar lógica de jogo junto com a UI.** Mudança visual e mudança de comportamento ficam em passos separados.
8. **Texto de tela real vem de `getText()`** (PT-BR principal, EN). Literais só em telas de teste.
9. **Arte própria.** Nada copiado do NeatUI, do Client QoL/DOTD ou de outro mod. Texturas e ícones saem de `scripts/` deste diretório.

## O que já existe (Fases 0 e 1)

Mod `Contents/mods/RZ_UIKit` (id `RZ_UIKit`, sem dependências):

| Arquivo (em `42/media/lua/client/RZUI/`) | Papel |
|---|---|
| `Tokens.lua` | cores, fontes, espaçamento, raios, formas |
| `Textures.lua` | cantos sob demanda; textura ausente = nil, nunca erro |
| `Draw.lua` | `fill`, `outline`, `panel`, `rect`, `accentLine`, `text`, `textW`, `truncate` |
| `Icons.lua` | `RZUI.Icons.draw(ui, nome, x, y, tam, cor)` · 91 ícones (16 e 24 px) |
| `Art.lua` | **Ilustrações coloridas** (arte grande, já com cor): `RZUI.Art.draw(ui, "rewards/dinheiro", x, y, 56)` · `get`, `forItem(fullType)`, `forVoucher(pts)`, `forPlace(pos)` · 33 peças: 15 recompensas, 4 benefícios, 5 de veículos, 3 taças (ouro/prata/bronze), 4 brasões (temporada, facções, megafone, carta), 1 fundo, 1 banner 4:1 (lista e regras em `references/icons.md`) |
| `Skin/Character.lua` | **Janela do personagem** (opção `skin_character`): abas compactas com ícone (a ativa mostra o nome), Informações (retrato com fundo do kit, ícone em cada rótulo, linha vermelha sob o nome, botões do kit, cartões de estatística), Habilidades (faixa + ícone por categoria, níveis arredondados dourados, setas do kit), Saúde (coração + barra de vida), Proteção (ícones de mordida/arranhão, zebra, cores de estado) e Temperatura (quadro, ícones nos títulos). Teste: `test_character_offline.py` |
| `Skin/Mechanics.lua` | **Janela de mecânica**: ícones, barras de condição, cartão do carro e faixa de ações (opção `skin_mechanics`) |
| `Skin/Sidebar.lua` | **Barra lateral** do jogo no estilo do servidor (opção `skin_sidebar`): ícones REDESENHADOS (cinza + detalhes vermelhos, estilo vanilla; 27 PNGs em `media/ui/RZUI/sidebar/<48..128>/`, importados de 128×96 por `scripts/import_sidebar_icons.py <pasta>`) sem fundo, como no jogo (aberto = ícone On). Sem o PNG: ícone do jogo tingido |
| `Skin/UserPanel.lua` | **Painel de Utilizador** (botão Client), opção `skin_panels`: faixa de título, botões do kit com ícone (inclusive os de mods; `RZUI.UserPanel.register(internal, icone)`), caixas de seleção do kit |
| `Skin/AdminPanel.lua` | **Painel administrativo** em seções (Jogadores / Mundo e zonas / Servidor / Refúgio Z / Outros mods), botões vestidos com ícone (opção `skin_admin`). Mod novo declara o botão com `RZUI.AdminPanel.register(internal, "refugio", icone)`; sem declarar, cai em "Outros mods". **Favoritos**: estrela em cada botão leva-o à seção Favoritos no topo; dentro dela, arrastar reordena; ordem salva em `Zomboid/Lua/RZUI_AdminFavorites.txt`. Teste: `test_admin_offline.py` |
| `Equip/*.lua` | **Painel de equipamento + guarda-roupa** (opção `skin_equip`; ver abaixo) |
| `Window.lua` | `RZUI.Window`: moldura padrão (deriva de `ISCollapsableWindow`) |
| `Button.lua` | `RZUI.Button` (neutral / primary / danger / ghost, com ícone) |
| `TabBar.lua` | `RZUI.TabBar` (topo arredondado, indicador vermelho, selo) |
| `List.lua` | `RZUI.List` virtual (500+ linhas, seleção, roda, barra arrastável) |
| `Toast.lua` | `RZUI.Toast.show(texto, kind)` |
| `Options.lua` | `RZUI.Options` (Mod Options: register / enabled / onToggled; `registerSlider` / `value` numa 2ª seção da aba Mods) |
| `Opacity.lua` | **Transparência por região** (seção "Refúgio Z - Transparência": 7 sliders 0–90%, padrão 5): `RZUI.Opacity.mul(regiao)` multiplica o alfa **só das superfícies** (texto, ícones, contornos, vermelho, seleção e estado não mudam). Regiões: inventory (inventário/loot/equipamento), windows, panels, menu, tooltip, dialogs, kit (`RZUI.Window`; troque com `self.opacityRegion`). Skin nova: passe `P.mul("<regiao>")` no alfa das superfícies. Teste: `test_opacity_offline.py` |
| `Skin.lua` | infra de skins vanilla: `define`, `wrap`, `with`, `active`, guard (3 falhas desativam) |
| `Search.lua` · `Skin/InventorySearch.lua` | busca pura (sem acento, vários termos) e a **barra de busca** do inventário/loot (opção `skin_search`) |
| `HudDock.lua` | **Barra de ícones do HUD** (opção `hud_dock`): `RZUI.HudDock.register{ id, order, group, texture/icon, tooltip, onClick, visible, badge, attention, progress, border }`. Junta os botões soltos dos mods (RankingZ 10, FactionsZ 20, NPCZ 30, TsT missões 40; eventos do TsT no grupo `events`, 110+), arrasta inteira, gira com o botão direito na alça, minimiza num botão com a soma dos selos. Mod novo com botão no HUD: registre aqui e mantenha o botão solto só como reserva (kit ausente ou opção desligada). Teste: `test_hud_dock_offline.py` |
| `SkinButton.lua` | `RZUI.reskinButton(btn, skin, kind, icon)`: veste um ISButton existente (cai no vanilla se a skin for desligada/der erro) |
| `Skin/Inventory.lua` `Skin/ContextMenu.lua` `Skin/Tooltip.lua` `Skin/Dialogs.lua` `Skin/Windows.lua` `Skin/Panels.lua` | as skins (opções `skin_inventory`, `skin_menu`, `skin_tooltip`, `skin_dialogs`, `skin_windows`, `skin_lists`, `skin_panels`) |
| `Demo.lua` | janela de demonstração com todos os widgets (debug: F8 ou `RZUI.openDemo()`) |

### Painel de equipamento e guarda-roupa (`RZUI/Equip/`)

Botão com o boneco na barra do **inventário do jogador** abre `RZUI.EquipPanel`: boneco 3D (o mesmo `ISUI3DModel` da tela do personagem), 14 caixas de roupa (7 por lado; camadas extras viram chips + lista), 2 mãos, pontos do hotbar do jogo, faixa "Soltar no chão", e botões olho (esconde o grupo `equipped:` da lista de itens), camisa (tirar tudo / vestir de volta), cabide (guarda-roupa) e corrente (acoplar ao inventário / soltar, mover e redimensionar). Arrastar/soltar segue o protocolo `ISMouseDrag` do jogo, nos dois sentidos com o painel de itens; clique duplo tira; clique direito = menu do inventário. O `RZUI.Wardrobe` salva conjuntos (nome, símbolo, com/sem mochila e cinto) em `getModData().RZUI_Outfits`, acha as peças por id e por tipo no que está ao alcance, veste, troca (guardando cada peça onde as da mesma categoria ficam), substitui, renomeia, exclui e mostra proteção/calor.

| Arquivo | Papel |
|---|---|
| `Catalog.lua` | PURO: local de corpo → caixa, `collect(player)`, `hands`, `stats` |
| `Actions.lua` | vestir/tirar/mãos/hotbar/chão/tirar tudo sobre as funções do jogo (nenhuma regra nova) |
| `Outfits.lua` | PURO + ações: conjuntos salvos, achar peças, vestir, trocar, guardar |
| `Slot.lua` · `Panel.lua` · `Wardrobe.lua` | widgets |
| `Entry.lua` | botão no inventário, reabrir ao carregar, filtro do olho, opção liga/desliga |

**Teste:** `python .claude/skills/refugioz-ui/scripts/test_equip_offline.py` (+ constantes do jogo em `check_vanilla_skins.py`). **Limites conhecidos:** sem joypad; a prévia 3D de um conjunto *salvo* não existe (só o personagem como está agora; conjunto salvo mostra as peças em ícones); nada disto foi visto dentro do jogo. Esta é uma implementação **própria** das funções do mod NeatUI Equipment (que tem licença "all rights reserved"): código e arte são nossos, nada copiado.

Texturas: `media/ui/RZUI/corners/` (`gen_ui_textures.py`), `media/ui/RZUI/icons/` (`gen_ui_icons.py`) e `media/ui/RZUI/art/` (`gen_ui_art.py`). Traduções do kit: `media/lua/shared/Translate/{PTBR,EN}/UI.json`.
Referências: `references/migration.md` (**migrar mod existente**), `references/design-tokens.md`, `references/widgets-api.md`, `references/icons.md`, `references/skin-recipes.md` (**ler antes de mexer em janela vanilla**), `references/b42-pitfalls.md`.
Modelo de janela nova: `templates/window.lua`.

## Fluxo de trabalho

1. **Ler** os arquivos de UI do mod alvo antes de propor qualquer coisa.
2. Conferir em `design-tokens.md` e `widgets-api.md` se o kit já tem o necessário; se faltar um componente, **criar no kit primeiro** (RZ_UIKit), depois usar.
3. Criar/editar com `templates/window.lua` como ponto de partida. Mudanças em passos pequenos: constantes → fontes/cores por token → moldura → detalhes.
4. **Verificar** (obrigatório antes de dizer que está pronto):
   - `python .claude/skills/refugioz-ui/scripts/test_kit_offline.py` (requer `pip install lupa pillow`): roda o Lua do kit num motor de UI simulado (partição de pixels, ícones × PNGs, truncate UTF-8, abas, botões, lista virtual, toasts, opções) e gera prévias PNG. Olhe as imagens.
   - `python .claude/skills/refugioz-ui/scripts/rzui_lint.py <mod ou arquivo>` (ou `--kit`): cor/fonte literal, vermelho em preenchimento, CRLF, `require` com caixa errada, `ISScrollingListBox`, texto sem `getText`, mod sem `require=RZ_UIKit`. Supressão numa linha: `-- rzui-lint: ok (motivo)`.
   - `python .claude/skills/refugioz-ui/scripts/test_skins_offline.py`: skins sobre réplicas do vanilla (desligada = vanilla idêntico; ligada = trocas esperadas; erro forçado cai no vanilla e desativa após 3; erro do vanilla não conta) + cenas `scene_vanilla.png` × `scene_skin.png`.
   - `python .claude/skills/refugioz-ui/scripts/test_opacity_offline.py`: transparência (seção da aba Mods, 0% = idêntico, 50% = só alfa das superfícies pela metade, isolamento por região, skin desligada = vanilla, botões do cabeçalho do inventário, janela do kit) + prévias `opacity_00/50/90.png` sobre um "mundo" listrado.
   - `python .claude/skills/refugioz-ui/scripts/test_search_offline.py`: barra de busca (busca pura, caixa, layout estável por 50 quadros, filtro + seleção, Transferir tudo/Pegar tudo filtrados, ligar/desligar, erro forçado).
   - `python .claude/skills/refugioz-ui/scripts/test_rankingz_offline.py`: exemplo de teste de **mod migrado** (carrega o Lua real do RankingZ sobre o motor simulado; fluxo, gates, botões, kit ausente, prévias).
   - `python .claude/skills/refugioz-ui/scripts/test_npcz_offline.py`: o mesmo para o **NPCZ** (roster, interação admin/visita, eventos, HUD; stubs mínimos do resto do mod; `D.bar`/`D.chip`; kit ausente sem tentar `require`).
   - `python .claude/skills/refugioz-ui/scripts/test_tst_offline.py`: o mesmo para o **TheSurvivalTriade** (HUD, quadro de missões com todas as páginas, boas-vindas, foco, monitor, painel de admin; **kit ausente** sem tentar `require`).
   - `python .claude/skills/refugioz-ui/scripts/test_refz07_eve_offline.py`: o mesmo para a janela de **EVENTOS** (REFZ07_EVE: resgates com ilustrações exclusivas, cooldown, calendário, atualizações em `RZUI.List`, configurações, admin, kit ausente; prévias com o texto PT-BR real).
   - `python .claude/skills/refugioz-ui/scripts/test_animalinfo_offline.py`: **ficha do animal** (RZ_AnimalInfo): definições REAIS dos animais do jogo, regras de reprodução iguais ao Java (estação, chance, doenças, checklist fêmea/macho, gestação, modo do tempo), 4 abas sem chave sem tradução, 1 só pedido de rede por fêmea, releitura 1x/s, fecha sozinha, menu de clique direito, servidor (limite e distância) e prévias.
   - `python .claude/skills/refugioz-ui/scripts/test_userpanel_offline.py`: **Painel de Utilizador** (botão Client; `Skin/UserPanel.lua`, opção `skin_panels`): carrega o `ISUserPanelUI`/`ISTickBox` REAIS do jogo + botão e caixa de "mods"; faixa de título com linha vermelha, botões vestidos com ícone (sem ícone se o texto não couber), caixas do kit, cliques iguais, desligada = vanilla, erro forçado; prévias `userpanel_skin/vanilla.png`.
   - `python .claude/skills/refugioz-ui/scripts/test_sidebar_offline.py`: **barra lateral** (`Skin/Sidebar.lua`, opção `skin_sidebar`): 27 PNGs × 5 larguras, botões/campos ainda existem no `ISEquippedItem`, nossos Off/On/modos sem tinta, reserva (sem PNG) = ícone do jogo tingido, sem fundo/contorno/linha, desligada volta imagem e tinta, erro → vanilla; prévia `sidebar_preview.png` (vanilla | fechado | aberto).
   - `python .claude/skills/refugioz-ui/scripts/test_rzagenda_offline.py`: **agenda de eventos dos jogadores** (RZ_Agenda): servidor REAL (criar/validar, limite e intervalo, faccao, Vou/Talvez com os nomes, vagas, cancelar, Oficial, avisos 30/5 min, limpeza) + janela sobre o kit (icone `calendar` no HudDock, calendario, proximos, detalhe com quem vai, formulario, escolher ponto no mapa, marcadores, eventos oficiais do REFZ07_EVE), janela redimensionavel (minimo pela fonte, sem corte nem sobreposicao, tamanho lembrado) e previas.
   - `python .claude/skills/refugioz-ui/scripts/check_vanilla_skins.py`: confere no **jogo instalado** que as constantes que as skins reconhecem ainda existem (rode a cada atualização do jogo e ao mexer numa skin; tem de dar tudo `OK`).
   - Se mexeu nos PNGs: `gen_ui_textures.py` / `gen_ui_icons.py` / `gen_ui_art.py` e rode o teste de novo.
   - `python .claude/skills/refugioz-ui/scripts/test_character_offline.py`: skin da **janela do personagem**, carregando o Lua REAL do jogo instalado (informações, habilidades com as barras, proteção) e réplicas para saúde, temperatura e abas; confere ícones, cartões, larguras estáveis, desligada = vanilla e gera uma prévia por aba (`--game` se o jogo estiver em outro lugar).
   - `python .claude/skills/refugioz-ui/scripts/test_apoiador_offline.py`: janela do **Passe e Apoiador** (RZ_Apoiador: cartões clicáveis por estado, resgate, régua, sem passe, rolagem em tela estreita, ilustrações do kit; prévias com o texto PT-BR real).
   - `python .claude/skills/refugioz-ui/scripts/test_perfstorm_offline.py`: janela de **desempenho do servidor** (RZ_PerfStorm, mod Storm: pedido 1x/s so com a janela aberta, aviso "sem servidor", colunas e estados de ms/s, ordenacao/janela/zerar, aba Servidor com cartoes, botao no painel de admin so com GetStatistic; previas de todas as abas).
   - `python .claude/skills/refugioz-ui/scripts/test_protectvehicle_art_offline.py`: ilustrações do kit no **ProtectVehicle** (repositório ao lado, `Workshop/ProtectVehicle`; sem ele o teste pula): garagem e chave na janela de slots, estados vazios e selo do título na janela principal, e nada de arte sem o kit.
   - `python .claude/skills/refugioz-ui/scripts/test_zrz_outpost_admin_offline.py`: **Admin de Outposts** (ZonesRefugioZ: abas Outposts/Templates/Facções/Histórico, busca e filtros, ficha do posto, editor com validação do ID e aviso de alteração não salva, confirmações, ledger de OutCoin, sem o kit abre o painel clássico `ZRZ_OutpostAdminPanelClassic.lua`; prévias de cada aba).
   - `python .claude/skills/refugioz-ui/scripts/test_hud_dock_offline.py`: **barra de ícones do HUD** (ordem por grupo/order, divisor, visible, clique x arrasto, salvar posição, minimizar com soma dos selos, girar, canto CLIENT/ADMIN, cresce para o centro, callback com erro, getItemRect, ids e ordem registrados por RankingZ/FactionsZ/NPCZ/TsT; prévias aberta/dica/minimizada/horizontal).
   - `python .claude/skills/refugioz-ui/scripts/test_zrz_outpost_manager_offline.py`: **Gerenciador do outpost** e **Meus outposts** (ZonesRefugioZ: 6 abas com altura fixa, botoes bloqueados com o motivo, pedidos certos, confirmacoes, somente leitura, fecha se o posto some; resumo da faccao com os mais urgentes primeiro, aviso de energia baixa 1x por posto; loja, visitante, criar posto e contratar; sem o kit abre as classicas; traducoes e previas).
   - `python .claude/skills/refugioz-ui/scripts/test_sjz_overwrite_offline.py`: aviso **"ATENÇÃO!"** do diário (SurvivalJournalZ): servidor + cliente + diálogo REAIS; só avisa quando o diário guarda mais que o personagem, nada é gravado sem o aceite, cancelar libera os botões, com e sem o kit, 3 idiomas.
   - No jogo (debug): abrir a tela, conferir `console.txt` sem erro Lua, testar com fonte pequena e grande.
5. Arquivos em **LF** e com caminhos de `require` idênticos em maiúsculas/minúsculas (o repo usa `* -text`: nada converte fim de linha; servidor Linux diferencia caixa).

## Modos (alvo da skill; ✔ = disponível agora)

- ✔ **nova-interface**: janela/painel novo com `RZUI.Window`, `TabBar`, `Button`, `List`, `Toast` + tokens (use `templates/window.lua`).
- ✔ **novo token / textura / ícone**: `Tokens.lua`; raio novo em `RADII` de `gen_ui_textures.py` + `T.radii`; ícone novo conforme `references/icons.md`.
- ✔ **auditar**: `rzui_lint.py` (heurístico por linha; confira cada achado antes de mudar código de terceiros).
- ✔ **skin-vanilla** para inventário, loot, menu de clique direito, tooltips, pop-ups, tela de morte, moldura e abas de qualquer `ISCollapsableWindow` (personagem, mecânica, construção, crafting…) e listas de saúde/mecânica (receita em `references/skin-recipes.md`).
- ✔ **skin-vanilla** de ~50 painéis com moldura própria (`skin_panels`: usuário, facção, safehouse, comércio, admin, caixas de texto, diário, símbolos do mapa, minimapa) e botões da barra das janelas.
- ⏳ **skin-vanilla** do conteúdo interno do personagem, listas de crafting, chat, hotbar, conteúdo do mapa e janelas de fluidos (siga a receita; adicione a skin, as constantes em `check_vanilla_skins.py` e a réplica em `test_skins_offline.py`). Para **mais painéis** do tipo corpo+contorno: acrescente o nome à lista `PANELS` de `Skin/Panels.lua`; o verificador confere a classe sozinho.
- ✔ **migrar** mod existente para o kit: **RankingZ migrado (piloto)**; roteiro, mapa NeatUI→kit e estado dos demais mods em `references/migration.md`. Antes de migrar, confira `git status` do mod (vários têm trabalho não commitado do dono). Lint W016 = mod com UI sem o kit (aceita dependência soft).

Quando o pedido cair num modo ainda não disponível, diga isso, entregue o que for possível com o kit atual e proponha a próxima fase em vez de improvisar fora do padrão.
