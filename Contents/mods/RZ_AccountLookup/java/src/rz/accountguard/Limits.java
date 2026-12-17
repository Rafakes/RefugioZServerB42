package rz.accountguard;

import java.io.BufferedReader;
import java.io.BufferedWriter;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.Map;
import java.util.TreeMap;
import zombie.ZomboidFileSystem;
import zombie.network.GameServer;

/**
 * SteamIDs liberados para mais de uma conta de jogador (padrao: 1). Arquivo texto "steamid=limite"
 * em Zomboid/Lua/RZ_AccountLimits_&lt;servidor&gt;.txt, editado pelo painel "Contas por SteamID".
 */
public final class Limits {

    static final int DEFAULT = 1;
    static final int MAX = 8;

    private static Map<String, Integer> cache;

    private Limits() {}

    public static synchronized int get(String steamid) {
        Integer v = load().get(steamid);
        return v == null ? DEFAULT : v;
    }

    public static synchronized Map<String, Integer> all() {
        return new TreeMap<>(load());
    }

    /** limite &lt;= 1 tira a liberacao. */
    public static synchronized void set(String steamid, int limit) {
        Map<String, Integer> m = load();
        if (limit <= DEFAULT) {
            m.remove(steamid);
        } else {
            m.put(steamid, Math.min(limit, MAX));
        }
        save(m);
    }

    /** So para o teste offline. */
    static File fileOverride;

    static synchronized void reset() {
        cache = null;
    }

    private static File file() {
        if (fileOverride != null) {
            return fileOverride;
        }
        String server = GameServer.serverName == null ? "servertest" : GameServer.serverName;
        return new File(
                ZomboidFileSystem.instance.getCacheDir()
                        + File.separator + "Lua" + File.separator
                        + "RZ_AccountLimits_" + server + ".txt");
    }

    private static Map<String, Integer> load() {
        if (cache != null) {
            return cache;
        }
        Map<String, Integer> m = new TreeMap<>();
        File f = file();
        if (f.isFile()) {
            try (BufferedReader in = Files.newBufferedReader(f.toPath(), StandardCharsets.UTF_8)) {
                String line;
                while ((line = in.readLine()) != null) {
                    line = line.trim();
                    int eq = line.indexOf('=');
                    if (line.isEmpty() || line.startsWith("#") || eq <= 0) {
                        continue;
                    }
                    String sid = line.substring(0, eq).trim();
                    try {
                        int n = Integer.parseInt(line.substring(eq + 1).trim());
                        if (isSteamId(sid) && n > DEFAULT) {
                            m.put(sid, Math.min(n, MAX));
                        }
                    } catch (NumberFormatException ignored) {
                        // linha invalida: ignora
                    }
                }
            } catch (Exception e) {
                Guard.log("nao consegui ler " + f + ": " + e);
            }
        }
        cache = m;
        return m;
    }

    private static void save(Map<String, Integer> m) {
        File f = file();
        try {
            f.getParentFile().mkdirs();
            File tmp = new File(f.getPath() + ".tmp");
            try (BufferedWriter out = Files.newBufferedWriter(tmp.toPath(), StandardCharsets.UTF_8)) {
                out.write("# RZ_AccountLookup: SteamID=contas de jogador permitidas (padrao 1)\n");
                for (Map.Entry<String, Integer> e : m.entrySet()) {
                    out.write(e.getKey() + "=" + e.getValue() + "\n");
                }
            }
            Files.move(tmp.toPath(), f.toPath(), StandardCopyOption.REPLACE_EXISTING);
        } catch (Exception e) {
            Guard.log("nao consegui gravar " + f + ": " + e);
        }
    }

    static boolean isSteamId(String s) {
        if (s == null || s.length() < 5 || s.length() > 20) {
            return false;
        }
        for (int i = 0; i < s.length(); i++) {
            if (!Character.isDigit(s.charAt(i))) {
                return false;
            }
        }
        return true;
    }
}
