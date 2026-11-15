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
    local text = FactionsZ.txt("UI_FactionsZ_R_" .. code, info and info[2] or code, arg)
    toast(text, (info and info[1]) or (args.ok and "good" or "bad"))
    if FactionsZ_Window and FactionsZ_Window.onResult then FactionsZ_Window.onResult(args) end
end

-- The server asks the OWNER's client to send the engine's own faction invite
-- (the engine only lets the owner do it, and checks it again on its side).
local function onDoInvite(args)
    local player = getPlayer()
    local target = tostring(args.target or "")
    if not player or target == "" then return end
    local ok, err = pcall(function()
        local faction = Faction.getPlayerFaction(player)
        if faction and sendFactionInvite then
            sendFactionInvite(faction, player:getUsername(), target)
        end
    end)
    if not ok then print("[FactionsZ] ERRO ao enviar convite nativo: " .. tostring(err)) end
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
}

local NOTICE_KIND = {
    joined = "info", left = "info", promoted = "good", demoted = "warn",
    officer_on = "info", officer_off = "info", achievement = "good", achievements = "good",
}

local function onFactionNotice(args)
    local kind = tostring(args.kind or "")
    local fallback = NOTICE_TEXT[kind]
    if not fallback then return end
    local who = tostring(args.who or "")
    if kind == "promoted" or kind == "demoted" then who = FactionsZ.tierName(who)
    elseif kind == "achievement" then who = FactionsZ.achName(who) end
    toast(FactionsZ.txt("UI_FactionsZ_FNotice_" .. kind, fallback, who), NOTICE_KIND[kind] or "info")
    -- Keep an open window honest: the faction data just changed.
    if FactionsZ_Window and FactionsZ_Window.onFactionNotice then FactionsZ_Window.onFactionNotice(args) end
end

local function onServerCommand(module, command, args)
    if module ~= FactionsZ.MODULE then return end
    args = args or {}

    if command == "Ranking" then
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
        end
        if FactionsZ_Window and FactionsZ_Window.onMail then FactionsZ_Window.onMail(args) end
    elseif command == "Seekers" then
        if FactionsZ_Window and FactionsZ_Window.onSeekers then FactionsZ_Window.onSeekers(args) end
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
    initialTicks = 0
    Events.OnTick.Add(initialMailCheck)
end

if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(ensureHUD) end
if Events.OnGameStart then Events.OnGameStart.Add(onGameStart) end

print("[FactionsZ] FactionsZ_Client.lua carregado.")
