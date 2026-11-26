-- NPCZ: turning a zombie body into a person, and keeping it one.
--
-- The body is a projection, never the truth. The server creates it and
-- stamps it; then EVERY machine that can see it dresses it up locally,
-- because none of what makes it look human is replicated:
--
--   * the skin and hair live in the body's HumanVisual;
--   * the clothes' blood, dirt and holes live in each ItemVisual;
--   * the pose comes from an animation variable (NPCZBody), which our
--     AnimSet node (media/AnimSets/zombie/idle/npcz_idle.xml) reads to play
--     a standing human idle instead of the zombie sway.
--
-- And none of it shows until the model is rebuilt: changing a HumanVisual
-- does nothing on screen by itself, the engine keeps drawing the model it
-- already built. resetModel() is the step that makes the change visible.
--
--   NPCZ.Body.stamp(zed, rec)             server: write the identity onto the body
--   NPCZ.Body.apply(zed, stamp)           any machine: make it look human (once, and
--                                         again if the engine rebuilt the visual)
--   NPCZ.Body.keep(zed)                   any machine, every tick: undo the zombie brain
--   NPCZ.Body.hold(zed, stamp, driving)   the driving machine only: back on its tile
--   NPCZ.Body.isAlive(zed)                still standing?
--   NPCZ.Body.isDown(zed)                 on the floor, falling or staggering (no shooting)
--
-- A "stamp" is a plain table: { id, name, female, skin, hair, outfit, role,
-- state, owner, label, ax, ay, az, dir }. The server reads it off the body's
-- ModData; a multiplayer client builds it from the server's sync (the
-- ModData does not reliably reach clients).

NPCZ = NPCZ or {}
NPCZ.Body = NPCZ.Body or {}

local B = NPCZ.Body
local MD = NPCZ.MD

-- Body -> signature of the stamp we last dressed it with.
local dressed = setmetatable({}, { __mode = "k" })
-- Body -> ms of the last "is it still human" check.
local checkedAt = setmetatable({}, { __mode = "k" })

-- The outfit is NOT re-applied on clients. addZombiesInOutfit dresses the
-- body on the server and every client rebuilds the same clothes from the
-- body's persistent outfit id. Calling dressInNamedOutfit anywhere after the
-- spawn rolls a NEW outfit id, and the id is one of the two keys a client
-- uses to recognise the body (NPCZ.Client.stampFor): re-dressing is what
-- makes a client lose track of who the body is.

-- How often an already-dressed body is looked at again. The engine can
-- rebuild a zombie's visual (a packet, a model reload); when it does, the
-- rotten skin comes back and has to be replaced. Short: until then players
-- see a walker. The check is a handful of reads per body.
local RECHECK_MS = 250

local function signatureOf(stamp)
    if not stamp then return "" end
    return table.concat({
        tostring(stamp.id), tostring(stamp.name), tostring(stamp.female),
        tostring(stamp.skin), tostring(stamp.hair), tostring(stamp.outfit),
        tostring(stamp.beard), tostring(stamp.hairColor),
        tostring(stamp.weapon), tostring(stamp.held), tostring(stamp.state),
    }, "|")
end

-- Not dead, and still in the world. B42 has no isRemoved() (asking for it
-- always answered nil, so a body the engine took out -- a chunk unloading
-- with it inside -- passed for a living one). removeFromSquare clears the
-- square, and a body is put on its square before the spawn returns, so the
-- square is the test. About five seconds after the removal the engine hands
-- this same object to the next zombie it spawns (VirtualZombieManager's
-- reusable pool), back in the world: whoever keeps a body for a record must
-- also check the body still carries that record (NPCZ_13_Bodies).
function B.isAlive(zed)
    if zed == nil then return false end
    local dead = NPCZ.invoke(zed, "isDead")
    if dead == true then return false end
    if NPCZ.invoke(zed, "getCurrentSquare") == nil then return false end
    return true
end

-- ---------------------------------------------------------------- stamping

