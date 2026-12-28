-- Only the bounded run history records a verified character. Zone totals
-- span characters, and the character closing a session need not be its farmer.
local _, ns = ...
local History = {}
ns.MineHistory = History

local function whole(n)
    return ns.PlainNum(n) and n >= 0 and n < 2 ^ 53 and n == math.floor(n)
end

-- Seed the character's very first book once, before its initial silent
-- snapshot. No per-drop times survive here, so no hourly record can be inferred.
function History.Seed(book, owner)
    if not ns.PlainStr(owner) or not owner:match("^Player%-%d+%-%x+$") then return end
    local seen, now = {}, ns.Now()
    for i = 1, math.min(20, #ns.db.runHistory) do
        local h = ns.db.runHistory[i]
        if type(h) == "table" and h.owner == owner and h.instanceID == 209
            and whole(h.visit) and h.visit > 0 and not seen[h.visit] then
            -- The newest copy of a visit supersedes any previous leg, even
            -- when that last leg disqualifies the visit.
            seen[h.visit] = true
            -- A reopened row is still changing. The current leg began
            -- before consent, so the combined visit cannot be observed.
            local active = ns.db.run
            if not (active and active.owner == owner and active.visit == h.visit)
                and not h.unverifiedOwner and h.measured == true and not h.missedActivity and not h.partial and not h.excludedFromStats
                and whole(h.at) and h.at <= now and whole(h.duration) and h.duration > 0 and h.duration <= h.at
                and whole(h.confirmed) and whole(h.copper) and h.confirmed <= h.copper
                and book.copper + h.confirmed <= 1e13 and book.seconds + h.duration <= now then
                book.runs = book.runs + 1
                book.seconds = book.seconds + h.duration
                book.copper = book.copper + h.confirmed
                -- A return can invalidate or extend the newest visit. Keep
                -- just its contribution, never infer an old hourly window.
                if not book.last then
                    book.last = { visit = h.visit, duration = h.duration, copper = h.confirmed, pending = 0, cutoff = 0 }
                end
            end
        end
    end
    if book.runs > 0 then book.rev = book.rev + 1 end
end
