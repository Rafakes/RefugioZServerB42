-- NPCZ: the surface other mods are meant to use.
--
-- Everything below is stable and takes plain Lua values. A consumer mod
-- should never reach past this into the registry, the store or the bodies:
-- those are free to change between versions, this is not.
--
--   local npc, err = NPCZ.API.hire{
--       x = 1200, y = 3400, z = 0, dir = "S",
--       role = "trader", owner = "meumod:loja:01",
--       label = "Lojista", meta = { lojaId = "01" },
--       weapon = "Base.Pistol", wander = { radius = 6 },
--       meleeOnly = false,   -- true: fights only with a melee weapon in the bag
--       chase = { x = 1200, y = 3400, radius = 40 },   -- optional: API.setChase
--       armor = { vest = "Base.Vest_BulletArmy", helmet = "Base.Hat_Army" },  -- protects like a player's clothing
--       damageCut = 0.35,    -- optional: a flat share of each hit taken off (0-0.9)
--   }
--
--   NPCZ.API.rename(npc.id, "Novo Nome")   -- also: hire{ name = ..., female = true }
--   NPCZ.API.onAction("shop", function(player, record, payload) ... end)
--   NPCZ.API.listen(function(event, record) ... end)
--
-- Every call is a no-op that returns nil/false when the mod is disabled by
-- sandbox, so a consumer never has to guard its own calls.

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}
NPCZ.API = NPCZ.API or {}

local API = NPCZ.API
local R = NPCZ.Registry
local Needs = NPCZ.Needs

local function recordFrom(value)
    if type(value) == "table" then return value end
    return R.get(value)
end

function API.version()
    return NPCZ.VERSION
end

function API.ready()
    return NPCZ.enabled() == true
end

-- Put a new NPC in the world. Returns the record, or nil plus a reason.
function API.hire(spec)
    if not API.ready() then return nil, "npcz_desativado" end
    return R.hire(spec)
end

function API.dismiss(id, reason)
    return R.dismiss(id, reason)
end

function API.get(id)
    return R.get(id)
end

function API.forOwner(owner)
    return R.forOwner(owner)
end

function API.firstForOwner(owner)
    return R.firstForOwner(owner)
end

-- Is this NPC able to do its job right now? Returns false plus a reason
-- code ("morto", "abandonou", "faminto", "sem_npc") when it is not.
function API.canWork(id)
    return Needs.canWork(recordFrom(id))
end

function API.state(id)
    local record = recordFrom(id)
    if record == nil then return nil end
    return record.state
end

-- Put supplies in an NPC's pantry. Returns what was accepted.
function API.supply(id, food, water)
    local record = recordFrom(id)
    if record == nil then return 0, 0 end
    local tookFood, tookWater = Needs.supply(record, food, water)
    NPCZ.Bodies.restamp(record)
    return tookFood, tookWater
end

-- Move an NPC to another spot (a post that was rebuilt somewhere else).
function API.relocate(id, x, y, z, dir)
    local record = recordFrom(id)
    if record == nil then return false, "nao_encontrado" end
    if tonumber(x) == nil or tonumber(y) == nil then return false, "posicao_invalida" end
    NPCZ.Bodies.drop(record.id, "realocado")
    record.x = math.floor(x)
    record.y = math.floor(y)
    record.z = math.floor(NPCZ.clamp(z, 0, 32, 0))
    if dir then record.dir = NPCZ.trim(dir, 2) end
    return true
end

-- Attach consumer data to a record (an outpost id, a faction). Merged, not
-- replaced, so two mods can each keep their own key.
function API.setMeta(id, fields)
    local record = recordFrom(id)
    if record == nil or type(fields) ~= "table" then return false end
    record.meta = record.meta or {}
    for key, value in pairs(fields) do record.meta[key] = value end
    NPCZ.Bodies.restamp(record)
    return true
end

-- A new name (NPCZ.Appearance.cleanName): the body, the panels and every
-- client follow. Returns the name kept, or nil, "nome_invalido".
-- Emits "renamed" { old }.
function API.rename(id, name)
    local record = recordFrom(id)
    if record == nil then return nil, "nao_encontrado" end
    local clean = NPCZ.Appearance.cleanName(name)
    if clean == "" then return nil, "nome_invalido" end
    if clean == record.name then return clean end
    local old = record.name
    record.name = clean
    NPCZ.Bodies.restamp(record)
    NPCZ.Server.syncAll()
    NPCZ.log("renomeado " .. tostring(record.id) .. ": " .. tostring(old) .. " -> " .. clean)
    R.emit("renamed", record, { old = old })
    return clean