function B.stamp(zed, rec)
    if zed == nil or rec == nil then return false end
    local data = nil
    local ok = pcall(function() data = zed:getModData() end)
    if not ok or data == nil then return false end

    data[MD.id] = rec.id
    data[MD.name] = rec.name
    data[MD.female] = rec.female == true
    data[MD.skin] = rec.skin
    data[MD.hair] = rec.hair
    data[MD.beard] = rec.beard
    data[MD.hcolor] = rec.hairColor
    data[MD.outfit] = rec.outfit
    data[MD.weapon] = rec.weapon
    -- The server knows what is in the hand (NPCZ_19_Inventory); a record
    -- handed in by anything else just holds its gun.
    data[MD.held] = NPCZ.heldOf and NPCZ.heldOf(rec) or rec.weapon
    data[MD.role] = rec.role
    data[MD.state] = rec.state
    data[MD.owner] = rec.owner
    data[MD.label] = rec.label
    data[MD.ax] = rec.x
    data[MD.ay] = rec.y
    data[MD.az] = rec.z or 0
    data[MD.dir] = rec.dir or "S"

    -- Population managers, vanilla and modded, read these before they take a
    -- zombie away or make it wander.
    data.WZ_Skip = true
    data.SkipWandering = true
    data.WanderingZombies = false

    NPCZ.call(zed, "transmitModData")
    return true
end

-- ------------------------------------------------------------- humanizing

-- The zombie's wounds (ZedDmg_*: torn face, bullet holes, bandages) are not
-- blood: they are extra models in the HumanVisual's body-visual list, drawn
-- over whatever skin the body has. A person has none of them.
local function bodyVisualCount(visual)
    local list = NPCZ.invoke(visual, "getBodyVisuals")
    if list == nil then return 0, nil end
    return NPCZ.invoke(list, "size") or 0, list
end

local function isLivingSkin(zed)
    local visual = NPCZ.invoke(zed, "getHumanVisual")
    if visual == nil then return true end
    if bodyVisualCount(visual) > 0 then return false end
    local skin = NPCZ.invoke(visual, "getSkinTexture")
    if type(skin) ~= "string" then return false end
    return skin:find("^MaleBody") ~= nil or skin:find("^FemaleBody") ~= nil
end

local function bodyPartCount()
    if not (BloodBodyPartType and BloodBodyPartType.MAX) then return 0 end
    local ok, count = pcall(function() return BloodBodyPartType.MAX:index() end)
    if ok and type(count) == "number" then return count end
    return 0
end

local function bodyPart(index)
    local part = nil
    pcall(function() part = BloodBodyPartType.FromIndex(index) end)
    return part
end

-- The living skin, clean, with the stamp's hair.
local function dressSkin(zed, stamp)
    local visual = NPCZ.invoke(zed, "getHumanVisual")
    if visual == nil then return end

    NPCZ.call(visual, "removeDirt")
    NPCZ.call(visual, "removeBlood")
    NPCZ.call(zed, "clearBlood")

    local wounds, list = bodyVisualCount(visual)
    if wounds > 0 then NPCZ.call(list, "clear") end

    -- removeBlood leaves per-location values behind on some builds.
    for index = 0, bodyPartCount() - 1 do
        local part = bodyPart(index)
        if part then
            NPCZ.call(visual, "setDirt", part, 0)
            NPCZ.call(visual, "setBlood", part, 0)
        end
    end

    -- Five tones in the game (media/textures/Body: MaleBody01a..05a, FemaleBody01..05).
    local skin = math.floor(NPCZ.clamp(stamp and stamp.skin, 1, 5, 1))
    if stamp and stamp.female then
        NPCZ.call(visual, "setSkinTextureName", "FemaleBody0" .. tostring(skin))
    else
        NPCZ.call(visual, "setSkinTextureName", "MaleBody0" .. tostring(skin) .. "a")
        -- Clean-shaven unless a custom look asks for a beard (NPCZ_40_Chars).
        NPCZ.call(visual, "setBeardModel", tostring(stamp and stamp.beard or ""))
    end

    local hair = stamp and stamp.hair
    if hair == nil or tostring(hair) == "" then
        hair = NPCZ.Appearance.randomHair(stamp and stamp.female)
    end
    NPCZ.call(visual, "setHairModel", tostring(hair))

    -- A hair colour from the palette (NPCZ.Appearance.HAIR_COLORS); nil keeps
    -- the one the engine rolled. The beard follows the hair.
    local color = NPCZ.Appearance.hairColor and NPCZ.Appearance.hairColor(stamp and stamp.hairColor)
    if color and ImmutableColor and ImmutableColor.new then
        local ok, immutable = pcall(ImmutableColor.new, color[1], color[2], color[3], 1)
        if ok and immutable then
            NPCZ.call(visual, "setHairColor", immutable)
            NPCZ.call(visual, "setBeardColor", immutable)
        end
    end
