-- Tracker.lua: live GPH via CHAT_MSG_LOOT & CHAT_MSG_MONEY (never logs existing bag gear!),
-- explicit Start/Pause with silent persistence across logout/login/char-switch,
-- and instance run timer with personal bests (PB).
local _, ns = ...

local Tracker = {}
ns.Tracker = Tracker

local MIN_PB_SECONDS = 30
local MAX_RECENT = 200
local MAX_RUN_HISTORY = 20

local freeBagSlots = nil
local lastMoney = nil
local lastRepairEstimate = 0
local pendingRepairAmount = 0
local pendingRepairAt = 0
local lastMerchantSpend = 0
local lastMerchantSpendAt = 0
local inMerchant = false
local inTrade = false
local inMail = false
local inBank = false
local inAuction = false
local blockPushedUntil = 0
local pendingItemLoads = {}
local pendingStandaloneAlerts = {}
local pbFlashUntil = 0
local consumableSnap = nil
local lastShareSentAt = -1000
local SHARE_COOLDOWN_SEC = 5

local CONSUMABLE_CLASS = { [0] = true, [5] = true, [6] = true }

local lootPatterns = nil
local moneyPatterns = nil

-- ---------------------------------------------------------------------------
-- Locale-safe WoW CHAT_MSG_LOOT & CHAT_MSG_MONEY parsers (enUS, deDE, all locales)
-- Supports |cffRRGGBB, Forever 16001 |cnIQ2: links, bare |Hitem: links, and plain [Name].
-- ---------------------------------------------------------------------------
local function extractItemFromCapture(raw)
    if not ns.PlainStr(raw) or raw == "" then return nil, nil end
    local link = raw:match("(|c[^|]+|Hitem:[^|]+|h.-|h|r)")
        or raw:match("(|Hitem:[^|]+|h.-|h)")
    if link then
        local id = tonumber(link:match("item:(%d+)"))
        if id and id > 0 then
            return link, id
        end
        return nil, nil
    end
    local plainName = raw:match("^%s*%[(.-)%]%s*$")
    if plainName and plainName ~= "" then
        local instFn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        if type(instFn) == "function" then
            local ok, id = pcall(instFn, plainName)
            if ok and ns.PlainNum(id) and id > 0 then
                return "item:" .. tostring(id), id
            end
        end
    end
    return nil, nil
end

function Tracker.ItemKey(itemLink, itemID)
    if ns.PlainStr(itemLink) then
        local body = itemLink:match("|Hitem:([^|]+)|h")
        if body then
            local id, _, _, _, _, _, suffix = body:match("^(%d+):([^:]*):([^:]*):([^:]*):([^:]*):([^:]*):([^:]*)")
            if id then
                local suf = (suffix and suffix ~= "" and suffix ~= "0") and suffix or "0"
                return "item:" .. id .. ":" .. suf
            end
            local simpleID = body:match("^(%d+)")
            if simpleID then return "item:" .. simpleID .. ":0" end
        end
    end
    if ns.PlainNum(itemID) then
        return "item:" .. tostring(itemID) .. ":0"
    end
    return itemLink and tostring(itemLink) or nil
end

local function buildGlobalPattern(fmt, captureLink, captureQty)
    if not ns.PlainStr(fmt) or fmt == "" then return nil, false end
    local qtyFirst = false
    if captureLink and captureQty then
        local posS = fmt:find("%%%d+%$s") or fmt:find("%%s")
        local posD = fmt:find("%%%d+%$d") or fmt:find("%%d")
        if posS and posD and posD < posS then
            qtyFirst = true
        end
    end
    local s = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    if captureLink then
        s = s:gsub("%%%%%d+%%%$s", "(.+)", 1)
        s = s:gsub("%%%%s", "(.+)", 1)
    end
    if captureQty then
        s = s:gsub("%%%%%d+%%%$d", "(%%d+)", 1)
        s = s:gsub("%%%%d", "(%%d+)", 1)
    end
    return "^" .. s .. "$", qtyFirst
end

local function ensureLootPatterns()
    if lootPatterns then return lootPatterns end
    lootPatterns = {}
    local defs = {
        { fmt = LOOT_ITEM_SELF_MULTIPLE,            multi = true,  pushed = false },
        { fmt = LOOT_ITEM_PUSHED_SELF_MULTIPLE,     multi = true,  pushed = true  },
        { fmt = LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE, multi = true,  pushed = false },
        { fmt = LOOT_ITEM_SELF,                     multi = false, pushed = false },
        { fmt = LOOT_ITEM_PUSHED_SELF,              multi = false, pushed = true  },
        { fmt = LOOT_ITEM_BONUS_ROLL_SELF,          multi = false, pushed = false },
    }
    for i = 1, #defs do
        local p, qtyFirst = buildGlobalPattern(defs[i].fmt, true, defs[i].multi)
        if p then
            lootPatterns[#lootPatterns + 1] = {
                pat = p,
                multi = defs[i].multi,
                pushed = defs[i].pushed,
                qtyFirst = qtyFirst,
            }
        end
    end
    return lootPatterns
end

local function ensureMoneyPatterns()
    if moneyPatterns then return moneyPatterns end
    local function amtPat(fmt, fallbackWord)
        if ns.PlainStr(fmt) and fmt ~= "" then
            local s = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
            s = s:gsub("%%%%%d+%%%$d", "(%%d+)", 1)
            s = s:gsub("%%%%d", "(%%d+)", 1)
            return s
        end
        return "(%d+)%s*" .. fallbackWord
    end
    moneyPatterns = {
        gold   = amtPat(GOLD_AMOUNT, "Gold"),
        silver = amtPat(SILVER_AMOUNT, "Silber"),
        copper = amtPat(COPPER_AMOUNT, "Kupfer"),
    }
    return moneyPatterns
end

function Tracker.ResetPatterns()
    lootPatterns = nil
    moneyPatterns = nil
end

function Tracker.ParseSelfLoot(msg)
    if not ns.PlainStr(msg) then return nil, nil, nil, false end
    local pats = ensureLootPatterns()
    for i = 1, #pats do
        local entry = pats[i]
        if entry.multi then
            local a, b = msg:match(entry.pat)
            if a and b then
                local rawLink, qtyStr = a, b
                if entry.qtyFirst then rawLink, qtyStr = b, a end
                local link, id = extractItemFromCapture(rawLink)
                if link and id then
                    return link, id, tonumber(qtyStr) or 1, entry.pushed
                end
            end
        else
            local rawLink = msg:match(entry.pat)
            if rawLink then
                local link, id = extractItemFromCapture(rawLink)
                if link and id then
                    return link, id, 1, entry.pushed
                end
            end
        end
    end
    return nil, nil, nil, false
end

function Tracker.ParseLootMoney(msg)
    if not ns.PlainStr(msg) then return 0 end
    local mp = ensureMoneyPatterns()
    local g = tonumber(msg:match(mp.gold)) or 0
    local s = tonumber(msg:match(mp.silver)) or 0
    local c = tonumber(msg:match(mp.copper)) or 0
    return g * 10000 + s * 100 + c
end

-- ---------------------------------------------------------------------------
-- Session state (starts calmly Ready/Idle until user clicks Start; once running,
-- persists silently across logout, group reset, /reload and char switches)
-- ---------------------------------------------------------------------------
local function snapshotBagSlots()
    local slots = {}
    if not C_Container or type(C_Container.GetContainerNumSlots) ~= "function" then
        return slots
    end
    local maxBag = tonumber(NUM_BAG_SLOTS) or 4
    for bag = 0, maxBag do
        local okN, numSlots = pcall(C_Container.GetContainerNumSlots, bag)
        if okN and ns.PlainNum(numSlots) and numSlots > 0 then
            for slot = 1, numSlots do
                local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if okI and type(info) == "table" and ns.PlainNum(info.itemID) then
                    local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
                    local key = Tracker.ItemKey(link, info.itemID)
                    if key then slots[bag .. ":" .. slot] = key end
                end
            end
        end
    end
    return slots
end

local function getItemClassID(link, itemID)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if type(fn) ~= "function" then return nil end
    local ok, _, _, _, _, _, classID = pcall(fn, link or itemID)
    if ok and ns.PlainNum(classID) then return classID end
    return nil
end

local function scanConsumables()
    local snap = {}
    if not C_Container or type(C_Container.GetContainerNumSlots) ~= "function" then
        return snap
    end
    local maxBag = tonumber(NUM_BAG_SLOTS) or 4
    for bag = 0, maxBag do
        local okN, numSlots = pcall(C_Container.GetContainerNumSlots, bag)
        if okN and ns.PlainNum(numSlots) and numSlots > 0 then
            for slot = 1, numSlots do
                local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if okI and type(info) == "table" and ns.PlainNum(info.itemID) and not info.hasLoot then
                    local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
                    local cid = getItemClassID(link, info.itemID)
                    if cid and CONSUMABLE_CLASS[cid] then
                        local id = info.itemID
                        local stack = ns.PlainNum(info.stackCount) and info.stackCount or 1
                        local rec = snap[id]
                        if not rec then
                            snap[id] = {
                                id = id,
                                link = link,
                                count = stack,
                                isBound = info.isBound and true or false,
                            }
                        else
                            rec.count = rec.count + stack
                            if link and not rec.link then rec.link = link end
                            if info.isBound then rec.isBound = true end
                        end
                    end
                end
            end
        end
    end
    return snap
end

function Tracker.SnapshotConsumables()
    consumableSnap = scanConsumables()
end

local function newSession(startRunning, now)
    local t = now or ns.Now()
    return {
        running = startRunning and true or false,
        autoPauseReason = nil,
        elapsed = 0,
        resumedAt = startRunning and t or nil,
        startedAt = startRunning and t or nil,
        rawCopper = 0,
        itemCopper = 0,
        repairCopper = 0,
        consumableCopper = 0,
        goalAlerted = false,
        goalAlertedGold = 0,
        items = {},
        recent = {},
        zoneRaw = {},
        zoneNames = {},
        zoneElapsed = {},
        activeZoneKey = nil,
        activeZoneSince = nil,
        skipDE = {},
        baselineSlots = startRunning and snapshotBagSlots() or nil,
        runsCompleted = 0,
    }
end

