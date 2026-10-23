REFZ03 = REFZ03 or {}

REFZ03.MODULE = "REFZ03"
REFZ03.VERSION = "1.0.0"

REFZ03.DEFAULT_TIMEOUT_MINUTES = 10
REFZ03.DEFAULT_WARNING_MINUTES = 5

-- Client: how often input/state is sampled and the max rate of heartbeats.
REFZ03.SAMPLE_INTERVAL_MS = 250
REFZ03.HEARTBEAT_INTERVAL_MS = 10000

function REFZ03.nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

function REFZ03.option(name, fallback)
    local settings = SandboxVars and SandboxVars.REFZ03
    if settings and settings[name] ~= nil then
        return settings[name]
    end
    return fallback
end
