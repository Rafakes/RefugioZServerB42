--[[ REFZ_HalloweenFix: the Halloween Event's coffin pass on every loaded square.

  HalloweenEvent.Items.CoffinPlacement.scan runs for every square the game loads, event on or off, and looks
  at the sprite of every object on it, thousands of squares a second. Its work only touches squares that hold
  a coffin.

  The game already matches the sprite of every object it loads against a table, in Java (MapObjects), just
  before it fires LoadGridsquare. So the original handler is taken off LoadGridsquare here and
  server/REFZ_HalloweenFix/CoffinHook.lua asks MapObjects for the four coffin sprites: the original scan runs,
  unchanged, on the squares that have a coffin and no Lua runs for the others.

  C.scan is left as it is for the mod's own callers (a coffin being placed, the start-up audit). ]]
require "HalloweenEvent/EVHalloween_CoffinPlacement"

local Items = HalloweenEvent and HalloweenEvent.Items
local C = Items and Items.CoffinPlacement
if C == nil or type(C.scan) ~= "function" or C._refzSpriteHook then return end

local event = Events and Events.LoadGridsquare
if event == nil or type(event.Remove) ~= "function" then return end
event.Remove(C.scan)
C._refzSpriteHook = true
