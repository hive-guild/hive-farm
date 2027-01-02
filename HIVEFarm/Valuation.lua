-- Price resolution for live and archived drops.
local _, ns = ...
local Tracker, state = ns.Tracker, ns.TrackerState

local itemsTimerArmed, itemsBurstActive = false, false
local pendingItemsEmit, pendingItemsSession, pendingItemsOnlyMaterials = false, nil, nil

local function flushItemsChanged()
    itemsTimerArmed, itemsBurstActive = false, false
    local emit, sess, onlyMats = pendingItemsEmit, pendingItemsSession, pendingItemsOnlyMaterials
    pendingItemsEmit, pendingItemsSession, pendingItemsOnlyMaterials = false, nil, nil
    if emit and sess and sess == (ns.db and ns.db.session) then
        ns.Emit("SESSION_ITEMS_CHANGED", onlyMats and "materials" or nil)
    end
end

ns.On("SESSION_RELEASED", function()
    itemsBurstActive = false
    pendingItemsEmit, pendingItemsSession, pendingItemsOnlyMaterials = false, nil, nil
end)

local function emitSessionItemsChanged(s, reason, refresh, itemID)
    local canDefer = refresh and C_Timer and type(C_Timer.After) == "function"
    if not canDefer then
        pendingItemsEmit, pendingItemsSession, pendingItemsOnlyMaterials = false, nil, nil
        ns.Emit("SESSION_ITEMS_CHANGED", reason)
        return
    end
    local approved = itemID and ns.LootIdentity and ns.LootIdentity.HasApprovedID
        and ns.LootIdentity.HasApprovedID(itemID)
    if approved and not itemsBurstActive and reason ~= "materials" then
        itemsBurstActive = true
        pendingItemsEmit, pendingItemsSession, pendingItemsOnlyMaterials = false, nil, nil
        if not itemsTimerArmed then
            itemsTimerArmed = true
            C_Timer.After(0, flushItemsChanged)
        end
        ns.Emit("SESSION_ITEMS_CHANGED", reason)
        return
    end
    if not pendingItemsEmit then
        pendingItemsEmit = true
        pendingItemsSession = s
        pendingItemsOnlyMaterials = (reason == "materials")
    else
        pendingItemsSession = s
        if reason ~= "materials" then pendingItemsOnlyMaterials = false end
    end
    if not itemsTimerArmed then
        itemsTimerArmed = true
        C_Timer.After(0, flushItemsChanged)
    end
end

function state.maybeEmitBigDrop(name, quality, icon, qty, dropValue, source)
    if not ns.db or not ns.db.hud or not ns.db.hud.dropAlert then return end
    local minCopper = (tonumber(ns.db.hud.dropAlertGold) or 20) * 10000
    if ns.PlainNum(dropValue) and dropValue >= minCopper then
        ns.Emit("BIG_DROP", {
            name = name or "Item",
            quality = quality or 1,
            icon = icon or 134400,
            qty = qty or 1,
            totalValue = dropValue,
            source = source or "VND",
        })
    end
end

function state.addMeasuredRun(z, duration, copper, confirmed, at, visit)
    ns.RunReview.Record(z, at, copper, confirmed, visit)
    z.measuredRuns = (z.measuredRuns or 0) + 1
    z.measuredSec = (z.measuredSec or 0) + duration
    z.measuredCopper = (z.measuredCopper or 0) + copper
end

-- A finished run is a price snapshot. A roll initiated inside it is still
-- part of that snapshot even when the outcome arrives after the portal.
-- Never add another duration, run or sample for that late piece.
function state.commitRunValue(run)
    ns.RouteValues.Update(run)
    if run.partial or not run.measured or run.excludedFromStats or run.pendingCount > 0 then return end
    local z = ns.db.lifetime.zones["inst:" .. run.key]
    if not z then return end
    if run.countedCopper then
        z.measuredCopper = z.measuredCopper + run.copper - run.countedCopper
        ns.RunReview.Amend(z, run)
        run.countedCopper = nil
    else
        state.addMeasuredRun(z, run.duration, run.copper, run.confirmed, run.at, run.visit)
    end
