--[[ RZ_Galeria - estado do editor de pixels (PURO: nao usa nada do jogo) -----------------------------

    Ferramentas: "brush" (pincel), "eraser" (borracha = cor da tela), "bucket" (balde),
    "picker" (conta-gotas: pega a cor e volta ao pincel).

    Desfazer: cada TRACO (do clique ate soltar), cada balde e cada "limpar" guardam UMA copia da tela
    antes da mudanca. Pilha de Art.UNDO_MAX (20) passos; a copia so fica se o passo mudou algo.

    local ed = RZGaleria.Editor.new(art)       -- art = { w, h, pal, px }, ou nil para tela em branco
    ed:beginStroke(x, y)  ed:dragTo(x, y)  ed:endStroke()
    ed:undo()  ed:clear()  ed:toArt()
]]

require "RZGaleria/Art"

RZGaleria = RZGaleria or {}
RZGaleria.Editor = RZGaleria.Editor or {}
local E = RZGaleria.Editor
local A = RZGaleria.Art

E.UNDO_MAX = 20
E.TOOLS = { "brush", "eraser", "bucket", "picker" }

E.__index = E

function E.new(art)
    art = art or A.blank()
    local o = setmetatable({}, E)
    o.w, o.h = art.w, art.h
    o.pal = art.pal or A.DEFAULT_PALETTE
    o.px = A.copyPixels(art.px)
    o.ncolors = #A.palette(o.pal).colors
    o.color = 2                 -- comeca no preto
    o.tool = "brush"
    o.undoStack = {}
    o.stroke = nil              -- { snapshot, changed, lastX, lastY, value }
    o.dirty = false             -- mudou desde que abriu
    return o
end

function E:inside(x, y)
    return x >= 1 and y >= 1 and x <= self.w and y <= self.h
end

function E:get(x, y)
    if not self:inside(x, y) then return nil end
    return self.px[(y - 1) * self.w + x]
end

-- devolve true se mudou
function E:set(x, y, c)
    if not self:inside(x, y) then return false end
    local i = (y - 1) * self.w + x
    if self.px[i] == c then return false end
    self.px[i] = c
    return true
end

function E:setColor(c)
    c = tonumber(c)
    if c and c >= 1 and c <= self.ncolors then self.color = c end
end

function E:setTool(t)
    for i = 1, #E.TOOLS do
        if E.TOOLS[i] == t then
            self.tool = t
            return
        end
    end
end

-- Desfazer ------------------------------------------------------------------------------------------

function E:pushUndo(snapshot)
    local st = self.undoStack
    st[#st + 1] = snapshot
    while #st > E.UNDO_MAX do table.remove(st, 1) end
end

function E:canUndo()
    return #self.undoStack > 0
end

function E:undo()
    local st = self.undoStack
    if #st == 0 then return false end
    self.px = st[#st]
    st[#st] = nil
    self.dirty = true
    return true
end

-- Ferramentas ----------------------------------------------------------------------------------------

--- Balde: troca a area de 4 vizinhos da mesma cor de (x, y). Devolve quantos pixels mudaram.
function E:fill(x, y, c)
    local old = self:get(x, y)
    if not old or old == c then return 0 end
    local w, h, px = self.w, self.h, self.px
    local stack = { (y - 1) * w + x }
    local n = 0
    while #stack > 0 do
        local i = stack[#stack]
        stack[#stack] = nil
        if px[i] == old then
            px[i] = c
            n = n + 1
            local cx = (i - 1) % w + 1
            local cy = math.floor((i - 1) / w) + 1
            if cx > 1 then stack[#stack + 1] = i - 1 end
            if cx < w then stack[#stack + 1] = i + 1 end
            if cy > 1 then stack[#stack + 1] = i - w end
            if cy < h then stack[#stack + 1] = i + w end
        end
    end
    return n
end

--- Chama fn(x, y) para cada pixel da reta (x0,y0)-(x1,y1) (Bresenham): o traco nao fica com buracos
--- quando o mouse anda rapido.
function E.lineCells(x0, y0, x1, y1, fn)
    local dx = math.abs(x1 - x0)
    local dy = -math.abs(y1 - y0)
    local sx = x0 < x1 and 1 or -1
    local sy = y0 < y1 and 1 or -1
    local err = dx + dy
    local x, y = x0, y0
    while true do
        fn(x, y)
        if x == x1 and y == y1 then break end
        local e2 = 2 * err
        if e2 >= dy then
            err = err + dy
            x = x + sx
        end
        if e2 <= dx then
            err = err + dx
            y = y + sy
        end
    end
end

--- Comeco de um clique na tela, na celula (x, y). `toolOverride` serve para o botao direito (borracha).
--- Devolve true se a tela mudou.
function E:beginStroke(x, y, toolOverride)
    if not self:inside(x, y) then return false end
    local tool = toolOverride or self.tool

    if tool == "picker" then
        self:setColor(self:get(x, y))
        self.tool = "brush"
        return false
    end

    local snapshot = A.copyPixels(self.px)

    if tool == "bucket" then
        if self:fill(x, y, self.color) > 0 then
            self:pushUndo(snapshot)
            self.dirty = true
            return true
        end
        return false
    end

    local value = (tool == "eraser") and A.CANVAS or self.color
    self.stroke = { snapshot = snapshot, changed = false, lastX = x, lastY = y, value = value }
    if self:set(x, y, value) then self.stroke.changed = true end
    return self.stroke.changed
end

--- Mouse arrastado ate a celula (x, y) durante um traco.
function E:dragTo(x, y)
    local s = self.stroke
    if not s then return false end
    x = math.max(1, math.min(self.w, x))
    y = math.max(1, math.min(self.h, y))
    if x == s.lastX and y == s.lastY then return false end
    local changed = false
    local me = self
    E.lineCells(s.lastX, s.lastY, x, y, function(cx, cy)
        if me:set(cx, cy, s.value) then changed = true end
    end)
    s.lastX, s.lastY = x, y
    if changed then s.changed = true end
    return changed
end

function E:endStroke()
    local s = self.stroke
    if not s then return end
    self.stroke = nil
    if s.changed then
        self:pushUndo(s.snapshot)
        self.dirty = true
    end
end

function E:isStroking()
    return self.stroke ~= nil
end

function E:clear()
    local snapshot = A.copyPixels(self.px)
    local changed = false
    for i = 1, #self.px do
        if self.px[i] ~= A.CANVAS then
            self.px[i] = A.CANVAS
            changed = true
        end
    end
    if changed then
        self:pushUndo(snapshot)
        self.dirty = true
    end
    return changed
end

function E:isBlank()
    for i = 1, #self.px do
        if self.px[i] ~= A.CANVAS then return false end
    end
    return true
end

--- Desenho pronto para enviar/guardar: { w, h, pal, px = RLE }.
function E:toArt()
    return { w = self.w, h = self.h, pal = self.pal, px = A.encode(self.px) }
end

return E
