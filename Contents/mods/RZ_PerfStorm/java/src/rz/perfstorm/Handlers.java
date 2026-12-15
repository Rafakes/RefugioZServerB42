package rz.perfstorm;

import io.pzstorm.storm.event.core.OnClientCommand;
import java.util.List;
import java.util.concurrent.ConcurrentHashMap;
import se.krka.kahlua.vm.KahluaTable;
import zombie.Lua.LuaManager;
import zombie.characters.Capability;
import zombie.characters.IsoPlayer;
import zombie.characters.Role;
import zombie.iso.IsoWorld;
import zombie.network.GameServer;
import zombie.network.ServerMap;

/**
 * Responde os pedidos do painel de admin. Cada pedido liga a medicao por mais {@link
 * Probe#TIMEOUT_MS} e devolve so a aba pedida (tabela pequena, ate {@link #MAX_TOP} linhas).
 *
 * <p>Resposta: sendServerCommand(player, "RZPerfStorm", "res", { tab, on, since, win, sort, hist,
 * rows, ... }). Tempos em milissegundos, tamanhos em bytes.
 */
public final class Handlers {

    static final int MAX_TOP = 30;
    private static final long MIN_INTERVAL_MS = 250L;
    private static final ConcurrentHashMap<String, Long> LAST_REQ = new ConcurrentHashMap<>();

    private Handlers() {}

    @OnClientCommand
    public static void onReq(ReqCommand ev) {
        IsoPlayer player = ev.getPlayer();
        if (player == null || !allowed(player)) {
            return;
        }
        String who = String.valueOf(player.getUsername());
        long now = System.currentTimeMillis();
        Long last = LAST_REQ.get(who);
        if (last != null && now - last < MIN_INTERVAL_MS) {
            return;
        }
        LAST_REQ.put(who, now);

        Probe.touch();
        if (Boolean.TRUE.equals(ev.rawget("reset"))) {
            Probe.resetAll();
        }

        String tab = str(ev.rawget("tab"), "lua");
        int sort = clamp(num(ev.rawget("sort"), Stats.SORT_WINDOW), 1, 3);
        int win = clamp(num(ev.rawget("win"), 10), 1, Stats.SLOTS);
        int top = clamp(num(ev.rawget("top"), 20), 1, MAX_TOP);

        KahluaTable out = table();
        out.rawset("tab", tab);
        out.rawset("on", Boolean.TRUE);
        out.rawset("since", d(now - Probe.onSinceMs()));
        out.rawset("win", d(win));
        out.rawset("sort", d(sort));
        try {
            switch (tab) {
                case "cmd" -> fillBytes(out, Probe.CMD, sort, win, top, true);
                case "moddata" -> fillBytes(out, Probe.MODDATA, sort, win, top, false);
                case "lgs" -> fillLgs(out, sort, win, top);
                case "world" -> fillWorld(out, win);
                default -> fillLua(out, Probe.LUA, sort, win, top, null);
            }
        } catch (Throwable t) {
            out.rawset("error", String.valueOf(t));
        }
        GameServer.sendServerCommand(player, Probe.MODULE, "res", out);
    }

    static boolean allowed(IsoPlayer player) {
        try {
            Role role = player.getRole();
            return role != null && role.hasCapability(Capability.GetStatistic);
        } catch (Throwable t) {
            return false;
        }
    }

    // ------------------------------------------------------------------------------------------

    private static void fillLua(
            KahluaTable out, Stats stats, int sort, int win, int top, String prefix) {
        long[] w = stats.all.window(win);
        out.rawset("winMs", ms(w[0]));
        out.rawset("winN", d(w[1]));
        out.rawset("keys", d(stats.size()));
        out.rawset("hist", histMs(stats.all.history(Stats.Entry.HIST_VAL)));
        out.rawset("rows", luaRows(stats.top(sort, win, top, prefix)));
    }

    private static KahluaTable luaRows(List<Stats.Row> rows) {
        KahluaTable list = table();
        int i = 1;
        for (Stats.Row r : rows) {
            KahluaTable row = table();
            row.rawset("mod", r.e.a);
            row.rawset("where", r.e.b);
            row.rawset("v", ms(r.winVal));
            row.rawset("n", d(r.winCnt));
            row.rawset("m", ms(r.winMax));
            row.rawset("t", ms(r.e.totalVal()));
            row.rawset("tn", d(r.e.totalCnt()));
            list.rawset(i++, row);
        }
        return list;
    }

    private static void fillLgs(KahluaTable out, int sort, int win, int top) {
        fillLua(out, Probe.LGS, sort, win, top, "cb|");
        // "all" da LGS mistura eventos e callbacks; o cabecalho usa so os eventos
        Stats.Entry ev = Probe.LGS.get(Probe.LGS_EVENT, "(total)", "Evento LoadGridsquare", "");
        Stats.Entry mo = Probe.LGS.get(Probe.LGS_MAPOBJ, "(total)", "MapObjects.loadGridSquare", "");
        long[] we = ev.window(win);
        long[] wm = mo.window(win);
        out.rawset("evMs", ms(we[0]));
        out.rawset("evN", d(we[1]));
        out.rawset("evMax", ms(we[2]));
        out.rawset("moMs", ms(wm[0]));
        out.rawset("moN", d(wm[1]));
        out.rawset("moMax", ms(wm[2]));
        out.rawset("hist", histMs(ev.history(Stats.Entry.HIST_VAL)));
    }

