if not isServer() then
    return
end

require "NoCheat/00_NoCheat_Shared"

if _G.__NoCheatBridgeLoaded then
    return
end
_G.__NoCheatBridgeLoaded = true

-- The Project Zomboid Lua sandbox has no HTTP or socket access, so the mod
-- cannot talk to Discord directly.  This bridge instead writes one
-- self-contained JSON object per alert to a queue file that an external
-- forwarder tails.  The queue is append-only and every record carries a unique
-- id, so the reader can resume after a restart without duplicating alerts.
local Bridge = {}
_G.NoCheatBridge = Bridge

Bridge.Enabled = true
Bridge.MinRank = 3
Bridge.Queue = {}
Bridge.Sequence = 0
Bridge.Dropped = 0
Bridge.BootId = tostring(os.time())
-- getFileWriter only accepts a whitelist of extensions; ".jsonl" is refused
-- and returns nil, while ".txt" in the same directory works.  The content is
-- still one JSON object per line.
Bridge.FileName = "discord-queue.txt"
Bridge.MaxQueue = 400
Bridge.WriteFailures = 0
Bridge.RetryAfter = 0

local SeverityRank = {
    info = 1,
    warn = 2,
    high = 3,
    critical = 4,
    evidence = 5
}

local function severityRank(severity)
    return SeverityRank[tostring(severity or "info"):lower()] or 1
end

local function dayText()
    return os.date("%Y-%m-%d")
end

-- Values reaching this point already passed through NoCheat.safeText, which
-- collapses whitespace and strips brackets, so only the two characters that
-- JSON itself reserves inside a string need escaping.
local function jsonString(value)
    local text = tostring(value or "")
    text = text:gsub("[\r\n\t]", " ")
    text = text:gsub("[\\\"]", "\\%0")
    return "\"" .. text .. "\""
end

local function jsonNumber(value)
    local number = tonumber(value)
    if number == nil then
        return "0"
    end

    -- tostring() on a large double renders in exponent form on some Lua
    -- backends; "%d" is exact for the integers written here.
    local rounded = NoCheat.roundNumber(number)
    local ok, text = pcall(string.format, "%d", rounded)
    if not ok or type(text) ~= "string" then
        text = tostring(rounded)
        text = text:gsub("%.0*$", "")
    end
    if text == "" or text == "-" then
        return "0"
    end
    return text
end

local function jsonBool(value)
    if value == true then
        return "true"
    end
    return "false"
end

local function splitPosition(text)
    local x, y, z = tostring(text or ""):match("^(%-?%d+),(%-?%d+),(%-?%d+)$")
    if not x then
        return nil
    end
    return jsonNumber(x), jsonNumber(y), jsonNumber(z)
end

