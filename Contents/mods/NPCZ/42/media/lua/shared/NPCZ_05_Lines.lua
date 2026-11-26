-- NPCZ: what people say.
--
-- A line is shown as a speech bubble over the body (the engine's own chat
-- element on a character). The server decides WHO says WHAT KIND of thing
-- and picks the line; what travels to the clients is only the key and the
-- index into this table. No client can put words in an NPC's mouth, and a
-- consumer mod adds its own keys with NPCZ.Lines.define.
--
--   NPCZ.Lines.define(key, { "line", ... }, tone)
--   NPCZ.Lines.pick(key)            -> index (server)
--   NPCZ.Lines.text(key, index)     -> the words (client)
--   NPCZ.Lines.show(zed, key, index)   the bubble (client)

NPCZ = NPCZ or {}
NPCZ.Lines = NPCZ.Lines or {}

local L = NPCZ.Lines

L.sets = L.sets or {}

-- Bubble colours by mood.
L.TONE = {
    calm   = { 0.93, 0.90, 0.72 },
    happy  = { 0.55, 0.90, 0.55 },
    warn   = { 0.98, 0.72, 0.30 },
    angry  = { 0.95, 0.32, 0.28 },
    sad    = { 0.70, 0.75, 0.90 },
}

function L.define(key, lines, tone)
    if type(key) ~= "string" or type(lines) ~= "table" or #lines == 0 then return false end
    L.sets[key] = { lines = lines, tone = L.TONE[tone or "calm"] and tone or "calm" }
    return true
end

function L.has(key)
    return L.sets[tostring(key or "")] ~= nil
end

