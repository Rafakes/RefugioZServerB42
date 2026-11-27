-- ============================================================
-- FactionsZ_Client.lua - Client bootstrap and server command handling
-- Mod: Factions Z | Build 42
--
-- Loads before the other client files alphabetically, so everything it touches
-- from them is referenced at runtime (inside handlers), never at load time.
-- ============================================================

FactionsZ = FactionsZ or {}
FactionsZ.Client = FactionsZ.Client or {}

-- Unread messages, kept up to date by every Ranking/Mail reply and by
-- "MailNotice". The HUD button draws it as a badge.
FactionsZ.Client.unread = 0

local function toast(text, kind)
    if RZUI and RZUI.Toast and RZUI.Toast.show then
        RZUI.Toast.show(text, kind or "info")
    end
end
FactionsZ.Client.toast = toast

local function setUnread(n)
    FactionsZ.Client.unread = math.max(0, tonumber(n) or 0)
    if FactionsZ_Window and FactionsZ_Window.onUnreadChanged then FactionsZ_Window.onUnreadChanged() end
end

-- Text of a "Result" reply (see handlers in FactionsZ_50_Server.lua).
local RESULT_TEXT = {
    request_sent           = { "good", "Pedido enviado para %1. O lider vai analisar." },
    declined               = { "info", "Recusado." },
    invite_sent            = { "good", "Convite enviado para %1. Ele precisa aceitar na tela do jogo." },
    invite_mailed          = { "good", "Convite de recrutamento enviado para %1." },
    invite_accepted_wait   = { "good", "Aceito. O lider de %1 vai enviar o convite do jogo em instantes." },
    invite_accepted_queued = { "good", "Aceito. O lider de %1 esta offline e vai confirmar quando voltar." },
    profile_saved          = { "good", "Perfil da faccao salvo." },
    mail_deleted           = { "info", "Mensagem apagada." },
    cooldown               = { "warn", "Voce saiu de uma faccao ha pouco. Aguarde mais %1 h." },
    target_cooldown        = { "warn", "%1 saiu de uma faccao ha pouco e ainda nao pode ser recrutado." },
    applicant_cooldown     = { "warn", "%1 saiu de uma faccao ha pouco e ainda nao pode entrar em outra." },
    not_recruiting         = { "bad", "Esta faccao nao esta recrutando agora." },
    already_in_faction     = { "bad", "Voce ja esta em uma faccao." },
    applicant_in_faction   = { "bad", "Esse jogador ja entrou em uma faccao." },
    target_in_faction      = { "bad", "%1 ja esta em uma faccao." },
    faction_gone           = { "bad", "Essa faccao nao existe mais." },
    not_owner              = { "bad", "Somente o lider da faccao pode fazer isso." },
    not_manager            = { "bad", "Somente o lider ou os oficiais da faccao podem fazer isso." },
    not_member             = { "bad", "Esse jogador nao e membro da faccao." },
    officer_set            = { "good", "%1 agora e oficial da faccao." },
    officer_removed        = { "info", "%1 deixou de ser oficial." },
    too_many_officers      = { "warn", "Limite de %1 oficiais atingido." },
    approved_queued        = { "good", "Aprovado. O lider precisa estar online para enviar o convite oficial de %1." },
    seek_posted            = { "good", "Anuncio publicado no quadro Procuro faccao." },
    seek_removed           = { "info", "Anuncio retirado." },
    goal_set               = { "good", "Meta semanal definida: %1 zumbis por membro." },
    goal_off               = { "info", "Meta semanal removida." },
    bad_goal               = { "bad", "Meta invalida." },
    prizes_claimed         = { "good", "Premios recebidos no inventario!" },
    no_prizes              = { "info", "Voce nao tem premios para receber." },
    deposited              = { "good", "Voce depositou %1 no cofre da faccao." },
    slot_bought            = { "good", "Vaga comprada! A faccao agora comporta %1 membros." },
    not_enough_money       = { "bad", "Voce nao tem esse dinheiro no inventario." },
    not_enough_funds       = { "warn", "O cofre nao tem saldo para a vaga (faltam %1)." },
    slots_max              = { "info", "A faccao ja tem o maximo de %1 vagas." },
    slots_off              = { "info", "O limite de vagas esta desligado neste servidor." },
    faction_full           = { "warn", "A faccao esta cheia (%1 vagas). Compre vagas no cofre." },
    bad_amount             = { "bad", "Valor invalido." },
    no_faction             = { "bad", "Voce nao esta em uma faccao." },
    prizes_claimed_bank    = { "good", "Premios resgatados: %1 depositados na sua conta do banco." },
    prize_set              = { "good", "Premiacao semanal definida: %1 retidos no cofre." },
    prize_off              = { "info", "Premiacao semanal removida; o dinheiro voltou ao cofre." },
    prize_max              = { "warn", "Cada lugar paga no maximo %1." },
    prize_funds            = { "warn", "O cofre nao tem saldo para essa premiacao (faltam %1)." },
    prize_disabled         = { "info", "A premiacao semanal esta desligada neste servidor." },
    not_admin              = { "bad", "Somente administradores do servidor." },
    bad_prize              = { "bad", "Premio %1 invalido: %2 (confira o nome do item)." },
    season_cfg_saved       = { "good", "Configuracao da temporada salva." },
    season_cfg_reset       = { "info", "Temporada de volta ao padrao do Sandbox." },
    season_ended_now       = { "good", "Temporada encerrada; premios entregues as faccoes vencedoras." },
    season_off             = { "info", "As temporadas estao desligadas (duracao 0)." },
    mail_gone              = { "bad", "Essa mensagem nao existe mais." },
    duplicate              = { "warn", "Ja existe um pedido ou convite pendente." },
    too_many               = { "warn", "Limite de pedidos ou convites pendentes atingido." },
    bad_name               = { "bad", "Nome de jogador invalido." },
    applicant_offline      = { "warn", "%1 esta offline. Tente quando ele estiver online." },
}

