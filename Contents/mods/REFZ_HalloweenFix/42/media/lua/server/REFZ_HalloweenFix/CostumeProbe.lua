--[[ REFZ_HalloweenFix: the server's answer to the clients' costume probes (ResolveCostumeVisuals).

  Every client keeps asking the server, in batches of up to 32 OnlineIDs, whether the zombies it sees wear
  a Halloween costume, and it keeps asking with the event off. For every batch the original handler went
  through the whole loaded zombie list (thousands of zombies, a protected call per zombie) to find them.

  Here the zombies are found through an OnlineID index (rebuilt at most once a second, and on a miss at
  most once a tick; every hit is checked against the zombie's current OnlineID). When none of the zombies
  asked about carries any Halloween state, the answer is built here, the same one the original sends for
  them; as soon as one does (a costume, a queued spawn, a persistence trial), the whole batch goes to the
  original handler, unchanged. Any error here also falls back to the original. ]]
if isClient() and not isServer() then return end
require "HalloweenEvent/HalloweenEvent_Server"

local HWE = HalloweenEvent
local Server = HWE and HWE.Server
if Server == nil or type(Server.handleAdminCommand) ~= "function" or Server._refzFastProbe then return end

local original = Server.handleAdminCommand
local MAX_IDS = 32
local NEAR_SQ = 10000         -- the original's nearPlayer: within 100 tiles
local INDEX_MAX_AGE_MS = 1000

local tick = 0
local index = {}
local indexTick = -1
local indexAt = -INDEX_MAX_AGE_MS

local function nowMs()
    return getTimestampMs and getTimestampMs() or 0
end

local function rebuild()
    index = {}
    local cell = getCell and getCell()
    local list = cell and cell:getZombieList()
    if list then
        for i = 0, list:size() - 1 do
            local zombie = list:get(i)
            local id = zombie and tonumber(zombie:getOnlineID())
            -- the first zombie with an id wins, as in the original's list walk
            if id and index[id] == nil then index[id] = zombie end
        end
    end
    indexTick = tick
    indexAt = nowMs()
end

local function lookup(id)
    local zombie = index[id]
    if zombie ~= nil and tonumber(zombie:getOnlineID()) == id then return zombie end
    if indexTick ~= tick then
        rebuild()
        zombie = index[id]
        if zombie ~= nil and tonumber(zombie:getOnlineID()) == id then return zombie end
    end
    return nil
end

local function near(player, zombie)
    local px, py = tonumber(player:getX()), tonumber(player:getY())
    local zx, zy = tonumber(zombie:getX()), tonumber(zombie:getY())
    if not px or not py or not zx or not zy then return false end
    return (px - zx) ^ 2 + (py - zy) ^ 2 <= NEAR_SQ
end

local function carriesHalloweenState(md)
    return md.HalloweenEventCostumeID ~= nil
        or md.HalloweenEventMatrixTrialID ~= nil
        or md.HalloweenEventSpawnQueued == true
end

-- The answer for a batch with no Halloween zombie in it, or nil to leave the batch to the original.
local function plainAnswer(player, args)
    if nowMs() - indexAt >= INDEX_MAX_AGE_MS then rebuild() end
    local found, missing, order = {}, {}, {}
    for i = 1, math.min(#args.IDs, MAX_IDS) do
        local id = tonumber(args.IDs[i])
        if id and id >= 0 and found[id] == nil and missing[id] == nil then
            local zombie = lookup(id)
            if zombie ~= nil and zombie:isAlive() == true and near(player, zombie) then
                local md = zombie:getModData()
                if md and carriesHalloweenState(md) then return nil end
                local entry = { OnlineID = id, Found = true }
                if md then entry.Pending = false end   -- the original: Pending = md and md.HalloweenEventSpawnQueued == true
                found[id] = entry
            else
                missing[id] = true
            end
            order[#order + 1] = id
        end
    end
    local result = {}
    for _, id in ipairs(order) do
        if found[id] then result[#result + 1] = found[id] end
    end
    for _, id in ipairs(order) do
        if missing[id] then result[#result + 1] = { OnlineID = id, Found = false } end
    end
    return result
end

Server.handleAdminCommand = function(command, player, args)
    if command ~= "ResolveCostumeVisuals" or not player or type(args) ~= "table"
        or type(args.IDs) ~= "table" or not tonumber(args.RequestID) then
        return original(command, player, args)
    end
    local ok, result = pcall(plainAnswer, player, args)
    if not ok or result == nil then return original(command, player, args) end
    if type(sendServerCommand) == "function" then
        pcall(sendServerCommand, player, HWE.MOD_ID, "CostumeVisualBatch", { Entries = result, RequestID = args.RequestID })
    end
    return true
end
Server._refzFastProbe = true

Events.OnTick.Add(function() tick = tick + 1 end)
