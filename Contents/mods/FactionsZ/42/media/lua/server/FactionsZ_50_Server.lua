-- ============================================================
-- FactionsZ_50_Server.lua - Client command router (server)
-- Mod: Factions Z | Build 42
--
-- Performance contract (same as RankingZ):
--   * The ranking is built only when a client asks and is cached.
--   * Nothing is broadcast. The only unsolicited packets are one tiny
--     "MailNotice" to the recipient of a new message.
--   * Per (player, command) cooldown; unknown commands share ONE cooldown key.
--
-- Every permission is re-checked here: the client hides buttons, the server
-- decides. "Owner" always means the engine's own faction owner.
-- ============================================================

if isClient() then return end

FactionsZ = FactionsZ or {}
FactionsZ.Server = FactionsZ.Server or {}
local S = FactionsZ.Server

local Roster = FactionsZ.Roster
local Mail = FactionsZ.Mail

local function nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

local function usernameOf(player)
    return tostring(player and player:getUsername() or "")
end

local function lowerOf(player)
    return string.lower(usernameOf(player))
end

local function reply(player, ok, code, extra)
    local args = extra or {}
    args.ok = ok
    args.code = code
    sendServerCommand(player, FactionsZ.MODULE, "Result", args)
end

-- The faction the player OWNS (entry) or nil.
local function ownedFaction(player)
    local entry = Roster.userFaction(usernameOf(player))
    if entry and Roster.isOwner(usernameOf(player), entry) then return entry end
    return nil
end

-- The faction the player can MANAGE (owner or officer): entry, role, or nil.
local function managedFaction(player)
    return Roster.managerOf(usernameOf(player))
end

local function notify(targetLower, kind, from)
    local target = Roster.findOnline(targetLower)
    if target then
        sendServerCommand(target, FactionsZ.MODULE, "MailNotice", { kind = kind, from = from })
    end
end

-- Notice for the owner and every officer of `entry` (the ones who read its box).
local function notifyManagers(entry, kind, from)
    notify(entry.ownerLower, kind, from)
    local rec = FactionsZ.Tracker.factionRec(entry.key)
    for lower in pairs(rec and rec.officers or {}) do
        if lower ~= entry.ownerLower and entry.memberSet[lower] then notify(lower, kind, from) end
    end
end

local function ceilHours(seconds)
    return math.max(1, math.ceil((tonumber(seconds) or 0) / 3600))
end

-- Safe username text for the invite target.
local function cleanName(value)
    local s = FactionsZ.clipText(value, 40)
    if #s < 2 then return nil end
    return s
end

-- ------------------------------------------------------------
-- Commands
-- ------------------------------------------------------------

local handlers = {}

-- Crest + colour of every faction, keyed by lowercase faction name, for the crest drawn
-- before the [tag] above players' heads (client/FactionsZ_Nameplate.lua). Styles are
-- resolved here because the default style depends on the faction key (zrzId), which
-- clients do not know.
local function crestMap()
    local d = FactionsZ.Tracker.data()
    local map = {}
    for _, entry in ipairs(FactionsZ.Roster.read().list) do
        local rec = d.factions[entry.key]
        local s = FactionsZ.cleanStyle(rec and rec.style, entry.key)
        map[string.lower(entry.name)] = { e = s.e, c = s.c, h = s.h }
    end
    return map
end

handlers.RequestCrests = function(player)
    sendServerCommand(player, FactionsZ.MODULE, "Crests", { map = crestMap() })
end

handlers.RequestRanking = function(player, args)
    local payload = FactionsZ.Ranking.bundle(player, FactionsZ.cleanFilter(args and args.filter))
    local lower = lowerOf(player)
    local managed = managedFaction(player)
    payload.cooldownS = Mail.cooldownRemaining(lower)
    payload.unread = Mail.unread(lower, managed and managed.key or nil)
    sendServerCommand(player, FactionsZ.MODULE, "Ranking", payload)
end

handlers.RequestFaction = function(player, args)
    local key = tostring(args.key or "")
    if key == "" or #key > 120 then return end
    local detail = FactionsZ.Ranking.detail(player, key)
    if not detail then
        reply(player, false, "faction_gone")
        return
    end
    sendServerCommand(player, FactionsZ.MODULE, "Faction", detail)
end

