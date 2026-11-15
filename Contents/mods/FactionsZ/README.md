# Factions Z

Gerenciador de **facções** para Project Zomboid Build 42: **ranking** (top 3 do servidor + lista em cards)
e **caixa de e-mail de recrutamento** (pedidos de entrada e convites).

Abre por um botão arrastável no HUD (ícone de **troféu**, na terceira posição acima do chat: depois do Ranking Z e do botão de NPCs do NPCZ). O selo vermelho
no botão mostra quantas mensagens não lidas o jogador tem.

> O jogo já tem facções (dono + membros + tag). O Factions Z **não substitui nada disso**: ele **lê** as
> facções nativas e acrescenta ranking, perfil público e correio por cima. Criar/dissolver facção,
> expulsar membro e o convite final continuam sendo do jogo.

## Abas

| Aba | Quem vê | O que faz |
|---|---|---|
| **Ranking** | todos | Pódio (top 3) e todas as facções em **cards**: posição, nome, tag, pontos, membros/online, líder, selo "Recrutando" e 4 barras (Vivos, Outposts, Missões, Zumbis). Duplo clique ou **Detalhes** abre a facção. |
| **Facção** | todos | Detalhes da facção selecionada (a sua por padrão): descrição, valor de cada componente, membros (online/inativo, tempo vivo, zumbis, missões) e, na sua, histórico recente (entrou/saiu). |
| **Gerenciar** | só o líder | Descrição pública, mensagem de recrutamento, chave **Recrutando** e **convidar jogador pelo nome**. |
| **Caixa** | todos | Pedidos de entrada (líder) e convites de recrutamento (todos), com Aceitar / Recusar / Apagar. |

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

- **Sem ranks/cargos com permissões.** O jogo só conhece *dono* e *membro*, e o servidor só aceita convite
  /remoção/tag vindos do dono. Cargos "de verdade" exigiriam trocar o sistema de facção nativo, o que este mod
  evita de propósito. Possível evolução: *oficiais* que só leem e triam a caixa (o dono continua enviando o
  convite oficial).
- **O cooldown de 24 h não bloqueia o fluxo nativo** (criar/entrar por fora do mod): ele vale para o correio
  do Factions Z. Bloquear o nativo exigiria interceptar pacotes do jogo.
- **Tempo ativo de outpost** só acumula enquanto o servidor roda (a cada 10 minutos de jogo) e **fica** quando a
  facção perde o outpost (histórico de domínio). Se preferir que o histórico zere ao perder o outpost, é um ajuste pequeno em `FactionsZ_20_Tracker.lua`.

## Desempenho (servidor 30+ jogadores)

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
python Contents/mods/FactionsZ/test_factions.py                       # servidor: pontuação, deltas, cooldown, correio
python .claude/skills/refugioz-ui/scripts/test_factionsz_offline.py   # UI: janela, abas, botões, caixa, prévias PNG
python .claude/skills/refugioz-ui/scripts/rzui_lint.py Contents/mods/FactionsZ
```

> **Nada disto foi testado dentro do jogo ainda.** Pontos que só o jogo confirma: a API `Faction`
> (`getFactions`/`getPlayers`/`getOwner`), `sendFactionInvite` a partir do cliente do dono, `ISTextEntryBox`
> multilinha na janela e os ids estáveis do ZonesRefugioZ.
