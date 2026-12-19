# Factions Z

Gerenciador de **facções** para Project Zomboid Build 42: **ranking** (top 3 do servidor + lista em cards)
e **caixa de e-mail de recrutamento** (pedidos de entrada e convites).

Abre por um botão arrastável no HUD (ícone de **troféu**, na terceira posição acima do chat: depois do Ranking Z e do botão de NPCs do NPCZ). O selo vermelho
no botão mostra quantas mensagens não lidas o jogador tem. Com o RZ_UIKit 0.9+ e a opção "Agrupar ícones do HUD numa barra"
ligada, o botão entra na **barra de ícones do kit** (`RZUI.HudDock`, 2ª posição) com o mesmo selo; sem ela, volta o botão solto.

> O jogo já tem facções (dono + membros + tag). O Factions Z **não substitui nada disso**: ele **lê** as
> facções nativas e acrescenta ranking, perfil público e correio por cima. Criar/dissolver facção,
> expulsar membro e o convite final continuam sendo do jogo.

## Abas

| Aba | Quem vê | O que faz |
|---|---|---|
| **Ranking** | todos | Pódio (top 3) e todas as facções em **cards**: posição, brasão, nome, tag colorida, pontos, membros/online, líder, selo "Recrutando" e 4 barras (Vivos, Outposts, Missões, Zumbis). **Busca** por nome, tag ou líder (sem acento) e filtros **Recrutando / Com vagas / Online**: o servidor filtra a lista inteira (não só os 50 cards enviados) e o pódio continua o top 3 real. Duplo clique ou **Detalhes** abre a facção. |
| **Temporada** | todos | Temporada atual (número, dia X de Y, quanto falta), **prêmio de cada lugar** com a ilustração dos itens, aviso de prêmio esperando, **classificação da temporada** (top 5 + a sua facção), **como funciona** e **campeões anteriores**. Rola com a roda do mouse. |
| **Facção** | todos | Detalhes da facção selecionada (a sua por padrão): descrição, **conquistas**, valor de cada componente, membros (online/inativo/oficial, tempo vivo, zumbis, missões) e, na sua, histórico recente. O líder seleciona um membro e usa **Promover/Rebaixar** para os oficiais. |
| **Cofre** | quem tem facção | Saldo da facção, vagas (ocupadas/total), preço da próxima vaga, depósito de dinheiro, quem mais depositou e a **premiação semanal** (líder/oficial definem). |
| **Quadro** | todos | **"Procuro facção"**: anúncios de jogadores sem facção. Quem não tem facção usa **Anunciar/Retirar**; o líder e os oficiais selecionam um anúncio e **Convidam**. |
| **Gerenciar** | líder e oficiais | Descrição pública, mensagem de recrutamento, chave **Recrutando**, **convidar jogador pelo nome** e **meta semanal**. O líder também escolhe **brasão (40) e cor** (paleta ou barra de cores). |
| **Caixa** | todos | Pedidos de entrada (líder e oficiais) e convites de recrutamento (todos), com Aceitar / Recusar / Apagar. |

## Regras do ranking

Pontuação de **0 a 1000**. Cada componente é medido **em relação à facção líder daquele item** (mesma
ideia do "Top" do Ranking Z), depois ponderado:

| Componente | Peso | O que conta |
|---|---|---|
| **Vivos** | 30% | Soma das horas que os **personagens atuais** dos membros estão vivos **dentro da facção**. Quem morre recomeça do zero. Membros offline há mais de 14 dias deixam de contar (sem inflar a facção com contas fantasma). |
| **Outposts** | 30% | Mistura de: **tempo ativo** (horas acumuladas segurando outposts, 50%), **nível** (soma dos níveis dos outposts atuais, 30%) e **NPCs** (keeper/mercenário/clerk em serviço, 20%). Cada parte é medida contra a melhor facção naquela parte. |
| **Missões** | 30% | Missões do The Survival Triade concluídas **depois** de entrar na facção. |
| **Zumbis** | 10% | Zumbis mortos **depois** de entrar na facção. Nunca zera por morte. |

