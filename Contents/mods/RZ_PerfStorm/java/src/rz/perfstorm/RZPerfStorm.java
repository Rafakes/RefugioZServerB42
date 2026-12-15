package rz.perfstorm;

import io.pzstorm.storm.core.StormClassTransformer;
import io.pzstorm.storm.event.core.StormEventDispatcher;
import io.pzstorm.storm.mod.ZomboidMod;
import io.pzstorm.storm.util.StormEnv;
import java.util.Collections;
import java.util.List;

/**
 * Entrada do mod Storm RZ_PerfStorm: porte da parte de servidor do ZBGamePerf (P_menta / Zed, MIT)
 * para o Storm. So roda no servidor; o painel e Lua puro no cliente (sem ZombieBuddy nem Storm no
 * cliente).
 */
public class RZPerfStorm implements ZomboidMod {

    @Override
    public void registerEventHandlers() {
        StormEventDispatcher.registerEventHandler(Handlers.class);
    }

    @Override
    public List<StormClassTransformer> getClassTransformers() {
        // Storm so aceita transformers de mod no servidor; no cliente devolve nada.
        if (!StormEnv.isStormServer()) {
            return Collections.emptyList();
        }
        return Patches.all();
    }
}
