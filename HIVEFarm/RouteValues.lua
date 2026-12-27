-- Only new, measured visits have a value record. Keep it with the spot:
-- deleting a spot clears its loot, excluding a time never does.
local _, ns = ...
local Values = {}
ns.RouteValues = Values
local floor, max = math.floor, math.max
local LIMIT, MAX_ROUTES = 5, 40

local function zoneFor(key)
    return ns.db.lifetime.zones["inst:" .. key]
end

local function newer(a, b)
    if a.at ~= b.at then return a.at > b.at end
    return a.visit > b.visit
end

-- Routes.Record can confirm earlier runs at the same time as this one.
-- Unassigned values live only as long as their matching time samples.
function Values.Assign(key)
    local zone, rec = zoneFor(key), ns.db.bestRuns[key]
    local book = zone and zone.routeBook
    if not book then return end
    local samples = {}
    for _, s in ipairs(rec and rec.runs or {}) do
        if s.visit then samples[s.visit] = s end
    end
    table.sort(book, newer)
    local counts, routes, n = {}, 0, 0
    for _, v in ipairs(book) do
        local s = samples[v.visit]
        if s and s.at == v.at and s.sec == v.sec then v.route = s.route or v.route end
        local sig = v.route
        local keep = s and not sig
        if sig then
            if not counts[sig] and routes < MAX_ROUTES then
                counts[sig], routes = 0, routes + 1
            end
            if counts[sig] and counts[sig] < LIMIT then
                keep = true
                counts[sig] = counts[sig] + 1
            end
        end
        if keep then n = n + 1; book[n] = v end
    end
    for i = #book, n + 1, -1 do book[i] = nil end
end

-- Replace by visit, including when a second leg invalidates the first.
-- A pending roll never evicts a fully priced run.
function Values.Update(h)
    if not h.visit or h.excludedFromStats or h.partial then return end
    local z = zoneFor(h.key)
    if not z then return end
    local book = z.routeBook
    for i, v in ipairs(book or {}) do
        if v.visit == h.visit then
            if v.at == h.at and v.sec == h.duration then h.valueRoute = h.valueRoute or v.route end
            table.remove(book, i)
            break
        end
    end
    local total, safe = h.copper, h.confirmed
    for _, part in pairs(h.missing or {}) do
        if not part.quote then Values.Assign(h.key); return end
        total, safe = total + part.quote - part.total, safe + part.safe - part.fixed
    end
    if h.routeMeasured and h.measured and not h.missedActivity and h.duration >= 30
        and h.pendingCount == 0 and not h.openRolls
        and total >= safe and safe >= 0 then
        book = book or {}
        z.routeBook = book
        book[#book + 1] = { visit = h.visit, at = h.at, sec = h.duration,
            copper = total, confirmed = safe, route = h.valueRoute }
    end
    Values.Assign(h.key)
end

-- Wait through the same chat grace period as the loot tracker. A lost
-- roll settles at timeout. A win without a loot receipt stays uncertain.
function Values.Received(roll)
    local h = roll.finished
    if not h or not h.openRolls then return end
    h.openRolls = h.openRolls > 1 and h.openRolls - 1 or nil
    roll.finished = nil
end

function Values.Expire(roll)
    local hist = roll.finished
    if not hist or roll.won then return end
    if hist.ledger ~= ns.db.sessionSerial then return end
    Values.Received(roll)
    if ns.RunReview.Previous(hist) == hist then
        Values.Update(hist)
        ns.TrackerState.emitTrackerUpdated()
    end
end

function Values.Schedule(roll)
    local hist = roll.finished
    if not hist or roll.won then return end
    local function settle()
        if roll.finished ~= hist or roll.won then return end
        local left = roll.expires - ns.Now()
        if left >= 0 then C_Timer.After(left + 1, settle); return end
        Values.Expire(roll)
    end
    C_Timer.After(max(1, roll.expires - ns.Now() + 1), settle)
end

function Values.Watch(roll, hist)
    roll.finished = hist
    hist.openRolls = (hist.openRolls or 0) + 1
    Values.Schedule(roll)
end

