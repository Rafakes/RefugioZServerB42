-- Zones Refugio Z: the outpost keeper, shared half.
--
-- An outpost can hire one person to stand at it: they open the shop for
-- visitors, they have to be fed, and they leave if they are not. The person
-- itself is not implemented here -- that is the NPCZ mod, which owns the
-- record, the body and the needs. This file holds what BOTH sides of Zones
-- need to know about that arrangement:
--
--   * the owner key that ties an NPC to an outpost;
--   * the sandbox numbers (what hiring costs, what it costs to keep);
--   * whether a zombie is really a person (used by the zone and outpost
--     sweeps, and correct even with NPCZ switched off).
--
-- Zones does NOT depend on NPCZ. Every entry point checks for it and
-- degrades to "no keeper" when it is not installed.

require "ZRZ_Shared"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostNPCSharedLoaded then return end
ZRZ._outpostNPCSharedLoaded = true

ZRZ.Outposts = ZRZ.Outposts or {}
ZRZ.Outposts.NPC = ZRZ.Outposts.NPC or {}

local N = ZRZ.Outposts.NPC

-- Its own command module: the outpost server rejects anything it does not
-- know on its own module, and these commands are not its business.
ZRZ.OUTPOSTS_NPC_MODULE = "ZonesRefugioZOutpostNPC"

-- Where the keeper bookkeeping lives. Its own bucket, so nothing here can
-- corrupt the outpost state or be dropped by its schema.
ZRZ.OUTPOSTS_NPC_STORE_KEY = "ZonesRefugioZ_OutpostNPC"

-- The NPC roles an outpost may hire, by outpost type. The keeper wears
-- military kit by default because a fortified post posts a soldier, not a
-- clerk; the specialised posts dress for the job.
N.ROLE_BY_TYPE = {
    medical = "medic",
    workshop = "mechanic",
    tools = "mechanic",
    agriculture = "farmer",
    fishing = "farmer",
    fuel = "guard",
    ammo = "guard",
    food = "trader",
    materials = "guard",
}

N.DEFAULT_ROLE = "trader"

function N.roleForType(outpostType)
    return N.ROLE_BY_TYPE[tostring(outpostType or "")] or N.DEFAULT_ROLE
end

-- What the keeper carries, by outpost type. Every one of these has a
-- profile in NPCZ (NPCZ_06_Arms): range, pace of fire, damage.
N.WEAPON_BY_TYPE = {
    ammo = "Base.AssaultRifle",
    materials = "Base.AssaultRifle",
    fuel = "Base.Shotgun",
    workshop = "Base.Shotgun",
    tools = "Base.Shotgun",
    agriculture = "Base.HuntingRifle",
    fishing = "Base.HuntingRifle",
    food = "Base.Pistol",
    medical = "Base.Pistol",
}

function N.weaponForType(outpostType)
    return N.WEAPON_BY_TYPE[tostring(outpostType or "")] or "Base.Pistol"
end

-- The outpost's walls, as the wander area NPCZ understands: the keeper walks
-- about inside the outpost and never out of it.
function N.wanderFor(definition)
    local rects = {}
    for _, area in ipairs(definition and definition.areas or {}) do
        rects[#rects + 1] = {
            x1 = area.x1, y1 = area.y1, x2 = area.x2, y2 = area.y2,
            minZ = area.minZ or 0, maxZ = area.maxZ or 0,
        }
    end
    if #rects == 0 then return { radius = 6 } end
    return { rects = rects }
end

