require "TimedActions/ISBaseTimedAction"
require "TimedActions/ISTimedActionQueue"
require "SurvivalJournalZ/SJZ_Shared"

SJZJournalTimedAction = ISBaseTimedAction:derive("SJZJournalTimedAction")

function SJZJournalTimedAction:isValid()
    if not self.character or self.character:isDead() then return false end
    local item = self.character:getInventory():getItemWithID(self.itemId)
    return item ~= nil and SurvivalJournalZ.isJournal(item)
end

function SJZJournalTimedAction:start()
    local item = self.character:getInventory():getItemWithID(self.itemId)
    if item then
        self.item = item
        item:setJobType(getText(self.kind == "record" and "UI_SurvivalJournalZ_Writing" or "UI_SurvivalJournalZ_ReadingPrevious"))
        item:setJobDelta(0.0)
        self:setAnimVariable("ReadType", "book")
        self:setActionAnim(CharacterActionAnims.Read)
        local tool = self.toolId and self.character:getInventory():getItemWithID(self.toolId) or nil
        self:setOverrideHandModels(self.kind == "record" and tool or nil, item)
        self.character:setReading(true)
        self.character:playSound("OpenBook")
    end
    if not self.started and SurvivalJournalZ.Client and SurvivalJournalZ.Client.reportActionStarted then
        self.started = true
        SurvivalJournalZ.Client.reportActionStarted(self.kind, self.token, self.character, self.itemId)
    end
    self.character:reportEvent("EventRead")
end

function SJZJournalTimedAction:update()
    self.character:setMetabolicTarget(Metabolics.Reading)
    if self.item then self.item:setJobDelta(self:getJobDelta()) end
end

local function finishVisuals(self)
    self.character:setReading(false)
    if self.item then self.item:setJobDelta(0.0) end
    self.character:playSound("CloseBook")
end

local function shouldCancelToken(self)
    if self.completing or self.committed or self.cancelled then return false end
    local progress = 0
    if self.getJobDelta then progress = tonumber(self:getJobDelta()) or 0 end
    return progress < 0.999
end

function SJZJournalTimedAction:stop()
    finishVisuals(self)
    if shouldCancelToken(self) and SurvivalJournalZ.Client and SurvivalJournalZ.Client.cancelAction then
        self.cancelled = true
        SurvivalJournalZ.Client.cancelAction(self.kind, self.token, self.character, self.itemId)
        SurvivalJournalZ.Client.requestState(self.itemId)
    end
    ISBaseTimedAction.stop(self)
end

function SJZJournalTimedAction:perform()
    self.completing = true
    local shouldCommit = not self.committed and not self.cancelled
    self.committed = true
    finishVisuals(self)
    if shouldCommit and SurvivalJournalZ.Client and SurvivalJournalZ.Client.commitAction then
        SurvivalJournalZ.Client.commitAction(self.kind, self.token, self.character, self.itemId)
    end
    ISBaseTimedAction.perform(self)
end

function SJZJournalTimedAction:serverStart()
    self.character:setReading(true)
    if sendSyncPlayerFields then sendSyncPlayerFields(self.character, 0x00000010) end
end

function SJZJournalTimedAction:serverStop()
    self.character:setReading(false)
    if sendSyncPlayerFields then sendSyncPlayerFields(self.character, 0x00000010) end
end

function SJZJournalTimedAction:animEvent(event, parameter)
    if event == "PageFlip" and getGameSpeed() == 1 then
        self.character:playSound("PageFlipBook")
    end
end

function SJZJournalTimedAction:new(character, itemId, toolId, kind, token, seconds)
    local o = ISBaseTimedAction.new(self, character)
    o.character = character
    o.itemId = itemId
    o.toolId = toolId
    o.kind = kind
    o.token = token
    o.completing = false
    o.committed = false
    o.cancelled = false
    o.started = false
    o.stopOnWalk = true
    o.stopOnRun = true
    o.ignoreHandsWounds = true
    o.maxTime = math.max(1, math.floor((tonumber(seconds) or 1) * 60))
    return o
end

return SJZJournalTimedAction
