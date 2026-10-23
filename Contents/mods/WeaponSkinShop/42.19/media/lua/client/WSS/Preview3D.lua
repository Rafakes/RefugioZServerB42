-- Prévia 3D real da skin: o mesmo modelo/shader usado na mão do jogador, montado
-- numa UI3DScene (como o preview de veículos do Server Shop), com as peças que a
-- arma tem instaladas (ferrolho, carregador, miras, supressor...).
require "Vehicles/ISUI/ISUI3DScene"
local WSS = require "WSS/Client"
local FXData = require "WSS/PunkEffectsData"
local Preview = {}

-- O cano dos modelos fica no +Y. Girar 90° em X deixa o cano na horizontal e os
-- 180° em Y (no eixo do cano) desviram a arma; a câmera olha de lado (yaw 90).
local GUN_ROTATION = { 90, 180, 0 }
local VIEW_PITCH, VIEW_YAW, SWAY = 10, 90, 30
-- Zoom estimado pelo comprimento (muzzle → stock). A roda do mouse ajusta.
local ZOOM_REF, LENGTH_REF, ZOOM_MIN, ZOOM_MAX = 12, 0.8, 6, 24
local GUN = "wss_gun"

local partLists = {}

-- ModelWeaponPart não tem getters e o B42.21 bloqueia a reflexão fora do debug,
-- então as peças vêm de uma tabela gerada a partir dos scripts (PartsData.lua).
local PartsData = require "WSS/PartsData"

local function expand(row)
    if #row == 2 then
        return { partType = row[1], modelName = row[1], attachmentNameSelf = row[2], attachmentParent = row[2] }
    end
    return { partType = row[1], modelName = row[2], attachmentNameSelf = row[3], attachmentParent = row[4] }
end

-- Lista de peças de um item-modelo (arma base ou template "punk"), em cache.
local function partsOf(itemType)
    if partLists[itemType] == nil then
        local template = PartsData.templates[itemType]
        local rows = PartsData.weapons[template and template.base or itemType] or {}
        local parts = {}
        for i, row in ipairs(rows) do
            parts[i] = expand(row)
            if template and template.models[i] then parts[i].modelName = template.models[i] end
        end
        partLists[itemType] = parts
    end
    return partLists[itemType]
end

local function partsFor(fullType, id)
    local names = FXData.finishes[id] and FXData.parts[fullType]
    return partsOf(names and names[id] or fullType)
end

-- Peças realmente instaladas na arma do jogador (mesma regra do render do jogo).
local function installedTypes(item)
    local set = {}
    pcall(function()
        local parts = item:getAllWeaponParts()
        for i = 0, parts:size() - 1 do set[parts:get(i):getFullType()] = true end
    end)
    pcall(function()
        if item:isContainsClip() and item:getMagazineType() then set[item:getMagazineType()] = true end
    end)
    return set
end

-- A prévia sempre mostra um carregador: o da arma (MagazineType) ou, se ele não
-- estiver na lista de peças, o primeiro encaixado em "magazine".
local function withMagazine(set, item, parts)
    local magType, first
    pcall(function() magType = item:getMagazineType() end)
    for _, part in ipairs(parts) do
        if part.attachmentNameSelf == "magazine" then
            if part.partType == magType then set[magType] = true; return end
            first = first or part.partType
        end
    end
    if first then set[first] = true end
end

-- Centro do cano e zoom a partir dos attachments do modelo.
local function frame(script)
    local function offsetY(id)
        local a = script:getAttachmentById(id)
        return a and a:getOffset():y()
    end
    local ok, front, back = pcall(function()
        return offsetY("muzzle") or offsetY("canon"), offsetY("stock")
    end)
    if not ok or not front then return 0, ZOOM_REF end
    back = back or 0
    local length = math.max(0.1, front - back)
    local zoom = ZOOM_REF + math.log(LENGTH_REF / length) / 0.2
    return (front + back) / 2, math.min(ZOOM_MAX, math.max(ZOOM_MIN, zoom))
end

local function clear(state)
    local js = state.scene.javaObject
    for _, name in ipairs(state.objects) do
        pcall(function() js:fromLua1("removeModel", name) end)
    end
    state.objects = {}
end

