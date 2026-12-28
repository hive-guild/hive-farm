-- Lockouts.lua: Account-wide 5/hour WoW Forever instance lockout tracker + safe 1-click ResetInstances().
-- CLEU-free & 16001-safe: persists active instance across /reload and corpse-runs to avoid duplicate slots.
local _, ns = ...

local Lockouts = {}
ns.Lockouts = Lockouts

local CAP = ns.FOREVER_CAP or 5
local WINDOW = ns.LOCKOUT_WINDOW or 3600
local ADDON_PREFIX = "HIVEFarm"
local RESET_MSG = "RESET"

local max, floor, huge = math.max, math.floor, math.huge
local type, tonumber, pairs, ipairs = type, tonumber, pairs, ipairs
local tsort, tremove = table.sort, table.remove

local COUNT_STR = {}
for i = 0, CAP do COUNT_STR[i] = i .. "/" .. CAP end
local textCache = {}

local slotTimerGen = 0
local scheduledForTime = nil
local reconcileGen = 0
local latestTransfer, lootingItem, currentVisit, warnedAlt
local awaitingZone, loadingVisit
local arrived, lateGen = nil, 0
local exitDoor, freshDoor, forecastOwner

local function clearDoor()
    exitDoor, freshDoor = nil, nil
    local tip = _G.GameTooltip
    if forecastOwner and tip and tip:IsOwned(forecastOwner) then tip:Hide() end
    forecastOwner = nil
end

local function escapeGlobalPattern(globalStr)
    if not ns.PlainStr(globalStr) or globalStr == "" then return nil end
    local p = globalStr:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%%%s", "(.+)")
    p = p:gsub("%%%%d", "(%%d+)")
    return "^" .. p .. "$"
end

-- Nothing readable during a transfer is not evidence of an exit.
-- Second return value is the raw IsInInstance() boolean (true even in BGs/arenas, nil if unreadable).
local function isFarmInstance()
    local fn = IsInInstance
    if type(fn) ~= "function" then return end
    local ok, inInst, instType = pcall(fn)
    if not ok or type(inInst) ~= "boolean" or ns.IsSecret(inInst) then return end
    if not inInst then return false, false end
    if not ns.PlainStr(instType) or instType == "" then return nil, true end
    return instType == "party" or instType == "raid", true, instType
end
Lockouts.InFarmInstance = isFarmInstance

local function getInstanceMeta()
    if type(GetInstanceInfo) ~= "function" then return nil, nil, nil end
    local ok, name, instType, _, _, _, _, _, instanceID = pcall(GetInstanceInfo)
    if not ok then return nil, nil, nil end
    if not ns.PlainStr(name) then name = "Instance" end
    if not ns.PlainNum(instanceID) then instanceID = 0 end
    return instanceID, name, instType
end

local function isDeadOrGhost()
    if type(UnitIsDeadOrGhost) == "function" then
        local ok, dead = pcall(UnitIsDeadOrGhost, "player")
        if ok and dead == true then return true end
    end
    return false
end

local function getActive()
    if not ns.db or type(ns.db.activeInstances) ~= "table" then return nil end
    local ck = ns.CharKey()
    local cur = ns.db.activeInstances[ck]
    return type(cur) == "table" and cur or nil
end

local function setActive(val)
    if not ns.db then return end
    if type(ns.db.activeInstances) ~= "table" then ns.db.activeInstances = {} end
    local ck = ns.CharKey()
    ns.db.activeInstances[ck] = val
end

-- A visit counts immediately. Until the player actually leaves, no part of
-- its conservative 60-minute window has elapsed. Keep the original entry
-- time for copy identity and run attribution. A reset never moves the clock.
local function stamp(row)
    return row.lastAt or row.time
end

function Lockouts.TimeLeft(row, now)
    if row == currentVisit then return WINDOW, true end
    return math.max(0, stamp(row) + WINDOW - now), false
end

local function earlier(a, b)
    return stamp(a) < stamp(b)
end

local function isInAnyGroup()
    return type(IsInGroup) == "function" and IsInGroup() and true or false
end

local function closeVisit(now)
    if not currentVisit then return end
    currentVisit.lastAt = math.max(currentVisit.time, now)
    currentVisit.wasInGroup = isInAnyGroup()
    currentVisit = nil
end