local function ensureSession()
    if not ns.db then ns.InitDB() end
    if type(ns.db.session) ~= "table" then
        ns.db.session = newSession(false)
    end
    local s = ns.db.session
    if type(s.items) ~= "table" then s.items = {} end
    if type(s.recent) ~= "table" then s.recent = {} end
    if type(s.zoneRaw) ~= "table" then s.zoneRaw = {} end
    if type(s.zoneNames) ~= "table" then s.zoneNames = {} end
    if type(s.zoneElapsed) ~= "table" then s.zoneElapsed = {} end
    if not ns.PlainNum(s.elapsed) then s.elapsed = 0 end
    if not ns.PlainNum(s.rawCopper) then s.rawCopper = 0 end
    if not ns.PlainNum(s.itemCopper) then s.itemCopper = 0 end
    if not ns.PlainNum(s.repairCopper) then s.repairCopper = 0 end
    if not ns.PlainNum(s.consumableCopper) then s.consumableCopper = 0 end
    if s.running == nil then s.running = false end
    return s
end

local function ensureLifetime()
    if not ns.db then ns.InitDB() end
    if type(ns.db.lifetime) ~= "table" then
        ns.db.lifetime = {
            elapsed = 0,
            rawCopper = 0,
            vendorCopper = 0,
            ahEstCopper = 0,
            repairCopper = 0,
            consumableCopper = 0,
            zones = {},
        }
    end
    local lt = ns.db.lifetime
    if type(lt.zones) ~= "table" then lt.zones = {} end
    if not ns.PlainNum(lt.consumableCopper) then lt.consumableCopper = 0 end
    return lt
end

local function currentFarmZone()
    local okInst, inInst, instType = false, false, nil
    if type(IsInInstance) == "function" then
        okInst, inInst, instType = pcall(IsInInstance)
    end
    if okInst then
        if inInst and (instType == "party" or instType == "raid") then
            local instName, instID
            if type(GetInstanceInfo) == "function" then
                local okG, n, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
                if okG then
                    if ns.PlainStr(n) and n ~= "" then instName = n end
                    if ns.PlainNum(id) and id > 0 then instID = id end
                end
            end
            local cur = ns.Lockouts and ns.Lockouts.GetCurrentInstance and ns.Lockouts.GetCurrentInstance()
            if not instName and cur and ns.PlainStr(cur.name) then instName = cur.name end
            if not instID and cur and ns.PlainNum(cur.instanceID) and cur.instanceID > 0 then instID = cur.instanceID end
            local idKey = instID and tostring(instID) or tostring(instName or "instance")
            return "inst:" .. idKey, instName or "Instance", true
        end
    else
        local inst = ns.Lockouts and ns.Lockouts.GetCurrentInstance and ns.Lockouts.GetCurrentInstance()
        if inst then
            local idKey = (ns.PlainNum(inst.instanceID) and inst.instanceID > 0)
                and tostring(inst.instanceID) or tostring(inst.name or "instance")
            return "inst:" .. idKey, inst.name or "Instance", true
        end
    end
    local zName
    if type(GetRealZoneText) == "function" then
        local ok, z = pcall(GetRealZoneText)
        if ok and ns.PlainStr(z) and z ~= "" then zName = z end
    end
    if not zName and type(GetZoneText) == "function" then
        local ok, z = pcall(GetZoneText)
        if ok and ns.PlainStr(z) and z ~= "" then zName = z end
    end
    zName = zName or "Open World"
    return "world:" .. zName, zName, false
end

local function recordZoneMeta(s, zk, zName, isInst)
    if not zk then return end
    if type(s.zoneNames) ~= "table" then s.zoneNames = {} end
    local rec = s.zoneNames[zk]
    if not rec then
        s.zoneNames[zk] = { name = zName or zk, isInstance = isInst and true or false }
    elseif zName and zName ~= "" then
        rec.name = zName
        if isInst then rec.isInstance = true end
    end
end

local function flushActiveZoneTime(s, now)
    if type(s) ~= "table" then return end
    local t = now or ns.Now()
    if s.running and s.activeZoneKey and ns.PlainNum(s.activeZoneSince) and t >= s.activeZoneSince then
        local dt = t - s.activeZoneSince
        if dt > 0 then
            if type(s.zoneElapsed) ~= "table" then s.zoneElapsed = {} end
            s.zoneElapsed[s.activeZoneKey] = (s.zoneElapsed[s.activeZoneKey] or 0) + dt
        end
    end
    s.activeZoneSince = nil
    s.activeZoneKey = nil
end

local function switchActiveZone(s, now, zk, zName, zInst)
    if type(s) ~= "table" then return end
    local t = now or ns.Now()
    flushActiveZoneTime(s, t)
    if not s.running then return end
    if not zk then
        zk, zName, zInst = currentFarmZone()
    end
    recordZoneMeta(s, zk, zName, zInst)
    s.activeZoneKey = zk
    s.activeZoneSince = t
end

local function accumulateSessionInto(dst, s, now)
    if type(s) ~= "table" then return end
    local trim = type(s.statsTrim) == "table" and s.statsTrim or nil
    local live = (s.running and ns.PlainNum(s.resumedAt) and now >= s.resumedAt) and (now - s.resumedAt) or 0
    local el = math.max(0, (s.elapsed or 0) + live - (trim and trim.elapsed or 0))
    dst.elapsed = (dst.elapsed or 0) + el
    dst.rawCopper = (dst.rawCopper or 0) + math.max(0, (s.rawCopper or 0) - (trim and trim.rawCopper or 0))
    dst.repairCopper = (dst.repairCopper or 0) + math.max(0, (s.repairCopper or 0) - (trim and trim.repairCopper or 0))
    dst.consumableCopper = (dst.consumableCopper or 0) + math.max(0, (s.consumableCopper or 0) - (trim and trim.consumableCopper or 0))

    local function zoneRec(zk)
        local z = dst.zones[zk]
        if not z then
            local meta = s.zoneNames and s.zoneNames[zk]
            z = {
                key = zk,
                name = (meta and meta.name) or zk:gsub("^inst:", ""):gsub("^world:", ""),
                isInstance = (meta and meta.isInstance) or (zk:sub(1, 5) == "inst:"),
                rawCopper = 0,
                vendorCopper = 0,
                ahEstCopper = 0,
                runs = 0,
                elapsed = 0,
                runSec = 0,
            }
            dst.zones[zk] = z
        elseif s.zoneNames and s.zoneNames[zk] and s.zoneNames[zk].name then
            z.name = s.zoneNames[zk].name
        end
        return z
    end

    local tZoneEl = trim and trim.zoneElapsed
    local activeKey = (s.running and s.activeZoneKey and ns.PlainNum(s.activeZoneSince) and now >= s.activeZoneSince)
        and s.activeZoneKey or nil
    local activeDt = activeKey and (now - s.activeZoneSince) or 0
    local seenActive = false
    if type(s.zoneElapsed) == "table" then
        for zk, sec in pairs(s.zoneElapsed) do
            if ns.PlainNum(sec) then
                local tot = sec + ((zk == activeKey) and activeDt or 0)
                if zk == activeKey then seenActive = true end
                local netSec = math.max(0, tot - (tZoneEl and tZoneEl[zk] or 0))
                if netSec > 0 then
                    local z = zoneRec(zk)
                    z.elapsed = (z.elapsed or 0) + netSec
                end
            end
        end
    end
    if activeKey and not seenActive and activeDt > 0 then
        local netSec = math.max(0, activeDt - (tZoneEl and tZoneEl[activeKey] or 0))
        if netSec > 0 then
            local z = zoneRec(activeKey)
            z.elapsed = (z.elapsed or 0) + netSec
        end
    end

    local tZoneRaw = trim and trim.zoneRaw
    if type(s.zoneRaw) == "table" then
        for zk, amt in pairs(s.zoneRaw) do
            if ns.PlainNum(amt) and amt > 0 then
                local netAmt = math.max(0, amt - (tZoneRaw and tZoneRaw[zk] or 0))
                if netAmt > 0 then
                    local z = zoneRec(zk)
                    z.rawCopper = z.rawCopper + netAmt
                end
            end
        end
    end

    local tZoneItems = trim and trim.zoneItems
    if type(s.items) == "table" then
        for itemKey, entry in pairs(s.items) do
            local unit = entry.unitValue or 0
            local isVendor = (entry.source == "VND")
            local itTrim = tZoneItems and tZoneItems[itemKey]
            if type(entry.zoneCounts) == "table" and next(entry.zoneCounts) then
                local sumZones = 0
                for zk, cnt in pairs(entry.zoneCounts) do
                    if ns.PlainNum(cnt) and cnt > 0 then
                        sumZones = sumZones + cnt
                        local netCnt = math.max(0, cnt - (itTrim and itTrim[zk] or 0))
                        if netCnt > 0 then
                            local val = unit * netCnt
                            local z = zoneRec(zk)
                            if isVendor then
                                dst.vendorCopper = (dst.vendorCopper or 0) + val
                                z.vendorCopper = z.vendorCopper + val
                            else
                                dst.ahEstCopper = (dst.ahEstCopper or 0) + val
                                z.ahEstCopper = z.ahEstCopper + val
                            end
                        end
                    end
                end
                local unzoned = math.max(0, (entry.count or 0) - sumZones)
                if unzoned > 0 then
                    local netUnz = math.max(0, unzoned - (itTrim and itTrim["__none__"] or 0))
                    if netUnz > 0 then
                        local val = unit * netUnz
                        if isVendor then
                            dst.vendorCopper = (dst.vendorCopper or 0) + val
                        else
                            dst.ahEstCopper = (dst.ahEstCopper or 0) + val
                        end
                    end
                end
            else
                local zk = entry.zoneKey or "__none__"
                local cnt = entry.count or 0
                local netCnt = math.max(0, cnt - (itTrim and itTrim[zk] or 0))
                if netCnt > 0 then
                    local val = unit * netCnt
                    if isVendor then
                        dst.vendorCopper = (dst.vendorCopper or 0) + val
                    else
                        dst.ahEstCopper = (dst.ahEstCopper or 0) + val
                    end
                    if entry.zoneKey then
                        local z = zoneRec(entry.zoneKey)
                        if isVendor then
                            z.vendorCopper = z.vendorCopper + val
                        else
                            z.ahEstCopper = z.ahEstCopper + val
                        end
                    end
                end
            end
        end
    end
end

local function commitSessionToLifetime(s, now)
    if type(s) ~= "table" then return end
    local live = (s.running and ns.PlainNum(s.resumedAt) and now >= s.resumedAt) and (now - s.resumedAt) or 0
    local el = (s.elapsed or 0) + live
    local gross = (s.rawCopper or 0) + (s.itemCopper or 0)
    if el <= 0 and gross <= 0 and (s.repairCopper or 0) <= 0 and (s.consumableCopper or 0) <= 0 then return end
    accumulateSessionInto(ensureLifetime(), s, now)
end

