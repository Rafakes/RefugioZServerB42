-- Registra o modelo 3D da placa de parada de onibus no Project Viewpoint.
-- Sem o Viewpoint instalado isto nao faz nada (o sprite 2D continua normal).
local MOD_ID   = "BusStopFastTravel"
local MANIFEST = "media/viewpoint/busstop.properties"
local done = false

local function register()
    if done or not Viewpoint or not Viewpoint.ModelPacks then return end
    local ok, res = pcall(Viewpoint.ModelPacks.register, MOD_ID, MANIFEST)
    if ok and res then
        done = true
    elseif not ok then
        print("[BusStop] Viewpoint model pack: " .. tostring(res))
    end
end

Events.OnGameBoot.Add(register)
Events.OnGameStart.Add(register)
register()
