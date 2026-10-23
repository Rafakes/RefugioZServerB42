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

REFZ01.Text = {
    Root = "Gerador infinito",
    AdminOn = "Gerador infinito: ON",
    AdminOff = "Gerador infinito: OFF",
    PlayerInfo = "Torne seu gerador infinito, abre um ticket no Discord para mais informacoes!",
    Enabled = "Gerador infinito ativado! Obrigado pelo apoio.",
    Disabled = "Gerador infinito desativado.",
    AdminOnly = "Apenas admins podem alterar gerador infinito.",
    GeneratorMissing = "Gerador nao encontrado ou nao carregado.",
    TooFar = "Chegue mais perto do gerador.",
}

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