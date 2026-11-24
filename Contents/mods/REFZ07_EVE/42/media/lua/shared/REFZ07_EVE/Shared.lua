REFZ07_EVE = REFZ07_EVE or {}

REFZ07_EVE.MOD_ID = "REFZ07_EVE"
-- Bumped to v2 to start a clean table: v1 keyed players by getOnlineID(),
-- which the server recycles across different accounts, so v1 entries could
-- show one player's claimed days as already-received for someone else.
REFZ07_EVE.STATE_KEY = "REFZ07_EVE.PlayerRewards.v2"
REFZ07_EVE.COOLDOWN_SECONDS = 24 * 60 * 60
REFZ07_EVE.LOGIN_NOTICE_DELAY_SECONDS = 10
REFZ07_EVE.LOGIN_NOTICE_MESSAGE = "Voce tem recompensa diaria para resgatar! Aperte ESC e abra EVENTOS."
-- How long before an event's startsAt players get a heads-up chat notice.
REFZ07_EVE.EVENT_NOTICE_SECONDS = 30 * 60
REFZ07_EVE.Commands = {
    RequestState = "requestState",
    ClaimDaily = "claimDaily",
    SetPreference = "setPreference",
    ToggleEventMute = "toggleEventMute",
    ReloadConfig = "reloadConfig",
    ResetRewards = "resetRewards",
    ClaimAllRewards = "claimAllRewards",
    State = "state",
    Notice = "notice",
}

-- Player-local notification preferences. Keys here are the only ones
-- SetPreference will accept; add new toggles by adding a default here.
REFZ07_EVE.PreferenceDefaults = {
    loginNotice = true,
    eventNotice = true,
    escBadge = true,
}

