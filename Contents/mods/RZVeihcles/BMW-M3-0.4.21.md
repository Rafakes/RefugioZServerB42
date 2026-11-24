# BMW M3 E92 LB WORKS Ver.2 — 0.4.21

ID: `Base.RZ_BMWM3E92LB`. Conversão direta do GLB fornecido pelo usuário. Modelo e texturas de Ddiaz Design, licença declarada CC BY-NC-SA 4.0; atribuição em CREDITS.md e metadados preservados em art/m3-provenance.json.

Comprimento normalizado de 4,75 m; largura 2,025 m e altura 1,359 m. Dois assentos dianteiros, rodas independentes, pinças fixas, cabine e bancos originais. Portas com painéis, maçanetas, espelhos e forros separados por componentes, abertura de 65° com os estados Open/Close/Opened/Closed. Capô e tampa traseira ficam visualmente fixos; mecânica nativa e bagageiro de 45 continuam disponíveis.

Atlas de 4096², com região de 3072² para a pintura (56,25% do atlas reservado, não uma medição de ocupação das ilhas). UVs e normais de origem preservados; carbono repetido, margem de quatro pixels nos materiais, vidro separado da malha opaca fixa. Textura de pintura original de 512²: ampliar o atlas não cria detalhe novo. Duas camadas finais, AtlasUV e DamageUV. Luzes divididas por canto do carro para impedir que UVs compartilhados misturem faróis e lanternas. Desgaste, dano, ferrugem e sangue em mapas próprios.

Verificações locais: importação dos nove FBX pelo JAssimp do jogo, exatamente dois canais UV, normais presentes e menos de 65.535 vértices por malha; reimportação das duas animações no Blender; VehicleScript nativo com quatro rodas, dois passageiros, portas e folga do chassi com suspensão comprimida. Compilação dos Luas no Kahlua e teste de registro repetido de spawn, preservação de outro mod, loot e DAMN. Referências de modelos/texturas conferidas e assets anteriores comparados por SHA-256.

Prévias dos arquivos empacotados em art/BMW-M3-{front,rear,left,right,top,open}.png, com descarte de faces traseiras. São renders de inspeção, não capturas do jogo; o shader DAMN e a ordem de transparência precisam de confirmação em partida.

Multiplayer: scripts estáticos; spawn compartilhado pelo gerador nativo; loot registrado no servidor; preset de entrada e diagrama registrados no cliente. Não há novos comandos de rede, timers ou escrita de estado do veículo pelo cliente. Persistência e sincronização seguem as ações nativas de veículos.

Pendente em jogo e servidor dedicado: posição de cabeça/mãos dos passageiros, condução e altura, faróis/lanternas, abertura vista por outro cliente, desinstalar/reinstalar portas e recarregar após reinício. Não houve teste de gameplay nesta entrega.

Build: tools/inspect_m3.py, tools/build_m3.py e tools/finish_m3.py no Blender; tools/register_m3.py e tools/release_m3.py no Python. Validação: tools/check_m3_animation.py, tools/CheckMeshes.java, tools/CheckVehicle.java e tools/check_registration.lua. ZIP e manifesto: tools/package.py. Instalação incremental com backup: tools/install_m3.py, primeiro sem argumentos e depois --apply. Publicação no Workshop não foi realizada.
