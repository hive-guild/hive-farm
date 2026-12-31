-- Optional, local Zul'Farrak ledger. Only Guild Tools knows the guild and
-- whether to share. Nothing here sends messages or changes Farm's prices.
local _, ns = ...
local Mine, Hour = {}, ns.MineHour
ns.Mine = Mine
local ZF, MAX_PENDING = 209, 256
local floor, min, max = math.floor, math.min, math.max
local character, book, listener, binding, consent
local candidate, delayed, parked, settleTimer, settleAt
local function snapshot()
    return {
        v = 1, zone = ZF, rev = book.rev, copper = book.copper,
        seconds = book.seconds, runs = book.runs, bestCopper = book.bestCopper,
        bestEnd = book.bestEnd, pending = book.pending > 0 and book.pending or nil,
    }
end

function Mine.Shared()
    if listener and book.runs > 0 then return snapshot() end
end

local function changed()
    book.rev = book.rev + 1
    if listener then pcall(listener, snapshot()) end
end

local function cancelSettle()
    settleTimer, settleAt = nil, nil
end

local function interrupt()
    cancelSettle()
    book.window, book.open, book.last = nil, nil, nil
    candidate, delayed, parked, book.heldExit = nil, nil, nil, nil
end

local function validTime(t)
    return ns.PlainNum(t) and t > 0 and t == floor(t)
end

