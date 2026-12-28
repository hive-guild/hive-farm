-- The hour uses server seconds, including the time outside between two resets.
-- Only a confirmed exit advances the right edge. Credits can arrive late but
-- never move to a later second, including when a previous visit is extended.
local _, ns = ...
local Hour = {}
ns.MineHour = Hour
local HOUR, GAP = 3600, 900
local max, min = math.max, math.min

function Hour.Extend(book, start, stop)
    local w = book.window
    if not w or w.closed or start < w.stop or start - w.stop > GAP then
        book.section = (book.section or 0) + 1
        w = { first = start + HOUR, stop = start, coins = {}, missing = {} }
        book.window = w
    end
    local from = w.stop + 1
    w.stop = stop
    return w, from
end

-- A retracted visit breaks the section. Keep only the earlier overlap if
-- it can still be completed by late prices from before the withdrawn run.
function Hour.Close(w, cutoff)
    if not w or w.first > cutoff or not next(w.missing) then return end
    for at in pairs(w.missing) do if at >= cutoff then w.missing[at] = nil end end
    if not next(w.missing) then return end
    for at in pairs(w.coins) do if at >= cutoff then w.coins[at] = nil end end
    w.closed, w.stop = true, cutoff
    return w
end

-- Death, a short partial run or a logout can leave a visit open. Keep
-- separate sections until that visit is confirmed and can be published.
function Hour.Resume(open, left, now)
    if not left or now - left <= GAP then return end
    local breaks = open.breaks or {}
    breaks[#breaks + 1] = { left = left, resume = now }
    open.breaks = breaks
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
    if not target.bestCopper or coins > target.bestCopper or (coins == target.bestCopper and t < target.bestEnd) then
        target.bestCopper, target.bestEnd = coins, t
    end
end

function Hour.Check(book, first, last)
    local w = book.window
    if not w then return end
    first, last = max(w.first, first), min(w.stop, last)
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

function Hour.Finish(book, from, stop, breaks)
    local w = book.window
    if breaks then
        for _, split in ipairs(breaks) do
            Hour.Check(book, from, split.left or split.logout)
            w.first = split.resume + HOUR
            from = w.first
        end
    end
    Hour.Check(book, from, stop)
    Hour.Trim(w)
end

function Hour.Trim(w)
    -- Normally keep one overlapping hour. For an outstanding price or
    -- roll, retain its left overlap for up to another hour. Older receipts
    -- can still increase lifetime gold but cannot invent a missing window.
    local first = w.stop + 1
    for at in pairs(w.missing) do first = min(first, at + 1) end
    first = max(first, w.stop - HOUR + 1, w.first)
    w.first = first
    local cutoff = first - HOUR
    for at in pairs(w.coins) do if at < cutoff then w.coins[at] = nil end end
    for at in pairs(w.missing) do if at < cutoff then w.missing[at] = nil end end
end
