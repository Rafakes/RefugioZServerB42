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
