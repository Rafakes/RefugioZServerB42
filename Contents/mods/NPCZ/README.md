# NPCZ

Base de NPCs persistentes para Project Zomboid Build 42. O mod **não** tem
conteúdo de jogo próprio: ele oferece pessoas que outros mods contratam.
Quem usa hoje: `ZonesRefugioZ` (encarregado, atendente e mercenário de posto avançado).

## O modelo

Um NPC é um **registro** (ModData `NPCZ_Records`, do servidor) e, quando
alguém chega perto, ganha um **corpo** (`IsoZombie` humanizado). O corpo é
descartável: ele é criado pelo servidor, marcado com a identidade do
registro e removido quando o último jogador se afasta. Nada de valor mora no
corpo — inclusive a despensa de comida e água fica no registro.

```
registro (servidor, salvo)  ->  corpo (mundo, temporário)  ->  visual (cada cliente)
```

Em multiplayer o servidor cria e marca o corpo; cada cliente redesenha a
pele, o cabelo, a roupa e a pose por conta própria, porque nada disso é
replicado.

### Três armadilhas do engine (todas já custaram um NPC com cara de zumbi)

1. **O ModData do zumbi não chega confiável no cliente.** O servidor grava a
   marca no corpo, mas o cliente pode nunca recebê-la. Por isso o cliente
   identifica o corpo pelo `getOnlineID()` que o servidor manda em todo sync
   (com o `getPersistentOutfitID()` de reserva) — ver `NPCZ.Client.stampFor`.
   O `onlineID` vale `-1` logo depois do spawn; o servidor continua lendo até
   ele aparecer e sincroniza na hora.
2. **Mudar o `HumanVisual` não aparece na tela sozinho.** O modelo já montado
   continua sendo desenhado até `resetModel()` / `resetModelNextFrame()`.
3. **A pose vem do AnimSet, não do Lua.** Sem o nó `npcz_idle.xml`
   (condição `NPCZBody = true`), o corpo fica com os braços e o balanço de
   zumbi mesmo com pele humana. E são **dois** estados: `idle` para o
   cliente que dirige o zumbi e `idle-network` para todas as outras cópias.
   Só com `idle`, quem dirige vê uma pessoa e o resto do servidor vê um
   zumbi. A variável é por máquina: cada cliente a liga.

### Mais cinco, aprendidas no Roaming Survivors

4. **`onlineID` é reaproveitado.** O engine dá o id de um zumbi morto ao
   próximo que nasce. Por isso o cliente só aceita o casamento por `onlineID`
   se o id de outfit (ou a marca) também bater.
5. **O id de outfit muda quando o chapéu cai** (bit `0x8000`). O NPCZ tira
   esse bit antes de comparar (`NPCZ.outfitIdOf`).
6. **Nunca vestir de novo depois do spawn.** `dressInNamedOutfit` sorteia um
   id de outfit novo, e o cliente perde o corpo de vista.
7. **Só quem dirige o zumbi mexe na posição.** No B42 o servidor não dirige
   zumbi nenhum (não tem animador); o cliente com o jogador mais perto dirige.
   Uma cópia movida em outro cliente briga com as atualizações do dono e o
   corpo fica teleportando. O servidor e as cópias só mexem em *flags*
   (`Body.keep`); a posição é do dono (`Body.hold`).
8. **O cérebro de zumbi volta todo tick.** Ele percebe jogadores, avança
   (lunge), vira para um barulho (`turnalerted`), decide rastejar depois de
   um golpe. `Body.keep` desfaz isso em toda máquina, todo tick — inclusive
   num *refresh* no `OnTick` do cliente, porque o `OnZombieUpdate` sozinho
   não segura as cópias remotas (o Roaming trata as cópias só nesse
   *refresh*, e o dono no `OnZombieUpdate`).
   **A mordida escapa disso.** Durante uma caminhada o cérebro fica ligado; o
   motor percebe o jogador ao lado *depois* do `OnZombieUpdate` e a máquina de
   animação entra em `attack` no mesmo frame (`bAttack` = `getShouldAttack()`,
   calculado na hora: alvo a menos de 0,72). Limpar o alvo nunca chega antes.
   Por isso há nós nossos em `attack`, `attack-network`, `attackvehicle` e
   `attackvehicle-network` (pessoa parada, sem o evento de mordida) e o
   `Body.keep` do dono tira o corpo do estado no update seguinte.

9. **Derrubada não é morte.** Tiro forte, empurrão ou atropelamento põem o corpo nos estados de
   chão do zumbi (`knockeddown-shot*`, `falldown`, `onground`, `fakedead`, `getup`): ele fica caído
   parecendo morto e o motor o levanta segundos depois — para o jogador, um NPC "morto" que
   revive atirando. `Body.keep` levanta na hora qualquer NPC vivo nesses estados (quem dirige troca
   o estado para idle; toda máquina limpa as flags). Morte de verdade (vida 0) não é tocada.

