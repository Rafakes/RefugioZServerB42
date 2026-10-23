-- ==== WB_SAFEEVENT_SHIM ====
-- ★ 第十轮x+：本文件的全部事件回调都改走 safeEvent()，异常只记日志、
--   绝不冒进 Java 栈（详见 shared/WB_SafeEvent.lua 头部说明）。
--   这里自带兜底定义，不依赖 shared 目录的加载顺序。
local safeEvent = (WB and WB.safeEvent) or function(name, fn)
	if type(fn) ~= "function" then return nil end
	local ev = nil
	pcall(function() ev = Events[name] end)
	if ev == nil or ev.Add == nil then return nil end
	local w = function(...)
		pcall(fn, ...)
	end
	pcall(function() ev.Add(w) end)
	return w
end
-- ==== /WB_SAFEEVENT_SHIM ====

require "Items/Distributions"

local function sb(name, fallback)
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects." .. name)
	if opt then return opt:getValue() end
	return fallback
end

local function sbReady(name)
	local so = getSandboxOptions()
	return (so and so:getOptionByName("WillowbrookEffects." .. name)) ~= nil
end

SuburbsDistributions.xiaozhangware = {
	all =
	{
		rolls = 3,
		items = {
			"WoodAxe", 100,
		}
	},
	crate =
	{
		rolls = 1,
		items = {
			"WoodAxe", 100,
		}
	},
}

SuburbsDistributions.ketana = {
	dresser =
	{
		rolls = 2,
		items = {
			"Katana", 100,
		}
	}
}

SuburbsDistributions.sls = {
	metal_shelves =
	{
		rolls = 5,
		items = {
			"Nightstick", 100,
		}
	}
}

SuburbsDistributions.dachui = {
	militarycrate =
	{
		rolls = 2,
		items = {
			"Sledgehammer2", 100,
		}
	}
}

SuburbsDistributions.anpeiyao = {
	all =
	{
		rolls = 3,
		items = {
			"MyPotions.AngelPotion", 100,
		}
	},
	metal_shelves =
	{
		rolls = 2,
		items = {
			"TheyKnew.Zomboxivir", 100,
		}
	},
}

SuburbsDistributions.miaozhun = {
	shelves =
	{
		rolls = 4,
		items = {
			"BookAimingSet", 50,
			"BookReloadingSet", 50,
		}
	},
}

SuburbsDistributions.fangzhi = {
	shelves =
	{
		rolls = 10,
		items = {
			"FabricRoll_Cotton", 50,
			"Yarn", 50,
		}
	},
	counter =
	{
		rolls = 10,
		items = {
			"Thread", 100,
		}
	},
}

SuburbsDistributions.chaye = {
	wardrobe =
	{
		rolls = 15,
		items = {
			"Teabag2", 100,
		}
	},
	fridge =
	{
		rolls = 15,
		items = {
			"Teabag2", 100,
		}
	},
}

SuburbsDistributions.lymm = {
	shelves =
	{
		rolls = 10,
		items = {
			"OilVegetable", 50,
			"OilOlive", 50,
		}
	},
	counter =
	{
		rolls = 10,
		items = {
			"Rice", 33,
			"Flour2", 33,
			"Cornmeal2", 33,
		}
	},
}

SuburbsDistributions.hexian = {
	displaycasebutcher =
	{
		rolls = 10,
		items = {
			"Lobster", 25,
			"LargemouthBass", 25,
			"FreshwaterDrum", 25,
			"GreenSunfish", 25,
		}
	},
	fridge =
	{
		rolls = 10,
		items = {
			"Lobster", 25,
			"LargemouthBass", 25,
			"FreshwaterDrum", 25,
			"GreenSunfish", 25,
		}
	},
}

SuburbsDistributions.Ash = {
	metal_shelves =
	{
		rolls = 1,
		items = {
			"Ashbringer", 100,
		}
	}
}

SuburbsDistributions.Maiduo = {
	militarycrate =
	{
		rolls = 2,
		items = {
			"Maiduo`s Spear", 100,
		}
	}
}

SuburbsDistributions.dianxin = {
	displaycase =
	{
		rolls = 2,
		items = {
			"CordlessPhone", 100,
		}
	}
}

SuburbsDistributions.jyg = {
	metal_shelves =
	{
		rolls = 2,
		items = {
			"Epoxy Fiberglass Stick", 100,
		}
	}
}

SuburbsDistributions.tangdao = {
	locker =
	{
		rolls = 2,
		items = {
			"Hanjian", 100,
		}
	}
}

local MAP_SPAWN_KEYS = { "Ash", "Maiduo", "jyg", "tangdao", "qsz", "qbu", "qbup", "qbz" }
local GUN_ROOM_KEYS  = { "qsz", "qbu", "qbup", "qbz" }
local WB_MAPSPAWN_APPLIED = false
local WB_GUNLOOT_APPLIED  = false