end

function API.listen(callback)
    return R.listen(callback)
end

function API.onAction(name, handler)
    return NPCZ.Server.onAction(name, handler)
end

function API.defineRole(id, preset)
    return NPCZ.Appearance.defineRole(id, preset)
end

function API.bodyOf(id)
    return NPCZ.Bodies.of(id)
end

function API.toast(player, text, r, g, b)
    NPCZ.Server.toast(player, text, r, g, b)
end

-- Exposed for zombie sweeps in other mods: true for any modded NPC body,
-- ours or another mod's.
function API.isPerson(zed)
    return NPCZ.isPerson(zed)
end

-- ---------------------------------------------------------- behaviour

-- Where the NPC may walk about: { rects = { {x1,y1,x2,y2,minZ,maxZ}, ... } },
-- { radius = n } around home, or { off = true } to stand still.
function API.setWander(id, config)
    local record = recordFrom(id)
    if record == nil or type(config) ~= "table" then return false end
    record.wander = NPCZ.deepCopy(config)
    -- A new area is walked into soon, not after the current pause.
    if NPCZ.Wander and NPCZ.Wander.pause then NPCZ.Wander.pause(record, 3000) end
    NPCZ.Server.syncAll()
    return true
end

-- Where they chase people: { x, y, radius }. Anyone they are after inside
-- the circle is followed anywhere in it (not only CHASE_RANGE from them, and
-- not only inside the wander area). nil: back to the default.
function API.setChase(id, area)
    local record = recordFrom(id)
    if record == nil then return false end
    record.chase = NPCZ.chaseArea(area)
    NPCZ.Server.syncAll()
    return true
end

function API.getWander(id)
    local record = recordFrom(id)
    return record and record.wander and NPCZ.deepCopy(record.wander) or nil
end

-- The weapon in their hands (a full item type NPCZ has a profile for, or
-- any firearm whose script it can read). A service weapon: nothing to hand
-- back. Is the gun in their hand one a player gave them? API.hasGivenGun.
function API.setWeapon(id, weaponType)
    local record = recordFrom(id)
    if record == nil or not NPCZ.Arms.known(weaponType) then return false end
    -- A gun a player gave them is not thrown away: it goes into their bag.
    if record.gunEntry and NPCZ.Inventory then
        local inv = NPCZ.Inventory.of(record)
        inv.list[#inv.list + 1] = record.gunEntry
        NPCZ.Inventory.changed(record)
    end
    record.gunEntry = nil
    record.weapon = weaponType
    NPCZ.Bodies.restamp(record)
    NPCZ.Server.syncAll()
    return true
end

-- The NPCZ clock: real hours this world's server has been running (only
-- while it runs). Needs and wages use it; an owner mod charging its own
-- upkeep per "day" can use it too, so the two agree.
function API.clockHours()
    return NPCZ.clockHours()
end

function API.hasGivenGun(id)
    local record = recordFrom(id)
    return record ~= nil and record.gunEntry ~= nil
end

-- A line in their mouth (a key from NPCZ.Lines, NPCZ's or one the owner
-- mod defined). `force` skips the "one line every few seconds" pacing.
-- `vars` fills the line's blanks: { item = full type, price = 12 } for
-- "{item} por ${price}" ({item} shows the item's name in the listener's
-- language; any other key is shown as given).
function API.say(id, key, force, vars)
    return NPCZ.Server.say(recordFrom(id), key, force, vars)
end

function API.defineLines(key, lines, tone)
    return NPCZ.Lines.define(key, lines, tone)
end

-- Pick what an NPC says to a player walking up: fn(record, player) returns a
-- line key, or nil to leave it to the next greeter / NPCZ's default.
function API.addGreeter(greeter)
    return NPCZ.Talk.addGreeter(greeter)
end

-- Walkers inside this area are shot on sight: { rects = { {x1,y1,x2,y2,
-- minZ,maxZ}, ... } } or { radius = n } around home. nil: they leave walkers
-- alone (the default).
function API.setDefense(id, area)
    local record = recordFrom(id)
    if record == nil then return false end
    record.defend = type(area) == "table" and NPCZ.deepCopy(area) or nil
    NPCZ.Server.syncAll()
    return true
end

