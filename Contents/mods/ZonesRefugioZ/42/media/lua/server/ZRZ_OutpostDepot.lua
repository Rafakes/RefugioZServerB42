-- Zones Refugio Z: o deposito do outpost, metade do servidor.
--
-- Os membros da faccao dona guardam gasolina (em litros) e sucata eletronica
-- num deposito do outpost, pela aba "Deposito" do gerenciador. O encarregado
-- (ZRZ_OutpostNPCServer tendGenerator) tira dali, antes do que carrega, para
-- abastecer e consertar o gerador.
--
-- O deposito tem teto baixo de proposito (sandbox DepotMaxFuelLitres e
-- DepotMaxScrap, padrao 40 L e 10 sucatas): ajuda, mas nao dispensa ninguem de
-- voltar com mais.
--
-- Fica em runtime.depot = { fuel = litros, parts = sucatas }, que ja viaja no
-- detalhe do outpost para quem e da faccao.
--
-- Wire (module ZonesRefugioZOutpostDepot):
--   requestDepositOutpostDepot { outpostId, kind = "fuel" | "parts" }
--     guarda tudo o que couber do inventario (mochilas incluidas).

if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._outpostDepotLoaded then return end
ZRZ._outpostDepotLoaded = true

ZRZ.Outposts = ZRZ.Outposts or {}
ZRZ.Outposts.Depot = ZRZ.Outposts.Depot or {}
local Depot = ZRZ.Outposts.Depot

Depot.MODULE = "ZonesRefugioZOutpostDepot"
Depot.FLUID = "Petrol"
Depot.PART = "Base.ElectronicsScrap"
local EPSILON = 0.001

local function server()
    return ZRZ.Outposts and ZRZ.Outposts.Server or nil
end

function Depot.limits()
    local options = ZRZ.getOutpostNPCOptions and ZRZ.getOutpostNPCOptions() or {}
    return tonumber(options.depotMaxFuelLitres) or 40, math.floor(tonumber(options.depotMaxScrap) or 10)
end

--- O deposito deste runtime, criado se faltar e sempre com numeros validos.
function Depot.of(runtime)
    if type(runtime) ~= "table" then return nil end
    if type(runtime.depot) ~= "table" then runtime.depot = {} end
    local depot = runtime.depot
    depot.fuel = math.max(0, tonumber(depot.fuel) or 0)
    depot.parts = math.max(0, math.floor(tonumber(depot.parts) or 0))
    return depot
end

-- ------------------------------------------------------------- inventario

