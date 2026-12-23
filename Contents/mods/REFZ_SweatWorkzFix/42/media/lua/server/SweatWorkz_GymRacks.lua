--[[ REFZ_SweatWorkzFix: replaces SweatWorkz's own media/lua/server/SweatWorkz_GymRacks.lua (same path, loaded
  after it), keeping what it does: a half rack or a dumbbell rack the map placed inside a building with a gym
  room is stocked once when it first loads (a barbell on the half rack, 23-30 dumbbells on the dumbbell rack),
  flagged swzGymInit; a rack a player places is flagged at once and never stocked.

  What changes is the cost. The original looked at every object of every square the server loads (two sprite
  name reads and prefix checks per object), several thousand squares a second while players travel. Here:
    * the game finds the racks: it matches the sprite of every object it loads in Java (MapObjects), so no Lua
      runs for a square without one;
    * a rack outside a building is skipped (it is never stocked);
    * whether a building has a gym room is read once per building;
    * a sprite name is matched against the rack sheets once, then remembered.
  Racks outside gym buildings are no longer flagged swzGymInit. That flag only stops a rack being stocked a
  second time; a rack that leaves its building does so by being picked up and placed again, and placing it
  flags it (OnObjectAdded, below), so nothing can be stocked that the original would not have stocked.
  Original logic by Trav (SweatWorkz); this file is our rewrite of it for the Refugio Z server. ]]
require "SweatWorkz_HalfRack"
require "SweatWorkz_DumbbellRack"

local HR, DR = SweatWorkzHalfRack, SweatWorkzDumbbellRack
local GYM_ROOMS = { gym = true, gymstorage = true, gym_lockers = true }

local function inGym(sq)
    local b = sq and sq:getBuilding()
    local def = b and b:getDef()
    local rooms = def and def:getRooms()
    if not rooms then return false end
    for i = 0, rooms:size() - 1 do
        if GYM_ROOMS[rooms:get(i):getName()] then return true end
    end
    return false
end

local function flagged(parts)
    for _, o in ipairs(parts) do
        if o:getModData().swzGymInit then return true end
    end
    return false
end

local function setFlag(parts)
    for _, o in ipairs(parts) do
        o:getModData().swzGymInit = true
        if isServer() then o:transmitModData() end
    end
end

local function stockHalfRack(obj)
    local parts = HR.parts(obj)
    if not parts or flagged(parts) then return end
    if inGym(obj:getSquare()) and not HR.isLoaded(obj) then
        parts[1]:getModData().swzBarbellType = "Base.BarBell"
        HR.setLoaded(parts, true)
    end
    setFlag(parts)
end

local function stockDumbbellRack(obj)
    local parts = DR.parts(obj)
    if not parts or flagged(parts) then return end
    if inGym(obj:getSquare()) then
        local list = DR.stored(parts)
        local want = ZombRand(23, DR.MAX + 1)          -- 23..30
        while #list < want do table.insert(list, { t = "Base.DumbBell" }) end
        DR.refresh(parts)
    end
    setFlag(parts)
end

-- BuildingDef -> true / false: has a gym room. Room names come from the map and never change.
local gymBuilding = {}

local function squareInGymBuilding(sq)
    local building = sq:getBuilding()
    if building == nil then return false end
    local def = building:getDef()
    if def == nil then return false end
    local known = gymBuilding[def]
    if known == nil then
        known = inGym(sq)
        gymBuilding[def] = known
    end
    return known
end

-- sprite name -> "hr" / "dr" / false
local RACK_HR, RACK_DR = "hr", "dr"
local rackKind = {}

local function startsWithAny(name, sheets)
    for _, sh in ipairs(sheets) do
        if string.sub(name, 1, #sh) == sh and tonumber(string.sub(name, #sh + 1)) then return true end
    end
    return false
end

local function kindOfSpriteName(name)
    local kind = rackKind[name]
    if kind == nil then
        if startsWithAny(name, HR.SHEETS) then
            kind = RACK_HR
        elseif startsWithAny(name, DR.SHEETS) then
            kind = RACK_DR
        else
            kind = false
        end
        rackKind[name] = kind
    end
    return kind
end

local function onLoadSquare(sq)
    if isClient() or sq == nil then return end
    if not squareInGymBuilding(sq) then return end
    local objs = sq:getObjects()
    for i = 0, objs:size() - 1 do
        local o = objs:get(i)
        local spr = o and o:getSprite()
        local name = spr and spr:getName()
        if name then
            local kind = kindOfSpriteName(name)
            if kind == RACK_HR then stockHalfRack(o); return end
            if kind == RACK_DR then stockDumbbellRack(o); return end
        end
    end
end

-- The sheets have 32 and 48 tiles; asking for more costs nothing.
local LAST_TILE = 127
local PRIORITY = 5

local function onLoadRack(obj)
    onLoadSquare(obj:getSquare())
end

for _, sheets in ipairs({ HR.SHEETS, DR.SHEETS }) do
    for _, sheet in ipairs(sheets) do
        for i = 0, LAST_TILE do
            MapObjects.OnLoadWithSprite(sheet .. i, onLoadRack, PRIORITY)
        end
    end
end

-- a rack a player puts down is never auto-stocked
local function onObjectAdded(obj)
    if isClient() or not obj then return end
    if HR.index(obj) or DR.index(obj) then
        obj:getModData().swzGymInit = true
    end
end
Events.OnObjectAdded.Add(onObjectAdded)
