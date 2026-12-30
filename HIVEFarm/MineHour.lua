-- The hour uses server seconds, including lockouts, resets and breaks.
-- Credits stay at their loot second, and an open hour settles once 60 real
-- minutes have passed even without another run after the 5/h limit.
local _, ns = ...
local Hour = {}
ns.MineHour = Hour
local HOUR = 3600
local max, min = math.max, math.min

local function hasCoinAfter(coins, after)
    for at in pairs(coins) do
        if at > after then return true end
    end
    return false
end

local function checkedAt(w)
    if w.checked ~= nil then return w.checked end
    -- Legacy saved windows had no checked field; ones already past their
    -- first full hour were checked through stop, earlier ones never were.
    return w.stop >= w.first and w.stop or 0
end

local function originReady(w)
    if w.origin ~= nil then return w.origin + HOUR end
    return w.stop < w.first and w.first or 0
end

local function horizon(w)
    if w.closed then return w.stop end
    return max(w.stop, checkedAt(w))
end
Hour.Horizon = horizon

local function hasOverlap(w, start)
    local cutoff = start - HOUR
    for at in pairs(w.coins) do if at > cutoff then return true end end
    local missingCutoff = max(w.first, start - HOUR + 1) - HOUR
    for at in pairs(w.missing) do if at >= missingCutoff then return true end end
    return false
end

local function lastPendingEnd(w, ready)
    local last = ready
    for at in pairs(w.coins) do
        if at + 1 > last then last = at + 1 end
    end
    for at in pairs(w.missing) do
        if at + HOUR + 1 > last then last = at + HOUR + 1 end
    end
    return last
end

function Hour.NextDue(w)
    if not w or w.closed or not next(w.coins) then return nil end
    local done, ready, due = checkedAt(w), originReady(w), nil
    if ready > done then due = ready end
    for at in pairs(w.coins) do
        if at >= done then
            local countAt = max(ready, at + 1)
            due = due and min(due, countAt) or countAt
        end
    end
    for at in pairs(w.missing) do
        local expire = max(ready, at + HOUR + 1)
        if expire > done and hasCoinAfter(w.coins, at) then
            due = due and min(due, expire) or expire
        end
    end
    return due
end

-- A retracted visit breaks the section. Keep only the earlier overlap if
-- it can still be completed by late prices from before the withdrawn run.
function Hour.Close(w, cutoff)
    if not w or w.first > cutoff or not next(w.missing) then return end
    for at in pairs(w.missing) do if at >= cutoff then w.missing[at] = nil end end
    if not next(w.missing) then return end
    for at in pairs(w.coins) do if at >= cutoff then w.coins[at] = nil end end
    w.closed, w.stop, w.checked = true, cutoff, nil
    return w
end

-- Sweep changes in the sum for [end - 3600, end). At second t a drop
-- first counts at t+1 and falls out at t+3601. A gap leaving the window
-- can reveal a maximum even without another drop that second.
local function changes(rows, first, last, times)
    local value, delta = 0, {}
    for at, amount in pairs(rows) do
        if at >= first - HOUR and at < last then
            local add, remove = at + 1, at + HOUR + 1
            if add <= first then
                value = value + amount
            else
                times[add] = true
                delta[add] = (delta[add] or 0) + amount
            end
            if remove <= last then
                times[remove] = true
                delta[remove] = (delta[remove] or 0) - amount
            end
        end
    end
    return value, delta
end

local function improve(target, coins, t)
    if coins <= 0 then return end
    if not target.bestCopper or coins > target.bestCopper or (coins == target.bestCopper and t < target.bestEnd) then
        target.bestCopper, target.bestEnd = coins, t
    end
end

function Hour.Check(book, first, last)
    local w = book.window
    if not w then return end
    first, last = max(w.first, first), min(horizon(w), last)
    if first > last then return end
    local times = {}
    local coins, credit = changes(w.coins, first, last, times)
    local gaps, missing = changes(w.missing, first, last, times)
    local ends = { first }
    for t in pairs(times) do ends[#ends + 1] = t end
    table.sort(ends)
    for _, t in ipairs(ends) do
        coins = coins + (credit[t] or 0)
        gaps = gaps + (missing[t] or 0)
        if gaps == 0 then
            improve(book, coins, t)
            -- A late price may complete an older hour, which must survive
            -- if the current visit is later withdrawn.
            if book.last and t <= book.last.cutoff then improve(book.last, coins, t) end
        end
    end
end

function Hour.Trim(w)
    -- Normally keep one overlapping hour. For an outstanding price or
    -- roll, retain its left overlap for up to another hour. Older receipts
    -- can still increase lifetime gold but cannot invent a missing window.
    local edge = horizon(w)
    local first = edge + 1
    for at in pairs(w.missing) do first = min(first, at + 1) end
    first = max(first, edge - HOUR + 1, w.first)
    w.first = first
    local cutoff = first - HOUR
    for at in pairs(w.coins) do if at < cutoff then w.coins[at] = nil end end
    for at in pairs(w.missing) do if at < cutoff then w.missing[at] = nil end end
end

function Hour.Settle(book, now, keepFirst)
    local w = book.window
    if not w or w.closed then return false end
    local due = Hour.NextDue(w)
    if not due or now < due then return false end
    local prevCopper, prevEnd = book.bestCopper, book.bestEnd
    if w.origin == nil then w.origin = originReady(w) - HOUR end
    local ready = originReady(w)
    local target = next(w.missing) ~= nil and min(now, lastPendingEnd(w, ready)) or now
    w.checked = max(checkedAt(w), target)
    Hour.Check(book, w.first, target)
    if not keepFirst then Hour.Trim(w) end
    if not next(w.coins) and not next(w.missing) and w.checked >= ready then
        book.window = nil
    end
    return book.bestCopper ~= prevCopper or book.bestEnd ~= prevEnd
end

function Hour.Prune(book, now)
    local w = book.window
    if not w or w.closed or next(w.missing) ~= nil then return end
    if checkedAt(w) >= originReady(w) and now >= originReady(w) and not hasOverlap(w, now) then
        book.window = nil
    end
end

function Hour.Extend(book, start, stop)
    local w = book.window
    if w and not w.closed and start >= w.stop then
        if start >= horizon(w) then
            Hour.Settle(book, start)
            w = book.window
            if w and start >= originReady(w) and not hasOverlap(w, start) then
                w = nil
            end
        end
    else
        w = nil
    end
    if not w then
        book.section = (book.section or 0) + 1
        w = { origin = start, first = start + HOUR, stop = start, checked = 0, coins = {}, missing = {} }
        book.window = w
    end
    local edge = horizon(w)
    local from = start < edge and max(w.first, start + 1) or edge + 1
    w.stop = stop
    return w, from
end

function Hour.Finish(book, from, stop)
    local w = book.window
    if not w then return end
    if stop >= w.first then
        if w.origin == nil then w.origin = originReady(w) - HOUR end
        w.checked = max(checkedAt(w), stop)
    end
    Hour.Check(book, from, stop)
    Hour.Trim(w)
    if not next(w.coins) and not next(w.missing) and checkedAt(w) >= originReady(w) then
        book.window = nil
    end
end
