--[[ REFZ_HalloweenFix: runs the Halloween Event's coffin scan on the squares that load with a coffin.
  See shared/REFZ_HalloweenFix/CoffinScan.lua. It lives in server/ (loaded on clients too), like the game's own
  MapObjects files, because the game clears the sprite hooks when a world is left and loads server/ again for
  the next one.

  A square with a stack of coffins is scanned once per coffin; the scan gives the same result every time. ]]
local Items = HalloweenEvent and HalloweenEvent.Items
local C = Items and Items.CoffinPlacement
if C == nil or not C._refzSpriteHook then return end

local PRIORITY = 5
local COFFIN_SPRITES = { "evh_coffins_01_0", "evh_coffins_01_1", "evh_coffins_01_2", "evh_coffins_01_3" }

local function onCoffinLoaded(object)
    C.scan(object:getSquare())
end

MapObjects.OnLoadWithSprite(COFFIN_SPRITES, onCoffinLoaded, PRIORITY)
