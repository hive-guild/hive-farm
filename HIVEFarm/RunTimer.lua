-- The live run, best times and recent history.
local _, ns = ...
local Tracker, state = ns.Tracker, ns.TrackerState
local floor = math.floor
local max = math.max

local MIN_PB_SECONDS = 30
local MAX_RUN_HISTORY = 20
local pbFlashUntil = 0
local function sortBestRuns(a, b)
    if a.bestSec ~= b.bestSec then return a.bestSec < b.bestSec end
    return (a.name or "") < (b.name or "")
end

-- ---------------------------------------------------------------------------
-- Instance Run Timer & Personal Best (PB) comparison per instance
-- ---------------------------------------------------------------------------
function state.instanceKey(instID, name)
    if ns.PlainNum(instID) and instID > 0 then
        return tostring(instID)
    end
    return tostring(name or "instance")
end

function Tracker.MarkRunActivity()
    state.perf.doorResume = nil
    state.perf.autoStartAgain = nil -- a pull or a corpse proves we were let in
    if state.pendingMap then return end
    local r = ns.db and ns.db.run
    if r and not r.corpsePaused and not ns.Lockouts.IsItemLoot() then
        if r.instanceID == 209 then ns.Mine.Activity(r) end
        r.hadActivity = true
        -- Ready times the entire dungeon. A stopped clock during a pull
        -- cannot supply a full run time even if the player resumes later.
        if r.sessionPaused or r.pausedInCombat then
            r.missedActivity = true
            r.measured = false
            r.pausedInCombat = nil
        elseif not (ns.db.session and ns.db.session.running) then
            r.measured = false
        end
    end
end

function Tracker.StartRun(instID, name, now, returning)
    if not ns.db then ns.InitDB() end
    state.perf.quietExit = nil
    local t = now or ns.Now()
    local s = ns.db.session
    local startPaused = (type(s) == "table" and not s.running and (s.startedAt ~= nil or s.autoPauseReason ~= nil))
    local owner, startChar = ns.CharKey()
    local cur = ns.Lockouts.GetCurrentInstance()
    ns.db.run = {
        visit = cur and cur.instanceID == instID and cur.visit or nil,
        key = state.instanceKey(instID, name),
        instanceID = instID or 0,
        name = name or "Instance",
        char = startChar,
        owner = owner,
        routeMeasured = true,
        measured = s and s.running == true or false,
        elapsed = 0,
        resumedAt = (not startPaused) and t or nil,
        hadActivity = false,
        corpsePaused = false,
        sessionPaused = startPaused and true or false,
        rawCopper = 0,
        frozenItemCopper = 0,
        items = {},
    }
    if returning then
        ns.RunReview.Resume(ns.db.run)
        ns.db.run.returnedAt = ns.Now()
        state.settleVisit(ns.db.run)
        pbFlashUntil = 0
    end
    ns.Mine.Start(ns.db.run, t)
    state.emitTrackerUpdated()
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
    ns.Mine.Leave(r, t)
    state.emitTrackerUpdated()
end

function Tracker.ResumeRun(now)
    if not ns.db or type(ns.db.run) ~= "table" then return end
    local r = ns.db.run
    ns.Mine.Resume(r, now or ns.Now())
    r.loggedOutAt = nil
    r.corpsePaused = false
    if not r.resumedAt and not r.sessionPaused then
        if r.pausedInCombat then
            r.missedActivity, r.measured, r.pausedInCombat = true, false, nil
        end
        r.resumedAt = now or ns.Now()
    end
    state.emitTrackerUpdated()
end

local function announceBest(name, duration, diff, t)
    pbFlashUntil = t + 12
    if ns.L and ns.L.MSG_NEW_PB then
        local diffStr = ns.FormatDurationShort and ns.FormatDurationShort(diff) or ns.FormatDuration(diff)
        ns.Print(ns.L.MSG_NEW_PB:format(name, ns.FormatDuration(duration), diffStr))
    end
end

