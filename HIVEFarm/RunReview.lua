-- Recent runs answer a different question from the lifetime average. A single
-- expensive drop shouldn't decide what a normal trip through this dungeon pays.
local _, ns = ...
local Review = {}
ns.RunReview = Review

local floor, max = math.floor, math.max
local tinsert, tremove, tsort, tconcat = table.insert, table.remove, table.sort, table.concat

local recent, recentSession
local cache = setmetatable({}, { __mode = "k" })
local SAMPLE = 5
local EMPTY_SPOT = {}
local rowCache = {}
local whenNow, whenToday, whenYest, whenLocale

local function sortSpots(a, b)
    if a.sec ~= b.sec then return a.sec > b.sec end
    return a.key < b.key
end

local function median(values)
    tsort(values)
    local mid = floor((#values + 1) / 2)
    if #values % 2 == 1 then return values[mid] end
    return floor((values[mid] + values[mid + 1]) / 2 + 0.5)
end

-- Store only the time and two amounts for each of the last five measured
-- trips per dungeon. A different farm must not push them out of the window.
-- A delayed price belongs at the original finish time, not at the front.
function Review.Record(zone, at, copper, confirmed, visit)
    local list = zone.samples
    if not list then list = {}; zone.samples = list end
    local pos = 1
    while list[pos] and list[pos].at > at do pos = pos + 1 end
    if pos > SAMPLE then return end
    tinsert(list, pos, { at = at, copper = copper, confirmed = confirmed, visit = visit })
    if #list > SAMPLE then list[#list] = nil end
    cache[list] = nil
end

-- A roll can finish after the portal. Amend its original sample in place
-- without adding another run or moving it ahead of a more recent trip.
function Review.Amend(zone, run)
    local list = zone.samples
    if not list then return end
    for i = 1, #list do
        local row = list[i]
        if row.visit == run.visit and row.at == run.at then
            row.copper, row.confirmed = run.copper, run.confirmed
            cache[list] = nil
            return
        end
    end
end

-- Only a matching visit can be extended. History may have been cleared,
-- or the player may be returning to a copy from an older addon version.
function Review.Previous(run)
    if not run.visit then return end
    for i, hist in ipairs(ns.db.runHistory) do
        if hist.visit == run.visit and hist.key == run.key and hist.owner == run.owner then return hist, i end
    end
    for _, slot in ipairs(ns.db.lockouts) do
        if slot.visit == run.visit and slot.owner == run.owner then return slot.partial, nil, slot end
    end
end

function Review.Owns(hist, serial)
    return hist and serial and hist.ledger == ns.db.sessionSerial
        and (hist.lootSerial == serial or (hist.serials and hist.serials[serial]))
end

-- A vendor fallback is still open while the same visit and session
-- continue. Store only the unsold portion, never a reference to the bag.
function Review.RememberMissing(hist, key, entry, qty)
    if qty <= 0 or not entry.missingPrice or entry.forcedVendor or not ns.Prices.HasMarketSource() then return end
    local missing = hist.missing or {}
    local part = missing[key] or { count = 0, total = 0, fixed = 0 }
    local value = qty * entry.unitValue
    part.count, part.total = part.count + qty, part.total + value
    if entry.source == "VND" then part.fixed = part.fixed + value end
    missing[key], hist.missing = part, missing
    entry.missingVisit = true
end

function Review.CloseMissing(serial, key, qty)
    if qty and not serial then return end
    local function close(hist)
        local part = hist and hist.missing and hist.missing[key]
        if not part then return end
        if not qty then hist.missing[key] = nil; return end
        if not Review.Owns(hist, serial) then return end
        if qty >= part.count then
            hist.missing[key] = nil
            if not part.quote then ns.RouteValues.Update(hist) end
        else
            if part.quote then
                part.quote = part.quote - floor(part.quote * qty / part.count + 0.5)
                part.safe = part.safe - floor(part.safe * qty / part.count + 0.5)
            end
            part.total = part.total - floor(part.total * qty / part.count + 0.5)
            part.fixed = part.fixed - floor(part.fixed * qty / part.count + 0.5)
            part.count = part.count - qty
        end
        return true
    end
    for _, hist in ipairs(ns.db.runHistory) do if close(hist) then return end end
    for _, slot in ipairs(ns.db.lockouts) do if close(slot.partial) then return end end
end

-- A confirmed disenchant during a return consumes the original drop.
-- Preserve the first exit snapshot until the combined visit replaces it.
function Review.ConsumeGear(run, origin, key)
    if not run or not (run.continuation or run.apart) or not origin or not origin.run then return end
    local prev = Review.Previous(run)
    if not Review.Owns(prev, origin.run) then return end
    if run.apart then
        local gear = run.apart.gear or {}
        gear[#gear + 1], run.apart.gear = { run = origin.run, key = key }, gear
        return
    end
    local inputs = prev.combineValues
    local value = inputs and inputs[key]
    if not value or value.count <= 0 then return end
    local total, fixed = floor(value.total / value.count + 0.5), floor(value.fixed / value.count + 0.5)
    value.count, value.total, value.fixed = value.count - 1, value.total - total, value.fixed - fixed
    if value.count == 0 then inputs[key] = nil end
    run.frozenItemCopper = (run.frozenItemCopper or 0) - total
    run.frozenVendorCopper = (run.frozenVendorCopper or 0) - fixed
    run.hadActivity = true
end

-- While a login question is open, nobody knows whether gear from before the
-- logout belongs to this run. Note what it turned into until then.
function Review.HoldMaterial(run, origin, key, qty)
    if not run or not run.apart or run.corpsePaused or not Review.Owns(Review.Previous(run), origin.run) then return end
    local held = run.apart.materials or {}
    held[key], run.apart.materials = (held[key] or 0) + qty, held
end

function Review.SettleHeld(run, apart)
    for _, piece in ipairs(apart.gear or {}) do Review.ConsumeGear(run, piece, piece.key) end
    for key, qty in pairs(apart.materials or {}) do run.items[key] = (run.items[key] or 0) + qty end
    run.frozenItemCopper = (run.frozenItemCopper or 0) + (apart.total or 0)
    run.frozenVendorCopper = (run.frozenVendorCopper or 0) + (apart.fixed or 0)
    run.liveItems = nil
end

-- New takes the prices with it. Keep only the difference, for either answer.
function Review.FreezeHeld(run, session, now)
    local apart = run.apart
    if not apart or apart.loggedAt then return end
    apart.loggedAt = now
    local total, fixed = 0, 0
    local prev = Review.Previous(run)
    for _, piece in ipairs(apart.gear or {}) do
        local value = prev and prev.combineValues and prev.combineValues[piece.key]
        if value and value.count > 0 then
            total = total - floor(value.total / value.count + 0.5)
            fixed = fixed - floor(value.fixed / value.count + 0.5)
        end
    end
    for key, qty in pairs(apart.materials or {}) do
        local entry = session.items[key]
        if entry and not entry.pendingQualityCheck then
            local safe, est = ns.TrackerState.splitValue(entry, qty)
            total, fixed = total + safe + est, fixed + safe
        end
    end
    apart.gear, apart.materials, apart.total, apart.fixed = nil, nil, total, fixed
end

-- The first half only counts for its session once it is a run of its own.
-- New may have moved that session to the log in the meantime.
function Review.CountHeld(hist, apart)
    if not hist or not hist.uncounted then return end
    hist.uncounted, hist.countedSession = nil, true
    if not apart.loggedAt then
        local s = ns.db.session
        s.runsCompleted = (s.runsCompleted or 0) + 1
        return
    end
    for _, rec in ipairs(ns.db.sessionLog) do
        if rec.at == apart.loggedAt then
            rec.runs, rowCache.valid = (rec.runs or 0) + 1, false
            return
        end
    end
end

-- A run split off at the login joins its first half with time and bosses
-- of its own. A return through the portal starts at zero.
function Review.Resume(run)
    run.continuation = true
    local prev = Review.Previous(run)
    run.measured = prev and prev.measured and run.measured or false
    if not prev then return end
    run.elapsed, run.lastBoss = run.elapsed + prev.duration, run.lastBoss or prev.lastBoss
    run.missedActivity = run.missedActivity or prev.missedActivity
    run.excludedFromStats = run.excludedFromStats or prev.excludedFromStats
    if prev.bosses then
        run.bosses = run.bosses or {}
        for id, name in pairs(prev.bosses) do run.bosses[id] = name end
    end
end

-- Undo just the previous observation before inserting the combined one.
-- An unresolved late roll may still have the original value in the sample.
function Review.Withdraw(prev, index)
    tremove(ns.db.runHistory, index)
    if not prev.measured or prev.excludedFromStats then return end
    local zone = ns.db.lifetime.zones["inst:" .. prev.key]
    if not zone then return end
    zone.runs, zone.runSec = zone.runs - 1, zone.runSec - prev.duration
    if prev.pendingCount > 0 and not prev.countedCopper then return end
    zone.measuredRuns = zone.measuredRuns - 1
    zone.measuredSec = zone.measuredSec - prev.duration
    zone.measuredCopper = zone.measuredCopper - (prev.countedCopper or prev.copper)
    local list = zone.samples
    for i, sample in ipairs(list or {}) do
        if sample.visit == prev.visit then
            tremove(list, i)
            cache[list] = nil
            break
        end
    end
end

-- A denial can arrive after the player has already bounced outside.
-- Only an uneventful return in the short transfer window needs a snapshot.
function Review.QuietExit(run, prior)
    local zone = ns.db.lifetime.zones["inst:" .. run.key]
    return {
        prior = prior, door = run.returnedAt, routes = ns.CopyValue(ns.db.bestRuns[run.key]),
        book = zone and ns.CopyValue(zone.routeBook),
        tail = prior.partial and zone and zone.samples and zone.samples[SAMPLE],
    }
end

function Review.RestoreTime(exit, session)
    local hist, prior = exit.hist, exit.prior
    local current, index = Review.Previous(hist)
    if current ~= hist then return end
    if index then
        ns.Routes.RestoreTime(hist, prior, exit)
        if prior.partial then
            Review.Withdraw(hist, index)
            if exit.evicted then
                ns.MineHistory.Restore(exit.evicted, exit.archived)
                tinsert(ns.db.runHistory, exit.evicted)
            end
            local zone = ns.db.lifetime.zones["inst:" .. hist.key]
            if exit.tail and zone and zone.samples and #zone.samples == SAMPLE - 1 then
                zone.samples[SAMPLE] = exit.tail
            end
            local _, _, slot = Review.Previous(hist)
            if slot then slot.partial = hist end
            if hist.countedSession then session.runsCompleted = max(0, session.runsCompleted - 1) end
            hist.partial, hist.countedSession = true, nil
        elseif hist.measured and not hist.excludedFromStats then
            local zone = ns.db.lifetime.zones["inst:" .. hist.key]
            local extra = hist.duration - prior.duration
            zone.runSec = zone.runSec - extra
            if hist.pendingCount == 0 or hist.countedCopper then zone.measuredSec = zone.measuredSec - extra end
            for _, sample in ipairs(zone.samples or {}) do
                if sample.visit == hist.visit then sample.at = prior.at end
            end
        end
    end
    hist.duration, hist.at, hist.pb, hist.delta = prior.duration, prior.at, prior.pb, prior.delta
    hist.isNewPB, hist.kept = prior.isNewPB, prior.kept
    local zone = ns.db.lifetime.zones["inst:" .. hist.key]
    if zone and not hist.excludedFromStats then
        zone.routeBook, hist.valueRoute = exit.book, prior.valueRoute
        if not hist.partial then ns.RouteValues.Update(hist) end
    end
end

function Review.MergeLoot(prev, run, values)
    if prev.pendingItems then
        run.pendingItems = run.pendingItems or {}
        for _, item in ipairs(prev.pendingItems) do run.pendingItems[#run.pendingItems + 1] = item end
    end
    if prev.combineValues and prev.ledger == ns.db.sessionSerial then
        values = values or {}
        for key, part in pairs(prev.combineValues) do
            local v = values[key]
            if v then
                v.count, v.total, v.fixed = v.count + part.count, v.total + part.total, v.fixed + part.fixed
            else
                values[key] = part
            end
        end
    end
    return values
end

local function samplesFor(key)
    local lt = ns.db and ns.db.lifetime
    local zone = key and lt and lt.zones and lt.zones["inst:" .. key]
    return zone and zone.samples
end

-- Only sort on demand in the stats window or a tooltip, never on a HUD tick.
function Review.Typical(key)
    local list = samplesFor(key)
    if not list or #list == 0 then return end
    if cache[list] then return cache[list] end
    local row = { n = #list }
    if row.n >= 3 then
        local values, safe = {}, {}
        for i, sample in ipairs(list) do
            values[i], safe[i] = sample.copper, sample.confirmed
        end
        row.typical, row.confirmed = median(values), median(safe)
        row.low, row.high = values[1], values[row.n]
    end
    cache[list] = row
    return row
end

function Review.MeasuredAmount(run, safeOnly)
    if safeOnly then return ns.FormatGold(run.confirmed, true) end
    local mark = run.confirmed and (run.copper or 0) > run.confirmed and "*" or ""
    return ns.FormatGold(run.copper or 0, true) .. mark
end

function Review.Amount(run)
    if (run.pendingCount or 0) > 0 then return ns.L.PRICE_PENDING end
    if not run.measured and (run.copper or 0) == 0 then return "–" end
    return Review.MeasuredAmount(run)
end

function Review.AddTypical(tip, key, showValues)
    local row = Review.Typical(key)
    if not row then return end
    local L, UI, C = ns.L, ns.UI, ns.UI.COLOR
    if row.typical then
        local mark = row.typical > row.confirmed and "*" or ""
        UI.TipRow(tip, L.RUN_MEDIAN:format(row.n), ns.FormatGold(row.typical, true) .. mark, C.text2, C.gold)
        if row.confirmed ~= row.typical then
            UI.TipRow(tip, L.RUN_MEDIAN_SAFE, ns.FormatGold(row.confirmed, true), C.text2, C.okText)
        end
        UI.TipRow(tip, L.RUN_RANGE, ns.FormatGold(row.low, true) .. " – " .. ns.FormatGold(row.high, true), C.text3, C.text2)
        if showValues then
            -- Only build the list when hovering a dungeon in Stats. Median
            -- sorts a copy, so these still follow the original finish times.
            local list, values = samplesFor(key), {}
            for i = 1, row.n do values[i] = Review.MeasuredAmount(list[i]) end
            tip:AddLine(L.RUN_NEWEST_FIRST .. "  " .. tconcat(values, " · "), C.text2[1], C.text2[2], C.text2[3], true)
        end
    else
        UI.TipRow(tip, L.RUN_TYPICAL, L.RUN_SAMPLE:format(row.n), C.text2, C.text3)
    end
end

function Review.AddValue(tip, run)
    local L, UI, C = ns.L, ns.UI, ns.UI.COLOR
    UI.TipRow(tip, L.RUN_TIP_VALUE, Review.Amount(run), C.text2, UI.MoneyColor(run.copper, true))
    if run.confirmed and (run.copper or 0) > run.confirmed then
        UI.TipRow(tip, L.STATS_CONFIRMED, ns.FormatGold(run.confirmed, true), C.text2, C.okText)
        UI.TipRow(tip, L.STATS_AH_EST, ns.FormatGold(run.copper - run.confirmed, true), C.text2, C.goldCoin)
    end
    if run.measured == nil and (run.copper or 0) > 0 and not run.confirmed then
        tip:AddLine(L.RUN_LEGACY, C.text3[1], C.text3[2], C.text3[3], true)
    elseif run.measured == false then
        tip:AddLine(L.RUN_PARTIAL, C.text3[1], C.text3[2], C.text3[3], true)
    end
end

-- Where a session was spent, longest stay first. The live spot has not been
-- added to the finished intervals yet.
function Review.Spots(s, now)
    local spots = {}
    local names = s.zoneNames
    local activeKey = (s.running and s.activeZoneKey and ns.PlainNum(s.activeZoneSince)) and s.activeZoneKey or nil
    local activeDt = activeKey and max(0, now - s.activeZoneSince) or 0
    local seenActive = false
    local ze = s.zoneElapsed
    if ze then
        for key, sec in pairs(ze) do
            if key == activeKey then
                seenActive = true
                sec = ns.PlainNum(sec) and (sec + activeDt) or activeDt
            end
            local meta = names and names[key]
            if meta and ns.PlainNum(sec) and sec > 0 then
                spots[#spots + 1] = { key = key, name = meta.name, isInstance = meta.isInstance, sec = sec }
            end
        end
    end
    if activeKey and not seenActive and activeDt > 0 then
        local meta = names and names[activeKey]
        if meta then
            spots[#spots + 1] = { key = activeKey, name = meta.name, isInstance = meta.isInstance, sec = activeDt }
        end
    end
    tsort(spots, sortSpots)
    return spots
end

-- Lifetime stats only keep the sum. This remembers what each session paid
-- after New, with the prices that applied when it ended.
local LOG_MAX, LOG_SPOTS = 30, 3
-- Inspect only on New or an explicit share. Missing metadata and a
-- vendor fallback while waiting for an auction price are distinct.
function Review.OpenPrices(s, stats)
    local pending = stats.pendingCount or 0
    local market
    for _, entry in pairs(s.items) do
        if entry.missingPrice and not entry.forcedVendor and not entry.pendingQualityCheck then
            if not market then market = ns.Prices.HasMarketSource() end
            if not market then break end
            pending = pending + max(0, entry.count - (entry.soldCount or 0))
        end
    end
    return pending
end

function Review.LogSession(s, stats, now)
    local pending = Review.OpenPrices(s, stats)
    if stats.elapsed < 60 and stats.gross <= 0 and pending == 0 and stats.deductedCosts == 0 then return end
    local spots = Review.Spots(s, now)
    for i = #spots, LOG_SPOTS + 1, -1 do spots[i] = nil end
    local _, char = ns.CharKey()
    local log = ns.db.sessionLog
    tinsert(log, 1, {
        effective = ns.RouteValues.EffectiveTime(s, stats.elapsed, now),
        at = now, elapsed = stats.elapsed, copper = stats.gross, confirmed = stats.confirmed,
        received = stats.receivedCopper, repair = stats.repairCopper, consumables = stats.consumableCopper,
        pending = pending, runs = stats.runsCompleted, char = char, spots = spots,
    })
    log[LOG_MAX + 1] = nil
    rowCache.valid = false
end

-- The same columns as a farming spot, so both lists share their rows. Costs
-- follow the current settings, like every other total in the window.
function Review.SessionRow(rec)
    local prices, spot = ns.db.prices, (rec.spots and rec.spots[1]) or EMPTY_SPOT
    local repair, consumables = rec.repair or 0, rec.consumables or 0
    local costs = (prices.deductRepairs and repair or 0) + (prices.deductConsumables and consumables or 0)
    local seconds = rec.elapsed
    local total = rec.copper - costs
    return {
        log = rec, key = spot.key or "", name = spot.name or ns.L.SESSION_LABEL, isInstance = spot.isInstance,
        runs = rec.runs or 0, elapsed = rec.elapsed, total = total,
        repairCopper = repair, consumableCopper = consumables,
        confirmed = rec.confirmed, ahEstCopper = max(0, rec.copper - rec.confirmed),
        effectiveGph = ns.PlainNum(rec.effective) and rec.effective >= seconds and seconds >= 60
            and (rec.pending or 0) == 0 and floor(total * 3600 / rec.effective + 0.5) or nil,
        gph = seconds >= 60 and floor(total * 3600 / seconds + 0.5) or 0,
        safeGph = seconds >= 60 and floor((rec.confirmed - costs) * 3600 / seconds + 0.5) or 0,
    }
end

function Review.SessionRows()
    local log = ns.db.sessionLog
    local prices = ns.db.prices
    local n = #log
    local first, last = log[1], log[n]
    local rep = prices.deductRepairs == true
    local cons = prices.deductConsumables == true
    if rowCache.valid and rowCache.log == log and rowCache.n == n
        and rowCache.first == first and rowCache.last == last
        and rowCache.rep == rep and rowCache.cons == cons and rowCache.L == ns.L then
        return rowCache.rows
    end
    local rows = {}
    for i = 1, n do rows[i] = Review.SessionRow(log[i]) end
    rowCache.valid = true
    rowCache.log, rowCache.n, rowCache.first, rowCache.last = log, n, first, last
    rowCache.rep, rowCache.cons, rowCache.L, rowCache.rows = rep, cons, ns.L, rows
    return rows
end

function Review.RemoveSession(rec)
    local log = ns.db.sessionLog
    for i = 1, #log do
        if log[i] == rec then
            tremove(log, i)
            rowCache.valid = false
            ns.Emit("TRACKER_UPDATED")
            return
        end
    end
end

function Review.ClearSessions()
    ns.db.sessionLog = {}
    rowCache.valid = false
    ns.Emit("TRACKER_UPDATED")
end

function Review.When(at)
    local L = ns.L
    if type(date) ~= "function" then return "" end
    local now = ns.Now()
    if now ~= whenNow or L ~= whenLocale then
        whenNow, whenLocale = now, L
        whenToday = date("%Y%m%d", now)
        whenYest = date("%Y%m%d", now - 86400)
    end
    local atDay = date("%Y%m%d", at)
    local label = (atDay == whenToday and L.DAY_TODAY) or (atDay == whenYest and L.DAY_YESTERDAY)
        or date(L.DAY_FMT, at)
    return label .. " " .. date("%H:%M", at)
end

function Review.Latest(now)
    if recent and recentSession == ns.db.session and ns.db.runHistory[1] == recent
        and not ns.db.run and (now or ns.Now()) < recent.at + 60 then return recent end
end

local function dismiss()
    recent, recentSession = nil, nil
end

ns.On("SESSION_RELEASED", dismiss)
ns.On("INSTANCE_ENTERED", dismiss)
ns.On("INSTANCE_REENTERED", dismiss)
ns.On("RUN_FINISHED", function(run)
    dismiss()
    if not run.measured or not ns.Lockouts.HasUnresetInstance() then return end
    recent, recentSession = run, ns.db.session
    if C_Timer and C_Timer.After then
        C_Timer.After(60, function()
            if recent ~= run then return end
            dismiss()
            if ns.db.hud.shown then ns.HUD.Refresh() end
        end)
    end
end)
