# RZ Halloween (Project Zomboid B42)

Roupas e fantasias de Halloween do servidor Refugio Z. Novas pecas serao adicionadas ao longo do tempo.

## Pecas atuais (38)
- Todos: macacao de esqueleto, camisa de esqueleto, camiseta abobora, camisa e calca de mumia, capa de vampiro,
  manto do ceifador, sueter de Halloween, chapeu de bruxa, tiara de orelhas de gato, cabeca de abobora (mascara).
- Mulheres: vestido de bruxa, meias de bruxa, meia-calca teia de aranha, corset de vampira, saia de abobora, cropped de morcego.
- Novas fantasias para ambos: avental de acougueiro sinistro, camisola de paciente assombrado e macacao de slasher.

### Colecao de estilos (1.6.0 — texturas proprias)

Nove pecas com modelos vanilla e PNGs proprios: bordados, estampas, faixas, costuras e patches. Texturas vestidas de 512x512 e icones proprios. Todos os IDs abaixo usam o prefixo `RZHalloween.RZHW_`.

| Estilo | Meias | Casaco | Mochila |
| --- | --- | --- | --- |
| Gotico / vinho | `GothicSocks` — meias longas | `GothicCoat` — casaco vinho | `GothicBackpack` — 20 de capacidade, 75% reducao |
| Urbano / violeta | `StreetLegWarmers` — polainas | `StreetJacket` — jaqueta esportiva | `StreetBackpack` — patches, 15 de capacidade, 70% reducao |
| Trilha / oliva | `TrailSocks` — meias grossas | `TrailCoat` — acolchoado com capuz | `TrailBackpack` — 20 de capacidade, 75% reducao |

O casaco de trilha permite levantar/baixar o capuz pelo menu vanilla (`TrailCoatHoodUp` e o estado alternativo).
As meias e os casacos estao na criacao de personagem para ambos os sexos.
Mochilas aparecem no loot e no spawn de admin; nao sao dadas na criacao.
Loot novo em lojas de roupa, guarda-roupas, armarios escolares e lojas de camping, conforme a peca.
Os atributos sao os mesmos das respectivas bases vanilla; as mochilas preservam os modelos nas costas e nas duas maos.
Gotico: mariposa/caveira bordada e listras vinho/preto. Urbano: estrela/raio em ciano e magenta, faixas diagonais e quadriculados. Trilha: patches de montanha/bussola, malha canelada e costuras em tom de areia.
Artes criadas com ImageGen e compostas nos mapas UV vanilla, mantendo os recortes e transparencia. Mochilas nas costas e nas maos usam os novos PNGs. A malha no chao continua vanilla.
Itens novos usam tint neutro branco. Itens salvos da 1.5.0 podem manter a cor antiga; gere exemplares novos para conferir sem essa multiplicacao de cor.
Previa tecnica com os PNGs finais nas malhas vanilla: `tools/artwork/style-model-preview.png`. Processo e prompts em `tools/artwork/TEXTURES.md`.
Ha 29 pecas e 31 estados de item (mascara apagada e capuz levantado contam como estados alternativos).
Validacao de arquivos, modelos e paletas passou; encaixe visual e uso em servidor ainda precisam de confirmacao em jogo.

| ID (prefixo `RZHalloween.`) | Base vanilla | Visual |
| --- | --- | --- |
| `RZHW_ButcherApron` | `Apron_White` | Algodao marfim envelhecido e sangue cenografico escuro |
| `RZHW_HauntedPatientGown` | `HospitalGown` | Tecido verde acinzentado com marcas de maos ensanguentadas |
| `RZHW_SlasherCoveralls` | `Boilersuit` | Macacao azul escuro gasto, com manchas de sangue cenografico |

As tres pecas reutilizam os modelos, slots, icones de inventario e modelos de chao vanilla.
As texturas vestidas sao proprias; o modelo de chao conserva a aparencia vanilla.
Disponiveis para ambos os sexos na criacao e no loot de fantasias, feriados e camarins.
Ainda precisam de verificacao visual em jogo, incluindo sobreposicao com outras roupas.

- IDs de spawn (debug/admin): `RZHalloween.RZHW_*` (ex.: `RZHalloween.RZHW_SkeletonSuit`).
- Aparecem em: criacao de personagem, caixas de fantasia, estoque de feriados, camarins e algumas lojas/guarda-roupas.

## Como adicionar novas roupas
1. Textura da roupa em `42/media/textures/Clothes/RZHalloween/RZHW_<Nome>.png` e icone em `42/media/textures/Item_RZHW_<Nome>.png`.
2. `42/media/clothing/clothingItems/RZHW_<Nome>.xml` com um `m_GUID` novo, e registrar o arquivo + GUID em `42/media/fileGuidTable.xml`.
3. Item em `42/media/scripts/clothing/halloween_items.txt` (`item RZHW_<Nome>`).
4. Nome em `Translate/EN`, `PT` e `PTBR` (`ItemName.json`).
5. Loot em `lua/server/Items/RZHW_Distributions.lua` e selecao na criacao de personagem em `lua/shared/Definitions/RZHW_ClothingSelection.lua`.