local function recomputeItemTotal(s)
    local total = 0
    for _, entry in pairs(s.items) do
        total = total + (entry.totalValue or 0)
    end
    s.itemCopper = total
end

-- ---------------------------------------------------------------------------
-- Regular free bag slots (for quiet <= 6 slots warning; excludes quivers/soul bags)
-- ---------------------------------------------------------------------------
function Tracker.RefreshBagSpace()
    local prev = freeBagSlots
    if not C_Container or type(C_Container.GetContainerNumSlots) ~= "function" then
        freeBagSlots = nil
        return prev ~= freeBagSlots
    end
    local free, sawBag = 0, false
    local maxBag = tonumber(NUM_BAG_SLOTS) or 4
    for bag = 0, maxBag do
        local okN, numSlots = pcall(C_Container.GetContainerNumSlots, bag)
        if okN and ns.PlainNum(numSlots) and numSlots > 0 then
            local bagType = 0
            local okF, freeCount, bType = false, nil
            if type(C_Container.GetContainerNumFreeSlots) == "function" then
                okF, freeCount, bType = pcall(C_Container.GetContainerNumFreeSlots, bag)
                if okF and ns.PlainNum(bType) then bagType = bType end
            end
            if bagType == 0 then
                sawBag = true
                if okF and ns.PlainNum(freeCount) then
                    free = free + freeCount
                else
                    local occ = 0
                    for slot = 1, numSlots do
                        local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                        if okI and type(info) == "table" and ns.PlainNum(info.itemID) then
                            occ = occ + 1
                        end
                    end
                    free = free + math.max(0, numSlots - occ)
                end
            end
        end
    end
    freeBagSlots = sawBag and free or nil
    return prev ~= freeBagSlots
end

function Tracker.GetFreeBagSlots()
    return freeBagSlots
end

-- ---------------------------------------------------------------------------
-- Session controls: Start / Pause / Resume / Reset
-- ---------------------------------------------------------------------------
local function pauseActiveRunForSession(now)
    if not ns.db or type(ns.db.run) ~= "table" then return end
    local r = ns.db.run
    local t = now or ns.Now()
    if ns.PlainNum(r.resumedAt) and t >= r.resumedAt then
        r.elapsed = (r.elapsed or 0) + (t - r.resumedAt)
    end
    r.resumedAt = nil
    r.sessionPaused = true
end

local function resumeActiveRunForSession(now)
    if not ns.db or type(ns.db.run) ~= "table" then return end
    local r = ns.db.run
    if r.sessionPaused then
        r.sessionPaused = false
        if not r.corpsePaused and not r.resumedAt then
            r.resumedAt = now or ns.Now()
        end
    end
end

function Tracker.StartSession()
    local s = ensureSession()
    local now = ns.Now()
    local changed = false
    if not s.running then
        if not s.startedAt then
            s.startedAt = now
            s.baselineSlots = snapshotBagSlots()
        end
        s.running = true
        s.autoPauseReason = nil
        s.resumedAt = now
        switchActiveZone(s, now)
        Tracker.SnapshotConsumables()
        changed = true
    end
    if ns.db and type(ns.db.run) == "table" and ns.db.run.sessionPaused then
        resumeActiveRunForSession(now)
        changed = true
    end
    if changed then
        ns.Emit("TRACKER_UPDATED")
    end
end

function Tracker.PauseSession(autoReason)
    local s = ensureSession()
    local now = ns.Now()
    local wasRunning = s.running and true or false
    if autoReason == nil then
        s.autoPauseReason = nil
    elseif (autoReason == "afk" or autoReason == "resting") and (s.running or s.autoPauseReason ~= nil) then
        s.autoPauseReason = autoReason
    end
    if wasRunning then
        flushActiveZoneTime(s, now)
        if ns.PlainNum(s.resumedAt) and now >= s.resumedAt then
            s.elapsed = (s.elapsed or 0) + (now - s.resumedAt)
        end
        s.resumedAt = nil
        s.running = false
    end
    if wasRunning or autoReason == nil then
        pauseActiveRunForSession(now)
        ns.Emit("TRACKER_UPDATED")
    end
end

local function isPlayerAFK()
    if type(UnitIsAFK) ~= "function" then return false end
    local ok, v = pcall(UnitIsAFK, "player")
    if not ok or not ns.Plain(v) then return false end
    if type(v) == "boolean" then return v end
    if type(v) == "number" then return v ~= 0 end
    return false
end

local function isPlayerResting()
    if type(IsResting) ~= "function" then return false end
    local ok, v = pcall(IsResting)
    if not ok or not ns.Plain(v) then return false end
    if type(v) == "boolean" then return v end
    if type(v) == "number" then return v ~= 0 end
    return false
end

local function isInFarmInstance()
    if type(IsInInstance) ~= "function" then return false end
    local ok, inInst, instType = pcall(IsInInstance)
    return ok and inInst == true and (instType == "party" or instType == "raid")
end

local CAPITAL_CITIES = {
    ["orgrimmar"] = true,
    ["stormwind city"] = true,
    ["sturmwind"] = true,
    ["ironforge"] = true,
    ["eisenschmiede"] = true,
    ["darnassus"] = true,
    ["undercity"] = true,
    ["unterstadt"] = true,
    ["thunder bluff"] = true,
    ["donnerfels"] = true,
}

local function isCapitalCityZone()
    if isInFarmInstance() then return false end
    local z
    if type(GetRealZoneText) == "function" then
        local ok, v = pcall(GetRealZoneText)
        if ok and ns.PlainStr(v) and v ~= "" then z = v end
    end
    if not z and type(GetZoneText) == "function" then
        local ok, v = pcall(GetZoneText)
        if ok and ns.PlainStr(v) and v ~= "" then z = v end
    end
    if not z then return false end
    local trimmed = z:match("^%s*(.-)%s*$")
    if not trimmed or trimmed == "" then return false end
    local norm = trimmed:gsub("Ä", "ä"):gsub("Ö", "ö"):gsub("Ü", "ü"):lower()
    return CAPITAL_CITIES[norm] == true
end

local function isPlayerInCityOrResting()
    return isPlayerResting() or isCapitalCityZone()
end

local function isPlayerDeadOrGhost()
    if type(UnitIsDeadOrGhost) ~= "function" then return false end
    local ok, v = pcall(UnitIsDeadOrGhost, "player")
    return ok and v == true
end

local function finishStaleRunOutside(now, fromLoadingScreen)
    if not ns.db or type(ns.db.run) ~= "table" then return end
    if isInFarmInstance() then return end
    -- Keep corpse-paused run while ghost-walking back to the portal, but end it once the player
    -- ports/zones into a city (resting) or finishes a loading screen alive outside the instance.
    if isPlayerInCityOrResting() or (fromLoadingScreen and not isPlayerDeadOrGhost()) then
        Tracker.FinishRun(now or ns.Now())
    end
end

function Tracker.CheckIdleAutoPause()
    local s = ensureSession()
    local resting = isPlayerInCityOrResting()
    if resting then
        finishStaleRunOutside(ns.Now(), false)
    end
    if not (ns.db and ns.db.hud and ns.db.hud.autoPauseIdle) then
        if s.autoPauseReason ~= nil then
            s.autoPauseReason = nil
            ns.Emit("TRACKER_UPDATED")
        end
        return
    end
    local afk = isPlayerAFK()
    local idleReason = afk and "afk" or (resting and "resting" or nil)
    if idleReason then
        if s.running then
            Tracker.PauseSession(idleReason)
        elseif s.autoPauseReason ~= nil and s.autoPauseReason ~= idleReason then
            s.autoPauseReason = idleReason
            ns.Emit("TRACKER_UPDATED")
        end
    else
        if not s.running and s.autoPauseReason ~= nil then
            Tracker.StartSession()
        end
    end
end

function Tracker.TogglePause()
    local s = ensureSession()
    if s.running then
        Tracker.PauseSession()
    else
        Tracker.StartSession()
    end
end

local function currentRunItemsCopper(run, s)
    if type(run) ~= "table" or type(run.items) ~= "table" or type(s) ~= "table" or type(s.items) ~= "table" then
        return 0
    end
    local sum = 0
    for itemKey, cnt in pairs(run.items) do
        if ns.PlainNum(cnt) and cnt > 0 then
            local entry = s.items[itemKey]
            if entry and ns.PlainNum(entry.unitValue) and entry.unitValue > 0 then
                sum = sum + entry.unitValue * cnt
            end
        end
    end
    return sum
end

local function computeRunCopper(run, s)
    if type(run) ~= "table" then return 0 end
    local raw = ns.PlainNum(run.rawCopper) and run.rawCopper or 0
    local frozen = ns.PlainNum(run.frozenItemCopper) and run.frozenItemCopper or 0
    return math.max(0, math.floor(raw + frozen + currentRunItemsCopper(run, s) + 0.5))
end

local function activeWritableRun()
    if ns.db and type(ns.db.run) == "table" and not ns.db.run.corpsePaused then
        return ns.db.run
    end
    return nil
end

