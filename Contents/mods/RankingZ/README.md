# Ranking Z

Ranking de jogadores para Project Zomboid Build 42, pensado para servidores com 30+ jogadores.

Abre por um botão arrastável no HUD (o quadrado "RZ"). Com o RZ_UIKit 0.9+ e a opção "Agrupar ícones do HUD numa barra"
(Mod Options, ligada por padrão) o botão entra na **barra de ícones do kit** (`RZUI.HudDock`), junto com Facções, NPCs,
Missões e eventos; sem a barra volta o botão solto. A janela é média/pequena, com abas.

## Abas

| Aba | O que mede | Reseta na morte? | Origem do dado |
|---|---|---|---|
| **Top** | Percentil combinado: 70% Fama Total + 30% Tempo de Sobrevivência | parcialmente (só a parte de tempo) | composto |
| **Fama** | Fama somada de todas as especializações | não | TsT |
| **Missões** | Missões concluídas (Sobrevivente + todas as especializações) | não | TsT |
| **Zumbis** | Zumbis mortos pelo personagem atual | sim | `player:getZombieKills()` |
| **Tempo** | Horas sobrevividas pelo personagem atual | sim | `player:getHoursSurvived()` |
| **NPCs** | NPCs hostis dos **eventos** do NPCZ eliminados (bandidos e líder); NPCs dos postos não contam | não | NPCZ (`NPCZ.Events.killTally()`) |

### Como o "Top" é calculado

Pontuação de **0 a 1000**, cada componente medido **em relação ao líder do servidor**:

```
pontos = 1000 × ( 0,70 × (sua fama / maior fama)  +  0,30 × (seu tempo / maior tempo) )
```

- **Sem fama e sem tempo = 0 pontos.**
- O líder de tudo = 1000 pontos.
- Componente que ninguém tem ainda é descartado e os pesos se redistribuem, então o líder sempre
  alcança 1000 (senão, num servidor onde ninguém tem fama, o melhor jogador travaria em 300).

**Por que não uma soma fixa** (`fama + N × horas`): fama não tem teto (diárias são repetíveis),
enquanto horas são limitadas pela vida do personagem. Constantes fixas precisariam de recalibração
conforme o servidor amadurece. Medir contra o líder se auto-calibra — a régua cresce junto.

**Por que não percentil** (era assim antes): percentil só codifica a *posição*, então o único
jogador de um servidor novo tirava 1000 pontos com zero fama e zero horas. Contra o líder, zero
progresso dá zero.

A tooltip do "?" explica a regra dentro do jogo. Quem quer os números absolutos usa as abas Fama e
Tempo.

### Sobre os rankings "Total" (vida inteira)

Não existem. A engine do PZ só mantém `getZombieKills()` e `getHoursSurvived()` **por personagem** —
não há contador nativo acumulado entre vidas ou por conta. Como não é dado que já existe, ficou
fora de escopo por decisão de projeto.

## Painel de Admin (corrigir uma morte injusta)

Staff (níveis de acesso `Admin`, `Moderator`, `Overseer` ou `GM` — configurável em
`RankingZ.ADMIN_ACCESS_LEVELS`, [RankingZ_Core.lua](42/media/lua/shared/RankingZ_Core.lua)) vê um
botão **Admin** no rodapé da janela do ranking. Ele abre um painel separado
([RankingZ_UI_AdminWindow.lua](42/media/lua/client/RankingZ_UI_AdminWindow.lua)) com busca de
jogador (online ou offline) e dois campos: **Zumbis mortos** e **Horas vividas**.

Serve para o caso de um jogador morrer por bug/erro do servidor e não dever perder o progresso da
vida atual nas abas "Zumbis" e "Tempo": o admin digita os valores que o personagem tinha antes da
morte injusta e aplica.

- **Não é um valor travado.** O servidor guarda um *offset*, não sobrescreve os contadores nativos
  do personagem (`getZombieKills()`/`getHoursSurvived()`) — então o jogador continua jogando a vida
  atual normalmente e o ranking continua subindo a partir do valor definido, em vez de parar ali.
