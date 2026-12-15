package rz.perfstorm;

import java.util.concurrent.ConcurrentHashMap;
import se.krka.kahlua.vm.ChunkOrigin;
import se.krka.kahlua.vm.LuaClosure;
import se.krka.kahlua.vm.Prototype;

/**
 * Da a uma funcao Lua um nome estavel: {chave, mod, arquivo:linha}.
 *
 * <p>O mod vem do proprio jogo ({@code Prototype.origin.modId()}, preenchido por {@code
 * ZomboidFileSystem.getModIdForFile}); sem mod = arquivo do jogo ("vanilla"). O cache e por
 * {@link Prototype}, que e compartilhado por todas as closures da mesma funcao.
 */
public final class LuaNames {

    private static final ConcurrentHashMap<Prototype, String[]> CACHE = new ConcurrentHashMap<>();
    private static final ConcurrentHashMap<Class<?>, String[]> JAVA = new ConcurrentHashMap<>();
    private static final String[] NULL_FN = {"(nil)", "?", "(funcao nula)"};

    private LuaNames() {}

    public static String[] describe(Object fun) {
        if (fun instanceof LuaClosure closure && closure.prototype != null) {
            Prototype p = closure.prototype;
            String[] d = CACHE.get(p);
            if (d == null) {
                d = build(p);
                if (CACHE.size() < 50_000) {
                    CACHE.put(p, d);
                }
            }
            return d;
        }
        if (fun == null) {
            return NULL_FN;
        }
        return JAVA.computeIfAbsent(
                fun.getClass(),
                c -> new String[] {"java|" + c.getName(), "java", c.getSimpleName()});
    }

    private static String[] build(Prototype p) {
        String mod = null;
        String file = null;
        ChunkOrigin o = p.origin;
        if (o != null) {
            mod = o.modId();
            String f1 = o.filename();
            String f2 = o.file();
            file = longest(f1, f2);
        }
        if (file == null || file.isEmpty()) {
            file = p.name;
        }
        int line = (p.lines != null && p.lines.length > 0) ? p.lines[0] : 0;
        String path = shortPath(file);
        if (mod == null || mod.isEmpty()) {
            mod = guessMod(file);
        }
        String where = path + ":" + line;
        return new String[] {mod + "|" + where, mod, where};
    }

    private static String longest(String a, String b) {
        if (a == null) {
            return b;
        }
        if (b == null) {
            return a;
        }
        return a.length() >= b.length() ? a : b;
    }

    /** Corta tudo ate "media/lua/" (ex.: server/RankingZ/Core.lua). */
    static String shortPath(String file) {
        if (file == null) {
            return "?";
        }
        String n = file.replace('\\', '/');
        int i = n.lastIndexOf("/media/lua/");
        if (i >= 0) {
            return n.substring(i + "/media/lua/".length());
        }
        if (n.startsWith("media/lua/")) {
            return n.substring("media/lua/".length());
        }
        int slash = n.lastIndexOf('/');
        if (slash > 0) {
            int prev = n.lastIndexOf('/', slash - 1);
            return n.substring(prev + 1);
        }
        return n;
    }

    /** Sem modId: pasta depois de "/mods/" (mod local/workshop) ou "vanilla". */
    static String guessMod(String file) {
        if (file == null) {
            return "?";
        }
        String n = file.replace('\\', '/');
        int lua = n.lastIndexOf("/media/lua/");
        int mods = lua > 0 ? n.lastIndexOf("/mods/", lua) : n.lastIndexOf("/mods/");
        if (mods >= 0) {
            int start = mods + "/mods/".length();
            int end = n.indexOf('/', start);
            if (end > start) {
                return n.substring(start, end);
            }
        }
        return "vanilla";
    }
}