- Zero progresso = zero pontos. Componente que **ninguém** tem ainda é descartado e os pesos se
  redistribuem (o líder sempre chega a 1000) — por isso sem ZonesRefugioZ ou sem TsT o ranking continua
  funcionando com o que existir.
- Missões e zumbis são **deltas desde a entrada**: quem entra com 500 missões não traz isso para a facção.
- Pesos, partes do outpost, prazo de inatividade, cooldown e limites: **um só lugar**,
  [FactionsZ_Core.lua](42/media/lua/shared/FactionsZ_Core.lua). A dica do "i" na janela é gerada dos pesos.

## Ligas (Latão → Diamante)

Além da posição no ranking (relativa), cada facção tem uma **liga**, como num jogo ranqueado. O emblema
aparece no card, no pódio e na aba Facção (com barra de progresso até a próxima liga).

| Liga | Pontos de liga (LP) |
|---|---|
| Latão | 0 |
| Bronze | 100 |
| Prata | 250 |
| Ouro | 450 |
| Platina | 650 |
| Diamante | 850 |

- **LP é absoluto (0 a 1000)**: cada item é medido contra uma **meta fixa** (e não contra o líder), limitado a
  100% e ponderado com os mesmos pesos do ranking. Por isso uma facção sozinha não vira Diamante só por ser a 1ª.
- **Sobe na hora**; só **desce** se o LP cair **25 pontos abaixo** do mínimo da liga (evita oscilar na fronteira).
  Subidas e descidas entram no histórico da facção.
- **Metas calibradas com o export real do servidor (15/11/2026, 854 jogadores)** em
  `FactionsZ.League.goals` ([FactionsZ_Core.lua](42/media/lua/shared/FactionsZ_Core.lua)):

  | Item | Meta (100%) | Base |
  |---|---|---|
  | Vivos | 10.000 h somadas | melhores jogadores: 1.900–3.400 h; `DayLength=4` → 1 h de jogo = 5 min reais |
  | Missões | 240 | melhores: 47–70 cada; existem 175 por jogador |
  | Zumbis | 50.000 | melhores: 7 mil–31 mil cada |
  | Outposts: tempo | 14.000 h | ≈ 1,6 mês real segurando 1 outpost |
  | Outposts: nível / NPCs | 10 / 3 **por vaga** | `MaxOutpostLevel=10`; keeper + mercenário + clerk; dobra se o sandbox liberar vários outposts por facção |

  Ritmo previsto para uma facção de **6 membros ativos**: 1ª semana ≈ Bronze; um mês típico ≈ Prata/Ouro
  (com outpost); Diamante ≈ 2–3 meses de tudo ao mesmo tempo, só para as melhores. **Isto é uma estimativa
  a partir de dados por jogador** (o export não traz facções nem outposts): depois de 2–3 semanas rodando,
  confira as facções reais e ajuste as metas.
- Emblemas: arte própria gerada por [gen_tier_icons.py](gen_tier_icons.py) (formas diferentes por liga:
  liso, 1/2/3 divisas + coroa, estrela, gema), em `42/media/ui/FactionsZ/` nos tamanhos 16, 24 e 48.

## Oficiais

O jogo só conhece *dono* e *membro*; os **oficiais** são um cargo do Factions Z, guardado no `ModData` (o jogo nem sabe que existem).

- O líder nomeia até **3 oficiais** na aba *Facção* (seleciona o membro e clica **Promover**). Quem sai da facção ou vira dono perde o cargo.
- Oficial **pode**: ler e responder a caixa da facção (aprovar/recusar pedidos), convidar pelo nome, usar o **Quadro**, ligar/desligar **Recrutando** e editar a mensagem de recrutamento.
- Oficial **não pode**: editar a descrição, escolher brasão/cor, nomear oficiais, expulsar ou dissolver (isso continua do dono, no jogo).
- **O convite oficial do jogo só sai do dono.** Quando o oficial aprova um pedido: com o líder **online**, o servidor manda o cliente do líder enviar o convite (sem o líder precisar clicar); com o líder **offline**, o pedido fica **pré-aprovado** ("aprovado por fulano") até o líder entrar. O líder e os oficiais compartilham a mesma caixa.