- **Uma morte de verdade ainda zera tudo**, offset incluído — o ajuste vale só para a vida que está
  rolando agora. Se o personagem morrer de novo (de forma legítima), o jogador perde o progresso
  normalmente, do mesmo jeito que sempre perdeu.
- **Funciona com o jogador offline** também: o offset é calculado a partir do último snapshot salvo,
  sem precisar do personagem carregado.
- Toda alteração é logada no console do servidor (`[RankingZ] ADMIN <staff> definiu stats de...`).
  O check de nível de acesso é feito no **servidor** a cada request — o botão só decide se aparece
  no cliente, não concede nada por si só.

## Otimizações para MP (30+ jogadores)

- **Nenhum listener por kill.** A engine já mantém o contador de zumbis; contar de novo custaria
  trabalho a cada morte de zumbi durante horda, para um dado que dá pra simplesmente ler.
- **Snapshot em lote:** no máximo 20 jogadores por minuto têm os contadores gravados no ModData
  (mesma cadência do backup do TheSurvivalTriade).
- **Nada de polling.** A janela **nunca** se atualiza sozinha. Deixar o painel aberto não gera
  tráfego nenhum — 30 jogadores com o ranking aberto na tela custam exatamente zero pro servidor.
  Dado só se move em duas situações: o jogador **abre** o painel, ou clica em **Atualizar**.
- **Uma requisição traz todas as abas.** Trocar de aba é local e instantâneo, sem rede. A parte
  cara (varrer os dados) é compartilhada entre as abas, então montar 5 rankings em vez de 1 custa
  só algumas ordenações. Isso troca "1 comando por clique de aba" por "1 comando por abertura".
- **Cache de 30s no cliente** (`RankingZ.BUNDLE_TTL_MS`): abrir e fechar o painel repetidamente
  reaproveita o que já está na memória em vez de perguntar de novo. O rodapé mostra a idade do
  dado ("há 12s") para o cache ficar visível em vez de escondido.
- **Cache de 10s** do resultado dos providers: 30 jogadores abrindo a janela ao mesmo tempo custam
  UMA reconstrução, não 30.
- **Cooldown de 500ms** por (jogador, comando), no servidor e espelhado no cliente.
- **Máximo de 50 linhas** por aba. A linha do próprio jogador vem sempre à parte, com a posição
  real (mesmo que seja 312º), e é fixada num rodapé sempre visível — sem precisar rolar a lista.
- **ModData próprio** (`RankingZ_PlayerStats`), separado do save do TheSurvivalTriade.

## ⚠️ Gerar a versão Workshop pública (Ranking Z Lite, sem TsT)

O mod nasceu acoplado ao TheSurvivalTriade, mas **toda** dependência dele está isolada em UM arquivo.
Para publicar uma versão sem TsT:

1. Apagar `42/media/lua/server/RankingZ_TsT_Bridge.lua`.

Só isso (não há `require=` no `mod.info` para mexer — ver a seção de dependências no fim). As abas "Fama" e "Missões" desaparecem sozinhas (o servidor só oferece categorias cujo
provider está registrado e disponível), e o ranking composto renormaliza os pesos automaticamente
para os componentes que sobraram.

Para **testar** o comportamento da versão Lite sem apagar nada, troque no topo do bridge:

```lua
RankingZ.TST_INTEGRATION_ENABLED = false
```

### Regra para manutenção futura

Nenhum arquivo além do bridge pode referenciar `TsT`. Se precisar de um dado novo vindo do
TheSurvivalTriade, registre outro provider **dentro do bridge** via `RankingZ.registerProvider()`.
O core e a UI nunca sabem que o TsT existe — eles só conhecem o registry de providers.

A única menção a um id de provider do TsT fora do bridge é a tabela `RankingZ.CompositeParts` em
`RankingZ_Core.lua`, e ela é dado inerte: quando o bridge some, a parte `fama_tst` é ignorada
sozinha. Limpar a entrada é opcional, não requisito.

## Export para o site (arquivo, sem rede)

