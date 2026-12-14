--[[ RZ_Padlock/Core.lua (shared) --------------------------------------------------------------

    Cadeado com senha para portas. Baseado na ideia do mod "Lock Every Door" (Workshop
    3762188883): a porta trancada fica com uma BARRICADA real do motor (de chapa, sem custo),
    que impede abrir por qualquer via e sincroniza/persiste sozinha; o sprite da barricada e
    trocado por um tile invisivel para nao aparecer.

    Diferencas deste mod:
      * a SENHA nunca vai para o modData da porta (que todo cliente le): fica so no servidor
        (ModData global "RZPadlock"); o cliente so conhece o estado publico da porta;
      * toda regra (item no inventario, distancia, senha, tentativas) e conferida no servidor;
      * o cadeado tem dois estados (trancado / aberto) e fica na porta ate ser removido.

    modData publico da porta:
        RZPL_State = "locked" | "open"   (nil = sem cadeado)
        RZPL_Owner = usuario que instalou
]]

RZPadlock = RZPadlock or {}

RZPadlock.MODULE = "RZPadlock"
RZPadlock.ITEM = "RZPadlock.CodePadlock"
RZPadlock.MAX_DIGITS = 8
RZPadlock.REACH = 3              -- distancia maxima (em quadrados) para mexer no cadeado
RZPadlock.INVISIBLE_SPRITE = "invisible_01_0"

RZPadlock.DEBUG = false
function RZPadlock.dbg(...)
    if RZPadlock.DEBUG then print("[RZ_Padlock]", ...) end
end

--- RZ_UIKit ativo? (dependencia soft, so no cliente). Perguntar ANTES de um require do kit: um
--- require que falha marca o mod com erro mesmo dentro de pcall.
function RZPadlock.kitActive()
    local active = false
    pcall(function()
        local mods = getActivatedMods()
        for i = 0, mods:size() - 1 do
            if mods:get(i) == "RZ_UIKit" then active = true end
        end
    end)
    return active
end

-- Sandbox ----------------------------------------------------------------------------------------

local DEFAULTS = {
    MinDigits = 4, MaxAttempts = 5, LockoutSeconds = 120, RememberCode = true,
    Indestructible = true, SafehouseOnly = false, BlockCommercial = true, MaxPerPlayer = 0, AdminBypass = true,
}

function RZPadlock.opt(name)
    local sv = SandboxVars and SandboxVars.RZPadlock
    local v = sv and sv[name]
    if v == nil then return DEFAULTS[name] end
    return v
end

--- Senha valida: so digitos, entre MinDigits e MAX_DIGITS. Devolve a string normalizada ou nil.
function RZPadlock.cleanCode(code)
    if code == nil then return nil end
    code = tostring(code)
    if not string.match(code, "^%d+$") then return nil end
    local n = string.len(code)
    if n < RZPadlock.opt("MinDigits") or n > RZPadlock.MAX_DIGITS then return nil end
    return code
end

-- Portas -----------------------------------------------------------------------------------------

--- Porta que aceita cadeado: porta comum do mapa ou construida. Portao de garagem e porta dupla
--- ficam de fora (nao aceitam barricada de um lado so).
function RZPadlock.isDoor(obj)
    if not obj then return false end
    local isDoor = instanceof(obj, "IsoDoor") or (instanceof(obj, "IsoThumpable") and obj:isDoor())
    if not isDoor then return false end
    local props = obj:getProperties()
    if props and (props:has("GarageDoor") or props:has("DoubleDoor")) then return false end
    return true
end

function RZPadlock.findDoor(worldobjects)
    for _, o in ipairs(worldobjects) do
        if RZPadlock.isDoor(o) then return o end
    end
    return nil
end

function RZPadlock.getState(obj)
    if not obj then return nil end
    local s = obj:getModData().RZPL_State
    if s == "locked" or s == "open" then return s end
    return nil
end

