# REFZ07_EVE

Project Zomboid Build 42 mod (tested on 42.20.4) for individual daily rewards, a server event calendar and update notices.

## Interface

A janela usa o kit do servidor (**RZ_UIKit**, dependencia SOFT como no RankingZ: sem `require=` no
`mod.info`; sem o kit a janela nao existe e o log avisa, o servidor e o aviso de login seguem normais).
Textos em `42/media/lua/shared/Translate/{PTBR,EN}/UI.json`.

Cada recompensa tem uma **ilustracao** (arte propria, 128x128) que vem do kit: `RZUI.Art`, em
`RZ_UIKit/42/media/ui/RZUI/art/rewards/`, gerada por `.claude/skills/refugioz-ui/scripts/gen_ui_art.py`.
O campo `icon` da recompensa escolhe a arte pelo nome (`"dinheiro.png"` = `rewards/dinheiro` do kit); nome
que o kit nao tem e procurado em `42/media/ui/REFZ07_EVE/Rewards/` (hoje so `kit_survival.png`; coloque ali
arte propria do servidor). Sem `icon` o cliente usa a arte pelo item (`RZUI.Art.items`: dinheiro, pe de cabra,
feijao, machado, atadura, agua...), voucher 100/200, veiculo e, por ultimo, o icone do proprio item ou
`presente`.

Artes: `kit_piloto` `dinheiro` `voucher_100` `voucher_200` `pe_de_cabra` `feijao` `machado` `presente` `veiculo` `bau`.

## Access

- `ESC` → **EVENTOS**, no mesmo menu em que o Server Shop cria seu atalho. Um `*` aparece ao lado do texto
  quando ha um resgate disponivel ou um evento comecando em breve (pode ser desligado em Configuracoes).
- `F8`: atalho de fallback.

## Tabs

- **Resgates diarios**: sequencia de 7 dias, com 24h reais entre resgates. Abaixo dela fica o
  **resgate de 30 dias** (grade de 30 cartoes), que so libera depois do 7o dia: a mesma contagem de 24h vale
  para as duas trilhas (um resgate por dia), e o servidor e quem decide de qual trilha sai o proximo. zPoints
  so nos dias 10, 20 e 30 (200 + 300 + 500 = 1000 por mes); esses cartoes tem `highlight = true` e ganham
  uma estrela dourada; o dia 30 usa a arte `bau`.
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
- Cada evento mostra um **banner** no topo do card da lateral do calendario. Ordem: o campo `banner` do evento
  (caminho de imagem, como os do `.ini`); senao `category` (`zumbis`, `pesca`, `entrega`, `npc`, `xp`, `aviso`, `evento`,
  enviada por outros mods como o TheSurvivalTriade); senao um palpite pelo titulo (KILL/ZUMBI, PESCA, ENTREGA, XP);
  senao o `kind`. Artes em `42/media/ui/REFZ07_EVE/Events/banner_<tipo>.png`, geradas por `gen_event_banners.py`.
- `eventNoticeSeconds` (padrao 1800) controla quantos segundos antes do `startsAt` os jogadores recebem um
  aviso no chat. Cada jogador pode silenciar um evento especifico pelo toggle na aba Calendario, ou desligar
  todos os avisos de evento em Configuracoes.
- `startsAt` e lido como o relogio local da propria maquina do servidor; o sufixo `+HH:MM`/`Z` e hoje apenas
  informativo (ver `REFZ07_EVE.parseIso8601` em `Shared.lua`). Isso e suficiente para um unico servidor
  dedicado onde os jogadores estao, na pratica, no mesmo fuso horario do servidor.
- Administradores (`isAccessLevel("Admin")`) tem bypass automatico do cooldown de resgate e podem recarregar
  o `.ini` pelo botao em Configuracoes, que reenvia o estado atualizado para todos os jogadores conectados.

### Eventos publicados por outros mods

Alem dos `Events` do `.ini`, outro mod pode por um evento no calendario em tempo de execucao (aviso previo no
chat incluso), sem mexer no `.ini` e sem ser perdido ao recarregar a configuracao:

```lua
if REFZ07_EVE and REFZ07_EVE.setExternalEvent then
    REFZ07_EVE.setExternalEvent({ id = "meu_evento", kind = "evento", title = "...", description = "...",
        startsAt = "2026-12-05T18:00:00", endsAt = "2026-12-07T18:00:00", location = "TODO O MAPA" })
end
REFZ07_EVE.clearExternalEvent("meu_evento")
```

Usado hoje pelo TheSurvivalTriade: Desafio Global, Pesca Global e Entrega Global aparecem sozinhos aqui quando
programados, em andamento ou recem-encerrados.

Vehicle rewards are server-side and use `addVehicleDebug`. Keep vehicle scripts in the allow-listed `DailyRewards` configuration and test each one on the dedicated server before publishing.

### Items from other mods

`items` / `item` accept any `Module.Type` id, not just `Base.*`. The day-1 "Kit de Piloto" bundle grants
`SurvivalJournalZ.BasicJournal` and 2x `BusStop.BusTicket`, so the **Survival Journal Z** mod (id `SurvivalJournalZ`)
and the **Bus Stop** mod (module `BusStop`) have to be enabled on the server alongside this one. The 30-day track also
grants items from these mods, which must be enabled too (a missing one makes that day fail with a notice):
- **Bus Stop** tickets (`BusStop.BusTicket`): days 6, 18, 26;
- **Guns of Marz** (`MarzGuns.*`, mod id `GunsOfMarz`): M1911 day 8, M1911 laser + sight day 11, .45 ammo day 13,
  Remington 870 day 16, M1911 suppressor day 17, 9mm/12ga ammo day 22, EXPS3 sight day 23, MP5 day 29;
- **Spiffomon** (`SPF.SpiffoBox`, mod id `Spiffomon3DB42`): days 7, 14, 24;
- **Survival Journal Z**: Basic Journal day 12, Advanced Journal day 21;
- **RefugeZ Capes** (`RefugeZCapes.*`, mod id `RefugeZCapes`): Eclipse cape day 19, Demon Wings (red/black) day 28.
- **Cold Arms Of China & TAC** (mod id `ColdArmsOfChina - TAC`, items in module `Base`): Combat Knife day 5,
  Tactical Machete day 9, Tactical Axe + whetstone day 15, Combat Sword (one-handed) day 25. `grantItems` rolls the whole bundle back if any entry fails to spawn, so an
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