-- After a login in a possibly reset dungeon. Close the saved run where it
-- was left and give everything since the login a run of its own. Both keep
-- the same visit until the player or the group leader settles it.
function Tracker.SplitRun(cur, late)
    local old = ns.db.run
    local elapsed, resumedAt, mine, lastSec
    if type(old) == "table" and old.instanceID == cur.instanceID then
        elapsed, resumedAt = math.max(0, (old.elapsed or 0) - late.elapsed), old.resumedAt
        old.elapsed, old.resumedAt = late.elapsed, nil
        mine = ns.Mine.Part(old)
        old.unsettled = true
        local rec = ns.db.bestRuns[old.key]
        lastSec = rec and rec.lastSec
        Tracker.FinishRun(late.left)
    end
    Tracker.StartRun(cur.instanceID, cur.name, late.since)
    local run = ns.db.run
    run.apart = { since = late.since, left = late.left, mine = mine, lastSec = lastSec,
        previousSession = type(old) == "table" and old.previousSession or nil }
    -- A pause since the login only matters once something was pulled in it.
    run.measured = run.measured or late.running == true
    if elapsed then
        run.elapsed, run.resumedAt = elapsed, resumedAt
        -- Without a pull there is no finished run to come back to.
        if not ns.RunReview.Previous(run) then run.apart.idle = late.elapsed end
    end
end

-- It was the same copy after all. Continue as if the player had walked out
-- and back in. FinishRun calls this too if the question was never answered.
function Tracker.JoinRun()
    local run = ns.db and ns.db.run
    local apart = type(run) == "table" and run.apart
    if not apart then return end
    run.apart = nil
    run.previousSession = run.previousSession or apart.previousSession
    if ns.RunReview.Previous(run) then
        if not run.hadActivity then run.measured = true end
        ns.RunReview.Resume(run)
        run.returnedAt = apart.since
        ns.RunReview.SettleHeld(run, apart)
        local rec = ns.db.bestRuns[run.key]
        if rec then rec.lastSec = apart.lastSec end
        state.settleVisit(run)
    else
        run.elapsed = run.elapsed + (apart.idle or 0)
    end
    ns.Mine.Join(run, apart.mine)
    state.emitTrackerUpdated()
end

function Tracker.RenewRun(visit)
    local run = ns.db.run
    local apart, old = run.apart, ns.RunReview.Previous(run)
    run.apart = nil
    if old and old.heldBest then
        old.heldBest = nil
        announceBest(old.name, old.duration, -old.delta, ns.Now())
    end
    ns.RunReview.CountHeld(old, apart or {})
    ns.Mine.Renew(run, visit, old, apart)
    run.visit = visit
    state.emitTrackerUpdated()
end

local function recordRunTime(key, run, duration, t)
    if run.missedActivity or run.noRecord then return nil, nil, false end
    local rec = ns.db.bestRuns[key]
    if type(rec) ~= "table" then
        rec = { key = key }
        ns.db.bestRuns[key] = rec
    end
    rec.name = run.name or rec.name or "Instance"
    rec.lastSec = duration
    local best, prevBest, isNewPB = ns.Routes.Record(rec, run, duration, t)
    if run.continuation and not prevBest then isNewPB = false end
    if prevBest and isNewPB and not (run.continuation and not run.hadActivity) then
        if run.unsettled then run.heldBest = true
        else announceBest(rec.name, duration, prevBest - duration, t) end
    end
    return best, prevBest, isNewPB
end

