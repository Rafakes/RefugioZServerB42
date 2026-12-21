require "SurvivalJournalZ/SJZ_Shared"
require "SurvivalJournalZ/SJZ_TimedAction"
require "SurvivalJournalZ/SJZ_ItemTooltip"

SurvivalJournalZ.Client = SurvivalJournalZ.Client or {}
local Client = SurvivalJournalZ.Client
local SJZ = SurvivalJournalZ

Client.pendingItemId = nil
Client.activePlayerNum = Client.activePlayerNum or 0

local function playerObject()
    return getSpecificPlayer(Client.activePlayerNum or 0) or getSpecificPlayer(0) or getPlayer()
end

local function playerForResponse(args)
    local onlineId = args and tonumber(args.playerOnlineId) or nil
    if onlineId then
        for playerNum = 0, getNumActivePlayers() - 1 do
            local player = getSpecificPlayer(playerNum)
            if player and player:getOnlineID() == onlineId then return player end
        end
    end
    return playerObject()
end

function Client.send(command, args, sourcePlayer)
    local player = sourcePlayer or playerObject()
    if not player then return end
    if isClient() then
        sendClientCommand(player, SJZ.MODULE, command, args or {})
    elseif SJZ.Server and SJZ.Server.onClientCommand then
        SJZ.Server.onClientCommand(SJZ.MODULE, command, player, args or {})
    end
end

-- Lifestyle only pushes its hidden skills (Yoga, Inventing, Ping-pong) to the
-- server now and then. Push them through Lifestyle's own command before the
-- journal reads them, so what is shown and written is never out of date.
local function pushHiddenSkills(sourcePlayer)
    local player = sourcePlayer or playerObject()
    if not player or not isClient() or #SJZ.getHiddenSkills() == 0 then return end
    local skills = player:getModData().LSHiddenSkills
    if type(skills) ~= "table" then return end
    sendClientCommand(player, "LS", "SavePlayerData", { { LSHiddenSkills = skills } })
end

-- Totals granted by a journal recovery.
local function applyHiddenSkills(player, totals, levelsBefore)
    if not player or type(totals) ~= "table" then return end
    for id, total in pairs(totals) do
        local skill = SJZ.getPerkById(id)
        if SJZ.isHiddenSkill(skill) then
            SJZ.setHiddenSkillXP(player, skill, total)
            local level = SJZ.getSkillLevel(player, skill)
            -- Lifestyle's own level-up step: notice, level 9/10 recipes and slot.
            local onLevelUp = HiddenSkills and HiddenSkills["onLvlUp_" .. skill.hiddenName]
            if onLevelUp and level > (tonumber(levelsBefore and levelsBefore[id]) or 0) then
                local ok, err = pcall(onLevelUp, player, level)
                if not ok then print("[SurvivalJournalZ] hidden skill level-up: " .. tostring(err)) end
            end
        end
    end
    pushHiddenSkills(player)
end

function Client.requestState(itemId)
    Client.pendingItemId = itemId
    pushHiddenSkills()
    Client.send("requestState", { itemId = itemId })
end

-- confirmOverwrite = true only after the player accepted the overwrite warning.
function Client.beginRecord(itemId, confirmOverwrite, sourcePlayer)
    pushHiddenSkills(sourcePlayer)
    Client.send("beginRecord", { itemId = itemId, confirmOverwrite = confirmOverwrite == true }, sourcePlayer)
end

function Client.beginRecover(itemId)
    pushHiddenSkills()
    Client.send("beginRecover", { itemId = itemId })
end

function Client.adminReleaseJournal(itemId)
    Client.send("adminReleaseJournal", { itemId = itemId })
end

function Client.commitAction(kind, token, sourcePlayer, itemId)
    local command = kind == "record" and "commitRecord" or "commitRecover"
    pushHiddenSkills(sourcePlayer)
    Client.send(command, { token = token, itemId = itemId }, sourcePlayer)
end

function Client.cancelAction(kind, token, sourcePlayer, itemId)
    local command = kind == "record" and "commitRecord" or "commitRecover"
    Client.send(command, { token = token, itemId = itemId, cancel = true }, sourcePlayer)
end

function Client.reportActionStarted(kind, token, sourcePlayer, itemId)
    Client.send("actionStarted", { kind = kind, token = token, itemId = itemId }, sourcePlayer)
end

function Client.getErrorText(reason, duplicateOwner)
    if reason == "duplicateUUID" and duplicateOwner and tostring(duplicateOwner) ~= "" then
        return string.format(getText("UI_SurvivalJournalZ_Error_duplicateUUIDOwner"), tostring(duplicateOwner))
    end
    return getText("UI_SurvivalJournalZ_Error_" .. tostring(reason or "unknown"))
end

local function localMessage(text, player)
    player = player or playerObject()
    if player then HaloTextHelper.addBadText(player, text) end
end

