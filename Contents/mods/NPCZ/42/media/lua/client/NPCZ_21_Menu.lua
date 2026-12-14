-- NPCZ, client: the right-click menu on a person.
--
-- A zombie is not in the list of world objects the vanilla menu is built
-- from, so we find the NPC nearest to the square that was clicked and hang
-- our options off that.
--
-- The menu itself is one option, "Interagir com <nome>", which opens the
-- interaction panel (NPCZ_26_Interact). Consumer mods still add their own
-- entries the same way:
--   NPCZ.Menu.register(function(submenu, playerObj, npc) ... end)
-- where npc = { zed, stamp, summary }; the panel turns each addOption into a
-- button (M.actionsFor), and anything fancier into a pop-up menu.

if isServer() and not isClient() then return end

require "ISUI/ISWorldObjectContextMenu"

NPCZ = NPCZ or {}
NPCZ.Menu = NPCZ.Menu or {}

local M = NPCZ.Menu
local C = NPCZ.Client

local contributors = {}

function M.register(callback)
    if type(callback) ~= "function" then return false end
    contributors[#contributors + 1] = callback
    return true
end

-- One "NPCZ" entry on the staff's ground menu, with everything of the mod
-- inside it (put an NPC here, NPC events, characters...): each file asks for
-- the submenu here instead of adding its own top-level line. The game reuses
-- the same context menu object (and pools its options) for every new menu,
-- so the submenu is tied to the `worldobjects` table of this build: every
-- right-click hands the fill handlers a new one.
local adminRoot = nil

function M.adminMenu(context, worldobjects)
    if adminRoot and adminRoot.context == context and adminRoot.build == worldobjects then return adminRoot.sub end
    local option = context:addOption("NPCZ (admin)", worldobjects, nil)
    local sub = context:getNew(context)
    context:addSubMenu(option, sub)
    adminRoot = { context = context, build = worldobjects, sub = sub }
    return sub
end

-- ---------------------------------------------------------- supplies

-- Meals and drinks an item is worth (shared with the server's inventory).
local foodUnits = NPCZ.Items.foodUnits
local waterUnits = NPCZ.Items.waterUnits

local MAX_UNITS_PER_HANDOVER = 20

local function onDeliverSupplies(_, playerObj, npc)
    if playerObj == nil or npc == nil then return end
    local inventory = NPCZ.invoke(playerObj, "getInventory")
    if inventory == nil then return end
    local items = NPCZ.invoke(inventory, "getItems")
    local count = items and (NPCZ.invoke(items, "size") or 0) or 0

    local chosen, food, water = {}, 0, 0
    for index = 0, count - 1 do
        local item = NPCZ.invoke(items, "get", index)
        local equipped = NPCZ.invoke(playerObj, "isEquipped", item) == true
        local favorite = NPCZ.invoke(item, "isFavorite") == true
        if item and not equipped and not favorite then
            local asFood = foodUnits(item)
            local asWater = (asFood == 0) and waterUnits(item) or 0
            if asFood > 0 and (food + asFood) <= MAX_UNITS_PER_HANDOVER then
                chosen[#chosen + 1] = item
                food = food + asFood
            elseif asWater > 0 and (water + asWater) <= MAX_UNITS_PER_HANDOVER then
                chosen[#chosen + 1] = item
                water = water + asWater
            end
        end
    end

    if food == 0 and water == 0 then
        C.receive("toast", { text = "Voce nao tem comida nem agua para entregar.", r = 255, g = 180, b = 120 })
        return
    end

    -- The server takes them: it finds each id in its own copy of our
    -- inventory, takes what fits in the pantry and sends us the removal. A
    -- removal made only here was undone by the next load of the character
    -- (a restart gave the food back, the NPC kept it too).
    local ids = {}
    for index = 1, #chosen do
        local id = NPCZ.invoke(chosen[index], "getID")
        if id then ids[#ids + 1] = id end
    end
    C.send("supply", { id = npc.stamp.id, ids = ids })
end

-- The same handover, from outside the menu (the NPCs panel). npc = { zed,
-- stamp }; the server still checks the distance.
function M.deliver(playerObj, npc)
    onDeliverSupplies(nil, playerObj, npc)
end

local function onAskStatus(_, playerObj, npc)
    local summary = C.get(npc.stamp.id)
    if summary == nil then
        C.requestSync()
        C.receive("toast", { text = "Sem noticias de " .. tostring(npc.stamp.name) .. ".", r = 220, g = 220, b = 220 })
        return
    end
    local line = tostring(summary.name) .. ": vida " .. tostring(summary.hp or 100) .. "%"
        .. ", comida " .. tostring(summary.food) .. "%"
        .. ", agua " .. tostring(summary.water) .. "%"
        .. " | despensa " .. tostring(summary.supplies.food) .. "/" .. tostring(summary.supplies.water)
    C.receive("toast", { text = line, r = 200, g = 230, b = 255 })
end

-- ------------------------------------------------------------- bandages

-- The server checks again and takes the bandage; this only decides whether
-- the option is worth showing.
local BANDAGES = NPCZ.Items.BANDAGES

local function hasBandage(playerObj)
    local inventory = NPCZ.invoke(playerObj, "getInventory")
    if inventory == nil then return false end
    for i = 1, #BANDAGES do
        if NPCZ.invoke(inventory, "getFirstTypeRecurse", BANDAGES[i][1]) then return true end
    end
    return false
end

local function onPatch(_, playerObj, npc)
    C.send("patch", { id = npc.stamp.id })
end

M.hasBandage = hasBandage
function M.patch(playerObj, npc) onPatch(nil, playerObj, npc) end

-- ------------------------------------------------------ consumer actions

-- What consumer mods would put on the NPC's submenu, collected instead of
-- shown: { { name, run = fn, enabled, tooltip, featured, hint }, ... }. A
-- contributor that does more than addOption (submenus, custom widgets) marks
-- the result `complex`; the panel then also offers the real pop-up menu
-- (M.popup).
--
-- The option addOption returns can carry two NPCZ fields (a plain context
-- menu ignores them):
--   option.npczFeatured = true   the NPC's main service (a store): the
--                                visitor window shows it as the big button
--   option.npczHint = "..."      one line under that button
function M.actionsFor(playerObj, npc)
    local out = { complex = false }
    local collector = {}
    collector.addOption = function(_, name, target, onSelect, ...)
        local params = { ... }
        local option = { name = tostring(name or "?") }
        option.run = function()
            if onSelect then onSelect(target, unpack(params)) end
        end
        out[#out + 1] = option
        return option
    end
    collector.addOptionOnTop = collector.addOption
    setmetatable(collector, {
        __index = function()
            out.complex = true
            return function() return collector end
        end,
    })
    for index = 1, #contributors do
        local ok, err = pcall(contributors[index], collector, playerObj, npc)
        if not ok then NPCZ.err("menu", err) end
    end
    for index = 1, #out do
        local option = out[index]
        option.enabled = option.notAvailable ~= true
        option.tooltip = option.toolTip and option.toolTip.description or nil
        option.featured = option.npczFeatured == true
        option.hint = option.npczHint and tostring(option.npczHint) or nil
    end
    return out
end

-- The same contributions as a real context menu at the mouse.
function M.popup(playerObj, npc)
    local playerNum = NPCZ.invoke(playerObj, "getPlayerNum") or 0
    local context = ISContextMenu.get(playerNum, getMouseX(), getMouseY())
    for index = 1, #contributors do
        local ok, err = pcall(contributors[index], context, playerObj, npc)
        if not ok then NPCZ.err("menu", err) end
    end
    if context.numOptions and context.numOptions <= 1 then context:setVisible(false) end
end

-- ------------------------------------------------------------- the menu

local function squareFrom(worldobjects)
    for _, object in ipairs(worldobjects or {}) do
        local square = nil
        pcall(function() square = object and object.getSquare and object:getSquare() end)
        if square then return square end
    end
    return nil
end

local function onFillMenu(playerIndex, context, worldobjects, test)
    if test then return end
    if not NPCZ.enabled() then return end

    local playerObj = getSpecificPlayer(playerIndex)
    if playerObj == nil then return end

    local square = squareFrom(worldobjects)
    if square == nil then return end

    local range = NPCZ.sandboxNumber("InteractRange", 1, 20, NPCZ.INTERACT_RANGE)
    local entry = C.bodyNear(square:getX(), square:getY(), square:getZ(), range)
    if entry == nil then return end

    -- The player has to be near the NPC too, not just click near it.
    local px, py = NPCZ.invoke(playerObj, "getX"), NPCZ.invoke(playerObj, "getY")
    local bx, by = NPCZ.invoke(entry.zed, "getX"), NPCZ.invoke(entry.zed, "getY")
    if px == nil or bx == nil then return end
    if NPCZ.distance2(px, py, bx, by) > range * range then return end

    local npc = {
        zed = entry.zed,
        stamp = entry.stamp,
        summary = C.get(entry.stamp.id),
    }

    local title = tostring(entry.stamp.name or "NPC")

    -- A story character (NPCZ_40_Chars): a conversation and a shop, not the
    -- needs-and-donations panel. Staff also get the editor and, below, the
    -- usual management panel.
    local CC = NPCZ.CharClient
    local charId = CC and CC.isCharacter(npc)
    if charId and NPCZ.CharTalk and NPCZ.CharTalk.open then
        local talk = function() NPCZ.CharTalk.open(playerObj, npc) end
        -- A player gets one line. Staff get ONE line too, the NPC's name,
        -- with talking, editing and managing inside it.
        if not CC.isStaff(playerObj) then
            context:addOption("Falar com " .. title, worldobjects, talk)
            return
        end
        local option = context:addOption(title, worldobjects, nil)
        local sub = context:getNew(context)
        context:addSubMenu(option, sub)
        sub:addOption("Falar com " .. title, worldobjects, talk)
        if NPCZ.CharEditor and NPCZ.CharEditor.open then
            sub:addOption("Editar personagem", worldobjects, function() NPCZ.CharEditor.open(charId) end)
        end
        if NPCZ.Interact and NPCZ.Interact.open then
            sub:addOption("Gerenciar NPC (painel)", worldobjects, function() NPCZ.Interact.open(playerObj, npc) end)
        end
        return
    end

    if NPCZ.Interact and NPCZ.Interact.open then
        context:addOption("Interagir com " .. title, worldobjects, function()
            NPCZ.Interact.open(playerObj, npc)
        end)
        return
    end

    -- Without the panel (it failed to load): the old submenu.
    local submenu = context:getNew(context)
    local option = context:addOption(title, worldobjects, nil)
    context:addSubMenu(option, submenu)

    submenu:addOption("Entregar Suprimentos", worldobjects, onDeliverSupplies, playerObj, npc)
    submenu:addOption("Como Voce Esta?", worldobjects, onAskStatus, playerObj, npc)

    local health = npc.summary and tonumber(npc.summary.hp) or 100
    if health < 85 and hasBandage(playerObj) then
        submenu:addOption("Tratar Ferimentos (usa bandagem)", worldobjects, onPatch, playerObj, npc)
    end

    for index = 1, #contributors do
        local ok, err = pcall(contributors[index], submenu, playerObj, npc)
        if not ok then NPCZ.err("menu", err) end
    end
end

Events.OnFillWorldObjectContextMenu.Add(onFillMenu)