function L.pick(key)
    local set = L.sets[tostring(key or "")]
    if set == nil then return nil end
    return 1 + NPCZ.rand(#set.lines)
end

function L.text(key, index)
    local set = L.sets[tostring(key or "")]
    if set == nil then return nil end
    local i = math.floor(tonumber(index) or 1)
    if i < 1 or i > #set.lines then i = 1 end
    return set.lines[i]
end

-- The round a weapon takes, by the game's own name ("municao" if unknown).
local function ammoName(weaponType)
    local round = NPCZ.Items and weaponType and NPCZ.Items.ammoFor(weaponType)
    return round and NPCZ.Items.scriptInfo(round) or "municao"
end

-- The blanks a line may carry travel with it (Server.say `vars`): a few
-- short values, text or numbers, nothing else.
local VAR_MAX = 6
local VAR_LEN = 48

function L.cleanVars(vars)
    if type(vars) ~= "table" then return nil end
    local out, count = {}, 0
    for name, value in pairs(vars) do
        if count >= VAR_MAX then break end
        local kind = type(value)
        if type(name) == "string" and string.find(name, "^%a+$") and (kind == "string" or kind == "number") then
            out[name] = string.sub(tostring(value), 1, VAR_LEN)
            count = count + 1
        end
    end
    if count == 0 then return nil end
    return out
end

-- vars (optional): what fills the line's {name} blanks.
--   {ammo}   the round vars.weapon (a full type) takes;
--   {item}   the name of vars.item (a full type), in this client's language;
--   {other}  vars.other as it came.
-- A blank with nothing to fill it is left out of the bubble.
function L.show(zed, key, index, vars)
    if zed == nil then return false end
    local set = L.sets[tostring(key or "")]
    local text = L.text(key, index)
    if set == nil or text == nil then return false end
    text = string.gsub(text, "{(%a+)}", function(name)
        if name == "ammo" then return ammoName(vars and vars.weapon) end
        local value = type(vars) == "table" and vars[name] or nil
        if value == nil then return "" end
        if name == "item" and NPCZ.Items then return (NPCZ.Items.scriptInfo(tostring(value))) end
        return tostring(value)
    end)
    local tone = L.TONE[set.tone] or L.TONE.calm
    return NPCZ.call(zed, "addLineChatElement", text, tone[1], tone[2], tone[3])
end

-- Words that came as they are (NPCZ.Server.sayText): a story character's
-- own lines, typed by the staff.
function L.showText(zed, text, tone)
    if zed == nil or text == nil or text == "" then return false end
    local color = L.TONE[tostring(tone or "")] or L.TONE.calm
    return NPCZ.call(zed, "addLineChatElement", tostring(text), color[1], color[2], color[3])
end

-- ------------------------------------------------------------ the basics

L.define("greet", {
    "Opa.", "Bom ver alguem vivo.", "Tudo tranquilo por aqui.",
    "Chega mais.", "Fica a vontade, mas sem gracinha.",
    "E ai, sobrevivente.", "Fala, tudo certo contigo?", "Voce de novo? Bom te ver.",
    "Chegou inteiro, isso ja e muita coisa.", "Se veio em paz, e bem-vindo.",
    "Limpa a bota antes de entrar.", "Mais um dia vivo, ne?",
    "Precisando de alguma coisa, e so falar.", "Ta com cara de quem andou muito.",
    "Oi. Tudo calmo por enquanto.",
}, "calm")

L.define("greet_hungry", {
    "To com fome... tem alguma coisa ai?", "Alguem traz comida pra ca, por favor.",
    "Minha barriga ta roncando faz horas.", "Uma lata de feijao ja resolvia.",
    "Se tiver comida sobrando, eu aceito.", "Faz tempo que nao como direito.",
    "To fraco de fome, amigo.",
}, "sad")

L.define("starving", {
    "Nao aguento mais de fome.", "Sem comida eu nao trabalho.",
    "Se ninguem trouxer comida, eu vou embora.", "To passando mal de fome.",
    "Mais um dia assim e eu largo tudo.", "Ninguem lembra de alimentar a gente?",
}, "sad")

L.define("thanks_supply", {
    "Valeu pelo rango.", "Agora sim.", "Obrigado, tava precisando.", "Isso me segura uns dias.",
    "Barriga cheia, trabalho feito.", "Que beleza, comida de verdade.",
    "Salvou meu dia.", "Com isso eu aguento firme.",
}, "happy")

-- Someone squaring up to them. The words follow what is in the player's
-- hand (NPCZ.Arms.threatOf): a gun, a melee weapon, or nothing at all.
L.define("warn_stare", {
    "Ta me encarando por que?", "Algum problema, amigo?",
    "Espero que nao esteja pensando em me atacar.", "Perdeu alguma coisa aqui?",
    "Que olhar e esse?", "Tenho cara de zumbi, por acaso?", "Posso ajudar em algo?",
}, "calm")

L.define("warn_stare_last", {
    "Vai ficar me encarando ate quando?", "Nao gosto desse jeito que voce me olha.",
    "Se quer briga, fala logo.", "Ultima vez que eu pergunto: qual e o problema?",
}, "warn")

L.define("warn_melee", {
    "Opa, guarda isso ai.", "Vai me acertar com isso? Melhor nao.",
    "Calma, abaixa isso.", "Chega pra la com isso na mao.",
    "Isso e pros mortos, nao pra mim.", "Guarda a arma que a gente conversa.",
}, "warn")

L.define("warn_melee_last", {
    "Ultima vez: abaixa isso.", "Da mais um passo com isso e vai se arrepender.",
    "To avisando, larga isso.", "Nao vou pedir de novo.",
}, "angry")

L.define("warn_aim", {
    "Abaixa isso.", "Ei! Nao aponta isso pra mim.", "Tira o dedo do gatilho, amigo.",
    "Calma ai com essa arma.", "Aponta pros mortos, nao pra mim.",
    "Ta maluco? Abaixa isso ja.",
}, "warn")

L.define("warn_aim_last", {
    "Ultima vez. Abaixa essa arma.", "Aponta de novo e a gente conversa de outro jeito.",
    "To falando serio. Abaixa.", "Mais um segundo e eu atiro primeiro.",
}, "angry")

L.define("hurt", {
    "Ai!", "Ta maluco?!", "Filho da...!", "Para com isso!", "Ta doido?!", "Aaah!",
}, "angry")

L.define("angry", {
    "Voce vai pagar por isso!", "Ta querendo morrer?!", "Agora e guerra!", "Fogo nele!",
    "Pegaram o cara errado!", "Ninguem me ataca e sai andando!",
}, "angry")

L.define("patched", {
    "Valeu, isso ajudou.", "Obrigado. Te devo uma.", "Bem melhor agora.",
    "Parou de sangrar. Valeu mesmo.", "Voce leva jeito pra medico.",
}, "happy")

-- Badly hurt, using a bandage they carry (NPCZ_17_Combat.selfPatch).
L.define("self_patch", {
    "Preciso me enfaixar...", "Ai... deixa eu cuidar disso.", "So um curativo e eu volto.",
    "Isso vai segurar o sangue.", "Me da um segundo...",
}, "warn")

-- Someone from outside gave them something (NPCZ_19_Inventory, a donation).
L.define("thanks_gift", {
    "Obrigado, isso ajuda muito.", "Nao esperava isso. Valeu.", "Voce e gente boa.",
    "Vou lembrar disso.", "Presente? Pra mim? Valeu!", "Gente assim faz falta hoje em dia.",
    "Muito obrigado, de coracao.",
}, "happy")

-- Small talk, when a player strikes up a conversation (NPCZ_19_Talk.chat).
L.define("chat", {
    "Dia tranquilo por aqui... por enquanto.", "Os mortos andam mais agitados ultimamente.",
    "Se precisar de algo, fala comigo.", "Fica de olho na estrada, tem muito zumbi vindo do norte.",
    "Ja faz tempo que nao vejo um rosto novo.", "Cuidado la fora.",
    "Aqui a gente se vira como pode.", "Ouvi tiro pros lados da cidade essa noite.",
    "Chuva e boa: abafa o barulho dos passos.", "Nunca entra em casa escura sem lanterna.",
    "Sente falta de TV? Eu sinto.", "Agua fervida, sempre. Aprendi do jeito dificil.",
    "Os mortos nao dormem, mas a gente precisa.", "Barulho atrai eles. Anda devagar.",
    "Um carro com gasolina hoje vale ouro.", "Ja perdi a conta dos dias.",
    "Se ver um grupo armado na estrada, desvia.", "Porta de madeira nao segura horda, nao.",
    "Eu tinha uma vida antes disso tudo, sabia?", "Silencio demais tambem me assusta.",
}, "calm")

L.define("chat_hurt", {
    "Levei uns tiros... ainda doi.", "To machucado, se tiver uma bandagem ajudaria.",
    "Nao to nos meus melhores dias.", "Uma bandagem limpa ia bem agora.",
    "To sangrando ainda... tem curativo ai?",
}, "sad")

L.define("chat_no_ammo", {
    "To sem {ammo}. Se tiver sobrando, aceito.", "Sem {ammo} eu nao protejo ninguem.",
    "Arranja {ammo} pra mim? To zerado.", "Arma sem {ammo} e so peso.",
}, "warn")

L.define("no_patch", {
    "Nao chega perto de mim.", "Tira a mao.", "Some daqui.", "Nem pense nisso.",
    "Voce ja fez o bastante.",
}, "angry")

L.define("unpaid", {
    "Sem pagamento, sem trabalho.", "Cade o meu dinheiro?", "Ninguem me paga faz tempo. Vou embora.",
    "Trabalho de graca nao existe.", "Meu salario ta atrasado, chefe.",
}, "warn")

L.define("thanks_pay", {
    "Pagamento recebido. Obrigado.", "Com isso eu fico mais uns dias.", "Negocio fechado.",
    "Pagou certinho. Gosto assim.", "Pode contar comigo.",
}, "happy")

L.define("no_ammo", {
    "Acabou a municao! Preciso de {ammo}.", "Estou sem balas. Alguem tem {ammo}?",
    "Preciso de {ammo} aqui!", "Clique! Sem {ammo}!",
}, "warn")

-- Going for the tyres of a player who drives off (NPCZ_17_Combat.tireShot).
L.define("tire_shot", {
    "Fura o pneu dele!", "Mira nas rodas!", "De carro voce nao sai daqui.",
    "Vou parar esse carro.", "Achou que ia fugir de carro?",
}, "angry")

L.define("low_ammo", {
    "To ficando sem {ammo}.", "A municao ta acabando. Me arruma {ammo}?",
    "Poucas balas. Traz {ammo} quando puder.", "Mais uns tiros e acaba minha {ammo}.",
}, "warn")