local function onResult(args)
    local code = tostring(args.code or "")
    local info = RESULT_TEXT[code]
    local arg = args.who or args.fname or args.hours
    if code == "deposited" or code == "prizes_claimed_bank" then arg = FactionsZ.formatMoney(args.who) end
    local text
    if code == "bad_prize" then
        text = FactionsZ.txt("UI_FactionsZ_R_bad_prize", info and info[2] or code, args.hours, args.who)
    else
        text = FactionsZ.txt("UI_FactionsZ_R_" .. code, info and info[2] or code, arg)
    end
    toast(text, (info and info[1]) or (args.ok and "good" or "bad"))
    if FactionsZ_Window and FactionsZ_Window.onResult then FactionsZ_Window.onResult(args) end
end

-- The server asks the OWNER's client to send the engine's own faction invite
-- (the engine only lets the owner do it, and checks it again on its side).
local function onDoInvite(args)
    local player = getPlayer()
    local target = tostring(args.target or "")
    if not player or target == "" then return end
    FactionsZ.Client.inviteFromMod = true      -- the server already checked the slots
    local ok, err = pcall(function()
        local faction = Faction.getPlayerFaction(player)
        if faction and sendFactionInvite then
            sendFactionInvite(faction, player:getUsername(), target)
        end
    end)
    FactionsZ.Client.inviteFromMod = false
    if not ok then print("[FactionsZ] ERRO ao enviar convite nativo: " .. tostring(err)) end
end

-- The engine's own faction screen can still invite anybody. When the player's
-- faction is full (known from the last ranking reply) that invite is stopped here;
-- the mod's own invites are checked by the server and pass through.
local function installInviteGuard()
    if FactionsZ.Client.guardInstalled or type(sendFactionInvite) ~= "function" then return end
    local original = sendFactionInvite
    FactionsZ.Client.guardInstalled = true
    sendFactionInvite = function(...)
        if FactionsZ.Client.slotFull and not FactionsZ.Client.inviteFromMod then
            toast(FactionsZ.txt("UI_FactionsZ_R_faction_full_ui",
                "A faccao esta cheia. Compre vagas no cofre da faccao antes de convidar."), "warn")
            return
        end
        return original(...)
    end
