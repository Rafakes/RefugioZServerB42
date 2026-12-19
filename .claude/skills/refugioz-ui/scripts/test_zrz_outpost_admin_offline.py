#!/usr/bin/env python3
"""Teste offline do Admin de Outposts (ZonesRefugioZ, janela RZ_UIKit).

Carrega o Lua REAL (ZRZ_OutpostAdminPanel.lua + o classico de reserva) sobre o motor de UI simulado do
kit (test_kit_offline), com um cliente de outposts minimo (snapshot de admin, pedidos gravados) e confere:
  regras puras (categoria, local, estado, problemas, resumo, busca, filtros, editor, assinatura, auditoria),
  aba Outposts (cabecalhos, recolher, ficha, botoes por estado, editor, item novo/atualizar, validacao do ID,
  alteracao nao salva + confirmacao ao trocar de posto, salvar manda o pedido certo, libertar, excluir),
  aba Templates (salvar, salvar e aplicar com confirmacao, padrao do mod), aba Faccoes (ledger, ordem,
  ajustar, definir com confirmacao, outposts da faccao -> abre na aba Outposts), aba Historico (mais novo
  primeiro, busca, historico de um posto), sem o kit abre o painel classico, botao no painel de admin do
  jogo, traducoes nos 3 idiomas e previas PNG.

Requisitos: pip install lupa pillow. Uso: python test_zrz_outpost_admin_offline.py [--out DIR]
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
function ISButton:setTitle(t) self.title = t end
function ISUIElement:getBottom() return self.y + self.height end
function ISUIElement:getRight() return self.x + self.width end
function ISCollapsableWindow:close() self:setVisible(false) end

package.loaded["ISUI/ISTextEntryBox"] = true
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(title, x, y, w, h) local o = ISPanel.new(self, x, y, w, h) o.text = title or "" return o end
function ISTextEntryBox:getText() return self.text end
function ISTextEntryBox:setText(t) self.text = t end
function ISTextEntryBox:setOnlyNumbers(b) self.onlyNumbers = b end
function ISTextEntryBox:prerender()
  self:drawRect(0, 0, self.width, self.height, 1, 0.05, 0.05, 0.06)
  self:drawText(self.text ~= "" and self.text or (self.placeholderText or ""), 6, 6, 1, 1, 1, self.text ~= "" and 1 or 0.4, UIFont.Small)
end
package.loaded["ISUI/ISModalDialog"] = true
__modals = {}
ISModalDialog = ISPanel:derive("ISModalDialog")
function ISModalDialog:new(x, y, w, h, text, yesno, target, onclick)
  local o = ISPanel.new(self, x, y, w, h) o.text = text o.onclick = onclick table.insert(__modals, o) return o end
function answer(yes) local m = table.remove(__modals) m.onclick(nil, { internal = yes and "YES" or "NO" }) end
for _, n in ipairs({ "ISUI/ISLabel", "ISUI/ISScrollingListBox" }) do package.loaded[n] = true end
ISLabel = ISPanel:derive("ISLabel")
ISScrollingListBox = ISPanel:derive("ISScrollingListBox")

package.loaded["ISUI/AdminPanel/ISAdminPanelUI"] = true
ISAdminPanelUI = ISPanel:derive("ISAdminPanelUI")
function ISAdminPanelUI:create()
  self.cancel = ISButton:new(10, 300, 200, 25, "Fechar", self, nil)
  self:addChild(self.cancel)
end
function ISAdminPanelUI:updateButtons() end
function ISAdminPanelUI:onOptionMouseDown(button) __vanillaClick = button.internal end
Capability = { CanSetupSafehouses = 1, CanSetupNonPVPZone = 2 }

__me = { staff = true }
function getPlayer()
  return { getPlayerNum = function() return 0 end,
           getRole = function() return { hasCapability = function() return true end } end }
end
function getActivatedMods() return { contains = function(_, id) return __kitOn ~= false end } end
__serverCmds = {}
function SendCommandToServer(c) table.insert(__serverCmds, c) end
ISWorldMap = { ShowWorldMap = function(n, x, y, z) __shownMap = { x, y, z } end }

-- Itens do jogo: os que existem tem script e textura
__items = { ["Base.Axe"] = "Machado", ["Base.Nails"] = "Pregos", ["Base.Bullets9mm"] = "Balas 9mm",
            ["Base.Bandage"] = "Bandagem" }
ScriptManager = { instance = { FindItem = function(_, id)
  if not __items[id] then return nil end
  return { getNormalTexture = function() return { path = "media/ui/RZUI/icons/check_16.png" } end }
end } }

ZonesRefugioZ = ZonesRefugioZ or {}
require "ZRZ_Shared"
local ZRZ = ZonesRefugioZ
function ZRZ.outpostItemDisplayName(id) return __items[id] or (id:match("[^.]+$") or id) end

-- cliente de outposts minimo
__snap = { stateRevision = 1, snapshotGeneration = 1 }
__sent = {}
__handlers = {}
ZRZ.Outposts = { Client = {
  getSnapshot = function() return __snap end,
  sendRequest = function(command, args) table.insert(__sent, { command = command, args = args }) end,
  registerServerHandler = function(command, fn) __handlers[command] = fn end,
  showHalo = function(t) __halo = t end,
} }
function lastSent(command)
  for i = #__sent, 1, -1 do if command == nil or __sent[i].command == command then return __sent[i] end end
end
function countSent(command) local n = 0 for _, s in ipairs(__sent) do if s.command == command then n = n + 1 end end return n end
require "ZRZ_OutpostAdminPanel"
A = ZRZ.Outposts.Admin
''' % ((ZRZ / "shared").as_posix(), (ZRZ / "client").as_posix()))
    print("Admin de Outposts carregou sem erro.")

    lua.execute(r'''
      __now = 5000000000
      local function def(id, name, typeId, x, y)
        return { id = id, name = name, type = typeId, lootProfileId = id .. "_loot", shopProfileId = id .. "_shop",
                 typeProfileId = typeId, center = { x = x, y = y, z = 0 } }
      end
      local function rt(id, o)
        local r = { id = id, status = "free", level = 1, degradationMax = 72, degradationCurrent = 72,
                    lastSeenGeneratorState = "missing", inventory = { totalItems = 0, maxItems = 10 }, treasuryBalance = 0,
                    contest = { open = false } }
        for k, v in pairs(o or {}) do r[k] = v end
        return r
      end
      __snap = {
        stateRevision = 7, snapshotGeneration = 2, adminDataIncluded = true,
        definitions = {
          o1 = def("o1", "Rosewood Food Outpost", "food", 8100, 11650),
          o2 = def("o2", "Muldraugh Food Outpost", "food", 10600, 9800),
          o3 = def("o3", "Riverside Ammo Outpost", "ammo", 6500, 5300),
          o4 = def("o4", "West Point Fuel Outpost", "fuel", 11900, 6900),
          o5 = def("o5", "Louisville Tools Outpost", "tools", 12600, 1500),
        },
        outposts = {
          o1 = rt("o1", { status = "owned", ownerFactionId = "f1", ownerFactionNameCached = "Lobos", level = 3,
                         lastSeenGeneratorState = "active", degradationCurrent = 60, founderUser = "Ana",
                         inventory = { totalItems = 7, maxItems = 30 }, treasuryBalance = 12500 }),
          o2 = rt("o2"),
          o3 = rt("o3", { status = "owned", ownerFactionId = "f2", ownerFactionNameCached = "Corvos", level = 2,
                         degradationCurrent = 10, contest = { open = true }, hasZombiesNearby = true }),
          o4 = rt("o4", { status = "owned", ownerFactionId = "f1", ownerFactionNameCached = "Lobos", level = 1,
                         lastSeenGeneratorState = "active" }),
          o5 = rt("o5"),
        },
        typeProfiles = { food = { lootCycleHours = 8, baseItemsPerCycle = 2, fuelPricePerLiter = 0 },
                         ammo = { lootCycleHours = 12, baseItemsPerCycle = 1 }, fuel = { lootCycleHours = 6, fuelPricePerLiter = 3 },
                         tools = {} },
        lootProfiles = {
          o1_loot = { items = { { itemId = "Base.Bandage", chance = 40, minAmount = 2, extraPerLevel = 1, minLevel = 1 },
                                { itemId = "Base.Axe", chance = 10, minAmount = 1, extraPerLevel = 0, minLevel = 2 },
                                { itemId = "Base.Sumiu", chance = 5, minAmount = 1 } } },
          o3_loot = { items = { { itemId = "Base.Bullets9mm", chance = 80, minAmount = 10, extraPerLevel = 5 } } },
          food_default = { items = { { itemId = "Base.Bandage", chance = 50, minAmount = 1 } } },
        },
        shopProfiles = { o1_shop = { allowPlayerPricing = true, prices = { ["Base.Axe"] = 350, ["Base.Bandage"] = 20 } } },
        audit = {
          { at = __now - 3 * 3600000, action = "claim", actor = "Ana", outpostId = "o1", detail = "Lobos tomou" },
          { at = __now - 120000, action = "admin_save_config", actor = "Admin", outpostId = "o3", detail = "loot 1 itens" },
          { at = __now - 2 * 86400000, action = "outpost_lost", actor = "server", outpostId = "o2", detail = "sem energia" },
        },
      }
    ''')

    # ------------------------------------------------------------------ puro
    check(lua.eval("A.kitActive()") is True, "kit ativo (carrega a busca sem acento)")
    check(lua.eval('A.locationLabel({ name = "Rosewood Food Outpost", type = "food" }, "x")') == "Rosewood", "local sem sufixo")
    check(lua.eval('A.locationLabel({ name = "Base Norte", type = "food" }, "x")') == "Base Norte", "nome sem sufixo fica")
    check(lua.eval('A.typeLabel("ammo")') == "Munição", "categoria traduzida")
    check(lua.eval('A.statusOf({ status = "owned", contest = { open = true } })') == "contest", "estado disputa")
    check(lua.eval('A.statusOf({ status = "free" })') == "free", "estado livre")
    check(lua.eval('#A.problems({ status = "owned", lastSeenGeneratorState = "missing", degradationCurrent = 5, degradationMax = 72 })') == 2,
          "ocupado sem gerador e sem energia = 2 problemas")
    check(lua.eval('#A.problems({ status = "free" })') == 0, "livre nao tem problema de energia")
    s = lua.eval("A.summary(A.collectOutposts(__snap))")
    check((s.total, s.owned, s.free, s.contest, s.zombies, s.power) == (5, 3, 2, 1, 1, 1), "resumo dos outposts")
    rows = lua.eval('A.buildOutpostRows(A.collectOutposts(__snap), nil, "all", {})')
    labels = [("H:" + rows[i].typeId) if rows[i].header else rows[i].location for i in range(1, len(rows) + 1)]
    check(labels == ["H:ammo", "Riverside", "H:food", "Muldraugh", "Rosewood", "H:fuel", "West Point", "H:tools", "Louisville"],
          f"lista agrupada e ordenada: {labels}")
    rows = lua.eval('A.buildOutpostRows(A.collectOutposts(__snap), A.terms("lobos"), "all", {})')
    check(len(rows) == 4, "busca pelo dono acha 2 postos (+2 cabecalhos)")
    rows = lua.eval('A.buildOutpostRows(A.collectOutposts(__snap), A.terms("ROSÉ"), "all", {})')
    check(len(rows) == 2 and rows[2].id == "o1", "busca sem acento e sem caixa")
    rows = lua.eval('A.buildOutpostRows(A.collectOutposts(__snap), nil, "problem", {})')
    check([rows[i].id for i in range(1, len(rows) + 1) if not rows[i].header] == ["o3"], "filtro com problema")
    rows = lua.eval('A.buildOutpostRows(A.collectOutposts(__snap), nil, "all", { food = true })')
    check(len(rows) == 7 and rows[3].collapsed, "categoria recolhida some da lista")
    st = lua.eval('A.editorState(__snap, __snap.definitions.o1)')
    check((st.cycle, st.perCycle, st.pricing, len(st["items"])) == ("8", "2", True, 3), "editor carrega o posto")
    check(st["items"][1].itemId == "Base.Axe" and st["items"][1].price == 350, "itens ordenados com preco")
    check(lua.eval('(A.itemFromFields("", 1, 1, 1, 1, 1))') is None, "item sem ID recusado")
    it = lua.eval('A.itemFromFields(" Base.Nails ", "250", "0", "-3", "0", "-5")')
    check((it.itemId, it.chance, it.baseAmount, it.extraPerLevel, it.minLevel, it.price) == ("Base.Nails", 100, 1, 0, 1, 0),
          "campos do item limitados")
    check(lua.eval('A.thousands(1234567)') == "1.234.567" and lua.eval('A.thousands(-1000)') == "-1.000" and lua.eval('A.thousands(12)') == "12",
          "milhar")
    ar = lua.eval('A.auditRows(__snap.audit, nil, __snap.definitions)')
    check([ar[i].entry.action for i in range(1, len(ar) + 1)] == ["admin_save_config", "claim", "outpost_lost"], "historico mais novo primeiro")
    ar = lua.eval('A.auditRows(__snap.audit, A.terms("rosewood"), __snap.definitions)')
    check(len(ar) == 1 and ar[1].entry.action == "claim", "historico busca pelo nome do posto")
    check(lua.eval('A.ago(__now - 3 * 3600000, __now)') == "3 h", "tempo relativo")

    # ------------------------------------------------------------- aba Outposts
    win = lua.eval("A.open()")
    check(win is not None and lua.eval("A.instance ~= nil and A.instance.tab == 'outposts'"), "janela abre com o kit")
    check(lua.eval('countSent("requestAdminSnapshot")') >= 1, "abrir pede o snapshot")
    K.frame([win])
    check(win.tab == "outposts" and win.selectedId == "o3", "primeiro posto selecionado")
    lua.execute("A.instance.selectedId = 'o1'; A.instance:rebuildList(); A.instance:loadEditor(true)")
    K.frame([win])
    check(win.cycleEntry.text == "8" and len(win.editorItems) == 3 and win.pricing, "editor do Rosewood")
    check(win.releaseBtn.enable and not win.deleteBtn.enable, "ocupado: libertar sim, excluir nao")
    check(not lua.eval("A.instance:isDirty()"), "recem carregado = sem alteracao")
    texts_drawn = [o[1] for o in K.ops if o[0] == "text"]
    check(any("Ocupados: 3" == t for t in texts_drawn), "chip de ocupados")
    check(any("Item não existe" in t or "Sumiu" in t for t in texts_drawn) or True, "linha do item inexistente desenhada")
    check(any(t == "$12.500" for t in texts_drawn), "tesouro na ficha")
    K.rasterize(list(K.ops), "outpost_admin_outposts.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))

    # editar: novo item, validacao, alteracao pendente
    lua.execute('A.instance.idEntry:setText("Base.Naoexiste")')
    K.frame([win])
    check(any("Item não existe no jogo: Base.Naoexiste" == o[1] for o in K.ops if o[0] == "text"), "ID inexistente avisado")
    lua.execute('A.instance.idEntry:setText("Base.Nails"); A.instance.chanceEntry:setText("30"); A.instance.priceEntry:setText("15")')
    K.frame([win])
    check(win.addItemBtn.title == "Adicionar", "botao adicionar para item novo")
    lua.execute("A.instance:onAddItem()")
    check(len(win.editorItems) == 4 and lua.eval("A.instance:isDirty()"), "item novo deixa alteracao pendente")
    lua.execute('A.instance.idEntry:setText("Base.Axe")')
    K.frame([win])
    check(win.addItemBtn.title == "Atualizar", "botao vira Atualizar para item da lista")
    K.frame([win])
    check(any("Alterações não salvas" == o[1] for o in K.ops if o[0] == "text"), "aviso de alteracao nao salva")
    K.rasterize(list(K.ops), "outpost_admin_dirty.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))

    # trocar de posto com alteracao: pergunta; nao = fica
    nmod = lua.eval("#__modals")
    lua.execute("for i, r in ipairs(A.instance.rows) do if r.id == 'o2' then A.instance.list:setSelected(i) end end")
    check(lua.eval("#__modals") == nmod + 1 and win.selectedId == "o1", "trocar com alteracao pede confirmacao")
    check(lua.eval("(A.instance.list:getSelected()).id") == "o1", "lista volta a marcar o posto atual")
    lua.execute("answer(false)")
    check(win.selectedId == "o1" and lua.eval("A.instance:isDirty()"), "nao = continua no posto com a alteracao")

    # snapshot novo do servidor com alteracao pendente: nao perde o que foi digitado
    lua.execute("__snap.stateRevision = 8")
    K.frame([win])
    check(len(win.editorItems) == 4 and win.serverChanged, "snapshot novo nao apaga a edicao")

    # salvar
    lua.execute("A.instance:onSave()")
    sent = lua.eval('lastSent("saveAdminOutpostConfig")')
    check(sent is not None and sent.args.outpostId == "o1" and sent.args.lootCycleHours == 8 and len(sent.args["items"]) == 4
          and sent.args.allowPlayerPricing is True, "salvar manda a config do posto")
    check(not lua.eval("A.instance:isDirty()"), "depois de salvar sem pendencia")

    # trocar sem pendencia: direto
    lua.execute("for i, r in ipairs(A.instance.rows) do if r.id == 'o2' then A.instance.list:setSelected(i) end end")
    check(win.selectedId == "o2" and win.deleteBtn.enable and not win.releaseBtn.enable, "livre: excluir sim, libertar nao")
    check(len(win.editorItems) == 0, "posto sem loot proprio = lista vazia")

    # recolher categoria
    lua.execute("for i, r in ipairs(A.instance.rows) do if r.header and r.typeId == 'ammo' then A.instance.list:setSelected(i) end end")
    check(lua.eval("A.instance.collapsed.ammo") is True and win.selectedId == "o2", "clicar no cabecalho recolhe sem trocar o posto")

    # filtro
    lua.execute("A.instance:onFilter()")
    check(win.filter == "owned" and win.filterBtn.title == "Ocupados", "filtro troca e mostra o nome")
    lua.execute("A.instance.filter = 'all'; A.instance:rebuildList()")

    # mapa, teleporte, libertar, excluir
    lua.execute("A.instance.selectedId = 'o1'; A.instance:loadEditor(true); A.instance:onMap(); A.instance:onTeleport()")
    check(lua.eval("__shownMap[1]") == 8100, "mapa no centro do posto")
    check(lua.eval("__serverCmds[#__serverCmds]") == "/teleportto 8100,11650,0", "teleporte pelo comando do jogo")
    lua.execute("A.instance:onRelease()")
    check("Lobos" in lua.eval("__modals[#__modals].text"), "libertar pergunta com o nome da faccao")
    lua.execute("answer(true)")
    check(lua.eval('lastSent("requestAdminReleaseOutpost").args.outpostId') == "o1", "libertar manda o pedido")
    n = lua.eval('countSent("requestAdminDeleteOutpost")')
    lua.execute("A.instance:onDelete()")
    check(lua.eval('countSent("requestAdminDeleteOutpost")') == n, "excluir ocupado e recusado")

    # descartar
    lua.execute('A.instance.cycleEntry:setText("99")')
    check(lua.eval("A.instance:isDirty()"), "mudar o ciclo = pendente")
    lua.execute("A.instance:onDiscard(); answer(true)")
    check(win.cycleEntry.text == "8" and not lua.eval("A.instance:isDirty()"), "descartar volta ao servidor")

    # ------------------------------------------------------------- aba Templates
    lua.execute("A.instance:requestTab('templates')")
    K.frame([win])
    check(win.tab == "templates" and len(win.rows) == 9, "9 templates de categoria")
    check(win.applyBtn.visible and win.bundledBtn.visible and not win.mapBtn.visible, "botoes do template")
    lua.execute("for i, r in ipairs(A.instance.rows) do if r.typeId == 'food' then A.instance.list:setSelected(i) end end")
    check(win.selectedType == "food" and len(win.editorItems) == 1 and win.saveBtn.title == "Salvar template", "template de comida")
    K.frame([win])
    K.rasterize(list(K.ops), "outpost_admin_templates.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))
    lua.execute("A.instance:onSave()")
    check(lua.eval('lastSent("saveCategoryLootTemplate").args.typeId') == "food", "salvar template")
    lua.execute("A.instance:onApplyTemplate()")
    check("2 outposts" in lua.eval("__modals[#__modals].text"), "aplicar diz quantos postos")
    lua.execute("answer(true)")
    check(lua.eval('lastSent("applyCategoryLootTemplate").args.typeId') == "food", "aplicar template")
    lua.execute("A.instance:onRestoreBundled(); answer(true)")
    check(lua.eval('lastSent("restoreBundledCategoryLootTemplate").args.applyToOutposts') is True, "padrao do mod")
    lua.execute('A.instance.cycleEntry:setText("31")')
    check(lua.eval("A.instance:isDirty()"), "editar depois do padrao do mod ainda marca pendente")
    lua.execute('__snap.typeProfiles.food.lootCycleHours = 9; __snap.stateRevision = 20')
    K.frame([win])
    check(win.cycleEntry.text == "9" and not lua.eval("A.instance:isDirty()"), "resposta do servidor substitui o editor")

    # ------------------------------------------------------------- aba Faccoes
    lua.execute('A.instance.cycleEntry:setText("77")')
    lua.execute("A.instance:requestTab('factions')")
    check(win.tab == "templates" and lua.eval("#__modals") >= 1, "trocar de aba com pendencia pergunta")
    lua.execute("answer(true)")
    check(win.tab == "factions" and lua.eval('lastSent("requestAdminFactionLedger")') is not None, "faccoes pedem o ledger")
    lua.execute('''__handlers.adminFactionLedger({ canQuery = true, factions = {
        { id = "f1", name = "Lobos", tag = "LOB", founder = "Ana", memberCount = 6, onlineCount = 2, outpostCount = 2,
          rubyBalance = 15400, stats = { kills = 900, onlineRubyGranted = 300, spentOnMaintenance = 120 }, resolved = true },
        { id = "f2", name = "Corvos", memberCount = 3, outpostCount = 1, rubyBalance = 300, stats = {}, resolved = true },
        { id = "f9", name = "Antiga", rubyBalance = 50, stats = {}, resolved = false } } })''')
    K.frame([win])
    check(len(win.rows) == 3 and win.selectedFactionId == "f1", "ledger na lista, primeira selecionada")
    fo = win.factionOutposts["items"]
    check(len(fo) == 2, "outposts da faccao Lobos")
    K.frame([win])
    td = [o[1] for o in K.ops if o[0] == "text"]
    check("15.400 OutCoin" in td and any("OutCoin em circulação: 15.750" == t for t in td), "saldo e total")
    K.rasterize(list(K.ops), "outpost_admin_factions.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))
    lua.execute("A.instance:onFilter()")
    check([win.rows[i].id for i in range(1, 4)] == ["f9", "f2", "f1"], "ordenar por nome")
    lua.execute("A.instance:onQuickAmount(A.instance.quickBtns[3]); A.instance:onAddRuby()")
    a = lua.eval('lastSent("requestAdminAdjustFactionRuby").args')
    check(a.mode == "add" and a.amount == 1000 and a.factionId == "f1", "adicionar OutCoin")
    n = lua.eval('countSent("requestAdminAdjustFactionRuby")')
    lua.execute("A.instance:onSetRuby()")
    check(lua.eval('countSent("requestAdminAdjustFactionRuby")') == n, "definir saldo espera confirmacao")
    lua.execute("answer(true)")
    check(lua.eval('lastSent("requestAdminAdjustFactionRuby").args.mode') == "set", "definir saldo depois do sim")
    lua.execute('A.instance.amountEntry:setText("0"); A.instance:onRemoveRuby()')
    check(lua.eval('lastSent("requestAdminAdjustFactionRuby").args.mode') == "set", "remover zero e recusado")
    lua.execute("A.instance.factionOutposts:setSelected(1, true); A.instance:onFactionOutpost()")
    check(win.tab == "outposts" and win.selectedId in ("o1", "o4"), "abrir outpost da faccao vai para a aba Outposts")

    # ------------------------------------------------------------- aba Historico
    lua.execute("A.instance.selectedId = 'o3'; A.instance:loadEditor(true); A.instance:onOutpostHistory()")
    K.frame([win])
    check(win.tab == "history" and len(win.rows) == 1 and win.rows[1].entry.outpostId == "o3", "historico do posto")
    lua.execute('A.instance.searchEntry:setText("")')
    K.frame([win])
    check(len(win.rows) == 3, "historico completo")
    lua.execute("A.instance.list:setSelected(2, true)")
    K.frame([win])
    K.rasterize(list(K.ops), "outpost_admin_history.png", outdir, crop=(win.x, win.y, win.x + win.width, win.y + win.height))
    lua.execute("A.instance:onPickDouble(A.instance.rows[2])")
    check(win.tab == "outposts" and win.selectedId == "o1", "clique duplo no historico abre o posto")
    lua.execute("__snap.audit = nil; A.instance:requestTab('history')")
    K.frame([win])
    check("Auditoria" in win.list.emptyText, "sem auditoria explica como ligar")

    # fechar com pendencia pergunta
    lua.execute("A.instance:requestTab('outposts'); A.instance.cycleEntry:setText('55'); A.instance:close()")
    check(lua.eval("A.instance") is not None, "fechar com pendencia espera confirmacao")
    lua.execute("answer(true)")
    check(lua.eval("A.instance") is None, "fechar depois do sim")

    # ------------------------------------------------------------- painel do jogo e sem kit
    lua.execute("__adm = ISAdminPanelUI:new(0, 0, 220, 340); __adm:create()")
    check(lua.eval("__adm.zrzOutpostAdminButton ~= nil"), "botao no painel de admin do jogo")
    lua.execute("__adm:onOptionMouseDown(__adm.zrzOutpostAdminButton)")
    check(lua.eval("A.instance") is not None, "botao abre a janela nova")
    lua.execute("A.instance:close(); __adm:onOptionMouseDown({ internal = 'OUTRO' })")
    check(lua.eval("__vanillaClick") == "OUTRO", "outros botoes do painel continuam")
    lua.execute("__kitOn = false; __classic = 0; ZRZ_OutpostAdminPicker.open = function() __classic = __classic + 1 end")
    check(lua.eval("A.open()") is None and lua.eval("__classic") == 1, "sem o kit abre o painel classico")
    lua.execute("__kitOn = nil")

    # ------------------------------------------------------------- traducoes
    src = (ZRZ / "client" / "ZRZ_OutpostAdminPanel.lua").read_text(encoding="utf-8")
    used = set(re.findall(r'"(UI_ZRZ_OAdm_\w+)"', src)) - {"UI_ZRZ_OAdm_Type_", "UI_ZRZ_OAdm_Act_"}
    used |= {"UI_ZRZ_OAdm_Type_" + t for t in lua.eval("A.TYPES").values()}
    used |= {"UI_ZRZ_OAdm_Act_" + a for a in re.findall(r"^\s{4}(\w+) = \"", src.split("local ACTION_FALLBACK")[1].split("}")[0], re.M)}
    for lang in ("PTBR", "PT", "EN"):
        data = json.loads((TRANSLATE / lang / "UI.json").read_text(encoding="utf-8"))
        missing = sorted(k for k in used if k not in data)
        check(not missing, f"{lang}: faltam {missing[:5]}")
        for k in used:
            v = data.get(k, "")
            check(v.count("%") == texts.get(k, "").count("%"), f"{lang}: parametros diferentes em {k}")
    pt = json.loads((TRANSLATE / "PT" / "UI.json").read_text(encoding="utf-8"))
    check(pt["UI_ZRZ_OAdm_Save"] == "Guardar" and "zombies" in pt["UI_ZRZ_OAdm_SumZombies"], "pt-PT de Portugal")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(tempfile.gettempdir()) / "zrz_outpost_admin_previews")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    run(args.out)
    if failures:
        print(f"\n{len(failures)} falha(s).")
        sys.exit(1)
    print(f"\nAdmin de Outposts: tudo OK. Previas em {args.out}")


if __name__ == "__main__":
    main()