end

-- Only settle previously missing prices, once. A later market change
-- cannot rewrite the first leg of a visit, even after another return.
local function settle(prev, key)
    if not prev or not prev.missing
        or (key and not prev.missing[key]) then return end
    local changed
    for k, part in pairs(prev.missing) do
        local entry = prev.ledger == ns.db.sessionSerial and ns.db.session.items[k]
        if (not key or k == key) and (part.quote or (entry and not entry.missingPrice and not entry.pendingQualityCheck)) then
            local fixed, est
            if part.quote then
                fixed, est = part.safe, part.quote - part.safe
            else
                fixed, est = state.splitValue(entry, part.count)
            end
            local delta, safe = fixed + est - part.total, fixed - part.fixed
            if not changed and prev.pendingCount == 0 then prev.countedCopper = prev.copper end
            prev.copper, prev.confirmed = prev.copper + delta, prev.confirmed + safe
            local gear = prev.combineValues and prev.combineValues[k]
            if gear then gear.total, gear.fixed = gear.total + delta, gear.fixed + safe end
            prev.missing[k], changed = nil, true
        end
    end
    if changed then state.commitRunValue(prev) end
end

function state.settleVisit(run, key)
    if run and run.continuation then settle(ns.RunReview.Previous(run), key) end
    -- Preserve the exit receipt. A first quote after leaving can complete
    -- the comparison without repricing a finished run in Recent.
    for _, hist in ipairs(ns.db.runHistory) do
        if hist.routeMeasured and hist.ledger == ns.db.sessionSerial and hist.missing then
            local changed
            for k, part in pairs(hist.missing) do
                local entry = ns.db.session.items[k]
                if (not key or k == key) and not part.quote and entry and not entry.missingPrice
                    and not entry.pendingQualityCheck then
                    local fixed, est = state.splitValue(entry, part.count)
                    part.quote, part.safe, changed = fixed + est, fixed, true
                end
            end
            if changed then ns.RouteValues.Update(hist) end
        end
    end
end

function state.addLateRoll(run, entry, qty)
    if run.pendingCount == 0 then run.countedCopper = run.copper end
    if entry.pendingQualityCheck then
        run.pendingCount = run.pendingCount + qty
        state.deferPrice(run, entry, qty)
    else
        local fixed, est = state.splitValue(entry, qty)
        ns.RunReview.RememberMissing(run, entry.key, entry, qty)
        run.copper, run.confirmed = run.copper + fixed + est, run.confirmed + fixed
        state.commitRunValue(run)
    end
end

-- A pending drop may still belong to the live session, a finished run and/or
-- committed lifetime totals. Each snapshot receives its own value exactly once.
local function resolveDeferred(dst, itemID)
    local pending = type(dst) == "table" and dst.pendingItems
    if not pending then return false end
    local resolved = false
    local refresh = itemID ~= nil
    for i = #pending, 1, -1 do
        local p = pending[i]
        if not itemID or p.id == itemID then
            local unit, source, _, _, _, meta, quote = ns.Prices.Evaluate(p.link, p.id, refresh, nil, p.canDisenchant, p.ambiguousVariant)
            if meta then
                resolved = true
                if p.forcedVendor then unit, source = meta.sellPrice, "VND" end
                local included = state.meetsQualityFilter(p.id, meta.quality, p.minQuality)
                local value = included and unit * p.count or 0
                local vendor = source == "VND" and value or 0
                if dst.zones then
                    local field = source == "VND" and "vendorCopper" or "ahEstCopper"
                    dst[field] = (dst[field] or 0) + value
                    local z = dst.zones[p.zoneKey]
                    if z then z[field] = (z[field] or 0) + value end
                elseif dst.duration then
                    if included and not p.forcedVendor then
                        local entry = ns.db.session.items[p.key]
                        if entry and dst.ledger == ns.db.sessionSerial then
                            ns.RunReview.RememberMissing(dst, p.key, entry, p.count)
                        elseif quote and quote.retryAt and quote.priceRule ~= "vendor" and ns.Prices.HasMarketSource() then
                            dst.routeMeasured = nil
                        end
                    end
                    dst.copper = dst.copper + value
                    dst.confirmed = dst.confirmed + vendor
                    if (state.combineInputs[p.id] or state.needsLooter(meta, p.link, p.id)) and p.key and value > 0 then
                        dst.combineValues = dst.combineValues or {}
                        local rec = dst.combineValues[p.key]
                        if rec then
                            rec.count = rec.count + p.count
                            rec.total = rec.total + value
                            rec.fixed = rec.fixed + vendor
                        else
                            dst.combineValues[p.key] = { count = p.count, total = value, fixed = vendor }
                        end
                    end
                else
                    if included and not p.forcedVendor and quote and quote.retryAt and quote.priceRule ~= "vendor"
                        and ns.Prices.HasMarketSource() then dst.routeMeasured = nil end
                    dst.frozenItemCopper = dst.frozenItemCopper + value
                    dst.frozenVendorCopper = dst.frozenVendorCopper + vendor
                end
                dst.pendingCount = dst.pendingCount - p.count
                table.remove(pending, i)
            elseif p.id then
                state.pendingSnapshotLoads[p.id] = true
            end
        end
    end
    if #pending == 0 then
        dst.pendingItems = nil
        if dst.duration then state.commitRunValue(dst) end
    end
    return resolved
