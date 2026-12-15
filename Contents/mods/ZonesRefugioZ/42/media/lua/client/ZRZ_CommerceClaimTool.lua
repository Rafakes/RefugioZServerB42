-- Zones Refugio Z - Comercio: ferramenta de clamar um ponto no chao.
--
-- Modo "place" (jogador):
-- Um quadrado do tamanho base (BaseSize, 4x4 por padrao) segue o mouse no
-- chao. Verde = pode; vermelho = nao pode, com o motivo e os tiles que
-- atrapalham. Clique esquerdo fora do painel confirma (com o custo); clique
-- direito, Esc ou Cancelar saem. Tambem mostra as Zonas de Comercio (onde
-- pode) e os pontos que ja existem. O servidor confere tudo de novo.
--
-- Modo "drag" (admin): arrasta um retangulo de qualquer tamanho para criar
-- uma Zona de Comercio ou um lote; opts.onDone(rect) recebe o resultado.

if isServer() and not isClient() then return end

require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISModalDialog"
require "ZRZ_CommerceClient"

local ZRZ = ZonesRefugioZ
if ZRZ._commerceClaimToolLoaded then return end
ZRZ._commerceClaimToolLoaded = true

local C = ZRZ.Commerce
local Client = C.Client
local tr = Client.tr

C.ClaimTool = C.ClaimTool or {}
local Tool = C.ClaimTool

-- Cores pintadas no CHAO do mundo (nao sao cores de interface).
local GROUND = {
    district = { r = 0.25, g = 0.55, b = 1.00, a = 0.18 }, -- rzui-lint: ok (cor no chao do mundo)
    stall = { r = 0.70, g = 0.70, b = 0.75, a = 0.30 },    -- rzui-lint: ok (cor no chao do mundo)
    good = { r = 0.30, g = 0.85, b = 0.40, a = 0.45 },     -- rzui-lint: ok (cor no chao do mundo)
    bad = { r = 0.95, g = 0.20, b = 0.20, a = 0.45 },      -- rzui-lint: ok (cor no chao do mundo)
    badTile = { r = 1.00, g = 0.10, b = 0.10, a = 0.85 },  -- rzui-lint: ok (cor no chao do mundo)
}

local REASON_FALLBACK = {
    too_small = "Area menor que o minimo",
    too_big = "Area maior que o maximo",
    outside_zone = "Fora de uma Zona de Comercio",
    near_stall = "Muito perto de outro ponto",
    not_loaded = "Area nao carregada",
    building = "Dentro de um predio",
    water = "Agua no local",
    safehouse = "Dentro de uma safehouse",
    construction = "Construcao no local",
}

function Tool.reasonText(code)
    return tr("UI_ZRZ_Commerce_Reason_" .. tostring(code), REASON_FALLBACK[code] or tostring(code))
end

local function paint(playerNum, rect, color)
    if not addAreaHighlightForPlayer or not rect then return end
    addAreaHighlightForPlayer(playerNum, rect.x1, rect.y1, rect.x2 + 1, rect.y2 + 1, rect.z or 0,
        color.r, color.g, color.b, color.a)
end

--- Pinta as zonas de comercio e os pontos do andar `z` (usado tambem pelo Gerenciador).
function Tool.paintContext(player, z, exceptStallId)
    local playerNum = player:getPlayerNum()
    local snap = Client.getSnapshot()
    for _, district in pairs(snap.districts or {}) do
        if district.rect and (district.rect.z or 0) == z then paint(playerNum, district.rect, GROUND.district) end
    end
    for id, stall in pairs(snap.stalls or {}) do
        if stall.rect and (stall.rect.z or 0) == z and tostring(id) ~= tostring(exceptStallId or "") then
            paint(playerNum, stall.rect, GROUND.stall)
        end
    end
end

function Tool.paintRect(player, rect, ok)
    paint(player:getPlayerNum(), rect, ok and GROUND.good or GROUND.bad)
end

function Tool.paintBadTiles(player, tiles, z)
    local playerNum = player:getPlayerNum()
    for _, t in ipairs(tiles or {}) do
        paint(playerNum, { x1 = t.x, y1 = t.y, x2 = t.x, y2 = t.y, z = z }, GROUND.badTile)
    end
end