end

-- The engine decorates every piece of a zombie's clothing with blood, dirt
-- and holes. A person holding a post wears clean kit.
local function cleanClothes(zed)
    local visuals = NPCZ.invoke(zed, "getItemVisuals")
    if visuals == nil then return end
    local count = NPCZ.invoke(visuals, "size") or 0
    local parts = bodyPartCount()
    for i = 0, count - 1 do
        local item = NPCZ.invoke(visuals, "get", i)
        if item then
            NPCZ.call(item, "removeBlood")
            NPCZ.call(item, "removeDirt")
            for index = 0, parts - 1 do
                local part = bodyPart(index)
                if part then
                    NPCZ.call(item, "setBlood", part, 0)
                    NPCZ.call(item, "setDirt", part, 0)
                    NPCZ.call(item, "removeHole", index)
                end
            end
        end
    end
end

local function rebuildModel(zed)
    NPCZ.call(zed, "resetModelNextFrame")
    NPCZ.call(zed, "resetModel")
end

-- The behaviour half: pick no fights, make no noise. The zombie brain's off
-- switch (setUseless) is NOT touched here: apply() runs on every machine,
-- and only the machine that drives the body may flip it (B.keep).
local function behaveHuman(zed, stamp)
    NPCZ.call(zed, "setNoTeeth", true)
    NPCZ.call(zed, "setCrawler", false)
    NPCZ.call(zed, "setBecomeCrawler", false)
    NPCZ.call(zed, "setFakeDead", false)
    NPCZ.call(zed, "setForceFakeDead", false)
    NPCZ.call(zed, "setSitAgainstWall", false)
    NPCZ.call(zed, "setFallOnFront", false)
    NPCZ.call(zed, "setKnockedDown", false)
    NPCZ.call(zed, "setReanimate", false)
    NPCZ.call(zed, "setZombiesDontAttack", true)
    NPCZ.call(zed, "setTarget", nil)

    local emitter = NPCZ.invoke(zed, "getEmitter")
    if emitter then NPCZ.call(emitter, "stopAll") end

    local descriptor = NPCZ.invoke(zed, "getDescriptor")
    if descriptor then NPCZ.call(descriptor, "setVoicePrefix", "NPCZSilent") end

    if stamp.name and stamp.name ~= "" then
        NPCZ.call(zed, "setCustomName", stamp.name)
        NPCZ.call(zed, "setDisplayName", stamp.name)
    end

    -- The variable our AnimSet node keys on: while it is true the body plays
    -- a standing human idle. Animation variables are per machine, so every
    -- machine sets it for itself.
    NPCZ.call(zed, "setVariable", NPCZ.BODY_VAR, true)
    NPCZ.call(zed, "setVariable", "NoLungeTarget", true)
    -- Our walk nodes key on this gait and on a walk type vanilla's own walk
    -- nodes never use, so a walking body plays a person's walk.
    NPCZ.call(zed, "setVariable", NPCZ.VAR_GAIT, "Walk")
    NPCZ.call(zed, "setWalkType", NPCZ.WALK_TYPE)
end

function B.apply(zed, stamp)
    if zed == nil then return false end
    stamp = stamp or NPCZ.readStamp(zed)
    if stamp == nil then return false end

    local signature = signatureOf(stamp)
    local now = NPCZ.msNow()

    if dressed[zed] == signature then
        -- Already dressed as this person. Look again now and then: if the
        -- engine rebuilt the visual, the rotten skin is back.
        if now - (checkedAt[zed] or 0) < RECHECK_MS then return true end
        checkedAt[zed] = now
        if isLivingSkin(zed) then return true end
    end

    dressed[zed] = signature
    checkedAt[zed] = now

    NPCZ.call(zed, "setFemaleEtc", stamp.female == true)
    behaveHuman(zed, stamp)
    if NPCZ.Arms then
        NPCZ.Arms.equip(zed, stamp.held or stamp.weapon, stamp.id)
    end
    dressSkin(zed, stamp)
    cleanClothes(zed)
    rebuildModel(zed)
    return true