-- A walk area drawn by the owners, checked against the outpost: it has to lie
-- wholly inside one of the outpost's areas (they are fixed workers, never
-- sent out of it). Returns the clean rect -- tiles inclusive, with that
-- area's floors -- or nil, why ("fora_do_posto", "invalida").
function N.fitWalk(definition, rect)
    if type(rect) ~= "table" then return nil, "invalida" end
    local x1, y1 = tonumber(rect.x1), tonumber(rect.y1)
    local x2, y2 = tonumber(rect.x2), tonumber(rect.y2)
    if x1 == nil or y1 == nil or x2 == nil or y2 == nil then return nil, "invalida" end
    x1, x2 = math.floor(math.min(x1, x2)), math.floor(math.max(x1, x2))
    y1, y2 = math.floor(math.min(y1, y2)), math.floor(math.max(y1, y2))
    for _, area in ipairs(definition and definition.areas or {}) do
        if x1 >= area.x1 and x2 <= area.x2 and y1 >= area.y1 and y2 <= area.y2 then
            return { x1 = x1, y1 = y1, x2 = x2, y2 = y2, minZ = area.minZ or 0, maxZ = area.maxZ or 0 }
        end
    end
    return nil, "fora_do_posto"
end

-- Where one of the outpost's people walks: the area the owners drew for
-- that kind, while it still fits the outpost, else the whole outpost.
function N.walkFor(definition, drawn)
    local rect = drawn and N.fitWalk(definition, drawn) or nil
    if rect then return { rects = { rect } } end
    return N.wanderFor(definition)
end

-- ------------------------------------------------------------------ lines