local function build(state, item, data)
    local fullType = item:getFullType()
    local entry = WSS.catalog[fullType]
    local skin = not data.isOriginal and WSS.getSkin(fullType, data.id)
    local model = skin and skin.model or (entry and entry.originalModel)
    local script = model and getScriptManager():getModelScript(model)
    clear(state)
    if not script then return false end

    local js = state.scene.javaObject
    if not pcall(function() js:fromLua2("createModel", GUN, model) end) then return false end
    state.objects[1] = GUN
    pcall(function()
        js:fromLua1("getObjectRotation", GUN):set(GUN_ROTATION[1], GUN_ROTATION[2], GUN_ROTATION[3])
    end)

    local parts = partsFor(fullType, data.id)
    local installed = installedTypes(item)
    withMagazine(installed, item, parts)
    for i, part in ipairs(parts) do
        if installed[part.partType] and getScriptManager():getModelScript(part.modelName) then
            local name = "wss_part" .. i
            if pcall(function() js:fromLua2("createModel", name, part.modelName) end) then
                state.objects[#state.objects + 1] = name
                local parented = pcall(function()
                    js:fromLua4("setObjectParent", name, part.attachmentNameSelf, GUN, part.attachmentParent)
                end)
                if not parented then pcall(function() js:fromLua2("setObjectVisible", name, false) end) end
            end
        end
    end

    local center, zoom = frame(script)
    pcall(function() js:fromLua1("getObjectTranslation", GUN):set(0, 0, -center) end)
    pcall(function() js:fromLua1("setZoom", zoom) end)
    return true
end

local function setRotation(state)
    local pitch, yaw = state.pitch, state.yaw
    pcall(function() state.scene.javaObject:fromLua3("setViewRotation", pitch, yaw, 0) end)
end

function Preview.attach(window)
    local ok, scene = pcall(function()
        local s = ISUI3DScene:new(0, 0, 10, 10)
        s:initialise()
        s:instantiate()
        return s
    end)
    if not ok or not scene or not scene.javaObject then
        window.preview3d = { failed = true }
        return
    end
    scene.background = false
    window:addChild(scene)

    local js = scene.javaObject
    pcall(function() js:fromLua1("setDrawGrid", false) end)
    pcall(function() js:fromLua1("setDrawGridAxes", false) end)
    pcall(function() js:fromLua1("setMaxZoom", ZOOM_MAX + 6) end)
    pcall(function() js:fromLua1("setView", "UserDefined") end)

    local state = { scene = scene, objects = {}, pitch = VIEW_PITCH, yaw = VIEW_YAW }
    -- Arrastar gira (e desliga o balanço automático); a roda dá zoom (padrão do ISUI3DScene).
    scene.onMouseMove = function(sc, dx, dy)
        if not sc.mouseDown then return end
        state.interacted = true
        state.pitch = math.max(-89, math.min(89, state.pitch + dy))
        state.yaw = state.yaw + dx
        setRotation(state)
    end
    scene:setVisible(false)
    window.preview3d = state
end

-- Mostra a skin na área dada. Retorna false quando o 3D não está disponível,
-- para a janela cair na imagem 2D.
function Preview.show(window, data, x, y, w, h)
    local state = window.preview3d
    if not state or state.failed or not data or w < 32 or h < 32 then
        Preview.hide(window)
        return false
    end
    if state.key ~= data.id then
        state.key = data.id
        state.ready = build(state, window.item, data)
        state.interacted = false
        state.pitch, state.yaw = VIEW_PITCH, VIEW_YAW
    end
    if not state.ready then
        Preview.hide(window)
        return false
    end
    local scene = state.scene
    local rect = x .. "|" .. y .. "|" .. w .. "|" .. h
    if state.rect ~= rect then
        state.rect = rect
        scene:setX(x)
        scene:setY(y)
        scene:setWidth(w)
        scene:setHeight(h)
    end
    if not state.interacted then
        state.yaw = VIEW_YAW + SWAY * math.sin(getTimestampMs() / 1600)
        setRotation(state)
    end
    if not scene:getIsVisible() then scene:setVisible(true) end
    return true
end

function Preview.hide(window)
    local state = window.preview3d
    if state and state.scene and state.scene:getIsVisible() then state.scene:setVisible(false) end
end

-- Força remontar (ex.: após aplicar uma skin, as peças instaladas podem mudar).
function Preview.invalidate(window)
    local state = window.preview3d
    if state then state.key = nil end
end

return Preview