local function confirm(text, onYes, onNo)
    local w, h = 420, 160
    local core = getCore()
    local modal = ISModalDialog:new((core:getScreenWidth() - w) / 2, (core:getScreenHeight() - h) / 2, w, h,
        text, true, nil, function(_, button)
            if button and button.internal == "YES" then
                if onYes then onYes() end
            elseif onNo then
                onNo()
            end
        end)
    modal:initialise()
    modal:addToUIManager()
    modal:setAlwaysOnTop(true)
    return modal
end
Tool.confirm = confirm

-- ------------------------------------------------------------------ painel

ZRZ_CommerceClaimTool = ISPanel:derive("ZRZ_CommerceClaimTool")

local WIDTH = 400
local PAD = 12
local BTN_H = 28

local function T() return RZUI and RZUI.T or nil end
local function fontH(name)
    local t = T()
    if t then return t.fontH[name] end
    return getTextManager():getFontHeight(name == "section" and UIFont.Medium or UIFont.Small) -- rzui-lint: ok (sem o kit)
end

local MAX_DISTRICT_SIDE = 600

function ZRZ_CommerceClaimTool:new(opts)
    local lineH = fontH("body")
    local height = PAD + fontH("section") + 4 + (lineH + 4) * 4 + PAD + BTN_H + PAD
    local o = ISPanel:new((getCore():getScreenWidth() - WIDTH) / 2, 80, WIDTH, height)
    setmetatable(o, self)
    self.__index = self
    o.opts = opts or {}
    o.mode = o.opts.mode == "drag" and "drag" or "place"
    o.player = getPlayer()
    o.moveWithMouse = true
    o.waiting = false
    o.lastTileKey = nil
    o.result = nil
    return o
end

function ZRZ_CommerceClaimTool:createChildren()
    local y = self.height - PAD - BTN_H
    if RZUI and RZUI.Button then
        self.cancelButton = RZUI.Button:new(PAD, y, WIDTH - PAD * 2, BTN_H, getText("UI_Cancel"), self,
            ZRZ_CommerceClaimTool.close, { kind = "neutral", icon = "close" })
    else
        self.cancelButton = ISButton:new(PAD, y, WIDTH - PAD * 2, BTN_H, getText("UI_Cancel"), self,
            ZRZ_CommerceClaimTool.close)
    end
    self.cancelButton:initialise()
    self.cancelButton:instantiate()
    self:addChild(self.cancelButton)
end

function ZRZ_CommerceClaimTool:tileAtMouse()
    if not self.player or not screenToIsoX then return nil end
    local playerNum = self.player:getPlayerNum()
    local z = math.floor(self.player:getZ())
    local sx, sy = getMouseX(), getMouseY()
    return math.floor(screenToIsoX(playerNum, sx, sy, z)), math.floor(screenToIsoY(playerNum, sx, sy, z)), z
end

-- Modo drag: o retangulo entre o tile do clique e o do mouse.
function ZRZ_CommerceClaimTool:evaluateDrag()
    if not self.startX then self.result = nil return end
    local rect = C.normalizeRect({ x1 = self.startX, y1 = self.startY, x2 = self.endX, y2 = self.endY, z = self.startZ })
    local ok, code = true, nil
    if self.opts.kind == "lot" then
        local snap = Client.getSnapshot()
        ok, code = C.validateRect(rect, { stalls = snap.stalls, districts = snap.districts, admin = true })
    else
        local w, h = C.rectSize(rect)
        if w > MAX_DISTRICT_SIDE or h > MAX_DISTRICT_SIDE then ok, code = false, "too_big" end
    end
    self.result = { rect = rect, z = self.startZ, ok = ok, code = code, bad = {}, settings = C.settings() }
end

--- Recalcula a previa so quando o mouse muda de tile.
function ZRZ_CommerceClaimTool:evaluate()
    if self.mode == "drag" then return self:evaluateDrag() end
    local x, y, z = self:tileAtMouse()
    if not x then self.result = nil return end
    local key = x .. ":" .. y .. ":" .. z
    if key == self.lastTileKey and self.result then return end
    self.lastTileKey = key
    local snap = Client.getSnapshot()
    local settings = C.settings()
    local rect = C.baseRect(x, y, z, settings.baseSize)
    local kit = self.opts.kit == true
    local ok, code, bad = C.validateRect(rect, { stalls = snap.stalls, districts = snap.districts, settings = settings, kit = kit })
    local cost = kit and 0 or (settings.claimCost + settings.prepaidDaysOnClaim * C.upkeepPerDay(rect, settings))
    self.result = { x = x, y = y, z = z, rect = rect, ok = ok, code = code, bad = bad, cost = cost, settings = settings }
