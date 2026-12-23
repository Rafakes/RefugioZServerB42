-- REFZ_KnoxSyncFix: tells our LoadedObjects.lua which squares load with a vanilla well.
--
-- In server/, like the game's own MapObjects files: the game clears the sprite hooks when a world is left and
-- loads server/ again for the next one.
if isClient() then return end

local LoadedObjects = require("KnoxBuildworks/World/LoadedObjects")
if type(LoadedObjects) ~= "table" or not LoadedObjects.refzWellFound then
    print("[REFZ_KnoxSyncFix] LoadedObjects.lua original em uso: carregue REFZ_KnoxSyncFix depois do KnoxBuildworks")
    return
end

local VANILLA_WELL_SPRITE = "camping_01_16"   -- WellSystem.lua
local PRIORITY = 4                            -- 5 is what the game's own files use

MapObjects.OnLoadWithSprite(VANILLA_WELL_SPRITE, function() LoadedObjects.refzWellFound() end, PRIORITY)
LoadedObjects.refzWellHookReady()