end

function state.resolveSnapshots(itemID)
    local changed = resolveDeferred(ns.db.lifetime, itemID)
    if resolveDeferred(ns.db.run, itemID) then changed = true end
    if ns.db.parkedRuns then
        for _, r in pairs(ns.db.parkedRuns) do
            if resolveDeferred(r, itemID) then changed = true end
        end
    end
    for _, slot in ipairs(ns.db.lockouts) do
        if resolveDeferred(slot.partial, itemID) then changed = true end
    end
    local hist = ns.db.runHistory
    for i = 1, #hist do
        if resolveDeferred(hist[i], itemID) then changed = true end
    end
    return changed
end

-- A left click changes the displayed estimate only. Keep the automatic
-- decision current for a later session reset on a different character.
function state.sessionPrice(entry, link, id, scan, canDE, refresh)
    local value, source, _, stale, rate, meta, quote =
        ns.Prices.Evaluate(link, id, refresh == true, scan, canDE, entry and entry.ambiguousVariant)
    if entry and entry.forcedVendor and meta and not (quote and quote.priceRule) then
        entry.autoVendor = ns.Prices.PrefersVendor(source, stale, meta)
        return meta.sellPrice or 0, "VND", false, nil, meta, quote
    end
    return value, source, stale, rate, meta, quote
end