local function pruneList(t)
    if not ns.db or type(ns.db.lockouts) ~= "table" then return {} end
    local list = ns.db.lockouts
    local n = #list
    if n == 0 then return list end
    -- The running row is last. Advancing its existing timestamp does not
    -- allocate or require sorting on the normal HUD path.
    if currentVisit then currentVisit.lastAt = max(currentVisit.time, t) end
    -- Fast zero-allocation path when list is already sorted and valid
    local needsWork = false
    local prevTime = -huge
    local plainNum = ns.PlainNum
    local futureLimit = t + 60
    for i = 1, n do
        local entry = list[i]
        if type(entry) ~= "table" then
            needsWork = true
            break
        end
        local et = entry.time
        local la = entry.lastAt
        local st = la or et
        if not plainNum(et) or (la ~= nil and not plainNum(la))
            or (t - st) >= WINDOW or st > futureLimit or st < prevTime then
            needsWork = true
            break
        end
        prevTime = st
    end
    if not needsWork then return list end

    local out = {}
    for i = 1, n do
        local entry = list[i]
        if type(entry) == "table" then
            local et = entry.time
            local la = entry.lastAt
            local st = la or et
            if plainNum(et) and (la == nil or plainNum(la))
                and (t - st) < WINDOW and st <= futureLimit then
                out[#out + 1] = entry
            end
        end
    end
    tsort(out, earlier)
    ns.db.lockouts = out
    return out
end

local function checkSlotTransition(list, t)
    if not ns.db then return false end
    local count = #list
    if count >= CAP then
        ns.db.lockoutWasCapped = true
        -- If more than five entries were observed, several must expire
        -- before a new instance would fit into the rolling hour.
        local oldest = stamp(list[count - CAP + 1])
        if oldest and scheduledForTime ~= oldest then
            local nextFreeIn = math.max(0, WINDOW - (t - oldest))
            slotTimerGen = slotTimerGen + 1
            local gen = slotTimerGen
            scheduledForTime = oldest
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(math.max(1, nextFreeIn + 1), function()
                    if gen ~= slotTimerGen then return end
                    scheduledForTime = nil
                    Lockouts.CheckSlotFreed(ns.Now())
                end)
            end
        end
        return false
    end
    if ns.db.lockoutWasCapped then
        ns.db.lockoutWasCapped = false
        slotTimerGen = slotTimerGen + 1
        scheduledForTime = nil
        -- Aging out a local row never contradicts a refusal from the server.
        if ns.db.entryDeniedUntil then return false end
        local L = ns.L or {}
        if L.MSG_SLOT_FREED then
            ns.Print(L.MSG_SLOT_FREED:format(count, CAP))
        end
        ns.Emit("LOCKOUT_SLOT_FREED", count, CAP)
        ns.Emit("LOCKOUTS_CHANGED")
        return true
    end
    return false
end

function Lockouts.CheckSlotFreed(now)
    if not ns.db then return false end
    local t = now or ns.Now()
    local list = pruneList(t)
    return checkSlotTransition(list, t)
end

function Lockouts.Prune(now)
    if not ns.db or type(ns.db.lockouts) ~= "table" then return {} end
    local t = now or ns.Now()
    local list = pruneList(t)
    local denied = ns.db.entryDeniedUntil
    if denied and (not ns.PlainNum(denied) or denied <= t or denied > t + WINDOW) then
        ns.db.entryDeniedUntil = nil
    end
    if ns.db.lockoutWasCapped or #list >= CAP then
        checkSlotTransition(list, t)
    end
    return list
end

-- The first return contains observed timestamps only. The displayed count
-- honours a direct server refusal even if some of those timestamps are missing.
function Lockouts.GetSlots(now)
    local t = now or ns.Now()
    local list = Lockouts.Prune(t)
    local count = #list
    if ns.db and ns.db.entryDeniedUntil then return list, CAP, 0, nil, true end
    if count == 0 then return list, 0, CAP, nil, false end
    local first = list[math.max(1, count - CAP + 1)]
    local nextFreeIn = first and Lockouts.TimeLeft(first, t) or nil
    return list, math.min(CAP, count), math.max(0, CAP - count), nextFreeIn, false
end

-- What the bare count leaves open: how long the limit holds, or that WoW refused. Otherwise "".
function Lockouts.StartText(count, nextIn, short)
    local L = ns.L
    -- The hour belongs to observed visits. Only WoW can confirm admission.
    if count >= CAP and not nextIn then return short and L.DENIED_BRIEF or L.START_DENIED end
    if short and count >= CAP and nextIn > 0 then
        return L.MICRO_FULL:format(ns.FormatDuration(nextIn))
    end
    if short then return COUNT_STR[count] or ("%d/%d"):format(count, CAP) end
    if count >= CAP then
        local secs = ns.PlainNum(nextIn) and floor(nextIn + 0.5) or 0
        local fmt = L.LOCKOUTS_FULL_IN
        if secs > 0 and fmt then
            if textCache.fullSec == secs and textCache.fullFmt == fmt then
                return textCache.fullStr
            end
            local out = fmt:format(ns.FormatDuration(secs))
            textCache.fullSec, textCache.fullFmt, textCache.fullStr = secs, fmt, out
            return out
        end
        return L.LOCKOUTS_FULL
    end
    return ""
end

-- "4/5", at the limit "5/5 · free in 07:30".
function Lockouts.CountText(count, nextIn)
    local base = COUNT_STR[count] or ("%d/%d"):format(count, CAP)
    if count < CAP then return base end
    local note = Lockouts.StartText(count, nextIn)
    if note == "" then return base end
    if textCache.cntBase == base and textCache.cntNote == note then
        return textCache.cntStr
    end
    local out = base .. " · " .. note
    textCache.cntBase, textCache.cntNote, textCache.cntStr = base, note, out
    return out
end

function Lockouts.RecordSlot(name, instanceID, enteredAt, current)
    if not ns.db then return end
    local t = enteredAt or ns.Now()
    local now = ns.Now()
    local list = Lockouts.Prune(math.max(now, t))
    if not current and now - t >= WINDOW then return end
    local owner, charName = ns.CharKey()
    local cls = ns.PlayerClass()
    local entry = {
        time = t,
        name = ns.PlainStr(name) and name or "Instance",
        instanceID = ns.PlainNum(instanceID) and instanceID or 0,
        char = charName,
        owner = owner,
        class = cls,
    }
    if current then
        local cur = getActive()
        entry.visit = cur and cur.visit
        currentVisit = entry
        entry.lastAt = now
    end
    list[#list + 1] = entry
    table.sort(list, earlier)
    ns.db.lockouts = list
    checkSlotTransition(list, math.max(now, t))
    ns.Emit("LOCKOUTS_CHANGED")
    return entry
end

local function markCurrentDirty()
    local cur = getActive()
    if not cur or not cur.inside or cur.refused then return end
    latestTransfer = nil
    -- A loading screen alone is not proof of admission. Only activity in
    -- a new copy, never a return to a previous run, retires the refusal.
    local confirmed = false
    if cur.awaitActivity then
        if cur.awaitActivity == ns.db.entryDeniedUntil then ns.db.entryDeniedUntil = nil end
        cur.awaitActivity = nil
        confirmed = true
    end
    cur.dirty = true
    if not cur.counted then
        cur.counted = true
        Lockouts.RecordSlot(cur.name, cur.instanceID, cur.enteredAt, true)
    end
    if confirmed and ns.Tracker and ns.Tracker.OnInstanceConfirmed then
        ns.Tracker.OnInstanceConfirmed(cur.instanceID, cur.enteredAt)
    end
end

function Lockouts.GetCurrentInstance()
    local cur = getActive()
    return (cur and cur.inside) and cur or nil
end

-- True when the player stepped out of a dungeon/raid that has not been reset yet (within 60 min).
-- Keeps the HUD Reset button reachable in "auto" mode even if the hourly lockout slot expired (>60m
-- inside) or no combat/loot occurred inside.
function Lockouts.HasUnresetInstance(now)
    local cur = getActive()
    if not cur or cur.inside or cur.resetOffline then return false end
    local t = now or ns.Now()
    local seen = ns.PlainNum(cur.exitedAt) and cur.exitedAt or cur.enteredAt
    if not ns.PlainNum(seen) then return false end
    if (t - seen) >= WINDOW or seen > t + 60 then return false end
    return true
end

local function leadsGroup(unit)
    local ok, leads = pcall(UnitIsGroupLeader, unit)
    if not ok or not ns.Plain(leads) then return false end
    return leads == true
end

local function groupLeader()
    if not isInAnyGroup() or leadsGroup("player") then return end
    local raid = type(IsInRaid) == "function" and IsInRaid()
    for i = 1, raid and 40 or 4 do
        local unit = (raid and "raid" or "party") .. i
        if leadsGroup(unit) then return unit end
    end
end

local function isOnMap(unit, id)
    local ok, _, _, _, map = pcall(UnitPosition, unit)
    if ok and ns.PlainNum(map) then return map == id end
    local seen, visible = pcall(UnitIsVisible, unit)
    return seen and ns.Plain(visible) and visible == true
end

local function subzone()
    local ok, text = pcall(GetSubZoneText)
    return ok and ns.PlainStr(text) and text or nil
end

-- A second account can reset the dungeon while the farmer is offline. Inside
-- a dungeon WoW hides the position and disguises the copy number in creature
-- GUIDs, so nothing local proves a fresh copy. The leader has to stand
-- elsewhere to reset it. A named area away from the door rules it out too.
local function mayBeFresh(cur)
    local leader = groupLeader()
    if not leader then return false end
    local ok, online = pcall(UnitIsConnected, leader)
    if (ok and ns.Plain(online) and online == false) or isOnMap(leader, cur.instanceID) then return false end
    local here = subzone()
    return not (here and here ~= "" and here == cur.leftSpot and cur.doorSpot and here ~= cur.doorSpot)
end

-- Loot and time since the login get a run of their own. Until the player
-- answers it still belongs to the saved visit, so a question left open
-- never changes the count.
local function splitLate(cur)
    if cur.late.split then return end
    cur.late.split = true
    ns.Tracker.SplitRun(cur, cur.late)
end

local function keepVisit(cur)
    if not cur or not cur.late then return end
    cur.late = nil
    ns.Tracker.JoinRun()
end

local function countLate(cur)
    local late, db = cur.late, ns.db
    splitLate(cur)
    if currentVisit then
        -- The old copy ended with the logout, not with the answer.
        currentVisit.lastAt, currentVisit.reset = max(currentVisit.time, late.left), true
        currentVisit.dirty, currentVisit.wasInGroup = late.dirty, true
        currentVisit = nil
    end
    latestTransfer, db.entryDeniedUntil = nil, nil
    db.visitSerial = (db.visitSerial or 0) + 1
    setActive({
        visit = db.visitSerial, instanceID = cur.instanceID, name = cur.name, enteredAt = late.since,
        dirty = db.run ~= nil and db.run.hadActivity == true, counted = true, inside = true,
        doorSpot = cur.doorSpot, wasReload = false, wasInGroup = false,
    })
    ns.Tracker.RenewRun(db.visitSerial)
    Lockouts.RecordSlot(cur.name, cur.instanceID, late.since, true)
    ns.Emit("LATE_RESET", (select(2, Lockouts.GetSlots())))
end

-- The dungeon the player may have logged back into after a missed reset.
function Lockouts.LateReset()
    local cur = Lockouts.GetCurrentInstance()
    return cur and cur.late and cur.late.shown and cur or nil
end

function Lockouts.AnswerLateReset(fresh)
    local cur = Lockouts.LateReset()
    if not cur then return end
    if fresh then countLate(cur) else keepVisit(cur) end
    ns.Emit("LOCKOUTS_CHANGED")
end

-- Survives a /reload of the leader. Another character leads another group.
local function ownResets()
    local own = ns.db.groupResets
    if type(own) ~= "table" or own.owner ~= ns.CharKey() then
        own = { owner = ns.CharKey() }
        ns.db.groupResets = own
    end
    return own
end

local function sendToGroup(msg)
    if not isInAnyGroup() or not C_ChatInfo or type(C_ChatInfo.SendAddonMessage) ~= "function" then return end
    pcall(C_ChatInfo.SendAddonMessage, ADDON_PREFIX, msg, IsInRaid and IsInRaid() and "RAID" or "PARTY")
end

-- Ask the leader's Farm first. The roster can arrive after the map, and a
-- leader between two loading screens misses the first message.
local function watchLate()
    lateGen = lateGen + 1
    local gen = lateGen
    local function pending()
        local cur = Lockouts.GetCurrentInstance()
        return gen == lateGen and cur and cur.late and cur or nil
    end
    local function ask()
        local cur = pending()
        if cur then sendToGroup(("LATE:%d:%d"):format(cur.instanceID, cur.late.left)) end
    end
    ask()
    if not (C_Timer and type(C_Timer.After) == "function") then return end
    C_Timer.After(1.5, ask)
    C_Timer.After(3, function()
        local cur = pending()
        if not cur or cur.late.shown then return end
        if mayBeFresh(cur) then cur.late.shown = true else keepVisit(cur) end
        ns.Emit("LOCKOUTS_CHANGED")
    end)
end

-- Zero-allocation drift check: reconciles live IsInInstance() if a portal transition or /reload
-- settled slightly after PLAYER_ENTERING_WORLD without firing ZONE_CHANGED_NEW_AREA.
function Lockouts.NeedsZoneCheck()
    return awaitingZone or ns.Tracker.waitingForMap
end

local function waitForZone()
    awaitingZone = true
    return false, true
end

function Lockouts.ReconcileZone(inFarm)
    if not ns.db then return false end
    if inFarm == nil then inFarm = isFarmInstance() end
    if inFarm ~= false and (freshDoor or exitDoor) then clearDoor() end
    if inFarm == nil then return waitForZone() end
    local cur = getActive()
    local trackedInside = (cur ~= nil and cur.inside == true)
    local instID
    if inFarm then
        local name
        instID, name = getInstanceMeta()
        if not instID or instID <= 0 then
            local _, _, kind = isFarmInstance()
            ns.Tracker.ObserveMap(instID, name, kind)
            return waitForZone()
        end
    end
    if Lockouts.NeedsZoneCheck() or inFarm ~= trackedInside
        or (inFarm and cur.instanceID ~= instID) then
        return Lockouts.OnZoneCheck()
    end
    return false
end

-- Zone changes and even the HUD tick can arrive in the same loading
-- frame. Only the end of loading or our delayed check confirms an exit.
local function confirmZone()
    loadingVisit = nil
    Lockouts.ReconcileZone()
    local cur = Lockouts.GetCurrentInstance()
    if cur and not cur.doorSpot and ns.PlainNum(cur.enteredAt) and ns.Now() - cur.enteredAt <= 5 then cur.doorSpot = subzone() end
end

local function scheduleZoneReconcile(portal)
    if not (C_Timer and type(C_Timer.After) == "function") then return end
    if not portal and isFarmInstance() == false and not getActive() then return end
    reconcileGen = reconcileGen + 1
    local gen = reconcileGen
    C_Timer.After(1.0, function()
        if gen ~= reconcileGen then return end
        confirmZone()
    end)
end

-- Keep other still-open dungeons identifiable when alternating between maps.
-- A successful reset invalidates the copy, never its place in the rolling hour.
local function previousEntry(id, owner)
    owner = owner or ns.CharKey()
    local list = ns.db.lockouts
    for i = #list, 1, -1 do
        local row = list[i]
        if row.owner == owner and row.instanceID == id then
            if not row.reset then return row end
            return
        end
    end
end

-- A portal can take the player straight from one dungeon into another.
-- Persist the old visit before replacing it, including on a direct return.
local function closeActiveVisit(cur, now)
    if cur.counted then
        local row = previousEntry(cur.instanceID)
        if row and row.time == cur.enteredAt then row.dirty = cur.dirty end
    end
    closeVisit(cur.loggedOutAt or now)
end

local function markReset(id)
    if not id or id <= 0 then return end
    local row = previousEntry(id)
    if row then row.reset = true end
end

local function offlineVisit(other, cur, owner, now)
    return other ~= owner and cur.wasInGroup and not cur.wasReload
        and cur.counted and not cur.refused
        and ns.PlainNum(cur.loggedOutAt) and now >= cur.loggedOutAt
end

-- Offline party units can be temporarily unreadable. A complete roster
-- can rule out a different group, a partial roster cannot.
local function inResetGroup(owner)
    if not owner:match("^Player%-") or not UnitGUID or not GetNumGroupMembers then return end
    local ok, n = pcall(GetNumGroupMembers)
    if not ok or not ns.PlainNum(n) or n < 2 then return end
    local raid = IsInRaid and IsInRaid()
    local prefix, complete = raid and "raid" or "party", true
    for i = 1, raid and n or n - 1 do
        local read, guid = pcall(UnitGUID, prefix .. i)
        if not read or not ns.PlainStr(guid) then complete = false
        elseif guid == "" then complete = false
        elseif guid == owner then return true end
    end
    if complete then return false end
end

-- Reads the live roster, including offline members. Only reached at the
-- hourly limit, so the per-second HUD refresh never walks the party.
local function loggedOutFarmer(now)
    local owner = ns.CharKey()
    for other, cur in pairs(ns.db.activeInstances) do
        if cur.inside and not cur.resetOffline and offlineVisit(other, cur, owner, now) and now - cur.loggedOutAt < WINDOW then
            local row = previousEntry(cur.instanceID, other)
            if row and row.time == cur.enteredAt and now - stamp(row) < WINDOW then
                if inResetGroup(other) ~= false then return other end
            end
        end
    end
end

local function markOfflineReset(id, now)
    if not id or id <= 0 or not isInAnyGroup() then return end
    local db, owner = ns.db, ns.CharKey()
    -- A single click can confirm several maps in either order. Retire
    -- each copy, but only its own confirmation can end the parked timer.
    local function confirm(cur, row)
        if cur.instanceID == id then cur.resetOffline = true end
        if row then row.reset = true end
    end
    local latest, latestRow, matched
    for other, cur in pairs(db.activeInstances) do
        local same = cur.instanceID == id
        if offlineVisit(other, cur, owner, now) and not (same and cur.resetOffline) then
            local row = previousEntry(id, other)
            if row and ((same and row.time ~= cur.enteredAt) or (not same and row.wasInGroup == false)) then
                row = nil
            end
            -- The parked timer can outlive the last hourly row.
            local run = same and db.parkedRuns and db.parkedRuns[other]
            if row or (run and run.instanceID == id and run.loggedOutAt) then
                local member = inResetGroup(other)
                if member then
                    matched = true
                    confirm(cur, row)
                elseif member == nil and (not latest or cur.loggedOutAt > latest.loggedOutAt) then
                    latest, latestRow = cur, row
                end
            end
        end
    end
    if not matched and latest then confirm(latest, latestRow) end
end

-- The parked farmer's re-login opens a fresh copy. With 4/5 counted that
-- copy still fits as the fifth entry; only at the limit WoW refuses it and
-- sends the farmer to their hearthstone location.
local function altAtRisk(count)
    return count >= CAP and isInAnyGroup() and loggedOutFarmer(ns.Now()) ~= nil
end

local function warnBeforeReset(event)
    if warnedAlt or isFarmInstance() ~= false or not isInAnyGroup() then return end
    local _, count, _, _, denied = Lockouts.GetSlots()
    if not altAtRisk(count) then return end
    warnedAlt = true
    local label = denied and ns.L.TIP_LOCKOUT_SERVER or ("%d/%d ·"):format(count, CAP)
    ns.Print(label .. " " .. ns.L.MSG_ALT_RESET_RISK)
    if event == "GROUP_ROSTER_UPDATE" then ns.Emit("LOCKOUTS_CHANGED") end
end

-- The first pull after a login must not end up in the wrong run, even if
-- the leader's answer is still on its way. The same goes for New.
function Lockouts.PartLate()
    local cur = Lockouts.GetCurrentInstance()
    if cur and cur.late then splitLate(cur) end
end

function Lockouts.OnZoneCheck()
    local now = ns.Now()
    local beforeLen = ns.db and type(ns.db.lockouts) == "table" and #ns.db.lockouts or 0
    local beforeDenied = ns.db and ns.db.entryDeniedUntil or nil
    Lockouts.Prune(now)
    local changed = (ns.db and ((type(ns.db.lockouts) == "table" and #ns.db.lockouts or 0) ~= beforeLen
        or ns.db.entryDeniedUntil ~= beforeDenied)) or false
    local inFarm, _, instanceType = isFarmInstance()
    if inFarm ~= false and (freshDoor or exitDoor) then clearDoor() end
    if inFarm == nil then return waitForZone() end
    local instID, name
    if inFarm then
        instID, name = getInstanceMeta()
        ns.Tracker.ObserveMap(instID, name, instanceType)
        if not instID or instID <= 0 then return waitForZone() end
    end
    local pending = ns.Tracker.PendingMapStart()
    local started = inFarm and pending or now
    local wasWaiting = ns.Tracker.waitingForMap
    if wasWaiting then
        changed = true
        ns.Tracker.ReconcileLoginRun(started, loadingVisit)
        if ns.Tracker.waitingForMap then return waitForZone() end
        loadingVisit = nil
    end
    local cur = getActive()

    if inFarm then
        awaitingZone = nil
        changed = true
        if not cur or cur.instanceID ~= instID then
            if cur and cur.inside then closeActiveVisit(cur, now) end
            local prior = previousEntry(instID)
            if prior then
                -- A return to a known copy must not consume another start.
                cur = { enteredAt = prior.time, exitedAt = stamp(prior), instanceID = instID,
                    counted = true, dirty = prior.dirty, visit = prior.visit }
                setActive(cur)
            end
        end
        -- A single click can succeed for one dungeon and fail for another.
        -- Only a confirmation for this copy retires it, even after a reload.
        local isSameUnreset = cur and cur.instanceID == instID
            and ns.PlainNum(cur.enteredAt)
            and (cur.inside or now - (cur.exitedAt or cur.enteredAt) < WINDOW)
            and not cur.resetOffline

        if isSameUnreset then
            local wasOutside = not cur.inside
            local left
            if wasOutside then
                latestTransfer = nil
                -- Only a corpse run still belongs to the question.
                local run = ns.db.run
                if not run or not run.corpsePaused or run.instanceID ~= instID then cur.late = nil end
            elseif arrived and not cur.wasReload then
                -- Any older question ends with the logout that followed it.
                keepVisit(cur)
                if cur.wasInGroup and cur.counted and not cur.refused and not cur.awaitActivity
                    and instanceType == "party" and ns.PlainNum(cur.loggedOutAt) and cur.loggedOutAt <= started then
                    left = cur.loggedOutAt
                end
            end
            cur.inside = true
            cur.exitedAt = nil
            cur.loggedOutAt = nil
            cur.wasReload = false
            cur.wasInGroup = false
            cur.name = name
            if not cur.awaitActivity and not cur.refused then
                currentVisit = cur.counted and previousEntry(instID) or nil
                if currentVisit then
                    currentVisit.lastAt = now
                else
                    cur.counted = true
                    Lockouts.RecordSlot(name, instID, cur.enteredAt, true)
                end
            end
            -- A pre-1.0 character swap could leave an inside marker without a timer.
            -- Recover tracking without spending a second lockout slot. A refused visit has
            -- no timer on purpose, it only waits to be sent back out.
            if wasOutside or (not ns.db.run and not cur.refused) then
                ns.Emit("INSTANCE_REENTERED", instID, name, started, wasOutside and cur.dirty)
            elseif not pending then
                ns.Tracker.ResumeSpot(instID, name, now)
            end
            if left then
                local run = ns.db.run
                cur.late = { left = left, since = started, elapsed = run and run.elapsed or 0, dirty = cur.dirty,
                    running = ns.db.session.running }
                watchLate()
            end
        else
            local await = ns.db.entryDeniedUntil
            -- Map IDs identify dungeons, not copies. Retain the same visit
            -- across portals, including two resets in the same second.
            ns.db.visitSerial = (ns.db.visitSerial or 0) + 1
            setActive({
                visit = ns.db.visitSerial,
                instanceID = instID,
                name = name,
                enteredAt = started,
                dirty = false,
                counted = not await,
                awaitActivity = await,
                inside = true,
                exitedAt = nil,
                loggedOutAt = nil,
                wasReload = false,
                wasInGroup = false,
            })
            -- After a refusal a transfer can immediately bounce us outside.
            -- Count normal starts immediately, even without a pull.
            latestTransfer = nil
            closeVisit(now)
            if not await then
                local row = Lockouts.RecordSlot(name, instID, started, true)
                latestTransfer = { current = getActive(), row = row, confirmedAt = now }
            end
            ns.Emit("INSTANCE_ENTERED", instID, name, started, await ~= nil)
        end
        arrived = nil
        local buffered = pending and ns.Tracker.PendingVisit()
        if buffered then
            if not buffered.doorOnly then
                Lockouts.PartLate()
                markCurrentDirty()
            end
            ns.Tracker.ResolveMap(instID, name)
        end
    else
        if awaitingZone then changed = true end
        awaitingZone, arrived = nil, nil
        if pending then
            changed = true
            ns.Tracker.ResolveMap()
        end
        if cur and cur.inside then
            changed = true
            closeActiveVisit(cur, now)
            cur.inside = false
            local dead = isDeadOrGhost()
            if not dead then cur.late = nil end -- FinishRun joins both halves
            if not dead and not cur.loggedOutAt and not ns.Tracker.InCityOrResting(false) then exitDoor = cur end
            cur.exitedAt = ns.PlainNum(cur.loggedOutAt) and cur.loggedOutAt or now
            cur.loggedOutAt = nil
            cur.wasReload = false
            if cur.refused or cur.awaitActivity or cur.resetOffline then setActive(nil) end
            ns.Emit("INSTANCE_EXITED", cur.instanceID, cur.name, cur.dirty, now, dead)
        end
    end
    if wasWaiting then
        ns.Tracker.CheckIdleAutoPause()
        warnBeforeReset()
    end
    if changed then ns.Emit("LOCKOUTS_CHANGED") end
    return true
end

function Lockouts.IsItemLoot()
    return lootingItem
end

function Lockouts.OnActivity(source)
    -- Loot or combat may be the first event after a portal transition.
    local _, loading = Lockouts.ReconcileZone()
    local cur = getActive()
    if cur and cur.refused then return end
    if source == "loot" and lootingItem then return end
    if loading then
        ns.Tracker.HoldMapActivity()
        return
    end
    Lockouts.PartLate()
    markCurrentDirty()
    ns.Tracker.MarkRunActivity()
end

local function resolveInstanceID(name, active)
    if not ns.PlainStr(name) or name == "" then return 0 end
    if active and active.name == name and ns.PlainNum(active.instanceID) and active.instanceID > 0 then
        return active.instanceID
    end
    if ns.db then
        for _, cur in pairs(ns.db.activeInstances) do
            if cur.name == name and ns.PlainNum(cur.instanceID) and cur.instanceID > 0 then return cur.instanceID end
        end
        if type(ns.db.lockouts) == "table" then
            for i = #ns.db.lockouts, 1, -1 do
                local e = ns.db.lockouts[i]
                if type(e) == "table" and e.name == name and ns.PlainNum(e.instanceID) and e.instanceID > 0 then
                    return e.instanceID
                end
            end
        end
        if type(ns.db.bestRuns) == "table" then
            for _, rec in pairs(ns.db.bestRuns) do
                if type(rec) == "table" and rec.name == name then
                    local id = tonumber(rec.key)
                    if id and id > 0 then return id end
                end
            end
        end
    end
    return ns.Instances.ID(name)
end

local function applyResetSuccess(now, id)
    if ns.db then
        latestTransfer = nil
        local cur = getActive()
        if cur then
            if cur == exitDoor and cur.instanceID == id and id > 0 and ns.Instances.ID(cur.name) == id
                and not cur.inside and cur.exitedAt and now - cur.exitedAt <= 60 and cur.dirty
                and cur.visit and not cur.refused and not ns.db.entryDeniedUntil then
                freshDoor = cur
            end
            exitDoor = nil
            markReset(cur.instanceID)
        end
        closeVisit(now)
        if cur and cur.dirty and not cur.counted then
            cur.counted = true
            Lockouts.RecordSlot(cur.name, cur.instanceID, cur.enteredAt)
        end
        setActive(nil)
    end
    ns.Emit("INSTANCES_RESET", now)
    ns.Emit("LOCKOUTS_CHANGED")
end

local function broadcastLeaderReset(instID, instName)
    if type(IsInGroup) ~= "function" or not IsInGroup() then return end
    if type(UnitIsGroupLeader) == "function" and not UnitIsGroupLeader("player") then return end
    if C_ChatInfo and type(C_ChatInfo.SendAddonMessage) == "function" then
        local chan = (type(IsInRaid) == "function" and IsInRaid()) and "RAID" or "PARTY"
        local payload = ("%s:%d:%s"):format(RESET_MSG, tonumber(instID) or 0, ns.PlainStr(instName) and instName or "")
        pcall(C_ChatInfo.SendAddonMessage, ADDON_PREFIX, payload, chan)
    end
end

local function unitMatchesSender(unit, sender)
    if type(UnitName) ~= "function" or not ns.PlainStr(sender) or sender == "" then return false end
    local okN, uName, uRealm = pcall(UnitName, unit)
    if not okN or not ns.PlainStr(uName) then return false end
    if uName == "" then return false end
    local myRealm = (type(GetRealmName) == "function" and GetRealmName()) or ""
    if not ns.PlainStr(myRealm) then myRealm = "" end
    local realm = (ns.PlainStr(uRealm) and uRealm ~= "") and uRealm or myRealm
    local full = (realm ~= "") and (uName .. "-" .. realm:gsub("%s+", "")) or uName
    if sender == full or sender == uName then return true end
    return sender:gsub("%s+", "") == full
end

local function isSenderGroupLeader(sender)
    if type(IsInGroup) ~= "function" or not IsInGroup() then return false end
    if type(UnitIsGroupLeader) ~= "function" then return false end
    -- Ignore own echo (leader already handled INSTANCE_RESET_SUCCESS locally)
    if unitMatchesSender("player", sender) then return false end
    local inRaid = type(IsInRaid) == "function" and IsInRaid()
    local prefix = inRaid and "raid" or "party"
    local count = inRaid and 40 or 4
    if type(GetNumGroupMembers) == "function" then
        local okC, n = pcall(GetNumGroupMembers)
        if okC and ns.PlainNum(n) and n > 0 then
            count = inRaid and n or math.min(4, n)
        end
    end
    for i = 1, count do
        local unit = prefix .. i
        if unitMatchesSender(unit, sender) then
            local okL, isLead = pcall(UnitIsGroupLeader, unit)
            if not okL or not ns.Plain(isLead) then return false end
            return isLead == true
        end
    end
    return false
end

function Lockouts.OnAddonMessage(prefix, msg, channel, sender)
    if not ns.PlainStr(prefix) or prefix ~= ADDON_PREFIX then return end
    if not ns.PlainStr(msg) then return end
    if not ns.PlainStr(channel) or (channel ~= "PARTY" and channel ~= "RAID") then return end
    if not ns.PlainStr(sender) then return end

    -- A farmer who just logged in asks what happened in the meantime. Both
    -- clients read the same server clock.
    local kind, askedID, at = msg:match("^(%u+):(%d+):(%d+)$")
    askedID, at = tonumber(askedID), tonumber(at)
    if kind == "LATE" then
        local done = ownResets()[askedID]
        if done and done >= at and leadsGroup("player") then sendToGroup(("DONE:%d:%d"):format(askedID, done)) end
        return
    elseif kind == "DONE" then
        local cur = Lockouts.GetCurrentInstance()
        local late = cur and cur.late
        if late and cur.instanceID == askedID and at >= late.left and at <= late.since and isSenderGroupLeader(sender) then
            countLate(cur)
        end
        return
    end

    if isFarmInstance() ~= false then return end
    local idStr, sentName = msg:match("^RESET:(%d+):(.*)$")
    if not idStr then return end
    if not isSenderGroupLeader(sender) then return end

    local sentID = tonumber(idStr) or 0
    if sentID == 0 and sentName ~= "" then
        sentID = resolveInstanceID(sentName, nil)
    end
    markReset(sentID)
    markOfflineReset(sentID, ns.Now())
    local cur = getActive()
    if cur then
        local idMatch = (sentID > 0 and cur.instanceID == sentID)
        local nameMatch = (sentName ~= "" and cur.name == sentName)
        if not idMatch and not nameMatch then
            -- Leader reset a different saved instance X; keep our active instance Y intact!
            return
        end
    end
    applyResetSuccess(ns.Now(), sentID)
end

local lastDenial
local function handleDenial(msg)
    if not ns.PlainStr(msg) or not ns.db then return false end
    -- Some builds send the transfer refusal only as a localized system line.
    -- No substitutions are needed in this error. Keep unrelated dungeons'
    -- difficulty/level/raid lock messages out of the hourly counter.
    if msg ~= ERR_TOO_MANY_INSTANCES and msg ~= _G.TRANSFER_ABORT_TOO_MANY_INSTANCES then
        if #msg < 18 then return false end
        if not msg:find("nstan", 1, true) and not msg:find("NSTAN", 1, true) then return false end
        local lower = msg:lower()
        if not lower:find("too many instances", 1, true)
            and not lower:find("zu viele instanzen", 1, true) then return false end
    end
    local now = ns.Now()
    if lastDenial == now then return true end -- chat and UI error can report the same refusal
    clearDoor()
    lastDenial = now
    ns.Tracker.ClearPendingMap()
    -- One rolling hour is the maximum lifetime of this observation, NOT a
    -- new hour-long penalty. The server provides no exact release time.
    ns.db.entryDeniedUntil = now + WINDOW
    local cur = getActive()
    local refusedInst, refusedAt
    -- The refusal can arrive on either side of the return loading screen.
    -- Undo only this exact, still unconfirmed transfer. Neither a re-entry
    -- nor a previous visit to the same map owns this row.
    if cur and not cur.dirty and latestTransfer and latestTransfer.current == cur
        and now >= latestTransfer.confirmedAt and now - latestTransfer.confirmedAt <= 10 then
        for i = #ns.db.lockouts, 1, -1 do
            if ns.db.lockouts[i] == latestTransfer.row then
                tremove(ns.db.lockouts, i)
                break
            end
        end
        if currentVisit == latestTransfer.row then currentVisit = nil end
        cur.counted, cur.refused = false, true
        refusedInst, refusedAt = cur.instanceID, cur.enteredAt
        if not cur.inside then setActive(nil) end
    elseif cur and cur.inside and cur.awaitActivity then
        cur.refused = true
        refusedInst, refusedAt = cur.instanceID, cur.enteredAt
    end
    latestTransfer = nil
    Lockouts.Prune(now)
    if ns.Tracker and ns.Tracker.OnEntryDenied then ns.Tracker.OnEntryDenied(refusedInst, refusedAt, now) end
    ns.Print(ns.L.TIP_LOCKOUT_SERVER)
    ns.Emit("LOCKOUTS_CHANGED")
    return true
end

local patternCache = {}

local function cachedGlobalPattern(globalStr)
    if not ns.PlainStr(globalStr) or globalStr == "" then return nil end
    local pat = patternCache[globalStr]
    if pat == nil then
        pat = escapeGlobalPattern(globalStr) or false
        patternCache[globalStr] = pat
    end
    return pat or nil
end

function Lockouts.OnSystemMessage(msg)
    if not ns.PlainStr(msg) or handleDenial(msg) then return end

    -- Failed resets leave activeInstance intact (e.g. party member still inside)
    local p1 = cachedGlobalPattern(INSTANCE_RESET_FAILED)
    local p2 = cachedGlobalPattern(INSTANCE_RESET_FAILED_OFFLINE)
    local p3 = cachedGlobalPattern(INSTANCE_RESET_FAILED_ZONING)
    if (p1 and msg:match(p1)) or (p2 and msg:match(p2)) or (p3 and msg:match(p3)) then
        if freshDoor then clearDoor() end
        ns.Emit("LOCKOUTS_CHANGED")
        return
    end

    -- Only genuine INSTANCE_RESET_SUCCESS matching our active instance clears it and syncs party
    local patOk = cachedGlobalPattern(INSTANCE_RESET_SUCCESS)
    if patOk then
        local resetName = msg:match(patOk)
        if resetName then
            local now = ns.Now()
            local cur = getActive()
            local resetID = resolveInstanceID(resetName, cur)
            markReset(resetID)
            markOfflineReset(resetID, now)
            if resetID > 0 and isInAnyGroup() then ownResets()[resetID] = now end
            local matchesCur = (not cur)
                or (resetID > 0 and cur.instanceID == resetID)
                or (resetName == "")
                or (cur.name == resetName)
            if matchesCur then
                applyResetSuccess(now, resetID)
            end
            broadcastLeaderReset(resetID, resetName)
        end
    end
end

-- Shift can override a local warning, never combat, leadership or location.
function Lockouts.CanReset(allowCapOverride, knownCount, knownNextIn, knownInside)
    if type(InCombatLockdown) == "function" and InCombatLockdown() then
        return false, "combat", nil
    end
    local inside
    if knownInside ~= nil then
        inside = knownInside
    else
        local known
        known, inside = pcall(IsInInstance)
        if not known or ns.IsSecret(inside) then return false, "inside", nil end
    end
    if inside ~= false or (ns.Tracker.waitingForMap and Lockouts.GetCurrentInstance()) then
        return false, "inside", nil
    end
    if type(IsInGroup) == "function" and IsInGroup() then
        if type(UnitIsGroupLeader) ~= "function" or not UnitIsGroupLeader("player") then
            return false, "leader", nil
        end
    end
    local count, nextIn = knownCount, knownNextIn
    if count == nil then
        local _
        _, count, _, nextIn = Lockouts.GetSlots()
    end
    if not allowCapOverride then
        if count >= CAP then return false, "capped", nextIn end
    end
    return true, "ok", nextIn
end

-- The map ID alone cannot distinguish a fresh copy. Only a recent
-- confirmed reset at this character's exit supplies that evidence.
function Lockouts.Forecast(now)
    now = now or ns.Now()
    local door = freshDoor
    if not door or now < door.exitedAt or now - door.exitedAt > 60 or getActive()
        or ns.db.run or ns.Tracker.waitingForMap or isDeadOrGhost() then return end
    local _, inside = isFarmInstance()
    if inside ~= false or ns.Tracker.InCityOrResting(false) then return end
    local list, count, _, nextIn, denied = Lockouts.GetSlots(now)
    if denied or count ~= 4 then return end
    local last = list[#list]
    if not last or not last.reset or last.visit ~= door.visit or last.owner ~= ns.CharKey()
        or last.instanceID ~= door.instanceID then return end
    return ns.RouteValues.Compare(tostring(door.instanceID), nextIn), door.name
end

function Lockouts.ShowLockoutTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    if not tip or not owner or not L or not C then return end
    local now = ns.Now()
    local list, count, _, nextIn, denied = Lockouts.GetSlots(now)
    local cntCol = (count >= CAP and C.emberRim) or (count >= CAP - 1 and C.amber) or (count > 0 and C.gold) or C.okText
    tip:SetOwner(owner, UI.TipAnchor(owner))
    tip:ClearLines()
    UI.TipHeader(tip, L.TIP_LOCKOUT_TITLE or L.LOCKOUTS_LABEL, C.gold, ("%d/%d"):format(count, CAP), cntCol)
    if denied then
        tip:AddLine(L.TIP_LOCKOUT_SERVER, C.emberRim[1], C.emberRim[2], C.emberRim[3], true)
    elseif count >= CAP then
        tip:AddLine(Lockouts.StartText(count, nextIn), C.emberRim[1], C.emberRim[2], C.emberRim[3])
    end
    if altAtRisk(count) and isFarmInstance() == false then
        tip:AddLine(L.MSG_ALT_RESET_RISK, C.amber[1], C.amber[2], C.amber[3], true)
    end
    for i = 1, #list do
        local e = list[i]
        local leftSec, inside = Lockouts.TimeLeft(e, now)
        local label = ("%d. %s"):format(i, e.name or "Instance")
        if e.char and e.char ~= "" then label = label .. " · " .. e.char end
        local right = inside and L.VISIT_ACTIVE or L.TIP_LOCKOUT_SLOT_FREE:format(ns.FormatDuration(leftSec))
        local first = i == math.max(1, #list - CAP + 1)
        UI.TipRow(tip, label, right, first and C.text or C.text2, first and C.gold or C.text3)
    end
    if count == 4 then
        local forecast, name = Lockouts.Forecast(now)
        if forecast then
            ns.RouteValues.AddForecast(tip, name, forecast)
            local door = freshDoor
            forecastOwner = owner
            C_Timer.After(math.min(nextIn, door.exitedAt + 61 - now), function()
                if door == freshDoor then clearDoor() end
            end)
        end
    end
    UI.TipSpacer(tip)
    tip:AddLine(L.TIP_LOCKOUT_RULE, C.text2[1], C.text2[2], C.text2[3], true)
    tip:AddLine(L.TIP_LOCKOUT_EST, C.text3[1], C.text3[2], C.text3[3], true)
    tip:Show()
end

function Lockouts.ResetTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    if not tip or not owner or not L or not C then return end
    local _, count, _, nextIn = Lockouts.GetSlots()
    local ok, reason = Lockouts.CanReset(false, count, nextIn)
    local title = L.TIP_RESET_TITLE or L.RESET_BTN
    local titleCol = C.gold
    local body = L.TIP_RESET_OK
    local bodyCol = C.text2
    if not ok then
        if reason == "combat" then
            body = L.TIP_RESET_COMBAT
            bodyCol = C.amber
        elseif reason == "inside" then
            body = L.TIP_RESET_INSIDE
        elseif reason == "leader" then
            body = L.TIP_RESET_LEADER
        elseif reason == "capped" then
            title = nextIn and L.LOCKOUTS_FULL or L.START_DENIED
            titleCol = C.emberRim
            body = nextIn and L.TIP_RESET_CAPPED:format(ns.FormatDuration(nextIn)) or L.TIP_LOCKOUT_SERVER
        end
    end
    local cntCol = (count >= CAP and C.emberRim) or (count >= CAP - 1 and C.amber) or C.text2
    tip:SetOwner(owner, UI.TipAnchor(owner))
    tip:ClearLines()
    UI.TipHeader(tip, title, titleCol, ("%d/%d"):format(count, CAP), cntCol)
    tip:AddLine(body, bodyCol[1], bodyCol[2], bodyCol[3], true)
    if reason == "capped" and altAtRisk(count) then
        tip:AddLine(L.MSG_ALT_RESET_RISK, C.amber[1], C.amber[2], C.amber[3], true)
    end
    if reason == "capped" then
        UI.TipSpacer(tip)
        UI.TipHint(tip, L.TIP_SHIFT_FORCE_KEY or "Shift-click", L.TIP_SHIFT_FORCE_ACT or "Try anyway")
    end
    tip:Show()
end

-- Called directly from a user click on a reset button.
function Lockouts.TriggerReset(allowCapOverride)
    local L = ns.L or {}
    local shift = type(IsShiftKeyDown) == "function" and IsShiftKeyDown()
    local ok, reason, nextIn = Lockouts.CanReset(allowCapOverride or shift)
    if not ok then
        if reason == "combat" then
            ns.Print(L.MSG_RESET_BLOCKED_COMBAT)
        elseif reason == "inside" then
            ns.Print(L.MSG_RESET_BLOCKED_INSIDE)
        elseif reason == "leader" then
            ns.Print(L.MSG_RESET_BLOCKED_LEADER)
        elseif reason == "capped" and not nextIn then
            ns.Print(L.TIP_LOCKOUT_SERVER .. (altAtRisk(CAP) and " " .. L.MSG_ALT_RESET_RISK or ""))
        elseif reason == "capped" then
            -- Name the wait in chat too, not only in the tooltip.
            local wait = L.MSG_RESET_BLOCKED_CAPPED:format(ns.FormatDuration(nextIn))
            ns.Print(altAtRisk(CAP) and L.MSG_ALT_RESET_RISK .. " " .. wait or wait)
        end
        return false, reason
    end
    if type(ResetInstances) == "function" then
        local called = pcall(ResetInstances)
        if called then
            -- Wait for genuine CHAT_MSG_SYSTEM (INSTANCE_RESET_SUCCESS) before clearing activeInstance
            -- so failed group resets ("players still inside") never cause duplicate lockout counts.
            return true, "ok"
        end
    end
    return false, "api"
end

function Lockouts.ClearAll()
    clearDoor()
    if not ns.db then return end
    slotTimerGen = slotTimerGen + 1
    reconcileGen = reconcileGen + 1
    scheduledForTime = nil
    ns.db.lockoutWasCapped = false
    ns.db.lockouts = {}
    currentVisit, warnedAlt = nil, nil
    ns.db.entryDeniedUntil, lastDenial = nil, nil
    latestTransfer = nil
    ns.db.activeInstances = {}
    ns.Emit("LOCKOUTS_CHANGED")
end

-- Older builds kept only the entrance timestamp. Extend existing rows
-- from matching evidence before the first prune, including on the reset
-- alt. Never reconstruct new visits from the list of personal bests.
local function recoverVisitTimes()
    local db, now = ns.db, ns.Now()
    for _, row in ipairs(db.lockouts) do
        if type(row) == "table" and not row.lastAt and ns.PlainNum(row.time) then
            local match, exit
            for who, cur in pairs(db.activeInstances) do
                local same = row.owner and who == row.owner
                if not row.owner and row.char then same = who:sub(1, #row.char + 1) == row.char .. "-" end
                if same and cur.enteredAt == row.time and cur.instanceID == row.instanceID and cur.counted then
                    if match then match, exit = nil, nil; break end
                    match, exit = who, cur.exitedAt or cur.loggedOutAt
                end
            end
            if match then row.owner = match end
            if not exit then
                for _, run in ipairs(db.runHistory) do
                    local same = row.owner and row.owner == run.owner
                    if not row.owner and not run.owner then same = row.char and row.char == run.char end
                    if same and run.instanceID == row.instanceID and ns.PlainNum(run.at)
                        and ns.PlainNum(run.duration) and run.at - run.duration == row.time then
                        exit = run.at
                        break
                    end
                end
            end
            row.lastAt = ns.PlainNum(exit) and exit >= row.time and exit <= now and exit or row.time
        end
    end
end

-- A refused character can be redirected before PLAYER_LOGIN.
ns.On("DB_READY", function()
    recoverVisitTimes()
    ns.RegisterEvent("CHAT_MSG_SYSTEM", function(_, msg)
        if ns.loggedIn then Lockouts.OnSystemMessage(msg) else handleDenial(msg) end
    end)
    local function onError(_, kind, msg) handleDenial(msg or kind) end
    ns.RegisterEvent("UI_ERROR_MESSAGE", onError)
    ns.RegisterEvent("UI_ERROR_POPUP", onError)
    ns.RegisterEvent("UI_INFO_MESSAGE", onError)
end)

ns.On("LOGIN", function()
    arrived = true
    if C_ChatInfo and type(C_ChatInfo.RegisterAddonMessagePrefix) == "function" then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, ADDON_PREFIX)
    end
    ns.RegisterEvent("PLAYER_ENTERING_WORLD", function(_, initial, reload)
        lootingItem = nil
        local reloaded = not ns.IsSecret(reload) and reload == true
        if reloaded then arrived = nil end
        -- A positive map ID can resume a saved visit immediately.
        if ns.Tracker.waitingForMap then
            local visit = Lockouts.GetCurrentInstance()
            loadingVisit = visit and not visit.resetOffline and not visit.refused
        else
            Lockouts.OnZoneCheck()
            warnBeforeReset()
        end
        local open = Lockouts.GetCurrentInstance()
        if reloaded and open and open.late then watchLate() end
        scheduleZoneReconcile(not ns.IsSecret(initial) and not ns.IsSecret(reload) and initial == false and reload == false)
    end)
    ns.RegisterEvent("LOADING_SCREEN_DISABLED", confirmZone)
    ns.RegisterEvent("ZONE_CHANGED_NEW_AREA", function()
        local door = freshDoor or exitDoor
        if door and (door.exitedAt ~= ns.Now() or ns.Tracker.InCityOrResting(false)) then clearDoor() end
        Lockouts.OnZoneCheck()
    end)
    ns.RegisterEvent("PLAYER_LEAVING_WORLD", clearDoor)
    ns.RegisterEvent("PLAYER_UPDATE_RESTING", function()
        if (freshDoor or exitDoor) and ns.Tracker.InCityOrResting(false) then clearDoor() end
    end)
    ns.RegisterEvent("ZONE_CHANGED", function() Lockouts.ReconcileZone() end)
    ns.RegisterEvent("ZONE_CHANGED_INDOORS", function() Lockouts.ReconcileZone() end)
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function() Lockouts.OnActivity() end)
    -- Only LOOT_OPENED tells us whether this came from a bag. Fast loot
    -- without an open event can still be confirmed by actual loot or money.
    ns.RegisterEvent("LOOT_READY", function() Lockouts.ReconcileZone() end)
    ns.RegisterEvent("LOOT_OPENED", function(_, _, fromItem)
        lootingItem = ns.IsSecret(fromItem) or fromItem == true
        if not lootingItem then Lockouts.OnActivity() end
    end)
    ns.RegisterEvent("LOOT_CLOSED", function() lootingItem = nil end)
    ns.RegisterEvent("ENCOUNTER_END", function() Lockouts.OnActivity() end)
    ns.RegisterEvent("GROUP_ROSTER_UPDATE", warnBeforeReset)
    ns.RegisterEvent("CHAT_MSG_ADDON", function(_, prefix, msg, channel, sender)
        Lockouts.OnAddonMessage(prefix, msg, channel, sender)
    end)
    ns.RegisterEvent("PLAYER_LOGOUT", function()
        local cur = getActive()
        if cur then
            cur.loggedOutAt = ns.Now()
            if cur.inside then
                closeVisit(cur.loggedOutAt)
                cur.leftSpot = subzone()
            end
            cur.wasReload = ns.pendingReload and true or false
            cur.wasInGroup = isInAnyGroup()
        end
    end)
    -- The initial check runs on PLAYER_ENTERING_WORLD with a settled zone.
end)
