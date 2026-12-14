-- ============================================================
-- TsT_UI_XpBonus.lua - client side of the challenge XP bonus (TsT_XpBonus.lua)
-- Mod: The Survival Triade | Build 42
--
-- Shows the server's announcements (start / end of the bonus) and keeps the
-- last status so the admin panel can show "bonus ativo" and offer to stop it.
-- ============================================================

TsT = TsT or {}
TsT.XpBonusUI = TsT.XpBonusUI or { status = { active = false }, receivedAt = 0 }
local UI = TsT.XpBonusUI

local MODULE = "TsT_XpBonus"

function UI.request()
    local player = getPlayer()
    if player and isClient() then sendClientCommand(player, MODULE, "RequestStatus", {}) end
end

function UI.stop()
    local player = getPlayer()
    if player and isClient() then sendClientCommand(player, MODULE, "AdminStop", {}) end
end

--- Seconds left right now (counted down locally between syncs).
function UI.remaining()
    local s = UI.status
    if not (s and s.active) then return 0 end
    return math.max(0, (tonumber(s.remaining) or 0) - (os.time() - (UI.receivedAt or 0)))
end

local function onServerCommand(module, command, args)
    if module ~= MODULE then return end
    args = args or {}
    if command == "Status" then
        UI.status = args
        UI.receivedAt = os.time()
        if UI.onChange then pcall(UI.onChange) end
    elseif command == "Announce" then
        local player = getPlayer()
        if player and player.HaloText then
            player:HaloText(tostring(args.msg or ""), args.r or 120, args.g or 220, args.b or 255)
        end
        UI.request()
    end
end

Events.OnServerCommand.Add(onServerCommand)
Events.OnCreatePlayer.Add(function() UI.request() end)
