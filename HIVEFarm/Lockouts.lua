-- Lockouts.lua: Account-wide 5/hour WoW Forever instance lockout tracker + safe 1-click ResetInstances().
-- CLEU-free & 16001-safe: persists active instance across /reload and corpse-runs to avoid duplicate slots.
local _, ns = ...

local Lockouts = {}
ns.Lockouts = Lockouts

local CAP = ns.FOREVER_CAP or 5
local WINDOW = ns.LOCKOUT_WINDOW or 3600
local ADDON_PREFIX = "HIVEFarm"
local RESET_MSG = "RESET"

local slotTimerGen = 0
local scheduledForTime = nil
local reconcileGen = 0

-- Classic / WoW Forever MapID lookup (EN + deDE) so even a fresh reset-alt without activeInstance
-- resolves the language-independent instanceID for cross-locale group reset sync.
local KNOWN_INSTANCE_IDS = {
    ["Ragefire Chasm"] = 38, ["Der Flammenschlund"] = 38,
    ["Wailing Caverns"] = 43, ["Die Höhlen des Wehklagens"] = 43,
    ["The Deadmines"] = 36, ["Deadmines"] = 36, ["Die Todesminen"] = 36,
    ["Shadowfang Keep"] = 33, ["Burg Schattenfang"] = 33,
    ["Blackfathom Deeps"] = 48, ["Tiefschwarze Grotte"] = 48,
    ["The Stockade"] = 34, ["Stormwind Stockade"] = 34, ["Das Verlies"] = 34,
    ["Gnomeregan"] = 90,
    ["Razorfen Kraul"] = 47, ["Kral der Klingenhauer"] = 47,
    ["Scarlet Monastery"] = 189, ["Das Scharlachrote Kloster"] = 189,
    ["Razorfen Downs"] = 129, ["Hügel der Klingenhauer"] = 129,
    ["Uldaman"] = 70,
    ["Zul'Farrak"] = 209,
    ["Maraudon"] = 349,
    ["The Temple of Atal'Hakkar"] = 109, ["Sunken Temple"] = 109, ["Der Tempel von Atal'Hakkar"] = 109, ["Versunkener Tempel"] = 109,
    ["Blackrock Depths"] = 230, ["Schwarzfelstiefen"] = 230,
    ["Blackrock Spire"] = 229, ["Schwarzfelsspitze"] = 229,
    ["Lower Blackrock Spire"] = 229, ["Upper Blackrock Spire"] = 229,
    ["Untere Schwarzfelsspitze"] = 229, ["Obere Schwarzfelsspitze"] = 229,
    ["Dire Maul"] = 429, ["Düsterbruch"] = 429,
    ["Scholomance"] = 289,
    ["Stratholme"] = 329,
    ["Onyxia's Lair"] = 249, ["Onyxias Hort"] = 249,
    ["Molten Core"] = 409, ["Geschmolzener Kern"] = 409,
    ["Blackwing Lair"] = 469, ["Pechschwingenhort"] = 469,
    ["Zul'Gurub"] = 309,
    ["Ruins of Ahn'Qiraj"] = 509, ["Ruinen von Ahn'Qiraj"] = 509,
    ["Temple of Ahn'Qiraj"] = 531, ["Ahn'Qiraj"] = 531, ["Tempel von Ahn'Qiraj"] = 531,
    ["Naxxramas"] = 533,
}

local function escapeGlobalPattern(globalStr)
    if not ns.PlainStr(globalStr) or globalStr == "" then return nil end
    local p = globalStr:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%%%s", "(.+)")
    p = p:gsub("%%%%d", "(%%d+)")
    return "^" .. p .. "$"
end

local function isFarmInstance()
    if type(IsInInstance) ~= "function" then return false end
    local ok, inInst, instType = pcall(IsInInstance)
    if not ok or not inInst then return false end
    return instType == "party" or instType == "raid"
end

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

local function getLastResetAt()
    if not ns.db or type(ns.db.lastResetAtByChar) ~= "table" then return 0 end
    local ck = ns.CharKey()
    local t = ns.db.lastResetAtByChar[ck]
    return ns.PlainNum(t) and t or 0
end

local function setLastResetAt(now)
    if not ns.db then return end
    if type(ns.db.lastResetAtByChar) ~= "table" then ns.db.lastResetAtByChar = {} end
    local ck = ns.CharKey()
    ns.db.lastResetAtByChar[ck] = now
end