## Quadro "Procuro facção"

- Só quem **não tem facção** (e não está no cooldown de 24 h) anuncia: um anúncio por jogador, texto de até 160 caracteres.
- O anúncio mostra **horas vivo, zumbis e missões** do personagem (atualizados ao vivo quando o autor está online) e se ele está online.
- Dura **7 dias**, some quando o autor entra numa facção, e a lista guarda no máximo **40** anúncios (o mais antigo sai).
- O líder/oficial seleciona o anúncio e clica **Convidar**: vira um convite na caixa do jogador (mesmo fluxo do convite por nome).

## Conquistas da facção

Selos permanentes, avaliados a cada ranking recalculado (ao abrir a janela e **uma vez por hora de jogo**, mesmo sem ninguém olhando). Passe o mouse num ícone da aba *Facção* para ver nome e descrição.

| Conquista | Regra |
|---|---|
| Esquadrão / Batalhão | 5 / 10 membros ao mesmo tempo |
| Mil mortos / Dez mil mortos | 1.000 / 10.000 zumbis mortos pela facção |
| Missionários / Veteranos de missão | 25 / 100 missões concluídas pela facção |
| Sobreviventes | 1.000 h de vida somadas dentro da facção |
| Primeiro posto / Posto máximo / Guarnição completa | 1º outpost / outpost no nível máximo (10) / 3 NPCs de serviço |
| Liga Ouro / Liga Diamante | chegou à liga |
| Veterana | 30 dias de existência |
| Campeã | foi a 1ª do ranking (com pelo menos outra facção) |

A **primeira avaliação** de cada facção grava em silêncio tudo que ela já tinha (instalar o mod num servidor rodando não gera enxurrada de avisos). A lista e as metas estão em `FactionsZ.Achievements` ([FactionsZ_Core.lua](42/media/lua/shared/FactionsZ_Core.lua)).

## Cofre e vagas

A facção tem um **cofre** e um **limite de membros (vagas)**.

- **Depositar:** qualquer membro deposita dinheiro **do inventário** na aba *Cofre* (digite o valor ou use **Tudo**). Conta como dinheiro o que estiver em `CurrencyItems` no Sandbox (padrão `Base.Money=1,Base.MoneyBundle=100`); usa as notas menores primeiro e devolve o troco em notas se um maço for maior que o depósito. O dinheiro é da facção e **só serve para comprar vagas** (não dá para sacar).
- **Vagas:** toda facção começa com **3** vagas (`BaseSlots`). **Qualquer membro** pode comprar **uma vaga por vez** com o saldo do cofre, pelo preço `SlotUpgradeCost`, até o limite `MaxSlots`. **A partir de `SlotDoubleAfter` vagas (padrão 5) cada vaga nova custa o dobro** (a aba *Cofre* sempre mostra o preço da próxima). Facções que já começam com 5 vagas ou mais pagam o preço dobrado.
- **Facções que já têm mais membros que o inicial** são aceitas: a capacidade delas começa no tamanho atual (nenhum membro é removido). Se já passam de `MaxSlots`, mantêm os membros mas não compram mais vagas.
- **Onde o limite vale:** pedido de entrada, convite pelo Quadro/nome, aprovação na caixa e aceite de convite. Facção cheia aparece como `5/5 membros` no ranking e não aceita pedidos.
- **Convite nativo:** a tela de facção do próprio jogo não passa pelo servidor do mod. Por isso o cliente do líder **bloqueia `sendFactionInvite` quando a facção está cheia** (só os convites feitos pelo mod, já checados pelo servidor, passam). É uma proteção do lado do cliente: quem burlar o cliente consegue convidar pela tela do jogo, e os membros extras ficam na facção (nada é removido) até o admin resolver.
- **Sandbox (página *Factions Z*):** `SlotLimit` (liga/desliga o limite; desligado, o cofre só junta dinheiro), `BaseSlots`, `MaxSlots`, `SlotUpgradeCost`, `SlotDoubleAfter` (0 = o preço nunca dobra), `WeeklyPrizeMax` (premiação semanal; 0 = desligada) e `CurrencyItems`.
- Depósitos e vagas compradas vão para o histórico e avisam os membros online.

