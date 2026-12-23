-- Kombis Apocalypse HELL e Risperidona: garante a protecao da frente.
--
-- No mod original quem instala o quebra-mato e o cliente do primeiro jogador que ve o veiculo, uma
-- unica vez, e a blindagem do para-brisa nunca vem instalada. Aqui o servidor coloca as duas.
-- O encaixe do quebra-mato tambem aceita os para-choques comuns; se um deles estiver no lugar, e trocado.
--
-- Cada peca e dada uma so vez por veiculo (marca no modData da peca): quem desmontar ou perder a
-- protecao nao ganha outra de graca. Os veiculos que ja estao no mapa recebem ao serem carregados.

require "63Type2Van_server"

if not VAN63 or not VAN63.Init or VAN63.refzFrente then return end
VAN63.refzFrente = true

local SCRIPTS = {
    ["Base.63Type2VanApocalypseHell"] = true,
    ["Base.63Type2VanApocalypseRisperidona"] = true,
}

local MARCA = "REFZ_protecaoFrente2"

local function garantir(vehicle, part, itemType)
    if isClient() or not vehicle or not part then return end
    local script = vehicle:getScript()
    if not script or not SCRIPTS[script:getFullName()] then return end

    local modData = part:getModData()
    if modData[MARCA] then return end

    local atual = part:getInventoryItem()
    if not atual or atual:getFullType() ~= itemType then
        local item = instanceItem(itemType)
        if not item then return end
        part:setInventoryItem(item)
        part:setCondition(100)
        vehicle:transmitPartItem(part)
        vehicle:transmitPartCondition(part)
    end

    modData[MARCA] = true
    vehicle:transmitPartModData(part)
    -- Mesma marca do damnlib, para o cliente nao instalar um segundo quebra-mato quando este sair.
    DAMN:setVehicleModData(vehicle, { ["defaultPartSet_" .. part:getId()] = "true" })
end

local function envolver(nome, itemType)
    local original = VAN63.Init[nome]
    if type(original) ~= "function" then
        print("[REFZ_VeiculosExclusivos] VAN63.Init." .. nome .. " nao existe mais: protecao da frente nao aplicada")
        return
    end
    VAN63.Init[nome] = function(vehicle, part)
        garantir(vehicle, part, itemType)
        return original(vehicle, part)
    end
end

envolver("FrontBumperA", "Base.63Type2VanBullbarFrontA")
envolver("WindshieldArmor", "Base.63Type2VanWindshieldArmor")