function Tracker.FinishRun(now, forceIfActivity)
    if not ns.db or type(ns.db.run) ~= "table" then return false end
    Tracker.JoinRun()
    local run = ns.db.run
    local t = now or ns.Now()
    local live = (ns.PlainNum(run.resumedAt) and t >= run.resumedAt) and (t - run.resumedAt) or 0
    local duration = math.floor((run.elapsed or 0) + live + 0.5)
    run.pausedInCombat = nil
    ns.Mine.Leave(run, t)
    ns.db.run = nil

    local prev, index, slot = ns.RunReview.Previous(run)
    local partial = duration < MIN_PB_SECONDS and not forceIfActivity
    local extended = run.continuation and prev and not run.refused and duration > prev.duration
    if (not run.hadActivity and not extended) or (run.continuation and not prev) or (partial and not slot) then
        if not run.hadActivity and not extended then ns.Mine.Discard(run)
        elseif partial and not slot then ns.Mine.Discard(run, true) end
        state.emitTrackerUpdated()
        return false
    end

    local s = state.ensureSession()
    local serial = run.lootSerial
    local quiet = extended and not run.hadActivity and run.returnedAt and t - run.returnedAt <= 10
        and ns.RunReview.QuietExit(run, prev)
    local missing = prev and prev.ledger == ns.db.sessionSerial and prev.missing
    if missing then run.missing = missing end
    local frozenCombineValues = nil
    if type(run.items) == "table" and s and type(s.items) == "table" then
        for key, count in pairs(run.items) do
            local entry = s.items[key]
            if entry and entry.missingPrice and not entry.pendingQualityCheck then
                local sale = run.sold and run.sold[key]
                ns.RunReview.RememberMissing(run, key, entry, count - (sale and sale.count or 0))
            end
            if entry and count > 0 and (state.combineInputs[entry.id] or entry.looter) and not entry.pendingQualityCheck then
                local sale = run.sold and run.sold[key]
                local soldCount = (sale and sale.count) or 0
                local unsold = count - soldCount
                if unsold > 0 then
                    local fAll, eAll = state.splitValue(entry, count, soldCount, sale and sale.copper)
                    local soldPaid = math.min(count, soldCount) > 0 and ((sale and sale.copper) or 0) or 0
                    local totalUnsold = math.max(0, (fAll + eAll) - soldPaid)
                    local fixedUnsold = math.max(0, fAll - soldPaid)
                    frozenCombineValues = frozenCombineValues or {}
                    frozenCombineValues[key] = { count = unsold, total = totalUnsold, fixed = fixedUnsold }
                end
            end
        end
    end
    local runCopper, confirmed, pending = state.runTotals(run, s, true)
    local measured = run.measured == true and not run.missedActivity
    local serials
    if prev then
        if not prev.routeMeasured or (prev.ledger ~= ns.db.sessionSerial and prev.missing and next(prev.missing)) then
            run.routeMeasured = nil
        end
        if index then
            ns.RunReview.Withdraw(prev, index)
            ns.Routes.Withdraw(prev, run)
        else
            slot.partial = nil
        end
        runCopper, confirmed = runCopper + prev.copper, confirmed + prev.confirmed
        pending = pending + prev.pendingCount
        frozenCombineValues = ns.RunReview.MergeLoot(prev, run, frozenCombineValues)
        if prev.ledger == ns.db.sessionSerial then
            serials = prev.serials
            if prev.lootSerial and serial then
                serials = serials or {}
                serials[prev.lootSerial] = true
            end
            serial = serial or prev.lootSerial
        end
        if not (prev.partial or prev.uncounted) or prev.ledger ~= ns.db.sessionSerial then
            run.previousSession = prev.sessionStart or run.previousSession
        end
    end
    local counted = prev and prev.countedSession
    if not partial and not counted and measured and not run.previousSession and s.startedAt and t >= s.startedAt then
        if run.unsettled then
            run.uncounted = true
        else
            s.runsCompleted = (s.runsCompleted or 0) + 1
            counted = true
        end
    end

    local key = run.key or state.instanceKey(run.instanceID, run.name)
    local lt = state.ensureLifetime()
    local lzk = "inst:" .. key
    local pb, prevBest, isNewPB
    if not partial then
        if measured and not run.excludedFromStats then
            local lz = state.ensureZoneRec(lt, s, lzk)
            lz.name = run.name or lz.name
            lz.runs = (lz.runs or 0) + 1
            lz.runSec = (lz.runSec or 0) + duration
            if pending == 0 then state.addMeasuredRun(lz, duration, runCopper, confirmed, t, run.visit) end
        end
        pb, prevBest, isNewPB = recordRunTime(key, run, duration, t)
    end

    if type(ns.db.runHistory) ~= "table" then ns.db.runHistory = {} end
    local _, fallbackChar = ns.CharKey()
    local charName = (ns.PlainStr(run.char) and run.char ~= "") and run.char or fallbackChar
    local hist = {
        visit = run.visit, bosses = run.bosses, lastBoss = run.lastBoss, missedActivity = run.missedActivity,
        heldBest = run.heldBest, uncounted = run.uncounted,
        partial = partial or nil, countedSession = counted, ledger = ns.db.sessionSerial, serials = serials,
        key = key,
        instanceID = run.instanceID or 0,
        name = run.name or "Instance",
        duration = duration,
        copper = runCopper,
        confirmed = confirmed,
        measured = measured, routeMeasured = run.routeMeasured, valueRoute = run.valueRoute,
        pendingCount = pending,
        pendingItems = run.pendingItems,
        excludedFromStats = run.excludedFromStats,
        pb = pb,
        isNewPB = isNewPB,
        delta = prevBest and (duration - prevBest) or nil,
        at = t,
        char = charName,
        owner = run.owner, unverifiedOwner = run.unverifiedOwner or (prev and (prev.owner ~= run.owner or prev.unverifiedOwner)),
        lootSerial = serial,
        sessionStart = run.previousSession or s.startedAt,
        -- New may be pressed mid-run. Only the new loot ledger owns this serial.
        lootSessionStart = run.previousSession and serial and s.startedAt or nil,
        combineValues = frozenCombineValues,
        missing = run.missing,
    }
    if serial or prev then
        for _, roll in pairs(state.rolls) do
            local transfer = prev and roll.finished == prev
            if roll.session == s and (transfer or (serial and roll.run == serial)) then
                if transfer then ns.RouteValues.Received(roll) end
                if roll.expires >= t then
                    if roll.won and not transfer then run.unpaidWins = (run.unpaidWins or 1) - 1 end
                    ns.RouteValues.Watch(roll, hist)
                elseif roll.won then
                    hist.routeMeasured = nil
                end
            end
        end
    end
    if (prev and prev.openRolls) or (run.unpaidWins or 0) > 0 then hist.routeMeasured = nil end
    ns.RouteValues.Update(hist)
    if quiet then
        quiet.hist, quiet.rev = hist, ns.Routes.rev
        state.perf.quietExit = quiet
    end
    if partial then
        slot.partial = hist
        ns.Mine.Partial(run)
        state.emitTrackerUpdated()
        return false
    end
    table.insert(ns.db.runHistory, 1, hist)
    while #ns.db.runHistory > MAX_RUN_HISTORY do
        local evicted = table.remove(ns.db.runHistory)
        local archived = ns.MineHistory.Archive(evicted)
        if quiet then quiet.evicted, quiet.archived = evicted, archived end
    end

    state.perf.bestDirty = true
    state.perf.histDirty = true
    ns.Emit("RUN_FINISHED", ns.db.runHistory[1])
    state.emitTrackerUpdated()
    return true
