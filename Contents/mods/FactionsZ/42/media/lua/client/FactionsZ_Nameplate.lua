-- ============================================================
-- FactionsZ_Nameplate.lua - Faction crest before the name above players' heads
-- Mod: Factions Z | Build 42
--
-- The engine draws the name above each player itself (IsoGameCharacter.updateUserName /
-- renderlast) as ONE centred TextDrawObject in UIFont.Small:
--     [img=voiceon ][ROLE ][col=r,g,b][TAG][/] name[ skull][ car key]
-- That text cannot take a tinted icon, so we draw the crest ourselves, just left of
-- that line, in the faction colour and at the font's height. To know where the line
-- starts we rebuild the same markup (minus the voice icon, which Lua cannot see) and
-- measure it with a TextDrawObject of our own, exactly like the engine measures it.
--
-- Data: crest/colour per faction comes from the server ("Crests", keyed by lowercase
-- faction name), asked for once when an unknown faction shows up and pushed to every
-- client when an owner changes the style. Per frame we only project the cached line of
-- each visible player; the faction lookup and the measuring run every REFRESH_TICKS.
-- No faction / tag hidden / name hidden / in a vehicle = nothing drawn.
-- ============================================================

require "ISUI/ISUIElement"

FactionsZ = FactionsZ or {}
FactionsZ.Nameplate = FactionsZ.Nameplate or {}
local N = FactionsZ.Nameplate

local REFRESH_TICKS = 30        -- faction / text re-check per player (about 0.5 s)
local ASK_EVERY_MS = 30000      -- at most one "RequestCrests" per 30 s
local NAME_RISE = 128           -- engine: getNameCoords(..., offsetY + 128, ...)
local GAP = 2                   -- pixels between the crest and the text

local crests = nil              -- lowerName -> { e, c, h } (nil = never received)
local lastAsk = -1e12
local cache = {}                -- username -> per-player line info
local frame = 0
local measurer = nil            -- TextDrawObject like the engine's userName
local TEX = {}

local function nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

local gotCrests = false          -- the server answered "Crests" at least once

