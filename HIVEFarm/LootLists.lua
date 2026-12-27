-- Two independent, lazy views of the same session rows. Never put indexes in SavedVariables.
local _, ns = ...
local Tracker, state = ns.Tracker, ns.TrackerState

local function sortItemsByValue(a, b)
    if (a.totalValue or 0) ~= (b.totalValue or 0) then
        return (a.totalValue or 0) > (b.totalValue or 0)
    end
    if (a.lastAt or 0) ~= (b.lastAt or 0) then return (a.lastAt or 0) > (b.lastAt or 0) end
    return tostring(a.key) < tostring(b.key)
end

-- One corpse can fill several rows in the same second, so the running number decides.
local function sortItemsByLatest(a, b)
    if (a.lastAt or 0) ~= (b.lastAt or 0) then return (a.lastAt or 0) > (b.lastAt or 0) end
    if (a.lastSerial or 0) ~= (b.lastSerial or 0) then return (a.lastSerial or 0) > (b.lastSerial or 0) end
    return sortItemsByValue(a, b)
end
local value = { less = sortItemsByValue, revision = 0 }
local latest = { less = sortItemsByLatest }

local function indexRows(view)
    local pos, out = view.positions, view.rows
    for i = 1, #out do pos[out[i]] = i end
    view.searched = false
end

local function rows(view)
    local s = state.ensureSession()
    if view.session == s then return view.rows end
    local out, positions = {}, {}
    for _, entry in pairs(s.items) do
        if entry.count > 0 then out[#out + 1] = entry end
    end
    if #out > 1 then table.sort(out, view.less) end
    view.rows, view.positions, view.session, view.indexed = out, positions, s, false
    indexRows(view)
    if view == value then value.revision, value.change = value.revision + 1, nil end
    return out
end

function Tracker.GetSortedItems() return rows(value) end
function Tracker.GetLatestItems() return rows(latest) end

-- Only callers holding the current view may use its indexes. A rebuild
-- or session reset drops both the rows and their positions together.
-- A single edit of the value list can also move one row across a visible boundary.
function Tracker.ItemPositions(list)
    local view = list == value.rows and value or list == latest.rows and latest
    if not view or not list then return end
    -- Once a reader holds this map, keep it exact for the rest of the session.
    -- Until then only the row being edited ever needs to know its position.
    if not view.indexed then
        indexRows(view)
        view.indexed = true
    end
    return view.positions, view.revision, view.change
end

-- A long move can leave hints stale until the first reader needs the map.
-- Look up by identity (the sort keys have changed). Never scan repeatedly
-- after a single shift, even when many unchanged rows get a price update.
local function locate(view, entry, old)
    local out = view.rows
    if out[old + 1] == entry then return old + 1 end
    if out[old - 1] == entry then return old - 1 end
    if view.searched then
        indexRows(view)
        return view.positions[entry]
    end
    view.searched = true
    for j = #out, 1, -1 do
        if out[j] == entry then return j end
    end
end

-- The old row splits the array into two sorted ranges. Search only the
-- range it entered, then move the intervening rows without comparing again.
local function move(view, entry)
    if view.session ~= ns.db.session then return end
    local out, pos, less = view.rows, view.positions, view.less
    local old = pos[entry]
    if old and out[old] ~= entry then
        old = locate(view, entry, old)
        pos[entry] = old
    end
    if entry.count <= 0 then
        if old then
            table.remove(out, old)
            pos[entry] = nil
            if view.indexed then
                for j = old, #out do pos[out[j]] = j end
            end
        end
        return
    end
    local i = old or #out + 1
    local lo, hi
    if i > 1 and less(entry, out[i - 1]) then
        lo, hi = 1, i - 1
    elseif i < #out and less(out[i + 1], entry) then
        lo, hi = i + 1, #out
    else
        if not old then out[i], pos[entry] = entry, i end
        return
    end
    if hi < i and less(entry, out[1]) then hi = 1 end
    while lo < hi do
        local mid = math.floor((lo + hi) / 2)
        local neighbor = out[mid < i and mid or mid + 1]
        if less(neighbor, entry) then lo = mid + 1 else hi = mid end
    end
    local step = lo < i and -1 or 1
    local distance = (lo - i) * step
    if distance <= 8 then
        for j = i, lo - step, step do
            local neighbor = out[j + step]
            out[j], pos[neighbor] = neighbor, j
        end
        out[lo], pos[entry] = entry, lo
        return
    elseif not old then
        table.insert(out, lo, entry)
    elseif distance > #out - (lo > i and lo or i) then
        -- For a long move near the tail, let Lua shift the array in C.
        table.remove(out, old)
        table.insert(out, lo, entry)
    else
        for j = i, lo - step, step do out[j] = out[j + step] end
        out[lo] = entry
    end
    if view.indexed then
        for j = i, lo - step, step do pos[out[j]] = j end
    else view.searched = false end
    pos[entry] = lo
end

function state.rowChanged(entry)
    state.perf.spotLoot = nil
    if value.session == ns.db.session then
        move(value, entry)
        -- false marks a single removal without keeping the removed row alive.
        value.revision, value.change = value.revision + 1, entry.count > 0 and entry or false
    end
    move(latest, entry)
end

function state.clearLists()
    state.perf.spotLoot = nil
    value.session, value.positions, value.rows, value.change = nil, nil, nil, nil
    latest.session, latest.positions, latest.rows = nil, nil, nil
end

-- Archived prices also wait for item events. They survive New independently
-- of the live index, which contains only keys for the current character(s).
local pending, empty = {}, {}
function state.waitForPrice(entry)
    local id = entry.id
    local bucket = pending[id]
    if not bucket then bucket = {}; pending[id] = bucket end
    bucket[entry.key] = entry
end

function state.forgetPrice(entry)
    local bucket = pending[entry.id]
    if bucket then
        bucket[entry.key] = nil
        if not next(bucket) then pending[entry.id] = nil end
    end
end

function state.hasWaitingRows(id) return pending[id] ~= nil end
function state.waitingRows(id) return pending[id] or empty end

function state.releaseSession()
    pending = {}
    state.clearLists()
    state.perf.statsScratch = {}
    ns.Emit("SESSION_RELEASED")
end