function RZPadlock.hasPadlock(obj) return RZPadlock.getState(obj) ~= nil end
function RZPadlock.isLocked(obj) return RZPadlock.getState(obj) == "locked" end

--- Identificacao da porta na rede e no registro: quadrado + orientacao (um quadrado pode ter
--- uma porta norte e uma oeste).
function RZPadlock.doorArgs(obj)
    local sq = obj:getSquare()
    return { x = sq:getX(), y = sq:getY(), z = sq:getZ(), n = obj:getNorth() and true or false }
end

function RZPadlock.keyOf(a)
    return tostring(a.x) .. "," .. tostring(a.y) .. "," .. tostring(a.z) .. "," .. (a.n and "N" or "W")
end

function RZPadlock.doorAt(a)
    if not a or type(a.x) ~= "number" or type(a.y) ~= "number" or type(a.z) ~= "number" then return nil end
    local cell = getCell()
    local sq = cell and cell:getGridSquare(a.x, a.y, a.z)
    if not sq then return nil end
    local objs = sq:getObjects()
    for i = 0, objs:size() - 1 do
        local o = objs:get(i)
        if RZPadlock.isDoor(o) and ((o:getNorth() and true or false) == (a.n and true or false)) then
            return o
        end
    end
    return nil
end

--- Quadrado do outro lado da porta (a porta fica na borda norte ou oeste do seu quadrado).
function RZPadlock.otherSquare(door)
    local sq = door:getSquare()
    local cell = getCell()
    if not sq or not cell then return nil end
    local north = door:getNorth()
    return cell:getGridSquare(sq:getX() - (north and 0 or 1), sq:getY() - (north and 1 or 0), sq:getZ())
end

--- Porta de local comercial: algum dos dois lados fica dentro de um predio do mapa que nao e
--- residencia (loja, posto, armazem, escritorio...). Lado de fora e construcao de jogador nao
--- tem predio, entao nao contam.
function RZPadlock.isCommercialDoor(door)
    local function commercial(sq)
        if not sq then return false end
        local result = false
        pcall(function()
            local building = sq:getBuilding()
            if building and not building:isResidential() then result = true end
        end)
        return result
    end
    return commercial(door:getSquare()) or commercial(RZPadlock.otherSquare(door))
end

--- Safehouse em que a porta fica (qualquer um dos dois lados), ou nil.
function RZPadlock.doorSafehouse(door)
    local sh = nil
    pcall(function()
        local other = RZPadlock.otherSquare(door)
        sh = SafeHouse.getSafeHouse(door:getSquare()) or (other and SafeHouse.getSafeHouse(other)) or nil
    end)
    return sh
end

--- Jogador e dono/membro da safehouse da porta.
function RZPadlock.isMemberOf(sh, player)
    if not sh or not player then return false end
    local allowed = false
    pcall(function() allowed = sh:playerAllowed(player) and true or false end)
    return allowed
end

--- Local comercial bloqueia o jogador? Dentro da PROPRIA safehouse nunca: a base do jogador
--- pode ser loja, posto ou armazem.
function RZPadlock.commercialBlocks(door, player)
    if not RZPadlock.opt("BlockCommercial") or not RZPadlock.isCommercialDoor(door) then return false end
    return not RZPadlock.isMemberOf(RZPadlock.doorSafehouse(door), player)
end

function RZPadlock.isAdmin(player)
    if not player then return false end
    local ok, level = pcall(function() return player:getAccessLevel() end)
    if not ok or not level then return false end
    return string.lower(tostring(level)) == "admin"
end

-- Barricada (o bloqueio de verdade) --------------------------------------------------------------
-- Criar/remover barricada so no lado com autoridade: servidor no MP, o proprio jogo no SP.

--- Troca o sprite da barricada pelo tile invisivel. Idempotente e barato.
function RZPadlock.hideBarricade(b)
    if not b then return end
    local spr = b:getSprite()
    if spr and spr:getName() == RZPadlock.INVISIBLE_SPRITE then return end
    pcall(function()
        b:setSpriteFromName(RZPadlock.INVISIBLE_SPRITE)
        local sq = b:getSquare()
        if sq then sq:RecalcAllWithNeighbours(true) end
    end)
