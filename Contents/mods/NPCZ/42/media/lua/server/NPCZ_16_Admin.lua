-- NPCZ: the admin's hand.
--
-- Two commands, both behind the access-level gate, so the mod can be tested
-- on its own before any consumer mod exists: put somebody here, take
-- somebody away. Consumer mods hire through NPCZ.API, not through this.

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}

local R = NPCZ.Registry
local Server = NPCZ.Server

local function isStaff(player)
    if player == nil then return false end
    -- Single player: the local player is the admin.
    if not (isClient and isClient()) and not (isServer and isServer()) then return true end
    local ok = NPCZ.invoke(player, "isAccessLevel", "admin")
    if ok == true then return true end
    local level = NPCZ.invoke(player, "getAccessLevel")
    level = string.lower(tostring(level or ""))
    return level == "admin" or level == "gm"
end

local function onClientCommand(module, command, player, args)
    if module ~= NPCZ.MODULE then return end
    args = type(args) == "table" and args or {}

    if command == "adminHire" then
        if not isStaff(player) then return Server.toast(player, "Sem permissao.", 255, 120, 120) end
        local record, err = NPCZ.API.hire({
            x = args.x, y = args.y, z = args.z,
            dir = args.dir,
            role = args.role or "guard",
            owner = "npcz:admin",
            label = args.label,
        })
        if record == nil then
            return Server.toast(player, "Falhou: " .. tostring(err), 255, 140, 140)
        end
        Server.toast(player, record.name .. " assumiu o posto.", 160, 255, 160)
        Server.syncAll()
        return
    end

    if command == "adminDismiss" then
        if not isStaff(player) then return Server.toast(player, "Sem permissao.", 255, 120, 120) end
        local record = R.get(args.id)
        if record == nil then return Server.toast(player, "NPC nao encontrado.", 255, 140, 140) end
        local name = record.name
        R.dismiss(record.id, "admin")
        Server.toast(player, name .. " foi dispensado.", 220, 220, 220)
        Server.syncAll()
        return
    end
end

Events.OnClientCommand.Add(onClientCommand)
