-- REFZ09_FixKI5 :: DAMNMoldFix.lua
--
-- Bug reportado por jogador: moldagem em gesso de um para-choque plastico
-- (KI5/damnlib). No fim do processo a peca nova nunca aparece, e a peca
-- original devolvida no meio do caminho so aparece depois de relogar.
--
-- O processo tem 4 etapas encadeadas (damnlib
-- server/Crafting/DAMN_damnCraft.lua + scripts/damnCraft/recipes_damnCraft.txt):
--   1. MakePlasterMold        -> consome a peca original, cria "genericMold"
--                                e grava damnOriginalItemType no modData dele
--   2. RemoveOldPartFromMold  -> devolve a peca original, cria "genericNegativeMold"
--   3. PourPasteInMold        -> consome pasta + molde negativo, cria "genericFilledMold"
--   4. RemoveNewPartFromMold  -> consome o "genericFilledMold", devolve a peca NOVA
--
-- Duas causas distintas, as duas por falta de sync servidor -> cliente:
--
-- (A) OnCreate SO RODA NO SERVIDOR em MP.
--     ISHandcraftAction:perform() faz `if not isClient() then performRecipe() end`
--     e :complete() faz `if isServer() then performRecipe() end` — ou seja,
--     luaCallOnCreate() nunca roda no cliente quando ele esta conectado a um
--     servidor dedicado (ver media/lua/shared/Entity/TimedActions/ISHandcraftAction.lua).
--     Por isso `character:getInventory():AddItem(...)` dentro do OnCreate cria
--     o item so no lado do servidor: o cliente nao recebe pacote nenhum e a
--     peca so "aparece" quando ele reloga e o inventario e reenviado inteiro.
--     E o caso da peca original na etapa 2.
--
-- (B) O modData gravado no molde tambem nunca chegava no cliente.
--     Isso passava despercebido nas etapas 1->2->3 porque o molde fica o tempo
--     todo no inventario do jogador e o servidor le a propria copia. Mas o
--     "genericFilledMold" e ItemType=base:food / IsCookable=TRUE: o jogador
--     PRECISA por ele no fogao (MinutesToCook = 60) e tirar de volta. Nesse
--     ida e volta por um container do mundo a copia do cliente — que nunca
--     recebeu damnOriginalItemType — sobrescreve a do servidor. Na etapa 4 o
--     modData chega vazio, damnOriginalItemType e nil, e a peca nova nunca e
--     criada. O molde ja foi destruido pela receita nesse ponto, entao todo o
--     material de entrada se perde. Bate exatamente com o relato: "fiz o molde,
--     aqueci no fogao e na hora de tirar do molde nada apareceu".
--
-- Correcao aplicada aqui:
--   * toda peca devolvida ao jogador passa por giveItem(), que faz
--     sendAddItemToContainer() quando esta rodando no servidor (etapas 2 e 4);
--   * todo item criado tem name + modData sincronizados com syncItemFields()
--     logo apos serem gravados (etapas 1, 2 e 3) — mesmo padrao que a vanilla
--     usa em shared/Fishing/FishingRod.lua — assim a copia do cliente carrega o
--     damnOriginalItemType e sobrevive a ida e volta do fogao;
--   * a etapa 4 procura o damnOriginalItemType em TODOS os itens consumidos em
--     vez de assumir o indice 0 (a receita tambem declara a chave de fenda como
--     input), e ainda tem um fallback no modData do proprio jogador para nao
--     perder a peca caso o modData do molde volte vazio mesmo assim.
--
-- Este mod nao edita damnlib (respeita a licenca dele): so sobrescreve os
-- campos globais DAMN.OnCreate.*, que a receita resolve dinamicamente pelo
-- caminho "DAMN.OnCreate.X" toda vez que o craft completa.
--
-- O patch e aplicado no load e de novo em OnGameBoot (idempotente), pra nao
-- depender da ordem de carregamento dos mods no servidor.

local MOLD_KEY = "REFZ09_lastMoldPart"

