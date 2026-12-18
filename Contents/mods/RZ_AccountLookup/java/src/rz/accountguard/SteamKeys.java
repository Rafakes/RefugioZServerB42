package rz.accountguard;

import io.pzstorm.storm.event.core.SubscribeEvent;
import io.pzstorm.storm.event.zomboid.OnLuaManagerInitEvent;
import io.pzstorm.storm.util.StormEnv;
import java.io.BufferedReader;
import java.io.BufferedWriter;
import java.io.File;
import java.lang.reflect.Field;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaUtil;
import se.krka.kahlua.vm.LuaCallFrame;
import zombie.ZomboidFileSystem;
import zombie.characters.IsoPlayer;
import zombie.core.Core;
import zombie.network.GameServer;
import zombie.network.ServerWorldDatabase;

/**
 * Chave de conta por SteamID sem colisao, para os mods Lua.
 *
 * <p>No Lua, {@code player:getSteamID()} chega como double e perde os ultimos digitos: os mods
 * (Survivor Shop, TheSurvivalTriade, RankingZ...) gravam chaves como {@code
 * steam:7.656119815514189E16}, e dois SteamIDs vizinhos caem na mesma chave (mesmo saldo,
 * mesmo progresso).
 *
 * <p>Este arquivo registra no Lua do servidor {@code RZ_SteamIdForKey(player)}. Ela devolve o
 * texto que vai depois de {@code steam:}:
 *
 * <ul>
 *   <li>o mesmo texto com perda que o Lua ja gera ({@link KahluaUtil#numberToString}), quando a
 *       chave e desse SteamID: nenhuma chave existente muda;
 *   <li>o SteamID exato, quando a chave com perda ja pertence a OUTRO SteamID.
 * </ul>
 *
 * <p>O dono de cada chave com perda e o SteamID da conta mais antiga (menor id) na whitelist
 * deste mundo, lido uma vez do banco do servidor e gravado em
 * Zomboid/Lua/RZ_SteamKeyOwners_&lt;servidor&gt;.txt ({@code chave=steamid}). O arquivo vence o
 * banco: apagar uma conta nao passa a chave para outra pessoa.
 */
public final class SteamKeys {

    static final String LUA_FUNCTION = "RZ_SteamIdForKey";

    private static Map<String, String> owners;
    private static boolean seededFromDb;
    private static final Set<String> loggedCollisions = new HashSet<>();

    /** So para o teste offline. */
    static File fileOverride;
    static Connection connOverride;
    static String worldOverride;

    private SteamKeys() {}

    // ------------------------------------------------------------------ Lua

    @SubscribeEvent
    public static void onLuaInit(OnLuaManagerInitEvent event) {
        if (!StormEnv.isStormServer()) {
            return;
        }
        try {
            zombie.Lua.LuaManager.env.rawset(LUA_FUNCTION, new KeyFunction());
            Guard.log(LUA_FUNCTION + " registrada no Lua do servidor");
        } catch (Throwable t) {
            Guard.log("nao consegui registrar " + LUA_FUNCTION + ": " + t);
        }
    }

    static final class KeyFunction implements JavaFunction {
        @Override
        public int call(LuaCallFrame frame, int nArguments) {
            if (nArguments < 1) {
                return frame.pushNil();
            }
            Object o = frame.get(0);
            if (!(o instanceof IsoPlayer p)) {
                return frame.pushNil();
            }
            try {
                String part = keyPart(p.getSteamID(), p.getUsername());
                return part == null ? frame.pushNil() : frame.push(part);
            } catch (Throwable t) {
                Guard.log("erro em " + LUA_FUNCTION + "(" + p.getUsername() + "): " + t);
                return frame.pushNil();
            }
        }
    }

    // ------------------------------------------------------------------ regra

    /** O mesmo texto que {@code tostring(player:getSteamID())} da no Lua. */
    static String lossy(long steamId) {
        return KahluaUtil.numberToString((double) steamId);
    }

    /** Os mesmos digitos que a whitelist grava (SteamUtils.convertSteamIDToString). */
    static String exact(long steamId) {
        return Long.toUnsignedString(steamId);
    }