handlers.RequestMail = function(player)
    local lower = lowerOf(player)
    local managed = managedFaction(player)
    local items, unread = Mail.listFor(lower, managed and managed.key or nil)
    sendServerCommand(player, FactionsZ.MODULE, "Mail", {
        items = items, unread = unread, isOwner = managed ~= nil, cooldownS = Mail.cooldownRemaining(lower),
        prizes = FactionsZ.Season and FactionsZ.Season.pendingCount(lower) or 0,
    })
end

handlers.MarkRead = function(player)
    local managed = managedFaction(player)
    Mail.markAllRead(lowerOf(player), managed and managed.key or nil)
end

-- A player asks a recruiting faction to take them in.
handlers.SendJoinRequest = function(player, args)
    local lower = lowerOf(player)
    local roster = FactionsZ.Tracker.refresh(false)
    if roster.byUser[lower] then return reply(player, false, "already_in_faction") end

    local left = Mail.cooldownRemaining(lower)
    if left > 0 then return reply(player, false, "cooldown", { hours = ceilHours(left) }) end

    local key = tostring(args.key or "")
    local entry = roster.byKey[key]
    local rec = entry and FactionsZ.Tracker.factionRec(key) or nil
    if not entry or not rec then return reply(player, false, "faction_gone") end
    if rec.recruiting ~= true then return reply(player, false, "not_recruiting") end
    if not FactionsZ.Vault.hasRoom(entry) then
        return reply(player, false, "faction_full", { hours = FactionsZ.Vault.capacity(entry) })
    end

    local pending, toThis = Mail.pendingFrom(lower, key)
    if toThis then return reply(player, false, "duplicate") end
    if pending >= FactionsZ.MAX_PENDING_REQUESTS_PER_USER then return reply(player, false, "too_many") end

    Mail.add(Mail.factionBox(key), {
        kind = "request", from = usernameOf(player), fkey = key, fname = entry.name,
        text = FactionsZ.clipText(args.text, FactionsZ.TEXT_MAX.request),
    })
    notifyManagers(entry, "request", usernameOf(player))
    reply(player, true, "request_sent", { fname = entry.name })
end

-- The owner or an officer answers a join request. Only the OWNER's client can send
-- the engine's invite, so an officer's approval is carried out through the
-- owner's client when they are online, and otherwise waits (pre-approved) in the
-- faction box until the owner logs in.
handlers.AnswerRequest = function(player, args)
    local entry, role = managedFaction(player)
    if not entry then return reply(player, false, "not_manager") end

    local boxKey = Mail.factionBox(entry.key)
    local m = Mail.find(boxKey, args.id)
    if not m or m.kind ~= "request" then return reply(player, false, "mail_gone") end

    local applicant = tostring(m.from or "")
    local applicantLower = string.lower(applicant)

    if args.accept ~= true then
        Mail.remove(boxKey, m.id)
        Mail.add(Mail.userBox(applicantLower), {
            kind = "declined", from = usernameOf(player), fkey = entry.key, fname = entry.name, text = "",
        })
        notify(applicantLower, "declined", entry.name)
        return reply(player, true, "declined")
    end

    local roster = FactionsZ.Tracker.refresh(false)
    if roster.byUser[applicantLower] then
        Mail.remove(boxKey, m.id)
        return reply(player, false, "applicant_in_faction")
    end
    if Mail.cooldownRemaining(applicantLower) > 0 then
        return reply(player, false, "applicant_cooldown", { who = applicant })
    end
    if not FactionsZ.Vault.hasRoom(entry) then
        return reply(player, false, "faction_full", { hours = FactionsZ.Vault.capacity(entry) })
    end
    -- The engine's invitation reaches online players only.
    if not Roster.findOnline(applicantLower) then
        return reply(player, false, "applicant_offline", { who = applicant })
    end

    local ownerPlayer = (role == "owner") and player or Roster.findOnline(entry.ownerLower)
    if not ownerPlayer then
        -- Officer approving while the owner is away: keep it, flagged, for the owner.
        m.approvedBy = usernameOf(player)
        m.read = false
        return reply(player, true, "approved_queued", { who = applicant })
    end

    Mail.remove(boxKey, m.id)
    Mail.add(Mail.userBox(applicantLower), {
        kind = "accepted", from = usernameOf(player), fkey = entry.key, fname = entry.name, text = "",
    })
    notify(applicantLower, "accepted", entry.name)
    sendServerCommand(ownerPlayer, FactionsZ.MODULE, "DoInvite", { target = applicant })
    reply(player, true, "invite_sent", { who = applicant })
end