-- The keeper's own lines, on top of NPCZ's. Defined on every machine (the
-- server picks a line, the client shows it) once NPCZ is there; mods load in
-- no guaranteed order, so this runs from the game-start events, not at load.
function N.defineLines()
    if N._linesDefined or not (NPCZ and NPCZ.Lines and NPCZ.Lines.define) then return end
    N._linesDefined = true
    local L = NPCZ.Lines
    L.define("post_open", {
        "Loja aberta. Da uma olhada.", "Precisando de alguma coisa?", "Chega mais, tem mercadoria.",
        "Fala comigo e abre a Loja do Posto.", "Tem coisa boa na prateleira hoje.",
        "Compra e venda e comigo mesmo.", "Aqui o preco e justo, pode conferir.",
    }, "happy")
    -- The keeper calling out a real offer ({item}, {price}: ZRZ_OutpostNPCServer).
    L.define("post_deal", {
        "Tem {item} saindo por ${price}. Da uma olhada na loja.",
        "{item} a ${price}. Fala comigo e abre a loja.",
        "Chegou {item}: ${price} cada.",
    }, "happy")
    L.define("post_thanks", {
        "Negocio fechado. Volte sempre.", "Bom proveito.", "Obrigado pela compra.",
        "Precisando de mais, sabe onde me achar.",
    }, "happy")
    L.define("post_closed", {
        "Loja fechada ate eu comer alguma coisa.", "Sem comida nao tem venda.",
        "Me traz comida que eu reabro a loja.", "De barriga vazia eu nao abro o caixa.",
        "Fechado. Fala com a faccao pra me abastecer.",
    }, "sad")
    L.define("post_banned", {
        "Voce nao compra mais aqui.", "Depois do que fez? Esquece.", "Aqui voce nao e bem-vindo.",
        "Some da minha loja.", "Seu dinheiro nao vale nada aqui.",
    }, "angry")
    L.define("post_generator", {
        "O gerador parou. Alguem precisa ver isso.", "Sem energia aqui, chefe.",
        "Gerador desligado, o posto vai sofrer.", "Alguem abastece esse gerador, por favor.",
    }, "warn")
    L.define("post_zombies", {
        "Tem morto rondando o posto.", "Fica esperto, tem zumbi perto.", "Os mortos estao chegando perto.",
        "Ouvi gemido perto da cerca.", "Zumbi na area. Cuidado ao sair.",
    }, "warn")
    L.define("post_repair", {
        "O posto ta caindo aos pedacos.", "Precisa de manutencao aqui.",
        "Se ninguem cuidar, a gente perde esse lugar.", "As paredes nao vao aguentar muito assim.",
    }, "warn")

    -- The clerk (Atendente): the shop's voice. Walk-up hello, the pitch
    -- that sends people to the "Loja do Posto" option, real offers, thanks.
    L.define("clerk_greet", {
        "Bem-vindo! Posso ajudar?", "Oi! Chegou na hora certa, a loja ta aberta.",
        "Ola, cliente! Fique a vontade.", "Bom te ver por aqui! Vai levar alguma coisa hoje?",
        "Seja bem-vindo ao posto! Os precos estao otimos.",
        "Oi, oi! Fala comigo que eu te mostro a loja.",
    }, "happy")
    L.define("clerk_pitch", {
        "Fala comigo e clica em Loja do Posto: melhores precos da regiao!",
        "Interaja comigo e abra a loja. Aqui voce paga menos!",
        "Os melhores precos da regiao estao aqui. E so abrir a Loja do Posto!",
        "Nao compre em outro lugar antes de ver a nossa loja!",
        "Preco bom e aqui! Clica em mim e confere a Loja do Posto.",
        "Promocao? Aqui todo dia. Vem ver a loja!",
        "Chegue mais! Clica em mim, abre a loja e escolhe o que quiser.",
        "Estoque renovado! Fala comigo pra ver os precos.",
    }, "happy")
    L.define("clerk_deal", {
        "Oferta do dia: {item} por apenas ${price}! Fala comigo e abre a loja.",
        "Olha so: {item} a ${price}! Melhor preco da regiao.",
        "Tem {item} por ${price}! Clica em mim e confere na Loja do Posto.",
        "{item} saindo a ${price}. Corre que acaba!",
        "So hoje: {item} por ${price}. Interaja comigo e compre ja!",
        "Precisando de {item}? Aqui ta ${price}, ninguem faz mais barato!",
    }, "happy")
    L.define("clerk_thanks", {
        "Valeu pela compra! Volte sempre!", "Otima escolha! Bom proveito.",
        "Compra feita! Precisando, e so chamar.", "Valeu! Conta pros amigos dos nossos precos.",
        "A casa agradece a preferencia!",
    }, "happy")

    L.define("merc_greet", {
        "Perimetro limpo.", "To de olho no portao.", "Pode passar, eu cubro.",
        "Nenhum morto passa por mim.", "Area segura. Pode ficar tranquilo.",
        "Mantenha distancia da cerca, eu cuido do resto.", "Vigilia firme. Siga em frente.",
        "Se ouvir tiro, sou eu trabalhando.",
    }, "happy")
    L.define("merc_hungry", {
        "Soldado com fome nao atira direito.", "Cade a racao?",
        "Sem comida nao tem vigilia.", "Minha mira ta tremendo de fome.",
    }, "sad")

    -- The keeper looking after the generator (ZRZ_OutpostNPCServer
    -- tendGenerator).
    L.define("gen_refuel", {
        "Gerador abastecido.", "Completei o tanque do gerador.",
        "Botei gasolina no gerador, pode ficar tranquilo.", "Gerador cheio de novo.",
    }, "happy")
    L.define("gen_repair", {
        "Dei um trato no gerador.", "Troquei umas pecas do gerador.",
        "Gerador revisado.", "Apertei os parafusos do gerador, ta rodando liso.",
    }, "happy")
    L.define("gen_no_fuel", {
        "Acabou a gasolina pro gerador. Me traz um galao.",
        "Sem combustivel eu nao abasteco o gerador.",
        "Preciso de gasolina pro gerador, chefe.",
    }, "warn")
    L.define("gen_no_parts", {
        "O gerador ta gasto e eu sem sucata eletronica.",
        "Me arruma sucata eletronica que eu conserto o gerador.",
    }, "warn")
end

-- ------------------------------------------------------------- generator
--
-- The keeper also looks after the outpost's generator: the owning faction
-- hands them petrol (a gas can, a jerry can -- any container of it) and
-- electronics scrap through NPCZ's inventory, and they refuel and repair it
-- (ZRZ_OutpostNPCServer tendGenerator). Registered here, in shared code, so
-- NPCZ's panel offers the items and the server takes them.

N.GENERATOR_FLUID = "Petrol"
N.GENERATOR_PART = "Base.ElectronicsScrap"
N.SUPPLY_FUEL = "zrz_fuel"
N.SUPPLY_PARTS = "zrz_parts"

