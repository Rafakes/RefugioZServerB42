-- NPCZ Characters, client: the conversation and the shop, as the player sees them.
--
-- "Falar com <nome>" (NPCZ_21_Menu) opens this window. Two tabs:
--   * Conversa: what the NPC says (the node's text, wrapped) and the
--     player's choices as buttons. A choice goes to the server
--     (charTalk { rid, from, choice }), which answers with the next node --
--     or the shop, or the end of the talk (the window closes);
--   * Loja (the shop's own title when it has one; only when there is a
--     shop): the offers the player meets the need of, what each gives and
--     costs, how many are left, why one cannot be taken, and the player's
--     balances. "Negociar" sends charBuy { rid, offer }. When the character
--     buys jewels, the first row sells them all ("Vender tudo": charJewels).
-- Everything shown comes from the server; nothing here decides a price.
--
-- Look: the Refugio Z kit (RZ_UIKit) through NPCZ.RosterUI, like the other
-- NPCZ panels. Without it this file stands down and the menu entry is not offered.

if isServer() and not isClient() then return end

local UI = NPCZ and NPCZ.RosterUI
if not (RZUI and RZUI.Window and RZUI.Button and RZUI.List and RZUI.TabBar and UI) then return end

NPCZ.CharTalk = NPCZ.CharTalk or {}

local Tk = NPCZ.CharTalk
local C = NPCZ.Client
local CC = NPCZ.CharClient
local Ch = NPCZ.Chars
local T = RZUI.T
local D = RZUI.Draw

-- ------------------------------------------------------------ constants

local PAD = T.padWindow
local CARD_PAD = T.pad
local GAP = T.space.md
local SMALL_GAP = T.space.xs

local FH_BODY = T.fontH.body
local FH_META = T.fontH.meta
local FH_TITLE = T.fontH.title

local function up4(n) return math.ceil(n / 4) * 4 end
local function buttonW(text, icon) return up4(D.textW(text, "body") + 24 + (icon and 20 or 0)) end

local WIN_W = 600
local BTN_H = math.max(T.btnH, up4(FH_BODY + 10))
local LINE_H = FH_BODY + 3
local TEXT_LINES = 11
local HEADER_H = up4(CARD_PAD + FH_TITLE + 4 + FH_BODY + CARD_PAD)
local TAB_H = T.btnH
local TEXT_H = up4(CARD_PAD + LINE_H * TEXT_LINES + CARD_PAD)
local CHOICES_H = (BTN_H + SMALL_GAP) * Ch.CHOICES_MAX
local CARD_H = TEXT_H + GAP + CHOICES_H + CARD_PAD
local ROW_H = math.max(40, up4(FH_BODY + FH_META + 14))
local LEAVE_EXTRA = 3

-- ------------------------------------------------------------- helpers

-- Words broken into lines that fit `width`; paragraphs kept.
local function wrap(text, width, font)
    local out = {}
    for paragraph in string.gmatch(tostring(text or "") .. "\n", "([^\n]*)\n") do
        if paragraph == "" then
            out[#out + 1] = ""
        else
            local line = ""
            for word in string.gmatch(paragraph, "%S+") do
                local try = line == "" and word or (line .. " " .. word)
                if D.textW(try, font) <= width then
                    line = try
                else
                    if line ~= "" then out[#out + 1] = line end
                    -- A single word wider than the line is cut to fit.
                    line = D.textW(word, font) > width and D.truncate(word, width, font) or word
                end
            end
            if line ~= "" then out[#out + 1] = line end
        end
    end
    while #out > 0 and out[#out] == "" do out[#out] = nil end
    return out
end
Tk.wrap = wrap

local function me() return getSpecificPlayer and getSpecificPlayer(0) or nil end

local function partsText(parts, empty)
    return Ch.partsText(parts, CC.itemName, empty)
end

local function pay(row, amount) return Ch.partText({ k = row.pay, n = amount }) end

local function pieces(n) return n .. (n == 1 and " joia" or " joias") end

-- "com diamante: 3 x $2   -   outras: 5 x $1" (a group with price 0 is not bought)
local function jewelDetail(row)
    local out = {}
    if row.diamond > 0 then out[#out + 1] = "com diamante: " .. row.nDiamond .. " x " .. pay(row, row.diamond) end
    if row.normal > 0 then out[#out + 1] = "outras: " .. row.nNormal .. " x " .. pay(row, row.normal) end
    return table.concat(out, "   -   ")
end

-- ----------------------------------------------------------- shop list

local function drawJewelRow(list, entry, x, y, w, h)
    local row = entry.jewels
    local iconX = x + 10
    local textX = iconX + 24 + 10
    local _, texture = NPCZ.Items.scriptInfo("Base.Diamond")
    if texture then
        list:drawTextureScaledAspect(texture, iconX, y + math.floor((h - 24) / 2), 24, 24, 1, 1, 1, 1)
    else
        RZUI.Icons.draw(list, "star", iconX + 4, y + math.floor((h - 16) / 2), 16, "gold")
    end
    local tag, tagColor = "disponivel", "good"
    if not entry.ok then
        local none = row.nDiamond + row.nNormal == 0
        tag, tagColor = none and "sem joias" or "indisponivel", none and "warn" or "bad"
    end
    local tagW = D.textW(tag, "meta") + 12
    local title = "Vender suas joias" .. (row.total > 0 and (": " .. pay(row, row.total)) or "")
    D.text(list, D.truncate(title, w - (textX - x) - tagW - 8, "body"), textX, y + 6, "text", "body")
    D.text(list, tag, x + w - 8, y + 6 + FH_BODY - FH_META, tagColor, "meta", "right")
    D.text(list, D.truncate(jewelDetail(row), w - (textX - x) - 8, "meta"), textX, y + 6 + FH_BODY + 2, "label", "meta")
end

local function drawOfferRow(list, offer, index, x, y, w, h, selected, hover)
    if offer.jewels then return drawJewelRow(list, offer, x, y, w, h) end
    local first = offer.gives and offer.gives[1]
    local iconX = x + 10
    local textX = iconX + 24 + 10
    if first and first.k == "item" then
        local _, texture = NPCZ.Items.scriptInfo(first.t)
        if texture then
            list:drawTextureScaledAspect(texture, iconX, y + math.floor((h - 24) / 2), 24, 24, 1, 1, 1, 1)
        else
            RZUI.Icons.draw(list, "backpack", iconX + 4, y + math.floor((h - 16) / 2), 16, "label")
        end
    else
        RZUI.Icons.draw(list, "coin", iconX + 4, y + math.floor((h - 16) / 2), 16, "gold")
    end
    local tag, tagColor = "disponivel", "good"
    if not offer.ok then
        tag = offer.why and (string.find(offer.why, "^falta") and "falta pagamento" or offer.why) or "indisponivel"
        tagColor = string.find(tostring(offer.why or ""), "^falta") and "warn" or "bad"
    end
    local tagW = D.textW(tag, "meta") + 12
    D.text(list, D.truncate(partsText(offer.gives), w - (textX - x) - tagW - 8, "body"), textX, y + 6, "text", "body")
    D.text(list, tag, x + w - 8, y + 6 + FH_BODY - FH_META, tagColor, "meta", "right")
    local meta = "por " .. partsText(offer.costs, "gratis")
    if offer.left then meta = meta .. "   -   restam " .. offer.left .. " para voce" end
    if offer.stock then meta = meta .. "   -   estoque " .. offer.stock end
    D.text(list, D.truncate(meta, w - (textX - x) - 8, "meta"), textX, y + 6 + FH_BODY + 2, "label", "meta")
end

-- -------------------------------------------------------------- window

NPCZ_CharTalkWindow = RZUI.Window:derive("NPCZ_CharTalkWindow")

function NPCZ_CharTalkWindow:new(x, y, playerObj, npc)
    local name = tostring(npc.stamp and npc.stamp.name or "NPC")
    local o = RZUI.Window.new(self, x, y, WIN_W, 100, name)
    o.playerObj = playerObj
    o.npc = npc
    o.rid = tostring(npc.stamp.id)
    o.name = name
    o.view = nil         -- the last node the server sent
    o.shopView = nil     -- the last shop the server sent
    o.tab = "talk"
    o.waiting = true
    o.waitingAt = NPCZ.msNow()
    o.choiceButtons = {}
    o.height = o:titleBarHeight() + PAD + HEADER_H + GAP + TAB_H + CARD_H + PAD
    return o
end

function NPCZ_CharTalkWindow:createChildren()
    RZUI.Window.createChildren(self)
    local x, w = PAD, self.width - PAD * 2
    local y = self:titleBarHeight() + PAD
    self.headerY = y
    y = y + HEADER_H + GAP

    self.tabs = RZUI.TabBar:new(x, y, w)
    self.tabs:setOnChange(self, NPCZ_CharTalkWindow.onTab)
    self.tabs:initialise()
    self:addChild(self.tabs)
    self:setTabs(false)
    y = y + TAB_H
    self.cardY = y
    self.cardH = CARD_H

    -- The shop: the offers, the balances and the buttons.
    local listH = ROW_H * 7
    self.list = RZUI.List:new(x + CARD_PAD, y + CARD_PAD, w - CARD_PAD * 2, listH)
    self.list:setBackground("content")
    self.list.rowH = ROW_H
    self.list:setRowRenderer(drawOfferRow)
    self.list:setEmptyText("Nada a venda para voce agora.")
    self.list:setOnDoubleClick(self, NPCZ_CharTalkWindow.onBuy)
    self:addChild(self.list)
    self.whyY = y + CARD_PAD + listH + SMALL_GAP
    self.balY = self.whyY + FH_BODY + SMALL_GAP
    local by = y + CARD_H - CARD_PAD - BTN_H
    local buyW = math.max(buttonW("Negociar", "check"), buttonW("Vender tudo", "check"))
    self.buyBtn = RZUI.Button:new(x + w - CARD_PAD - buyW, by, buyW, BTN_H, "Negociar", self,
        NPCZ_CharTalkWindow.onBuy, { kind = "primary", icon = "check" })
    self.backBtn = RZUI.Button:new(x + CARD_PAD, by, buttonW("Voltar a conversa", "chat"), BTN_H, "Voltar a conversa",
        self, NPCZ_CharTalkWindow.onBack, { icon = "chat" })
    for _, b in ipairs({ self.buyBtn, self.backBtn }) do
        b:initialise()
        b:instantiate()
        self:addChild(b)
    end
    self.buyBtn.tooltip = "Paga o preco e recebe o que a oferta da. (Duplo clique na linha faz o mesmo.)"
    self:showTab("talk")
end

function NPCZ_CharTalkWindow:setTabs(hasShop)
    local tabs = { { id = "talk", label = "Conversa", icon = "chat" } }
    if hasShop then
        local title = (self.view and self.view.shopTitle) or (self.shopView and self.shopView.shopTitle) or "Loja"
        tabs[#tabs + 1] = { id = "shop", label = title, icon = "coin" }
    end
    self.hasShopTab = hasShop
    self.tabs:setTabs(tabs)
    self.tabs:setActive(self.tab == "shop" and hasShop and "shop" or "talk", true)
end

function NPCZ_CharTalkWindow:onTab(id)
    if id == "shop" then
        self:wait()
        CC.shop(self.rid)
    end
    self:showTab(id)
end

function NPCZ_CharTalkWindow:showTab(id)
    self.tab = id == "shop" and "shop" or "talk"
    local shop = self.tab == "shop"
    self.list:setVisible(shop)
    self.buyBtn:setVisible(shop)
    self.backBtn:setVisible(shop)
    for _, b in ipairs(self.choiceButtons) do b:setVisible(not shop) end
    self.tabs:setActive(self.tab, true)
end

-- The choices of the node on screen, as buttons from the bottom of the text up.
function NPCZ_CharTalkWindow:buildChoices()
    for _, b in ipairs(self.choiceButtons) do self:removeChild(b) end
    self.choiceButtons = {}
    local view = self.view
    if view == nil then return end
    local choices = {}
    for _, choice in ipairs(view.choices or {}) do choices[#choices + 1] = choice end
    -- Nothing to answer: a way out (and the shop, when there is one).
    if #choices == 0 then
        if view.shop then choices[#choices + 1] = { i = -1, text = "Ver o que voce tem", shop = true } end
        choices[#choices + 1] = { i = 0, text = "Ate mais.", done = true }
    end
    local x = PAD + CARD_PAD
    local w = self.width - PAD * 2 - CARD_PAD * 2
    local y = self.cardY + TEXT_H + GAP
    for _, choice in ipairs(choices) do
        local window = choice.open and Ch.window(choice.open)
        local icon = window and window.icon or (choice.shop and "coin" or (choice.done and "close" or "chevron_right"))
        local b = RZUI.Button:new(x, y, w, BTN_H, choice.text, self, function()
            self:onChoice(choice)
        end, { icon = icon })
        b:initialise()
        b:instantiate()
        b:setVisible(self.tab == "talk")
        self:addChild(b)
        self.choiceButtons[#self.choiceButtons + 1] = b
        y = y + BTN_H + SMALL_GAP
    end
end

function NPCZ_CharTalkWindow:onChoice(choice)
    if self.waiting then return end
    if choice.i == -1 then
        self:onTab("shop")
        return
    end
    self:wait()
    for _, b in ipairs(self.choiceButtons) do b:setEnable(false) end
    CC.choose(self.rid, self.view and self.view.node or "", choice.i)
end

function NPCZ_CharTalkWindow:setNode(view)
    self.view = view
    self.waiting = false
    self.lines = nil
    if (view.shop == true) ~= (self.hasShopTab == true) then self:setTabs(view.shop == true) end
    self:buildChoices()
    self:showTab("talk")
end

function NPCZ_CharTalkWindow:setShop(view)
    self.shopView = view
    self.waiting = false
    local keep = self.list:getSelected()
    local keepId = keep and keep.id
    local offers = {}
    local jewels = view.jewels
    if jewels then
        offers[1] = { id = Ch.JEWEL_ROW, jewels = jewels, ok = jewels.ok, why = jewels.why }
    end
    for _, offer in ipairs(view.offers or {}) do offers[#offers + 1] = offer end
    self.list:setItems(offers, true)
    local index = nil
    for i, offer in ipairs(offers) do
        if offer.id == keepId then index = i end
    end
    self.list:setSelected(index or (#offers > 0 and 1 or nil), true)
    if not self.hasShopTab then self:setTabs(true) end
    self:showTab("shop")
end

function NPCZ_CharTalkWindow:onBuy()
    local offer = self.list:getSelected()
    if offer == nil or not offer.ok or self.waiting then return end
    self:wait()
    if offer.jewels then
        CC.sellJewels(self.rid, offer.jewels)
    else
        CC.buy(self.rid, offer.id)
    end
end

function NPCZ_CharTalkWindow:onBack()
    self:showTab("talk")
end

-- Too far from the NPC, or the NPC is gone: the talk is over.
function NPCZ_CharTalkWindow:inReach()
    local entry = C.bodyById(self.rid)
    if entry == nil then return false end
    local player = self.playerObj
    local px, py = NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY")
    local bx, by = NPCZ.invoke(entry.zed, "getX"), NPCZ.invoke(entry.zed, "getY")
    if px == nil or bx == nil then return true end
    local range = NPCZ.sandboxNumber("InteractRange", 1, 20, NPCZ.INTERACT_RANGE) + LEAVE_EXTRA
    return NPCZ.distance2(px, py, bx, by) <= range * range
end

function NPCZ_CharTalkWindow:update()
    RZUI.Window.update(self)
    local now = NPCZ.msNow()
    if now - (self.reachAt or 0) > 500 or now < (self.reachAt or 0) then
        self.reachAt = now
        if not self:inReach() then
            UI.toast(self.name .. " ficou para tras.", "info")
            self:close()
            return
        end
    end
    -- An answer that never came (a click the server's guard dropped, a lost
    -- packet): the buttons come back after a moment.
    if self.waiting and (now - (self.waitingAt or 0) > 2500 or now < (self.waitingAt or 0)) then
        self.waiting = false
        for _, b in ipairs(self.choiceButtons) do b:setEnable(true) end
    end
    local offer = self.list:getSelected()
    self.buyBtn:setEnable(offer ~= nil and offer.ok == true and not self.waiting)
    self.buyBtn.title = offer and offer.jewels and "Vender tudo" or "Negociar"
end

function NPCZ_CharTalkWindow:wait()
    self.waiting = true
    self.waitingAt = NPCZ.msNow()
end

function NPCZ_CharTalkWindow:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed then return end
    local x, w = PAD, self.width - PAD * 2
    D.fill(self, x, self.headerY, w, HEADER_H, "card", "card")
    D.outline(self, x, self.headerY, w, HEADER_H, "card", "border")
    D.fill(self, x, self.cardY, w, self.cardH, "card", "card")
    D.outline(self, x, self.cardY, w, self.cardH, "card", "border")
    if self.tab == "talk" then
        D.fill(self, x + CARD_PAD, self.cardY + CARD_PAD, w - CARD_PAD * 2, TEXT_H - CARD_PAD, "card", "content")
    end
end

function NPCZ_CharTalkWindow:render()
    RZUI.Window.render(self)
    if self.isCollapsed then return end
    local x, w = PAD, self.width - PAD * 2
    local tx, ty = x + CARD_PAD, self.headerY + CARD_PAD
    local view = self.view or self.shopView or {}
    D.text(self, D.truncate(tostring(view.name or self.name), w - CARD_PAD * 2, "title"), tx, ty, "text", "title")
    ty = ty + FH_TITLE + 4
    local title = tostring(view.title or (self.npc.summary and self.npc.summary.label) or "")
    D.text(self, D.truncate(title ~= "" and title or "Sobrevivente", w - CARD_PAD * 2, "body"), tx, ty, "label", "body")

    if self.tab == "talk" then
        local innerW = w - CARD_PAD * 4
        local lx, ly = x + CARD_PAD * 2, self.cardY + CARD_PAD * 2
        if self.view == nil then
            D.text(self, "...", lx, ly, "dim", "body")
            return
        end
        if self.lines == nil or self.linesW ~= innerW then
            self.lines = wrap(self.view.text ~= "" and self.view.text or "...", innerW, "body")
            self.linesW = innerW
        end
        local shown = math.min(#self.lines, TEXT_LINES - 1)
        for index = 1, shown do
            local line = self.lines[index]
            if index == shown and #self.lines > shown then line = D.truncate(line .. " ...", innerW, "body") end
            D.text(self, line, lx, ly + (index - 1) * LINE_H, "text", "body")
        end
        return
    end

    -- shop
    local shopView = self.shopView
    local offer = self.list:getSelected()
    local lx = x + CARD_PAD
    if shopView == nil then
        D.text(self, "Carregando...", lx, self.whyY, "dim", "body")
        return
    end
    if offer and not offer.ok and offer.why then
        D.text(self, D.truncate("Nao da para negociar: " .. offer.why .. ".", w - CARD_PAD * 2, "body"), lx, self.whyY, "warn", "body")
    elseif offer and offer.jewels then
        local row = offer.jewels
        local text = "Voce entrega " .. pieces(row.nDiamond + row.nNormal) .. " e recebe " .. pay(row, row.total) .. "."
        if row.more then text = text .. " Sobram " .. row.more .. " para a proxima venda."
        else text = text .. " Vestidas e favoritas ficam." end
        D.text(self, D.truncate(text, w - CARD_PAD * 2, "body"), lx, self.whyY, "label", "body")
    elseif offer then
        D.text(self, D.truncate("Voce recebe " .. partsText(offer.gives) .. " e paga " .. partsText(offer.costs, "nada") .. ".",
            w - CARD_PAD * 2, "body"), lx, self.whyY, "label", "body")
    end
    local bal = shopView.bal or {}
    local parts = { "$" .. tostring(math.floor(tonumber(bal.money) or 0)) }
    if bal.caps ~= nil then parts[#parts + 1] = tostring(bal.caps) .. " tampinhas" end
    if bal.zpoints ~= nil then parts[#parts + 1] = tostring(bal.zpoints) .. " zPoints" end
    D.text(self, D.truncate("Voce tem: " .. table.concat(parts, "   -   "), w - CARD_PAD * 2, "body"), lx, self.balY, "text", "body")
end

function NPCZ_CharTalkWindow:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    if Tk.window == self then Tk.window = nil end
end

-- ------------------------------------------------------------------ api

function Tk.open(playerObj, npc)
    if playerObj == nil or npc == nil or npc.stamp == nil then return end
    if Tk.window then Tk.window:close() end
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local window = NPCZ_CharTalkWindow:new(math.floor((sw - WIN_W) / 2), 0, playerObj, npc)
    window:setY(math.max(16, math.floor((sh - window.height) / 2)))
    window:initialise()
    window:addToUIManager()
    window:bringToTop()
    Tk.window = window
    CC.talk(window.rid)
end

local function windowFor(rid)
    local window = Tk.window
    if window == nil or tostring(rid) ~= window.rid then return nil end
    return window
end

function Tk.onNode(args)
    local window = windowFor(args and args.rid)
    if window == nil then return end
    if args.done then
        window:close()
        if args.open then CC.openWindow(args.open) end
        return
    end
    window:setNode(args)
end

function Tk.onShop(args)
    local window = windowFor(args and args.rid)
    if window == nil then return end
    window:setShop(args)
end

function Tk.isOpen()
    return Tk.window ~= nil
end
