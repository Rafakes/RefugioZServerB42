# Levantamento de interfaces — servidor Dawn of the Dead (DOTD)

Fonte: workshop `3756739806` (pacote Client QoL e mods DOTD irmãos) e mods de UI do mesmo servidor.
Levantamento por leitura do código (nenhum arquivo foi alterado). Uso: referência para desenhar a UI do Refúgio Z.
Não copiar arquivos nem imagens: são de outra equipe.

Legenda do tipo de mudança:
- **SKIN** = janela vanilla continua, só muda o visual (cores, moldura, barra de título, ícones).
- **REFEITA** = a janela vanilla é substituída/reconstruída por uma nova (layout e recursos próprios).
- **NOVA** = janela que não existe no jogo.

---

## 1. Janelas vanilla alteradas

### 1.1 Inventário e loot (`QoLInventory/`)
| Janela / classe | Tipo | O que muda |
|---|---|---|
| `ISInventoryPage` (inventário e loot) | SKIN | moldura, barra de título com linha de destaque, peso, coluna de mochilas |
| `ISInventoryPane` (lista de itens) | SKIN | cores da lista remapeadas na hora do desenho, selecionado x hover distintos, métricas de linha |
| `ISInventoryItem.renderItemIcon` | SKIN | ícone do item |
| `ISInventoryWindowControlHandler` | ajuste | botões de controle (joypad) |
| `ISHotbar` | SKIN leve | itens de roupa locais |
| `ISInventoryTransferAction` | lógica | fila/limite de transferência (não é visual) |

### 1.2 Janela do personagem (`CharacterInfo/`)
| Aba | Arquivo | Tipo |
|---|---|---|
| Info do personagem (`charScreen`) | CharacterInfoLayout | REFEITA (+ idade, Collection Log) |
| Skills (`characterView`) | CharacterInfoSkills | REFEITA |
| Saúde (`healthView`) | CharacterInfoHealth | REFEITA |
| Roupas / temperatura (`clothingView`) | CharacterInfoTemperature | REFEITA |
| Proteção (`protectionView`) | CharacterInfoProtection | REFEITA |
| Moldura e barra de abas (`ISCharacterInfoWindow`) | CharacterInfoPanel / Repaint | SKIN |
| Efeitos dos traits | CharacterInfoTraitEffects | NOVA (dados extras) |

Cada aba é protegida: se der erro, volta ao vanilla (`protectView`).

### 1.3 Veículos
| Janela | Tipo | O que muda |
|---|---|---|
| Mecânica de veículo (`ISVehicleMechanics`) | REFEITA (substitui a classe) | status, lista única de peças com busca/filtros, requisitos, lista de compras, "Fix What I Can" |
| `ISCarMechanicsOverlay` | ajuste | overlay da mecânica |
| Buzina de veículo | NOVA | `VehicleHorns_Client` |

### 1.4 Crafting e construção
| Janela | Tipo |
|---|---|
| `ISBuildWindow` (menu de construção) e `ISHandcraftWindow` (crafting) — moldura | SKIN |
| `ISCraftBenchPanel` / `ISCraftInventoryPanel` / `ISRecipeScrollingListBox` / `ISTiledIconListBox` | SKIN |
| `ISEntityUI.OpenBuildWindow/OpenHandcraftWindow` → "Workbench" (`QoLWorkbench/`, 11 arquivos) | REFEITA |
| `ISEntityWindow` (forjas, fornos, teares) | SKIN |

### 1.5 Menus, tooltips e pop-ups
| Elemento | Tipo |
|---|---|
| Menu de clique direito (`ISContextMenu`) — moldura arredondada, cor, ícones nos verbos vanilla (Eat, Drop, Wear…) | SKIN |
| Tooltip de item (`ISToolTipInv`) e tooltip simples (`ISToolTip`) | SKIN (só a caixa) |
| Pop-ups sim/não e digitar nome (`ISModalDialog`, `ISTextBox`) | SKIN (opcional) |
| Barra de quantidade (`QoLQuantityBar`), pesquisa de lugar/dono | NOVA |

### 1.6 Outras janelas vanilla com skin (`QoLVanillaWindowSkin`)
Fogueira (`ISCampingInfoWindow`), churrasqueira (`ISBBQInfoWindow`), cocho (`ISFeedingTroughUI`), rastros (`ISAnimalTracksUI`), mídia (`ISMediaInfo`), emotes (`ISUIEmoteConfig`), maquiagem (`ISMakeUpUI`), diário (`ISUIWriteJournal`), genoma (`ISAnimalGenomeUI`), galinheiro (`ISHutchUI`), gancho de açougue (`ISButcherHookUI`), rádio (`ISRadioWindow`), 2 diálogos de mapa (`ISMapSymbolDialog`, `ISTextBoxMap`), fluidos (`ISFluidInfoUI`, `ISFluidTransferUI`), guia de sobrevivência.

