package rz.perfstorm;

import java.lang.reflect.Field;
import java.nio.ByteBuffer;
import zombie.core.network.ByteBufferReader;

/**
 * Estado central. As advices (inlinadas nas classes do jogo) so chamam metodos estaticos daqui.
 *
 * <p>Custo zero quando ninguem esta olhando: a medicao so liga quando um admin pede dados e desliga
 * sozinha {@link #TIMEOUT_MS} depois do ultimo pedido. O tempo do tick e sempre medido (1 registro
 * por tick).
 */
public final class Probe {

    public static final String MODULE = "RZPerfStorm";
    public static final long TIMEOUT_MS = 6000L;

    /** Lido em toda chamada Lua: precisa ser so um volatile. */
    public static volatile boolean on = false;

    private static volatile long activeUntilMs = 0L;
    private static volatile long onSinceMs = 0L;

    public static final Stats LUA = new Stats();
    public static final Stats LGS = new Stats();
    public static final Stats CMD = new Stats();
    public static final Stats MODDATA = new Stats();

    /** Duracao de cada tick (ms). Sempre ligado. */
    public static final Stats.Entry TICK = new Stats().get("tick", "", "", "");

    /** Profundidade dentro de um carregamento de quadrado (Lua so roda na thread principal). */
    private static int lgsDepth = 0;

    private static final long START_MS = System.currentTimeMillis();

    private Probe() {}

    // ------------------------------------------------------------------------------------------
    // Liga/desliga

    /** Chamado a cada pedido de um admin. Ligar de novo zera os totais. */
    public static void touch() {
        long now = System.currentTimeMillis();
        activeUntilMs = now + TIMEOUT_MS;
        if (!on) {
            resetAll();
            onSinceMs = now;
            on = true;
        }
    }

    public static void resetAll() {
        LUA.clear();
        LGS.clear();
        CMD.clear();
        MODDATA.clear();
        onSinceMs = System.currentTimeMillis();
    }

    public static long onSinceMs() {
        return onSinceMs;
    }

    public static long uptimeMs() {
        return System.currentTimeMillis() - START_MS;
    }

    // ------------------------------------------------------------------------------------------
    // Tick (StatisticManager.update(long), uma vez por passo do loop do servidor)

    public static void onTick(long tickMs) {
        TICK.add(Math.max(0L, tickMs));
        if (on && System.currentTimeMillis() > activeUntilMs) {
            on = false;
            lgsDepth = 0;
        }
    }

    // ------------------------------------------------------------------------------------------
    // Lua

    public static void lua(Object fun, long ns) {
        try {
            String[] d = LuaNames.describe(fun);
            LUA.record(d[0], d[1], d[2], "", ns);
            if (lgsDepth > 0) {
                LGS.record("cb|" + d[0], d[1], d[2], "", ns);
            }
        } catch (Throwable ignored) {
            // medicao nunca pode derrubar o jogo
        }
    }

    // ------------------------------------------------------------------------------------------
    // LoadGridSquare

    public static final String LGS_EVENT = "ev|LoadGridsquare";
    public static final String LGS_MAPOBJ = "ev|MapObjects.loadGridSquare";

    public static void lgsEnter() {
        lgsDepth++;
    }

    public static void lgsExit(String key, long ns) {
        if (lgsDepth > 0) {
            lgsDepth--;
        }
        try {
            String label = LGS_EVENT.equals(key) ? "Evento LoadGridsquare" : "MapObjects.loadGridSquare";
            LGS.record(key, "(total)", label, "", ns);
        } catch (Throwable ignored) {
        }
    }

    // ------------------------------------------------------------------------------------------
    // Comandos cliente <-> servidor (sendClientCommand / sendServerCommand)

    private static final Field CONN_BB = findConnBb();

    private static Field findConnBb() {
        try {
            Field f = Class.forName("zombie.core.raknet.UdpConnection").getDeclaredField("bb");
            f.setAccessible(true);
            return f;
        } catch (Throwable t) {
            return null;
        }
    }

    /** Pacote ClientCommand recebido: [byte playerIndex][utf module][utf command][tabela...]. */
    public static void cmdRx(ByteBufferReader reader) {
        if (reader == null || reader.bb == null) {
            return;
        }
        try {
            ByteBuffer dup = reader.bb.duplicate();
            int bytes = dup.remaining();
            if (bytes < 5) {
                return;
            }
            ByteBufferReader r = new ByteBufferReader(dup);
            r.getByte();
            String module = r.getUTF();
            String command = r.getUTF();
            if (MODULE.equals(module)) {
                return;
            }
            cmd("rx", module, command, bytes);
        } catch (Throwable ignored) {
        }
    }

    /** sendServerCommand(module, command, args, connection) ja enviado. */
    public static void cmdTx(String module, String command, Object connection) {
        if (MODULE.equals(module)) {
            return;
        }
        int bytes = 0;
        try {
            if (CONN_BB != null && connection != null) {
                ByteBuffer bb = (ByteBuffer) CONN_BB.get(connection);
                if (bb != null) {
                    bytes = bb.limit();
                }
            }
        } catch (Throwable ignored) {
        }
        cmd("tx", module, command, bytes);
    }

    private static void cmd(String dir, String module, String command, int bytes) {
        String m = (module == null || module.isEmpty()) ? "?" : module;
        String c = (command == null || command.isEmpty()) ? "?" : command;
        CMD.record(dir + "|" + m + "|" + c, m, c, dir, Math.max(0, bytes));
    }

    // ------------------------------------------------------------------------------------------
    // Global ModData (GlobalModDataPacket.write / parse)

    public static void modData(String dir, String tag, int bytes) {
        String t = (tag == null || tag.isEmpty()) ? "?" : tag;
        try {
            MODDATA.record(dir + "|" + t, t, "", dir, Math.max(0, bytes));
        } catch (Throwable ignored) {
        }
    }
}
