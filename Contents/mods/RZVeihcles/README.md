# RZVeihcles — Silverado 2018, BMW M4 GT3 e GMC Motorhome

Mod de veículo para Project Zomboid **B42.20+**, preparado com os arquivos locais da **B42.22.2**. Nome e Mod ID: `RZVeihcles`.

Veículos:

- Base.RZ_FordSuperVan4 - Ford SuperVan 4 2022.
- Base.RZ_Challenger2015 — Dodge Challenger R/T Shaker 2015, dois lugares e portas articuladas.
- Base.RZ_MAZ6440RR — MAZ-6440RR Dakar, caminhão de rali com dois lugares, estepe fixo e portas articuladas.

- `Base.RZ_Ferrari312`: 1967 Ferrari 312, monoposto com cockpit aberto, quatro rodas independentes e pintura original de Dave Love SketchFab (CC BY 4.0).

- `Base.RZ_Lotus49C`: Lotus 49C Formula One, monoposto com cockpit aberto, quatro rodas independentes e pintura original VTX (CC BY-NC-SA 4.0).

- `Base.RZ_Porsche992GT3R`: Porsche 992 GT3 R Rexy (0.4.6), pintura em atlas 4096, cabine de competição com um lugar, portas articuladas e rodas independentes. Fonte toddeppe, CC BY 4.0. Texturas originais 1024; UVs preservados e região exclusiva para pintura.

- `Base.RZ_VR01RefugioZ`: variante do VR-01 com pintura Refúgio Z.

- `Base.RZ_VirginVR01`: Virgin Racing VR-01 de 2010, monoposto com cockpit aberto. Desde a 0.4.5, as duas pinturas do VR-01 usam um V8 aspirado sintetizado para o mod. A partida, a tentativa de ignição e o desligamento seguem os estados do veículo. O escapamento acompanha a rotação e a carga pelo emissor 3D do carro.

- `Base.RZ_Silverado2018`: Chevrolet Silverado Centennial Edition 2018 na configuração off-road do GLB fornecido (capota, bagageiros e estepe no teto).
- `Base.RZ_BMWM4GT3`: BMW M4 GT3 EVO 2025, carro de corrida de duas portas. **Modelo sob CC BY-NC-SA 4.0: sem uso comercial** (ver `CREDITS.md`).
- `Base.RZ_GMCMotorhome`: motorhome GMC de 26 pés (versão low poly "reimagined" de Karol Miklas, CC BY 4.0).

## Correção visual 0.3.2

- **Silverado:** capô restaurado na carroceria; a tampa traseira fica fixa na carroceria e as quatro portas continuam articuladas.
- **BMW:** capô, portas e vidros integrados à carroceria na pose fechada. Atlas 4096×4096 refeito com pintura grafite, máscaras e texturas de luz, UV de origem e repetição do material de carbono.
- Nos painéis reintegrados, a mecânica do jogo continua disponível, mas a malha permanece fechada e visível ao abrir ou remover a peça no inventário.

## Atualização 0.4.2

Os dois BMW usam agora portas e tampa traseira articuladas, cabine e forros internos. O capô continua fixo. As notas da 0.3.1 abaixo descrevem a versão anterior. No VR-01, o atlas passou ao primeiro canal UV.

## Instalar e ativar

1. Copie a pasta `RZVeihcles` para `%USERPROFILE%\Zomboid\mods\RZVeihcles`.
2. Mantenha **that DAMN Library**, Workshop `3171167894`, instalada e atualizada.
3. Reinicie o jogo e ative `that DAMN Library` e `RZVeihcles` no menu de mods do mundo.
4. Para testar sem esperar spawn natural, use o Vehicle Spawner do modo debug/admin e procure `Base.RZ_Silverado2018`, `Base.RZ_BMWM4GT3` ou `Base.RZ_GMCMotorhome`.

O spawn natural é raro e aparece em áreas ainda não geradas. Ativar o mod não adiciona veículos retroativamente a estacionamentos já explorados. O mod de referência `3799732653` não é uma dependência.

Em servidor dedicado, a pasta deste mod precisa estar instalada no servidor e em todos os clientes. O ID local é `RZVeihcles`, a dependência é `damnlib`. A versão do Refúgio Z também pode ser distribuída no pacote do servidor.

## GMC Motorhome (0.3.0)

