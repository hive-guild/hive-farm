-- Tracker.lua: live GPH, hybrid C_Container inventory delta + context-filtered gold,
-- silent session persistence across logout/login/char-switch, and instance run timer with personal bests (PB).
local _, ns = ...

local Tracker = {}
ns.Tracker = Tracker

local MIN_PB_SECONDS = 30
local MAX_RECENT = 8

local bagSnapshot = {}
local bagBaselineReady = false
local freeBagSlots = nil
local lastMoney = nil
local lastRepairEstimate = 0
local graceUntil = 0
local blocked = { merchant = false, mail = false, trade = false, bank = false, guildbank = false, auction = false }
local pendingLogout = false
local pendingItemLoads = {}
local pbFlashUntil = 0

local function isContextBlocked()
    if blocked.merchant or blocked.mail or blocked.trade or blocked.bank or blocked.guildbank or blocked.auction then
        return true
    end
    local now = ns.Now()
    if graceUntil > 0 and now < graceUntil then
        return true
    end
    return false
end

local function armGrace(seconds)
    local untilT = ns.Now() + (seconds or 1)
    if untilT > graceUntil then graceUntil = untilT end
end

local function newSession(now)
    local t = now or ns.Now()
    return {
        active = true,
        paused = false,
        elapsed = 0,
        resumedAt = t,
        startedAt = t,
        rawCopper = 0,
        itemCopper = 0,
        repairCopper = 0,
        items = {},
        recent = {},
        runsCompleted = 0,
    }
end

local function ensureSession()
    if not ns.db then ns.InitDB() end
    if type(ns.db.session) ~= "table" then
        ns.db.session = newSession()
    end
    local s = ns.db.session
    if type(s.items) ~= "table" then s.items = {} end
    if type(s.recent) ~= "table" then s.recent = {} end
    if not ns.PlainNum(s.elapsed) then s.elapsed = 0 end
    if not ns.PlainNum(s.rawCopper) then s.rawCopper = 0 end
    if not ns.PlainNum(s.itemCopper) then s.itemCopper = 0 end
    if not ns.PlainNum(s.repairCopper) then s.repairCopper = 0 end
    return s
end

local function recomputeItemTotal(s)
    local total = 0
    for _, entry in pairs(s.items) do
        total = total + (entry.totalValue or 0)
    end
    s.itemCopper = total
end

-- ---------------------------------------------------------------------------
-- Bag inventory snapshot (locale-independent C_Container; excludes specialty bags from free count)
-- ---------------------------------------------------------------------------
local function scanBags()
    local counts = {}
    local links = {}
    local ids = {}
    local free = 0
    local sawBag = false
    if not C_Container or type(C_Container.GetContainerNumSlots) ~= "function" then
        return counts, links, ids, nil
    end
    local maxBag = tonumber(NUM_BAG_SLOTS) or 4
    for bag = 0, maxBag do
        local okN, numSlots = pcall(C_Container.GetContainerNumSlots, bag)
        if okN and ns.PlainNum(numSlots) and numSlots > 0 then
            local bagType = 0
            local okF, freeCount, bType = false, nil
            if type(C_Container.GetContainerNumFreeSlots) == "function" then
                okF, freeCount, bType = pcall(C_Container.GetContainerNumFreeSlots, bag)
                if okF and ns.PlainNum(bType) then bagType = bType end
            end
            local occupied = 0
            for slot = 1, numSlots do
                local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if okI and type(info) == "table" and ns.PlainNum(info.itemID) and ns.PlainNum(info.stackCount) then
                    occupied = occupied + 1
                    local key = (ns.PlainStr(info.hyperlink) and info.hyperlink) or tostring(info.itemID)
                    counts[key] = (counts[key] or 0) + info.stackCount
                    links[key] = info.hyperlink
                    ids[key] = info.itemID
                end
            end
            -- Only regular bags (bagType == 0) count toward "bags almost full" warning
            if bagType == 0 then
                sawBag = true
                if okF and ns.PlainNum(freeCount) then
                    free = free + freeCount
                else
                    free = free + math.max(0, numSlots - occupied)
                end
            end
        end
    end
    return counts, links, ids, sawBag and free or nil