O mod não faz nenhuma chamada de rede — PZ não permite isso a partir de um mod. Em vez disso,
[RankingZ_Export.lua](42/media/lua/server/RankingZ_Export.lua) grava um JSON em disco a cada 10
minutos (mais uma vez ao ligar o servidor), no mesmo padrão que o mod Aurora já usa hoje para
alimentar o site (`Zomboid/Lua/<Mod>_Data/`):

```
Zomboid/Lua/RankingZ_Data/rankingz_export.json
```

O site troca a leitura do `Aurora_Data.db` (SQLite via SFTP) por este arquivo (JSON via SFTP) —
mesma mecânica de acesso, formato mais simples de fazer parse. **Essa parte do site não foi
mexida ainda**, por decisão do usuário — fica para depois.

**Formato** (schema `rankingz.export.v1`, documentado por completo no fim do próprio arquivo Lua):

```json
{
  "schema": "rankingz.export.v1",
  "generatedAtEpoch": 1755000000,
  "generatedAt": "2026-08-30T18:42:00Z",
  "summary": {
    "safehouses": 14,
    "totalPlayers": 87,
    "activePlayersLast48h": 12,
    "onlineNow": 3
  },
  "categories": {
    "geral":   { "id": "geral",   "kind": "score", "total": 42, "rows": [ {"pos":1,"name":"Refugio Z","steamId":"7656119...","value":843}, ... ] },
    "fama":    { "id": "fama",    "kind": "int",   "total": 42, "rows": [ ... ] },
    "missoes": { "id": "missoes", "kind": "int",   "total": 42, "rows": [ ... ] },
    "kills":   { "id": "kills",   "kind": "int",   "total": 42, "rows": [ ... ] },
    "tempo":   { "id": "tempo",   "kind": "hours", "total": 42, "rows": [ ... ] }
  }
}
```

**`summary`** — adicionado a pedido do usuário, sem custo periódico novo (calculado dentro do
mesmo ciclo de 10 min do export):

- **`safehouses`** — `SafeHouse.getSafehouseList():size()`, a mesma API que o painel de admin do
  próprio jogo usa. Vem `null` (não `0`) se a chamada falhar — trate `null` como "desconhecido".
- **`totalPlayers`** — jogadores distintos que o Ranking Z já viu **desde que foi instalado**, não
  o histórico completo do servidor (o jogo não expõe isso pra mod nenhum). Vem de graça: é só
  contar as entradas que já existem em `RankingZ_PlayerStats`.
- **`activePlayersLast48h`** — dos jogadores acima, quantos foram vistos (conectar, desconectar ou
  snapshot em lote) nas últimas 48 horas **reais**. Também de graça: cada entrada já carrega um
  `updatedAt` com hora real, só precisou contar.
- **`onlineNow`** — `getOnlinePlayers():size()`, incluído por ser essencialmente gratuito ao lado
  dos outros dois.

Pontos importantes pra quem for escrever o leitor no site:

- **`categories` só tem as chaves que o servidor tem dado no momento** — sem TheSurvivalTriade,
  `fama` e `missoes` simplesmente não aparecem. Não assuma as 5 chaves.
- **`kind`** diz como formatar `value`: `"score"` já é a pontuação 0-1000 pronta; `"int"` é uma
  contagem simples (fama, missões, zumbis); `"hours"` é um número inteiro de horas.
- **`rows` tem no máximo `RankingZ.EXPORT_MAX_ROWS`** (200 por padrão) por categoria, já ordenado
  do maior pro menor. `total` é a contagem real de jogadores naquela categoria, mesmo quando passa
  do limite.
- **`steamId` é `null`** quando o jogador não tem Steam ID resolvido (servidor sem Steam).
- **O arquivo é sobrescrito por completo a cada gravação** — não tem histórico dentro dele. Se o
  site quiser série temporal, precisa continuar salvando snapshots na própria base dele a cada
  leitura — exatamente o que as tabelas `aurora_snapshots`/`aurora_ranking_snapshots` já fazem
  hoje pro Aurora.

**Reaproveitamento, não duplicação:** o export chama `RankingZ.Server.buildRanking()` — a mesma
função que monta o ranking mostrado dentro do jogo. Nunca existem duas implementações da lógica de
pontuação para divergir uma da outra.

