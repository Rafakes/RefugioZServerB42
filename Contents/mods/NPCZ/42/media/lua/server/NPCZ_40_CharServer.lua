-- NPCZ Characters, server: the library, the placed copies, the talk and the shop.
--
-- Read NPCZ_40_Chars (shared) first: what a template is. Here:
--   * the library lives in ModData NPCZ_Chars (saved with the world):
--     { seq, chars = { [id] = template }, flags = { [user] = { ["<char>:<flag>"] = true } },
--       sold = { ["<char>|<offer>"] = { total, by = { [user] = n } } } };
--   * staff commands (every one checks Server.isStaff again): charLib, charSave,
--     charDel, charDup, charPlace, charUnplace, charUnplaceAll, charResetFlags;
--   * player commands (near the NPC): charTalk (the conversation), charShop
--     (what is on offer, with the player's balances), charBuy and charJewels
--     (sell every loose jewel at once, NPCZ_40_Jewels);
--   * a tick of its own: the greeting when someone walks up and the idle
--     lines while someone is around (Server.sayText -- the core greeter is off
--     for them: record.quiet).
--
-- The server never trusts what a client says a choice or an offer is: the
-- client names the node and the index (or the offer id), and everything
-- else -- the text, the flags, the prices -- comes from the saved template.
--
-- Payment ("Ch.KINDS"): items and cash (Base.Money $1, Base.MoneyBundle $100)
-- from the player's inventory; tampinhas from The Survival Triade's wallet;
-- zPoints from Server Shop's balance. A currency whose mod is not running is
-- simply unavailable: an offer that needs it says so and cannot be taken.

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}
NPCZ.CharServer = NPCZ.CharServer or {}

local CS = NPCZ.CharServer
local Ch = NPCZ.Chars
local R = NPCZ.Registry
local Server = NPCZ.Server
local Bodies = NPCZ.Bodies
local API = NPCZ.API

-- The weapon type an unarmed character keeps on record: no item is made from
-- it, so the hands stay empty (NPCZ.Arms.equip), and as meleeOnly they never shoot.
CS.UNARMED = "NPCZ.Unarmed"

local GREET_RANGE = 6
local GREET_GAP_MS = 3 * 60 * 1000
local IDLE_RANGE = 12
local GUARD_MS = 300

-- ------------------------------------------------------------------ store

local store = nil

local function load()
    if store ~= nil then return store end
    local bucket = nil
    if ModData and ModData.getOrCreate then
        local ok, result = pcall(ModData.getOrCreate, Ch.STORE_KEY)
        if ok then bucket = result end
    end
    if type(bucket) ~= "table" then
        NPCZ.err("Chars.load", "ModData indisponivel; os personagens nao serao salvos nesta sessao")
        bucket = {}
    end
    bucket.seq = math.floor(tonumber(bucket.seq) or 0)
    if type(bucket.chars) ~= "table" then bucket.chars = {} end
    if type(bucket.flags) ~= "table" then bucket.flags = {} end
    if type(bucket.sold) ~= "table" then bucket.sold = {} end
    local kept = {}
    for id, def in pairs(bucket.chars) do
        local clean = Ch.sanitize(def, tostring(id))
        if clean then kept[clean.id] = clean end
    end
    bucket.chars = kept
    store = bucket
    return store
end
CS.load = load

function CS.get(id)
    return load().chars[tostring(id or "")]
end

function CS.all()
    return load().chars
end

local function count()
    local n = 0
    for _ in pairs(load().chars) do n = n + 1 end
    return n
end

local function newId()
    local bucket = load()
    local id
    repeat
        bucket.seq = bucket.seq + 1
        id = "c" .. tostring(bucket.seq)
    until bucket.chars[id] == nil
    return id
end

local function ownerOf(id) return Ch.OWNER_PREFIX .. tostring(id) end

local function living(record)
    return record ~= nil and record.state ~= NPCZ.STATE.DEAD and record.state ~= NPCZ.STATE.GONE
end

