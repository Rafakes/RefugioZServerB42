-- ============================================================
-- TsT_ShopNpc.lua - The shop as an NPC (optional)
-- Mod: The Survival Triade | Build 42
--
-- With the sandbox option TheSurvivalTriade.ShopNpcEnabled on, the shop
-- leaves the mission board and is kept by shopkeeper NPCs of the NPCZ mod:
-- an admin places them (admin panel, "Loja" tab), players talk to one to
-- open the same catalog, and the server only accepts a purchase from a
-- player standing near one.
--
-- The shop is "by NPC" only while ALL of this holds, checked here on the
-- server and told to the clients (command "Mode"):
--   * the sandbox option is on;
--   * NPCZ is installed and enabled;
--   * at least one shopkeeper is alive.
-- Otherwise the shop stays on the board exactly as before - so a server is
-- never left without a shop because the option was switched on before a
-- shopkeeper was placed, because NPCZ was turned off, or because the only
-- shopkeeper died.
--
-- Self-contained, like TsT_WeekendEvent.lua: own network module
-- ("TsT_ShopNpc"), own OnClientCommand listener. Deleting this file and
-- client/TsT_ShopNpcClient.lua puts the shop back on the board for good.
-- Only NPCZ's public API is used, with one exception noted at keepPaid.
-- ============================================================

if isClient() then return end

TsT = TsT or {}
TsT.ShopNpc = TsT.ShopNpc or {}
local Shop = TsT.ShopNpc

local MODULE = "TsT_ShopNpc"
-- Every shopkeeper is hired under this owner key; it is also stamped on the
-- body, which is how the client knows whom to offer "Abrir loja" on.
local OWNER = "tst:shop"
local ACTION = "tstShop"
-- How close (tiles) a player must be to a shopkeeper for a purchase to go
-- through. Wider than NPCZ's own talk range on purpose: the player talked to
-- the NPC to open the shop, then may shuffle a little while browsing it.
local BUY_RANGE = 10
-- An admin's "remove" takes the nearest shopkeeper within this many tiles.
local REMOVE_RANGE = 15
local REGISTER_MAX_ATTEMPTS = 10

local registerAttempts = 0
-- What the clients were last told, to broadcast only when it changes.
local lastActive = nil

local function sandboxOn()
    local sb = SandboxVars and SandboxVars.TheSurvivalTriade or nil
    return sb ~= nil and sb.ShopNpcEnabled == true
end

-- NPCZ's API, or nil while the mod is missing or disabled by its own sandbox.
local function npczApi()
    if NPCZ and NPCZ.API and NPCZ.API.ready and NPCZ.API.ready() then return NPCZ.API end
    return nil
end

-- Living shopkeepers. Dead ones and ones that walked off stay on NPCZ's books
-- for a while, so they are filtered out here.
local function keepers()
    local out = {}
    local API = npczApi()
    if not API then return out end
    local ok, records = pcall(API.forOwner, OWNER)
    if not ok or type(records) ~= "table" then return out end
    for _, record in pairs(records) do
        local state = record.state
        local gone = NPCZ.STATE ~= nil and (state == NPCZ.STATE.DEAD or state == NPCZ.STATE.GONE)
        if not gone then table.insert(out, record) end
    end
    return out
end

-- Horizontal distance (tiles) and floors between a player and an NPC, or nil
-- when NPCZ cannot say where the NPC is.
local function distanceTo(player, record)
    local API = npczApi()
    if not API then return nil end
    local x, y, z = nil, nil, nil
    pcall(function() x, y, z = API.position(record) end)
    x, y = tonumber(x), tonumber(y)
    if not x or not y then return nil end
    local dx, dy = player:getX() - x, player:getY() - y
    return math.sqrt(dx * dx + dy * dy), math.abs((tonumber(player:getZ()) or 0) - (tonumber(z) or 0))
end

local function nearestKeeper(player, maxRange)
    local best, bestDistance = nil, nil
    for _, record in ipairs(keepers()) do
        local distance, floors = distanceTo(player, record)
        if distance and floors <= 1 and distance <= maxRange and (not bestDistance or distance < bestDistance) then
            best, bestDistance = record, distance
        end
    end
    return best