function Tracker.RevalueAllItems(pendingOnly, itemID)
    local s = state.ensureSession()
    local looter = s.looters and s.looters[ns.CharKey()]
    local minQ = (ns.db and ns.db.prices and ns.db.prices.minQuality) or 0
    local toRemove
    local changed = not pendingOnly
    local scan = not pendingOnly and {} or nil
    local refresh = (pendingOnly and itemID ~= nil) and true or false
    local materialsOnly = refresh
    local canInc = pendingOnly
        and type(s.vendorCopper) == "number" and type(s.ahEstCopper) == "number"
        and type(s.pendingCount) == "number" and type(s.valuedSalesCopper) == "number"
        and type(s.demonicRuneCount) == "number" and type(s.demonicRuneCopper) == "number"
    local changedKey, changedKeys
    local entries = refresh and state.waitingRows(itemID) or s.items
    for key, entry in pairs(entries) do
        local waiting = entry.pendingQualityCheck or entry.pendingDropAlertQty or entry.pendingRevalue
        -- Filtered drops stay out of the totals but still need evidence
        -- of earlier prices before the merchant can review them.
        if (not pendingOnly or waiting) and s.items[key] == entry and ns.LootIdentity.LootedCount(entry) > 0 then
            local oldFixed, oldEst, oldRecv, oldPending, oldRC, oldRV = 0, 0, 0, 0, 0, 0
            if canInc then
                if entry.pendingQualityCheck then
                    oldPending = entry.count or 0
                else
                    oldFixed, oldEst, oldRecv = state.splitValue(entry, entry.count or 0, entry.soldCount, entry.soldCopper)
                    oldRC, oldRV = state.demonicRunePart(entry, oldEst)
                end
            end
            if looter and entry.looter == looter then entry.canDisenchant = ns.Disenchant.IsEnchanter() end
            local unitVal, src, stale, saleRate, meta, quote =
                state.sessionPrice(entry, entry.link, entry.id, scan, entry.canDisenchant, refresh)
            state.rememberPriceData(s, entry, meta)
            if meta then
                changed = true
                if meta.classID ~= 7 then materialsOnly = false end
                if quote and quote.priceRule and entry.forcedVendor then
                    entry.forcedVendor, entry.autoVendor = nil, nil
                end
                entry.name, entry.quality, entry.icon = meta.name, meta.quality, meta.icon
                entry.unitValue, entry.source, entry.stale, entry.saleRate = unitVal, src, stale, saleRate
                if quote then ns.Prices.RememberQuotes(entry, quote) end
                if entry.pendingQualityCheck and not state.meetsQualityFilter(entry.id, meta.quality, minQ) then
                    if not toRemove then toRemove = {} end
                    toRemove[key] = entry
                else
                    if entry.pendingQualityCheck or entry.pendingDropAlertQty then state.forgetPrice(entry) end
                    entry.pendingQualityCheck = nil
                    if canInc then
                        local newFixed, newEst, newRecv = state.splitValue(entry, entry.count or 0, entry.soldCount, entry.soldCopper)
                        local newRC, newRV = state.demonicRunePart(entry, newEst)
                        entry.totalValue = newFixed + newEst
                        state.rowChanged(entry)
                        s.vendorCopper = s.vendorCopper + (newFixed - oldFixed)
                        s.ahEstCopper = s.ahEstCopper + (newEst - oldEst)
                        s.valuedSalesCopper = s.valuedSalesCopper + (newRecv - oldRecv)
                        s.itemCopper = s.vendorCopper + s.ahEstCopper
                        s.pendingCount = s.pendingCount - oldPending
                        s.demonicRuneCount = s.demonicRuneCount + (newRC - oldRC)
                        s.demonicRuneCopper = s.demonicRuneCopper + (newRV - oldRV)
                        if not changedKey then
                            changedKey = key
                        else
                            if not changedKeys then changedKeys = { [changedKey] = true } end
                            changedKeys[key] = true
                        end
                    end
                    if entry.pendingDropAlertQty then
                        local q = entry.pendingDropAlertQty
                        entry.pendingDropAlertQty = nil
                        if not entry.forcedVendor and ns.Prices.EntryRuleFields(entry) ~= "vendor" then
                            state.maybeEmitBigDrop(entry.name, entry.quality, entry.icon, q, unitVal * q, src)
                        end
                    end
                end
            end
        end
    end
    if toRemove then
        for key, entry in pairs(toRemove) do
            -- Pending rows have no booked value yet, only a count.
            if canInc then s.pendingCount = s.pendingCount - entry.count end
            state.detachRow(s, key, true)
            if canInc then state.rowChanged(entry) end
        end
        state.pruneRecent(s.recent, toRemove)
    end
    if changed then
        state.settleVisit(ns.db.run)
        for i = 1, #s.recent do
            local r = s.recent[i]
            if not canInc or r.key == changedKey or (changedKeys and changedKeys[r.key]) then
                local entry = s.items[r.key]
                if entry then
                    r.name, r.quality, r.icon = entry.name, entry.quality, entry.icon
                    state.updateRecentPrice(r, entry)
                end
            end
        end
        if canInc then
            if ns.db.run then ns.db.run.liveItems = nil end
            if ns.db.parkedRuns then
                for _, run in pairs(ns.db.parkedRuns) do run.liveItems = nil end
            end
        else
            state.recomputeItemTotal(s)
            state.clearLists()
        end
    end
    local snapChanged = state.resolveSnapshots(itemID)
    if changed or snapChanged then
        if pendingOnly or toRemove then
            -- Trade goods cannot be disenchanted. Only their advisory
            -- scan can wait for the other item events in this frame.
            local reason = materialsOnly and changed and not toRemove and "materials" or nil
            emitSessionItemsChanged(s, reason, refresh, itemID)
        end
        -- A single item event can be one of many prices arriving together.
        -- Full revaluations from an explicit change still paint immediately.
        state.emitTrackerUpdated(refresh and "itemData" or nil)
    end