local function median(t)
    table.sort(t)
    local i = floor((#t + 1) / 2)
    return floor((t[i] + t[#t + 1 - i]) / 2 + 0.5)
end

local function summarize(row, safeOnly)
    if row.n < 3 then return end
    local sec, gold, safe, est, active, cap = {}, {}, {}, {}, {}, {}
    for i, v in ipairs(row.samples) do
        local amount = safeOnly and v.confirmed or v.copper
        sec[i], gold[i] = v.sec, amount
        active[i] = 3600 * amount / v.sec
        cap[i] = 3600 * amount / max(v.sec, 720)
        if not safeOnly then
            safe[i], est[i] = v.confirmed, v.copper - v.confirmed
            if est[i] > 0 then row.star = "*" end
        end
    end
    row.sec, row.copper = median(sec), median(gold)
    if safeOnly then row.safe, row.est = row.copper, 0
    else row.safe, row.est = median(safe), median(est) end
    row.active, row.cap = median(active), median(cap)
end

local function order(a, b)
    if a.bosses ~= b.bosses then return a.bosses > b.bosses end
    return a.route < b.route
end

function Values.Rows(key, safeOnly, showFirst)
    local z, rec = zoneFor(key), ns.db.bestRuns[key]
    local rows, bySig = {}, {}
    local function get(sig)
        if not bySig[sig] then
            local ids, count = {}, 0
            for id in sig:gmatch("%d+") do ids[tonumber(id)], count = true, count + 1 end
            local r = { key = key, route = sig, ids = ids, bosses = count, samples = {}, n = 0, star = "" }
            rows[#rows + 1], bySig[sig] = r, r
        end
        return bySig[sig]
    end
    for _, s in ipairs(rec and rec.runs or {}) do if s.route then get(s.route) end end
    for sig in pairs(rec and rec.older or {}) do get(sig) end
    -- Let the profile show the first fully priced visit while the time
    -- tracker still treats it as provisional. Never assign it here.
    local first
    if showFirst and #rows == 0 and rec and z and z.routeBook then
        local lead = ns.Routes.Rows(rec)[1]
        first = lead and lead.provisional and lead.sample
    end
    local live = ns.db.run
    for _, v in ipairs(z and z.routeBook or {}) do
        local sig = v.route
        if not sig and first and first.visit == v.visit and first.at == v.at and first.sec == v.sec then
            sig = first.bosses
        end
        if sig and not (live and live.visit == v.visit) then
            local r = get(sig)
            r.n = r.n + 1
            r.samples[r.n] = v
        end
    end
    for _, row in ipairs(rows) do
        summarize(row, safeOnly)
        -- The count is enough for a shortcut. For two wings with the
        -- same count, name a boss that distinguishes them.
        local otherIDs
        for _, other in ipairs(rows) do
            if row ~= other and row.bosses == other.bosses then
                otherIDs = otherIDs or {}
                for id in pairs(other.ids) do otherIDs[id] = true end
            end
        end
        if otherIDs then
            local pick
            for id in pairs(row.ids) do
                if not otherIDs[id] and (not pick or id < pick) then pick = id end
            end
            row.boss = pick and rec and rec.bossNames and rec.bossNames[pick] or ns.Routes.BossNames(row)
        end
    end
    table.sort(rows, order)
    return rows
end

-- Compare only an unambiguous pair of nested boss sets. More bosses
-- alone cannot tell us whether two different wings are alternatives.
function Values.Compare(key, nextIn)
    if not ns.PlainNum(nextIn) or nextIn <= 0 then return end
    local rows = Values.Rows(key)
    local long, short = rows[1], rows[2]
    if not short or short.bosses == 0 or long.bosses == short.bosses or (rows[3] and rows[3].bosses > 0)
        or not long.sec or not short.sec or long.sec <= short.sec then return end
    for id in pairs(short.ids) do if not long.ids[id] then return end end
    return { long = long, short = short, extra = long.copper - short.copper,
        longWait = max(0, nextIn - long.sec), shortWait = max(0, nextIn - short.sec),
        delay = max(nextIn, long.sec) - max(nextIn, short.sec) }
end

-- The active clock already covers all unpaused travel. Only add the
-- online intervals that the automatic outdoor/rest pause omitted.
function Values.Wait(s, now, begin)
    if not s.waitSec then return end
    if s.waitSince then s.waitSec = s.waitSec + max(0, now - s.waitSince) end
    s.waitSince = begin and now or nil
end

function Values.EffectiveTime(s, elapsed, now)
    if s.waitSec then return elapsed + s.waitSec + (s.waitSince and max(0, now - s.waitSince) or 0) end
end

function Values.Label(row)
    if row.bosses == 0 then return ns.L.RUN_TRASH end
    return row.bosses == 1 and ns.L.ROUTE_ONE or ns.L.ROUTE_BOSSES:format(row.bosses)
end

function Values.AddForecast(tip, name, result)
    local UI, L, C = ns.UI, ns.L, ns.UI.COLOR
    local long, short = result.long, result.short
    local mark = (long.star == "*" or short.star == "*") and "*" or ""
    local label = Values.Label(long)
    local diff = result.extra
    local function time(sec)
        return sec % 60 == 0 and L.ROUTE_MIN:format(sec / 60) or ns.FormatDurationShort(sec)
    end
    local function wait(row, sec)
        local bosses = Values.Label(row)
        return sec == 0 and L.ROUTE_NONE:format(bosses) or L.ROUTE_WAIT:format(bosses, time(sec))
    end
    local amount = math.abs(diff)
    local gold = amount % 10000 == 0 and (amount / 10000 .. "g") or ns.FormatGold(amount, true)
    local note = diff == 0 and L.ROUTE_EQUAL:format(mark) or (diff > 0 and L.ROUTE_MORE or L.ROUTE_LESS)
        :format(label, gold, mark)
    local later = result.delay > 0 and L.ROUTE_LATER:format(time(result.delay)) or L.ROUTE_SAME
    UI.TipSpacer(tip)
    tip:AddLine(L.ROUTE_NOW:format(name), C.text[1], C.text[2], C.text[3])
    UI.TipRow(tip, wait(short, result.shortWait), wait(long, result.longWait), C.text2, C.text2)
    UI.TipRow(tip, note, later, C.gold, C.text)
    if mark == "*" then
        tip:AddLine("* " .. L.STATS_LEGEND_AH:gsub("%*$", ""), C.text3[1], C.text3[2], C.text3[3])
    end
end
