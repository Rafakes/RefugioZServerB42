# Coleção lendária de caveiras

Adicionada em 2026-11-03 ao WeaponSkinShop, versão 1.5.4-legendary-skulls.

| Skin | ID persistente | Visual | Preço | Abates por arma |
| --- | --- | --- | --- | --- |
| Ouro Necrótico | necrogold | Caveira dourada com coroa, metal preto e veios dourados | 1.000 zPoints | só compra |
| Alma Glacial | soulfrost | Caveira azul pálida, cristais e fissuras de gelo | 1.000 zPoints | só compra |
| Reinado de Sangue | bloodreign | Caveira de osso com chifres, carmesim e halo quebrado | 1.000 zPoints | só compra |

Disponíveis nas 70 entradas do catálogo. Desde 2026-11-06 todas as lendárias (preço 1.000)
são só compra: não se ganham por abates. Quem já tinha ganho continua com elas.
No solo continuam gratuitas. A maestria pede 10.000 abates (desde 2026-11-06) e inclui
estas skins entre os acabamentos exigidos; maestrias já obtidas são preservadas.

Os materiais são criados em GLSL, seguindo o pipeline existente de skins
procedurais. Cada acabamento tem desenho próprio, cor de muzzle flash e luz
de disparo. As peças móveis e acessórios seguem os templates de Dead Static.
As novas definições estão nos scripts WSS_legendary_*.txt. Não há alterações
na autoridade, no protocolo de rede, nos atributos das armas ou no saldo.
As compras e desbloqueios usam o catálogo e os mecanismos existentes do servidor.

O Viewpoint usa 219 texturas PNG geradas na GPU com a mesma função GLSL,
preservando as dimensões e o canal alpha das texturas de origem. Há três
renders da malha real da AK47 para os cartões da loja. A imagem
output/legendary-skulls-preview.png mostra esses renders, sem carregador.

## Regenerar

Requer Python com Pillow, numpy, moderngl e assimp_py, e as texturas/modelos
locais do GunsOfMarz. Execute a partir da pasta WeaponSkinShop:

```powershell
python tools/build_legendary.py --source-media 'CAMINHO/GunsOfMarz/42.16/media' --render-icons
python tools/validate_legendary.py
```

O builder é idempotente. O validador usa lupa e moderngl, além dos includes de
shader do jogo instalado em C:/Program Files (x86)/Steam/steamapps/common/ProjectZomboid.

## Validação realizada

- 210 novas entradas (3 por arma): preço, IDs únicos, traduções PT/PTBR/EN.
- Modelos normais e Viewpoint, templates de peças e mapeamentos dos flashes.
- Referências das texturas PNG e preservação exata do alpha durante a geração.
- Sintaxe de todos os arquivos Lua do mod.
- 24 programas GLSL compilados e ligados na GPU, incluindo estáticos e instanciados,
  com os includes reais do jogo.
- Prévia renderizada e inspecionada visualmente; densidade das caveiras ajustada.

Ainda sem teste dentro do jogo. Conferir compra/aplicação, ferrolhos e acessórios,
disparo com e sem silenciador, arma no chão e reconexão, com e sem Viewpoint.
O conector ModMaker não estava disponível; o registro da alteração fica neste arquivo.