end

function Tracker.RefreshBagSnapshot()
    local c, _, _, free = scanBags()
    bagSnapshot = c
    freeBagSlots = free
    bagBaselineReady = true
end

function Tracker.GetFreeBagSlots()
    return freeBagSlots
end

function Tracker.SetPaused(paused)
    local s = ensureSession()
    local now = ns.Now()
    if paused and not s.paused then
        if ns.PlainNum(s.resumedAt) and now >= s.resumedAt then
            s.elapsed = (s.elapsed or 0) + (now - s.resumedAt)
        end
        s.resumedAt = nil
        s.paused = true
        ns.Emit("TRACKER_UPDATED")
    elseif not paused and s.paused then
        s.paused = false
        s.resumedAt = now
        ns.Emit("TRACKER_UPDATED")
    end
end

function Tracker.TogglePause()
    local s = ensureSession()
    Tracker.SetPaused(not s.paused)
end

function Tracker.ForceVendorItem(key)
    local s = ensureSession()
    local entry = key and s.items[key]
    if not entry then return end
    local meta = ns.Prices.GetItemMeta(entry.link, entry.id)
    local vendor = (meta and meta.sellPrice) or 0
    entry.forcedVendor = true
    entry.unitValue = vendor
    entry.totalValue = vendor * (entry.count or 1)
    entry.source = "VND"
    entry.stale = false
    for i = 1, #s.recent do
        if s.recent[i].key == key then
            s.recent[i].unitValue = vendor
            s.recent[i].totalValue = vendor * (s.recent[i].qty or 1)
            s.recent[i].source = "VND"
        end
    end
    recomputeItemTotal(s)
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.RemoveItem(key)
    local s = ensureSession()
    if not key or not s.items[key] then return end
    s.items[key] = nil
    local kept = {}
    for i = 1, #s.recent do
        if s.recent[i].key ~= key then kept[#kept + 1] = s.recent[i] end
    end
    s.recent = kept
    recomputeItemTotal(s)
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.RevalueAllItems()
    local s = ensureSession()
    local minQ = (ns.db and ns.db.prices and ns.db.prices.minQuality) or 0
    local toRemove = {}
    for key, entry in pairs(s.items) do
        if entry.forcedVendor then
            local meta = ns.Prices.GetItemMeta(entry.link, entry.id)
            if meta then
                entry.name = meta.name
                entry.quality = meta.quality
                entry.icon = meta.icon
                entry.unitValue = meta.sellPrice or 0
                entry.totalValue = entry.unitValue * (entry.count or 1)
            end
        else
            local unitVal, src, _, stale, saleRate, meta = ns.Prices.Evaluate(entry.link, entry.id)
            if meta then
                if entry.pendingQualityCheck and meta.quality < minQ then
                    toRemove[#toRemove + 1] = key
                else
                    entry.pendingQualityCheck = nil
                    entry.name = meta.name
                    entry.quality = meta.quality
                    entry.icon = meta.icon
                    entry.unitValue = unitVal
                    entry.totalValue = unitVal * (entry.count or 1)
                    entry.source = src
                    entry.stale = stale
                    entry.saleRate = saleRate
                end
            end
        end
    end
    for i = 1, #toRemove do
        Tracker.RemoveItem(toRemove[i])
    end
    for i = 1, #s.recent do
        local r = s.recent[i]
        local entry = s.items[r.key]
        if entry then
            r.name = entry.name
            r.quality = entry.quality
            r.icon = entry.icon
            r.unitValue = entry.unitValue
            r.totalValue = entry.unitValue * (r.qty or 1)
            r.source = entry.source
        end
    end
    recomputeItemTotal(s)
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.AddLootedItem(itemLink, itemID, qty)
    if not ns.PlainNum(qty) or qty <= 0 then return end
    local s = ensureSession()
    if s.paused then Tracker.SetPaused(false) end

    local key = itemLink or tostring(itemID)
    local existing = s.items[key]
    local unitVal, src, stale, saleRate, meta
    if existing and existing.forcedVendor then
        meta = ns.Prices.GetItemMeta(itemLink, itemID)
        unitVal = (meta and meta.sellPrice) or existing.unitValue or 0
        src, stale, saleRate = "VND", false, nil
    else
        local _
        unitVal, src, _, stale, saleRate, meta = ns.Prices.Evaluate(itemLink, itemID)
    end

    local minQ = (ns.db and ns.db.prices and ns.db.prices.minQuality) or 0
    if meta and meta.quality < minQ then
        return
    end

    local now = ns.Now()
    local entry = existing
    if not entry then
        entry = {
            key = key,
            link = itemLink,
            id = itemID,
            name = (meta and meta.name) or ("Item #" .. tostring(itemID or "?")),
            quality = (meta and meta.quality) or 1,
            icon = meta and meta.icon or nil,
            count = 0,
            unitValue = unitVal,
            totalValue = 0,
            source = src,
            stale = stale,
            saleRate = saleRate,
            lastAt = now,
            pendingQualityCheck = (meta == nil) and true or nil,
        }
        s.items[key] = entry
    end
    if not meta and itemID then
        pendingItemLoads[itemID] = key
    end
    entry.count = entry.count + qty
    entry.unitValue = unitVal
    entry.totalValue = entry.unitValue * entry.count
    entry.source = src
    entry.stale = stale
    entry.saleRate = saleRate
    entry.lastAt = now

    table.insert(s.recent, 1, {
        key = key,
        name = entry.name,
        quality = entry.quality,
        icon = entry.icon,
        qty = qty,
        unitValue = unitVal,
        totalValue = unitVal * qty,
        source = src,
        at = now,
    })
    while #s.recent > MAX_RECENT do
        table.remove(s.recent)
    end

    recomputeItemTotal(s)
    Tracker.MarkRunActivity()
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.OnBagUpdate()
    local newCounts, newLinks, newIDs, free = scanBags()
    freeBagSlots = free
    if not bagBaselineReady then
        -- First bag payload after login establishes baseline, never logs existing inventory as loot
        bagSnapshot = newCounts
        bagBaselineReady = true
        ns.Emit("TRACKER_UPDATED")
        return
    end
    if not isContextBlocked() then
        for key, newQty in pairs(newCounts) do
            local oldQty = bagSnapshot[key] or 0
            local delta = newQty - oldQty
            if delta > 0 then
                Tracker.AddLootedItem(newLinks[key], newIDs[key], delta)
            end
        end
    end
    bagSnapshot = newCounts
    ns.Emit("TRACKER_UPDATED")
end

local function readRepairCost()
    if type(GetRepairAllCost) ~= "function" then return 0 end
    local ok, cost, canRepair = pcall(GetRepairAllCost)
    if ok and canRepair and ns.PlainNum(cost) and cost > 0 then
        return math.floor(cost + 0.5)
    end
    return 0
end

function Tracker.OnMoneyChanged()
    if type(GetMoney) ~= "function" then return end
    local ok, cur = pcall(GetMoney)
    if not ok or not ns.PlainNum(cur) then return end
    if lastMoney == nil then
        lastMoney = cur
        return
    end
    local delta = cur - lastMoney
    lastMoney = cur
    if delta == 0 then return end

    local s = ensureSession()
    if delta < 0 and blocked.merchant then
        -- Accurately detect actual vendor repairs (both Repair All and single-item repairs)
        local canRep = type(CanMerchantRepair) ~= "function" or CanMerchantRepair()
        if canRep then
            local newRep = readRepairCost()
            local paidRepair = lastRepairEstimate - newRep
            if paidRepair > 0 and paidRepair <= -delta then
                Tracker.AddRepairCost(paidRepair)
            end
            lastRepairEstimate = newRep
        end
        return
    end

    if delta > 0 and not isContextBlocked() then
        if s.paused then Tracker.SetPaused(false) end
        s.rawCopper = s.rawCopper + delta
        Tracker.MarkRunActivity()
        ns.Emit("TRACKER_UPDATED")
    end
end

function Tracker.AddRepairCost(copper)
    if not ns.PlainNum(copper) or copper <= 0 then return end
    local s = ensureSession()
    s.repairCopper = s.repairCopper + math.floor(copper + 0.5)
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.OnItemDataLoaded(itemID, success)
    if not success or not itemID then return end
    local key = pendingItemLoads[itemID]
    if not key then return end
    pendingItemLoads[itemID] = nil
    ns.Prices.InvalidateCache()
    Tracker.RevalueAllItems()
end

-- ---------------------------------------------------------------------------
-- Session timing & GPH (silent persistence across logout/login/char-switch)
-- ---------------------------------------------------------------------------
function Tracker.GetElapsed(now)
    local s = ensureSession()
    local t = now or ns.Now()
    local live = 0
    if s.active and not s.paused and ns.PlainNum(s.resumedAt) and t >= s.resumedAt then
        live = t - s.resumedAt
    end
    return math.max(0, (s.elapsed or 0) + live)
end

function Tracker.GetStats(now)
    local s = ensureSession()
    local elapsed = Tracker.GetElapsed(now)
    local gross = (s.rawCopper or 0) + (s.itemCopper or 0)
    local repairs = (ns.db and ns.db.prices and ns.db.prices.deductRepairs) and (s.repairCopper or 0) or 0
    local net = math.max(0, gross - repairs)
    local gph = 0
    local netGph = 0
    if elapsed >= 1 then
        gph = math.floor(gross * 3600 / elapsed + 0.5)
        netGph = math.floor(net * 3600 / elapsed + 0.5)
    end
    return {
        elapsed = elapsed,
        paused = s.paused and true or false,
        freeBagSlots = freeBagSlots,
        rawCopper = s.rawCopper or 0,
        itemCopper = s.itemCopper or 0,
        repairCopper = s.repairCopper or 0,
        gross = gross,
        net = net,
        gph = gph,
        netGph = netGph,
        recent = s.recent,
        items = s.items,
        runsCompleted = s.runsCompleted or 0,
    }
end

function Tracker.GetSortedItems()
    local s = ensureSession()
    local out = {}
    for _, entry in pairs(s.items) do
        out[#out + 1] = entry
    end
    table.sort(out, function(a, b)
        if (a.totalValue or 0) ~= (b.totalValue or 0) then
            return (a.totalValue or 0) > (b.totalValue or 0)
        end
        return (a.lastAt or 0) > (b.lastAt or 0)
    end)
    return out
end

function Tracker.ResetSession()
    if not ns.db then ns.InitDB() end
    ns.db.session = newSession(ns.Now())
    Tracker.RefreshBagSnapshot()
    if type(GetMoney) == "function" then
        local ok, m = pcall(GetMoney)
        if ok and ns.PlainNum(m) then lastMoney = m end
    end
    ns.Emit("TRACKER_UPDATED")
end

-- ---------------------------------------------------------------------------
-- Instance Run Timer & Personal Best (PB) comparison per instance
-- ---------------------------------------------------------------------------
local function instanceKey(instID, name)
    if ns.PlainNum(instID) and instID > 0 then
        return tostring(instID)
    end
    return tostring(name or "instance")
end

function Tracker.MarkRunActivity()
    if ns.db and type(ns.db.run) == "table" then
        ns.db.run.hadActivity = true
    end
end

function Tracker.StartRun(instID, name, now)
    if not ns.db then ns.InitDB() end
    local t = now or ns.Now()
    ns.db.run = {
        key = instanceKey(instID, name),
        instanceID = instID or 0,
        name = name or "Instance",
        elapsed = 0,
        resumedAt = t,
        hadActivity = false,
        wasLogout = false,
        corpsePaused = false,
    }
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.PauseRunForCorpse(now)
    if not ns.db or type(ns.db.run) ~= "table" then return end
    local r = ns.db.run
    local t = now or ns.Now()
    if ns.PlainNum(r.resumedAt) and t >= r.resumedAt then
        r.elapsed = (r.elapsed or 0) + (t - r.resumedAt)
    end
    r.resumedAt = nil
    r.corpsePaused = true
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.ResumeRun(now)
    if not ns.db or type(ns.db.run) ~= "table" then return end
    local r = ns.db.run
    if not r.resumedAt then
        r.resumedAt = now or ns.Now()
        r.corpsePaused = false
        ns.Emit("TRACKER_UPDATED")
    end
end

function Tracker.FinishRun(now, forceIfActivity)
    if not ns.db or type(ns.db.run) ~= "table" then return false end
    local run = ns.db.run
    local t = now or ns.Now()
    local live = (ns.PlainNum(run.resumedAt) and t >= run.resumedAt) and (t - run.resumedAt) or 0
    local duration = math.floor((run.elapsed or 0) + live + 0.5)
    ns.db.run = nil

    if not run.hadActivity or (duration < MIN_PB_SECONDS and not forceIfActivity) then
        ns.Emit("TRACKER_UPDATED")
        return false
    end

    local s = ensureSession()
    s.runsCompleted = (s.runsCompleted or 0) + 1

    local key = run.key or instanceKey(run.instanceID, run.name)
    local rec = ns.db.bestRuns[key]
    if type(rec) ~= "table" then
        rec = {
            key = key,
            name = run.name or "Instance",
            bestSec = duration,
            lastSec = duration,
            totalSec = duration,
            count = 1,
            bestAt = t,
        }
        ns.db.bestRuns[key] = rec
    else
        local oldBest = rec.bestSec
        rec.name = run.name or rec.name
        rec.lastSec = duration
        rec.totalSec = (rec.totalSec or 0) + duration
        rec.count = (rec.count or 0) + 1
        if not oldBest or duration < oldBest then
            rec.bestSec = duration
            rec.bestAt = t
            pbFlashUntil = t + 12
            if oldBest and ns.L and ns.L.MSG_NEW_PB then
                local diff = oldBest - duration
                ns.Print(ns.L.MSG_NEW_PB:format(rec.name, ns.FormatDuration(duration), ns.FormatDuration(diff)))
            end
        end
    end

    ns.Emit("TRACKER_UPDATED")
    return true
end

function Tracker.GetRunState(now)
    local t = now or ns.Now()
    local run = ns.db and ns.db.run
    if type(run) ~= "table" then
        return { active = false, pbFlash = t < pbFlashUntil }
    end
    local live = (ns.PlainNum(run.resumedAt) and t >= run.resumedAt) and (t - run.resumedAt) or 0
    local elapsed = math.max(0, (run.elapsed or 0) + live)
    local rec = ns.db and ns.db.bestRuns and ns.db.bestRuns[run.key]
    local pb = rec and rec.bestSec or nil
    local pace = "first"
    local delta = nil
    if pb then
        delta = elapsed - pb
        pace = (elapsed <= pb) and "ahead" or "behind"
    end
    return {
        active = true,
        name = run.name,
        instanceID = run.instanceID,
        elapsed = elapsed,
        pb = pb,
        last = rec and rec.lastSec or nil,
        avg = (rec and rec.count and rec.count > 0) and math.floor(rec.totalSec / rec.count + 0.5) or nil,
        count = rec and rec.count or 0,
        delta = delta,
        pace = pace,
        pbFlash = t < pbFlashUntil,
    }
end

function Tracker.GetBestRuns()
    if not ns.db or type(ns.db.bestRuns) ~= "table" then return {} end
    local out = {}
    for _, rec in pairs(ns.db.bestRuns) do
        if type(rec) == "table" and ns.PlainNum(rec.bestSec) then
            out[#out + 1] = rec
        end
    end
    table.sort(out, function(a, b) return (a.name or "") < (b.name or "") end)
    return out
end

function Tracker.ClearBestRun(key)
    if ns.db and ns.db.bestRuns and key then
        ns.db.bestRuns[key] = nil
        ns.Emit("TRACKER_UPDATED")
    end
end

-- ---------------------------------------------------------------------------
-- Silent logout/login persistence & WoW event wiring
-- ---------------------------------------------------------------------------
function Tracker.OnLogout()
    local now = ns.Now()
    local s = ensureSession()
    if s.active and not s.paused and ns.PlainNum(s.resumedAt) and now >= s.resumedAt then
        s.elapsed = (s.elapsed or 0) + (now - s.resumedAt)
    end
    s.resumedAt = nil

    if ns.db and type(ns.db.run) == "table" then
        local r = ns.db.run
        if ns.PlainNum(r.resumedAt) and now >= r.resumedAt then
            r.elapsed = (r.elapsed or 0) + (now - r.resumedAt)
        end
        r.resumedAt = nil
        r.loggedOutAt = now
        r.wasLogout = pendingLogout
    end
end

function Tracker.OnLogin()
    local now = ns.Now()
    local s = ensureSession()
    s.active = true
    if not s.paused then
        s.resumedAt = now
    end

    bagBaselineReady = false
    lastMoney = nil

    -- Reconcile persisted instance run BEFORE Lockouts fires zone events
    local isIn, instType = false, nil
    if type(IsInInstance) == "function" then
        local ok, a, b = pcall(IsInInstance)
        if ok then isIn, instType = a, b end
    end
    local isFarmInst = isIn and (instType == "party" or instType == "raid")

    if type(ns.db.run) == "table" then
        local r = ns.db.run
        if not isFarmInst then
            Tracker.FinishRun(now)
        else
            local okG, name, _, _, _, _, _, _, instID = pcall(GetInstanceInfo)
            local sameInst = okG and ns.PlainNum(instID) and (instID == r.instanceID)
            local offlineGap = (ns.PlainNum(r.loggedOutAt) and now >= r.loggedOutAt) and (now - r.loggedOutAt) or 0
            local inGroup = type(IsInGroup) == "function" and IsInGroup()
            if not sameInst or (r.wasLogout and r.hadActivity and inGroup and offlineGap >= 10) then
                Tracker.FinishRun(now)
                Tracker.StartRun(instID, ns.PlainStr(name) and name or "Instance", now)
            else
                -- Brief /reload or reconnect inside same run: resume smoothly
                r.resumedAt = now
                r.wasLogout = false
                r.loggedOutAt = nil
            end
        end
    end

    ns.Emit("TRACKER_UPDATED")
end

ns.On("INSTANCE_ENTERED", function(instID, name, now)
    local r = ns.db and ns.db.run
    if type(r) == "table" and r.instanceID == instID and r.resumedAt then
        return
    end
    if type(r) == "table" then
        Tracker.FinishRun(now)
    end
    Tracker.StartRun(instID, name, now)
end)

ns.On("INSTANCE_REENTERED", function(instID, name, now)
    local r = ns.db and ns.db.run
    if type(r) == "table" and r.instanceID == instID then
        Tracker.ResumeRun(now)
    else
        Tracker.StartRun(instID, name, now)
    end
end)

ns.On("INSTANCE_EXITED", function(_, _, _, now, isDeadOrGhost)
    if isDeadOrGhost then
        -- Corpse run: keep run paused until player re-enters instead of corrupting PB
        Tracker.PauseRunForCorpse(now)
    else
        Tracker.FinishRun(now)
    end
end)

ns.On("INSTANCES_RESET", function(now)
    if ns.db and type(ns.db.run) == "table" then
        Tracker.FinishRun(now)
    end
end)

ns.On("PRICES_UPDATED", function()
    Tracker.RevalueAllItems()
end)

ns.On("LOGIN_DATA", function()
    ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
        -- Safely sync money & bag baseline once world/containers are populated
        if type(GetMoney) == "function" then
            local ok, m = pcall(GetMoney)
            if ok and ns.PlainNum(m) then lastMoney = m end
        end
        Tracker.RefreshBagSnapshot()
    end)
    ns.RegisterEvent("BAG_UPDATE_DELAYED", function() Tracker.OnBagUpdate() end)
    ns.RegisterEvent("PLAYER_MONEY", function() Tracker.OnMoneyChanged() end)
    ns.RegisterEvent("ITEM_DATA_LOAD_RESULT", function(_, id, ok) Tracker.OnItemDataLoaded(id, ok) end)
    ns.RegisterEvent("PLAYER_EQUIPMENT_CHANGED", function() armGrace(1); Tracker.RefreshBagSnapshot() end)
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function() Tracker.MarkRunActivity() end)
    ns.RegisterEvent("LOOT_OPENED", function() Tracker.MarkRunActivity() end)
    ns.RegisterEvent("ENCOUNTER_END", function() Tracker.MarkRunActivity() end)
    ns.RegisterEvent("PLAYER_LOGOUT", function() Tracker.OnLogout() end)

    -- Noise-filter UI contexts + 1s post-close grace window for delayed BAG_UPDATE_DELAYED frames
    ns.RegisterEvent("MERCHANT_SHOW", function()
        blocked.merchant = true
        lastRepairEstimate = readRepairCost()
        Tracker.RefreshBagSnapshot()
    end)
    ns.RegisterEvent("MERCHANT_CLOSED", function()
        blocked.merchant = false
        lastRepairEstimate = 0
        armGrace(1)
        Tracker.RefreshBagSnapshot()
    end)
    ns.RegisterEvent("MAIL_SHOW", function() blocked.mail = true; Tracker.RefreshBagSnapshot() end)
    ns.RegisterEvent("MAIL_CLOSED", function() blocked.mail = false; armGrace(1); Tracker.RefreshBagSnapshot() end)
    ns.RegisterEvent("TRADE_SHOW", function() blocked.trade = true end)
    ns.RegisterEvent("TRADE_CLOSED", function() blocked.trade = false; armGrace(1); Tracker.RefreshBagSnapshot() end)
    ns.RegisterEvent("BANKFRAME_OPENED", function() blocked.bank = true end)
    ns.RegisterEvent("BANKFRAME_CLOSED", function() blocked.bank = false; armGrace(1); Tracker.RefreshBagSnapshot() end)
    ns.RegisterEvent("GUILDBANKFRAME_OPENED", function() blocked.guildbank = true end)
    ns.RegisterEvent("GUILDBANKFRAME_CLOSED", function() blocked.guildbank = false; armGrace(1); Tracker.RefreshBagSnapshot() end)
    ns.RegisterEvent("AUCTION_HOUSE_SHOW", function() blocked.auction = true end)
    ns.RegisterEvent("AUCTION_HOUSE_CLOSED", function() blocked.auction = false; armGrace(1); Tracker.RefreshBagSnapshot() end)

    if type(hooksecurefunc) == "function" then
        pcall(hooksecurefunc, "Logout", function() pendingLogout = true end)
        pcall(hooksecurefunc, "Quit", function() pendingLogout = true end)
        pcall(hooksecurefunc, "CancelLogout", function() pendingLogout = false end)
    end

    Tracker.OnLogin()
end)
