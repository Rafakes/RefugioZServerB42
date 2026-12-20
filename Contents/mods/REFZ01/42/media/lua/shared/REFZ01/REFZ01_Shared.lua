REFZ01 = REFZ01 or {}

REFZ01.MODULE = "REFZ01"
REFZ01.STORE_KEY = "REFZ01_InfiniteGenerators"
REFZ01.FLAG_KEY = "REFZ01Infinite"

REFZ01.Command = {
    SetInfinite = "setInfiniteGenerator",
    RequestState = "requestGeneratorState",
    Notice = "notice",
    State = "generatorState",
}

-- Translation keys (Translate/<lang>/UI.json). The server only sends the key; the
-- client translates it in its own language.
REFZ01.Text = {
    Root = "UI_REFZ01_Root",
    AdminOn = "UI_REFZ01_AdminOn",
    AdminOff = "UI_REFZ01_AdminOff",
    PlayerInfo = "UI_REFZ01_PlayerInfo",
    Enabled = "UI_REFZ01_Enabled",
    Disabled = "UI_REFZ01_Disabled",
    AdminOnly = "UI_REFZ01_AdminOnly",
    GeneratorMissing = "UI_REFZ01_GeneratorMissing",
    TooFar = "UI_REFZ01_TooFar",
}

--- Translated text for a key (or a plain message from an older server).
function REFZ01.tr(key, ...)
    if type(key) ~= "string" or key == "" then return "" end
    if string.sub(key, 1, 10) ~= "UI_REFZ01_" or not getText then return key end
    return getText(key, ...)
end

--- Generator range from the sandbox, the same values IsoGenerator uses.
function REFZ01.generatorRange()
    local sv = SandboxVars or {}
    local radius = math.floor(tonumber(sv.GeneratorTileRange) or 20)
    local vertical = math.floor(tonumber(sv.GeneratorVerticalPowerRange) or 3)
    if radius < 1 then radius = 1 end
    if vertical < 0 then vertical = 0 end
    return radius, vertical
end

--- Half width of the powered row `dy` tiles away from the generator, or -1 when the row
--- is outside. Same rule as IsoGenerator.isPoweringSquare: tile centres within `radius`.
function REFZ01.rowHalfWidth(radius, dy)
    local rest = radius * radius - dy * dy
    if rest < 0 then return -1 end
    local w = math.floor(math.sqrt(rest))
    while (w + 1) * (w + 1) <= rest do w = w + 1 end
    while w > 0 and w * w > rest do w = w - 1 end
    return w
end

--- Game hours of fuel left: fuel drops by getTotalPowerUsing() every game hour.
function REFZ01.hoursLeft(fuel, perHour)
    fuel = tonumber(fuel) or 0
    perHour = tonumber(perHour) or 0
    if fuel <= 0 then return 0 end
    if perHour <= 0 then return nil end
    return fuel / perHour
end


function REFZ01.keyFromCoords(x, y, z)
    if x == nil or y == nil or z == nil then return nil end
    return tostring(math.floor(x)) .. ":" .. tostring(math.floor(y)) .. ":" .. tostring(math.floor(z))
end

function REFZ01.coordsFromKey(key)
    if type(key) ~= "string" then return nil end
    local x, y, z = string.match(key, "^(-?%d+):(-?%d+):(-?%d+)$")
    if not x then return nil end
    return tonumber(x), tonumber(y), tonumber(z)
end

function REFZ01.accessLevel(playerObj)
    if not playerObj or not playerObj.getAccessLevel then return "none" end
    local ok, level = pcall(function() return playerObj:getAccessLevel() end)
    if not ok or not level then return "none" end
    return string.lower(tostring(level))
end

function REFZ01.isAdmin(playerObj)
    local level = REFZ01.accessLevel(playerObj)
    return level == "admin"
end

function REFZ01.isGeneratorObject(obj)
    if not obj then return false end
    local okClass, isGen = pcall(function()
        return instanceof(obj, "IsoGenerator")
    end)
    if okClass and isGen == true then return true end
    local okName, name = pcall(function() return obj:getObjectName() end)
    if okName and name then
        return string.find(string.lower(tostring(name)), "generator", 1, true) ~= nil
    end
    return false
end

function REFZ01.findGeneratorOnSquare(square)
    if not square then return nil end
    local okSquareGen, squareGen = pcall(function() return square:getGenerator() end)
    if okSquareGen and squareGen then return squareGen end

    local collections = { square:getObjects(), square:getSpecialObjects() }
    for _, objects in ipairs(collections) do
        if objects then
            for index = 0, objects:size() - 1 do
                local obj = objects:get(index)
                if REFZ01.isGeneratorObject(obj) then
                    return obj
                end
            end
        end
    end
    return nil
end

function REFZ01.generatorCoords(generator)
    if not generator then return nil, nil, nil end
    local okSquare, square = pcall(function() return generator:getSquare() end)
    if okSquare and square then
        return math.floor(square:getX()), math.floor(square:getY()), math.floor(square:getZ())
    end
    return nil, nil, nil
end