function Tracker.ResetSession(startImmediately)
    if not ns.db then ns.InitDB() end
    local now = ns.Now()
    if type(ns.db.session) == "table" then
        flushActiveZoneTime(ns.db.session, now)
        commitSessionToLifetime(ns.db.session, now)
        if type(ns.db.run) == "table" then
            ns.db.run.frozenItemCopper = (ns.db.run.frozenItemCopper or 0) + currentRunItemsCopper(ns.db.run, ns.db.session)
            ns.db.run.items = {}
        end
        if ns.BagActions and ns.BagActions.PersistSessionVendorLoot then
            ns.BagActions.PersistSessionVendorLoot()
        end
    end
    ns.db.session = newSession(startImmediately and true or false, now)
    if startImmediately then
        switchActiveZone(ns.db.session, now)
    end
    resumeActiveRunForSession(now)
    Tracker.SnapshotConsumables()
    ns.Emit("SESSION_ITEMS_CHANGED")
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.GetLifetimeStats(now, instancesOnly, sortBy)
    local t = now or ns.Now()
    local lt = ensureLifetime()
    local snap = {
        elapsed = lt.elapsed or 0,
        rawCopper = lt.rawCopper or 0,
        vendorCopper = lt.vendorCopper or 0,
        ahEstCopper = lt.ahEstCopper or 0,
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
            }
        end
    end
    accumulateSessionInto(snap, ns.db and ns.db.session, t)

    local pcfg = ns.db and ns.db.prices or {}
    local repairs = pcfg.deductRepairs and snap.repairCopper or 0
    local consumables = pcfg.deductConsumables and snap.consumableCopper or 0
    local costs = repairs + consumables
    local confirmed = math.max(0, snap.rawCopper + snap.vendorCopper - costs)
    local gross = snap.rawCopper + snap.vendorCopper + snap.ahEstCopper
    local total = math.max(0, gross - costs)
    local avgGph = (total > 0 and snap.elapsed >= 1)
        and math.floor(total * 3600 / math.max(60, snap.elapsed) + 0.5) or 0

    local zoneList = {}
    for _, z in pairs(snap.zones) do
        local zElapsed = z.elapsed or 0
        local zConfirmed = z.rawCopper + z.vendorCopper
        local zTotal = zConfirmed + z.ahEstCopper
        if (not instancesOnly or z.isInstance) and (zTotal > 0 or (z.runs or 0) > 0) then
            z.elapsed = zElapsed
            z.confirmed = zConfirmed
            z.total = zTotal
            z.gph = (zTotal > 0 and zElapsed >= 1)
                and math.floor(zTotal * 3600 / math.max(60, zElapsed) + 0.5) or 0
            z.safeGph = (zConfirmed > 0 and zElapsed >= 1)
                and math.floor(zConfirmed * 3600 / math.max(60, zElapsed) + 0.5) or 0
            if z.isInstance and (z.runs or 0) > 0 then
                z.avgPerRun = math.floor(zTotal / z.runs + 0.5)
                if (z.runSec or 0) > 0 then
                    z.avgRunSec = math.floor(z.runSec / z.runs + 0.5)
                elseif zElapsed > 0 then
                    z.avgRunSec = math.floor(zElapsed / z.runs + 0.5)
                else
                    z.avgRunSec = nil
                end
                local cap5 = 5 * z.avgPerRun
                z.capGph = (z.gph > 0) and math.min(z.gph, cap5) or cap5
            else
                z.avgPerRun = nil
                z.avgRunSec = nil
                z.capGph = nil
            end
            zoneList[#zoneList + 1] = z
        end
    end
    local mode = (sortBy == "gph" or sortBy == "safeGph") and sortBy or "total"
    table.sort(zoneList, function(a, b)
        local av = a[mode] or 0
        local bv = b[mode] or 0
        if av ~= bv then return av > bv end
        if a.total ~= b.total then return a.total > b.total end
        return (a.runs or 0) > (b.runs or 0)
    end)

    return {
        elapsed = snap.elapsed,
        rawCopper = snap.rawCopper,
        vendorCopper = snap.vendorCopper,
        ahEstCopper = snap.ahEstCopper,
        repairCopper = snap.repairCopper,
        consumableCopper = snap.consumableCopper,
        costs = costs,
        confirmed = confirmed,
        total = total,
        avgGph = avgGph,
        hasAH = snap.ahEstCopper > 0,
        zones = zoneList,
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
    flushActiveZoneTime(s, now)
    if curKey then
        s.activeZoneKey = curKey
        s.activeZoneSince = now
    end
end

function Tracker.ResetLifetime()
    if not ns.db then ns.InitDB() end
    local now = ns.Now()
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
                if type(entry.zoneCounts) == "table" and next(entry.zoneCounts) then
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
    end
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.RemoveLifetimeZone(zoneKey)
    if not ns.PlainStr(zoneKey) or zoneKey == "" then return false end
    if not ns.db then ns.InitDB() end
    local now = ns.Now()
    local lt = ensureLifetime()
    local removed = false

    local z = lt.zones and lt.zones[zoneKey]
    if type(z) == "table" then
        local prevGross = (lt.rawCopper or 0) + (lt.vendorCopper or 0) + (lt.ahEstCopper or 0)
        local zGross = (z.rawCopper or 0) + (z.vendorCopper or 0) + (z.ahEstCopper or 0)
        local prevEl = lt.elapsed or 0
        local zEl = z.elapsed or 0
        lt.elapsed = math.max(0, prevEl - zEl)
        lt.rawCopper = math.max(0, (lt.rawCopper or 0) - (z.rawCopper or 0))
        lt.vendorCopper = math.max(0, (lt.vendorCopper or 0) - (z.vendorCopper or 0))
        lt.ahEstCopper = math.max(0, (lt.ahEstCopper or 0) - (z.ahEstCopper or 0))
        lt.zones[zoneKey] = nil
        if not next(lt.zones) then
            lt.elapsed = 0
            lt.rawCopper = 0
            lt.vendorCopper = 0
            lt.ahEstCopper = 0
            lt.repairCopper = 0
            lt.consumableCopper = 0
        else
            local keepRatio = (prevEl > 0 and zEl > 0) and math.max(0, math.min(1, lt.elapsed / prevEl))
                or ((prevGross > 0 and zGross > 0) and math.max(0, math.min(1, (prevGross - zGross) / prevGross)) or 1)
            if keepRatio < 1 then
                lt.repairCopper = math.floor((lt.repairCopper or 0) * keepRatio + 0.5)
                lt.consumableCopper = math.floor((lt.consumableCopper or 0) * keepRatio + 0.5)
            end
        end
        removed = true
    end

    local s = ns.db.session
    if type(s) == "table" then
        flushRunningSessionForTrim(s, now)
        local trim = ensureStatsTrim(s)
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
                if type(entry.zoneCounts) == "table" and next(entry.zoneCounts) then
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
        -- If removing this zone leaves zero remaining spots in stats, also clear residual session time/costs
        local probe = { elapsed = 0, rawCopper = 0, vendorCopper = 0, ahEstCopper = 0, repairCopper = 0, consumableCopper = 0, zones = {} }
        accumulateSessionInto(probe, s, now)
        local hasOtherSpot = false
        for _, pz in pairs(probe.zones) do
            if ((pz.rawCopper or 0) + (pz.vendorCopper or 0) + (pz.ahEstCopper or 0)) > 0 or (pz.runs or 0) > 0 then
                hasOtherSpot = true
                break
            end
        end
        if not hasOtherSpot then
            trim.elapsed = s.elapsed or 0
            trim.rawCopper = s.rawCopper or 0
            trim.repairCopper = s.repairCopper or 0
            trim.consumableCopper = s.consumableCopper or 0
        end
    end

    if removed then
        ns.Emit("TRACKER_UPDATED")
    end
    return removed
end

-- ---------------------------------------------------------------------------
-- Loot & Gold recording (strictly while session.running == true)
-- ---------------------------------------------------------------------------
function Tracker.ForceVendorItem(key)
    local s = ensureSession()
    local entry = key and s.items[key]
    if not entry then return end
    local meta = ns.Prices.GetItemMeta(entry.link, entry.id)
    local vendor = (meta and meta.sellPrice) or 0
    entry.forcedVendor = true
    entry.unitValue = vendor
    entry.totalValue = vendor * (entry.count or 1)
    entry.source = "VND"
    entry.stale = false
    for i = 1, #s.recent do
        if s.recent[i].key == key then
            s.recent[i].unitValue = vendor
            s.recent[i].totalValue = vendor * (s.recent[i].qty or 1)
            s.recent[i].source = "VND"
        end
    end
    recomputeItemTotal(s)
    ns.Emit("SESSION_ITEMS_CHANGED")
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.ToggleForceVendorItem(key)
    local s = ensureSession()
    local entry = key and s.items[key]
    if not entry then return end
    if entry.forcedVendor then
        entry.forcedVendor = nil
        entry.source = nil
        Tracker.RevalueAllItems()
        ns.Emit("SESSION_ITEMS_CHANGED")
    else
        Tracker.ForceVendorItem(key)
    end
end

function Tracker.ToggleVendorOverride(key, itemID)
    local s = ensureSession()
    local entry = key and s.items[key]
    local id = itemID or (entry and entry.id)
    if not ns.PlainNum(id) and entry and ns.PlainStr(entry.link) then
        id = tonumber(entry.link:match("item:(%d+)"))
    end
    if not ns.PlainNum(id) then return false end
    if ns.Prices.IsVendorOverride(id) then
        for _, it in pairs(s.items) do
            if it.id == id or (key and it.key == key) then
                it.forcedVendor = nil
            end
        end
    end
    return ns.Prices.ToggleVendorOverride(id)
end

function Tracker.RemoveItem(key)
    local s = ensureSession()
    if not key or not s.items[key] then return end
    s.items[key] = nil
    if ns.db and type(ns.db.run) == "table" and type(ns.db.run.items) == "table" then
        ns.db.run.items[key] = nil
    end
    local kept = {}
    for i = 1, #s.recent do
        if s.recent[i].key ~= key then kept[#kept + 1] = s.recent[i] end
    end
    s.recent = kept
    recomputeItemTotal(s)
    ns.Emit("SESSION_ITEMS_CHANGED")
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.DecrementItem(key, qty)
    local s = ensureSession()
    local entry = key and s.items[key]
    if not entry then return end
    local drop = math.max(1, tonumber(qty) or 1)
    if (entry.count or 1) <= drop then
        Tracker.RemoveItem(key)
        return
    end
    entry.count = entry.count - drop
    entry.totalValue = (entry.unitValue or 0) * entry.count
    if ns.db and type(ns.db.run) == "table" and type(ns.db.run.items) == "table" and ns.db.run.items[key] then
        local nextRunCnt = ns.db.run.items[key] - drop
        ns.db.run.items[key] = (nextRunCnt > 0) and nextRunCnt or nil
    end
    if type(entry.zoneCounts) == "table" then
        local rem = drop
        local curZ = currentFarmZone()
        if curZ and entry.zoneCounts[curZ] and entry.zoneCounts[curZ] > 0 then
            local take = math.min(rem, entry.zoneCounts[curZ])
            entry.zoneCounts[curZ] = entry.zoneCounts[curZ] - take
            if entry.zoneCounts[curZ] <= 0 then entry.zoneCounts[curZ] = nil end
            rem = rem - take
        end
        if rem > 0 then
            for zk, cnt in pairs(entry.zoneCounts) do
                if rem <= 0 then break end
                local take = math.min(rem, cnt)
                entry.zoneCounts[zk] = cnt - take
                if entry.zoneCounts[zk] <= 0 then entry.zoneCounts[zk] = nil end
                rem = rem - take
            end
        end
    end
    recomputeItemTotal(s)
    ns.Emit("SESSION_ITEMS_CHANGED")
    ns.Emit("TRACKER_UPDATED")
end

local function maybeEmitBigDrop(name, quality, icon, qty, dropValue, source)
    if not ns.db or not ns.db.hud or not ns.db.hud.dropAlert then return end
    local minCopper = (tonumber(ns.db.hud.dropAlertGold) or 20) * 10000
    if ns.PlainNum(dropValue) and dropValue >= minCopper then
        ns.Emit("BIG_DROP", {
            name = name or "Item",
            quality = quality or 1,
            icon = icon or 134400,
            qty = qty or 1,
            totalValue = dropValue,
            source = source or "VND",
        })
    end
end

function Tracker.RevalueAllItems()
    local s = ensureSession()
    local minQ = (ns.db and ns.db.prices and ns.db.prices.minQuality) or 0
    local toRemove = {}
    for key, entry in pairs(s.items) do
        if entry.forcedVendor then
            local meta = ns.Prices.GetItemMeta(entry.link, entry.id)
            if meta then
                entry.pendingQualityCheck = nil
                entry.pendingDropAlertQty = nil
                entry.name = meta.name
                entry.quality = meta.quality
                entry.icon = meta.icon
                entry.unitValue = meta.sellPrice or 0
                entry.totalValue = entry.unitValue * (entry.count or 1)
            end
        else
            local unitVal, src, _, stale, saleRate, meta = ns.Prices.Evaluate(entry.link, entry.id)
            if meta then
                if entry.pendingQualityCheck and meta.quality < minQ then
                    toRemove[#toRemove + 1] = key
                else
                    entry.pendingQualityCheck = nil
                    entry.name = meta.name
                    entry.quality = meta.quality
                    entry.icon = meta.icon
                    entry.unitValue = unitVal
                    entry.totalValue = unitVal * (entry.count or 1)
                    entry.source = src
                    entry.stale = stale
                    entry.saleRate = saleRate
                    if entry.pendingDropAlertQty then
                        local q = entry.pendingDropAlertQty
                        entry.pendingDropAlertQty = nil
                        if not (ns.Prices.IsVendorOverride and ns.Prices.IsVendorOverride(entry.id)) then
                            maybeEmitBigDrop(entry.name, entry.quality, entry.icon, q, unitVal * q, src)
                        end
                    end
                end
            end
        end
    end
    for i = 1, #toRemove do
        Tracker.RemoveItem(toRemove[i])
    end
    for i = 1, #s.recent do
        local r = s.recent[i]
        local entry = s.items[r.key]
        if entry then
            r.name = entry.name
            r.quality = entry.quality
            r.icon = entry.icon
            r.unitValue = entry.unitValue
            r.totalValue = entry.unitValue * (r.qty or 1)
            r.source = entry.source
        end
    end
    recomputeItemTotal(s)
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.AddLootedItem(itemLink, itemID, qty)
    if not ns.PlainNum(qty) or qty <= 0 then return end
    local s = ensureSession()
    if not s.running then return end

    local key = Tracker.ItemKey(itemLink, itemID)
    if not key then return end
    local existing = s.items[key]
    local unitVal, src, stale, saleRate, meta
    if existing and existing.forcedVendor then
        meta = ns.Prices.GetItemMeta(itemLink, itemID)
        unitVal = (meta and meta.sellPrice) or existing.unitValue or 0
        src, stale, saleRate = "VND", false, nil
    else
        local _
        unitVal, src, _, stale, saleRate, meta = ns.Prices.Evaluate(itemLink, itemID)
    end

    local minQ = (ns.db and ns.db.prices and ns.db.prices.minQuality) or 0
    if meta and meta.quality < minQ then
        return
    end

    local now = ns.Now()
    local zk, zName, zInst = currentFarmZone()
    recordZoneMeta(s, zk, zName, zInst)
    local entry = existing
    if not entry then
        entry = {
            key = key,
            link = itemLink,
            id = itemID,
            name = (meta and meta.name) or ("Item #" .. tostring(itemID or "?")),
            quality = (meta and meta.quality) or 1,
            icon = meta and meta.icon or nil,
            count = 0,
            unitValue = unitVal,
            totalValue = 0,
            source = src,
            stale = stale,
            saleRate = saleRate,
            lastAt = now,
            zoneKey = zk,
            zoneCounts = {},
            pendingQualityCheck = (meta == nil) and true or nil,
        }
        s.items[key] = entry
    end
    if type(entry.zoneCounts) ~= "table" then entry.zoneCounts = {} end
    if zk then entry.zoneCounts[zk] = (entry.zoneCounts[zk] or 0) + qty end
    if not meta and itemID then
        pendingItemLoads[itemID] = key
        entry.pendingDropAlertQty = (entry.pendingDropAlertQty or 0) + qty
    end
    entry.count = entry.count + qty
    entry.unitValue = unitVal
    entry.totalValue = entry.unitValue * entry.count
    entry.source = src
    entry.stale = stale
    entry.saleRate = saleRate
    entry.lastAt = now

    table.insert(s.recent, 1, {
        key = key,
        link = entry.link,
        name = entry.name,
        quality = entry.quality,
        icon = entry.icon,
        qty = qty,
        unitValue = unitVal,
        totalValue = unitVal * qty,
        source = src,
        at = now,
    })
    while #s.recent > MAX_RECENT do
        table.remove(s.recent)
    end

    recomputeItemTotal(s)
    local activeRun = activeWritableRun()
    if activeRun then
        if type(activeRun.items) ~= "table" then activeRun.items = {} end
        activeRun.items[key] = (activeRun.items[key] or 0) + qty
    end
    Tracker.MarkRunActivity()
    local isVndOverride = ns.Prices.IsVendorOverride and ns.Prices.IsVendorOverride(itemID)
    if meta and not isVndOverride and not (existing and existing.forcedVendor) then
        maybeEmitBigDrop(entry.name, entry.quality, entry.icon, qty, unitVal * qty, src)
    end
    ns.Emit("SESSION_ITEMS_CHANGED")
    ns.Emit("TRACKER_UPDATED")
end

local function monoNow()
    if type(GetTime) == "function" then
        local ok, t = pcall(GetTime)
        if ok and ns.PlainNum(t) then return t end
    end
    return ns.Now()
end

local function isNonFarmUIActive()
    return inMerchant or inTrade or inMail or inBank or inAuction or (monoNow() < blockPushedUntil)
end

local function checkConsumablesDiff()
    local s = ensureSession()
    if isNonFarmUIActive() or not s.running or not (ns.db and ns.db.prices and ns.db.prices.deductConsumables) then
        consumableSnap = scanConsumables()
        return false
    end
    if not consumableSnap then
        consumableSnap = scanConsumables()
        return false
    end
    local cur = scanConsumables()
    local added = 0
    for id, prev in pairs(consumableSnap) do
        local curRec = cur[id]
        local curCount = curRec and curRec.count or 0
        if prev.count > curCount then
            local used = prev.count - curCount
            local unitVal, _, _, _, _, meta = ns.Prices.Evaluate(prev.link, id)
            if not meta then
                meta = ns.Prices.GetItemMeta(prev.link, id)
            end
            local sellPrice = (meta and meta.sellPrice) or 0
            local isGray = (meta and meta.quality == 0)
            local isBoundOrBoP = prev.isBound or (meta and meta.bindType == 1)
            if ns.PlainNum(unitVal) and unitVal > 0 and not isGray and not (sellPrice == 0 and isBoundOrBoP) then
                added = added + math.floor(used * unitVal + 0.5)
            end
        end
    end
    consumableSnap = cur
    if added > 0 then
        s.consumableCopper = (s.consumableCopper or 0) + added
        return true
    end
    return false
end

local function canAutoResumeOnLoot(s)
    if not (ns.db and ns.db.hud and ns.db.hud.autoPauseIdle == true) then
        return false
    end
    if s.autoPauseReason == nil then
        return false
    end
    -- Never auto-resume while the idle/city condition is still active (e.g. opening clams or DE in town).
    if isPlayerInCityOrResting() or isPlayerAFK() then
        return false
    end
    return true
end

local function evaluateStandaloneDropAlert(itemLink, itemID, qty)
    if not (ns.db and ns.db.hud and ns.db.hud.dropAlert == true) then return end
    if ns.Prices.IsVendorOverride and itemID and ns.Prices.IsVendorOverride(itemID) then return end
    local unitVal, src, _, _, _, meta = ns.Prices.Evaluate(itemLink, itemID)
    if not meta then
        if itemID then
            local now = monoNow()
            local prev = pendingStandaloneAlerts[itemID]
            if prev and (now - prev.at) <= 60 then
                prev.qty = (prev.qty or 0) + qty
                prev.link = itemLink or prev.link
                prev.at = now
            else
                pendingStandaloneAlerts[itemID] = { link = itemLink, qty = qty, at = now }
            end
        end
        return
    end
    local minQ = (ns.db and ns.db.prices and ns.db.prices.minQuality) or 0
    if meta.quality < minQ then return end
    maybeEmitBigDrop(meta.name, meta.quality, meta.icon, qty, unitVal * qty, src)
end

function Tracker.OnChatLoot(msg)
    local s = ensureSession()
    local wantAlert = (ns.db and ns.db.hud and ns.db.hud.dropAlert == true) or false
    local canResume = (not s.running) and canAutoResumeOnLoot(s) or false
    if not s.running and not canResume and not wantAlert then return end
    local link, id, qty, isPushed = Tracker.ParseSelfLoot(msg)
    if not link or not qty or qty <= 0 then return end
    if isPushed and isNonFarmUIActive() then
        return
    end
    if s.running then
        Tracker.AddLootedItem(link, id, qty)
        return
    end
    if canResume then
        if isPushed or isNonFarmUIActive() then return end
        Tracker.StartSession()
        Tracker.AddLootedItem(link, id, qty)
        return
    end
    -- Session is Ready/Paused: still show valuable-drop alert on genuine mob/chest/roll loot
    -- without starting the GPH session or mutating session loot/totals.
    if isPushed or isNonFarmUIActive() then return end
    evaluateStandaloneDropAlert(link, id, qty)
end

function Tracker.OnChatMoney(msg)
    local s = ensureSession()
    if not s.running and not canAutoResumeOnLoot(s) then return end
    local copper = Tracker.ParseLootMoney(msg)
    if copper > 0 then
        if not s.running then
            Tracker.StartSession()
        end
        s.rawCopper = s.rawCopper + copper
        local zk, zName, zInst = currentFarmZone()
        recordZoneMeta(s, zk, zName, zInst)
        if zk then
            s.zoneRaw[zk] = (s.zoneRaw[zk] or 0) + copper
        end
        local activeRun = activeWritableRun()
        if activeRun then
            activeRun.rawCopper = (activeRun.rawCopper or 0) + copper
        end
        Tracker.MarkRunActivity()
        ns.Emit("TRACKER_UPDATED")
    end
end

local function readRepairCost()
    if type(GetRepairAllCost) ~= "function" then return 0 end
    local ok, cost, canRepair = pcall(GetRepairAllCost)
    if ok and canRepair and ns.PlainNum(cost) and cost > 0 then
        return math.floor(cost + 0.5)
    end
    return 0
end

function Tracker.OnMoneyChanged()
    if type(GetMoney) ~= "function" then return end
    local ok, cur = pcall(GetMoney)
    if not ok or not ns.PlainNum(cur) then return end
    if lastMoney == nil then
        lastMoney = cur
        return
    end
    local delta = cur - lastMoney
    lastMoney = cur
    if delta < 0 and inMerchant then
        local s = ensureSession()
        if s.running then
            local canRep = type(CanMerchantRepair) ~= "function" or CanMerchantRepair()
            if canRep then
                local newRep = readRepairCost()
                local paidRepair = lastRepairEstimate - newRep
                local now = monoNow()
                if paidRepair > 0 and paidRepair <= -delta then
                    Tracker.AddRepairCost(paidRepair)
                    lastRepairEstimate = newRep
                    pendingRepairAmount = 0
                    lastMerchantSpend = 0
                elseif pendingRepairAmount > 0 and (now - pendingRepairAt) <= 3 and -delta == pendingRepairAmount then
                    -- Covers both RepairAllItems with delayed GetRepairAllCost and single-item repairs
                    -- where UPDATE_INVENTORY_DURABILITY fired just before PLAYER_MONEY.
                    Tracker.AddRepairCost(pendingRepairAmount)
                    lastRepairEstimate = math.min(newRep, lastRepairEstimate)
                    pendingRepairAmount = 0
                    lastMerchantSpend = 0
                else
                    -- Remember unmatched merchant spend for <= 3s in case single-item repair fires
                    -- PLAYER_MONEY before UPDATE_INVENTORY_DURABILITY / GetRepairAllCost updates.
                    lastMerchantSpend = -delta
                    lastMerchantSpendAt = now
                    lastRepairEstimate = newRep
                end
            end
        end
    end
end

function Tracker.AddRepairCost(copper)
    if not ns.PlainNum(copper) or copper <= 0 then return end
    local s = ensureSession()
    s.repairCopper = s.repairCopper + math.floor(copper + 0.5)
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.OnItemDataLoaded(itemID, success)
    if not itemID then return end
    if success == false then
        pendingItemLoads[itemID] = nil
        pendingStandaloneAlerts[itemID] = nil
        return
    end
    if not success then return end
    local key = pendingItemLoads[itemID]
    local standalone = pendingStandaloneAlerts[itemID]
    if not key and not standalone then return end
    ns.Prices.InvalidateCache()
    if key then
        Tracker.RevalueAllItems()
        local s = ns.db and ns.db.session
        local entry = s and s.items and s.items[key]
        if not entry or (not entry.pendingDropAlertQty and not entry.pendingQualityCheck) then
            pendingItemLoads[itemID] = nil
        end
    end
    if standalone then
        if (monoNow() - (standalone.at or 0)) > 60 then
            pendingStandaloneAlerts[itemID] = nil
            return
        end
        local unitVal, src, _, _, _, meta = ns.Prices.Evaluate(standalone.link, itemID)
        if meta then
            pendingStandaloneAlerts[itemID] = nil
            local isVndOverride = ns.Prices.IsVendorOverride and ns.Prices.IsVendorOverride(itemID)
            local minQ = (ns.db and ns.db.prices and ns.db.prices.minQuality) or 0
            if not isVndOverride and meta.quality >= minQ then
                maybeEmitBigDrop(meta.name, meta.quality, meta.icon, standalone.qty, unitVal * standalone.qty, src)
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Session timing & GPH (calm 60s ramp avoids absurd first-minute spikes)
-- ---------------------------------------------------------------------------
function Tracker.GetElapsed(now)
    local s = ensureSession()
    local t = now or ns.Now()
    local live = 0
    if s.running and ns.PlainNum(s.resumedAt) and t >= s.resumedAt then
        live = t - s.resumedAt
    end
    return math.max(0, (s.elapsed or 0) + live)
end

function Tracker.GetStats(now)
    local s = ensureSession()
    local elapsed = Tracker.GetElapsed(now)
    local gross = (s.rawCopper or 0) + (s.itemCopper or 0)
    local pcfg = ns.db and ns.db.prices or {}
    local repairs = pcfg.deductRepairs and (s.repairCopper or 0) or 0
    local consumables = pcfg.deductConsumables and (s.consumableCopper or 0) or 0
    local costs = repairs + consumables
    local net = math.max(0, gross - costs)
    local gph, netGph = 0, 0
    if gross > 0 and elapsed >= 1 then
        local denom = math.max(60, elapsed)
        gph = math.floor(gross * 3600 / denom + 0.5)
        netGph = math.floor(net * 3600 / denom + 0.5)
    end
    local hasData = (elapsed > 0) or (gross > 0) or ((s.repairCopper or 0) > 0) or ((s.consumableCopper or 0) > 0)
    return {
        running = s.running and true or false,
        autoPauseReason = s.autoPauseReason,
        hasData = hasData,
        elapsed = elapsed,
        freeBagSlots = freeBagSlots,
        rawCopper = s.rawCopper or 0,
        itemCopper = s.itemCopper or 0,
        repairCopper = s.repairCopper or 0,
        consumableCopper = s.consumableCopper or 0,
        deductedCosts = costs,
        gross = gross,
        net = net,
        gph = gph,
        netGph = netGph,
        recent = s.recent,
        items = s.items,
        runsCompleted = s.runsCompleted or 0,
    }
end

function Tracker.GetSortedItems()
    local s = ensureSession()
    local out = {}
    for _, entry in pairs(s.items) do
        out[#out + 1] = entry
    end
    table.sort(out, function(a, b)
        if (a.totalValue or 0) ~= (b.totalValue or 0) then
            return (a.totalValue or 0) > (b.totalValue or 0)
        end
        return (a.lastAt or 0) > (b.lastAt or 0)
    end)
    return out
end

-- ---------------------------------------------------------------------------
-- Instance Run Timer & Personal Best (PB) comparison per instance
-- ---------------------------------------------------------------------------
local function instanceKey(instID, name)
    if ns.PlainNum(instID) and instID > 0 then
        return tostring(instID)
    end
    return tostring(name or "instance")
end

function Tracker.MarkRunActivity()
    if ns.db and type(ns.db.run) == "table" then
        ns.db.run.hadActivity = true
    end
end

function Tracker.StartRun(instID, name, now)
    if not ns.db then ns.InitDB() end
    local t = now or ns.Now()
    local s = ns.db.session
    local startPaused = (type(s) == "table" and not s.running and (s.startedAt ~= nil or s.autoPauseReason ~= nil))
    local _, startChar = ns.CharKey()
    ns.db.run = {
        key = instanceKey(instID, name),
        instanceID = instID or 0,
        name = name or "Instance",
        char = startChar,
        elapsed = 0,
        resumedAt = (not startPaused) and t or nil,
        hadActivity = false,
        wasLogout = false,
        wasReload = false,
        wasInGroup = false,
        corpsePaused = false,
        sessionPaused = startPaused and true or false,
        rawCopper = 0,
        frozenItemCopper = 0,
        items = {},
    }
    ns.Emit("TRACKER_UPDATED")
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
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.ResumeRun(now)
    if not ns.db or type(ns.db.run) ~= "table" then return end
    local r = ns.db.run
    r.corpsePaused = false
    if not r.resumedAt and not r.sessionPaused then
        r.resumedAt = now or ns.Now()
    end
    ns.Emit("TRACKER_UPDATED")
end

function Tracker.FinishRun(now, forceIfActivity)
    if not ns.db or type(ns.db.run) ~= "table" then return false end
    local run = ns.db.run
    local t = now or ns.Now()
    local live = (ns.PlainNum(run.resumedAt) and t >= run.resumedAt) and (t - run.resumedAt) or 0
    local duration = math.floor((run.elapsed or 0) + live + 0.5)
    local runCopper = computeRunCopper(run, ns.db.session)
    ns.db.run = nil

    if not run.hadActivity or (duration < MIN_PB_SECONDS and not forceIfActivity) then
        ns.Emit("TRACKER_UPDATED")
        return false
    end

    local s = ensureSession()
    if s.running then
        s.runsCompleted = (s.runsCompleted or 0) + 1
    end

    local key = run.key or instanceKey(run.instanceID, run.name)
    local lt = ensureLifetime()
    local lzk = "inst:" .. key
    local lz = lt.zones[lzk]
    if not lz then
        lz = {
            key = lzk,
            name = run.name or "Instance",
            isInstance = true,
            rawCopper = 0,
            vendorCopper = 0,
            ahEstCopper = 0,
            runs = 0,
            elapsed = 0,
            runSec = 0,
        }
        lt.zones[lzk] = lz
    end
    lz.name = run.name or lz.name
    lz.runs = (lz.runs or 0) + 1
    lz.runSec = (lz.runSec or 0) + duration

    local rec = ns.db.bestRuns[key]
    local prevBest = nil
    local isNewPB = false
    if type(rec) ~= "table" then
        isNewPB = true
        rec = {
            key = key,
            name = run.name or "Instance",
            bestSec = duration,
            lastSec = duration,
            totalSec = duration,
            count = 1,
            bestAt = t,
        }
        ns.db.bestRuns[key] = rec
    else
        prevBest = rec.bestSec
        rec.name = run.name or rec.name
        rec.lastSec = duration
        rec.totalSec = (rec.totalSec or 0) + duration
        rec.count = (rec.count or 0) + 1
        if not prevBest or duration < prevBest then
            isNewPB = true
            rec.bestSec = duration
            rec.bestAt = t
            pbFlashUntil = t + 12
            if prevBest and ns.L and ns.L.MSG_NEW_PB then
                local diff = prevBest - duration
                local diffStr = ns.FormatDurationShort and ns.FormatDurationShort(diff) or ns.FormatDuration(diff)
                ns.Print(ns.L.MSG_NEW_PB:format(rec.name, ns.FormatDuration(duration), diffStr))
            end
        end
    end

    if type(ns.db.runHistory) ~= "table" then ns.db.runHistory = {} end
    local _, fallbackChar = ns.CharKey()
    local charName = (ns.PlainStr(run.char) and run.char ~= "") and run.char or fallbackChar
    table.insert(ns.db.runHistory, 1, {
        key = key,
        instanceID = run.instanceID or 0,
        name = run.name or "Instance",
        duration = duration,
        copper = runCopper,
        pb = rec.bestSec,
        isNewPB = isNewPB,
        delta = prevBest and (duration - prevBest) or nil,
        at = t,
        char = charName,
    })
    while #ns.db.runHistory > MAX_RUN_HISTORY do
        table.remove(ns.db.runHistory)
    end

    ns.Emit("TRACKER_UPDATED")
    return true
end

function Tracker.HasPBFlash()
    return pbFlashUntil > 0 and ns.Now() < pbFlashUntil
end

function Tracker.GetRunState(now)
    local t = now or ns.Now()
    local run = ns.db and ns.db.run
    if type(run) ~= "table" then
        return { active = false, pbFlash = t < pbFlashUntil }
    end
    local live = (ns.PlainNum(run.resumedAt) and t >= run.resumedAt) and (t - run.resumedAt) or 0
    local elapsed = math.max(0, (run.elapsed or 0) + live)
    local rec = ns.db and ns.db.bestRuns and ns.db.bestRuns[run.key]
    local pb = rec and rec.bestSec or nil
    local pace, delta = "first", nil
    if pb then
        delta = elapsed - pb
        pace = (elapsed <= pb) and "ahead" or "behind"
    end
    return {
        active = true,
        paused = (run.resumedAt == nil),
        sessionPaused = run.sessionPaused and true or false,
        name = run.name,
        instanceID = run.instanceID,
        elapsed = elapsed,
        pb = pb,
        last = rec and rec.lastSec or nil,
        avg = (rec and rec.count and rec.count > 0) and math.floor(rec.totalSec / rec.count + 0.5) or nil,
        count = rec and rec.count or 0,
        delta = delta,
        pace = pace,
        copper = computeRunCopper(run, ns.db and ns.db.session),
        pbFlash = t < pbFlashUntil,
    }
end

function Tracker.GetBestRuns()
    if not ns.db or type(ns.db.bestRuns) ~= "table" then return {} end
    local out = {}
    for _, rec in pairs(ns.db.bestRuns) do
        if type(rec) == "table" and ns.PlainNum(rec.bestSec) then
            out[#out + 1] = rec
        end
    end
    table.sort(out, function(a, b)
        if a.bestSec ~= b.bestSec then return a.bestSec < b.bestSec end
        return (a.name or "") < (b.name or "")
    end)
    return out
end

function Tracker.ClearBestRun(key)
    if ns.db and ns.db.bestRuns and key then
        ns.db.bestRuns[key] = nil
        ns.Emit("TRACKER_UPDATED")
    end
end

function Tracker.GetRunHistory()
    if not ns.db or type(ns.db.runHistory) ~= "table" then return {} end
    local out = {}
    for i = 1, #ns.db.runHistory do
        local rec = ns.db.runHistory[i]
        if type(rec) == "table" and ns.PlainNum(rec.duration) then
            out[#out + 1] = rec
        end
    end
    return out
end

function Tracker.ClearRunHistory()
    if not ns.db then ns.InitDB() end
    ns.db.runHistory = {}
    ns.Emit("TRACKER_UPDATED")
end

-- ---------------------------------------------------------------------------
-- Voluntary 1-click chat / guild summary share (never auto-spams!)
-- ---------------------------------------------------------------------------
local function safeBoolCall(fn)
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn)
    if not ok or not ns.Plain(v) then return false end
    return v == true or (type(v) == "number" and v ~= 0)
end

function Tracker.ShareChannelLabel(chan)
    local L = ns.L or {}
    if chan == "RAID" then return L.SHARE_CHAN_RAID or "Raid" end
    if chan == "PARTY" then return L.SHARE_CHAN_PARTY or "Party" end
    if chan == "GUILD" then return L.SHARE_CHAN_GUILD or "Guild" end
    if chan == "SAY" then return L.SHARE_CHAN_SAY or "Say" end
    return L.SHARE_CHAN_LOCAL or "Local chat"
end

function Tracker.CanShare()
    local s = ns.db and ns.db.session
    if type(s) == "table" then
        if (s.rawCopper or 0) > 0 or (s.itemCopper or 0) > 0
            or (s.repairCopper or 0) > 0 or (s.consumableCopper or 0) > 0 then
            return true
        end
    end
    local hist = ns.db and ns.db.runHistory
    if type(hist) == "table" and #hist > 0 then return true end
    local r = ns.db and ns.db.run
    return type(r) == "table" and (not r.corpsePaused) and true or false
end

function Tracker.ResolveShareChannel(channel)
    local req = ns.PlainStr(channel) and channel:lower():match("^%s*(.-)%s*$") or ""
    local inRaid = safeBoolCall(_G.IsInRaid)
    local inGroup = safeBoolCall(_G.IsInGroup)
    local inGuild = safeBoolCall(_G.IsInGuild)
    if req == "" or req == "auto" then
        -- Never auto-post to guild or /say on plain click; guild requires explicit Shift-click or /hf share guild.
        if inRaid then return "RAID", nil end
        if inGroup then return "PARTY", nil end
        return nil, nil
    end
    if req == "raid" or req == "r" then
        if inRaid then return "RAID", nil end
        return nil, "RAID"
    elseif req == "party" or req == "p" then
        if inGroup then return "PARTY", nil end
        return nil, "PARTY"
    elseif req == "guild" or req == "g" then
        if inGuild then return "GUILD", nil end
        return nil, "GUILD"
    elseif req == "say" or req == "s" then
        return "SAY", nil
    end
    return nil, "INVALID"
end

function Tracker.FormatShareText(kind, now, runEntry)
    local L = ns.L or {}
    local t = now or ns.Now()
    local lCount = 0
    if ns.Lockouts and ns.Lockouts.GetSlots then
        local _, cnt = ns.Lockouts.GetSlots(t)
        lCount = ns.PlainNum(cnt) and cnt or 0
    end
    local lockStr = (L.SHARE_LOCKOUTS_FMT or "%d/%d Lockouts"):format(lCount, ns.FOREVER_CAP or 5)

    if kind == "run" then
        local rec = (type(runEntry) == "table") and runEntry or nil
        if not rec then
            local hist = Tracker.GetRunHistory()
            if hist[1] then
                rec = hist[1]
            else
                local rs = Tracker.GetRunState(t)
                if rs and rs.active then
                    rec = {
                        name = rs.name,
                        duration = rs.elapsed,
                        copper = rs.copper or 0,
                        pb = rs.pb,
                        isNewPB = false,
                        delta = rs.delta,
                    }
                end
            end
        end
        if not rec or not ns.PlainNum(rec.duration) then return nil end
        local durStr = ns.FormatDuration(rec.duration)
        local pbTag = ""
        if rec.isNewPB then
            if ns.PlainNum(rec.delta) and rec.delta < 0 then
                pbTag = (" (%s %s)"):format(L.SHARE_PB_TAG or "PB", ns.FormatDelta(rec.delta))
            else
                pbTag = (" (%s)"):format(L.SHARE_PB_TAG or "PB")
            end
        elseif ns.PlainNum(rec.delta) and rec.delta ~= 0 then
            pbTag = (" (%s)"):format(ns.FormatDelta(rec.delta))
        elseif ns.PlainNum(rec.pb) and rec.duration == rec.pb then
            pbTag = (" (%s)"):format(L.SHARE_PB_TAG or "PB")
        end
        local parts = { ("%s: %s%s"):format(rec.name or "Instance", durStr, pbTag) }
        if ns.PlainNum(rec.copper) and rec.copper > 0 then
            parts[#parts + 1] = ns.FormatGold(rec.copper, true)
        end
        parts[#parts + 1] = lockStr
        return table.concat(parts, " · ")
    end

    local st = Tracker.GetStats(t)
    if (st.gross or 0) <= 0 and (st.repairCopper or 0) <= 0 and (st.consumableCopper or 0) <= 0 then
        return nil
    end
    local useNet = ns.db and ns.db.prices and (ns.db.prices.deductRepairs or ns.db.prices.deductConsumables)
    local shownGph = useNet and (st.netGph or 0) or (st.gph or 0)
    local shownTot = useNet and (st.net or 0) or (st.gross or 0)
    local durStr = ns.FormatDuration(st.elapsed or 0, (st.elapsed or 0) >= 3600)
    return ("HIVE Farm: %s%s · %s (%s) · %s"):format(
        ns.FormatGPH(shownGph), L.GPH_SUFFIX or "/h",
        ns.FormatGold(shownTot, true), durStr, lockStr
    )
end

function Tracker.ShareSummary(channel, kind, runEntry)
    local L = ns.L or {}
    local text = Tracker.FormatShareText(kind, nil, runEntry)
    if not text then
        ns.Print(L.MSG_SHARE_EMPTY or "Nothing to share yet — start a session or finish a run first.")
        return false, nil, nil
    end
    local chan, unavail = Tracker.ResolveShareChannel(channel)
    if chan then
        local nowMono = monoNow()
        if (nowMono - lastShareSentAt) < SHARE_COOLDOWN_SEC then
            ns.Print(L.MSG_SHARE_COOLDOWN or "Hold on a second before sharing again.")
            return false, "COOLDOWN", nil
        end
        local chatLocked = C_ChatInfo and type(C_ChatInfo.InChatMessagingLockdown) == "function"
            and safeBoolCall(C_ChatInfo.InChatMessagingLockdown)
        if chatLocked then
            ns.Print(text)
            ns.Print(L.MSG_SHARE_LOCKED or "Chat is currently restricted — shown only to you.")
            return false, "LOCKDOWN", text
        end
        local sendFn = (C_ChatInfo and type(C_ChatInfo.SendChatMessage) == "function" and C_ChatInfo.SendChatMessage)
            or _G.SendChatMessage
        if type(sendFn) == "function" then
            local ok = pcall(sendFn, text, chan)
            if ok then
                lastShareSentAt = nowMono
                return true, chan, text
            end
        end
    end
    ns.Print(text)
    if unavail == "INVALID" then
        ns.Print(L.MSG_SHARE_INVALID or "Use party, raid, guild or say — shown only to you.")
    elseif unavail then
        ns.Print((L.MSG_SHARE_NO_CHAN or "Channel (%s) isn't active right now — shown only to you."):format(Tracker.ShareChannelLabel(unavail)))
    elseif not channel or channel == "" or (ns.PlainStr(channel) and channel:lower():match("^%s*(.-)%s*$") == "auto") then
        ns.Print(L.MSG_SHARE_LOCAL or "Shown only to you (no party or raid — Shift-click or /hf share guild for guild).")
    end
    return false, "LOCAL", text
end

-- ---------------------------------------------------------------------------
-- Silent logout/login persistence & WoW event wiring
-- ---------------------------------------------------------------------------
function Tracker.OnLogout()
    local now = ns.Now()
    local s = ensureSession()
    flushActiveZoneTime(s, now)
    if s.running and ns.PlainNum(s.resumedAt) and now >= s.resumedAt then
        s.elapsed = (s.elapsed or 0) + (now - s.resumedAt)
    end
    s.resumedAt = nil

    if ns.db and type(ns.db.run) == "table" then
        local r = ns.db.run
        if ns.PlainNum(r.resumedAt) and now >= r.resumedAt then
            r.elapsed = (r.elapsed or 0) + (now - r.resumedAt)
        end
        r.resumedAt = nil
        r.loggedOutAt = now
        r.wasReload = ns.pendingReload and true or false
        r.wasLogout = (not r.wasReload) and (ns.pendingLogout and true or false)
        r.wasInGroup = (type(IsInGroup) == "function" and IsInGroup()) and true or false
    end
end

function Tracker.OnLogin()
    local now = ns.Now()
    local s = ensureSession()
    -- Silent persistence: ONLY resume if a session was actively running before logout!
    if s.running then
        s.resumedAt = now
        switchActiveZone(s, now)
    else
        s.resumedAt = nil
        s.activeZoneKey = nil
        s.activeZoneSince = nil
    end

    lastMoney = nil
    Tracker.SnapshotConsumables()

    -- Reconcile persisted instance run BEFORE Lockouts checks zone
    local isIn, instType = false, nil
    if type(IsInInstance) == "function" then
        local ok, a, b = pcall(IsInInstance)
        if ok then isIn, instType = a, b end
    end
    local isFarmInst = isIn and (instType == "party" or instType == "raid")

    if type(ns.db.run) == "table" then
        local r = ns.db.run
        if not isFarmInst then
            Tracker.FinishRun(now)
        else
            local okG, name, _, _, _, _, _, _, instID = pcall(GetInstanceInfo)
            local sameInst = okG and ns.PlainNum(instID) and (instID == r.instanceID)
            local offlineGap = (ns.PlainNum(r.loggedOutAt) and now >= r.loggedOutAt) and (now - r.loggedOutAt) or 0
            local inGroup = (type(IsInGroup) == "function" and IsInGroup()) or (r.wasInGroup == true)
            local gapMin = r.wasLogout and 3 or 8
            local isGroupLogoutReset = (not r.wasReload) and r.hadActivity and inGroup and (offlineGap >= gapMin)
            if not sameInst or isGroupLogoutReset then
                Tracker.FinishRun(r.loggedOutAt or now)
                Tracker.StartRun(instID, ns.PlainStr(name) and name or "Instance", now)
            else
                if not r.sessionPaused and not r.corpsePaused then
                    r.resumedAt = now
                else
                    r.resumedAt = nil
                end
                r.wasReload = false
                r.wasLogout = false
                r.wasInGroup = false
                r.loggedOutAt = nil
            end
        end
    end

    ns.Emit("TRACKER_UPDATED")
end

ns.On("INSTANCE_ENTERED", function(instID, name, now)
    switchActiveZone(ensureSession(), now, "inst:" .. instanceKey(instID, name), name or "Instance", true)
    local r = ns.db and ns.db.run
    if type(r) == "table" and r.instanceID == instID and (r.resumedAt or r.sessionPaused) then
        return
    end
    if type(r) == "table" then
        Tracker.FinishRun(now)
    end
    Tracker.StartRun(instID, name, now)
end)

ns.On("INSTANCE_REENTERED", function(instID, name, now)
    switchActiveZone(ensureSession(), now, "inst:" .. instanceKey(instID, name), name or "Instance", true)
    local r = ns.db and ns.db.run
    if type(r) == "table" and r.instanceID == instID then
        Tracker.ResumeRun(now)
    else
        Tracker.StartRun(instID, name, now)
    end
end)

ns.On("INSTANCE_EXITED", function(_, _, _, now, isDeadOrGhost)
    switchActiveZone(ensureSession(), now)
    if isDeadOrGhost then
        Tracker.PauseRunForCorpse(now)
    else
        Tracker.FinishRun(now)
    end
end)

ns.On("INSTANCES_RESET", function(now)
    if ns.db and type(ns.db.run) == "table" then
        Tracker.FinishRun(now)
    end
end)

ns.On("PRICES_UPDATED", function()
    Tracker.RevalueAllItems()
end)

ns.On("LOGIN_DATA", function()
    ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
        if type(GetMoney) == "function" then
            local ok, m = pcall(GetMoney)
            if ok and ns.PlainNum(m) then lastMoney = m end
        end
        local now = ns.Now()
        switchActiveZone(ensureSession(), now)
        finishStaleRunOutside(now, true)
        Tracker.RefreshBagSpace()
        Tracker.SnapshotConsumables()
        Tracker.CheckIdleAutoPause()
        -- After teleports (e.g. Hearthstone/Portal to Orgrimmar), IsResting() can flip slightly
        -- after PLAYER_ENTERING_WORLD; schedule a single follow-up check only when auto-pause is on.
        local curSess = ensureSession()
        if (curSess.running or curSess.autoPauseReason ~= nil)
            and ns.db and ns.db.hud and ns.db.hud.autoPauseIdle
            and C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(1.0, function()
                if ns.Tracker and ns.Tracker.CheckIdleAutoPause then
                    ns.Tracker.CheckIdleAutoPause()
                end
            end)
        end
        ns.Emit("TRACKER_UPDATED")
    end)
    ns.RegisterEvent("ZONE_CHANGED_NEW_AREA", function()
        switchActiveZone(ensureSession(), ns.Now())
        Tracker.CheckIdleAutoPause()
    end)
    ns.RegisterEvent("ZONE_CHANGED", function()
        Tracker.CheckIdleAutoPause()
    end)
    ns.RegisterEvent("ZONE_CHANGED_INDOORS", function()
        Tracker.CheckIdleAutoPause()
    end)
    ns.RegisterEvent("CHAT_MSG_LOOT", function(_, msg) Tracker.OnChatLoot(msg) end)
    ns.RegisterEvent("CHAT_MSG_MONEY", function(_, msg) Tracker.OnChatMoney(msg) end)
    ns.RegisterEvent("BAG_UPDATE_DELAYED", function()
        local bagChanged = Tracker.RefreshBagSpace()
        local consChanged = checkConsumablesDiff()
        if bagChanged or consChanged then
            ns.Emit("TRACKER_UPDATED")
        end
    end)
    ns.RegisterEvent("PLAYER_FLAGS_CHANGED", function(_, unit)
        if unit ~= nil and (not ns.PlainStr(unit) or unit ~= "player") then return end
        Tracker.CheckIdleAutoPause()
    end)
    ns.RegisterEvent("PLAYER_UPDATE_RESTING", function()
        Tracker.CheckIdleAutoPause()
    end)
    ns.RegisterEvent("PLAYER_MONEY", function() Tracker.OnMoneyChanged() end)
    ns.RegisterEvent("ITEM_DATA_LOAD_RESULT", function(_, id, ok) Tracker.OnItemDataLoaded(id, ok) end)
    ns.RegisterEvent("GET_ITEM_INFO_RECEIVED", function(_, id, ok) Tracker.OnItemDataLoaded(id, ok) end)
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function() Tracker.MarkRunActivity() end)
    ns.RegisterEvent("LOOT_OPENED", function() Tracker.MarkRunActivity() end)
    ns.RegisterEvent("ENCOUNTER_END", function() Tracker.MarkRunActivity() end)
    ns.RegisterEvent("PLAYER_LOGOUT", function() Tracker.OnLogout() end)
    ns.RegisterEvent("MERCHANT_SHOW", function()
        inMerchant = true
        lastRepairEstimate = readRepairCost()
        pendingRepairAmount = 0
        lastMerchantSpend = 0
        Tracker.SnapshotConsumables()
    end)
    ns.RegisterEvent("MERCHANT_CLOSED", function()
        inMerchant = false
        lastRepairEstimate = 0
        pendingRepairAmount = 0
        lastMerchantSpend = 0
        blockPushedUntil = monoNow() + 1.5
        Tracker.SnapshotConsumables()
    end)
    ns.RegisterEvent("UPDATE_INVENTORY_DURABILITY", function()
        if not inMerchant then return end
        local newRep = readRepairCost()
        local now = monoNow()
        if newRep < lastRepairEstimate then
            local drop = lastRepairEstimate - newRep
            lastRepairEstimate = newRep
            local s = ensureSession()
            if s.running and lastMerchantSpend > 0 and (now - lastMerchantSpendAt) <= 3 and drop == lastMerchantSpend then
                Tracker.AddRepairCost(drop)
                lastMerchantSpend = 0
            else
                pendingRepairAmount = pendingRepairAmount + drop
                pendingRepairAt = now
            end
        elseif newRep > lastRepairEstimate then
            lastRepairEstimate = newRep
        end
    end)
    ns.RegisterEvent("TRADE_SHOW", function() inTrade = true; Tracker.SnapshotConsumables() end)
    ns.RegisterEvent("TRADE_CLOSED", function() inTrade = false; blockPushedUntil = monoNow() + 1.5; Tracker.SnapshotConsumables() end)
    ns.RegisterEvent("MAIL_SHOW", function() inMail = true; Tracker.SnapshotConsumables() end)
    ns.RegisterEvent("MAIL_CLOSED", function() inMail = false; blockPushedUntil = monoNow() + 1.5; Tracker.SnapshotConsumables() end)
    ns.RegisterEvent("BANKFRAME_OPENED", function() inBank = true; Tracker.SnapshotConsumables() end)
    ns.RegisterEvent("BANKFRAME_CLOSED", function() inBank = false; blockPushedUntil = monoNow() + 1.5; Tracker.SnapshotConsumables() end)
    ns.RegisterEvent("AUCTION_HOUSE_SHOW", function() inAuction = true; Tracker.SnapshotConsumables() end)
    ns.RegisterEvent("AUCTION_HOUSE_CLOSED", function() inAuction = false; blockPushedUntil = monoNow() + 1.5; Tracker.SnapshotConsumables() end)

    if type(hooksecurefunc) == "function" then
        pcall(hooksecurefunc, "RepairAllItems", function(useGuild)
            if inMerchant and not useGuild then
                local cost = readRepairCost()
                if cost <= 0 then cost = lastRepairEstimate end
                local okM, money = true, nil
                if type(GetMoney) == "function" then okM, money = pcall(GetMoney) end
                if cost > 0 and (not okM or not ns.PlainNum(money) or money >= cost) then
                    pendingRepairAmount = cost
                    pendingRepairAt = monoNow()
                    lastRepairEstimate = 0
                end
            end
        end)
    end

    Tracker.OnLogin()
end)