-- Cria a peca no inventario do jogador e — se estamos no servidor — manda o
-- pacote pro cliente. Sem isso o item existe so no servidor ate o proximo relog.
local function giveItem(character, fullType, condition)
    if not character or not fullType then return nil end

    local inventory = character:getInventory()
    if not inventory then return nil end

    local item = instanceItem(fullType)
    if not item then
        print("[REFZ09_FixKI5] ERRO: instanceItem falhou para " .. tostring(fullType))
        return nil
    end

    if condition and item.setCondition then
        item:setCondition(condition)
    end

    inventory:AddItem(item)

    if isServer() and sendAddItemToContainer then
        sendAddItemToContainer(inventory, item)
    end

    return item
end

-- Empurra name + modData do item pro cliente (mesmo padrao da vanilla).
local function syncItem(item)
    if item and item.syncItemFields then
        pcall(function() item:syncItemFields() end)
    end
end

local function resolveCharacter(craftRecipeData, character)
    if character then return character end
    local ok, player = pcall(function() return craftRecipeData:getPlayer() end)
    return (ok and player) or nil
end

-- A receita das etapas 2 e 4 declara a chave de fenda como input tambem, entao
-- o indice 0 de getAllConsumedItems() nao e garantidamente o molde. Procura o
-- item que realmente carrega o modData da moldagem.
local function findMoldItem(craftRecipeData)
    local items = craftRecipeData:getAllConsumedItems()
    if not items or items:size() == 0 then return nil end

    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item and item:getModData().damnOriginalItemType then
            return item
        end
    end

    -- Nenhum item consumido tem o modData: devolve o primeiro so pro chamador
    -- conseguir logar o que veio.
    return items:get(0)
end

local function rememberMoldPart(character, damnOriginalItemType)
    if not character or not damnOriginalItemType then return end
    character:getModData()[MOLD_KEY] = damnOriginalItemType
end

local Fixed = {}

function Fixed.MakePlasterMold(craftRecipeData, character)
    character = resolveCharacter(craftRecipeData, character)

    local item = craftRecipeData:getAllConsumedItems():get(0)
    local result = craftRecipeData:getAllCreatedItems():get(0)
    if not item or not result then return end

    local originalItem = item:getFullType()
    local itemCond = item:getCondition()
    local text = getText(item:getDisplayName())

    result:setName(text .. " Plaster Mold")

    local modData = result:getModData()
    modData.damnOriginalItemType = originalItem
    modData.damnOriginalDisplayName = text
    modData.damnOriginalItemCond = itemCond

    rememberMoldPart(character, originalItem)
    syncItem(result)
end

function Fixed.RemoveOldPartFromMold(craftRecipeData, character)
    character = resolveCharacter(craftRecipeData, character)

    local item = findMoldItem(craftRecipeData)
    local result = craftRecipeData:getAllCreatedItems():get(0)
    if not item or not result then return end

    local modData = item:getModData()
    local damnOriginalItemType = modData.damnOriginalItemType
    local damnOriginalDisplayName = modData.damnOriginalDisplayName
    local damnOriginalItemCond = modData.damnOriginalItemCond

    if not damnOriginalItemType or not damnOriginalItemCond then
        print("[REFZ09_FixKI5] AVISO: RemoveOldPartFromMold sem damnOriginalItemType no molde ("
            .. tostring(item:getFullType()) .. ") — peca original nao devolvida")
        return
    end

    -- Devolve a peca original COM sync (era o AddItem cru que exigia relogar).
    giveItem(character, damnOriginalItemType, damnOriginalItemCond)

    result:setName(damnOriginalDisplayName .. " Negative Mold")

    local resultModData = result:getModData()
    resultModData.damnOriginalItemType = damnOriginalItemType
    resultModData.damnOriginalDisplayName = damnOriginalDisplayName

    rememberMoldPart(character, damnOriginalItemType)
    syncItem(result)
end

