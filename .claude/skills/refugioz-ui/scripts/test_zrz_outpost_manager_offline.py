#!/usr/bin/env python3
"""Teste offline do Gerenciador de outpost e de "Meus outposts" (ZonesRefugioZ, janelas RZ_UIKit).

Carrega o Lua REAL (ZRZ_OutpostManager.lua, ZRZ_OutpostUserPanel.lua e os classicos de reserva) sobre o
motor de UI simulado do kit (test_kit_offline). Os dados do posto (ZRZ_OutpostUI), os NPCs e a area sao
stubs minimos. Confere:
  Gerenciador: 6 abas, estado do cabecalho, barras com cor de estado, botoes bloqueados com o motivo,
  manutencao/auto/nivel mandam o pedido certo, estoque e loja (selecao mantida, pegar/vender/preco/comprar),
  equipe (contratar, dispensar com confirmacao), faccao (tesoureiro, distribuir, taxas, abandonar com
  confirmacao), somente leitura para quem nao e dono, fecha sozinho se o posto some, sem o kit abre a classica.
  Meus outposts: linhas da faccao com os mais urgentes primeiro + o posto onde o jogador esta, totais,
  aviso de energia baixa 1x por posto (volta a avisar depois de recuperar), botoes Mapa/Gerenciar,
  sem o kit abre a classica. Loja (quantidade, total, so compra dentro), visitante (reivindicar, lances,
  dono vai ao gerenciador), criar posto e contratar no kit; sem o kit, as portas classicas.
  Traducoes nos 3 idiomas e previas PNG.

Requisitos: pip install lupa pillow. Uso: python test_zrz_outpost_manager_offline.py [--out DIR]
"""
import argparse
import json
import pathlib
import re
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parents[4]
ZRZ = REPO / "Contents" / "mods" / "ZonesRefugioZ" / "42" / "media" / "lua"
TRANSLATE = ZRZ / "shared" / "Translate"

failures = []


def check(cond, msg):
    if not cond:
        failures.append(msg)
        print("FALHA:", msg)


def texts_of(ops):
    return [o[1] for o in ops if o[0] == "text"]


