# Colecao de estilos 1.6.0

Nove pecas com texturas proprias, mais um estado de capuz. Dez PNGs difusos, dez icones e dezesseis XMLs. Malhas vanilla preservadas. Artes de mariposa, estrela e montanha criadas com ImageGen; cada peca recebe uma composicao de estampas, faixas, costuras e patches.

A colecao antiga de recoloracoes foi substituida nos mesmos IDs pelas pecas com PNGs proprios. O gerador antigo, a paleta Lua e seus callbacks foram removidos na 1.7.1. Nao ha itens adicionais apenas recoloridos. Itens antigos salvos podem manter tint da 1.5.0; gerar exemplares novos usa as texturas atuais.

Mochilas usam seu atlas nas costas e nas duas maos. O capuz compartilha o desenho da jaqueta. UVs, recortes, sons, attaches e WorldStaticModel vanilla mantidos.

Validacao: validate_style_collection.py confere PNGs/icones, atributos, GUIDs, malhas, maos, loot e selecao. validate_style_textures.cjs compara dimensoes e alpha pixel a pixel com a fonte e verifica variacao de arte multicolorida. render_style_previews.cjs mostra os PNGs finais nas malhas reais (inclusive UVs DeclData da mochila).

Previa em artwork/style-model-preview.png. Prompts e arquivos em artwork/TEXTURES.md. Sem teste de gameplay/servidor dedicado; conferir novos itens, ambos os sexos, capuz, mochilas nas costas/maos/chao e reconexao.