end

-- A faction event pushed to its online members (see FactionsZ_15_Notify.lua).
local NOTICE_TEXT = {
    joined       = "%1 entrou na faccao.",
    left         = "%1 saiu da faccao.",
    promoted     = "A faccao subiu para a liga %1!",
    demoted      = "A faccao caiu para a liga %1.",
    officer_on   = "%1 agora e oficial da faccao.",
    officer_off  = "%1 deixou de ser oficial.",
    achievement  = "Nova conquista da faccao: %1!",
    achievements = "A faccao ganhou %1 conquistas novas!",
    goal_set     = "Meta semanal da faccao: %1 zumbis por membro.",
    goal_off     = "A meta semanal da faccao foi removida.",
    goal_done    = "%1 cumpriu a meta semanal!",
    goal_self    = "Voce cumpriu a meta semanal de %1 zumbis!",
    week_end     = "Semana encerrada: %1 membros cumpriram a meta.",
    season       = "Temporada encerrada: a faccao ficou em %1o lugar!",
    prize        = "Voce ganhou premios da temporada (%1o lugar)! Receba no Ranking.",
    deposit      = "%1 depositou %2 no cofre da faccao.",
    slot         = "O cofre comprou uma vaga: a faccao agora comporta %1 membros.",
    prize_set    = "Premiacao semanal definida: %1 retidos no cofre.",
    prize_off    = "A premiacao semanal da faccao foi removida.",
    prize_end    = "A premiacao semanal terminou: o cofre nao tem saldo para a proxima semana (%1).",
    weekly_prize = "%1 foi o destaque da semana na faccao!",
    wprize       = "Voce ganhou o premio da semana (%1o lugar: %2)! Receba no Ranking.",
}

local NOTICE_KIND = {
    joined = "info", left = "info", promoted = "good", demoted = "warn",
    officer_on = "info", officer_off = "info", achievement = "good", achievements = "good",
    goal_set = "info", goal_off = "info", goal_done = "good", goal_self = "good", week_end = "info",
    season = "good", prize = "good", deposit = "info", slot = "good",
    prize_set = "info", prize_off = "info", prize_end = "warn", weekly_prize = "good", wprize = "good",
}

local function onFactionNotice(args)
    local kind = tostring(args.kind or "")
    local fallback = NOTICE_TEXT[kind]
    if not fallback then return end
    local who = tostring(args.who or "")
    if kind == "promoted" or kind == "demoted" then who = FactionsZ.tierName(who)
    elseif kind == "achievement" then who = FactionsZ.achName(who)
    elseif kind == "season" then who = who:match(":(%d+)$") or who end
    local text
    if kind == "wprize" then
        -- "place:amount"
        local place, amount = who:match("^(%d+):(%d+)$")
        text = FactionsZ.txt("UI_FactionsZ_FNotice_wprize", fallback, place or who, FactionsZ.formatMoney(amount))
    elseif kind == "prize_set" or kind == "prize_end" then
        text = FactionsZ.txt("UI_FactionsZ_FNotice_" .. kind, fallback, FactionsZ.formatMoney(who))
    elseif kind == "deposit" then
        -- "name:amount"
        local name, amount = who:match("^(.-):(%d+)$")
        text = FactionsZ.txt("UI_FactionsZ_FNotice_deposit", fallback, name or who, FactionsZ.formatMoney(amount))
    else
        text = FactionsZ.txt("UI_FactionsZ_FNotice_" .. kind, fallback, who)
    end
    toast(text, NOTICE_KIND[kind] or "info")
    -- Keep an open window honest: the faction data just changed.
    if FactionsZ_Window and FactionsZ_Window.onFactionNotice then FactionsZ_Window.onFactionNotice(args) end