end

-- Is the shop currently kept by NPCs? See the header for the three conditions.
function Shop.isActive()
    return sandboxOn() and #keepers() > 0
end

-- Gate for TsT.MissionManager.comprarItem: true when the purchase may go on,
-- or false plus the message for the player.
function Shop.canBuy(player)
    if not Shop.isActive() then return true end
    if nearestKeeper(player, BUY_RANGE) then return true end
    return false, "As compras agora sao feitas com um lojista. Va ate um para comprar."
end

-- ------------------------------------------------------------
-- Telling the clients
-- ------------------------------------------------------------

local function sendMode(player)
    sendServerCommand(player, MODULE, "Mode", { active = Shop.isActive() })
end

local function broadcastMode()
    local active = Shop.isActive()
    lastActive = active
    local sent = false
    pcall(function()
        local players = getOnlinePlayers and getOnlinePlayers() or nil
        if players then
            for i = 0, players:size() - 1 do
                sendServerCommand(players:get(i), MODULE, "Mode", { active = active })
                sent = true
            end
        end
    end)
    -- Singleplayer has no online list.
    if not sent then
        pcall(function()
            local player = getSpecificPlayer and getSpecificPlayer(0) or nil
            if player then sendServerCommand(player, MODULE, "Mode", { active = active }) end
        end)
    end
end

-- ------------------------------------------------------------
-- Keeping the shopkeepers at their post
-- ------------------------------------------------------------

-- NPCZ's people eat, and leave when they starve. A shopkeeper belongs to the
-- server rather than to a faction that would feed them, so the pantry is
-- topped up from here (public API: API.supply).
local function keepFed(API, record)
    local supplies = record.supplies or {}
    if (tonumber(supplies.food) or 0) < 20 or (tonumber(supplies.water) or 0) < 20 then
        pcall(API.supply, record, 40, 40)
    end
end

-- Same for wages: with NPCZ's DailyWage sandbox option above zero, an unpaid
-- NPC walks off. NPCZ.API has no call to pay one, so this is the ONE place
-- that reaches past the public API, into NPCZ.Needs - guarded, so a future
-- NPCZ that renames it just leaves the shopkeeper to NPCZ's own wage rules.
local function keepPaid(record)
    pcall(function()
        local Needs = NPCZ.Needs
        if not (Needs and Needs.wage and Needs.pay and Needs.walletDays) then return end
        local wage = Needs.wage()
        if wage <= 0 then return end
        if (Needs.walletDays(record) or 0) < 2 then Needs.pay(record, wage * 7) end
    end)
end

local function upkeep()
    local API = npczApi()
    if not API then return end
    for _, record in ipairs(keepers()) do
        keepFed(API, record)
        keepPaid(record)
    end
end

-- ------------------------------------------------------------
-- Placing and removing (admin)
-- ------------------------------------------------------------

-- Hires a shopkeeper where the admin stands. Returns ok, message.
function Shop.place(player)
    if not sandboxOn() then
        return false, "Ative a opcao de sandbox \"Loja por NPC\" antes de colocar um lojista."
    end
    local API = npczApi()
    if not API then return false, "O mod NPCZ nao esta ativo neste servidor." end

    local username = "?"
    pcall(function() username = tostring(player:getUsername() or "?") end)
    local record, err = API.hire({
        x = player:getX(), y = player:getY(), z = player:getZ(),
        dir = "S",
        role = "trader",
        owner = OWNER,
        label = "Lojista - Survival Triade",
        meta = { tstShop = true, placedBy = username },
        -- As tough as NPCZ allows: there is no "cannot die" switch, and a dead
        -- shopkeeper means an admin has to come back and place another.
        hp = 50,
        damageCut = 0.9,
        food = 40,
        water = 40,
    })
    if not record then
        return false, "Nao foi possivel criar o lojista (" .. tostring(err or "erro") .. ")."
    end
    keepPaid(record)
    broadcastMode()
    print("[TsT] Lojista colocado por " .. username .. ": " .. tostring(record.name) .. " (" .. tostring(record.id) .. ")")
    return true, "Lojista colocado: " .. tostring(record.name) .. "."
