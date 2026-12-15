-- Zones Refugio Z - Comercio: cobrancas pelo banco do Survivor Shop.
--
-- O Survivor Shop guarda o saldo em unidades inteiras e expoe a ponte
-- SurvivorShop.ServerBridge (a mesma que os Postos usam). Com o jogador
-- online, o que o banco nao cobre sai do dinheiro fisico (Base.Money) do
-- inventario. A cobranca automatica da manutencao (dono offline) usa so o
-- banco. Sem o Survivor Shop, nada pode ser cobrado: o comercio so funciona
-- de graca se todos os custos estiverem em 0.

if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._commerceBankLoaded then return end
ZRZ._commerceBankLoaded = true

ZRZ.Commerce = ZRZ.Commerce or {}
ZRZ.Commerce.Bank = ZRZ.Commerce.Bank or {}
local Bank = ZRZ.Commerce.Bank

local LEDGER_KIND = "commerce_fee"

local function bridge()
    local b = SurvivorShop and SurvivorShop.ServerBridge or nil
    if not b or not b.debitBalanceForKey or not b.creditBalanceForKey then return nil end
    return b
end

local function wholeAmount(value)
    return math.max(0, math.floor((tonumber(value) or 0) + 0.5))
end

local function succeeded(result)
    return result == true or (type(result) == "table" and result[1] == true)
end

function Bank.available()
    return bridge() ~= nil and SurvivorShop and SurvivorShop.getAccountKey ~= nil
end

--- Chave da conta do jogador no Survivor Shop, ou nil.
function Bank.accountKey(player)
    if not player or not SurvivorShop or not SurvivorShop.getAccountKey then return nil end
    local ok, key = pcall(SurvivorShop.getAccountKey, player)
    if not ok or not key or tostring(key) == "" then return nil end
    return tostring(key)
end

function Bank.balance(key)
    local b = bridge()
    if not b or not key or not b.getBalances or not b.getBalanceForKey then return 0 end
    local ok, value = pcall(function() return b.getBalanceForKey(b.getBalances(), key) end)
    if not ok then return 0 end
    return math.max(0, math.floor(tonumber(value) or 0))
end

local function cashOf(b, player)
    if not b.countCashInInventory or not player then return 0 end
    local ok, count = pcall(b.countCashInInventory, player)
    if not ok then return 0 end
    return math.max(0, math.floor(tonumber(count) or 0))
end

local function notify(b, player, key)
    if player and b.registerPlayerAccount then pcall(b.registerPlayerAccount, player) end
    if player and b.sendBankSnapshot then
        pcall(b.sendBankSnapshot, player, false)
    elseif b.notifyBankAccount and key then
        pcall(b.notifyBankAccount, key)
    end
end

local function ledger(b, key, amount, note)
    if not b.addLedgerEntryForKey or not key or amount <= 0 then return end
    pcall(b.addLedgerEntryForKey, key, { kind = LEDGER_KIND, amount = amount, note = tostring(note or "") })
end

--- Quanto o jogador online consegue pagar agora (banco + dinheiro no bolso).
function Bank.spendable(player)
    local b = bridge()
    if not b then return 0 end
    local key = Bank.accountKey(player)
    return Bank.balance(key) + cashOf(b, player)
end

--- Cobra `amount` do jogador online: banco primeiro, o resto em dinheiro.
--- -> true | false, codigo
function Bank.charge(player, amount, note)
    amount = wholeAmount(amount)
    if amount <= 0 then return true end
    local b = bridge()
    if not b then return false, "bank_missing" end
    local key = Bank.accountKey(player)
    if not key then return false, "bank_account_missing" end
    if b.registerPlayerAccount then pcall(b.registerPlayerAccount, player) end

    local fromBank = math.min(amount, Bank.balance(key))
    local fromCash = amount - fromBank
    if fromCash > cashOf(b, player) then return false, "insufficient_funds" end

    if fromBank > 0 then
        local ok, result = pcall(b.debitBalanceForKey, key, fromBank)
        if not ok or not succeeded(result) then return false, "insufficient_funds" end
    end
    if fromCash > 0 then
        local ok, taken = pcall(b.takeCashFromInventory, player, fromCash)
        taken = ok and math.max(0, math.floor(tonumber(taken) or 0)) or 0
        if taken < fromCash then
            -- Desfaz tudo: devolve o que saiu do bolso e o que saiu do banco.
            if taken > 0 and b.giveCashToPlayer then pcall(b.giveCashToPlayer, player, taken) end
            if fromBank > 0 then pcall(b.creditBalanceForKey, key, fromBank) end
            notify(b, player, key)
            return false, "insufficient_funds"
        end
    end
    ledger(b, key, fromBank, note)
    notify(b, player, key)
    return true
end

--- Debita so do banco, para o dono offline (manutencao automatica).
function Bank.debitKey(key, amount, note)
    amount = wholeAmount(amount)
    if amount <= 0 then return true end
    local b = bridge()
    if not b or not key then return false end
    local ok, result = pcall(b.debitBalanceForKey, key, amount)
    if not ok or not succeeded(result) then return false end
    ledger(b, key, amount, note)
    if b.notifyBankAccount then pcall(b.notifyBankAccount, key) end
    return true
end
