-- A finished run belongs to at most one route. Once confirmed, its assignment
-- survives changes in farming habits. Only unassigned samples are candidates.
local _, ns = ...
local Routes = { rev = 0 }
ns.Routes = Routes
local KEEP, MAX_OLDER = 20, 40
local LEGACY_KEY = "legacy"
local cache = setmetatable({}, { __mode = "k" })
local function changed(rec)
    cache[rec] = nil
    Routes.rev = Routes.rev + 1
end

local function signature(bosses)
    local ids = {}
    for id in pairs(bosses or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    return table.concat(ids, ",")
end

local function decode(sig)
    local ids, n = {}, 0
    for id in sig:gmatch("%d+") do ids[tonumber(id)], n = true, n + 1 end
    return ids, n
end

local function overlap(ids, row)
    local n = 0
    for id in pairs(row.ids) do if ids[id] then n = n + 1 end end
    return n
end

local function newRow(rec, sig)
    local ids, n = decode(sig)
    return { key = rec.key, name = rec.name, route = sig, ids = ids, bosses = n, count = 0, totalSec = 0 }
end

local function take(row, sec, at, last, count, total)
    if not row.bestSec or sec < row.bestSec then row.bestSec, row.bestAt = sec, at end
    row.count, row.totalSec = row.count + (count or 1), row.totalSec + (total or sec)
    if not row.latest or at > row.latest then row.latest = at end
    if last and row.ids[last] and not row.lastBoss then row.lastBoss = last end
end

local function legacyFloor(old)
    local typical = (old.count or 0) > 0 and old.totalSec and old.totalSec / old.count or old.bestSec
    return typical * 0.75
end

local function build(rec)
    local rows, bySig = {}, {}
    local function get(sig)
        if not bySig[sig] then
            local row = newRow(rec, sig)
            rows[#rows + 1], bySig[sig] = row, row
        end
        return bySig[sig]
    end
    local first, hasBoss, keepLegacy = nil, false, rec.legacy ~= nil
    -- Excluding a time does not undo a learned route. Extending a visit
    -- can move it to a different route and remove the second observation.
    local qualifying = keepLegacy and {}
    for i = #rec.runs, 1, -1 do
        local s = rec.runs[i]
        if qualifying and s.replacesLegacy then
            qualifying[s.route] = (qualifying[s.route] or 0) + 1
        end
        if not s.skip then
            if s.route then
                take(get(s.route), s.sec, s.at, s.last)
                if s.route ~= "" then hasBoss = true end
                if s.replacesLegacy then bySig[s.route].replacesLegacy = true end
            elseif s.bosses ~= "" and (not first or s.provisional or (not first.provisional and s.sec > first.sec * 1.25)) then
                first = s
            end
        end
    end
    for sig, old in pairs(rec.older or {}) do
        take(get(sig), old.best, old.at, old.last, old.n, old.sec)
        if sig ~= "" then hasBoss = true end
        if qualifying and old.replacesLegacy then
            bySig[sig].replacesLegacy = true
            qualifying[sig] = (qualifying[sig] or 0) + (old.replacesLegacy == true and 2 or old.replacesLegacy)
        end
    end
    for sig, n in pairs(qualifying or {}) do
        if n >= 2 and bySig[sig] and bySig[sig].replacesLegacy then keepLegacy = false end
    end
    local legacy = rec.legacy
    if keepLegacy then
        local row = get(LEGACY_KEY)
        row.legacy = true
        take(row, legacy.bestSec, legacy.bestAt or 0, nil, legacy.count, legacy.totalSec)
    elseif first and (not hasBoss or first.provisional) then
        local row = get(first.bosses)
        row.provisional, row.sample = true, first
        take(row, first.sec, first.at, first.last)
    end
    -- Default to the most recently repeated boss route, not the fastest one.
    table.sort(rows, function(a, b)
        if a.legacy ~= b.legacy then return a.legacy == true end
        if (a.bosses == 0) ~= (b.bosses == 0) then return a.bosses > 0 end
        if a.provisional ~= b.provisional then return not a.provisional end
        if a.latest ~= b.latest then return a.latest > b.latest end
        return a.route < b.route
    end)
    local main = rows[1] or {}
    rec.bestSec, rec.bestAt, rec.totalSec, rec.count = main.bestSec, main.bestAt, main.totalSec, main.count
    cache[rec] = { rows = rows, bySig = bySig }
    return rows
end

function Routes.Rows(rec)
    if type(rec) ~= "table" then return end
    if cache[rec] then return cache[rec].rows end
    if type(rec.runs) ~= "table" then
        cache[rec] = { rows = { rec } }
        return cache[rec].rows
    end
    return build(rec)
end

-- No allocations on the live clock. Shared kills keep the default comparison
-- until a distinguishing boss gives another route more matches.
function Routes.RowFor(rec, bosses)
    local rows = Routes.Rows(rec)
    if not rows then return end
    local pick, most = rows[1], 0
    if rows[2] and bosses then
        for _, row in ipairs(rows) do
            local n = overlap(bosses, row)
            if n > most then pick, most = row, n end
        end
    end
    return pick
end

-- Compare a returning player only with other visits. Reuse this view
-- on every clock tick until a kill changes the match or the record changes.
function Routes.LiveRow(rec, run)
    if not rec or not run.continuation or not run.visit or not rec.runs then return Routes.RowFor(rec, run.bosses) end
    Routes.Rows(rec)
    local c = cache[rec]
    if c.omit ~= run.visit then
        local other = { key = rec.key, name = rec.name, runs = {}, older = rec.older, legacy = rec.legacy }
        for _, sample in ipairs(rec.runs) do
            if sample.visit ~= run.visit then other.runs[#other.runs + 1] = sample end
        end
        c.omit, c.other = run.visit, other
    end
    return Routes.RowFor(c.other, run.bosses)
end

local function prepare(rec)
    if type(rec.runs) ~= "table" then
        if ns.PlainNum(rec.bestSec) then
            rec.legacy = { bestSec = rec.bestSec, bestAt = rec.bestAt, totalSec = rec.totalSec, count = rec.count }
        end
        rec.runs = {}
        cache[rec] = nil
    end
end

-- Archive by assigned route, not by the exact set of optional rares. Pending
-- samples age out; a one-off detour can never evict a confirmed time.
local function fold(rec)
    while #rec.runs > KEEP do
        local s = table.remove(rec.runs)
        if s.route and not s.skip then
            rec.older = rec.older or {}
            local old = rec.older[s.route] or { n = 0, sec = 0, best = s.sec, at = s.at }
            rec.older[s.route] = old
            old.n, old.sec, old.last = old.n + 1, old.sec + s.sec, s.last
            if s.route == "" then
                old.times = old.times or {}
                table.insert(old.times, 1, s.sec)
                old.times[11] = nil
            end
            if s.replacesLegacy and old.replacesLegacy ~= true then
                old.replacesLegacy = math.min(2, (old.replacesLegacy or 0) + 1)
            end
            if s.sec < old.best then old.best, old.at = s.sec, s.at end
        end
    end
end

local function trashAllowed(rec, sec)
    local times = {}
    for _, s in ipairs(rec.runs) do
        if s.route == "" and not s.skip then times[#times + 1] = s.sec end
        if #times == 10 then break end
    end
    local folded = rec.older and rec.older[""]
    if folded and folded.times then
        for _, duration in ipairs(folded.times) do
            if #times == 10 then break end
            times[#times + 1] = duration
        end
    end
    if #times >= 3 then
        table.sort(times)
        local middle = math.floor((#times + 1) / 2)
        return sec >= (times[middle] + times[#times - middle + 1]) / 4
    end
    local old = rec.legacy
    if not old then return true end
    local typical = (old.count or 0) > 0 and old.totalSec and old.totalSec / old.count or old.bestSec
    return not typical or sec >= typical / 2
end

-- Three comparable attempts, including the current one. An outlier neither
-- confirms the shortcut nor contributes its time when the shortcut is learned.
local function confirm(rec, sample, short)
    local matches = {}
    for _, s in ipairs(rec.runs) do
        if not s.skip and not s.route and s.bosses == sample.bosses then matches[#matches + 1] = s end
    end
    if #matches < (short and 3 or 2) then return false end
    if short then
        table.sort(matches, function(a, b) return a.sec < b.sec end)
        for i = 1, #matches - 2 do
            local lo, hi = matches[i].sec, matches[i + 2].sec
            if hi <= lo * 1.25 and lo <= sample.sec and sample.sec <= hi then
                for _, s in ipairs(matches) do
                    if s.sec >= lo and s.sec <= lo * 1.25 then s.route = sample.bosses end
                end
                return true
            end
        end
        return false
    end
    for _, s in ipairs(matches) do s.route = sample.bosses end
    return true
end

local function assign(rec, rows, sample, bosses)
    local sig, sec = sample.bosses, sample.sec
    local main = rows[1]
    if sig == "" then
        local trash = cache[rec].bySig[""]
        local hasBoss = false
        for _, row in ipairs(rows) do
            if row.bosses > 0 then hasBoss = true; break end
        end
        if not trash and hasBoss then
            if #rows < MAX_OLDER then confirm(rec, sample, true) end
        elseif trashAllowed(rec, sec) then
            sample.route = ""
        end
        return
    end
    local candidate = newRow(rec, sig)
    local size = candidate.bosses
    local match, short
    for _, row in ipairs(rows) do
        if row.bosses > 0 then
            local common = overlap(bosses, row)
            if common == row.bosses and (not match or row.bosses > match.bosses) then match = row end
            if common == size and size < row.bosses then
                -- Only one extra boss on a provisional run may be an optional rare.
                short = short or not row.provisional or row.bosses > size + 1 or sec < row.bestSec * 0.75
            end
        end
    end
    -- A similar-length superset is the same run with extras. A substantially
    -- longer one may be the full route discovered after farming a shortcut.
    if match and size == match.bosses + 1 and sec <= match.totalSec / match.count * 1.25 then
        if match.provisional then match.sample.route = match.route end
        sample.route = match.route
        return
    end
    if match and not match.provisional and sig == match.route then sample.route = sig; return end
    local old = rec.legacy
    local previous = cache[rec].bySig[LEGACY_KEY]
    if old and previous and previous.legacy and sec < legacyFloor(old) then short = true end
    if not main or (main.provisional and (sec > main.bestSec * 1.25 or size > main.bosses + 1)) then
        if main then main.sample.provisional = nil end
        sample.provisional = true
    end
    if #rows < MAX_OLDER and confirm(rec, sample, short) and not short then
        -- A rare on the very first run need not become part of the route.
        for _, s in ipairs(rec.runs) do
            if not s.skip and not s.route and s.bosses ~= "" and s.sec <= sec * 1.25 then
                local ids, count = decode(s.bosses)
                if count == size + 1 and overlap(ids, candidate) == size then s.route = sig end
            end
        end
    end
end

local function rowOf(rec, s)
    if s.skip then return end
    Routes.Rows(rec)
    local row = cache[rec].bySig[s.route or s.bosses]
    if row and (s.route or row.sample == s) then return row end
end

local function updateLegacy(rec, s)
    if rec.legacy and s.route then
        local threshold = legacyFloor(rec.legacy)
        local qualifying = 0
        for _, other in ipairs(rec.runs) do
            if not other.skip and other.route == s.route and other.sec >= threshold then qualifying = qualifying + 1 end
        end
        if qualifying >= 2 then
            for _, other in ipairs(rec.runs) do
                if other.route == s.route and other.sec >= threshold then other.replacesLegacy = true end
            end
        end
    end
end

function Routes.Record(rec, run, sec, at)
    prepare(rec)
    local rows = Routes.Rows(rec)
    local bosses = run.bosses or {}
    local s = { at = at, sec = sec, bosses = signature(bosses), last = run.lastBoss,
        visit = run.visit, skip = run.skip }
    for id, name in pairs(bosses) do
        if ns.PlainStr(name) then
            rec.bossNames = rec.bossNames or {}
            rec.bossNames[id] = name
        end
    end
    table.insert(rec.runs, 1, s)
    if not s.skip then assign(rec, rows, s, bosses) end
    run.valueRoute = s.route or (s.skip and cache[rec].bySig[s.bosses]
        and not cache[rec].bySig[s.bosses].provisional and s.bosses or nil)
    updateLegacy(rec, s)
    fold(rec)
    changed(rec)
    local row = rowOf(rec, s)
    if not row then return nil, nil, false end
    for _, prev in ipairs(rows) do
        if prev.route == row.route then return row.bestSec, prev.bestSec, sec < prev.bestSec end
    end
    -- A first full-length bossless run still compares against a sole pre-1.6.0 record
    -- without merging into its bucket; short aborts never beat a legacy time.
    if row.route == "" and #rows == 1 and rows[1].legacy and rec.legacy and sec >= legacyFloor(rec.legacy) then
        return row.bestSec, rows[1].bestSec, sec < rows[1].bestSec
    end
    -- Discovering a different route isn't beating a personal best.
    return row.bestSec, nil, not rows[1] or (rows[1].provisional == true and row.provisional == true)
end

local function sampleOf(hist, snapshot)
    local rec = snapshot or (ns.db and ns.db.bestRuns and ns.db.bestRuns[hist.key])
    if type(rec) ~= "table" or type(rec.runs) ~= "table" then return end
    for i, s in ipairs(rec.runs) do
        if s.visit == hist.visit and s.at == hist.at and s.sec == hist.duration then return s, rec, i end
    end
end

function Routes.Withdraw(hist, run)
    local sample, rec, i = sampleOf(hist)
    if not sample then
        -- A cleared best time stays cleared on a later return.
        run.noRecord = true
        return
    end
    run.skip = sample.skip
    table.remove(rec.runs, i)
    changed(rec)
    Routes.Rows(rec)
end

-- The temporary duration may have confirmed a route or crossed the
-- bossless median cutoff. Keep any later manual changes authoritative.
function Routes.RestoreTime(hist, prior, exit)
    if exit.rev == Routes.rev then
        ns.db.bestRuns[hist.key] = exit.routes
        Routes.rev = Routes.rev + 1
        return
    end
    local sample, rec, i = sampleOf(hist)
    if not sample then return end
    if prior.partial then
        table.remove(rec.runs, i)
    else
        sample.sec, sample.at = prior.duration, prior.at
    end
    rec.lastSec = rec.runs[1] and rec.runs[1].sec
    changed(rec)
    Routes.Rows(rec)
end

function Routes.Status(hist)
    local s, rec = sampleOf(hist)
    if not s then return end
    if s.skip then return "skip" end
    if rowOf(rec, s) then return "best" end
    local ids = decode(s.bosses)
    local row = Routes.RowFor(rec, ids)
    if not row or row.bosses == 0 then return "short" end
    return "short", overlap(ids, row), row.bosses
end

function Routes.SetSkipped(hist, skip, snapshot)
    local s, rec = sampleOf(hist, snapshot)
    if not s then return false end
    if not skip and not s.route then
        local rows = Routes.Rows(rec)
        s.skip = nil
        assign(rec, rows, s, decode(s.bosses))
        updateLegacy(rec, s)
    else
        s.skip = skip and true or nil
    end
    changed(rec)
    Routes.Rows(rec)
    return true
end

function Routes.Clear(key, row)
    local rec = ns.db.bestRuns[key]
    local rows = Routes.Rows(rec)
    if not rows or #rows < 2 or not row or not row.route then
        ns.db.bestRuns[key] = nil
        Routes.rev = Routes.rev + 1
        return
    end
    for i = #rec.runs, 1, -1 do
        local s = rec.runs[i]
        if s.route == row.route or s == row.sample then table.remove(rec.runs, i) end
    end
    if rec.older then rec.older[row.route] = nil end
    if row.legacy or not rows[1].legacy then rec.legacy = nil end
    changed(rec)
    Routes.Rows(rec)
end

function Routes.AddRows(out)
    for _, rec in pairs(ns.db.bestRuns) do
        for _, row in ipairs(Routes.Rows(rec) or {}) do
            if ns.PlainNum(row.bestSec) then out[#out + 1] = row end
        end
    end
end

function Routes.Title(row)
    local rec = ns.db.bestRuns[row.key]
    local rows = rec and Routes.Rows(rec)
    if not rows or not rows[2] then return row.name or "Instance" end
    local boss = row.lastBoss and rec.bossNames and rec.bossNames[row.lastBoss]
    for _, other in ipairs(rows) do
        if other ~= row and row.lastBoss and other.ids[row.lastBoss] then boss = nil end
    end
    local label = boss or (row.bosses == 0 and ns.L.RUN_TRASH or ns.L.RUN_BOSSES .. ": " .. row.bosses)
    if row.legacy then label = ns.L.RUN_LEGACY_BEST end
    return ("%s: %s"):format(row.name or "Instance", label)
end

function Routes.BossNames(row)
    local rec = row.ids and ns.db.bestRuns[row.key]
    if not rec or not rec.bossNames then return end
    local names = {}
    for id in pairs(row.ids) do names[#names + 1] = rec.bossNames[id] end
    table.sort(names)
    return #names > 0 and table.concat(names, ", ") or nil
end

function Routes.Progress(run)
    local row = Routes.LiveRow(ns.db.bestRuns[run.key], run)
    if row and row.ids and row.bosses > 0 then
        return run.bosses and overlap(run.bosses, row) or 0, row.bosses
    end
    local killed = 0
    for _ in pairs(run.bosses or {}) do killed = killed + 1 end
    return killed
end

function Routes.Describe(hist)
    local sample = sampleOf(hist)
    if not sample then
        if type(hist.bosses) ~= "table" then return end
        local names, n = {}, 0
        for _, name in pairs(hist.bosses) do
            n = n + 1
            if ns.PlainStr(name) then names[#names + 1] = name end
        end
        if n == 0 then return ns.L.RUN_TRASH end
        if n ~= #names then return ns.L.RUN_BOSSES .. ": " .. n end
        table.sort(names)
        return table.concat(names, ", ")
    end
    local ids, count = decode(sample.bosses)
    if count == 0 then return ns.L.RUN_TRASH end
    return Routes.BossNames({ key = hist.key, ids = ids }) or (ns.L.RUN_BOSSES .. ": " .. count)
end

function Routes.AddStatus(tip, hist)
    local L, UI, C = ns.L, ns.UI, ns.UI.COLOR
    local status, killed, total = Routes.Status(hist)
    if total then UI.TipRow(tip, L.RUN_BOSSES, L.RUN_BOSSES_FMT:format(killed, total), C.text2, C.amber) end
    if status == "short" or status == "skip" then
        tip:AddLine(L.RUN_NOT_BEST, C.text3[1], C.text3[2], C.text3[3], true)
    end
    return status
end

local function onKill(id, name)
    if not ns.PlainNum(id) or id <= 0 then return end
    local run = ns.Tracker.PendingVisit() or (ns.db and ns.db.run)
    if type(run) ~= "table" then return end
    run.bosses = type(run.bosses) == "table" and run.bosses or {}
    if run.bosses[id] then return end
    run.bosses[id] = ns.PlainStr(name) and name or true
    run.lastBoss = id
end

ns.On("LOGIN", function()
    ns.RegisterEvent("ENCOUNTER_END", function(_, id, name, _, _, success)
        if ns.PlainNum(success) and success == 1 then onKill(id, name) end
    end)
    ns.RegisterEvent("BOSS_KILL", function(_, id, name)
        if ns.PlainNum(id) and id > 0 and ns.Lockouts.InFarmInstance() then ns.Lockouts.OnActivity() end
        onKill(id, name)
    end)
end)
