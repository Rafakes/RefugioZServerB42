-- REFZ_GERAL - ID estavel no RV interior (modPROJECTRVInterior)
--
-- O mod de RV guarda "quem esta em qual sala" em
-- ModData modPROJECTRVInterior.Players[pmd.projectRV_playerId], e o id e um
-- numero aleatorio criado no modData do personagem. Esse modData nao
-- sobrevive entre sessoes no servidor, entao cada entrada num RV cria um id
-- novo e a entrada antiga fica para sempre (36 mil para ~1.600 jogadores).
--
-- Aqui o id passa a ser "u:<usuario>": uma entrada por jogador, reaproveitada.
-- Se o mod ja tiver criado um id aleatorio, a entrada e movida para o id
-- estavel. Funciona antes ou depois do handler do RV:
--   * antes: o RV ja usa o id estavel;
--   * depois: a entrada criada com o id aleatorio e movida.
-- O cliente MP do RV nao usa esse id (so o servidor), entao nada muda para o
-- jogador.

if isClient() then return end

local RV_KEY = "modPROJECTRVInterior"

local function idEstavel(player)
    local user = player and player.getUsername and player:getUsername() or nil
    if not user or user == "" then return nil end
    return "u:" .. user
end

local function normalizar(player)
    local estavel = idEstavel(player)
    if not estavel then return end
    local pmd = player:getModData()
    local atual = pmd.projectRV_playerId
    if atual == estavel then return end

    local rv = ModData.exists(RV_KEY) and ModData.get(RV_KEY) or nil
    if rv and type(rv.Players) == "table" and atual ~= nil and rv.Players[atual] ~= nil then
        -- a entrada do id aleatorio e a mais nova: ela vale
        rv.Players[estavel] = rv.Players[atual]
        rv.Players[atual] = nil
    end
    pmd.projectRV_playerId = estavel
end

Events.OnClientCommand.Add(function(module, command, player, args)
    if module ~= "RVServer" or not player then return end
    normalizar(player)
end)

REFZ_GERAL = REFZ_GERAL or {}
REFZ_GERAL.RVFix = { normalizar = normalizar, idEstavel = idEstavel }
