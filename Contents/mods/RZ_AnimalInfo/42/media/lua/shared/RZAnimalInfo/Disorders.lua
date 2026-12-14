--[[ RZAnimalInfo/Disorders.lua -------------------------------------------------------------------

    PURO (sem chamadas ao jogo): catalogo das doencas geneticas (genetic disorders) dos animais.
    Fonte: media/lua/shared/Definitions/animal/AnimalGenomeDefinitions.lua (geneticDisorder).
    O Java guarda os nomes em minusculas (IsoAnimal.geneticDisorder.contains("poorfertility")),
    entao a chave aqui e sempre minuscula; `key` e o sufixo das traducoes UI_RZAI_Dis_<key>.
    tone: "bad" (prejudica) | "good" (beneficio). icon: nome de RZUI.Icons.
]]

RZAnimalInfo = RZAnimalInfo or {}

local Dis = {}
RZAnimalInfo.Disorders = Dis

-- ordem de exibicao: primeiro o que afeta a reproducao, depois producao, corpo e comportamento
Dis.list = {
    { id = "sterile",       key = "Sterile",       tone = "bad",  icon = "close",     breeding = true },
    { id = "poorfertility", key = "PoorFertility", tone = "bad",  icon = "bottle",    breeding = true },
    { id = "fertile",       key = "Fertile",       tone = "good", icon = "bottle",    breeding = true },
    { id = "dieatbirth",    key = "DieAtBirth",    tone = "bad",  icon = "skull",     breeding = true },
    { id = "noeggs",        key = "NoEggs",        tone = "bad",  icon = "egg" },
    { id = "smalleggs",     key = "SmallEggs",     tone = "bad",  icon = "egg" },
    { id = "nomilk",        key = "NoMilk",        tone = "bad",  icon = "milk" },
    { id = "poormilk",      key = "PoorMilk",      tone = "bad",  icon = "milk" },
    { id = "nowool",        key = "NoWool",        tone = "bad",  icon = "wool" },
    { id = "poorwool",      key = "PoorWool",      tone = "bad",  icon = "wool" },
    { id = "poorlife",      key = "PoorLife",      tone = "bad",  icon = "hourglass" },
    { id = "feeble",        key = "Feeble",        tone = "bad",  icon = "heart" },
    { id = "weak",          key = "Weak",          tone = "bad",  icon = "dumbbell" },
    { id = "strong",        key = "Strong",        tone = "good", icon = "dumbbell" },
    { id = "dwarf",         key = "Dwarf",         tone = "bad",  icon = "scale" },
    { id = "skinny",        key = "Skinny",        tone = "bad",  icon = "scale" },
    { id = "bony",          key = "Bony",          tone = "bad",  icon = "scale" },
    { id = "growslow",      key = "GrowSlow",      tone = "bad",  icon = "clock" },
    { id = "gluttonous",    key = "Gluttonous",    tone = "bad",  icon = "leaf" },
    { id = "highthirst",    key = "HighThirst",    tone = "bad",  icon = "drop" },
    { id = "idiot",         key = "Idiot",         tone = "bad",  icon = "warning" },
    { id = "blind",         key = "Blind",         tone = "bad",  icon = "eye_off" },
    { id = "slowwalking",   key = "SlowWalking",   tone = "bad",  icon = "run" },
    { id = "fidget",        key = "Fidget",        tone = "bad",  icon = "run" },
    { id = "highstress",    key = "HighStress",    tone = "bad",  icon = "warning" },
    { id = "bully",         key = "Bully",         tone = "bad",  icon = "claw" },
    { id = "craven",        key = "Craven",        tone = "bad",  icon = "run" },
    { id = "brave",         key = "Brave",         tone = "good", icon = "shield" },
}

Dis.byId = {}
for i, d in ipairs(Dis.list) do
    d.order = i
    Dis.byId[d.id] = d
end

--- Entrada do catalogo para um nome vindo do jogo (qualquer caixa). Nome desconhecido (mod de
--- terceiros ou versao nova do jogo) volta como entrada generica, sem erro.
function Dis.get(name)
    local id = string.lower(tostring(name or ""))
    local d = Dis.byId[id]
    if d then return d end
    return { id = id, key = nil, raw = tostring(name or "?"), tone = "warn", icon = "info", order = 999 }
end

--- Lista de nomes -> entradas do catalogo, sem repetir, na ordem de exibicao.
function Dis.resolve(names)
    local out, seen = {}, {}
    for i = 1, #(names or {}) do
        local d = Dis.get(names[i])
        if not seen[d.id] then
            seen[d.id] = true
            out[#out + 1] = d
        end
    end
    table.sort(out, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.id < b.id
    end)
    return out
end

--- true se a lista (minusculas) contem a doenca.
function Dis.has(names, id)
    for i = 1, #(names or {}) do
        if string.lower(tostring(names[i])) == id then return true end
    end
    return false
end

return Dis