end

-- Forget what we dressed a body as. Called when a body is taken away, so a
-- recycled zombie object never inherits the last person's signature.
function B.forget(zed)
    if zed == nil then return end
    dressed[zed] = nil
    checkedAt[zed] = nil
end

-- ------------------------------------------------------------------- keep

local function actionStateOf(zed)
    local name = NPCZ.invoke(zed, "getActionStateName")
    if type(name) == "string" then return name end
    return ""
end

local function isLunge(state)
    return state:find("lunge", 1, true) ~= nil
end

-- The zombie bite (and its clawing at a car with a player in it). The brain
-- is on while a body walks (keep, below): a player next to it is spotted in
-- the engine's update AFTER OnZombieUpdate ran, and the animation state
-- machine takes the body into the bite that same frame (bAttack is live:
-- a target within reach) -- clearing the target here never gets in first.
-- So the body is taken out on the next update, and our AnimSet nodes
-- (AnimSets/zombie/attack*) show a person standing meanwhile.
local ATTACK_STATES = {
    attack = true, ["attack-network"] = true,
    attackvehicle = true, ["attackvehicle-network"] = true,
}

-- The zombie body's ways of ending up on the floor: knocked down by a shot
-- (knockeddown-shotChestL...), a fall, lying there, playing dead, getting
-- up again (AnimSets/zombie of the game).
local GROUND_STATES = {
    "knockeddown", "falldown", "onground", "onfloor", "fakedead", "getup", "gettingUp", "getdown", "sitting",
    "ragdoll",
}
-- On the way down or not steady on their feet: no aim, no shot (B.isDown).
-- Not stood up by keep: a stagger or a fall from a height plays out.
local UNSTEADY_STATES = { "staggerback", "falling", "vehicleCollision" }

local function anyIn(list, state)
    for index = 1, #list do
        if state:find(list[index], 1, true) then return true end
    end
    return false
end

local function isGroundState(state)
    return anyIn(GROUND_STATES, state)
end

-- A B42 ragdoll fall: the physics holds the body on the floor whatever the
-- action state says, until the simulation settles.
local function ragdolling(zed)
    return NPCZ.invoke(zed, "isRagdollSimulationActive") == true
end

-- On the floor, falling or staggering: a person there does not aim, shoot
-- or swing (NPCZ_23_Drive) -- to the players, a body lying on the floor and
-- firing.
function B.isDown(zed)
    if zed == nil then return false end
    local state = actionStateOf(zed)
    if state ~= "" and (isGroundState(state) or anyIn(UNSTEADY_STATES, state)) then return true end
    return ragdolling(zed)
end

-- Alive and meant to stay alive: a real death (health 0, NPCZ_17_Combat)
-- plays out untouched.
local function livingBody(zed)
    if NPCZ.invoke(zed, "isDead") == true then return false end
    return (tonumber(NPCZ.invoke(zed, "getHealth")) or 1) > 0
end

-- The per-tick upkeep, on every machine that has the body: the server, the
-- client driving it and every client holding a copy. Vanilla AI keeps
-- trying to take the body back -- it notices a player, lunges, turns to a
-- noise, decides to crawl after a hit -- and each of those has to be undone
-- the same tick or the person visibly turns into a walker for a moment.
-- Flags only: nothing here moves the body.
--
-- Split in two, because it runs for every body of ours every tick:
--   * fast (every call): what the zombie brain undoes within a frame --
--     its target, the off switch, a lunge, a turn to a noise;
--   * slow (every SLOW_MS per body): what only drifts -- crawling flags,
--     the animation flags, window thumping, zombie groans, the weapon.
--
-- opts (all optional):
--   driving   this machine drives the body (the only one that may switch
--             the zombie brain off and on)
--   walking   it is on a walk of ours: the brain stays on, because a
--             useless zombie drops straight out of a walk
--   stamp     who the body is; used to put the weapon back in a hand that
--             something emptied
local SLOW_MS = 250
local slowAt = {}          -- body -> ms of its last slow upkeep
local slowResetAt = 0      -- the table is dropped now and then: no weak keys
local NO_OPTS = {}