end

function ZRZ_CommerceClaimTool:prerender()
    local t = T()
    if t and RZUI.Draw then
        RZUI.Draw.panel(self, 0, 0, self.width, self.height, "window", "window", "border")
    else
        ISPanel.prerender(self)
    end
    if not self.player then return end
    if not self.waiting and not self:isMouseOver() then self:evaluate() end
    local r = self.result
    local z = r and r.z or math.floor(self.player:getZ())
    Tool.paintContext(self.player, z)
    if r then
        Tool.paintRect(self.player, r.rect, r.ok)
        Tool.paintBadTiles(self.player, r.bad, z)
    end

    local y = PAD
    if self.mode == "drag" then return self:drawDragText(r, y) end
    local settings = (r and r.settings) or C.settings()
    if self.opts.kit then return self:drawKitText(r, y, settings) end
    self:line(tr("UI_ZRZ_Commerce_ClaimTitle", "Montar ponto comercial"), y, "text", "section", "center")
    y = y + fontH("section") + 4
    self:line(tr("UI_ZRZ_Commerce_ClaimHowTo", "Mova o mouse no chao e clique para escolher o local."), y, "label", "body")
    y = y + fontH("body") + 4
    self:line(tr("UI_ZRZ_Commerce_ClaimSize", "Tamanho inicial: %1x%1 (cresce no Gerenciador)", tostring(settings.baseSize)), y, "label", "body")
    y = y + fontH("body") + 4
    if r then
        self:line(tr("UI_ZRZ_Commerce_ClaimCost", "Custo: $%1 (inclui %2 dia(s) de manutencao)", tostring(r.cost),
            tostring(settings.prepaidDaysOnClaim)), y, "text", "body")
        y = y + fontH("body") + 4
        if r.ok then
            self:line(tr("UI_ZRZ_Commerce_ClaimOk", "Local livre: clique para confirmar"), y, "good", "body")
        else
            self:line(Tool.reasonText(r.code), y, "bad", "body")
        end
    end
end

function ZRZ_CommerceClaimTool:drawDragText(r, y)
    local title = self.opts.kind == "lot" and tr("UI_ZRZ_Commerce_DrawLotTitle", "Desenhar lote comercial")
        or tr("UI_ZRZ_Commerce_DrawDistrictTitle", "Desenhar Zona de Comercio")
    self:line(title, y, "text", "section", "center")
    y = y + fontH("section") + 4
    self:line(tr("UI_ZRZ_Commerce_DrawHowTo", "Clique e arraste no chao; solte para confirmar."), y, "label", "body")
    y = y + fontH("body") + 4
    if not r then return end
    local w, h = C.rectSize(r.rect)
    self:line(tr("UI_ZRZ_Commerce_DrawSize", "Tamanho: %1x%2", tostring(w), tostring(h)), y, "text", "body")
    y = y + fontH("body") + 4
    if not r.ok then self:line(Tool.reasonText(r.code), y, "bad", "body") end
end

-- Modo Kit de Banca: gratis, temporario, sem expansao.
function ZRZ_CommerceClaimTool:drawKitText(r, y, settings)
    self:line(tr("UI_ZRZ_Commerce_KitTitle", "Montar banca (Kit de Banca)"), y, "text", "section", "center")
    y = y + fontH("section") + 4
    self:line(tr("UI_ZRZ_Commerce_ClaimHowTo", "Mova o mouse no chao e clique para escolher o local."), y, "label", "body")
    y = y + fontH("body") + 4
    self:line(tr("UI_ZRZ_Commerce_KitInfo", "%1x%1, sem custo, desmonta sozinha em %2h", tostring(settings.baseSize),
        tostring(settings.kitHours)), y, "label", "body")
    y = y + fontH("body") + 4
    if r then
        if r.ok then
            self:line(tr("UI_ZRZ_Commerce_ClaimOk", "Local livre: clique para confirmar"), y, "good", "body")
        else
            self:line(Tool.reasonText(r.code), y, "bad", "body")
        end
    end
end