local function askCrests()
    local now = nowMs()
    -- An old server never answers "Crests" (it logs "Comando desconhecido"): ask far less often.
    if now - lastAsk < (gotCrests and ASK_EVERY_MS or ASK_EVERY_MS * 10) then return end
    lastAsk = now
    local player = getPlayer()
    if not player then return end
    sendClientCommand(player, FactionsZ.MODULE, "RequestCrests", {})
    -- A server still on an older FactionsZ never answers "Crests": the ranking cards
    -- carry the same style (top factions + the player's own), so ask for those too.
    if not gotCrests then
        sendClientCommand(player, FactionsZ.MODULE, "RequestRanking", {})
    end
end

local function redrawAll()
    for _, info in pairs(cache) do info.next = 0 end
end

function N.onCrests(args)
    if type(args) ~= "table" or type(args.map) ~= "table" then return end
    gotCrests = true
    crests = args.map
    redrawAll()
end

-- Any card/detail the window receives (name + style) also feeds the map.
local function learnOne(card)
    if type(card) ~= "table" or type(card.style) ~= "table" or card.name == nil then return false end
    crests = crests or {}
    crests[string.lower(tostring(card.name))] = { e = card.style.e, c = card.style.c, h = card.style.h }
    return true
end

function N.learn(args)
    if type(args) ~= "table" then return end
    local any = learnOne(args) or learnOne(args.mine)
    if type(args.cards) == "table" then
        for _, card in ipairs(args.cards) do any = learnOne(card) or any end
    end
    if any then redrawAll() end
end

local function crestTexture(e, px)
    local id = e .. "_" .. px
    local tex = TEX[id]
    if tex == nil then
        tex = getTexture("media/ui/FactionsZ/crest_" .. id .. ".png") or false
        TEX[id] = tex
    end
    return tex or nil
end

-- Width of a username markup string, measured the way the engine measures its own.
local function measure(markup)
    if measurer == nil then
        local ok, obj = pcall(function()
            local o = TextDrawObject.new()
            o:setAllowAnyImage(true)
            o:setDefaultFont(UIFont.Small)
            return o
        end)
        measurer = ok and obj or false
    end
    if measurer then
        local ok, w = pcall(function()
            measurer:ReadString(markup)
            return measurer:getWidth()
        end)
        if ok and w then return w end
    end
    -- Fallback: plain text + roughly one small icon per [img].
    local tm = getTextManager()
    local images = 0
    for _ in markup:gmatch("%[img=") do images = images + 1 end
    local plain = markup:gsub("%[img=[^%]]*%]", ""):gsub("%[col=[^%]]*%]", ""):gsub("%[/%]", "")
    return tm:MeasureStringX(UIFont.Small, plain) + images * 16
end

local function hasCap(role, capName)
    local ok, yes = pcall(function()
        return role ~= nil and Capability ~= nil and Capability[capName] ~= nil
            and role:hasCapability(Capability[capName])
    end)
    return ok and yes == true
end

local function serverBool(name)
    local ok, v = pcall(function() return getServerOptions():getBoolean(name) end)
    if ok then return v end
    return nil
end

-- Rebuilds what the engine would write above `p` and returns the cache entry, with
-- `crest` = nil when nothing must be drawn. Mirrors IsoGameCharacter.updateUserName.
local function refresh(info, p, viewer)
    info.crest = nil
    local self = (p == viewer)
    local viewerStats = hasCap(viewer:getRole(), "CanSeePlayersStats")
    local canSeeAll = viewer:canSeeAll()

    if p:getVehicle() then return end                         -- the engine re-aligns it there
    if not self and p:isInvisible() and not viewerStats then return end
    if not self and not canSeeAll and serverBool("MouseOverToSeeDisplayName") then return end

    -- Is the name (and so the tag) written at all?
    local showName = true
    if self then showName = getCore():isShowYourUsername() end
    if serverBool("DisplayUserName") == false and serverBool("ShowFirstAndLastName") == false and not canSeeAll then
        showName = false
    end
    if not showName then return end

    local faction = Faction.getPlayerFaction(p)
    if not faction then return end
    local tag = faction:getTag()
    if not tag or tag == "" then return end
    if not (p:isShowTag() or self or Faction.getPlayerFaction(viewer) == faction) then return end
    if p:isDisguised() and not viewerStats then return end

    local style = crests and crests[string.lower(tostring(faction:getName() or ""))]
    if not style then askCrests(); return end
    style = FactionsZ.cleanStyle(style, "")

    -- Same markup as the engine (colours do not change the width).
    local markup = "[col=255,255,255][" .. tag .. "][/] " .. tostring(p:getDisplayName() or "")
    local role = p:getRole()
    if hasCap(role, "ToggleWriteRoleNameAbove") and p:isShowAdminTag() then
        markup = "[col=255,255,255]" .. tostring(role:getName()) .. "[/] " .. markup
    end
    -- Skull: IsoGameCharacter.checkPVP is private, so its rule is copied here with public calls.
    local pvp = false
    local safety = p:getSafety()
    if safety and not safety:isEnabled() and serverBool("ShowSafety") ~= false
       and not NonPvpZone.getNonPvpZone(math.floor(p:getX()), math.floor(p:getY())) then
        if not self and Faction.getPlayerFaction(viewer) == faction then
            pvp = p:isFactionPvp()
        else
            pvp = true
        end
    end
    if pvp then markup = markup .. " [img=media/ui/Skull1.png]" end
    if self then
        local veh = p:getNearVehicle()
        if veh and veh:getPartById("Engine") then
            local okKey, hasKey = pcall(function()
                return p:getInventory():haveThisKeyId(veh:getKeyId()) ~= nil or veh:isHotwired()
                    or (SandboxVars and SandboxVars.VehicleEasyUse == true)
            end)
            if okKey and hasKey then markup = markup .. " [img=media/ui/CarKey.png,255,255,255]" end
        end
    end

    if markup ~= info.markup then
        info.markup = markup
        info.width = measure(markup)
    end
    info.crest = style.e
    info.color = FactionsZ.styleColor(style)
end

-- Same visibility test as IsoGameCharacter.canSeePlayer.
local function visible(p, viewer)
    if p == viewer or viewer:canSeeAll() then return true end
    local sq = p:getCurrentSquare()
    if not (sq and sq:getCanSee(0)) then return false end
    local ok, yes = pcall(function() return viewer:checkCanSeeClient(p) end)
    return not ok or yes == true
end

-- ------------------------------------------------------------
-- Drawing: a 1x1 element at (0,0), behind every window.
-- ------------------------------------------------------------

local Layer = ISUIElement:derive("FactionsZ_NameplateLayer")

function Layer:new()
    local o = ISUIElement.new(self, 0, 0, 1, 1)
    o.anchorLeft, o.anchorTop = true, true
    return o
end

function Layer:drawFor(p, viewer, info, size, px, zoom, left, top)
    local x, y, z = p:getX(), p:getY(), p:getZ()
    -- Engine: getNameCoords(x, y, z, offsetX, offsetY + 128, zoom) then minus the text height.
    local sx = isoToScreenX(0, x, y, z) - left - p:getOffsetX() / zoom
    local sy = isoToScreenY(0, x, y, z) - top - (p:getOffsetY() + NAME_RISE) / zoom
    local textH = p:getUserNameHeight()
    if textH <= 0 then textH = size end
    sy = math.floor(sy) - textH
    local cx = math.floor(sx) - info.width / 2 - GAP - size
    local cy = sy + math.floor((textH - size) / 2)
    local tex = crestTexture(info.crest, px)
    if tex then
        local c = info.color
        self:drawTextureScaled(tex, cx, cy, size, size, 1, c.r, c.g, c.b)
    end
end

function Layer:render()
    if not isClient() then return end
    local viewer = getSpecificPlayer(0)
    if not viewer then return end
    local players = getOnlinePlayers()

    frame = frame + 1
    local size = getTextManager():getFontHeight(UIFont.Small)
    local px = size <= 16 and 16 or 24
    local zoom = getCore():getZoom(0)
    local left, top = getPlayerScreenLeft(0), getPlayerScreenTop(0)

    local function one(p)
        if not p or p:isDead() then return end
        local name = p:getUsername()
        local info = cache[name]
        if not info then
            info = { next = 0 }
            cache[name] = info
        end
        if info.seen == frame then return end
        info.seen = frame
        if frame >= info.next then
            info.next = frame + REFRESH_TICKS
            local ok, err = pcall(refresh, info, p, viewer)
            if not ok then
                info.crest = nil
                if not info.errored then
                    info.errored = true
                    print("[FactionsZ] ERRO no brasao sobre a cabeca de " .. tostring(name) .. ": " .. tostring(err))
                end
            end
        end
        if info.crest and visible(p, viewer) then
            self:drawFor(p, viewer, info, size, px, zoom, left, top)
        end
    end

    one(viewer)                     -- not always in the online list on the client
    if players then
        for i = 0, players:size() - 1 do one(players:get(i)) end
    end

    -- Forget players who left (every ~10 s).
    if frame % 600 == 0 then
        for name, info in pairs(cache) do
            if (info.seen or 0) < frame - 600 then cache[name] = nil end
        end
    end
end

local layer = nil

local function onGameStart()
    if layer or not isClient() then return end
    layer = Layer:new()
    layer:initialise()
    layer:addToUIManager()
    layer:backMost()
end

Events.OnGameStart.Add(onGameStart)

print("[FactionsZ] FactionsZ_Nameplate.lua carregado.")