### Aba Admin (só para administrador do servidor)

Quem tem nível de acesso **Admin** (moderador/GM não) vê a aba **Admin** e configura as temporadas **dentro do jogo**, sem mexer no Sandbox nem reiniciar:

- **Duração** (dias reais, `0` desliga), **dias mínimos na facção** e **quantas facções são premiadas** (1 a 3);
- o **prêmio do 1º, 2º e 3º lugar**, em itens (`Modulo.Item:qtd` separados por vírgula, ex.: `Base.Money:500,Base.Axe`). O servidor **confere se cada item existe** no jogo e recusa o que não existe; vazio = sem prêmio naquele lugar;
- **Salvar** vale na hora para a temporada em andamento. Os valores salvos **substituem o Sandbox** (a aba avisa quando é assim); **Padrão** apaga a personalização e volta ao Sandbox;
- **Encerrar agora** fecha a temporada na hora (paga os prêmios e abre a próxima), com confirmação em dois cliques.

A aba só é desenhada para admin, mas **todo comando é checado de novo no servidor** (um cliente modificado que mande os comandos sem ser admin é barrado) e cada alteração fica no log do servidor.

## Premiação semanal por contribuição

O **líder ou um oficial** pode premiar com **dinheiro do cofre** o **1º lugar** ou o **top 3** da **contribuição semanal** dos membros. Fica na aba *Cofre*: escolha *1º lugar* ou *Top 3*, digite o valor de cada lugar e clique em **Aplicar** (*Sem prêmio* + **Remover** tira a premiação).

- **Contribuição semanal** = horas vivo, missões e zumbis de cada membro **na semana**, com os mesmos pesos da contribuição geral. Quem não contribuiu nada na semana não ganha. Todos veem o ranking da semana e o prêmio de cada lugar na aba *Cofre*.
- **Só com saldo, e o valor fica retido:** o prêmio só pode ser definido se o cofre tem o total; no momento de definir, esse dinheiro **sai do saldo e fica retido** (não dá para gastar em vagas nem prometer duas vezes). Trocar o prêmio devolve o que estava retido antes de reter o novo valor; remover devolve tudo.
- **Semana:** 7 dias reais a partir de quando o prêmio é definido. Ao fechar, os vencedores recebem o dinheiro (botão **Prêmios**, em notas/maços do `CurrencyItems`, maços primeiro), os lugares sem vencedor (ou vencedor que saiu) **voltam ao cofre**, e a contagem da semana zera.
- **Renovação automática:** se o cofre tem o valor para a semana seguinte, o mesmo prêmio é retido de novo e continua; se não tem, a premiação **termina** (histórico e aviso aos membros online).
- **Sandbox:** `WeeklyPrizeMax` é o máximo que cada lugar pode pagar (padrão 5000); `0` desliga a premiação semanal.
- Um oficial também define a premiação (como o dinheiro é da facção, vale a confiança que o líder tem nos oficiais).

## Contribuição por membro

Na lista de membros da aba *Facção* cada linha mostra o **% de contribuição** do membro: a fração dele em horas vivo, missões e zumbis dentro da facção, com os mesmos pesos do ranking (componentes em que a facção ainda não tem nada ficam de fora). A lista é ordenada por contribuição (líder e oficiais primeiro) e o maior contribuinte ganha um troféu (só com 2+ membros).

## Metas semanais

O **líder ou um oficial** define, na aba *Gerenciar*, uma meta de **zumbis por membro** na semana: **100, 500, 1000 ou 5000** (ou "Sem meta").

- A semana tem **7 dias reais** e começa quando a meta é definida; depois recomeça sozinha a cada 7 dias. Trocar o valor no meio da semana mantém o progresso.
- A aba *Facção* mostra a meta, a sua barra de progresso (se você é membro), quantos já cumpriram e o tempo que falta. Na lista, cada membro tem uma linha fina de progresso (verde = cumpriu); passar o mouse mostra os números da semana.
- Quem cumpre a meta recebe um aviso e os colegas online também. Ao fim da semana o histórico registra "X/Y cumpriram".