-- The owner edits the whole public profile; an officer only the recruitment
-- message and the "recruiting" switch.
handlers.SetProfile = function(player, args)
    local entry, role = managedFaction(player)
    if not entry then return reply(player, false, "not_manager") end
    local rec = FactionsZ.Tracker.factionRec(entry.key, entry)
    rec.msg = FactionsZ.clipText(args.msg, FactionsZ.TEXT_MAX.msg)
    rec.recruiting = args.recruiting == true
    if role == "owner" then
        rec.desc = FactionsZ.clipText(args.desc, FactionsZ.TEXT_MAX.desc)
        if args.emblem ~= nil or args.color ~= nil or args.hue ~= nil then
            local before = FactionsZ.cleanStyle(rec.style, entry.key)
            rec.style = FactionsZ.cleanStyle({ e = args.emblem, c = args.color, h = args.hue }, entry.key)
            if before.e ~= rec.style.e or before.c ~= rec.style.c or before.h ~= rec.style.h then
                -- Everyone redraws the crest above this faction's members.
                sendServerCommand(FactionsZ.MODULE, "Crests", { map = crestMap() })
            end
        end
    end
    FactionsZ.Ranking.invalidate()
    reply(player, true, "profile_saved")
end

-- The owner or an officer sets the weekly zombie goal (0 = no goal).
handlers.SetGoal = function(player, args)
    local entry = managedFaction(player)
    if not entry then return reply(player, false, "not_manager") end
    local target = math.floor(tonumber(args.target) or -1)
    if target ~= 0 and not FactionsZ.isGoalOption(target) then return reply(player, false, "bad_goal") end
    if not FactionsZ.Season.setGoal(entry, target, usernameOf(player)) then return reply(player, false, "bad_goal") end
    FactionsZ.Ranking.invalidate()
    reply(player, true, target == 0 and "goal_off" or "goal_set", { who = target })
end

-- ------------------------------------------------------------
-- Faction vault and slots
-- ------------------------------------------------------------

handlers.RequestVault = function(player)
    local entry = Roster.userFaction(usernameOf(player))
    if not entry then return reply(player, false, "no_faction") end
    sendServerCommand(player, FactionsZ.MODULE, "Vault", FactionsZ.Vault.info(player, entry))
end

handlers.Deposit = function(player, args)
    local ok, code, extra = FactionsZ.Vault.deposit(player, args.amount)
    if ok then FactionsZ.Ranking.invalidate() end
    reply(player, ok, code, extra)
end

-- The owner or an officer sets (or removes) the weekly contribution prize. The money
-- is taken out of the vault and held until the week closes.
handlers.SetWeeklyPrize = function(player, args)
    local entry = managedFaction(player)
    if not entry then return reply(player, false, "not_manager") end
    local ok, code, extra = FactionsZ.Vault.setPrize(entry, args, usernameOf(player))
    if ok then FactionsZ.Ranking.invalidate() end
    reply(player, ok, code, extra)
end

handlers.BuySlot = function(player)
    local ok, code, extra = FactionsZ.Vault.buySlot(player)
    if ok then FactionsZ.Ranking.invalidate() end
    reply(player, ok, code, extra)
end

-- ------------------------------------------------------------
-- Admin: season setup (every command re-checks the access level)
-- ------------------------------------------------------------

handlers.RequestAdmin = function(player)
    if not FactionsZ.Season.isAdmin(player) then return reply(player, false, "not_admin") end
    sendServerCommand(player, FactionsZ.MODULE, "Admin", FactionsZ.Season.adminInfo())
end

handlers.SetSeasonConfig = function(player, args)
    if not FactionsZ.Season.isAdmin(player) then return reply(player, false, "not_admin") end
    local ok, code, extra
    if args.reset == true then
        ok, code, extra = FactionsZ.Season.resetConfig()
    else
        ok, code, extra = FactionsZ.Season.setConfig(args)
    end
    if ok then
        print("[FactionsZ] ADMIN " .. usernameOf(player) .. ": " .. code)
        FactionsZ.Ranking.invalidate()
        sendServerCommand(player, FactionsZ.MODULE, "Admin", FactionsZ.Season.adminInfo())
    end
    reply(player, ok, code, extra)
end

handlers.EndSeasonNow = function(player)
    if not FactionsZ.Season.isAdmin(player) then return reply(player, false, "not_admin") end
    local ok, code, extra = FactionsZ.Season.endNow()
    if ok then
        print("[FactionsZ] ADMIN " .. usernameOf(player) .. ": temporada encerrada na mao")
        sendServerCommand(player, FactionsZ.MODULE, "Admin", FactionsZ.Season.adminInfo())
    end
    reply(player, ok, code, extra)
