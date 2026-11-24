-- ============================================================
-- RZ_Apoiador/Config.lua - configuracao do Passe da Temporada e da vitrine
-- de beneficios. Editavel: temporada, cargos, trilhas e textos.
--
-- Este mod NAO gerencia o Apoiador (safehouse, vagas de claim, cargo): ele
-- so MOSTRA os beneficios. O que ele gerencia e o PASSE.
-- Quem tem o passe (trilha "passe" liberada):
--   1) cargo do jogo: o nome do role do jogador esta em passRoleNames; ou
--   2) ativacao manual: o admin liberou pelo nick (botao ADMIN da janela).
-- ============================================================

RZ_APOIADOR = RZ_APOIADOR or {}
local M = RZ_APOIADOR

M.MOD_ID = "RZ_Apoiador"

M.Commands = {
    RequestState = "requestState",
    Claim = "claim",
    SearchPlayers = "searchPlayers",
    GrantPass = "grantPass",
    RevokePass = "revokePass",
    State = "state",
    Notice = "notice",
    SearchResults = "searchResults",
}

-- Horarios no relogio da maquina do servidor ("AAAA-MM-DDTHH:MM:SS").
-- Liberacao dia a dia: o dia N da trilha libera N dias apos startsAt.
M.Season = {
    id = "t01",
    name = "Temporada 1",
    startsAt = "2026-12-01T00:00:00",
    endsAt = "2026-12-14T23:59:59",
}

-- Nomes de role do jogo (sem diferenciar maiusculas) que liberam a trilha do passe.
-- Obs.: o jogo permite um unico role por jogador; o cargo do Apoiador e outro
-- sistema e nao e usado aqui. Lista vazia = so ativacao manual.
M.PassRoleNames = { "Passe" }

-- Recompensas por dia. kind = "item" | "bundle" | "voucher".
--   item:    { day, kind="item", item="Base.Money", amount=50, label=..., icon=<icone do kit> }
--   bundle:  { day, kind="bundle", items = { { item=..., amount=... }, ... }, label=... }
--   voucher: { day, kind="voucher", zPoints=100, label=... }  (precisa do mod Server Shop)
M.FreeTrack = {
    { day = 1,  kind = "item",   item = "Base.Money",       amount = 50,  label = "50 em dinheiro" },
    { day = 2,  kind = "item",   item = "Base.TinnedBeans", amount = 3,   label = "3 latas de feijao" },
    { day = 3,  kind = "item",   item = "Base.Bandage",     amount = 3,   label = "3 ataduras" },
    { day = 5,  kind = "item",   item = "Base.WaterBottle", amount = 1,   label = "Garrafa de agua" },
    { day = 7,  kind = "voucher", zPoints = 50,                           label = "Voucher 50 zPoints" },
    { day = 10, kind = "item",   item = "Base.Money",       amount = 100, label = "100 em dinheiro" },
    { day = 14, kind = "voucher", zPoints = 100,                          label = "Voucher 100 zPoints" },
}

M.PassTrack = {
    { day = 1,  kind = "item",   item = "Base.Money",      amount = 150, label = "150 em dinheiro" },
    { day = 2,  kind = "bundle", items = { { item = "Base.Bandage", amount = 4 }, { item = "Base.Disinfectant", amount = 1 } }, label = "Kit de curativos" },
    { day = 3,  kind = "item",   item = "Base.NailsBox",   amount = 2,   label = "2 caixas de pregos" },
    { day = 5,  kind = "voucher", zPoints = 100,                         label = "Voucher 100 zPoints" },
    { day = 7,  kind = "item",   item = "Base.Crowbar",    amount = 1,   label = "Pe de cabra" },
    { day = 9,  kind = "item",   item = "Base.Money",      amount = 250, label = "250 em dinheiro" },
    { day = 11, kind = "voucher", zPoints = 150,                         label = "Voucher 150 zPoints" },
    { day = 14, kind = "voucher", zPoints = 300,                         label = "Grande premio: 300 zPoints" },
}

-- Vitrine (so exibicao). title/desc sao textos prontos; icon = nome de icone do RZ_UIKit.
-- Para traduzir, troque por chaves "UI_RZAPO_..." no Translate e use titleKey/descKey.
M.Benefits = {
    { icon = "star",  title = "Apoiador 60 dias - R$ 25,00", desc = "Pacote de apoio com duracao de 60 dias." },
    { icon = "coin",  title = "1.500 zPoints", desc = "Resgate unico por temporada, direto na Loja do Servidor." },
    { icon = "home",  title = "Expansao da safehouse (1.500)", desc = "Voce mesmo amplia a base dentro do jogo." },
    { icon = "car",   title = "+3 vagas de claim de veiculo", desc = "Proteja mais veiculos do que um jogador comum." },
}

M.BenefitsFooter = "Quer ser Apoiador? Fale com a administracao no Discord."

-- "AAAA-MM-DDTHH:MM:SS" -> epoch (relogio local da maquina; nil se invalido).
function M.parseIso(value)
    local y, mo, d, h, mi, se = tostring(value or ""):match("^(%d%d%d%d)-(%d%d)-(%d%d)T(%d%d):(%d%d):(%d%d)")
    if not y then return nil end
    local ok, epoch = pcall(os.time, {
        year = tonumber(y), month = tonumber(mo), day = tonumber(d),
        hour = tonumber(h), min = tonumber(mi), sec = tonumber(se),
    })
    if not ok then return nil end
    return epoch
end
