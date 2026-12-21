# Migrar um mod do servidor para o RZ_UIKit

Piloto feito: **RankingZ** (janela, painel de admin e botão do HUD; saiu do NeatUI). Use-o como modelo:
`Contents/mods/RankingZ/42/media/lua/client/RankingZ_UI_*.lua` e o teste `scripts/test_rankingz_offline.py`.

## Regra: dependência SOFT (como o RankingZ já fazia com o NeatUI)
O RankingZ documenta no README por que **não** usa `require=` no `mod.info` (PZ remove o mod inteiro se a dependência não resolve; e o servidor pode não achar mods só com `42/mod.info`). Vale igual para o kit. Cabeçalho de cada arquivo de UI client:

```lua
RankingZ.UIKIT_ID = "RZ_UIKit"
if RankingZ.isModActive(RankingZ.UIKIT_ID) ~= false then      -- ver RankingZ_Core.lua: nil = "nao da para saber", tenta
    pcall(require, "RZUI/Window"); pcall(require, "RZUI/TabBar"); pcall(require, "RZUI/Button"); pcall(require, "RZUI/List")
end
if not (RZUI and RZUI.Window and RZUI.TabBar and RZUI.Button and RZUI.List) then
    print("[MeuMod] RZ_UIKit nao esta ativo: UI desativada (o servidor continua normal).")
    return
end
```
A checagem de ativação vem **antes** do `require`: um `require` que falha marca o mod com `[ERRORS]` mesmo dentro de `pcall`. Arquivos de `server/` nunca tocam o kit.
Mods novos, sem esse histórico, podem usar `require=RZ_UIKit` no `mod.info`.

## De NeatUI para o kit
| Era (NeatUI / à mão) | Agora (RZ_UIKit) |
|---|---|
| `NeatTool.NinePatch.draw` / `drawSubTexture` com PNG do NeatUI | `RZUI.Draw.fill/outline(ui, x, y, w, h, shape, token)` (texturas próprias) |
| `NeatTool.truncateText(t, w, font, "...")` | `RZUI.Draw.truncate(t, w, "body")` |
| `NIVirtualScrollView` + pool de itens | `RZUI.List` + `setItems` + `setRowRenderer` (+ `setSelectable(false)` p/ só leitura) |
| `NI_SquareButton` / botão desenhado à mão | `RZUI.Button` (`kind`, `icon`) ou `ISButton` + `D.fill/outline` (botão arrastável do HUD) |
| barra de abas própria | `RZUI.TabBar` + um cartão `card` logo abaixo |
| `ISCollapsableWindow` com moldura própria | `RZUI.Window` (`RZUI.Window.new(self, x, y, w, h, titulo)`) |
| tabela `COL = { r=…, g=…, b=… }` | tokens `RZUI.T.color.*` (nomes: `window title card content hover border btn* text label dim accent accentHot good warn bad gold silver bronze`) |
| `UIFont.Small` + `getFontHeight` | `T.font.body/meta/section/title`, `T.fontH.*` |
| ícone vanilla tingido (`Button_Gear.png`) | `RZUI.Icons.draw(ui, "gear", …)` ou `Button{icon="gear"}` |

## Roteiro por mod
1. **Antes:** `git status` do mod. Se houver alteração não commitada que não seja sua desta tarefa, **pare** e peça para o dono commitar (não misture a migração com trabalho em andamento).
2. `python scripts/rzui_lint.py Contents/mods/<Mod>`: lista cores/fontes literais (W010/W011), `ISScrollingListBox` (W013), texto sem `getText` (W015).
3. Ler os arquivos de UI **inteiros** (lógica de rede, cooldown, gates de admin etc. não mudam: só desenho e montagem de widgets).
4. Reescrever montando com `RZUI.*`, mantendo nomes públicos (`MeuMod_Window.open/toggle/onData…`) e a lógica idêntica. Cores só por token; se faltar um token, **crie no kit** (ex.: `gold/silver/bronze` vieram do RankingZ).
5. `mod.info`/README: trocar a menção ao NeatUI; manter a dependência soft.
6. Criar `scripts/test_<mod>_offline.py` nos moldes do `test_rankingz_offline.py`: carrega os arquivos **reais** do mod sobre o motor simulado e confere o fluxo (abrir pede dados 1x, dados chegam, abas, cooldown, gates, botões, **sem o kit a UI se desliga sem erro**) + prévia PNG.
7. `rzui_lint.py` do mod: 0 aviso (exceto o que for dívida antiga fora da UI, como CRLF em arquivo que você não editou).
8. No jogo (debug): abrir, `console.txt` sem erro Lua, fonte pequena e grande, kit ausente (desmarcar `RZ_UIKit` e ver o aviso no log).