end

-- Dismisses the shopkeeper nearest to the admin. Returns ok, message.
function Shop.removeNearest(player)
    local API = npczApi()
    if not API then return false, "O mod NPCZ nao esta ativo neste servidor." end
    local record = nearestKeeper(player, REMOVE_RANGE)
    if not record then
        return false, "Nenhum lojista a menos de " .. tostring(REMOVE_RANGE) .. " tiles de voce."
    end
    local name = tostring(record.name)
    local ok = false
    pcall(function() ok = API.dismiss(record.id, "removido pelo admin (Survival Triade)") == true end)
    if not ok then return false, "Nao foi possivel remover " .. name .. "." end
    broadcastMode()
    return true, "Lojista removido: " .. name .. "."
end

function Shop.count()
    return #keepers()
end

-- ------------------------------------------------------------
-- NPCZ wiring
-- ------------------------------------------------------------

-- "Abrir loja" on a shopkeeper. NPCZ has already checked that the player is
-- within talking range before this runs; the answer goes back to the client
-- through NPCZ (TsT_ShopNpcClient.lua opens the shop on ok).
local function onShopAction(player, record)
    if tostring(record.owner or "") ~= OWNER then return false, "nao_lojista" end
    if not sandboxOn() then return false, "loja_desativada" end
    local data = TsT.ProgressionManager.ensurePlayerData(player)
    if data.stage ~= "advanced" then return false, "sobrevivente" end
    return true, "ok"
end

-- NPCZ may load after this file. onAction replaces a handler of the same
-- name, so registering again after a reload is harmless.
local function tryRegister()
    if not (NPCZ and NPCZ.API and NPCZ.API.onAction) then return false end
    local ok, accepted = pcall(NPCZ.API.onAction, ACTION, function(player, record, payload)
        return onShopAction(player, record, payload)
    end)
    return ok and accepted == true
end

local registered = tryRegister()

local function everyMinute()
    if not registered and registerAttempts < REGISTER_MAX_ATTEMPTS then
        registerAttempts = registerAttempts + 1
        registered = tryRegister()
    end
    -- A shopkeeper dying, walking off or being dismissed from NPCZ's own
    -- admin tools all change who keeps the shop; pick that up here.
    if Shop.isActive() ~= lastActive then broadcastMode() end
end

Events.EveryOneMinute.Add(everyMinute)
Events.EveryTenMinutes.Add(upkeep)

-- ------------------------------------------------------------
-- Client commands
-- ------------------------------------------------------------

local function isAdminPlayer(player)
    if not player then return false end
    local ok, access = pcall(function() return player:getAccessLevel() end)
    if not ok then return false end
    access = string.lower(tostring(access or ""))
    return access == "admin" or access == "moderator"
end

local function sendAdminResult(player, ok, msg)
    sendServerCommand(player, MODULE, "AdminResult", {
        ok = ok == true,
        msg = tostring(msg or ""),
        count = Shop.count(),
        sandbox = sandboxOn(),
        npcz = npczApi() ~= nil,
    })
end

local function onClientCommand(module, command, player, args)
    if module ~= MODULE then return end
    if not player then return end

    if command == "RequestMode" then
        sendMode(player)
        return
    end

    if command ~= "AdminPlace" and command ~= "AdminRemove" and command ~= "AdminStatus" then return end
    if not isAdminPlayer(player) then
        print("[TsT] Acao de lojista negada para " .. tostring(player:getUsername()) .. " (" .. tostring(command) .. ")")
        sendAdminResult(player, false, "Permissao negada.")
        return
    end

    if command == "AdminStatus" then
        sendAdminResult(player, true, "")
    elseif command == "AdminPlace" then
        sendAdminResult(player, Shop.place(player))
    else
        sendAdminResult(player, Shop.removeNearest(player))
    end
end

Events.OnClientCommand.Add(onClientCommand)