local ZOMBIE_VOICES = {
    "MaleZombieVoiceA", "MaleZombieVoiceB", "MaleZombieVoiceC",
    "FemaleZombieVoiceA", "FemaleZombieVoiceB", "FemaleZombieVoiceC",
}

local function slowKeep(zed, opts)
    -- A person does not crawl. A hit can flag a zombie body to become a
    -- crawler, and the ground state then makes it one for good.
    if NPCZ.invoke(zed, "isBecomeCrawler") == true then NPCZ.call(zed, "setBecomeCrawler", false) end
    if NPCZ.invoke(zed, "isCrawling") == true then NPCZ.call(zed, "setCrawler", false) end
    if NPCZ.invoke(zed, "isReanimate") == true then NPCZ.call(zed, "setReanimate", false) end

    NPCZ.call(zed, "setVariable", NPCZ.BODY_VAR, true)
    -- Read by the fence-lunge node of other zombie-body NPC mods; set so a
    -- body of ours does not lunge over fences when one of them is loaded.
    NPCZ.call(zed, "setVariable", "NoLungeAttack", true)
    NPCZ.call(zed, "setNoTeeth", true)
    NPCZ.call(zed, "setZombiesDontAttack", true)
    NPCZ.call(zed, "setEatBodyTarget", nil, false)

    -- Window thumping sends a packet that casts the zombie to a player on
    -- multiplayer clients and throws. A standing guard has no window to hit.
    NPCZ.call(zed, "setThumpFlag", 0)
    NPCZ.call(zed, "setThumpTarget", nil)

    local emitter = NPCZ.invoke(zed, "getEmitter")
    if emitter then
        for i = 1, #ZOMBIE_VOICES do
            NPCZ.call(emitter, "stopSoundByName", ZOMBIE_VOICES[i])
        end
    end

    -- Something emptied the hand (another mod, a model reload): the weapon
    -- goes back. equip() returns at once when it is still there.
    local stamp = opts.stamp
    if stamp and stamp.weapon and NPCZ.Arms then
        NPCZ.Arms.equip(zed, stamp.held or stamp.weapon, stamp.id)
    end
end

function B.keep(zed, opts)
    if zed == nil then return end
    opts = opts or NO_OPTS

    -- fast
    NPCZ.call(zed, "setTarget", nil)
    NPCZ.call(zed, "clearAggroList")

    -- A client's copy is kept at the engine buffer too (NPCZ_13_Bodies
    -- watchHealth): a hit landed from here must not kill it here -- the NPC's
    -- health is the server's, and so is its death (health 0, never topped up).
    -- The server tops its own copy up itself, after reading the hit.
    if isClient and isClient() and NPCZ.BODY_HP then
        local health = NPCZ.invoke(zed, "getHealth")
        if type(health) == "number" and health > 0 and health < NPCZ.BODY_HP - 0.001 then
            NPCZ.call(zed, "setHealth", NPCZ.BODY_HP)
        end
    end

    -- Useless: does not spot players, hear noises, wander or start a walk.
    -- On the driving machine only, and off while it walks. Flipped on a
    -- copy held by another client, it freezes that copy's walk.
    if opts.driving then
        NPCZ.call(zed, "setUseless", opts.walking ~= true)
    end

    local state = actionStateOf(zed)
    if state == "turnalerted" then
        -- The way out of turnalerted is the idle state, whose exit clears
        -- the "alerted" flag. Never call setTurnAlertedValues: despite the
        -- name it is the command "turn to that tile now" and re-arms it.
        if ZombieIdleState and ZombieIdleState.instance then
            local idle = ZombieIdleState.instance()
            if idle then NPCZ.call(zed, "changeState", idle) end
        end
    elseif ATTACK_STATES[state] then
        -- Out of the bite at once, on the driving machine; a copy follows
        -- the driver (and leaves by itself once its target is gone). A walk
        -- this cuts short is picked up again by the driver (NPCZ_23_Drive).
        if opts.driving and ZombieIdleState and ZombieIdleState.instance then
            local idle = ZombieIdleState.instance()
            if idle then NPCZ.call(zed, "changeState", idle) end
        end
    elseif state ~= "" and isLunge(state) then
        if opts.driving then NPCZ.call(zed, "setUseless", true) end
    elseif state ~= "" and isGroundState(state) and livingBody(zed) and not ragdolling(zed) then
        -- Knocked down by a hit, a person lay there looking dead for a few
        -- seconds -- and then the engine stood them up again, gun in hand:
        -- to the players, a boss they had killed coming back to life. A
        -- living NPC does not stay down: up at once (the driving machine
        -- changes the state; every machine drops the flags).
        -- Not while a ragdoll fall is still simulated: dropping onFloor
        -- there keeps falldown-ragdoll from ever reaching the ground, and
        -- idle does not end the simulation -- the body stayed on the floor,
        -- "standing" to the fight code, and fired from there. Once it
        -- settles (onground-ragdoll) it is stood up like any other fall.
        NPCZ.call(zed, "setKnockedDown", false)
        NPCZ.call(zed, "setOnFloor", false)
        NPCZ.call(zed, "setFakeDead", false)
        NPCZ.call(zed, "setFallOnFront", false)
        if opts.driving and ZombieIdleState and ZombieIdleState.instance then
            local idle = ZombieIdleState.instance()
            if idle then NPCZ.call(zed, "changeState", idle) end
        end
    end

    -- slow
    local now = NPCZ.msNow()
    if now - slowResetAt > 10000 or now < slowResetAt then
        slowAt = {}
        slowResetAt = now
    end
    if now - (slowAt[zed] or 0) >= SLOW_MS then
        slowAt[zed] = now
        slowKeep(zed, opts)
    end
