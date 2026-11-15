--[[ RZUI/Skin.lua -------------------------------------------------------------------------

    Infraestrutura para VESTIR janelas vanilla (nunca substituir arquivos do jogo).

    Principios (ver .claude/skills/refugioz-ui/references/skin-recipes.md):
      1. WRAP, nao copia: guardamos o metodo original, chamamos ele e so trocamos como ele DESENHA.
      2. SOBREPOSICOES TEMPORARIAS: durante a chamada do metodo vanilla instalamos funcoes de
         desenho na INSTANCIA (S.with) que reconhecem as chamadas conhecidas (por coordenadas e
         cores literais) e as trocam por versoes do kit. Ao terminar, tudo e removido: nada
         persiste na instancia. Chamada nao reconhecida = desenho vanilla (falha de forma branda).
      3. OPCAO: cada skin tem uma caixa em Mod Options ("skin_<nome>"). Desligada, o wrapper chama
         o original direto: visual vanilla identico.
      4. GUARD: erro dentro da skin nao derruba a janela. Se a skin falhar antes de chamar o
         original, o original roda; apos 3 erros a skin se desliga na sessao e registra no log.
         Erro que nasce DENTRO do metodo vanilla e repassado intacto (nao e culpa da skin).

    API:
        RZUI.Skin.define("inventory", labelKey, tipKey)       -- registra a opcao skin_inventory
        RZUI.Skin.wrap("inventory", ISInventoryPage, "prerender", function(orig, self, ...)
            return RZUI.Skin.with("inventory", self, { drawRect = ... }, orig, self, ...)
        end)
        RZUI.Skin.active("inventory")                         -- ligada e nao desativada por erro
]]

require "RZUI/Options"

RZUI.Skin = RZUI.Skin or {}
local S = RZUI.Skin

S.MAX_ERRORS = 3
S.state = S.state or {}      -- nome -> { key, errors, disabled }
S.log = S.log or {}          -- ultimas mensagens (diagnostico / testes)

local function say(msg)
    table.insert(S.log, msg)
    if #S.log > 50 then table.remove(S.log, 1) end
    print("[RZUI] " .. msg)
end

--- Registra a skin e sua opcao (padrao ligada). Chame uma vez por skin.
function S.define(name, labelKey, tipKey)
    local key = "skin_" .. name
    RZUI.Options.register(key, true, labelKey or ("UI_RZUI_Opt_" .. key), tipKey)
    S.state[name] = S.state[name] or { key = key, errors = 0, disabled = false }
    return S.state[name]
end

function S.active(name)
    local s = S.state[name]
    return s ~= nil and not s.disabled and RZUI.Options.enabled(s.key)
end

local function fail(name, err)
    local s = S.state[name]
    if not s or s.disabled then return end      -- ja desativada: nao repete o log
    s.errors = s.errors + 1
    say("skin '" .. name .. "' falhou (" .. s.errors .. "/" .. S.MAX_ERRORS .. "): " .. tostring(err))
    if s.errors >= S.MAX_ERRORS then
        s.disabled = true
        say("skin '" .. name .. "' DESATIVADA nesta sessao; visual vanilla restaurado")
    end
end

--- Conta uma falha da skin `name` (e a desativa ao chegar em S.MAX_ERRORS). Para codigo de skin que
--- roda fora de S.wrap/S.with (ex.: widgets de skin com pcall proprio).
S.fail = fail

--- Substitui class[method] por um wrapper protegido. fn(orig, self, ...) deve chamar orig(self, ...)
--- exatamente uma vez. Devolve true se instalou.
function S.wrap(name, class, method, fn)
    local orig = class and class[method]
    if type(orig) ~= "function" then
        say("skin '" .. name .. "': metodo " .. tostring(method) .. " ausente; ignorado")
        return false
    end
    class[method] = function(self, ...)
        if not S.active(name) then
            return orig(self, ...)
        end
        local origRan, origErr = false, nil
        local function callOrig(...)
            origRan = true
            local ok, a, b, c = pcall(orig, ...)
            if not ok then
                origErr = a
                error(a, 0)
            end
            return a, b, c
        end
        local ok, a, b, c = pcall(fn, callOrig, self, ...)
        if ok then
            return a, b, c
        end
        if origErr ~= nil then
            error(origErr, 0)           -- erro do proprio vanilla: repassa intacto
        end
        fail(name, a)
        if not origRan then
            return orig(self, ...)      -- a skin caiu antes do original: roda o vanilla
        end
    end
    return true
end

--- Instala `overrides` (campos de funcao) na instancia durante fn() e SEMPRE os remove depois.
--- `fn(...)` e chamado com os argumentos extras de S.with (passe `orig, self, ...`: dentro de uma
--- funcao aninhada o Lua NAO enxerga o `...` da funcao externa, entao nao use closure para isso).
--- Cada override e PROTEGIDO: se ele der erro, a falha e contada para a skin `name` e a chamada
--- cai para o metodo vanilla correspondente (o desenho segue, so aquela chamada fica sem skin).
--- Assim um erro do kit nunca e confundido com erro do vanilla nem derruba a janela.
function S.with(name, obj, overrides, fn, ...)
    local saved = {}
    for k, v in pairs(overrides) do
        saved[k] = rawget(obj, k)
        local base = obj[k]                       -- o que o vanilla chamaria (via metatable)
        local custom = v
        rawset(obj, k, function(...)
            local st = S.state[name]
            if st and st.disabled then return base(...) end     -- desativada no meio da chamada
            local ok, a = pcall(custom, ...)
            if ok then return a end
            fail(name, a)
            return base(...)
        end)
    end
    local ok, a, b, c = pcall(fn, ...)
    for k in pairs(overrides) do
        rawset(obj, k, saved[k])
    end
    if not ok then error(a, 0) end
    return a, b, c
end

--- Diagnostico (console Lua em modo debug):  RZUI.Skin.status()
--- Imprime, por skin: opcao ligada?, desativada por erro?, falhas contadas. Devolve o texto.
function S.status()
    local names = {}
    for name in pairs(S.state) do table.insert(names, name) end
    table.sort(names)
    local lines = {}
    for _, name in ipairs(names) do
        local s = S.state[name]
        table.insert(lines, string.format("skin %-10s opcao=%s desativada_por_erro=%s falhas=%d",
            name, tostring(RZUI.Options.enabled(s.key)), tostring(s.disabled), s.errors))
    end
    local text = table.concat(lines, "\n")
    print("[RZUI] estado das skins:\n" .. text)
    return text
end

--- Compara numeros de cor/alfa literais do vanilla (tolerancia de ponto flutuante).
function S.near(a, b)
    return a ~= nil and b ~= nil and math.abs(a - b) < 0.001
end

--- true se (a, r, g, b) igualam a cor `c` ({r,g,b,a}).
function S.sameColor(c, a, r, g, b)
    return c ~= nil and S.near(a, c.a) and S.near(r, c.r) and S.near(g, c.g) and S.near(b, c.b)
end

--- true se (a, r, g, b) sao exatamente estes literais.
function S.isRGBA(a, r, g, b, ea, er, eg, eb)
    return S.near(a, ea) and S.near(r, er) and S.near(g, eg) and S.near(b, eb)
end

return S
