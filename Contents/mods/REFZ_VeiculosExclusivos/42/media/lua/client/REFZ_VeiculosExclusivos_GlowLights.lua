-- Luz no chao dos veiculos com glow.
--
-- O brilho das listras e truque de shader: a mascara marca aqueles pixels como zona de farol
-- e o vehicle.frag desenha eles pelo mapa de lights. Isso so colore o carro -- luz no asfalto
-- precisa de uma luz de mundo, do mesmo tipo que a barra de luzes da policia usa.
-- Entao aqui: uma IsoLightSource por carro listado em COLOURS, enquanto os farois dele podem acender.
--
-- Uma luz nao pode ser movida: x/y/z chegam no renderer nativo uma unica vez, quando ela e
-- adicionada. Por isso ela e trocada por outra quando o carro anda STRIDE quadrados (cada troca
-- suja a iluminacao por uns dois frames). So carros a menos de NEAR quadrados de um player local
-- recebem luz. A cor chega dobrada no renderer, entao passamos a metade.
-- Client only: farol e skin ja sincronizam sozinhos, a luz e local.

local COLOURS = {
	["Base.92nissanGTRPulseGlow"]           = { 62, 239, 255 },
	["Base.78lamboCountachLP400ViceNeon"]      = { 255, 45, 150 },
	["Base.78lamboCountachLP400SViceNeon"]     = { 255, 45, 150 },
	["Base.78lamboCountachLP400ScbViceNeon"]   = { 255, 45, 150 },
	["Base.78lamboCountachLP400MiamiGlow"]     = { 255, 70, 180 },
	["Base.78lamboCountachLP400SMiamiGlow"]    = { 255, 70, 180 },
	["Base.78lamboCountachLP400ScbMiamiGlow"]  = { 255, 70, 180 },
};

local RADIUS = 4;       -- quadrados; a barra de luzes vanilla usa 8
local SCAN_TICKS = 30;  -- de quantos em quantos ticks os carros carregados sao varridos
local STRIDE = 2;       -- quadrados que o carro anda antes da luz ser trocada
local NEAR = 30;        -- quadrados de distancia de um player local

local lit = {};         -- vehicle -> { light = IsoLightSource, x, y, z }
local ticks = 0;
local disabled = false;

-- Preferencia de quem joga, por carro: desliga SO a luz no chao (o brilho das
-- listras e do shader e continua aceso com o farol). Fica no ModData do player,
-- nao no do veiculo: e coisa de cliente, nada disso vai para o servidor nem
-- muda o carro para os outros. A chave e o id do veiculo.
-- Em tela dividida vale o player 1, que e de quem a tela principal desenha.
local function prefs()
	local player = getPlayer();
	if not player then return nil; end
	local md = player:getModData();
	md.REFZ_GlowGroundOff = md.REFZ_GlowGroundOff or {};
	return md.REFZ_GlowGroundOff;
end

local function groundLightOff(v)
	local p = prefs();
	return p ~= nil and p[tostring(v:getId())] == true;
end

local function nearPlayer(v)
	local vx, vy = v:getX(), v:getY();
	local count = getNumActivePlayers and getNumActivePlayers() or 1;
	for i = 0, count - 1 do
		local p = getSpecificPlayer(i);
		if p and math.abs(p:getX() - vx) <= NEAR and math.abs(p:getY() - vy) <= NEAR then
			return true;
		end
	end
	return false;
end

local function wantsGlow(v)
	local c = COLOURS[v:getScriptName()];
	if c and not groundLightOff(v) and v:getHeadlightsOn() and v:getHeadlightCanEmmitLight() and nearPlayer(v) then
		return c;
	end
	return nil;
end

local function drop(cell, v)
	cell:removeLamppost(lit[v].light);
	lit[v] = nil;
end

local function place(cell, v, c)
	local x, y, z = math.floor(v:getX()), math.floor(v:getY()), math.floor(v:getZ());
	local st = lit[v];
	if st and math.abs(st.x - x) < STRIDE and math.abs(st.y - y) < STRIDE and st.z == z then
		return;
	end
	if st then cell:removeLamppost(st.light); end
	local light = IsoLightSource.new(x, y, z, c[1] / 510, c[2] / 510, c[3] / 510, RADIUS);
	cell:addLamppost(light);
	lit[v] = { light = light, x = x, y = y, z = z };
