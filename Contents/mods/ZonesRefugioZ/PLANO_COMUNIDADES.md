# Plano futuro: Comunidades Z

Status: **só planejamento, nada implementado.** Salvo em 2026-12-21, para a próxima temporada.
"Comunidades Z" é um nome provisório.

## Objetivo

Os jogadores querem formar grupos maiores que uma facção para construir locais juntos. As facções
continuam sendo a base do ranking e das disputas, então o grupo novo não pode interferir nelas.

O que foi pedido:

- grupos com gestão própria, ligados a zonas;
- um local para os projetos de construção;
- expansão do local paga com dinheiro do jogo, para impedir locais gigantes;
- missões dentro do próprio grupo;
- o local não pode ser apagado em um wipe de mapa.

## 1. Conceito

- Comunidade é um grupo **independente da facção**. O jogador pode estar nas duas ao mesmo tempo, e
  membros de facções diferentes podem dividir uma comunidade.
- Nada da comunidade alimenta o FactionsZ ou o RankingZ. No máximo um placar cosmético próprio
  (nível e área), sem prêmio de temporada.
- Recomendação: **mod separado** (`RZ_Comunidades`), que usa o ZonesRefugioZ (zonas, proteção, mapa),
  o RZ_UIKit (interface) e o banco do Survivor Shop.

## 2. O que reaproveitar

| Necessidade | Onde já existe |
| --- | --- |
| Lote com dono que cresce pagando, manutenção, carência, inatividade | `shared/ZRZ_CommerceShared.lua`, `server/ZRZ_CommerceServer.lua` |
| Regiões desenhadas pelo admin (`OnlyInsideZone`) | Comércio: zonas de comércio |
| Espelhar o território como zona do ZRZ | `server/ZRZ_CommerceZones.lua` |
| Cobrança no banco | `server/ZRZ_CommerceBank.lua` |
| Desenhar com prévia verde/vermelha | `client/ZRZ_CommerceClaimTool.lua` |
| Convites e pedidos de entrada, cofre | FactionsZ (`FactionsZ_40_Mail.lua`, `FactionsZ_38_Vault.lua`) |
| Validar entrega de itens e abates por zona | The Survival Triade (`TsT_MissionManager.lua`, `TsT.missionCountsKill`) |
| Preservar a área no wipe | `server/ZRZ_AuroraBridge.lua` (`registerProvider`) |

## 3. Gestão do grupo

- **Cargos:** Líder, Conselheiro, Construtor, Membro e Convidado (acesso temporário).
- **Permissões por cargo:** construir, desmontar, abrir contêineres, portas e portões, convidar,
  expulsar, usar o cofre, expandir, criar missões.
- **Limites:** uma comunidade por jogador, máximo de membros por nível e espera para trocar de
  comunidade (ex.: 3 dias).
- **Cofre comunitário:** os membros depositam; expansão e manutenção saem dele. Com extrato.
- **Líder inativo** por X dias: a liderança passa para o conselheiro mais ativo.
- **Registro** de construções, desmontes, expulsões e gastos, para o staff resolver denúncias.

## 4. Território e expansão paga

- O admin desenha as **Regiões de Comunidade**; só se funda dentro delas.
- **Fundação:** custo fixo e território inicial (ex.: 20x20), um único retângulo.
- **Expansão por lado** (norte, sul, leste, oeste), com custo progressivo:

  `custo = tiles_novos × preço_base × (1 + área_atual / área_referência)²`

- **Travas além do preço:**
  1. teto absoluto de área (sandbox);
  2. área máxima por membro ativo;
  3. nível da comunidade, que libera cada degrau de tamanho.
- **Manutenção** por tile/dia, também progressiva. Cofre vazio: carência e depois território
  **congelado**, sem apagar nada. Só o staff libera a área.
- **Distância mínima** de outros territórios, outposts, comércio e zonas que proíbem construir.

## 5. Missões do grupo

- **Projetos do sistema** (modelos do admin): entregar 300 tábuas, matar 500 zumbis no território,
  manter um gerador ligado por 48h. Dão XP da comunidade.
- **Tarefas internas** (criadas por líder ou conselheiro): "trazer 50 pregos". Entrega em um
  baú-depósito, conferida pelo servidor, com recompensa opcional paga pelo cofre.
- **XP vira nível:** mais área, mais membros, desconto na manutenção e cosméticos (bandeira, cor no mapa).
- Não contam para as missões nem para o ranking de facção.

## 6. Sobreviver ao wipe

- **Dados** (membros, cofre, níveis, território): ModData, como nos outposts.
- **Construções** ficam nos chunks do mapa. Quem faz o wipe é o bot da hospedagem Aurora, que pula os
  chunks das áreas listadas em `safehouses.txt`.
- O mod registra os territórios com `ZRZ.AuroraBridge.registerProvider("comunidades", fn)`, e eles
  entram nessa lista junto com os outposts.

**Pendência que bloqueia esta parte** (situação em 2026-12-18): desde o Project Zomboid 42.23 o mod do
Aurora grava em `Zomboid/mod_storage/aurora_data_b42/`, mas o bot ainda lê `Zomboid/Lua/Aurora_Data/`,
com dados antigos. Até o Aurora corrigir isso, antes de **cada** wipe:

1. copiar `mod_storage/aurora_data_b42/Servidor/safehouses.txt` por cima de
   `Lua/Aurora_Data/Servidor/safehouses.txt`;
2. conferir na lista do bot se aparecem os títulos `[Outpost]` e as safehouses recentes (e, no futuro,
   os territórios das comunidades).

Esse procedimento foi testado e funcionou. O ideal é automatizar a cópia ou o Aurora ler a pasta nova
antes de lançar as Comunidades.

Também prever, na virada de temporada, as opções de manter os territórios, zerar só XP e nível, ou
arquivar tudo.

## 7. Fases

1. **Núcleo:** comunidade, cargos, convites, cofre, registro e gerenciador.
2. **Território:** regiões, fundação, desenho, expansão, manutenção, zonas e mapa.
3. **Wipe:** provedor na ponte do Aurora e teste em uma cópia do save. Concluir antes de abrir aos jogadores.
4. **Missões e níveis:** projetos, tarefas internas, baú-depósito e recompensas.
5. **Acabamento:** painel de admin, placar cosmético, traduções EN, PT e PTBR, testes offline.

## 8. Decisões em aberto

- Nome definitivo.
- PvP nos territórios: desligado, ligado ou escolhido por cada comunidade?
- Valores: custo de fundação, preço base, área de referência, teto e manutenção.
- Máximo de membros e de área por membro ativo.
- Um território por comunidade ou mais de um?
