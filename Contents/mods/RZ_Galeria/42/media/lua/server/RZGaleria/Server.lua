--[[ RZ_Galeria - servidor (etapa 2) ------------------------------------------------------------------------

    Quem manda e o SERVIDOR: autor, data, id e hash nunca vem do cliente.

    Onde a obra fica: ModData global "RZGaleria" (salvo com o mundo), em obras[id]. O ITEM guarda so
    o id (+ titulo e autor, para o nome e a dica), entao o desenho nao se perde se o item for
    pendurado, copiado ou passado pela rede, e o modData do item fica pequeno.

    Comandos (modulo "RZGaleria"):
      salvar  { itemId, w, h, pal, px, titulo }  tela em branco no inventario -> quadro pintado
      ver     { id }                             devolve a obra para a janela "Ver pintura"
      apagar  { id }                             admin: apaga o desenho (fica o registro)
    Respostas: salvo { id, titulo } · obra { ... } · apagada { id } · erro { motivo, cmd }

    Gancho para a etapa 3 (arquivo para o site):
      RZGaleria.Server.addListener(function(obra, player) ... end)   chamado a cada obra salva.
]]

if isClient() and not isServer() then return end

require "RZGaleria/Art"

RZGaleria = RZGaleria or {}
RZGaleria.Server = RZGaleria.Server or {}
local S = RZGaleria.Server
local A = RZGaleria.Art

S.MODULE = "RZGaleria"
S.STORE = "RZGaleria"
S.ITEM_BLANK = "RZGaleria.TelaEmBranco"
S.ITEM_PAINTED = "RZGaleria.QuadroPintado"
S.VIEW_COOLDOWN_MS = 300          -- anti-spam do "ver"
S.SAVE_COOLDOWN_MS = 2000         -- anti-spam do "salvar"

S.listeners = S.listeners or {}