end

-- A player collects the season prizes waiting for them.
-- Money goes to the bank account when the economy mod is there (see Season.claim).
handlers.ClaimPrizes = function(player)
    local count, banked = FactionsZ.Season.claim(player)
    if count <= 0 then return reply(player, false, "no_prizes") end
    if (banked or 0) > 0 then
        return reply(player, true, "prizes_claimed_bank", { who = banked, count = count })
    end
    reply(player, true, "prizes_claimed", { who = count })
end

-- The owner appoints or removes an officer (a member, never the owner).
handlers.SetOfficer = function(player, args)
    local owned = ownedFaction(player)
    if not owned then return reply(player, false, "not_owner") end

    local targetLower = string.lower(FactionsZ.clipText(args.target, 40))
    if targetLower == "" or targetLower == owned.ownerLower or not owned.memberSet[targetLower] then
        return reply(player, false, "not_member")
    end
    local rec = FactionsZ.Tracker.factionRec(owned.key, owned)
    rec.officers = rec.officers or {}

    -- The display name of the member, for the history.
    local display = targetLower
    for _, name in ipairs(owned.members) do
        if string.lower(name) == targetLower then display = name end
    end

    if args.on == true then
        if rec.officers[targetLower] then return reply(player, true, "officer_set", { who = display }) end
        local count = 0
        for _ in pairs(rec.officers) do count = count + 1 end
        if count >= FactionsZ.MAX_OFFICERS then
            return reply(player, false, "too_many_officers", { hours = FactionsZ.MAX_OFFICERS })
        end
        rec.officers[targetLower] = true
        FactionsZ.Tracker.addHistory(owned.key, "officer_on", display)
        reply(player, true, "officer_set", { who = display })
    else
        if not rec.officers[targetLower] then return reply(player, true, "officer_removed", { who = display }) end
        rec.officers[targetLower] = nil
        FactionsZ.Tracker.addHistory(owned.key, "officer_off", display)
        reply(player, true, "officer_removed", { who = display })
    end
    FactionsZ.Ranking.invalidate()
end

-- The owner or an officer recruits a named player by mail.
handlers.SendInvite = function(player, args)
    local owned = managedFaction(player)
    if not owned then return reply(player, false, "not_manager") end

    local target = cleanName(args.target)
    if not target then return reply(player, false, "bad_name") end
    local targetLower = string.lower(target)
    if targetLower == lowerOf(player) then return reply(player, false, "bad_name") end

    if not FactionsZ.Vault.hasRoom(owned) then
        return reply(player, false, "faction_full", { hours = FactionsZ.Vault.capacity(owned) })
    end
    local roster = FactionsZ.Tracker.refresh(false)
    if roster.byUser[targetLower] then return reply(player, false, "target_in_faction", { who = target }) end
    if Mail.cooldownRemaining(targetLower) > 0 then return reply(player, false, "target_cooldown", { who = target }) end

    local total, toTarget = Mail.invitesFrom(owned.key, targetLower)
    if toTarget then return reply(player, false, "duplicate") end
    if total >= 10 then return reply(player, false, "too_many") end

    Mail.add(Mail.userBox(targetLower), {
        kind = "invite", from = usernameOf(player), fkey = owned.key, fname = owned.name,
        text = FactionsZ.clipText(args.text, FactionsZ.TEXT_MAX.invite),
    })
    notify(targetLower, "invite", owned.name)
    reply(player, true, "invite_mailed", { who = target })
end

