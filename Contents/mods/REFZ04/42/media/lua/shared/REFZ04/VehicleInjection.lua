require "REFZ04/Shared"

local function isEligible(script)
    if not script then return false end
    if script:getPartById(REFZ04.PART_ID) then return false end
    if not script:getPartById("Engine") then return false end
    if not script:getPartById("Battery") then return false end
    return true
end

local function injectIntoVehicles()
    local manager = getScriptManager()
    if not manager then return end

    local scripts = manager:getAllVehicleScripts()
    if not scripts then return end

    local injected = 0
    for index = 0, scripts:size() - 1 do
        local script = scripts:get(index)
        if isEligible(script) then
            script:Load(script:getName(), "{template=REFZ04.Underglow,}")
            injected = injected + 1
        end
    end

    print("[REFZ04] injected underglow slot into " .. tostring(injected) .. " vehicle scripts")
end

Events.OnGameBoot.Add(injectIntoVehicles)
