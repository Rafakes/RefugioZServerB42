if isServer() and not isClient() then
    return
end

-- Container Protection Enhanced (Workshop 3685991270) nao tem excecao para admin.
-- O bloqueio dele sempre pergunta primeiro se o tile esta na zona do RV Interior
-- e, se estiver, libera. Para admin respondemos que sim, dentro e fora de
-- safehouse. Nao mexemos em ISMoveablesAction, entao a ordem dos mods nao importa
-- e as regras do jogo e dos outros mods continuam valendo.

local Shared = ContainerProtectionShared
if not Shared or not Shared.isRVInteriorZone or not Shared.getSandboxBool
    or Shared._REFZ02AdminPatched then
    return
end
Shared._REFZ02AdminPatched = true

-- Consultado a cada uso: o cargo pode mudar com o jogador conectado.
local function isLocalAdmin()
    local player = getPlayer()
    if not player then return false end
    local ok, level = pcall(function() return player:getAccessLevel() end)
    return ok and level ~= nil and string.lower(tostring(level)) == "admin"
end

local oldIsRVInteriorZone = Shared.isRVInteriorZone
function Shared.isRVInteriorZone(x, y, z)
    if isLocalAdmin() then return true end
    return oldIsRVInteriorZone(x, y, z)
end

local oldGetSandboxBool = Shared.getSandboxBool
function Shared.getSandboxBool(key, default)
    if key == "AllowRVInterior" and isLocalAdmin() then return true end
    return oldGetSandboxBool(key, default)
end
