package rz.accountguard;

import io.pzstorm.storm.event.core.ClientCommand;
import io.pzstorm.storm.event.core.ClientCommandEvent;
import io.pzstorm.storm.event.core.OnClientCommand;
import java.util.Map;
import se.krka.kahlua.vm.KahluaTable;
import zombie.Lua.LuaManager;
import zombie.characters.Capability;
import zombie.characters.IsoPlayer;
import zombie.characters.Role;
import zombie.network.GameServer;

/**
 * Comandos do painel "Contas por SteamID" (modulo {@value #MODULE}):
 *
 * <ul>
 *   <li>{@code get}: devolve {@code limits} = { [steamid] = limite }.
 *   <li>{@code set} { steamid, limit }: grava (limite 1 tira a liberacao) e devolve {@code limits}.
 * </ul>
 *
 * Ler exige SeeNetworkUsers; gravar exige ModifyNetworkUsers (os mesmos do painel).
 */
public final class Handlers {

    public static final String MODULE = "RZAccountGuard";

    private Handlers() {}

    @ClientCommand(module = MODULE, command = "get")
    public static class GetCommand extends ClientCommandEvent {
        public GetCommand(IsoPlayer player, KahluaTable args) {
            super(player, args);
        }
    }

    @ClientCommand(module = MODULE, command = "set")
    public static class SetCommand extends ClientCommandEvent {
        public SetCommand(IsoPlayer player, KahluaTable args) {
            super(player, args);
        }
    }

    @OnClientCommand
    public static void onGet(GetCommand ev) {
        IsoPlayer p = ev.getPlayer();
        if (p != null && has(p, Capability.SeeNetworkUsers)) {
            reply(p, null);
        }
    }

    @OnClientCommand
    public static void onSet(SetCommand ev) {
        IsoPlayer p = ev.getPlayer();
        if (p == null || !has(p, Capability.ModifyNetworkUsers)) {
            return;
        }
        Object sidObj = ev.rawget("steamid");
        Object limObj = ev.rawget("limit");
        String sid = sidObj == null ? null : String.valueOf(sidObj).trim();
        if (!Limits.isSteamId(sid) || !(limObj instanceof Double)) {
            reply(p, "invalid");
            return;
        }
        int limit = (int) Math.round((Double) limObj);
        Limits.set(sid, limit);
        Guard.log(p.getUsername() + " definiu limite " + Limits.get(sid) + " para o SteamID " + sid);
        reply(p, "ok");
    }

    private static void reply(IsoPlayer p, String status) {
        KahluaTable out = LuaManager.platform.newTable();
        KahluaTable lim = LuaManager.platform.newTable();
        for (Map.Entry<String, Integer> e : Limits.all().entrySet()) {
            lim.rawset(e.getKey(), (double) e.getValue());
        }
        out.rawset("limits", lim);
        out.rawset("max", (double) Limits.MAX);
        if (status != null) {
            out.rawset("status", status);
        }
        GameServer.sendServerCommand(p, MODULE, "limits", out);
    }

    private static boolean has(IsoPlayer p, Capability cap) {
        try {
            Role role = p.getRole();
            return role != null && role.hasCapability(cap);
        } catch (Throwable t) {
            return false;
        }
    }
}
