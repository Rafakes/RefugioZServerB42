if isServer() and not isClient() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._outpostItemLabelsLoaded then return end
ZRZ._outpostItemLabelsLoaded = true

local function findScriptItem(itemId)
    local ok, scriptItem = pcall(function()
        return ScriptManager.instance and ScriptManager.instance:FindItem(itemId) or nil
    end)
    return ok and scriptItem or nil
end

local function baseDisplayName(scriptItem)
    if not scriptItem or not scriptItem.getDisplayName then return "" end
    local ok, name = pcall(function() return scriptItem:getDisplayName() end)
    if not ok then return "" end
    return tostring(name or "")
end

-- Varias pecas veiculares vanilla existem como trincas <Base>1/2/3
-- (CarBattery1/2/3, NormalCarSeat1/2/3, ...) que compartilham um unico nome de
-- exibicao e um unico icone, entao as linhas de estoque e de loja do posto
-- ficavam indistinguiveis. O digito final e o VehicleType do item, mas o campo
-- do script nao e exposto ao Lua: confirmamos que o digito significa "variante"
-- verificando se existe um irmao com a mesma base e exatamente o mesmo nome.
local VARIANT_DIGITS = { "1", "2", "3" }

local function vehicleVariantIndex(itemId, displayName)
    if displayName == "" then return nil end
    local prefix, short = itemId:match("^(.*%.)([^.]+)$")
    if not short then
        prefix, short = "", itemId
    end
    local base, digit = short:match("^(.+)([123])$")
    if not base then return nil end
    for _, other in ipairs(VARIANT_DIGITS) do
        if other ~= digit and baseDisplayName(findScriptItem(prefix .. base .. other)) == displayName then
            return tonumber(digit)
        end
    end
    return nil
end

local function vehicleVariantLabel(index)
    local key = "IGUI_VehicleType_" .. tostring(index)
    local ok, label = pcall(function() return getText(key) end)
    if ok and tostring(label or "") ~= "" and tostring(label) ~= key then
        return tostring(label)
    end
    return "Tipo " .. tostring(index)
end

local nameCache = {}

-- Nome usado em toda a UI de postos (estoque, loja, editor de loot). Acrescenta
-- o tipo de veiculo quando o item pertence a uma trinca ambigua, para o jogador
-- saber qual bateria/banco/silencioso esta retirando ou comprando antes de agir.
function ZRZ.outpostItemDisplayName(itemId)
    itemId = tostring(itemId or "")
    if itemId == "" then return "-" end
    local cached = nameCache[itemId]
    if cached then return cached end

    local name = baseDisplayName(findScriptItem(itemId))
    if name == "" then
        name = itemId:match("[^.]+$") or itemId
    else
        local variant = vehicleVariantIndex(itemId, name)
        if variant then
            name = name .. " (" .. vehicleVariantLabel(variant) .. ")"
        end
    end

    nameCache[itemId] = name
    return name
end
