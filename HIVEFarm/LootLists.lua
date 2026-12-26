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
local value = { less = sortItemsByValue }
local latest = { less = sortItemsByLatest }

local function rows(view)
    local s = state.ensureSession()
    if view.session == s then return view.rows end
    local out, positions = {}, {}
    for _, entry in pairs(s.items) do
        if entry.count > 0 then out[#out + 1] = entry end
    end
    if #out > 1 then table.sort(out, view.less) end
    for i, entry in ipairs(out) do positions[entry] = i end
    view.rows, view.positions, view.session = out, positions, s
    return out
end

function Tracker.GetSortedItems() return rows(value) end
function Tracker.GetLatestItems() return rows(latest) end

-- Move just this row. Most drops are either new or move straight to the front.
local function move(view, entry)
    if view.session ~= ns.db.session then return end
    local out, pos, less = view.rows, view.positions, view.less
    local i = pos[entry]
    if entry.count <= 0 then
        if i then
            table.remove(out, i)
            pos[entry] = nil
            for j = i, #out do pos[out[j]] = j end
        end
        return
    end
    i = i or #out + 1
    while i > 1 and less(entry, out[i - 1]) do
        out[i], pos[out[i - 1]] = out[i - 1], i
        i = i - 1
    end
    while i < #out and less(out[i + 1], entry) do
        out[i], pos[out[i + 1]] = out[i + 1], i
        i = i + 1
    end
    out[i], pos[entry] = entry, i
end

function state.rowChanged(entry)
    move(value, entry)
    move(latest, entry)
end

function state.clearLists()
    value.session, value.positions, value.rows = nil, nil, nil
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
    state.pendingItemLoads[id] = true
end

function state.forgetPrice(entry)
    local bucket = pending[entry.id]
    if bucket then
        bucket[entry.key] = nil
        if not next(bucket) then pending[entry.id] = nil end
    end
end

function state.waitingRows(id) return pending[id] or empty end

function state.releaseSession()
    pending = {}
    state.clearLists()
    state.perf.statsScratch = {}
    ns.Emit("SESSION_RELEASED")
end