local function isIdleOpen(open)
    return open == nil
        or open.partial == true
        or (not open.active and not open.left and not next(open.coins) and #open.waiting == 0 and not open.rolls)
end

local function canSettle()
    return book ~= nil and listener ~= nil and parked == nil and delayed == nil
        and isIdleOpen(book.open) and ns.Tracker.PendingVisit() == nil
end

local function settleWindow(now, notify)
    if not validTime(now) then return false end
    local keepFirst = book.open ~= nil and book.open.partial == true
    local updated = Hour.Settle(book, now, keepFirst)
    if not keepFirst then Hour.Prune(book, now) end
    if book.open and not book.open.partial and book.open.started < now then
        book.open.started = now
    end
    if updated then
        if notify then changed() else book.rev = book.rev + 1 end
    end
    return updated
end

local function settleNow(notify)
    if not canSettle() then return false end
    return settleWindow(ns.Now(), notify)
end

local function scheduleSettle()
    if book == nil or listener == nil or parked ~= nil or delayed ~= nil
        or not isIdleOpen(book.open) then
        settleTimer, settleAt = nil, nil
        return
    end
    local due = Hour.NextDue(book.window)
    if not due then settleTimer, settleAt = nil, nil; return end
    local now = ns.Now()
    if not validTime(now) then settleTimer, settleAt = nil, nil; return end
    if ns.Tracker.PendingVisit() == nil and now >= due then
        settleTimer, settleAt = nil, nil
        settleNow(true)
        scheduleSettle()
        return
    end
    local target = ns.Tracker.PendingVisit() ~= nil and max(due, now + 2) or due
    if settleTimer and settleAt == target then return end
    local token = {}
    settleTimer, settleAt = token, target
    local delay = max(1, target - now)
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(delay, function()
            if settleTimer ~= token then return end
            settleTimer, settleAt = nil, nil
            if book == nil or listener == nil or parked ~= nil or delayed ~= nil
                or not isIdleOpen(book.open) then return end
            if ns.Tracker.PendingVisit() ~= nil then
                scheduleSettle()
                return
            end
            local t = ns.Now()
            if validTime(t) and t < due then
                scheduleSettle()
                return
            end
            settleNow(true)
            scheduleSettle()
        end)
    end
end

local function amount(link, qty)
    -- Query the exact item string. Falling back to a base ID could price a
    -- different variant. The regular metadata helper also requests cold data.
    local meta = ns.Prices.GetItemMeta(link)
    if meta and meta.vendorKnown then return meta.sellPrice * qty end
end

local function add(coins, at, copper)
    if copper > 0 then coins[at] = (coins[at] or 0) + copper end
end

local function gap(w, at, delta)
    local n = (w.missing[at] or 0) + delta
    w.missing[at] = n > 0 and n or nil
end

local function waitForPrice(item, section)
    book.pending = book.pending + 1
    local last = book.last
    if last and item.visit == last.visit then last.pending = last.pending + 1 end
    -- Even if data never arrives, retain the gap rather than crediting
    -- zero or growing SavedVariables without bound.
    if #book.waiting < MAX_PENDING then
        item.section = section or book.section
        book.waiting[#book.waiting + 1] = item
    end
end

local function pricesReady(id)
    local from, to, resolved
    for i = #book.waiting, 1, -1 do
        local item = book.waiting[i]
        if not id or id == item.id then
            local copper = amount(item.link, item.qty)
            if copper then
                table.remove(book.waiting, i)
                book.pending, book.copper = book.pending - 1, book.copper + copper
                local last = book.last
                if last and item.visit == last.visit then last.pending, last.copper = last.pending - 1, last.copper + copper end
                resolved = true
                local w, at = book.window, item.at
                if w and item.section == book.section and w.missing[at] then
                    add(w.coins, at, copper)
                    gap(w, at, -1)
                    from = min(from or at + 1, at + 1)
                    to = max(to or at + 3600, at + 3600)
                end
            end
        end
    end
    if from then Hour.Check(book, from, to) end
    if canSettle() and settleWindow(ns.Now(), false) then resolved = true end
    if resolved then changed() end
    scheduleSettle()
end

function Mine.ItemData(id)
    if not listener then return end
    local open = book.open
    if open then
        for i = #open.waiting, 1, -1 do
            local item = open.waiting[i]
            if item.id == id then
                local copper = amount(item.link, item.qty)
                if copper then
                    add(open.coins, item.at, copper)
                    table.remove(open.waiting, i)
                end
            end
        end
    end
    if #book.waiting > 0 then pricesReady(id) end
end

local function begin(visit, started)
    return { visit = visit, started = started, coins = {}, waiting = {} }
end

local function start(run, at)
    cancelSettle()
    local open, last = book.open, book.last
    if open and open.visit == run.visit and run.continuation then
        open.resumedLeft = { left = open.left, at = at }
        open.left, open.partial = nil, nil
        return
    end
    if open and (open.partial or isIdleOpen(open)) then
        book.open = nil
    elseif open and open.active then
        interrupt()
    end
    if run.continuation and (not last or last.visit ~= run.visit) then interrupt(); return end
    if not validTime(at) then interrupt(); return end
    if not book.open and parked == nil and Hour.Settle(book, at) then
        if listener then changed() else book.rev = book.rev + 1 end
    end
    book.open = begin(run.visit, at)
    scheduleSettle()
end

function Mine.Start(run, at)
    if not book or run.instanceID ~= ZF or not run.visit then return end
    if delayed then delayed() end
    if listener then
        start(run, at)
    else
        -- Returning subscribers can bind after PLAYER_ENTERING_WORLD.
        -- Never start retroactively after an unobserved pull.
        candidate = { run = run, at = at }
    end
end

function Mine.Activity(run)
    if not book then return end
    if not listener then
        -- An alt reset can close the parked visit before the guild has
        -- been confirmed. Only the new, unobserved copy is incomplete.
        if book.heldExit then
            book.heldExit.breakAfter, candidate = true, nil
        else
            local now = ns.Now()
            if validTime(now) and Hour.Settle(book, now) then book.rev = book.rev + 1 end
            interrupt()
        end
        return
    end
    local open = book.open
    if open and open.visit == run.visit then
        open.active = true
        cancelSettle()
        if run.sessionPaused or not ns.db.session.running then open.missed = true end
    end
end

-- The timer can stop at a door without producing a history row. Keep the
-- first exit even if the player logs out or gives up during a corpse run.
function Mine.Leave(run, now)
    local open = book and book.open
    if open and run.visit == open.visit then open.left = open.left or now end
end

function Mine.Discard(run, allowActive)
    if candidate and candidate.run == run then candidate = nil end
    local open = book and book.open
    if not open or run.visit ~= open.visit then return end
    if allowActive or not open.active then
        book.open = nil
        scheduleSettle()
    end
end

function Mine.Partial(run)
    local open = book and book.open
    if open and run.visit == open.visit then
        open.partial = true
        scheduleSettle()
    end
end

function Mine.Reset()
    local open = book and book.open
    if open and (open.partial or (isIdleOpen(open) and (not ns.db.run or ns.db.run.visit ~= open.visit))) then
        book.open = nil
        scheduleSettle()
    end
end

function Mine.MapResolved()
    scheduleSettle()
end

function Mine.Resume(run, now)
    local open = book and book.open
    if open and run.visit == open.visit then
        open.resumedLeft = { left = open.left or run.loggedOutAt, at = now }
        open.left = nil
    end
end

-- After a login in a possibly reset dungeon, the visit so far steps aside
-- without being counted. Tracker keeps it next to the run that replaces it.
function Mine.Part(run)
    local open = book and book.open
    if not open or run.visit ~= open.visit then return end
    book.open = nil
    parked = open
    return open
end

-- Whatever interrupted the second half in the meantime (a pull before the
-- guild is known, sharing switched off) also rules out the first.
local function secondHalf(run)
    local open = book and book.open
    if open and open.visit == run.visit then return open end
end

function Mine.Join(run, before)
    if parked == before then parked = nil end
    local open = secondHalf(run)
    if not open then
        if before and candidate and candidate.run == run then book.open, candidate = before, nil end
        return
    end
    if not before then interrupt(); return end
    for at, copper in pairs(before.coins) do add(open.coins, at, copper) end
    for _, item in ipairs(before.waiting) do open.waiting[#open.waiting + 1] = item end
    for at, count in pairs(before.rolls or {}) do
        open.rolls = open.rolls or {}
        add(open.rolls, at, count)
    end
    open.resumedLeft = open.resumedLeft or before.resumedLeft
    open.started = before.started
    open.active, open.missed = open.active or before.active, open.missed or before.missed
end

local function heldExit(hist)
    return {
        visit = hist.visit, duration = hist.duration, at = hist.at, measured = hist.measured,
        missedActivity = hist.missedActivity, unverifiedOwner = hist.unverifiedOwner, partial = hist.partial,
    }
end

-- Hold uncertain drops on the tracker's own transient map record. A
-- discarded portal, different destination or changed binding drops them.
function Mine.ResolveMap(pending, run)
    if not book or run.instanceID ~= ZF then return end
    if pending.skipMine then
        local now = ns.Now()
        if validTime(now) and Hour.Settle(book, now) then book.rev = book.rev + 1 end
        interrupt()
        return
    end
    if not pending.doorOnly then Mine.Activity(run) end
    if book.open and run.visit == book.open.visit and not pending.doorOnly and not pending.measured and not pending.started then
        book.open.missed = true
    end
    local held = pending.mine
    if not held or held.consent ~= consent or not listener or not book.open or run.visit ~= book.open.visit then return end
    local open = book.open
    for at, copper in pairs(held.coins) do add(open.coins, at, copper) end
    for _, item in ipairs(held.waiting) do open.waiting[#open.waiting + 1] = item end
end

local function destination()
    if not listener then return end
    local pending = ns.Tracker.PendingVisit()
    if pending then
        local held = pending.mine
        if not held or held.consent ~= consent then
            held = begin(nil, pending.since)
            held.consent = consent
            pending.mine = held
        end
        return held
    end
    local run, open = ns.db.run, book.open
    if open and run and run.visit == open.visit and not run.corpsePaused then return open end
end

local function capture(open, at, copper, link, id, qty)
    if not validTime(at) or at < open.started then interrupt(); return end
    if open == book.open then cancelSettle() end
    if copper then
        add(open.coins, at, copper)
    else
        open.waiting[#open.waiting + 1] = { at = at, link = link, id = id, qty = qty }
    end
end

function Mine.Roll(roll, now)
    if not listener or ns.Lockouts.IsItemLoot() then return end
    local open = destination()
    if not open or not open.visit then return end
    -- Only counts per second survive reload. A roll handle is transient
    -- and cannot prove that a later chat line belongs to this visit.
    open.rolls = open.rolls or {}
    add(open.rolls, now, 1)
    roll.mine = { open = open, at = now, consent = consent }
end

-- A group receipt can come after the portal or during the next copy.
-- Its time and identity were fixed when the roll opened.
local function settleRoll(source, link, id, qty)
    if not book or source.consent ~= consent or (link and not listener) then return end
    local at, open = source.at, source.open
    if open == book.open then
        local count = open.rolls[at]
        open.rolls[at] = count > 1 and count - 1 or nil
        if link then capture(open, at, amount(link, qty), link, id, qty) end
        return
    end
    if not source.section or source.visit.withdrawn then return end
    book.pending = book.pending - 1
    source.visit.pending = source.visit.pending - 1
    local w = book.window
    local overlap = w and source.section == book.section and w.missing[at]
    local copper = not link and 0 or amount(link, qty)
    if copper then
        book.copper = book.copper + copper
        source.visit.copper = source.visit.copper + copper
        if overlap then
            add(w.coins, at, copper)
            gap(w, at, -1)
        end
    else
        -- The same gap now awaits an item price instead of a receipt.
        waitForPrice({ at = at, id = id, link = link, qty = qty, visit = open.visit }, source.section)
        return
    end
    if overlap then Hour.Check(book, at + 1, at + 3600) end
    if canSettle() then settleWindow(ns.Now(), false) end
    changed()
    scheduleSettle()
end

function Mine.CancelRoll(roll)
    if roll.mine and not roll.won then
        local source = roll.mine
        roll.mine = nil
        settleRoll(source)
    end
end

function Mine.Loot(link, id, qty, followup, copper)
    if followup then
        if followup.mine then
            local source = followup.mine
            followup.mine = nil
            settleRoll(source, link, id, qty)
        end
        return
    end
    if ns.Lockouts.IsItemLoot() then return end
    local open = destination()
    if open then capture(open, ns.Now(), copper or amount(link, qty), link, id, qty) end
end

-- Only the most recent copy can be reopened. Keep its exact contribution
-- and the previous maximum, including late receipts for earlier visits.
local function withdraw(last)
    last.withdrawn = true
    book.runs, book.seconds = book.runs - 1, book.seconds - last.duration
    book.copper, book.pending = book.copper - last.copper, book.pending - last.pending
    book.bestCopper, book.bestEnd = last.bestCopper, last.bestEnd
    for i = #book.waiting, 1, -1 do
        if book.waiting[i].visit == last.visit then table.remove(book.waiting, i) end
    end
    local prior = Hour.Close(book.window, last.cutoff)
    interrupt()
    book.window = prior
    changed()
end

local function commit(hist)
    local open, last = book.open, book.last
    local duration, stop = hist.duration, open.left or hist.at
    local previous = last and last.visit == open.visit and last.duration or 0
    -- Farm's session labels a continued run partial after New or a manual
    -- pause. The Mine has the earlier active leg. A quiet return can
    -- extend the clock too, provided no pull was missed.
    local covered = previous > 0 and not open.missed
    local incomplete = (not hist.measured and not covered) or hist.missedActivity or hist.unverifiedOwner
    if previous > 0 and incomplete then withdraw(last); return end
    if incomplete or hist.partial or not validTime(stop)
        or stop < open.started or duration <= previous then interrupt(); return end
    if previous == 0 then
        if book.window and not book.window.closed and open.started >= Hour.Horizon(book.window) then
            Hour.Settle(book, open.started)
        end
        last = { visit = open.visit, copper = 0, pending = 0, bestCopper = book.bestCopper, bestEnd = book.bestEnd,
            cutoff = book.window and min(Hour.Horizon(book.window), open.started) or 0 }
        book.last = last
    end
    local before = book.copper
    local w, from = Hour.Extend(book, open.started, stop)
    last.duration = duration
    book.runs = book.runs + (previous == 0 and 1 or 0)
    book.seconds = book.seconds + duration - previous
    for at, copper in pairs(open.coins) do
        book.copper = book.copper + copper
        add(w.coins, at, copper)
    end
    for _, item in ipairs(open.waiting) do
        local copper = amount(item.link, item.qty)
        if copper then
            book.copper = book.copper + copper
            add(w.coins, item.at, copper)
        else
            item.visit = open.visit
            waitForPrice(item)
            gap(w, item.at, 1)
        end
    end
    last.copper = last.copper + (book.copper - before)
    open.coins, open.waiting = nil, nil
    for _, roll in pairs(ns.TrackerState.rolls) do
        local source = roll.mine
        if source and source.open == open then
            if not roll.won and roll.expires < stop then
                Mine.CancelRoll(roll)
            else
                source.section, source.visit = book.section, last
                C_Timer.After(max(1, roll.expires - stop + 1), function()
                    if roll.mine == source then Mine.CancelRoll(roll) end
                end)
            end
        end
    end
    if open.rolls then
        for at, count in pairs(open.rolls) do
            gap(w, at, count)
            book.pending, last.pending = book.pending + count, last.pending + count
        end
        open.rolls = nil
    end
    book.open = nil
    open.resumedLeft, open.partial = nil, nil
    Hour.Finish(book, from, stop)
    changed()
    scheduleSettle()
end

-- The second half is a visit of its own. Count the first as of the logout.
function Mine.Renew(run, visit, hist, apart)
    local open, before = secondHalf(run), apart and apart.mine
    if parked == before then parked = nil end
    if before and hist and (open or (candidate and candidate.run == run)) then
        -- The login had already resumed it. That pause is not part of it.
        before.left = before.left or apart.left
        if before.resumedLeft and before.resumedLeft.at >= apart.since then
            before.left = before.resumedLeft.left or before.left
        end
        before.resumedLeft, before.partial = nil, nil
        book.open = before
        if open then parked = open end
        if listener then commit(hist) else book.heldExit = heldExit(hist) end
        if open then
            parked = nil
            if validTime(open.started) and Hour.Settle(book, open.started) then
                if listener then changed() else book.rev = book.rev + 1 end
            end
        end
    end
    if open then open.visit, book.open = visit, open end
    scheduleSettle()
end

ns.On("RUN_FINISHED", function(hist)
    if not book or hist.instanceID ~= ZF or hist.owner ~= ns.CharKey() then return end
    if not book.open or hist.visit ~= book.open.visit then return end
    -- RunTimer clears the active timer before emitting. A previous exit
    -- replayed during a return must not close that return or discard it.
    if ns.db.run and ns.db.run.visit == hist.visit then return end
    if not listener then
        book.heldExit = book.heldExit or heldExit(hist)
        return
    end
    local quiet = ns.TrackerState.perf.quietExit
    if quiet and quiet.hist == hist then
        -- A refusal may follow an immediate bounce outside. RunReview
        -- restores the previous duration during this transfer window.
        local open = book.open
        local function confirm()
            if delayed ~= confirm then return end
            delayed = nil
            if not book or book.open ~= open then return end
            if hist.duration > quiet.prior.duration and not hist.partial then commit(hist)
            elseif quiet.prior.partial then open.partial = true; scheduleSettle()
            else book.open = nil; scheduleSettle() end
        end
        delayed = confirm
        C_Timer.After(11, confirm)
    else
        commit(hist)
    end
end)

local function whole(n, limit)
    return ns.PlainNum(n) and n >= 0 and n <= limit and n == floor(n)
end

-- Only Guild Tools' own direct, local totals can restore a missing book.
-- Do not keep a reference to the caller's table or resume its time window.
local function restore(baseline)
    if not ns.Plain(baseline) or type(baseline) ~= "table" then return end
    local now = ns.Now()
    local copper, seconds, runs = baseline.copper, baseline.seconds, baseline.runs
    if not whole(copper, 1e13) or not whole(seconds, now) or not whole(runs, seconds) or runs == 0 then return end
    local best, at = baseline.bestCopper, baseline.bestEnd
    if ns.IsSecret(best) or ns.IsSecret(at) then return end
    if (best ~= nil or at ~= nil) and not (whole(best, copper) and whole(at, now) and at >= 3600) then return end
    book.rev, book.copper, book.seconds, book.runs = 1, copper, seconds, runs
    book.bestCopper, book.bestEnd = best, at
end

local function subscribe(scope, callback, restart, baseline)
    if not ns.PlainStr(scope) or scope == "" or type(callback) ~= "function" then return end
    local owner = ns.CharKey()
    if not owner:match("^Player%-%d+%-%x+$") then return end
    local db = ns.db
    db.mine = db.mine or {}
    character = character or { guilds = {} }
    db.mine[owner] = character
    -- A new callback for the same permission may still receive a late roll.
    -- A different guild or explicit opt-in must start at the next door.
    if restart == true or character.scope ~= scope then
        if book then interrupt() end
        consent = nil
    end
    consent = consent or {}
    character.scope = scope
    book = character.guilds[scope]
    if not book then
        book = { rev = 0, copper = 0, seconds = 0, runs = 0, pending = 0, waiting = {} }
        if ns.IsSecret(baseline) or baseline ~= nil then
            restore(baseline)
        elseif restart == true and not next(character.guilds) then
            ns.MineHistory.Seed(book, owner)
            -- The roster can arrive just after the very first entrance.
            -- A clean, unused door is still a fully observable visit.
            local run = db.run
            if run and run.instanceID == ZF and run.owner == owner and run.visit and not run.hadActivity
                and not run.continuation and not run.corpsePaused and not run.apart and not ns.Tracker.PendingVisit() then
                candidate = { run = run, at = run.resumedAt or ns.Now() }
            end
        end
        if db.zfArchive then db.zfArchive[owner] = nil end
        character.guilds[scope] = book
    end
    listener = nil
    local held = book.heldExit
    book.heldExit = nil
    if held and book.open and book.open.visit == held.visit then
        commit(held)
        if held.breakAfter then
            local t = ns.Now()
            if validTime(t) and Hour.Settle(book, t) then book.rev = book.rev + 1 end
            book.window, book.last = nil, nil
        end
    end
    -- Reconcile any orphaned open visit (e.g. legacy 1.14.2 bounce/partial or a
    -- reload during a quiet exit) when Tracker no longer holds that active run.
    if parked == nil and delayed == nil and book.open ~= nil then
        local active = db.run
        if not (active and active.visit == book.open.visit) then
            local hasPartial = false
            for _, slot in ipairs(db.lockouts or {}) do
                if slot.partial and slot.partial.visit == book.open.visit then
                    hasPartial = true
                    break
                end
            end
            if hasPartial then book.open.partial = true else book.open = nil end
        end
    end
    if candidate and candidate.run == db.run and not db.run.hadActivity then start(db.run, candidate.at) end
    candidate = nil
    local pending = ns.Tracker.PendingVisit()
    if pending and not pending.doorOnly and (not pending.mine or pending.mine.consent ~= consent) then pending.skipMine = true end
    pricesReady()
    if parked == nil and delayed == nil and isIdleOpen(book.open) and ns.Tracker.PendingVisit() == nil then
        settleWindow(ns.Now(), false)
    end
    local token = {}
    binding, listener = token, callback
    scheduleSettle()
    local function stop(revoke)
        if binding ~= token then return end
        cancelSettle()
        listener = nil
        if revoke == true then
            interrupt()
            binding, consent, book, character.scope = nil, nil, nil, nil
        end
    end
    local function read()
        if binding == token and listener then return snapshot() end
    end
    return stop, snapshot(), read
end

ns.On("LOGIN_DATA", function()
    character = ns.db.mine and ns.db.mine[ns.CharKey()]
    book = character and character.guilds[character.scope]
    HIVEFarmAPI = { v1 = { SubscribeZF = subscribe } }
end)