## Temporadas e prêmios

Opções no **Sandbox** (página *Factions Z*):

| Opção | Padrão | O que faz |
|---|---|---|
| `SeasonDays` | 30 | Duração da temporada em **dias reais**. `0` desliga as temporadas. |
| `SeasonMinMemberDays` | 7 | Dias reais mínimos na facção para receber o prêmio ao fim da temporada. |
| `SeasonTopFactions` | 3 | Quantas facções do topo são premiadas (1 a 3). |
| `SeasonPrize1/2/3` | `Base.Money:500` / `300` / `150` | Itens do 1º/2º/3º lugar: `Modulo.Item:quantidade` separados por vírgula (ex.: `Base.Money:500,Base.Bandage:5`). **Ajuste para os itens do seu servidor.** |
| `PrizesToBank` | ligado | Dinheiro dos prêmios (temporada e semanal) creditado na conta do banco do Survivor Shop ao resgatar. Sem o Survivor Shop, vem em notas. |

- O ranking da temporada conta **só o que foi feito dentro da temporada** (zumbis, missões, horas vivo e horas de outpost), com as mesmas regras e pesos do ranking geral. O ranking geral, as ligas e as conquistas **não mudam**: nada é zerado, só os contadores da temporada recomeçam. Em especial, a **liga (Latão até Diamante) é permanente durante todo o save**: ela vem dos acumulados da facção (zumbis, missões, tempo vivo, outposts), que a temporada nunca toca, então virar a temporada não rebaixa nem promove ninguém. Há teste automático que garante isso.
- Ao fim da temporada as facções premiadas ganham um **título** (aparece na aba *Facção*) e cada membro que está na facção há `SeasonMinMemberDays` dias ou mais ganha o prêmio do lugar da facção. Só conta facção com pontos na temporada.
- O prêmio fica guardado até o jogador **resgatá-lo** (botão **Resgatar** no aviso da aba *Temporada*, ou **Prêmios** no Ranking/Facção; aviso ao logar). Um item inválido no Sandbox é ignorado com um aviso no log do servidor.
- **Dinheiro vai para a conta do banco:** com o mod **Survivor Shop** ativo e `PrizesToBank` ligado (padrão), o dinheiro do prêmio (os itens de `CurrencyItems` do prêmio da temporada e o prêmio semanal do cofre) é **creditado direto na conta do banco** do jogador, com uma linha "Transferência recebida - Facções" no extrato. Os demais itens vão para o inventário. Sem o Survivor Shop, com a opção desligada ou se o banco recusar, o dinheiro vem em notas/maços no inventário (nada se perde).
- O dinheiro do prêmio é pago **inteiro** (`Base.Money:500` paga 500; `Base.MoneyBundle:2` paga 200). Os demais itens continuam limitados a 100 unidades cada.
- O Ranking mostra "Temporada N - tempo restante" e a aba *Facção* mostra a posição da facção na temporada.
- Quem já estava na facção quando o mod foi instalado conta os dias a partir da instalação.
- O fim da temporada é verificado quando o ranking é recalculado (a cada hora de jogo, ~5 min reais); mudar `SeasonDays` vale na hora para a temporada em andamento.

## Identidade visual

O líder escolhe um **brasão** (40: escudo, caveira, estrela, coroa, raio, chama, espadas, castelo, lobo, asas, radiação, âncora, machado, mira, gema, cruz médica, sol, lua, pinheiro, pata, aranha, engrenagem, elmo viking, tridente, coração, chave, malho, olho, ferradura, trevo, caveira e ossos, bússola, divisas, base, fogueira, flecha, serpente, touro, coruja, dado) e uma **cor** na aba *Gerenciar*: 8 cores prontas **ou** a **barra de cores**, que cobre todo o espectro (clique ou arraste; escolher uma cor pronta tira a cor livre). O brasão e a tag aparecem coloridos nos cards, no pódio e no cabeçalho da facção. Sem escolha, a facção recebe um padrão estável derivado da sua chave (sorteado só entre os 24 primeiros brasões, então adicionar brasões novos nunca muda o visual de quem não escolheu). A cor livre é guardada como um matiz (0 a 359) validado no servidor. Arte: silhuetas brancas geradas por [gen_crest_icons.py](gen_crest_icons.py) (`media/ui/FactionsZ/crest_<n>_<16|24|48>.png`), tingidas na hora de desenhar.

