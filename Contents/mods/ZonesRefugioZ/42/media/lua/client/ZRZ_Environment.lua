-- Zones Refugio Z - environment effects (client).
--
--   radiation  a weak green fog while the local player is in a radioactive
--              zone: the climate fog is raised and tinted green through the
--              climate "modded" layer (local to this client), and a faint
--              green wash is drawn over the screen so it also reads indoors,
--              where the game draws no fog. A warning shows on entry.
--   hunting    a note on entry, and the forage bonus for animal categories.
--
-- Damage and animal spawns are server side (ZRZ_EnvironmentEngine.lua). Zones
-- come from the snapshot the client already holds; nothing is requested.

if isServer() and not isClient() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._environmentClientLoaded then return end
ZRZ._environmentClientLoaded = true

local Env = {}
ZRZ.Environment = Env

local CHECK_MS = 500
local FADE_PER_SECOND = 0.5            -- 2 s to fade fully in or out
local FOG_COLOR = { r = 0.42, g = 0.78, b = 0.28 } -- rzui-lint: ok (cor da neblina no mundo, nao e UI)
local WASH_COLOR = { r = 0.35, g = 0.85, b = 0.20 } -- rzui-lint: ok (tom verde sobre a tela, efeito de mundo)
local WASH_ALPHA = 0.18                -- times fogStrength: 0.35 -> ~0.06

local state = {
    lastCheck = 0,
    lastFrame = 0,
    radiation = nil,                   -- rules of the radioactive zone we are in
    radiationZoneId = nil,
    huntingZoneId = nil,
    hunting = nil,                     -- rules of the hunting zone we are in
    blend = 0,                         -- 0..1 current fog fade
    strength = 0,                      -- fog strength being faded to / from
    climateOn = false,
}

local function now() return getTimestampMs and getTimestampMs() or 0 end

local function tr(key, fallback, ...)
    local text = nil
    if getText then
        local ok, value = pcall(getText, key)
        if ok and type(value) == "string" and value ~= "" and value ~= key then text = value end
    end
    text = text or fallback or key
    for index = select("#", ...), 1, -1 do
        local replacement = tostring(select(index, ...) or "")
        local fill = function() return replacement end
        text = string.gsub(text, "%%" .. tostring(index) .. "%$s", fill)
        text = string.gsub(text, "%%" .. tostring(index), fill)
    end
    return text
end

local function zonesSnapshot()
    local snap = ZRZ.Client and ZRZ.Client.getSnapshot and ZRZ.Client.getSnapshot() or nil
    if not snap or snap.enabled == false then return nil end
    return snap.zones
end

local function resolve(zones, player, group)
    local x, y, z = math.floor(player:getX()), math.floor(player:getY()), math.floor(player:getZ())
    local zone, rules = ZRZ.resolveGroup(zones, x, y, z, group)
    if zone and rules and rules.mode == "override" then return zone, rules end
    return nil, nil
end

