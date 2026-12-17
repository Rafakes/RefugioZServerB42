package rz.accountguard;

import java.io.File;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.Statement;
import zombie.network.ServerWorldDatabase;

/**
 * Teste offline (sem servidor): aplica o {@link AuthPatch} nos bytes REAIS de ServerWorldDatabase,
 * carrega a classe com o verificador da JVM e roda as regras do {@link Guard} num SQLite em memoria
 * com a mesma tabela whitelist do jogo.
 *
 * <p>Rodar: python java/selfcheck.py
 */
public final class SelfCheck {

    private static final String WORLD = "servertest";
    private static final int ROLE_USER = 2;
    private static final int ROLE_ADMIN = 9;
    private static final String S1 = "76561198000000001";
    private static final String S2 = "76561198000000002";
    private static final String S3 = "76561198000000003";
    private static final String S4 = "76561198000000004";

    private static int fails = 0;
    private static ServerWorldDatabase db;

    public static void main(String[] args) throws Exception {
        checkTransformer();
        checkRules();
        if (fails > 0) {
            System.out.println("FALHOU: " + fails);
            System.exit(1);
        }
        System.out.println("OK");
    }

    private static void checkTransformer() throws Exception {
        AuthPatch t = new AuthPatch();
        byte[] raw;
        try (InputStream in =
                ClassLoader.getSystemResourceAsStream(t.getClassName().replace('.', '/') + ".class")) {
            raw = in.readAllBytes();
        }
        byte[] out = t.transform(raw);
        int before = count(raw, "rz/accountguard/Guard");
        int after = count(out, "rz/accountguard/Guard");
        check("advice entrou no authClient (" + raw.length + " -> " + out.length + " bytes)", before == 0 && after > 0);
        try {
            new IsolatedLoader(t.getClassName(), out).verify();
            check("classe transformada passa no verificador", true);
        } catch (Throwable e) {
            check("classe transformada passa no verificador: " + e, false);
        }

        // No servidor o Storm aplica o patch dele (banUser/banIp/banSteamID) antes do nosso.
        try {
            Object storm =
                    Class.forName("io.pzstorm.storm.patch.networking.ServerWorldDatabasePatch")
                            .getDeclaredConstructor()
                            .newInstance();
            byte[] b = ((io.pzstorm.storm.core.StormClassTransformer) storm).transform(raw);
            byte[] chained = t.transform(b);
            new IsolatedLoader(t.getClassName(), chained).verify();
            check("encadeado depois do patch do Storm", count(chained, "rz/accountguard/Guard") > 0);
        } catch (ClassNotFoundException e) {
            System.out.println("  (Storm instalado sem ServerWorldDatabasePatch)");
        } catch (Throwable e) {
            check("encadeado depois do patch do Storm: " + e, false);
        }
    }