end

local function onServerCommand(module, command, args)
    if module ~= FactionsZ.MODULE then return end
    args = args or {}

    if (command == "Ranking" or command == "Faction") and FactionsZ.Nameplate and FactionsZ.Nameplate.learn then
        pcall(FactionsZ.Nameplate.learn, args)
    end

    if command == "Ranking" then
        FactionsZ.Client.slotFull = args.mine ~= nil and args.mine.full == true
        setUnread(args.unread)
        if FactionsZ_Window and FactionsZ_Window.onRanking then FactionsZ_Window.onRanking(args) end
    elseif command == "Faction" then
        if FactionsZ_Window and FactionsZ_Window.onFaction then FactionsZ_Window.onFaction(args) end
    elseif command == "Mail" then
        setUnread(args.unread)
        if FactionsZ.Client.loginCheck then
            FactionsZ.Client.loginCheck = nil
            if (args.unread or 0) > 0 then
                toast(FactionsZ.txt("UI_FactionsZ_Notice_login", "Voce tem %1 mensagem(ns) nao lida(s) na caixa de faccoes.", args.unread), "info")
            end
            if (args.prizes or 0) > 0 then
                toast(FactionsZ.txt("UI_FactionsZ_Notice_prizes", "Voce tem premios de temporada esperando no Ranking de faccoes."), "good")
            end
        end
        if FactionsZ_Window and FactionsZ_Window.onMail then FactionsZ_Window.onMail(args) end
    elseif command == "Admin" then
        if FactionsZ_Window and FactionsZ_Window.onAdmin then FactionsZ_Window.onAdmin(args) end
    elseif command == "Vault" then
        if FactionsZ_Window and FactionsZ_Window.onVault then FactionsZ_Window.onVault(args) end
    elseif command == "Seekers" then
        if FactionsZ_Window and FactionsZ_Window.onSeekers then FactionsZ_Window.onSeekers(args) end
    elseif command == "Crests" then
        if FactionsZ.Nameplate and FactionsZ.Nameplate.onCrests then FactionsZ.Nameplate.onCrests(args) end
    elseif command == "FactionNotice" then
        onFactionNotice(args)
    elseif command == "Result" then
        onResult(args)
    elseif command == "DoInvite" then
        onDoInvite(args)
    elseif command == "MailNotice" then
        setUnread(FactionsZ.Client.unread + 1)
        local kind = tostring(args.kind or "info")
        local text = FactionsZ.txt("UI_FactionsZ_Notice_" .. kind, "Nova mensagem na caixa de entrada de faccoes.", args.from)
        toast(text, "info")
        if FactionsZ_Window and FactionsZ_Window.onMailNotice then FactionsZ_Window.onMailNotice() end
    end
end

Events.OnServerCommand.Add(onServerCommand)

-- ------------------------------------------------------------
-- Bootstrap: HUD button, and one small mail query a few seconds after login so
-- the badge is right before the player ever opens the window.
-- ------------------------------------------------------------

local function ensureHUD()
    if not getPlayer() then return end
    if FactionsZ.createHUDButton then FactionsZ.createHUDButton() end
end

local initialTicks = 0
local function initialMailCheck()
    initialTicks = initialTicks + 1
    if initialTicks < 300 then return end
    Events.OnTick.Remove(initialMailCheck)
    local player = getPlayer()
    if player then
        FactionsZ.Client.loginCheck = true
        sendClientCommand(player, FactionsZ.MODULE, "RequestMail", {})
    end
end

local function onGameStart()
    ensureHUD()
    installInviteGuard()
    initialTicks = 0
    Events.OnTick.Add(initialMailCheck)
end

if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(ensureHUD) end
if Events.OnGameStart then Events.OnGameStart.Add(onGameStart) end

print("[FactionsZ] FactionsZ_Client.lua carregado.")
