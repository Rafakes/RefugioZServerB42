-- NPCZ, client: the admin options on the ground menu.
--
-- Only ever shown to staff; the server checks again before doing anything.

if isServer() and not isClient() then return end

NPCZ = NPCZ or {}

local C = NPCZ.Client

local function isStaff(playerObj)
    if playerObj == nil then return false end
    local ok = NPCZ.invoke(playerObj, "isAccessLevel", "admin")
    if ok == true then return true end
    local level = NPCZ.invoke(playerObj, "getAccessLevel")
    level = string.lower(tostring(level or ""))
    if level == "admin" or level == "gm" then return true end
    -- Single player is its own admin.
    return not (isClient and isClient())
end

local function facingOf(playerObj)
    local direction = NPCZ.invoke(playerObj, "getDir")
    local name = direction and NPCZ.invoke(direction, "name")
    if name == nil then return "S" end
    -- The NPC faces the player, not the way the player is looking.
    local opposite = { N = "S", S = "N", E = "W", W = "E",
                       NE = "SW", SW = "NE", NW = "SE", SE = "NW" }
    return opposite[tostring(name)] or "S"
end

local function onHireHere(_, playerObj, square)
    C.send("adminHire", {
        x = square:getX(), y = square:getY(), z = square:getZ(),
        dir = facingOf(playerObj),
        role = "guard",
    })
end

local function onDismiss(_, playerObj, npc)
    local name = tostring(npc.stamp.name or "este NPC")
    C.confirm("Dispensar " .. name .. "?\n\nEle deixa o posto de vez e o que carrega cai no chao.", function()
        C.send("adminDismiss", { id = npc.stamp.id })
    end)
end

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
    if not isStaff(playerObj) then return end

    local square = squareFrom(worldobjects)
    if square == nil then return end

    local entry = C.bodyNear(square:getX(), square:getY(), square:getZ(), 1.5)
    if entry == nil then
        NPCZ.Menu.adminMenu(context, worldobjects):addOption("Colocar NPC (guarda) aqui", worldobjects, onHireHere, playerObj, square)
    end
end

-- The dismiss option belongs on the NPC's own submenu.
NPCZ.Menu.register(function(submenu, playerObj, npc)
    if not isStaff(playerObj) then return end
    submenu:addOption("Dispensar (admin)", nil, onDismiss, playerObj, npc)
end)

Events.OnFillWorldObjectContextMenu.Add(onFillMenu)
