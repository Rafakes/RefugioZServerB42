if not isServer() then return {} end
local WSS = require "WSS/Catalog"
local Challenges = require "WSS/Challenges"
local Unlocks = require "WSS/Unlocks"

-- Kills por conta e tipo de arma: { [username] = { [fullType] = kills } }, só no servidor.
-- Um kill não gera pacote: é um incremento em memória e uma comparação com o próximo
-- marco em cache. Só o desbloqueio manda um pacote, e só para o dono.
local P = {}
local states = setmetatable({}, { __mode = "k" })

local function stateFor(player)
    local state = states[player]
    if state then return state end
    local key = player:getUsername()
    if not key or key == "" or not ModData or not ModData.getOrCreate then return nil end
    local store = ModData.getOrCreate("WeaponSkinShopProgress_v1")
    if not store then return nil end
    store[key] = store[key] or {}
    -- next[fullType]: kills do próximo desbloqueio possível; false = nada a ganhar com kills.
    state = { kills = store[key], next = {} }
    states[player] = state
    return state
end

-- Menor marco ainda não atingido. A maestria só entra quando todas as outras são suas.
local function nextThreshold(entry, owned)
    local best, regularDone, masteryNeed = nil, true, nil
    for _, skin in ipairs(entry.skins) do
        if not owned[skin.id] then
            local need = Challenges.required(skin.id)
            if skin.mastery then
                masteryNeed = need
            else
                regularDone = false
                if need and (not best or need < best) then best = need end
            end
        end
    end
    if regularDone and masteryNeed then best = masteryNeed end
    return best or false
end

function P.kills(player, fullType)
    local state = stateFor(player)
    return state and state.kills[fullType] or 0
end

-- Concede o que os kills (e, na maestria, as outras skins) já pagam. Chamado ao passar
-- de um marco, ao abrir a loja e depois de uma compra (que pode completar a maestria).
function P.check(player, fullType)
    local entry = WSS.catalog[fullType]
    local state = entry and stateFor(player)
    local owned = state and Unlocks.get(player, fullType)
    if not owned then return end
    local enabled = Challenges.enabled()
    local kills = state.kills[fullType] or 0
    local unlocked, regularDone = {}, true
    for _, skin in ipairs(entry.skins) do
        if not skin.mastery and not owned[skin.id] then
            local need = enabled and Challenges.required(skin.id)
            if need and kills >= need then
                owned[skin.id] = true
                unlocked[#unlocked + 1] = skin.id
            else
                regularDone = false
            end
        end
    end
    for _, skin in ipairs(entry.skins) do
        -- Sem desafios, a maestria fica para quem tiver todas as outras.
        local need = enabled and Challenges.required(skin.id) or 0
        if skin.mastery and not owned[skin.id] and regularDone and kills >= need then
            owned[skin.id] = true
            unlocked[#unlocked + 1] = skin.id
        end
    end
    state.next[fullType] = enabled and nextThreshold(entry, owned)
    if #unlocked == 0 then return end
    sendServerCommand(player, WSS.MODULE, "unlocked", { fullType = fullType, skins = unlocked, kills = kills })
    print(string.format("[WeaponSkinShop] unlock user=%s item=%s skins=%s kills=%d",
        player:getUsername(), fullType, table.concat(unlocked, ","), kills))
end

local function count(zombie)
    local killer = zombie:getAttackedBy()
    if not killer or not instanceof(killer, "IsoPlayer") then return end
    local weapon = killer:getPrimaryHandItem()
    local fullType = weapon and weapon:getFullType()
    if not fullType or not WSS.catalog[fullType] or not WSS.isGun(weapon) then return end
    -- Um NPC humano (NPCZ) morto não é um zumbi abatido.
    if ZRZ and ZRZ.isNPCBody and ZRZ.isNPCBody(zombie) then return end
    local state = stateFor(killer)
    if not state then return end
    local kills = (state.kills[fullType] or 0) + 1
    state.kills[fullType] = kills
    local nextAt = state.next[fullType]
    if nextAt == nil or (nextAt and kills >= nextAt) then P.check(killer, fullType) end
end

local function onZombieDead(zombie)
    if not zombie or not Challenges.enabled() then return end
    local ok, err = pcall(count, zombie)
    if not ok then print("[WeaponSkinShop] kill count failed: " .. tostring(err)) end
end

Events.OnZombieDead.Add(onZombieDead)
return P
