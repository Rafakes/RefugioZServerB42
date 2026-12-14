-- NPCZ Characters, client: the wire and the menus.
--
-- Read NPCZ_40_Chars (shared) and server/NPCZ_40_CharServer first. Here:
--   * what the server answers lands in CC.lib (the library, staff only) and
--     goes to the windows: NPCZ.CharTalk (NPCZ_41: conversation and shop)
--     and NPCZ.CharEditor (NPCZ_42: the staff's editor);
--   * the staff's ground menu gets "NPCZ (admin) > Personagens" -- open the
--     editor, or put a character on the square that was clicked;
--   * the NPC's own menu (NPCZ_21_Menu) asks CC.isCharacter to offer
--     "Falar com <nome>" instead of the needs-and-donations panel.
-- Both windows are optional (they need the RZ_UIKit); without them the
-- menu entries simply do not appear.

if isServer() and not isClient() then return end

NPCZ = NPCZ or {}
NPCZ.CharClient = NPCZ.CharClient or {}

local CC = NPCZ.CharClient
local C = NPCZ.Client
local Ch = NPCZ.Chars

CC.lib = CC.lib or nil
CC.libAt = CC.libAt or nil

function CC.isStaff(playerObj)
    if playerObj == nil then return false end
    if NPCZ.invoke(playerObj, "isAccessLevel", "admin") == true then return true end
    local level = string.lower(tostring(NPCZ.invoke(playerObj, "getAccessLevel") or ""))
    if level == "admin" or level == "gm" then return true end
    -- Single player is its own admin.
    return not (isClient and isClient())
end

-- The character a body in the menu belongs to (nil: an ordinary NPC).
function CC.isCharacter(npc)
    if npc == nil then return nil end
    return Ch.idOf(npc.summary) or Ch.idOf(npc.summary == nil and C.get(npc.stamp and npc.stamp.id) or nil)
end

function CC.def(id)
    for _, def in ipairs(CC.lib and CC.lib.chars or {}) do
        if def.id == id then return def end
    end
    return nil
end

-- ------------------------------------------------------------- outbound

function CC.requestLib() C.send("charLib", {}) end
function CC.save(def) C.send("charSave", { char = def }) end
function CC.delete(id) C.send("charDel", { id = id }) end
function CC.duplicate(id) C.send("charDup", { id = id }) end
function CC.place(id, x, y, z, dir) C.send("charPlace", { id = id, x = x, y = y, z = z, dir = dir }) end
function CC.unplace(rid) C.send("charUnplace", { rid = rid }) end
function CC.unplaceAll(id) C.send("charUnplaceAll", { id = id }) end
function CC.resetStory(id) C.send("charResetFlags", { id = id }) end
function CC.talk(rid) C.send("charTalk", { rid = rid }) end
function CC.choose(rid, from, index) C.send("charTalk", { rid = rid, from = from, choice = index }) end
function CC.shop(rid) C.send("charShop", { rid = rid }) end
function CC.buy(rid, offer) C.send("charBuy", { rid = rid, offer = offer }) end
-- `row` is the jewel row on screen: its numbers go along, so nothing the
-- player has not seen is sold.
function CC.sellJewels(rid, row)
    C.send("charJewels", { rid = rid, nd = row.nDiamond, nn = row.nNormal, total = row.total })
end

-- -------------------------------------------------------------- inbound

C.on("charLib", function(args)
    CC.lib = args
    CC.libAt = NPCZ.msNow()
    if NPCZ.CharEditor and NPCZ.CharEditor.changed then NPCZ.CharEditor.changed() end
end)

C.on("charSaved", function(args)
    if NPCZ.CharEditor and NPCZ.CharEditor.saved then NPCZ.CharEditor.saved(args and args.id) end
end)

C.on("charNode", function(args)
    if NPCZ.CharTalk and NPCZ.CharTalk.onNode then NPCZ.CharTalk.onNode(args) end
end)

C.on("charShop", function(args)
    if NPCZ.CharTalk and NPCZ.CharTalk.onShop then NPCZ.CharTalk.onShop(args) end
end)

-- ----------------------------------------------------------- windows
--
-- What an "@open:<id>" answer opens (Ch.WINDOWS): each mod's own opener,
-- looked up when it is needed (load order between mods is not guaranteed).
-- Returns true when it opened.
local function visible(window) return window ~= nil and window.getIsVisible and window:getIsVisible() end

CC.OPENERS = {
    eventos = function()
        if REFZ07_EVE and REFZ07_EVE.openUI then REFZ07_EVE.openUI(); return true end
    end,
    passe = function()
        if RZApoWindow and RZApoWindow.toggle then
            if not visible(RZApoWindow.instance) then RZApoWindow.toggle() end
            return true
        end
    end,
    ranking = function()
        if RankingZ_Window and RankingZ_Window.open then RankingZ_Window.open(); return true end
    end,
    faccoes = function()
        if FactionsZ_Window and FactionsZ_Window.open then FactionsZ_Window.open(); return true end
    end,
    missoes = function()
        if TsT_MissionBoard and TsT_MissionBoard.openPanel then TsT_MissionBoard:openPanel(); return true end
    end,
}

function CC.openWindow(id)
    local opener = CC.OPENERS[tostring(id or "")]
    local ok, opened = false, false
    if opener then ok, opened = pcall(opener) end
    if not ok or not opened then
        local window = Ch.window(id)
        if NPCZ.RosterUI and NPCZ.RosterUI.toast then
            NPCZ.RosterUI.toast((window and window.label or "Essa janela") .. " nao esta disponivel agora.", "warn")
        end
        if not ok and opened then NPCZ.err("charOpen", opened) end
        return false
    end
    return true
end

-- ------------------------------------------------------------- helpers

-- The way the NPC faces: towards the player who puts them down.
function CC.facing(playerObj)
    local direction = NPCZ.invoke(playerObj, "getDir")
    local name = direction and NPCZ.invoke(direction, "name")
    local opposite = { N = "S", S = "N", E = "W", W = "E", NE = "SW", SW = "NE", NW = "SE", SE = "NW" }
    return opposite[tostring(name or "")] or "S"
end

-- The name of an item type, in this client's language.
function CC.itemName(fullType)
    if NPCZ.Items and NPCZ.Items.scriptInfo then
        local name = NPCZ.Items.scriptInfo(fullType)
        if name and name ~= "" then return name end
    end
    return tostring(fullType or "?")
end

-- ---------------------------------------------------------- ground menu

local function squareFrom(worldobjects)
    for _, object in ipairs(worldobjects or {}) do
        local square = nil
        pcall(function() square = object and object.getSquare and object:getSquare() end)
        if square then return square end
    end
    return nil
end

local function onFillMenu(playerIndex, context, worldobjects, test)
    if test or not NPCZ.enabled() then return end
    local playerObj = getSpecificPlayer(playerIndex)
    if not CC.isStaff(playerObj) or NPCZ.CharEditor == nil then return end
    local square = squareFrom(worldobjects)

    local parent = NPCZ.Menu.adminMenu(context, worldobjects)
    local option = parent:addOption("Personagens", worldobjects, nil)
    local submenu = parent:getNew(parent)
    parent:addSubMenu(option, submenu)
    submenu:addOption("Abrir editor de personagens", worldobjects, function() NPCZ.CharEditor.open() end)

    local chars = CC.lib and CC.lib.chars or nil
    if chars == nil then
        -- Asked now, so the list is here the next time the menu opens.
        CC.requestLib()
        return
    end
    if square == nil or #chars == 0 then return end
    local placeOption = submenu:addOption("Colocar aqui", worldobjects, nil)
    local placeMenu = submenu:getNew(submenu)
    submenu:addSubMenu(placeOption, placeMenu)
    for _, def in ipairs(chars) do
        local label = def.name .. (def.title ~= "" and ("  (" .. def.title .. ")") or "")
        placeMenu:addOption(label, worldobjects, function()
            CC.place(def.id, square:getX(), square:getY(), square:getZ(), CC.facing(playerObj))
        end)
    end
end

Events.OnFillWorldObjectContextMenu.Add(onFillMenu)