- 7,92 × 2,73 × 2,71 m (os 26 pés do original), 31 mil triângulos sem redução de polígonos.
- Sete FBX: carroceria, detalhes, quatro rodas e `RZ_GMCMotorhome_Parts` (porta de entrada animada).
- Seis rodas no modelo: o eixo dianteiro e o primeiro eixo traseiro são as quatro rodas físicas; o segundo eixo traseiro é malha fixa (aparece, mas não gira).
- A pintura laranja original foi convertida para cinza neutro (45% da textura), então o motorhome recebe a cor sorteada pelo jogo; a faixa creme, sujeira, lanternas e placa mantêm as cores.
- Uma única porta, a de entrada no lado direito, animada (75°, dobradiça na borda dianteira). Os quatro assentos (motorista, carona e dois atrás) entram e saem por ela, como os assentos que compartilham porta na van vanilla. Janela lateral só na porta; para-brisa e vidro traseiro por template.
- Atlas 2048; faróis e lanternas detectados pelo mapa de emissão do próprio modelo.
- Área de carga grande (250), loot `NormalHeavy`, sons e diagrama de mecânica da step van/van vanilla.
- Lento e pesado: `maxSpeed 75`, `mass 1400`, `offRoadEfficiency 0.85`.
- Spawn sobretudo em `trailerpark`, raro em `parkingstall`, `good`, `medium` e `farm`.

## Silverado 2018 (desde 0.1.0)

- Modelo fornecido convertido para sete FBX: carroceria, detalhes, quatro rodas e painéis articulados.
- 46.126 triângulos no conjunto e dois canais UV.
- Atlas v2 de 4096×4096 (pintura e máscara) montado a partir das ilhas UV originais do modelo, com as quatro rodas compartilhando o mesmo espaço e bake com antialiasing; luzes, ferrugem, dano e sangue em 2048×2048.
- Shaders da DAMN Library e registro do preset de entrada `basic`.
- Quatro assentos, portas e vidros funcionais na mecânica nativa.
- Bagageiro trancável com capacidade 160; loot `NormalHeavy`.
- Motor, combustível, pneus, freios, suspensão, bateria, rádio, faróis e reboque por templates nativos.
- Texturas próprias de máscara, luzes, ferrugem, dano e sangue (manchas de ruído 3D, contínuas entre as costuras).
- Spawn raro e nomes em inglês e português.

## BMW M4 GT3 EVO 2025

- Sete FBX: carroceria, duas malhas de detalhes e quatro rodas, com 73.164 triângulos.
- 5,02 × 2,06 × 1,39 m; rodas dianteiras com raio 0,343 m e traseiras com 0,358 m.
- Atlas 4096×4096 para pintura e máscara; sobreposições em 2048×2048. Pintura grafite com sombreamento nas frestas. Rodas direitas reaproveitam o espaço das esquerdas.
- Dois assentos e duas portas, `mechanicType = 3`, sons e diagrama de mecânica do carro esportivo vanilla.
- Porta-malas pequeno (30) com loot `NormalSports`.
- Rápido, barulhento e ruim fora do asfalto: `maxSpeed 150`, `engineLoudness 130`, `offRoadEfficiency 0.6`.
- Spawn muito raro em `parkingstall`, `good` e `sport`.
- A tampa traseira e os vidros são fixos na renderização.
- Nenhuma malha passa de 21.845 triângulos (65.535 vértices no importador do jogo); por isso os detalhes ficam em `Details` (no porta-luvas) e `Details2` (também no porta-luvas), duas peças que nunca saem do carro.

## Limites desta versão

Esta é uma base jogável em desenvolvimento, não uma reprodução completa dos recursos do veículo de referência. Física, altura, condução, luzes e persistência ainda precisam de validação em uma sessão real do jogo e em servidor dedicado. Os valores de desempenho são balanceamento inicial para o Zomboid, não uma ficha técnica real da Chevrolet.

## Validação realizada

- Definição carregada pelo `VehicleScript` da instalação local: 4 passageiros, 4 rodas, 41 peças, portas/vidros e bagageiro de 160.
- Três arquivos Lua compilados pelo Kahlua instalado.
- Testes de registro: spawn repetido, preservação de outros mods, zonas opcionais, loot e preset DAMN.
- FBX lidos pelo JAssimp nativo do jogo, verificando escala, orientação, limites e UVs.
- Prévia renderizada no Blender. **Não é uma captura do jogo.**
- BMW: sete FBX importados pelo JAssimp do jogo e prévia remontada usando as texturas do pacote.
- Motorhome: script carregado pelo parser real (quatro passageiros e quatro rodas conferidos); sete FBX pelo JAssimp; take da porta conferido no Blender. Não testado em jogo.

A correção 0.3.1 foi validada pelo parser do jogo e por render dos FBX exportados no Blender. A verificação visual no jogo e no servidor dedicado ainda está pendente.

## Desenvolvimento