    /** Parte da chave depois de "steam:", ou null sem SteamID. */
    static synchronized String keyPart(long steamId, String username) {
        if (steamId == 0L) {
            return null;
        }
        String l = lossy(steamId);
        String x = exact(steamId);
        Map<String, String> m = load();
        seedFromDb(m);
        String owner = m.get(l);
        if (owner == null) {
            m.put(l, x);
            save(m);
            return l;
        }
        if (owner.equals(x)) {
            return l;
        }
        if (loggedCollisions.add(x)) {
            Guard.log("SteamID " + x + " (" + username + ") colide com " + owner
                    + " na chave steam:" + l + "; usando a chave exata steam:" + x);
        }
        return x;
    }

    // ------------------------------------------------------------------ dados

    private static void seedFromDb(Map<String, String> m) {
        if (seededFromDb) {
            return;
        }
        Connection conn = connection();
        if (conn == null) {
            return; // banco ainda nao abriu: tenta de novo na proxima chamada
        }
        int added = 0;
        int collisions = 0;
        String world = worldOverride != null ? worldOverride : Core.gameSaveWorld();
        try (PreparedStatement st = conn.prepareStatement(
                "SELECT username, steamid FROM whitelist WHERE world = ? AND steamid IS NOT NULL ORDER BY id")) {
            st.setString(1, world);
            try (ResultSet rs = st.executeQuery()) {
                while (rs.next()) {
                    String sid = rs.getString("steamid");
                    if (!Limits.isSteamId(sid)) {
                        continue;
                    }
                    long v;
                    try {
                        v = Long.parseUnsignedLong(sid);
                    } catch (NumberFormatException e) {
                        continue;
                    }
                    String l = lossy(v);
                    String owner = m.get(l);
                    if (owner == null) {
                        m.put(l, sid);
                        added++;
                    } else if (!owner.equals(sid)) {
                        collisions++;
                        Guard.log("colisao ja existente na chave steam:" + l + ": dono " + owner
                                + ", tambem " + sid + " (" + rs.getString("username") + ")");
                    }
                }
            }
            seededFromDb = true;
            if (added > 0) {
                save(m);
            }
            Guard.log("donos de chave SteamID: " + m.size() + " (" + added + " novos do banco, "
                    + collisions + " colisoes)");
        } catch (Exception e) {
            Guard.log("nao consegui ler a whitelist para as chaves SteamID: " + e);
        }
    }

    private static Connection connection() {
        if (connOverride != null) {
            return connOverride;
        }
        try {
            ServerWorldDatabase db = ServerWorldDatabase.instance;
            if (db == null) {
                return null;
            }
            Field f = ServerWorldDatabase.class.getDeclaredField("conn");
            f.setAccessible(true);
            return (Connection) f.get(db);
        } catch (Throwable t) {
            return null;
        }
    }

    static synchronized void reset() {
        owners = null;
        seededFromDb = false;
        loggedCollisions.clear();
    }

    private static File file() {
        if (fileOverride != null) {
            return fileOverride;
        }
        String server = GameServer.serverName == null ? "servertest" : GameServer.serverName;
        return new File(
                ZomboidFileSystem.instance.getCacheDir()
                        + File.separator + "Lua" + File.separator
                        + "RZ_SteamKeyOwners_" + server + ".txt");
    }

    private static Map<String, String> load() {
        if (owners != null) {
            return owners;
        }
        Map<String, String> m = new TreeMap<>();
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
                    String sid = line.substring(eq + 1).trim();
                    if (Limits.isSteamId(sid)) {
                        m.put(line.substring(0, eq).trim(), sid);
                    }
                }
            } catch (Exception e) {
                Guard.log("nao consegui ler " + f + ": " + e);
            }
        }
        owners = m;
        return m;
    }

    private static void save(Map<String, String> m) {
        File f = file();
        try {
            f.getParentFile().mkdirs();
            File tmp = new File(f.getPath() + ".tmp");
            try (BufferedWriter out = Files.newBufferedWriter(tmp.toPath(), StandardCharsets.UTF_8)) {
                out.write("# RZ_AccountLookup: chave SteamID com perda (como o Lua grava)=SteamID dono\n");
                for (Map.Entry<String, String> e : m.entrySet()) {
                    out.write(e.getKey() + "=" + e.getValue() + "\n");
                }
            }
            Files.move(tmp.toPath(), f.toPath(), StandardCopyOption.REPLACE_EXISTING);
        } catch (Exception e) {
            Guard.log("nao consegui gravar " + f + ": " + e);
        }
    }
}