def run(outdir):
    import test_kit_offline as K
    lua = K.lua
    texts = json.loads((TRANSLATE / "PTBR" / "UI.json").read_text(encoding="utf-8"))
    lua.globals().__zrz_text = lambda k: texts.get(k, k)

    lua.execute(r'''
package.path = "%s/?.lua;%s/?.lua;" .. package.path
function isServer() return false end
function isClient() return true end
unpack = unpack or table.unpack
function getText(k, ...)
  local s = __zrz_text(k)
  local args = { ... }
  for i, v in ipairs(args) do s = string.gsub(s, "%%%%" .. i, function() return tostring(v) end) end
  return s
end
function ISUIElement:drawTextureScaledAspect(t, x, y, w, h, a, r, g, b)
  __rec("tex", t.path, self:absX() + x, self:absY() + y, w, h, a, r, g, b)
end
function ISUIElement:drawTextureScaled(t, x, y, w, h, a, r, g, b)
  __rec("tex", t.path, self:absX() + x, self:absY() + y, w, h, a, r, g, b)
end
function ISButton:setTitle(t) self.title = t end
function ISButton:setTooltip(t) self.tooltip = t end
function ISCollapsableWindow:close() self:setVisible(false) end
Events.OnGameBoot = { Add = function() end }
Events.OnGameStart = { Add = function(f) __gameStart = f end }
Events.OnTick.Remove = function(f) for i, g in ipairs(__ticks) do if g == f then table.remove(__ticks, i) return end end end
function getMouseX() return 200 end
function getMouseY() return 100 end

package.loaded["ISUI/ISTextEntryBox"] = true
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(title, x, y, w, h) local o = ISPanel.new(self, x, y, w, h) o.text = title or "" o.editable = true return o end
function ISTextEntryBox:getText() return self.text end
function ISTextEntryBox:setText(t) self.text = t end
function ISTextEntryBox:setOnlyNumbers(b) self.onlyNumbers = b end
function ISTextEntryBox:setEditable(b) self.editable = b end
function ISTextEntryBox:isFocused() return false end
function ISTextEntryBox:prerender()
  self:drawRect(0, 0, self.width, self.height, 1, 0.05, 0.05, 0.06)
  self:drawText(self.text, 6, 6, 1, 1, 1, 1, UIFont.Small)
end
package.loaded["ISUI/ISModalDialog"] = true
__modals = {}
ISModalDialog = ISPanel:derive("ISModalDialog")
function ISModalDialog:new(x, y, w, h, text, yesno, target, onclick)
  local o = ISPanel.new(self, x, y, w, h) o.text = text o.target = target o.onclick = onclick table.insert(__modals, o) return o end
function answer(yes) local m = table.remove(__modals) m.onclick(m.target, { internal = yes and "YES" or "NO" }) end
for _, n in ipairs({ "ISUI/ISScrollingListBox", "ISUI/ISCollapsableWindow", "ISUI/ISButton" }) do package.loaded[n] = true end
ISScrollingListBox = ISPanel:derive("ISScrollingListBox")
function ISScrollingListBox:clear() self.items = {} end
function ISScrollingListBox:addItem(name, item) self.items = self.items or {} table.insert(self.items, { item = item }) return self.items[#self.items] end

function getActivatedMods() return { contains = function(_, id) return __kitOn ~= false end } end
__inside = "o1"
__me = "Ana"
function getPlayer()
  return { getX = function() return 10 end, getY = function() return 10 end, getZ = function() return 0 end,
           getUsername = function() return __me end, getPlayerNum = function() return 0 end,
           getInventory = function() return { getItems = function() return { size = function() return 0 end } end } end }
end

ZonesRefugioZ = ZonesRefugioZ or {}
require "ZRZ_Shared"
local ZRZ = ZonesRefugioZ
function ZRZ.findOutpostDefinitionAt(defs) return __inside and defs[__inside] or nil end
function ZRZ.getOutpostSandboxOptions()
  return { maintenanceRubyCost = 5, maintenanceRestorePercent = 10, autoMaintainThresholdPercent = 30,
           maxOutpostLevel = 5, levelUpgradeRubyCost = 50, baseDecayPerRealHour = 1, lowIntegrityAlertPercent = 20,
           maxMemberDiscountPercent = 20, maxOutsiderSurchargePercent = 50, treasuryCoversMaintenance = false }
end
function ZRZ.outpostShopRates(shop) return shop and shop.memberDiscountPercent or 0, shop and shop.outsiderSurchargePercent or 0 end
function ZRZ.getOutpostNPCOptions()
  return { depotMaxFuelLitres = 40, depotMaxScrap = 20, generatorService = true, refuelBelowPercent = 30,
           repairBelowPercent = 50, repairPerScrap = 5 }
end

-- dados do posto (ZRZ_OutpostUI) e NPCs: stubs
package.loaded["ZRZ_OutpostUI"] = true
package.loaded["ZRZ_OutpostNPCShared"] = true
package.loaded["ZRZ_OutpostArea"] = true
package.loaded["ZRZ_OutpostClient"] = true
local function pctOf(r) local m = tonumber(r and r.degradationMax) or 0 if m <= 0 then return 0 end return (r.degradationCurrent or 0) * 100 / m end
ZRZ.OutpostUIData = {
  isOwnerFaction = function(snap, r) return r ~= nil and tostring(r.ownerFactionId) == tostring(snap.playerFactionId) end,
  isFounderPlayer = function(r) return r and r.founderUser == __me end,
  isAdminBypass = function() return false end,
  degradationPercent = pctOf,
  estimatedRealHoursLeft = function(r) return (r and r.degradationCurrent) or 0 end,
  estimatedRealHoursMax = function(r) return (r and r.degradationMax) or 0 end,
  currentDecayRate = function(r) return r and r.hasZombiesNearby and 2 or 1 end,
  hoursUntilContest = function() return 12 end,
  aggregateInventory = function(r)
    local rows = {}
    for id, n in pairs(r.inventory.items or {}) do rows[#rows + 1] = { itemId = id, displayName = id:match("[^.]+$"), amount = n } end
    table.sort(rows, function(a, b) return a.itemId < b.itemId end)
    return rows
  end,
  aggregateListings = function(r)
    local rows = {}
    for _, l in ipairs(r.shop and r.shop.listings or {}) do
      rows[#rows + 1] = { listingId = l.listingId, itemId = l.itemId, displayName = l.itemId:match("[^.]+$"), amount = l.amount, unitPrice = l.unitPrice }
    end
    return rows
  end,
  currentConfigPrice = function(_, _, _, id) return id == "Base.Axe" and 350 or 10 end,
  contestRows = function(r)
    local rows = {}
    for _, b in ipairs(r and r.contest and r.contest.bids or {}) do rows[#rows + 1] = b end
    table.sort(rows, function(a, b) return a.ruby > b.ruby end)
    return rows
  end,
  requestOutpostDetail = function(id) __detail = id end,
  releaseOutpostDetail = function(id) __released = id end,
}
__hired = {}
ZRZ.Outposts = ZRZ.Outposts or {}
ZRZ.Outposts.NPC = {
  KIND_KEEPER = "keeper", KIND_CLERK = "clerk", KIND_MERC = "merc", KINDS = { "keeper", "clerk", "merc" },
  clientAvailable = function() return true end,
  clientHired = function(id, kind) return __hired[kind] end,
  costsOf = function(_, kind) return kind == "merc" and 80 or 40, 5 end,
  requestHire = function(id, kind) __hire = kind end,
  requestDismiss = function(id, kind) __dismiss = kind end,
}
ZRZ.Area = { distanceTo = function() return 5 end, isViewing = function() return __viewing == true end,
             hideView = function() __viewing = false end, view = function() __viewing = true end, COLOR = {} }

__snap = { stateRevision = 1, snapshotGeneration = 1 }
__sent = {}
ZRZ.Outposts.Client = {
  getSnapshot = function() return __snap end,
  sendRequest = function(command, args) table.insert(__sent, { command = command, args = args }) end,
  registerServerHandler = function() end,
  showHalo = function(t) __halo = t end,
}
function lastSent(command)
  for i = #__sent, 1, -1 do if command == nil or __sent[i].command == command then return __sent[i] end end
end
function countSent(command) local n = 0 for _, s in ipairs(__sent) do if s.command == command then n = n + 1 end end return n end

require "ZRZ_OutpostManager"
require "ZRZ_OutpostUserPanel"
M = ZRZ.Outposts.Manager
U = ZRZ.Outposts.MyOutposts
''' % ((ZRZ / "shared").as_posix(), (ZRZ / "client").as_posix()))
    print("Gerenciador e Meus outposts carregaram sem erro.")

    lua.execute(r'''
      __now = 5000000000
      local function def(id, name, typeId) return { id = id, name = name, type = typeId, center = { x = 100, y = 200, z = 0 } } end
      local function rt(id, o)
        local r = { id = id, status = "free", level = 1, degradationMax = 72, degradationCurrent = 72,
                    lastSeenGeneratorState = "missing", contest = { open = false } }
        for k, v in pairs(o or {}) do r[k] = v end
        return r
      end
      __snap = {
        stateRevision = 7, snapshotGeneration = 2, playerFactionId = "f1",
        playerFactionState = { rubyBalance = 1234 },
        definitions = { o1 = def("o1", "Rosewood Food Outpost", "food"), o2 = def("o2", "Riverside Ammo Outpost", "ammo"),
                        o3 = def("o3", "West Point Fuel Outpost", "fuel"), o9 = def("o9", "Livre Tools", "tools") },
        outposts = {
          o1 = rt("o1", { status = "owned", ownerFactionId = "f1", ownerFactionNameCached = "Lobos", level = 3,
                         founderUser = "Ana", treasurerUsers = { "Bia" }, lastSeenGeneratorState = "active",
                         degradationCurrent = 54, treasuryBalance = 900, treasuryEarned = 4000, treasurySpentOnMaintenance = 300,
                         inventory = { totalItems = 9, maxItems = 30, items = { ["Base.Axe"] = 2, ["Base.Nails"] = 7 } },
                         shop = { allowPlayerPricing = true, memberDiscountPercent = 10, outsiderSurchargePercent = 0,
                                  listings = { { listingId = "L1", itemId = "Base.Axe", amount = 1, unitPrice = 350 } } },
                         depot = { fuel = 12.5, parts = 20 },
                         contest = { open = false, bids = {} } }),
          o2 = rt("o2", { status = "owned", ownerFactionId = "f1", ownerFactionNameCached = "Lobos", degradationCurrent = 7,
                         contest = { open = false } }),
          o3 = rt("o3", { status = "owned", ownerFactionId = "f1", ownerFactionNameCached = "Lobos", degradationCurrent = 30,
                         contest = { open = true }, lastSeenGeneratorState = "active" }),
          o9 = rt("o9"),
        },
        factionSummary = {
          o1 = { totalItems = 9, maxItems = 30, treasuryBalance = 900, treasuryEarned = 4000, autoMaintain = true },
          o2 = { totalItems = 0, maxItems = 10, treasuryBalance = 0, treasuryEarned = 0, hasZombiesNearby = true },
          o3 = { totalItems = 5, maxItems = 10, treasuryBalance = 100, treasuryEarned = 50 },
        },
      }
      __hired = { keeper = { name = "Joao", state = "active", hp = 90, food = 80, water = 70, meta = {} } }
    ''')

    # ============================================================ Gerenciador
    lua.execute("__win = ZRZ_OutpostManagerPanel.openPanel('o1')")
    win = lua.eval("__win")
    check(lua.eval("M.instances.o1 == __win") and lua.eval("__detail") == "o1", "openPanel abre a janela do kit e pede o detalhe")
    check(lua.eval("__win.Type") == "ZRZ_OutpostManagerWindow", "janela nova (RZ_UIKit)")
    check(win.x + win.width <= 1920 and win.y + win.height <= 1080, "inteira na tela")
    ops = K.frame([win])
    td = texts_of(ops)
    check("Seguro" in td or any("Seguro" in t for t in td) or win.view.statusColor == "good", "estado seguro no cabecalho")
    check("1234" in td, f"OutCoin da faccao no cabecalho")
    check(win.view.integrityColor == "good" and win.view.storageColor == "info", "cores das barras")
    check(lua.eval("__win.maintainBtn.enable") is not False, "manutencao liberada (dono, OutCoin suficiente)")
    lua.execute("__win:onMaintain()")
    check(lua.eval('lastSent().command') == "requestMaintainOutpost", "manutencao manda o pedido")
    lua.execute("__win:onAutoMaintain()")
    check(lua.eval('lastSent().args.enabled') is True, "liga a manutencao automatica")
    lua.execute("__win:onUpgrade()")
    check(lua.eval('lastSent().command') == "requestUpgradeOutpostLevel", "subir nivel")
    K.rasterize(list(ops), "outpost_manager_summary.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))

    # todas as abas com a mesma altura
    h0 = win.height
    for tab in ("stock", "shop", "depot", "staff", "faction", "summary"):
        lua.execute(f"__win:setTab('{tab}')")
        K.frame([win])
        check(win.height == h0, f"aba {tab} nao muda a altura")

    # estoque
    lua.execute("__win:setTab('stock')")
    K.frame([win])
    check(lua.eval("__win.stockList.count") == 2, "estoque com 2 itens")
    check(lua.eval("__win.takeOneBtn.enable") is False and "Escolha" in (lua.eval("__win.takeOneBtn.tooltip") or "") or
          lua.eval("__win.takeOneBtn.enable") is False, "pegar sem selecao bloqueado")
    lua.execute("__win.stockList:setSelected(2)")
    K.frame([win])
    check(lua.eval("__win.takeOneBtn.enable") is not False, "pegar liberado com selecao")
    lua.execute("__win:onTakeAll()")
    a = lua.eval("lastSent().args")
    check(lua.eval("lastSent().command") == "requestWithdrawOutpostItem" and a.itemId == "Base.Nails" and a.amount == 7, "pegar todos")
    lua.execute("__win:onSellOne()")
    check(lua.eval("lastSent().command") == "requestSendOutpostItemToShop" and lua.eval("lastSent().args.amount") == 1, "por 1 na loja")
    # selecao sobrevive a uma revisao nova
    lua.execute("__snap.stateRevision = 8; __snap.outposts.o1.inventory.items['Base.Bandage'] = 1")
    K.frame([win])
    sel = lua.eval("(__win.stockList:getSelected())")
    check(lua.eval("__win.stockList.count") == 3 and sel is not None and sel.itemId == "Base.Nails", "selecao mantida na mesma chave")
    ops = K.frame([win])
    K.rasterize(list(ops), "outpost_manager_stock.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))

    # loja
    lua.execute("__win:setTab('shop'); __win.shopList:setSelected(1)")
    K.frame([win])
    check(lua.eval("__win.priceEntry.text") == "350", "preco segue a selecao")
    lua.execute("__win.priceEntry:setText('400'); __win:onSetPrice()")
    a = lua.eval("lastSent().args")
    check(lua.eval("lastSent().command") == "requestSetOutpostItemPrice" and a.unitPrice == 400, "definir preco")
    lua.execute("__win:onBuyAll()")
    check(lua.eval("lastSent().command") == "requestBuyOutpostListing" and lua.eval("lastSent().args.listingId") == "L1", "comprar")

    # deposito
    lua.execute("__win:setTab('depot')")
    ops = K.frame([win])
    check(lua.eval("__win.view.depotPartsColor") == "good" and lua.eval("__win.partsBtn.enable") is False, "sucata cheia")
    check(lua.eval("__win.fuelBtn.enable") is False and "gasolina" in (lua.eval("__win.fuelBtn.tooltip") or "").lower(),
          "sem gasolina: bloqueado com o motivo")
    K.rasterize(list(ops), "outpost_manager_depot.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))

    # equipe
    lua.execute("__win:setTab('staff')")
    ops = K.frame([win])
    check(lua.eval("__win.staffBtns.keeper.kind") == "danger" and "Joao" in lua.eval("__win.staffBtns.keeper.title"), "zelador contratado: dispensar")
    lua.execute("__win:onStaff(__win.staffBtns.clerk)")
    check(lua.eval("__hire") == "clerk", "contratar balconista")
    lua.execute("__win:onStaff(__win.staffBtns.keeper)")
    check(lua.eval("__dismiss") is None and lua.eval("#__modals") == 1, "dispensar pergunta antes")
    lua.execute("answer(true)")
    check(lua.eval("__dismiss") == "keeper", "dispensar depois do sim")
    K.rasterize(list(ops), "outpost_manager_staff.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))

    # faccao
    lua.execute("__win:setTab('faction')")
    ops = K.frame([win])
    td = texts_of(ops)
    check(any("Bia" in t for t in td), "tesoureiros na aba Faccao")
    check(lua.eval("__win.treasurerBtn.enable") is False, "tesoureiro sem nome bloqueado")
    lua.execute("__win.treasurerEntry:setText('Caio')")
    K.frame([win])
    lua.execute("__win:onTreasurer()")
    check(lua.eval("lastSent().args.username") == "Caio", "tesoureiro manda o nome")
    lua.execute("__win:onRate(__win.memberRateBtn)")
    a = lua.eval("lastSent().args")
    check(a.memberDiscountPercent == 15 and a.outsiderSurchargePercent == 0, "taxa de membros sobe um passo")
    lua.execute("__win:onDistribute()")
    check(lua.eval("lastSent().command") == "requestDistributeOutpostTreasury", "distribuir tesouro")
    K.rasterize(list(ops), "outpost_manager_faction.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))
    n = lua.eval('countSent("requestAbandonOutpost")')
    lua.execute("__win:onAbandon()")
    check(lua.eval('countSent("requestAbandonOutpost")') == n, "abandonar espera confirmacao")
    lua.execute("answer(false)")
    check(lua.eval('countSent("requestAbandonOutpost")') == n and lua.eval("M.instances.o1") is not None, "nao abandona no nao")

    # somente leitura para quem nao e dono
    lua.execute("__snap.playerFactionId = 'f2'; __snap.stateRevision = 9")
    lua.execute("__win:setTab('summary')")
    K.frame([win])
    check(lua.eval("__win.maintainBtn.enable") is False and "dona" in (lua.eval("__win.maintainBtn.tooltip") or ""),
          "nao dono: manutencao bloqueada com o motivo")
    check(lua.eval("__win.view.subColor") == "warn", "subtitulo somente leitura")
    lua.execute("__snap.playerFactionId = 'f1'")

    # posto excluido fecha a janela
    lua.execute("local d = __snap.definitions.o1; __snap.definitions.o1 = nil; __snap.stateRevision = 10")
    K.frame([win])
    lua.execute("__win:update()")
    check(lua.eval("M.instances.o1") is None and lua.eval("__released") == "o1", "posto excluido fecha e solta o detalhe")
    lua.execute("__snap.definitions.o1 = { id = 'o1', name = 'Rosewood Food Outpost', type = 'food', center = { x = 100, y = 200, z = 0 } }")

    # sem o kit: classica
    # a classica de verdade precisa do vanilla completo: aqui so confere que ela e a escolhida
    lua.execute("""
      ZRZ_OutpostManagerPanel.new = function(cls, x, y, id, title)
        local o = ISPanel.new(ISPanel, x, y, 480, 300)
        o.Type = "ZRZ_OutpostManagerPanel"
        o.outpostId = id
        o.close = function(self) ZRZ_OutpostManagerPanel.instances[self.outpostId] = nil end
        return o
      end""")
    lua.execute("__kitOn = false; __w2 = ZRZ_OutpostManagerPanel.openPanel('o1')")
    check(lua.eval("__w2.Type") == "ZRZ_OutpostManagerPanel", "sem o kit abre a janela classica")
    lua.execute("ZRZ_OutpostManagerPanel.closeAll(); __kitOn = nil")
    check(lua.eval("ZRZ_OutpostManagerPanel.instances.o1") is None, "closeAll fecha as classicas")

    # ============================================================ Meus outposts
    opts = lua.eval("ZonesRefugioZ.getOutpostSandboxOptions()")
    lua.execute("__inside = 'o9'")
    rows = lua.eval("U.buildRows(__snap, ZonesRefugioZ.getOutpostSandboxOptions(), 'o9')")
    ids = [rows[i].outpostId for i in range(1, len(rows) + 1)]
    check(ids == ["o3", "o2", "o1", "o9"], f"disputa, depois menos energia, local no fim: {ids}")
    check(rows[2].low is True and rows[1].low is False and rows[4].mine is False, "pouca energia so abaixo do limite")
    t = lua.eval("U.totals(U.buildRows(__snap, ZonesRefugioZ.getOutpostSandboxOptions(), 'o9'))")
    check((t.mine, t.low, t.contest, t.treasury) == (3, 1, 1, 1000), "totais da faccao")
    check(lua.eval("U.thousands(1234567)") == "1.234.567", "milhar")

    # aviso: 1x por posto, de novo depois de recuperar
    lua.execute("__halo = nil; U.warned = {}; ZonesRefugioZ.Outposts.Client.onPlayerOverview(__snap)")
    check("Riverside" in (lua.eval("__halo") or ""), "aviso de energia baixa ao chegar o resumo")
    lua.execute("__halo = nil; ZonesRefugioZ.Outposts.Client.onPlayerOverview(__snap)")
    check(lua.eval("__halo") is None, "nao repete o aviso")
    lua.execute("__snap.outposts.o2.degradationCurrent = 60; ZonesRefugioZ.Outposts.Client.onPlayerOverview(__snap)")
    lua.execute("__snap.outposts.o2.degradationCurrent = 5; __halo = nil; ZonesRefugioZ.Outposts.Client.onPlayerOverview(__snap)")
    check("Riverside" in (lua.eval("__halo") or ""), "avisa de novo depois de recuperar e cair")
    lua.execute("__snap.outposts.o2.degradationCurrent = 7")

    # pedido do resumo depois de entrar
    n = lua.eval('countSent("requestPlayerOverview")')
    lua.execute("__gameStart(); for _, f in ipairs(__ticks) do f() end")
    lua.execute("__now = __now + 25000; local copy = {} for i, f in ipairs(__ticks) do copy[i] = f end for _, f in ipairs(copy) do f() end")
    check(lua.eval('countSent("requestPlayerOverview")') == n + 1, "pede o resumo uma vez depois de entrar")

    # janela
    lua.execute("__uw = ZonesRefugioZ.Outposts.UserPanel.open()")
    uw = lua.eval("__uw")
    check(lua.eval("__uw.Type") == "ZRZ_MyOutpostsWindow", "botao do painel do jogador abre a janela do kit")
    ops = K.frame([uw])
    td = texts_of(ops)
    check(any("Pouca energia: 1" in t for t in td) and any("Postos: 3" in t for t in td), "chips de totais")
    check(lua.eval("__uw.mapBtn.enable") is False, "mapa sem selecao bloqueado")
    lua.execute("__uw.list:setSelected(1)")
    check(lua.eval("__uw.manageBtn.enable") is False, "gerenciar fora do posto bloqueado")
    lua.execute("__uw.list:setSelected(4)")
    check(lua.eval("__uw.manageBtn.enable") is True, "gerenciar dentro do posto liberado")
    lua.execute("__uw.list:setSelected(2)")
    ops = K.frame([uw])
    K.rasterize(list(ops), "my_outposts.png", outdir, crop=(uw.x, uw.y, uw.x + uw.width, uw.y + uw.height))
    lua.execute("""
      ZRZ_OutpostQuickInfoPanel.new = function(cls, x, y)
        local o = ISPanel.new(ISPanel, x, y, 480, 300)
        o.Type = "ZRZ_OutpostQuickInfoPanel"
        return o
      end""")
    lua.execute("__uw:close(); __kitOn = false; __uw2 = ZonesRefugioZ.Outposts.UserPanel.open()")
    check(lua.eval("__uw2.Type") == "ZRZ_OutpostQuickInfoPanel", "sem o kit abre a classica")
    lua.execute("__kitOn = nil")

    # ============================================================ loja, visitante, criar, contratar
    lua.execute(r"""
      for _, n in ipairs({ "ISUI/ISLabel", "ISUI/ISPanel" }) do package.loaded[n] = true end
      ISLabel = ISLabel or ISPanel:derive("ISLabel")
      package.loaded["ZRZ_OutpostNPCClient"] = true
      ZRZ_OutpostHireDialog = { open = function(id, kind) __classicHire = kind end }
      ZRZ_OutpostWindow = { instance = nil,
        closeOpen = function() if ZRZ_OutpostWindow.instance then ZRZ_OutpostWindow.instance:onClose() end end,
        openForAccess = function(id) __classicVisitor = id end }
      local N = ZonesRefugioZ.Outposts.NPC
      N.normalizeKind = function(k) return k or "keeper" end
      N.sendHire = function(id, kind, female, name) __hireSent = { id = id, kind = kind, female = female, name = name } end
      ZonesRefugioZ.outpostEffectiveUnitPrice = function(p, shop, member) return member and math.floor(p * 0.9) or p end
      ZonesRefugioZ.OUTPOST_TYPES = { "food", "ammo", "fuel" }
      ZonesRefugioZ.Outposts.Admin = { typeLabel = function(t) return ({ food = "Comida", ammo = "Municao", fuel = "Combustivel" })[t] or t end,
                                       typeIcon = function() return "map_pin" end }
      require "ZRZ_OutpostKitWindows"
      KW = ZonesRefugioZ.Outposts.KitWindows
    """)
    print("Janelas menores carregaram sem erro.")
    lua.execute("__inside = 'o1'; __snap.playerFactionId = 'f9'")
    lua.execute("__shop = ZRZ_OutpostShopPanel.open('o1')")
    shop = lua.eval("__shop")
    check(lua.eval("__shop.Type") == "ZRZ_OutpostShopWindow" and lua.eval("ZRZ_OutpostWindow.instance == __shop"), "loja abre no kit")
    K.frame([shop])
    sel = lua.eval("(__shop.list:getSelected())")
    check(sel is not None and sel.listingId == "L1", "primeiro produto ja escolhido")
    check(lua.eval("__shop.buyBtn.enable") is not False and lua.eval("__shop.lessBtn.enable") is False, "comprar liberado dentro, menos bloqueado em 1")
    lua.execute("__shop:onMore()")
    check(lua.eval("__shop.qty") == 1 and lua.eval("__shop.moreBtn.enable") is False, "nao passa do estoque")
    lua.execute("__shop:onBuy()")
    a = lua.eval("lastSent().args")
    check(lua.eval("lastSent().command") == "requestBuyOutpostListing" and a.amount == 1 and a.listingId == "L1", "compra a quantidade")
    lua.execute("__snap.outposts.o1.shop.listings[1].amount = 5; __snap.stateRevision = 30")
    K.frame([shop])
    lua.execute("__shop:onMore(); __shop:onMore()")
    check(lua.eval("__shop.qty") == 3 and "$1050" in lua.eval("__shop.view.detail.totalText"), "quantidade e total")
    lua.execute("__inside = nil")
    lua.execute("__shop:refresh()")
    check(lua.eval("__shop.buyBtn.enable") is False and "dentro" in (lua.eval("__shop.buyBtn.tooltip") or ""), "fora do posto nao compra")
    ops = K.frame([shop])
    K.rasterize(list(ops), "outpost_shop.png", outdir, crop=(shop.x, shop.y, shop.x + shop.width, shop.y + shop.height))
    lua.execute("__inside = 'o1'")

    # visitante: nao dono abre o visitante; dono vai para o gerenciador
    lua.execute("__vis = (ZRZ_OutpostWindow.openForAccess('o9'))")
    vis = lua.eval("__vis")
    check(lua.eval("__vis.Type") == "ZRZ_OutpostVisitorWindow" and lua.eval("ZRZ_OutpostWindow.instance == __vis"), "visitante abre no kit")
    check(lua.eval("KW.shop") is None, "abrir o visitante fecha a loja aberta")
    K.frame([vis])
    check(lua.eval("__vis.claimBtn.enable") is not False, "posto livre: reivindicar liberado")
    lua.execute("__vis:onClaim()")
    check(lua.eval("lastSent().command") == "requestClaimOutpost", "reivindicar manda o pedido")
    ops = K.frame([vis])
    K.rasterize(list(ops), "outpost_visitor.png", outdir, crop=(vis.x, vis.y, vis.x + vis.width, vis.y + vis.height))
    lua.execute("__vis:close(); __vis = ZRZ_OutpostWindow.openForAccess('o3'); __vis:setTab('contest')")
    lua.execute("""__snap.outposts.o3.contest = { open = true, bids = { { factionId = 'f7', factionName = 'Corvos', ruby = 300 },
        { factionId = 'f8', factionName = 'Ursos', ruby = 450 } } }; __vis:refresh()""")
    vis = lua.eval("__vis")
    ops = K.frame([vis])
    check(lua.eval("__vis.bidList.items[1].factionName") == "Ursos", "maior lance primeiro")
    check(lua.eval("__vis.claimBtn.enable") is False, "posto com dono nao se reivindica")
    lua.execute("__vis.bidEntry:setText('2000'); __vis:refresh()")
    check(lua.eval("__vis.bidBtn.enable") is False and "OutCoin" in (lua.eval("__vis.bidBtn.tooltip") or ""), "lance acima do saldo bloqueado")
    lua.execute("__vis.bidEntry:setText('500'); __vis:refresh(); __vis:onBid()")
    check(lua.eval("lastSent().command") == "requestContestBid" and lua.eval("lastSent().args.amount") == 500, "lance enviado")
    K.rasterize(list(ops), "outpost_visitor_contest.png", outdir, crop=(vis.x, vis.y, vis.x + vis.width, vis.y + vis.height))
    lua.execute("__snap.playerFactionId = 'f1'; __vis:close(); __r = ZRZ_OutpostWindow.openForAccess('o1')")
    check(lua.eval("__r.Type") == "ZRZ_OutpostManagerWindow", "dono vai para o gerenciador")
    lua.execute("__r:close()")

    # criar posto
    lua.execute("""__sq = { getX = function() return 100 end, getY = function() return 200 end, getZ = function() return 0 end }
                   __cr = ZRZ_OutpostCreateDialog.open(__sq)""")
    cr = lua.eval("__cr")
    check(lua.eval("__cr.Type") == "ZRZ_OutpostCreateWindow", "criar posto no kit")
    lua.execute("__cr:update()")
    check(lua.eval("__cr.createBtn.enable") is False, "criar sem nome bloqueado")
    lua.execute("__cr:onNextType(); __cr:onNextType(); __cr.nameEntry:setText('Base Sul'); __cr.captureEntry:setText('30'); __cr:update()")
    ops = K.frame([cr])
    K.rasterize(list(ops), "outpost_create.png", outdir, crop=(cr.x, cr.y, cr.x + cr.width, cr.y + cr.height))
    lua.execute("__cr:onCreate()")
    a = lua.eval("lastSent().args")
    check(lua.eval("lastSent().command") == "requestAdminCreateOutpost" and a.type == "fuel" and a.captureRadius == 30
          and a.name == "Base Sul" and a.center.x == 100, "criar manda nome, categoria e raios")
    check(lua.eval("KW.create") is None, "criar fecha a janela")

    # contratar
    lua.execute("__hw = ZRZ_OutpostHireDialog.open('o1', 'merc')")
    hw = lua.eval("__hw")
    check(lua.eval("__hw.Type") == "ZRZ_OutpostHireWindow" and "80" in lua.eval("__hw.hireBtn.title"), "contratar no kit com o custo")
    lua.execute("__hw:onSex(__hw.sexBtns[2]); __hw.nameEntry:setText('  Rita  ')")
    ops = K.frame([hw])
    K.rasterize(list(ops), "outpost_hire.png", outdir, crop=(hw.x, hw.y, hw.x + hw.width, hw.y + hw.height))
    check(lua.eval("__hw.sexBtns[2].kind") == "primary" and lua.eval("__hw.sexBtns[3].kind") == "neutral", "sexo escolhido destacado")
    lua.execute("__hw:onConfirm()")
    h = lua.eval("__hireSent")
    check(h.kind == "merc" and h.female is True and h.name == "Rita", "contratar manda sexo e nome sem espacos")

    # sem o kit: portas classicas
    lua.execute("__kitOn = false; ZRZ_OutpostHireDialog.open('o1', 'clerk'); ZRZ_OutpostWindow.openForAccess('o9')")
    check(lua.eval("__classicHire") == "clerk" and lua.eval("__classicVisitor") == "o9", "sem o kit abre as classicas")
    lua.execute("__kitOn = nil")

    # ============================================================ traducoes
    used = set()
    for f in ("ZRZ_OutpostManager.lua", "ZRZ_OutpostUserPanel.lua", "ZRZ_OutpostKitWindows.lua"):
        used |= set(re.findall(r'"(UI_ZRZ_\w+)"', (ZRZ / "client" / f).read_text(encoding="utf-8")))
    for lang in ("PTBR", "PT", "EN"):
        data = json.loads((TRANSLATE / lang / "UI.json").read_text(encoding="utf-8"))
        missing = sorted(k for k in used if k not in data)
        check(not missing, f"{lang}: faltam {missing[:5]}")
        for k in used:
            if k.startswith(("UI_ZRZ_OPU_", "UI_ZRZ_OVI_", "UI_ZRZ_OCR_")):
                check(data.get(k, "").count("%") == texts.get(k, "").count("%"), f"{lang}: parametros diferentes em {k}")
    pt = json.loads((TRANSLATE / "PT" / "UI.json").read_text(encoding="utf-8"))
    check(pt["UI_ZRZ_OPU_Here"] == "estás aqui" and pt["UI_ZRZ_OPU_Manage"] == "Gerir", "pt-PT de Portugal")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "zrz_outpost_manager_previews")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    run(args.out)
    if failures:
        print(f"\n{len(failures)} falha(s).")
        sys.exit(1)
    print(f"\nGerenciador e Meus outposts: tudo OK. Previas em {args.out}")


if __name__ == "__main__":
    main()