end

local function scan(cell)
	local standing = cell:getLamppostPositions();
	local it = cell:getVehicles():iterator();
	while it:hasNext() do
		local v = it:next();
		-- a engine descarta sem avisar uma luz que saiu dos limites carregados
		if lit[v] and not standing:contains(lit[v].light) then lit[v] = nil; end
		if not lit[v] then
			local c = wantsGlow(v);
			if c then place(cell, v, c); end
		end
	end
end

local function tick()
	local cell = getCell();
	if not cell then return; end
	ticks = ticks + 1;
	if ticks >= SCAN_TICKS then
		ticks = 0;
		scan(cell);
	end
	local tracked;
	for v in pairs(lit) do
		tracked = tracked or {};
		tracked[#tracked + 1] = v;
	end
	if not tracked then return; end
	local vehicles = cell:getVehicles();
	for i = 1, #tracked do
		local v = tracked[i];
		local c = vehicles:contains(v) and wantsGlow(v);
		if c then place(cell, v, c); else drop(cell, v); end
	end
end

local function onTick()
	if disabled then return; end
	local ok, err = pcall(tick);
	if not ok then
		disabled = true;
		print("[REFZ_Glow] luz no chao desligada apos um erro: " .. tostring(err));
	end
end

Events.OnTick.Add(onTick);

-- ---------------------------------------------------------------------------
-- Opcao na roleta do veiculo, logo ao lado da que liga o farol.
--
-- A roleta e montada de uma vez por ISVehicleMenu.showRadialMenu, sem nenhum
-- evento para mods entrarem, entao envolvemos a funcao: ela monta e mostra a
-- roleta, e depois acrescentamos nossa fatia. Pode ser depois do
-- addToUIManager porque ISRadialMenu:addSlice so poe a fatia na lista -- a
-- posicao de cada uma e calculada na hora de desenhar, pelo total.
--
-- A roleta tambem fecha quando ja estava aberta (o jogador apertou de novo):
-- nesse caso showRadialMenu some com ela e nao ha fatia nenhuma para adicionar,
-- por isso a checagem de isReallyVisible.

local function onToggleGroundLight(playerObj, vehicle)
	local p = prefs();
	if not p then return; end
	local key = tostring(vehicle:getId());
	p[key] = (p[key] ~= true) or nil;   -- nil em vez de false: nao deixa lixo no ModData
	ticks = SCAN_TICKS;                 -- acende de novo na proxima passada, sem esperar
end

if not (ISVehicleMenu and ISVehicleMenu.showRadialMenu) then
	print("[REFZ_Glow] ISVehicleMenu nao encontrado: opcao da roleta nao instalada.");
	return;
end

local superShowRadialMenu = ISVehicleMenu.showRadialMenu;

function ISVehicleMenu.showRadialMenu(playerObj)
	superShowRadialMenu(playerObj);

	local ok, err = pcall(function()
		local vehicle = playerObj and playerObj:getVehicle();
		if not vehicle or not COLOURS[vehicle:getScriptName()] then return; end
		if not vehicle:isDriver(playerObj) or not vehicle:hasHeadlights() then return; end

		local menu = getPlayerRadialMenu(playerObj:getPlayerNum());
		if not menu or not menu:isReallyVisible() then return; end

		if groundLightOff(vehicle) then
			menu:addSlice(getText("IGUI_REFZ_GlowGroundOn"),
				getTexture("media/ui/vehicles/vehicle_lightsON.png"),
				onToggleGroundLight, playerObj, vehicle);
		else
			menu:addSlice(getText("IGUI_REFZ_GlowGroundOff"),
				getTexture("media/ui/vehicles/vehicle_lightsOFF.png"),
				onToggleGroundLight, playerObj, vehicle);
		end
	end);

	if not ok then
		print("[REFZ_Glow] fatia da roleta ignorada apos um erro: " .. tostring(err));
	end
end
