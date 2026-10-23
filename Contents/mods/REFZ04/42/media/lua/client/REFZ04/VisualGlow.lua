require "REFZ04/Shared"

local VisualGlow = {}

local GL_DEPTH_TEST = 2929
local GL_ALWAYS = 519
local GL_SRC_ALPHA = 770
local GL_ONE_MINUS_SRC_ALPHA = 771

local textureProfiles = {
    universal = {
        washPath = "media/textures/REFZ04_NeonWashFeathered.png",
        haloPath = "media/textures/REFZ04_NeonHaloFeathered.png",
        tubePath = "media/textures/REFZ04_NeonTube.png",
    },
    b700 = {
        washPath = "media/textures/REFZ04_B700NeonWashFeathered.png",
        haloPath = "media/textures/REFZ04_B700NeonHaloFeathered.png",
        tubePath = "media/textures/REFZ04_B700NeonTube.png",
    },
}

local B700_SCRIPT_NAMES = {
    ["Base.87fordB700school"] = true,
    ["Base.87fordB700prison"] = true,
    ["Base.87fordB700military"] = true,
}

local candidates = {}
local drawPool = {}
local worldPos = Vector3f.new()
local visibilityPos = Vector3f.new()
local nextCandidateRefresh = 0
local loggedFirstCandidate = false
local loggedFirstRender = false
local loggedFirstB700 = false
local loggedMissingTexture = false
local loggedTextureLoad = false
local loggedRenderError = false
local loggedPrepareError = false

local occluders = {}
local occluderCount = 0
local seenPlayers = {}
local uvCache = {}

local REGION_CLEAR = 0
local REGION_MIXED = 1
local REGION_HIDDEN = 2

-- Occlusion tuning, read once per frame from REFZ04.GLOW_OCCLUDER_*.
local latIn, latOut = 0.30, 0.52
local legsIn, legsOut = 0.14, 0.28
local hipLo, hipHi = 1.50, 2.30
local frontOut, frontIn = -0.30, -0.08
local backIn, backOut = 3.40, 4.20
local minCell = 0.14

-- Layer currently being drawn. Kept as module locals so the recursive
-- region split does not have to pass a dozen arguments per call.
local layerTexture
local layerLo, layerU0, layerV0, layerUScale, layerVScale
local layerR, layerG, layerB, layerAlpha

local function ensureTextures()
    for _, profile in pairs(textureProfiles) do
        profile.wash = profile.wash or getTexture(profile.washPath)
        profile.halo = profile.halo or getTexture(profile.haloPath)
        profile.tube = profile.tube or getTexture(profile.tubePath)
    end

    local universal = textureProfiles.universal
    local b700 = textureProfiles.b700
    if (not universal.wash or not universal.halo or not universal.tube
            or not b700.wash or not b700.halo or not b700.tube)
            and not loggedMissingTexture then
        loggedMissingTexture = true
        print("[REFZ04] neon textures are not available yet")
    end

    if universal.wash and universal.halo and universal.tube
            and b700.wash and b700.halo and b700.tube
            and not loggedTextureLoad then
        loggedTextureLoad = true
        print("[REFZ04] neon texture layers loaded: "
            .. universal.washPath .. ", "
            .. universal.haloPath .. ", "
            .. universal.tubePath .. " | B700: "
            .. b700.washPath .. ", "
            .. b700.haloPath .. ", "
            .. b700.tubePath)
    end

    return universal.wash ~= nil and universal.halo ~= nil and universal.tube ~= nil
end

local function getTextureProfile(vehicle)
    local scriptName = vehicle:getScriptName()
    local profile = textureProfiles.universal

    if B700_SCRIPT_NAMES[scriptName] then
        local b700 = textureProfiles.b700
        if b700.wash and b700.halo and b700.tube then
            profile = b700
            if not loggedFirstB700 then
                loggedFirstB700 = true
                print("[REFZ04] Ford B700 neon profile selected for " .. tostring(scriptName))
            end
        end
    end

    return profile
end