end

-- Pull a freshly refreshed quote (for example from a live DE scan) into the
-- active session row without re-triggering SESSION_ITEMS_CHANGED.
function Tracker.SyncEntryPrice(key, scan)
    local s = ns.db and ns.db.session
    local entry = type(s) == "table" and type(s.items) == "table" and s.items[key]
    if not entry or entry.pendingQualityCheck or ns.LootIdentity.LootedCount(entry) <= 0 then return false end
    local looter = s.looters and s.looters[ns.CharKey()]
    if looter and entry.looter == looter then entry.canDisenchant = ns.Disenchant.IsEnchanter() end
    local unitVal, src, stale, saleRate, meta, quote =
        state.sessionPrice(entry, entry.link, entry.id, scan, entry.canDisenchant, false)
    if not meta then return false end
    local nextMissing = quote and quote.retryAt and quote.priceRule ~= "vendor" or nil
    if entry.unitValue == unitVal and entry.source == src and entry.stale == stale
        and entry.saleRate == saleRate and entry.missingPrice == nextMissing then
        return false
    end
    local canInc = type(s.vendorCopper) == "number" and type(s.ahEstCopper) == "number"
        and type(s.pendingCount) == "number" and type(s.valuedSalesCopper) == "number"
        and type(s.demonicRuneCount) == "number" and type(s.demonicRuneCopper) == "number"
    local oldFixed, oldEst, oldRecv, oldRC, oldRV = 0, 0, 0, 0, 0
    if canInc then
        oldFixed, oldEst, oldRecv = state.splitValue(entry, entry.count or 0, entry.soldCount, entry.soldCopper)
        oldRC, oldRV = state.demonicRunePart(entry, oldEst)
    end
    state.rememberPriceData(s, entry, meta)
    if quote and quote.priceRule and entry.forcedVendor then
        entry.forcedVendor, entry.autoVendor = nil, nil
    end
    entry.name, entry.quality, entry.icon = meta.name, meta.quality, meta.icon
    entry.unitValue, entry.source, entry.stale, entry.saleRate = unitVal, src, stale, saleRate
    if quote then ns.Prices.RememberQuotes(entry, quote) end
    if canInc then
        local newFixed, newEst, newRecv = state.splitValue(entry, entry.count or 0, entry.soldCount, entry.soldCopper)
        local newRC, newRV = state.demonicRunePart(entry, newEst)
        entry.totalValue = newFixed + newEst
        state.rowChanged(entry)
        s.vendorCopper = s.vendorCopper + (newFixed - oldFixed)
        s.ahEstCopper = s.ahEstCopper + (newEst - oldEst)
        s.valuedSalesCopper = s.valuedSalesCopper + (newRecv - oldRecv)
        s.itemCopper = s.vendorCopper + s.ahEstCopper
        s.demonicRuneCount = s.demonicRuneCount + (newRC - oldRC)
        s.demonicRuneCopper = s.demonicRuneCopper + (newRV - oldRV)
        if ns.db.run then ns.db.run.liveItems = nil end
        if ns.db.parkedRuns then
            for _, run in pairs(ns.db.parkedRuns) do run.liveItems = nil end
        end
    else
        state.recomputeItemTotal(s)
        state.clearLists()
    end
    state.settleVisit(ns.db.run)
    for i = 1, #s.recent do
        local r = s.recent[i]
        if r.key == key then
            r.name, r.quality, r.icon = entry.name, entry.quality, entry.icon
            state.updateRecentPrice(r, entry)
        end
    end
    state.emitTrackerUpdated("itemData")
    return true
end
