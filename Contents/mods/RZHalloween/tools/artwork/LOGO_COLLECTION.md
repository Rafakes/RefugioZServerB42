# Colecao Refugio Z 1.7.0

Nove variantes novas e separadas (mais um estado de capuz), mantendo a colecao anterior.
IDs: `RZHalloween.RZHW_LogoGothicSocks`, `LogoStreetLegWarmers`, `LogoTrailSocks`,
`LogoGothicCoat`, `LogoStreetJacket`, `LogoTrailCoat`, `LogoTrailCoatHoodUp`,
`LogoGothicBackpack`, `LogoStreetBackpack`, `LogoTrailBackpack` (todos com o mesmo prefixo de modulo).

## Arte

O arquivo do usuario foi copiado sem alteracao para `refugio-z-original.png`.
As letras e o desenho do logo nao foram redesenhados pela IA. Patches grandes recebem
o arquivo original completo; pequenos recebem apenas os pixels vermelhos do Z, recortados
do mesmo arquivo (sem o O adjacente). As estampas sao compostas nos mapas UV das pecas,
com alpha vanilla preservado e cor neutra no item.

Foi usada ImageGen integrada apenas para a base vazia bordada do patch,
salva em `refugio-z-patch-backing.png`. Prompt final:

> Create ONLY a blank embroidered clothing patch backing to receive the attached logo later. The attached red/ivory survival-server logo is a color/style reference, not content to redraw. A square worn charcoal-black twill patch, subtle rounded corners, irregular aged ivory stitched border with two tiny dark red stitch repairs in opposite corners. Interior uniformly very dark charcoal and completely blank, no logo, no lettering, no motifs. Front-on flat orthographic game texture asset, no perspective, no fabric folds or drop shadow, 1990s hand-painted survival game style, coarse thread and restrained wear. Genuine transparent background outside square patch, fill image almost to edges. Keep very thin border so most interior remains available for user's original untouched logo.

## Arquivos e testes

Texturas consumidas pelo jogo: `42/media/textures/Clothes/RZHalloween/RZHW_Logo*.png`.
Icones: `42/media/textures/Item_RZHW_Logo*.png`. Dezesseis XMLs incluem as variantes
de maos das mochilas. Manifesto: `tools/logo_collection.json`.

Geradores: `add_logo_collection.py`, `build_style_textures.cjs GAME_MEDIA --logo`,
`render_style_previews.cjs GAME_MEDIA --logo`.
Validadores: `validate_style_collection.py GAME_MEDIA --logo`,
`validate_style_textures.cjs --logo`, `validate_clothes.py GAME_MEDIA`.

Previa tecnica `logo-model-preview.png`: usa PNGs finais e UVs reais fora do jogo;
a projecao do preview considera o sistema left-handed usado pelo importador de .x do PZ.
Nao e captura de gameplay. Ainda requer conferencia em jogo, inclusive posicao/leitura
do logo nos dois sexos, bolsa nas maos/chao e troca de capuz em multiplayer.

Atributos, capacidade, slots, sounds e troca de capuz continuam vanilla. Nao ha novos
handlers de rede nem mutacoes customizadas de inventario; variantes entram no loot
com peso reduzido e roupas na criacao de personagem.