local function refreshCandidates(now)
    if now < nextCandidateRefresh then return end
    nextCandidateRefresh = now + (tonumber(REFZ04.GLOW_CACHE_MS) or 250)
    -- Avoid depending on table.wipe and keep the same table allocated between
    -- refreshes. This callback runs often, so clearing in place is cheaper than
    -- creating a new candidates table.
    for index = #candidates, 1, -1 do
        candidates[index] = nil
    end

    local cell = getCell()
    local vehicles = cell and cell:getVehicles()
    if not vehicles then return end

    -- B41 exposed this collection as an ArrayList, while B42.19 exposes a
    -- java.util.Set. Both implement Collection:iterator(); Set has no get(i).
    local iterator = vehicles:iterator()
    while iterator:hasNext() do
        local vehicle = iterator:next()
        if REFZ04.getInstalledPart(vehicle) then
            candidates[#candidates + 1] = vehicle
        end
    end
end

local function getDrawableState(vehicle, playerIndex, level)
    if not vehicle or not vehicle:getScript() then return nil end
    if vehicle:getBatteryCharge() <= 0.0 then return nil end
    if level ~= nil and math.floor(vehicle:getZ()) ~= level then return nil end
    if not vehicle:isOnScreen() then return nil end

    local square = vehicle:getSquare()
    -- Off-screen vehicles can exist in the cell before their per-player
    -- lighting cache is populated. Do not dereference lighting for those.
    if not square or not square:getLightInfo(playerIndex) then
        return nil
    end
    if not square:isSeen(playerIndex) or not square:isCouldSee(playerIndex) then
        return nil
    end

    local part = REFZ04.getInstalledPart(vehicle)
    local state = part and REFZ04.readState(part)
    if not state or state.enabled ~= true then return nil end

    return state
end

local function localToRenderScreen(vehicle, localX, localZ, groundZ, playerIndex, zoom, screenLeft, screenTop)
    vehicle:getWorldPos(localX, 0.0, localZ, worldPos)

    -- isoToScreen includes B42's anti-jitter correction but returns UI-scaled
    -- coordinates. Undo that UI scaling because this callback draws directly
    -- into the world render target. The result already matches
    -- XToScreenExact + B42's anti-jitter offset; do not add cameraOff again.
    local sx = (isoToScreenX(playerIndex, worldPos:x(), worldPos:y(), groundZ) - screenLeft) * zoom
    local sy = (isoToScreenY(playerIndex, worldPos:x(), worldPos:y(), groundZ) - screenTop) * zoom
    return sx, sy
end

local function isFootprintPointVisible(vehicle, localX, localZ, groundZ, playerIndex)
    vehicle:getWorldPos(localX, 0.0, localZ, visibilityPos)
    local square = getCell():getGridSquare(
        math.floor(visibilityPos:x()),
        math.floor(visibilityPos:y()),
        groundZ
    )

    return square ~= nil
        and square:getLightInfo(playerIndex) ~= nil
        and square:isSeen(playerIndex)
        and square:isCouldSee(playerIndex)
end

local function footprintVisibility(vehicle, offsetX, offsetZ, halfX, halfZ, groundZ, playerIndex)
    local visible = 0
    local sampleX = halfX * 0.82
    local sampleZ = halfZ * 0.82

    if isFootprintPointVisible(vehicle, offsetX, offsetZ, groundZ, playerIndex) then visible = visible + 1 end
    if isFootprintPointVisible(vehicle, offsetX - sampleX, offsetZ, groundZ, playerIndex) then visible = visible + 1 end
    if isFootprintPointVisible(vehicle, offsetX + sampleX, offsetZ, groundZ, playerIndex) then visible = visible + 1 end
    if isFootprintPointVisible(vehicle, offsetX, offsetZ - sampleZ, groundZ, playerIndex) then visible = visible + 1 end
    if isFootprintPointVisible(vehicle, offsetX, offsetZ + sampleZ, groundZ, playerIndex) then visible = visible + 1 end

    return visible / 5.0
end

local function smoothstep(edge0, edge1, x)
    local t = (x - edge0) / (edge1 - edge0)
    if t <= 0.0 then return 0.0 end
    if t >= 1.0 then return 1.0 end
    return t * t * (3.0 - 2.0 * t)
end

-- Range of base + a * da + b * db over the rectangle [a0, a1] x [b0, b1].
local function affineRange(base, da, db, a0, a1, b0, b1)
    local lo, hi = base, base
    if da >= 0.0 then
        lo = lo + a0 * da
        hi = hi + a1 * da
    else
        lo = lo + a1 * da
        hi = hi + a0 * da
    end
    if db >= 0.0 then
        lo = lo + b0 * db
        hi = hi + b1 * db
    else
        lo = lo + b1 * db
        hi = hi + b0 * db
    end
    return lo, hi
end

local function readOcclusionTuning()
    latIn = tonumber(REFZ04.GLOW_OCCLUDER_LATERAL_IN) or 0.30
    latOut = tonumber(REFZ04.GLOW_OCCLUDER_LATERAL_OUT) or 0.52
    legsIn = tonumber(REFZ04.GLOW_OCCLUDER_LEGS_LATERAL_IN) or 0.14
    legsOut = tonumber(REFZ04.GLOW_OCCLUDER_LEGS_LATERAL_OUT) or 0.28
    hipLo = tonumber(REFZ04.GLOW_OCCLUDER_HIP_LO) or 1.50
    hipHi = tonumber(REFZ04.GLOW_OCCLUDER_HIP_HI) or 2.30
    -- Region tests below must stay conservative for both widths.
    if legsOut > latOut then latOut = legsOut end
    frontOut = tonumber(REFZ04.GLOW_OCCLUDER_FRONT_OUT) or -0.30
    frontIn = tonumber(REFZ04.GLOW_OCCLUDER_FRONT_IN) or -0.08
    backIn = tonumber(REFZ04.GLOW_OCCLUDER_BACK_IN) or 3.40
    backOut = tonumber(REFZ04.GLOW_OCCLUDER_BACK_OUT) or 4.20
    minCell = tonumber(REFZ04.GLOW_OCCLUDER_MIN_CELL) or 0.14
end

-- World-space box around every neon footprint drawn this frame, grown by the
-- occluder reach. Players outside it cannot touch any glow.
local boxMinX, boxMinY, boxMaxX, boxMaxY = 0, 0, 0, 0

local function addOccluder(player, playerIndex)
    if not player or seenPlayers[player] then return end
    seenPlayers[player] = true

    -- Cheapest rejection first: most online players are nowhere near a neon car.
    local x = player:getX()
    local y = player:getY()
    if x < boxMinX or x > boxMaxX or y < boxMinY or y > boxMaxY then return end

    -- Seated players are drawn inside the cabin, above the neon footprint.
    if player:isDead() or player:getVehicle() then return end

    -- Hidden or faded-out players must not punch a visible hole in the glow.
    local alpha = tonumber(player:getAlpha(playerIndex)) or 0.0
    if alpha <= 0.02 then return end

    occluderCount = occluderCount + 1
    local occluder = occluders[occluderCount]
    if not occluder then
        occluder = {}
        occluders[occluderCount] = occluder
    end

    occluder.diff = x - y
    occluder.sum = x + y
    occluder.z = math.floor(player:getZ())
    occluder.alpha = math.min(alpha, 1.0)
end

-- B42's FBO renderer draws every player (FBORenderCell.renderPlayers) before
-- firing RenderOpaqueObjectsInWorld, and SpriteRenderer quads carry no usable
-- depth. Zombies and vehicles are drawn afterwards and already cover the glow.
local function gatherOccluders(playerIndex, drawCount)
    for player in pairs(seenPlayers) do
        seenPlayers[player] = nil
    end
    occluderCount = 0

    -- Ground up to backOut behind a player (and |frontOut| in front) can be
    -- covered by them; the scaled glow layers reach a little past the core.
    local reach = math.max(backOut, -frontOut) + 1.0
    for index = 1, drawCount do
        local entry = drawPool[index]
        if index == 1 or entry.minX < boxMinX then boxMinX = entry.minX end
        if index == 1 or entry.minY < boxMinY then boxMinY = entry.minY end
        if index == 1 or entry.maxX > boxMaxX then boxMaxX = entry.maxX end
        if index == 1 or entry.maxY > boxMaxY then boxMaxY = entry.maxY end
    end
    boxMinX = boxMinX - reach
    boxMinY = boxMinY - reach
    boxMaxX = boxMaxX + reach
    boxMaxY = boxMaxY + reach

    for index = 0, getNumActivePlayers() - 1 do
        addOccluder(getSpecificPlayer(index), playerIndex)
    end

    if isClient() then
        local online = getOnlinePlayers()
        if online then
            for index = 0, online:size() - 1 do
                addOccluder(online:get(index), playerIndex)
            end
        end
    end
end

-- In iso projection screen X follows (x - y) and screen Y follows (x + y).
-- Ground behind a player (smaller x + y) within the player's lateral width is
-- drawn on screen where the player's body already is.
local function occlusionAt(occluder, diff, sum)
    local lateral = math.abs(diff - occluder.diff)
    if lateral >= latOut then return 0.0 end
    local depth = occluder.sum - sum
    if depth <= frontOut or depth >= backOut then return 0.0 end

    local body = smoothstep(hipLo, hipHi, depth)
    local widthIn = legsIn + (latIn - legsIn) * body
    local widthOut = legsOut + (latOut - legsOut) * body

    return (1.0 - smoothstep(widthIn, widthOut, lateral))
        * smoothstep(frontOut, frontIn, depth)
        * (1.0 - smoothstep(backIn, backOut, depth))
        * occluder.alpha
end

local function classifyRegion(entry, a0, a1, b0, b1)
    local diffLo, diffHi = affineRange(entry.diff0, entry.diffA, entry.diffB, a0, a1, b0, b1)
    local sumLo, sumHi = affineRange(entry.sum0, entry.sumA, entry.sumB, a0, a1, b0, b1)
    local touched = false

    for index = 1, entry.occluderCount do
        local occluder = entry.occluders[index]
        local latLo = diffLo - occluder.diff
        local latHi = diffHi - occluder.diff
        local depthLo = occluder.sum - sumHi
        local depthHi = occluder.sum - sumLo

        if latLo < latOut and latHi > -latOut and depthHi > frontOut and depthLo < backOut then
            if occluder.alpha >= 0.999
                    and latLo >= -math.min(latIn, legsIn) and latHi <= math.min(latIn, legsIn)
                    and depthLo >= frontIn and depthHi <= backIn then
                return REGION_HIDDEN
            end
            touched = true
        end
    end

    return touched and REGION_MIXED or REGION_CLEAR
end

local function visibilityAt(entry, a, b)
    local diff = entry.diff0 + a * entry.diffA + b * entry.diffB
    local sum = entry.sum0 + a * entry.sumA + b * entry.sumB
    local visibility = 1.0

    for index = 1, entry.occluderCount do
        local visible = 1.0 - occlusionAt(entry.occluders[index], diff, sum)
        if visible < visibility then visibility = visible end
    end

    return visibility
end

local function assignOccluders(entry, lo, hi)
    local diffLo, diffHi = affineRange(entry.diff0, entry.diffA, entry.diffB, lo, hi, lo, hi)
    local sumLo, sumHi = affineRange(entry.sum0, entry.sumA, entry.sumB, lo, hi, lo, hi)
    local count = 0

    for index = 1, occluderCount do
        local occluder = occluders[index]
        if occluder.z == entry.floorZ
                and diffLo - occluder.diff < latOut
                and diffHi - occluder.diff > -latOut
                and occluder.sum - sumLo > frontOut
                and occluder.sum - sumHi < backOut then
            count = count + 1
            entry.occluders[count] = occluder
        end
    end

    entry.occluderCount = count
end

local function getTextureUV(texture)
    local uv = uvCache[texture]
    if not uv then
        uv = {
            u0 = texture:getXStart(),
            u1 = texture:getXEnd(),
            v0 = texture:getYStart(),
            v1 = texture:getYEnd(),
        }
        uvCache[texture] = uv
    end
    return uv
end

-- Footprint parameters: a runs right -> left, b runs front -> rear, matching
-- the corner order and UV mapping of the 13-argument renderPoly.
local function emitRegion(renderer, entry, a0, a1, b0, b1, alpha)
    local x1, y1 = entry.x1, entry.y1
    local ax, ay = entry.ax, entry.ay
    local bx, by = entry.bx, entry.by
    local u0 = layerU0 + (a0 - layerLo) * layerUScale
    local u1 = layerU0 + (a1 - layerLo) * layerUScale
    local v0 = layerV0 + (b0 - layerLo) * layerVScale
    local v1 = layerV0 + (b1 - layerLo) * layerVScale

    renderer:renderPoly(
        layerTexture,
        x1 + a0 * ax + b0 * bx, y1 + a0 * ay + b0 * by,
        x1 + a1 * ax + b0 * bx, y1 + a1 * ay + b0 * by,
        x1 + a1 * ax + b1 * bx, y1 + a1 * ay + b1 * by,
        x1 + a0 * ax + b1 * bx, y1 + a0 * ay + b1 * by,
        layerR, layerG, layerB, alpha,
        u0, v0, u1, v0, u1, v1, u0, v1
    )
end

-- Draw untouched areas as large quads and only subdivide where a player's
-- silhouette crosses the footprint, fading the glow out behind the body.
local function drawRegion(renderer, entry, a0, a1, b0, b1)
    local region = classifyRegion(entry, a0, a1, b0, b1)
    if region == REGION_HIDDEN then return end
    if region == REGION_CLEAR then
        emitRegion(renderer, entry, a0, a1, b0, b1, layerAlpha)
        return
    end

    local splitA = (a1 - a0) * entry.lenA > minCell
    local splitB = (b1 - b0) * entry.lenB > minCell
    if not splitA and not splitB then
        local visibility = visibilityAt(entry, (a0 + a1) * 0.5, (b0 + b1) * 0.5)
        if visibility > 0.004 then
            emitRegion(renderer, entry, a0, a1, b0, b1, layerAlpha * visibility)
        end
        return
    end

    local am = (a0 + a1) * 0.5
    local bm = (b0 + b1) * 0.5
    if splitA and splitB then
        drawRegion(renderer, entry, a0, am, b0, bm)
        drawRegion(renderer, entry, am, a1, b0, bm)
        drawRegion(renderer, entry, a0, am, bm, b1)
        drawRegion(renderer, entry, am, a1, bm, b1)
    elseif splitA then
        drawRegion(renderer, entry, a0, am, b0, b1)
        drawRegion(renderer, entry, am, a1, b0, b1)
    else
        drawRegion(renderer, entry, a0, a1, b0, bm)
        drawRegion(renderer, entry, a0, a1, bm, b1)
    end
end

local function buildDraw(vehicle, state, playerIndex, drawIndex)
    local script = vehicle:getScript()
    local extents = script and script:getShadowExtents()
    local offset = script and script:getShadowOffset()
    if not extents or not offset then return false end

    local halfX = extents:x() * 0.5 * (tonumber(REFZ04.GLOW_FOOTPRINT_SCALE_X) or 0.96)
    local halfZ = extents:y() * 0.5 * (tonumber(REFZ04.GLOW_FOOTPRINT_SCALE_Z) or 0.96)
    if halfX <= 0.0 or halfZ <= 0.0 then return false end

    local zoom = getCore():getZoom(playerIndex)
    local screenLeft = getPlayerScreenLeft(playerIndex)
    local screenTop = getPlayerScreenTop(playerIndex)
    local groundZ = math.floor(vehicle:getZ())
    local square = vehicle:getSquare()
    if square and square:hasSlopedSurface() then
        groundZ = square:getApparentZ(vehicle:getX() % 1.0, vehicle:getY() % 1.0)
    end

    local visibility = footprintVisibility(
        vehicle,
        offset:x(),
        offset:y(),
        halfX,
        halfZ,
        math.floor(vehicle:getZ()),
        playerIndex
    )
    if visibility <= 0.0 then return false end

    local entry = drawPool[drawIndex]
    if not entry then
        entry = {
            occluders = {},
            occluderCount = 0,
        }
        drawPool[drawIndex] = entry
    end

    local left = offset:x() - halfX
    local right = offset:x() + halfX
    local front = offset:y() + halfZ
    local rear = offset:y() - halfZ

    -- Match BaseVehicle.renderShadow's vertex order. The PNG's long axis is
    -- mapped front-to-rear, so every baked light segment rotates with it.
    entry.x1, entry.y1 = localToRenderScreen(vehicle, right, front, groundZ, playerIndex, zoom, screenLeft, screenTop)
    local wx1, wy1 = worldPos:x(), worldPos:y()
    entry.x2, entry.y2 = localToRenderScreen(vehicle, left, front, groundZ, playerIndex, zoom, screenLeft, screenTop)
    local wx2, wy2 = worldPos:x(), worldPos:y()
    entry.x3, entry.y3 = localToRenderScreen(vehicle, left, rear, groundZ, playerIndex, zoom, screenLeft, screenTop)
    entry.x4, entry.y4 = localToRenderScreen(vehicle, right, rear, groundZ, playerIndex, zoom, screenLeft, screenTop)
    local wx4, wy4 = worldPos:x(), worldPos:y()

    -- The footprint is a parallelogram both on screen and on the ground, so
    -- any point is corner 1 + a * (corner 2 - corner 1) + b * (corner 4 - corner 1).
    entry.ax, entry.ay = entry.x2 - entry.x1, entry.y2 - entry.y1
    entry.bx, entry.by = entry.x4 - entry.x1, entry.y4 - entry.y1
    entry.diff0 = wx1 - wy1
    entry.diffA = (wx2 - wy2) - entry.diff0
    entry.diffB = (wx4 - wy4) - entry.diff0
    entry.sum0 = wx1 + wy1
    entry.sumA = (wx2 + wy2) - entry.sum0
    entry.sumB = (wx4 + wy4) - entry.sum0
    entry.lenA = math.sqrt((wx2 - wx1) * (wx2 - wx1) + (wy2 - wy1) * (wy2 - wy1))
    entry.lenB = math.sqrt((wx4 - wx1) * (wx4 - wx1) + (wy4 - wy1) * (wy4 - wy1))
    entry.floorZ = math.floor(vehicle:getZ())
    local wx3 = wx2 + wx4 - wx1
    local wy3 = wy2 + wy4 - wy1
    entry.minX = math.min(wx1, wx2, wx3, wx4)
    entry.minY = math.min(wy1, wy2, wy3, wy4)
    entry.maxX = math.max(wx1, wx2, wx3, wx4)
    entry.maxY = math.max(wy1, wy2, wy3, wy4)

    local coreScale = math.min(
        tonumber(REFZ04.GLOW_FOOTPRINT_SCALE_X) or 0.96,
        tonumber(REFZ04.GLOW_FOOTPRINT_SCALE_Z) or 0.96
    )
    entry.haloScale = (tonumber(REFZ04.GLOW_HALO_FOOTPRINT_SCALE) or 1.00) / coreScale
    entry.washScale = (tonumber(REFZ04.GLOW_WASH_FOOTPRINT_SCALE) or 1.04) / coreScale

    local color = REFZ04.Colors[REFZ04.normalizedColorIndex(state.color)]
    entry.r = color.r
    entry.g = color.g
    entry.b = color.b
    entry.washR = color.washR or color.r
    entry.washG = color.washG or color.g
    entry.washB = color.washB or color.b
    entry.coreR = color.coreR or color.r
    entry.coreG = color.coreG or color.g
    entry.coreB = color.coreB or color.b
    entry.washAlpha = (color.washAlpha or 1.0) * visibility
    entry.haloAlpha = (color.haloAlpha or 1.0) * visibility
    entry.tubeAlpha = (color.tubeAlpha or 1.0) * visibility
    local textureProfile = getTextureProfile(vehicle)
    entry.washTexture = textureProfile.wash
    entry.haloTexture = textureProfile.halo
    entry.tubeTexture = textureProfile.tube
    entry.vehicleId = vehicle:getId()
    return true
end

local function drawLayer(renderer, texture, entry, scale, r, g, b, alpha)
    local lo = 0.5 - 0.5 * scale
    local hi = 0.5 + 0.5 * scale

    if entry.occluderCount == 0 then
        local x1, y1 = entry.x1, entry.y1
        local ax, ay = entry.ax, entry.ay
        local bx, by = entry.bx, entry.by
        renderer:renderPoly(
            texture,
            x1 + lo * ax + lo * bx, y1 + lo * ay + lo * by,
            x1 + hi * ax + lo * bx, y1 + hi * ay + lo * by,
            x1 + hi * ax + hi * bx, y1 + hi * ay + hi * by,
            x1 + lo * ax + hi * bx, y1 + lo * ay + hi * by,
            r, g, b, alpha
        )
        return
    end

    local uv = getTextureUV(texture)
    layerTexture = texture
    layerLo = lo
    layerU0 = uv.u0
    layerV0 = uv.v0
    layerUScale = (uv.u1 - uv.u0) / scale
    layerVScale = (uv.v1 - uv.v0) / scale
    layerR, layerG, layerB, layerAlpha = r, g, b, alpha
    drawRegion(renderer, entry, lo, hi, lo, hi)
end

local function collectDraws(playerIndex, level)
    refreshCandidates(getTimestampMs())
    local drawCount = 0

    for index = 1, #candidates do
        local vehicle = candidates[index]
        local state = getDrawableState(vehicle, playerIndex, level)
        if state and buildDraw(vehicle, state, playerIndex, drawCount + 1) then
            drawCount = drawCount + 1
            drawPool[drawCount].occluderCount = 0
            if not loggedFirstCandidate then
                loggedFirstCandidate = true
                print("[REFZ04] active Kit Neon found on vehicle " .. tostring(vehicle:getId()))
            end
        end
    end

    -- Only the B42 FBO path draws after the players; the classic floor-layer
    -- fallback runs before characters and needs no masking. Players are only
    -- scanned when at least one neon is actually on screen.
    if level == nil and drawCount > 0 then
        readOcclusionTuning()
        gatherOccluders(playerIndex, drawCount)
        if occluderCount > 0 then
            for index = 1, drawCount do
                local entry = drawPool[index]
                local maxScale = math.max(1.0, entry.haloScale, entry.washScale)
                assignOccluders(entry, 0.5 - 0.5 * maxScale, 0.5 + 0.5 * maxScale)
            end
        end
    end

    return drawCount
end

local function drawPasses(renderer, drawCount)
    renderer:setDoAdditive(true)
    for index = 1, drawCount do
        local entry = drawPool[index]
        drawLayer(
            renderer,
            entry.washTexture,
            entry,
            entry.washScale,
            entry.washR,
            entry.washG,
            entry.washB,
            (tonumber(REFZ04.GLOW_WASH_ALPHA) or 0.55) * entry.washAlpha
        )
    end

    for index = 1, drawCount do
        local entry = drawPool[index]
        drawLayer(
            renderer,
            entry.haloTexture,
            entry,
            entry.haloScale,
            entry.r,
            entry.g,
            entry.b,
            (tonumber(REFZ04.GLOW_HALO_ALPHA) or 1.0) * entry.haloAlpha
        )
    end

    renderer:setDoAdditive(false)
    renderer:glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA)
    for index = 1, drawCount do
        local entry = drawPool[index]
        drawLayer(
            renderer,
            entry.tubeTexture,
            entry,
            1.0,
            entry.coreR,
            entry.coreG,
            entry.coreB,
            (tonumber(REFZ04.GLOW_TUBE_ALPHA) or 0.98) * entry.tubeAlpha
        )
    end
