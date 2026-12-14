require "TimedActions/ISBaseTimedAction"
require "REFZ_CalmanteAnimal/Shared"

-- Acao de aplicar o calmante. Os campos do objeto precisam ter o mesmo nome
-- dos parametros de :new() para o netcode do B42 recriar a acao no servidor.
ISREFZCalmAnimal = ISBaseTimedAction:derive("ISREFZCalmAnimal")

function ISREFZCalmAnimal:isValid()
    if not self.animal or not self.item then return false end
    if not self.character:getInventory():contains(self.item) then return false end
    if self.animal:isExistInTheWorld() then
        local animalSq = self.animal:getSquare()
        local charSq = self.character:getSquare()
        if not animalSq or not charSq or charSq:DistTo(animalSq) > 3 then return false end
    end
    return true
end

function ISREFZCalmAnimal:waitToStart()
    if not self.animal:isExistInTheWorld() then return false end
    self.character:faceThisObject(self.animal)
    return self.character:shouldBeTurning()
end

function ISREFZCalmAnimal:update()
    if self.animal:isExistInTheWorld() then
        self.character:faceThisObject(self.animal)
    end
end

function ISREFZCalmAnimal:start()
    if self.animal:isExistInTheWorld() then
        self:setActionAnim(self.animal:getFeedByHandAnim())
        self.character:faceThisObject(self.animal)
        self.animal:getBehavior():setBlockMovement(true)
    end
    self:setOverrideHandModels(self.item, nil)
    self.sound = self.character:playSound("GiveFoodAnimal")
end

function ISREFZCalmAnimal:releaseAnimal()
    if self.animal and self.animal:getBehavior() then
        self.animal:getBehavior():setBlockMovement(false)
    end
end

function ISREFZCalmAnimal:stopSound()
    if self.sound and self.character:getEmitter():isPlaying(self.sound) then
        self.character:getEmitter():stopOrTriggerSound(self.sound)
    end
end

function ISREFZCalmAnimal:forceStop()
    self:releaseAnimal()
    self:stopSound()
    ISBaseTimedAction.forceStop(self)
end

function ISREFZCalmAnimal:stop()
    self:releaseAnimal()
    self:stopSound()
    ISBaseTimedAction.stop(self)
end

function ISREFZCalmAnimal:perform()
    self:releaseAnimal()
    self:stopSound()
    if not isServer() then
        HaloTextHelper.addGoodText(self.character, getText("IGUI_REFZCalm_Applied"))
    end
    -- needed to remove from queue / start next.
    ISBaseTimedAction.perform(self)
end

-- Roda no servidor no MP (e localmente no SP).
function ISREFZCalmAnimal:complete()
    self:releaseAnimal()
    local inv = self.character:getInventory()
    if not inv:contains(self.item) or not REFZCalm.isCalmItem(self.item) then
        return false
    end
    REFZCalm.applyToAnimal(self.animal, self.item)
    inv:Remove(self.item)
    sendRemoveItemFromContainer(inv, self.item)
    addXp(self.character, Perks.Husbandry, 2)
    return true
end

function ISREFZCalmAnimal:getDuration()
    if self.character:isTimedActionInstant() then
        return 1
    end
    return 150
end

function ISREFZCalmAnimal:new(character, animal, item)
    local o = ISBaseTimedAction.new(self, character)
    o.animal = animal
    o.item = item
    o.maxTime = o:getDuration()
    o.stopOnWalk = true
    o.stopOnRun = true
    return o
end
