-- REFZ09_FixKI5 :: DAMNDoorSyncPatch.lua
--
-- damnlib (biblioteca compartilhada por TODOS os veiculos KI5 no servidor,
-- nao so os 4 com pop-up lights) tem um kludge em
-- shared/Kludges/VanillaDoorAnimationSync.lua que intercepta as timed
-- actions vanilla ISOpenVehicleDoor/ISCloseVehicleDoor. Toda vez que
-- QUALQUER jogador abre ou fecha a porta de QUALQUER veiculo "managed"
-- pelo damnlib, o servidor chama
-- DAMN.ServerHandlers.syncPartAnimation(player, args)
-- (server/Commands/DAMN_Parts.lua), que manda sendServerCommand(...,
-- "that_damn_lib", "playPartAnimation", ...) para TODO jogador conectado —
-- sem nenhum filtro de distancia. O codigo original ate tem um calculo de
-- distancia (vehicleSquare:DistToProper) pronto, mas ficou comentado e
-- nunca foi religado.
--
-- Isso mede na pratica como o maior gerador de trafego de rede do
-- servidor: qualquer interacao de porta em qualquer veiculo damnlib, em
-- qualquer lugar do mapa, gera 1 pacote por jogador ONLINE, nao por
-- jogador PROXIMO. Num servidor 30+ isso e amplificado.
--
-- Este arquivo nao edita damnlib (respeita a licenca do mod, que proibe
-- redistribuir/modificar os arquivos originais). Em vez disso, sobrescreve
-- o campo da tabela global DAMN.ServerHandlers.syncPartAnimation com uma
-- reimplementacao equivalente que restaura o filtro de distancia ja
-- desenhado (e comentado) no codigo original. A funcao e sempre resolvida
-- por lookup dinamico na tabela (DAMN.ServerHandlers[command](...) em
-- DAMN_Server.lua, e a chamada direta em VanillaDoorAnimationSync.lua),
-- entao sobrescrever o campo aqui e suficiente — nao precisa mexer em
-- Events.OnClientCommand.
--
-- Requer damnlib no mod.info para garantir que DAMN.ServerHandlers ja
-- existe quando este arquivo carrega.

-- Mesmo raio usado (e comentado) no codigo original do damnlib.
local SYNC_DISTANCE = 150

local function syncPartAnimationWithDistanceFilter(playerObj, args)
    local players = getOnlinePlayers()
    if not players or not args["animation"] then return end

    local vehicle = getVehicleById(args["vehicle"])
    if not vehicle or not DAMN:vehicleIsManaged(vehicle:getScript():getFullName()) then return end

    local vehicleSquare = vehicle:getSquare()
    if not vehicleSquare then return end

    for i = 0, players:size() - 1 do
        local onlinePlayer = players:get(i)
        if onlinePlayer then
            local playerSquare = onlinePlayer:getSquare()
            local distance = playerSquare and vehicleSquare:DistToProper(playerSquare) or nil
            if distance and distance <= SYNC_DISTANCE then
                sendServerCommand(onlinePlayer, "that_damn_lib", "playPartAnimation", {
                    vehicleId = args["vehicle"],
                    partId = args["part"],
                    animation = args["animation"],
                })
            end
        end
    end
end

if type(DAMN) == "table" and type(DAMN.ServerHandlers) == "table"
    and type(DAMN.ServerHandlers.syncPartAnimation) == "function"
then
    DAMN.ServerHandlers.syncPartAnimation = syncPartAnimationWithDistanceFilter
    print("[REFZ09_FixKI5] Patch aplicado em DAMN.ServerHandlers.syncPartAnimation (filtro de distancia " .. SYNC_DISTANCE .. ")")
else
    print("[REFZ09_FixKI5] AVISO: DAMN.ServerHandlers.syncPartAnimation nao encontrado — damnlib pode ter atualizado, patch pulado")
end