-- Uma linha de texto com token do kit (ou cor neutra sem o kit).
function ZRZ_CommerceClaimTool:line(text, y, colorName, fontName, align)
    if RZUI and RZUI.Draw then
        local x = align == "center" and self.width / 2 or PAD
        RZUI.Draw.text(self, RZUI.Draw.truncate(text, self.width - PAD * 2, fontName), x, y, colorName, fontName, align)
        return
    end
    local font = fontName == "section" and UIFont.Medium or UIFont.Small -- rzui-lint: ok (sem o kit)
    local c = { r = 1, g = 1, b = 1 } -- rzui-lint: ok (sem o kit)
    if colorName == "bad" then c = { r = 0.95, g = 0.3, b = 0.3 } end -- rzui-lint: ok (sem o kit)
    if colorName == "good" then c = { r = 0.4, g = 0.85, b = 0.45 } end -- rzui-lint: ok (sem o kit)
    if align == "center" then
        self:drawTextCentre(text, self.width / 2, y, c.r, c.g, c.b, 1, font)
    else
        self:drawText(text, PAD, y, c.r, c.g, c.b, 1, font)
    end
end

function ZRZ_CommerceClaimTool:onMouseDownOutside(x, y)
    if self.waiting then return end
    if self.mode == "drag" then
        local tx, ty, tz = self:tileAtMouse()
        if not tx then return end
        self.startX, self.startY, self.startZ, self.endX, self.endY = tx, ty, tz, tx, ty
        self.dragging = true
        self:evaluateDrag()
        return
    end
    self:evaluate()
    local r = self.result
    if not r then return end
    if not r.ok then
        Client.notify(Tool.reasonText(r.code), "bad")
        return
    end
    self.waiting = true
    if self.opts.kit then
        confirm(tr("UI_ZRZ_Commerce_KitConfirm", "Montar a banca aqui? Ela desmonta sozinha em %1h.",
            tostring(r.settings.kitHours)), function()
            Client.send("placeKit", { x = r.x, y = r.y, z = r.z, itemId = self.opts.itemId })
            self:close()
        end, function() self.waiting = false end)
        return
    end
    local text = tr("UI_ZRZ_Commerce_ClaimConfirm",
        "Abrir um ponto %1x%1 aqui por $%2?\nA manutencao segue em $%3 por dia.",
        tostring(r.settings.baseSize), tostring(r.cost), tostring(C.upkeepPerDay(r.rect, r.settings)))
    confirm(text, function()
        Client.send("claim", { x = r.x, y = r.y, z = r.z, name = "", kind = "shop" })
        self:close()
    end, function()
        self.waiting = false -- recusou: volta a escolher
    end)
end

function ZRZ_CommerceClaimTool:onMouseMoveOutside()
    if self.mode ~= "drag" or not self.dragging then return end
    local tx, ty = self:tileAtMouse()
    if tx then self.endX, self.endY = tx, ty end
    self:evaluateDrag()
end

function ZRZ_CommerceClaimTool:onMouseUpOutside()
    if self.mode ~= "drag" or not self.dragging then return end
    self.dragging = false
    self:evaluateDrag()
    local r = self.result
    if not r then return end
    if not r.ok then
        Client.notify(Tool.reasonText(r.code), "bad")
        return
    end
    self.waiting = true
    local w, h = C.rectSize(r.rect)
    confirm(tr("UI_ZRZ_Commerce_DrawConfirm", "Criar com %1x%2 tiles?", tostring(w), tostring(h)), function()
        if self.opts.onDone then self.opts.onDone(r.rect) end
        self:close()
    end, function()
        self.waiting = false
        self.startX = nil
        self.result = nil
    end)
end

function ZRZ_CommerceClaimTool:onRightMouseDownOutside()
    if not self.waiting then self:close() end
end

function ZRZ_CommerceClaimTool:onKeyRelease(key)
    if key == Keyboard.KEY_ESCAPE then self:close() end
end

function ZRZ_CommerceClaimTool:close()
    ISWorldObjectContextMenu.disableWorldMenu = false
    self:setVisible(false)
    self:removeFromUIManager()
    if Tool.active == self then Tool.active = nil end
end

--- opts: nil (jogador clama um ponto), { kit = true, itemId } (Kit de Banca) ou
--- { mode = "drag", kind = "district" | "lot", onDone = function(rect) }
function Tool.open(opts)
    if Tool.active then Tool.active:close() end
    local panel = ZRZ_CommerceClaimTool:new(opts)
    panel:initialise()
    panel:instantiate()
    panel:addToUIManager()
    ISWorldObjectContextMenu.disableWorldMenu = true
    Tool.active = panel
    return panel
end