### 1.7 Mundo, mapa e sistema
| Janela | Tipo | Detalhe |
|---|---|---|
| Tela de morte (`ISPostDeathUI`) | SKIN | `QoLDeathScreen` |
| Minimapa (`ISMiniMapOptionsPanel`, `QoLMinimapDock`) | SKIN / dock | |
| Mapa-múndi (`ISWorldMap`) | ajuste | marcadores de negócios e eventos |
| Painel do usuário `ISUserPanelUI` | ajuste | botões extras (Discord, Connection Info, facção); botão de ticket removido |
| Facção (`ISFactionUI`), safehouse (`ISSafehouseUI`), criar facção | REFEITAS | `CQFactionUI`, `CQSafehouseUI`, `CQSafehouseTodoUI`, `CQCreateFactionUI` |
| Opções do servidor (`ISServerOptions`) | REFEITA | `CQServerOptionsUI` |
| Troca entre jogadores (`ISTradingUI`, `ISTradingUIHistorical`) | REFEITAS | `CQTradingUI`, `CQTradeLogUI` |
| Chat (`ISChat`) | SKIN + comandos | /suicide, /unflip, /unstuck, estatísticas |
| Notificações no canto (toasts) | NOVA | `QoLToastAnchor`, ancorados ao lado dos moodles |
| Moodles | mods à parte | `DOTD_Moodles` (coluna própria), `redrawnmoodles`, `moodlesinlua` |

### 1.8 Fazenda, pesca, coleta, armadilhas
| Janela | Tipo |
|---|---|
| Fazenda (`ISFarmingWindow`, `ISFarmingInfo`) + tooltip | REFEITA (`FarmingEnhanced`) |
| Pesca (`ISPickupFishAction`, janela de pesca) | REFEITA (`FishingEnhanced`) |
| Coleta (`ISSearchWindow`, `ISZoneDisplay`, `ISForageAction`) | REFEITA (`ForagingEnhanced`, `ForagingStrip`) |
| Armadilhas | NOVA (`TrappingEnhanced`, `TrapWatchWindow`) |
| Animais (`ISAddDesignationAnimalZoneUI`, `ISPetAnimal`) | REFEITA (`AnimalInfoPanel/`, 6 arquivos) |
| Gerador | REFEITA (`GeneratorInfoPanel`) |
| Roupas — inspeção (`ClothingInspect/`) | NOVA/REFEITA |

---

## 2. Interfaces totalmente novas (não existem no jogo)

**Infra:** UI Framework (bandeja de ícones com abas que outros painéis encaixam) · `QoLWindowChrome` (moldura única de janela) · `ClientQoL_CustomUI` (liga/desliga por opção) · `QoLVirtualList` · `QoLStepWizard`.

**Social / economia:** Leilão (8 telas) · Negócios (10 telas) · Recrutamento de facção (10 telas) · Caixa de entrada · Quadro de avisos (`InfoBoard`) · Estatísticas + ranking (`StatsPanelUI` e variações) · Collection Log · Event Finder (7 telas) · Marcador de morte.

**Veículos / serviços:** Procurar carona (`FindRide`, 6 telas) · Encontrar/recuperar veículo (`FindVehicle`) · Serviços de veículo (`VehicleServicesPanel`, assistente em passos).

**Staff:** Relatórios admin (9 painéis) · Meus relatórios · Safehouse Planner (6 telas) · Remoção de tiles (4 telas) · AdminQoL (scoreboard, spawn de veículo, listas de safehouse/facção).

**Informação:** Guia de campo (receitas e itens) · Catálogo de base · Dicas e boas-vindas (`TipsNotify`) · Info de conexão · Coordenadas (HUD) · Rota (`QoLRouteHUD`) · Mapa de escolha · Mini-jogos (`Games/`: Four of a Kind, Higher/Lower, Guess the Word, Plushie Pairs, Plushie Pulls).

---

## 3. Mods DOTD irmãos que também mexem na UI
| Mod | O que faz |
|---|---|
| `DOTD_Chat` | chat com tema, abas por canal, status, cores, emojis |
| `DOTD_Bulletin` | marcadores e mural no mapa (`ISWorldMap`) |
| `DOTD_DiscordMenu` | banner do Discord no menu ESC |
| `DOTD_Moodles` | coluna própria de moodles |
| `sa_DOTD_SSR_UI_B42` | refaz a UI das quests SSR (navegador, diário, diálogo, troca, HUD) |
| `AdminQoL` | ferramentas de admin |
| `dotd_media` / `sa_DOTD_core_B42` | imagens e assets (212 PNGs no core) |

---

## 4. Técnicas que valem copiar (ideia, não código)
1. **Recolorir na hora do desenho** em vez de copiar o arquivo vanilla (`ISInventoryPane.renderdetails`: troca ~8 cores). Dois mods não brigam e o jogo continua mandando na lógica.
2. **Chamar o original e depois reaplicar o visual** (`Vanilla_createChildren(self)` e então o skin).
3. **`protectView`**: se o skin falhar, volta ao vanilla sem quebrar a janela.
4. **Uma opção por módulo** em Mod Options, para ligar/desligar sem reiniciar.
5. **Moldura única (`QoLWindowChrome`)**: toda janela, nova ou vanilla, usa a mesma barra de título, X, botão minimizar e linha de destaque.
6. **Bandeja de ícones** (UI Framework) onde cada painel novo se encaixa.
7. **Toasts ancorados** ao lado dos moodles, perguntando a posição ao jogo em vez de fixar pixels.
8. **Skin "só vestir"**: janelas vanilla recebem moldura sem mudar layout (`band = "full"` ou `"keep"`).

## 5. Sugestão de ordem para o Refúgio Z
1. Moldura + tema (paleta, fontes, ícones) e bandeja de ícones.
2. Skin de inventário/loot, menu de clique direito, tooltips, chat.
3. Janela do personagem (5 abas) e mecânica de veículo.
4. Painéis próprios do servidor (ranking, mural, facções, loja, missões) — vários já existem no repo como mods próprios (RankingZ, TheSurvivalTriade, SurvivalJournalZ…).
