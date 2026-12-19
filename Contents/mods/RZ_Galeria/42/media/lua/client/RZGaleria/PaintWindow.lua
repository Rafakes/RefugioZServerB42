--[[ RZ_Galeria - janela de pintura (RZ_UIKit) -----------------------------------------------------------

    RZGaleriaPaintWindow.open({
        art    = { w, h, pal, px = "RLE" } ou nil (tela em branco),
        titulo = "texto inicial" ou nil,
        onSave = function(valid, window) ... end,   -- valid = saida de RZGaleria.Art.validate
                                                    -- devolver false mantem a janela aberta
        onCancel = function(window) ... end,        -- opcional
    })

    Quem abre: Client.lua (clique direito na tela em branco > Pintar) e Debug.lua (rascunho local).
    Para esperar o servidor sem perder o desenho: o onSave chama window:setBusy(true) e devolve false;
    a resposta do servidor fecha a janela (ok) ou chama setBusy(false) (erro). Sem resposta em
    W.BUSY_TIMEOUT_MS o botao volta sozinho.

    Layout: [ferramentas] [tela 32x32, 12 px por pixel] [paleta, dica, Salvar/Cancelar]
                          [titulo da obra                ]
]]

require "RZUI/Window"
require "RZUI/Button"
require "RZUI/Toast"
require "ISUI/ISTextEntryBox"
require "RZGaleria/Art"
require "RZGaleria/Editor"
require "RZGaleria/Widgets"

local T = RZUI.T
local D = RZUI.Draw
local A = RZGaleria.Art

RZGaleriaPaintWindow = RZUI.Window:derive("RZGaleriaPaintWindow")
local W = RZGaleriaPaintWindow

W.CELL = 12
W.TOOL = 32           -- lado dos botoes de ferramenta
W.BUSY_TIMEOUT_MS = 15000

local TOOLS = {
    { id = "brush",  icon = "brush",  tip = "UI_RZGaleria_Pincel" },
    { id = "eraser", icon = "eraser", tip = "UI_RZGaleria_Borracha" },
    { id = "bucket", icon = "bucket", tip = "UI_RZGaleria_Balde" },
    { id = "picker", icon = "picker", tip = "UI_RZGaleria_ContaGotas" },
}

local function layout(editor)
    local canvasW = editor.w * W.CELL + 2
    local canvasH = editor.h * W.CELL + 2
    local palW = RZGaleriaPalette.size(editor.ncolors)
    local contentW = W.TOOL + T.space.md + canvasW + T.space.md + palW
    local titleRowH = T.fontH.body + T.space.xs + T.btnH
    local contentH = canvasH + T.space.md + titleRowH
    return {
        canvasW = canvasW, canvasH = canvasH, palW = palW, titleRowH = titleRowH,
        w = contentW + 2 * T.padWindow,
        contentH = contentH,
    }
end

function W:new(x, y, opts)
    opts = opts or {}
    local editor = RZGaleria.Editor.new(opts.art)
    local L = layout(editor)
    local o = RZUI.Window.new(self, x, y, L.w, 100, getText("UI_RZGaleria_Titulo"))
    o:setHeight(o:titleBarHeight() + 2 * T.padWindow + L.contentH)
    o.titleIcon = "brush"
    o.editor = editor
    o.L = L
    o.opts = opts
    o.confirmDiscard = false
    o.busy = false
    o.busyAt = 0
    return o
end

