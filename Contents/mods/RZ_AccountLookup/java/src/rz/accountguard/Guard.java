package rz.accountguard;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.util.ArrayList;
import java.util.List;
import zombie.characters.Capability;
import zombie.characters.Role;
import zombie.characters.Roles;
import zombie.core.Core;
import zombie.core.logger.LoggerManager;
import zombie.core.znet.SteamUtils;
import zombie.network.ServerWorldDatabase;

/**
 * Regras de conta por SteamID (so jogadores; contas da staff ficam de fora).
 *
 * <p><b>Senha esquecida:</b> conta existente, senha errada, o SteamID de quem conecta e o mesmo
 * gravado na conta e a conta nao e da staff: o login passa. O proprio LoginPacket grava a senha
 * digitada como senha nova da conta (setPassword depois de um login autorizado).
 *
 * <p><b>Conta nova:</b> se o SteamID ja tem o limite de contas de jogador (1, ou o que um admin
 * liberou no painel), a conta nao e criada e o jogador recebe o nome da conta que ja tem. SteamID
 * que tem conta da staff fica livre (como o vanilla faz com PriorityLogin).
 *
 * <p>Jogadores da tela dividida nao passam por aqui (ConnectCoopPacket nao autentica).
 */
public final class Guard {

    static final String LOG = "user";

    private Guard() {}

    public static void afterAuth(
            Connection conn,
            String username,
            String password,
            long steamId,
            int authType,
            ServerWorldDatabase.LogonResult r) {
        if (r == null || conn == null || username == null || steamId <= 0L) {
            return;
        }
        try {
            if (!SteamUtils.isSteamModeEnabled()) {
                return;
            }
            apply(conn, username, password, SteamUtils.convertSteamIDToString(steamId), r);
        } catch (Throwable t) {
            log("erro em afterAuth(" + username + "): " + t);
        }
    }

    /** Separado do afterAuth para o teste offline (sem Steam). */
    static void apply(
            Connection conn, String username, String password, String sid, ServerWorldDatabase.LogonResult r)
            throws Exception {
        Account acc = find(conn, username);
        if (acc != null) {
            recoverBySteamId(acc, username, password, sid, r);
        } else if (r.authorized || "MaxAccountsReached".equals(r.dcReason)) {
            limitNewAccount(conn, username, sid, r);
        }
    }

    private static void recoverBySteamId(
            Account acc, String username, String password, String sid, ServerWorldDatabase.LogonResult r) {
        if (r.authorized || !"InvalidUsernamePassword".equals(r.dcReason)) {
            return;
        }
        // Senha vazia nunca: a conta ficaria sem senha (o vanilla aceita qualquer senha nesse caso).
        if (password == null || password.isEmpty()) {
            return;
        }
        if (acc.authType != ServerWorldDatabase.AUTH_TYPE_USERNAME_PASSWORD
                || acc.steamid == null
                || !acc.steamid.equals(sid)
                || isStaff(acc.role)) {
            return;
        }
        r.authorized = true;
        r.dcReason = null;
        r.needSecondFactor = false;
        log("senha esquecida: \"" + username + "\" entrou pelo SteamID " + sid + " (senha nova gravada)");
    }

    private static void limitNewAccount(
            Connection conn, String username, String sid, ServerWorldDatabase.LogonResult r)
            throws Exception {
        List<String> players = new ArrayList<>();
        try (PreparedStatement st =
                conn.prepareStatement("SELECT username, role FROM whitelist WHERE steamid = ?")) {
            st.setString(1, sid);
            try (ResultSet rs = st.executeQuery()) {
                while (rs.next()) {
                    if (isStaff(rs.getInt("role"))) {
                        return; // SteamID da staff: sem limite
                    }
                    players.add(rs.getString("username"));
                }
            }
        }
        int limit = Limits.get(sid);
        if (players.size() < limit) {
            if (!r.authorized) {
                // MaxAccountsPerUser do vanilla barrou, mas o limite do painel permite.
                r.authorized = true;
                r.dcReason = null;
            }
            return;
        }
        r.authorized = false;
        r.needSecondFactor = false;
        r.dcReason = denyText(players);
        log("conta nova \"" + username + "\" recusada: SteamID " + sid + " ja tem " + players);
    }

    /**
     * O cliente mostra {@code getText("UI_OnConnectFailed_" + motivo)}; sem chave de traducao o
     * texto aparece cru, com o prefixo. A quebra de linha deixa o prefixo sozinho na primeira linha.
     * Nada de "%" (formatacao do Translator) nem "##" (separador de argumentos do AccessDenied).
     */
    static String denyText(List<String> names) {
        String list = String.join(", ", names).replace("%", "").replace("##", "#");
        String one = names.size() == 1 ? "a conta" : "as contas";
        return "\n\nVoce ja tem " + one + " neste servidor: " + list
                + "\nEntre com esse usuario. Esqueceu a senha? Digite uma senha nova,"
                + " ela sera salva.\n\nYou already have an account here: " + list
                + "\nLog in with it. Forgot the password? Type a new one, it will be saved.";
    }

    /** So para o teste offline (Roles vem do banco do servidor). */
    static java.util.function.IntPredicate staffOverride;

    /** Para o teste offline (Core.gameSaveWorld vem do servidor). */
    static String worldOverride;

    static boolean isStaff(int roleId) {
        if (staffOverride != null) {
            return staffOverride.test(roleId);
        }
        Role role = Roles.getRoleById(roleId);
        return role != null
                && (role.hasAdminPower()
                        || role.hasCapability(Capability.KickUser)
                        || role.hasCapability(Capability.BanUnbanUser)
                        || role.hasCapability(Capability.ModifyNetworkUsers));
    }

    private static Account find(Connection conn, String username) throws Exception {
        try (PreparedStatement st =
                conn.prepareStatement(
                        "SELECT role, authType, steamid FROM whitelist"
                                + " WHERE LOWER(username) = LOWER(?) AND world = ?")) {
            st.setString(1, username);
            st.setString(2, worldOverride != null ? worldOverride : Core.gameSaveWorld());
            try (ResultSet rs = st.executeQuery()) {
                if (!rs.next()) {
                    return null;
                }
                Account a = new Account();
                a.role = rs.getInt("role");
                a.authType = rs.getInt("authType");
                a.steamid = rs.getString("steamid");
                return a;
            }
        }
    }

    static void log(String msg) {
        try {
            LoggerManager.getLogger(LOG).write("[RZ_AccountGuard] " + msg);
        } catch (Throwable ignored) {
            System.out.println("[RZ_AccountGuard] " + msg);
        }
    }

    private static final class Account {
        int role;
        int authType;
        String steamid;
    }
}
