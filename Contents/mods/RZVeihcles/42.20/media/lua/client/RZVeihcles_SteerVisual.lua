-- Suspensao dianteira que acompanha o esterco das rodas (Ferrari 312, Lotus 49C e Virgin VR01).
-- Quatro pecas rigidas no part RZSteerVisual: UprightL/R (manga, gira o mesmo angulo da roda em torno
-- do centro dela) e ArmsL/R (bracos, giram em torno da fixacao no chassi para a ponta seguir a manga).
-- Mesmo metodo do guidao do RZMotos: cada carro ganha uma copia privada do script do part e so a
-- rotacao dos modelos muda a cada tick. Nunca esconde/mostra modelo por tick (isso recria o modelo
-- inteiro do carro no motor do jogo). So visual e local: nao altera fisica nem rede.

RZSteerVisual = RZSteerVisual or {}

-- k = (x_manga - x_roda) / (x_manga - x_chassi): bracos giram asin(k * sen(angulo da roda)).
RZSteerVisual.Vehicles = {
    RZ_VirginVR01 = { k = -0.381427 },
    RZ_VR01RefugioZ = { k = -0.381427 },
    RZ_Ferrari312 = { k = -0.314204 },
    RZ_Lotus49C = { k = -0.630351 },
}

-- Se as pecas girarem para o lado contrario das rodas, troque para -1.
RZSteerVisual.SIGN = 1

local PART_ID = "RZSteerVisual"
local DEG = 180 / math.pi
local states = {}
local logged = {}
local logBudget = 60
local function log(msg)
    if logBudget > 0 then
        logBudget = logBudget - 1
        print("[RZSteer] " .. tostring(msg))
    end
end
local forward = Vector3f.new()
local wheelForward = Vector3f.new()

local function makeState(vehicle, def)
    local name = vehicle:getScript():getName()
    local part = vehicle:getPartById(PART_ID)
    if not part then log(name .. ": SEM part " .. PART_ID .. " (carro salvo de versao antiga? crie um carro novo)") return nil end
    local original = part:getScriptPart()
    if not original then log(name .. ": part sem scriptPart") return nil end
    log(name .. ": part ok, modelos no script=" .. tostring(original:getModelCount()))
    local lines = { "vehicle RZSteerVisualInstance { part " .. PART_ID .. " { category=nodisplay," }
    for i = 0, original:getModelCount() - 1 do
        local model = original:getModel(i)
        local p = model:getOffset()
        lines[#lines + 1] = string.format("model %s { file=%s, offset=%.6f %.6f %.6f, scale=%.6f, }",
            model:getId(), model:getFile(), p:x(), p:y(), p:z(), model:getScale())
    end
    lines[#lines + 1] = "} }"
    local privateScript = VehicleScript.new()
    privateScript:setModule(vehicle:getScript():getModule())
    -- Sem Loaded(): so modelos visuais, sem registrar definicao nova na fisica.
    privateScript:Load("RZSteerVisualInstance", table.concat(lines, "\n"))
    local own = privateScript:getPartById(PART_ID)
    if not own then log(name .. ": copia privada sem part") return nil end
    log(name .. ": copia privada ok, modelos=" .. tostring(own:getModelCount()))
    -- troca unica: tira os modelos compartilhados e liga os da copia privada
    for i = 0, original:getModelCount() - 1 do
        part:setModelVisible(original:getModel(i):getId(), false)
    end
    part:setScriptPart(own)
    local state = { part = part, boundPart = own, sourceScript = vehicle:getScript(), script = privateScript,
                    uprights = {}, arms = {}, def = def }
    for i = 0, own:getModelCount() - 1 do
        local model = own:getModel(i)
        part:setModelVisible(model:getId(), true)
        local id = model:getId()
        if string.find(id, "Upright", 1, true) then
            state.uprights[#state.uprights + 1] = model
        elseif string.find(id, "Arms", 1, true) then
            state.arms[#state.arms + 1] = model
        end
    end
    states[vehicle] = state
    log(name .. ": ligado. mangas=" .. #state.uprights .. " bracos=" .. #state.arms)
    return state
end

local function updateVehicle(vehicle, def)
    local state = states[vehicle]
    if state then
        local part = vehicle:getPartById(PART_ID)
        -- setScript/scriptReloaded troca o ScriptPart: nao animar referencias antigas
        if not part or part ~= state.part or part:getScriptPart() ~= state.boundPart
                or vehicle:getScript() ~= state.sourceScript then
            states[vehicle] = nil
            state = nil
        end
    end
    if not state then
        if logged[vehicle] then return end
        logged[vehicle] = true
        local ok, res = pcall(makeState, vehicle, def)
        if not ok then log("ERRO em makeState: " .. tostring(res)) return end
        state = res
    end
    if not state then return end
    vehicle:getForwardVector(forward)
    vehicle:getWheelForwardVector(0, wheelForward)
    local steering = math.atan2(forward:z() * wheelForward:x() - forward:x() * wheelForward:z(),
        forward:x() * wheelForward:x() + forward:z() * wheelForward:z())
    steering = math.max(-0.7, math.min(0.7, steering)) * RZSteerVisual.SIGN
    if state.last and math.abs(state.last - steering) < 0.0005 then return end
    if steering ~= steering then log("esterco NaN, ignorando") return end
    state.last = steering
    local s = def.k * math.sin(steering)
    local arm = math.asin(math.max(-1, math.min(1, s)))
    for _, m in ipairs(state.uprights) do m:getRotate():set(0, steering * DEG, 0) end
    for _, m in ipairs(state.arms) do m:getRotate():set(0, arm * DEG, 0) end
end

local function onTick()
    local cell = getCell()
    if not cell then return end
    local seen = {}
    -- B42.21 retorna Set<BaseVehicle>, sem get(indice). Iterator tambem aceita List.
    local iterator = cell:getVehicles():iterator()
    while iterator:hasNext() do
        local vehicle = iterator:next()
        local script = vehicle and vehicle:getScript()
        local def = script and RZSteerVisual.Vehicles[script:getName()]
        if def then
            seen[vehicle] = true
            updateVehicle(vehicle, def)
        end
    end
    for vehicle in pairs(states) do
        if not seen[vehicle] then states[vehicle] = nil; logged[vehicle] = nil end
    end
end

Events.OnTick.Add(onTick)