function Fixed.PourPasteInMold(craftRecipeData, character)
    character = resolveCharacter(craftRecipeData, character)

    local result = craftRecipeData:getAllCreatedItems():get(0)
    if not result then return end

    local item = findMoldItem(craftRecipeData)
    local modData = (item and item:getModData()) or {}
    local damnOriginalItemType = modData.damnOriginalItemType
    local damnOriginalDisplayName = modData.damnOriginalDisplayName

    if not damnOriginalDisplayName then
        if character then character:Say("What did i expect?") end
        damnOriginalDisplayName = "Failed mess"
    end

    result:setName(damnOriginalDisplayName .. " in Negative Filled Mold")

    local resultModData = result:getModData()
    resultModData.damnOriginalItemType = damnOriginalItemType
    resultModData.damnOriginalDisplayName = damnOriginalDisplayName

    rememberMoldPart(character, damnOriginalItemType)

    -- Sync obrigatorio aqui: este e o molde que vai pro fogao (base:food,
    -- IsCookable) e volta. Sem o modData na copia do cliente, a etapa 4 recebe
    -- o item zerado.
    syncItem(result)
end

function Fixed.RemoveNewPartFromMold(craftRecipeData, character)
    character = resolveCharacter(craftRecipeData, character)
    if not character then
        print("[REFZ09_FixKI5] ERRO: RemoveNewPartFromMold sem character — peca nova perdida")
        return
    end

    local item = findMoldItem(craftRecipeData)
    local damnOriginalItemType = item and item:getModData().damnOriginalItemType or nil

    if not damnOriginalItemType then
        -- O molde voltou do fogao sem modData: usa o ultimo tipo moldado por
        -- este jogador em vez de simplesmente engolir a peca.
        damnOriginalItemType = character:getModData()[MOLD_KEY]
        print("[REFZ09_FixKI5] AVISO: molde sem damnOriginalItemType em RemoveNewPartFromMold; fallback = "
            .. tostring(damnOriginalItemType))
    end

    if not damnOriginalItemType then
        print("[REFZ09_FixKI5] ERRO: RemoveNewPartFromMold nao conseguiu determinar a peca — nada criado")
        return
    end

    giveItem(character, damnOriginalItemType, ZombRandBetween(75, 90))
    character:getModData()[MOLD_KEY] = nil
end

local applied = false

local function applyPatches()
    if applied then return end
    if type(DAMN) ~= "table" or type(DAMN.OnCreate) ~= "table" then return end

    local patched = {}
    for name, fn in pairs(Fixed) do
        if type(DAMN.OnCreate[name]) == "function" then
            DAMN.OnCreate[name] = fn
            table.insert(patched, name)
        else
            print("[REFZ09_FixKI5] AVISO: DAMN.OnCreate." .. name
                .. " nao encontrado — damnlib pode ter atualizado, patch pulado")
        end
    end

    if #patched > 0 then
        applied = true
        table.sort(patched)
        print("[REFZ09_FixKI5] Patch de moldagem aplicado em: " .. table.concat(patched, ", "))
    end
end

applyPatches()
Events.OnGameBoot.Add(applyPatches)

-- Reforco contra ordem de carregamento: OnGameBoot deveria bastar (roda so
-- depois que TODOS os mods carregaram seus scripts Lua), mas ja observamos em
-- producao uma receita completando com DAMN.OnCreate.RemoveNewPartFromMold
-- ainda apontando pra funcao original do damnlib (crash "getInventory of
-- non-table: null" em DAMN_Items.lua:29, disparado por uma receita do mod
-- "Lifestyle: Hobbies" que reusa o mecanismo generico de molde). Em vez de
-- confiar so no timing do boot, reafirma o patch (idempotente, custo
-- desprezivel) toda vez que uma acao de handcraft esta prestes a rodar a
-- receita — assim nao importa se algum mod carrega antes ou depois do
-- damnlib nem em que ordem os eventos de boot disparam.
local ogHC_performRecipe = ISHandcraftAction.performRecipe
function ISHandcraftAction:performRecipe()
    applyPatches()
    ogHC_performRecipe(self)
end
