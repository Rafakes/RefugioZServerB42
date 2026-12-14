--[[ RZUI/Options.lua ----------------------------------------------------------------------

    Opcoes do kit em Mod Options (PZAPI.ModOptions): uma caixa de marcar por modulo, para o
    jogador ligar/desligar cada skin/tela do servidor sem reiniciar.

        RZUI.Options.register("skin_inventory", true, "UI_RZUI_Opt_skin_inventory")
        if RZUI.Options.enabled("skin_inventory") then ... end      -- le o valor ATUAL (sem cache)
        RZUI.Options.onToggled("skin_inventory", function(on) ... end)

    `enabled` le o valor vivo a cada chamada: skins que pintam todo quadro seguem a opcao na hora.
    `onToggled` (para reconstruir uma janela criada uma unica vez) e avisado por polling leve
    (a cada ~30 ticks), porque o PZAPI nao oferece um evento confiavel de mudanca.

    CONTROLES DESLIZANTES (numero) ficam numa SEGUNDA secao da aba Mods ("Refugio Z - Transparencia"),
    criada junto com a primeira para as duas aparecerem lado a lado:
        RZUI.Options.registerSlider("opacity_inventory", 0, 0, 90, 5, "UI_RZUI_Opt_opacity_inventory")
        RZUI.Options.value("opacity_inventory")                     -- numero atual (limitado a min..max)
    O jogo so grava o valor do slider ao clicar em Aplicar/Aceitar (o slider da aba Mods nao mostra
    tooltip: a explicacao vai na descricao da secao).

    Se o PZAPI.ModOptions nao existir, vale o padrao registrado.
]]

require "RZUI/Tokens"

RZUI.Options = RZUI.Options or {}
local O = RZUI.Options

O.MOD_ID = "RZ_UIKit"
O.SLIDER_ID = "RZ_UIKit_Opacity"  -- segunda secao (sliders de transparencia)
O.registry = O.registry or {}     -- key -> { default, last, slider = bool, min, max }
O.order = O.order or {}
O.callbacks = O.callbacks or {}   -- key -> { fn, ... }

local opts, sliderOpts

local function getOrCreate(id, titleKey)
    local o = PZAPI.ModOptions:getOptions(id)
    if o then return o, false end
    return PZAPI.ModOptions:create(id, getText(titleKey)), true
end

local function ensureOptions()
    if opts then return opts end
    if not (PZAPI and PZAPI.ModOptions) then return nil end
    opts = getOrCreate(O.MOD_ID, "UI_RZUI_Options_Title")
    local fresh
    sliderOpts, fresh = getOrCreate(O.SLIDER_ID, "UI_RZUI_Opacity_Title")
    if fresh and sliderOpts.addDescription then
        sliderOpts:addDescription("UI_RZUI_Opacity_Desc")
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

--- Registra um controle deslizante numerico (secao de transparencia). `labelKey` = chave de traducao.
function O.registerSlider(key, default, min, max, step, labelKey)
    if O.registry[key] then return end
    O.registry[key] = { default = default, last = default, slider = true, min = min, max = max }
    table.insert(O.order, key)
    ensureOptions()
    if sliderOpts and sliderOpts.addSlider then
        sliderOpts:addSlider(key, getText(labelKey or ("UI_RZUI_Opt_" .. key)), min, max, step, default)
    end
end

local function optionOf(key)
    local reg = O.registry[key]
    local page = (reg and reg.slider) and sliderOpts or opts
    return page and page:getOption(key) or nil
end

--- Valor atual da opcao (ou o padrao registrado; true se a chave nao foi registrada).
function O.enabled(key)
    local reg = O.registry[key]
    local option = optionOf(key)
    if option then return option:getValue() == true end
    if reg then return reg.default end
    return true
end

--- Valor atual de um slider, limitado a min..max (o ModOptions.ini pode ter sido editado a mao).
function O.value(key)
    local reg = O.registry[key]
    if not (reg and reg.slider) then return O.enabled(key) end
    local option = optionOf(key)
    local v = option and tonumber(option:getValue()) or nil
    if v == nil then return reg.default end
    if v < reg.min then return reg.min end
    if v > reg.max then return reg.max end
    return v
end

--- Chama fn(novoValor) quando a opcao mudar.
function O.onToggled(key, fn)
    O.callbacks[key] = O.callbacks[key] or {}
    table.insert(O.callbacks[key], fn)
    local reg = O.registry[key]
    if reg then reg.last = O.value(key) end
end

local tick = 0
function O.poll()
    for key, fns in pairs(O.callbacks) do
        local reg = O.registry[key]
        if reg then
            local now = O.value(key)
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
