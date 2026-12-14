# RZ_Apoiador - Passe da Temporada + vitrine do Apoiador

Janela unica (menu ESC -> **PASSE E APOIADOR**, ou **F9**):

- **Em cima: Passe da Temporada.** Duas trilhas de recompensas liberadas dia a dia a partir do inicio da
  temporada: a **gratis** (todos) e a **do passe**. Cada cartao vira RESGATAR quando o dia chega; o servidor
  valida tudo (temporada ativa, dia liberado, trilha, ja resgatado).
- **Embaixo: beneficios do Apoiador** - so vitrine (texto + icone). Este mod **nao** gerencia o Apoiador
  (safehouse, vagas de claim de veiculo e o cargo continuam nos mods/sistemas de sempre).

## Quem tem o passe (trilha do passe liberada)

1. **Cargo do jogo**: o nome do role do jogador esta em `PassRoleNames` (padrao `{ "Passe" }`, sem diferenciar
   maiusculas). O jogo so permite um role por jogador, entao este cargo e independente do Apoiador.
2. **Ativacao manual do admin**: botao **ADMIN** na janela -> busca por nick (online + offline; usa tambem a busca do
   Server Shop quando instalado) -> **LIBERAR PASSE**, com dias opcionais (vazio = ate o fim da temporada).
   Lista de liberacoes ativas e botao **REVOGAR**. Quem tem o cargo continua com acesso mesmo sem liberacao manual.

## Configuracao

`42/media/lua/shared/RZ_Apoiador/Config.lua`: temporada (`id`, `name`, `startsAt`, `endsAt`, relogio do servidor),
`PassRoleNames`, `FreeTrack`, `PassTrack` (item / bundle / voucher de zPoints) e `Benefits` (vitrine).
Trocar o `Season.id` abre uma nova temporada (resgates comecam do zero). Os valores de recompensa que vem no
arquivo sao **exemplos**.

Recompensa `voucher` usa o item `Base.zPointsVoucher` do mod **Server Shop** (mesmo metodo do mod Eventos).

## Dependencias

RZ_UIKit (soft, so no cliente: sem ele a janela nao abre e o log avisa). Server Shop (so para vouchers e para a
busca de jogadores offline do painel admin).

## Dados

ModData `RZ_Apoiador` (`claims` por jogador e temporada, `grants` das liberacoes manuais). Logs `[RZ_Apoiador]`
no console do servidor.