## Creditos
Base: "Halloween Costume Pack" (SavaScores, Workshop 3819897354). Texturas pintadas sobre texturas vanilla do Project Zomboid.
IDs renomeados (`RZHW_`) para nao conflitar com o mod original.

## Changelog
- 1.7.1: removidos o gerador antigo de recoloracoes, a paleta Lua e seus callbacks. As nove pecas ja usam texturas proprias nos mesmos IDs; variantes com logo preservadas.
- 1.7.0: nove variantes separadas com o logo original do Refugio Z: meias/polainas, casacos e mochilas. Logo completo nos patches grandes e Z vermelho nos pequenos. Dez PNGs/icones incluindo capuz, loot e traducoes; colecao anterior mantida. IDs `RZHalloween.RZHW_Logo*`. Previa em `tools/artwork/logo-model-preview.png`.
- 1.6.0: nove texturas com desenhos/patches proprios, variante do capuz e dez icones novos. Mantidos IDs, capacidades, atributos e loot. Tint inicial neutro. Previa das texturas finais nas malhas vanilla incluida em tools/artwork.
- 1.5.0: nove pecas nos estilos gotico, urbano e trilha: meias/polainas, casacos e mochilas. Paletas fixas, capuz alternavel, loot e traducoes EN/PT/PTBR. Atributos e capacidade vanilla preservados.
- 1.4.3: restaurada a luz no isometrico ao alternar a camera do Viewpoint. A ponte agora consulta `viewpoint.core.View.enabled`, em vez de considerar suficiente ja ter carregado o renderer. Limpa o lote nativo ao sair do 3D e restaura a fonte vanilla; interruptor funciona nos dois modos.
- 1.4.2: adaptacao opcional ao Viewpoint 0.1.6.1. A luz da abobora usa o osso da cabeca e fica junto ao rosto, em vez da altura de luminaria atribuida pelo renderer a `IsoLightSource`. Mantem ligar/desligar e usa a luz vanilla quando a ponte nativa nao esta ativa. Requer reiniciar o jogo para carregar o JAR cliente.
- 1.4.1: botao direito na mascara permite desligar/ligar a luz. Estado apagado remove tanto o brilho dos olhos/boca quanto a luz ao redor. Usa a troca de variante vanilla (`ISClothingExtraAction`) com preservacao de condicao/favorito/dados e sincronizacao de roupa. Sao 20 pecas e 21 estados de item; a variante apagada nao entra separadamente no loot.
- 1.4.0: cabeca de abobora com olhos/boca emissivos e pequena luz alaranjada ao redor do jogador equipado. Shader proprio em variantes normais/instanciadas. Luz cosmetica calculada no cliente para jogadores locais e proximos (ate 32 tiles); raio de 3 tiles, sem bateria. Limpeza ao desequipar, morrer, afastar, sair do mundo ou desconectar. Testes de ciclo de vida em Kahlua e compilacao/link dos shaders em OpenGL passaram. Visual em jogo e runtime em servidor dedicado ainda precisam de confirmacao.
- 1.3.4: corrigida a ordem dos vertices dos triangulos da abobora; a inversao anterior fazia o jogo ocultar a superficie externa (aparencia transparente). O conversor agora preserva a ordem original e verifica todas as faces contra suas normais externas. Importacao pelo Jassimp e visual no personagem sao verificacoes distintas.
- 1.3.3: corrigida a sintaxe numerica da matriz no `.x` da abobora. O Jassimp do jogo rejeitava os valores inteiros com `Cannot parse string`; agora a matriz usa decimais como os modelos vanilla. Importacao confirmada pela DLL `jassimp64.dll` da instalacao local, via `tools/check_model_import.py` (1 mesh). Encaixe no personagem ainda requer teste em jogo.
- 1.3.2: cabeca de abobora convertida para malha `.x` com eixos locais iguais aos chapeus vanilla (X para cima, Z para a frente), substituindo a referencia ao FBX que aparecia de lado. Ajustadas escala/altura e ocultacao de cabelo. Conversao reproduzivel em `tools/build_pumpkin_mask.py`; confirmar encaixe final no jogo.
- 1.3.1: corrigido o caminho do modelo equipado da cabeca de abobora para ambos os sexos (`static\clothes\RZHW_PumpkinHead`). O caminho anterior, sem separadores, causava `Failed to load asset` no log. Reiniciar o jogo para recarregar o XML; escala/posicao ainda precisam de confirmacao visual.
- 1.3.0: tres roupas com bases vanilla e novas texturas de Halloween; traducoes EN/PT/PTBR, loot e selecao de personagem. Pintura criada com ImageGen e aplicada preservando UV/alpha vanilla. Prompts e processo em `tools/HALLOWEEN_ART.md`.
- 1.2.0: itens movidos para o modulo proprio `RZHalloween` (aparecem na aba do mod no Visualizador de Itens). IDs agora `RZHalloween.RZHW_*`; itens spawnados com o ID antigo `Base.RZHW_*` deixam de existir.
- 1.1.0: cabeca de abobora (`RZHW_PumpkinHead`), usa a malha/textura da abobora de comida vanilla como mascara (slot `maskeyes`). **Precisa teste em jogo** (escala/posicao).
- 1.0.0: versao inicial com as 16 pecas do Halloween Costume Pack.