function W:createChildren()
    RZUI.Window.createChildren(self)
    local cx, cy, cw, ch = self:contentRect()
    local L, ed = self.L, self.editor

    -- ferramentas (coluna da esquerda)
    self.toolButtons = {}
    local y = cy
    for _, t in ipairs(TOOLS) do
        local b = RZUI.Button:new(cx, y, W.TOOL, W.TOOL, "", self, W.onTool, { kind = "ghost", icon = t.icon })
        b.internal = t.id
        b.tooltip = getText(t.tip)
        self:addChild(b)
        self.toolButtons[t.id] = b
        y = y + W.TOOL + T.space.xs
    end
    y = y + T.space.md
    self.undoBtn = RZUI.Button:new(cx, y, W.TOOL, W.TOOL, "", self, W.onUndo, { kind = "ghost", icon = "undo" })
    self.undoBtn.tooltip = getText("UI_RZGaleria_Desfazer")
    self:addChild(self.undoBtn)
    y = y + W.TOOL + T.space.xs
    self.gridBtn = RZUI.Button:new(cx, y, W.TOOL, W.TOOL, "", self, W.onGrid, { kind = "ghost", icon = "grid" })
    self.gridBtn.tooltip = getText("UI_RZGaleria_Grade")
    self:addChild(self.gridBtn)
    y = y + W.TOOL + T.space.xs
    self.clearBtn = RZUI.Button:new(cx, y, W.TOOL, W.TOOL, "", self, W.onClear, { kind = "ghost", icon = "trash" })
    self.clearBtn.tooltip = getText("UI_RZGaleria_Limpar")
    self:addChild(self.clearBtn)

    -- tela
    local canvasX = cx + W.TOOL + T.space.md
    self.canvas = RZGaleriaCanvas:new(canvasX, cy, ed, W.CELL)
    self.canvas:initialise()
    self.canvas:setOnChange(self, W.onCanvasChanged)
    self:addChild(self.canvas)

    -- titulo da obra (sob a tela)
    self.titleLabelY = cy + L.canvasH + T.space.md
    local entryY = self.titleLabelY + T.fontH.body + T.space.xs
    self.titleEntry = ISTextEntryBox:new(self.opts.titulo or "", canvasX, entryY, L.canvasW, T.btnH)
    self.titleEntry:initialise()
    self.titleEntry:instantiate()
    if self.titleEntry.setMaxTextLength then self.titleEntry:setMaxTextLength(A.MAX_TITLE) end
    self:addChild(self.titleEntry)

    -- paleta (coluna da direita)
    local palX = canvasX + L.canvasW + T.space.md
    self.palX = palX
    self.palLabelY = cy
    self.palette = RZGaleriaPalette:new(palX, cy + T.fontH.section + T.space.sm, ed)
    self.palette:initialise()
    self.palette:setOnPick(self, W.onPick)
    self:addChild(self.palette)
    self.hintY = self.palette:getY() + self.palette:getHeight() + T.space.sm

    -- Salvar / Cancelar no pe da coluna da direita
    local bottom = cy + ch
    self.cancelBtn = RZUI.Button:new(palX, bottom - T.btnH, L.palW, T.btnH, getText("UI_RZGaleria_Cancelar"),
        self, W.onCancel, { kind = "neutral", icon = "close" })
    self:addChild(self.cancelBtn)
    self.saveBtn = RZUI.Button:new(palX, bottom - 2 * T.btnH - T.space.sm, L.palW, T.btnH,
        getText("UI_RZGaleria_Salvar"), self, W.onSave, { kind = "primary", icon = "check" })
    self:addChild(self.saveBtn)

    self:refreshButtons()
end

-- Estado dos botoes -----------------------------------------------------------------------------------

function W:refreshButtons()
    self.undoBtn:setEnable(self.editor:canUndo())
    self.clearBtn:setEnable(not self.editor:isBlank())
    self.saveBtn:setEnable(not self.busy and not self.editor:isBlank())
end

local function nowMs()
    if getTimestampMs then return getTimestampMs() end
    return os.time() * 1000
end

--- Esperando o servidor: Salvar desligado e com outro texto.
function W:setBusy(on)
    self.busy = on and true or false
    self.busyAt = nowMs()
    self.saveBtn:setTitle(getText(self.busy and "UI_RZGaleria_Enviando" or "UI_RZGaleria_Salvar"))
    self:refreshButtons()
end

