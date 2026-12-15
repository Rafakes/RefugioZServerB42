package rz.perfstorm;

import io.pzstorm.storm.core.StormClassTransformer;
import java.util.List;
import net.bytebuddy.asm.Advice;
import net.bytebuddy.description.method.MethodDescription;
import net.bytebuddy.dynamic.ClassFileLocator;
import net.bytebuddy.dynamic.DynamicType;
import net.bytebuddy.matcher.ElementMatcher;
import net.bytebuddy.matcher.ElementMatchers;
import net.bytebuddy.pool.TypePool;
import zombie.core.network.ByteBufferReader;
import zombie.core.network.ByteBufferWriter;

/**
 * Patches do servidor (equivalentes aos @Patch do ZBGamePerf, agora como transformers do Storm).
 *
 * <p>Regra das advices: so leitura de um volatile quando desligado; nada de alocacao; tudo que pode
 * falhar fica dentro de {@link Probe} com try/catch.
 */
public final class Patches {

    private Patches() {}

    public static List<StormClassTransformer> all() {
        return List.of(
                new LuaCallerPatch(),
                new GameServerPatch(),
                new GlobalModDataPatch(),
                new MapObjectsPatch(),
                new EventTriggerPatch(),
                new TickPatch());
    }

    // ==========================================================================================
    // Lua: todas as entradas Java -> Lua passam por LuaCaller (eventos, OnClientCommand, timers...)
    // O tempo e "inclusivo": se a funcao dispara outro evento, conta nas duas.

    /**
     * Metodos do LuaCaller medidos: pcall* e protectedCall* (argumento 1 = a funcao Lua), MENOS os
     * tres que so repassam o mesmo array para outro deles: protectedCall(.., Object...) chama
     * pcall, protectedCallVoid(.., Object[]) chama pcallvoid e protectedCallBoolean(.., Object[])
     * chama pcallBoolean. Os eventos (Event.trigger) entram por protectedCallVoid(.., Object[]):
     * medir os dois contava cada callback de evento duas vezes. O SelfCheck confere no jar do jogo
     * que nenhum metodo medido chama outro medido.
     */
    public static ElementMatcher.Junction<MethodDescription> luaEntryMatcher() {
        ElementMatcher.Junction<MethodDescription> calls =
                ElementMatchers.<MethodDescription>nameStartsWith("pcall")
                        .or(ElementMatchers.nameStartsWith("protectedCall"))
                        .and(ElementMatchers.takesArgument(1, Object.class));
        ElementMatcher.Junction<MethodDescription> delegators =
                ElementMatchers.<MethodDescription>nameStartsWith("protectedCall")
                        .and(ElementMatchers.takesArguments(3))
                        .and(ElementMatchers.takesArgument(2, Object[].class));
        return calls.and(ElementMatchers.not(delegators));
    }

    public static final class LuaCallerPatch extends StormClassTransformer {
        public LuaCallerPatch() {
            super("se.krka.kahlua.integration.LuaCaller");
        }

        @Override
        public DynamicType.Builder<Object> dynamicType(
                ClassFileLocator locator, TypePool typePool, DynamicType.Builder<Object> builder) {
            return builder.visit(Advice.to(LuaAdvice.class).on(luaEntryMatcher()));
        }
    }

    public static final class LuaAdvice {
        @Advice.OnMethodEnter
        public static long enter() {
            return Probe.on ? System.nanoTime() : 0L;
        }

        @Advice.OnMethodExit(onThrowable = Throwable.class)
        public static void exit(@Advice.Enter long t0, @Advice.Argument(1) Object fun) {
            if (t0 != 0L) {
                Probe.lua(fun, System.nanoTime() - t0);
            }
        }
    }

    // ==========================================================================================
    // Comandos: GameServer.receiveClientCommand (rx) e sendServerCommand(4 args) (tx).
    // As outras sobrecargas de sendServerCommand delegam para a de 4 argumentos.

    public static final class GameServerPatch extends StormClassTransformer {
        public GameServerPatch() {
            super("zombie.network.GameServer");
        }

        @Override
        public DynamicType.Builder<Object> dynamicType(
                ClassFileLocator locator, TypePool typePool, DynamicType.Builder<Object> builder) {
            return builder.visit(
                            Advice.to(CmdRxAdvice.class)
                                    .on(ElementMatchers.named("receiveClientCommand")))
                    .visit(
                            Advice.to(CmdTxAdvice.class)
                                    .on(
                                            ElementMatchers.named("sendServerCommand")
                                                    .and(ElementMatchers.takesArguments(4))
                                                    .and(
                                                            ElementMatchers.takesArgument(
                                                                    0, String.class))));
        }
    }

    public static final class CmdRxAdvice {
        @Advice.OnMethodEnter
        public static void enter(@Advice.Argument(0) ByteBufferReader bb) {
            if (Probe.on) {
                Probe.cmdRx(bb);
            }
        }
    }

    public static final class CmdTxAdvice {
        @Advice.OnMethodExit(onThrowable = Throwable.class)
        public static void exit(
                @Advice.Argument(0) String module,
                @Advice.Argument(1) String command,
                @Advice.Argument(3) Object connection) {
            if (Probe.on) {
                Probe.cmdTx(module, command, connection);
            }
        }
    }

