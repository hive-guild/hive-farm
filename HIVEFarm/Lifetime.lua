-- Lifetime and zone totals, including reset boundaries.
local _, ns = ...
local Tracker, state = ns.Tracker, ns.TrackerState
local floor = math.floor
local max = math.max

local function sortZonesTotal(a, b)
    if a.total ~= b.total then return a.total > b.total end
    if (a.runs or 0) ~= (b.runs or 0) then return (a.runs or 0) > (b.runs or 0) end
    return a.key < b.key
end

local function sortZonesGph(a, b)
    local av, bv = a.gph or 0, b.gph or 0
    if av ~= bv then return av > bv end
    return sortZonesTotal(a, b)
end

local function sortZonesSafeGph(a, b)
    local av, bv = a.safeGph or 0, b.safeGph or 0
    if av ~= bv then return av > bv end
    return sortZonesTotal(a, b)
end

local ZONE_SORTS = { total = sortZonesTotal, gph = sortZonesGph, safeGph = sortZonesSafeGph }

-- A rate can rise on the very first second and then fall as time passes.
-- Use the same tie breakers as a full refresh in either direction.
function Tracker.ZoneMoved(zones, i, mode)
    local before = ZONE_SORTS[mode]
    return (i > 1 and before(zones[i], zones[i - 1]))
        or (i < #zones and before(zones[i + 1], zones[i]))
end

function Tracker.GetLifetimeStats(now, instancesOnly, sortBy)
    local t = now or ns.Now()
    local lt = state.ensureLifetime()
    local snap = {
        elapsed = lt.elapsed or 0,
        rawCopper = lt.rawCopper or 0,
        vendorCopper = lt.vendorCopper or 0,
        ahEstCopper = lt.ahEstCopper or 0,
        pendingCount = lt.pendingCount or 0,
        repairCopper = lt.repairCopper or 0,
        consumableCopper = lt.consumableCopper or 0,
        zones = {},
    }
    for zk, z in pairs(lt.zones) do
        if type(z) == "table" then
            snap.zones[zk] = {
                key = zk,
                name = z.name or zk,
                isInstance = z.isInstance and true or false,
                rawCopper = z.rawCopper or 0,
                vendorCopper = z.vendorCopper or 0,
                ahEstCopper = z.ahEstCopper or 0,
                runs = z.runs or 0,
                elapsed = z.elapsed or 0,
                runSec = z.runSec or 0,
                measuredRuns = z.measuredRuns or 0,
                measuredCopper = z.measuredCopper or 0,
                measuredSec = z.measuredSec or 0,
            }
        end
    end
    state.accumulateSessionInto(snap, ns.db and ns.db.session, t)

    local pcfg = ns.db and ns.db.prices or {}
    local repairs = pcfg.deductRepairs and snap.repairCopper or 0
    local consumables = pcfg.deductConsumables and snap.consumableCopper or 0
    local costs = repairs + consumables
    local confirmed = snap.rawCopper + snap.vendorCopper
    local gross = snap.rawCopper + snap.vendorCopper + snap.ahEstCopper
    local total = gross - costs
    local avgGph = (snap.elapsed >= 60)
        and math.floor(total * 3600 / snap.elapsed + 0.5) or 0

    local zoneList, spotCount = {}, 0
    for _, z in pairs(snap.zones) do
        local zElapsed = z.elapsed or 0
        local zConfirmed = z.rawCopper + z.vendorCopper
        local zTotal = zConfirmed + z.ahEstCopper
        local visible = zTotal > 0 or (z.runs or 0) > 0
        if visible then spotCount = spotCount + 1 end
        if (not instancesOnly or z.isInstance) and visible then
            z.elapsed = zElapsed
            z.confirmed = zConfirmed
            z.total = zTotal
            z.gph = (zTotal > 0 and zElapsed >= 60)
                and math.floor(zTotal * 3600 / zElapsed + 0.5) or 0
            z.safeGph = (zConfirmed > 0 and zElapsed >= 60)
                and math.floor(zConfirmed * 3600 / zElapsed + 0.5) or 0
            -- Compare complete observations only, never live loot against finished-run counts.
            if z.isInstance and (z.measuredRuns or 0) > 0 then
                z.avgPerRun = math.floor(z.measuredCopper / z.measuredRuns + 0.5)
                z.avgRunSec = math.floor(z.measuredSec / z.measuredRuns + 0.5)
                local seconds = math.max(z.measuredSec, z.measuredRuns * 3600 / ns.FOREVER_CAP)
                z.capGph = math.floor(z.measuredCopper * 3600 / seconds + 0.5)
            end
            zoneList[#zoneList + 1] = z
        end
    end
    local mode = (sortBy == "gph" or sortBy == "safeGph") and sortBy or "total"
    table.sort(zoneList, ZONE_SORTS[mode])

    return {
        elapsed = snap.elapsed,
        rawCopper = snap.rawCopper,
        vendorCopper = snap.vendorCopper,
        ahEstCopper = snap.ahEstCopper,
        repairCopper = snap.repairCopper,
        consumableCopper = snap.consumableCopper,
        costs = costs,
        confirmed = confirmed,
        gross = gross,
        pendingCount = snap.pendingCount or 0,
        total = total,
        avgGph = avgGph,
        hasAH = snap.ahEstCopper > 0,
        zones = zoneList, spotCount = spotCount,
    }
end

local function ensureStatsTrim(s)
    if type(s.statsTrim) ~= "table" then
        s.statsTrim = {
            elapsed = 0,
            rawCopper = 0,
            repairCopper = 0,
            consumableCopper = 0,
            zoneElapsed = {},
            zoneRaw = {},
            zoneItems = {},
        }
    end
    local trim = s.statsTrim
    if type(trim.zoneElapsed) ~= "table" then trim.zoneElapsed = {} end
    if type(trim.zoneRaw) ~= "table" then trim.zoneRaw = {} end
    if type(trim.zoneItems) ~= "table" then trim.zoneItems = {} end
    return trim
end

local function flushRunningSessionForTrim(s, now)
    if type(s) ~= "table" or not s.running then return end
    if ns.PlainNum(s.resumedAt) and now >= s.resumedAt then
        s.elapsed = (s.elapsed or 0) + (now - s.resumedAt)
        s.resumedAt = now
    end
    local curKey = s.activeZoneKey
    state.flushActiveZoneTime(s, now)
    if curKey then
        s.activeZoneKey = curKey
        s.activeZoneSince = now
    end
end

local function detachRunStats(zoneKey)
    local function detach(r)
        if type(r) == "table" and (not zoneKey or (r.key and "inst:" .. r.key == zoneKey)) then r.excludedFromStats = true end
    end
    detach(ns.db.run)
    for _, r in pairs(ns.db.parkedRuns or {}) do detach(r) end
    for _, slot in ipairs(ns.db.lockouts) do detach(slot.partial) end
    for _, r in ipairs(ns.db.runHistory) do
        detach(r)
    end
end

function Tracker.ResetLifetime()
    if not ns.db then ns.InitDB() end
    local now = ns.Now()
    detachRunStats()
    ns.db.lifetime = {
        elapsed = 0,
        rawCopper = 0,
        vendorCopper = 0,
        ahEstCopper = 0,
        repairCopper = 0,
        consumableCopper = 0,
        zones = {},
    }
    -- Also trim the current active/paused session's accumulated contribution from stats
    -- without disrupting the live HUD/session itself (and prevent re-commit on session reset).
    local s = ns.db.session
    if type(s) == "table" then
        flushRunningSessionForTrim(s, now)
        local trim = {
            elapsed = s.elapsed or 0,
            rawCopper = s.rawCopper or 0,
            repairCopper = s.repairCopper or 0,
            consumableCopper = s.consumableCopper or 0,
            zoneElapsed = {},
            zoneRaw = {},
            zoneItems = {},
        }
        if type(s.zoneElapsed) == "table" then
            for zk, sec in pairs(s.zoneElapsed) do
                if ns.PlainNum(sec) and sec > 0 then trim.zoneElapsed[zk] = sec end
            end
        end
        if type(s.zoneRaw) == "table" then
            for zk, amt in pairs(s.zoneRaw) do
                if ns.PlainNum(amt) and amt > 0 then trim.zoneRaw[zk] = amt end
            end
        end
        if type(s.items) == "table" then
            for itemKey, entry in pairs(s.items) do
                local map = {}
                entry.soldByZone = nil
                if type(entry.zoneCounts) == "table" then
                    local sumZones = 0
                    for zk, cnt in pairs(entry.zoneCounts) do
                        if ns.PlainNum(cnt) and cnt > 0 then
                            map[zk] = cnt
                            sumZones = sumZones + cnt
                        end
                    end
                    local unz = math.max(0, (entry.count or 0) - sumZones)
                    if unz > 0 then map["__none__"] = unz end
                else
                    local zk = entry.zoneKey or "__none__"
                    if (entry.count or 0) > 0 then map[zk] = entry.count end
                end
                if next(map) then trim.zoneItems[itemKey] = map end
            end
        end
        s.statsTrim = trim
        ns.LootIdentity.Trim(s)
    end
    state.emitTrackerUpdated()
end

function Tracker.RemoveLifetimeZone(zoneKey)
    if not ns.PlainStr(zoneKey) or zoneKey == "" then return false end
    if not ns.db then ns.InitDB() end
    local now = ns.Now()
    local lt = state.ensureLifetime()
    local removed = false
    if lt.pendingItems then
        for i = #lt.pendingItems, 1, -1 do
            local p = lt.pendingItems[i]
            if p.zoneKey == zoneKey then
                lt.pendingCount = lt.pendingCount - p.count
                table.remove(lt.pendingItems, i)
            end
        end
        if #lt.pendingItems == 0 then lt.pendingItems = nil end
    end

    -- Use the same time base on either side of New. Round the retained
    -- cost once across both ledgers, even if a spot has no price yet.
    local s = ns.db.session
    flushRunningSessionForTrim(s, now)
    local trim = s and ensureStatsTrim(s)
    local before = (lt.elapsed or 0) + (s and max(0, s.elapsed - (trim.elapsed or 0)) or 0)
    local z = lt.zones and lt.zones[zoneKey]
    if type(z) == "table" then
        lt.elapsed = max(0, (lt.elapsed or 0) - (z.elapsed or 0))
        lt.rawCopper = math.max(0, (lt.rawCopper or 0) - (z.rawCopper or 0))
        lt.vendorCopper = math.max(0, (lt.vendorCopper or 0) - (z.vendorCopper or 0))
        lt.ahEstCopper = math.max(0, (lt.ahEstCopper or 0) - (z.ahEstCopper or 0))
        lt.zones[zoneKey] = nil
        removed = true
    end

    if s then
        local sessEl = (type(s.zoneElapsed) == "table" and s.zoneElapsed[zoneKey]) or 0
        local prevEl = trim.zoneElapsed[zoneKey] or 0
        if sessEl > prevEl then
            trim.zoneElapsed[zoneKey] = sessEl
            trim.elapsed = math.min(s.elapsed or 0, (trim.elapsed or 0) + (sessEl - prevEl))
            removed = true
        end
        local sessRaw = (type(s.zoneRaw) == "table" and s.zoneRaw[zoneKey]) or 0
        local prevRaw = trim.zoneRaw[zoneKey] or 0
        if sessRaw > prevRaw then
            trim.zoneRaw[zoneKey] = sessRaw
            trim.rawCopper = math.min(s.rawCopper or 0, (trim.rawCopper or 0) + (sessRaw - prevRaw))
            removed = true
        end
        if type(s.items) == "table" then
            for itemKey, entry in pairs(s.items) do
                local cnt = 0
                if entry.soldByZone then entry.soldByZone[zoneKey] = nil end
                if type(entry.zoneCounts) == "table" then
                    cnt = entry.zoneCounts[zoneKey] or 0
                elseif entry.zoneKey == zoneKey then
                    cnt = entry.count or 0
                end
                if cnt > 0 then
                    local map = trim.zoneItems[itemKey]
                    if type(map) ~= "table" then
                        map = {}
                        trim.zoneItems[itemKey] = map
                    end
                    if cnt > (map[zoneKey] or 0) then
                        map[zoneKey] = cnt
                        removed = true
                    end
                end
            end
        end
    end

    if removed then
        local after = (lt.elapsed or 0) + (s and max(0, s.elapsed - (trim.elapsed or 0)) or 0)
        if after < before then
            local ratio = after / before
            for _, field in ipairs({ "repairCopper", "consumableCopper" }) do
                local archived = lt[field] or 0
                local active = s and max(0, s[field] - (trim[field] or 0)) or 0
                lt[field] = floor(archived * ratio + 0.5)
                if s then trim[field] = s[field] - (floor((archived + active) * ratio + 0.5) - lt[field]) end
            end
        end
        detachRunStats(zoneKey)
        if s then ns.LootIdentity.Trim(s, zoneKey) end
        state.emitTrackerUpdated()
    end
    return removed
end