end

function RZPadlock.hideBarricadesFor(door)
    if not door then return end
    local same, opposite = door:getBarricadeOnSameSquare(), door:getBarricadeOnOppositeSquare()
    if RZPadlock.isOurBarricade(same, door) then RZPadlock.hideBarricade(same) end
    if RZPadlock.isOurBarricade(opposite, door) then RZPadlock.hideBarricade(opposite) end
end

local function protect(o, on)
    if not o then return end
    if o.setIsThumpable then pcall(function() o:setIsThumpable(not on) end) end
    if o.setInvincible then pcall(function() o:setInvincible(on and true or false) end) end
end

--- Porta + barricadas imunes a golpes (jogador e zumbi). Nao persiste: reaplicar ao carregar.
function RZPadlock.setProtected(door, on)
    if not door then return end
    protect(door, on)
    protect(door:getBarricadeOnSameSquare(), on)
    protect(door:getBarricadeOnOppositeSquare(), on)
end

local function removeBarricade(b)
    if not b then return end
    protect(b, false)
    local sq = b:getSquare()
    if not sq then return end
    pcall(function() sq:transmitRemoveItemFromSquare(b) end)
    pcall(function() sq:RemoveTileObject(b) end)
    pcall(function() sq:RecalcAllWithNeighbours(true) end)
end

--- Barricada criada pelo cadeado? O sprite invisivel NAO serve sozinho: o jogo nao salva o sprite
--- da barricada (ao recarregar o chunk ela volta com o sprite de chapa), entao a barricada tambem
--- leva uma marca no modData. Barricadas de versoes antigas (sem marca, sprite ja perdido) sao
--- reconhecidas como "chapa de metal sem tabua e sem barra" numa porta com cadeado.
function RZPadlock.isOurBarricade(b, door)
    if not b then return false end
    local spr = b:getSprite()
    if spr and spr:getName() == RZPadlock.INVISIBLE_SPRITE then return true end
    local marked = false
    pcall(function() marked = b:getModData().RZPL_Ours == true end)
    if marked then return true end
    if not door or not RZPadlock.hasPadlock(door) then return false end
    local legacy = false
    pcall(function()
        legacy = b:isMetal() and not b:isMetalBar() and b:getNumPlanks() == 0
    end)
    return legacy
end

--- So remove barricadas NOSSAS; barricada de tabua/chapa/barra do jogador fica.
local function removeOurBarricades(door)
    local same, opposite = door:getBarricadeOnSameSquare(), door:getBarricadeOnOppositeSquare()
    if RZPadlock.isOurBarricade(same, door) then removeBarricade(same) end
    if RZPadlock.isOurBarricade(opposite, door) then removeBarricade(opposite) end
end

--- Tranca (cria a barricada invisivel) ou destranca (remove) a porta. Devolve true se a porta
--- terminou no estado pedido.
function RZPadlock.setBarricade(door, locked, character)
    if not door then return false end
    if locked then
        if door:isBarricaded() then return true end
        if door.IsOpen and door:IsOpen() then
            pcall(function() door:ToggleDoor(character) end)
        end
        local b = IsoBarricade.AddBarricadeToObject(door, false)
        if not b then b = IsoBarricade.AddBarricadeToObject(door, true) end
        if not b then return false end
        b:addMetal(nil, nil)
        pcall(function() b:getModData().RZPL_Ours = true end)
        RZPadlock.hideBarricade(b)
        pcall(function() b:transmitCompleteItemToClients() end)
        if RZPadlock.opt("Indestructible") then RZPadlock.setProtected(door, true) end
        return true
    end
    RZPadlock.setProtected(door, false)
    removeOurBarricades(door)
    return true
end

return RZPadlock