-- A player answers a recruitment invitation from their own box.
handlers.AnswerInvite = function(player, args)
    local lower = lowerOf(player)
    local boxKey = Mail.userBox(lower)
    local m = Mail.find(boxKey, args.id)
    if not m or m.kind ~= "invite" then return reply(player, false, "mail_gone") end

    if args.accept ~= true then
        Mail.remove(boxKey, m.id)
        return reply(player, true, "declined")
    end

    local roster = FactionsZ.Tracker.refresh(false)
    if roster.byUser[lower] then return reply(player, false, "already_in_faction") end
    local left = Mail.cooldownRemaining(lower)
    if left > 0 then return reply(player, false, "cooldown", { hours = ceilHours(left) }) end

    local entry = roster.byKey[m.fkey]
    if not entry then
        Mail.remove(boxKey, m.id)
        return reply(player, false, "faction_gone")
    end
    if not FactionsZ.Vault.hasRoom(entry) then
        return reply(player, false, "faction_full", { hours = FactionsZ.Vault.capacity(entry) })
    end

    Mail.remove(boxKey, m.id)
    local owner = Roster.findOnline(entry.ownerLower)
    if owner then
        sendServerCommand(owner, FactionsZ.MODULE, "DoInvite", { target = usernameOf(player) })
        reply(player, true, "invite_accepted_wait", { fname = entry.name })
    else
        -- Owner offline: park a pre-approved request, one click for them later.
        Mail.add(Mail.factionBox(entry.key), {
            kind = "request", pre = true, from = usernameOf(player), fkey = entry.key, fname = entry.name,
            text = FactionsZ.clipText(m.text, FactionsZ.TEXT_MAX.request),
        })
        notifyManagers(entry, "request", usernameOf(player))
        reply(player, true, "invite_accepted_queued", { fname = entry.name })
    end
end

handlers.DeleteMail = function(player, args)
    local lower = lowerOf(player)
    if args.box == "faction" then
        local managed = managedFaction(player)
        if not managed then return reply(player, false, "not_manager") end
        Mail.remove(Mail.factionBox(managed.key), args.id)
    else
        Mail.remove(Mail.userBox(lower), args.id)
    end
    reply(player, true, "mail_deleted")
end

-- ------------------------------------------------------------
-- "Procuro faccao" board
-- ------------------------------------------------------------

handlers.RequestSeekers = function(player)
    local lower = lowerOf(player)
    local roster = FactionsZ.Tracker.refresh(false)
    sendServerCommand(player, FactionsZ.MODULE, "Seekers", {
        items = FactionsZ.Seek.list(),
        mine = FactionsZ.Seek.has(lower),
        inFaction = roster.byUser[lower] ~= nil,
        cooldownS = Mail.cooldownRemaining(lower),
    })
end

handlers.PostSeek = function(player, args)
    local lower = lowerOf(player)
    local roster = FactionsZ.Tracker.refresh(false)
    if roster.byUser[lower] then return reply(player, false, "already_in_faction") end
    local left = Mail.cooldownRemaining(lower)
    if left > 0 then return reply(player, false, "cooldown", { hours = ceilHours(left) }) end
    FactionsZ.Seek.post(player, args.text)
    reply(player, true, "seek_posted")
end

handlers.RemoveSeek = function(player)
    FactionsZ.Seek.remove(lowerOf(player))
    reply(player, true, "seek_removed")
end

-- ------------------------------------------------------------
-- Router
-- ------------------------------------------------------------

local lastCommandAt = {}
local lastCommandUsers = 0
local PRUNE_AT_USERS = 64

local function prune(now, cooldown)
    local kept = 0
    for username, perPlayer in pairs(lastCommandAt) do
        local newest = 0
        for _, at in pairs(perPlayer) do
            if at > newest then newest = at end
        end
        if (now - newest) >= cooldown then lastCommandAt[username] = nil else kept = kept + 1 end
    end
    lastCommandUsers = kept
end

local function commandAllowed(player, command)
    local username = usernameOf(player)
    local now = nowMs()
    local cooldown = FactionsZ.COMMAND_COOLDOWN_MS or 500
    local perPlayer = lastCommandAt[username]
    if not perPlayer then
        if lastCommandUsers >= PRUNE_AT_USERS then prune(now, cooldown) end
        perPlayer = {}
        lastCommandAt[username] = perPlayer
        lastCommandUsers = lastCommandUsers + 1
    end
    local last = perPlayer[command]
    if last and (now - last) < cooldown then return false end
    perPlayer[command] = now
    return true
end

local function onClientCommand(module, command, player, args)
    if module ~= FactionsZ.MODULE then return end
    if not player then return end

    local handler = handlers[command]
    local cooldownKey = handler and command or "__unknown__"
    if not commandAllowed(player, cooldownKey) then return end
    if not handler then
        print("[FactionsZ] Comando desconhecido de " .. usernameOf(player) .. ": " .. tostring(command):sub(1, 80))
        return
    end

    local ok, err = pcall(handler, player, type(args) == "table" and args or {})
    if not ok then
        print("[FactionsZ] ERRO em " .. tostring(command) .. ": " .. tostring(err))
    end
end

Events.OnClientCommand.Add(onClientCommand)

print("[FactionsZ] FactionsZ_50_Server.lua carregado.")