**Custo:** uma gravação em disco a cada 10 minutos, dimensionada por `EveryTenMinutes` (evento
nativo do jogo), desacoplada do snapshot de stats de 1 minuto. O cache do site já é de 1 hora, então
10 minutos de janela é mais que suficiente sem gerar I/O à toa.

**Se o arquivo não aparecer:** confira o log do servidor por `[RankingZ] ERRO ao` — todo o caminho de
escrita está em `pcall` e loga o motivo exato. Outros mods deste servidor (`Shop_Server`, `RVM`,
`ServerGuide`) já criam subpastas dentro de `Zomboid/Lua/` do mesmo jeito, então `RankingZ_Data/`
deve se criar sozinha no primeiro `getFileWriter`; se por algum motivo não criar, basta criar a
pasta `Zomboid/Lua/RankingZ_Data/` manualmente uma vez.

## Export de mundo (arquivo separado)

[RankingZ_WorldExport.lua](42/media/lua/server/RankingZ_WorldExport.lua) grava, na mesma cadência
de 10 minutos, um **segundo arquivo** — separado do de rankings de propósito, pra quem só quer um
dos dois não precisar processar o outro:

```
Zomboid/Lua/RankingZ_Data/rankingz_world.json
```

```json
{
  "schema": "rankingz.world.v1",
  "generatedAtEpoch": 1755000000,
  "generatedAt": "2026-08-30T18:42:00Z",
  "world": {
    "day": 14, "month": 7, "hour": 14,
    "worldAgeHours": 296.42, "worldAgeDays": 12, "nightsSurvived": 12, "season": "Summer",
    "temperatureC": 22.4,
    "rainIntensity": 0.00, "snowIntensity": 0.00, "fogIntensity": 0.10, "cloudIntensity": 0.20,
    "windIntensity": 0.30, "windSpeedKph": 14.5,
    "isRaining": false, "isSnowing": false,
    "isThunderstorm": false, "isTropicalstorm": false, "isBlizzard": false
  },
  "onlineNow": 3
}
```

Toda leitura vem de uma API confirmada — não é suposição. `getClimateManager()`/`getWindPower()`/
`getPrecipitationIntensity()`/`getSnowStrength()`/`getFogIntensity()`/`getSeasonName()` já são
usados hoje, server-side, pela colheita (`SFarmingSystem.lua`) e coleta (`forageSystem.lua`) pra
dano de geada e rendimento. `getWorld():getGlobalTemperature()` é o par do setter que o próprio
sistema de estações usa. As 5 bandeiras de clima (`isRaining`/`isSnowing`/`isThunderstorm`/
`isTropicalstorm`/`isBlizzard`, mutuamente exclusivas) e os campos `cloudIntensity`/`windSpeedKph`/
`worldAgeDays` vieram direto do **código-fonte real do mod Aurora**
(`server/ADModServer.lua`, função `ADGetWeather`, Workshop 3634903884, já instalado neste servidor)
— não é engenharia reversa por tentativa, é a mesma árvore de decisão que o Aurora usa em produção
neste exato servidor, copiada porque funciona de verdade em vez de arriscar uma API não confirmada.

Cada campo de `world` é lido e escrito de forma independente — se uma leitura falhar, só aquele
campo vira `null`, o resto do documento continua saindo normal.

## Export do mapa (página /mapa do site)

[RankingZ_MapExport.lua](42/media/lua/server/RankingZ_MapExport.lua) grava um **terceiro arquivo**,
lido pelo site via SFTP e desenhado em `/mapa`:

```
Zomboid/Lua/RankingZ_Data/rankingz_map.json
```

```json
{
  "schema": "refugioz.map.v1",
  "generatedAtEpoch": 1755000000,
  "generatedAt": "2026-08-30T18:42:00Z",
  "onlineNow": 3,
  "players": [ { "x": 10625, "y": 9675 } ],
  "safehouses": [ { "x": 10600, "y": 9600, "w": 20, "h": 15, "title": "Base", "owner": "Fulano", "members": 3 } ]
}
```

