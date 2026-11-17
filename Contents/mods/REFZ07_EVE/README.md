# REFZ07_EVE

Project Zomboid Build 42 mod (tested on 42.20.4) for individual daily rewards, a server event calendar and update notices.

## Interface

A janela usa o kit do servidor (**RZ_UIKit**, dependencia SOFT como no RankingZ: sem `require=` no
`mod.info`; sem o kit a janela nao existe e o log avisa, o servidor e o aviso de login seguem normais).
Textos em `42/media/lua/shared/Translate/{PTBR,EN}/UI.json`.

Cada recompensa tem uma **ilustracao exclusiva** (arte propria, 128x128) em
`42/media/ui/REFZ07_EVE/Rewards/`, gerada por `gen_reward_icons.py` (`python gen_reward_icons.py`; grava
tambem `rewards_preview.png`). O campo `icon` da recompensa escolhe o arquivo; sem ele o cliente usa a arte
pelo item (`Base.Money`, `Base.Crowbar`, `Base.TinnedBeans`, `Base.Axe`, voucher 100/200, veiculo) e, por
ultimo, o icone do proprio item ou `presente.png`.

Artes: `kit_piloto` `dinheiro` `voucher_100` `voucher_200` `pe_de_cabra` `feijao` `machado` `presente` `veiculo` `bau`.

## Access

- `ESC` → **EVENTOS**, no mesmo menu em que o Server Shop cria seu atalho. Um `*` aparece ao lado do texto
  quando ha um resgate disponivel ou um evento comecando em breve (pode ser desligado em Configuracoes).
- `F8`: atalho de fallback.

## Tabs

- **Resgates diarios**: sequencia de 7 dias, com 24h reais entre resgates. Abaixo dela fica o
  **resgate de 30 dias** (grade de 30 cartoes), que so libera depois do 7o dia: a mesma contagem de 24h vale
  para as duas trilhas (um resgate por dia), e o servidor e quem decide de qual trilha sai o proximo. Cartoes
  com `highlight = true` (dias 5, 10, 15, 20, 25 e 30) ganham uma estrela dourada; o dia 30 usa a arte `bau`.
- **Calendario**: grade do mes com eventos/avisos marcados por dia; selecionar um dia mostra local, descricao,
  contagem regressiva e um toggle "notificar-me" por evento.
- **Atualizacoes**: changelog do servidor (lista com roda do mouse e barra de rolagem).
- **Configuracoes**: preferencias locais do jogador (aviso de login, aviso pre-evento, selo no menu ESC) e,
  para administradores, tres botoes de teste: recarregar `REFZ07_EVE.ini` sem reiniciar o servidor, resetar
  o proprio progresso de resgates diarios (volta pro dia 1, cooldown zerado), e resgatar todas as recompensas das duas trilhas de
  uma vez (ignora cooldown e ordem; deixa as duas trilhas concluidas).

## Server configuration

Edit `42/REFZ07_EVE.ini` (ou `<Zomboid>/Lua/REFZ07_EVE.ini` para sobrescrever) para mudar recompensas,
eventos e atualizacoes sem editar o mod. `42/media/lua/shared/REFZ07_EVE/Shared.lua` define os valores
internos usados quando o `.ini` nao pode ser lido.

- O 7-day sequence usa 24 horas reais de servidor entre resgates.
- `MonthlyRewards` (mesmo formato de `DailyRewards`, dias 1..30) define o resgate de 30 dias; `MonthlyRewards = {}`
  desliga a trilha. Sem a chave no `.ini` valem os 30 dias de `Shared.lua`. Jogadores que ja tinham concluido os
  7 dias comecam o dia 1 dos 30 no proximo resgate. O botao de admin "Resgatar tudo" entrega as duas trilhas
  (37 recompensas) e "Resetar" volta as duas para o dia 1.
- Cada evento pode ter `kind = "evento"` (padrao) ou `kind = "aviso"` (ex.: manutencao programada) — so
  muda o marcador visual no calendario; ambos disparam o aviso previo no chat.
- `eventNoticeSeconds` (padrao 1800) controla quantos segundos antes do `startsAt` os jogadores recebem um
  aviso no chat. Cada jogador pode silenciar um evento especifico pelo toggle na aba Calendario, ou desligar
  todos os avisos de evento em Configuracoes.
- `startsAt` e lido como o relogio local da propria maquina do servidor; o sufixo `+HH:MM`/`Z` e hoje apenas
  informativo (ver `REFZ07_EVE.parseIso8601` em `Shared.lua`). Isso e suficiente para um unico servidor
  dedicado onde os jogadores estao, na pratica, no mesmo fuso horario do servidor.
- Administradores (`isAccessLevel("Admin")`) tem bypass automatico do cooldown de resgate e podem recarregar
  o `.ini` pelo botao em Configuracoes, que reenvia o estado atualizado para todos os jogadores conectados.

Vehicle rewards are server-side and use `addVehicleDebug`. Keep vehicle scripts in the allow-listed `DailyRewards` configuration and test each one on the dedicated server before publishing.

### Items from other mods

`items` / `item` accept any `Module.Type` id, not just `Base.*`. The day-1 "Kit de Piloto" bundle grants
`SurvivalJournalZ.BasicJournal` and 2x `BusStop.BusTicket`, so the **Survival Journal Z** mod (id `SurvivalJournalZ`)
and the **Bus Stop** mod (module `BusStop`) have to be enabled on the server alongside this one. `grantItems` rolls the whole bundle back if any entry fails to spawn, so an
unknown item type makes that day unclaimable (with a chat notice) rather than handing out a partial kit.

### Voucher rewards (kind = "voucher")

A reward with `kind = "voucher"` mints a `Base.zPointsVoucher` item with a custom value, e.g.:

```lua
{ id = "d07", day = 7, kind = "voucher", item = "Base.zPointsVoucher", zPoints = 200, label = "Voucher de 200 zPoints", description = "..." }
```

This requires the **Server Shop** mod (id `ServerShop`) to be installed and enabled — `Base.zPointsVoucher` is
its item, and `Server.lua`'s `grantVoucher` stamps `item:getModData().zPoints` the same way Server Shop's own
`createVoucherForPlayer` does, so the player's existing right-click "Resgatar" option converts it into zPoints
normally. REFZ07_EVE has no hard `require=` on Server Shop (so daily rewards without a voucher day keep working
standalone); if Server Shop isn't installed, that specific claim fails gracefully with a clear chat notice
instead of silently giving nothing.