local function isOutpostKeeper(who)
    if who == nil or string.find(tostring(who.owner or ""), "^zrz:outpost:") == nil then return false end
    return N.kindOf(who) == N.KIND_KEEPER
end

local function serviceOn()
    return ZRZ.getOutpostNPCOptions().generatorService == true
end

function N.registerSupplies()
    if N._suppliesRegistered or not (NPCZ and NPCZ.Items and NPCZ.Items.addAcceptance) then return end
    N._suppliesRegistered = true
    NPCZ.Items.addAcceptance({
        kind = N.SUPPLY_FUEL,
        fluids = true,
        test = function(item, fullType, who)
            if not isOutpostKeeper(who) or not serviceOn() then return false end
            local container = NPCZ.invoke(item, "getFluidContainer")
            if container == nil or (NPCZ.invoke(container, "getAmount") or 0) <= 0 then return false end
            local fluid = NPCZ.invoke(container, "getPrimaryFluid")
            local name = fluid and NPCZ.invoke(fluid, "getFluidTypeString")
            return tostring(name or "") == N.GENERATOR_FLUID
        end,
    })
    NPCZ.Items.addAcceptance({
        kind = N.SUPPLY_PARTS,
        test = function(item, fullType, who)
            return fullType == N.GENERATOR_PART and isOutpostKeeper(who) and serviceOn()
        end,
    })
end

if Events then
    local function boot()
        N.defineLines()
        N.registerSupplies()
    end
    if Events.OnGameBoot then Events.OnGameBoot.Add(boot) end
    if Events.OnGameStart then Events.OnGameStart.Add(boot) end
    if Events.OnServerStarted then Events.OnServerStarted.Add(boot) end
end

-- One keeper per outpost, addressed by this key on the NPCZ side.
function N.ownerKey(outpostId)
    return "zrz:outpost:" .. tostring(outpostId or "?")
end

-- ------------------------------------------------------------- mercenary
--
-- The second person an outpost can hire: a gun for the walls. They do not
-- run the shop and do not patch the place up; they stand guard, shoot the
-- walkers that come inside the outpost and draw them away from the keeper.
-- Same NPCZ record kind, own owner key, own wage and own cooldown.

N.KIND_KEEPER = "keeper"
N.KIND_MERC = "merc"
N.KIND_CLERK = "clerk"

-- Every kind an outpost can hire, in the order the windows list them.
N.KINDS = { N.KIND_KEEPER, N.KIND_CLERK, N.KIND_MERC }

N.MERC_ROLE = "guard"
N.MERC_WEAPON = "Base.AssaultRifle"

function N.mercKey(outpostId)
    return "zrz:outpost:" .. tostring(outpostId or "?") .. ":merc"
end

-- ----------------------------------------------------------------- clerk
--
-- The third hire: the counter clerk (Atendente), in work clothes. They open
-- the shop to visitors just as the keeper does -- the shop is open while
-- either of the two can work -- but they do not hold the place together and
-- are not a gun for the walls. Own wage (NPCClerkUpkeepRubyPerDay), own
-- hire fee and own re-hire cooldown.

N.CLERK_ROLE = "clerk"
N.CLERK_WEAPON = "Base.Pistol"

function N.clerkKey(outpostId)
    return "zrz:outpost:" .. tostring(outpostId or "?") .. ":clerk"
end

-- Who runs the shop counter.
function N.servesShop(kind)
    return kind == N.KIND_KEEPER or kind == N.KIND_CLERK
end

-- Everybody posted at one outpost is one NPCZ squad (meta.squad): hit one of
-- them and they are all after you.
function N.squadKey(outpostId)
    return "zrz:outpost:" .. tostring(outpostId or "?")
end

function N.keyFor(outpostId, kind)
    if kind == N.KIND_MERC then return N.mercKey(outpostId) end
    if kind == N.KIND_CLERK then return N.clerkKey(outpostId) end
    return N.ownerKey(outpostId)