-- Who may watch this mod's NPCs from anywhere, in the NPCs panel:
-- fn(player, record) -> true. Staff and whoever hired an NPC (meta.hiredBy)
-- always may; this adds a rule on top (a faction, a group).
function API.addViewer(viewer)
    return NPCZ.Server.addViewer(viewer)
end

-- Walkers inside this area are never shot, even with the sandbox option
-- AttackZombies on (same shape as setDefense; the defended area still wins
-- where both cover a tile). nil: no spared area (the default).
function API.setSpared(id, area)
    local record = recordFrom(id)
    if record == nil then return false end
    record.spare = type(area) == "table" and NPCZ.deepCopy(area) or nil
    NPCZ.Server.syncAll()
    return true
end

-- Walkers near this NPC come for it and bite (true), or ignore it as the
-- engine does by itself, the body being a zombie's (false, the default).
function API.setHunted(id, hunted)
    local record = recordFrom(id)
    if record == nil then return false end
    record.hunted = hunted == true
    NPCZ.Server.syncAll()
    return true
end

-- Standing orders (NPCZ_18_Orders): key "move" ("patrol"/"hold"), "fire"
-- ("defend"/"never"), "zombies" (true/false/"auto").
function API.setOrder(id, key, value)
    return NPCZ.Orders.set(recordFrom(id), key, value)
end

function API.getOrders(id)
    return NPCZ.Orders.get(recordFrom(id))
end

-- Is this NPC shooting at this player right now?
function API.isHostileTo(id, user)
    return NPCZ.Combat.isHostileTo(recordFrom(id), user)
end

-- Call off a grudge (an owner paid a fine, an admin stepped in).
function API.forgive(id, user)
    return NPCZ.Combat.forgive(recordFrom(id), user)
end

-- The other way round: this NPC shoots `user` on sight for the next `ms`
-- (a grudge nobody earned -- bandits, a guard told to clear an area). A
-- longer grudge already there is kept. Returns true, plus whether it is new
-- (they were not after this player a moment ago). Never for an NPC ordered
-- not to fire.
function API.setHostile(id, user, ms)
    local record = recordFrom(id)
    if record == nil or user == nil then return false end
    if record.state == NPCZ.STATE.DEAD or record.state == NPCZ.STATE.GONE then return false end
    if NPCZ.Orders and NPCZ.Orders.neverFires(record) then return false end
    local key = tostring(user)
    local now = NPCZ.msNow()
    local untilMs = now + math.floor(NPCZ.clamp(ms, 1000, 24 * 3600000, 60000))
    record.grudges = record.grudges or {}
    local had = tonumber(record.grudges[key]) or 0
    local first = had <= now
    if untilMs > had then record.grudges[key] = untilMs end
    if first then NPCZ.Server.syncAll() end
    return true, first
end

-- More on the corpse: provider(record, give) calls give(item) for each item
-- (made with the item's full type) it wants on this NPC's corpse. Asked
-- whenever the corpse's list is rewritten, so the items must follow from the
-- record (or the caller's own saved state), never be rolled anew.
function API.addDeathLoot(provider)
    return NPCZ.Bodies.addLootProvider(provider)
end

-- What the NPC carries, for an owner mod that gives them a job with it.
-- Teach them to take the items first, from SHARED code (the panel needs it
-- too): NPCZ.Items.addAcceptance{ kind, fluids, test } (NPCZ_07_Items).
--
--   API.fluidCarried(id, "Petrol")        litres of that fluid they carry
--   API.drawFluid(id, "Petrol", litres)   pour it out; returns litres poured
--   API.countCarried(id, fullType)        items of that type
--   API.useCarried(id, fullType)          use one up; true when there was one
function API.fluidCarried(id, fluid)
    local record = recordFrom(id)
    if record == nil then return 0 end
    return NPCZ.Inventory.fluidAmount(record, tostring(fluid))
end

function API.drawFluid(id, fluid, litres)
    local record = recordFrom(id)
    if record == nil then return 0 end
    return NPCZ.Inventory.drawFluid(record, tostring(fluid), litres)
end

function API.countCarried(id, fullType)
    local record = recordFrom(id)
    if record == nil then return 0 end
    return NPCZ.Inventory.count(record, tostring(fullType))
end

function API.useCarried(id, fullType)
    local record = recordFrom(id)
    if record == nil then return false end
    return NPCZ.Inventory.useOne(record, tostring(fullType))
end

-- Where the NPC stands right now (the body if it has one).
function API.position(id)
    local record = recordFrom(id)
    if record == nil then return nil end
    return NPCZ.Server.npcPos(record)
end
