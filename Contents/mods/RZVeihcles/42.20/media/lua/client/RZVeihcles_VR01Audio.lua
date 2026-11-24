-- Som do VR-01 a partir de uma gravacao de F1 (V10). O motor nativo cuida de partida, desligamento
-- e estado do carro (som "engine" = base mecanica baixa). Aqui, em cada cliente:
--  * marcha lenta + 6 loops acelerando (On) + 6 loops de pe fora (Off), todos com pitch no giro exato;
--    o volume vem de um crossfade de potencia constante entre os dois loops vizinhos e da carga
--    (acelerador; para carros de outros jogadores, o giro subindo);
--  * frenagem real com reducoes ao frear forte em giro alto, um "blip" a cada reducao de marcha e um
--    corte curto de ignicao a cada troca para cima.

local ENGINES = {
    RZ_VirginVR01 = true,
    RZ_VR01RefugioZ = true,
}

-- Cadeia de giro (rpm exato de cada loop, do extrator). O indice 1 (marcha lenta) e comum as duas cadeias.
local IDLE = { sound = "RZ_VR01_Idle", rpm = 5040.0 }
local ON = {
    { sound = "RZ_VR01_On0", rpm = 7599.963 },
    { sound = "RZ_VR01_On1", rpm = 10200.015 },
    { sound = "RZ_VR01_On2", rpm = 13100.138 },
    { sound = "RZ_VR01_On3", rpm = 14599.938 },
    { sound = "RZ_VR01_On4", rpm = 16399.972 },
    { sound = "RZ_VR01_On5", rpm = 17500.05 },
}
local OFF = {
    { sound = "RZ_VR01_Off0", rpm = 7599.963 },
    { sound = "RZ_VR01_Off1", rpm = 10200.015 },
    { sound = "RZ_VR01_Off2", rpm = 13100.138 },
    { sound = "RZ_VR01_Off3", rpm = 14599.938 },
    { sound = "RZ_VR01_Off4", rpm = 16399.972 },
    { sound = "RZ_VR01_Off5", rpm = 17500.05 },
}
local CHAIN = { IDLE.rpm }
for _, l in ipairs(ON) do CHAIN[#CHAIN + 1] = l.rpm end

local RACE_IDLE, RACE_MAX = 5040, 18300 -- giro de F1 na marcha lenta e no limite
local PZ_TOP = 6200                     -- giro do PZ em que chega ao limite
local PITCH_MIN, PITCH_MAX = 0.5, 2.0
local MASTER = 0.95
local RANGE = 200
local BRAKE_RPM, BRAKE_COOLDOWN, BRAKE_LEN = 12500, 2500, 1100
local BLIP_COOLDOWN = 220

local active = {}
local lastUpdate, lastScan, generation = 0, 0, 0

local function stopLayers(state)
    for key, layer in pairs(state.layers) do
        state.emitter:stopSoundLocal(layer.handle)
        state.layers[key] = nil
    end
end

local function raceRPM(car, idle)
    local n = (car:getEngineSpeed() - idle) / (PZ_TOP - idle)
    n = math.max(0, math.min(1, n))
    return RACE_IDLE + (RACE_MAX - RACE_IDLE) * (1 - (1 - n) ^ 1.5)
end

-- Pesos ao longo da cadeia [lenta, 1..6]; out[1] = lenta.
local function chainWeights(rpm, out)
    for i = 1, #CHAIN do out[i] = 0 end
    if rpm <= CHAIN[1] then out[1] = 1 return out end
    if rpm >= CHAIN[#CHAIN] then out[#CHAIN] = 1 return out end
    for i = 1, #CHAIN - 1 do
        local a, b = CHAIN[i], CHAIN[i + 1]
        if rpm <= b then
            local u = math.log(rpm / a) / math.log(b / a)
            out[i] = math.cos(u * math.pi / 2)
            out[i + 1] = math.sin(u * math.pi / 2)
            return out
        end
    end
    return out
end

local function discover(cell)
    generation = generation + 1
    -- B42.21 retorna Set<BaseVehicle>, sem get(indice). Iterator tambem aceita List.
    local iterator = cell:getVehicles():iterator()
    while iterator:hasNext() do
        local car = iterator:next()
        local script = car and car:getScript()
        if script and ENGINES[script:getName()] and car:isEngineRunning() and car:isListenerInRange(RANGE) then
            local emitter = car:getVehicleSoundEmitter()
            local state = active[car]
            if emitter and (not state or state.emitter ~= emitter) then
                if state then stopLayers(state) end
                state = { emitter = emitter, layers = {}, w = {}, load = 0, duck = 1,
                          idle = script:getEngineIdleSpeed() or 1000, brakeAt = -1e9, blipAt = -1e9,
                          gear = car:getTransmissionNumber() }
                active[car] = state
            end
            if emitter then state.generation = generation end
        end
    end
end

-- Mantem um loop tocando com pitch e volume suavizado; para quando fica mudo por um tempo.
local function drive(state, key, sound, pitch, target, kg, now)
    local layer = state.layers[key]
    if not layer then
        if target < 0.004 then return end
        local handle = state.emitter:playSoundLoopedImpl(sound)
        if not handle or handle == 0 then return end
        layer = { handle = handle, gain = 0, quietSince = nil }
        state.layers[key] = layer
        state.emitter:setVolume(handle, 0)
        pitch = math.max(PITCH_MIN, math.min(PITCH_MAX, pitch))
        state.emitter:setPitch(handle, pitch)
        layer.pitch = pitch
    end
    if not state.emitter:isPlaying(layer.handle) then
        state.layers[key] = nil
        return
    end
    layer.gain = layer.gain + (target - layer.gain) * kg
    -- Cada setPitch imprime uma linha "Set pitch for Instance" no console: so chama quando o tom mudou de verdade
    -- e a camada esta audivel (camadas mudas nao precisam acompanhar o giro).
    pitch = math.max(PITCH_MIN, math.min(PITCH_MAX, pitch))
    if layer.gain > 0.02 and (not layer.pitch or math.abs(pitch / layer.pitch - 1) > 0.006) then
        state.emitter:setPitch(layer.handle, pitch)
        layer.pitch = pitch
    end
    state.emitter:setVolume(layer.handle, layer.gain)
    if target < 0.004 and layer.gain < 0.004 then
        layer.quietSince = layer.quietSince or now
        if now - layer.quietSince > 600 then
            state.emitter:stopSoundLocal(layer.handle)
            state.layers[key] = nil
        end
    else
        layer.quietSince = nil
    end
end

local function events(car, state, rpm, now)
    local gear = car:getTransmissionNumber()
    if state.gear and gear and gear ~= state.gear and gear > 0 and state.gear > 0 then
        if gear > state.gear then
            state.cutUntil = now + 70 -- corte de ignicao na troca para cima
        elseif now - state.blipAt > BLIP_COOLDOWN and now - state.brakeAt > 700 then
            state.emitter:playSound("RZ_VR01_Blip")
            state.blipAt = now
        end
    end
    state.gear = gear
    if car:isBraking() and rpm > BRAKE_RPM and now - state.brakeAt > BRAKE_COOLDOWN
            and math.abs(car:getCurrentSpeedKmHour()) > 45 then
        state.emitter:playSound("RZ_VR01_Brake")
        state.brakeAt = now
    end
end

local function mix(car, state, elapsed, now)
    local target = raceRPM(car, state.idle)
    local prev = state.rpm or target
    local tau = target < prev and 110 or 55
    state.rpm = prev + (target - prev) * (1 - math.exp(-elapsed / tau))
    local rpm = state.rpm

    -- carga: acelerador local; para carros remotos, o giro subindo tambem conta como acelerando
    local throttle = math.max(0, math.min(1, car:getThrottle() or 0))
    if car:isGasPedalPressed() then throttle = 1 end
    local rising = math.max(0, math.min(1, (target - prev) / elapsed * 1000 / 2500))
    local loadTarget = math.max(throttle, rising)
    if car:isBraking() then loadTarget = 0 end
    state.load = state.load + (loadTarget - state.load) * (1 - math.exp(-elapsed / 70))

    events(car, state, rpm, now)
    -- abaixa o motor enquanto a frenagem gravada toca; corte de ignicao nas trocas
    local duckTarget = 1
    if now - state.brakeAt < BRAKE_LEN then duckTarget = 0.35 end
    if state.cutUntil and now < state.cutUntil then duckTarget = math.min(duckTarget, 0.3) end
    state.duck = state.duck + (duckTarget - state.duck) * (1 - math.exp(-elapsed / 30))

    local w = chainWeights(rpm, state.w)
    local kg = 1 - math.exp(-elapsed / 45)
    local level = MASTER * state.duck
    local on = math.sqrt(state.load)
    local off = math.sqrt(1 - state.load)
    drive(state, "idle", IDLE.sound, rpm / IDLE.rpm, level * w[1], kg, now)
    for i = 1, #ON do
        drive(state, "on" .. i, ON[i].sound, rpm / ON[i].rpm, level * w[i + 1] * on, kg, now)
        drive(state, "off" .. i, OFF[i].sound, rpm / OFF[i].rpm, level * w[i + 1] * off, kg, now)
    end
end

local function update()
    local now = getTimestampMs()
    local elapsed = now - lastUpdate
    if elapsed >= 0 and elapsed < 25 then return end
    lastUpdate = now
    elapsed = math.min(250, math.max(25, elapsed))
    local cell = getCell()
    if not cell then return end
    if now < lastScan or now - lastScan >= 200 then
        lastScan = now
        discover(cell)
    end
    for car, state in pairs(active) do
        if state.generation ~= generation or not car:getSquare() or not car:isEngineRunning()
                or not car:isListenerInRange(RANGE) then
            stopLayers(state)
            active[car] = nil
        else
            mix(car, state, elapsed, now)
        end
    end
end

local function reset()
    for car, state in pairs(active) do
        stopLayers(state)
        active[car] = nil
    end
    lastUpdate, lastScan, generation = 0, 0, 0
end

Events.OnTick.Add(update)
Events.OnGameStart.Add(reset)
Events.OnMainMenuEnter.Add(reset)