end

function N.normalizeKind(kind)
    kind = tostring(kind or "")
    if kind == N.KIND_MERC or kind == N.KIND_CLERK then return kind end
    return N.KIND_KEEPER
end

-- Which kind a record (server) or summary (client) is.
function N.kindOf(record)
    local meta = record and record.meta
    if meta and (meta.kind == N.KIND_MERC or meta.kind == N.KIND_CLERK) then return meta.kind end
    local owner = tostring(record and record.owner or "")
    if string.find(owner, ":merc$") then return N.KIND_MERC end
    if string.find(owner, ":clerk$") then return N.KIND_CLERK end
    return N.KIND_KEEPER
end

-- The outpost a key belongs to, any kind.
function N.outpostIdFromOwner(owner)
    owner = tostring(owner or "")
    local id = string.match(owner, "^zrz:outpost:(.+):merc$") or string.match(owner, "^zrz:outpost:(.+):clerk$")
    if id then return id end
    return string.match(owner, "^zrz:outpost:(.+)$")
end

-- What a kind costs to hire and to keep, from getOutpostNPCOptions().
function N.costsOf(options, kind)
    if kind == N.KIND_MERC then return options.mercHireRubyCost, options.mercUpkeepRubyPerDay end
    if kind == N.KIND_CLERK then return options.clerkHireRubyCost, options.clerkUpkeepRubyPerDay end
    return options.hireRubyCost, options.upkeepRubyPerDay
end

-- Server side: NPCZ's API is loaded and switched on.
function N.available()
    return NPCZ ~= nil and NPCZ.API ~= nil and NPCZ.API.ready ~= nil and NPCZ.API.ready() == true
end

-- Client side: NPCZ.API is server-only (its file returns early on a
-- multiplayer client), so the client asks for NPCZ's own client half.
function N.clientAvailable()
    if NPCZ == nil or NPCZ.Client == nil then return false end
    if NPCZ.enabled == nil then return true end
    local ok, enabled = pcall(NPCZ.enabled)
    return ok and enabled == true
end

-- True for any modded NPC body -- ours, or another NPC mod's. Every sweep
-- in Zones that walks cell:getZombieList() has to ask this before it
-- removes, re-profiles, counts or loots what it found: all of them are
-- IsoZombie objects wearing a human face.
local FOREIGN_MARKERS = { "brain", "RNPC", "ProjectALifeOwned", "notAloneBody", "NPCZid" }

function ZRZ.isNPCBody(zed)
    if zed == nil then return false end
    if NPCZ and NPCZ.isPerson then
        local ok, result = pcall(NPCZ.isPerson, zed)
        if ok then return result == true end
    end
    local data = nil
    local ok = pcall(function() data = zed:getModData() end)
    if not ok or data == nil then return false end
    for index = 1, #FOREIGN_MARKERS do
        if data[FOREIGN_MARKERS[index]] ~= nil then return true end
    end
    return false
end

