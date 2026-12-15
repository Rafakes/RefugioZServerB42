package rz.perfstorm;

import io.pzstorm.storm.core.StormClassTransformer;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.List;

/**
 * Teste offline (sem servidor): aplica cada transformer nos bytes REAIS das classes do jogo e
 * confere que a advice entrou; depois exercita Stats e LuaNames.
 *
 * <p>Rodar com o classpath: projectzomboid.jar + jars do Storm + byte-buddy + classes do mod.
 */
public final class SelfCheck {

    private static int fails = 0;

    public static void main(String[] args) throws Exception {
        checkTransformers();
        checkLuaCallerNoDoubleCount();
        checkChainedWithStorm();
        checkStats();
        checkNames();
        if (fails > 0) {
            System.out.println("FALHOU: " + fails);
            System.exit(1);
        }
        System.out.println("OK");
    }

    private static void checkTransformers() throws Exception {
        List<StormClassTransformer> all = Patches.all();
        for (StormClassTransformer t : all) {
            String res = t.getClassName().replace('.', '/') + ".class";
            byte[] raw;
            try (InputStream in = ClassLoader.getSystemResourceAsStream(res)) {
                if (in == null) {
                    fail("classe do jogo nao encontrada: " + t.getClassName());
                    continue;
                }
                raw = in.readAllBytes();
            }
            byte[] out = t.transform(raw);
            int before = count(raw, "rz/perfstorm/Probe");
            int after = count(out, "rz/perfstorm/Probe");
            boolean ok = before == 0 && after > 0;
            System.out.printf(
                    "%-30s %-55s %6d -> %6d bytes  %s%n",
                    t.getClass().getSimpleName(),
                    t.getClassName(),
                    raw.length,
                    out.length,
                    ok ? "advice OK" : "SEM ADVICE");
            if (!ok) {
                fails++;
            }
            // Carrega a classe transformada num loader isolado para pegar erro de verificacao
            // (VerifyError) que o servidor daria ao definir a classe.
            try {
                new IsolatedLoader(t.getClassName(), out).verify();
            } catch (Throwable e) {
                fail("verificacao de " + t.getClassName() + ": " + e);
            }
        }
    }

    /**
     * Cada chamada Java -> Lua tem de ser medida UMA vez: nenhum metodo do LuaCaller que medimos
     * pode chamar outro que tambem medimos (senao calls e tempo saem dobrados). Le o bytecode real.
     */
    private static void checkLuaCallerNoDoubleCount() throws Exception {
        System.out.println("-- LuaCaller: sem contagem dupla --");
        String cn = "se.krka.kahlua.integration.LuaCaller";
        byte[] raw;
        try (InputStream in = ClassLoader.getSystemResourceAsStream(cn.replace('.', '/') + ".class")) {
            raw = in.readAllBytes();
        }
        net.bytebuddy.pool.TypePool pool = net.bytebuddy.pool.TypePool.Default.of(
                new net.bytebuddy.dynamic.ClassFileLocator.Compound(
                        net.bytebuddy.dynamic.ClassFileLocator.Simple.of(cn, raw),
                        net.bytebuddy.dynamic.ClassFileLocator.ForClassLoader.ofSystemLoader()));
        net.bytebuddy.description.type.TypeDescription td = pool.describe(cn).resolve();
        java.util.Set<String> measured = new java.util.HashSet<>();
        for (net.bytebuddy.description.method.MethodDescription.InDefinedShape m : td.getDeclaredMethods()) {
            if (Patches.luaEntryMatcher().matches(m)) {
                measured.add(m.getInternalName() + m.getDescriptor());
            }
        }
        expect(measured.size() >= 10, "metodos medidos no LuaCaller: " + measured.size());
        java.util.List<String> nested = new java.util.ArrayList<>();
        new net.bytebuddy.jar.asm.ClassReader(raw).accept(new net.bytebuddy.jar.asm.ClassVisitor(net.bytebuddy.jar.asm.Opcodes.ASM9) {
            @Override
            public net.bytebuddy.jar.asm.MethodVisitor visitMethod(
                    int access, String name, String desc, String sig, String[] exc) {
                if (!measured.contains(name + desc)) {
                    return null;
                }
                return new net.bytebuddy.jar.asm.MethodVisitor(net.bytebuddy.jar.asm.Opcodes.ASM9) {
                    @Override
                    public void visitMethodInsn(int op, String owner, String n, String d, boolean itf) {
                        if (owner.equals("se/krka/kahlua/integration/LuaCaller") && measured.contains(n + d)) {
                            nested.add(name + " -> " + n);
                        }
                    }
                };
            }
        }, 0);
        expect(nested.isEmpty(), "nenhum metodo medido chama outro medido " + nested);
    }

