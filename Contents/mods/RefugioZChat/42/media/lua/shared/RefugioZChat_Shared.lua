--[[
    RefugioZChat_Shared.lua

    Data and small pure functions used by both sides of the mod. Nothing here
    touches PZAPI/UI/textures, so it's safe to load on a headless server too.
--]]

RefugioZChat = RefugioZChat or {}
local M = RefugioZChat

M.MODID      = "RefugioZChat"
M.NET_TYPING = "typing"   -- the one client<->server command this mod sends

-------------------------------------------------------------------------------
-- Channels shown as tabs. Each entry:
--   id        internal key
--   label     what's printed on the tab
--   sendAs    which vanilla chat stream gets activated when the tab is picked
--   match     set of vanilla ChatType names routed onto this tab (nil = catches
--             anything not claimed by a more specific channel below)
--   staffOnly channel + tab only exist for players with chat-admin capability
--   hideFromGeral  keep these messages out of the "Geral" catch-all
-------------------------------------------------------------------------------
local function buildChannelList()
    return {
        { id = "geral",     label = "Geral",     sendAs = "general" },
        { id = "local",     label = "Local",     sendAs = "say",
          match = { say = true, shout = true, radio = true } },
        { id = "global",    label = "Global",    sendAs = "general",
          match = { general = true } },
        { id = "faccao",    label = "Faccao",    sendAs = "faction",
          match = { faction = true } },
        { id = "safehouse", label = "Safehouse", sendAs = "safehouse",
          match = { safehouse = true } },
        { id = "whisper",   label = "Whisper",   sendAs = "whisper",
          match = { whisper = true } },
        { id = "admin",     label = "Admin",     sendAs = "admin",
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
-- Feature switches. Nothing reads a config file yet -- these are just the
-- flip points a future options screen would hook into.
-------------------------------------------------------------------------------
local flags = { tabs = true, bubbles = true, typing = true, typingSelf = true }
function M.tabsOn()       return flags.tabs end
function M.bubblesOn()    return flags.bubbles end
function M.typingOn()     return flags.typing end
function M.typingSelfOn() return flags.typingSelf end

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

-------------------------------------------------------------------------------
-- Palette. One fixed set of colours -- no live picker, no persistence, just
-- what the mod draws with.
-------------------------------------------------------------------------------
M.THEME = {
    bg       = { r = 0.040, g = 0.035, b = 0.030, a = 0.92 },
    titlebar = { r = 0.090, g = 0.070, b = 0.058, a = 1.00 },
    accent   = { r = 0.740, g = 0.130, b = 0.130, a = 1.00 },
    cream    = { r = 0.890, g = 0.840, b = 0.730, a = 1.00 },
    blood    = { r = 0.820, g = 0.200, b = 0.180, a = 1.00 },
    text     = { r = 0.900, g = 0.870, b = 0.800, a = 1.00 },
    dim      = { r = 0.550, g = 0.500, b = 0.450, a = 1.00 },
}

return M
