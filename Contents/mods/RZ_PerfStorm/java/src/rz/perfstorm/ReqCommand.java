package rz.perfstorm;

import io.pzstorm.storm.event.core.ClientCommand;
import io.pzstorm.storm.event.core.ClientCommandEvent;
import se.krka.kahlua.vm.KahluaTable;
import zombie.characters.IsoPlayer;

/** sendClientCommand("RZPerfStorm", "req", { tab, sort, win, top, reset }) vindo do painel. */
@ClientCommand(module = Probe.MODULE, command = "req")
public class ReqCommand extends ClientCommandEvent {

    public ReqCommand(IsoPlayer player, KahluaTable args) {
        super(player, args);
    }
}