-- The server refused to start writing without the player's consent: the journal
-- holds more than this character has.
local function askOverwrite(args)
    local player = playerForResponse(args)
    if not player then return end
    require "SurvivalJournalZ/SJZ_OverwriteDialog"
    SJZ_OverwriteDialog.open(player, args, function(accepted)
        if accepted then
            Client.beginRecord(args.itemId, true, player)
            return
        end
        local window = SJZ.UI and SJZ.UI.instance
        if window and window.itemId == args.itemId then
            window:restoreButtonState()
            window:setStatus(getText("UI_SurvivalJournalZ_Overwrite_Cancelled"), false)
        end
    end)
end

local function onServerCommand(module, command, args)
    if module ~= SJZ.MODULE then return end
    args = args or {}
    if command == "state" then
        if SJZ.UI and SJZ.UI.instance then SJZ.UI.instance:applyState(args) end
    elseif command == "hiddenSkills" then
        applyHiddenSkills(playerForResponse(args), args.totals, args.levelsBefore)
    elseif command == "confirmOverwrite" then
        askOverwrite(args)
    elseif command == "actionAccepted" then
        local player = playerForResponse(args)
        if not player then return end
        ISTimedActionQueue.add(SJZJournalTimedAction:new(player, args.itemId, args.toolId, args.kind, args.token, args.seconds))
        local actionKey = args.kind == "record" and "UI_SurvivalJournalZ_Writing" or "UI_SurvivalJournalZ_ReadingPrevious"
        HaloTextHelper.addGoodText(player, getText(actionKey))
        if SJZ.UI and SJZ.UI.instance then
            SJZ.UI.instance.activeActionKind = args.kind
            SJZ.UI.instance.autoMinimized = true
            SJZ.UI.instance:setStatus(getText(actionKey), false)
            if not SJZ.UI.instance.minimized then SJZ.UI.instance:onMinimize() end
        end
    elseif command == "actionRejected" then
        local errorText = Client.getErrorText(args.reason, args.duplicateOwner)
        localMessage(errorText, playerForResponse(args))
        if SJZ.UI and SJZ.UI.instance then
            SJZ.UI.instance.activeActionKind = nil
            if SJZ.UI.instance.autoMinimized and SJZ.UI.instance.minimized then
                SJZ.UI.instance:onMinimize()
            end
            SJZ.UI.instance.autoMinimized = false
            SJZ.UI.instance:restoreButtonState()
            SJZ.UI.instance:setStatus(errorText, true)
        end
    elseif command == "result" then
        local key = args.kind == "record" and "UI_SurvivalJournalZ_RecordComplete" or "UI_SurvivalJournalZ_RecoverComplete"
        if args.partial then key = "UI_SurvivalJournalZ_RecoverPartial" end
        local player = playerForResponse(args)
        if player then HaloTextHelper.addGoodText(player, getText(key)) end
        if SJZ.UI and SJZ.UI.instance then
            SJZ.UI.instance.activeActionKind = nil
            SJZ.UI.instance.autoMinimized = false
            SJZ.UI.instance:setStatus(getText(key), false)
            if args.destroyed then SJZ.UI.instance:close() end
        end
    elseif command == "adminReleased" then
        local player = playerForResponse(args)
        if player then HaloTextHelper.addGoodText(player, getText("UI_SurvivalJournalZ_AdminReleased")) end
    end
end

Client.onServerCommand = onServerCommand

local function unwrapContextItem(entry)
    if not entry then return nil end
    if instanceof(entry, "InventoryItem") then return entry end
    if type(entry) == "table" then
        if entry.items and entry.items[1] then return unwrapContextItem(entry.items[1]) end
        if entry.item then return unwrapContextItem(entry.item) end
        if entry[1] then return unwrapContextItem(entry[1]) end
    end
    return nil
end

local function openJournal(playerNum, item)
    if not item then return end
    require "SurvivalJournalZ/SJZ_UI"
    SurvivalJournalZ.UI.open(getSpecificPlayer(playerNum), item)
end

local function isAdmin(player)
    return player and player.getAccessLevel and string.lower(tostring(player:getAccessLevel() or "")) == "admin"
end

local function adminReleaseJournal(playerNum, item)
    if item then Client.adminReleaseJournal(item:getID()) end
end

local function onFillInventoryContextMenu(playerNum, context, items)
    local journal = nil
    for _, entry in ipairs(items) do
        local item = unwrapContextItem(entry)
        if item and SJZ.isJournal(item) then
            journal = item
            break
        end
    end
    if journal then
        context:addOption(getText("ContextMenu_SurvivalJournalZ_Open"), playerNum, openJournal, journal)
        local player = getSpecificPlayer(playerNum)
        if isAdmin(player) then
            context:addOption(getText("ContextMenu_SurvivalJournalZ_AdminRelease"), playerNum, adminReleaseJournal, journal)
        end
    end
end

local function registerCharacter(playerNum, player)
    local localPlayer = player or getSpecificPlayer(playerNum or 0)
    if localPlayer and localPlayer:isLocalPlayer() then
        Client.send("requestState", {}, localPlayer)
    end
end

local function onGameStart()
    registerCharacter(0, playerObject())
end

Events.OnServerCommand.Add(onServerCommand)
Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryContextMenu)
Events.OnCreatePlayer.Add(registerCharacter)
Events.OnGameStart.Add(onGameStart)

return Client