local function pruneList(t)
    if not ns.db or type(ns.db.lockouts) ~= "table" then return {} end
    local list = ns.db.lockouts
    local n = #list
    if n == 0 then return list end
    -- Fast zero-allocation path when list is already sorted and valid
    local needsWork = false
    local prevTime = -math.huge
    for i = 1, n do
        local entry = list[i]
        if type(entry) ~= "table" or not ns.PlainNum(entry.time)
            or (t - entry.time) >= WINDOW or entry.time > t + 60 or entry.time < prevTime then
            needsWork = true
            break
        end
        prevTime = entry.time
    end
    if not needsWork then return list end

    local out = {}
    for i = 1, n do
        local entry = list[i]
        if type(entry) == "table" and ns.PlainNum(entry.time) and (t - entry.time) < WINDOW and entry.time <= t + 60 then
            out[#out + 1] = entry
        end
    end
    table.sort(out, function(a, b) return a.time < b.time end)
    ns.db.lockouts = out
    return out
end

local function checkSlotTransition(list, t)
    if not ns.db then return false end
    local count = #list
    if count >= CAP then
        ns.db.lockoutWasCapped = true
        local oldest = list[1] and list[1].time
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
    if ns.db.lockoutWasCapped or #list >= CAP then
        checkSlotTransition(list, t)
    end
    return list
end

function Lockouts.GetSlots(now)
    local t = now or ns.Now()
    local list = Lockouts.Prune(t)
    local count = #list
    local free = math.max(0, CAP - count)
    local nextFreeIn = nil
    if count > 0 then
        nextFreeIn = math.max(0, WINDOW - (t - list[1].time))
    end
    return list, count, free, nextFreeIn
end

function Lockouts.RecordSlot(name, instanceID, stamp)
    if not ns.db then return end
    local t = stamp or ns.Now()
    local list = Lockouts.Prune(math.max(ns.Now(), t))
    local _, charName = ns.CharKey()
    local cls = ns.PlayerClass()
    list[#list + 1] = {
        time = t,
        name = ns.PlainStr(name) and name or "Instance",
        instanceID = ns.PlainNum(instanceID) and instanceID or 0,
        char = charName,
        class = cls,
    }
    table.sort(list, function(a, b) return a.time < b.time end)
    ns.db.lockouts = list
    checkSlotTransition(list, math.max(ns.Now(), t))
    ns.Emit("LOCKOUTS_CHANGED")
end

local function markCurrentDirty()
    local cur = getActive()
    if not cur or not cur.inside then return end
    cur.dirty = true
    if not cur.counted then
        cur.counted = true
        Lockouts.RecordSlot(cur.name, cur.instanceID, cur.enteredAt)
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
    if not cur or cur.inside then return false end
    local t = now or ns.Now()
    local stamp = ns.PlainNum(cur.exitedAt) and cur.exitedAt or cur.enteredAt
    if not ns.PlainNum(stamp) then return false end
    if (t - stamp) >= WINDOW or stamp > t + 60 then return false end
    return true
end

-- Zero-allocation drift check: reconciles live IsInInstance() if a portal transition or /reload
-- settled slightly after PLAYER_ENTERING_WORLD without firing ZONE_CHANGED_NEW_AREA.
function Lockouts.ReconcileZone()
    if not ns.db then return false end
    local inFarm = isFarmInstance()
    local cur = getActive()
    local trackedInside = (cur ~= nil and cur.inside == true)
    if inFarm ~= trackedInside then
        Lockouts.OnZoneCheck()
        return true
    end
    if inFarm and cur then
        local instID = getInstanceMeta()
        if ns.PlainNum(instID) and instID > 0 and cur.instanceID ~= instID then
            Lockouts.OnZoneCheck()
            return true
        end
    end
    return false
end

local function scheduleZoneReconcile()
    if not (C_Timer and type(C_Timer.After) == "function") then return end
    if not isFarmInstance() and not getActive() then return end
    reconcileGen = reconcileGen + 1
    local gen = reconcileGen
    C_Timer.After(1.0, function()
        if gen ~= reconcileGen then return end
        Lockouts.ReconcileZone()
    end)
end

local function isInAnyGroup()
    return type(IsInGroup) == "function" and IsInGroup() and true or false
end

local function isNonLeaderInGroup()
    if not isInAnyGroup() then return false end
    if type(UnitIsGroupLeader) == "function" then
        return not UnitIsGroupLeader("player")
    end
    return false
end

function Lockouts.OnZoneCheck()
    local now = ns.Now()
    Lockouts.Prune(now)
    local cur = getActive()
    local resetAt = getLastResetAt()

    if isFarmInstance() then
        local instID, name = getInstanceMeta()
        -- Same unreset instance for THIS character (/reload, solo DC, or walking back in after corpse-run/vendor).
        -- Detect group logout-resets both when spawning back inside the freshly reset instance AND when
        -- teleported outside and walking back in (explicit /reload is always excluded via wasReload).
        local offlineGap = (cur and ns.PlainNum(cur.loggedOutAt) and now >= cur.loggedOutAt)
            and (now - cur.loggedOutAt) or 0
        local gapMin = (cur and cur.wasLogout) and 3 or 8
        local inGrp = isInAnyGroup() or (cur and cur.wasInGroup == true)
        local insideLogoutReset = cur and cur.inside and cur.dirty and (not cur.wasReload)
            and inGrp and (offlineGap >= gapMin)
        local outsideLogoutReset = cur and (not cur.inside) and cur.dirty and (not cur.wasDeadExit)
            and cur.wasOfflineReset and (isNonLeaderInGroup() or (cur.wasInGroup == true))
        local likelyLogoutReset = insideLogoutReset or outsideLogoutReset
        local isSameUnreset = cur and cur.instanceID == instID
            and ns.PlainNum(cur.enteredAt) and cur.enteredAt >= resetAt
            and (now - cur.enteredAt) < WINDOW
            and not likelyLogoutReset

        if isSameUnreset then
            local wasOutside = not cur.inside
            cur.inside = true
            cur.exitedAt = nil
            cur.loggedOutAt = nil
            cur.wasReload = false
            cur.wasLogout = false
            cur.wasInGroup = false
            cur.wasOfflineReset = false
            cur.wasDeadExit = false
            cur.name = name
            if wasOutside then
                ns.Emit("INSTANCE_REENTERED", instID, name, now)
            end
        else
            setActive({
                instanceID = instID,
                name = name,
                enteredAt = now,
                dirty = false,
                counted = false,
                inside = true,
                exitedAt = nil,
                loggedOutAt = nil,
                wasReload = false,
                wasLogout = false,
                wasInGroup = false,
                wasOfflineReset = false,
                wasDeadExit = false,
            })
            ns.Emit("INSTANCE_ENTERED", instID, name, now)
        end
    else
        if cur and cur.inside then
            cur.inside = false
            local dead = isDeadOrGhost()
            local offlineGap = (ns.PlainNum(cur.loggedOutAt) and now >= cur.loggedOutAt) and (now - cur.loggedOutAt) or 0
            local gapMin = cur.wasLogout and 3 or 8
            cur.wasOfflineReset = (not dead) and (not cur.wasReload) and (offlineGap >= gapMin)
            cur.exitedAt = ns.PlainNum(cur.loggedOutAt) and cur.loggedOutAt or now
            cur.loggedOutAt = nil
            cur.wasReload = false
            cur.wasLogout = false
            cur.wasDeadExit = dead
            ns.Emit("INSTANCE_EXITED", cur.instanceID, cur.name, cur.dirty, now, dead)
        end
    end
    ns.Emit("LOCKOUTS_CHANGED")
end

function Lockouts.OnActivity()
    local cur = getActive()
    if cur and cur.inside then
        markCurrentDirty()
    elseif isFarmInstance() then
        Lockouts.OnZoneCheck()
        markCurrentDirty()
    end
end

local function resolveInstanceID(name, active)
    if not ns.PlainStr(name) or name == "" then return 0 end
    if active and active.name == name and ns.PlainNum(active.instanceID) and active.instanceID > 0 then
        return active.instanceID
    end
    if ns.db then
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
    return KNOWN_INSTANCE_IDS[name] or 0
end

local function applyResetSuccess(now)
    if ns.db then
        setLastResetAt(now)
        local cur = getActive()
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
    if not okN or not ns.PlainStr(uName) or uName == "" then return false end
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
            return okL and isLead == true
        end
    end
    return false
end

function Lockouts.OnAddonMessage(prefix, msg, channel, sender)
    if not ns.PlainStr(prefix) or prefix ~= ADDON_PREFIX then return end
    if not ns.PlainStr(msg) then return end
    if not ns.PlainStr(channel) or (channel ~= "PARTY" and channel ~= "RAID") then return end
    if not ns.PlainStr(sender) or isFarmInstance() then return end

    local idStr, sentName = msg:match("^RESET:(%d+):(.*)$")
    if not idStr then return end
    if not isSenderGroupLeader(sender) then return end

    local sentID = tonumber(idStr) or 0
    if sentID == 0 and sentName ~= "" then
        sentID = resolveInstanceID(sentName, nil)
    end
    local cur = getActive()
    if cur then
        local idMatch = (sentID > 0 and cur.instanceID == sentID)
        local nameMatch = (sentName ~= "" and cur.name == sentName)
        if not idMatch and not nameMatch then
            -- Leader reset a different saved instance X; keep our active instance Y intact!
            return
        end
    end
    applyResetSuccess(ns.Now())
end

function Lockouts.OnSystemMessage(msg)
    if not ns.PlainStr(msg) then return end
    local now = ns.Now()

    local patTooMany = escapeGlobalPattern(ERR_TOO_MANY_INSTANCES)
    if (patTooMany and msg:match(patTooMany)) or msg:find("too many instances", 1, true) then
        local _, _, _, nextIn = Lockouts.GetSlots(now)
        if nextIn and ns.L and ns.L.MSG_TOO_MANY_INSTANCES then
            ns.Print(ns.L.MSG_TOO_MANY_INSTANCES:format(ns.FormatDuration(nextIn)))
        end
        ns.Emit("LOCKOUTS_CHANGED")
        return
    end

    -- Failed resets leave activeInstance intact (e.g. party member still inside)
    local failGlobals = { INSTANCE_RESET_FAILED, INSTANCE_RESET_FAILED_OFFLINE, INSTANCE_RESET_FAILED_ZONING }
    for i = 1, #failGlobals do
        local patFail = escapeGlobalPattern(failGlobals[i])
        if patFail and msg:match(patFail) then
            ns.Emit("LOCKOUTS_CHANGED")
            return
        end
    end

    -- Only genuine INSTANCE_RESET_SUCCESS matching our active instance clears it and syncs party
    local patOk = escapeGlobalPattern(INSTANCE_RESET_SUCCESS)
    if patOk then
        local resetName = msg:match(patOk)
        if resetName then
            local cur = getActive()
            local resetID = resolveInstanceID(resetName, cur)
            local matchesCur = (not cur)
                or (resetID > 0 and cur.instanceID == resetID)
                or (resetName == "")
                or (cur.name == resetName)
            if matchesCur then
                applyResetSuccess(now)
            end
            broadcastLeaderReset(resetID, resetName)
        end
    end
end

-- Returns: canReset (bool), reason ("ok"|"combat"|"inside"|"leader"|"capped"), nextFreeIn
function Lockouts.CanReset(allowCapOverride)
    if type(InCombatLockdown) == "function" and InCombatLockdown() then
        return false, "combat", nil
    end
    if isFarmInstance() then
        return false, "inside", nil
    end
    if type(IsInGroup) == "function" and IsInGroup() then
        if type(UnitIsGroupLeader) == "function" and not UnitIsGroupLeader("player") then
            return false, "leader", nil
        end
    end
    local _, count, _, nextIn = Lockouts.GetSlots()
    if count >= CAP and not allowCapOverride then
        return false, "capped", nextIn
    end
    return true, "ok", nextIn
end

function Lockouts.ShowLockoutTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    if not tip or not owner or not L or not C then return end
    local now = ns.Now()
    local list, count, free = Lockouts.GetSlots(now)
    local cntCol = (count >= CAP and C.emberRim) or (count >= CAP - 1 and C.amber) or (count > 0 and C.gold) or C.okText
    tip:SetOwner(owner, UI.TipAnchor(owner))
    tip:ClearLines()
    UI.TipHeader(tip, L.TIP_LOCKOUT_TITLE or L.LOCKOUTS_LABEL, C.gold, ("%d/%d"):format(count, CAP), cntCol)
    if count == 0 then
        tip:AddLine(L.TIP_LOCKOUT_ALL_FREE or L.ALL_FREE, C.okText[1], C.okText[2], C.okText[3])
    else
        for i = 1, count do
            local e = list[i]
            local leftSec = math.max(0, WINDOW - (now - (e.time or now)))
            local label = ("%d. %s"):format(i, e.name or "Instance")
            if e.char and e.char ~= "" then
                label = label .. " · " .. e.char
            end
            local right = (L.TIP_LOCKOUT_SLOT_FREE or "free in %s"):format(ns.FormatDuration(leftSec))
            UI.TipRow(tip, label, right, i == 1 and C.text or C.text2, i == 1 and C.gold or C.text3)
        end
        UI.TipSpacer(tip)
        if free == 0 then
            tip:AddLine(L.LOCKOUTS_FULL, C.emberRim[1], C.emberRim[2], C.emberRim[3])
        elseif free == 1 then
            tip:AddLine(L.TIP_LOCKOUT_FREE_ONE or "1 slot free", C.okText[1], C.okText[2], C.okText[3])
        else
            tip:AddLine((L.TIP_LOCKOUT_FREE_N or "%d slots free"):format(free), C.okText[1], C.okText[2], C.okText[3])
        end
    end
    tip:Show()
end

function Lockouts.ResetTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    if not tip or not owner or not L or not C then return end
    local ok, reason, nextIn = Lockouts.CanReset(false)
    local _, count = Lockouts.GetSlots()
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
            title = L.LOCKOUTS_FULL
            titleCol = C.emberRim
            body = L.TIP_RESET_CAPPED:format(ns.FormatDuration(nextIn or 0))
        end
    end
    local cntCol = (count >= CAP and C.emberRim) or (count >= CAP - 1 and C.amber) or C.text2
    tip:SetOwner(owner, UI.TipAnchor(owner))
    tip:ClearLines()
    UI.TipHeader(tip, title, titleCol, ("%d/%d"):format(count, CAP), cntCol)
    tip:AddLine(body, bodyCol[1], bodyCol[2], bodyCol[3], true)
    if not ok and reason == "capped" then
        UI.TipSpacer(tip)
        UI.TipHint(tip, L.TIP_SHIFT_FORCE_KEY or "Shift-click", L.TIP_SHIFT_FORCE_ACT or "Try anyway")
    end
    tip:Show()
end

-- Must be called from a real user click / slash hardware event.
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
        elseif reason == "capped" then
            ns.Print((L.MSG_RESET_BLOCKED_CAPPED or "5/5 used (%s)"):format(ns.FormatDuration(nextIn or 0)))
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
    if not ns.db then return end
    slotTimerGen = slotTimerGen + 1
    reconcileGen = reconcileGen + 1
    scheduledForTime = nil
    ns.db.lockoutWasCapped = false
    ns.db.lockouts = {}
    ns.db.activeInstances = {}
    ns.db.lastResetAtByChar = {}
    ns.Emit("LOCKOUTS_CHANGED")
end

ns.On("LOGIN", function()
    if C_ChatInfo and type(C_ChatInfo.RegisterAddonMessagePrefix) == "function" then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, ADDON_PREFIX)
    end
    ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
        Lockouts.OnZoneCheck()
        scheduleZoneReconcile()
    end)
    ns.RegisterEvent("ZONE_CHANGED_NEW_AREA", function() Lockouts.OnZoneCheck() end)
    ns.RegisterEvent("ZONE_CHANGED", function() Lockouts.ReconcileZone() end)
    ns.RegisterEvent("ZONE_CHANGED_INDOORS", function() Lockouts.ReconcileZone() end)
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function() Lockouts.OnActivity() end)
    ns.RegisterEvent("LOOT_READY", function() Lockouts.OnActivity() end)
    ns.RegisterEvent("LOOT_OPENED", function() Lockouts.OnActivity() end)
    ns.RegisterEvent("CHAT_MSG_MONEY", function() Lockouts.OnActivity() end)
    ns.RegisterEvent("ENCOUNTER_END", function() Lockouts.OnActivity() end)
    ns.RegisterEvent("CHAT_MSG_SYSTEM", function(_, msg) Lockouts.OnSystemMessage(msg) end)
    ns.RegisterEvent("CHAT_MSG_ADDON", function(_, prefix, msg, channel, sender)
        Lockouts.OnAddonMessage(prefix, msg, channel, sender)
    end)
    ns.RegisterEvent("PLAYER_LOGOUT", function()
        local cur = getActive()
        if cur and cur.inside then
            cur.loggedOutAt = ns.Now()
            cur.wasReload = ns.pendingReload and true or false
            cur.wasLogout = (not cur.wasReload) and (ns.pendingLogout and true or false)
            cur.wasInGroup = isInAnyGroup()
        end
    end)
    Lockouts.OnZoneCheck()
    scheduleZoneReconcile()
end)
