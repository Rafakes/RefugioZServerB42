--[[ RZAnimalInfo/Window.lua ----------------------------------------------------------------------

    Ficha do animal (RZ_UIKit): cabecalho com icone, nome e chips; 4 abas com icone
    (Status, Reproducao, Genetica, Tempo). Uma janela por animal.

    Niveis de Pecuaria: com a sandbox RZAnimalInfo.VanillaSkill ligada, cada informacao so aparece
    no mesmo nivel do vanilla (Rules.GATES); o que o vanilla nunca mostra (numeros exatos, doencas,
    genes) pede o nivel RZAnimalInfo.ExtraSkill. Informacao oculta vira cadeado + "Requer
    Pecuaria N", e passar o mouse mostra a dica do que o nivel desbloqueia.

    Desempenho: o retrato (Snapshot.read) e relido 1x por segundo real e as linhas da aba so sao
    remontadas nessa hora (ou ao trocar de aba). prerender so desenha a lista pronta, e so as
    linhas visiveis. A zona (parceiros) e varrida a cada 5 s. Nenhum comando de rede aqui.
]]

require "RZUI/Window"
require "RZUI/TabBar"
require "RZUI/Icons"
require "RZAnimalInfo/Rules"
require "RZAnimalInfo/Disorders"
require "RZAnimalInfo/Snapshot"

RZAnimalInfo = RZAnimalInfo or {}
local R = RZAnimalInfo.Rules
local Dis = RZAnimalInfo.Disorders
local Snap = RZAnimalInfo.Snapshot

RZAnimalInfoWindow = RZUI.Window:derive("RZAnimalInfoWindow")
local Win = RZAnimalInfoWindow
local T = RZUI.T
local D = RZUI.Draw
local I = RZUI.Icons
local floor, max, min = math.floor, math.max, math.min
local tr

local WIN_W, WIN_H = 460, 600
local REFRESH_MS = 1000
local ZONE_MS = 5000
local MAX_DIST = 8          -- quadrados; mais longe fecha (o vanilla usa 5)
local LABEL_W = 150
local TIP_W = 240

Win.instances = {}          -- [animalID] = janela

-- getText do jogo recebe Object: numero do Lua vira Double ("41.0"). Converte antes e nao passa
-- argumento nil (overload certo do Translator).
local function arg(v)
    if type(v) == "number" then
        if v == floor(v) then return string.format("%d", v) end
        return string.format("%.1f", v)
    end
    return tostring(v)
end

tr = function(key, a, b)
    key = "UI_RZAI_" .. key
    if b ~= nil then return getText(key, arg(a), arg(b)) end
    if a ~= nil then return getText(key, arg(a)) end
    return getText(key)
end

local function sandbox()
    return (SandboxVars and SandboxVars.RZAnimalInfo) or {}
end

local function fmt1(v)
    return string.format("%.1f", tonumber(v) or 0)
end

