--[[ RZ_Galeria - cliente (etapa 2) -------------------------------------------------------------------------

    Clique direito no item:
      Tela em Branco  > Pintar           abre a janela; Salvar manda "salvar" e espera o servidor
      Quadro Pintado  > Ver pintura      pede a obra ao servidor (cache por id) e abre a janela
      Quadro Pintado  > Apagar obra      so admin/moderador
]]

require "RZGaleria/Art"
require "RZGaleria/PaintWindow"
require "RZGaleria/ViewWindow"

RZGaleria = RZGaleria or {}
RZGaleria.Client = RZGaleria.Client or {}
local C = RZGaleria.Client

C.MODULE = "RZGaleria"
C.ITEM_BLANK = "RZGaleria.TelaEmBranco"
C.ITEM_PAINTED = "RZGaleria.QuadroPintado"
C.cache = C.cache or {}           -- id -> obra (ja decodificavel)

local function player()
    return getPlayer()
end

function C.isAdmin()
    local p = player()
    if not p or not p.isAccessLevel then return false end
    local ok, v = pcall(function() return p:isAccessLevel("Admin") or p:isAccessLevel("Moderator") end)
    return ok and v and true or false
end

--- Texto do motivo de erro do servidor. px_* viram um so texto.
function C.motivoText(motivo)
    motivo = tostring(motivo or "servidor")
    if string.sub(motivo, 1, 3) == "px_" then motivo = "px" end
    local key = "UI_RZGaleria_Motivo_" .. motivo
    local s = getText(key)
    if s == key then s = getText("UI_RZGaleria_Motivo_servidor") end
    return s
end

-- Acoes ------------------------------------------------------------------------------------------------

function C.paint(item)
    if not item then return end
    local itemId = item:getID()
    return RZGaleriaPaintWindow.open({
        onSave = function(valid, win)
            win.pendingItemId = itemId
            win:setBusy(true)         -- antes de enviar: no jogo solo a resposta pode chegar na hora
            sendClientCommand(player(), C.MODULE, "salvar", {
                itemId = itemId, w = valid.w, h = valid.h, pal = valid.pal, px = valid.px, titulo = valid.titulo,
            })
            return false          -- fica aberta ate o servidor responder
        end,
    })
end

function C.view(item)
    local id = item and item:getModData().rzArtId
    if not id then
        RZUI.Toast.show(C.motivoText("nao_encontrada"), "bad")
        return
    end
    local obra = C.cache[id]
    if obra then
        RZGaleriaViewWindow.open(obra)
        return
    end
    sendClientCommand(player(), C.MODULE, "ver", { id = id })
end

function C.delete(item)
    local id = item and item:getModData().rzArtId
    if id then sendClientCommand(player(), C.MODULE, "apagar", { id = id }) end
end

-- Menu de clique direito no inventario ---------------------------------------------------------------

local function firstItem(entry)
    if instanceof and instanceof(entry, "InventoryItem") then return entry end
    if type(entry) == "table" and entry.items then return entry.items[1] end
    return entry
end

function C.onInventoryMenu(playerNum, context, items)
    local blank, painted
    for _, entry in ipairs(items) do
        local it = firstItem(entry)
        if it and it.getFullType then
            local ft = it:getFullType()
            if ft == C.ITEM_BLANK and not blank then blank = it end
            if ft == C.ITEM_PAINTED and not painted then painted = it end
        end
    end
    if blank then
        context:addOption(getText("UI_RZGaleria_Menu_Pintar"), blank, C.paint)
    end
    if painted then
        context:addOption(getText("UI_RZGaleria_Menu_Ver"), painted, C.view)
        if C.isAdmin() then
            context:addOption(getText("UI_RZGaleria_Menu_Apagar"), painted, C.delete)
        end
    end
end

-- Respostas do servidor --------------------------------------------------------------------------------

function C.onServerCommand(module, command, args)
    if module ~= C.MODULE then return end
    args = args or {}

    if command == "salvo" then
        local win = RZGaleriaPaintWindow.instance
        if win then win:destroy() end
        local titulo = (args.titulo and args.titulo ~= "") and args.titulo or getText("UI_RZGaleria_SemTitulo")
        RZUI.Toast.show(getText("UI_RZGaleria_Pronto", titulo), "good")

    elseif command == "obra" then
        if args.id then C.cache[args.id] = args end
        if not RZGaleriaViewWindow.open(args) then
            RZUI.Toast.show(C.motivoText("px"), "bad")
        end

    elseif command == "apagada" then
        if args.id then C.cache[args.id] = nil end
        local view = RZGaleriaViewWindow.instance
        if view and view.obra and view.obra.id == args.id then view:close() end
        RZUI.Toast.show(getText("UI_RZGaleria_Apagada"), "good")

    elseif command == "erro" then
        if args.cmd == "salvar" and RZGaleriaPaintWindow.instance then
            RZGaleriaPaintWindow.instance:setBusy(false)
        end
        if args.cmd == "ver" and args.motivo == "ocupado" then return end
        RZUI.Toast.show(C.motivoText(args.motivo), "bad")
    end
end

Events.OnFillInventoryObjectContextMenu.Add(C.onInventoryMenu)
Events.OnServerCommand.Add(C.onServerCommand)