local function applyMapSpawnSetting()
	if WB_MAPSPAWN_APPLIED then return end
	if not sbReady("EnableMapSpawns") then
		print("[WB-Distributions] sandbox not ready yet -> retry on next event")
		return
	end
	WB_MAPSPAWN_APPLIED = true
	local mapSpawns = sb("EnableMapSpawns", true)
	print("[WB-Distributions] sandbox read: EnableMapSpawns=" .. tostring(mapSpawns))
	if mapSpawns then return end
	for i = 1, #MAP_SPAWN_KEYS do
		local dist = SuburbsDistributions[MAP_SPAWN_KEYS[i]]
		if dist then
			for _, room in pairs(dist) do
				if room and room.items then room.items = {} end
			end
		end
	end
end

Events.OnInitGlobalModData.Add(safeEvent("OnInitGlobalModData", applyMapSpawnSetting))
Events.OnGameStart.Add(safeEvent("OnGameStart", applyMapSpawnSetting))

local function clearRooms(keys)
	for i = 1, #keys do
		local dist = SuburbsDistributions[keys[i]]
		if dist then
			for _, room in pairs(dist) do
				if room and room.items then room.items = {} end
			end
		end
	end
end

local function applyGunLootSetting()
	if WB_GUNLOOT_APPLIED then return end
	if not sbReady("EnableGunLoot") then
		print("[WB-Distributions] sandbox not ready yet -> retry on next event (EnableGunLoot)")
		return
	end
	WB_GUNLOOT_APPLIED = true
	local gunLoot = sb("EnableGunLoot", false)
	print("[WB-Distributions] sandbox read: EnableGunLoot=" .. tostring(gunLoot))
	if gunLoot then return end
	clearRooms(GUN_ROOM_KEYS)
end

Events.OnInitGlobalModData.Add(safeEvent("OnInitGlobalModData", applyGunLootSetting))
Events.OnGameStart.Add(safeEvent("OnGameStart", applyGunLootSetting))

SuburbsDistributions.qsz = {
	counter =
	{
		rolls = 3,
		items = {
			"NP4292G", 100,
			"WB_Suppressor92", 50,
		}
	}
}

SuburbsDistributions.qbu = {
	wardrobe =
	{
		rolls = 3,
		items = {
			"West2Asnape Rifle", 100,
			"WB_SuppressorCloth", 50,
		}
	}
}

SuburbsDistributions.qbup = {
	crate =
	{
		rolls = 5,
		items = {
			"Type 97-1 Pump Shotgun", 100,
			"WB_SuppressorShotgun", 50,
		}
	}
}

SuburbsDistributions.qbz = {
	crate =
	{
		rolls = 3,
		items = {
			"QBZ192", 100,
			"WB_Suppressor192", 50,
		}
	}
}

SuburbsDistributions.dianhan = {
	shelves =
	{
		rolls = 3,
		items = {
			"WeldingMask", 33,
			"BlowTorch", 33,
			"PropaneTank", 33,
		}
	}
}

SuburbsDistributions.taoyi = {
	shelves =
	{
		rolls = 15,
		items = {
			"Claybag", 25,
			"Sandbag", 25,
			"Gravelbag", 25,
			"Bucket", 25,
		}
	}
}

SuburbsDistributions.ganxian = {
	counter =
	{
		rolls = 15,
		items = {
			"Sugar", 25,
			"Soysauce", 25,
			"RiceVinegar", 25,
			"BalsamicVinegar", 25,
		}
	}
}

SuburbsDistributions.ganxiancangku = {
	cardboardbox =
	{
		rolls = 15,
		items = {
			"Sugar", 25,
			"Soysauce", 25,
			"RiceVinegar", 25,
			"BalsamicVinegar", 25,
		}
	}
}

SuburbsDistributions.yanjiu = {
	displaycase =
	{
		rolls = 15,
		items = {
			"CoffeeLiquer", 25,
			"Rum", 25,
			"CigarettePack", 25,
			"Cigar", 25,
		}
	}
}

SuburbsDistributions.yanjiucangku = {
	cardboardbox =
	{
		rolls = 15,
		items = {
			"CoffeeLiquer", 25,
			"Rum", 25,
			"CigarettePack", 25,
			"Cigar", 25,
		}
	}
}

SuburbsDistributions.zhadan = {
	crate =
	{
		rolls = 15,
		items = {
			"PipeBomb", 100,
		}
	}
}

WB_LIUXI_ROOMS = {
	xiaozhangware = true, ketana = true, sls = true, dachui = true,
	anpeiyao = true, miaozhun = true, fangzhi = true, chaye = true,
	lymm = true, hexian = true, Ash = true, Maiduo = true,
	dianxin = true, jyg = true, tangdao = true, qsz = true,
	qbu = true, qbup = true, qbz = true, dianhan = true,
	taoyi = true, ganxian = true, ganxiancangku = true, yanjiu = true,
	yanjiucangku = true, zhadan = true,
	mujujiagong = true, mujujiagong2 = true, mujujiagong3 = true, Niumabao = true,
}
