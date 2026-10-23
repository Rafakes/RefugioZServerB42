# Texturas originais 1.6.0

Ferramenta: ImageGen integrada, geracao com fundo transparente.
Fontes preservadas: `gothic-emblem.png`, `street-emblem.png`, `trail-emblem.png`.

## Prompts finais

### Gotico

An original gothic embroidered fabric emblem: an ivory death's-head moth with a tiny skull in its thorax, wings spread, a thin crescent moon above and two tiny dangling stars below. Deep wine red details, antique bone white thread, dark charcoal border. Compact clear silhouette that remains readable at 24px. Low resolution hand-painted 1990s survival game clothing art, visible irregular thread and worn screenprint edges. Flat straight-on isolated motif, no shirt, no surrounding cloth, no text, no background, no shadows outside motif. Genuine transparent background. Square composition, motif fills canvas, no empty border.

### Urbano

An original 1990s skate streetwear embroidered patch design: a bold angular five-point star with a small lightning bolt cutting through it and two energetic cyan brush strokes, hot pink and violet fills, ivory outlines, dark navy edging. Slightly scuffed ink and visible stitch detail. A compact readable emblem for a 1993 survival game's jacket, bag and leg warmers. Flat straight-on isolated motif, no clothing, no text, no brands, no background, no shadows outside motif. Genuine transparent background. Square composition, motif fills canvas, no empty border.

### Trilha

An original outdoor hiking embroidered badge: an octagonal tan fabric patch with a stylized pine tree in front of two mountain peaks and a tiny compass diamond above, a few subtle contour lines around the edge. Muted olive green, cream thread, faded rust accent. Chunky clean shapes, authentic worn stitching, hand-painted low resolution 1990s survival game art, readable at 24px. Flat straight-on isolated badge, no clothing, no text, no brand, no background, no shadows outside badge. Genuine transparent background. Square composition, badge fills canvas, no empty border.

## Aplicacao e arquivos finais

`build_style_textures.cjs GAME_MEDIA` compoe os emblemas e padroes sobre os mapas UV vanilla, com composicoes por peca. O alpha da fonte e preservado pixel a pixel apos upscale para 512. A mochila urbana usa o atlas escolar liso para nao herdar estampas vanilla.
`render_style_previews.cjs GAME_MEDIA` aplica os PNGs finais a geometria real e gera a previa tecnica e icones. Mostra duas vistas; os casacos mostram o torso aproximado. Nao e uma captura de gameplay.

PNGs consumidos pelo jogo em `42/media/textures/Clothes/RZHalloween/`:
`RZHW_GothicSocks.png`, `RZHW_StreetLegWarmers.png`, `RZHW_TrailSocks.png`,
`RZHW_GothicCoat.png`, `RZHW_StreetJacket.png`, `RZHW_TrailCoat.png`, `RZHW_TrailCoatHoodUp.png`,
`RZHW_GothicBackpack.png`, `RZHW_StreetBackpack.png`, `RZHW_TrailBackpack.png`.
Icones correspondentes em `42/media/textures/Item_RZHW_*.png`.
