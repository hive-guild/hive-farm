-- Recent runs answer a different question from the lifetime average. A single
-- expensive drop shouldn't decide what a normal trip through this dungeon pays.
local _, ns = ...
local Review = {}
ns.RunReview = Review

local recent, recentSession
local cache = setmetatable({}, { __mode = "k" })
local SAMPLE = 5

local function median(values)
    table.sort(values)
    local mid = math.floor((#values + 1) / 2)
    if #values % 2 == 1 then return values[mid] end
    return math.floor((values[mid] + values[mid + 1]) / 2 + 0.5)
end

-- Store only the time and two amounts for each of the last five measured
-- trips per dungeon. A different farm must not push them out of the window.
-- A delayed price belongs at the original finish time, not at the front.
function Review.Record(zone, at, copper, confirmed)
    local list = zone.samples
    if not list then list = {}; zone.samples = list end
    local pos = 1
    while list[pos] and list[pos].at > at do pos = pos + 1 end
    if pos > SAMPLE then return end
    table.insert(list, pos, { at = at, copper = copper, confirmed = confirmed })
    if #list > SAMPLE then list[#list] = nil end
    cache[list] = nil
end

-- A roll can finish after the portal. Amend its original sample in place
-- without adding another run or moving it ahead of a more recent trip.
function Review.Amend(zone, run)
    for _, row in ipairs(zone.samples or {}) do
        if row.at == run.at then
            row.copper, row.confirmed = run.copper, run.confirmed
            cache[zone.samples] = nil
            return
        end
    end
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

local function measuredAmount(run)
    local mark = run.confirmed and (run.copper or 0) > run.confirmed and "*" or ""
    return ns.FormatGold(run.copper or 0, true) .. mark
end

function Review.Amount(run)
    if (run.pendingCount or 0) > 0 then return ns.L.PRICE_PENDING end
    if not run.measured and (run.copper or 0) == 0 then return "–" end
    return measuredAmount(run)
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
            for i = 1, row.n do values[i] = measuredAmount(list[i]) end
            tip:AddLine(L.RUN_NEWEST_FIRST .. "  " .. table.concat(values, " · "), C.text2[1], C.text2[2], C.text2[3], true)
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
    local times, spots = {}, {}
    for key, sec in pairs(s.zoneElapsed or {}) do times[key] = sec end
    if s.running and s.activeZoneKey and ns.PlainNum(s.activeZoneSince) then
        times[s.activeZoneKey] = (times[s.activeZoneKey] or 0) + math.max(0, now - s.activeZoneSince)
    end
    for key, sec in pairs(times) do
        local meta = s.zoneNames and s.zoneNames[key]
        if meta and ns.PlainNum(sec) and sec > 0 then
            spots[#spots + 1] = { key = key, name = meta.name, isInstance = meta.isInstance, sec = sec }
        end
    end
    table.sort(spots, function(a, b)
        if a.sec ~= b.sec then return a.sec > b.sec end
        return a.key < b.key
    end)
    return spots
end

-- Lifetime stats only keep the sum. This remembers what each session paid
-- after New, with the prices that applied when it ended.
local LOG_MAX, LOG_SPOTS = 30, 3
function Review.LogSession(s, stats, now)
    if stats.elapsed < 60 and stats.gross <= 0 then return end
    local spots = Review.Spots(s, now)
    for i = #spots, LOG_SPOTS + 1, -1 do spots[i] = nil end
    local _, char = ns.CharKey()
    local log = ns.db.sessionLog
    table.insert(log, 1, {
        at = now, elapsed = stats.elapsed, copper = stats.gross, confirmed = stats.confirmed,
        received = stats.receivedCopper, repair = stats.repairCopper, consumables = stats.consumableCopper,
        pending = stats.pendingCount, runs = stats.runsCompleted, char = char, spots = spots,
    })
    log[LOG_MAX + 1] = nil
end

-- The same columns as a farming spot, so both lists share their rows. Costs
-- follow the current settings, like every other total in the window.
function Review.SessionRow(rec)
    local prices, spot = ns.db.prices, rec.spots and rec.spots[1] or {}
    local costs = (prices.deductRepairs and rec.repair or 0) + (prices.deductConsumables and rec.consumables or 0)
    local seconds = math.max(60, rec.elapsed)
    local total = rec.copper - costs
    return {
        log = rec, key = spot.key or "", name = spot.name or ns.L.SESSION_LABEL, isInstance = spot.isInstance,
        runs = rec.runs or 0, elapsed = rec.elapsed, costs = costs, total = total,
        confirmed = rec.confirmed, ahEstCopper = math.max(0, rec.copper - rec.confirmed),
        gph = math.floor(total * 3600 / seconds + 0.5),
        safeGph = math.floor(rec.confirmed * 3600 / seconds + 0.5),
    }
end

function Review.SessionRows()
    local rows = {}
    for i, rec in ipairs(ns.db.sessionLog) do rows[i] = Review.SessionRow(rec) end
    return rows
end

function Review.RemoveSession(rec)
    for i, row in ipairs(ns.db.sessionLog) do
        if row == rec then
            table.remove(ns.db.sessionLog, i)
            ns.Emit("TRACKER_UPDATED")
            return
        end
    end
end

function Review.ClearSessions()
    ns.db.sessionLog = {}
    ns.Emit("TRACKER_UPDATED")
end

function Review.When(at)
    local L = ns.L
    if type(date) ~= "function" then return "" end
    local function day(t) return date("%Y%m%d", t) end
    local now = ns.Now()
    local label = day(at) == day(now) and L.DAY_TODAY or day(at) == day(now - 86400) and L.DAY_YESTERDAY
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
