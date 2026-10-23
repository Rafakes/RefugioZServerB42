# Luz da cabeca de abobora (1.4.0)

## Viewpoint (1.4.2)

Correcao 1.4.3: disponibilidade agora exige `viewpoint.core.View.enabled == true`.
Ter recebido um snapshot anterior nao significa que a camera 3D continua ativa.
Ao entrar no isometrico, limpa o lote nativo e restaura `IsoLightSource` em ate
100 ms. Ao voltar ao 3D, remove a fonte vanilla e publica novamente os jogadores.
Testes Kahlua cobrem alternancia repetida nos dois sentidos e desligar no modo
isometrico; compilacao confirma o campo publico estatico booleano na versao instalada.

Ponte opcional em `42/media/java/client/RZHWViewpoint.jar`, pacote `rzhw.viewpoint`,
carregada pelo ZombieBuddy que o Viewpoint ja utiliza. Nao altera o JAR nem os
shaders do Viewpoint. O patch aditivo roda na saida de `Headlights.snapshot`.

No Viewpoint 0.1.6.1 instalado, `LightSources.fixture()` usa `LampFixture.MIDDLE`
para luzes sem interruptor, atribuindo-lhes altura de luminaria. Para a mascara,
a ponte adiciona um point light nativo usando `Model.boneToWorldCoords` no osso
`Bip01_Head`, a mesma API consultada por `viewpoint.input.Eye.place`.
Converte a altura com 2.4494896 metros por andar, desloca 0.04 m acima do osso
e 0.18 tiles para a frente. Inclui o relevo da cena e as coordenadas da camera.
Assim acompanha a animacao da cabeca em vez de ficar na altura do teto.

A Lua publica apenas os personagens proximos com mascara acesa; remove a fonte
vanilla enquanto a ponte esta ativa para evitar duplicacao. Volta ao caminho
vanilla quando a ponte nao existe ou detecta uma incompatibilidade. Batches
expiram em 1 segundo e sao esvaziados ao desligar, sair ou desconectar. Sem
novas mensagens de rede, sem estado de gameplay ou codigo no servidor.

Verificacoes: compilacao contra os JARs reais instalados; contrato de
Frame/SceneData/relief/Headlights; teste numerico de altura, camera, andar,
relevo e preservacao do buffer; teste Kahlua da substituicao da fonte vanilla,
interruptor, limpeza e fallback. Ainda falta confirmar visualmente no jogo.
Reiniciar completamente para carregar o JAR novo.

## Interruptor no menu (1.4.1)

Botao direito na mascara: `Desligar luz da abóbora` / `Ligar luz da abóbora`.
Os campos `ClothingItemExtra` e `ClothingItemExtraOption` alternam os IDs
`RZHalloween.RZHW_PumpkinHead` (acesa) e `RZHalloween.RZHW_PumpkinHeadOff` (apagada).
O XML apagado usa a mesma malha/textura, sem o shader emissivo, e nao corresponde
ao ID que produz a luz de proximidade. O estado fica salvo no tipo de item.

O caminho de autoridade da troca e a acao vanilla `ISClothingExtraAction`:
menu -> fila de timed actions -> `complete()` -> substituicao sincronizada do item
e da roupa equipada. A implementacao vanilla copia condicao, favorito, sujeira,
sangue, patches e modData. Nao ha handler de rede customizado nem troca de
inventario implementada pelo mod. Ao trocar uma mascara ainda nao vestida,
a acao vanilla tambem a equipa, como ocorre com as variantes de outras roupas.

Validado estaticamente o par de estados, os GUIDs/XMLs/traducoes e a ausencia
do shader no estado apagado; testes Kahlua confirmam que a luz desliga e volta
quando o tipo equipado muda. A interacao completa no jogo/servidor ainda precisa
de confirmacao.

`42/media/clothing/clothingItems/RZHW_PumpkinHead.xml` seleciona `RZHW_PumpkinGlow`.
Os shaders preservam os uniforms, transformacoes, alpha e iluminacao do basicEffect vanilla.
Somente os pixels amarelos no trecho da face do atlas recebem emissao alaranjada; a casca continua reagindo a luz ambiente.
Ha variantes de vertices estaticos/skinned e fragmentos normais/instanciados.
Gerador: `build_pumpkin_glow_shaders.py GAME_MEDIA`.

`42/media/lua/client/RZHW_PumpkinLight.lua` adiciona uma luz visual de raio 3, RGB (0.85, 0.32, 0.055), quando a mascara consta nas roupas equipadas.
Confere jogadores a cada 100 ms, reutiliza luzes paradas e troca a fonte apenas ao mudar de tile/andar/celula.
Remove a fonte ao desequipar, morrer, perder o square carregado, afastar, desconectar ou entrar no menu.

## Multiplayer e autoridade

- Fonte de verdade: item equipado sincronizado pelos mecanismos vanilla.
- Cada cliente calcula a luz de seus jogadores locais e jogadores online proximos (32 tiles e mesmo andar).
- Sem comandos de rede adicionais, sem gravacao em modData/inventario, sem luzes persistentes ou logica de gameplay no servidor.
- Arquivo em `client/`, com guarda adicional `isServer()`; nao registra eventos no servidor dedicado.
- Este efeito nao promete alterar deteccao de zumbis ou substituir uma lanterna.

## Evidencia local e validacao

APIs conferidas no jar instalado: `ClothingItemXML.shader`, `PopTemplateManager` passa o shader da roupa para o modelo, `IsoLightSource(IIIFFFI)`, `IsoCell.addLamppost(IsoLightSource)`, `IsoCell.removeLamppost(IsoLightSource)`, `WornItems.getItemByIndex`.
Os metodos add/remove invalidam o cache de iluminacao; setters de coordenadas so alteram campos, por isso se recria a luz ao cruzar tiles.
Eventos `OnDisconnect` e `OnMainMenuEnter` confirmados em `LuaEventManager`.

- `run_lua_tests.py GAME_ROOT tools/test_pumpkin_light.lua 42/media/lua/client/RZHW_PumpkinLight.lua`: usa o Kahlua real do jogo, com doubles das APIs de mundo, para testar equipar/remover, movimento, morte, MP, distancia, andar, unload e limpeza.
- `check_pumpkin_shaders.py GAME_MEDIA`: compila e liga as quatro combinacoes em um contexto OpenGL oculto (sem janela visivel), expandindo os includes vanilla.
- `validate_clothes.py GAME_MEDIA`: registros e importacao do modelo pelo Jassimp do jogo.
- Scanner multiplayer da skill executado: resumo confirmou zero comandos cliente/servidor; a etapa de findings falhou com erro interno de PowerShell (`Count` ausente). Revisao direcionada do novo arquivo confirmou ausencia de mutacoes persistentes e trafego adicional.
- Ainda nao validado em runtime: intensidade/mascara visual no jogo, outras GPUs e servidor dedicado com dois clientes. Mods que substituem a renderizacao podem precisar de adaptacao.
