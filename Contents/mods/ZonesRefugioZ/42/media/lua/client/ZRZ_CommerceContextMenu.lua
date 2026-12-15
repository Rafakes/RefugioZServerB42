-- Zones Refugio Z - Comercio: opcoes no clique direito do chao.
--
--   Comercio >
--     Gerenciar "Nome"            (no seu ponto; staff em qualquer ponto)
--     Alugar este lote ($X)       (lote vago do admin)
--     Loja de Fulano              (ponto de outro jogador; so informa)
--     Montar ponto comercial      (abre a ferramenta de clamar)
--     Gerenciador do Comercio
--     Admin: Zonas e lotes        (staff)

if isServer() and not isClient() then return end

require "ISUI/ISWorldObjectContextMenu"
require "ZRZ_CommerceClient"
require "ZRZ_CommerceClaimTool"
require "ZRZ_CommerceManager"

local ZRZ = ZonesRefugioZ
if ZRZ._commerceContextMenuLoaded then return end
ZRZ._commerceContextMenuLoaded = true

local C = ZRZ.Commerce
local Client = C.Client
local Tool = C.ClaimTool
local M = C.Manager
local tr = Client.tr

local function clickedSquare(playerObj, worldobjects)
    for _, obj in ipairs(worldobjects or {}) do
        local ok, square = pcall(function() return obj:getSquare() end)
        if ok and square then return square end
    end
    return playerObj and playerObj:getSquare() or nil
end

local function onRent(stall)
    local settings = C.settings()
    local cost = (stall.rentPrice or settings.claimCost) + settings.prepaidDaysOnClaim * C.upkeepPerDay(stall.rect, settings)
    Tool.confirm(tr("UI_ZRZ_Commerce_RentConfirm", "Alugar o lote \"%1\" por $%2?\nInclui %3 dia(s) de manutencao.",
        tostring(stall.name), tostring(cost), tostring(settings.prepaidDaysOnClaim)), function()
        Client.send("rentLot", { stallId = stall.id, name = "", kind = stall.kind })
    end)
end

local function addDisabled(menu, text)
    local option = menu:addOption(text, nil, nil)
    option.notAvailable = true
    return option
end

local function onFill(playerNum, context, worldobjects, test)
    if test then return end
    if not Client.isSynchronized() then return end
    local snap = Client.getSnapshot()
    if not snap.enabled then return end
    local playerObj = getSpecificPlayer(playerNum)
    local square = clickedSquare(playerObj, worldobjects)
    if not playerObj or not square then return end

    local staff = Client.isStaff()
    local settings = C.settings()
    local stall = Client.stallAt(square:getX(), square:getY(), square:getZ())
    local root = context:addOption(tr("UI_ZRZ_Commerce_Menu", "Comercio"), worldobjects, nil)
    local menu = ISContextMenu:getNew(context)
    context:addSubMenu(root, menu)

    if stall then
        local mine = C.isOwner(stall, Client.username())
        local works = C.canWork(stall, Client.username())
        if mine or staff then
            menu:addOption(tr("UI_ZRZ_Commerce_MenuManage", "Gerenciar \"%1\"", tostring(stall.name)), stall.id, M.open)
        end
        -- Loja do ponto (Survivor Shop, janela Comercio Local), se ele estiver ativo.
        local shop = SurvivorShopLocalOverlay
        if stall.ownerUser and shop and shop.open then
            if works then
                menu:addOption(tr("UI_ZRZ_Commerce_MenuStock", "Abastecer a loja"), stall.id,
                    function(id) shop.open({ mode = "stock", stallId = id }) end)
            else
                menu:addOption(tr("UI_ZRZ_Commerce_MenuBrowse", "Ver vitrine de \"%1\"", tostring(stall.name)), stall.id,
                    function(id) shop.open({ mode = "shop", stallId = id }) end)
            end
        end
        if not stall.ownerUser then
            menu:addOption(tr("UI_ZRZ_Commerce_MenuRent", "Alugar este lote"), stall, onRent)
        elseif not works then
            addDisabled(menu, tr("UI_ZRZ_Commerce_MenuShopOf", "%1 de %2", tostring(stall.name),
                tostring(stall.ownerName or stall.ownerUser)))
        end
    elseif settings.allowPlayerClaims or staff then
        local option = menu:addOption(tr("UI_ZRZ_Commerce_MenuClaim", "Montar ponto comercial"), nil, Tool.open)
        if settings.onlyInsideZone and not Client.districtAt(square:getX(), square:getY(), square:getZ()) then
            local tip = ISWorldObjectContextMenu.addToolTip and ISWorldObjectContextMenu.addToolTip() or nil
            if tip then
                tip.description = tr("UI_ZRZ_Commerce_MenuClaimTip", "Pontos so dentro de uma Zona de Comercio (azul no mapa).")
                option.toolTip = tip
            end
        end
    end

    menu:addOption(tr("UI_ZRZ_Commerce_MenuManager", "Gerenciador do Comercio"), nil, M.open)
    if staff then
        menu:addOption(tr("UI_ZRZ_Commerce_MenuAdmin", "Admin: zonas e lotes"), nil, function() M.open(nil, "admin") end)
    end
end

Events.OnFillWorldObjectContextMenu.Add(onFill)