local function eachItem(player)
    local items = {}
    local inventory = player and player.getInventory and player:getInventory() or nil
    if inventory == nil then return items end
    local function walk(container, depth)
        local ok, list = pcall(function() return container:getItems() end)
        if not ok or list == nil then return end
        for index = 0, list:size() - 1 do
            local item = list:get(index)
            if item then
                items[#items + 1] = { item = item, container = container }
                if depth < 3 and item.getInventory then
                    local okInv, inner = pcall(function() return item:getInventory() end)
                    if okInv and inner then walk(inner, depth + 1) end
                end
            end
        end
    end
    walk(inventory, 0)
    return items
end

local function petrolIn(item)
    local ok, container = pcall(function() return item.getFluidContainer and item:getFluidContainer() or nil end)
    if not ok or container == nil then return nil, 0 end
    local okAmount, amount = pcall(function() return container:getAmount() end)
    amount = okAmount and tonumber(amount) or 0
    if amount <= EPSILON then return nil, 0 end
    local okFluid, name = pcall(function()
        local fluid = container:getPrimaryFluid()
        return fluid and fluid:getFluidTypeString() or ""
    end)
    if not okFluid or tostring(name) ~= Depot.FLUID then return nil, 0 end
    return container, amount
end

local function isPart(item)
    local ok, fullType = pcall(function() return item:getFullType() end)
    return ok and fullType == Depot.PART
end

--- Quanto deste tipo o jogador carrega: litros de gasolina ou sucatas.
function Depot.carried(player, kind)
    local total = 0
    for _, entry in ipairs(eachItem(player)) do
        if kind == "fuel" then
            local _, amount = petrolIn(entry.item)
            total = total + amount
        elseif isPart(entry.item) then
            total = total + 1
        end
    end
    return total
end

local function syncItem(player, item)
    pcall(function() item:syncItemFields() end)
    if sendItemStats then pcall(sendItemStats, item) end
end

local function takeFuel(player, room)
    local taken = 0
    for _, entry in ipairs(eachItem(player)) do
        if room - taken <= EPSILON then break end
        local container, amount = petrolIn(entry.item)
        if container then
            local take = math.min(amount, room - taken)
            local ok = pcall(function() container:adjustAmount(amount - take) end)
            if ok then
                taken = taken + take
                syncItem(player, entry.item)
            end
        end
    end
    return taken
end

local function takeParts(player, room)
    local taken = 0
    for _, entry in ipairs(eachItem(player)) do
        if taken >= room then break end
        if isPart(entry.item) then
            local ok = pcall(function()
                entry.container:Remove(entry.item)
                if sendRemoveItemFromContainer then sendRemoveItemFromContainer(entry.container, entry.item) end
            end)
            if ok then taken = taken + 1 end
        end
    end
    return taken
end

-- --------------------------------------------------------------- deposito

local function fmt(litres) return string.format("%.1f", tonumber(litres) or 0) end

function Depot.deposit(player, args)
    local S = server()
    if S == nil or not S.isReady() then return end
    if S.outpostsEnabled and not S.outpostsEnabled() then S.reject(player, "system_disabled") return end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local kind = args and args.kind == "parts" and "parts" or (args and args.kind == "fuel" and "fuel" or nil)
    if kind == nil then return end
    local definition, runtime = S.getOutpostState(outpostId)
    if definition == nil or runtime == nil then S.reject(player, "outpost_not_found") return end
    if runtime.status ~= "owned" or not S.canPlayerManageOutpost(player, runtime) then
        S.reject(player, "not_outpost_owner", "Player cannot manage this outpost")
        return
    end
    if not S.playerInsideOutpost(player, definition) then
        S.reject(player, "player_not_in_outpost", "Player is not inside the outpost area")
        return
    end

    local depot = Depot.of(runtime)
    local maxFuel, maxParts = Depot.limits()
    if kind == "fuel" then
        local room = maxFuel - depot.fuel
        if room <= EPSILON then
            S.reject(player, "depot_full_fuel", "O deposito ja tem " .. fmt(depot.fuel) .. " L (maximo " .. fmt(maxFuel) .. " L)",
                { fmt(maxFuel) })
            return
        end
        local taken = takeFuel(player, room)
        if taken <= EPSILON then
            S.reject(player, "depot_no_fuel", "Voce nao carrega gasolina")
            return
        end
        depot.fuel = math.min(maxFuel, depot.fuel + taken)
        S.commit("depot_deposit_fuel", player, outpostId, fmt(taken))
        S.info(player, "Guardado: " .. fmt(taken) .. " L de gasolina", "UI_ZRZ_Depot_GotFuel",
            { fmt(taken), fmt(depot.fuel), fmt(maxFuel) })
    else
        local room = maxParts - depot.parts
        if room <= 0 then
            S.reject(player, "depot_full_parts", "O deposito ja tem " .. depot.parts .. " sucatas (maximo " .. maxParts .. ")",
                { tostring(maxParts) })
            return
        end
        local taken = takeParts(player, room)
        if taken <= 0 then
            S.reject(player, "depot_no_parts", "Voce nao carrega sucata eletronica")
            return
        end
        depot.parts = depot.parts + taken
        S.commit("depot_deposit_parts", player, outpostId, tostring(taken))
        S.info(player, "Guardado: " .. taken .. " sucata(s) eletronica(s)", "UI_ZRZ_Depot_GotParts",
            { tostring(taken), tostring(depot.parts), tostring(maxParts) })
    end
end

-- ------------------------------------------------------- para o encarregado

--- Tira ate `litres` de gasolina do deposito; devolve quanto saiu.
function Depot.drawFuel(runtime, litres)
    local depot = Depot.of(runtime)
    if depot == nil then return 0 end
    local take = math.max(0, math.min(depot.fuel, tonumber(litres) or 0))
    depot.fuel = depot.fuel - take
    if depot.fuel < EPSILON then depot.fuel = 0 end
    return take
end

--- Usa uma sucata do deposito; true se havia.
function Depot.usePart(runtime)
    local depot = Depot.of(runtime)
    if depot == nil or depot.parts <= 0 then return false end
    depot.parts = depot.parts - 1
    return true
end

-- -------------------------------------------------------------------- wire

local function onClientCommand(module, command, player, args)
    if module ~= Depot.MODULE then return end
    args = type(args) == "table" and args or {}
    if command == "requestDepositOutpostDepot" then
        local ok, err = pcall(Depot.deposit, player, args)
        if not ok then ZRZ.log("ERROR", "outpost depot deposit: " .. tostring(err)) end
    end
end

Events.OnClientCommand.Add(onClientCommand)
