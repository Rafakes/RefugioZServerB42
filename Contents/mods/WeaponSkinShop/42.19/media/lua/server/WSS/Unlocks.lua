if not isServer() then return {} end

-- Skins desbloqueadas por conta e tipo de arma: { [username] = { [fullType] = { [skinId] = true } } }.
-- Compras e desafios gravam na mesma tabela. Fica só no servidor (nunca é transmitida).
local U = {}

function U.get(player, fullType)
    if not ModData or not ModData.getOrCreate then return nil end
    local key = player:getUsername()
    if not key or key == "" then return nil end
    local store = ModData.getOrCreate("WeaponSkinShopUnlocks_v1")
    if not store then return nil end
    store[key] = store[key] or {}
    store[key][fullType] = store[key][fullType] or {}
    return store[key][fullType]
end

return U