10. **O objeto do corpo é reaproveitado.** O B42 não tem `isRemoved()`: um corpo que o motor tira do
    mundo (o chão descarregou com ele dentro, ao relogar ou reiniciar) só se reconhece pelo quadrado,
    que fica `nil`. Uns 5 s depois o motor entrega **esse mesmo objeto** ao próximo zumbi que nasce
    (o pool do `VirtualZombieManager`), com o ModData apagado e ids novos. Guardando a referência, o
    NPCZ achava que o NPC ainda tinha corpo; quando o próximo zumbi era o corpo de outro NPC, dois
    registros dividiam um corpo e o nome e o rosto trocavam a cada sync ("o atendente virou outra
    pessoa"). Por isso `Body.isAlive` olha o quadrado, o servidor solta o corpo cuja marca não é mais
    a do registro (`auditLive`) e `Bodies.drop` só remove do mundo o que ainda é dele.

E dois do próprio engine:

- Zumbis são salvos com o chunk: depois de reiniciar, ou quando o chão
  descarrega com o corpo dentro (o último jogador morreu, saiu ou teleportou
  antes do streaming recolher), o corpo antigo do NPC volta. No single player
  ele volta com a nossa marca; **no multiplayer volta sem ela**, como zumbi
  comum com a roupa e o loot do NPC. Por isso o servidor anota o ID de roupa
  persistente (`getPersistentOutfitID`, que o motor salva) de todo corpo que
  cria, com a última posição (`ghosts` no ModData `NPCZ_Records`, 7 dias).
  A cada 3 s ele remove qualquer zumbi vivo com a nossa marca **ou** com um
  desses IDs a até 40 tiles de onde o corpo estava, desde que não seja um
  corpo em uso (a lista de loot é apagada antes, para não duplicar loot).
  Para o chão nem chegar a salvar o corpo: jogador **morto** não conta como
  alguém por perto (o corpo dele fica na lista até renascer), e a checagem de
  "ninguém por perto" roda a cada 250 ms, não só no streaming de 1 s.
- O Kahlua do PZ **não tem `next`**. Chamar `next(t)` dá "Object tried to
  call nil" — no `OnZombieUpdate` isso vira uma exceção por zumbi por frame.
  Para saber se uma tabela está vazia, mantenha um contador.
- O `pcall` do Kahlua **não** pega chamada Java com número errado de
  argumentos. `NPCZ.call(obj, "setTarget", nil)` precisa passar o `nil` de
  verdade — por isso o `NPCZ.call` repassa o `...` direto para o `pcall`,
  sem montar tabela (montar tabela e usar `unpack` perde os `nil` do fim).

## Arquivos

| Arquivo | O que faz |
|---|---|
| `shared/NPCZ_00_Constants` | chaves de ModData, estados, limites |
| `shared/NPCZ_01_Core` | chamada segura de Java, log, helpers |
| `shared/NPCZ_02_Identity` | `isBody`, `isPerson`, leitura da marca |
| `shared/NPCZ_03_Appearance` | nomes, cabelo, pele e roupas por função e por sexo (o motor só veste uma mulher com roupa da lista feminina do `clothing.xml`: Mechanic, Foreman, Hunter... são só de homem — `A.fits`/`A.outfitFor` escolhem outra), limpeza de nome digitado |
| `shared/NPCZ_04_Body` | humanizar, marcar, segurar no lugar, poses (mira) e caminhada |
| `shared/NPCZ_05_Lines` | falas em balão, por chave |
| `shared/NPCZ_06_Arms` | perfis de arma, arma na mão, som/clarão do tiro, dano no jogador |
| `server/NPCZ_10_Store` | persistência dos registros |
| `server/NPCZ_11_Registry` | contratar, achar, dispensar, eventos |
| `server/NPCZ_12_Needs` | fome, sede e os estados que saem disso |
| `server/NPCZ_13_Bodies` | streaming dos corpos e detecção de morte |
| `server/NPCZ_14_Server` | tick, sincronismo e comandos |
| `server/NPCZ_15_API` | **a superfície pública** |
| `server/NPCZ_16_Admin` | colocar/dispensar NPC de teste |
| `server/NPCZ_16_KillLog` | log de mortes dos NPCs de outpost (quem matou, arma, quando, onde) |
| `server/NPCZ_17_Combat` | quem machucou, rancor, tiro, avisos de mira, curativo |
| `server/NPCZ_18_Wander` | ronda dentro da área |
| `server/NPCZ_19_Talk` | cumprimentos |
| `client/NPCZ_23_Drive` | mirar e pedir tiro, caminhar, efeitos do tiro, reportar mira e golpe |
| `AnimSets/zombie/*` | idle armado, andar humano, mira, pessoa parada no lugar da mordida — nos estados normal e `-network`. Pose por `NPCZHands`: `rifle`, `handgun`, `barehand` (mãos vazias e arma branca de uma mão), `bat` (taco, lança, arma branca de duas mãos) e `heavy` (arma pesada), com os clipes que o jogo usa para o jogador |
| `client/NPCZ_20_Client` | visual, nomes, cache e avisos |
| `client/NPCZ_21_Menu` | menu do clique direito + suprimentos |
| `client/NPCZ_22_Admin` | opções de admin |
| `shared/NPCZ_30_EventDefs` | eventos: dificuldades, tabelas de loot, falas dos bandidos |
| `server/NPCZ_30_Events` | eventos: iniciar, hostilidade, mochila do líder, fim, avisos |
| `client/NPCZ_30_EventsClient` | eventos: menu do admin, alerta na tela, círculo no mapa e minimapa |
| `client/NPCZ_31_EventsAdmin` | eventos: janela do admin (locais, agendador, eventos ativos) |
| `shared/NPCZ_40_Chars` | personagens: o modelo (aparencia, falas, dialogo, loja), limites, limpeza de texto, paleta de cabelo |
| `shared/NPCZ_40_Jewels` | personagens: a lista de joias que um personagem pode comprar e os precos |
| `server/NPCZ_40_CharServer` | personagens: biblioteca, copias no mundo, conversa, loja (item, dinheiro, tampinhas, zPoints), falas soltas |
| `client/NPCZ_40_CharClient` | personagens: comandos, menu do chao do staff ("NPCZ: Personagens") |
| `client/NPCZ_41_CharTalkUI` | personagens: janela do jogador (conversa com escolhas e loja) |
| `client/NPCZ_42_CharEditorUI` | personagens: editor do staff (5 abas) |
| `client/NPCZ_43_CharMap` | personagens: icone no mapa e no minimapa, nome e cartao ao passar o mouse |

## Estados

`active` → `hungry` → `starving` → `gone`, mais `dead`. Fome e sede queimam
pelo **relógio do jogo**, então uma noite dormida e uma semana sem ninguém
online também consomem. Um NPC faminto não trabalha; passado o prazo de
tolerância, ele abandona o posto.

## API

Tudo no servidor, em `NPCZ.API`. Chame sempre em runtime (nunca no carregamento
do arquivo): a ordem de carga entre mods não é garantida.

```lua
local npc, err = NPCZ.API.hire{
    x = 1200, y = 3400, z = 0, dir = "S",
    role = "trader",                      -- guard | trader | medic | mechanic | farmer | ranger | clerk
    owner = "meumod:loja:01",             -- sua chave; é por ela que você encontra ele depois
    label = "Lojista",
    female = true,                        -- opcional: nil sorteia
    name = "Nome Escolhido",              -- opcional: vazio sorteia (limpo por NPCZ.Appearance.cleanName)
    meta = { qualquerCoisa = true },
    food = 8, water = 8,                  -- unidades na despensa
}

NPCZ.API.firstForOwner("meumod:loja:01")  -- o registro, ou nil
NPCZ.API.canWork(npc)                     -- false, "faminto" | "morto" | "abandonou"
NPCZ.API.supply(npc.id, 4, 4)             -- aceito de comida, aceito de água
NPCZ.API.dismiss(npc.id, "motivo")
NPCZ.API.rename(npc.id, "Novo Nome")      -- nome guardado, ou nil, "nome_invalido" (evento "renamed" { old })
NPCZ.API.relocate(npc.id, x, y, z, "N")
NPCZ.API.isPerson(zed)                    -- para varreduras de zumbi

NPCZ.API.listen(function(event, record, detail)
    -- hired | state | died | left | dismissed
    -- attacked { user, first }  alguém machucou o NPC (ele passa a atirar nessa pessoa)
    -- aimedAt  { user, count, threat }  alguém mirou nele (count = avisos no último minuto; threat = "gun" | "melee" | "none")
    -- patched  { user }         alguém fez curativo nele
    -- donated  { user, count }  alguém de fora da facção doou itens a ele
    -- alerted  { user, ally }   alguém atacou um NPC do mesmo esquadrão (meta.squad): este também persegue
    -- killedZombie { kills }    o NPC matou um zumbi (kills = total dele, também em record.kills)
    -- died { reason, killer }  killer = username do último jogador que acertou (até 30 s antes), ou nil
end)

-- comportamento
NPCZ.API.setWander(npc.id, { rects = { {x1=..,y1=..,x2=..,y2=..,minZ=0,maxZ=0} } })  -- ou { radius = 6 } / { off = true }
NPCZ.API.setChase(npc.id, { x = 1200, y = 3400, radius = 40 })  -- persegue quem estiver no círculo, até a borda dele (nil: volta ao padrão)
NPCZ.API.getWander(npc.id)                   -- a área atual (cópia); também vai para os clientes no resumo (summary.wander)
NPCZ.API.setWeapon(npc.id, "Base.Shotgun")   -- qualquer arma de fogo (as 5 da tabela ou lida do script do item)
NPCZ.API.hasGivenGun(npc.id)                 -- a arma na mão foi dada por um jogador?
NPCZ.API.say(npc.id, "greet")                -- fala em balão (chave de NPCZ.Lines)
NPCZ.API.say(npc.id, "oferta", false, { item = "Base.Axe", price = 40 })  -- preenche {item} (nome no idioma de quem ouve) e {price}
NPCZ.API.defineLines("minha_fala", { "Frase 1.", "Frase 2." }, "warn")
NPCZ.API.addGreeter(function(record, player) return "minha_fala" end)  -- pode devolver também as variáveis: return "oferta", { item = ..., price = ... }
NPCZ.API.setDefense(npc.id, { rects = {...} })   -- atira em zumbis dentro da área (nil desliga)
NPCZ.API.setSpared(npc.id, { rects = {...} })   -- nunca atira em zumbis dentro da área, nem com AttackZombies
NPCZ.API.setHunted(npc.id, true)               -- zumbis por perto vão atrás dele e mordem
NPCZ.API.addViewer(function(player, record) return true end)  -- quem vê o NPC no painel de NPCs (além de staff e meta.hiredBy)
NPCZ.API.isHostileTo(npc.id, "usuario")
NPCZ.API.forgive(npc.id, "usuario")
NPCZ.API.setHostile(npc.id, "usuario", ms)   -- o contrário: atira nesse jogador por `ms` (retorna true, novo?)
NPCZ.API.addDeathLoot(function(record, give) give(item) end)  -- itens a mais no corpo (sempre os mesmos por registro)
NPCZ.API.position(npc.id)                    -- x, y, z do corpo (ou do registro)
-- hire{ ..., meleeOnly = true }: só luta com a arma branca do inventário (sem tiro, sem balas iniciais, sem arma de fogo no corpo)
-- hire{ ..., infiniteAmmo = true }: nunca fica sem balas, com ou sem NPCsUseAmmo (um chefe)
-- hire{ ..., reach = 35 }: atira até essa distância, além do alcance da arma (NPCZ.Arms.reachOf)
-- hire{ ..., tireShot = true }: jogador em carro andando: mira os pneus antes das pessoas (um chefe)
-- hire{ ..., armor = { vest = "Base.Vest_BulletArmy", helmet = "Base.Hat_Army" } }: protege como a roupa do jogador
-- hire{ ..., damageCut = 0.35 }: corte fixo de cada golpe/tiro de jogador (0-0.9), além da armadura
-- hire{ ..., hurtReach = 37 }: tiro de jogador só fere de até essa distância (padrão: o alcance dele + 2)

NPCZ.API.onAction("minhaAcao", function(player, record, payload)
    return true, "codigo"                 -- vira actionResult no cliente
end)
```

No cliente:

```lua
NPCZ.Menu.register(function(submenu, playerObj, npc) ... end)  -- npc = { zed, stamp, summary }
NPCZ.Client.action(id, "minhaAcao", {})
NPCZ.Client.onActionResult(function(result) ... end)
NPCZ.Client.forOwner("meumod:loja:01")
```

## Painel de NPCs

Botão **NPC** no HUD (arrastável, posição salva no ModData do jogador) abre a
janela com todos os NPCs que o jogador pode acompanhar, **no mapa todo**:
staff vê todos, quem contratou vê o seu (`meta.hiredBy`) e mods donos
acrescentam regras com `API.addViewer` (o ZonesRefugioZ libera a facção dona
do posto). O botão só aparece quando há algum NPC para acompanhar e ganha um
selo amarelo (acabando em menos de 24 h de jogo ou vida baixa), laranja (com
fome) ou vermelho (faminto).
Com o RZ_UIKit 0.9+ e a opção "Agrupar ícones do HUD numa barra" ligada, o
botão entra na **barra de ícones do kit** (`RZUI.HudDock`, 3ª posição), com o
mesmo selo e a mesma regra de quando aparece; sem ela, volta o botão solto.

A janela lista por urgência, com filtro "Atenção" e busca, e mostra vida,
comida, água, despensa, quanto tempo a comida e a água duram, quando um NPC
faminto vai embora, posto, arma e local. "Entregar Suprimentos" funciona
quando o NPC está no `InteractRange`.

Wire: o cliente manda `roster {}`; o servidor responde (no máximo a cada 2 s
por jogador) `roster { npcs = { summary + forecast + cap }, staff }`. A
previsão vem de `NPCZ.Needs.forecast(record)`.

**Visual e dependência:** os painéis (roster, interação, eventos) e o botão do
HUD usam o kit do servidor, o **RZ_UIKit** — base escura neutra, cantos
arredondados, vermelho só em detalhe, verde/amarelo/vermelho só como estado e
sempre com ícone ou texto. É dependência **opcional** (não está em `require=`
do `mod.info`, só o cliente a usa): sem o RZ_UIKit ativo os painéis e o botão
não existem, `NPCZ.Interact`/`NPCZ.EventsAdmin` ficam `nil` e o menu de clique
direito no chão segue funcionando. **O NPCZ não usa mais o NeatUI.**

Praticidade do painel: contagens nos botões ("Todos (6)", "Atenção (3)"), a
aba do staff mostra quantos há em cada lado, **duplo clique** na linha abre a
interação (e, longe do NPC, um aviso diz por quê), o motivo de "Interagir"
estar desligado fica escrito sob o botão, o botão do HUD mostra **quantos NPCs
precisam de atenção** (número + cor do pior) e a janela lembra onde foi
deixada.

### Log de mortes

A aba **Log de mortes** do painel lista, da mais nova para a mais antiga,
cada morte de NPC de **outpost** (bandidos de evento ficam de fora): nome,
posto, função, quem contratou, local, **assassino** e a **arma** que ele
segurava no golpe, há quanto tempo e a data no jogo. O assassino é o último
jogador que acertou o NPC até 30 s antes da morte (`KILL_CREDIT_MS` em
`NPCZ_11_Registry`); sem isso a morte entra como "sem jogador" (zumbi, queda,
fogo) e, se algum jogador bateu antes disso, ele aparece como "Último golpe".

Staff vê todas as linhas; os demais veem as dos NPCs que poderiam acompanhar
vivos (`Server.canView`, a mesma regra do roster). Só staff vê **Limpar log**
(apaga tudo) e **Apagar este registro**, ambos com confirmação; o servidor
confere o acesso de novo e grava no log do console quem apagou.

Persistência: bucket próprio de ModData `NPCZ_KillLog` (salvo com o mundo),
até 300 linhas (as mais antigas saem primeiro). Wire: `killLog {}` →
`killLog { entries, now, staff }`; `killLogClear {}` e `killLogDelete { seq }`
(staff).

## Painel de interação e inventário

Botão direito no NPC mostra só **"Interagir com <nome>"**, que abre o painel.
O painel pergunta ao servidor quem está pedindo (`invView` → `inv.canTake`) e
abre uma de duas janelas:

- **Gestão** (staff, `meta.hiredBy`, `API.addViewer` — a facção dona do posto):
  status (vida, comida, água, confiança, carteira, despensa, munição), ações
  rápidas, ordens (mover, pessoas, zumbis) e renomear, e os dois inventários
  lado a lado (guardar, retirar, equipar).
- **Visita** (qualquer outro jogador): uma interação social. Nome, onde
  trabalha e como parece ("Esta ferido", "Parece estar com fome"); o
  **serviço principal em destaque** (botão grande, ex. a loja do posto);
  **Conversar** (wire `chat { id }`: ele responde com uma fala — machucado ou
  sem munição, ele diz; senão a saudação do mod dono ou conversa fiada), entregar
  comida e água, tratar ferimentos; uma faixa com o que ele está precisando; e
  **Doar** — só comida, água, bandagem e a munição dele
  (`NPCZ.Items.VISITOR_KINDS`, conferido também no servidor). O visitante não
  vê o inventário, a arma nem a carteira do NPC (o servidor nem manda), e não
  retira nada. Cada doação gera o evento `donated { user, count }`.

As opções que outros mods registram com `NPCZ.Menu.register` viram botões
(cada `addOption`); contribuições mais complexas (submenus) ficam num botão
"Mais..." que abre o menu de verdade. Para marcar o serviço principal:

```lua
local option = submenu:addOption("Loja do Posto", nil, onOpenShop, playerObj, npc)
option.npczFeatured = true                   -- botão grande na janela de visita
option.npczHint = "Compre e venda com o posto."  -- linha embaixo dele
```

O inventário fica no registro (`record.inv`, snapshots de `NPCZ.Items`):
tipo, condição, idade da comida, água no recipiente, balas na arma. O
servidor move os itens (`invPut`/`invTake`, conferindo o item pelo ID no
inventário do jogador e sincronizando com `sendRemoveItemFromContainer` /
`sendAddItemToContainer`); qualquer um perto pode guardar (visitante: só
`VISITOR_KINDS`), só quem pode ver o NPC no painel de NPCs (staff,
`meta.hiredBy`, `API.addViewer`) retira.
Só aceita **comida, água, bandagens, armas, dinheiro (com salário) e a
munição do calibre da arma do NPC** (balas soltas ou a caixa), via
`NPCZ.Items.acceptance`; o resto é recusado pelo
servidor e nem aparece na lista do jogador. Uma faixa no painel diz o que ele
aceita e fica vermelha/amarela quando a munição acaba ou está baixa (menos de
10), dizendo qual calibre falta — o mesmo aviso aparece no painel de NPCs e
no selo do botão. Peso máximo: sandbox `InventoryWeight` (25).

Na gestão, **duplo clique** num item seu guarda 1; num item do NPC retira 1
(uma arma que não pode ser retirada é equipada). Sob cada lista fica escrito
o motivo de "Retirar"/"Equipar" estar desligado (ex.: "Arma de serviço: fica
com ele."), além do tooltip.

- **Comida/água** do inventário é consumida quando a despensa esvazia (a
  garrafa fica, vazia).
- **Munição** (sandbox `NPCsUseAmmo`, ligado): cada tiro gasta uma bala da
  arma; caixas são abertas quando preciso; sem munição o NPC não atira.
  Todo NPC recebe `StarterAmmo` (30) balas quando o inventário é criado.
- **Morte**: tudo vai para o corpo. **Abandono/dispensa**: cai no chão onde
  ele está (se o chão estiver carregado).

## Tempo: relógio real

Fome, sede, salário, a tolerância faminto/sem pagamento e a confiança correm
no **relógio do NPCZ**: horas **reais** em que o servidor está ligado
(`NPCZ.API.clockHours()`, salvo no mundo). Um dia real é um dia de comida e de
salário, qualquer que seja a duração do dia no servidor, e uma noite com o
servidor desligado não custa nada.

| Opção de sandbox | Padrão | Na prática |
|---|---|---|
| `HungerPerRealHour` | 3.0 | ~3 porções por dia real (≈ 1 lata de feijão) |
| `ThirstPerRealHour` | 4.0 | ~4 porções por dia real (≈ 1 garrafa d'água) |
| `StarvingGraceRealHours` | 24 | faminto por 1 dia real antes de ir embora |
| `UnpaidGraceRealHours` | 24 | sem salário por 1 dia real antes de ir embora |
| `TrustRealDaysToMax` | 10 | dias reais até confiança 100 |

Despensa cheia (40 porções de cada): ~14 dias reais de comida e ~10 de água.
No ZonesRefugioZ, o salário em OutCoin do posto também é por dia real, no mesmo
relógio. Registros de antes da mudança têm os contadores reiniciados uma vez.

## Confiança e salário

- **Confiança** (0–100, barra nos dois painéis): sobe enquanto o NPC serve a
  mesma facção alimentado e pago — chega a 100 em `TrustRealDaysToMax` (10) dias
  reais. Faminto ou sem pagamento, cai duas vezes mais rápido; facção nova
  (`meta.factionId` mudou) zera. Com 100, come e bebe `TrustMaxSaving` (50)%
  menos, proporcional no meio do caminho.
- **Salário** (`DailyWage`, padrão 0 = desligado; ex.: 25 = $25 por dia real): pago da
  **carteira** do NPC, um pouco a cada hora. Só aceita **dinheiro vivo**
  (`Base.Money` = $1, `Base.MoneyBundle` = $100), entregue pelo painel de
  interação como qualquer item — vai direto para a carteira. A carteira
  aparece no inventário do NPC e pode ser retirada por quem pode retirar
  itens. Sem dinheiro: para de trabalhar (`canWork` → `sem_pagamento`) e,
  depois de `UnpaidGraceRealHours` (24 horas reais), vai embora. Na morte, o dinheiro vai
  para o corpo; saindo/dispensado, cai no chão.

### Benefícios da confiança

- **Paciência:** com confiança 100 aguenta `TrustGraceBonus` (100)% a mais
  faminto ou sem pagamento antes de ir embora (100 = o dobro), proporcional.
- **Selo "Veterano"** (dourado, sobre o nome e nos painéis) a partir de
  `TrustVeteranAt` (75) de confiança — todos os jogadores veem.

## Ordens

No painel de interação (quem pode ver o NPC no painel de NPCs pode dar
ordens; `NPCZ.API.setOrder(id, key, value)` para mods):

| Ordem | Valores |
|---|---|
| `move` | `patrol` (padrão: patrulha a área do posto) · `hold` (volta ao ponto do posto e fica parado) |
| `fire` | `defend` (padrão: atira só em quem atacar) · `never` (nunca atira em pessoas, mesmo atacado) |
| `zombies` | `true` (padrão de quem é contratado: ataca zumbis ao alcance, com munição, em qualquer lugar — a ordem vale mais que uma área poupada) · `auto` (regra do posto/sandbox) · `false` (nunca) |

O botão **Renomear**, na mesma linha, segue a mesma regra (comando `rename { id, name }`). O nome
passa por `NPCZ.Appearance.cleanName`: acentos viram letras simples (as fontes do jogo desenham
ASCII), o resto que não é ASCII visível sai, até 30 caracteres, pelo menos 2 letras.

Contratação nova já vem com `fire = defend` e `zombies = true`. Um mod dono passa `order = { ... }` em `NPCZ.API.hire` para outras. NPCs contratados antes continuam com as ordens que tinham.

## Personagens (editor do staff)

NPCs de historia que a administracao monta **dentro do jogo**, para eventos, venda de itens e lore. Um
personagem e um **modelo** guardado pelo servidor (ModData `NPCZ_Chars`); o staff coloca o mesmo modelo no
mundo quantas vezes quiser, e salvar o modelo atualiza todas as copias.

Abre pelo botao **Personagens** do painel de NPCs, pelo menu do chao (**NPCZ (admin) > Personagens**, que
tambem tem "Colocar aqui") ou, no proprio NPC, por **Editar personagem**. **Novo** oferece modelos prontos:
em branco, **Guia de iniciantes** (fala da area de iniciantes, abre os presentes da janela de Eventos, se
despede com "Bom jogo e bem-vindo ao Refugio Z!"; imortal, intocavel, parado, icone de informacao no mapa) e
Comerciante. Seis abas:

| Aba | O que se configura |
|---|---|
| Aparencia | nome, titulo, sexo, tom de pele (1-5), cabelo, cor do cabelo (paleta), barba, roupa (qualquer conjunto do jogo, com filtro), arma (vazio = desarmado; "Da mao" pega a que esta na mao), movimento (parado ou raio), se revida ataques, se ataca zumbis, imortal |
| Falas | saudacao (quem chega perto), falas soltas (enquanto ha alguem por perto, a cada N s), agradecimento (depois de negociar), despedida; uma fala por linha, o NPC sorteia; tom do balao |
| Dialogo | trechos: o que o NPC diz e ate 6 respostas. Cada resposta leva a outro trecho, abre a loja, encerra ou **abre a janela de outro mod** (Eventos/presentes, Passe do Apoiador, Ranking, Faccoes, Missoes do TsT); pode **requerer** uma marca (`!marca` = nao pode ter) e **dar** uma marca. Renomear um trecho leva as respostas junto |
| Loja | ofertas: o que o jogador recebe e o que paga (ate 3 partes cada: item, dinheiro, tampinhas, zPoints; pagar vazio = gratis), limite por jogador, estoque total, marca exigida |
| Joias | **compra joias** (liga/desliga), moeda (dinheiro, tampinhas ou zPoints), preco da joia com diamante (padrao 2) e das outras (padrao 1); 0 = nao compra o grupo |
| No mundo | **icone no mapa** (tipo: historia, comercio, missao, evento, medico, guarda, informacao, pessoa; nome no mapa; todos ou so a staff); onde estao as copias; colocar onde estou, remover uma ou todas, **zerar a historia** (marcas e limites da loja de todos) |

O jogador ve **"Falar com <nome>"** no clique direito: a janela de conversa (texto do NPC e as respostas como
botoes) e, quando ha ofertas, a aba da loja com o motivo de cada oferta indisponivel e o saldo dele.

Com a compra de joias ligada, a loja ganha a linha **Vender suas joias** (mesmo sem ofertas): o jogador ve
quantas tem de cada grupo e quanto recebe, e **Vender tudo** vende de uma vez (ate 200 pecas, as com diamante
primeiro). A lista esta em `shared/NPCZ_40_Jewels`: 96 itens do jogo (20 com diamante, contando o diamante
solto; 76 outras, contando rubi, esmeralda, safira e ametista). Fora: relogios, pecas de osso, dente ou
caveira, plaquinhas, pulseira da amizade, medalhao, gravatas e joias de outros mods. Vale a mesma protecao
do pagamento (nada vestido, na mao, no cinto ou favorito). O cliente manda os numeros que o jogador viu
(`charJewels`); se a mochila ou o preco mudaram, nada e vendido. Sem limite por jogador nem estoque.

Regras do servidor:

- Tudo que vem do cliente e limpo pelo mesmo `NPCZ.Chars.sanitize` (acentos viram letras simples: as fontes
  do jogo desenham ASCII). Arma ou item que o jogo nao conhece: o salvar e recusado com o motivo.
- A conversa e decidida no servidor: o cliente manda so o trecho e o numero da resposta; texto, marcas e
  precos vem do modelo salvo. Precisa estar a `InteractRange` do NPC.
- Pagamento: itens e dinheiro (`Base.Money` $1, `Base.MoneyBundle` $100, com troco) saem da mochila e das
  bolsas, **nunca** de item vestido, na mao, no cinto ou marcado como favorito. Tampinhas vem da carteira do
  **The Survival Triade**; zPoints do saldo do **Server Shop** (o mesmo contrato do WeaponSkinShop). Moeda sem o
  mod dela: a oferta aparece como indisponivel. Se uma parte do pagamento falhar no meio, o que ja foi cobrado
  volta.
- Uma copia colocada e um registro comum do NPCZ (dono `npcz:char:<id>`, `meta.char`) com tres marcas novas
  no registro: `quiet` (nao usa os cumprimentos do nucleo), `noNeeds` (sem fome, sede nem salario) e
  `immortal` (nao perde vida, nem por mordida). Aparencia nova no registro: `beard`, `hairColor`, pele 1-5.
  Trocar sexo ou roupa recria o corpo (a roupa e posta quando o corpo nasce); o resto e repintado.
- Falas de texto livre: `NPCZ.Server.sayText(record, texto, tom)` (o texto viaja no comando `say`).
- **Intocavel**: um personagem imortal nao perde vida e nem reage -- golpe, tiro, arma apontada ou mordida de
  zumbi nao viram rancor, fala nem evento `attacked` (`NPCZ.Combat.untouchable`). Zumbis ja nao o atacam.
- **Janela de outro mod** (`@open:<id>` na resposta): a conversa fecha e o cliente abre a janela
  (`NPCZ.CharClient.OPENERS`: `REFZ07_EVE.openUI`, `RZApoWindow.toggle`, `RankingZ_Window.open`,
  `FactionsZ_Window.open`, `TsT_MissionBoard:openPanel`). Mod desligado: um aviso, sem erro.
- **Menu de clique direito**: o jogador ve uma linha so ("Falar com <nome>"); a staff ve uma linha com o nome
  do NPC (Falar, Editar personagem, Gerenciar NPC). Tudo de admin do NPCZ no chao fica dentro de **NPCZ
  (admin)** (colocar NPC, eventos de NPC, personagens): `NPCZ.Menu.adminMenu(context, worldobjects)`.
- **Icone no mapa**, como o dos postos: uma placa redonda com o simbolo do tipo em cada copia colocada, no
  mapa e no minimapa; com o mapa perto aparece o nome (e o titulo), e o mouse em cima abre um cartao. O
  servidor manda a lista (`charMap { pins }`) a todos depois de qualquer mudanca e a quem pede (`charMapAsk`,
  ao entrar e a cada 2 min). "So a staff": vai so para a staff, com o contorno apagado.

API (servidor) para outros mods:

```lua
NPCZ.API.characters()                           -- { [id] = modelo } (copias)
NPCZ.API.placeCharacter("c3", x, y, z, "S")     -- um evento colocando um personagem (record ou nil, err)
NPCZ.API.removeCharacter("c3")                  -- quantas copias sairam
NPCZ.API.characterFlag("usuario", "c3", "ajudou_vila")
NPCZ.API.setCharacterFlag("usuario", "c3", "ajudou_vila")   -- uma missao de outro mod avancando a historia
-- eventos em NPCZ.API.listen: charFlag { user, char, flag }, charTrade { user, char, offer }
```

Testes: `python test_chars.py` (servidor: limpeza, saneamento, permissao, colocar/editar, conversa, marcas,
loja com as 4 moedas, compra de joias, limite, estoque, devolucao, tick) e
`python .claude/skills/refugioz-ui/scripts/test_npcz_chars_offline.py` (editor e janela do jogador ligados ao
servidor real, previas PNG). **Ainda nao testado dentro do jogo.**

## Aviso para quem varre zumbis

Todo NPC de mod no B42 é um `IsoZombie`. Qualquer sistema que percorra
`cell:getZombieList()` para remover, contar, acelerar ou dar loot precisa
perguntar antes:

```lua
if NPCZ and NPCZ.isPerson(zed) then return end
```

`isPerson` também reconhece NPCs de outros mods, não só os do NPCZ.

## Comportamento

| O quê | Como |
|---|---|
| **Fala** | Balão sobre a cabeça. O servidor escolhe a chave e o índice; o cliente só mostra. Cumprimenta quem chega a 6 tiles (uma vez a cada 3 min por jogador), reclama de fome, agradece suprimentos |
| **Arma** | Na mão, por função ou definida pelo dono. Segura com a pose de pistola ou rifle (AnimSets `idle`) |
| **Revide** | Quem machuca o NPC vira alvo por `GrudgeMinutes` (padrão 10 min reais). O cliente que dirige o corpo mira e pede o tiro; o servidor confere rancor, alcance e ritmo, sorteia o acerto e aplica o dano no jogador |
| **Esquadrão** | NPCs com o mesmo `meta.squad` (`NPCZ.API.setMeta(id, { squad = "..." })`) dividem o rancor: atacou um, todos vão atrás, pelo mesmo tempo (quem tem a ordem "nunca atirar" fica de fora). No ZonesRefugioZ, encarregado e mercenário do mesmo posto são um esquadrão |
| **Fora do alcance** | Tiro de jogador mais longe que o alcance da arma do NPC (+2 tiles) **não causa dano** (o rancor conta mesmo assim). A vida do NPC é do NPCZ (`record.hp`): o corpo fica com vida alta no motor, e cada perda é lida e descontada — ou ignorada. Quem mata o corpo é o NPCZ, quando a vida chega a 0 |
| **Mira** | Jogador mirando no NPC: ele avisa conforme o que o jogador tem na mão — arma de fogo ("Abaixa isso."), arma branca ("Opa, guarda isso ai.") ou mãos vazias ("Ta me encarando por que?"). No terceiro aviso em 1 min, o evento `aimedAt` chega com `count = 3` — o dono decide a consequência |
| **Ronda** | O servidor escolhe um ponto a 3–12 tiles dentro da área a cada 25–60 s; o cliente que dirige anda até lá (AnimSets `walktoward`/`pathfind`). Não começa a andar com jogador a menos de 2 tiles, nem com alguém de quem tem rancor a até 30 tiles. Se a área muda (`setWander`) e o destino dele fica fora, ele volta para dentro em poucos segundos, com ou sem briga |
| **Curativo** | Menu "Tratar Ferimentos" com bandagem, abaixo de 85% de vida. Alimentado, recupera 3 por cento da vida por hora real |
| **Bandagem própria** | Todo NPC começa com 1 bandagem no inventário (os já existentes ganham uma, uma vez) e aceita bandagens do jogador. Abaixo de 50% de vida, com o corpo no mundo, usa a melhor que tiver em si mesmo e fala: bandagem com álcool +50%, bandagem +40%, pano rasgado +25% da vida máxima (a mesma tabela do curativo do jogador, `NPCZ.Items.BANDAGES`). No máximo uma a cada 15 s |
| **Loot** | Morto, deixa a arma, algumas balas e parte da despensa (feijão enlatado e garrafas d'água) |
| **Armas** | Arma de fogo entregue vai direto para a mão; a anterior vai para o inventário (a **arma de serviço**, da contratação, fica com ele: não sai do inventário nem cai ao ser dispensado — só no corpo, se morrer). Arma corpo a corpo fica no inventário. "Equipar" na janela troca a arma de fogo ou escolhe a arma corpo a corpo |
| **Sem munição** | Com a regra `NPCsUseAmmo` e uma arma corpo a corpo no inventário, ele a põe na mão: encara quem está a até 6 tiles e golpeia ao alcance (não persegue). Acerta jogadores com rancor e os zumbis que ele combateria; sem arma corpo a corpo, não luta |

| **Defesa** (opcional, `setDefense`) | Sem pessoa para mirar, atira no zumbi mais perto **dentro da área**. O servidor sorteia o acerto e grava a vida do zumbi (pistola: 2 tiros; rifle de caça ou escopeta: 1). Pessoas sempre têm prioridade |
| **Zumbis mortos** | Cada zumbi que o NPC derruba a tiro conta em `record.kills` (salvo com o mundo). O total aparece no painel "NPCs" e na janela de interação |
| **Ataque livre** (sandbox `AttackZombies`, padrão desligado) | Todo NPC armado atira em zumbis ao alcance e à vista, em qualquer lugar, **exceto dentro da área poupada** (`setSpared`). A área de `setDefense` sempre vale, com ou sem a opção |
| **Caçado** (opcional, `setHunted`) | O cliente que controla cada zumbi a até 12 tiles o leva até o NPC; colado, ele morde (0,2 de vida a cada 1,5 s). Zumbi com jogador a menos de 3 tiles, ou perseguindo jogador mais perto, fica com o jogador |

**Tiros em veículos** (sandbox `NPCShotsDamageVehicles`, padrão ligado): veículo entre o NPC e o
jogador é cobertura e leva 60% dos tiros. Jogador dentro de um veículo leva o tiro pelo **lado
virado para o NPC** (a área do carro — porta, para-brisa, traseira — mais perto do atirador):

- **Blindagem** (peça de mod com "Armor" no id, ex. KI5 `DAMNFrontLeftArmor`) com condição > 0
  segura todo acerto; a placa perde 25% do dano em condição.
- **Vidro inteiro e fechado** segura o acerto e leva o dano (2× o dano do tiro) até quebrar.
- **Vidro quebrado ou aberto**: o acerto passa em 80% das vezes, com 70% do dano.
- Lado sem vidro nem blindagem (caçamba, moto): regra antiga, passa em 45% com 70% do dano.

O que não chega no jogador, e metade dos erros, fica no veículo. A bala acha vidros, portas,
pneus (furam na hora), faróis ou o tanque; o dano sai pelo mesmo caminho dos reparos do jogo
(`transmitPart*`), e o pneu furado também vai para o cliente de quem dirige (a física do carro
roda lá). Com a opção desligada o carro não leva nada, mas ainda protege (45%, 70% do dano). Só
tiros em jogadores: tiros em zumbis nunca acertam veículos (senão os guardas de um posto
destruiriam os carros estacionados).

**Tiro no pneu** (`tireShot`, o chefe dos eventos): jogador num carro andando (> ~5 km/h) — o NPC
mira o pneu com ar mais perto dele em vez das pessoas, e grita ("Fura o pneu dele!"). Chance de
80%, menos com a distância e a velocidade (mínimo 25%). O pneu só **perde o ar** (sem perder
condição: uma bomba resolve), um a cada 8 s, no máximo 2 murchos; com 2 murchos ou carro
parado, volta a atirar no jogador.

**Proteção do jogador** (colete, capacete, roupa): tiro e golpe de NPC contam a defesa da parte
atingida, pelo próprio jogo (`getBodyPartClothingDefense`: defesa contra bala para tiro, contra
arranhão/corte para golpe — os números da tela de proteção do personagem). O dano cai até 75% com
defesa 100; com a defesa como chance, a bala não entra (sem bala alojada, sem ferida, metade do
dano como pancada) e a lâmina não corta, e o jogador vê "Sua proteção segurou a bala!". A peça
que protegeu (a melhor que cobre a parte) perde 1–3 de condição. Tudo é decidido uma vez no
servidor (`NPCZ.Arms.shield`) e vai no ferimento, então servidor e cliente aplicam o mesmo.

**NPCs invulneráveis** (sandbox `Invulnerable`, padrão desligado): vale para os NPCs
de serviço — postos, lojista, guardas do admin e contratados de outros mods. **Não**
vale para bandidos de evento/caçada (`meta.bandit` ou dono `npcz:event:`), que sempre
morrem, nem para personagens do editor (`npcz:char:`), que seguem só a marca "Imortal"
de cada um (`NPCZ.Bodies.invulnerable`). Para quem é coberto, nenhuma vida
perdida pelo motor conta — golpe, tiro, atropelamento, fogo, queda. O rancor
continua (quem bate vira alvo) e a mordida de zumbi de `setHunted` continua
tirando vida. Se o motor matar o corpo mesmo assim (facada na cabeça,
atropelar no chão), não é morte: nasce um corpo novo no posto em ~1 s, e o
loot de morte só é escrito quando o NPCZ mata de verdade, então não duplica.

Ele não foge. Persegue quem tem rancor, a até 25 tiles, quando está fora do alcance ou da visão, mas **nunca sai da área dele** (os retângulos de `setWander`; sem retângulos, 10 tiles do posto): na borda, para e encara. Com a ordem "parado no posto", não persegue.

## Eventos de NPC (bandidos)

Sistema à parte do núcleo (três arquivos `NPCZ_30_*`), que só fala com ele pela
API. Liga e desliga inteiro pelo sandbox `EventsEnabled` (página "NPCZ -
Eventos"); desligado com eventos rodando, eles terminam e os NPCs vão embora.

**Admin:** botão direito no chão → **NPCZ: Evento de NPCs** → escolhe a
dificuldade (ou aleatório), confirma. Pelo mesmo menu encerra um evento ativo,
ou usa **Limpar todos os eventos (forçar)** quando algo ficar preso: apaga
todos os eventos, remove todo NPC de evento (inclusive órfãos, sem evento, e
registros de mortos) e limpa o mapa de todos. Funciona mesmo com
`EventsEnabled` desligado.

| Dificuldade | NPCs | Armas de fogo | Vida (× `NPCHealth`) | Mochila do líder |
|---|---|---|---|---|
| Fácil | 3–4 | nenhuma (só armas brancas, `meleeOnly`) | 0,7 | trilha normal |
| Médio | 4–5 | 1–2 (pistola, revólver, escopeta) | 1,0 | trilha normal |
| Difícil | 5–6 | 3–4 (+ rifle de caça) | 1,3 | trilha grande |
| Extremo | 6–8 | 5–7 (+ fuzil de assalto) | 1,7 | trilha grande |
| **Mega** (só manual) | 10–20 | 8–16 (fuzis, escopetas) | 1,7 | trilha grande, loot ~2× o Extremo |

O **Mega** (`manual = true` em `E.TIERS`) só nasce pelo menu de contexto do admin: nunca sai no
"Aleatório" nem no agendador, e não pode ser fixado como dificuldade de um local. Acampamento de
14 tiles, alerta a 25. Conta como 1 evento em `EventMaxActive`, e os 10–20 NPCs contam no `MaxNPCs`
(padrão 64) — se o limite estourar, nascem só os que couberem.

- **Hostis:** a cada segundo cada um olha em volta; jogador a até metade do
  alcance da dificuldade (12–20 tiles), ou à vista no alcance inteiro, vira
  alvo do grupo todo (`API.setHostile`). Admin invisível ou em god mode é
  ignorado. São um esquadrão (`meta.squad`): atacou um, todos vão atrás.
- **Perseguição:** quem virou alvo é perseguido para qualquer ponto dentro
  do raio `EventChaseRadius` (50 tiles) em volta do ponto do evento
  (`API.setChase`), visto ou não — o rancor é renovado enquanto o jogador
  estiver dentro. A única forma de despistar é sair dessa área (o rancor
  acaba ~45 s depois). Terminada a luta, voltam andando para o acampamento.
- **Chefe:** o **líder** tem o dobro da vida (`E.BOSS_HP_MUL`) e fala dele
  ao entrar em combate; com arma de fogo (a partir do Médio), **munição
  infinita** (`infiniteAmmo`). No Fácil ele luta com arma branca.
- **Sniper chefe:** o líder **sempre** tem rifle de caça com luneta (`E.BOSS_GUN`), inclusive no
  Fácil, atira e avista (com linha de visão) a até `E.BOSS_REACH` (35) tiles (`reach`). Jogador
  fugindo de carro: ele mira os pneus primeiro (`tireShot`, ver "Tiro no pneu").
- **Dano de longe:** tiro de jogador só fere um bandido de até `E.HURT_REACH` (37) tiles
  (`hurtReach`) — até onde o chefe revida. Mais longe que isso, não causa dano (o rancor conta).
- **Armadura:** cada bandido sorteia colete balístico e capacete pela dificuldade (Fácil 0/0,
  Médio 15/15, Difícil 45/40, Extremo 80/70 %); o chefe do Difícil e do Extremo vem sempre com os
  dois. Protege **como a roupa do jogador** (`record.armor`, `Combat.throughArmor`, mesma regra de
  `Arms.absorb`): o acerto cai na cabeça (15%), no tronco (50%) ou num membro (35%); só a peça
  daquela área conta, com a defesa do próprio item (colete: bala 100 / corte 55; capacete militar:
  bala 0 / corte 80) vezes a condição que resta. O dano cai até 75% e, com a defesa como chance,
  a peça segura (metade do resto passa como pancada). Cada acerto gasta 1 de condição da peça no
  inventário do NPC — o colete que cai no corpo sai tão gasto quanto ficou. Quem tem colete veste
  um outfit que o mostra (`PrivateMilitia`, `Police_SWAT`; o outfit sorteia itens, então às
  vezes o visual não bate).
- **Loot:** o **líder** carrega uma mochila de trilha cheia (comida, água,
  remédios, ferramentas, valores, munição, às vezes uma arma e notas soltas;
  maço de $100 é raro: 0 / 10 / 20 / 35% por dificuldade),
  sorteada uma vez no início e guardada com o evento — vai para o corpo dele
  via `API.addDeathLoot`. Cada um também deixa a arma branca, as balas que
  sobraram e a arma de fogo (quem tinha). `EventLootMultiplier` escala a
  mochila.
- **Alerta:** todo jogador recebe um aviso no topo da tela (dificuldade,
  quantos, distância e direção) e a área aparece como um círculo no mapa e no
  minimapa — aproximada: o grupo está dentro, mas não no centro
  (`EventMapRadius`). Staff vê também um X no ponto exato.
- **Fim:** grupo eliminado (aviso para todos), admin encerra, ou acaba o
  tempo — `EventDurationHours` (12) horas **reais**, no relógio do NPCZ (só conta com o servidor
  ligado); o alerta e o mapa mostram quanto falta. Com o tempo esgotado, só vão embora quando
  ninguém está perto deles (no máximo 1 h real a mais). Quem sobra vai embora sem deixar nada.
- **Eventos automáticos** (`EventAutoEnabled`, ligado): o admin marca locais (menu de contexto →
  *Marcar local de evento aqui…*, ou *Marcar onde estou* na janela). O servidor guarda nome,
  coordenadas e até 16 posições de pé em volta (checadas na marcação, com o chão carregado — por
  isso o evento automático abre num local longe de todos; os corpos aparecem quando alguém chega).
  O agendador abre um evento de **dificuldade aleatória** num **local livre aleatório** sempre que
  há vaga (`EventMaxActive`, 3) e o cooldown acabou. **Todo evento que começa ou termina reinicia o
  cooldown** (`EventCooldownMinutes`, 60, minutos reais): sem nenhum ativo, abre o 1º; depois do
  cooldown, o 2º; depois, o 3º; cada um que termina adia o próximo. Tudo em tempo real.
- **Safehouses:** nenhum evento abre (automático, em local marcado ou pelo menu do admin) se houver
  safehouse no chão onde o grupo ficaria, mais 2 tiles; também não dá para marcar um local ali. Um
  local marcado antes de a safehouse existir é pulado e aparece como "safehouse" na janela do admin.
  A patrulha dos bandidos nunca escolhe um tile de safehouse, e quem já está dentro de uma sai
  andando. **Perseguição não muda:** atrás de um jogador, eles ainda entram (senão a base viraria
  abrigo no meio da luta). Teste: `python test_safehouse.py`.
- **Janela do admin** (`NPCZ_31_EventsAdmin`): botão **Eventos** no painel de NPCs (só staff) ou
  menu de contexto → *Gerenciar eventos e locais…*. Mostra o agendador (ligado/pausado, ativos/máximo,
  quando começa o próximo ou por que não começa), a lista de locais (marcar onde estou, iniciar
  evento no local, renomear, **dificuldade** — aleatória por padrão ou sempre a mesma, ex.: a prisão
  de Rosewood sempre Extremo —, remover) e os eventos ativos (encerrar, limpar tudo). Pausar/retomar e
  *Próximo agora* (pula o cooldown) ficam só no servidor (`NPCZ_Events.autoPaused`/`nextAutoH`).
  Staff com a janela aberta vê os locais no mapa-múndi (quadrado cinza; âmbar com evento).
- **Placar:** cada bandido morto conta para o último jogador que o acertou (até 30 s antes; o
  núcleo manda isso no evento `died { reason, killer }`). O jogador vê um aviso com o total. O
  placar não zera na morte do personagem, fica em `NPCZ_Events.kills` e é lido por outros mods
  com `NPCZ.Events.killTally()` (o Ranking Z mostra na aba "NPCs"). NPCs de posto nunca contam.
- Eventos ficam no ModData `NPCZ_Events` e sobrevivem a reinício.
  `EventMaxActive` limita quantos rodam juntos; os NPCs contam no `MaxNPCs`.

## O que ainda não tem

Fugir, cobertura e reações humanas a golpe (a animação de levar golpe ainda
é a de zumbi).
