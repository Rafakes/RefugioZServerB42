--[[ RZ_Galeria - entrada de teste da etapa 1 ---------------------------------------------------------------

    So aparece em modo debug (-debug) ou para admin:
      * clique direito no chao > "[DEBUG] RZ Galeria: pintar"
      * console Lua: RZGaleria.debugPaint()

    O "Salvar" guarda um RASCUNHO no modData do proprio personagem (sem servidor, sem item). Reabrir
    carrega o rascunho: e o teste "desenhar, salvar, reabrir e ver o mesmo desenho".
    Na etapa 2 isto da lugar ao item (tela em branco -> quadro pintado) e ao comando do servidor.
]]

require "RZGaleria/Art"
require "RZGaleria/PaintWindow"

local A = RZGaleria.Art

local DRAFT_KEY = "RZGaleria_Rascunho"

local function allowed()
    if isDebugEnabled and isDebugEnabled() then return true end
    local p = getPlayer()
    if not p then return false end
    local level = p.getAccessLevel and p:getAccessLevel() or nil
    return level ~= nil and level ~= "" and string.lower(tostring(level)) ~= "none"
end

local function loadDraft()
    local p = getPlayer()
    local d = p and p:getModData()[DRAFT_KEY]
    if type(d) ~= "table" then return nil end
    local valid = A.validate(d)       -- rascunho corrompido = tela em branco
    if not valid then return nil end
    return { w = valid.w, h = valid.h, pal = valid.pal, px = valid.pixels }, valid.titulo
end

local function saveDraft(valid)
    local p = getPlayer()
    if not p then return false end
    p:getModData()[DRAFT_KEY] = { v = A.VERSION, w = valid.w, h = valid.h, pal = valid.pal, px = valid.px,
                                   titulo = valid.titulo, hash = valid.hash }
    RZUI.Toast.show(getText("UI_RZGaleria_Debug_Salvo", tostring(#valid.px)), "good")
    return true
end

function RZGaleria.debugPaint()
    local art, titulo = loadDraft()
    return RZGaleriaPaintWindow.open({
        art = art,
        titulo = titulo,
        onSave = function(valid) return saveDraft(valid) end,
    })
end

local function onWorldMenu(playerNum, context, worldObjects, test)
    if test or not allowed() then return end
    context:addOption(getText("UI_RZGaleria_Debug_Menu"), nil, RZGaleria.debugPaint)
end

Events.OnFillWorldObjectContextMenu.Add(onWorldMenu)
