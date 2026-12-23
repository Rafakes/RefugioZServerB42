--[[ REFZ_KnoxSyncFix: replaces Knox Buildworks' own media/lua/shared/KnoxBuildworks/World/LoadedObjects.lua
  (same path, loaded after it) with the same interface: watch(visitor) calls visitor(object, hasModData) for the
  objects of every square that streams in.

  The original calls every visitor for every object of every loaded square, thousands of squares a second. Knox
  has two visitors, and between them they only act on:
    * objects with mod data (drums: KBWFluidSprites; wells: KBWWell);
    * the vanilla well sprite, with or without mod data.
  So here an object without mod data is not handed to the visitors, except on a square with a vanilla well,
  which gets the original walk. The game finds those squares itself: it matches sprites in Java (MapObjects)
  just before it fires LoadGridsquare for the same square (server/REFZ_KnoxSyncFix/WellSquares.lua).

  Without that hook, or if Knox ever registers a different number of visitors than the two known ones, every
  square gets the original walk. Review this file when Knox changes LoadedObjects.lua, FluidContainers.lua
  (trackLoadedObject) or WellSystem.lua (configureLoadedObject).
  Original by the Knox Buildworks authors; this file is our rewrite of it for the Refugio Z server. ]]

local LoadedObjects = {}

local KNOWN_VISITORS = 2

local visitors = {}
local hooked = false
local wellHook = false     -- WellSquares.lua is telling us about well squares
local wellSquare = false   -- the square about to come through LoadGridsquare has a vanilla well

local function visitAll(square)
    local objects = square:getObjects()
    local visitorCount = #visitors
    for objectIndex = 0, objects:size() - 1 do
        local object = objects:get(objectIndex)
        if object then
            local hasModData = object:hasModData() == true
            for visitorIndex = 1, visitorCount do
                visitors[visitorIndex](object, hasModData)
            end
        end
    end
end

local function onLoadGridsquare(square)
    if not square then return end
    if wellSquare or not wellHook or #visitors ~= KNOWN_VISITORS then
        wellSquare = false
        return visitAll(square)
    end
    local objects = square:getObjects()
    for objectIndex = 0, objects:size() - 1 do
        local object = objects:get(objectIndex)
        if object and object:hasModData() then
            for visitorIndex = 1, KNOWN_VISITORS do
                visitors[visitorIndex](object, true)
            end
        end
    end
end

---Calls visitor(object, hasModData) for the objects of every square that streams in.
---@param visitor fun(object: IsoObject, hasModData: boolean)
function LoadedObjects.watch(visitor)
    if type(visitor) ~= "function" then return end
    visitors[#visitors + 1] = visitor
    if not hooked then
        hooked = true
        Events.LoadGridsquare.Add(onLoadGridsquare)
    end
end

---From WellSquares.lua: the sprite hook is in place.
function LoadedObjects.refzWellHookReady()
    wellHook = true
end

---From WellSquares.lua: a vanilla well was found on the square being loaded.
function LoadedObjects.refzWellFound()
    wellSquare = true
end

return LoadedObjects