function W:update()
    RZUI.Window.update(self)
    if self.busy and nowMs() - self.busyAt > W.BUSY_TIMEOUT_MS then
        self:setBusy(false)
        RZUI.Toast.show(getText("UI_RZGaleria_SemResposta"), "warn")
    end
end

function W:resetDiscard()
    if self.confirmDiscard then
        self.confirmDiscard = false
        self.cancelBtn:setTitle(getText("UI_RZGaleria_Cancelar"))
        self.cancelBtn:setKind("neutral")
    end
end

-- Acoes -----------------------------------------------------------------------------------------------

function W:onTool(button)
    self.editor:setTool(button.internal)
    self:resetDiscard()
end

function W:onUndo()
    self.editor:undo()
    self:resetDiscard()
    self:refreshButtons()
end

function W:onGrid()
    self.canvas.showGrid = not self.canvas.showGrid
end

function W:onClear()
    self.editor:clear()
    self:resetDiscard()
    self:refreshButtons()
end

function W:onPick(index)
    self:resetDiscard()
end

function W:onCanvasChanged()
    self:resetDiscard()
    self:refreshButtons()
end

function W:onSave()
    if self.busy then return end
    local art = self.editor:toArt()
    art.titulo = self.titleEntry:getText()
    local valid, err = A.validate(art)
    if not valid then
        RZUI.Toast.show(getText("UI_RZGaleria_Erro", tostring(err)), "bad")
        return
    end
    local keep = false
    if self.opts.onSave then keep = (self.opts.onSave(valid, self) == false) end
    if not keep then self:destroy() end
end

--- Cancelar com desenho alterado pede um 2o clique ("Descartar?"), para nao perder o trabalho.
function W:onCancel()
    if self.editor.dirty and not self.confirmDiscard then
        self.confirmDiscard = true
        self.cancelBtn:setTitle(getText("UI_RZGaleria_Descartar"))
        self.cancelBtn:setKind("danger")
        return
    end
    if self.opts.onCancel then self.opts.onCancel(self) end
    self:destroy()
end

-- o X da barra passa pelo mesmo cuidado
function W:close()
    self:onCancel()
end

function W:destroy()
    self:setVisible(false)
    self:removeFromUIManager()
    if W.instance == self then W.instance = nil end
end

-- Desenho ---------------------------------------------------------------------------------------------

local function marker(self, b, withAccent)
    D.fill(self, b:getX(), b:getY(), b:getWidth(), b:getHeight(), "btn", "hover")
    if withAccent then
        D.rect(self, b:getX(), b:getY() + T.space.xs, T.accentBar, b:getHeight() - 2 * T.space.xs, "accent")
    end
end

function W:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed then return end

    -- ferramenta ativa: fundo de selecao + barra vermelha de 3 px; grade ligada: so o fundo
    local active = self.toolButtons[self.editor.tool]
    if active then marker(self, active, true) end
    if self.canvas.showGrid then marker(self, self.gridBtn, false) end

    D.text(self, getText("UI_RZGaleria_Cores"), self.palX, self.palLabelY, "label", "section")
    D.text(self, getText("UI_RZGaleria_DicaDireito"), self.palX, self.hintY, "dim", "meta")
    D.text(self, getText("UI_RZGaleria_NomeObra"), self.canvas:getX(), self.titleLabelY, "label", "body")
end

function W:render()
    RZUI.Window.render(self)
end

-- Abrir -----------------------------------------------------------------------------------------------

function W.open(opts)
    if W.instance then W.instance:destroy() end
    local core = getCore()
    local tmp = W:new(0, 0, opts)
    tmp:setX(math.floor((core:getScreenWidth() - tmp:getWidth()) / 2))
    tmp:setY(math.floor((core:getScreenHeight() - tmp:getHeight()) / 2))
    tmp:initialise()
    tmp:addToUIManager()
    tmp:setVisible(true)
    tmp:bringToTop()
    W.instance = tmp
    return tmp
end
