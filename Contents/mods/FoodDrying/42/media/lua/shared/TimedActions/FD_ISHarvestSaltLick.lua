require "TimedActions/ISBaseTimedAction"

FD_ISHarvestSaltLick = ISBaseTimedAction:derive("FD_ISHarvestSaltLick")

function FD_ISHarvestSaltLick.isValidTool(item)
    if not item or item:isBroken() then return false end
    return item:hasTag(ItemTag.HAMMER) or item:hasTag(ItemTag.SLEDGEHAMMER)
        or item:hasTag(ItemTag.STONE_MAUL) or item:hasTag(ItemTag.PICK_AXE)
end

function FD_ISHarvestSaltLick:isValid()
    if not self.object or not self.object:getSquare() then return false end
    if not FD_ISHarvestSaltLick.isValidTool(self.character:getPrimaryHandItem()) then return false end
    local diffX = math.abs(self.object:getSquare():getX() + 0.5 - self.character:getX())
    local diffY = math.abs(self.object:getSquare():getY() + 0.5 - self.character:getY())
    return diffX <= 1.6 and diffY <= 1.6
end

function FD_ISHarvestSaltLick:waitToStart()
    self.character:faceThisObject(self.object)
    return self.character:shouldBeTurning()
end

function FD_ISHarvestSaltLick:update()
    self.character:faceThisObject(self.object)
    self.character:setMetabolicTarget(Metabolics.HeavyWork)
end

function FD_ISHarvestSaltLick:start()
    self:setActionAnim(CharacterActionAnims.Destroy)
    addSound(self.character, self.character:getX(), self.character:getY(), self.character:getZ(), 15, 10)
end

function FD_ISHarvestSaltLick:animEvent(event, parameter)
    if event == "PlayHitSound" then
        local tool = self.character:getPrimaryHandItem()
        if tool and instanceof(tool, "HandWeapon") then
            self.character:playSound(tool:getSwingSound())
        end
    end
end

function FD_ISHarvestSaltLick:perform()
    ISBaseTimedAction.perform(self)
end

function FD_ISHarvestSaltLick:complete()
    if not self.object or not self.object:getSquare() then return false end

    self.object:getSquare():transmitRemoveItemFromSquare(self.object)
    self.character:getInventory():AddItem("FoodDrying.SaltLickShavings")

    local tool = self.character:getPrimaryHandItem()
    if tool and tool:damageCheck(0, 2, false) then
        ISWorldObjectContextMenu.checkWeapon(self.character)
    end

    addSound(self.character, self.character:getX(), self.character:getY(), self.character:getZ(), 10, 10)
    return true
end

function FD_ISHarvestSaltLick:getDuration()
    if self.character:isTimedActionInstant() then return 1 end
    return 500
end

function FD_ISHarvestSaltLick:new(character, object)
    local o = ISBaseTimedAction.new(self, character)
    o.object = object
    o.maxTime = o:getDuration()
    o.stopOnWalk = true
    o.stopOnRun = true
    return o
end