-- The system supports up to 30 entries. Add or alter only before publishing a
-- new reward campaign; changing an existing day changes what players receive.
REFZ07_EVE.DailyRewards = {
    -- The day-1 bundle grants SurvivalJournalZ.BasicJournal and BusStop.BusTicket, so
    -- those mods must be enabled on the server: an unknown item type fails the grant and rolls the
    -- whole bundle back (see grantItems in Server.lua).
    { id = "d01", day = 1, kind = "bundle", items = { { item = "Base.Bandage", amount = 1 }, { item = "Base.WaterBottle", amount = 1, fluid = "Water" }, { item = "Base.TinnedBeans", amount = 2 }, { item = "Base.FlashLight_AngleHead", amount = 1 }, { item = "Base.PilotKnife", amount = 1 }, { item = "Base.Hat_SPHhelmet", amount = 1 }, { item = "SurvivalJournalZ.BasicJournal", amount = 1 }, { item = "BusStop.BusTicket", amount = 2 } }, icon = "kit_piloto.png", label = "Kit de Piloto", description = "Kit inicial para a sua jornada: tratamento, agua, comida, lanterna, uma faca de piloto, um capacete de voo, um diario de sobrevivencia e 2 passagens de onibus." },
    { id = "d02", day = 2, kind = "item", item = "Base.Money", amount = 50, icon = "dinheiro.png", label = "50 em dinheiro", description = "Cinquenta notas para negociar com outros sobreviventes." },
    -- Voucher rewards mint a Base.zPointsVoucher (see Server.lua's grantVoucher)
    -- redeemable in the Server Shop mod; requires that mod to be installed.
    { id = "d03", day = 3, kind = "voucher", item = "Base.zPointsVoucher", zPoints = 100, icon = "voucher_100.png", label = "Voucher de 100 zPoints", description = "Vale-troca: clique direito no item e escolha Resgatar para converter em 100 zPoints na Loja do Servidor." },
    { id = "d04", day = 4, kind = "item", item = "Base.Crowbar", amount = 1, icon = "pe_de_cabra.png", label = "Pe de cabra", description = "Ferramenta duravel para arrombar portas e para o combate." },
    { id = "d05", day = 5, kind = "item", item = "Base.TinnedBeans", amount = 5, icon = "feijao.png", label = "5 Latas de feijao", description = "Comida enlatada, nao estraga. Precisa de um abridor de latas." },
    { id = "d06", day = 6, kind = "bundle", items = { { item = "Base.Axe", amount = 1 }, { item = "Base.Whetstone", amount = 1 } }, icon = "machado.png", label = "Machado e afiador", description = "Machado para lenha e combate, com um afiador para recuperar o fio quando gastar." },
    { id = "d07", day = 7, kind = "voucher", item = "Base.zPointsVoucher", zPoints = 200, icon = "voucher_200.png", label = "Voucher de 200 zPoints", description = "Vale-troca: clique direito no item e escolha Resgatar para converter em 200 zPoints na Loja do Servidor." },
}

-- Second track: 30 daily claims that only unlock once every DailyRewards day
-- above has been claimed. Same cooldown, one claim a day across both tracks
-- (see claim in Server.lua). zPoints only on days 10/20/30 (1000 a month);
-- `highlight = true` marks those milestone cards with a star; purely cosmetic. Empty list = no 30-day track.
-- Items from other mods (all must be on the server, or that day fails with a notice and
-- the bundle is rolled back, see grantItems): BusStop.BusTicket (Bus Stop) days 6/18/26;
-- MarzGuns.* weapons, ammo and attachments (Guns of Marz) days 8/11/13/16/17/22/23/29;
-- SPF.SpiffoBox (Spiffomon) days 7/14/24; SurvivalJournalZ journals days 12/21;
-- RefugeZCapes cape day 19 and wings day 28 (RefugeZ Capes);
-- melee weapons days 5/9/15/25 (Cold Arms Of China & TAC, items in module Base).
REFZ07_EVE.MonthlyRewards = {
    { id = "m01", day = 1, kind = "item", item = "Base.Money", amount = 100, icon = "dinheiro.png", label = "100 em dinheiro", description = "Cem notas para comecar o mes negociando." },
    { id = "m02", day = 2, kind = "bundle", items = { { item = "Base.TinOpener", amount = 1 }, { item = "Base.CannedChili", amount = 2 } }, label = "Abridor e chili", description = "Um abridor de latas e duas latas de chili para nao passar fome." },
    { id = "m03", day = 3, kind = "bundle", items = { { item = "Base.Bandage", amount = 4 }, { item = "Base.Disinfectant", amount = 1 } }, label = "Kit de curativos", description = "Quatro ataduras e um desinfetante para tratar ferimentos." },
    { id = "m04", day = 4, kind = "bundle", items = { { item = "Base.Hammer", amount = 1 }, { item = "Base.NailsBox", amount = 1 } }, label = "Martelo e pregos", description = "Martelo e uma caixa de pregos para fortificar a base." },
    { id = "m05", day = 5, kind = "item", item = "Base.CombatKnife", amount = 1, label = "Faca de Combate", description = "Faca tatica leve e rapida para o corpo a corpo (mod Cold Arms Of China & TAC)." },
    { id = "m06", day = 6, kind = "item", item = "BusStop.BusTicket", amount = 3, label = "3 Passagens de onibus", description = "Passagens para viajar entre os pontos de onibus do mapa (mod Bus Stop)." },
    { id = "m07", day = 7, kind = "item", item = "SPF.SpiffoBox", amount = 1, label = "Spiffo Box", description = "Uma Spiffo Box surpresa: abra para descobrir o Spiffo que vem dentro (mod Spiffomon)." },
    { id = "m08", day = 8, kind = "bundle", items = { { item = "MarzGuns.M1911", amount = 1 }, { item = "MarzGuns.45Magazine7_M1911", amount = 1 }, { item = "MarzGuns.45_Box", amount = 1 } }, label = "Pistola M1911", description = "Pistola M1911 com um carregador de 7 tiros e uma caixa de municao .45 (Guns of Marz)." },
    { id = "m09", day = 9, kind = "item", item = "Base.TacticalMachete", amount = 1, label = "Facao Tatico", description = "Facao tatico de lamina longa para abrir caminho entre os zumbis (mod Cold Arms Of China & TAC)." },
    { id = "m10", day = 10, kind = "voucher", item = "Base.zPointsVoucher", zPoints = 200, highlight = true, label = "Voucher de 200 zPoints", description = "Vale-troca: clique direito no item e escolha Resgatar para converter em 200 zPoints na Loja do Servidor." },
    { id = "m11", day = 11, kind = "bundle", items = { { item = "MarzGuns.PX1_Laser", amount = 1 }, { item = "MarzGuns.PL4_Sight", amount = 1 } }, label = "Acessorios da M1911", description = "Mira laser PX1 e mira PL4 para encaixar na pistola M1911 do dia 8 (Guns of Marz)." },
    { id = "m12", day = 12, kind = "item", item = "SurvivalJournalZ.BasicJournal", amount = 1, label = "Diario Basico", description = "Diario de sobrevivencia para guardar o progresso do personagem (mod Survival Journal Z)." },
    { id = "m13", day = 13, kind = "item", item = "MarzGuns.45_Box", amount = 2, label = "2 Caixas de municao .45", description = "Duas caixas de municao .45 para a M1911 (Guns of Marz)." },
    { id = "m14", day = 14, kind = "item", item = "SPF.SpiffoBox", amount = 1, label = "Spiffo Box", description = "Mais uma Spiffo Box surpresa para a colecao (mod Spiffomon)." },
    { id = "m15", day = 15, kind = "bundle", items = { { item = "Base.TacticalAxe", amount = 1 }, { item = "Base.Whetstone", amount = 1 } }, label = "Machado Tatico e afiador", description = "Metade do mes! Machado tatico com um afiador para recuperar o fio (mod Cold Arms Of China & TAC)." },
    { id = "m16", day = 16, kind = "bundle", items = { { item = "MarzGuns.REMINGTON_870", amount = 1 }, { item = "MarzGuns.12Gauge_Box_Buckshot", amount = 1 } }, label = "Espingarda Remington 870", description = "Espingarda calibre 12 com uma caixa de cartuchos de chumbo grosso (Guns of Marz)." },
    { id = "m17", day = 17, kind = "bundle", items = { { item = "MarzGuns.45_Muzzle_Mount_Device", amount = 1 }, { item = "MarzGuns.P45_Suppressor", amount = 1 } }, label = "Silenciador da M1911", description = "Adaptador de cano .45 e silenciador P45 para a M1911 (Guns of Marz)." },
    { id = "m18", day = 18, kind = "item", item = "BusStop.BusTicket", amount = 5, label = "5 Passagens de onibus", description = "Passagens para viajar entre os pontos de onibus do mapa (mod Bus Stop)." },
    { id = "m19", day = 19, kind = "item", item = "RefugeZCapes.RefugeEclipseCloak", amount = 1, label = "Capa Eclipse", description = "Capa exclusiva do Refugio Z (mod RefugeZ Capes)." },
    { id = "m20", day = 20, kind = "voucher", item = "Base.zPointsVoucher", zPoints = 300, highlight = true, label = "Voucher de 300 zPoints", description = "Vale-troca: clique direito no item e escolha Resgatar para converter em 300 zPoints na Loja do Servidor." },
    { id = "m21", day = 21, kind = "item", item = "SurvivalJournalZ.AdvancedJournal", amount = 1, label = "Diario Avancado", description = "Diario de sobrevivencia avancado: guarda mais do progresso do personagem (mod Survival Journal Z)." },
    { id = "m22", day = 22, kind = "bundle", items = { { item = "MarzGuns.9x19_Box", amount = 2 }, { item = "MarzGuns.12Gauge_Box_Buckshot", amount = 1 } }, label = "Caixas de municao", description = "Duas caixas de 9mm e uma de cartuchos calibre 12 (Guns of Marz)." },
    { id = "m23", day = 23, kind = "item", item = "MarzGuns.EXPS3_Sight", amount = 1, label = "Mira holografica EXPS3", description = "Mira holografica que encaixa na Remington 870 do dia 16 e na MP5 do dia 29 (Guns of Marz)." },
    { id = "m24", day = 24, kind = "item", item = "SPF.SpiffoBox", amount = 1, label = "Spiffo Box", description = "A terceira Spiffo Box do mes (mod Spiffomon)." },
    { id = "m25", day = 25, kind = "item", item = "Base.CombatSwordOneHanded", amount = 1, label = "Espada de Combate", description = "Espada de combate de uma mao, a arma branca mais forte do mes (mod Cold Arms Of China & TAC)." },
    { id = "m26", day = 26, kind = "bundle", items = { { item = "Base.Money", amount = 150 }, { item = "BusStop.BusTicket", amount = 5 } }, icon = "dinheiro.png", label = "150 em dinheiro e 5 passagens", description = "Cento e cinquenta notas e cinco passagens de onibus (mod Bus Stop)." },
    { id = "m27", day = 27, kind = "item", item = "Base.Vest_BulletArmy", amount = 1, label = "Colete militar", description = "Colete a prova de balas que tambem segura mordidas e arranhoes." },
    { id = "m28", day = 28, kind = "item", item = "RefugeZCapes.DemonWings_RedBlack", amount = 1, label = "Asas de Demonio", description = "Asas de demonio vermelhas e pretas, exclusivas do Refugio Z (mod RefugeZ Capes)." },
    { id = "m29", day = 29, kind = "bundle", items = { { item = "MarzGuns.MP5", amount = 1 }, { item = "MarzGuns.9x19Magazine20_MP5", amount = 2 }, { item = "MarzGuns.9x19_Box", amount = 2 } }, label = "Submetralhadora MP5", description = "MP5 com dois carregadores e duas caixas de municao 9mm (Guns of Marz)." },
    { id = "m30", day = 30, kind = "voucher", item = "Base.zPointsVoucher", zPoints = 500, highlight = true, icon = "bau.png", label = "Grande premio: 500 zPoints", description = "Voce completou os 30 dias! Clique direito no voucher e escolha Resgatar para converter em 500 zPoints na Loja do Servidor." },
}

-- kind is "evento" (default, red marker) or "aviso" (amber marker, e.g.
-- scheduled maintenance) -- purely cosmetic, used by the calendar tab.
-- endsAt is optional and makes the event span several days: every day in
-- startsAt..endsAt gets a marker, and the agenda reports it as running until
-- endsAt passes. Omit it for a single-day event.
REFZ07_EVE.Events = {
    {
        id = "kills_global_ago",
        kind = "evento",
        title = "EVENTO DE KILLS GLOBAL",
        description = "Contagem global de abates: o servidor inteiro soma kills durante os dois dias do evento.",
        startsAt = "2026-08-27T00:00:00+01:00",
        endsAt = "2026-08-28T23:59:00+01:00",
        location = "TODO O MAPA",
    },
    {
        id = "xp_dobro_ago",
        kind = "evento",
        title = "EVENTO XP DOBRO",
        description = "XP em dobro em todas as habilidades enquanto o evento estiver ativo.",
        startsAt = "2026-08-29T00:00:00+01:00",
        endsAt = "2026-08-30T23:59:00+01:00",
        location = "TODO O MAPA",
    },
    {
        id = "expedicao_deposito",
        kind = "evento",
        title = "EXPEDICAO AO DEPOSITO",
        description = "Reuna suprimentos com outros sobreviventes. Perigo elevado, recompensas raras.",
        startsAt = "2026-07-25T20:00:00+01:00",
        location = "DEPOSITO MUNICIPAL",
        banner = "media/ui/REFZ07_EVE/event_expedicao.png",
    },
    {
        id = "comboio",
        kind = "evento",
        title = "COMBOIO DE SUPRIMENTOS",
        description = "Defenda o comboio e garanta recursos vitais para todos.",
        startsAt = "2026-07-31T18:00:00+01:00",
        location = "POSTO DE GASOLINA, ROTA SUL",
        banner = "media/ui/REFZ07_EVE/event_comboio.png",
    },
}

REFZ07_EVE.Updates = {
    { date = "26/07/2026", kind = "NOVIDADE", title = "Calendario e configuracoes", description = "Grade mensal com eventos e avisos por dia, aba de configuracoes e aviso de chat antes de cada evento." },
    { date = "21/07/2026", kind = "NOVIDADE", title = "Eventos e resgates", description = "Novo painel de resgates diarios, calendario e noticias do servidor." },
    { date = "21/07/2026", kind = "CORRECAO", title = "Interface", description = "Melhorias de navegacao e leitura em diferentes resolucoes." },
}

function REFZ07_EVE.getReward(day)
    for _, reward in ipairs(REFZ07_EVE.DailyRewards) do
        if reward.day == day then return reward end
    end
    return nil
end

function REFZ07_EVE.getCampaignLength()
    return #REFZ07_EVE.DailyRewards
end

function REFZ07_EVE.getMonthlyReward(day)
    for _, reward in ipairs(REFZ07_EVE.MonthlyRewards or {}) do
        if reward.day == day then return reward end
    end
    return nil
end

function REFZ07_EVE.getMonthlyLength()
    return #(REFZ07_EVE.MonthlyRewards or {})
end

-- Parses "YYYY-MM-DDTHH:MM:SS" (optionally with a +HH:MM/Z suffix) into an
-- epoch. The suffix is currently informational only: fields are read as the
-- server machine's own local clock, which is fine as long as the server and
-- its players are all in roughly the same timezone. Returns nil on bad input
-- instead of raising, since this runs on data admins hand-edit in the ini.
function REFZ07_EVE.parseIso8601(value)
    local s = tostring(value or "")
    local y, mo, d, h, mi, se = s:match("^(%d%d%d%d)-(%d%d)-(%d%d)T(%d%d):(%d%d):(%d%d)")
    if not y then return nil end
    local ok, epoch = pcall(os.time, {
        year = tonumber(y), month = tonumber(mo), day = tonumber(d),
        hour = tonumber(h), min = tonumber(mi), sec = tonumber(se),
    })
    if not ok then return nil end
    return epoch
end

-- Shared duration formatter used for both the daily-reward cooldown and
-- event countdowns, so the two never drift into different wordings.
function REFZ07_EVE.formatDuration(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    local days = math.floor(seconds / 86400)
    local hours = math.floor((seconds % 86400) / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    if days > 0 then return string.format("%dD %02dH", days, hours) end
    if hours > 0 then return string.format("%dH %02dM", hours, minutes) end
    return string.format("%dM", math.max(1, minutes))
end
