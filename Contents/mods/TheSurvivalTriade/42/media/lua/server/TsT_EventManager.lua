-- ============================================================
-- TsT_EventManager.lua - Advanced path global events
-- Mod: The Survival Triade | Build 42
-- ============================================================

if isClient() then return end

TsT = TsT or {}
TsT.EventManager = {}

local EVENT_STORE = "TsT_PathEvents"
local syncEventToOnlinePathPlayers

local function cloneTable(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do
        copy[cloneTable(k)] = cloneTable(v)
    end
    return copy
end

local function addEventHandler(eventName, handler)
    local event = Events and Events[eventName] or nil
    if event and event.Add then
        event.Add(handler)
        return true
    end
    print("[TsT] AVISO: Events." .. eventName .. " indisponivel neste ambiente.")
    return false
end

local function getTriadeSandboxValue(key, legacyKey)
    local sb = SandboxVars
    if not sb then return nil end
    local modSb = sb.TheSurvivalTriade
    if modSb and modSb[key] ~= nil then return modSb[key] end
    return sb[legacyKey]
end

local function getSandboxCooldownSeconds()
    local hours = getTriadeSandboxValue("EventCooldownHours", "TsT_EventCooldownHours") or 24
    return math.max(1, hours) * 3600
end

local function getSandboxBonusItems()
    local raw = getTriadeSandboxValue("EventBonusItems", "TsT_EventBonusItems")
    if not raw or raw == "" then return {} end
    local result = {}
    for entry in raw:gmatch("[^,]+") do
        local itemType, countStr = entry:match("^%s*([^:]+):(%d+)%s*$")
        if not itemType then
            itemType = entry:match("^%s*([^:]+)%s*$")
            countStr = "1"
        end
        if itemType then table.insert(result, { type = itemType, count = tonumber(countStr) or 1 }) end
    end
    return result
end

local function buildEventRemaining(goal, progress)
    local remaining = { kills = 0, items = {} }
    goal = goal or {}
    progress = progress or {}
    if goal.kills then
        remaining.kills = math.max(0, (tonumber(goal.kills) or 0) - (tonumber(progress.kills) or 0))
    end
    for _, req in ipairs(goal.items or {}) do
        remaining.items[req.name] = math.max(0, (tonumber(req.count) or 0) - (tonumber(progress.items and progress.items[req.name]) or 0))
    end
    return remaining
end

-- buildContributorSummary scans the WHOLE player store (every account that
-- has ever connected, not just who's online) and sorts the result - real
-- work, not free. syncEventToOnlinePathPlayers() below calls syncEvento()
-- once per online player, and syncEvento() called this on every single one
-- of those calls, so one broadcast to a 30-player server meant 30 full
-- historical-store scans for byte-identical output. Cached per (eventId,
-- cycleId) and invalidated the one place the answer can actually change
-- (markContributor, on a genuinely new contributor) instead of on every read.
local contributorSummaryCache = { key = nil, list = nil }

local function invalidateContributorSummaryCache()
    contributorSummaryCache.key = nil
    contributorSummaryCache.list = nil
end

local function buildContributorSummary(eventId, cycleId)
    local key = tostring(eventId) .. ":" .. tostring(cycleId)
    if contributorSummaryCache.key == key then
        return contributorSummaryCache.list
    end

    local store = TsT.ProgressionManager.getPlayerStore and TsT.ProgressionManager.getPlayerStore() or nil
    local contributors = {}
    local seen = {}
    if store then
        -- Events are open to everyone now, so contribution is tracked purely
        -- by eventContrib - no "was this player on that path" filter any more.
        for _, snapshot in pairs(store) do
            if type(snapshot) == "table" and snapshot.schema == TsT.SCHEMA_ID then
                local contrib = snapshot.eventContrib or {}
                if contrib[eventId] == cycleId then
                    local skey = snapshot.steamId or snapshot.usernameLower or snapshot.username
                    if skey and not seen[skey] then
                        seen[skey] = true
                        table.insert(contributors, snapshot.username or snapshot.usernameLower or "?")
                    end
                end
            end
        end
        table.sort(contributors)
    end

    contributorSummaryCache.key = key
    contributorSummaryCache.list = contributors
    return contributors
end

-- ============================================================
-- Pool unico de eventos comunitarios (20 no total). UM roda por vez para o
-- servidor inteiro, em rotacao sequencial: a cada ciclo concluido o proximo
-- da lista assume, entao todos aparecem antes de qualquer repeticao.
-- O campo pathId de cada definicao e apenas tema/sabor - nao restringe quem
-- contribui, e a fama da recompensa vai para a especializacao em foco de quem
-- resgata.
-- Eventos balanceados para grupos de 5-8 jogadores ativos.
-- Goals calibrados: ~cada jogador contribui 1/6 da meta.
-- ============================================================

TsT.EventDefinitions = {

    -- ======================================================
    -- COMBATANT
    -- ======================================================
    {
        id = "event_combatant_01",
        pathId = "combatant",
        type = "KILL",
        title = "Operacao Exterminio Coletivo",
        description = "Combatentes avancados limpam a regiao. Cada kill conta para a meta global da faccao.",
        goal = { kills = 3600 },   -- ~600 kills por jogador em grupo de 6
        rewards = { money = 250, fame = 80 },
    },
    {
        id = "event_combatant_02",
        pathId = "combatant",
        type = "MIXED",
        title = "Varredura de Rota de Saque",
        description = "A faccao precisa limpar uma rota critica e recuperar carteiras e relogios dos corpos.",
        goal = {
            kills = 1800,          -- ~300 kills por jogador
            items = {
                { name = "Base.Wallet", count = 60 },          -- ~10 por jogador
                { name = "Base.WristWatch_Left_ClassicBlack", count = 36 }, -- ~6 por jogador
            },
        },
        rewards = { money = 200, fame = 70 },
    },
    {
        id = "event_combatant_03",
        pathId = "combatant",
        type = "MIXED",
        title = "Caca aos Trofeus",
        description = "Cada combatente deve abater zumbis e coletar joias como prova de suas eliminacoes.",
        goal = {
            kills = 2400,          -- ~400 kills por jogador
            items = {
                { name = "Base.Necklace_Silver", count = 48 }, -- ~8 por jogador
                { name = "Base.Earring_LoopSmall_Silver", count = 60 }, -- ~10 por jogador
            },
        },
        rewards = { money = 220, fame = 75 },
    },
    {
        id = "event_combatant_04",
        pathId = "combatant",
        type = "KILL",
        title = "Pressao Maxima",
        description = "A horda esta se reagrupando. A faccao tem de eliminar o maximo possivel antes do amanhecer.",
        goal = { kills = 4800 },   -- ~800 kills por jogador, evento mais longo
        rewards = { money = 300, fame = 100 },
    },

    -- ======================================================
    -- FAZENDEIRO
    -- ======================================================
    {
        id = "event_nature_01",
        pathId = "fazendeiro",
        type = "LOOT",
        title = "Grande Reserva Natural",
        description = "Fazendeiros juntam minhocas, tecidos rasgados e fertilizante para manter a comunidade viva.",
        goal = { items = {
            { name = "Base.Worm", count = 30 },        -- ~5 por jogador
            { name = "Base.RippedSheets", count = 60 },-- ~10 por jogador
            { name = "Base.Fertilizer", count = 18 },  -- ~3 por jogador
        }},
        rewards = { money = 250, fame = 60 },
    },
    {
        id = "event_nature_02",
        pathId = "fazendeiro",
        type = "LOOT",
        title = "Ciclo de Producao Coletiva",
        description = "A faccao deve reunir esterco, tomates ou cenouras e manteiga para fechar o ciclo agricola da semana.",
        goal = { items = {
            { name = "Base.Dung_Chicken", count = 60 }, -- ~10 por jogador
            { name = "Base.Tomato", count = 120 },      -- ~20 por jogador
            { name = "Base.Butter", count = 6 },        -- ~1 por jogador
        }},
        rewards = { money = 200, fame = 55 },
    },
    {
        id = "event_nature_03",
        pathId = "fazendeiro",
        type = "LOOT",
        title = "Colheita de Emergencia",
        description = "Os estoques acabaram. A faccao precisa reunir tomates, feno e penas para o deposito rural.",
        goal = { items = {
            { name = "Base.Tomato", count = 180 },      -- ~30 por jogador
            { name = "Base.HayTuft", count = 120 },     -- ~20 por jogador
            { name = "Base.ChickenFeather", count = 120 }, -- ~20 por jogador
        }},
        rewards = { money = 220, fame = 65 },
    },
    {
        id = "event_nature_04",
        pathId = "fazendeiro",
        type = "LOOT",
        title = "Apicultura e Laticinio Coletivo",
        description = "A comunidade precisa de minhocas, manteiga e fertilizante. A faccao se mobiliza para produzir tudo.",
        goal = { items = {
            { name = "Base.Worm", count = 36 },   -- ~6 por jogador
            { name = "Base.Butter", count = 8 },     -- ~1-2 por jogador
            { name = "Base.Fertilizer", count = 30 },  -- ~5 por jogador
        }},
        rewards = { money = 230, fame = 70 },
    },

    -- ======================================================
    -- CONSTRUTOR
    -- ======================================================
    {
        id = "event_builder_01",
        pathId = "construtor",
        type = "MIXED",
        title = "Projeto Fortaleza Comunitaria",
        description = "Construtores levantam uma defesa comum com kills, chapas de metal, tabuas e caixas de pregos.",
        goal = {
            kills = 900,           -- ~150 kills por jogador
            items = {
                { name = "Base.SheetMetal", count = 30 },  -- ~5 por jogador
                { name = "Base.Plank", count = 72 },       -- ~12 por jogador
                { name = "Base.NailsBox", count = 12 },    -- ~2 por jogador
            },
        },
        rewards = { money = 250, fame = 60 },
    },
    {
        id = "event_builder_02",
        pathId = "construtor",
        type = "LOOT",
        title = "Expansao das Barricadas",
        description = "A faccao precisa de tijolos, blocos e telhas para ampliar as defesas do abrigo.",
        goal = { items = {
            { name = "Base.ClayBrick", count = 120 },  -- ~20 por jogador
            { name = "Base.StoneBlock", count = 60 },  -- ~10 por jogador
            { name = "Base.ClayTile", count = 90 },    -- ~15 por jogador
        }},
        rewards = { money = 200, fame = 55 },
    },
    {
        id = "event_builder_03",
        pathId = "construtor",
        type = "LOOT",
        title = "Cimento e Pedra para Todos",
        description = "Construcoes permanentes exigem argila, pedras grandes e troncos em grande quantidade. A faccao se une.",
        goal = { items = {
            { name = "Base.Clay", count = 60 },   -- ~10 por jogador
            { name = "Base.LargeStone", count = 90 },  -- ~15 por jogador
            { name = "Base.Log", count = 48 },         -- ~8 por jogador
        }},
        rewards = { money = 220, fame = 65 },
    },
    {
        id = "event_builder_04",
        pathId = "construtor",
        type = "MIXED",
        title = "Grande Muralha",
        description = "O projeto definitivo: matar zumbis e entregar tabuas, argila e blocos de pedra para a muralha final.",
        goal = {
            kills = 1200,          -- ~200 kills por jogador
            items = {
                { name = "Base.Plank", count = 96 },      -- ~16 por jogador
                { name = "Base.Clay", count = 48 },  -- ~8 por jogador
                { name = "Base.StoneBlock", count = 48 }, -- ~8 por jogador
            },
        },
        rewards = { money = 300, fame = 90 },
    },

    -- ======================================================
    -- ARTESAO
    -- ======================================================
    {
        id = "event_artisan_01",
        pathId = "artesao",
        type = "LOOT",
        title = "Forja de Equipamentos",
        description = "Artesaos reunem chapas de metal, macaricos e fitas adesivas para reparar equipamentos da comunidade.",
        goal = { items = {
            { name = "Base.SheetMetal", count = 36 },   -- ~6 por jogador
            { name = "Base.BlowTorch", count = 6 },   -- ~1 por jogador
            { name = "Base.DuctTape", count = 24 },     -- ~4 por jogador
        }},
        rewards = { money = 250, fame = 60 },
    },
    {
        id = "event_artisan_02",
        pathId = "artesao",
        type = "LOOT",
        title = "Forja de Aco e Ferro",
        description = "A faccao recolhe barras de aco, barras de ferro e sucatas de aluminio para producao reforcada.",
        goal = { items = {
            { name = "Base.SteelBar", count = 48 },    -- ~8 por jogador
            { name = "Base.IronBar", count = 60 },     -- ~10 por jogador
            { name = "Base.AluminumScrap", count = 90 }, -- ~15 por jogador
        }},
        rewards = { money = 200, fame = 55 },
    },
    {
        id = "event_artisan_03",
        pathId = "artesao",
        type = "LOOT",
        title = "Arsenal de Sobrevivencia",
        description = "Artesaos preparam um arsenal completo com silex, carvao e pedras de amolar.",
        goal = { items = {
            { name = "Base.FlintNodule", count = 42 }, -- ~7 por jogador
            { name = "Base.Charcoal", count = 90 },    -- ~15 por jogador
            { name = "Base.Whetstone", count = 36 },   -- ~6 por jogador
        }},
        rewards = { money = 220, fame = 65 },
    },
    {
        id = "event_artisan_04",
        pathId = "artesao",
        type = "LOOT",
        title = "Rearmamento Total",
        description = "A faccao se une para entregar barras de aco, pedacos de aco e fitas adesivas para armar toda a comunidade.",
        goal = { items = {
            { name = "Base.SteelBar", count = 72 },    -- ~12 por jogador
            { name = "Base.SteelPiece", count = 60 },  -- ~10 por jogador
            { name = "Base.DuctTape", count = 48 },    -- ~8 por jogador
        }},
        rewards = { money = 300, fame = 90 },
    },

    -- ======================================================
    -- ENGENHEIRO
    -- ======================================================
    {
        id = "event_engineer_01",
        pathId = "engenheiro",
        type = "MIXED",
        title = "Oficina Tecnica Comunitaria",
        description = "Engenheiros estabilizam energia e veiculos com pecas de motor, sucatas eletronicas e latas de gasolina.",
        goal = {
            kills = 750,           -- ~125 kills por jogador
            items = {
                { name = "Base.EngineParts", count = 48 },       -- ~8 por jogador
                { name = "Base.ElectronicsScrap", count = 60 },  -- ~10 por jogador
                { name = "Base.PetrolCan", count = 12 },         -- ~2 por jogador
            },
        },
        rewards = { money = 250, fame = 60 },
    },
    {
        id = "event_engineer_02",
        pathId = "engenheiro",
        type = "LOOT",
        title = "Rede Eletrica de Emergencia",
        description = "A faccao reune 72 lampadas e 90 sucatas eletronicas para restaurar a rede eletrica do abrigo.",
        goal = { items = {
            { name = "Base.LightBulb", count = 72 },      -- ~12 por jogador
            { name = "Base.ElectronicsScrap", count = 90 }, -- ~15 por jogador
        }},
        rewards = { money = 200, fame = 55 },
    },
    {
        id = "event_engineer_03",
        pathId = "engenheiro",
        type = "LOOT",
        title = "Revisao Geral da Frota",
        description = "Todos os veiculos precisam de revisao. A faccao entrega pecas, borracha e porcas.",
        goal = { items = {
            { name = "Base.EngineParts", count = 72 },  -- ~12 por jogador
            { name = "Base.TirePiece", count = 90 },    -- ~15 por jogador
            { name = "Base.NutsBolts", count = 120 },   -- ~20 por jogador
        }},
        rewards = { money = 220, fame = 65 },
    },
    {
        id = "event_engineer_04",
        pathId = "engenheiro",
        type = "MIXED",
        title = "Infraestrutura Completa",
        description = "O maior projeto da faccao: limpar a area, trazer latas de gasolina, barras de aco e sucatas eletronicas para a infraestrutura final.",
        goal = {
            kills = 1200,          -- ~200 kills por jogador
            items = {
                { name = "Base.PetrolCan", count = 30 },         -- ~5 por jogador
                { name = "Base.SteelBar", count = 48 },          -- ~8 por jogador
                { name = "Base.ElectronicsScrap", count = 72 },  -- ~12 por jogador
            },
        },
        rewards = { money = 300, fame = 90 },
    },
}

-- ============================================================
-- There is exactly ONE community event running server-wide at any time, drawn
-- from the flat pool above. Each definition still carries a pathId, but that is
-- now only flavour/theme: the event is open to every advanced player and its
-- fame reward goes to whichever specialization the claimer has focused.
-- The pool advances sequentially each completed cycle, like the dailies do.
-- ============================================================

local GLOBAL_EVENT_KEY = "global"
local BroadcastThrottle = { lastBroadcast = 0, pendingKills = 0 }

local function getEventData()
    return ModData.getOrCreate(EVENT_STORE)
end

local function eventPoolSize()
    return #(TsT.EventDefinitions or {})
end

-- Sequential rotation: eventIndex points into TsT.EventDefinitions and wraps,
-- so every event in the pool shows up before any repeats.
local function eventDefForIndex(index)
    local total = eventPoolSize()
    if total == 0 then return nil end
    index = ((math.floor(tonumber(index) or 1) - 1) % total) + 1
    return TsT.EventDefinitions[index], index
end

local function ensureEventData()
    local data = getEventData()
    local state = data[GLOBAL_EVENT_KEY]
    if type(state) ~= "table" or state.schema ~= TsT.SCHEMA_ID then
        local eventDef, index = eventDefForIndex(1)
        if not eventDef then return nil end
        state = {
            schema = TsT.SCHEMA_ID,
            eventIndex = index,
            currentEventId = eventDef.id,
            progress = { kills = 0, items = {} },
            completed = false,
            completedAt = nil,
            nextResetAt = nil,
            contributorCount = 0,
            cycleId = 1,
        }
        data[GLOBAL_EVENT_KEY] = state
    end
    state.eventIndex = tonumber(state.eventIndex) or 1
    return state
end

-- The running event is anchored by id for the WHOLE cycle. That matters for
-- two reasons: contributions are recorded under state.currentEventId, so the
-- id must not drift mid-cycle or the reward lookup stops matching; and an admin
-- adding/removing pool entries shifts every index, which would otherwise swap
-- the event out from under players already contributing to it.
function TsT.EventManager.getEventDef()
    local data = getEventData()
    local state = data[GLOBAL_EVENT_KEY]
    if state and state.currentEventId then
        for _, eventDef in ipairs(TsT.EventDefinitions) do
            if eventDef.id == state.currentEventId then return eventDef end
        end
    end
    return (eventDefForIndex(state and state.eventIndex or 1))
end

local function broadcastEventProgress(progressType, value)
    local players = getOnlinePlayers()
    if not players then return end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then
            local data = TsT.ProgressionManager.ensurePlayerData(p)
            if data.stage == "advanced" then
                sendServerCommand(p, "TsT", "EventProgressUpdate", { type = progressType, value = value })
            end
        end
    end
end

-- Time-based ONLY - deliberately no "N kills accumulated" escape hatch. That
-- used to also fire the moment pendingKills hit 10, which defeats the time
-- ceiling entirely once the server is busy: 30 players clearing a horde
-- reach 10 combined kills in a fraction of a second, so the limiter
-- degenerated into "broadcast every 10 kills" - and since each broadcast
-- costs one message PER ONLINE PLAYER, traffic grew with roughly the square
-- of the population (more players -> kills arrive faster AND every
-- broadcast gets more expensive). Same bug, same fix already applied to
-- TsT_WeekendEvent.lua's equivalent throttle - see that file for the full
-- writeup. pendingKills still accumulates so onEveryTenMinutes below can
-- flush a trailing update that never crossed the time gate on its own.
local function shouldBroadcast(killsDelta)
    local throttle = BroadcastThrottle
    local now = os.time()
    throttle.pendingKills = (throttle.pendingKills or 0) + (killsDelta or 0)
    if now - (throttle.lastBroadcast or 0) >= 5 then
        throttle.lastBroadcast = now
        throttle.pendingKills = 0
        return true
    end
    return false
end

local function markContributor(player)
    local data = TsT.ProgressionManager.ensurePlayerData(player)
    if data.stage ~= "advanced" then return end
    local state = ensureEventData()
    if not state or not state.currentEventId then return end
    data.eventContrib = data.eventContrib or {}
    if data.eventContrib[state.currentEventId] ~= state.cycleId then
        data.eventContrib[state.currentEventId] = state.cycleId
        state.contributorCount = (state.contributorCount or 0) + 1
        TsT.ProgressionManager.savePlayerData(player)
        -- The contributor list this cycle just changed, so any cached
        -- summary is stale as of right now.
        invalidateContributorSummaryCache()
        return true
    end
    return false
end

-- A NEW contributor used to trigger syncEventToOnlinePathPlayers() (a full
-- EventSync broadcast, not the small kills-only delta above) immediately and
-- unconditionally, every single time. At the start of a fresh cycle, with a
-- horde of players all landing their first kill within the same few seconds,
-- that is a full broadcast per new contributor - up to N of them back to
-- back for an N-player server. Coalesced the same way kill progress already
-- is: at most one such broadcast per 5 seconds, with onEveryTenMinutes
-- flushing anything still pending.
local ContributorSyncThrottle = { lastSync = 0, dirty = false }

local function markContributorSyncDirty()
    if not syncEventToOnlinePathPlayers then return end
    ContributorSyncThrottle.dirty = true
    local now = os.time()
    if now - (ContributorSyncThrottle.lastSync or 0) < 5 then return end
    ContributorSyncThrottle.lastSync = now
    ContributorSyncThrottle.dirty = false
    syncEventToOnlinePathPlayers()
end

-- Every advanced player feeds the same single community event.
function TsT.EventManager.contribuirKills(player, quantidade)
    local data = TsT.ProgressionManager.ensurePlayerData(player)
    if data.stage ~= "advanced" then return end
    quantidade = quantidade or 1

    local eventDef = TsT.EventManager.getEventDef()
    if not eventDef or (eventDef.type ~= "KILL" and eventDef.type ~= "MIXED") then return end
    local goalKills = eventDef.goal and eventDef.goal.kills or 0
    if goalKills <= 0 then return end

    local state = ensureEventData()
    -- An already-capped goal is skipped outright so a horde fight does not
    -- re-walk finished work on every single kill.
    if not state or state.completed or (state.progress.kills or 0) >= goalKills then return end

    local newTotal = math.min(goalKills, (state.progress.kills or 0) + quantidade)
    state.progress.kills = newTotal
    local newContributor = markContributor(player)
    if newContributor then
        markContributorSyncDirty()
    end
    if shouldBroadcast(quantidade) then
        broadcastEventProgress("kills", newTotal)
    end
    -- Only worth checking once the kill goal is actually met.
    if newTotal >= goalKills then
        TsT.EventManager.verificarConclusao(state, eventDef)
    end
end

function TsT.EventManager.depositarItens(player, depositos)
    local data = TsT.ProgressionManager.ensurePlayerData(player)
    if data.stage ~= "advanced" then
        sendServerCommand(player, "TsT", "EventError", { msg = "Eventos liberam apos o trajeto de Sobrevivente." })
        return
    end

    local state = ensureEventData()
    local eventDef = TsT.EventManager.getEventDef()
    if not state or not eventDef then return end
    if state.completed then
        sendServerCommand(player, "TsT", "EventError", { msg = "Evento ja concluido." })
        return
    end
    if eventDef.type ~= "LOOT" and eventDef.type ~= "MIXED" then
        sendServerCommand(player, "TsT", "EventError", { msg = "Este evento nao requer itens." })
        return
    end

    local inv = player:getInventory()
    local deposited = {}
    for _, dep in ipairs(depositos or {}) do
        local available = TsT.getItemCount(inv, dep.name)
        local qty = math.min(dep.count or 0, available)
        if qty > 0 then
            local items = TsT.getAllItemsOfType(inv, dep.name, qty)
            for _, obj in ipairs(items) do
                local container = obj:getContainer()
                if container then
                    container:Remove(obj)
                    sendRemoveItemFromContainer(container, obj)
                else
                    inv:Remove(obj)
                    sendRemoveItemFromContainer(inv, obj)
                end
            end
            state.progress.items[dep.name] = (state.progress.items[dep.name] or 0) + #items
            table.insert(deposited, { name = dep.name, count = #items })
        end
    end

    if #deposited == 0 then
        sendServerCommand(player, "TsT", "EventError", { msg = "Voce nao tem os itens do evento." })
        return
    end

    local newContributor = markContributor(player)
    -- The depositor gets their own confirmation unconditionally (not
    -- throttled - it is the direct response to their own click), but the
    -- broadcast to everyone ELSE watching the event tab goes through the
    -- same time-based limiter as kill progress: unthrottled here would let a
    -- LOOT event that just opened, with several players all dumping their
    -- inventory within the same few seconds, fire one full broadcast per
    -- deposit instead of coalescing them.
    sendServerCommand(player, "TsT", "EventDepositOk", { depositados = deposited, progress = state.progress })
    if shouldBroadcast(0) then
        broadcastEventProgress("items", state.progress.items)
    end
    if newContributor then
        markContributorSyncDirty()
    end
    TsT.EventManager.verificarConclusao(state, eventDef)
end

local function giveBonusItems(player, bonusItems)
    local inv = player:getInventory()
    local square = player:getCurrentSquare()
    for _, bi in ipairs(bonusItems or {}) do
        for _ = 1, (bi.count or 1) do
            local ok, item = pcall(function() return inv:AddItem(bi.type) end)
            if ok and item and sendAddItemToContainer then
                sendAddItemToContainer(inv, item)
            elseif square then
                pcall(function()
                    square:AddWorldInventoryItem(bi.type, ZombRandFloat(0.1, 0.9), ZombRandFloat(0.1, 0.9), 0, true)
                end)
            end
        end
    end
end

local function buildPendingRewardKey(eventId, cycleId)
    return tostring(eventId or "?") .. ":" .. tostring(cycleId or 0)
end

local function buildRewardPayload(eventDef, cycleId)
    return {
        rewardKey = buildPendingRewardKey(eventDef.id, cycleId),
        eventId = eventDef.id,
        cycleId = cycleId,
        title = eventDef.title,
        fameDelta = eventDef.rewards.fame or 0,
        moneyDelta = eventDef.rewards.money or 0,
        bonusItems = getSandboxBonusItems(),
        cooldownH = getSandboxCooldownSeconds() / 3600,
    }
end

local function queuePendingRewardForData(data, reward)
    if type(data) ~= "table" or type(reward) ~= "table" then return false end
    data.pendingEventRewards = data.pendingEventRewards or {}
    local rewardKey = reward.rewardKey or buildPendingRewardKey(reward.eventId, reward.cycleId)
    reward.rewardKey = rewardKey
    if data.pendingEventRewards[rewardKey] then return false end
    data.pendingEventRewards[rewardKey] = cloneTable(reward)
    return true
end

local function queuePendingRewardForSnapshot(snapshot, reward)
    if type(snapshot) ~= "table" or snapshot.schema ~= TsT.SCHEMA_ID then return false end
    if not queuePendingRewardForData(snapshot, reward) then return false end
    TsT.ProgressionManager.saveSnapshotForStoreEntry(snapshot)
    return true
end

local function findPendingReward(data)
    if type(data) ~= "table" then return nil, nil end
    for rewardKey, reward in pairs(data.pendingEventRewards or {}) do
        if type(reward) == "table" then
            return rewardKey, reward
        end
    end
    return nil, nil
end

local function deliverRewardToPlayer(player, data, reward)
    if not player or type(data) ~= "table" or type(reward) ~= "table" then return false end
    -- Event fame lands on the claimer's FOCUS specialization (the event itself
    -- belongs to no specialization any more); tampinhas go to the global wallet.
    local focusPath = TsT.getFocusPath(data)
    local pathData = TsT.getAdvancedData(data, focusPath)
    if pathData then
        pathData.fame = (pathData.fame or 0) + (reward.fameDelta or 0)
    end
    data.money = TsT.getMoney(data) + (reward.moneyDelta or 0)
    reward.pathId = focusPath
    giveBonusItems(player, reward.bonusItems)
    data.eventContrib = data.eventContrib or {}
    if reward.eventId then
        data.eventContrib[reward.eventId] = nil
    end
    data.pendingEventRewards = data.pendingEventRewards or {}
    data.pendingEventRewards[reward.rewardKey or buildPendingRewardKey(reward.eventId, reward.cycleId)] = nil
    TsT.ProgressionManager.addRecentHistoryEntry(player, {
        kind = "event",
        title = reward.title or reward.eventId or "Evento",
        pathId = reward.pathId,
        timestamp = TsT.getTimestamp(),
        rewardText = table.concat((function()
            local parts = {}
            if (reward.moneyDelta or 0) > 0 then table.insert(parts, tostring(reward.moneyDelta) .. " tamp.") end
            if (reward.fameDelta or 0) > 0 then table.insert(parts, tostring(reward.fameDelta) .. " fama") end
            if reward.bonusItems and #reward.bonusItems > 0 then table.insert(parts, tostring(#reward.bonusItems) .. " bonus") end
            return parts
        end)(), " | "),
    }, true)
    sendServerCommand(player, "TsT", "EventCompleted", {
        eventId = reward.eventId,
        pathId = reward.pathId,
        title = reward.title,
        fameDelta = reward.fameDelta or 0,
        moneyDelta = reward.moneyDelta or 0,
        novaFama = TsT.getPathFame(data, reward.pathId),
        novoMoney = TsT.getMoney(data),
        bonusItems = reward.bonusItems or {},
        cooldownH = reward.cooldownH or 0,
        recentHistory = data.recentHistory or {},
    })
    return true
end

function TsT.EventManager.deliverPendingRewards(player)
    if not player then return 0 end
    local data = TsT.ProgressionManager.ensurePlayerData(player)
    local pending = data.pendingEventRewards or {}
    local delivered = 0
    for rewardKey, reward in pairs(cloneTable(pending)) do
        reward.rewardKey = reward.rewardKey or rewardKey
        if deliverRewardToPlayer(player, data, reward) then
            delivered = delivered + 1
        end
    end
    if delivered > 0 then
        TsT.ProgressionManager.savePlayerData(player)
    end
    return delivered
end

function TsT.EventManager.claimEventReward(player)
    if not player then return false, "Jogador invalido." end
    local data = TsT.ProgressionManager.ensurePlayerData(player)
    if data.stage ~= "advanced" then
        return false, "Recompensa de evento libera apos o trajeto de Sobrevivente."
    end

    local state = ensureEventData()
    local eventDef = TsT.EventManager.getEventDef()
    if not state or not eventDef then return false, "Evento nao encontrado." end

    local rewardKey = buildPendingRewardKey(eventDef.id, state.cycleId)
    data.pendingEventRewards = data.pendingEventRewards or {}
    local reward = data.pendingEventRewards[rewardKey]
    if not reward then
        local oldRewardKey, oldReward = findPendingReward(data)
        if oldReward then
            rewardKey = oldRewardKey
            reward = oldReward
        end
    end
    if not reward and state.completed and (data.eventContrib or {})[eventDef.id] == state.cycleId then
        reward = buildRewardPayload(eventDef, state.cycleId)
        queuePendingRewardForData(data, reward)
    end
    if not reward then
        return false, "Nao ha recompensa pendente para este jogador neste evento."
    end

    reward.rewardKey = reward.rewardKey or rewardKey
    if not deliverRewardToPlayer(player, data, reward) then
        return false, "Falha ao entregar recompensa."
    end
    TsT.ProgressionManager.savePlayerData(player)
    TsT.EventManager.syncEvento(player)
    return true, "ok"
end

-- state/eventDef are optional: callers that already resolved them (notably
-- contribuirKills, which runs on every single zombie kill) pass them in to
-- avoid a second getEventDef scan per kill.
function TsT.EventManager.verificarConclusao(state, eventDef)
    state = state or ensureEventData()
    eventDef = eventDef or TsT.EventManager.getEventDef()
    if not state or not eventDef or state.completed then return end

    local complete = true
    if eventDef.goal.kills and (state.progress.kills or 0) < eventDef.goal.kills then
        complete = false
    end
    if complete and eventDef.goal.items then
        for _, req in ipairs(eventDef.goal.items) do
            if (state.progress.items[req.name] or 0) < req.count then
                complete = false
                break
            end
        end
    end
    if not complete then return end

    local now = TsT.getTimestamp()
    state.completed = true
    state.completedAt = now
    state.nextResetAt = now + getSandboxCooldownSeconds()

    local reward = buildRewardPayload(eventDef, state.cycleId)

    local store = TsT.ProgressionManager.getPlayerStore and TsT.ProgressionManager.getPlayerStore() or nil
    if store then
        local queued = {}
        for storeKey, snapshot in pairs(store) do
            if type(snapshot) == "table" and snapshot.schema == TsT.SCHEMA_ID then
                local identityKey = snapshot.steamId and ("steam:" .. tostring(snapshot.steamId))
                    or (snapshot.usernameLower and ("user:" .. tostring(snapshot.usernameLower)))
                    or tostring(storeKey)
                if not queued[identityKey] then
                    queued[identityKey] = true
                    local authoritative = snapshot
                    local steamKey = snapshot.steamId and ("steam:" .. tostring(snapshot.steamId)) or nil
                    if steamKey and type(store[steamKey]) == "table" and store[steamKey].schema == TsT.SCHEMA_ID then
                        authoritative = store[steamKey]
                    end
                    -- Anyone who contributed earns the reward, regardless of
                    -- which specialization they focus.
                    local contrib = authoritative.eventContrib or nil
                    if contrib and contrib[eventDef.id] == state.cycleId then
                        queuePendingRewardForSnapshot(authoritative, reward)
                    end
                end
            end
        end
    end

    local players = getOnlinePlayers()
    if not players then return end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then
            local data = TsT.ProgressionManager.ensurePlayerData(p)
            local contrib = data.eventContrib or {}
            if contrib[eventDef.id] == state.cycleId then
                queuePendingRewardForData(data, reward)
                TsT.EventManager.deliverPendingRewards(p)
            end
        end
    end
    syncEventToOnlinePathPlayers()
end

-- One community event server-wide, so one payload.
function TsT.EventManager.syncEvento(player)
    local data = TsT.ProgressionManager.ensurePlayerData(player)
    if data.stage ~= "advanced" then return end

    local state = ensureEventData()
    local eventDef = TsT.EventManager.getEventDef()
    if not state or not eventDef then return end

    local cooldownRestante = 0
    if state.completed and state.nextResetAt then
        cooldownRestante = math.max(0, state.nextResetAt - TsT.getTimestamp())
    end
    local contributedThisCycle = (data.eventContrib or {})[eventDef.id] == state.cycleId
    local hasPendingReward = findPendingReward(data) ~= nil
    local canClaimCompletedReward = state.completed and contributedThisCycle

    -- The count is deliberately NOT state.contributorCount (a separate tally
    -- incremented in markContributor). That counter can legitimately drift
    -- ahead of what a whole-player-store scan actually finds - most likely
    -- from the Steam ID resolution TsT_FactionManager.lua already treats as
    -- unreliable (getSteamID() is re-queried, uncached, on every identity
    -- lookup, and can flip a player's store key between calls) - which is
    -- what produced a "Contribuidores: 7" label over a 2-name list here.
    -- Deriving the count from the SAME list being displayed guarantees they
    -- can never visibly disagree again, regardless of that underlying cause.
    local contributors = buildContributorSummary(eventDef.id, state.cycleId)

    sendServerCommand(player, "TsT", "EventSync", {
        eventDef = {
            id = eventDef.id,
            type = eventDef.type,
            title = eventDef.title,
            description = eventDef.description,
            goal = eventDef.goal,
            rewards = {
                money = eventDef.rewards and eventDef.rewards.money or 0,
                fame = eventDef.rewards and eventDef.rewards.fame or 0,
                bonusItems = getSandboxBonusItems(),
            },
        },
        poolIndex = state.eventIndex,
        poolSize = eventPoolSize(),
        progress = state.progress,
        remaining = buildEventRemaining(eventDef.goal, state.progress),
        completed = state.completed,
        contributorCount = #contributors,
        contributors = contributors,
        hasContributed = contributedThisCycle,
        hasPendingReward = hasPendingReward or canClaimCompletedReward,
        cooldownRestante = cooldownRestante,
        cooldownTotal = getSandboxCooldownSeconds(),
    })
end

-- Closes the current cycle and starts a new one:
--   advance == nil/true  -> next event in the pool (normal rotation)
--   advance == false     -> re-roll the SAME event (admin "reset progress")
--   advance == <number>  -> jump to that pool index (admin "set active")
function TsT.EventManager.resetarEvento(advance)
    local data = getEventData()
    local old = data[GLOBAL_EVENT_KEY]
    local nextIndex = tonumber(old and old.eventIndex) or 1
    if type(advance) == "number" then
        nextIndex = advance
    elseif advance ~= false then
        nextIndex = nextIndex + 1
    end

    local eventDef, index = eventDefForIndex(nextIndex)
    if not eventDef then return end

    data[GLOBAL_EVENT_KEY] = {
        schema = TsT.SCHEMA_ID,
        eventIndex = index,
        currentEventId = eventDef.id,
        progress = { kills = 0, items = {} },
        completed = false,
        completedAt = nil,
        nextResetAt = nil,
        contributorCount = 0,
        cycleId = old and ((old.cycleId or 0) + 1) or 1,
    }
    BroadcastThrottle.lastBroadcast = 0
    BroadcastThrottle.pendingKills = 0
end

syncEventToOnlinePathPlayers = function()
    local players = getOnlinePlayers()
    if not players then return end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then
            local data = TsT.ProgressionManager.ensurePlayerData(p)
            if data.stage == "advanced" then
                TsT.EventManager.syncEvento(p)
            end
        end
    end
end

-- Exported so admin-driven event changes (add/remove/set active/edit reward,
-- see TsT_AdminManager.lua) can push the new state to players right away.
function TsT.EventManager.syncEventToOnlinePlayers()
    syncEventToOnlinePathPlayers()
end

-- Called after an admin removes an event from the pool. If the removed one was
-- the running event, the state is still anchored to its id and contributions
-- would stop matching, so start a fresh cycle on the next event instead.
function TsT.EventManager.ensureRunningEventValid()
    local data = getEventData()
    local state = data[GLOBAL_EVENT_KEY]
    if not state or not state.currentEventId then return false end
    for _, def in ipairs(TsT.EventDefinitions) do
        if def.id == state.currentEventId then return false end
    end
    TsT.EventManager.resetarEvento(true)
    return true
end

-- Drives the rotation: once a completed event's cooldown expires, the next
-- event in the pool takes over.
local function onEveryTenMinutes()
    local data = getEventData()
    local now = TsT.getTimestamp()
    local state = data[GLOBAL_EVENT_KEY]
    if state and state.schema == TsT.SCHEMA_ID and state.completed
        and state.nextResetAt and now >= state.nextResetAt then
        TsT.EventManager.resetarEvento(true)
        syncEventToOnlinePathPlayers()
        state = data[GLOBAL_EVENT_KEY]
    end
    if state and BroadcastThrottle.pendingKills > 0 then
        broadcastEventProgress("kills", state.progress.kills or 0)
        BroadcastThrottle.pendingKills = 0
    end
    -- Flushes a trailing "new contributor" full sync that markContributorSyncDirty
    -- throttled but never got a follow-up trigger to actually send.
    if ContributorSyncThrottle.dirty then
        ContributorSyncThrottle.dirty = false
        ContributorSyncThrottle.lastSync = os.time()
        syncEventToOnlinePathPlayers()
    end
end

addEventHandler("EveryTenMinutes", onEveryTenMinutes)

print("[TsT] TsT_EventManager.lua reform carregado.")