## Decisões de design tomadas no piloto
- **Vermelho só em detalhe:** antes os valores numéricos do ranking eram todos vermelhos; agora o valor é `text` e o vermelho ficou na linha do título, no indicador da aba ativa, na barra da **sua** linha e no contorno do botão primário. Nada de preenchimento vermelho.
- **Estado (verde/vermelho)** só no status do admin ("Atualizado:" `good`, "Erro:" `bad`), sempre com texto.
- Seleção de lista **segue a chave do jogador**, não o índice (filtrar reordena).
- Janela cresce para o conteúdo (escala de fonte), como já era; piso de 5 linhas na lista.
- O botão do HUD usa o ícone próprio do mod (`RankingZ_Icon.png`) em vermelho (detalhe) e muda para `accentHot` no hover.

## Estado dos mods (levantamento do lint em 2026-11-14)
| Mod | Arquivos de UI | Lint (cores/fontes literais) | Tem trabalho não commitado? | Usa NeatUI? | Próximo passo |
|---|---|---|---|---|---|
| **RankingZ** | 3 | migrado | só o ícone PNG | **não mais** | pronto (testar no jogo) |
| RZ_ServerPulse | 2 | W010 19, W011 22 | não | não | **candidato 1** (limpo, painel simples) |
| RZ_AccountLookup | 2 | W010 9, W011 24 | não | não | candidato 2 (admin) |
| RZ_SafeLogin | 1 | W011 2 | não | não | candidato 3 (pequeno) |
| **RefugioZChat** | 3 | migrado (`RefugioZChat_Style.lua`; restam W011/W013 aceitos: a fonte e escolha do jogador) | sim | não | pronto (testar no jogo). Sem o kit: mesmas cores, cantos retos, opções no padrão. Teste: `test_chat_offline.py` |
| **SurvivalJournalZ** | 3 | migrado (`SJZ_UI.lua` + `SJZ_UIText.lua`: 0 aviso) | **sim** (`SJZ_Server.lua`: alteração do dono, não tocada) | não | pronto (testar no jogo). **Sem o kit carrega a janela clássica de reserva** (`SJZ_UI_Classic.lua`, os 65 avisos restantes): o diário nunca pode ficar sem janela. Teste: `test_sjz_offline.py` |
| ZonesRefugioZ | 12 | W010 86, W011 124 | sim (do dono) | não | **em partes**: Comércio e Admin de Outposts (`ZRZ_OutpostAdminPanel.lua`, 0 aviso; reserva clássica sem o kit; teste `test_zrz_outpost_admin_offline.py`) migrados; também Gerenciador do outpost e Meus outposts (`ZRZ_OutpostManager.lua`, `ZRZ_OutpostUserPanel.lua`, reservas `*Classic.lua`, teste `test_zrz_outpost_manager_offline.py`); e loja, visitante, criar posto e contratar (`ZRZ_OutpostKitWindows.lua`, troca as portas de entrada das classicas so com o kit ativo); faltam as janelas de zonas |
| **TheSurvivalTriade** | 8 | migrado (camada `TsT_UI_Style.lua`) | **sim** (as alterações do dono estão na mesma árvore) | não usa | pronto (testar no jogo); `TsT_ZoneMarker` (rótulo no mapa) e `TsT_ShopNpcClient` não foram tocados |
| WeaponSkinShop | 1 | W010 48 | **sim** (Window.lua) | não | depois de commitar |
| **NPCZ** | 4 | migrado (24/25/26/31) | **sim** (`NPCZ_24_Roster`, `NPCZ_26_Interact`: alterações do dono + as minhas na mesma árvore) | **não mais** | pronto (testar no jogo) (inclui `NPCZ_30_EventsClient`: alerta e mapa) |
| **REFZ07_EVE** | 1 | migrado (0 aviso) | não (estava limpo) | não | pronto (testar no jogo); ilustrações exclusivas das recompensas em `REFZ07_EVE/gen_reward_icons.py`; o `.ini` do servidor precisa do campo `icon` novo (sem ele o cliente escolhe a arte pelo item) |
| REFZ_VeiculosExclusivos | — (mexe em ISVehicleMechanics) | — | **sim** | não | conferir se a skin `skin_windows` já basta |

## Publicação / servidor (não feito: é configuração do servidor)
- `servertest.ini` hoje lista `NeatUI_Framework` e o item de Workshop `3508537032`, e **não** lista `RZ_UIKit`. Para o RankingZ migrado mostrar a janela: publicar o item do repo (`3774612039`, que já carrega `Contents/mods/RZ_UIKit`) e acrescentar `RZ_UIKit` em `Mods=` (o item de Workshop já está em `WorkshopItems=`).
- **O NeatUI já pode sair do servidor:** nenhum mod do repo o usa mais em código (RankingZ e NPCZ migrados; só os README citam). Tire `NeatUI_Framework` de `Mods=` e o item `3508537032` de `WorkshopItems=` **depois** de publicar o item `3774612039` com o RZ_UIKit e pôr `RZ_UIKit` em `Mods=`, senão os painéis do RankingZ e do NPCZ não existem.
- Ordem de carregamento: `RZ_UIKit` antes dos mods que o usam (o `require` no Lua já garante a ordem, mas colocar antes na lista evita aviso).
