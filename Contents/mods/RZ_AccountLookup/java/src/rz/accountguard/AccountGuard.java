package rz.accountguard;

import io.pzstorm.storm.core.StormClassTransformer;
import io.pzstorm.storm.event.core.StormEventDispatcher;
import io.pzstorm.storm.mod.ZomboidMod;
import io.pzstorm.storm.util.StormEnv;
import java.util.Collections;
import java.util.List;

/**
 * Lado Java (Storm, so no servidor) do RZ_AccountLookup: regra de uma conta de jogador por SteamID
 * e login pelo SteamID para quem esqueceu a senha. Ver {@link Guard}.
 */
public class AccountGuard implements ZomboidMod {

    @Override
    public void registerEventHandlers() {
        StormEventDispatcher.registerEventHandler(Handlers.class);
        StormEventDispatcher.registerEventHandler(SteamKeys.class);
    }

    @Override
    public List<StormClassTransformer> getClassTransformers() {
        if (!StormEnv.isStormServer()) {
            return Collections.emptyList();
        }
        return List.of(new AuthPatch());
    }
}