end

function Tracker.HasPBFlash(now)
    if pbFlashUntil == 0 then return false end
    if (now or ns.Now()) < pbFlashUntil then return true end
    pbFlashUntil = 0
    return false
end

function Tracker.GetLiveRunClock(now)
    local t = now or ns.Now()
    local pbFlash = pbFlashUntil > 0 and t < pbFlashUntil
    local run = ns.db and ns.db.run
    if type(run) ~= "table" then
        return false, 0, nil, nil, false, pbFlash, nil
    end
    local resumed = run.resumedAt
    local live = (type(resumed) == "number" and t >= resumed) and (t - resumed) or 0
    local elapsed = max(0, (run.elapsed or 0) + live)
    local rec = not run.missedActivity and ns.db.bestRuns and ns.Routes.LiveRow(ns.db.bestRuns[run.key], run)
    local pb = rec and rec.bestSec or nil
    local delta = pb and (elapsed - pb) or nil
    return true, elapsed, pb, delta, (resumed == nil), pbFlash, run.key
end

function Tracker.FillRunState(dst, now)
    local t = now or ns.Now()
    local run = ns.db and ns.db.run
    if type(run) ~= "table" then
        dst.active = false
        dst.pbFlash = t < pbFlashUntil
        dst.key, dst.paused, dst.sessionPaused, dst.name, dst.instanceID = nil, nil, nil, nil, nil
        dst.elapsed, dst.pb, dst.last, dst.avg, dst.count = nil, nil, nil, nil, nil
        dst.delta, dst.pace, dst.copper, dst.confirmed, dst.pendingCount, dst.measured = nil, nil, nil, nil, nil, nil
        return dst
    end
    local resumed = run.resumedAt
    local live = (type(resumed) == "number" and t >= resumed) and (t - resumed) or 0
    local elapsed = max(0, (run.elapsed or 0) + live)
    local saved = not run.missedActivity and ns.db.bestRuns and ns.db.bestRuns[run.key]
    local rec = saved and ns.Routes.LiveRow(saved, run)
    local pb = rec and rec.bestSec or nil
    local pace, delta = "first", nil
    if pb then
        delta = elapsed - pb
        pace = (elapsed <= pb) and "ahead" or "behind"
    end
    local copper, confirmed, pending = state.runTotals(run, ns.db.session)
    local prev = run.continuation and ns.RunReview.Previous(run)
    if prev then
        copper, confirmed, pending = copper + prev.copper, confirmed + prev.confirmed, pending + prev.pendingCount
    end
    dst.active = true
    dst.key = run.key
    dst.paused = (resumed == nil)
    dst.sessionPaused = run.sessionPaused and true or false
    dst.name = run.name
    dst.instanceID = run.instanceID
    dst.elapsed = elapsed
    dst.pb = pb
    dst.last = saved and saved.lastSec or nil
    dst.avg = (rec and rec.count and rec.count > 0) and floor(rec.totalSec / rec.count + 0.5) or nil
    dst.count = rec and rec.count or 0
    dst.delta = delta
    dst.pace = pace
    dst.copper = copper
    dst.confirmed = confirmed
    dst.pendingCount = pending
    dst.measured = run.measured == true
    dst.pbFlash = t < pbFlashUntil
    return dst
