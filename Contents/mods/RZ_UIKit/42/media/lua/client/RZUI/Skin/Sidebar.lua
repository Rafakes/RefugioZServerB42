--[[ RZUI/Skin/Sidebar.lua -----------------------------------------------------------------

    Icones da BARRA LATERAL do jogo (ISEquippedItem: saude, crafting, construcao, mobiliario,
    busca, zonas de animais, mapa, CLIENT, ADMIN, inventario, guerra) desenhados no estilo do kit.
    Opcao: skin_sidebar.

    O vanilla guarda as texturas em campos da instancia (heartIconOn, craftingIconOff...) e, a cada
    quadro, o prerender escolhe uma delas com setImage. Aqui, antes do prerender, os campos passam a
    apontar para as nossas texturas (media/ui/RZUI/sidebar/<largura>/<Nome>.png, geradas por
    gen_ui_sidebar.py, mesmas larguras e alturas do jogo). Nada mais muda: botoes, cliques, dicas,
    menus suspensos e ordem sao os do jogo.

    Extra visual: o botao do mapa mostra o estado "aberto" enquanto o mapa-mundi estiver na tela
    (o vanilla deixa sempre o desenho de fechado).

    Desligar a opcao (ou a skin cair por erro) devolve as texturas vanilla no quadro seguinte.
    Textura nossa ausente = aquele campo fica com a do jogo. Sem skin: depuracao, ARF, mao,
    botao de seguranca (PVP). LIMITES: nao visto no jogo.
]]

require "RZUI/Skin"
pcall(require, "ISUI/ISEquippedItem")

local S = RZUI.Skin
local SKIN = "sidebar"

S.define(SKIN, "UI_RZUI_Opt_skin_sidebar", "UI_RZUI_Opt_skin_sidebar_tip")

RZUI.Sidebar = RZUI.Sidebar or {}
local SB = RZUI.Sidebar

SB.DIR = "media/ui/RZUI/sidebar/"
SB.WIDTHS = { 48, 64, 80, 96, 128 }

-- campo da instancia -> arquivo (DADOS; nomes do ISEquippedItem:new do jogo)
SB.fields = {
    inventoryTextureOn = "Inventory_On",  inventoryTextureOff = "Inventory_Off",
    heartIconOn = "Heart_On",             heartIconOff = "Heart_Off",
    craftingIconOn = "Carpentry_On",      craftingIconOff = "Carpentry_Off",
    moveableIconBuildOn = "Build_On",     moveableIconBuildOff = "Build_Off",
    movableIconOn = "Furniture_On",       movableIconOff = "Furniture_Off",
    movableIconPickup = "Furniture_Pickup", movableIconPlace = "Furniture_Place",
    movableIconRotate = "Furniture_Rotate", movableIconScrap = "Furniture_Disassemble",
    moveableIconRepair = "Furniture_Repair",
    searchIconOn = "Search_On",           searchIconOff = "Search_Off",
    zoneIconOn = "AnimalZone_On",         zoneIconOff = "AnimalZone_Off",
    mapIconOn = "Map_On",                 mapIconOff = "Map_Off",
    clientIconOn = "Client_Icon_On",      clientIconOff = "Client_Icon_Off",
    adminIconOn = "Admin_Icon_On",        adminIconOff = "Admin_Icon_Off",
    warIconOn = "War_On",                 warIconOff = "War_Off",
}

--- Largura das nossas texturas que corresponde a da barra (a do icone vanilla da saude).
function SB.widthFor(self)
    local ref = self.heartIconOff
    local w = 48
    if ref then
        w = (ref.getWidthOrig and ref:getWidthOrig()) or (ref.getWidth and ref:getWidth()) or 48
    end
    local best, diff = 48, math.huge
    for _, cand in ipairs(SB.WIDTHS) do
        local d = math.abs(cand - w)
        if d < diff then best, diff = cand, d end
    end
    return best
end

local function ours(self)
    local cache = rawget(self, "_rzuiSidebarTex")
    if cache then return cache end
    cache = {}
    local dir = SB.DIR .. SB.widthFor(self) .. "/"
    for field, file in pairs(SB.fields) do
        local tex = getTexture(dir .. file .. ".png")
        if tex then cache[field] = tex end
    end
    rawset(self, "_rzuiSidebarTex", cache)
    return cache
end

local function mapOpen()
    return ISWorldMap_instance ~= nil and ISWorldMap_instance:isVisible() == true
end

--- Liga (on = true) ou devolve (on = false) as texturas do kit na instancia.
function SB.apply(self, on)
    local saved = rawget(self, "_rzuiSidebarVanilla")
    if on then
        local tex = ours(self)
        if not saved then
            saved = {}
            for field in pairs(tex) do saved[field] = rawget(self, field) end
            rawset(self, "_rzuiSidebarVanilla", saved)
        end
        for field, t in pairs(tex) do rawset(self, field, t) end
        if self.mapBtn then
            self.mapBtn:setImage(mapOpen() and self.mapIconOn or self.mapIconOff)
        end
    elseif saved then
        for field, t in pairs(saved) do rawset(self, field, t) end
        rawset(self, "_rzuiSidebarVanilla", nil)
        if self.mapBtn then self.mapBtn:setImage(self.mapIconOff) end
    end
end

if ISEquippedItem and type(ISEquippedItem.prerender) == "function" then
    local orig = ISEquippedItem.prerender
    ISEquippedItem.prerender = function(self, ...)
        local ok, err = pcall(SB.apply, self, S.active(SKIN))
        if not ok then
            S.fail(SKIN, err)
            pcall(SB.apply, self, false)
        end
        return orig(self, ...)
    end
end
