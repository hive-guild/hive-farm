-- Passive confirmation for sales made through the game's own bag buttons.
-- The buyback list names items, not their GUIDs. Require a matching change
-- in all three places: proven loot, the buyback list and the player's money.
local _, ns = ...
local ID, Tracker = ns.LootIdentity, ns.Tracker
local Receipts = {}
ns.VendorReceipts = Receipts

local open, before, pending
local CAP = 12
local min = math.min
local usedScratch = {}
Receipts.WINDOW = 1.5

-- A spellbook cast at the merchant removes gear from the bags too.
-- Retire only the observation that covered this cast, whether the bag
-- event arrived before or after the spell and its material message.
function Receipts.BeginDisenchant()
    if not open or not before or pending then return end
    before.cast = {}
    return before.cast
end

function Receipts.FinishDisenchant(token)
    if not token then return end
    if before and before.cast == token then before = nil end
    if pending and pending.cast == token then pending = nil end
end

-- Compare balances before repair costs. The two observers may see the same
-- sale in different event orders, including one after the repair was booked.
function Receipts.Balance()
    local ok, money = pcall(GetMoney)
    local s = ns.db.session
    if ok and ns.PlainNum(money) and money >= 0 then
        local repairs, debit = Tracker.ReceiptAdjustments()
        return { money = money + repairs, repairs = repairs, session = s, debit = debit }
    end
end

local function restoreRepair(history, balance)
    if history.debit and history.debit.repaired then
        -- The debit preceded this snapshot. Move the baseline by exactly
        -- that repair, even if a sale was paid in the meantime.
        history.money = history.money + history.debit.amount
        history.debit = nil
        history.prior, history.priorAt, history.priorRepairs = nil, nil, nil
    elseif history.prior and balance.money == history.prior
        and balance.repairs - history.priorRepairs == history.prior - history.money then
        -- A late durability event identified the previous debit as a repair.
        -- Restoring the baseline is not itself a payment for the next sale.
        history.money = history.prior
        history.prior, history.priorAt, history.priorRepairs = nil, nil, nil
    end
end

local function reconcile(now, due, delta, sameVisit)
    if delta == due then return true end
    local repair = due - delta
    if not Tracker.ConfirmVendorRepair(repair, now.money - now.repairs, delta ~= 0, sameVisit) then
        return false
    end
    now.money, now.repairs = now.money + repair, now.repairs + repair
    return true
end

function Receipts.Paid(prev, now, due, sameVisit)
    if not prev or not now or prev.session ~= now.session then return false end
    restoreRepair(prev, now)
    local delta = now.money - prev.money
    -- First try the current balance. A prior purchase is unrelated, even
    -- when the next sale and repair happen to cancel each other out.
    if reconcile(now, due, delta, sameVisit) then return true end
    if not prev.prior or GetTime() - prev.priorAt > Receipts.WINDOW then return false end
    local priorDelta = now.money - prev.prior
    -- A net-negative payment may have preceded the bag notification.
    if delta == 0 then return reconcile(now, due, priorDelta, sameVisit) end
    -- The HIVE button may have just recorded the very same repair.
    return now.repairs > prev.priorRepairs and priorDelta == due
end

local function buybackCount()
    local got, count = pcall(GetNumBuybackItems)
    if got and ns.PlainNum(count) and count >= 0 and count <= CAP then return count end
end

local function readBuyback(history, count)
    if not history or not count then return end
    for i = 1, count do
        local read, link = pcall(GetBuybackItemLink, i)
        if not read or not ns.PlainStr(link) or not link:find("item:%d+") then return end
        local valid, _, _, price, qty = pcall(GetBuybackItemInfo, i)
        if not valid or not ns.PlainNum(price) or price <= 0 or not ns.PlainNum(qty) or qty <= 0 then return end
        history[i] = { key = Tracker.LootKey(link), price = price, qty = qty }
    end
    return history
end

local function account()
    return readBuyback(Receipts.Balance(), buybackCount())
end

local function itemSellPrice(bag, slot, basePrice, link, id, count)
    if count ~= 1 then return basePrice end
    local class = ns.Prices and ns.Prices.GetItemClassID and ns.Prices.GetItemClassID(link, id)
    if class ~= nil and class ~= 2 and class ~= 4 then return basePrice end
    local live = ns.BagActions and ns.BagActions.Candidates and ns.BagActions.Candidates.liveSellPrice
    return live and live(bag, slot, basePrice, true) or basePrice
end