    // ==========================================================================================
    // Global ModData: GlobalModDataPacket.write (tx) e parse (rx). O campo "tag" e do pacote.

    public static final class GlobalModDataPatch extends StormClassTransformer {
        public GlobalModDataPatch() {
            super("zombie.network.packets.service.GlobalModDataPacket");
        }

        @Override
        public DynamicType.Builder<Object> dynamicType(
                ClassFileLocator locator, TypePool typePool, DynamicType.Builder<Object> builder) {
            return builder.visit(
                            Advice.to(ModDataWriteAdvice.class)
                                    .on(
                                            ElementMatchers.named("write")
                                                    .and(ElementMatchers.takesArguments(1))))
                    .visit(
                            Advice.to(ModDataParseAdvice.class)
                                    .on(
                                            ElementMatchers.named("parse")
                                                    .and(ElementMatchers.takesArguments(2))));
        }
    }

    public static final class ModDataWriteAdvice {
        @Advice.OnMethodEnter
        public static int enter(@Advice.Argument(0) ByteBufferWriter b) {
            return (Probe.on && b != null && b.bb != null) ? b.bb.position() : -1;
        }

        @Advice.OnMethodExit(onThrowable = Throwable.class)
        public static void exit(
                @Advice.Enter int start,
                @Advice.Argument(0) ByteBufferWriter b,
                @Advice.FieldValue("tag") String tag) {
            if (start >= 0 && b != null && b.bb != null) {
                Probe.modData("tx", tag, b.bb.position() - start);
            }
        }
    }

    public static final class ModDataParseAdvice {
        @Advice.OnMethodEnter
        public static int enter(@Advice.Argument(0) ByteBufferReader b) {
            return (Probe.on && b != null && b.bb != null) ? b.bb.remaining() : -1;
        }

        @Advice.OnMethodExit(onThrowable = Throwable.class)
        public static void exit(@Advice.Enter int bytes, @Advice.FieldValue("tag") String tag) {
            if (bytes >= 0) {
                Probe.modData("rx", tag, bytes);
            }
        }
    }

    // ==========================================================================================
    // LoadGridSquare: o evento Lua "LoadGridsquare" (Event.trigger) e MapObjects.loadGridSquare.
    // Enquanto um dos dois esta rodando, cada funcao Lua chamada tambem conta na aba LGS.

    public static final class MapObjectsPatch extends StormClassTransformer {
        public MapObjectsPatch() {
            super("zombie.Lua.MapObjects");
        }

        @Override
        public DynamicType.Builder<Object> dynamicType(
                ClassFileLocator locator, TypePool typePool, DynamicType.Builder<Object> builder) {
            return builder.visit(
                    Advice.to(MapObjectsAdvice.class)
                            .on(
                                    ElementMatchers.named("loadGridSquare")
                                            .and(ElementMatchers.takesArguments(1))));
        }
    }

    public static final class MapObjectsAdvice {
        @Advice.OnMethodEnter
        public static long enter() {
            if (!Probe.on) {
                return 0L;
            }
            Probe.lgsEnter();
            return System.nanoTime();
        }

        @Advice.OnMethodExit(onThrowable = Throwable.class)
        public static void exit(@Advice.Enter long t0) {
            if (t0 != 0L) {
                Probe.lgsExit(Probe.LGS_MAPOBJ, System.nanoTime() - t0);
            }
        }
    }

    public static final class EventTriggerPatch extends StormClassTransformer {
        public EventTriggerPatch() {
            super("zombie.Lua.Event");
        }

        @Override
        public DynamicType.Builder<Object> dynamicType(
                ClassFileLocator locator, TypePool typePool, DynamicType.Builder<Object> builder) {
            return builder.visit(
                    Advice.to(EventTriggerAdvice.class)
                            .on(
                                    ElementMatchers.named("trigger")
                                            .and(ElementMatchers.takesArguments(3))));
        }
    }

    public static final class EventTriggerAdvice {
        @Advice.OnMethodEnter
        public static long enter(@Advice.FieldValue("name") String name) {
            if (!Probe.on || !"LoadGridsquare".equals(name)) {
                return 0L;
            }
            Probe.lgsEnter();
            return System.nanoTime();
        }

        @Advice.OnMethodExit(onThrowable = Throwable.class)
        public static void exit(@Advice.Enter long t0) {
            if (t0 != 0L) {
                Probe.lgsExit(Probe.LGS_EVENT, System.nanoTime() - t0);
            }
        }
    }

    // ==========================================================================================
    // Tick: StatisticManager.update(long ms desde o tick anterior), o mesmo ponto que o Storm usa.

    public static final class TickPatch extends StormClassTransformer {
        public TickPatch() {
            super("zombie.network.statistics.StatisticManager");
        }

        @Override
        public DynamicType.Builder<Object> dynamicType(
                ClassFileLocator locator, TypePool typePool, DynamicType.Builder<Object> builder) {
            return builder.visit(
                    Advice.to(TickAdvice.class)
                            .on(
                                    ElementMatchers.named("update")
                                            .and(ElementMatchers.takesArguments(long.class))));
        }
    }

    public static final class TickAdvice {
        @Advice.OnMethodEnter
        public static void enter(@Advice.Argument(0) long tickMs) {
            Probe.onTick(tickMs);
        }
    }
}