-- The placed copies of a character that are still in the world.
function CS.placements(id)
    local out = {}
    for _, record in pairs(R.forOwner(ownerOf(id))) do
        if living(record) then out[#out + 1] = record end
    end
    table.sort(out, function(a, b) return tostring(a.id) < tostring(b.id) end)
    return out
end

-- -------------------------------------------------------------- flags

local function flagsOf(user, charId)
    local all = load().flags[tostring(user or "?")]
    local out = {}
    if type(all) ~= "table" then return out end
    local prefix = tostring(charId) .. ":"
    for key, on in pairs(all) do
        if on == true and string.sub(key, 1, #prefix) == prefix then
            out[string.sub(key, #prefix + 1)] = true
        end
    end
    return out
end
CS.flagsOf = flagsOf

local function setFlag(user, charId, flag)
    if user == nil or flag == nil or flag == "" then return false end
    local flags = load().flags
    flags[user] = flags[user] or {}
    local key = tostring(charId) .. ":" .. flag
    if flags[user][key] == true then return false end
    flags[user][key] = true
    return true
end

-- Every player's story progress with this character (the staff starting a story over).
local function resetFlags(charId)
    local prefix = tostring(charId) .. ":"
    local removed = 0
    for _, flags in pairs(load().flags) do
        if type(flags) == "table" then
            for key in pairs(flags) do
                if string.sub(key, 1, #prefix) == prefix then
                    flags[key] = nil
                    removed = removed + 1
                end
            end
        end
    end
    -- The shop's per-player limits and stock start over too.
    local soldPrefix = tostring(charId) .. "|"
    local sold = load().sold
    for key in pairs(sold) do
        if string.sub(key, 1, #soldPrefix) == soldPrefix then sold[key] = nil end
    end
    return removed
end

-- ------------------------------------------------------- placed copies

local function orderOf(def)
    return {
        move = def.wander > 0 and "patrol" or "hold",
        fire = def.react,
        zombies = def.zombies == true,
    }
end

local function wanderOf(def)
    if def.wander > 0 then return { radius = def.wander } end
    return { off = true }
end

-- Make one record look and act like the template. A new sex or outfit needs
-- a new body (the clothes are put on when the body is made), the rest is
-- painted on the one standing there.
function CS.apply(def, record)
    if def == nil or record == nil then return false end
    local reborn = record.female ~= def.female or record.outfit ~= def.outfit

    record.name = def.name
    record.label = def.title ~= "" and def.title or "Sobrevivente"
    record.female = def.female
    record.skin = def.skin
    record.hair = def.hair
    record.hairColor = def.hairColor > 0 and def.hairColor or nil
    record.beard = (not def.female and def.beard ~= "") and def.beard or nil
    record.outfit = def.outfit
    if reborn then record.outfitPid = nil end

    record.quiet = true
    record.noNeeds = true
    record.immortal = def.immortal == true or nil
    if record.immortal then record.hp = record.hpMax end
    record.meta = record.meta or {}
    record.meta.char = def.id

    local armed = def.weapon ~= "" and NPCZ.Arms.known(def.weapon)
    record.gunEntry = nil
    if armed then
        record.weapon = def.weapon
        record.meleeOnly = nil
        record.infiniteAmmo = true
    else
        record.weapon = CS.UNARMED
        record.meleeOnly = true
        record.infiniteAmmo = nil
    end
    -- They carry nothing: no starter rounds, nothing to drop.
    if NPCZ.Inventory then
        local inv = NPCZ.Inventory.of(record)
        inv.list = {}
        if NPCZ.Inventory.changed then NPCZ.Inventory.changed(record) end
    end
    record.wallet = 0

    record.order = orderOf(def)
    record.wander = wanderOf(def)
    if NPCZ.Wander and NPCZ.Wander.pause then NPCZ.Wander.pause(record, 3000) end

    if reborn and Bodies.of(record.id) then
        Bodies.drop(record.id, "personagem_atualizado")
    else
        Bodies.restamp(record)
    end
    Server.syncAll()
    return true
end

function CS.place(def, x, y, z, dir, by)
    if def == nil then return nil, "sem_personagem" end
    local record, err = API.hire({
        x = x, y = y, z = z, dir = dir,
        role = Ch.ROLE,
        owner = ownerOf(def.id),
        label = def.title,
        name = def.name,
        female = def.female,
        outfit = def.outfit,
        hair = def.hair,
        skin = def.skin,
        meta = { char = def.id, placedBy = by },
        weapon = (def.weapon ~= "" and NPCZ.Arms.known(def.weapon)) and def.weapon or "Base.Pistol",
        meleeOnly = def.weapon == "" or nil,
        order = orderOf(def),
        wander = wanderOf(def),
        food = 0, water = 0,
    })
    if record == nil then return nil, err end
    CS.apply(def, record)
    NPCZ.log("personagem " .. def.id .. " (" .. def.name .. ") colocado como " .. record.id .. " em "
        .. record.x .. "," .. record.y .. "," .. record.z .. " por " .. tostring(by))
    return record
end

-- A placed copy leaves for good, taking nothing and dropping nothing.
function CS.unplace(record, why)
    if record == nil then return false end
    if type(record.inv) == "table" then record.inv.list = {} end
    record.wallet = 0
    record.gunEntry = nil
    API.dismiss(record.id, why or "personagem_removido")
    return true
end

-- ------------------------------------------------------------ currencies

local function invoke(obj, name, ...) return NPCZ.invoke(obj, name, ...) end

local function transmitRemove(container, item)
    if sendRemoveItemFromContainer then pcall(sendRemoveItemFromContainer, container, item) end
end

local function transmitAdd(container, item)
    if sendAddItemToContainer then pcall(sendAddItemToContainer, container, item) end
end

-- Items of `fullType` the player could hand over: in the main inventory or
-- any bag they carry, not worn, not in a hand, not on the belt, not marked
-- as favourite.
local function looseWhere(player, wanted, limit)
    local out = {}
    local inventory = invoke(player, "getInventory")
    if inventory == nil then return out end
    local function walk(container, depth)
        if container == nil or depth > 4 then return end
        local items = invoke(container, "getItems")
        local size = items and invoke(items, "size") or 0
        for index = 0, size - 1 do
            if limit and #out >= limit then return end
            local item = invoke(items, "get", index)
            if item then
                local sub = nil
                pcall(function()
                    if instanceof(item, "InventoryContainer") then sub = item:getInventory() end
                end)
                if wanted(invoke(item, "getFullType"))
                    and invoke(player, "isEquipped", item) ~= true
                    and invoke(player, "isEquippedClothing", item) ~= true
                    and invoke(player, "isAttachedItem", item) ~= true
                    and invoke(item, "isFavorite") ~= true then
                    out[#out + 1] = item
                end
                if sub then walk(sub, depth + 1) end
            end
        end
    end
    walk(inventory, 0)
    return out
end

local function looseItems(player, fullType, limit)
    return looseWhere(player, function(t) return t == fullType end, limit)
end

local function takeItems(items, n)
    local taken = 0
    for index = 1, math.min(n, #items) do
        local item = items[index]
        local container = invoke(item, "getContainer")
        if container then
            NPCZ.call(container, "Remove", item)
            transmitRemove(container, item)
            taken = taken + 1
        end
    end
    return taken
end

local function giveItems(player, fullType, n)
    local inventory = invoke(player, "getInventory")
    if inventory == nil then return 0 end
    local given = 0
    for _ = 1, n do
        local item = NPCZ.Arms.makeItem(fullType)
        local added = item and invoke(inventory, "AddItem", item)
        if added then
            transmitAdd(inventory, added)
            given = given + 1
        else
            break
        end
    end
    return given
end

local function itemExists(fullType)
    local manager = getScriptManager and getScriptManager()
    if manager and invoke(manager, "FindItem", fullType) then return true end
    return NPCZ.Arms.makeItem(fullType) ~= nil
end
CS.itemExists = itemExists

-- Cash: dollars in the bags, bills and bundles.
local function cashOf(player)
    return #looseItems(player, "Base.Money") + 100 * #looseItems(player, "Base.MoneyBundle")
end

local function payCash(player, dollars)
    local bills = looseItems(player, "Base.Money")
    local bundles = looseItems(player, "Base.MoneyBundle")
    if #bills + 100 * #bundles < dollars then return false end
    local fromBills = math.min(#bills, dollars)
    local rest = dollars - fromBills
    local bundlesNeeded = math.ceil(rest / 100)
    takeItems(bills, fromBills)
    takeItems(bundles, bundlesNeeded)
    local change = bundlesNeeded * 100 - rest
    if change > 0 then giveItems(player, "Base.Money", change) end
    return true
end

local function giveCash(player, dollars)
    local inventory = invoke(player, "getInventory")
    if inventory == nil then return false end
    for _, item in ipairs(NPCZ.Inventory.cashItems(dollars)) do
        local added = invoke(inventory, "AddItem", item)
        if added then transmitAdd(inventory, added) end
    end
    return true
end

-- Tampinhas: The Survival Triade's one wallet per player.
local function capsReady()
    return TsT ~= nil and TsT.getMoney ~= nil and TsT.ProgressionManager ~= nil
        and TsT.ProgressionManager.ensurePlayerData ~= nil and TsT.ProgressionManager.removeMoney ~= nil
        and TsT.ProgressionManager.adminSetMoney ~= nil
end

local function capsOf(player)
    if not capsReady() then return nil end
    local ok, value = pcall(function() return TsT.getMoney(TsT.ProgressionManager.ensurePlayerData(player)) end)
    return ok and math.floor(tonumber(value) or 0) or nil
end

local function capsSync(player)
    if TsT and TsT.ProgressionManager and TsT.ProgressionManager.sendSync and isServer() then
        pcall(TsT.ProgressionManager.sendSync, player, false)
    end
end

-- zPoints: Server Shop's balance (ServerShopBalanceCore on 42.20, the
-- ServerShopBalance ModData before it -- the same contract WeaponSkinShop uses).
local zCore = nil
local zLooked = false

local function zpCore()
    if not zLooked then
        zLooked = true
        local ok, core = pcall(require, "ServerShopBalanceCore")
        if ok and type(core) == "table" and core.getBalance and core.setBalance then zCore = core end
    end
    return zCore
end

local function zpReady()
    if zpCore() then return true end
    return ModData ~= nil and ModData.exists ~= nil and ModData.exists("ServerShopBalance") == true
end

local function zpOf(player)
    if not zpReady() then return nil end
    local user = NPCZ.usernameOf(player)
    if user == nil then return nil end
    local value = nil
    if zpCore() then
        local ok, result = pcall(zCore.getBalance, player)
        value = ok and tonumber(result) or nil
    else
        value = tonumber(ModData.getOrCreate("ServerShopBalance")[user] or 0)
    end
    if value == nil or value ~= value or value < 0 or value == math.huge then return nil end
    return math.floor(value * 100 + 0.5) / 100
end

local function zpWrite(player, value, reason)
    local user = NPCZ.usernameOf(player)
    if user == nil then return false end
    value = math.floor(value * 100 + 0.5) / 100
    if zpCore() then
        local ok = pcall(zCore.setBalance, player, value, reason)
        if not ok then return false end
    else
        ModData.getOrCreate("ServerShopBalance")[user] = value
        local data = invoke(player, "getModData")
        if data then data.zPoints_Balance = value end
    end
    if isServer() and sendServerCommand then
        pcall(sendServerCommand, player, "ServerShop", "get", { zpOf(player) or value })
    end
    return true
end

-- One API over the four: have(player, part) -> amount | nil (unavailable),
-- take(player, part) -> ok, give(player, part) -> ok.
local Pay = {}
CS.Pay = Pay

function Pay.available(kind)
    if kind == "caps" then return capsReady() end
    if kind == "zpoints" then return zpReady() end
    return true
end

function Pay.have(player, part)
    if part.k == "item" then return #looseItems(player, part.t, part.n) end
    if part.k == "money" then return cashOf(player) end
    if part.k == "caps" then return capsOf(player) end
    if part.k == "zpoints" then return zpOf(player) end
    return nil
end

function Pay.take(player, part)
    if part.k == "item" then
        local items = looseItems(player, part.t, part.n)
        if #items < part.n then return false end
        return takeItems(items, part.n) == part.n
    end
    if part.k == "money" then return payCash(player, part.n) end
    if part.k == "caps" then
        if not capsReady() then return false end
        local ok, done = pcall(TsT.ProgressionManager.removeMoney, player, part.n)
        return ok and done == true
    end
    if part.k == "zpoints" then
        local balance = zpOf(player)
        if balance == nil or balance < part.n then return false end
        return zpWrite(player, balance - part.n, "npcz_char_buy")
    end
    return false
end

function Pay.give(player, part)
    if part.k == "item" then return giveItems(player, part.t, part.n) > 0 end
    if part.k == "money" then return giveCash(player, part.n) end
    if part.k == "caps" then
        if not capsReady() then return false end
        return pcall(TsT.ProgressionManager.adminSetMoney, player, part.n, "add")
    end
    if part.k == "zpoints" then
        local balance = zpOf(player)
        if balance == nil then return false end
        return zpWrite(player, balance + part.n, "npcz_char_sell")
    end
    return false
end

local function balances(player)
    return { money = cashOf(player), caps = capsOf(player), zpoints = zpOf(player) }
end

-- ------------------------------------------------------------- wire

local function toPlayer(player, command, payload) Server.toPlayer(player, command, payload) end
local function toast(player, text, kind)
    local colors = { good = { 150, 255, 150 }, warn = { 255, 190, 110 }, bad = { 255, 130, 130 } }
    local c = colors[kind or ""] or { 230, 230, 230 }
    Server.toast(player, text, c[1], c[2], c[3])
end

local guard = {}
local function busy(player)
    local user = NPCZ.usernameOf(player) or "?"
    local now = NPCZ.msNow()
    if (guard[user] or 0) > now then return true end
    guard[user] = now + GUARD_MS
    return false
end

local function libPayload()
    local list = {}
    for _, def in pairs(load().chars) do
        local copy = NPCZ.deepCopy(def)
        copy.placed = {}
        for _, record in ipairs(CS.placements(def.id)) do
            local x, y, z = Server.npcPos(record)
            copy.placed[#copy.placed + 1] = {
                rid = record.id, x = math.floor(x), y = math.floor(y), z = math.floor(z or 0),
                body = Bodies.of(record.id) ~= nil, by = record.meta and record.meta.placedBy or nil,
            }
        end
        list[#list + 1] = copy
    end
    table.sort(list, function(a, b) return string.lower(a.name) < string.lower(b.name) end)
    return { chars = list, max = Ch.MAX_CHARS, caps = capsReady(), zpoints = zpReady() }
end

local function sendLib(player)
    toPlayer(player, "charLib", libPayload())
end

-- ---------------------------------------------------------------- map
--
-- The icons on the map (NPCZ_43_CharMap): one per placed copy of a template
-- that has a map icon, at the spot it was put. A template seen only by the
-- staff ("mapWho" = "staff") goes only to them. The list is small and is sent
-- whole: to everybody after any change, and to one player when they ask
-- (charMapAsk, when the game starts and now and then).

function CS.mapPins(staff)
    local pins = {}
    for _, def in pairs(load().chars) do
        local icon = def.mapIcon ~= "" and Ch.mapIcon(def.mapIcon) or nil
        if icon and (def.mapWho ~= "staff" or staff) then
            for _, record in ipairs(CS.placements(def.id)) do
                pins[#pins + 1] = {
                    x = math.floor(record.x), y = math.floor(record.y),
                    icon = def.mapIcon, label = def.mapLabel ~= "" and def.mapLabel or def.name,
                    title = def.title ~= "" and def.title or nil, rid = record.id,
                    staffOnly = def.mapWho == "staff" or nil,
                }
            end
        end
    end
    table.sort(pins, function(a, b) return tostring(a.rid) < tostring(b.rid) end)
    return pins
end

local function sendMap(player)
    local staff = Server.isStaff(player)
    toPlayer(player, "charMap", { pins = CS.mapPins(staff), staff = staff or nil })
end

function CS.broadcastMap()
    for _, player in ipairs(NPCZ.players()) do sendMap(player) end
end

local mapAskedAt = {}
local function mapAsk(player)
    local user = NPCZ.usernameOf(player) or "?"
    local now = NPCZ.msNow()
    if now - (mapAskedAt[user] or -1e12) < 2000 and now >= (mapAskedAt[user] or 0) then return end
    mapAskedAt[user] = now
    sendMap(player)
end

-- After a change every online staff member with the editor open hears it,
-- and everybody gets the map again.
local function sendLibToStaff()
    for _, player in ipairs(NPCZ.players()) do
        if Server.isStaff(player) then sendLib(player) end
    end
    CS.broadcastMap()
end

local function validWeapon(def)
    return def.weapon == "" or NPCZ.Arms.known(def.weapon)
end

local function save(player, args)
    local incoming = type(args.char) == "table" and args.char or nil
    if incoming == nil then return end
    local id = incoming.id and CS.get(incoming.id) and tostring(incoming.id) or nil
    if id == nil and count() >= Ch.MAX_CHARS then
        return toast(player, "Limite de " .. Ch.MAX_CHARS .. " personagens atingido.", "bad")
    end
    local def = Ch.sanitize(incoming, id or newId())
    if def == nil then return toast(player, "Personagem invalido.", "bad") end
    if not validWeapon(def) then
        return toast(player, "Arma desconhecida: " .. def.weapon .. ". Use uma arma de fogo ou branca do jogo.", "bad")
    end
    for _, offer in ipairs(def.shop.offers) do
        for _, list in ipairs({ offer.gives, offer.costs }) do
            for _, part in ipairs(list) do
                if part.k == "item" and not itemExists(part.t) then
                    return toast(player, "Item desconhecido na loja: " .. part.t, "bad")
                end
            end
        end
    end
    def.seq = (tonumber(CS.get(def.id) and CS.get(def.id).seq) or 0) + 1
    load().chars[def.id] = def
    local placed = CS.placements(def.id)
    for _, record in ipairs(placed) do CS.apply(def, record) end
    NPCZ.log(tostring(NPCZ.usernameOf(player)) .. " salvou o personagem " .. def.id .. " (" .. def.name
        .. "), " .. #placed .. " colocado(s) atualizado(s)")
    toast(player, def.name .. " salvo" .. (#placed > 0 and (" (" .. #placed .. " no mundo atualizado(s))") or "") .. ".", "good")
    toPlayer(player, "charSaved", { id = def.id })
    sendLibToStaff()
end

local function delete(player, args)
    local def = CS.get(args.id)
    if def == nil then return toast(player, "Personagem nao encontrado.", "bad") end
    local placed = CS.placements(def.id)
    for _, record in ipairs(placed) do CS.unplace(record, "personagem_excluido") end
    load().chars[def.id] = nil
    resetFlags(def.id)
    NPCZ.log(tostring(NPCZ.usernameOf(player)) .. " excluiu o personagem " .. def.id .. " (" .. def.name .. ")")
    toast(player, def.name .. " excluido" .. (#placed > 0 and (", " .. #placed .. " removido(s) do mundo") or "") .. ".", "warn")
    sendLibToStaff()
end

local function duplicate(player, args)
    local def = CS.get(args.id)
    if def == nil then return toast(player, "Personagem nao encontrado.", "bad") end
    if count() >= Ch.MAX_CHARS then return toast(player, "Limite de personagens atingido.", "bad") end
    local copy = NPCZ.deepCopy(def)
    copy.name = Ch.cleanText(def.name .. " (copia)", Ch.NAME_MAX, false)
    local clean = Ch.sanitize(copy, newId())
    clean.seq = 1
    load().chars[clean.id] = clean
    toast(player, "Copia criada: " .. clean.name .. ".", "good")
    toPlayer(player, "charSaved", { id = clean.id })
    sendLibToStaff()
end

local function place(player, args)
    local def = CS.get(args.id)
    if def == nil then return toast(player, "Personagem nao encontrado.", "bad") end
    local x, y = tonumber(args.x), tonumber(args.y)
    if x == nil or y == nil then
        x, y = invoke(player, "getX"), invoke(player, "getY")
    end
    local z = tonumber(args.z) or invoke(player, "getZ") or 0
    local record, err = CS.place(def, x, y, z, args.dir, NPCZ.usernameOf(player))
    if record == nil then return toast(player, "Nao foi possivel colocar: " .. tostring(err), "bad") end
    toast(player, def.name .. " foi colocado aqui.", "good")
    sendLibToStaff()
end

local function unplace(player, args)
    local record = R.get(args.rid)
    if record == nil or Ch.idOf(record) == nil then return toast(player, "NPC nao encontrado.", "bad") end
    local name = record.name
    CS.unplace(record, "personagem_removido")
    toast(player, name .. " saiu do mundo.", "warn")
    sendLibToStaff()
end

local function unplaceAll(player, args)
    local def = CS.get(args.id)
    if def == nil then return toast(player, "Personagem nao encontrado.", "bad") end
    local placed = CS.placements(def.id)
    for _, record in ipairs(placed) do CS.unplace(record, "personagem_removido") end
    toast(player, #placed .. " copia(s) de " .. def.name .. " removida(s).", "warn")
    sendLibToStaff()
end

local function resetStory(player, args)
    local def = CS.get(args.id)
    if def == nil then return toast(player, "Personagem nao encontrado.", "bad") end
    local removed = resetFlags(def.id)
    NPCZ.log(tostring(NPCZ.usernameOf(player)) .. " zerou a historia de " .. def.id .. " (" .. removed .. " marca(s))")
    toast(player, "Historia de " .. def.name .. " zerada para todos (" .. removed .. " marca(s), limites da loja tambem).", "warn")
end

-- -------------------------------------------------------------- talk

-- The placed copy and its template, for a player standing next to it.
local function talkTarget(player, rid)
    local record = R.get(rid)
    if not living(record) then return nil end
    local def = CS.get(Ch.idOf(record))
    if def == nil then return nil end
    if not Server.playerNear(player, record) then
        toast(player, "Chegue mais perto de " .. tostring(record.name) .. ".", "warn")
        return nil
    end
    return record, def
end

local function pickLine(lines)
    if type(lines) ~= "table" or #lines == 0 then return nil end
    return lines[1 + NPCZ.rand(#lines)]
end

-- A node as the player sees it: its words and the choices they meet the need of.
local function nodeView(def, node, flags)
    local choices = {}
    for index, choice in ipairs(node.choices or {}) do
        if Ch.meets(flags, choice.need) then
            local window = Ch.windowOf(choice.go)
            choices[#choices + 1] = { i = index, text = choice.text,
                shop = choice.go == Ch.GO_SHOP or nil, done = choice.go == Ch.GO_END or nil,
                open = window and window.id or nil }
        end
    end
    return { node = node.id, text = node.text, choices = choices }
end

local function sendNode(player, record, def, view)
    view.rid = record.id
    view.cid = def.id
    view.name = record.name
    view.title = record.label
    view.shop = Ch.hasShop(def) or nil
    view.shopTitle = def.shop.title ~= "" and def.shop.title or nil
    toPlayer(player, "charNode", view)
end

local function endTalk(player, record, def)
    local line = pickLine(def.bye)
    if line then Server.sayText(record, line, def.tone, true) end
    toPlayer(player, "charNode", { rid = record.id, done = true })
end

local function talk(player, args)
    if busy(player) then return end
    local record, def = talkTarget(player, args.rid)
    if record == nil then return end
    local user = NPCZ.usernameOf(player)
    local flags = flagsOf(user, def.id)
    local nodeId = def.start

    if args.from ~= nil then
        local from = Ch.node(def, tostring(args.from))
        local index = math.floor(tonumber(args.choice) or -1)
        local choice = from and from.choices[index] or nil
        if index == 0 or (from == nil and args.choice ~= nil) then return endTalk(player, record, def) end
        if choice == nil or not Ch.meets(flags, choice.need) then
            -- The template changed under them: start over.
            nodeId = def.start
        else
            if choice.set and setFlag(user, def.id, choice.set) then
                NPCZ.log(tostring(user) .. " ganhou a marca " .. def.id .. ":" .. choice.set)
                R.emit("charFlag", record, { user = user, char = def.id, flag = choice.set })
            end
            if choice.go == Ch.GO_END then return endTalk(player, record, def) end
            -- Another mod's window (the events' gifts, the pass...): the talk
            -- ends and the client opens it.
            local window = Ch.windowOf(choice.go)
            if window then
                toPlayer(player, "charNode", { rid = record.id, done = true, open = window.id })
                return
            end
            if choice.go == Ch.GO_SHOP then
                return CS.sendShop(player, record, def)
            end
            nodeId = choice.go
        end
    else
        -- The first words: a greeting over the head as the window opens.
        local line = pickLine(def.greet)
        if line then Server.sayText(record, line, def.tone, false) end
    end

    local node = Ch.node(def, nodeId)
    if node == nil then
        -- No conversation written: a greeting, the shop if there is one, goodbye.
        local view = { node = "", text = pickLine(def.greet) or "...", choices = {} }
        sendNode(player, record, def, view)
        return
    end
    flags = flagsOf(user, def.id)
    sendNode(player, record, def, nodeView(def, node, flags))
end

-- --------------------------------------------------------------- shop

local function soldKey(def, offer) return tostring(def.id) .. "|" .. tostring(offer.id) end

local function soldOf(def, offer)
    local entry = load().sold[soldKey(def, offer)]
    if type(entry) ~= "table" then return 0, {} end
    return math.floor(tonumber(entry.total) or 0), type(entry.by) == "table" and entry.by or {}
end

local function noteSold(def, offer, user)
    local sold = load().sold
    local key = soldKey(def, offer)
    local entry = type(sold[key]) == "table" and sold[key] or { total = 0, by = {} }
    entry.total = (tonumber(entry.total) or 0) + 1
    entry.by = type(entry.by) == "table" and entry.by or {}
    entry.by[user] = (tonumber(entry.by[user]) or 0) + 1
    sold[key] = entry
end

-- Can this player take this offer now? ok, why (text), and what is left.
local function offerState(player, user, def, offer, flags)
    local total, by = soldOf(def, offer)
    local left = offer.limit > 0 and math.max(0, offer.limit - (tonumber(by[user]) or 0)) or nil
    local stock = offer.stock and math.max(0, offer.stock - total) or nil
    if stock ~= nil and stock <= 0 then return false, "esgotado", left, stock end
    if left ~= nil and left <= 0 then return false, "voce ja pegou o maximo", left, stock end
    for _, part in ipairs(offer.gives) do
        if not Pay.available(part.k) then return false, Ch.KIND_LABEL[part.k] .. " indisponivel no servidor", left, stock end
    end
    for _, part in ipairs(offer.costs) do
        if not Pay.available(part.k) then return false, Ch.KIND_LABEL[part.k] .. " indisponivel no servidor", left, stock end
        local have = Pay.have(player, part)
        if have == nil or have < part.n then return false, "falta " .. Ch.partText(part, function(t)
            return (NPCZ.Items.scriptInfo(t)) end), left, stock end
    end
    return true, nil, left, stock
end

-- ------------------------------------------------------------- jewels
--
-- "Compra joias" (NPCZ_40_Jewels): every loose jewel of a group that has a
-- price, up to JEWEL_BATCH pieces, the ones with a diamond first.

local JEWEL_GROUPS = { "diamond", "normal" }

local function jewelsHeld(player, jewels)
    local items = looseWhere(player, function(t)
        local kind = Ch.jewelKind(t)
        return kind ~= nil and jewels[kind] > 0
    end)
    local split = { diamond = {}, normal = {} }
    for _, item in ipairs(items) do
        local list = split[Ch.jewelKind(invoke(item, "getFullType"))]
        list[#list + 1] = item
    end
    local held = { diamond = {}, normal = {} }
    local room = Ch.JEWEL_BATCH
    for _, kind in ipairs(JEWEL_GROUPS) do
        for _, item in ipairs(split[kind]) do
            if room <= 0 then break end
            held[kind][#held[kind] + 1] = item
            room = room - 1
        end
    end
    held.more = #items - #held.diamond - #held.normal
    return held
end

-- What the shop shows: the prices, how many the player has, what they would
-- get. Also returns the pieces counted.
local function jewelRow(player, jewels)
    local held = jewelsHeld(player, jewels)
    local row = {
        pay = jewels.pay, diamond = jewels.diamond, normal = jewels.normal,
        nDiamond = #held.diamond, nNormal = #held.normal,
        total = #held.diamond * jewels.diamond + #held.normal * jewels.normal,
        more = held.more > 0 and held.more or nil,
    }
    local why = nil
    if not Pay.available(jewels.pay) or Pay.have(player, { k = jewels.pay, n = 0 }) == nil then
        why = Ch.KIND_LABEL[jewels.pay] .. " indisponivel no servidor"
    elseif row.total <= 0 then
        why = "voce nao tem joias para vender"
    end
    row.ok = why == nil or nil
    row.why = why
    return row, held
end

-- charJewels { rid, nd, nn, total }: the numbers the player saw. If the bags
-- or the prices changed since, nothing is sold and the new numbers are shown.
local function sellJewels(player, args)
    if busy(player) then return end
    local record, def = talkTarget(player, args.rid)
    if record == nil then return end
    local user = NPCZ.usernameOf(player)
    if user == nil then return end
    local jewels = Ch.jewelsOf(def)
    if jewels == nil then
        toast(player, tostring(record.name) .. " nao compra mais joias.", "warn")
        return CS.sendShop(player, record, def)
    end
    local row, held = jewelRow(player, jewels)
    if not row.ok then
        toast(player, "Nao deu: " .. tostring(row.why) .. ".", "warn")
        return CS.sendShop(player, record, def)
    end
    if tonumber(args.nd) ~= row.nDiamond or tonumber(args.nn) ~= row.nNormal
        or tonumber(args.total) ~= row.total then
        toast(player, "Suas joias ou os precos mudaram. Confira e venda de novo.", "warn")
        return CS.sendShop(player, record, def)
    end

    -- Taken piece by piece; the pay counts only what really left the bags.
    local taken, count = {}, { diamond = 0, normal = 0 }
    for _, kind in ipairs(JEWEL_GROUPS) do
        for _, item in ipairs(held[kind]) do
            local container = invoke(item, "getContainer")
            if takeItems({ item }, 1) == 1 then
                taken[#taken + 1] = { item = item, container = container }
                count[kind] = count[kind] + 1
            end
        end
    end
    local part = { k = jewels.pay, n = count.diamond * jewels.diamond + count.normal * jewels.normal }
    if part.n <= 0 or not Pay.give(player, part) then
        for _, back in ipairs(taken) do
            local added = invoke(back.container, "AddItem", back.item)
            if added then transmitAdd(back.container, added) end
        end
        toast(player, "A venda falhou; suas joias continuam com voce.", "bad")
        return CS.sendShop(player, record, def)
    end
    local sold = count.diamond + count.normal
    NPCZ.log(user .. " vendeu " .. sold .. " joia(s), " .. count.diamond .. " com diamante, para " .. def.id
        .. " (" .. record.id .. ") por " .. Ch.partText(part))
    R.emit("charTrade", record, { user = user, char = def.id, offer = Ch.JEWEL_ROW,
        diamond = count.diamond, normal = count.normal, pay = part.k, total = part.n })
    local line = pickLine(def.thanks)
    if line then Server.sayText(record, line, "happy", true) end
    toast(player, "Vendeu " .. sold .. (sold == 1 and " joia" or " joias") .. " por " .. Ch.partText(part) .. ".", "good")
    if part.k == "caps" then capsSync(player) end
    CS.sendShop(player, record, def)
end

function CS.sendShop(player, record, def)
    local user = NPCZ.usernameOf(player) or "?"
    local flags = flagsOf(user, def.id)
    local offers = {}
    for _, offer in ipairs(def.shop.offers) do
        if Ch.meets(flags, offer.need) then
            local ok, why, left, stock = offerState(player, user, def, offer, flags)
            local costs = {}
            for _, part in ipairs(offer.costs) do
                local copy = NPCZ.deepCopy(part)
                if part.k == "item" then copy.have = Pay.have(player, part) end
                costs[#costs + 1] = copy
            end
            offers[#offers + 1] = {
                id = offer.id, gives = NPCZ.deepCopy(offer.gives), costs = costs,
                ok = ok or nil, why = why, left = left, stock = stock,
            }
        end
    end
    local jewels = Ch.jewelsOf(def)
    toPlayer(player, "charShop", {
        jewels = jewels and (jewelRow(player, jewels)) or nil,
        rid = record.id, cid = def.id, name = record.name, title = record.label,
        shopTitle = def.shop.title ~= "" and def.shop.title or nil,
        offers = offers, bal = balances(player),
    })
end

local function shop(player, args)
    if busy(player) then return end
    local record, def = talkTarget(player, args.rid)
    if record == nil then return end
    CS.sendShop(player, record, def)
end

local function buy(player, args)
    if busy(player) then return end
    local record, def = talkTarget(player, args.rid)
    if record == nil then return end
    local user = NPCZ.usernameOf(player)
    if user == nil then return end
    local offer = Ch.offer(def, tostring(args.offer or ""))
    local flags = flagsOf(user, def.id)
    if offer == nil or not Ch.meets(flags, offer.need) then
        toast(player, "Essa oferta nao existe mais.", "warn")
        return CS.sendShop(player, record, def)
    end
    local ok, why = offerState(player, user, def, offer, flags)
    if not ok then
        toast(player, "Nao deu: " .. tostring(why) .. ".", "warn")
        return CS.sendShop(player, record, def)
    end
    for _, part in ipairs(offer.gives) do
        if part.k == "item" and not itemExists(part.t) then
            toast(player, "Item desta oferta nao existe no jogo: " .. part.t, "bad")
            return CS.sendShop(player, record, def)
        end
    end

    -- Everything the price asks for first; if any part fails (the bag
    -- changed between the check and now), what was already taken goes back.
    local paid = {}
    for _, part in ipairs(offer.costs) do
        if Pay.take(player, part) then
            paid[#paid + 1] = part
        else
            for _, back in ipairs(paid) do Pay.give(player, back) end
            toast(player, "Pagamento falhou; nada foi cobrado.", "bad")
            return CS.sendShop(player, record, def)
        end
    end
    for _, part in ipairs(offer.gives) do
        if not Pay.give(player, part) then
            NPCZ.err("charBuy", "falhou ao entregar " .. Ch.partText(part) .. " para " .. user)
        end
    end
    noteSold(def, offer, user)
    local label = function(t) return (NPCZ.Items.scriptInfo(t)) end
    NPCZ.log(user .. " negociou com " .. def.id .. " (" .. record.id .. "): " .. Ch.partsText(offer.gives, label)
        .. " por " .. Ch.partsText(offer.costs, label, "nada"))
    R.emit("charTrade", record, { user = user, char = def.id, offer = offer.id })
    local line = pickLine(def.thanks)
    if line then Server.sayText(record, line, "happy", true) end
    toast(player, "Recebido: " .. Ch.partsText(offer.gives, label) .. ".", "good")
    local caps = false
    for _, part in ipairs(offer.costs) do if part.k == "caps" then caps = true end end
    for _, part in ipairs(offer.gives) do if part.k == "caps" then caps = true end end
    if caps then capsSync(player) end
    CS.sendShop(player, record, def)
end

-- ------------------------------------------------------------ commands

local STAFF = {
    charLib = function(player) sendLib(player) end,
    charSave = save,
    charDel = delete,
    charDup = duplicate,
    charPlace = place,
    charUnplace = unplace,
    charUnplaceAll = unplaceAll,
    charResetFlags = resetStory,
}

local PLAYER = {
    charTalk = talk,
    charShop = shop,
    charBuy = buy,
    charJewels = sellJewels,
    charMapAsk = mapAsk,
}

local function onClientCommand(module, command, player, args)
    if module ~= NPCZ.MODULE or not NPCZ.enabled() then return end
    args = type(args) == "table" and args or {}
    local staffHandler = STAFF[command]
    if staffHandler then
        if not Server.isStaff(player) then return toast(player, "Sem permissao.", "bad") end
        local ok, err = pcall(staffHandler, player, args)
        if not ok then NPCZ.err(command, err) end
        return
    end
    local handler = PLAYER[command]
    if handler then
        local ok, err = pcall(handler, player, args)
        if not ok then NPCZ.err(command, err) end
    end
end

Events.OnClientCommand.Add(onClientCommand)

-- ---------------------------------------------------------------- tick

local greeted = {}    -- "rid|user" -> ms
local idleAt = {}     -- rid -> ms of the next idle line
local tickAt = 0
local cleanedAt = 0

function CS.tick(now)
    for id, record in pairs(R.all()) do
        local cid = Ch.idOf(record)
        if cid and living(record) and Bodies.of(id) then
            local def = CS.get(cid)
            if def then
                local x, y = Server.npcPos(record)
                if #def.greet > 0 then
                    for _, player in ipairs(Server.playersNear(x, y, GREET_RANGE)) do
                        local key = id .. "|" .. tostring(NPCZ.usernameOf(player))
                        if now - (greeted[key] or -1e12) >= GREET_GAP_MS then
                            greeted[key] = now
                            Server.sayText(record, pickLine(def.greet), def.tone, false)
                            break
                        end
                    end
                end
                if #def.idle > 0 then
                    local due = idleAt[id]
                    if due == nil then
                        idleAt[id] = now + def.idleEvery * 500 + NPCZ.rand(def.idleEvery * 1000)
                    elseif now >= due then
                        idleAt[id] = now + math.floor(def.idleEvery * 1000 * (0.75 + NPCZ.rand(50) / 100))
                        if #Server.playersNear(x, y, IDLE_RANGE) > 0 then
                            Server.sayText(record, pickLine(def.idle), def.tone, false)
                        end
                    end
                end
            end
        end
    end
    if now - cleanedAt > 60000 then
        cleanedAt = now
        for key, at in pairs(greeted) do
            if now - at >= GREET_GAP_MS then greeted[key] = nil end
        end
        for id in pairs(idleAt) do
            if not living(R.get(id)) then idleAt[id] = nil end
        end
    end
end

Events.OnTick.Add(function()
    if not NPCZ.enabled() then return end
    local now = NPCZ.msNow()
    if now - tickAt < 1000 and now >= tickAt then return end
    tickAt = now
    local ok, err = pcall(CS.tick, now)
    if not ok then NPCZ.err("chars", err) end
end)

Events.OnInitGlobalModData.Add(function() store = nil; load() end)

-- A copy that left the world some other way (killed with "imortal" off, an
-- admin dismissing it from the NPCs panel) leaves the map too.
if R.listen then
    R.listen(function(event, record)
        if Ch.idOf(record) and (event == "died" or event == "left" or event == "dismissed") then CS.broadcastMap() end
    end)
end

-- ------------------------------------------------------------------ api
--
--   NPCZ.API.characters()                 -> { [id] = template } (copies)
--   NPCZ.API.placeCharacter(id, x, y, z, dir)  -> record | nil, err  (an event mod putting a character out)
--   NPCZ.API.removeCharacter(id)          -> how many copies left the world
--   NPCZ.API.characterFlag(user, id, flag) -> does this player have this story flag?
--   NPCZ.API.setCharacterFlag(user, id, flag)  (a quest of another mod advancing a story)
-- Events (NPCZ.API.listen): charFlag { user, char, flag }, charTrade { user, char, offer }
-- (a jewel sale: offer "@jewels", plus diamond, normal, pay, total).

function API.characters()
    return NPCZ.deepCopy(load().chars)
end

function API.placeCharacter(id, x, y, z, dir)
    local record, err = CS.place(CS.get(id), x, y, z, dir, "api")
    if record then CS.broadcastMap() end
    return record, err
end

function API.removeCharacter(id)
    local placed = CS.placements(id)
    for _, record in ipairs(placed) do CS.unplace(record, "api") end
    if #placed > 0 then CS.broadcastMap() end
    return #placed
end

function API.characterFlag(user, id, flag)
    return flagsOf(user, id)[Ch.cleanKey(flag)] == true
end

function API.setCharacterFlag(user, id, flag)
    return setFlag(tostring(user), tostring(id), Ch.cleanKey(flag))
end