local function wornTypes(player)
    local out = {}
    pcall(function()
        local worn = player:getWornItems()
        for i = 0, worn:size() - 1 do
            local item = worn:getItemByIndex(i)
            if item then out[#out + 1] = item:getFullType() end
        end
    end)
    return out
end

local function say(player, text, good)
    pcall(function()
        if good then HaloTextHelper.addGoodText(player, text) else HaloTextHelper.addBadText(player, text) end
    end)
end

-- -------------------------------------------------------------------- climate

local function climate()
    local ok, clim = pcall(getClimateManager)
    if ok then return clim end
    return nil
end

local function applyClimate(blend, strength)
    local clim = climate()
    if not clim then return end
    pcall(function()
        local fog = clim:getClimateFloat(ClimateManager.FLOAT_FOG_INTENSITY)
        local color = clim:getClimateColor(ClimateManager.COLOR_NEW_FOG)
        if blend <= 0.001 then
            fog:setEnableModded(false)
            color:setEnableModded(false)
            state.climateOn = false
            return
        end
        fog:setEnableModded(true)
        fog:setModdedValue(strength)
        fog:setModdedInterpolate(blend)
        local info = color:getModdedValue()
        info:setExterior(FOG_COLOR.r, FOG_COLOR.g, FOG_COLOR.b, 1)
        info:setInterior(FOG_COLOR.r, FOG_COLOR.g, FOG_COLOR.b, 1)
        color:setEnableModded(true)
        color:setModdedInterpolate(blend)
        state.climateOn = true
    end)
end

-- --------------------------------------------------------------- screen wash

-- 1x1 element at the back of the UI: draws past its own bounds and never
-- takes the mouse (same trick as the FactionsZ nameplates).
local Wash = ISUIElement:derive("ZRZ_RadiationWash")

function Wash:new()
    local o = ISUIElement.new(self, 0, 0, 1, 1)
    o.anchorLeft, o.anchorTop = true, true
    return o
end

function Wash:render()
    local alpha = WASH_ALPHA * state.strength * state.blend
    if alpha <= 0.002 then return end
    local core = getCore()
    self:drawRect(0, 0, core:getScreenWidth(), core:getScreenHeight(), alpha, WASH_COLOR.r, WASH_COLOR.g, WASH_COLOR.b)
end

local wash = nil

local function ensureWash()
    if wash then return end
    wash = Wash:new()
    wash:initialise()
    wash:addToUIManager()
    wash:backMost()
end

-- ----------------------------------------------------------------------- loop

local function check(player)
    local zones = zonesSnapshot()
    local radZone, radRules, huntZone, huntRules = nil, nil, nil, nil
    if zones then
        radZone, radRules = resolve(zones, player, "radiation")
        huntZone, huntRules = resolve(zones, player, "hunting")
    end

    local radId = radZone and radZone.id or nil
    if radId ~= state.radiationZoneId then
        if radRules and (tonumber(radRules.damagePerMinute) or 0) > 0 then
            if ZRZ.radiationShielded(radRules, wornTypes(player)) then
                say(player, tr("UI_ZRZ_Env_RadiationShielded", "Area radioativa - seu equipamento te protege"), true)
            else
                say(player, tr("UI_ZRZ_Env_RadiationEnter", "Area radioativa! Use mascara com filtro ou traje Hazmat"), false)
            end
        elseif radRules then
            say(player, tr("UI_ZRZ_Env_RadiationVisual", "Area radioativa"), false)
        end
        state.radiationZoneId = radId
    end
    state.radiation = radRules

    local huntId = huntZone and huntZone.id or nil
    if huntId ~= state.huntingZoneId then
        if huntRules then say(player, tr("UI_ZRZ_Env_HuntingEnter", "Zona de caca"), true) end
        state.huntingZoneId = huntId
    end
    state.hunting = huntRules
end

local function onTick()
    local player = getPlayer and getPlayer() or nil
    if not player then return end
    local t = now()
    if t - state.lastCheck >= CHECK_MS then
        state.lastCheck = t
        local ok, err = pcall(check, player)
        if not ok then ZRZ.debug("Environment check error: " .. tostring(err)) end
    end

    local dt = state.lastFrame > 0 and math.min(0.5, (t - state.lastFrame) / 1000) or 0
    state.lastFrame = t
    local rules = state.radiation
    local wantFog = rules and rules.showFog ~= false and (tonumber(rules.fogStrength) or 0) > 0
    if wantFog then
        state.strength = tonumber(rules.fogStrength) or 0
        state.blend = math.min(1, state.blend + FADE_PER_SECOND * dt)
    else
        state.blend = math.max(0, state.blend - FADE_PER_SECOND * dt)
    end
    if state.blend > 0 or state.climateOn then
        ensureWash()
        applyClimate(state.blend, state.strength)
    end
end

-- ---------------------------------------------------------------- forage bonus

local function installForageBonus()
    if not (forageSystem and forageSystem.getCategoryBonus) or forageSystem._zrzHuntingWrapped then return end
    forageSystem._zrzHuntingWrapped = true
    local original = forageSystem.getCategoryBonus
    forageSystem.getCategoryBonus = function(character, catDef, ...)
        local value = original(character, catDef, ...)
        if not (catDef and ZRZ.HUNTING_FORAGE_CATEGORIES[catDef.name]) then return value end
        local rules = state.hunting
        if character ~= getPlayer() then
            local zones = zonesSnapshot()
            local ok, _, found = pcall(resolve, zones or {}, character, "hunting")
            rules = ok and found or nil
        end
        local bonus = rules and tonumber(rules.bonusPercent) or 0
        if bonus <= 0 then return value end
        return value + bonus / 100
    end
end

--- Read only view for the tooltip / tests.
function Env.getState() return state end

installForageBonus()
Events.OnGameStart.Add(installForageBonus)
Events.OnTick.Add(onTick)