**Brasão sobre a cabeça.** O brasão também aparece, na cor da facção e na altura do texto, logo à esquerda do nome
que o jogo escreve sobre a cabeça dos membros (`[TAG] nome`). Ele segue as mesmas regras da tag do jogo: só aparece
quando a tag aparece (tag pública, você mesmo ou alguém da sua facção; nome visível; sem disfarce; fora de veículo).
O servidor manda o mapa *nome da facção → brasão/cor* (`Crests`) quando um cliente vê uma facção que não conhece e
para todos quando o líder troca o estilo; o desenho é do cliente ([FactionsZ_Nameplate.lua](42/media/lua/client/FactionsZ_Nameplate.lua)).

## Avisos aos membros

O servidor manda um aviso pequeno (toast) **só para os membros online da facção** quando alguém **entra** ou **sai**, a facção **sobe/cai de liga**, ganha uma **conquista** ou alguém vira/deixa de ser **oficial**. Ao entrar no jogo, quem tem mensagens não lidas recebe um aviso, além do selo do botão. Nada é transmitido para o servidor todo.

## Caixa de e-mail (recrutamento)

1. O líder liga **Recrutando** em *Gerenciar* (e escreve a descrição). A facção ganha o selo no card.
2. **Jogador → facção:** em *Ranking*, seleciona a facção e clica **Pedir entrada** (mensagem opcional).
   O pedido cai na **caixa da facção**; o líder é avisado na hora se estiver online.
3. **Facção → jogador:** em *Gerenciar*, o líder digita o nome e clica **Convidar**; vira um convite na
   caixa do jogador (online ou offline; expira em 14 dias).
4. Quando o líder **aceita** um pedido (ou o jogador aceita um convite), o servidor manda o **cliente do
   líder** enviar o **convite oficial do jogo** (`sendFactionInvite`). O jogador vê o pop-up nativo e
   aceita. Só então ele entra na facção — o mod nunca altera membros por conta própria.
   - O convite nativo só alcança jogador **online**; se o candidato estiver offline o líder é avisado e o
     pedido fica pendente.
   - Convite aceito com o líder offline vira um pedido "pré-aprovado" na caixa da facção (um clique depois).
5. **Cooldown de 24 h reais:** quem sai, é removido ou tem a facção dissolvida não consegue **pedir entrada
   nem aceitar convite** por 24 h. Limites: 3 pedidos pendentes por jogador, 10 convites pendentes por
   facção, 30 mensagens por caixa.

## Limitações (o que o jogo não deixa fazer)

- **Cargos só até onde dá.** O jogo só conhece *dono* e *membro*, e o servidor só aceita convite/remoção/tag
  vindos do dono. Por isso os **oficiais** são do Factions Z e só mexem em recrutamento (ver *Oficiais*); expulsar,
  dissolver e o convite oficial continuam sendo do dono. Cargos com permissões "de verdade" exigiriam trocar o
  sistema de facção nativo, o que este mod evita de propósito.
- **O cooldown de 24 h não bloqueia o fluxo nativo** (criar/entrar por fora do mod): ele vale para o correio
  do Factions Z. Bloquear o nativo exigiria interceptar pacotes do jogo.
- **Horas de outpost ficam no ranking depois que a facção perde o outpost** (histórico de domínio). Por isso um
  card pode mostrar "Outposts 100%" com 0 outposts agora; a aba *Facção* escreve "Sem outposts agora - histórico Xh".
- **Tempo ativo de outpost** só acumula enquanto o servidor roda (a cada 10 minutos de jogo) e **fica** quando a
  facção perde o outpost (histórico de domínio). Se preferir que o histórico zere ao perder o outpost, é um ajuste pequeno em `FactionsZ_20_Tracker.lua`.

