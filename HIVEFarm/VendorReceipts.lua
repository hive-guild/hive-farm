-- Passive confirmation for sales made through the game's own bag buttons.
-- The buyback list names items, not their GUIDs. Require a matching change
-- in all three places: proven loot, the buyback list and the player's money.
local _, ns = ...
local ID, Tracker = ns.LootIdentity, ns.Tracker
local Receipts = {}
ns.VendorReceipts = Receipts

local open, before, pending
local CAP = 12

function Receipts.Money()
    local ok, money = pcall(GetMoney)
    if ok and ns.PlainNum(money) and money >= 0 then return money end
end

local function account()
    local money = Receipts.Money()
    if not money then return end
    local got, count = pcall(GetNumBuybackItems)
    if not got or not ns.PlainNum(count) or count < 0 or count > CAP then return end
    local history = { money = money }
    for i = 1, count do
        local read, link = pcall(GetBuybackItemLink, i)
        if not read or not ns.PlainStr(link) or not link:find("item:%d+") then return end
        local valid, _, _, price, qty = pcall(GetBuybackItemInfo, i)
        if not valid or not ns.PlainNum(price) or price <= 0 or not ns.PlainNum(qty) or qty <= 0 then return end
        history[i] = { key = Tracker.LootKey(link), price = price, qty = qty }
    end
    return history
end

-- Reuse the existing bag scan. A mixed or divided stack has no proof for
-- the whole quantity. Never infer ownership from a name or price alone.
local function snapshot()
    if not ID.IsSnapshotFresh() or ID.Blocked(true) or ID.CursorBusy() then return end
    local s, items, counts, eligible = ns.db.session, {}, {}
    local previousSession = ns.db.pendingVendor[ns.CharKey()]
    for guid, row in pairs(ID.BagRows()) do
        counts[row.key] = (counts[row.key] or 0) + row.count
        -- Old stacks can change both the buyback list and the wallet
        -- before the next sale. Keep them for matching, never for income.
        local item = { guid = guid, key = row.key, bag = row.bag, slot = row.slot, stackCount = row.count }
        items[guid] = item
        local origin = ID.Record(guid, row.key, row.count)
        if origin and not ID.Loading(guid) and not (previousSession and previousSession[guid]) then
            local entry = s.items[row.key]
            if entry.vendorPrice and entry.vendorPrice > 0 and not entry.pendingQualityCheck then
                item.id, item.unitPrice, item.origin, item.entry = row.id, entry.vendorPrice, origin, entry
                eligible = true
            end
        end
    end
    return { session = s, items = items, counts = counts, eligible = eligible }
end

local function departed(old, current)
    local sales, amounts = {}, {}
    local rows = ID.BagRows()
    for guid, item in pairs(old.items) do
        if not rows[guid] and ID.Consumed(item, item.stackCount) then
            sales[#sales + 1] = item
            amounts[item.key] = (amounts[item.key] or 0) + item.stackCount
        end
    end
    if #sales == 0 or #sales > CAP then return end
    for key, qty in pairs(amounts) do
        if old.counts[key] - (current.counts[key] or 0) ~= qty then return end
    end
    return sales
end

local function same(a, b)
    return a.key == b.key and a.price == b.price and a.qty == b.qty
end

local function matches(prev, now, sales)
    -- New sales append to the right, displacing the oldest rows at 12.
    if #now ~= math.min(CAP, #prev + #sales) then return false end
    if #prev == CAP then
        local changed
        for i = 1, CAP do
            if not same(prev[i], now[i]) then changed = true; break end
        end
        if not changed then return false end
    end
    local kept = #now - #sales
    for i = 1, kept do
        local a, b = prev[#prev - kept + i], now[i]
        if not same(a, b) then return false end
    end
    local used, paid = {}, 0
    for _, item in ipairs(sales) do
        local match
        for i = kept + 1, #now do
            local row = now[i]
            if not used[i] and row.key == item.key and row.qty == item.stackCount
                and (not item.unitPrice or row.price == item.unitPrice * item.stackCount) then
                match = i
                break
            end
        end
        if not match then return false end
        used[match], paid = true, paid + now[match].price
    end
    return now.money - prev.money == paid
end

local function expire()
    if pending and (pending.session ~= ns.db.session or GetTime() - pending.at > 1.5) then pending = nil end
end

local function settle(now)
    if not now or not matches(pending.history, now, pending.sales) then return end
    local sales = pending.sales
    pending = nil
    if before then before.history = now end
    local changed
    for _, item in ipairs(sales) do
        if item.origin and not item.origin.saleRecorded and ID.Consumed(item, item.stackCount) then
            ID.Sold(item.guid)
            changed = Tracker.ConfirmSale(item) or changed
        end
    end
    if changed then Tracker.RefreshSales() end
end

local function accountChanged()
    if not open or not (before or pending) then return end
    if InCombatLockdown() then before, pending = nil, nil; return end
    expire()
    if pending then
        settle(account())
    elseif before then
        -- Repairs don't necessarily trigger another bag notification.
        -- Don't consume a positive change that may precede the bag event.
        local money = Receipts.Money()
        if money and money < before.history.money then before.history.money = money end
    end
end

local function observe()
    if not open then return end
    expire()
    local old = pending or before
    pending, before = nil, nil
    if InCombatLockdown() or (not old and not ID.HasApproved()) then return end
    local current = snapshot()
    if not current then return end
    if current.eligible then
        current.history = account()
        if current.history then before = current end
    end
    if not old or old.session ~= current.session then return end
    old.sales = departed(old, current)
    if not old.sales then return end
    -- Bags can arrive before either vendor update. Wait for those events,
    -- never poll or resubmit the click.
    old.at = old.at or GetTime()
    pending = old
    settle(current.history or account())
end

local function close()
    open, before, pending = nil, nil, nil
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
    ns.RegisterEvent("MERCHANT_CLOSED", close)
    ns.RegisterEvent("PLAYER_LEAVING_WORLD", close)
end)
