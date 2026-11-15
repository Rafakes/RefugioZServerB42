-- ============================================================
-- TsT_ShopNpcClient.lua - The shop as an NPC, client side
-- Mod: The Survival Triade | Build 42
--
-- Counterpart of server/TsT_ShopNpc.lua (read its header first). Here:
--   * TsT.ShopNpc.active mirrors what the server last said about who keeps
--     the shop; the mission board hides its "Loja" entry while it is true;
--   * shopkeeper NPCs get an "Abrir loja" entry in NPCZ's interaction panel,
--     which asks the server and, on a yes, opens the board on the shop page;
--   * the admin panel's place / remove buttons go through here.
--
-- Deleting this file and its server counterpart puts the shop back on the
-- board for good.
-- ============================================================

if isServer() and not isClient() then return end

TsT = TsT or {}
TsT.ShopNpc = TsT.ShopNpc or {}
local Shop = TsT.ShopNpc

local MODULE = "TsT_ShopNpc"
local OWNER = "tst:shop"
local ACTION = "tstShop"

-- False until the server says otherwise: the board keeps its own shop entry
-- until then, so a slow first answer never hides a shop that is still there.
Shop.active = Shop.active == true
-- Last admin status the server sent: { count, sandbox, npcz }.
Shop.adminStatus = Shop.adminStatus or nil

local wired = false
local wireAttempts = 0
local modeKnown = false

local function halo(player, text, r, g, b)
    if player and player.HaloText then player:HaloText(text, r or 255, g or 255, b or 255) end
end

local function txt(key, fallback)
    if getText and key then
        local value = getText(key)
        if value and value ~= "" and value ~= key then return value end
    end
    return fallback
end

local function refreshBoards()
    if TsT_MissionBoard and TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
    if TsT_AdminWindow and TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
end

function Shop.requestMode()
    local player = getPlayer()
    if player and isClient() then sendClientCommand(player, MODULE, "RequestMode", {}) end
end

-- ------------------------------------------------------------
-- Admin (called by the admin panel's "Loja" tab)
-- ------------------------------------------------------------

local function applyAdminResult(result)
    Shop.adminStatus = {
        count = tonumber(result.count) or 0,
        sandbox = result.sandbox == true,
        npcz = result.npcz == true,
    }
    local player = getPlayer()
    local msg = tostring(result.msg or "")
    if msg ~= "" then
        if result.ok then halo(player, msg, 120, 255, 140) else halo(player, msg, 255, 120, 90) end
    end
    refreshBoards()
end

-- In multiplayer the server answers with "AdminResult". In singleplayer the
-- server file runs in this same Lua state, so it is called directly.
local function adminCall(command, directFn)
    local player = getPlayer()
    if not player then return end
    if isClient() then
        sendClientCommand(player, MODULE, command, {})
        return
    end
    local ok, msg = true, ""
    if directFn then ok, msg = directFn(player) end
    applyAdminResult({
        ok = ok,
        msg = msg,
        count = Shop.count and Shop.count() or 0,
        sandbox = SandboxVars ~= nil and SandboxVars.TheSurvivalTriade ~= nil and SandboxVars.TheSurvivalTriade.ShopNpcEnabled == true,
        npcz = NPCZ ~= nil and NPCZ.API ~= nil,
    })
    Shop.active = Shop.isActive ~= nil and Shop.isActive() == true
    refreshBoards()
end

function Shop.adminPlace() adminCall("AdminPlace", Shop.place) end
function Shop.adminRemove() adminCall("AdminRemove", Shop.removeNearest) end
function Shop.adminRequestStatus() adminCall("AdminStatus", nil) end

-- ------------------------------------------------------------
-- Server commands
-- ------------------------------------------------------------

local function onServerCommand(module, command, args)
    if module ~= MODULE then return end
    args = args or {}

    if command == "Mode" then
        modeKnown = true
        local active = args.active == true
        if Shop.active ~= active then
            Shop.active = active
            refreshBoards()
        end
        return
    end

    if command == "AdminResult" then
        applyAdminResult(args)
        return
    end
end

Events.OnServerCommand.Add(onServerCommand)

-- ------------------------------------------------------------
-- NPCZ: the "Abrir loja" entry on a shopkeeper
-- ------------------------------------------------------------

local RESULT_MESSAGES = {
    longe_demais = { "UI_TsT_ShopNpc_TooFar", "Chegue mais perto do lojista." },
    sobrevivente = { "UI_TsT_ShopNpc_SurvivorStage", "A loja libera apos o trajeto de Sobrevivente." },
    loja_desativada = { "UI_TsT_ShopNpc_Disabled", "A loja por NPC esta desativada neste servidor." },
}

local function onOpenShop(_, playerObj, npc)
    if NPCZ == nil or NPCZ.Client == nil or npc == nil or npc.stamp == nil then return end
    NPCZ.Client.action(npc.stamp.id, ACTION, {})
end

-- The owner key is stamped on the body, so it is there even before the
-- first sync of NPC summaries arrives.
local function onNpcMenu(submenu, playerObj, npc)
    local owner = npc and ((npc.stamp and npc.stamp.owner) or (npc.summary and npc.summary.owner)) or nil
    if tostring(owner or "") ~= OWNER then return end
    submenu:addOption(txt("UI_TsT_ShopNpc_Open", "Abrir loja (Survival Triade)"), nil, onOpenShop, playerObj, npc)
end

local function onActionResult(result)
    if type(result) ~= "table" or result.action ~= ACTION then return end
    if result.ok then
        if TsT_MissionBoard and TsT_MissionBoard.openShopFromNpc then TsT_MissionBoard.openShopFromNpc() end
        return
    end
    local entry = RESULT_MESSAGES[tostring(result.code or "")]
    local text = entry and txt(entry[1], entry[2]) or txt("UI_TsT_ShopNpc_Unavailable", "O lojista nao pode atender agora.")
    halo(getPlayer(), text, 255, 150, 50)
end

-- NPCZ may load after this file; hook into it once, as soon as it is there.
local function wire()
    if wired then return end
    if NPCZ == nil or NPCZ.Menu == nil or NPCZ.Client == nil then return end
    if NPCZ.Menu.register == nil or NPCZ.Client.onActionResult == nil then return end
    wired = true
    NPCZ.Menu.register(onNpcMenu)
    NPCZ.Client.onActionResult(onActionResult)
end

local function everyMinute()
    if not wired and wireAttempts < 10 then
        wireAttempts = wireAttempts + 1
        wire()
    end
    -- Keep asking until the server said who keeps the shop (the first
    -- request can go out before the connection is ready to carry it).
    if isClient() then
        if not modeKnown then Shop.requestMode() end
        return
    end
    -- Singleplayer: the server file runs in this same Lua state, so the
    -- answer is read straight from it instead of travelling as a command.
    if Shop.isActive then
        local active = Shop.isActive() == true
        if Shop.active ~= active then
            Shop.active = active
            refreshBoards()
        end
    end
end

Events.OnGameStart.Add(function()
    wire()
    Shop.requestMode()
end)
Events.EveryOneMinute.Add(everyMinute)
