# Plano — RZ_AnimalInfo (ficha do animal para jogadores)

Mod novo do Refúgio Z (B42, `versionMin=42.13.0`, `require=RZ_UIKit`): qualquer jogador abre uma **ficha bonita** de um animal e vê stats, disorders (doenças genéticas), gestação e **o que falta para engravidar**, com a regra do tempo do servidor explicada na tela.

Pesquisa feita em `projectzomboid.jar` (decompilado: `IsoAnimal`, `AnimalData`, `DesignationZone(Animal)`, `IsoHutch`, `AnimalPacket`) e no Lua do jogo (`ISAnimalUI.lua`, `Definitions/animal/*.lua`, `AnimalGenomeDefinitions.lua`).

---

## 1. O que o jogo já faz (fatos verificados)

### 1.1 Dados já chegam ao cliente — sem comando nosso
`AnimalPacket` (sincronização vanilla) envia ao cliente: idade, peso, leite, lã, **estresse, saúde, fome, sede**, aceitação, `pregnantTime`, `fertilizedTime`, `lastImpregnateTime`, flags `pregnant`/`fertilized`, mãe. O genoma e `geneticDisorder` vêm na serialização completa quando o animal entra no alcance do cliente.
➡ **A ficha lê tudo localmente do objeto `IsoAnimal`.** Zero `sendClientCommand` para abrir/atualizar a ficha.

Único dado **não** sincronizado: `lastPregnancyTime` (o intervalo entre gestações, `timeBeforeNextPregnancy`). Para ele há um pedido opcional e cacheado (seção 2, item 3).

### 1.2 Como um animal engravida (`AnimalData.findFemaleToInseminate` + `IsoAnimal.fertilize`)
Todas as condições, que a ficha vai mostrar como **checklist ✔/✖**:

| Condição | Fonte |
|---|---|
| Fêmea com `babyType` (vaca, ovelha, porca, coelha…; galinha/peru = ovo fertilizado) | `adef.babyType`, `adef.eggsPerDay` |
| **Fêmea adulta**: `getDaysSurvived() >= getMinAgeForBaby()` (gene `ageToGrow` muda o valor; vaca = 360 dias base) | `IsoAnimal.getMinAgeForBaby` |
| **Macho adulto** da espécie `adef.mate` (touro→vaca, carneiro→ovelha…) também com idade mínima | idem, do macho |
| Os dois **na mesma Zona de Animais designada** (o macho só procura em `getConnectedDZone()`) | `findFemaleToInseminate` |
| **Estação de acasalamento** (`matingPeriodStart/End`, se a sandbox *AnimalMatingSeason* estiver ligada) | `isInMatingSeason` |
| Não estar grávida, nem **geriátrica**, nem no intervalo pós-parto (`timeBeforeNextPregnancy`, vaca = 70 dias × sandbox) | `canBePregnant` |
| Macho "descansado": após cada tentativa fica **24 h** sem tentar (`lastImpregnateTime`) | `fertilize` |
| **Chance por tentativa** = fertilidade(macho) × fertilidade(fêmea) × 100 %, reduzida pela idade avançada; `sterile` = 0, `poorFertility` = quase 0, `fertile` = 100 % | `fertilize` |
| Estresse > 80 → 2 % por tick de **perder a cria** | `checkPregnancy` |
| Saúde da mãe < 50 % no parto → menos filhotes | `checkPregnancy` |

**Duração da gestação:** `adef.pregnantPeriod × sandbox AnimalPregnancyTime` (1 = ×0,01, 2 = ×0,2, 3 = ×0,7, 4 = ×1, 5 = ×2, 6 = ×3; mínimo 8). Vaca base = 280 dias. `pregnantTime` sobe **1 por dia de jogo**. A ficha mostra "dia X de Y" + barra + previsão de parto.

### 1.3 Disorders (doenças genéticas)
Lista em `AnimalGenomeDefinitions.geneticDisorder` (gluttonous, highThirst, fidget, bully, poorFertility, sterile, weak, dwarf, skinny, bony, dieAtBirth, poorLife, noEggs, smallEggs, noWool, poorWool, noMilk, poorMilk, growSlow, slowWalking, craven, brave, idiot, feeble, blind, highStress, fertile, strong). Ficam ativas quando os **dois alelos** carregam a mesma. `animal:getGeneticDisorder()` já é usado pelo vanilla (hoje só no modo cheat). Cada uma ganha nome + descrição traduzidos e cor (ruim = `bad`, boa — `fertile`, `strong`, `brave` — = `good`).

### 1.4 ⚠ O tempo do animal **NÃO** para sem jogador perto (vanilla)
Isso é o ponto principal do pedido e o jogo faz diferente do que se imagina:

- Com o chunk carregado (jogador online perto), `AnimalData.update()` conta as horas pelo relógio do jogo.
- Quando a zona descarrega, `DesignationZone.unloading()` grava `hourLastSeen`. Quando **volta a carregar**, `loading()/checkStreamed()` chama `DesignationZoneAnimal.doMeta(horasFora)` → `IsoAnimal.updateStatsAway(horas)`, que **recupera todo o tempo perdido**: idade, fome/sede, leite, lã, **gestação (`growUp(true)` a cada meia-noite)**, ovos e até **inseminação** (`tryInseminateInMeta`). O parto sai no primeiro quadro depois disso.
- Só **não** recupera: animal **selvagem** (`isWild()`) e animal **fora de Zona de Animais** (doMeta é por zona). Esses ficam congelados.
- Roda no servidor dedicado (`IsoWorld.update → DesignationZone.update`, a cada 2,5 s reais).

Ou seja: hoje, no vanilla, animal em zona designada **envelhece e gesta mesmo com todo mundo longe**.

**Decisão do dono (2026-12-14): Modo A — "Só informar".** A ficha mostra a regra real (seção 3, aba "Tempo") e, por animal, se ele está numa zona que recupera o tempo ou se fica parado. O mod **não** mexe no tempo do jogo.

(Descartado: Modo B, "congelar de verdade", que só seria possível desfazendo a recuperação depois e não cobriria parto/troca de fase no mesmo quadro.)

---

## 2. Arquitetura (dedicado, sem spam)

```
Contents/mods/RZ_AnimalInfo/
  mod.info, 42/mod.info            id=RZ_AnimalInfo  require=RZ_UIKit
  42/media/sandbox-options.txt     RZAnimalInfo.* (seção 5)
  42/media/lua/shared/RZAnimalInfo/
     Rules.lua        PURO: checklist de gestação, prazos, textos de estado (testável no lupa)
     Disorders.lua    PURO: catálogo das disorders (chave → ícone, tom good/bad, texto)
  42/media/lua/client/RZAnimalInfo/
     Snapshot.lua     lê o IsoAnimal → tabela simples (1x por segundo real, só com a ficha aberta)
     Window.lua       RZUI.Window + TabBar (seção 3)
     Entry.lua        opção no menu de clique direito do animal + botão na ficha vanilla
  42/media/lua/server/RZAnimalInfo/
     Server.lua       só a resposta do intervalo pós-parto (item 3 abaixo)
  42/media/lua/shared/Translate/{PTBR,PT,EN}/UI.json (+ Sandbox.json)
```

Regras de desempenho:
1. **Nada roda sem a ficha aberta.** Sem `OnTick`, sem `EveryOneMinute` no cliente. A janela atualiza o snapshot em `update()` com trava de 1 s real (`getTimestampMs`) e desenha do snapshot (o `prerender` não chama Java a cada quadro).
2. **Zero comandos para abrir e ver.** Tudo vem do objeto sincronizado pelo vanilla.
3. **Único comando opcional** (`RZAnimalInfo/cooldown`): pede só `lastPregnancyTime` de **um** animal, no máximo 1 por animal a cada 60 s, cache no cliente, e o servidor responde só ao remetente (`sendServerCommand(player, …)`), nunca broadcast. Servidor limita 1 pedido/2 s por jogador e ignora animal a mais de 15 quadrados do jogador.
4. **Servidor sem laço contínuo**: nenhum evento periódico, só o handler do comando.
5. Textos via `getText`, arquivos LF, `require` com caixa exata (servidor Linux).

---

## 3. Interface (RZ_UIKit)

Janela `RZUI.Window` ~420×520, redimensionável, uma por animal (reabrir foca a existente), fecha sozinha se o animal sumir/morrer (mesma checagem de `ISAnimalUI:update`).

**Cabeçalho:** ícone do animal (`getInventoryIconTexture()`; o avatar 3D fica para depois), nome, raça, ícone de sexo, chips de estado (Grávida / Fértil / Jovem / Idoso / Estressado / Doente) com `good`/`warn`/`bad` + ícone. Linha vermelha sob o nome (regra do vermelho).

**Abas (`RZUI.TabBar`, ícone em cada):**

| Aba | Ícone | Conteúdo |
|---|---|---|
| Status | `heart` | barras arredondadas: Saúde, Fome, Sede, Estresse, Aceitação (de você); Peso, Idade (dias, fase, % até adulto), Leite/Lã/Ovos quando houver, zona atual |
| Reprodução | `calendar` | **Fêmea grávida:** "Dia X de Y", barra, previsão de parto (data do jogo), aviso de risco (estresse > 80, saúde < 50 %). **Fêmea não grávida:** checklist do 1.2 com ✔/✖ e o que falta ("faltam 41 dias para adulta", "nenhum touro adulto nesta zona", "fora da estação: volta em março", "pode engravidar de novo em 12 dias"), chance estimada por tentativa (com faixa, não número exato, para não virar cheat — ver opção `ShowExactChance`). **Macho:** adulto?, pronto para cruzar / "próxima tentativa em N h", fêmeas aptas na mesma zona. **Aves:** ovo fertilizado e tempo restante de `fertilizedTimeMax` |
| Genética | `dna` | disorders ativas em cartões (ícone + nome + efeito em 1 linha, cor por tom); genes principais em barras (fertilidade, crescimento, leite, resistência…) do mesmo jeito que `ISAnimalGenomeUI` lê (`getFullGenome`) |
| Tempo | `hourglass` | explica a regra do servidor em linguagem simples e o **estado deste animal**: "Em zona de animais: o tempo continua contando quando ninguém está perto (é recuperado ao voltar)" ou "Fora de zona / selvagem: o tempo para quando ninguém está perto". |

