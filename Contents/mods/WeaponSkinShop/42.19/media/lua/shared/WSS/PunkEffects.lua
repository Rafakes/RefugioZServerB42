-- Cosmetic projection only. Ownership and the persisted skin ID remain in WSS.
local FX = {}
local data = require "WSS/PunkEffectsData"
local states = setmetatable({}, { __mode = "k" })
local templates = {}
local keys = {}

-- Com o Viewpoint as pecas usam a variante "_VP" (textura com a skin assada, sem
-- shader), pelo mesmo motivo de WSS.visualModel em Catalog.lua.
local function effectiveName(name)
    if Viewpoint == nil then return name end
    local baked = name .. "_VP"
    local manager = getScriptManager and getScriptManager()
    if manager and manager:FindItem(baked) then return baked end
    return name
end

local function partsFor(fullType, id)
    local names = data.parts[fullType]
    local name = names and names[id]
    if not name then return nil end
    name = effectiveName(name)
    if templates[name] then return templates[name] end
    -- The template has no OnCreate and is never put in an inventory. This is the
    -- same ModelWeaponPart-mask API used by Gunworks' underbarrel renderer.
    local template = instanceItem(name)
    if not template then return nil end
    local parts = template:getModelWeaponPart()
    if parts then templates[name] = parts end
    return parts
end

function FX.apply(item, id)
    if not item or not item.getMuzzleFlashModelKey or not item.setMuzzleFlashModelKey then return false end
    local active = data.finishes[id] ~= nil
    local state = states[item]
    if not active and not state then return false end
    if not state then
        state = {}
        states[item] = state
    end
    local changed = false

    local current = item:getMuzzleFlashModelKey()
    local currentName = current and tostring(current) or nil
    if not currentName or not data.reverseFlashes[currentName] then
        -- Keep the latest effective value, including nil from a suppressor or
        -- blank ammunition. Never restore the weapon's unsuppressed default.
        state.baseFlash = current
    end
    local baseName = state.baseFlash and tostring(state.baseFlash) or nil
    local flashes = data.flashes[id]
    local target = flashes and baseName and flashes[baseName] or nil
    if target then
        if currentName ~= target then
            keys[target] = keys[target] or ModelKey.new(target)
            item:setMuzzleFlashModelKey(keys[target])
            changed = true
        end
    elseif currentName and data.reverseFlashes[currentName] then
        item:setMuzzleFlashModelKey(state.baseFlash)
        changed = true
    end

    if item.getModelWeaponPart and item.setModelWeaponPart then
        local currentParts = item:getModelWeaponPart()
        if currentParts ~= state.punkParts then
            state.baseParts = currentParts
        end
        local md = item:getModData()
        -- A deployed underbarrel can borrow the whole host rifle's render mask.
        -- Preserve that custom mask instead of replacing it with launcher parts.
        local hostMask = md.GW_UBMode == true and md.GW_UBModel == "host"
        local targetParts = active and not hostMask and partsFor(item:getFullType(), id) or nil
        if targetParts and currentParts ~= targetParts then
            item:setModelWeaponPart(targetParts)
            state.punkParts = targetParts
            changed = true
        elseif not targetParts and state.punkParts and currentParts == state.punkParts then
            item:setModelWeaponPart(state.baseParts)
            state.punkParts = nil
            changed = true
        end
    end
    if not active then states[item] = nil end
    return changed
end

-- Run after ammunition and attachment modifiers, using their final flash value.
local StatsFactory = require "WeaponSystems/Utils/StatsFactory"
if StatsFactory.RegisterRestoreHandler then
    StatsFactory.RegisterRestoreHandler("WSS_PunkCosmetics", function(item)
        FX.apply(item, item:getModData().WSS_skin)
    end)
end

return FX
