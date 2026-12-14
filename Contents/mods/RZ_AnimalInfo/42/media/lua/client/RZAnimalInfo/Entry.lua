--[[ RZAnimalInfo/Entry.lua -----------------------------------------------------------------------

    Entradas da ficha:
      - "Ficha do animal" no submenu do animal (clique direito no mundo) e no menu do animal
        carregado no inventario. Wrap de AnimalContextMenu.doMenu/doInventoryMenu (nao substitui).
    Rede (unico comando do mod, so com a ficha de uma FEMEA aberta):
      - RZAnimalInfo/cooldown: pede ao servidor os dias que faltam do intervalo apos o parto
        (lastPregnancyTime nao e sincronizado com o cliente). No maximo 1 pedido por animal a cada
        60 s; resposta so para quem pediu; resultado em cache (Snapshot.cooldownCache).
]]

require "ISUI/Animal/ISAnimalContextMenu"
require "RZAnimalInfo/Snapshot"
require "RZAnimalInfo/Window"

RZAnimalInfo = RZAnimalInfo or {}
local Snap = RZAnimalInfo.Snapshot

local MODULE = "RZAnimalInfo"
local COOLDOWN_TTL_MS = 60000
local lastAsk = {}     -- [animalID] = ms

function RZAnimalInfo.open(animal, player)
    return RZAnimalInfoWindow.open(animal, player or getPlayer())
end

-- Intervalo apos o parto -------------------------------------------------------------------------

local function localCooldown(animal)
    local ok, v = pcall(function() return animal:getData():getLastPregnancyPeriod() end)
    if not ok then return nil end
    return tonumber(v) or 0       -- nil do Java = sem intervalo
end

--- Chamada pela janela a cada releitura; so pede quando faz sentido e respeitando o TTL.
function RZAnimalInfo.maybeRequestCooldown(animal, s)
    if not s or not s.id or not s.female or s.pregnant then return end
    if not s.babyType or (s.eggsPerDay or 0) > 0 then return end
    local now = getTimestampMs()
    if lastAsk[s.id] and now - lastAsk[s.id] < COOLDOWN_TTL_MS then return end
    lastAsk[s.id] = now
    if not isClient() then
        -- single player / host local: o dado esta aqui mesmo
        Snap.cooldownCache[s.id] = { days = localCooldown(animal), at = now }
        return
    end
    if not s.onlineID then return end
    sendClientCommand(getPlayer(), MODULE, "cooldown", { onlineID = s.onlineID })
end

local function onServerCommand(module, command, args)
    if module ~= MODULE or command ~= "cooldown" or type(args) ~= "table" then return end
    if not args.animalID then return end
    Snap.cooldownCache[args.animalID] = { days = tonumber(args.days) or 0, at = getTimestampMs() }
    local w = RZAnimalInfoWindow.instances[args.animalID]
    if w then w:refresh(true) end
end
Events.OnServerCommand.Add(onServerCommand)

-- Menu de clique direito -------------------------------------------------------------------------

local ICON_PATH = "media/ui/RZUI/icons/paw_16.png"

local function addOption(menu, animal, playerObj)
    local opt = menu:addOption(getText("UI_RZAI_Menu"), animal, function(a) RZAnimalInfo.open(a, playerObj) end)
    local tex = getTexture(ICON_PATH)
    if tex then opt.iconTexture = tex end
    return opt
end

local function lastOptionIndex(context)
    return (context.numOptions or (#context.options + 1)) - 1
end

-- O vanilla cria uma opcao por animal com onHighlightParams = { animal } e um submenu.
local function findAnimalSubMenu(context, animal, firstIndex)
    for i = lastOptionIndex(context), firstIndex, -1 do
        local option = context.options[i]
        if option and option.subOption and option.onHighlightParams
                and option.onHighlightParams[1] == animal then
            return context:getSubMenu(option.subOption)
        end
    end
    return nil
end

if AnimalContextMenu and AnimalContextMenu.doMenu then
    local originalDoMenu = AnimalContextMenu.doMenu
    AnimalContextMenu.doMenu = function(player, context, animal, test, ...)
        local firstIndex = lastOptionIndex(context) + 1
        local result = originalDoMenu(player, context, animal, test, ...)
        if test then return result end
        local ok, err = pcall(function()
            local sub = findAnimalSubMenu(context, animal, firstIndex)
            addOption(sub or context, animal, getSpecificPlayer(player))
        end)
        if not ok then print("[RZ_AnimalInfo] doMenu: " .. tostring(err)) end
        return result
    end
end

if AnimalContextMenu and AnimalContextMenu.doInventoryMenu then
    local originalDoInventoryMenu = AnimalContextMenu.doInventoryMenu
    AnimalContextMenu.doInventoryMenu = function(player, context, animalInv, test, ...)
        local result = originalDoInventoryMenu(player, context, animalInv, test, ...)
        if test then return result end
        local ok, err = pcall(function()
            local animal = animalInv and animalInv:getAnimal()
            if animal then addOption(context, animal, getSpecificPlayer(player)) end
        end)
        if not ok then print("[RZ_AnimalInfo] doInventoryMenu: " .. tostring(err)) end
        return result
    end
end