end

-- ------------------------------------------------------------------- hold

local DIRECTIONS = { N = true, S = true, E = true, W = true, NE = true, NW = true, SE = true, SW = true }

local function faceDirection(zed, name)
    if not DIRECTIONS[tostring(name or "")] then return end
    if IsoDirections == nil then return end
    local direction = IsoDirections[name]
    if direction == nil then return end
    NPCZ.call(zed, "setDir", direction)
end

-- Back on the anchor tile if something shoved the body off it, and facing
-- the way it should. ONLY on the machine that drives the body: a client
-- holding a network copy that moves it too fights the driver's updates, and
-- the body teleports back and forth between the two. The server never
-- drives a zombie in B42 multiplayer (it has no animator), so it never
-- calls this with driving = true there.
--
-- `fighting`: nothing is forced while the body is in a fight (aiming,
-- swinging, chasing). Not the facing -- it was, every tick, and turned every
-- guard away from the player it was shooting at. And not the tile: a chase
-- ends where the NPC can shoot or swing, often more than ANCHOR_SLACK from
-- its spot, and snapping it home right there teleported every NPC that
-- caught up with someone. Once the fight is over the driver walks it back
-- (NPCZ_23_Drive); the snap is only for a body that could not walk there.
function B.hold(zed, stamp, driving, fighting)
    if zed == nil or driving ~= true or fighting then return end
    stamp = stamp or NPCZ.readStamp(zed)
    if stamp == nil then return end

    local ax, ay, az = tonumber(stamp.ax), tonumber(stamp.ay), tonumber(stamp.az) or 0
    if ax == nil or ay == nil then return end

    local x = NPCZ.invoke(zed, "getX")
    local y = NPCZ.invoke(zed, "getY")
    if x == nil or y == nil then return end

    -- The anchor is a tile; stand in the middle of it.
    local cx, cy = math.floor(ax) + 0.5, math.floor(ay) + 0.5
    if NPCZ.distance2(x, y, cx, cy) > (NPCZ.ANCHOR_SLACK * NPCZ.ANCHOR_SLACK) then
        local square = NPCZ.squareAt(cx, cy, az)
        if square then
            NPCZ.call(zed, "setX", cx)
            NPCZ.call(zed, "setY", cy)
            NPCZ.call(zed, "setZ", az)
            NPCZ.call(zed, "setLastX", cx)
            NPCZ.call(zed, "setLastY", cy)
            NPCZ.call(zed, "setCurrent", square)
        end
    end

    faceDirection(zed, stamp.dir)
end

-- ------------------------------------------------------------------ poses

