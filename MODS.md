# Mapa dos mods do Refúgio Z

O que cada mod deste pacote faz, em que ele mexe e o que precisa sair junto quando outro mod for removido.

- Pacote: Workshop `3774612039`, pastas em `Contents/mods/`
- Levantado em 2026-12-23, lendo o código dos mods e as cópias da Workshop instaladas no PC. Não confere com a lista `Mods=` do servidor, que não está aqui.
- Este arquivo fica fora de `Contents/`, então não vai para a Workshop.

**Índice**

1. [Vou remover um mod: o que sai junto?](#1-vou-remover-um-mod-o-que-sai-junto)
2. [Correções de outros mods, em detalhe](#2-correções-de-outros-mods-em-detalhe)
3. [Correções e ajustes do jogo base](#3-correções-e-ajustes-do-jogo-base)
4. [Mods próprios do servidor](#4-mods-próprios-do-servidor)
5. [Conteúdo: itens, roupas, veículos e mapa](#5-conteúdo-itens-roupas-veículos-e-mapa)
6. [Quem mexe na mesma coisa](#6-quem-mexe-na-mesma-coisa)
7. [Quem usa quem](#7-quem-usa-quem)
8. [Como manter este arquivo](#8-como-manter-este-arquivo)

---

## 1. Vou remover um mod: o que sai junto?

Procure na primeira coluna o mod que vai sair.

| Se remover este mod | ID | Workshop | Faça isto no nosso pacote |
|---|---|---|---|
| Better Safehouse | `BetterSafehouse` | 3634569678 | Remover **REFZ02**. Atenção: ele também leva a liberação de admin do Container Protection |
| Container Protection Enhanced | `ContainerProtectionEnhanced` | 3685991270 | Nada obrigatório. Dá para apagar só o arquivo `REFZ02_ContainerProtectionAdmin.lua` do **REFZ02** |
| Mattnetic's Halloween Event | `HalloweenEvent` | 3816642421 | Remover **REFZ_HalloweenFix**. O **RZHalloween** fica, é outra coisa (roupas nossas) |
| Knox Buildworks | `KnoxBuildworks` | 3772269882 | Remover **REFZ_KnoxSyncFix** |
| Project Iron: One Last Rep (SweatWorkz) | `SweatWorkz` | 3830338118 | Remover **REFZ_SweatWorkzFix** |
| Escape From Tarkov Backpacks | `EFTBP` | 3432928943 | Remover **PacthEFTB** |
| Gunworks | `SWMG` | 3722064198 | Remover **REFZ_SilenciadorFix**. O Guns of Marz também usa o Gunworks |
| Guns of Marz | `GunsOfMarz` | 3722134990 | Remover **REFZ_SilenciadorFix** e **WeaponSkinShop**. Rever também os itens `MarzGuns.*` no loot dos postos (ZonesRefugioZ) e nas recompensas do REFZ07_EVE |
| Guns of Tien | `GoMExtensionGunsOfTien` | 3820183693 | Nada. O REFZ_SilenciadorFix só o usa para a ordem de carregamento |
| damnlib (that DAMN Library) | `damnlib` | 3171167894 | Remover **REFZ06**, **REFZ09_FixKI5** e **REFZ_VeiculosExclusivos**. Rever os itens `damnCraft.*` e `USMIL.*` no **TheSurvivalTriade** (`TsT_Items.lua`, `TsT_Missions.lua`). Os carros KI5 também dependem dele |
| '69 Charger, '78 Countach, '87 B700 ou '95 Impreza | ver seção 2 | ver seção 2 | Tirar o ID do `require=` do **REFZ09_FixKI5** (nos dois `mod.info`). O código já pula o carro que faltar |
| Qualquer carro usado nos exclusivos | ver seção 5 | ver seção 5 | Tirar do **REFZ_VeiculosExclusivos** os veículos feitos sobre ele e o ID do `require=` |
| RefugeZ Vehicle Pack | `RZVehicles` | 3846243920 | Idem: BMW M4 Forte, MAZ Forte, R34 Kitsune e Challenger 2015 HELL |
| Project RV Interior | `PROJECTRVInterior42` | 3543229299 | Nada obrigatório. `REFZ_GERAL_RVFix.lua` e a parte de RV da manutenção (**REFZ_GERAL**) ficam sem uso |
| Server Shop | `ServerShop` | 3638990871 | Nada quebra na carga, mas param os vouchers e zPoints do **REFZ07_EVE** e **RZ_Apoiador**, a loja de zPoints dos personagens do **NPCZ** e a compra de skins do **WeaponSkinShop** |
| Survivor Shop | `SurvivorShop` | 3725355979 | Param as cobranças de comércio e postos (**ZonesRefugioZ**), o prêmio em dinheiro do **FactionsZ** e a aba Comércio do **RankingZ** |
| Bus Stop Fast Travel | `BusStop.*` (itens) | 3711522956 | Trocar a passagem de ônibus nas recompensas do **REFZ07_EVE** (`Shared.lua`) |
| Spiffomon 3D | `SPF.*` (itens) | 3522453285 | Trocar a `SPF.SpiffoBox` nas recompensas do **REFZ07_EVE** |
| RefugeZ Capes | `RefugeZCapes.*` (itens) | 3808003870 | Trocar as duas capas nas recompensas do **REFZ07_EVE** |
| Lifestyle: Hobbies | `Lifestyle.*` (itens) | 3403870858 | Rever `Lifestyle.paintPalette` no **TheSurvivalTriade** (`TsT_Items.lua`) |
| '04 Touran, '93 Taurus, '96 Saturn, '91 Geo Metro ou '73 GT-R | revistas `Base.*Magazine` | 3478633453, 3088951320, 3679880253, 3008795514, 3743371090 | Rever a revista do carro no **TheSurvivalTriade** (`TsT_Items.lua`) |
| Storm | `storm-core-b42` | 3670772371 | **RZ_PerfStorm** perde a função. O **RZ_AccountLookup** mantém o painel, mas perde as regras de login e a chave exata por SteamID |

> A tabela cobre o que está escrito no código. Configurações salvas no servidor (lojas, personagens do NPCZ, loot dos postos editado no jogo, `REFZ07_EVE.ini`) também podem citar itens de outros mods e precisam ser conferidas lá.

E dentro do próprio pacote:

| Se remover este mod nosso | O que acontece |
|---|---|
| **RZ_UIKit** | É a base visual. **RZ_Agenda**, **RZ_AnimalInfo** e **RZ_PerfStorm** o exigem (`require=`). Nos mods que o usam de forma opcional, as janelas ficam simples ou não abrem (seção 7) |
| **NPCZ** | Os postos do ZonesRefugioZ ficam sem NPCs. Param a caça a NPCs e o vendedor do TheSurvivalTriade e a aba NPCs do RankingZ |
| **ZonesRefugioZ** | O FactionsZ perde a pontuação de postos. O Survivor Shop também tem integração com os pontos de comércio |
| **TheSurvivalTriade** | RankingZ perde Fama e Missões; FactionsZ perde os pontos de missão |
| **RankingZ** / **RZ_Apoiador** | O RefugioZChat perde a tag do top 3 / deixa de ler as liberações manuais do passe |

---

## 2. Correções de outros mods, em detalhe

Tipos de correção, do mais frágil ao mais tranquilo:

- **Substitui arquivo**: tem um arquivo com o mesmo caminho do original. Precisa carregar **depois** dele e esconde qualquer atualização daquele arquivo.
- **Redefine receita**: repete a receita com o mesmo nome. Também esconde mudanças do autor.
- **Embrulha função**: chama a função original e muda só um pedaço. Aguenta melhor as atualizações.

### REFZ02 — Better Safehouse e Container Protection
- **Corrige:** `BetterSafehouse` (exigido) e `ContainerProtectionEnhanced` (opcional)
- **Lado:** cliente
- **Tipo:** embrulha função
- **O que faz:**
  1. `REFZ02_BetterSafehousePatch.lua`: mostra "Quer ampliar mais sua base? Seja apoiador" para o cargo `user`, no painel da safehouse e na janela de redimensionar.
  2. `REFZ02_ContainerProtectionAdmin.lua`: libera o cargo `admin` do bloqueio de pegar, girar, desmontar e consertar containers.
- **Mexe em:** `BSBetterSafehousePanel`, `BSExpansionSafehouseWindow`, `ContainerProtectionShared.isRVInteriorZone` e `getSandboxBool`
- **Rever se:** o Better Safehouse mudar o layout das janelas, ou o Container Protection ganhar exceção própria para admin.

### REFZ06 — XP do tecido de banco KI5
- **Corrige:** `damnlib`
- **Tipo:** redefine receita
- **O que faz:** baixa o XP de Costura para 0,15 por fabricação nas receitas `damnCraftMakeSeatFabricFromFabricRoll` e `damnCraftMakeSeatFabricFromBurlapTowel`.
- **Rever se:** o damnlib mudar os ingredientes dessas receitas. A nossa versão continua valendo no lugar da dele.

### REFZ09_FixKI5 — desempenho e gesso dos KI5
- **Corrige:** `damnlib` e quatro carros: `69charger` (3631989559), `78lamboCountach` (3726526329), `87fordB700` (3110911330), `95impreza` (3647735736)
- **Lado:** servidor
- **Tipo:** embrulha ou troca função
- **O que faz:**
  - `Server.lua`: faróis escamoteáveis e venezianas são checados no máximo 2 vezes por segundo, e só com o jogador num veículo.
  - `DAMNDoorSyncPatch.lua`: a animação de porta vai só para quem está a até 150 quadrados, em vez de todos os jogadores online.
  - `DAMNMoldFix.lua`: corrige a moldagem em gesso, que sumia com a peça nova e só mostrava a original depois de relogar.
  - `ForcedSpawns.lua`: confere os veículos fixos uma vez por chunk, não por quadrado.
- **Mexe em:** `DAMN.ServerHandlers.syncPartAnimation`, `DAMN.Spawns.checkSquare`, `ISHandcraftAction.performRecipe`
- **Rever se:** o damnlib atualizar. Procure `[REFZ09_FixKI5] AVISO` no log do servidor: indica um patch que não achou a função.

### REFZ_HalloweenFix — desempenho do Halloween Event
- **Corrige:** `HalloweenEvent`
- **Lado:** principalmente servidor
- **Tipo:** embrulha função e troca eventos
- **O que faz:** o mod original varre todo quadrado carregado, mesmo com o evento desligado. O patch procura só os caixões, responde às consultas de fantasia com um índice e reduz a busca de itens no chão.
- **Mexe em:** `HalloweenEvent.Items.CoffinPlacement.scan`, `Items.Runtime.scanSquare`, `HalloweenEvent.Server.handleAdminCommand`

### REFZ_KnoxSyncFix — Knox Buildworks no multiplayer
- **Corrige:** `KnoxBuildworks`
- **Lado:** cliente e servidor
- **Tipo:** **substitui arquivo** `media/lua/shared/KnoxBuildworks/World/LoadedObjects.lua`
- **Ordem:** carregar **depois** do KnoxBuildworks
- **O que faz:** sincroniza os blueprints compartilhados quando o jogador chega perto, evita o acúmulo de memória dos tambores no cliente e reduz a varredura de quadrados.
- **Rever se:** o Knox mudar `LoadedObjects.lua`, `FluidContainers.lua` ou `WellSystem.lua`. Se o log disser "LoadedObjects.lua original em uso", a ordem está errada.

### REFZ_SweatWorkzFix — racks de academia
- **Corrige:** `SweatWorkz`
- **Lado:** servidor
- **Tipo:** **substitui arquivo** `media/lua/server/SweatWorkz_GymRacks.lua`
- **Ordem:** carregar **depois** do SweatWorkz
- **O que faz:** enche os racks de academia como antes, mas sem olhar todos os objetos de todo quadrado carregado.
- **Rever se:** o SweatWorkz mudar esse arquivo.

### REFZ_SilenciadorFix — desgaste dos silenciadores
- **Corrige:** `SWMG` e `GunsOfMarz` (exigidos); vale também para o Guns of Tien
- **Tipo:** embrulha função
- **Sandbox:** `REFZ_SilenciadorFix` — desgaste reduzido (padrão, 10 vezes menos) ou silenciador que não gasta
- **Mexe em:** `AttachmentsDurability.RollConditionLowering`
- **Ordem:** depois das armas (já está em `loadModAfter`)

### PacthEFTB — mochilas do Tarkov
- **Corrige:** `EFTBP`
- **Tipo:** redefine receita (o arquivo repete as 13 receitas do original)
- **O que faz:** exige Costura 10, em vez de 4, nas mochilas RUSH100 e Raid. As outras 11 receitas estão iguais às do original.
- **Rever se:** o autor mudar qualquer uma das 13 receitas.

### REFZ_GERAL — parte do RV interior
- **Ajusta:** Project RV Interior (`PROJECTRVInterior42`, opcional)
- **Lado:** servidor
- **O que faz:** `REFZ_GERAL_RVFix.lua` dá um ID fixo por jogador, para o mod não criar uma entrada nova a cada visita. `REFZ_GERAL_Manutencao.lua` limpa as entradas antigas quando o servidor sobe.
- O resto do mod está na seção 3. Existe também o mod externo `RVpatchfix` (3725024999), que mexe no mesmo RV.

---

## 3. Correções e ajustes do jogo base

Estes não dependem de outros mods. A pergunta aqui é: **o jogo já corrigiu isso?**

| Mod | Lado | O que faz | Quando rever ou remover |
|---|---|---|---|
| **REFZ_HutchFix** | cliente | Evita que o jogador caia no menu ao sair de perto de um galinheiro (erro do 42.21) | Quando o jogo corrigir `IsoHutch.removeFromWorld` |
| **REFZ08** | servidor | Limita as rolagens de loot dos containers (sandbox `MaxRolls`, padrão 1). Vale para o loot de todos os mods registrado nas tabelas do jogo | Se o loot geral for rebalanceado |
| **REFZ_SemDinheiroLoot** | servidor | Define a porcentagem de dinheiro em containers e zumbis. Padrão: nada em containers, normal em zumbis | Se a economia mudar |
| **RZ_SafeLogin** | cliente | Zumbis não atacam quem acabou de entrar, até o jogador agir. Substitui o Safe User Login; não use os dois | Se o jogo ganhar proteção própria |
| **REFZ_GERAL** | os dois | Marca do servidor na tela de carregamento, banner do Discord no ESC, limpeza de plantas destruídas no save e ajuste do RV (seção 2) | As texturas `ui/Progress/*` substituem as do jogo |
| **REFZ03** | os dois | Desconecta jogadores parados, com aviso. Admin não é afetado | — |
| **REFZ01** | os dois | Janela do gerador com área, autonomia e aparelhos; gerador infinito controlado por admin | Se o jogo mudar `ISGeneratorInfoWindow` |
| **Vehicle Respawn Refugio** | os dois | Controla o surgimento e o respawn de veículos, com lista de bloqueio. Pode desligar as histórias de veículos do jogo | Ao instalar outro mod de spawn de veículos |

---

## 4. Mods próprios do servidor

### Interface
| Mod | O que faz | Observação |
|---|---|---|
| **RZ_UIKit** | Kit visual e aparência das janelas do jogo (inventário, menus, mecânica, painel admin, equipamento, barra de ícones) | Primeiro suspeito quando uma janela do jogo fica estranha. Cada aparência liga e desliga em Mod Options |
| **RefugioZChat** | Chat com abas por canal, balões, "digitando...", menções e tags | Embrulha o `ISChat` do jogo; conflita com outros mods de chat |
| **RZ_AnimalInfo** | Ficha do animal: saúde, fome, gestação e o que falta para engravidar | Exige RZ_UIKit |
| **RZ_Agenda** | Eventos marcados pelos jogadores, com mapa e avisos | Exige RZ_UIKit |

### Progressão, facções e eventos
| Mod | O que faz | Observação |
|---|---|---|
| **TheSurvivalTriade** | Três caminhos, missões, fama e eventos. ID real: `TheSurvivalTriadeQuest` | Fonte de dados do RankingZ e do FactionsZ |
| **RankingZ** | Ranking: Top, Fama, Missões, Zumbis, Tempo, NPCs e Comércio | Abas dependem de TheSurvivalTriade, NPCZ e Survivor Shop |
| **FactionsZ** | Ranking, recrutamento, cofre e temporadas das facções nativas | Não substitui as facções do jogo |
| **REFZ07_EVE** | Resgates diários, calendário de eventos e novidades | Menu ESC e F8. Vouchers usam o Server Shop |
| **RZ_Apoiador** | Passe da temporada e vitrine dos benefícios de apoiador | Menu ESC e F9. Não dá o cargo nem amplia a safehouse |
| **SurvivalJournalZ** | Diários que recuperam habilidades e receitas após a morte | Avisa o NoCheat para o XP recuperado não virar alerta |

### Mundo
| Mod | O que faz | Observação |
|---|---|---|
| **ZonesRefugioZ** | Zonas (proteção, PvP, loot, zumbis, radiação, caça), postos avançados e pontos de comércio | O mod que mais intercepta ações do jogador (seção 6). Também grava áreas para o wipe do Aurora |
| **NPCZ** | NPCs persistentes, personagens com diálogo e eventos de bandidos | Base usada por ZonesRefugioZ e TheSurvivalTriade |
| **RZ_Padlock** | Cadeado com senha em portas | — |

### Administração e segurança
| Mod | O que faz | Observação |
|---|---|---|
| **NoCheat** | Registra evidências de trapaça no servidor | Tem listas com comandos de vários mods. Ao **adicionar ou trocar** um mod, revise `00_NoCheat_Shared.lua` |
| **RZ_AccountLookup** | Contas por SteamID, limite de contas e senha esquecida | O painel é Lua; as regras de login precisam do Storm |
| **RZ_PerfStorm** | Mostra o que pesa no servidor: Lua, comandos, ModData e TPS | Exige Storm no servidor e RZ_UIKit |
| **RZ_ServerPulse** | Diagnóstico **temporário** de travadas e tráfego | Embrulha `ModData.transmit`. Candidato a sair, já que o RZ_PerfStorm cobre boa parte |

---

## 5. Conteúdo: itens, roupas, veículos e mapa

Remover um destes apaga do save os itens, veículos ou construções que ele criou.

| Mod | O que adiciona | Depende de | Observação |
|---|---|---|---|
| **WeaponSkinShop** | Skins e maestria para 70 armas | `GunsOfMarz`; Server Shop opcional | Há outra cópia na pasta `Workshop/Weapon Skin Shop` com o **mesmo ID**. Não ative as duas |
| **REFZ_VeiculosExclusivos** | Variantes exclusivas de veículos | `damnlib` e os carros abaixo | Reaproveita modelo, blindagem e diagrama do carro original |
| **REFZ04** | Kit Neon para veículos | — | Acrescenta uma peça a todo veículo com motor e bateria. Exige o arquivo de licença `RefugioZ/license.ini` no servidor |
| **RZHalloween** | Roupas e fantasias próprias | Viewpoint opcional | **Não** é o Halloween Event |
| **ColdArmsOfChina - TAC** | Armas brancas táticas | — | Mod de terceiros migrado para a B42 |
| **FoodDrying** | Secagem de alimentos. ID real: `FoodDryingREF` | — | Redefine as tags de 91 itens do jogo; pode conflitar com mods que alteram a mesma comida |
| **REFZ_CalmanteAnimal** | Calmantes para animais estressados | — | Usa o menu do animal, como o RZ_AnimalInfo |
| **Willowbrook Bastion!** | Mapa a oeste de Muldraugh, armas e equipamentos. ID real: `WillowbrookBastionREF` | — | Incompatível com `Willowbrook Bastion! 2`. Altera a barra de habilidades, a dica de itens e a tela de mods. As células do mapa são 33–37 x 37–39 |

### Carros usados pelo REFZ_VeiculosExclusivos

| ID exigido | Workshop | Veículos nossos que saem junto |
|---|---|---|
| `KI5campers` | 3670064951 | Trailers Scamp 13, Scamp 16 e Bambi |
| `91geoMetro` | 3008795514 | Metros (Marquinhos, Future, Chapo, Zebra) |
| `73nissanGTR` | 3743371090 | GT-R 73 (Exclusive, Rosa Cromado, Corrida, Forte) |
| `84merc` | 2805630347 | Mercedes LWB (Caçador, Tóxico) |
| `70fordEscort` | 3670063857 | Escort (Wagons e Fada) |
| `92nissanGTR` | 2846036306 | GT-R 92 (Exclusive, PulseGlow, Militar, Alek) |
| `89trooper` | 2932549988 | Trooper Refúgio Z |
| `87fordB700` | 3110911330 | B700 (Forte, Rosewood Hogs, Caravana e outros) |
| `84gageV300` | 3171184800 | LAV-300 (Forte, Aniver) |
| `62daimlerFerret` | 3787530735 | Ferret |
| `88chevyS10` | 2886832936 | S10 |
| `92amgeneralM998` | 2642541073 | M998 (militares e Neon) |
| `63Type2Van` | 3041122351 | Kombis Apocalypse (HELL, Risperidona, Neon) e Reggae |
| `63beetle` | 3005903549 | Fuscas ChronuS e Buggy |
| `69fordMustang` | 3756938756 | Mustangs Alek |
| `93fordF350` | 3073430075 | F-350 Takahashi |
| `69mini` | 2937786633 | Mini Gigi |
| `93chevySuburban` | 3152529790 | Silverado Ranger Alek |
| `97bushmaster` | 2897390033 | Bushmaster (HELL, Cyber, Alek) |
| `78lamboCountach` | 3726526329 | Countach (Vice, Miami, Hell Riff, Reggae) |
| `96lancerEVO` | 3647736504 | Lancer Takahashi |
| `70dodge` | 2873290424 | Challenger 70 Alek |
| `RZVehicles` | 3846243920 | BMW M4 Forte, MAZ Forte, R34 Kitsune, Challenger 2015 HELL |

---

## 6. Quem mexe na mesma coisa

Quando algo quebrar, comece por aqui. Vários mods na mesma função costumam conviver, porque cada um chama o anterior, mas são os primeiros suspeitos.

| Sintoma ou área | Função do jogo | Mods do pacote | Mods externos conhecidos |
|---|---|---|---|
| Não consigo pegar, girar ou desmontar móvel | `ISMoveablesAction.isValid` | ZonesRefugioZ (zonas, postos, comércio) | ContainerProtectionEnhanced (REFZ02 libera o admin) |
| Não consigo mover ou pegar item | `ISInventoryTransferAction`, `ISGrabItemAction` | ZonesRefugioZ | — |
| Não consigo construir ou destruir | `ISBuildingObject`, `ISBuildIsoEntity`, `ISDestroyStuffAction`, `ISDestroyCursor` | ZonesRefugioZ, RZ_Padlock | — |
| Não consigo reivindicar safehouse | `onTakeSafeHouse` | ZonesRefugioZ | BetterSafehouse |
| Botões do painel de admin | `ISAdminPanelUI` | RZ_AccountLookup, RZ_PerfStorm, RZ_ServerPulse, TheSurvivalTriade, ZonesRefugioZ, RZ_UIKit | — |
| Menu ESC | `MainScreen` | REFZ07_EVE, RZ_Apoiador, REFZ_GERAL | Server Shop |
| Mapa-múndi | `ISWorldMap` | RZ_Agenda, TheSurvivalTriade, ZonesRefugioZ | — |
| Dica (tooltip) de item | `ISToolTipInv.render` | SurvivalJournalZ, Willowbrook Bastion!, RZ_UIKit | — |
| Menu do animal | `AnimalContextMenu` | REFZ_CalmanteAnimal, RZ_AnimalInfo | — |
| Menu radial do veículo | `ISVehicleMenu.showRadialMenu` | REFZ04, REFZ_VeiculosExclusivos | — |
| Janela de mecânica | `ISVehicleMechanics` | REFZ04, RZ_UIKit | damnlib |
| Gerador | `ISGeneratorInfoWindow`, ações de gerador | REFZ01, ZonesRefugioZ | — |
| Combustível | `ISRefuelFromGasPump`, `ISTakeFuel` | ZonesRefugioZ | Survivor Shop (economia de combustível) |
| Loot a menos ou a mais | tabelas de loot, `OnFillContainer` | REFZ08, REFZ_SemDinheiroLoot, ZonesRefugioZ | mods que adicionam loot |
| Fabricação | `ISHandcraftAction.performRecipe` | REFZ09_FixKI5 | — |
| Pesca | `ISPickupFishAction`, `Fishing.Handler` | TheSurvivalTriade, NPCZ | — |
| Chat | `ISChat` | RefugioZChat | — |
| Carregamento de quadrados (desempenho) | `LoadGridsquare` | RZ_Padlock, REFZ_KnoxSyncFix | HalloweenEvent, KnoxBuildworks, SweatWorkz, damnlib (reduzidos pelas nossas correções) |

---

## 7. Quem usa quem

"Opcional" quer dizer que o mod carrega sem o outro, mas perde aquela parte.

| Mod | Exige | Usa se existir |
|---|---|---|
| FactionsZ | — | RZ_UIKit, ZonesRefugioZ, TheSurvivalTriade, Survivor Shop |
| NPCZ | — | RZ_UIKit, Server Shop, TheSurvivalTriade, REFZ07_EVE, Guns of Marz, RZ_AccountLookup com Storm |
| NoCheat | — | Listas de comandos e itens de vários mods |
| RankingZ | — | RZ_UIKit, TheSurvivalTriade, NPCZ, ZonesRefugioZ, REFZ07_EVE, Survivor Shop, RZ_AccountLookup com Storm |
| REFZ01, RZ_Padlock | — | RZ_UIKit |
| REFZ07_EVE | — | RZ_UIKit, Server Shop; itens de Guns of Marz, SurvivalJournalZ, Bus Stop, Spiffomon e RefugeZ Capes |
| RefugioZChat | — | RZ_UIKit, RankingZ, RZ_Apoiador |
| RZ_Agenda | RZ_UIKit | REFZ07_EVE |
| RZ_AnimalInfo | RZ_UIKit | — |
| RZ_Apoiador | — | RZ_UIKit, Server Shop |
| RZ_PerfStorm | RZ_UIKit, Storm no servidor | — |
| SurvivalJournalZ | — | RZ_UIKit, NoCheat |
| TheSurvivalTriade | — | RZ_UIKit, NPCZ, Server Shop, REFZ07_EVE, RZ_AccountLookup com Storm; itens do damnlib, do Lifestyle e de carros KI5 |
| WeaponSkinShop | Guns of Marz | Server Shop, ZonesRefugioZ, Viewpoint |
| ZonesRefugioZ | — | RZ_UIKit, NPCZ, Survivor Shop, Guns of Marz (loot), Aurora |

Mods nossos que ficam em **outras pastas** da Workshop e usam este pacote:

- **Survivor Shop:** NPCZ, ZonesRefugioZ, RankingZ, RZ_UIKit e RZ_AccountLookup
- **Server Shop, Protect Vehicle e Vehicle Skin Changer (VCS):** RZ_UIKit

---

## 8. Como manter este arquivo

**Ao criar uma correção nova**, acrescente:
1. Uma linha na seção 1, com o ID e o número da Workshop do mod corrigido.
2. Um bloco na seção 2: o que corrige, tipo, em que mexe e quando rever.
3. A função na seção 6, se outro mod também mexer nela.

**Ao remover um mod:**
1. Procure o nome dele neste arquivo inteiro, não só na seção 1.
2. Faça backup do save.
3. Tire o mod e as correções dele juntos de `Mods=`, e o número dele de `WorkshopItems=`.
4. Suba o servidor e procure por `ERROR`, `require` e o nome do mod no log.
5. Atualize este arquivo.

**Quando um mod corrigido atualizar**, veja primeiro os que substituem arquivo ou receita: **REFZ_KnoxSyncFix**, **REFZ_SweatWorkzFix**, **PacthEFTB** e **REFZ06**.
