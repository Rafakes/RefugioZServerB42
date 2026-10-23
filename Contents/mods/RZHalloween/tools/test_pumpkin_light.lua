-- PZ exposes these TableLib iterators as globals; bare Kahlua keeps them on table.
ipairs = ipairs or table.ipairs
pairs = pairs or table.pairs
local handlers, clock, added, removed = {}, 0, 0, 0
local server, client = false, false
local localPlayers, remotePlayers = {}, {}
local cell = {}
function cell:addLamppost(light) added = added + 1; self.last = light end
function cell:removeLamppost(light) removed = removed + 1 end
function isServer() return server end
function isClient() return client end
function getTimestampMs() return clock end
function getCell() return cell end
function getNumActivePlayers() return #localPlayers end
function getSpecificPlayer(i) return localPlayers[i+1] end
function getOnlinePlayers()
    return { size = function() return #remotePlayers end, get = function(_,i) return remotePlayers[i+1] end }
end
IsoLightSource = { new = function(x,y,z,r,g,b,radius) return {x=x,y=y,z=z,r=r,g=g,b=b,radius=radius} end }
Events = {}
for _,name in ipairs({"OnTick", "OnGameStart", "OnDisconnect", "OnMainMenuEnter"}) do
    local eventName = name
    Events[name] = { Add = function(callback) handlers[eventName] = callback end }
end
local function player()
    local p = {x=10,y=10,z=0,mask=true,dead=false}
    function p:getX() return self.x end
    function p:getY() return self.y end
    function p:getZ() return self.z end
    function p:isDead() return self.dead end
    function p:getCurrentSquare() if self.loaded == false then return nil end; return {} end
    function p:getWornItems()
        local mask = self.mask
        return { size = function() return mask and 1 or 0 end,
            getItemByIndex = function() return {getFullType=function() return self.maskType or "RZHalloween.RZHW_PumpkinHead" end} end }
    end
    return p
end
local function tick() clock=clock+100; handlers.OnTick() end
assert(loadstring(moduleSource))()
local a=player(); localPlayers={a}
tick(); assert(added==1 and removed==0, "equip creates one light")
assert(cell.last.radius==3 and cell.last.r>cell.last.g and cell.last.g>cell.last.b)
tick(); assert(added==1, "stationary player retains light")
a.x=10.8; tick(); assert(added==1, "movement inside tile retains light")
a.x=11.1; tick(); assert(added==2 and removed==1, "tile crossing moves light")
a.mask=false; tick(); assert(removed==2, "unequip clears light")
a.mask=true; tick(); assert(added==3)
a.dead=true; tick(); assert(removed==3, "death clears light")
a.dead=false; client=true
local b=player(); b.x=12; remotePlayers={a,b}
tick(); assert(added==5, "local+remote without duplicate local light")
b.x=100; tick(); assert(removed==4, "far remote clears light")
b.x=12; tick(); assert(added==6)
remotePlayers={a}; tick(); assert(removed==5, "remote disconnect clears light")
a.z=1; tick(); assert(added==7 and removed==6, "floor change moves local light")
handlers.OnDisconnect(); assert(removed==7, "disconnect clears all lights")
tick(); assert(added==8)
handlers.OnMainMenuEnter(); assert(removed==8, "main menu clears lights")
handlers.OnGameStart(); tick(); assert(added==9, "new game restarts tracking")
handlers.OnDisconnect()
local switchAdded, switchRemoved = added, removed
a.maskType="RZHalloween.RZHW_PumpkinHeadOff"
tick(); assert(added==switchAdded, "unlit variant emits no light")
a.maskType="RZHalloween.RZHW_PumpkinHead"
tick(); assert(added==switchAdded+1, "turning on restores light")
a.maskType="RZHalloween.RZHW_PumpkinHeadOff"
tick(); assert(removed==switchRemoved+1, "turning off removes existing light")
a.maskType=nil
local previousAdded, previousRemoved = added, removed
a.loaded=false; tick(); assert(added==previousAdded, "unloaded character creates no light")
a.loaded=true; tick(); assert(added==previousAdded+1)
local oldCell=cell
cell=nil; tick(); assert(removed==previousRemoved+1, "world unload clears lights")
cell=oldCell
-- Optional Viewpoint bridge replaces the tile lamp, preserving the switch.
a.loaded=true; a.maskType=nil
local nativeAvailable=true
local pendingNative, committedNative={},{}
RZHWViewpointLights={
    available=function() return nativeAvailable end,
    begin=function() pendingNative={} end,
    add=function(p) pendingNative[#pendingNative+1]=p end,
    commit=function() committedNative=pendingNative end,
    clear=function() pendingNative={}; committedNative={} end,
}
local beforeNative=added
tick(); assert(added==beforeNative and #committedNative==1, "Viewpoint replaces tile light")
a.maskType="RZHalloween.RZHW_PumpkinHeadOff"
tick(); assert(#committedNative==0, "switch off clears native light")
a.maskType=nil
tick(); assert(#committedNative==1, "switch on restores native light")
handlers.OnDisconnect(); assert(#committedNative==0, "disconnect clears native light")
nativeAvailable=false
tick(); assert(added==beforeNative+1, "unavailable bridge falls back to vanilla light")
assert(#committedNative==0, "isometric clears the old native batch")
local isoAdded, isoRemoved=added,removed
nativeAvailable=true
tick(); assert(added==isoAdded and removed==isoRemoved+1 and #committedNative==1, "return to 3D replaces isometric lamp")
nativeAvailable=false
tick(); assert(added==isoAdded+1 and #committedNative==0, "return to isometric restores lamp repeatedly")
a.maskType="RZHalloween.RZHW_PumpkinHeadOff"
tick(); assert(removed==isoRemoved+2, "switch remains functional in isometric")
handlers.OnDisconnect()
RZHWViewpointLights=nil
handlers={}; server=true
assert(loadstring(moduleSource))()
assert(handlers.OnTick==nil, "dedicated server registers no rendering hooks")
print("PASS: pumpkin equip/unequip, warm light, stable allocation, movement, death, MP deduplication, distance, disconnect, floor changes and server guard")
