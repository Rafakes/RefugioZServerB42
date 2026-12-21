--[[
    RefugioZChat_Shared.lua

    Data and small pure functions used by both sides of the mod. Nothing here
    touches PZAPI/UI/textures, so it's safe to load on a headless server too.
--]]

RefugioZChat = RefugioZChat or {}
local M = RefugioZChat

M.MODID      = "RefugioZChat"
M.NET_TYPING = "typing"   -- "I'm typing", relayed to nearby players
M.NET_TAGS   = "tags"     -- client: "send me the tags"; server: the tag list

-------------------------------------------------------------------------------
-- Channels shown as tabs. Each entry:
--   id        internal key
--             (the tab text is the translation UI_RZChat_Tab_<id>)
--   sendAs    which vanilla chat stream gets activated when the tab is picked
--   match     set of vanilla ChatType names routed onto this tab (nil = catches
--             anything not claimed by a more specific channel below)
--   staffOnly channel + tab only exist for players with chat-admin capability
--   hideFromGeral  keep these messages out of the "Geral" catch-all
-------------------------------------------------------------------------------
local function buildChannelList()
    return {
        { id = "geral", sendAs = "general" },
        { id = "local", sendAs = "say",
          match = { say = true, shout = true, radio = true } },
        { id = "global", sendAs = "general",
          match = { general = true } },
        { id = "faccao", sendAs = "faction",
          match = { faction = true } },
        { id = "safehouse", sendAs = "safehouse",
          match = { safehouse = true } },
        { id = "whisper", sendAs = "whisper",
          match = { whisper = true } },
        { id = "admin", sendAs = "admin",
          match = { admin = true }, staffOnly = true, hideFromGeral = true },
    }
end
M.CHANNELS = buildChannelList()

-------------------------------------------------------------------------------
-- World-overlay tuning (bubbles + typing dots). Distance figures are in tiles.
-------------------------------------------------------------------------------
M.SPEECH_RANGE_MAX  = 15
M.SPEECH_RANGE_FADE = 12
M.TYPING_NET_RANGE   = 20     -- how far the server bothers relaying a ping
M.TYPING_HEAD_GAP    = 150    -- px above the head, before zoom
M.TYPING_HOLD_MS     = 3500   -- how long dots stay after the last ping
M.TYPING_PING_EVERY  = 2500   -- min gap between outgoing pings

-------------------------------------------------------------------------------
-- Is `player` allowed in the Admin channel? Same capability check the vanilla
-- admin chat stream itself uses, with an access-level fallback for setups
-- where the capability isn't present.
-------------------------------------------------------------------------------
function M.hasChatAdmin(player)
    if not player then return false end
    local ok, granted = pcall(function() return isAdmin and isAdmin() end)
    if ok and granted == true then return true end
    ok, granted = pcall(function() return getAccessLevel and getAccessLevel() end)
    return ok and (granted == "admin" or granted == "moderator")
end

return M
