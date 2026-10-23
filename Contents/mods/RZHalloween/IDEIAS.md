# RZ Halloween — Ideias de itens com modelos vanilla

Lista de roupas e acessorios que podem ser criados reaproveitando malhas (`.x`) que ja existem no jogo, no mesmo esquema do pack atual: so e preciso pintar a textura.
Os nomes sao os arquivos em `media/models_X/Static/Clothes` e `media/models_X/Skinned/Clothes` (prefixos `M_`/`F_` para estaticos, `Bob_`/`Kate_` para skinned).

Legenda: ⭐ = alto impacto / prioridade.

> Observacao: nome de modelo nao garante que a mascara da peca aceite qualquer pintura. Pecas de textura simples (camisa, chapeu) sao as mais faceis. Pecas com mascaras de camada (como a `JudegsRobe`, ja usada no Manto do Ceifador) pedem mais cuidado.

## Ja existe no vanilla (nao refazer)
Verificado nos scripts do jogo (`scripts/generated/items/clothing.txt`):
- **Mascaras de Halloween** — `Hat_HalloweenMaskPumpkin`, `Skeleton`, `Devil`, `Monster`, `Vampire`, `Witch`. Todas usam o modelo generico `M_Mask`/`F_Mask`, slot `base:maskeyes`, tag `base:isdisguise`.
- **Chapeu de bruxa** — `Hat_Witch` (o do pack e a versao roxa; variantes de cor continuam validas).
- **Balde de doces** — `HalloweenCandyBucket` (modelo `Jackolantern_Pail`).
- **Abobora decorativa** — `HalloweenPumpkin`.
- **Maquiagem de palhaco** — `MakeUp_ClownFace1` / `MakeUp_ClownFace2`.

Por isso **nao** vale fazer mascara de caveira, diabo, vampiro, monstro ou bruxa genericas: ja tem. Mascaras novas do mod devem copiar o padrao delas (modelo `M_Mask`/`F_Mask`, `m_AttachBone` em `Bip01_Head`, `m_HatCategory` `nobeard`, slot `base:maskeyes`, tag `isdisguise`) com textura propria.

## Abobora (mascara)
- ⭐ **Variantes da mascara de abobora** — mesmo modelo `M_Mask`/`F_Mask` do vanilla, so textura nova: abobora feliz, assustada, quebrada, abobora com vela acesa pintada, etc.
- ✅ **Abobora inteira cobrindo a cabeca** — implementada como `RZHW_PumpkinHead` (malha `WorldItems/Pumpkin.fbx` + textura `WorldItems/Jackolantern`, slot `maskeyes`). O jogo aceita `.fbx` em roupas (ex.: `Bag_PencilCase` vanilla), mas **escala e posicao na cabeca nao foram testadas**: o XML de roupa nao tem campo de escala, entao se ficar grande/pequena demais so da para corrigir editando a malha. Ainda fora da criacao de personagem; so aparece por loot/admin.

## Cabeca
- ⭐ **Mascara de hoquei (Jason)** — `HockeyMask`; texturas de palhaco, caveira ou sangue (o vanilla ja tem variantes de material, nao de tema).
- ⭐ **Cabeca de Spiffo** — `SpiffoHead`; versao abobora ou fantasma.
- ⭐ **Chapeu de bruxa** — `WitchesHat`; ja existe roxo no pack (e `Hat_Witch` no vanilla), falta verde, laranja e estrelado.
- **Mascara de osso** — `BoneMask`; caveira tribal (diferente da `Hat_HalloweenMaskSkeleton`, que e de rosto).
- **Cartola** — `StovepipeHat`; Dracula, mágico, Beetlejuice.
- **Chapeu de pirata** — `PirateHat`.
- **Capotain** — chapeu de peregrino/bruxo.
- **Tiara de chifres** — `HeadBopper_Antlers`; chifres de diabinho.
- **Cocar de cervo** — `DeerHeadress`.
- **Tapa-olho** — `EyepatchLeft` / `EyepatchRight`; pirata zumbi.
- **Mascara cirurgica / bandagem na cabeca** — `SurgicalMask`, `HeadBandage`; rosto de mumia ou paciente zumbi.
- **Balaclava** — `BalaclavaFull_ALT`; caveira de rosto inteiro (estilo Ghost).
- **Orelhas e rabo de coelho** — `BunnyEars`, `BunnyTail`.
- **Chapeu de festa** — `PartyHat`; aniversario assustador.

