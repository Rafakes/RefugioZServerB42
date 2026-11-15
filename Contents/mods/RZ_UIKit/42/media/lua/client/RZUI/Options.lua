--[[ RZUI/Options.lua ----------------------------------------------------------------------

    Opcoes do kit em Mod Options (PZAPI.ModOptions): uma caixa de marcar por modulo, para o
    jogador ligar/desligar cada skin/tela do servidor sem reiniciar.

        RZUI.Options.register("skin_inventory", true, "UI_RZUI_Opt_skin_inventory")
        if RZUI.Options.enabled("skin_inventory") then ... end      -- le o valor ATUAL (sem cache)
        RZUI.Options.onToggled("skin_inventory", function(on) ... end)

    `enabled` le o valor vivo a cada chamada: skins que pintam todo quadro seguem a opcao na hora.
    `onToggled` (para reconstruir uma janela criada uma unica vez) e avisado por polling leve
    (a cada ~30 ticks), porque o PZAPI nao oferece um evento confiavel de mudanca.

    Se o PZAPI.ModOptions nao existir, vale o padrao registrado.
]]

require "RZUI/Tokens"

RZUI.Options = RZUI.Options or {}
local O = RZUI.Options

O.MOD_ID = "RZ_UIKit"
O.registry = O.registry or {}     -- key -> { default = bool, last = bool }
O.order = O.order or {}
O.callbacks = O.callbacks or {}   -- key -> { fn, ... }

local opts

local function ensureOptions()
    if opts then return opts end
    if not (PZAPI and PZAPI.ModOptions) then return nil end
    opts = PZAPI.ModOptions:getOptions(O.MOD_ID)
    if not opts then
        opts = PZAPI.ModOptions:create(O.MOD_ID, getText("UI_RZUI_Options_Title"))
    end
    return opts
end

--- Registra uma opcao booleana. `labelKey`/`tipKey` sao chaves de traducao (getText).
function O.register(key, default, labelKey, tipKey)
    if O.registry[key] then return end
    O.registry[key] = { default = default and true or false, last = default and true or false }
    table.insert(O.order, key)
    local o = ensureOptions()
    if o then
        o:addTickBox(key, getText(labelKey or ("UI_RZUI_Opt_" .. key)), default and true or false,
            tipKey and getText(tipKey) or nil)
    end
end

--- Valor atual da opcao (ou o padrao registrado; true se a chave nao foi registrada).
function O.enabled(key)
    local reg = O.registry[key]
    if opts then
        local option = opts:getOption(key)
        if option then return option:getValue() == true end
    end
    if reg then return reg.default end
    return true
end

--- Chama fn(novoValor) quando a opcao mudar.
function O.onToggled(key, fn)
    O.callbacks[key] = O.callbacks[key] or {}
    table.insert(O.callbacks[key], fn)
    local reg = O.registry[key]
    if reg then reg.last = O.enabled(key) end
end

local tick = 0
function O.poll()
    for key, fns in pairs(O.callbacks) do
        local reg = O.registry[key]
        if reg then
            local now = O.enabled(key)
            if now ~= reg.last then
                reg.last = now
                for _, fn in ipairs(fns) do
                    local ok, err = pcall(fn, now)
                    if not ok then print("[RZUI] erro em onToggled(" .. key .. "): " .. tostring(err)) end
                end
            end
        end
    end
end

Events.OnTick.Add(function()
    tick = tick + 1
    if tick >= 30 then
        tick = 0
        O.poll()
    end
end)

-- Opcoes do proprio kit -------------------------------------------------------------------------
O.register("toasts", true, "UI_RZUI_Opt_toasts", "UI_RZUI_Opt_toasts_tip")

return O