Ícones do kit já existentes: `heart` `drop` `clock` `hourglass` `dna` `calendar` `scale` `warning` `info` `check` `close` `map_pin` `chart`. **Ícones novos** a criar no `gen_ui_icons.py` (16/24 px, arte própria): `paw` (aba/entrada), `baby` (filhote/gestação), `egg`, `milk`, `wool`, `male`, `female`. Ilustração opcional para o estado vazio: `art/animals/estabulo.png` via `gen_ui_art.py`.

**Visibilidade das informações:** opção sandbox `VanillaSkill` (padrão **ligada**) aplica os mesmos níveis de *Cuidados com Animais* (`Perks.Husbandry`) do vanilla: gestação/ovo fertilizado no 3, fase de vida, estresse e macho pronto no 4, peso, saúde detalhada, gestação precisa e checklist da fêmea no 5. O que o vanilla nunca mostra (valores exatos, doenças) pede `ExtraSkill` (padrão 7). Os genes têm nível próprio, `GenesSkill` (padrão 6; 0 = qualquer um), com ou sem o modo vanilla. Informação oculta mostra cadeado + "Requer Cuidados com Animais N" e, no mouse, a dica do que o nível libera e o nível atual do jogador.

**Entradas:**
- Menu de clique direito no animal: "Ficha do animal" com ícone `paw` (hook em `AnimalContextMenu`/`OnFillWorldObjectContextMenu`, sem substituir o menu vanilla).
- Botão "Ficha completa" na ficha vanilla (`ISAnimalUI`) via wrap de `createChildren` (regra 6 do kit: vestir, não substituir).
- Funciona com animal no chão, no colo, na gaiola/casinha (`getHutch`) e no trailer (`getVehicle`) — mesmas condições do vanilla.

---

## 4. Fases

**Estado (2026-12-14):** Fases 1, 2 e 3 implementadas e testadas offline (`test_animalinfo_offline.py`, `rzui_lint.py`, `test_kit_offline.py`). Falta o teste no jogo (item 4). Avatar 3D trocado pelo ícone do animal; o botão na ficha vanilla ficou de fora (entrada só pelo menu de clique direito).

1. **Fase 1 — Regras puras + teste offline.** `Rules.lua` e `Disorders.lua`; teste lupa (`scripts/test_animalinfo_offline.py`) com animais falsos: vaca jovem, vaca adulta sem touro, fora de estação, pós-parto, grávida dia 100/280 com estresse 85, touro descansando, galinha com ovo fertilizado, sterile/fertile, todos os 6 valores da sandbox de gestação. Conferir os números contra `CowDefinitions.lua`, `SheepDefinitions.lua`, `PigDefinitions.lua`, `ChickenDefinitions.lua`, `RabbitDefinitions.lua`, `TurkeyDefinitions.lua`.
2. **Fase 2 — Janela.** Ícones novos, `Window.lua`, `Entry.lua`, traduções; teste offline no motor de UI do kit (prévias PNG das 4 abas, fonte pequena/grande, kit ausente não quebra), `rzui_lint.py`.
3. **Fase 3 — Intervalo pós-parto** (comando cacheado da seção 2, item 3) + checagens do servidor.
4. **No jogo:** servidor dedicado local, 2 clientes; abrir ficha de vaca/touro/galinha, sair da área por 3 dias de jogo e voltar; conferir `console.txt` e `server-console.txt` sem erro e o log de pacotes sem comandos além do esperado.

## 5. Opções de sandbox (`RZAnimalInfo.*`)

| Opção | Padrão | Efeito |
|---|---|---|
| `Enabled` | true | liga a ficha |
| `VanillaSkill` | sim | níveis de Cuidados com Animais iguais ao vanilla, com cadeado e dica |
| `ExtraSkill` | 7 | nível para valores exatos e doenças (só com `VanillaSkill`) |
| `GenesSkill` | 6 | nível para ver os genes (0 = qualquer um) |
| `ShowExactChance` | false | mostra a % exata de chance de gestação |
| `ShowGenes` | true | aba Genética mostra os genes (disorders sempre aparecem) |

## 6. Riscos e pontos em aberto

- Nomes de método no Lua: confirmar no jogo (`getMinAgeForBaby`, `isInMatingSeason`, `getGeneticDisorder`, `getFullGenome`, `getData():getPregnantPeriod()` já são usados pelo vanilla ⇒ expostos). `adef` não é exposto: os valores de definição vêm de `AnimalDefinitions.animals[tipo]` no Lua compartilhado.
- `timeBeforeNextPregnancy` depende do comando da seção 2, item 3 (o cliente não tem `lastPregnancyTime`).
- Nada copiado de outros mods; arte própria pelos scripts do kit.