    /** Patches do proprio Storm nas MESMAS classes (no servidor eles entram antes dos nossos). */
    private static final String[] STORM_SAME_TARGET = {
        "io.pzstorm.storm.patch.fixes.AnimalHeldAdoptPatch",
        "io.pzstorm.storm.patch.fixes.GameServerStartPMChatPatch",
        "io.pzstorm.storm.patch.networking.GameServerConnectionCapPatch",
        "io.pzstorm.storm.patch.networking.GameServerLockFpsPatch",
        "io.pzstorm.storm.patch.networking.GameServerPlayerConnectionEventsPatch",
        "io.pzstorm.storm.patch.networking.GameServerStalledConnectionReapPatch",
        "io.pzstorm.storm.patch.networking.GameServerTickRatePatch",
        "io.pzstorm.storm.patch.networking.ReceiveSandboxOptionsPatch",
        "io.pzstorm.storm.patch.networking.ServerQueryPatch",
        "io.pzstorm.storm.patch.performance.EventTriggerFastPathPatch",
        "io.pzstorm.storm.patch.performance.GameServerNetDataPatch",
        "io.pzstorm.storm.patch.performance.MainLoopDrainCapPatch",
        "io.pzstorm.storm.patch.performance.SendWorldMapPlayerPositionPatch",
        "io.pzstorm.storm.patch.performance.ServerTickPatch",
        "io.pzstorm.storm.patch.performance.StatisticManagerUpdatePatch",
    };

    private static void checkChainedWithStorm() throws Exception {
        System.out.println("-- encadeado com os patches do Storm --");
        java.util.Map<String, List<StormClassTransformer>> storm = new java.util.LinkedHashMap<>();
        for (String cn : STORM_SAME_TARGET) {
            try {
                StormClassTransformer st =
                        (StormClassTransformer) Class.forName(cn).getDeclaredConstructor().newInstance();
                storm.computeIfAbsent(st.getClassName(), k -> new java.util.ArrayList<>()).add(st);
            } catch (ClassNotFoundException e) {
                System.out.println("  (nao existe no Storm instalado) " + cn);
            } catch (Throwable e) {
                System.out.println("  (nao instanciou fora do jogo) " + cn + ": " + e);
            }
        }
        for (StormClassTransformer ours : Patches.all()) {
            List<StormClassTransformer> before = storm.getOrDefault(ours.getClassName(), List.of());
            if (before.isEmpty()) {
                continue;
            }
            byte[] b;
            try (InputStream in =
                    ClassLoader.getSystemResourceAsStream(ours.getClassName().replace('.', '/') + ".class")) {
                b = in.readAllBytes();
            }
            StringBuilder names = new StringBuilder();
            for (StormClassTransformer st : before) {
                try {
                    b = st.transform(b);
                    names.append(st.getClass().getSimpleName()).append(' ');
                } catch (Throwable e) {
                    System.out.println("  (Storm falhou fora do jogo) " + st.getClass().getSimpleName() + ": " + e);
                }
            }
            byte[] out = ours.transform(b);
            boolean ok = count(out, "rz/perfstorm/Probe") > 0;
            try {
                new IsolatedLoader(ours.getClassName(), out).verify();
            } catch (Throwable e) {
                ok = false;
                System.out.println("  FALHA verificacao: " + e);
            }
            System.out.printf("  %s %s depois de [%s]%n", ok ? "ok   " : "FALHA", ours.getClass().getSimpleName(), names.toString().trim());
            if (!ok) {
                fails++;
            }
        }
    }