-- Reuse the existing bag scan. A mixed or divided stack has no proof for
-- the whole quantity. Never infer ownership from a name or price alone.
local function snapshot(old)
    if not ID.IsSnapshotFresh() or ID.Blocked(true) or ID.CursorBusy() then return end
    local s, items, counts, eligible = ns.db.session, {}, {}
    local previousSession = ns.db.pendingVendor[ns.CharKey()]
    local prevItems = (old and old.session == s) and old.items or nil
    for guid, row in pairs(ID.BagRows()) do
        local key, count = row.key, row.count
        counts[key] = (counts[key] or 0) + count
        -- Old stacks can change both the buyback list and the wallet
        -- before the next sale. Keep them for matching, never for income.
        local matchedOrigin, entry, unitPrice
        local origin = ID.Record(guid, key, count)
        if origin and not ID.Loading(guid) and not (previousSession and previousSession[guid]) then
            local e = s.items[key]
            if e and e.vendorPrice and e.vendorPrice > 0 and not e.pendingQualityCheck then
                matchedOrigin, entry = origin, e
                unitPrice = itemSellPrice(row.bag, row.slot, e.vendorPrice, row.link, row.id, count)
                eligible = true
            end
        end
        local item = prevItems and prevItems[guid]
        if item and item.key == key and item.bag == row.bag and item.slot == row.slot
            and item.stackCount == count and item.origin == matchedOrigin
            and item.entry == entry and item.unitPrice == unitPrice then
            items[guid] = item
        else
            item = { guid = guid, key = key, bag = row.bag, slot = row.slot, stackCount = count }
            if entry then
                item.id, item.unitPrice, item.origin, item.entry = row.id, unitPrice, matchedOrigin, entry
            end
            items[guid] = item
        end
    end
    return { session = s, items = items, counts = counts, eligible = eligible }
end

