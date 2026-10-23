require "REFZ04/Shared"

if isClient() then return end

REFZ04.License = REFZ04.License or {}

local LICENSE_FILE = "RefugioZ/license.ini"
local EXPECTED_KEY_HASH = 2004370864
local EXPECTED_COMBO_HASH = 939772298
local EXPECTED_MOD_FLAG = "REFZ04"

local state = {
    checked = false,
    ok = false,
    reason = "license not checked",
}

local function trim(value)
    return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function canonicalize(value)
    local out = string.lower(trim(value))
    out = out:gsub("%s+", " ")
    return out
end

local function hashString(value)
    local hash = 5381
    local text = tostring(value or "")
    for i = 1, #text do
        hash = ((hash * 33) + string.byte(text, i)) % 2147483647
    end
    return hash
end

local function readLicenseFile()
    if not getFileReader then
        return nil, "getFileReader unavailable"
    end

    local reader = getFileReader(LICENSE_FILE, false)
    if not reader then
        return nil, "license file missing"
    end

    local data = { mods = {} }
    while true do
        local line = reader:readLine()
        if not line then break end

        local trimmed = trim(line)
        if trimmed ~= "" and trimmed:sub(1, 1) ~= "#" and trimmed:sub(1, 1) ~= ";" then
            local key, value = trimmed:match("^([^=]+)=(.*)$")
            if key and value then
                key = canonicalize(key)
                value = trim(value)
                if key == "key" then
                    data.key = value
                elseif key == "server_id" then
                    data.server_id = value
                elseif key == "mods" then
                    for modId in tostring(value):gmatch("[^,%s;]+") do
                        data.mods[string.upper(trim(modId))] = true
                    end
                end
            end
        end
    end
    reader:close()
    return data, nil
end

local function validateLicense(data)
    local key = canonicalize(data.key)
    local serverId = canonicalize(data.server_id)
    local mods = data.mods

    if key == "" then
        return false, "missing key"
    end
    if serverId == "" then
        return false, "missing server_id"
    end
    if type(mods) ~= "table" or mods[EXPECTED_MOD_FLAG] ~= true then
        return false, "mod flag not enabled"
    end
    if hashString(key) ~= EXPECTED_KEY_HASH then
        return false, "key mismatch"
    end

    local combo = table.concat({ key, serverId, string.lower(EXPECTED_MOD_FLAG) }, "|")
    if hashString(combo) ~= EXPECTED_COMBO_HASH then
        return false, "server id mismatch"
    end

    return true, "ok"
end

-- Single-player runs this server code inside the game itself, with no server
-- to license. Dedicated and hosted multiplayer still require the license file.
local function isSinglePlayer()
    return not isClient() and not isServer()
end

function REFZ04.License.isAuthorized()
    if isSinglePlayer() then
        return true
    end

    if state.checked then
        return state.ok
    end

    local data, err = readLicenseFile()
    if not data then
        state.checked = true
        state.ok = false
        state.reason = err
        return false
    end

    local ok, reason = validateLicense(data)
    state.checked = true
    state.ok = ok
    state.reason = reason

    return ok
end

function REFZ04.License.reason()
    return state.reason
end