    private static void checkStats() {
        Stats s = new Stats();
        for (int i = 0; i < 10; i++) {
            s.record("a", "modA", "f.lua:1", "", 1_000_000L);
        }
        s.record("b", "modB", "g.lua:2", "", 50_000_000L);
        List<Stats.Row> byWin = s.top(Stats.SORT_WINDOW, 5, 10, null);
        expect(byWin.size() == 2, "top tem 2 linhas");
        expect(byWin.get(0).e.key.equals("b"), "maior tempo primeiro");
        List<Stats.Row> byCnt = s.top(Stats.SORT_COUNT, 5, 10, null);
        expect(byCnt.get(0).e.key.equals("a"), "mais chamadas primeiro");
        expect(byCnt.get(0).winCnt == 10, "contagem 10");
        expect(s.all.window(5)[0] == 60_000_000L, "soma total");
        long[] h = s.all.history(Stats.Entry.HIST_VAL);
        expect(h.length == 60 && h[59] == 60_000_000L, "historico no ultimo segundo");
        expect(s.top(Stats.SORT_WINDOW, 5, 10, "a").size() == 1, "filtro por prefixo");
        s.clear();
        expect(s.size() == 0 && s.all.totalCnt() == 0, "clear zera");
    }

    private static void checkNames() {
        expect(
                LuaNames.shortPath(
                                "C:/steam/workshop/content/108600/1/mods/RankingZ/42/media/lua/server/RankingZ_Core.lua")
                        .equals("server/RankingZ_Core.lua"),
                "shortPath workshop");
        expect(
                LuaNames.guessMod("C:/steam/workshop/content/108600/1/mods/RankingZ/42/media/lua/server/x.lua")
                        .equals("RankingZ"),
                "guessMod workshop");
        expect(
                LuaNames.guessMod("C:/Games/ProjectZomboid/media/lua/client/ISUI/ISPanel.lua").equals("vanilla"),
                "guessMod vanilla");
        String[] nil = LuaNames.describe(null);
        expect(nil.length == 3, "describe(null)");
        String[] j = LuaNames.describe(new Object());
        expect(j[1].equals("java"), "describe(java)");
    }

    // ------------------------------------------------------------------------------------------

    private static int count(byte[] data, String needle) {
        String s = new String(data, StandardCharsets.ISO_8859_1);
        int n = 0;
        int i = 0;
        while ((i = s.indexOf(needle, i)) >= 0) {
            n++;
            i += needle.length();
        }
        return n;
    }

    private static void expect(boolean cond, String what) {
        System.out.println((cond ? "  ok   " : "  FALHA ") + what);
        if (!cond) {
            fails++;
        }
    }

    private static void fail(String what) {
        System.out.println("  FALHA " + what);
        fails++;
    }

    /** Define so a classe transformada; o resto vem do classpath normal. */
    private static final class IsolatedLoader extends ClassLoader {
        private final String name;
        private final byte[] bytes;

        IsolatedLoader(String name, byte[] bytes) {
            super(ClassLoader.getSystemClassLoader());
            this.name = name;
            this.bytes = bytes;
        }

        @Override
        protected Class<?> loadClass(String n, boolean resolve) throws ClassNotFoundException {
            if (n.equals(name)) {
                synchronized (getClassLoadingLock(n)) {
                    Class<?> c = findLoadedClass(n);
                    if (c == null) {
                        c = defineClass(n, bytes, 0, bytes.length);
                    }
                    return c;
                }
            }
            return super.loadClass(n, resolve);
        }

        /**
         * Linka a classe (o verificador da JVM roda na linkagem, antes do {@code <clinit>}). Erro
         * de bytecode = VerifyError/ClassFormatError; qualquer outra falha vem do {@code <clinit>}
         * do jogo rodando fora do jogo e e ignorada.
         */
        void verify() throws Throwable {
            Class<?> c = loadClass(name, false);
            try {
                Class.forName(c.getName(), true, this);
            } catch (VerifyError | ClassFormatError e) {
                throw e;
            } catch (Throwable ignored) {
                // <clinit> fora do jogo
            }
        }
    }
}