local function departed(old, current)
    local sales, amounts
    local rows = ID.BagRows()
    for guid, item in pairs(old.items) do
        if not rows[guid] and ID.Consumed(item, item.stackCount) then
            if not sales then
                sales = { item }
            else
                if not amounts then
                    local first = sales[1]
                    amounts = { [first.key] = first.stackCount }
                end
                sales[#sales + 1] = item
                amounts[item.key] = (amounts[item.key] or 0) + item.stackCount
            end
        end
    end
    if not sales or #sales > CAP then return end
    if not amounts then
        local first = sales[1]
        if old.counts[first.key] - (current.counts[first.key] or 0) ~= first.stackCount then return end
    else
        for key, qty in pairs(amounts) do
            if old.counts[key] - (current.counts[key] or 0) ~= qty then return end
        end
    end
    return sales
end

local function same(a, b)
    return a.key == b.key and a.price == b.price and a.qty == b.qty
end

local function matchedPrice(prev, now, sales, merchantUpdated)
    local nPrev, nNow, nSales = #prev, #now, #sales
    -- New sales append to the right, displacing the oldest rows at 12.
    if nNow ~= min(CAP, nPrev + nSales) then return false end
    if nPrev == CAP then
        local changed
        for i = 1, CAP do
            if not same(prev[i], now[i]) then changed = true; break end
        end
        if not changed and not merchantUpdated then return false end
    end
    local kept = nNow - nSales
    for i = 1, kept do
        local a, b = prev[nPrev - kept + i], now[i]
        if not same(a, b) then return false end
    end
    if nSales == 1 then
        local item, row = sales[1], now[kept + 1]
        if row and row.key == item.key and row.qty == item.stackCount
            and (not item.unitPrice or row.price == item.unitPrice * item.stackCount) then
            return row.price
        end
        return false
    end
    local paid = 0
    for i = kept + 1, nNow do usedScratch[i] = nil end
    for sIdx = 1, nSales do
        local item, match = sales[sIdx], nil
        for i = kept + 1, nNow do
            local row = now[i]
            if not usedScratch[i] and row.key == item.key and row.qty == item.stackCount
                and (not item.unitPrice or row.price == item.unitPrice * item.stackCount) then
                match = i
                break
            end
        end
        if not match then return false end
        usedScratch[match], paid = true, paid + now[match].price
    end
    return paid
end

local function expire()
    if pending and (pending.session ~= ns.db.session or GetTime() - pending.at > Receipts.WINDOW) then pending = nil end
end

local function settle(now, alreadyMatched)
    if not alreadyMatched then
        if not open and pending.price and (not now or #now == 0) then
            -- Some merchants clear the buyback list on close. Only reuse a match
            -- already witnessed for these exact departures during this visit.
            now = Receipts.Balance()
        elseif now then
            local price = matchedPrice(pending.history, now, pending.sales, pending.merchantUpdated)
            pending.price = price
            pending.matchedHistory = price and now or nil
        end
    end
    if not pending.price or not Receipts.Paid(pending.history, now, pending.price, open) then return end
    local sales = pending.sales
    pending = nil
    if before then before.history = now end
    local changed
    for i = 1, #sales do
        local item = sales[i]
        if item.origin and not item.origin.saleRecorded and ID.Consumed(item, item.stackCount) then
            ID.Sold(item.guid)
            changed = Tracker.ConfirmSale(item) or changed
        end
    end
    if changed then Tracker.RefreshSales() end
end

local function accountChanged(event)
    if not (before or pending) then return end
    if InCombatLockdown() or ID.Blocked(true) then before, pending = nil, nil; return end
    expire()
    if pending then
        if event ~= "MERCHANT_UPDATE" and pending.price and pending.matchedHistory then
            if not open then
                settle(Receipts.Balance(), true)
                return
            end
            local count = buybackCount()
            if count and count < CAP and count == #pending.matchedHistory then
                local bal = Receipts.Balance()
                if bal then
                    local hist = pending.matchedHistory
                    local pm, pr, ps, pd = hist.money, hist.repairs, hist.session, hist.debit
                    hist.money, hist.repairs, hist.session, hist.debit = bal.money, bal.repairs, bal.session, bal.debit
                    settle(hist, true)
                    if pending then
                        hist.money, hist.repairs, hist.session, hist.debit = pm, pr, ps, pd
                    end
                end
                return
            end
        end
        local now = account()
        if event == "MERCHANT_UPDATE" and now then
            if #now < #pending.history then
                pending.merchantUpdated = nil
            elseif #now >= #pending.history then
                pending.merchantUpdated = true
            end
        end
        settle(now)
    elseif before then
        -- Repairs don't necessarily trigger another bag notification.
        -- Don't consume a positive change that may precede the bag event.
        local balance = Receipts.Balance()
        local history = before.history
        if not balance or balance.session ~= history.session then return end
        -- A bought-back stack can reach the bags before it leaves the list.
        -- Only rebase a shorter list. A new row may belong to a sale in flight.
        if event == "MERCHANT_UPDATE" and #history > 0 then
            local count = buybackCount()
            if count and count < #history and readBuyback(balance, count) then
                for i = 1, #history do history[i] = balance[i] end
                before.merchantUpdatedAt = nil
            elseif count and count >= #history then
                before.merchantUpdatedAt = GetTime()
            end
        end
        restoreRepair(history, balance)
        if balance.money < history.money then
            history.priorAt, history.priorRepairs = GetTime(), balance.repairs
            history.prior, history.money, history.debit = history.money, balance.money, balance.debit
        end
    end
    if event == "UPDATE_INVENTORY_DURABILITY" and open and before then
        for guid, item in pairs(before.items) do
            if item.entry and item.stackCount == 1 and ID.GUID(item.bag, item.slot) == guid then
                local price = itemSellPrice(item.bag, item.slot, item.entry.vendorPrice, nil, item.id, 1)
                if price ~= item.unitPrice then
                    before.items[guid] = {
                        guid = guid, key = item.key, bag = item.bag, slot = item.slot,
                        stackCount = 1, id = item.id, unitPrice = price,
                        origin = item.origin, entry = item.entry,
                    }
                end
            end
        end
    end
end

local function observe()
    if not open then return end
    expire()
    local old = pending or before
    pending, before = nil, nil
    if InCombatLockdown() or (not old and not ID.HasApproved()) then return end
    local current = snapshot(old)
    if not current then return end
    if current.eligible then
        current.history = account()
        if current.history then before = current end
    end
    if not old or old.session ~= current.session then return end
    old.sales = departed(old, current)
    if not old.sales then
        if before then before.cast = old.cast end
        return
    end
    old.price, old.matchedHistory = nil, nil
    if not old.merchantUpdated and old.merchantUpdatedAt then
        old.merchantUpdated = GetTime() - old.merchantUpdatedAt <= Receipts.WINDOW
    end
    old.merchantUpdatedAt = nil
    -- Bags can arrive before either vendor update. Wait for those events,
    -- never poll or resubmit the click.
    old.at = old.at or GetTime()
    pending = old
    settle(current.history or account())
end

local function close()
    open, before, pending = nil, nil, nil
end

local function finishVisit()
    open, before = nil, nil
    if not pending then return end
    accountChanged("MERCHANT_CLOSED")
    if not pending then return end
    local receipt = pending
    C_Timer.After(Receipts.WINDOW, function()
        if pending == receipt then pending = nil end
    end)
end

ns.On("LOGIN", function()
    if type(GetNumBuybackItems) ~= "function" or type(GetBuybackItemInfo) ~= "function"
        or type(GetBuybackItemLink) ~= "function" or type(GetMoney) ~= "function" then return end
    ns.RegisterEvent("MERCHANT_SHOW", function()
        close()
        open = true
        observe()
    end)
    ns.RegisterEvent("BAG_UPDATE_DELAYED", observe)
    ns.RegisterEvent("MERCHANT_UPDATE", accountChanged)
    ns.RegisterEvent("PLAYER_MONEY", accountChanged)
    ns.RegisterEvent("UPDATE_INVENTORY_DURABILITY", accountChanged)
    ns.RegisterEvent("MERCHANT_CLOSED", finishVisit)
    ns.RegisterEvent("PLAYER_LEAVING_WORLD", close)
end)
