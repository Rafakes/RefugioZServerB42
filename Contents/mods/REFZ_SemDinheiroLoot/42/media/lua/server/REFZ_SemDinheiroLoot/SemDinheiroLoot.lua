-- REFZ_SemDinheiroLoot
-- Ajusta, por sandbox, quanto Money e MoneyBundle aparecem no loot gerado.
-- Cada opcao e a porcentagem do que o jogo geraria: 0 = nada, 25 = um quarto,
-- 100 = normal, 300 = o triplo (+200%).
--
-- O OnFillContainer (ItemPickerJava, 42.x) dispara com estes roomName:
--   "Zombie"      -> inventario do zumbi/corpo; dispara depois das bolsas dele
--   "Zombie Bag"  -> bolsa que o zumbi carrega   (ignorado: tratado em "Zombie")
--   "Container"   -> carteira/bolsa gerada DENTRO de outro container; dispara antes
--                    do container de fora        (ignorado: tratado no de fora)
--   qualquer outro (nome do comodo, "all", veiculo...) -> container do mundo
--
-- No respawn de loot (e no refill do ZonesRefugioZ) o container ja pode ter dinheiro
-- guardado por jogador quando o evento dispara. Mexer nele duplicaria ou apagaria
-- dinheiro de verdade, entao so conta o que nasceu agora: o OnCreate do item marca cada
-- unidade criada (nao roda ao carregar do save) e a marca vale so ate o proximo tick.

-- O loot e gerado no servidor (ou no singleplayer); o cliente so recebe.
if isClient() then return end

local OPCOES = {
    ["Base.Money"]       = { mundo = "DinheiroContainers", zumbi = "DinheiroZumbis" },
    ["Base.MoneyBundle"] = { mundo = "MacoContainers",     zumbi = "MacoZumbis" },
}

local PADRAO = {
    DinheiroContainers = 0,
    MacoContainers = 0,
    DinheiroZumbis = 100,
    MacoZumbis = 100,
}

local IGNORAR = {
    ["Zombie Bag"] = true,
    ["Container"] = true,
}

local FUNCAO_ONCREATE = "REFZ_SemDinheiroLoot_OnCreate"

local novos = {}
local temNovos = false
local onCreateAnterior = {}

function REFZ_SemDinheiroLoot_OnCreate(item)
    if not item then return end
    novos[item] = true
    temNovos = true
    -- Se outro mod ja usava o OnCreate deste item, continua funcionando.
    local anterior = onCreateAnterior[item:getFullType()]
    if anterior then anterior(item) end
end

local function acharFuncao(caminho)
    local alvo = _G
    for parte in string.gmatch(caminho, "[^%.]+") do
        if type(alvo) ~= "table" then return nil end
        alvo = alvo[parte]
    end
    return type(alvo) == "function" and alvo or nil
end

local function instalarOnCreate()
    for tipo in pairs(OPCOES) do
        local script = ScriptManager.instance:getItem(tipo)
        if script then
            local atual = script:getLuaCreate()
            if atual ~= FUNCAO_ONCREATE then
                onCreateAnterior[tipo] = atual and acharFuncao(atual) or nil
                script:setLuaCreate(FUNCAO_ONCREATE)
            end
        end
    end
end

local function porcentagem(opcao)
    local vars = SandboxVars and SandboxVars.REFZ_SemDinheiroLoot
    local valor = vars and tonumber(vars[opcao]) or PADRAO[opcao]
    return math.max(0, valor)
end

-- Quantas unidades uma unidade gerada vira. 250% = 2 sempre + 50% de chance da 3a.
local function sortearQuantidade(pct)
    local quantidade = math.floor(pct / 100)
    local resto = pct - quantidade * 100
    if resto > 0 and ZombRand(100) < resto then quantidade = quantidade + 1 end
    return quantidade
end

local function ehDeZumbi(roomName, container)
    if roomName == "Zombie" then return true end
    local tipo = container:getType()
    if tipo == "inventorymale" or tipo == "inventoryfemale" then return true end
    local pai = container:getParent()
    if pai and (instanceof(pai, "IsoDeadBody") or instanceof(pai, "IsoGameCharacter")) then
        return true
    end
    return false
end

local function ajustar(container, origem, profundidade)
    if not container or profundidade > 4 then return end
    local itens = container:getItems()
    -- Copia antes de mexer: remover/adicionar muda a lista.
    local gerados = {}
    for i = 0, itens:size() - 1 do
        local item = itens:get(i)
        if novos[item] and OPCOES[item:getFullType()] then
            gerados[#gerados + 1] = item
        elseif instanceof(item, "InventoryContainer") then
            ajustar(item:getItemContainer(), origem, profundidade + 1)
        end
    end
    for i = 1, #gerados do
        local item = gerados[i]
        local tipo = item:getFullType()
        local quantidade = sortearQuantidade(porcentagem(OPCOES[tipo][origem]))
        novos[item] = nil
        if quantidade == 0 then
            container:Remove(item)
        else
            for _ = 2, quantidade do
                local extra = container:AddItem(tipo)
                -- O extra ja e resultado do ajuste; nao pode ser ajustado de novo.
                if extra then novos[extra] = nil end
            end
        end
    end
end

local function aoPreencher(roomName, containerType, container)
    if not temNovos or not container or IGNORAR[roomName] then return end
    ajustar(container, ehDeZumbi(roomName, container) and "zumbi" or "mundo", 0)
end

local function aoTick()
    if temNovos then
        novos = {}
        temNovos = false
    end
end

instalarOnCreate()
Events.OnInitWorld.Add(instalarOnCreate)
Events.OnFillContainer.Add(aoPreencher)
Events.OnTick.Add(aoTick)
