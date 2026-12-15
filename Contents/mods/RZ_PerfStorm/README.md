# RZ_PerfStorm — monitor de desempenho do servidor (Storm)

Janela de admin que mostra **o que pesa no servidor**, ao vivo:

| Aba | O que mede (no servidor) |
|---|---|
| **Lua** | cada função Lua chamada pelo Java (eventos, OnClientCommand, timers...) por **mod** e `arquivo:linha`: tempo na janela, ms/s, chamadas, maior chamada, total |
| **Comandos** | `sendClientCommand` que chegam e `sendServerCommand` que saem, por módulo/comando: bytes e pacotes |
| **ModData** | pacotes de Global ModData por tag (entrada/saída) |
| **Quadrados** | evento Lua `LoadGridsquare` e `MapObjects.loadGridSquare`: tempo total e quais funções rodam dentro deles |
| **Servidor** | TPS, tick médio e mais lento, jogadores, zumbis carregados, células, memória, Lua ms/s |

É o **porte da parte de servidor do [ZBGamePerf](https://github.com/p-menta/ZBGamePerf)** (P_menta / Zed, licença MIT, ver `LICENSE-ZBGamePerf.txt`) do ZombieBuddy para o **Storm**. O código Java foi reescrito para a API do Storm; a ideia dos pontos de medição é do ZBGamePerf.

## Como funciona

- **Servidor:** `42/RZ_PerfStorm.jar` é um mod Java do Storm (`ZomboidMod` + 6 `StormClassTransformer` com Byte Buddy Advice):
  `LuaCaller.pcall*/protectedCall*`, `GameServer.receiveClientCommand` / `sendServerCommand`, `GlobalModDataPacket.write/parse`, `MapObjects.loadGridSquare`, `Event.trigger` (só `LoadGridsquare`) e `StatisticManager.update(long)` (tick, o mesmo ponto que o Storm usa).
- **Cliente:** Lua puro + RZ_UIKit. **Ninguém precisa de ZombieBuddy nem de Storm no PC.**
- **Custo zero parado:** a medição só liga quando um admin pede dados (janela aberta, 1 pedido/s) e desliga sozinha 6 s depois do último pedido. Parada, cada chamada Lua custa a leitura de um `volatile boolean`. Só o tick é medido sempre (1 registro por tick).
- **Permissão:** o servidor só responde a quem tem `Capability.GetStatistic` (admin). O botão no painel de admin também só aparece para essas pessoas.
- **Abrir:** painel de admin do jogo → **Desempenho (Storm)** (na seção "Refúgio Z" com a skin do kit ligada).

Tempos são **inclusivos**: se uma função dispara outro evento Lua, o tempo do evento interno conta nas duas.
A coluna de bytes de `sendServerCommand` lê o tamanho do último pacote da conexão (mesma técnica do ZBGamePerf); é uma estimativa.

## Instalar no servidor

1. Servidor rodando com **Storm** (Workshop 3670772371, `Mods=` com `storm-core-b42`, JVM iniciada com o agente do Storm, ver a documentação do Storm).
2. Pôr `RZ_PerfStorm` (e `RZ_UIKit`) em `Mods=` no `.ini` do servidor. O Storm **só carrega o jar de mods que estão em `Mods=`**.
3. O mod vai junto do pacote do servidor na Workshop (a pasta precisa ter `common/` e `42/`, como está).
4. Ao subir o servidor, o log do Storm (`Zomboid/Logs/storm/main.log`) deve mostrar
   `Applying transformer LuaCallerPatch ...` etc. para as 6 classes.

Sem Storm, o mod Lua carrega normalmente nos clientes e a janela avisa "Sem resposta do servidor".

## Compilar o jar

Precisa de um **JDK 25** (o jogo roda em Java 25). Compila contra o `projectzomboid.jar` e os jars do Storm já instalados.

```
python java/build.py            # acha o JDK em JAVA_HOME ou ~/.jdks/jdk-25*
python java/build.py --jdk C:\caminho\jdk-25
```

Gera `42/RZ_PerfStorm.jar`. **Recompile depois de atualizar o Storm ou o jogo** e rode o teste abaixo.

## Testes

- **Java (offline):** `java/test/rz/perfstorm/SelfCheck.java` aplica cada transformer nos bytes **reais** das classes do jogo (sozinho e depois dos patches do próprio Storm nas mesmas classes), carrega a classe resultante com `-Xverify:all` e testa `Stats`/`LuaNames`. Rodar a partir da pasta do jogo, com o classpath `projectzomboid.jar` + jars de `storm/42/lib` + as classes compiladas de `src` e `test`.
- **Janela (offline):** `python .claude/skills/refugioz-ui/scripts/test_perfstorm_offline.py` (Lua real sobre o motor simulado do RZ_UIKit; gera prévias PNG de todas as abas).
- **Lint:** `python .claude/skills/refugioz-ui/scripts/rzui_lint.py Contents/mods/RZ_PerfStorm`.

**Ainda não testado num servidor de verdade** com Storm (só offline).
