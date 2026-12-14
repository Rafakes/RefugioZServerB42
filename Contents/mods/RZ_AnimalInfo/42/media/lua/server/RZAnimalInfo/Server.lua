--[[ RZAnimalInfo/Server.lua ----------------------------------------------------------------------

    Unico handler do mod no servidor: "cooldown" (dias que faltam do intervalo apos o parto de UMA
    femea). Sem evento periodico, sem broadcast: responde so a quem pediu.
    Protecoes: 1 pedido a cada 2 s por jogador; animal precisa existir e estar a ate 15 quadrados.
]]

if isClient() then return end

local MODULE = "RZAnimalInfo"
local MIN_INTERVAL_MS = 2000
local MAX_DIST = 15

local lastByPlayer = {}   -- [username] = ms

local function now()
    return getTimestampMs()
end

local function onClientCommand(module, command, player, args)
    if module ~= MODULE or command ~= "cooldown" then return end
    if not player or type(args) ~= "table" then return end
    local id = tonumber(args.onlineID)
    if not id then return end

    local who = player:getUsername() or tostring(player:getOnlineID())
    local t = now()
    if lastByPlayer[who] and t - lastByPlayer[who] < MIN_INTERVAL_MS then return end
    lastByPlayer[who] = t

    local animal = getAnimal and getAnimal(id)
    if not animal then return end
    local dx, dy = animal:getX() - player:getX(), animal:getY() - player:getY()
    if dx * dx + dy * dy > MAX_DIST * MAX_DIST then return end

    local ok, v = pcall(function() return animal:getData():getLastPregnancyPeriod() end)
    local days = ok and tonumber(v) or 0
    sendServerCommand(player, MODULE, "cooldown", { animalID = animal:getAnimalID(), days = days })
end
Events.OnClientCommand.Add(onClientCommand)

local function onPlayerDisconnect(player)
    if player and player.getUsername then lastByPlayer[player:getUsername()] = nil end
end
if Events.OnPlayerDisconnect then Events.OnPlayerDisconnect.Add(onPlayerDisconnect) end