- **Brasão sobre a cabeça é desenhado por fora.** O nome sobre a cabeça é um texto único do jogo que não aceita
  ícone colorido, então o mod remonta a mesma linha para medir onde ela começa. Fica à esquerda da linha inteira:
  com cargo visível (ex.: `admin`) o brasão vem antes do cargo. O ícone de voz (VOIP falando) não é visível ao Lua,
  então enquanto alguém fala a linha cresce e o brasão pode encostar no ícone de voz. Com a opção de servidor
  *MouseOverToSeeDisplayName* ligada o brasão não aparece nos outros jogadores (não dá para saber o hover).

## Desempenho (servidor 30+ jogadores)

- O ranking também é recalculado **uma vez por hora de jogo** (`EveryHours`, ~5 min reais com `DayLength=4`) para
  notar ligas e conquistas sem ninguém com a janela aberta: um laço sobre as facções, sem trabalho por jogador.
- **Nenhum listener por kill/tick de jogador.** Membros online são amostrados em lote a cada 10 minutos de
  jogo e, sob demanda, quando alguém abre o ranking (cache de 10 s no servidor, 30 s no cliente).
- A janela **nunca faz polling**: dados só mudam ao abrir, ao entrar em aba que precisa de dado novo, ao
  atualizar ou numa resposta a uma ação. O único pacote não solicitado é um `MailNotice` mínimo para o
  destinatário de uma mensagem nova.
- Cooldown de 500 ms por (jogador, comando) no servidor, espelhado no cliente; comandos desconhecidos
  dividem **uma** chave. Máx. 50 cards por pedido.
- **Segurança:** o cliente só esconde botões; o servidor revalida tudo (dono, cooldown, limites). Todo texto
  digitado é limpo de controles e cortado (descrição 240, mensagens 160–200).
- Dados em ModData `FactionsZ_Data` (separado do Ranking Z e do TsT). Se a lista de facções do jogo ainda não
  carregou no boot, nada é apagado (roster "não confiável").

## Dependências (soft, de propósito)

Sem `require=` no `mod.info` (mesmo motivo do Ranking Z: o PZ derruba o mod inteiro se uma dependência não
resolve).

- **`RZ_UIKit`**: só no **cliente** (janela e botão). Sem ele a UI some com aviso no log e o servidor segue
  funcionando. Precisa estar na lista `Mods=` do servidor.
- **`ZonesRefugioZ`** (opcional): outposts, níveis e NPCs. Sem ele o componente Outposts é descartado.
- **`TheSurvivalTriade`** (opcional): missões. Sem ele o componente Missões é descartado.

Instalar: adicionar `FactionsZ` (e `RZ_UIKit`) ao `Mods=` e `WorkshopItems=` do servidor.

## Testes (offline, sem o jogo)

```
python Contents/mods/FactionsZ/test_factions.py                       # servidor: pontuação, deltas, cooldown, correio, oficiais, conquistas, quadro, avisos
python .claude/skills/refugioz-ui/scripts/test_factionsz_offline.py   # UI: janela, abas, botões, caixa, quadro, oficiais, fontes grandes, prévias PNG
python .claude/skills/refugioz-ui/scripts/rzui_lint.py Contents/mods/FactionsZ
```

> **Nada disto foi testado dentro do jogo ainda.** Pontos que só o jogo confirma: a API `Faction`
> (`getFactions`/`getPlayers`/`getOwner`), `sendFactionInvite` a partir do cliente do dono (inclusive quando quem
> aprovou foi um oficial), `ISTextEntryBox` multilinha e `setEditable` (descrição travada para oficial), os ids
> estáveis do ZonesRefugioZ, o depósito do cofre (`getAllTypeRecurse` + `Remove` + `sendRemoveItemFromContainer`), o bloqueio de
> `sendFactionInvite` no cliente com a facção cheia, a entrega dos prêmios (`AddItem` + `sendAddItemToContainer` com os itens do seu Sandbox), a página
> *Factions Z* do Sandbox e o tamanho real da janela com a sua escala de fonte (a altura da aba *Facção* é
> calculada pela fonte; o teste offline cobre fontes grandes).
