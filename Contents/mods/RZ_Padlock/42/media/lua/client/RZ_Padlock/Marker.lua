--[[ RZ_Padlock/Marker.lua ----------------------------------------------------------------------

    Icone de cadeado flutuando sobre cada porta com cadeado perto do jogador (so visual, local).
    Usa o icone "lock" e os tokens do RZ_UIKit; sem o kit nao desenha nada. Liga/desliga em
    Mod Options (rzpadlock_marker). A lista de portas vem de RZPadlock.Client.doors.
]]

require "RZ_Padlock/Core"

local P = RZPadlock

if P.kitActive() then
    pcall(require, "RZUI/Icons")
    pcall(require, "RZUI/Options")
end
if RZUI and RZUI.Options and RZUI.Options.register then
    RZUI.Options.register("rzpadlock_marker", true, "UI_RZPadlock_Opt_marker", "UI_RZPadlock_Opt_marker_tip")
end

local Marker = ISUIElement:derive("RZPadlock_Marker")

local ICON = 16             -- tamanho base do icone (dividido pelo zoom)
local PAD = 4
local RISE = 88             -- altura acima do chao do quadrado
local MAX_DIST = 8

function Marker:new()
    -- 1x1 em (0,0): desenha pela tela toda sem capturar o mouse
    local o = ISUIElement.new(self, 0, 0, 1, 1)
    return o
end

function Marker:render()
    local kit = RZUI
    if not (kit and kit.Icons and kit.Draw and P.Client) then return end
    if kit.Options and kit.Options.enabled and not kit.Options.enabled("rzpadlock_marker") then return end
    local player = getSpecificPlayer(0)
    if not player then return end

    local zoom = getCore():getZoom(0)
    local size = math.floor(ICON / zoom)
    if size < 8 then return end
    local pad = math.max(2, math.floor(PAD / zoom))
    local box = size + 2 * pad
    local offX, offY = -getPlayerScreenLeft(0), -getPlayerScreenTop(0)

    for _, door in ipairs(P.Client.doors) do
        local sq = door:getSquare()
        local state = P.getState(door)
        if sq and state and math.abs(sq:getX() - player:getX()) <= MAX_DIST
           and math.abs(sq:getY() - player:getY()) <= MAX_DIST then
            -- a porta fica na borda norte ou oeste do quadrado
            local wx, wy = sq:getX(), sq:getY()
            if door:getNorth() then wx = wx + 0.5 else wy = wy + 0.5 end
            local sx = isoToScreenX(0, wx, wy, sq:getZ()) + offX
            local sy = isoToScreenY(0, wx, wy, sq:getZ()) + offY - RISE / zoom
            local x, y = math.floor(sx - box / 2), math.floor(sy - box / 2)
            local locked = (state == "locked")
            kit.Draw.panel(self, x, y, box, box, "chip", "card", "border")
            kit.Icons.draw(self, "lock", x + pad, y + pad, size, locked and "text" or "dim")
        end
    end
end

local instance = nil

Events.OnGameStart.Add(function()
    if instance then return end
    instance = Marker:new()
    instance:initialise()
    instance:addToUIManager()
    instance:backMost()
end)
