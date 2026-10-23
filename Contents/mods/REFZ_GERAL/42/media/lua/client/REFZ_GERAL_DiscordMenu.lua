--[[
    REFZ_GERAL_DiscordMenu.lua  (client)
    -----------------------------------------------------------------------------
    Draws a "Join our Discord" banner (logo + invite link + QR code, all baked
    into one texture) on the in-game pause menu (ESC) for Refugio Z. It uses
    the empty right-hand side of MainScreen, and only shows while the ROOT
    pause menu is up -- it hides the instant a submenu (Options, Mods,
    Players...) opens, using the same `bottomPanel:isVisible()` signal
    vanilla's own version-label code checks.

    Client-side only. No server files, no netcode, no input capture -- it is
    purely a texture drawn on top of the pause menu each frame.
--]]

-- B42 loads mod Lua before some option-screen classes in certain paths
-- (notably ResetLua).  Ensure the pause-menu class is available before
-- attaching the render hook instead of silently skipping this whole file.
if not MainScreen then
    pcall(require, "OptionScreens/MainScreen")
end
if not MainScreen then
    print("[REFZ_GERAL][DiscordBanner] MainScreen is unavailable; banner hook not installed.")
    return
end

local TEX_PATH    = "media/ui/RefugioZ_DiscordBanner.png"
local EDGE_MARGIN = 24     -- gap from the screen edge, in 1920-wide baseline px
local MAX_H_FRAC  = 0.72   -- banner never taller than this fraction of the screen
local SHIFT_LEFT  = 60     -- extra px (1920-wide baseline) to pull the banner in from the right edge
local SHIFT_DOWN  = 90     -- extra px (1920-wide baseline) to drop the banner below vertical centre

local bannerTex            -- nil = not looked up yet, false = lookup failed, else the texture
local warned = false

local function getBannerTex()
    if bannerTex == nil then
        bannerTex = getTexture(TEX_PATH) or false
    end
    if bannerTex == false then return nil end
    return bannerTex
end

local function drawDiscordBanner(self)
    if not self.inGame then return end
    -- Only on the root pause menu, not while a full-screen submenu is open.
    if not self.bottomPanel or not self.bottomPanel:isVisible() then return end

    local tex = getBannerTex()
    if not tex then
        if not warned then
            warned = true
            print("[REFZ_GERAL][DiscordBanner] texture not found: " .. TEX_PATH)
        end
        return
    end

    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local scale  = sw / 1920
    local margin = EDGE_MARGIN * scale

    local tw, th = tex:getWidth(), tex:getHeight()
    local drawH  = math.min(th * scale, sh * MAX_H_FRAC)
    local drawW  = tw * (drawH / th)

    local x = sw - drawW - margin - SHIFT_LEFT * scale   -- pinned to the right edge, shifted in
    local y = (sh - drawH) / 2 + SHIFT_DOWN * scale      -- vertically centred, dropped down a bit

    self:drawTextureScaled(tex, x, y, drawW, drawH, 1, 1, 1, 1)
end

-- In B42, UI drawing happens in prerender().  MainScreen:render() only
-- updates the menu layout, so drawing there is discarded before the frame.
local origPrerender = MainScreen.prerender
function MainScreen:prerender()
    if origPrerender then origPrerender(self) end
    local ok, err = pcall(drawDiscordBanner, self)
    if not ok and not warned then
        warned = true
        print("[REFZ_GERAL][DiscordBanner] prerender error: " .. tostring(err))
    end
end

print("[REFZ_GERAL][DiscordBanner] MainScreen prerender hook installed.")