-- Anything in `fields` that the reader does not already receive as a top-level
-- column is forwarded verbatim as a string map, so adding a detector does not
-- require a bridge change.
local function encodeFields(fields)
    if type(fields) ~= "table" then
        return "{}"
    end

    local parts = {}
    for key, value in pairs(fields) do
        if key ~= "alert" and value ~= nil and value ~= false then
            local text = NoCheat.safeText(value, 300)
            if text ~= "" then
                parts[#parts + 1] = jsonString(NoCheat.safeText(key, 40)) .. ":" .. jsonString(text)
            end
        end
    end

    if #parts == 0 then
        return "{}"
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function encodeEvent(event)
    local parts = {
        "\"v\":1",
        "\"id\":" .. jsonString(event.id),
        "\"ts\":" .. jsonNumber(event.at),
        "\"time\":" .. jsonString(event.time),
        "\"severity\":" .. jsonString(event.severity),
        "\"category\":" .. jsonString(event.category),
        "\"kind\":" .. jsonString(event.kind),
        "\"alert\":" .. jsonBool(event.alert),
        "\"player\":" .. jsonString(event.actor),
        "\"steamid\":" .. jsonString(event.steam),
        "\"steamidHint\":" .. jsonString(event.steamHint or ""),
        "\"access\":" .. jsonString(event.access)
    }

    if event.onlineId then
        parts[#parts + 1] = "\"onlineId\":" .. jsonNumber(event.onlineId)
    end

    local x, y, z = splitPosition(event.pos)
    if x then
        parts[#parts + 1] = "\"x\":" .. x
        parts[#parts + 1] = "\"y\":" .. y
        parts[#parts + 1] = "\"z\":" .. z
    end

    parts[#parts + 1] = "\"pos\":" .. jsonString(event.pos or "unknown")
    parts[#parts + 1] = "\"detail\":" .. jsonString(event.detail or "")
    parts[#parts + 1] = "\"fields\":" .. encodeFields(event.fields)

    return "{" .. table.concat(parts, ",") .. "}"
end

function Bridge.applySandboxConfig()
    if not SandboxVars or not SandboxVars.NoCheat then
        return
    end

    local vars = SandboxVars.NoCheat
    if vars.DiscordBridge ~= nil then
        Bridge.Enabled = not (vars.DiscordBridge == false or tostring(vars.DiscordBridge) == "false")
    end
    if vars.DiscordMinSeverity ~= nil then
        local rank = tonumber(vars.DiscordMinSeverity)
        if rank and rank >= 1 and rank <= 5 then
            Bridge.MinRank = rank
        end
    end
end

function Bridge.shouldForward(severity, isAlert)
    if not Bridge.Enabled or not NoCheat.isEnabled() then
        return false
    end
    if isAlert ~= true then
        return false
    end
    return severityRank(severity) >= Bridge.MinRank
end

-- Called from NoCheat_Server.emit with values already sanitised for the
-- plain-text log, so no player-controlled string reaches the queue raw.
function Bridge.push(event)
    if type(event) ~= "table" then
        return
    end
    if not Bridge.shouldForward(event.severity, event.alert) then
        return
    end

    Bridge.Sequence = Bridge.Sequence + 1
    event.id = Bridge.BootId .. "-" .. tostring(Bridge.Sequence)

    if #Bridge.Queue >= Bridge.MaxQueue then
        Bridge.Dropped = Bridge.Dropped + 1
        return
    end

    Bridge.Queue[#Bridge.Queue + 1] = encodeEvent(event)
end

function Bridge.flush()
    local queue = Bridge.Queue
    if #queue == 0 then
        return true
    end

    if Bridge.RetryAfter > 0 and os.time() < Bridge.RetryAfter then
        return false
    end

    Bridge.Queue = {}

    if Bridge.Dropped > 0 then
        local dropped = Bridge.Dropped
        Bridge.Dropped = 0
        print("[NoCheat][WARN] Discord bridge dropped " .. tostring(dropped) .. " queued alert(s); the reader is not keeping up.")
    end

    -- On failure the batch goes back in front of anything pushed while the
    -- write was in flight, so ordering survives a transient disk error.
    local function requeue()
        for i = 1, #Bridge.Queue do
            queue[#queue + 1] = Bridge.Queue[i]
        end
        while #queue > Bridge.MaxQueue do
            table.remove(queue, 1)
            Bridge.Dropped = Bridge.Dropped + 1
        end
        Bridge.Queue = queue
    end

    local path = "/" .. NoCheat.Log.Root .. "/" .. dayText() .. "/" .. Bridge.FileName
    -- Reports the first few failures, then backs off: a broken path does not
    -- fix itself and the retry would otherwise flood the server log.
    local function noteFailure(reason)
        Bridge.WriteFailures = Bridge.WriteFailures + 1
        if Bridge.WriteFailures <= 3 then
            print("[NoCheat][ERROR] Unable to write bridge file '" .. path .. "': " .. tostring(reason))
        elseif Bridge.WriteFailures == 4 then
            print("[NoCheat][ERROR] Bridge file keeps failing; retrying quietly every 60s. Discord alerts are paused.")
        end
        Bridge.RetryAfter = os.time() + 60
        requeue()
    end

    local okWriter, writer = pcall(getFileWriter, path, true, true)
    if not okWriter or not writer then
        noteFailure(okWriter and "getFileWriter returned nil" or writer)
        return false
    end

    local okWrite, writeError = pcall(function()
        for i = 1, #queue do
            writer:write(queue[i] .. "\r\n")
        end
        writer:close()
    end)
    if not okWrite then
        pcall(function() writer:close() end)
        noteFailure(writeError)
        return false
    end

    if Bridge.WriteFailures > 0 then
        print("[NoCheat] Bridge file voltou a gravar apos " .. tostring(Bridge.WriteFailures) .. " falha(s).")
    end
    Bridge.WriteFailures = 0
    Bridge.RetryAfter = 0
    return true
end

Bridge.applySandboxConfig()