-- Quebra `text` em linhas que cabem em maxW (fonte do token).
local function wrap(text, maxW, fontName)
    local lines, line = {}, ""
    for word in string.gmatch(tostring(text or ""), "%S+") do
        local try = (line == "") and word or (line .. " " .. word)
        if D.textW(try, fontName) <= maxW or line == "" then
            line = try
        else
            lines[#lines + 1] = line
            line = word
        end
    end
    if line ~= "" then lines[#lines + 1] = line end
    return lines
end
Win.wrap = wrap

-- Construcao ---------------------------------------------------------------------------------

function Win:new(x, y, animal, player)
    local o = RZUI.Window.new(self, x, y, WIN_W, WIN_H, tr("Title"))
    o.titleIcon = "paw"
    o.animal = animal
    o.player = player
    o.tab = "status"
    o.scroll = 0
    o.rows = {}
    o.lockHits = {}
    o.nextRead = 0
    o.nextZone = 0
    return o
end

function Win:createChildren()
    RZUI.Window.createChildren(self)
    local cx, cy, cw = self:contentRect()
    self.tabBar = RZUI.TabBar:new(cx, cy + self:headerHeight() + T.space.sm, cw)
    self.tabBar:setTabs({
        { id = "status",   label = tr("Tab_Status"),   icon = "heart" },
        { id = "breeding", label = tr("Tab_Breeding"), icon = "bottle" },
        { id = "genetics", label = tr("Tab_Genetics"), icon = "dna" },
        { id = "time",     label = tr("Tab_Time"),     icon = "hourglass" },
    })
    self.tabBar:setOnChange(self, function(win, id)
        win.tab = id
        win.scroll = 0
        win:rebuild()
    end)
    self.tabBar:setActive(self.tab, true)
    self:addChild(self.tabBar)
    self:refresh(true)
end

function Win:headerHeight()
    local chipH = T.snap(T.fontH.body + 4)
    return max(48, T.fontH.section + T.space.xs + chipH)
end

function Win:cardRect()
    local cx, _, cw, _ = self:contentRect()
    local y = self.tabBar.y + self.tabBar.height
    return cx, y, cw, self.height - y - T.padWindow
end

-- Niveis -----------------------------------------------------------------------------------------

function Win:skill()
    local p = self.player
    if not p or not Perks or not Perks.Husbandry then return 10 end
    local ok, lvl = pcall(p.getPerkLevel, p, Perks.Husbandry)
    return ok and tonumber(lvl) or 0
end

function Win:cfg()
    local sb = sandbox()
    -- padroes iguais ao sandbox-options.txt: modo vanilla ligado, genes no nivel 6
    return R.levelCfg(sb.VanillaSkill ~= false, self:skill(), sb.ExtraSkill or 7, sb.GenesSkill or 6)
end

function Win:can(key)
    return R.can(self.levels, key)
end

--- Cadeado para `key`: { level = N, what = "<LockWhat_...>", full = bool }.
function Win:lock(key, what, full)
    return { level = R.need(self.levels, key), what = what, full = full == true }
end

-- Dados ----------------------------------------------------------------------------------------

--- Rele o animal (no maximo 1x/s; zona a cada 5 s) e remonta as linhas.
function Win:refresh(force)
    local now = getTimestampMs()
    if not force and now < self.nextRead then return end
    self.nextRead = now + REFRESH_MS
    local scanZone = force or now >= self.nextZone
    if scanZone then self.nextZone = now + ZONE_MS end
    self.levels = self:cfg()
    local keep = self.snap and self.snap.partners or nil
    self.snap = Snap.read(self.animal, { zone = scanZone, keepPartners = keep,
                                         skill = self.levels.on and self.levels.skill or 10 })
    if RZAnimalInfo.maybeRequestCooldown then RZAnimalInfo.maybeRequestCooldown(self.animal, self.snap) end
    self:rebuild()
end

function Win:shouldClose()
    local a = self.animal
    if not a then return true end
    local ok, gone = pcall(function()
        if a:getHealth() <= 0 then return true end
        if not a:isExistInTheWorld() and not a:getHutch() and not a:getVehicle() and not a:isHeld() then return true end
        local p = self.player
        if p and a:isExistInTheWorld() and a:getCurrentSquare() and p:getCurrentSquare() then
            if a:getCurrentSquare():DistToProper(p) > MAX_DIST then return true end
        end
        return false
    end)
    return (not ok) or gone
end

function Win:update()
    if RZUI.Window.update then RZUI.Window.update(self) end
    if self:shouldClose() then
        self:close()
        return
    end
    self:refresh(false)
end

function Win:close()
    if self.snap and self.snap.id then Win.instances[self.snap.id] = nil end
    for id, w in pairs(Win.instances) do
        if w == self then Win.instances[id] = nil end
    end
    self:setVisible(false)
    self:removeFromUIManager()
end

function Win:onMouseWheel(del)
    local _, _, _, ch = self:cardRect()
    local view = ch - 2 * T.pad
    local maxScroll = max(0, (self.rowsHeight or 0) - view)
    self.scroll = max(0, min(maxScroll, self.scroll + del * (T.fontH.body + T.space.sm) * 2))
    return true
end

-- Linhas das abas (dados prontos; o desenho fica em drawRow) --------------------------------

local function rowH(kind, font)
    if kind == "section" then return T.fontH.section + T.space.sm end
    if kind == "bar" then return T.fontH.body + 10 end
    if kind == "kv" then return T.fontH.body + 8 end
    if kind == "check" then return T.fontH.body + 6 end
    if kind == "line" then return T.fontH[font or "body"] + 2 end
    if kind == "disorder" then return T.fontH.body + 4 end
    return T.space.sm
end

function Win:add(row)
    row.h = row.h or rowH(row.kind, row.font)
    self.rows[#self.rows + 1] = row
    return row
end

function Win:addLines(text, color, font, indent)
    local _, _, cw = self:cardRect()
    local w = cw - 2 * T.pad - (indent or 0)
    for _, l in ipairs(wrap(text, w, font or "body")) do
        self:add({ kind = "line", text = l, color = color or "label", font = font or "body", indent = indent or 0 })
    end
end

--- Bloco inteiro escondido pelo nivel: cadeado + "Requer Pecuaria N: <o que>" (dica no hover).
function Win:addLocked(key, what)
    local lk = self:lock(key, what, true)
    local _, _, cw = self:cardRect()
    local lines = wrap(tr("LockedBlock", lk.level, tr("LockName_" .. what)), cw - 2 * T.pad - 22, "body")
    local lineH = T.fontH.body + 2
    self:add({ kind = "locked", lines = lines, lineH = lineH, h = #lines * lineH + T.space.sm, lock = lk })
end

--- Aviso em vermelho (estado `bad`, com icone): no servidor dedicado o tempo do animal pode falhar e
--- so contar com jogador por perto. Cartao com fundo `bad` a 12% (como os chips), nunca `accent`.
function Win:addDedicatedWarning()
    local _, _, cw = self:cardRect()
    local textW = cw - 2 * T.pad - 2 * T.space.sm - 22
    local lines = wrap(tr("DedicatedWarn"), textW, "body")
    local lineH = T.fontH.body + 2
    local h = 2 * T.space.sm + T.fontH.body + T.space.xs + #lines * lineH
    self:add({ kind = "alert", title = tr("DedicatedWarnTitle"), lines = lines, lineH = lineH, h = h })
    self:add({ kind = "gap" })
end

function Win:rebuild()
    self.rows = {}
    local s = self.snap
    if not s then return end
    self.levels = self.levels or self:cfg()
    if self.tab == "status" then self:buildStatus(s)
    elseif self.tab == "breeding" then self:buildBreeding(s)
    elseif self.tab == "genetics" then self:buildGenetics(s)
    else self:buildTime(s) end
    local h = 0
    for i = 1, #self.rows do h = h + self.rows[i].h end
    self.rowsHeight = h
end

--- Gestacao como o jogador a percebe (vanilla: abaixo do nivel 5 so a partir de 20%).
function Win:visiblePregnancy(s)
    if not s.pregnant then return false, nil end
    if not self.levels.on then return true, nil end
    local frac = (tonumber(s.pregnancyTime) or 0) / max(1, tonumber(s.pregnantPeriod) or 1)
    local stage = R.pregnancyStageVanilla(frac, self.levels.skill)
    return stage ~= "No", stage
end

function Win:buildStatus(s)
    local exactNum = self:can("extra")
    local numLock = (not exactNum) and self:lock("extra", "Numbers") or nil
    local function pct(v) return floor(v + 0.5) .. "%" end

    self:add({ kind = "section", text = tr("Sec_Needs"), icon = "heart" })
    -- saude e estresse: detalhe no nivel do vanilla; abaixo, o texto do proprio jogo
    if self:can("healthDetail") then
        self:add({ kind = "bar", icon = "heart", label = tr("Health"), value = s.health * 100,
                   tone = R.tone(s.health, true), right = exactNum and pct(s.health * 100) or nil, lock = numLock })
    else
        self:add({ kind = "kv", icon = "heart", label = tr("Health"), value = s.healthText or "?",
                   lock = self:lock("healthDetail", "HealthDetail") })
    end
    self:add({ kind = "bar", icon = "leaf", label = tr("Hunger"), value = s.hunger * 100,
               tone = R.tone(s.hunger, false), right = exactNum and pct(s.hunger * 100) or nil, lock = numLock })
    self:add({ kind = "bar", icon = "drop", label = tr("Thirst"), value = s.thirst * 100,
               tone = R.tone(s.thirst, false), right = exactNum and pct(s.thirst * 100) or nil, lock = numLock })
    if self:can("stressDetail") then
        self:add({ kind = "bar", icon = "warning", label = tr("Stress"), value = s.stress,
                   tone = R.tone(s.stress / 100, false), right = exactNum and pct(s.stress) or nil, lock = numLock })
    else
        self:add({ kind = "kv", icon = "warning", label = tr("Stress"), value = s.stressText or "?",
                   lock = self:lock("stressDetail", "StressDetail") })
    end
    self:add({ kind = "gap" })

    self:add({ kind = "section", text = tr("Sec_Body"), icon = "chart" })
    local stage = R.lifeStage(s)
    if self:can("ageStage") then
        self:add({ kind = "kv", icon = "clock", label = tr("Age"),
                   value = exactNum and tr("AgeDays", s.days, tr("Stage_" .. stage)) or tr("Stage_" .. stage), lock = numLock })
    else
        self:add({ kind = "kv", icon = "clock", label = tr("Age"), value = s.ageText or tr("Stage_Adult"),
                   lock = self:lock("ageStage", "AgeStage") })
    end
    if self:can("weight") then
        local wtxt = s.weight >= 1 and tr("WeightKg", fmt1(s.weight)) or tr("WeightG", floor(s.weight * 1000))
        self:add({ kind = "kv", icon = "scale", label = tr("Weight"), value = wtxt })
    else
        self:add({ kind = "kv", icon = "scale", label = tr("Weight"), lock = self:lock("weight", "Weight", true) })
    end
    if s.breed then
        self:add({ kind = "kv", icon = "paw", label = tr("Breed"), value = getText("IGUI_Breed_" .. s.breed) })
    end
    if s.hasUdder and s.female then
        local v = s.canHaveMilk and (exactNum and tr("MilkL", fmt1(s.milk), fmt1(s.milkMax)) or tr("Yes")) or tr("MilkNone")
        self:add({ kind = "kv", icon = "milk", label = tr("Milk"), value = v, lock = s.canHaveMilk and numLock or nil })
    end
    if (s.woolMax or 0) > 0 then
        self:add({ kind = "kv", icon = "wool", label = tr("Wool"),
                   value = exactNum and tr("WoolKg", fmt1(s.wool), fmt1(s.woolMax)) or tr("Yes"), lock = numLock })
    end
    if s.eggsPerDay > 0 and s.female then
        self:add({ kind = "kv", icon = "egg", label = tr("Eggs"), value = tr("EggsPerDay", s.eggsPerDay) })
    end
    if s.babies > 0 then
        self:add({ kind = "kv", icon = "bottle", label = tr("Babies"), value = tostring(s.babies) })
    end
    self:add({ kind = "kv", icon = "map_pin", label = tr("Zone"),
               value = s.inZone and (s.zoneName ~= "" and s.zoneName or tr("ZoneUnnamed")) or tr("ZoneNone"),
               tone = s.inZone and nil or "warn" })
end

local STATE_ICON = { ok = "check", fail = "close", unknown = "info", warn = "warning" }
local STATE_TONE = { ok = "good", fail = "bad", unknown = "dim", warn = "warn" }
-- itens com numero (dias/horas/contagem): sem o nivel "extra" viram o texto sem numero (_V)
local VAGUE = { TooYoung = true, Cooldown = true, Resting = true, MaleFound = true, FemaleFound = true }

function Win:addChecklist(list)
    local exactNum = self:can("extra")
    for _, it in ipairs(list.items) do
        local text, lk
        if it.key == "OutOfSeason" then
            text = tr("Chk_OutOfSeason", getText("UI_RZAI_Month_" .. tostring(it.args[1] or 1)), it.args[2] or 0)
        elseif VAGUE[it.key] and not exactNum then
            text = tr("Chk_" .. it.key .. "_V")
            lk = self:lock("extra", "Numbers")
        else
            text = tr("Chk_" .. it.key, it.args[1], it.args[2])
        end
        local _, _, cw = self:cardRect()
        local lines = wrap(text, cw - 2 * T.pad - 22 - (lk and 22 or 0), "body")
        for i, l in ipairs(lines) do
            self:add({ kind = "check", state = i == 1 and it.state or nil, text = l, lock = i == 1 and lk or nil,
                       h = i == #lines and rowH("check") or T.fontH.body + 2 })
        end
    end
end

function Win:addChance(chance)
    if not chance then return end
    local exactChance = sandbox().ShowExactChance == true and self:can("extra")
    local v = exactChance and (floor(chance + 0.5) .. "%") or tr("Chance_" .. R.chanceBand(chance))
    local lk = (sandbox().ShowExactChance == true and not exactChance) and self:lock("extra", "Numbers") or nil
    self:add({ kind = "kv", icon = "star", label = tr("Chance"), value = v, lock = lk,
               tone = chance >= 35 and "good" or (chance > 0 and "warn" or "bad") })
end

function Win:buildBreeding(s)
    local exactNum = self:can("extra")
    local breeds = R.canBreedSpecies(s) and (s.female or s.mate)
    if breeds then self:addDedicatedWarning() end
    if not breeds then
        self:add({ kind = "section", text = tr("Sec_Breeding"), icon = "bottle" })
        self:addLines(tr("NoBreedingSpecies"), "label")
        return
    end

    if s.female and R.isEggLayer(s) then
        self:add({ kind = "section", text = tr("Sec_Eggs"), icon = "egg" })
        if not self:can("breedingStatus") then
            self:addLocked("breedingStatus", "BreedingStatus")
        elseif s.fertilized then
            local fw = R.fertilizedWindow(s)
            self:add({ kind = "kv", icon = "egg", label = tr("Fertilized"), tone = "good",
                       value = exactNum and tr("FertileHours", fw.hoursLeft) or tr("Yes"),
                       lock = (not exactNum) and self:lock("extra", "Numbers") or nil })
        else
            self:add({ kind = "kv", icon = "egg", label = tr("Fertilized"), value = tr("No") })
        end
        self:addLines(tr("EggsExplain"), "dim", "meta")
        self:add({ kind = "gap" })
    elseif s.female then
        local seen, stage = self:visiblePregnancy(s)
        if not self:can("breedingStatus") then
            self:add({ kind = "section", text = tr("Sec_Pregnancy"), icon = "bottle" })
            self:addLocked("breedingStatus", "BreedingStatus")
            self:add({ kind = "gap" })
        elseif seen then
            local p = R.pregnancy(s)
            self:add({ kind = "section", text = tr("Sec_Pregnancy"), icon = "bottle" })
            if stage then
                self:add({ kind = "kv", icon = "bottle", label = tr("PregnancyStage"),
                           value = getText("IGUI_Animal_Pregnancy_" .. stage), tone = "good",
                           lock = (not self:can("pregnancyPrecise")) and self:lock("pregnancyPrecise", "PregnancyPrecise") or nil })
            end
            if exactNum then
                self:add({ kind = "bar", icon = "calendar", label = tr("PregnancyDay", p.day, p.total),
                           value = p.pct, tone = "good", right = p.pct .. "%" })
                self:add({ kind = "kv", icon = "clock", label = tr("BirthIn"), value = tr("Days", p.left) })
                if s.minBaby and s.maxBaby then
                    self:add({ kind = "kv", icon = "paw", label = tr("Litter"), value = tr("LitterRange", s.minBaby, s.maxBaby) })
                end
            else
                self:add({ kind = "kv", icon = "calendar", label = tr("BirthIn"), lock = self:lock("extra", "Numbers", true) })
            end
            for _, risk in ipairs(p.risks) do
                local key = risk == "Stress" and "stressDetail" or "healthDetail"
                if self:can(key) then
                    self:add({ kind = "check", state = "warn", text = tr("Risk_" .. risk) })
                end
            end
            self:addLines(tr("PregnancyExplain"), "dim", "meta")
            return   -- gravida: a secao de gestacao basta
        end
    end

    if s.female then
        self:add({ kind = "section", text = tr(R.isEggLayer(s) and "Sec_HowFertilize" or "Sec_HowPregnant"), icon = "check" })
        if not self:can("checklist") then
            self:addLocked("checklist", "Checklist")
        else
            local view = s
            if s.pregnant and not (self:visiblePregnancy(s)) then
                -- o jogador ainda nao percebe a gestacao (vanilla): a lista nao entrega o segredo
                view = {}
                for k, v in pairs(s) do view[k] = v end
                view.pregnant = false
            end
            local list = R.femaleChecklist(view)
            self:addChecklist(list)
            self:addChance(list.chance)
            if not R.isEggLayer(s) and s.pregnantPeriod > 0 then
                if exactNum then
                    self:add({ kind = "kv", icon = "calendar", label = tr("GestationLength"), value = tr("Days", s.pregnantPeriod) })
                else
                    self:add({ kind = "kv", icon = "calendar", label = tr("GestationLength"), lock = self:lock("extra", "Numbers", true) })
                end
            end
        end
    else
        self:add({ kind = "section", text = tr("Sec_HowBreedMale"), icon = "check" })
        if not self:can("maleReady") then
            self:addLocked("maleReady", "MaleReady")
        else
            local list = R.maleChecklist(s)
            self:addChecklist(list)
            self:addChance(list.chance)
        end
    end
    self:add({ kind = "gap" })
    self:addLines(tr("BreedingExplain"), "dim", "meta")
end

function Win:buildGenetics(s)
    self:add({ kind = "section", text = tr("Sec_Disorders"), icon = "dna" })
    if not self:can("extra") then
        self:addLocked("extra", "Disorders")
    else
        local ds = Dis.resolve(s.disorders)
        if #ds == 0 then
            self:add({ kind = "check", state = "ok", text = tr("NoDisorders") })
        end
        local _, _, cw = self:cardRect()
        for _, d in ipairs(ds) do
            local name = d.key and tr("Dis_" .. d.key) or d.raw
            self:add({ kind = "disorder", icon = d.icon, tone = d.tone, text = name })
            local desc = d.key and tr("DisTip_" .. d.key) or tr("DisUnknown")
            for _, l in ipairs(wrap(desc, cw - 2 * T.pad - 22, "meta")) do
                self:add({ kind = "line", text = l, color = "label", font = "meta", indent = 22 })
            end
            self:add({ kind = "gap", h = T.space.xs })
        end
    end
    if sandbox().ShowGenes ~= false and #s.genes > 0 then
        self:add({ kind = "gap" })
        self:add({ kind = "section", text = tr("Sec_Genes"), icon = "chart" })
        -- genes: so o nivel proprio (GenesSkill), com ou sem o modo vanilla
        if not self:can("genes") then
            self:addLocked("genes", "Genes")
            return
        end
        for _, g in ipairs(s.genes) do
            local v = tonumber(g.value) or 0
            local gk = "UI_RZAI_Gene_" .. string.lower(tostring(g.name))
            local label = getText(gk)
            if label == gk then label = tostring(g.name) end
            self:add({ kind = "bar", label = label, value = min(100, max(0, v * 100)), tone = "info",
                       right = string.format("%.2f", v), noIcon = true })
        end
        self:addLines(tr("GenesExplain"), "dim", "meta")
    end
end

function Win:buildTime(s)
    local mode = R.timeMode(s)
    local tone = mode == "recovers" and "warn" or (mode == "held" and "good" or "info")
    self:addDedicatedWarning()
    self:add({ kind = "section", text = tr("Sec_ThisAnimal"), icon = "hourglass" })
    self:add({ kind = "check", state = "custom", icon = mode == "recovers" and "clock" or (mode == "held" and "hand" or "lock"),
               tone = tone, text = tr("Time_" .. mode) })
    self:addLines(tr("TimeWhy_" .. mode), "label")
    self:add({ kind = "gap" })
    self:add({ kind = "section", text = tr("Sec_TimeRules"), icon = "info" })
    for i = 1, 4 do
        self:addLines("• " .. tr("TimeRule_" .. i), "label")
        self:add({ kind = "gap", h = T.space.xs })
    end
end

-- Desenho -------------------------------------------------------------------------------------

function Win:drawHeader()
    local cx, cy, cw = self:contentRect()
    local s = self.snap or {}
    local box = 48
    D.panel(self, cx, cy, box, box, "card", "card", "border")
    local drew = false
    if s.icon then
        local ok = pcall(function() self:drawTextureScaled(s.icon, cx + 8, cy + 8, box - 16, box - 16, 1, 1, 1, 1) end)
        drew = ok
    end
    if not drew then I.draw(self, "paw", cx + 12, cy + 12, 24, "label") end

    local tx = cx + box + T.space.md
    local sexIcon = s.female and "female" or "male"
    I.draw(self, sexIcon, tx, cy + floor((T.fontH.section - 16) / 2), 16, "label")
    local nameX = tx + 16 + T.space.xs
    D.text(self, D.truncate(tostring(s.name or ""), cx + cw - nameX, "section"), nameX, cy, "text", "section")

    local y = cy + T.fontH.section + T.space.xs
    local x = tx
    local function chip(text, tone, icon)
        -- mesma largura que D.chip calcula; chip que nao cabe inteiro nao e desenhado
        local need = D.textW(text, "body") + 2 * T.space.sm + (icon and (16 + T.space.xs) or 0)
        if x + need > cx + cw then x = cx + cw + 1; return end
        local w = D.chip(self, x, y, text, tone, icon)
        x = x + w + T.space.xs
    end
    local stage = R.lifeStage(s)
    if self:can("ageStage") then
        chip(tr("Stage_" .. stage), stage == "Adult" and "good" or (stage == "Old" and "warn" or "info"), "clock")
    end
    if s.pregnant and self:can("breedingStatus") and (self:visiblePregnancy(s)) then chip(tr("Chip_Pregnant"), "good", "bottle") end
    if s.fertilized and self:can("breedingStatus") then chip(tr("Chip_Fertilized"), "good", "egg") end
    if (s.health or 1) < 0.5 then chip(tr("Chip_Sick"), "bad", "heart") end
    if (s.stress or 0) > R.STRESS_LOSE_BABY and self:can("stressDetail") then chip(tr("Chip_Stressed"), "bad", "warning") end
    if s.disorders and #s.disorders > 0 and self:can("extra") then chip(tr("Chip_Disorders", #s.disorders), "warn", "dna") end
end

-- cadeado no fim da linha (informacao parcial escondida)
function Win:drawLockMark(x, y, w, h)
    I.draw(self, "lock", x + w - 16, y + floor((h - 16) / 2), 16, "dim")
end

function Win:drawRow(row, x, y, w)
    local h = row.h
    local midText = y + floor((h - T.fontH.body) / 2)
    local midIcon = y + floor((h - 16) / 2)
    local lk = row.lock
    local markW = (lk and not lk.full) and 22 or 0
    if lk then
        self.lockHits[#self.lockHits + 1] = { x = x, y = y, w = w, h = h, lock = lk }
    end
    if row.kind == "section" then
        local tx = x
        if row.icon then
            I.draw(self, row.icon, x, y + floor((T.fontH.section - 16) / 2), 16, "text")
            tx = x + 16 + T.space.sm
        end
        D.text(self, D.truncate(row.text, w - (tx - x), "section"), tx, y, "text", "section")
    elseif row.kind == "bar" then
        local lx = x
        if row.icon and not row.noIcon then
            I.draw(self, row.icon, x, midIcon, 16, "label")
            lx = x + 16 + T.space.sm
        end
        local labelW = row.noIcon and (LABEL_W + 22) or LABEL_W
        D.text(self, D.truncate(row.label, labelW - T.space.xs, "body"), lx, midText, "label", "body")
        local rightW = (row.right and 48 or 0) + markW
        local bx = x + 22 + LABEL_W
        local bw = w - (bx - x) - rightW - (rightW > 0 and T.space.sm or 0)
        D.bar(self, bx, y + floor((h - 8) / 2), bw, 8, row.value, row.tone)
        if row.right then D.text(self, row.right, x + w - markW, midText, row.tone == "info" and "label" or row.tone, "body", "right") end
    elseif row.kind == "kv" then
        I.draw(self, row.icon or "info", x, midIcon, 16, "label")
        D.text(self, D.truncate(row.label, LABEL_W - T.space.xs, "body"), x + 22, midText, "label", "body")
        local vx = x + 22 + LABEL_W
        if lk and lk.full then
            I.draw(self, "lock", vx, midIcon, 16, "warn")
            D.text(self, D.truncate(tr("Locked", lk.level), w - (vx - x) - 22, "body"), vx + 22, midText, "warn", "body")
        else
            D.text(self, D.truncate(tostring(row.value or ""), w - (vx - x) - markW, "body"), vx, midText, row.tone or "text", "body")
        end
    elseif row.kind == "check" then
        if row.state == "custom" then
            I.draw(self, row.icon, x, y + 1, 16, row.tone)
            D.text(self, D.truncate(row.text, w - 22, "body"), x + 22, y + 1, row.tone, "body")
        else
            if row.state then I.draw(self, STATE_ICON[row.state] or "info", x, y + 1, 16, STATE_TONE[row.state] or "dim") end
            D.text(self, D.truncate(row.text, w - 22 - markW, "body"), x + 22, y + 1, row.state == "fail" and "text" or "label", "body")
        end
    elseif row.kind == "line" then
        D.text(self, row.text, x + (row.indent or 0), y, row.color or "label", row.font or "body")
    elseif row.kind == "locked" then
        I.draw(self, "lock", x, y, 16, "warn")
        local ly = y
        for i = 1, #row.lines do
            D.text(self, row.lines[i], x + 22, ly, "warn", "body")
            ly = ly + row.lineH
        end
    elseif row.kind == "alert" then
        D.fill(self, x, y, w, h, "card", "bad", 0.12)
        D.outline(self, x, y, w, h, "card", "bad", 0.9)
        local ix, iy = x + T.space.sm, y + T.space.sm
        I.draw(self, "warning", ix, iy, 16, "bad")
        local tx = ix + 22
        D.text(self, D.truncate(row.title, w - (tx - x) - T.space.sm, "body"), tx, iy, "bad", "body")
        local ly = iy + T.fontH.body + T.space.xs
        for i = 1, #row.lines do
            D.text(self, row.lines[i], tx, ly, "bad", "body")
            ly = ly + row.lineH
        end
    elseif row.kind == "disorder" then
        I.draw(self, row.icon or "dna", x, midIcon, 16, row.tone)
        D.text(self, D.truncate(row.text, w - 22, "body"), x + 22, midText, row.tone == "good" and "good" or "text", "body")
    end
    if lk and not lk.full and row.kind ~= "locked" then self:drawLockMark(x, y, w, h) end
end

function Win:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed then return end
    self:drawHeader()

    local x, y, w, h = self:cardRect()
    D.fill(self, x, y, w, h, "bot8", "card")
    D.outline(self, x, y, w, h, "bot8", "border")

    self.lockHits = {}
    local top, bottom = y + T.pad, y + h - T.pad
    local ry = top - (self.scroll or 0)
    for i = 1, #self.rows do
        local row = self.rows[i]
        if ry >= top and ry + row.h <= bottom then
            self:drawRow(row, x + T.pad, ry, w - 2 * T.pad)
        end
        ry = ry + row.h
        if ry > bottom then break end
    end

    -- indicador de rolagem (fino, neutro) quando ha mais conteudo
    local view = bottom - top
    local total = self.rowsHeight or 0
    if total > view then
        local trackH = view
        local thumbH = max(16, floor(trackH * view / total))
        local maxScroll = total - view
        local ty = top + floor((trackH - thumbH) * (self.scroll or 0) / maxScroll)
        D.rect(self, x + w - 5, ty, 3, thumbH, "border")
    end
end

--- Dica do cadeado sob o mouse: o que o nivel desbloqueia e o nivel atual do jogador.
function Win:drawLockTip()
    if self.isCollapsed or not self.lockHits then return end
    local mx, my = self:getMouseX(), self:getMouseY()
    local hit
    for i = 1, #self.lockHits do
        local r = self.lockHits[i]
        if mx >= r.x and mx < r.x + r.w and my >= r.y and my < r.y + r.h then hit = r; break end
    end
    if not hit then return end
    local lk = hit.lock
    local title = tr("Locked", lk.level)
    local lines = wrap(tr("LockWhat_" .. lk.what), TIP_W - 2 * T.space.sm, "body")
    local your = tr("LockYour", self.levels and self.levels.skill or 0)
    local lineH = T.fontH.body + 2
    local th = 2 * T.space.sm + T.fontH.body + T.space.xs + (#lines + 1) * lineH + T.space.xs
    local tx = min(mx + 16, self.width - TIP_W - T.space.xs)
    local ty = my + 20
    if ty + th > self.height - T.space.xs then ty = my - th - 8 end
    D.panel(self, tx, ty, TIP_W, th, "card", "title", "border")
    I.draw(self, "lock", tx + T.space.sm, ty + T.space.sm, 16, "warn")
    D.text(self, title, tx + T.space.sm + 22, ty + T.space.sm, "warn", "body")
    local ly = ty + T.space.sm + T.fontH.body + T.space.xs
    for i = 1, #lines do
        D.text(self, lines[i], tx + T.space.sm, ly, "text", "body")
        ly = ly + lineH
    end
    D.text(self, your, tx + T.space.sm, ly + T.space.xs, "dim", "body")
    self.tipShown = hit
end

function Win:render()
    RZUI.Window.render(self)
    self.tipShown = nil
    self:drawLockTip()
end

-- Abrir ----------------------------------------------------------------------------------------

function Win.open(animal, player)
    if not animal then return nil end
    local id = animal:getAnimalID()
    local inst = Win.instances[id]
    if inst and inst.animal == animal then
        inst:setVisible(true)
        inst:bringToTop()
        return inst
    end
    if inst then inst:close() end
    local core = getCore()
    inst = Win:new(floor((core:getScreenWidth() - WIN_W) / 2), floor((core:getScreenHeight() - WIN_H) / 2), animal, player)
    inst:initialise()
    inst:addToUIManager()
    inst:setVisible(true)
    Win.instances[id] = inst
    return inst
end

return Win