function ZRZ.getOutpostNPCOptions()
    local hireCost = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCHireRubyCost")
    local upkeep = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCUpkeepRubyPerDay")
    local rehireHours = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCRehireCooldownRealHours")
    local requireForShop = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCRequiredForShop")
    local guardsDecay = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCGuardsAgainstDecay")
    local aggressorBan = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCAggressorBanGameHours")
    local aimBan = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCAimBanMinutes")
    local defend = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCDefendOutpost")
    local mercHire = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCMercHireRubyCost")
    local mercUpkeep = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCMercUpkeepRubyPerDay")
    local clerkHire = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCClerkHireRubyCost")
    local clerkUpkeep = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCClerkUpkeepRubyPerDay")
    local genService = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCKeeperGeneratorService")
    local refuelBelow = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCKeeperRefuelBelowPercent")
    local repairBelow = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCKeeperRepairBelowPercent")
    local repairPerScrap = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCKeeperRepairPerScrap")
    local depotFuel = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "DepotMaxFuelLitres")
    local depotParts = ZRZ.getSandboxOption("ZonesRefugioZOutposts", "DepotMaxScrap")
    return {
        clerkHireRubyCost = math.floor(ZRZ.clamp(clerkHire, 0, 1000000, 150)),
        clerkUpkeepRubyPerDay = math.floor(ZRZ.clamp(clerkUpkeep, 0, 1000000, 15)),
        mercHireRubyCost = math.floor(ZRZ.clamp(mercHire, 0, 1000000, 400)),
        mercUpkeepRubyPerDay = math.floor(ZRZ.clamp(mercUpkeep, 0, 1000000, 40)),
        hireRubyCost = math.floor(ZRZ.clamp(hireCost, 0, 1000000, 250)),
        upkeepRubyPerDay = math.floor(ZRZ.clamp(upkeep, 0, 1000000, 25)),
        rehireCooldownRealHours = tonumber(ZRZ.clamp(rehireHours, 0, 720, 6)) or 6,
        requiredForShop = requireForShop == true or requireForShop == 1 or requireForShop == "true",
        guardsAgainstDecay = guardsDecay ~= false and guardsDecay ~= 0 and guardsDecay ~= "false",
        aggressorBanGameHours = tonumber(ZRZ.clamp(aggressorBan, 0, 720, 24)) or 24,
        aimBanMinutes = tonumber(ZRZ.clamp(aimBan, 0, 240, 10)) or 10,
        -- Keepers shoot walkers inside the outpost, and walkers come for them.
        defendOutpost = defend == true or defend == 1 or defend == "true",
        -- The keeper refuels and repairs the generator from what they carry.
        generatorService = genService ~= false and genService ~= 0 and genService ~= "false",
        refuelBelowPercent = tonumber(ZRZ.clamp(refuelBelow, 1, 99, 30)) or 30,
        repairBelowPercent = tonumber(ZRZ.clamp(repairBelow, 1, 99, 60)) or 60,
        repairPerScrap = tonumber(ZRZ.clamp(repairPerScrap, 1, 50, 6)) or 6,
        -- The outpost depot's ceilings (0 switches that supply off).
        depotMaxFuelLitres = tonumber(ZRZ.clamp(depotFuel, 0, 1000, 40)) or 40,
        depotMaxScrap = math.floor(ZRZ.clamp(depotParts, 0, 200, 10)),
    }
end

-- What a player is told when the keeper cannot serve them.
N.REASON_TEXT = {
    sem_npc = "Este posto nao tem ninguem contratado.",
    morto = "O encarregado deste posto esta morto.",
    abandonou = "O encarregado abandonou o posto por falta de suprimentos.",
    faminto = "O encarregado esta faminto e nao vai atender ate ser abastecido.",
    sem_pagamento = "O encarregado esta sem pagamento e nao vai atender ate receber dinheiro vivo.",
    longe_demais = "Chegue mais perto do encarregado.",
    sem_faccao = "Voce precisa estar em uma faccao.",
    nao_e_dono = "Este posto nao pertence a sua faccao.",
    sem_ruby = "OutCoin insuficiente no cofre da faccao.",
    ja_contratado = "Este posto ja tem um encarregado.",
    ja_tem_mercenario = "Este posto ja tem um mercenario.",
    sem_mercenario = "Este posto nao tem mercenario contratado.",
    ja_tem_atendente = "Este posto ja tem um atendente.",
    sem_atendente = "Este posto nao tem atendente contratado.",
    posto_livre = "Reivindique o posto antes de contratar alguem.",
    em_espera = "Ainda e cedo para contratar outra pessoa para este posto.",
    npcz_ausente = "O modulo de NPCs nao esta instalado no servidor.",
    banido = "O encarregado deste posto nao atende voce.",
    fora_do_posto = "A area precisa ficar inteira dentro do posto.",
    invalida = "Area invalida.",
}

function N.reasonText(code)
    return N.REASON_TEXT[tostring(code or "")] or ("Nao foi possivel: " .. tostring(code))
end