end

local function renderWorldLayer(playerIndex, level)
    if not ensureTextures() then return end

    local prepareOK, drawCount = pcall(collectDraws, playerIndex, level)
    if not prepareOK then
        if not loggedPrepareError then
            loggedPrepareError = true
            print("[REFZ04] Kit Neon preparation error: " .. tostring(drawCount))
        end
        return
    end
    if drawCount == 0 then return end

    local renderer = SpriteRenderer.instance
    local isFBO = level == nil
    local previousAdditive = renderer:getDoAdditive()

    -- The B42 FBO renderer calls this layer immediately before vehicles.
    -- Temporarily disabling depth matches the game's own world helpers. The
    -- protected draw guarantees restoration even if a bad third-party vehicle
    -- or texture raises an exception while the frame is being queued.
    if isFBO then
        renderer:StartShader(0, playerIndex)
        renderer:glDepthMask(false)
        renderer:glDisable(GL_DEPTH_TEST)
    end

    local renderOK, renderError = pcall(drawPasses, renderer, drawCount)

    renderer:setDoAdditive(previousAdditive)
    renderer:glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA)

    if isFBO then
        renderer:glEnable(GL_DEPTH_TEST)
        renderer:glDepthFunc(GL_ALWAYS)
        renderer:glDepthMask(false)
        renderer:EndShader()
    end

    if not renderOK then
        if not loggedRenderError then
            loggedRenderError = true
            print("[REFZ04] Kit Neon render error: " .. tostring(renderError))
        end
        return
    end

    if not loggedFirstRender then
        loggedFirstRender = true
        print("[REFZ04] B42 world-layer Kit Neon rendered for vehicle " .. tostring(drawPool[1].vehicleId))
    end
end

function VisualGlow.invalidateCache()
    nextCandidateRefresh = 0
end

function VisualGlow.OnRenderOpaqueObjectsInWorld(playerIndex)
    renderWorldLayer(tonumber(playerIndex) or 0, nil)
end

-- Classic renderer fallback. B42's default FBO path never fires this event,
-- so the two callbacks cannot double-render the effect.
function VisualGlow.OnPostFloorLayerDraw(level)
    renderWorldLayer(0, tonumber(level) or 0)
end

Events.RenderOpaqueObjectsInWorld.Add(VisualGlow.OnRenderOpaqueObjectsInWorld)
Events.OnPostFloorLayerDraw.Add(VisualGlow.OnPostFloorLayerDraw)

REFZ04.VisualGlow = VisualGlow
