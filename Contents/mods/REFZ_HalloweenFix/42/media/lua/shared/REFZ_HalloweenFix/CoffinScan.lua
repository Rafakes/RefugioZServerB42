--[[ REFZ_HalloweenFix: the Halloween Event's coffin pass on every loaded square.

  HalloweenEvent.Items.CoffinPlacement.scan runs for every square the game loads, event on or off. For every
  object it read the sprite and its name, matched a pattern and, for anything that is not a coffin, read the
  sprite again and its properties: several calls into the game per object, thousands of squares a second.
  Its work only touches squares that hold a coffin.

  Here the square's objects are looked at once, by sprite name (matched once per distinct name, then
  remembered), and the original scan runs, unchanged, only on a square that has a coffin. The original
  handler is taken off LoadGridsquare and this one put in its place; C.scan points here too, so the mod's
  own callers (a coffin being placed, the start-up audit) get the same check. ]]
require "HalloweenEvent/EVHalloween_CoffinPlacement"

local Items = HalloweenEvent and HalloweenEvent.Items
local C = Items and Items.CoffinPlacement
if C == nil or type(C.scan) ~= "function" or C._refzFastScan then return end

local original = C.scan
local coffinName = {}   -- sprite name -> true / false

local function isCoffinName(name)
    local known = coffinName[name]
    if known == nil then
        known = string.match(name, "^evh_coffins_01_[0-3]$") ~= nil
        coffinName[name] = known
    end
    return known
end

local function hasCoffin(square)
    local objects = square:getObjects()
    if objects == nil then return false end
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        local sprite = object and object:getSprite()
        local name = sprite and sprite:getName()
        if name and isCoffinName(name) then return true end
    end
    return false
end

local function fastScan(square)
    if not square then return end
    if hasCoffin(square) then return original(square) end
end

local event = Events and Events.LoadGridsquare
if event and type(event.Remove) == "function" then
    event.Remove(original)
    event.Add(fastScan)
end
C.scan = fastScan
C._refzFastScan = true
C._refzOriginalScan = original
