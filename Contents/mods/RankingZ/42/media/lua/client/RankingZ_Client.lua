-- ============================================================
-- RankingZ_Client.lua - Client bootstrap and server command handling
-- Mod: Ranking Z | Build 42
--
-- Loads before the other client files alphabetically, so everything it touches
-- from them is referenced at runtime (inside event handlers) and never at load
-- time.
-- ============================================================

RankingZ = RankingZ or {}
RankingZ.Client = {}

local function addEventHandler(eventName, handler)
    local event = Events and Events[eventName] or nil
    if event and event.Add then
        event.Add(handler)
        return true
    end
    return false
end

local function onServerCommand(module, command, args)
    if module ~= RankingZ.MODULE then return end
    if command == "RankingData" then
        if RankingZ_Window and RankingZ_Window.onRankingData then
            RankingZ_Window.onRankingData(args or {})
        end
        return
    end

    if command == "AdminStatsData" then
        if RankingZ_AdminWindow and RankingZ_AdminWindow.onStatsData then
            RankingZ_AdminWindow.onStatsData(args or {})
        end
        return
    end

    if command == "AdminStatsResult" then
        if RankingZ_AdminWindow and RankingZ_AdminWindow.onStatsResult then
            RankingZ_AdminWindow.onStatsResult(args or {})
        end
        return
    end
end

Events.OnServerCommand.Add(onServerCommand)

local function ensureHUD()
    local player = getPlayer()
    if not player then return end
    if RankingZ.createHUDButton then RankingZ.createHUDButton() end
end

addEventHandler("OnCreatePlayer", ensureHUD)
addEventHandler("OnGameStart", ensureHUD)

print("[RankingZ] RankingZ_Client.lua carregado.")