## Corpo e fantasias inteiras
- ⭐ **Camisola de hospital** — `HospitalGown`; paciente do asilo, fantasma ensanguentado.
- ⭐ **Vestido de noiva** — `WeddingDress` (+ `WeddingVeil`, `WeddingJacket`); noiva cadaver, rasgada e acinzentada.
- ⭐ **Macacao Hazmat** — `Hazmat`; alienigena, laboratorio, verde toxico.
- ⭐ **Fantasia de Spiffo** — `SpiffoSuit` (Bob e Kate); abobora, fantasma, gato preto.
- **Poncho** — `Poncho`; lencol de fantasma, manto de cultista.
- **Sobretudo longo** — `LongCoat`; detetive, Dracula, Van Helsing.
- **Terno / smoking** — `SuitJacket`, `SuitTrousers`, `BowTie`, `Tie`; o conde, Morte Negra.
- **Moletom com capuz** — `HoodieUP`; cultista, Ceifador versao moletom.
- **Ghillie** — `GhillieTop`, `GhillieTrousers`; monstro do pantano.
- **Avental** — `Apron`; acougueiro, Leatherface.
- **Jaqueta de couro / varsity** — `JacketLeather`, `JacketVarsity`; slasher anos 80.
- **Camisa de futebol / hoquei e shorts de hoquei** — `Shirt_Football`, `Shirt_IceHockey`, `HockeyShorts`; Jason, jogador zumbi.
- **Macacao jeans** — `Dungerees`; fazendeiro do terror.
- **Mini saia / short** — `MiniSkirt`, `ShortShorts`; variacoes femininas.

## Armadura "monstro"
- ⭐ **Kit de osso** — `Bone_Torso`, `Bone_Shoulderpad`, `GreaveBone`, `Vambrace_Bone`; esqueleto guerreiro completo.
- ⭐ **Armadura com espinhos** — `MetalSpike_Shoulderpad`, `ThighMetalSpike`, `VambraceSpike`; demonio / Pinhead.
- **Cuirass e Gorget** — `Cuirass`, `Gorget`; cavaleiro sem cabeca.
- **Ombreiras de pneu** — `Tire_Shoulderpad`; estetica pos-apocaliptica.

## Acessorios
- ⭐ **Colares de caveira** — `Necklace_SkullMammal`, `Necklace_SkullSmall` (e `_Multi`); amuleto vodu.
- ⭐ **Crucifixo / Locket** — `Necklace_Crucifix`, `Necklace_Locket`; cacador de vampiros, medalhao assombrado.
- **Brincos de caveira de passaro / presa** — `Earring_BirdSkull`, `Earring_BoarTusk`.
- **Cachecol / Shemagh** — `Scarf`, `Shemagh_Down`; Ceifador, mumia, capa de fantasma.
- **Oculos** — `Glasses_Groucho` (disfarce), `Glasses_3dGlasses` (lente assustadora).
- **Monoculo** — `MonocleLeft` / `MonocleRight`; vilao elegante.
- **Faca / flecha de brinquedo** — `JokeKnife`, `JokeArrow`; visual de "levei uma facada".
- **Estrela dourada** — `HeadBopper_GoldStar`.

## Combos prioritarios
1. **Noiva Cadaver** — `WeddingDress` + `WeddingVeil`
2. **Jason** — `HockeyMask` + `Shirt_IceHockey` + `HockeyShorts`
3. **Paciente do Asilo** — `HospitalGown` + `HeadBandage`
4. **Conde Dracula** — `SuitJacket` + `LongCoat` + `Tie` + `StovepipeHat`
5. **Demonio** — `HeadBopper_Antlers` + armadura com espinhos (+ `Hat_HalloweenMaskDevil` do vanilla, se quiser o rosto)
6. **Spiffo Abobora / Fantasma** — `SpiffoSuit` + `SpiffoHead`
7. **Abobora** — variantes da mascara de abobora (`M_Mask`) + camiseta de abobora do pack
8. **Cultista** — `HoodieUP` + `Poncho` (robe preto ou vermelho)

## Checklist por item novo
Ver a secao "Como adicionar novas roupas" no `README.md`.