- **Jogadores sem nome e arredondados** para o centro de uma área de 50×50 quadrados. Mortos,
  invisíveis e em ghost mode (admins) ficam de fora. O mapa não pode servir para seguir alguém.
- **Safehouses** saem com título e dono, mas o site só repassa esses dois campos ao navegador se
  `MAP_SHOW_SAFEHOUSE_OWNERS=true` estiver configurado lá.
- **Cadência:** ~1 minuto real (`EveryOneMinute` limitado por `os.time()`, já que um minuto do jogo
  dura poucos segundos) e uma vez no `OnServerStarted`. É mais frequente que os outros dois exports
  porque posição envelhece rápido; o site, mesmo assim, só relê a cada ~5 minutos.
- Respeita `RankingZ.EXPORT_ENABLED`. Só usa APIs vanilla (sem TsT, sem NPCZ), então a versão Lite
  continua valendo: o arquivo não depende do bridge.
- `GRID = 50` precisa bater com `PLAYER_POSITION_GRID` em `src/lib/server-map-data.ts` do site.

## Integração com o NPCZ (aba "NPCs")

Isolada em [RankingZ_NPCZ_Bridge.lua](42/media/lua/server/RankingZ_NPCZ_Bridge.lua), no mesmo
esquema do bridge do TsT: o provider `npcz_event_kills` lê o placar que o próprio NPCZ mantém
(`NPCZ.Events.killTally()`, salvo com os eventos dele). Só contam NPCs de **evento** (marcados
como bandido pelo NPCZ); encarregados e mercenários dos postos nunca. A morte vai para o último
jogador que acertou o NPC (até 30 s antes), e **não zera** na morte do personagem. Sem o NPCZ, ou
com os eventos dele desligados no sandbox, a aba some sozinha. Apagar o bridge tira a aba de vez.
A janela passou de 380 para 430 px de largura para as seis abas caberem.

## Dependências (soft, de propósito)

**O `mod.info` não tem linha `require=`.** Isso é intencional, não esquecimento.

- **`RZ_UIKit`** (kit de interface do Refúgio Z, `Contents/mods/RZ_UIKit`) — necessário só no
  **cliente** (toda a UI). Os arquivos de `server/` nunca tocam nele. É carregado via
  `pcall(require, "RZUI/...")` nos arquivos de client, depois de checar `isModActive("RZ_UIKit")`; se
  faltar, o mod avisa no log e desativa só o botão/janela — o servidor continua funcionando.
  **Ele precisa estar na lista `Mods=` do servidor** (e vem no mesmo item da Workshop), senão os
  clientes não o carregam e o ranking fica sem janela. Substituiu o `NeatUI_Framework`, que não é
  mais usado (sem texturas nem código dele; o visual e as cores vêm de `RZUI.T`).
- **`TheSurvivalTriadeQuest`** — opcional. Sem ele o bridge não registra os providers e as abas
  Fama/Missões simplesmente não aparecem.

### Por que não usar `require=` no mod.info

Duas razões descobertas testando no host local:

1. O PZ **remove o mod inteiro da lista** quando uma dependência declarada em `require=` não pode
   ser resolvida. O sintoma é o mod sumir como se estivesse desabilitado, com
   `required mod "RankingZ" not found` no log do servidor.
2. O servidor **não descobre mods empacotados só com `42/mod.info`, sem `mod.info` na raiz** — que
   é exatamente como o `NeatUI_Framework` e o `ClientModsToServer` vêm empacotados. Eles aparecem
   no cliente (que lê a Workshop do Steam) mas nunca no servidor.

Juntando as duas: declarar `require=NeatUI_Framework` fazia a ausência do NeatUI no servidor
derrubar o Ranking Z inteiro junto — mesmo o NeatUI sendo necessário apenas no cliente, onde ele
carrega normalmente. O mesmo raciocínio vale para o `RZ_UIKit`, mesmo ele tendo `mod.info` na raiz
e em `42/`: a dependência continua **soft** de propósito.

Como o Ranking Z já faz `require` dos arquivos do kit no nível do Lua, a ordem de carregamento
está garantida sem precisar da declaração no `mod.info`.