    private static void checkRules() throws Exception {
        Guard.staffOverride = role -> role == ROLE_ADMIN;
        Guard.worldOverride = WORLD;
        File lim = File.createTempFile("rzlimits", ".txt");
        lim.delete();
        Limits.fileOverride = lim;
        Limits.reset();
        db = new ServerWorldDatabase();

        try (Connection c = DriverManager.getConnection("jdbc:sqlite::memory:")) {
            try (Statement st = c.createStatement()) {
                st.execute(
                        "CREATE TABLE [whitelist] ([id] INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,"
                                + "[world] TEXT DEFAULT '' NULL,[username] TEXT  NULL, [password] TEXT  NULL,"
                                + " [lastConnection] TEXT NULL, [role] INTEGER NOT NULL,"
                                + " [authType] INTEGER NULL DEFAULT 1, [googleKey] TEXT NULL,"
                                + " [steamid] TEXT NULL, [ownerid] TEXT NULL, [displayName] TEXT NULL)");
            }
            add(c, "Joao", ROLE_USER, 1, S1);
            add(c, "Chefe", ROLE_ADMIN, 1, S3);
            add(c, "Dois", ROLE_USER, 3, S2);
            add(c, "Velho", ROLE_USER, 1, null);

            // Senha esquecida
            var r = denied("InvalidUsernamePassword");
            Guard.apply(c, "joao", "nova", S1, r);
            check("senha errada + mesmo SteamID entra (nome em outra caixa)", r.authorized && r.dcReason == null);

            r = denied("InvalidUsernamePassword");
            Guard.apply(c, "Joao", "nova", S2, r);
            check("senha errada + outro SteamID continua barrado", !r.authorized);

            r = denied("InvalidUsernamePassword");
            Guard.apply(c, "Chefe", "nova", S3, r);
            check("conta da staff nunca entra sem senha", !r.authorized);

            r = denied("InvalidUsernamePassword");
            Guard.apply(c, "Joao", "", S1, r);
            check("senha vazia nunca e aceita", !r.authorized);

            r = denied("InvalidUsernamePassword");
            Guard.apply(c, "Dois", "nova", S2, r);
            check("conta com 2 fatores nao e liberada", !r.authorized);

            r = denied("InvalidUsernamePassword");
            Guard.apply(c, "Velho", "nova", S4, r);
            check("conta sem SteamID gravado continua barrada", !r.authorized);

            r = denied("UnknownUsername");
            Guard.apply(c, "Joao", "nova", S1, r);
            check("outros motivos de recusa nao mudam", !r.authorized && "UnknownUsername".equals(r.dcReason));

            // Conta nova
            r = allowed();
            Guard.apply(c, "Joao2", "x", S1, r);
            check("conta nova num SteamID com conta e recusada", !r.authorized);
            check("recusa cita a conta antiga", r.dcReason != null && r.dcReason.contains("Joao"));
            check("recusa sem % nem ##", !r.dcReason.contains("%") && !r.dcReason.contains("##"));

            r = allowed();
            Guard.apply(c, "Novato", "x", S4, r);
            check("SteamID sem conta cria normalmente", r.authorized);

            r = allowed();
            Guard.apply(c, "AltDoChefe", "x", S3, r);
            check("SteamID da staff nao tem limite", r.authorized);

            Limits.set(S1, 2);
            r = allowed();
            Guard.apply(c, "Joao2", "x", S1, r);
            check("SteamID liberado para 2 cria a segunda conta", r.authorized);

            r = denied("MaxAccountsReached");
            Guard.apply(c, "Joao2", "x", S1, r);
            check("limite do painel passa por cima do MaxAccountsPerUser", r.authorized && r.dcReason == null);

            add(c, "Joao2", ROLE_USER, 1, S1);
            r = allowed();
            Guard.apply(c, "Joao3", "x", S1, r);
            check("terceira conta passa do limite 2 e e recusada", !r.authorized && r.dcReason.contains("Joao2"));

            Limits.reset();
            check("limite gravado no arquivo e relido", Limits.get(S1) == 2 && Limits.get(S4) == 1);
            Limits.set(S1, 1);
            Limits.reset();
            check("limite 1 tira a liberacao", Limits.get(S1) == 1 && Limits.all().isEmpty());
        } finally {
            lim.delete();
        }
    }

    private static void add(Connection c, String user, int role, int authType, String sid) throws Exception {
        try (PreparedStatement st =
                c.prepareStatement(
                        "INSERT INTO whitelist (world, username, password, role, authType, steamid)"
                                + " VALUES (?, ?, 'hash', ?, ?, ?)")) {
            st.setString(1, WORLD);
            st.setString(2, user);
            st.setInt(3, role);
            st.setInt(4, authType);
            st.setString(5, sid);
            st.executeUpdate();
        }
    }

    private static ServerWorldDatabase.LogonResult denied(String reason) {
        ServerWorldDatabase.LogonResult r = db.new LogonResult();
        r.authorized = false;
        r.dcReason = reason;
        return r;
    }

    private static ServerWorldDatabase.LogonResult allowed() {
        ServerWorldDatabase.LogonResult r = db.new LogonResult();
        r.authorized = true;
        return r;
    }

    private static void check(String what, boolean ok) {
        System.out.println((ok ? "  ok    " : "  FALHA ") + what);
        if (!ok) {
            fails++;
        }
    }

    private static int count(byte[] hay, String needle) {
        String s = new String(hay, StandardCharsets.ISO_8859_1);
        int n = 0;
        for (int i = s.indexOf(needle); i >= 0; i = s.indexOf(needle, i + 1)) {
            n++;
        }
        return n;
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
