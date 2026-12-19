# Ícones do kit

95 ícones planos e brancos (tingidos pela cor do token), em `media/ui/RZUI/icons/<nome>_16.png` e `_24.png`. Arte original gerada por `scripts/gen_ui_icons.py` (grade de 24 unidades, traço de 2, pontas redondas). Para ver todos: `python scripts/gen_ui_icons.py --sheet folha.png`.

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
| Personagem | `shield` `thermometer` `chart` `scale` `dna` `scissors` `razor` `book` `axe` `skull` `hourglass` `tooth` `claw` `flame` | abas (proteção, temperatura, habilidades), rótulos de informações (peso, traços, cabelo, barba, receitas), cartões (arma favorita, zumbis mortos, tempo de sobrevivência), mordida/arranhão, calor do corpo |
| Categorias de habilidade | `run` `sword` `crosshair` `hammer` `leaf` `dumbbell` | agilidade, combate, armas de fogo, fabricação, sobrevivência, físico (também condicionamento) |
| Pintura | `brush` `eraser` `bucket` `picker` `undo` `grid` | editor de pixels (RZ_Galeria): pincel, borracha, balde, conta-gotas, desfazer, grade; `undo` serve para qualquer "desfazer" |
| Animais | `paw` `bottle` `egg` `milk` `wool` `male` `female` | ficha do animal (RZ_AnimalInfo): entrada/aba, gestação e fertilidade, ovos, leite, lã, sexo |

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

# Ilustrações do kit (`RZUI.Art`)

Arte **colorida** e grande (não é tingida como os ícones), em `media/ui/RZUI/art/<pasta>/<nome>.png`. Gerada por `scripts/gen_ui_art.py` (mesmo estilo das recompensas do Eventos: contorno escuro, uma luz e uma sombra, sombra no chão). Folha com tudo: `<temp>/rzui_preview/art_preview.png` ao rodar o script.

Uso: `RZUI.Art.draw(ui, "rewards/dinheiro", x, y, 56)` (quadrada) · `RZUI.Art.draw(ui, "banners/ruinas_entardecer", x, y, w, h)` · `RZUI.Art.get(nome)` devolve a textura ou nil. Nome errado ou PNG ausente = nada é desenhado e `draw` devolve false: tenha sempre um fallback (ícone do item ou glifo do kit).

| Pasta | Nomes | Onde usar |
|---|---|---|
| `rewards/` (128) | `dinheiro` `feijao` `pe_de_cabra` `machado` `atadura` `agua` `pregos` `kit_curativos` `kit_piloto` `presente` `veiculo` `bau` `voucher_100` `voucher_200` `voucher_300` | recompensas, loja, cartões de prêmio; `bau`/`voucher_300` = grande prêmio; `presente` = recompensa sem arte própria |
| `benefits/` (128) | `apoiador` `zpoints` `safehouse` `veiculo` | vantagens do Apoiador, planos, vitrines |
| `vehicles/` (128) | `protegido` `garagem` `chave` `titulo` `vaga_vazia` | veículo protegido (escudo + cadeado), limite de vagas, vaga/aluguel, documento do veículo, estado vazio "nenhum veículo" (usados no ProtectVehicle) |
| `backgrounds/` (128×256) | `retrato` | fundo do retrato do personagem (holofote, chão dourado, vinheta) |
| `trophies/` (128) | `ouro` `prata` `bronze` | taça do 1º/2º/3º lugar: pódio, premiação de temporada, campeões (`RZUI.Art.forPlace(pos)`) |
| `emblems/` (128) | `temporada` `faccoes` `megafone` `carta` | brasão ao lado de um título (temporada, evento); escudo com bandeiras = facções/grupo; megafone = anúncio/recrutamento; carta com selo = caixa de entrada. Os três últimos também servem de estado vazio (`list:setEmptyArt(nome)`) |
| `banners/` (1024×256) | `ruinas_entardecer` | fundo de cabeçalho; some para a esquerda (alfa), desenhe encostado à direita com altura do cabeçalho e largura até 4× a altura |

Ajudantes: `RZUI.Art.forPlace(1)` → `"trophies/ouro"` (nil fora do top 3), `RZUI.Art.forItem("Base.Crowbar")` → `"rewards/pe_de_cabra"` (tabela `RZUI.Art.items`, que outro mod pode ampliar) e `RZUI.Art.forVoucher(pontos, especial)` → prata < 200, dourado ≥ 200, dourado com brilho ≥ 300 ou `especial`.

## Regras de uso
- Ilustração é destaque: use em cartões de prêmio, vitrines e cabeçalhos, não em listas densas nem em botões (lá vai o ícone).
- Não tinja de cor: o parâmetro `tint` (0–1) só escurece, para "resgatado"/"bloqueado".
- Texto sobre o banner: sombra preta de 1–2 px ou fundo `window` atrás (o banner tem áreas claras).
- Tamanhos que leem bem: 40–64 px nos cartões; 72 px no brasão de cabeçalho.

## Ilustração nova
1. Função em `gen_ui_art.py` (classe `Art`: `poly`, `rrect`, `ellipse`, `line`, `arc`, `shadow`; `glow()`, `star_pts()`, `z_glyph()`) e entrada em `ART` na pasta certa.
2. Nome em `RZUI.Art.names` (`Art.lua`); se for de um item do jogo, também em `RZUI.Art.items`.
3. Rode `gen_ui_art.py`, olhe a folha e rode `test_kit_offline.py` (ele confere nomes × PNGs, tamanhos e `Art.items`).

