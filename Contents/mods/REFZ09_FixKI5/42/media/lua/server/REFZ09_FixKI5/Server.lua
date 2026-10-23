-- REFZ09_FixKI5 :: Server.lua
--
-- 69charger, 78lamboCountach, 87fordB700 e 95impreza (autor KI5) cada um
-- registra um handler Events.OnPlayerUpdate sem throttle:
--   CHR69.PopupLights / LP400.PopupLights / B700.stahp / IMP95.WindshieldVents
-- OnPlayerUpdate dispara para TODO jogador conectado em TODA atualizacao,
-- entao esses 4 handlers rodam sem parar mesmo quando ninguem no servidor
-- esta dirigindo esses carros. Cada chamada individual e barata (um getter
-- + comparacao de string), mas a frequencia x jogadores x mods empilhados
-- e o que pesa num servidor 30+.
--
-- Este mod nao edita os arquivos originais (sobrevive a updates do
-- Workshop). Em vez disso remove os listeners originais e registra
-- versoes "embrulhadas" que:
--   1. saem imediatamente se o jogador nao esta em NENHUM veiculo (a
--      grande maioria das chamadas de OnPlayerUpdate), e
--   2. so chamam a logica original no maximo 1x a cada CHECK_INTERVAL_MS
--      por jogador, em vez de todo tick.
-- A animacao do farol pop-up / veneziana continua identica pro jogador —
-- o unico efeito e ate CHECK_INTERVAL_MS de atraso pra reagir a ligar/
-- desligar o farol, imperceptivel na pratica.
--
-- O mod.info declara require= para os 4 mods de veiculo, o que garante que
-- o Lua deles carrega antes deste arquivo — e por isso as tabelas globais
-- (B700, CHR69, LP400, IMP95, criadas por DAMN.Parts:processConfigV2) e os
-- listeners originais ja existem quando o codigo abaixo roda.

local CHECK_INTERVAL_MS = 500
local lastCheckAt = {}

local function playerKey(player)
    local ok, name = pcall(function() return player:getUsername() end)
    return (ok and name) or tostring(player)
end

local function onDisconnect(player)
    if not player then return end
    lastCheckAt[playerKey(player)] = nil
end

-- Embrulha `original` para so rodar quando o jogador esta em um veiculo e,
-- no maximo, uma vez a cada CHECK_INTERVAL_MS por jogador.
local function throttle(original)
    return function(player)
        if not player then return end
        local vehicle = player.getVehicle and player:getVehicle() or nil
        if not vehicle then return end

        local key = playerKey(player)
        local now = getTimestampMs()
        local last = lastCheckAt[key] or 0
        if now - last < CHECK_INTERVAL_MS then return end
        lastCheckAt[key] = now

        local ok, err = pcall(original, player)
        if not ok then
            print("[REFZ09_FixKI5] ERROR no handler original: " .. tostring(err))
        end
    end
end

-- tbl/fieldName: onde a funcao original mora (ex.: B700.stahp).
-- label: so para log.
local function patch(tbl, fieldName, label)
    if type(tbl) ~= "table" or type(tbl[fieldName]) ~= "function" then
        print("[REFZ09_FixKI5] AVISO: " .. label .. " nao encontrado — mod pode ter atualizado, patch pulado")
        return
    end

    local original = tbl[fieldName]
    Events.OnPlayerUpdate.Remove(original)
    Events.OnPlayerUpdate.Add(throttle(original))
    print("[REFZ09_FixKI5] Patch aplicado em " .. label .. " (throttle " .. CHECK_INTERVAL_MS .. "ms, so em veiculo)")
end

patch(CHR69, "PopupLights", "CHR69.PopupLights (69charger)")
patch(LP400, "PopupLights", "LP400.PopupLights (78lamboCountach)")
patch(B700, "stahp", "B700.stahp (87fordB700)")
patch(IMP95, "WindshieldVents", "IMP95.WindshieldVents (95impreza)")

Events.OnDisconnect.Add(onDisconnect)
