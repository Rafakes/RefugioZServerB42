# Ícones do kit

62 ícones planos e brancos (tingidos pela cor do token), em `media/ui/RZUI/icons/<nome>_16.png` e `_24.png`. Arte original gerada por `scripts/gen_ui_icons.py` (grade de 24 unidades, traço de 2, pontas redondas). Para ver todos: `python scripts/gen_ui_icons.py --sheet folha.png`.

Uso: `RZUI.Icons.draw(ui, "wrench", x, y, 16, "label")`. Nome errado ou PNG ausente = nada é desenhado (nunca erro).

| Grupo | Nomes | Onde usar |
|---|---|---|
| Ações | `close` `minus` `plus` `check` `edit` `trash` `refresh` `search` `filter` `sort` | botões, barras de ferramentas, toast (`close` = erro, `check` = ok) |
| Aviso | `info` `warning` | toasts, chips de estado, dicas |
| Direção | `chevron_up` `chevron_down` `chevron_left` `chevron_right` | acordeão, paginação, ordenar |
| Estado / vida | `heart` `drop` `clock` `lock` `pin` | saúde, sede, cooldown, bloqueado, fixado |
| Economia / favoritos | `coin` `trophy` `star` `star_o` | loja, ranking, fama; `star` = favorito, `star_o` (vazada) = marcar como favorito |
| Arrastar | `grip` | alça de arrastar/reordenar (mostrada no hover do item arrastável) |
| Social / mundo | `user` `users` `home` `map_pin` `mail` `bell` `chat` | jogador, facção, safehouse, local, caixa de entrada, avisos, chat |
| Mecânica | `engine` `battery` `tire` `fuel` `door` `window` `bulb` `seat` `trunk` `brake` `suspension` `exhaust` | categorias e peças do veículo (janela de mecânica) |
| Equipamento | `figure` `shirt` `hanger` `backpack` `hand` `swap` `eye` `eye_off` `link` `unlink` | painel de equipamento (boneco, roupa, guarda-roupa, mochila, mão, trocar mãos, esconder/mostrar, acoplar/soltar) |
| Veículo / sistema | `car` `wrench` `gear` | mecânica, configuração |
| Eventos | `gift` `calendar` `megaphone` `ticket` | recompensa/resgate, calendário, anúncios/atualizações, voucher |

## Regras de uso
- Cor do ícone = cor do texto ao lado (`text`/`label`/`dim`), ou a cor de estado (`good`/`warn`/`bad`) **junto de texto**.
- 16 px com fonte pequena/normal; 24 px em botões grandes e grades.
- Ícone sozinho precisa de tooltip (`btn.tooltip = getText(...)`).
- Vermelho de marca em ícone só para marcar notificação (ex.: sino com pendência), não como cor padrão.

## Ícone novo
1. Acrescente uma função em `ICONS` de `gen_ui_icons.py` (primitivas: `line`, `ring`, `dot`, `poly`, `arc`, `rrect`, `pie`; `erase=True` recorta).
2. Acrescente o nome em `RZUI.Icons.names` (`Icons.lua`).
3. Rode `gen_ui_icons.py --sheet` e olhe a folha; rode `test_kit_offline.py` (ele confere nomes × PNGs).

## Faltam (próximas levas)
Navegação (inventário, saúde, mapa, missão, loja), status (comida, sono, temperatura, peso, durabilidade, combustível, bateria, chave), copiar, convite, zona, bússola.