    private static void fillBytes(
            KahluaTable out, Stats stats, int sort, int win, int top, boolean isCmd) {
        long[] w = stats.all.window(win);
        out.rawset("winB", d(w[0]));
        out.rawset("winN", d(w[1]));
        out.rawset("keys", d(stats.size()));
        long[] h = stats.all.history(Stats.Entry.HIST_VAL);
        KahluaTable hist = table();
        for (int i = 0; i < h.length; i++) {
            hist.rawset(i + 1, d(h[i]));
        }
        out.rawset("hist", hist);
        KahluaTable list = table();
        int i = 1;
        for (Stats.Row r : stats.top(sort, win, top, null)) {
            KahluaTable row = table();
            row.rawset("name", r.e.a);
            row.rawset("sub", r.e.b);
            row.rawset("dir", r.e.c);
            row.rawset("v", d(r.winVal));
            row.rawset("n", d(r.winCnt));
            row.rawset("m", d(r.winMax));
            row.rawset("t", d(r.e.totalVal()));
            row.rawset("tn", d(r.e.totalCnt()));
            list.rawset(i++, row);
        }
        out.rawset("rows", list);
        out.rawset("isCmd", isCmd ? Boolean.TRUE : Boolean.FALSE);
    }

    private static void fillWorld(KahluaTable out, int win) {
        long[] t = Probe.TICK.window(win);
        double ticks = t[1];
        out.rawset("tps", d(ticks / win));
        out.rawset("tickAvg", d(ticks > 0 ? (double) t[0] / ticks : 0.0));
        out.rawset("tickMax", d(t[2]));
        // Meta de ticks por segundo: 10 no vanilla; o Storm troca pelo Storm.ServerFps.
        int target = 10;
        try {
            target = zombie.core.PerformanceSettings.getLockFPS();
        } catch (Throwable ignored) {
        }
        out.rawset("tpsTarget", d(target > 0 ? target : 10));
        KahluaTable hist = table();
        long[] h = Probe.TICK.history(Stats.Entry.HIST_CNT);
        long[] hm = Probe.TICK.history(Stats.Entry.HIST_MAX);
        KahluaTable histMax = table();
        for (int i = 0; i < h.length; i++) {
            hist.rawset(i + 1, d(h[i]));
            histMax.rawset(i + 1, d(hm[i]));
        }
        out.rawset("hist", hist);
        out.rawset("histMax", histMax);

        Runtime rt = Runtime.getRuntime();
        double mb = 1024.0 * 1024.0;
        out.rawset("memUsed", d((rt.totalMemory() - rt.freeMemory()) / mb));
        out.rawset("memTotal", d(rt.totalMemory() / mb));
        out.rawset("memMax", d(rt.maxMemory() / mb));
        out.rawset("uptime", d(Probe.uptimeMs() / 1000.0));

        try {
            out.rawset("players", d(GameServer.getPlayerCount()));
        } catch (Throwable ignored) {
        }
        try {
            if (IsoWorld.instance != null && IsoWorld.instance.currentCell != null) {
                out.rawset("zombies", d(IsoWorld.instance.currentCell.getZombieList().size()));
            }
        } catch (Throwable ignored) {
        }
        try {
            if (ServerMap.instance != null && ServerMap.instance.loadedCells != null) {
                out.rawset("cells", d(ServerMap.instance.loadedCells.size()));
            }
        } catch (Throwable ignored) {
        }
        long[] lw = Probe.LUA.all.window(win);
        out.rawset("luaMsPerSec", d(lw[0] / 1e6 / win));
        long[] cw = Probe.CMD.all.window(win);
        out.rawset("cmdBytesPerSec", d((double) cw[0] / win));
        out.rawset("cmdPerSec", d((double) cw[1] / win));
    }

    // ------------------------------------------------------------------------------------------

    private static KahluaTable histMs(long[] ns) {
        KahluaTable t = table();
        for (int i = 0; i < ns.length; i++) {
            t.rawset(i + 1, ms(ns[i]));
        }
        return t;
    }

    private static KahluaTable table() {
        return LuaManager.platform.newTable();
    }

    private static Double d(double v) {
        return v;
    }

    /** ns -> ms com 3 casas. */
    private static Double ms(long ns) {
        return Math.round(ns / 1000.0) / 1000.0;
    }

    private static String str(Object o, String def) {
        return o instanceof String s && !s.isEmpty() ? s : def;
    }

    private static int num(Object o, int def) {
        return o instanceof Double v ? v.intValue() : def;
    }

    private static int clamp(int v, int lo, int hi) {
        return Math.max(lo, Math.min(hi, v));
    }
}