-- A one-off pose (the aim) is played through the engine's "bumped" state:
-- setBumpType enters it from whatever the body is doing, and our node
-- (AnimSets/zombie/bumped/npcz_aim_*.xml) picks the clip by NPCZClip.
-- Re-planting the same clip every tick restarts it from frame 0, so it is
-- only planted when it changes.
function B.plantClip(zed, clip)
    if zed == nil or clip == nil then return false end
    local current = NPCZ.invoke(zed, "getVariableString", NPCZ.VAR_CLIP)
    local bump = NPCZ.invoke(zed, "getBumpType")
    if current == clip and bump == clip then return true end
    NPCZ.call(zed, "setBumpFall", false)
    NPCZ.call(zed, "setBumpDone", false)
    NPCZ.call(zed, "setVariable", "BumpAnimFinished", false)
    NPCZ.call(zed, "setVariable", NPCZ.VAR_CLIP, clip)
    NPCZ.call(zed, "setBumpType", clip)
    return true
end

-- Out of the pose, back to the idle.
function B.endClip(zed)
    if zed == nil then return end
    local current = NPCZ.invoke(zed, "getVariableString", NPCZ.VAR_CLIP)
    if current == nil or current == "" then return end
    NPCZ.call(zed, "setVariable", "BumpAnimFinished", true)
    NPCZ.call(zed, "setBumpDone", true)
    NPCZ.call(zed, "setVariable", NPCZ.VAR_CLIP, "")
end

-- The clip name is the bump type, the NPCZClip value AND the node's name
-- (AnimSets/zombie/bumped/npcz_aim_*.xml): the three must be one string.
function B.aimClipFor(weaponType)
    local profile = NPCZ.Arms and NPCZ.Arms.profile(weaponType)
    if profile and profile.hands == "handgun" then return "NPCZAimHandgun" end
    return "NPCZAimRifle"
end

-- Face a spot on the map (a walker being shot at is found by position).
function B.facePoint(zed, x, y)
    if zed == nil or x == nil or y == nil then return end
    local zx, zy = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
    if zx == nil or NPCZ.distance2(x, y, zx, zy) <= 0.04 then return end
    NPCZ.call(zed, "faceLocationF", x, y)
    local forward = NPCZ.invoke(zed, "getForwardDirection")
    if forward then NPCZ.call(forward, "setLength", 1) end
end

-- Turn to face a character (the target of a shot), now. faceLocationF sets
-- the heading at once; faceThisObject alone only asks the body to turn,
-- and a body held in a pose does not get round to it. The forward vector
-- is kept at length 1: a degenerate one points the model anywhere.
function B.faceObject(zed, target)
    if zed == nil or target == nil then return end
    local tx, ty = NPCZ.invoke(target, "getX"), NPCZ.invoke(target, "getY")
    local zx, zy = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
    if tx and ty and zx and zy and NPCZ.distance2(tx, ty, zx, zy) > 0.04 then
        NPCZ.call(zed, "faceLocationF", tx, ty)
        local forward = NPCZ.invoke(zed, "getForwardDirection")
        if forward then NPCZ.call(forward, "setLength", 1) end
    end
    NPCZ.call(zed, "faceThisObject", target)
end

-- Walks start and stop here. A walk needs the zombie brain on (a useless
-- body drops straight back to idle), the person's gait, and a path; it
-- ends by cancelling the path so no leftover walk blends into the idle.
-- `gait`: "Walk" (the default) or "Run" (AnimSets npcz_run*: the player's
-- run clips, whose root motion is what makes the body faster).
function B.walkTo(zed, x, y, z, gait)
    if zed == nil then return false end
    NPCZ.call(zed, "setUseless", false)
    B.setGait(zed, gait or "Walk")
    NPCZ.call(zed, "setWalkType", NPCZ.WALK_TYPE)
    return NPCZ.call(zed, "pathToLocationF", x, y, z)
end

-- Walk or run, on this machine (an animation variable: every machine that
-- holds the body sets it for itself). Only written when it changes.
function B.setGait(zed, gait)
    if zed == nil or gait == nil then return end
    if NPCZ.invoke(zed, "getVariableString", NPCZ.VAR_GAIT) == gait then return end
    NPCZ.call(zed, "setVariable", NPCZ.VAR_GAIT, gait)
end

function B.stopWalk(zed)
    if zed == nil then return end
    local behavior = NPCZ.invoke(zed, "getPathFindBehavior2")
    if behavior then
        NPCZ.call(behavior, "cancel")
        NPCZ.call(behavior, "reset")
    end
    NPCZ.call(zed, "setPath2", nil)
end