`art/Silverado_source.blend` conserva a importação original. `art/Silverado_RZ.blend` é a cena convertida e editável. `tools/build_assets_v2.py` recompila modelos/texturas com Blender (`blender -b --python tools/build_assets_v2.py -- <raiz do projeto> <pasta de saída>`; o `build_assets.py` antigo gera o atlas v1); `tools/build_mod.py` gera scripts e registros do Silverado, **mas não conhece as peças animadas nem o BMW**: rodá-lo de novo apaga os blocos de portas/capô/tampa do `RZ_Silverado2018.txt` e os registros do BMW, que hoje são mantidos à mão. `tools/build_bmw_m4gt3.py` recompila os assets do BMW a partir de `art/BMW_M4GT3_source.blend`, já na pose estática final; em seguida `tools/build_gmc_motorhome.py` recompila os assets do motorhome a partir de `art/GMC_Motorhome_source.blend` (derivado do script do BMW). `tools/build_vehicle_parts.py` separa as peças animadas, gera `<veículo>_Parts.fbx` e regrava `Body`/`Details` (e `Details2` quando passa do limite de vértices): `blender -b --python tools/build_vehicle_parts.py -- <silverado|gmc> <raiz do projeto> <pasta de saída>`. Ele parte das cenas já assadas `art/Silverado_RZ_v2.blend` e `art/GMC_Motorhome_RZ.blend`, então as texturas não mudam. `tools/package.py` gera o ZIP e o manifesto. Esses arquivos de desenvolvimento ficam fora do pacote instalável.

Créditos do modelo e licença: `RZVeihcles/CREDITS.md`. Os arquivos da DAMN Library e do mod GMC não são redistribuídos.

## Porsche Rexy 0.4.6

O Porsche conserva a pintura original, a cabine e as pinças fixas. Portas animadas; capô e tampa traseira visualmente fixos. Testado no parser e importador do jogo e em render dos arquivos exportados. Validação em partida e servidor dedicado ainda pendente. O kit de pintura inclui topo e laterais do Porsche.

## Correção Porsche 0.4.12

Vidros separados dos detalhes opacos, máscara em região exclusiva do atlas e desenho da cabine antes dos vidros. Pintura Rexy preservada. Validado no importador e parser do jogo e em render; confirmação em partida pendente. Reiniciar e testar um Porsche novo.

## Som do VR-01 a partir de gravação de F1 0.4.13

O som do VR-01 agora vem de uma gravação de F1 com motor V10 (Ferrari F2004 no Assetto Corsa Evo), fornecida pelo autor do servidor. Atenção: é áudio de um jogo comercial e pode ter direitos autorais.

- Marcha lenta (`Idle`, 5040 rpm) e seis loops acelerando (`On0`…`On5`, de 7600 a 17500 rpm), tirados de trechos acelerando. O tom foi "achatado" com o giro rastreado (pente harmônico e Viterbi), e cada loop fecha num número inteiro de ciclos do motor.
- Seis loops de pé fora (`Off0`…`Off5`): mesmo material, mais abafado e mais baixo.
- Frenagem real com duas reduções (`Brake`), uma redução isolada (`Blip`), partida (motor de arranque e a acelerada leve da gravação) e desligamento (a lenta perdendo rotação).
- O `RZVeihcles_VR01Audio.lua` ajusta o pitch de cada loop ao giro exato. Ele mistura os loops vizinhos e mistura aceleração com pé fora pela carga: acelerador, ou giro subindo nos carros de outros jogadores. Ao frear forte acima de ~12500 rpm toca a frenagem e abaixa o motor. Toca um blip a cada redução e corta a ignição por 70 ms a cada troca para cima.
- Os geradores ficam em `tools/rzveihcles_f1_audio/`.

## 0.4.15

A suspensão estercada não alterna mais 15 poses. Cada `setModelVisible` recriava o modelo inteiro do carro, e durante o esterço as peças apareciam gigantes e soltas na tela. Agora são 4 peças rígidas por carro (`*_UprightL/R`, `*_ArmsL/R`), sempre visíveis. Cada carro ganha uma cópia privada do script do part, como no guidão do RZMotos. A manga gira o ângulo da roda em torno do centro dela. Os braços giram `asin(k·sen θ)` em torno da fixação no chassi, para a ponta seguir a manga.

## 0.4.16

Os vidros do Porsche (a malha `RZ_Porsche992GT3R_Glass` da peça `RexyWindows`) usavam um cinza-azulado opaco do atlas. Agora usam `RZ_Porsche992GT3R_GlassTint.png`, uma textura azul translúcida, para o para-brisa e os vidros traseiros ficarem como a janela da porta.


BMW M3 E92 LB WORKS Ver.2 (2013): Base.RZ_BMWM3E92LB. Dois lugares, portas articuladas, rodas independentes. Capô/tampa traseira fixos visualmente. Validação em jogo e servidor pendente.
