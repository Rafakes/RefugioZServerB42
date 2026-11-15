-- Pinta a luz que o disparo joga no chão com a cor do fogo do cano da skin.
-- O jogo cria essa luz em EffectsManager.startMuzzleFlash: uma IsoLightSource
-- (0.8, 0.8, 0.6) * nível, raio 18, 6 frames, adicionada ao fim de
-- IsoCell.getLamppostPositions(). Aqui só recolorimos essa luz já existente; o
-- LightingJNI relê r/g/b a cada frame. Sem flash (silenciador, sem munição) o
-- jogo não cria luz e nada acontece.
local WSS = require "WSS/Catalog"
local FXData = require "WSS/PunkEffectsData"

-- Cor da luz por skin (mesma família dos shaders WSS_PunkFlash_*).
local LIGHT = {
    acidgrin = { 0.45, 1.00, 0.10 },
    pinkriot = { 1.00, 0.15, 0.62 },
    deadstatic = { 1.00, 0.10, 0.06 },
    necrogold = { 0.95, 0.63, 0.15 },
    soulfrost = { 0.18, 0.85, 1.0 },
    bloodreign = { 1.0, 0.08, 0.18 },
}
local VANILLA_RADIUS, VANILLA_LEVEL, SCAN_LAST = 18, 0.8, 16
local shooters, nextRefresh, broken = {}, 0, false

-- Skin de efeito ativa só se o cano realmente está com o flash colorido da skin.
local function flashSkin(item)
    if not WSS.isGun(item) or not item.getMuzzleFlashModelKey then return nil end
    local id = item:getModData().WSS_skin
    if not id or not LIGHT[id] then return nil end
    local key = item:getMuzzleFlashModelKey()
    if key and FXData.reverseFlashes[tostring(key)] then return id end
end

local function refreshShooters()
    shooters = {}
    for _, player in ipairs(WSS.activePlayers()) do
        local id = flashSkin(player:getPrimaryHandItem()) or flashSkin(player:getSecondaryHandItem())
        if id then shooters[#shooters + 1] = { player = player, id = id } end
    end
end

-- A luz nasce na posição do atirador, então o dono é quem está no mesmo tile (±1).
local function ownerOf(light)
    local lx, ly, lz = light:getX(), light:getY(), light:getZ()
    for _, shooter in ipairs(shooters) do
        local p = shooter.player
        if lz == math.floor(p:getZ()) and math.abs(lx - math.floor(p:getX())) <= 1
            and math.abs(ly - math.floor(p:getY())) <= 1 then
            return shooter
        end
    end
end

local function scan()
    local cell = getCell()
    if not cell then return end
    local stack = cell:getLamppostPositions()
    local count = stack:size()
    for i = count - 1, math.max(0, count - SCAN_LAST), -1 do
        local light = stack:get(i)
        if light and light:getRadius() == VANILLA_RADIUS then
            local r, g, b = light:getR(), light:getG(), light:getB()
            -- assinatura do flash vanilla (r == g, b = 0.75 r); luz já recolorida não casa
            if math.abs(g - r) < 0.005 and math.abs(b - r * 0.75) < 0.01 then
                local shooter = ownerOf(light)
                if shooter then
                    local c, level = LIGHT[shooter.id], r / VANILLA_LEVEL
                    light:setR(c[1] * level)
                    light:setG(c[2] * level)
                    light:setB(c[3] * level)
                end
            end
        end
    end
end

local function onTick()
    if broken then return end
    local now = getTimestampMs()
    if now >= nextRefresh then
        nextRefresh = now + 500
        refreshShooters()
    end
    if #shooters == 0 then return end
    local ok, err = pcall(scan)
    if not ok then
        broken = true
        print("[WeaponSkinShop] Muzzle light recolor disabled: " .. tostring(err))
    end
end

Events.OnTick.Add(onTick)

return { LIGHT = LIGHT }