end

function Tracker.GetRunState(now)
    return Tracker.FillRunState({}, now)
end

function Tracker.GetBestRuns()
    if not ns.db or type(ns.db.bestRuns) ~= "table" then return {} end
    if not state.perf.bestDirty and state.perf.bestRef == ns.db.bestRuns then return state.perf.bestRuns end
    local out = {}
    ns.Routes.AddRows(out)
    if #out > 1 then table.sort(out, sortBestRuns) end
    state.perf.bestRuns = out
    state.perf.bestRef = ns.db.bestRuns
    state.perf.bestDirty = false
    return out
end

function Tracker.ClearBestRun(key, row)
    if ns.db and ns.db.bestRuns and key then
        ns.Routes.Clear(key, row)
        state.perf.bestDirty = true
        state.emitTrackerUpdated()
    end
end

local function setSkipped(hist, skip, snapshot)
    if not ns.Routes.SetSkipped(hist, skip, snapshot) then return end
    if skip then
        hist.kept = { pb = hist.pb, delta = hist.delta, isNewPB = hist.isNewPB }
        hist.pb, hist.delta, hist.isNewPB = nil, nil, false
        pbFlashUntil = 0
    elseif type(hist.kept) == "table" then
        hist.pb, hist.delta, hist.isNewPB = hist.kept.pb, hist.kept.delta, hist.kept.isNewPB
        hist.kept = nil
    end
end

-- Take a listed run out of the best times by hand, or put it back.
function Tracker.ToggleRunSkipped(hist)
    local status = ns.Routes.Status(hist)
    if not status then return false end
    local skip = status ~= "skip"
    local exit = state.perf.quietExit
    local pending = exit and exit.rev == ns.Routes.rev and ns.Now() - exit.door <= 10
    if pending and exit.routes and hist.key == exit.hist.key then
        -- Apply the click to both possible outcomes of this transfer.
        if hist == exit.hist then
            setSkipped(exit.prior, skip, exit.routes)
        else
            ns.Routes.SetSkipped(hist, skip, exit.routes)
        end
    end
    setSkipped(hist, skip)
    ns.RouteValues.Assign(hist.key)
    if pending then exit.rev = ns.Routes.rev end
    state.perf.bestDirty = true
    state.emitTrackerUpdated()
    return true
end

function Tracker.GetRunHistory()
    if not ns.db or type(ns.db.runHistory) ~= "table" then return {} end
    local src = ns.db.runHistory
    if not state.perf.histDirty and state.perf.histRef == src and state.perf.histLen == #src and state.perf.histHead == src[1] then
        return state.perf.runHist
    end
    local out, n = {}, 0
    for i = 1, #src do
        local rec = src[i]
        if type(rec) == "table" and ns.PlainNum(rec.duration) then
            n = n + 1
            out[n] = rec
        end
    end
    state.perf.runHist = out
    state.perf.histRef, state.perf.histLen, state.perf.histHead = src, #src, src[1]
    state.perf.histDirty = false
    return out
end

function Tracker.ClearRunHistory()
    if not ns.db then ns.InitDB() end
    ns.db.runHistory = {}
    ns.db.zfArchive = nil
    for _, slot in ipairs(ns.db.lockouts) do slot.partial = nil end
    state.perf.histDirty = true
    state.emitTrackerUpdated()
end