function S.addListener(fn)
    S.listeners[#S.listeners + 1] = fn
end

-- Utilitarios -----------------------------------------------------------------------------------------

local function nowSeconds()
    if getTimestamp then
        local ok, v = pcall(getTimestamp)
        if ok and tonumber(v) then return math.floor(tonumber(v)) end
    end
    return os.time()
end

local function nowMs()
    if getTimestampMs then
        local ok, v = pcall(getTimestampMs)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return os.time() * 1000
end

local function usernameOf(player)
    local ok, name = pcall(function() return player:getUsername() end)
    if ok and name and name ~= "" then return tostring(name) end
    return "?"
end

function S.isAdmin(player)
    if not player or not player.isAccessLevel then return false end
    local ok, v = pcall(function() return player:isAccessLevel("Admin") or player:isAccessLevel("Moderator") end)
    return ok and v and true or false
end

local function maxPorDia()
    local sv = SandboxVars and SandboxVars.RZGaleria
    local n = sv and tonumber(sv.MaxPorDia)
    if n == nil then return 5 end
    return math.floor(n)
end

function S.store()
    local data = ModData.getOrCreate(S.STORE)
    data.seq = tonumber(data.seq) or 0
    data.obras = type(data.obras) == "table" and data.obras or {}
    data.dia = type(data.dia) == "table" and data.dia or {}
    return data
end

local function reply(player, cmd, args)
    sendServerCommand(player, S.MODULE, cmd, args or {})
end

local function fail(player, cmd, motivo)
    reply(player, "erro", { cmd = cmd, motivo = motivo })
    return false
end

local function findItem(player, itemId)
    itemId = tonumber(itemId)
    if not player or not itemId then return nil end
    local inv = player:getInventory()
    if not inv then return nil end
    local item
    if inv.getItemWithIDRecursiv then item = inv:getItemWithIDRecursiv(itemId) end
    if not item and inv.getItemWithID then item = inv:getItemWithID(itemId) end
    return item
end

local function syncItem(player, item)
    if not isServer() or not item then return end
    if syncItemFields then pcall(function() syncItemFields(player, item) end) end
    if item.syncItemFields then pcall(function() item:syncItemFields() end) end
end

-- Limite por dia real (UTC) ----------------------------------------------------------------------------

function S.countToday(store, username, now)
    local day = math.floor(now / 86400)
    local rec = store.dia[username]
    if type(rec) ~= "table" or rec.d ~= day then return 0, day end
    return tonumber(rec.n) or 0, day
end

-- Comandos -------------------------------------------------------------------------------------------

local lastSave, lastView = {}, {}

function S.salvar(player, args)
    local username = usernameOf(player)
    local t = nowMs()
    if lastSave[username] and t - lastSave[username] < S.SAVE_COOLDOWN_MS then return fail(player, "salvar", "ocupado") end
    lastSave[username] = t

    args = type(args) == "table" and args or {}
    local item = findItem(player, args.itemId)
    if not item or item:getFullType() ~= S.ITEM_BLANK then return fail(player, "salvar", "item") end

    local valid, err = A.validate(args)
    if not valid then return fail(player, "salvar", err) end
    local blank = true
    for i = 1, #valid.pixels do
        if valid.pixels[i] ~= A.CANVAS then blank = false break end
    end
    if blank then return fail(player, "salvar", "vazio") end

    local store = S.store()
    local now = nowSeconds()
    local limit = maxPorDia()
    local count, day = S.countToday(store, username, now)
    if limit > 0 and count >= limit and not S.isAdmin(player) then return fail(player, "salvar", "limite") end

    local container = item:getContainer()
    if not container then return fail(player, "salvar", "item") end

    store.seq = store.seq + 1
    local id = "srv-" .. tostring(now) .. "-" .. tostring(store.seq)
    local obra = {
        v = A.VERSION, id = id, w = valid.w, h = valid.h, pal = valid.pal, px = valid.px,
        titulo = valid.titulo, autor = username, data = now, hash = valid.hash,
    }

    -- troca o item no MESMO recipiente: cria o quadro primeiro (se falhar, a tela fica com o jogador)
    local painted = container:AddItem(S.ITEM_PAINTED)
    if not painted then return fail(player, "salvar", "item") end
    local removed = pcall(function() container:Remove(item) end)
    if not removed then
        pcall(function() container:Remove(painted) end)
        return fail(player, "salvar", "item")
    end
    if isServer() and sendRemoveItemFromContainer then
        pcall(function() sendRemoveItemFromContainer(container, item) end)
    end
    local md = painted:getModData()
    md.rzArtId = id
    md.rzTitulo = obra.titulo
    md.rzAutor = username
    if obra.titulo ~= "" and painted.setName then
        painted:setName(obra.titulo)
        if painted.setCustomName then painted:setCustomName(true) end
    end
    if isServer() and sendAddItemToContainer then
        pcall(function() sendAddItemToContainer(container, painted) end)
    end
    syncItem(player, painted)

    store.obras[id] = obra
    store.dia[username] = { d = day, n = count + 1 }

    print("[RZ_Galeria] obra " .. id .. " por " .. username .. " (" .. #obra.px .. " bytes) titulo=" .. obra.titulo)
    for i = 1, #S.listeners do
        local ok, e = pcall(S.listeners[i], obra, player)
        if not ok then print("[RZ_Galeria] listener falhou: " .. tostring(e)) end
    end

    reply(player, "salvo", { id = id, titulo = obra.titulo, itemId = painted:getID() })
    return true
end

function S.ver(player, args)
    local username = usernameOf(player)
    local t = nowMs()
    if lastView[username] and t - lastView[username] < S.VIEW_COOLDOWN_MS then return fail(player, "ver", "ocupado") end
    lastView[username] = t

    local id = type(args) == "table" and tostring(args.id or "") or ""
    local obra = S.store().obras[id]
    if type(obra) ~= "table" then return fail(player, "ver", "nao_encontrada") end
    if obra.apagada then return fail(player, "ver", "apagada") end
    reply(player, "obra", {
        id = obra.id, w = obra.w, h = obra.h, pal = obra.pal, px = obra.px,
        titulo = obra.titulo, autor = obra.autor, data = obra.data,
    })
    return true
end

function S.apagar(player, args)
    if not S.isAdmin(player) then return fail(player, "apagar", "sem_permissao") end
    local id = type(args) == "table" and tostring(args.id or "") or ""
    local store = S.store()
    local obra = store.obras[id]
    if type(obra) ~= "table" then return fail(player, "apagar", "nao_encontrada") end
    store.obras[id] = {
        v = obra.v, id = obra.id, titulo = obra.titulo, autor = obra.autor, data = obra.data, hash = obra.hash,
        apagada = true, apagadaPor = usernameOf(player), apagadaEm = nowSeconds(),
    }
    print("[RZ_Galeria] obra " .. id .. " apagada por " .. usernameOf(player))
    reply(player, "apagada", { id = id })
    return true
end

local HANDLERS = { salvar = S.salvar, ver = S.ver, apagar = S.apagar }

function S.onClientCommand(module, command, player, args)
    if module ~= S.MODULE then return end
    local fn = HANDLERS[command]
    if not fn then return end
    local ok, err = pcall(fn, player, args)
    if not ok then
        print("[RZ_Galeria] erro no comando " .. tostring(command) .. ": " .. tostring(err))
        pcall(fail, player, command, "servidor")
    end
end

Events.OnClientCommand.Add(S.onClientCommand)
