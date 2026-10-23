# Halloween 1.3.0 — fontes e processo

Ferramenta: ImageGen integrada, modo de edicao sobre as texturas vanilla locais.
O ModMaker MCP nao estava disponivel; bases conferidas na instalacao local B42.

Prompts finais (prefixo comum):

> Use case: precise-object-edit. Edit target: attached Project Zomboid vanilla UV clothing texture atlas. Produce ONLY the repainted flat UV texture atlas, absolutely identical UV layout, original 256x256 square composition, no clothing illustration, no mockup, no body, no labels.

- Apron_White: Sinister Halloween butcher apron: dirty ivory cotton with dried burgundy theatrical blood smears across the central chest and lower apron, aged brown edges. Keep all original folds.
- HospitalGown: Haunted asylum patient Halloween costume: desaturated pale mint gray hospital gown, old stained cloth, a few theatrical dark burgundy hand smears on central chest and lower hem. Keep neckline, ties, sleeves and boundaries exactly.
- Boilersuit_Grey: Halloween slasher coveralls: very dark navy blue workwear with faded seams, grimy worn knees and cuffs, subtle dried burgundy theatrical blood on chest and sleeve areas. Retain zipper pockets and folds. Outside clothing preserve original skin and empty areas.

Sufixo comum:

> Preserve exact silhouette, pixel positions, UV island boundaries, seam placement and transparent regions. Do not move, scale or rearrange anything. Hand painted low resolution vanilla game fabric shading. Final asset intended for game mesh mapping.

As geracoes alteraram os recortes UV, por isso nao foram usadas diretamente. Amostras da superficie pintada foram reaplicadas ao sombreamento e alpha das texturas vanilla. O script `add_halloween_clothes.cjs` documenta essa conversao e os registros dos itens. Ele recusa reinstalar IDs existentes.

Saidas finais: `42/media/textures/Clothes/RZHalloween/RZHW_ButcherApron.png`, `RZHW_HauntedPatientGown.png` e `RZHW_SlasherCoveralls.png`.
Icones e modelos no chao usam recursos vanilla, sem alteracao de suas texturas.

Validacao necessaria no jogo: spawn dos tres IDs, vestir em personagens masculino/feminino, conferir torso/costas/mangas e combinar avental com macacao. Conferir criacao de personagem e loot em recipientes novos.
