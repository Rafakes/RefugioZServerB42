--[[ REFZ_HalloweenFix: the Halloween Event's floor item pass on every loaded square.

  HalloweenEvent.Items.Runtime.scanSquare looks at the items on the floor of every square the game loads, to
  find the event's lanterns, pumpkins, buckets and coffins. This does the same with fewer calls into the game:
    * whose turn it is (server / single player) is decided once here, not per square; a multiplayer client,
      where the original does nothing, gets no handler at all;
    * an item's type is read once, and only the event's items go on to Runtime.register.
  Runtime.scanSquare itself is left as it is for the mod's own scan around the players. ]]
require "HalloweenEvent/EVHalloween_ItemRuntime"

local Items = HalloweenEvent and HalloweenEvent.Items
local R = Items and Items.Runtime
local F = Items and Items.Functions
if R == nil or F == nil or type(R.scanSquare) ~= "function" or type(R.register) ~= "function"
    or type(F.lights) ~= "table" or type(F.bucketTypes) ~= "table" or R._refzFloorScan then return end

local event = Events and Events.LoadGridsquare
if event == nil or type(event.Remove) ~= "function" then return end
event.Remove(R.scanSquare)
R._refzFloorScan = true
if isClient() and not isServer() then return end

local function scanFloor(square)
    local list = square:getWorldObjects()
    for i = 0, list:size() - 1 do
        local item = list:get(i):getItem()
        if item then
            local fullType = item:getFullType()
            if F.lights[fullType] or F.bucketTypes[fullType] or fullType == Items.coffinType then
                R.register(item)
            end
        end
    end
end

event.Add(scanFloor)
