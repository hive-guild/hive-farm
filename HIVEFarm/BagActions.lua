-- Merchant sale preview and contextual HUD actions for WoW Forever 16001.
-- Load-time silent: creates zero frames and registers zero events until LOGIN_DATA / MERCHANT_SHOW.
local _, ns = ...

local ID = ns.LootIdentity
local BA = {}
ns.BagActions = BA
local merchant, candidates, actions = {}, {}, {}
BA.Merchant, BA.Candidates, BA.Actions = merchant, candidates, actions
local hasSessionContext = ns.Tracker.HasSessionContext

actions.LOW_BAG_THRESHOLD = 2

actions.OPEN_ICON_FALLBACK = "Interface\\Icons\\INV_Box_01"
local JUNK_ICON_FALLBACK = "Interface\\Icons\\INV_Misc_Bag_08"
actions.COMBINE_ICON_FALLBACK = 135350 -- Sul'thraze the Lasher (9372), INV_Sword_40

local SWORD_CLASSES = {
    WARRIOR = true,
    PALADIN = true,
    HUNTER = true,
    ROGUE = true,
    MAGE = true,
    WARLOCK = true,
}

actions.cheapestJunk = nil
local junkRuleSkipped = false
actions.scannedLowBags = false
actions.openQueue = {}
actions.openCount = 0
actions.combineCand = nil
local combinePaused = false
local waitingCombineItems = {}
actions.combineSwap = { slots = { 16, 17 }, last = {}, pending = nil, lastTryAt = nil }
local pendingDrop
local opened = {}
local readyOpen, foreignLootOpen
local scanTooltip = nil
local opt = {
    combineSeq = nil,
    combineRefresh = false,
    combineBest = nil,
    combineHold = nil,
    combineWait = nil,
    openCands = {},
    openUsed = {},
    cdSig = {},
    cdVal = {},
    sigInit = false,
    jBag = -1, jSlot = -1, jVal = -1, jGuid = "",
    cRes = -1, cStage = "", cRem = -1, cGuid = "", cBag = -1, cSlot = -1, cGain = 0,
    oCount = 0, oGuid = "", oBag = -1, oSlot = -1, oIcon = "",
}
actions.cache = opt
local function wipeTable(t)
    for k in pairs(t) do t[k] = nil end
    return t
end
local function copyCounts(src)
    if not src then return nil end
    local dst = {}
    for k, v in pairs(src) do dst[k] = v end
    return dst
end
local function invalidateCombineCache()
    opt.combineSeq = nil
end

local function inCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown()
end

local itemKey = ns.Tracker.LootKey

function BA.byBagSlot(a, b)
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end

local function getSkipOpenMap()
    if not ns.db or type(ns.db.session) ~= "table" then return nil end
    if type(ns.db.session.skipOpen) ~= "table" then
        ns.db.session.skipOpen = {}
    end
    return ns.db.session.skipOpen
end

local function getSkipCombineMap()
    if not ns.db or type(ns.db.session) ~= "table" then return nil end
    if type(ns.db.session.skipCombine) ~= "table" then
        ns.db.session.skipCombine = {}
    end
    return ns.db.session.skipCombine
end

local function isSafeGray(meta, bag, slot, link)
    if not meta or not meta.saleDataReady or meta.quality ~= 0 or meta.bindType == 4 or meta.classID == 12 then
        return false
    end
    return (meta.classID ~= 2 and meta.classID ~= 4) or not ID.GearProtected(bag, slot, link, true)
end

function BA.stackOf(info)
    if info and ns.PlainNum(info.stackCount) and info.stackCount > 0 then
        return math.floor(info.stackCount)
    end
    return 1
end

local function resolveItemIcon(info, meta, sessEntry, fallback)
    if info and ns.PlainNum(info.iconFileID) and info.iconFileID > 0 and info.iconFileID ~= 134400 then
        return info.iconFileID
    end
    if meta and meta.icon and meta.icon ~= 134400 then
        return meta.icon
    end
    if sessEntry and sessEntry.icon and sessEntry.icon ~= 134400 then
        return sessEntry.icon
    end
    return fallback
end

local function isLockedTooltipText(txt)
    if not ns.PlainStr(txt) or txt == "" then return false end
    local gLocked = _G.LOCKED
    if ns.PlainStr(gLocked) and gLocked ~= "" and txt == gLocked then
        return true
    end
    return txt == "Locked" or txt == "Verschlossen"
end

local function isLockedErrorMsg(msg)
    if not ns.PlainStr(msg) or msg == "" then return false end
    local gErr = _G.ERR_ITEM_LOCKED
    if ns.PlainStr(gErr) and gErr ~= "" and msg == gErr then return true end
    local gLocked = _G.LOCKED
    if ns.PlainStr(gLocked) and gLocked ~= "" and msg == gLocked then return true end
    local low = msg:lower()
    return low:find("locked", 1, true) ~= nil or low:find("verschlossen", 1, true) ~= nil
end

local function isContainerLocked(bag, slot)
    if C_TooltipInfo and type(C_TooltipInfo.GetBagItem) == "function" then
        local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
        if ok and type(data) == "table" and type(data.lines) == "table" then
            for i = 1, #data.lines do
                local ln = data.lines[i]
                if type(ln) == "table" and isLockedTooltipText(ln.leftText) then
                    return true
                end
            end
            return false
        end
    end
    if type(CreateFrame) == "function" and UIParent then
        if not scanTooltip then
            local okT, tt = pcall(CreateFrame, "GameTooltip", "HIVEFarmScanTooltip", nil, "GameTooltipTemplate")
            if okT and tt then
                scanTooltip = tt
            end
        end
        if scanTooltip and scanTooltip.SetOwner and scanTooltip.SetBagItem then
            pcall(scanTooltip.SetOwner, scanTooltip, UIParent, "ANCHOR_NONE")
            if scanTooltip.ClearLines then pcall(scanTooltip.ClearLines, scanTooltip) end
            local okB = pcall(scanTooltip.SetBagItem, scanTooltip, bag, slot)
            if okB and scanTooltip.NumLines then
                local okN, n = pcall(scanTooltip.NumLines, scanTooltip)
                if okN and ns.PlainNum(n) then
                    for i = 1, n do
                        local fs = _G["HIVEFarmScanTooltipTextLeft" .. i]
                        if fs and fs.GetText then
                            local okG, txt = pcall(fs.GetText, fs)
                            if okG and isLockedTooltipText(txt) then
                                return true
                            end
                        end
                    end
                end
            end
        end
    end
    return false
end

function BA.freeSlots()
    if ns.Tracker and ns.Tracker.GetFreeBagSlots then
        local n = ns.Tracker.GetFreeBagSlots()
        if ns.PlainNum(n) then return n end
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- #6 Context Bag Actions (Prio 1: Drop Junk > Prio 2: Disenchant > Prio 3: Open)
-- ---------------------------------------------------------------------------
function BA.ScanJunk()
    junkRuleSkipped = false
    if not C_Container or type(C_Container.GetContainerNumSlots) ~= "function"
        or type(C_Container.GetContainerItemInfo) ~= "function" then
        actions.cheapestJunk = nil
        return nil
    end

    local freshSnap = ID.IsSnapshotFresh()
    if freshSnap and ID.HasBagGray and not ID.HasBagGray() then
        actions.cheapestJunk = nil
        return nil
    end

    local bestBag, bestSlot, bestVal, bestUnit, bestCount
    local bestGuid, bestKey, bestId, bestLink, bestInfo, bestMeta
    local getMeta = ns.Prices and ns.Prices.GetItemMeta
    local pCfg = ns.db and ns.db.prices
    local hasRules = pCfg ~= nil and (
        (type(pCfg.vendorOverrides) == "table" and next(pCfg.vendorOverrides) ~= nil)
        or (type(pCfg.itemRules) == "table" and next(pCfg.itemRules) ~= nil)
    )

    local function consider(bag, slot, info, knownGuid, knownKey, rowReadable, rowLocked, rowHasLoot, rowQual)
        if not info then return end
        if rowReadable ~= nil then
            if not rowReadable or rowLocked or rowHasLoot then return end
            if rowQual ~= nil and rowQual ~= 0 then return end
        else
            if not ID.Readable(info) or info.isLocked or info.hasLoot then return end
            if ns.PlainNum(info.quality) and info.quality ~= 0 then return end
        end
        local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
        local meta = getMeta and getMeta(link, info.itemID)
        if not meta or not meta.saleDataReady or meta.quality ~= 0 or meta.bindType == 4 or meta.classID == 12 then
            return
        end
        if not ns.BootyBay.Allows(bag, slot) then return end
        local key = knownKey
        if hasRules then
            key = key or itemKey(link, info.itemID)
            if candidates.isRuleProtected(info.itemID, key) then
                junkRuleSkipped = true
                return
            end
        end
        local count = BA.stackOf(info)
        local unitPrice = meta.sellPrice or 0
        local totalVal = unitPrice * count
        if bestBag and (totalVal > bestVal or (totalVal == bestVal and (bag > bestBag or (bag == bestBag and slot >= bestSlot)))) then
            return
        end
        if (meta.classID == 2 or meta.classID == 4) and ID.GearProtected(bag, slot, link, true) then
            return
        end
        if ID.QuestProtected(bag, slot) then return end
        local guid = knownGuid or ID.GUID(bag, slot)
        if not guid then return end
        bestBag, bestSlot, bestVal, bestUnit, bestCount = bag, slot, totalVal, unitPrice, count
        bestGuid, bestKey, bestId, bestLink, bestInfo, bestMeta = guid, key, info.itemID, link, info, meta
    end

    local maxBag = tonumber(NUM_BAG_SLOTS) or 4
    if freshSnap and (ID.LastBag or 4) >= maxBag and ID.BagList then
        for bag = 0, maxBag do
            local rows, n = ID.BagList(bag)
            for i = 1, n do
                local row = rows[i]
                if ID.IsRowFresh(row) then
                    consider(row.bag, row.slot, row.info, row.guid, row.key, row.readable, row.locked, row.hasLoot, row.quality)
                end
            end
        end
    else
        local getSlots = C_Container.GetContainerNumSlots
        local getInfo = C_Container.GetContainerItemInfo
        for bag = 0, maxBag do
            local okN, numSlots = pcall(getSlots, bag)
            if okN and ns.PlainNum(numSlots) and numSlots > 0 then
                for slot = 1, numSlots do
                    local okI, info = pcall(getInfo, bag, slot)
                    if okI and info then
                        consider(bag, slot, info)
                    end
                end
            end
        end
    end

    if bestBag then
        actions.cheapestJunk = {
            guid = bestGuid,
            key = bestKey or itemKey(bestLink, bestId),
            bag = bestBag,
            slot = bestSlot,
            id = bestId,
            link = bestLink,
            name = bestMeta.name or ("Item #" .. tostring(bestId)),
            quality = 0,
            icon = resolveItemIcon(bestInfo, bestMeta, nil, (ns.Media and ns.Media.ICON_JUNK) or JUNK_ICON_FALLBACK),
            stackCount = bestCount,
            unitPrice = bestUnit,
            totalValue = bestVal,
        }
    else
        actions.cheapestJunk = nil
    end
    return actions.cheapestJunk
end

local function finishConsumption(pending, amount)
    if not pending or pending.decremented or pending.session ~= ns.db.session then return end
    local now = ns.Now()
    if pending.closedAt and now - pending.closedAt > 10 then return end
    if pending.expires and not pending.credited and (pending.closedAt or now) > pending.expires then return end
    if pending.entry and pending.entry ~= pending.session.items[pending.item.key] then return end
    if not pending.success or ID.CursorBusy() or not ID.Consumed(pending.item, amount) then return pending end
    pending.decremented = true
    -- A pause after receiving the contents cannot make the empty shell valuable again.
    if pending.origin and (pending.credited or (pending.running and pending.session.running)
        or ns.Tracker.IsBetweenFarms(pending.session)) then
        ns.Tracker.DecrementItem(pending.item.key, amount, pending.origin)
    end
end

local function containerSlotEngaged(item)
    if not item or not item.guid or not C_Container or type(C_Container.GetContainerItemInfo) ~= "function" then
        return false
    end
    local ok, info = pcall(C_Container.GetContainerItemInfo, item.bag, item.slot)
    if not ok or ns.IsSecret(info) then return false end
    if not info then return ID.Consumed(item, 1) end
    if not ID.Readable(info) then return false end
    local guid = ID.GUID(item.bag, item.slot)
    if guid ~= item.guid then return ID.Consumed(item, 1) end
    return info.isLocked == true or info.stackCount < item.stackCount
end

function BA.DropJunk(cand)
    if inCombat() then return false, "combat" end
    if ID.Blocked() or ID.CursorBusy() then return false, "cursor" end
    if type(CursorHasItem) == "function" then
        local okC, has = pcall(CursorHasItem)
        if not okC or has then return false, "cursor" end
    end
    local target = cand or actions.cheapestJunk
    if type(target) ~= "table" or not ns.PlainNum(target.bag) or not ns.PlainNum(target.slot) then
        return false, "none"
    end
    if not C_Container or type(C_Container.GetContainerItemInfo) ~= "function"
        or type(C_Container.PickupContainerItem) ~= "function"
        or type(DeleteCursorItem) ~= "function" then
        return false, "api"
    end

    -- Live re-verification right before pickup/delete: NEVER White+/Quest/Locked!
    local okI, info = pcall(C_Container.GetContainerItemInfo, target.bag, target.slot)
    if not okI or not ID.Readable(info) or info.isLocked then
        BA.ScanHudActions()
        return false, "changed"
    end
    if not ID.Live(target) or not ns.BootyBay.Allows(target.bag, target.slot) or info.hasLoot or ID.QuestProtected(target.bag, target.slot) then
        BA.ScanHudActions()
        return false, "changed"
    end
    local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
    local meta = ns.Prices and ns.Prices.GetItemMeta and ns.Prices.GetItemMeta(link, info.itemID)
    if not isSafeGray(meta, target.bag, target.slot, link) then
        BA.ScanHudActions()
        return false, "unsafe"
    end
    if candidates.isRuleProtected(info.itemID, target.key or itemKey(link, info.itemID)) then
        BA.ScanHudActions()
        return false, "unsafe"
    end

    local origin = ID.Origin(target)
    local okP = pcall(C_Container.PickupContainerItem, target.bag, target.slot)
    if not okP then
        return false, "pickup"
    end
    if type(CursorHasItem) == "function" then
        local okH, has = pcall(CursorHasItem)
        if not okH or not has then
            return false, "cursor_empty"
        end
    end
    local okD = pcall(DeleteCursorItem)
    if okD then
        local s = ns.db.session
        pendingDrop = finishConsumption({
            item = target, closedAt = ns.Now(), session = s, running = s and s.running,
            success = true, origin = origin,
        }, target.stackCount)
    end
    if ns.Tracker and ns.Tracker.SnapshotConsumables then
        ns.Tracker.SnapshotConsumables()
    end
    if ns.Tracker and ns.Tracker.RefreshBagSpace then
        ns.Tracker.RefreshBagSpace()
    end
    BA.ScanHudActions()
    return okD and true or false
end

function BA.ShowJunkTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    if not tip or not owner or not L or not C then return end
    local free = BA.freeSlots()
    local freeTag = free and L.BAGS_LOW:format(free) or nil
    local jIco = (actions.cheapestJunk and actions.cheapestJunk.icon) or (ns.Media and ns.Media.ICON_JUNK) or JUNK_ICON_FALLBACK
    tip:SetOwner(owner, UI.TipAnchor(owner))
    tip:ClearLines()
    UI.TipHeader(tip, L.JUNK_TIP_TITLE, C.amber, freeTag, C.emberRim, jIco, true)
    if inCombat() then
        tip:AddLine(L.TIP_COMBAT_LOCKED, C.amber[1], C.amber[2], C.amber[3], true)
    elseif actions.cheapestJunk then
        local qr, qg, qb = UI.QualityTextColor(0)
        local qty = (actions.cheapestJunk.stackCount and actions.cheapestJunk.stackCount > 1) and (" " .. actions.cheapestJunk.stackCount .. "×") or ""
        local val = actions.cheapestJunk.totalValue or 0
        UI.TipRow(tip, UI.TipIcon(jIco, true) .. (actions.cheapestJunk.name or L.RULE_ITEM) .. qty, ns.FormatGold(val, true), { qr, qg, qb }, UI.MoneyColor(val, false))
        tip:AddLine(owner._confirmJunk and L.JUNK_TIP_ARMED or L.JUNK_TIP_CLICK, C.text2[1], C.text2[2], C.text2[3], true)
        UI.TipSpacer(tip)
        UI.TipHint(tip, L.TIP_KEY_LCLICK, owner._confirmJunk and L.TIP_ACT_DELETE_JUNK or L.TIP_ACT_CHECK_JUNK)
    end
    tip:Show()
end

function BA.ScanOpenables()
    local session = ns.db and ns.db.session
    local sessionItems = type(session) == "table" and session.items or nil
    if type(sessionItems) ~= "table"
        or not next(sessionItems)
        or not ID.HasApproved()
        or not C_Container
        or type(C_Container.GetContainerNumSlots) ~= "function"
        or type(C_Container.GetContainerItemInfo) ~= "function"
        or (ID.IsSnapshotFresh() and ID.HasBagLoot and not ID.HasBagLoot()) then
        if #actions.openQueue > 0 or actions.openCount ~= 0 then
            actions.openQueue, actions.openCount = {}, 0
        end
        return actions.openQueue, 0
    end

    local skips = getSkipOpenMap() or {}
    local approvedMap, bagRows = ID.ApprovedRows()
    local openCandidates = wipeTable(opt.openCands)
    local candCount = 0
    for guid in pairs(approvedMap) do
        local row = bagRows[guid]
        if row and row.bag then
            local rowFresh = ID.IsRowFresh(row)
            local maybeLoot = rowFresh and (row.readable and row.hasLoot and not row.locked)
                or (not rowFresh and row.info and not ns.IsSecret(row.info.hasLoot) and row.info.hasLoot == true)
            if maybeLoot then
                local key = row.key
                local sessEntry = key and sessionItems[key]
                -- A visible clam can return before the bags can match its contents.
                if sessEntry and not skips[key] and not ID.Loading(guid) and ID.Owns(guid, key, row.count) then
                    candCount = candCount + 1
                    openCandidates[candCount] = row
                end
            end
        end
    end

    if candCount == 0 then
        if #actions.openQueue > 0 or actions.openCount ~= 0 then
            actions.openQueue, actions.openCount = {}, 0
        end
        return actions.openQueue, 0
    end

    if candCount > 1 then
        table.sort(openCandidates, BA.byBagSlot)
    end

    local q = {}
    local total = 0
    local usedPerKey = wipeTable(opt.openUsed)
    local getInfo = C_Container.GetContainerItemInfo
    for i = 1, candCount do
        local row = openCandidates[i]
        local bag, slot, guid = row.bag, row.slot, row.guid
        local info, readable, locked, hasLoot
        if ID.IsRowFresh(row) then
            info = row.info
            readable, locked, hasLoot = row.readable, row.locked, row.hasLoot
        else
            local okI, liveInfo = pcall(getInfo, bag, slot)
            if okI and ID.GUID(bag, slot) == guid then
                info = liveInfo
                readable = ID.Readable(info)
                if readable then locked, hasLoot = info.isLocked, info.hasLoot == true end
            end
        end
        if info and readable and not locked and hasLoot and ns.BootyBay.Allows(bag, slot) then
            local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
            local key = (link == row.link and info.itemID == row.id) and row.key or itemKey(link, info.itemID)
            local sessEntry = key and sessionItems[key] or nil
            local allowed = ID.LootedCount(sessEntry)
            local used = usedPerKey[key] or 0
            local count = BA.stackOf(info)
            if sessEntry and ID.Owns(guid, key, count) and not skips[key]
                and count <= (allowed - used) and not isContainerLocked(bag, slot) then
                local meta = ns.Prices and ns.Prices.GetItemMeta and ns.Prices.GetItemMeta(link, info.itemID)
                usedPerKey[key] = used + count
                total = total + count
                q[#q + 1] = {
                    guid = guid,
                    bag = bag,
                    slot = slot,
                    key = key,
                    link = link,
                    id = info.itemID,
                    name = (meta and meta.name) or sessEntry.name or ("Item #" .. tostring(info.itemID)),
                    quality = (meta and meta.quality) or sessEntry.quality or 1,
                    icon = resolveItemIcon(info, meta, sessEntry, (ns.Media and ns.Media.ICON_OPEN) or actions.OPEN_ICON_FALLBACK),
                    stackCount = count,
                }
            end
        end
    end
    wipeTable(openCandidates)
    wipeTable(usedPerKey)

    actions.openQueue = q
    actions.openCount = total
    return q, total
end

function BA.CanOpen(item, info)
    -- LOOT_OPENED identifies an item window but carries no item GUID.
    -- Keep the first click until that window arrives or its claim expires.
    if actions.pendingOpen and ns.Now() - actions.pendingOpen.at <= 3 then return false end
    if readyOpen and ns.Now() - readyOpen.at <= 3 then return false end
    return ns.BootyBay.Allows(item.bag, item.slot) and actions.openQueue[1] and actions.openQueue[1].guid == item.guid and not ID.Loading(item.guid) and info.hasLoot == true
        and not isContainerLocked(item.bag, item.slot)
end

function BA.SkipOpen(key)
    if not key then return end
    local skips = getSkipOpenMap()
    if skips then
        skips[key] = true
        BA.ScanHudActions()
    end
end

function BA.SkipNextOpen()
    local nextItem = actions.openQueue[1]
    if nextItem and nextItem.key then
        BA.SkipOpen(nextItem.key)
    end
end

function BA.ShowOpenTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    local cand = actions.openQueue[1]
    if not tip or not owner or not L or not C then return end
    local rightTag = (actions.openCount > 0) and ((actions.openCount == 1 and L.LOOT_COUNT_ONE) or L.LOOT_COUNT_FMT:format(actions.openCount)) or nil
    local openIco = (cand and cand.icon) or (ns.Media and ns.Media.ICON_OPEN) or actions.OPEN_ICON_FALLBACK
    tip:SetOwner(owner, UI.TipAnchor(owner))
    tip:ClearLines()
    UI.TipHeader(tip, L.OPEN_TIP_TITLE, C.sky, rightTag, C.text2, openIco, true)
    if inCombat() then
        tip:AddLine(L.TIP_COMBAT_LOCKED, C.amber[1], C.amber[2], C.amber[3], true)
    elseif cand then
        local qr, qg, qb = UI.QualityTextColor(cand.quality)
        local qty = (cand.stackCount and cand.stackCount > 1) and (" " .. cand.stackCount .. "×") or ""
        tip:AddLine(UI.TipIcon(openIco, true) .. (cand.name or L.RULE_ITEM) .. qty, qr, qg, qb)
        UI.TipSpacer(tip)
        UI.TipHint(tip, L.TIP_KEY_LCLICK, L.TIP_ACT_OPEN)
        UI.TipHint(tip, L.TIP_KEY_RCLICK, L.TIP_ACT_SKIP)
    end
    tip:Show()
end

local function getEquipCooldownRem(equipSlot)
    if not ns.PlainNum(equipSlot) or type(GetInventoryItemCooldown) ~= "function" then return end
    local ok, startTime, duration, _, onGCD = pcall(GetInventoryItemCooldown, "player", equipSlot)
    if not ok or ns.IsSecret(onGCD) or not ns.PlainNum(startTime) or not ns.PlainNum(duration) then return end
    if onGCD == true or duration == 0 then return 0 end
    if startTime < 0 or duration < 0 then return end
    local now = type(GetTime) == "function" and GetTime() or nil
    if not ns.PlainNum(now) then return end
    return math.max(0, math.ceil(startTime + duration - now))
end

function BA.refreshCombineStage(item)
    -- Only a known zero arms the macro. Recover via the existing countdown
    -- tick or BAG_UPDATE_COOLDOWN if the client couldn't read the weapon yet.
    local stage, rem = "equip", 0
    if item.equipSlot then
        rem = getEquipCooldownRem(item.equipSlot)
        stage = rem == 0 and "ready" or "cooldown"
    end
    local changed = item.stage ~= stage or item.cooldownRem ~= rem
    item.stage, item.cooldownRem = stage, rem
    return changed
end

-- The container API no longer covers the sword once the player equips it.
-- A saved outfit may use the same weapon in either hand. Err on the safe side.
local function savedInSet(itemID)
    if not C_EquipmentSet then return true end
    local ok, sets = pcall(C_EquipmentSet.GetEquipmentSetIDs)
    if not ok or ns.IsSecret(sets) or type(sets) ~= "table" then return true end
    for _, setID in pairs(sets) do
        if not ns.PlainNum(setID) then return true end
        local found, items = pcall(C_EquipmentSet.GetItemIDs, setID)
        if not found or ns.IsSecret(items) or type(items) ~= "table" then return true end
        for _, id in pairs(items) do
            if ns.IsSecret(id) or id == itemID then return true end
        end
    end
    return false
end

local function combineEligible(recipe)
    if not recipe or not recipe.useItemID or not recipe.resultID then return false end
    if recipe.swordClasses and not SWORD_CLASSES[ns.PlayerClass()] then return false end
    local useMeta = ns.Prices and ns.Prices.GetItemMeta and ns.Prices.GetItemMeta(nil, recipe.useItemID)
    local reqLvl = (useMeta and useMeta.minLevel and useMeta.minLevel > 0) and useMeta.minLevel or (recipe.minLevel or 0)
    if reqLvl > 0 and type(UnitLevel) == "function" then
        local okL, lvl = pcall(UnitLevel, "player")
        if okL and ns.PlainNum(lvl) and lvl > 0 and lvl < reqLvl then return false end
    end
    return true
end

-- Only one approved, unmodified weapon may be worn. Every other copy must
-- be in the bags and provably new, as WoW chooses the second ingredient.
local function equippedInput(recipe, needed)
    if type(GetInventoryItemID) ~= "function" or type(GetInventoryItemLink) ~= "function" then return end
    local weapon
    for slot = INVSLOT_FIRST_EQUIPPED, INVSLOT_LAST_EQUIPPED do
        local ok, id = pcall(GetInventoryItemID, "player", slot)
        if not ok or ns.IsSecret(id) then return end
        if recipe.uniqueResult and id == recipe.resultID then return false end
        if needed[id] then
            if weapon or id ~= recipe.useItemID then return false end
            local allowed = false
            for i = 1, #recipe.equipSlots do
                if recipe.equipSlots[i] == slot then allowed = true end
            end
            local guid = ID.GUID(nil, slot)
            local read, link = pcall(GetInventoryItemLink, "player", slot)
            if not guid or not read or not ns.PlainStr(link) then return end
            -- The weapon moved, but the bag record may still be current
            -- until PLAYER_EQUIPMENT_CHANGED. Wait in both directions.
            if ID.Owns(guid, itemKey(link, id), 1) then return end
            if not allowed or not ID.IsCombineEquipped(guid) or ID.LinkEnhanced(link, true) or savedInSet(id) then
                return false
            end
            needed[id] = needed[id] - 1
            weapon = { id = id, guid = guid, key = "equip:" .. id .. ":" .. slot,
                slot = slot, equipSlot = slot, stackCount = 1 }
        end
    end
    return true, weapon
end

local function verifiedInput(recipe, matches)
    -- A temporary gap cannot release the other sword to the merchant or
    -- the disenchant button. The second return value means "wait for data".
    if not C_Container then return nil, true end
    for i = 1, #matches do
        if ID.WaitingFor(matches[i].id) then return nil, true end
    end
    if not ID.HasApproved() then return end
    -- Include the bank in the unique result check. Also inspect the physical
    -- slots below to catch a move before the count cache or events catch up.
    if recipe.uniqueResult and C_Item and type(C_Item.GetItemCount) == "function" then
        local ok, count = pcall(C_Item.GetItemCount, recipe.resultID, true)
        if not ok or not ns.PlainNum(count) or count < 0 then return nil, true end
        if count > 0 then return end
    end
    local needed = {}
    for i = 1, #matches do
        local m = matches[i]
        needed[m.id] = (needed[m.id] or 0) + (m.qty or 1)
    end
    local valid, weapon = equippedInput(recipe, needed)
    if not valid then return nil, valid == nil end

    -- One live pass suffices for both swords, all spares and the result.
    -- Keep zero counts in the map so an unapproved spare still vetoes use.
    if ID.IsSnapshotFresh() and ID.BagList then
        for bag = 0, ID.LastBag do
            local rows, n = ID.BagList(bag)
            for i = 1, n do
                local row = rows[i]
                if not ID.IsRowFresh(row) or not row.readable then
                    return nil, true
                elseif recipe.uniqueResult and row.id == recipe.resultID then
                    return
                elseif needed[row.id] then
                    local id, link, guid, b, s = row.id, row.link, row.guid, row.bag, row.slot
                    if not ns.BootyBay.Allows(b, s) then return nil, true end
                    if not guid or row.locked or ID.Loading(guid) or not ns.Tracker.HasGearVariant(link) then
                        return nil, true
                    end
                    local key = row.key
                    if ID.IsCombineEquipped(guid, key) then return nil, true end
                    if row.count ~= 1 or row.hasLoot or not ID.Owns(guid, key, 1)
                        or ID.QuestProtected(b, s) or ID.GearProtected(b, s, link, true) then return end
                    needed[id] = needed[id] - 1
                    if id == recipe.useItemID and not weapon then
                        weapon = { id = id, guid = guid, key = key, link = link, bag = b, slot = s, stackCount = 1 }
                    end
                end
            end
        end
    else
        local getInfo = C_Container.GetContainerItemInfo
        local getItemID = C_Container.GetContainerItemID
        local getFree = C_Container.GetContainerNumFreeSlots
        for bag = 0, ID.LastBag do
            local slots = ID.BagSize(bag)
            if not ns.PlainNum(slots) then return nil, true end
            local empty = 0
            for slot = 1, slots do
                local ok, info = pcall(getInfo, bag, slot)
                if not ok or ns.IsSecret(info) then return nil, true end
                if not info then
                    empty = empty + 1
                elseif not ID.Readable(info) then
                    local read, id = pcall(getItemID, bag, slot)
                    if not read or not ns.PlainNum(id) or needed[id] or id == recipe.resultID then return nil, true end
                elseif recipe.uniqueResult and info.itemID == recipe.resultID then
                    return
                elseif needed[info.itemID] then
                    local id, link = info.itemID, info.hyperlink
                    local guid = ID.GUID(bag, slot)
                    if not ns.BootyBay.Allows(bag, slot) then return nil, true end
                    if not guid or info.isLocked or ID.Loading(guid) or not ns.Tracker.HasGearVariant(link) then
                        return nil, true
                    end
                    local key = itemKey(link, id)
                    if ID.IsCombineEquipped(guid, key) then return nil, true end
                    if info.stackCount ~= 1 or info.hasLoot or not ID.Owns(guid, key, 1)
                        or ID.QuestProtected(bag, slot) or ID.GearProtected(bag, slot, link, true) then return end
                    needed[id] = needed[id] - 1
                    if id == recipe.useItemID and not weapon then
                        weapon = { id = id, guid = guid, key = key, link = link, bag = bag, slot = slot, stackCount = 1 }
                    end
                end
            end
            -- A slot may appear empty for a frame during a swap.
            if slots > 0 then
                local ok, free = pcall(getFree, bag)
                if not ok or not ns.PlainNum(free) or free ~= empty then return nil, true end
            end
        end
    end
    for id, count in pairs(needed) do
        if count > 0 then return nil, ID.HasCombineReceipt(id) end
    end
    return weapon
end

-- The same net material value competes with the intact piece both before
-- and after New, even below the margin for a standalone DE suggestion.
local function partValue(link, id, record, refresh)
    local q = ns.Prices.GetQuote(link, id, refresh)
    if not q or not q.meta or not q.meta.saleDataReady or not ns.PlainNum(q.value) or q.stale or q.marketStale then
        waitingCombineItems[id] = true
        return
    end
    local value = q.value
    local deExcluded = q.priceRule == "vendor" or q.priceRule == "vendor_sell"
        or (q.priceRule == "custom" and (q.customCopper or 0) <= 0)
    if not deExcluded and ns.Disenchant.IsEnchanter() then
        if q.deStatus or (not q.deValue and record and record.hadDE) then return end
        if q.deValue then
            if record then record.hadDE = true end
            value = math.max(value, q.deValue)
        end
    end
    return value, q.meta.name
end

local function resultValue(id, refresh)
    local result = ns.Prices.GetItemMeta(nil, id)
    local q = result and result.saleDataReady and ns.Prices.GetQuote(result.link, id, refresh)
    if not q or not q.meta or not q.meta.saleDataReady or not ns.PlainNum(q.value) or q.stale or q.marketStale then
        waitingCombineItems[id] = true
        return
    end
    return q.value, result
end

local function combineCandidate(session, recipe, matches, refresh)
    local weapon, waiting = verifiedInput(recipe, matches)
    if not weapon then return nil, waiting end
    local total, result = resultValue(recipe.resultID, refresh)
    if not total then return nil, true end
    local parts = 0
    for i = 1, #matches do
        local m = matches[i]
        local entry = session.items[m.key]
        local value, name = partValue(entry and entry.link, m.id, entry, refresh)
        if not value then return nil, true end
        if m.id == weapon.id then weapon.useName = name end
        parts = parts + value * (m.qty or 1)
    end
    if total <= parts then return end
    weapon.recipe, weapon.resultID = recipe, recipe.resultID
    weapon.name = result.name or ("Item #" .. recipe.resultID)
    weapon.useName = weapon.useName or ("Item #" .. weapon.id)
    weapon.quality = result.quality or 4
    -- Item data can be available before the client replaces the question mark.
    weapon.icon = (ns.PlainNum(result.icon) and result.icon > 0 and result.icon ~= 134400)
        and result.icon or actions.COMBINE_ICON_FALLBACK
    weapon.gain, weapon.resultValue, weapon.partsValue = total - parts, total, parts
    BA.refreshCombineStage(weapon)
    return weapon
end

local function reserveInputs(counts, matches)
    counts = counts or {}
    for i = 1, #matches do
        local m = matches[i]
        counts[m.id] = (counts[m.id] or 0) + (m.qty or 1)
    end
    return counts
end

local function evaluateCombine(allowPaused, refresh)
    local session = ns.db and ns.db.session
    local recipes = ns.Tracker.GetSessionCombineRecipes()
    if not recipes or not session or not session.items then return end
    local canProcess = ns.Tracker.CanProcessLoot()
    if allowPaused then
        if not hasSessionContext() then return end
    elseif not canProcess then
        return
    end

    local freshSnap = ID.IsSnapshotFresh()
    local seq = freshSnap and ID.SnapshotSeq and ID.SnapshotSeq() or nil
    if seq and not ns.BootyBay.Present() and opt.combineSeq == seq and (not refresh or opt.combineRefresh) then
        return opt.combineBest, copyCounts(opt.combineHold), copyCounts(opt.combineWait)
    end
    if not allowPaused or seq then
        waitingCombineItems = {}
    end

    local best, reservations, waiting
    for resultID, recipe in pairs(recipes) do
        if (not session.skipCombine or not session.skipCombine[resultID]) and combineEligible(recipe) then
            local matches = ns.Tracker.MatchCombineSessionInputs(recipe)
            if matches then
                local cand, pending = combineCandidate(session, recipe, matches, refresh)
                if pending then
                    waiting = reserveInputs(waiting, matches)
                elseif cand then
                    reservations = reserveInputs(reservations, matches)
                    if not best or cand.gain > best.gain or (cand.gain == best.gain and resultID < best.resultID) then
                        best = cand
                    end
                end
            end
        end
    end
    if seq then
        opt.combineSeq = seq
        opt.combineRefresh = refresh and true or false
        opt.combineBest = best
        opt.combineHold = reservations
        opt.combineWait = waiting
        return best, copyCounts(reservations), copyCounts(waiting)
    end
    return best, reservations, waiting
end

function BA.GetSavedPairHold(saved, refresh)
    if not saved or not next(saved) then return end
    local pieces, ids = {}, {}
    for guid, record in pairs(saved) do
        if type(record) == "table" and record.guid == guid and record.stackCount == 1
            and ns.Tracker.IsCombineInput(record.id) then
            pieces[guid], ids[record.id] = record.id, true
        end
    end
    if not next(pieces) then return end
    local approved, rows = ID.ApprovedRows()
    for guid in pairs(approved or {}) do
        local row = rows[guid]
        if row and ns.Tracker.IsCombineInput(row.id) and not pieces[guid] then
            pieces[guid], ids[row.id] = row.id, true
        end
    end
    local skips = ns.db.session.skipCombine
    for resultID, recipe in pairs(ns.Tracker.CombineRecipes()) do
        local complete = not (skips and skips[resultID])
        for _, input in ipairs(recipe.inputs) do
            if not ids[input.id] then
                if complete and ID.HasCombineReceipt(input.id) then return pieces end
                complete = false
            end
        end
        if complete and combineEligible(recipe) then
            if recipe.uniqueResult and C_Item and type(C_Item.GetItemCount) == "function" then
                local ok, count = pcall(C_Item.GetItemCount, resultID, true)
                if not ok or not ns.PlainNum(count) or count < 0 then return pieces end
                if count > 0 then return end
            end
            local valid, links = pcall(candidates.swordLinks, pieces)
            if not valid or not links then return pieces end
            local total = resultValue(resultID, refresh)
            if not total then return pieces end
            local values = {}
            -- With several receipts, keep the possible pairs out of both
            -- queues. Never let a slot order or an unverified spare decide.
            for guid, id in pairs(pieces) do
                local link = links[guid]
                local slot = not link and candidates.wornSword(guid, id)
                if slot then
                    local read, equipped = pcall(GetInventoryItemLink, "player", slot)
                    if read and ns.PlainStr(equipped) then link = equipped end
                end
                if not ns.Tracker.HasGearVariant(link) or ID.Loading(guid) or not ID.EquipmentReady(id) then return pieces end
                local record = saved[guid]
                if record then
                    if record.key ~= ns.Tracker.ItemKey(link, id) then return pieces end
                else
                    record = ID.Record(guid, itemKey(link, id), 1)
                    if not record then return pieces end
                end
                local value = partValue(link, id, record, refresh)
                if not value then return pieces end
                values[id] = math.min(values[id] or value, value)
            end
            local parts = 0
            for _, input in ipairs(recipe.inputs) do parts = parts + values[input.id] * input.qty end
            if total > parts then return pieces end
        end
    end
end

function BA.GetCombineHold(allowPaused, refresh)
    local _, holdCounts, waitingCounts = evaluateCombine(allowPaused and true or false, refresh)
    return holdCounts, waitingCounts, BA.GetSavedPairHold(candidates.getPendingVendor(false), refresh)
end

function BA.readEquippedSlot(slot)
    if not ns.PlainNum(slot) or type(GetInventoryItemID) ~= "function" or type(GetInventoryItemLink) ~= "function" then
        return false
    end
    local okI, id = pcall(GetInventoryItemID, "player", slot)
    if not okI or ns.IsSecret(id) then return false end
    if not id then return nil end
    if not ns.PlainNum(id) then return false end
    local okL, link = pcall(GetInventoryItemLink, "player", slot)
    if not okL or not ns.PlainStr(link) then return false end
    local guid = ID.GUID(nil, slot)
    if not ns.PlainStr(guid) or guid == "" then return false end
    return { guid = guid, id = id, link = link, name = link:match("%[(.-)%]") }
end

local function snapshotEquippedWeapons()
    local p = actions.combineSwap.pending
    local recentClick = p and (ns.Now() - p.at) <= 5
    for i = 1, #actions.combineSwap.slots do
        local slot = actions.combineSwap.slots[i]
        local cur = BA.readEquippedSlot(slot)
        if cur == nil then
            if not recentClick then
                -- A two-hander can leave before the sword shows up in the other hand.
                if slot == 16 and actions.combineSwap.last[16] then
                    actions.combineSwap.left16, actions.combineSwap.left16At = actions.combineSwap.last[16], ns.Now()
                end
                actions.combineSwap.last[slot] = nil
            end
        elseif type(cur) == "table" and not ns.Tracker.IsCombineUseItem(cur.id) then
            actions.combineSwap.last[slot] = cur
        end
    end
end

local function guidInBags(guid)
    if not guid or not C_Item or type(C_Item.GetItemLocation) ~= "function" then return false end
    local ok, loc = pcall(C_Item.GetItemLocation, guid)
    return ok and ns.Plain(loc) and loc.IsBagAndSlot and loc:IsBagAndSlot() and true or false
end

local function getCombineRestore()
    local s = ns.db and ns.db.session
    local map = s and s.combineRestore
    local rec = type(map) == "table" and map[ns.CharKey()] or nil
    if type(rec) == "table" and type(rec.prev) == "table" and ns.PlainNum(rec.slot) then
        return rec
    end
end

local function monoTime()
    if type(GetTime) == "function" then
        local t = GetTime()
        if ns.PlainNum(t) then return t end
    end
    return ns.Now()
end

local function clearCombineRestore()
    actions.combineSwap.lastTryAt = nil
    local s = ns.db and ns.db.session
    if type(s) == "table" and type(s.combineRestore) == "table" then
        s.combineRestore[ns.CharKey()] = nil
        if not next(s.combineRestore) then s.combineRestore = nil end
    end
end

-- What the hand next to the restored weapon holds: a GUID, "" for nothing and
-- the sword about to be used up, or nil while the client can't read it.
local function otherHand(restore)
    local cur = BA.readEquippedSlot(restore.slot == 16 and 17 or 16)
    if cur == false then return nil end
    if type(cur) ~= "table" or cur.guid == restore.useGuid then return "" end
    return cur.guid, cur.id
end

local function trackCombineRestore(cand)
    if not cand or not cand.equipSlot then return end
    local s = ns.db and ns.db.session
    if type(s) ~= "table" then return end
    local char = ns.CharKey()
    local existing = getCombineRestore()
    if existing and existing.useGuid == cand.guid and (existing.useSlot or existing.slot) == cand.equipSlot then
        existing.resultID = cand.resultID
        existing.spellID = cand.recipe and cand.recipe.spellID or existing.spellID
        return
    end
    local prev
    local restoreSlot = cand.equipSlot
    local p = actions.combineSwap.pending
    if p and p.useGuid == cand.guid and (ns.Now() - p.at) <= 15 then
        prev = p.slots and p.slots[cand.equipSlot]
        actions.combineSwap.pending = nil
    end
    if type(prev) ~= "table" then
        prev = actions.combineSwap.last[cand.equipSlot]
    end
    -- Dual-wielding a 2H weapon in slot 16 and dragging Jang'thraze into off-hand (slot 17)
    -- moves the 2H from slot 16 to bags while leaving slot 16 empty.
    if type(prev) ~= "table" and cand.equipSlot == 17 then
        local prev16 = actions.combineSwap.last[16]
        if not prev16 and actions.combineSwap.left16 and ns.Now() - actions.combineSwap.left16At <= 5 then prev16 = actions.combineSwap.left16 end
        if type(prev16) == "table" and prev16.guid and prev16.guid ~= cand.guid
            and not ns.Tracker.IsCombineUseItem(prev16.id) and BA.readEquippedSlot(16) == nil
            and guidInBags(prev16.guid) then
            prev = prev16
            restoreSlot = 16
        end
    end
    if type(prev) ~= "table" or not prev.guid or prev.guid == cand.guid or ns.Tracker.IsCombineUseItem(prev.id) then
        return
    end
    if type(s.combineRestore) ~= "table" then s.combineRestore = {} end
    local restore = {
        resultID = cand.resultID,
        spellID = cand.recipe and cand.recipe.spellID or nil,
        useGuid = cand.guid,
        useID = cand.id,
        useSlot = cand.equipSlot,
        slot = restoreSlot,
        prev = { guid = prev.guid, id = prev.id, link = prev.link, name = prev.name },
        armed = false,
        attempts = 0,
    }
    -- Remember it now. A shield picked up during the 30 seconds is the
    -- player's choice, and an old two-hander would push it out again.
    restore.otherHand = otherHand(restore)
    s.combineRestore[char] = restore
end

local function findRestoreBagSlot(prev)
    if not prev or not prev.guid or not C_Container then return nil, nil, true end
    if C_Item and type(C_Item.GetItemLocation) == "function" then
        local okL, loc = pcall(C_Item.GetItemLocation, prev.guid)
        if okL and ns.Plain(loc) and loc.IsBagAndSlot and loc:IsBagAndSlot() then
            local bag, slot = loc:GetBagAndSlot()
            if ns.PlainNum(bag) and ns.PlainNum(slot) then
                local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if okI and ID.Readable(info) and info.itemID == prev.id and ID.GUID(bag, slot) == prev.guid then
                    if info.isLocked then return nil, nil, true end
                    return bag, slot, false
                end
                return nil, nil, true
            end
        end
    end
    local sawUnreadable = false
    for bag = 0, ID.LastBag do
        local slots = ID.BagSize(bag)
        if not ns.PlainNum(slots) then
            sawUnreadable = true
        else
            for slot = 1, slots do
                local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if not okI or ns.IsSecret(info) then
                    sawUnreadable = true
                elseif info then
                    if not ID.Readable(info) then
                        sawUnreadable = true
                    elseif info.itemID == prev.id and ID.GUID(bag, slot) == prev.guid then
                        if info.isLocked then return nil, nil, true end
                        return bag, slot, false
                    end
                end
            end
        end
    end
    return nil, nil, sawUnreadable
end

local function cursorHasItem()
    if type(CursorHasItem) ~= "function" then return false end
    local ok, has = pcall(CursorHasItem)
    return not ok or ns.IsSecret(has) or has == true
end

local function equipSlotLocked(slot)
    if C_Item and type(C_Item.IsLocked) == "function" and ItemLocation and type(ItemLocation.CreateFromEquipmentSlot) == "function" then
        local ok, locked = pcall(function()
            local loc = ItemLocation:CreateFromEquipmentSlot(slot)
            if C_Item.DoesItemExist and not C_Item.DoesItemExist(loc) then return false end
            return C_Item.IsLocked(loc)
        end)
        if not ok or ns.IsSecret(locked) or locked then return true end
    end
    return false
end

local function tryRestoreCombineWeapon()
    local restore = getCombineRestore()
    if not restore or not restore.armed then return false end
    local now = ns.Now()
    if restore.armedAt and (now - restore.armedAt) > 120 then
        clearCombineRestore()
        return false
    end
    local useSlot = restore.useSlot or restore.slot
    local useCur = BA.readEquippedSlot(useSlot)
    if useCur == false then return false end
    if type(useCur) == "table" and useCur.id == restore.useID and useCur.guid == restore.useGuid then
        -- If only UNIT_SPELLCAST_SUCCEEDED armed this (no COMBINE_COMPLETED yet) and the
        -- sword is still worn after 3s, disarm so a later manual unequip will not misfire.
        if restore.armedBySpell and restore.armedAt and (now - restore.armedAt) > 3 then
            restore.armed = false
            restore.armedBySpell = nil
            restore.armedAt = nil
        end
        return false
    end
    -- Only the spell's success armed this, yet the sword is back in the bags: the player
    -- took it off, nothing was combined.
    if restore.armedBySpell and guidInBags(restore.useGuid) then
        clearCombineRestore()
        return false
    end
    local cur = (useSlot == restore.slot) and useCur or BA.readEquippedSlot(restore.slot)
    if cur == false then return false end
    if type(cur) == "table" then
        -- Either our previous weapon is back on, or the player equipped something else.
        clearCombineRestore()
        return cur.guid == restore.prev.guid
    end
    if inCombat() or ID.CursorBusy() or ID.Blocked()
        or equipSlotLocked(16) or equipSlotLocked(17) then return false end
    if type(UnitIsDeadOrGhost) == "function" then
        local okD, dead = pcall(UnitIsDeadOrGhost, "player")
        if not okD or ns.IsSecret(dead) or dead then return false end
    end
    -- Someone who already picked something new, usually the finished two-hander
    -- or a shield, must not lose it to the old weapon.
    local other, otherID = otherHand(restore)
    if not other then return false end
    if otherID == restore.resultID or (restore.otherHand and restore.otherHand ~= other) then
        clearCombineRestore()
        return false
    end
    local mono = monoTime()
    if actions.combineSwap.lastTryAt and (mono - actions.combineSwap.lastTryAt) < 0.4 then return false end
    local bag, slot, wait = findRestoreBagSlot(restore.prev)
    if not bag then
        if not wait and restore.armedAt and (now - restore.armedAt) >= 2 then
            clearCombineRestore()
        end
        return false
    end
    if not ns.BootyBay.Allows(bag, slot) then return false end
    if (restore.attempts or 0) >= 3 then
        clearCombineRestore()
        return false
    end
    restore.attempts = (restore.attempts or 0) + 1
    actions.combineSwap.lastTryAt = mono
    local ok = false
    if type(C_Container.PickupContainerItem) == "function" and type(EquipCursorItem) == "function" then
        local okP = pcall(C_Container.PickupContainerItem, bag, slot)
        if okP and cursorHasItem() then
            local okE = pcall(EquipCursorItem, restore.slot)
            if cursorHasItem() and type(ClearCursor) == "function" then
                pcall(ClearCursor)
            elseif okE then
                ok = true
            end
        elseif cursorHasItem() and type(ClearCursor) == "function" then
            pcall(ClearCursor)
        end
    elseif not ns.BootyBay.Present() and C_Item and type(C_Item.EquipItemByName) == "function" and restore.prev.link then
        ok = pcall(C_Item.EquipItemByName, restore.prev.link, restore.slot)
    end
    if ok then
        local after = BA.readEquippedSlot(restore.slot)
        if type(after) == "table" and after.guid == restore.prev.guid then
            clearCombineRestore()
            return true
        end
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(0.5, tryRestoreCombineWeapon)
        end
        return true
    elseif (restore.attempts or 0) >= 3 then
        clearCombineRestore()
    elseif C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(0.5, tryRestoreCombineWeapon)
    end
    return false
end

local function armCombineRestore(resultID, spellID)
    local restore = getCombineRestore()
    if not restore then return end
    local matchResult = resultID and restore.resultID == resultID
    local matchSpell = spellID and restore.spellID == spellID
    if not matchResult and not matchSpell then return end
    if matchResult then restore.armedBySpell = nil end
    if not restore.armed then
        restore.armed = true
        restore.armedBySpell = (not matchResult) and true or nil
        restore.armedAt = ns.Now()
        restore.otherHand = restore.otherHand or otherHand(restore)
        restore.attempts = 0
        actions.combineSwap.lastTryAt = nil
    end
    tryRestoreCombineWeapon()
end

local function reconcileCombineRestore()
    local restore = getCombineRestore()
    if not restore then return end
    if restore.armed then
        tryRestoreCombineWeapon()
        return
    end
    local cur = BA.readEquippedSlot(restore.useSlot or restore.slot)
    if cur == false then return end
    if type(cur) == "table" then
        if cur.guid ~= restore.useGuid then
            clearCombineRestore()
        end
        return
    end
    -- Slot is empty while unarmed: if the combine sword returned to bags, the player unequipped it manually.
    if guidInBags(restore.useGuid) then clearCombineRestore() end
end

function BA.ScanCombine()
    combinePaused = not ns.Tracker.CanProcessLoot()
    local best = evaluateCombine(false)
    actions.combineCand = best
    if best and best.equipSlot then
        trackCombineRestore(best)
    elseif ns.Tracker and ns.Tracker.GetSessionCombineRecipes and ns.Tracker.GetSessionCombineRecipes() then
        snapshotEquippedWeapons()
    end
    return best
end

function BA.CanCombine(item)
    if not item or not actions.combineCand or item.stage == "cooldown" or inCombat()
        or (ns.db.run and ns.db.run.corpsePaused) then return false end
    -- The hardware click may beat the next bag/equipment event. A matching
    -- spare in the backpack must never authorize /use on a different weapon.
    local live = evaluateCombine(false, true)
    if not live or live.guid ~= item.guid or live.key ~= item.key or live.resultID ~= item.resultID
        or live.bag ~= item.bag or live.slot ~= item.slot or live.stage ~= item.stage
        or live.gain ~= item.gain or live.resultValue ~= item.resultValue then return false end
    if live.stage == "equip" then return ID.Live(item) ~= nil end
    return live.stage == "ready" and live.equipSlot == item.equipSlot
end

function BA.SkipCombine(resultID)
    local id = resultID or (actions.combineCand and actions.combineCand.resultID)
    if not id then return end
    invalidateCombineCache()
    local restore = getCombineRestore()
    if restore and restore.resultID == id and not restore.armed then
        clearCombineRestore()
    end
    local skips = getSkipCombineMap()
    if skips then
        skips[id] = true
        if ns.Disenchant and ns.Disenchant.Scan then ns.Disenchant.Scan() end
        BA.ScanHudActions(true, true)
    end
end

function BA.HasCombineCooldown()
    if not actions.combineCand or actions.combineCand.stage ~= "cooldown" then return false end
    BA.refreshCombineStage(actions.combineCand)
    return actions.combineCand.stage == "cooldown"
end

function BA.GetCombineTickSig()
    if not actions.combineCand then return "" end
    if not actions.combineCand.equipSlot then
        actions.combineCand.stage, actions.combineCand.cooldownRem = "equip", 0
        return "equip:0"
    end
    BA.refreshCombineStage(actions.combineCand)
    if actions.combineCand.stage == "ready" then return "ready:0" end
    local rem = actions.combineCand.cooldownRem
    if not rem then return "cooldown:" end
    local s = opt.cdSig[rem]
    if not s then
        s = "cooldown:" .. rem
        opt.cdSig[rem] = s
    end
    return s
end

function BA.ShowCombineTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    local cand = actions.combineCand
    if not tip or not owner or not L or not C then return end
    local ico = (cand and cand.icon) or actions.COMBINE_ICON_FALLBACK
    local rightTag = (cand and cand.gain and cand.gain > 0) and ("+" .. ns.FormatGold(cand.gain, true)) or nil
    local anchor = UI.TipAnchor(owner)
    tip:SetOwner(owner, anchor, 0, (anchor == "ANCHOR_BOTTOM") and -4 or 4)
    tip:ClearLines()
    UI.TipHeader(tip, L.COMBINE_TIP_TITLE, C.gold, rightTag, UI.MoneyColor(cand and cand.gain or 0, true), ico, true)
    if inCombat() then
        tip:AddLine(L.TIP_COMBAT_LOCKED, C.amber[1], C.amber[2], C.amber[3], true)
    elseif cand then
        local qr, qg, qb = UI.QualityTextColor(cand.quality or 4)
        local resName = cand.name or L.RULE_ITEM
        local useName = cand.useName or L.RULE_ITEM
        UI.TipRow(tip, UI.TipIcon(ico, true) .. resName, ns.FormatGold(cand.resultValue or 0, true), { qr, qg, qb }, C.gold)
        UI.TipRow(tip, L.COMBINE_TIP_PARTS, ns.FormatGold(cand.partsValue or 0, true), C.text2, C.text2)
        UI.TipSpacer(tip)
        if cand.stage == "equip" then
            tip:AddLine(L.COMBINE_TIP_EQUIP:format(useName), C.text2[1], C.text2[2], C.text2[3], true)
            UI.TipSpacer(tip)
            UI.TipHint(tip, L.TIP_KEY_LCLICK, L.COMBINE_ACT_EQUIP)
        elseif cand.stage == "cooldown" and not cand.cooldownRem then
            tip:AddLine(L.COMBINE_TIP_CHECK, C.amber[1], C.amber[2], C.amber[3], true)
        elseif cand.stage == "cooldown" then
            local sec = cand.cooldownRem
            tip:AddLine(L.COMBINE_TIP_COOLDOWN:format(sec, resName), C.amber[1], C.amber[2], C.amber[3], true)
            UI.TipSpacer(tip)
            UI.TipHint(tip, L.COMBINE_KEY_WAIT, L.COMBINE_ACT_WAIT:format(sec))
        else
            local restore = getCombineRestore()
            local prevName = restore and restore.useGuid == cand.guid and restore.prev and restore.prev.name
            if prevName then
                tip:AddLine(L.COMBINE_TIP_READY_RESTORE:format(useName, resName, prevName), C.okText[1], C.okText[2], C.okText[3], true)
            else
                tip:AddLine(L.COMBINE_TIP_READY:format(useName, resName), C.okText[1], C.okText[2], C.okText[3], true)
            end
            UI.TipSpacer(tip)
            UI.TipHint(tip, L.TIP_KEY_LCLICK, L.COMBINE_ACT_COMBINE)
        end
        UI.TipHint(tip, L.TIP_KEY_SKIP_DE, L.COMBINE_ACT_SKIP)
    end
    tip:Show()
end

function BA.ShowCombineSkipTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    local cand = actions.combineCand
    if not tip or not owner or not L or not C then return end
    local anchor = UI.TipAnchor(owner)
    tip:SetOwner(owner, anchor, 0, (anchor == "ANCHOR_BOTTOM") and -4 or 4)
    tip:ClearLines()
    UI.TipHeader(tip, L.COMBINE_SKIP_TIP_TITLE, C.text2)
    if cand then
        local qr, qg, qb = UI.QualityTextColor(cand.quality or 4)
        UI.TipRow(tip, UI.TipIcon(cand.icon or actions.COMBINE_ICON_FALLBACK, true) .. (cand.name or L.RULE_ITEM),
            "+" .. ns.FormatGold(cand.gain or 0, true), { qr, qg, qb }, UI.MoneyColor(cand.gain or 0, true))
    end
    tip:AddLine(L.COMBINE_SKIP_TIP_BODY, C.text2[1], C.text2[2], C.text2[3], true)
    tip:Show()
end

local function onDataChanged(reason)
    invalidateCombineCache()
    merchant.lastSeq = nil
    if actions.pendingOpen and actions.pendingOpen.session ~= ns.db.session then actions.pendingOpen = nil end
    if readyOpen and readyOpen.session ~= ns.db.session then readyOpen = nil end
    for guid, receipt in pairs(opened) do
        if receipt.session ~= ns.db.session then opened[guid] = nil end
    end
    if pendingDrop and pendingDrop.session ~= ns.db.session then pendingDrop = nil end
    if actions.combineSwap.pending and ns.db and ns.db.session and actions.combineSwap.pending.session ~= ns.db.session then
        actions.combineSwap.pending = nil
    end
    BA.ScanHudActions(reason ~= "locks")
    if merchant.open then
        BA.RefreshMerchantButton()
    end
end

ns.On("PRICES_UPDATED", function()
    invalidateCombineCache()
    merchant.lastSeq = nil
    if (actions.cheapestJunk and candidates.isRuleProtected(actions.cheapestJunk.id, actions.cheapestJunk.key))
        or (junkRuleSkipped and actions.scannedLowBags) then
        BA.ScanJunk()
        actions.scannedLowBags = true
        ns.Emit("BAG_CONTEXT_CHANGED")
    end
    if actions.combineCand then
        BA.ScanHudActions(true)
    elseif hasSessionContext() and ns.Tracker and ns.Tracker.CanProcessLoot and ns.Tracker.CanProcessLoot() then
        local recipes = ns.Tracker.GetSessionCombineRecipes()
        if recipes then
            for _, recipe in pairs(recipes) do
                if ns.Tracker.MatchCombineSessionInputs(recipe) then
                    BA.ScanHudActions(true)
                    break
                end
            end
        end
    end
    if merchant.open then BA.RefreshMerchantButton() end
end)
-- The HUD reads the DE queue directly. A changed queue does not change
-- which containers can be opened or how much space is left in the bags.
ns.On("DISENCHANT_UPDATED", function()
    if merchant.open then BA.RefreshMerchantButton() end
end)
ns.On("TRACKER_UPDATED", function()
    if combinePaused and ns.Tracker.CanProcessLoot() then BA.ScanCombine() end
    if not merchant.open then return end
    if hasSessionContext() ~= merchant.lastMerchantSessionCtx then
        BA.RefreshMerchantButton()
    end
end)

ns.On("COMBINE_COMPLETED", function(resultID, recipe)
    invalidateCombineCache()
    armCombineRestore(resultID, recipe and recipe.spellID)
end)
ns.On("BAG_CONTEXT_CHANGED", function()
    invalidateCombineCache()
    reconcileCombineRestore()
end)

ns.On("LOGIN_DATA", function()
    ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
        ns.Tracker.RefreshBagSpace()
        invalidateCombineCache()
        merchant.lastSeq = nil
        snapshotEquippedWeapons()
        reconcileCombineRestore()
        BA.PrunePendingVendor()
        BA.ScanHudActions()
    end)
    ns.RegisterEvent("LOOT_READY", function(_, autoLoot)
        if foreignLootOpen or not actions.pendingOpen then return end
        local receipt = actions.pendingOpen
        if not containerSlotEngaged(receipt.item) then return end
        if ns.Tracker.ContainerOpened(receipt, autoLoot) then
            actions.pendingOpen = nil
            readyOpen = receipt
            receipt.success = true
            opened[receipt.item.guid] = finishConsumption(receipt, 1)
        end
    end)
    ns.RegisterEvent("LOOT_OPENED", function(_, autoLoot, fromItem)
        if ns.Plain(fromItem) and fromItem == false then
            foreignLootOpen = true
            if readyOpen then
                if not readyOpen.decremented then
                    readyOpen.success = nil
                    if opened[readyOpen.item.guid] == readyOpen then opened[readyOpen.item.guid] = nil end
                end
                readyOpen = nil
            end
            return
        end
        if not ns.Plain(fromItem) or fromItem ~= true then return end
        foreignLootOpen = false
        if readyOpen then
            local receipt = readyOpen
            readyOpen = nil
            receipt.closedAt = nil
            ns.Tracker.ContainerOpened(receipt, autoLoot)
            if not receipt.decremented then
                opened[receipt.item.guid] = finishConsumption(receipt, 1)
            end
        elseif actions.pendingOpen and ns.Tracker.ContainerOpened(actions.pendingOpen, autoLoot) then
            -- A second container can be opened while the first is still
            -- locked. Its loot window and the earlier bag update are independent.
            local receipt = actions.pendingOpen
            actions.pendingOpen = nil
            receipt.success = true
            opened[receipt.item.guid] = finishConsumption(receipt, 1)
        end
    end)
    ns.RegisterEvent("LOOT_CLOSED", function()
        foreignLootOpen = false
        readyOpen = nil
    end)
    local pendingRefresh
    local function coveredUnlocks()
        if not pendingRefresh or pendingRefresh.retry or merchant.awaitingSale then return false end
        if not pendingRefresh.hasBags then return false end
        for k in pairs(pendingRefresh) do
            if type(k) == "number" and not ID.SawUnlock(k) then return false end
        end
        if pendingRefresh.actionsOnly then
            for k in pairs(pendingRefresh) do
                if type(k) == "number" then pendingRefresh[k] = nil end
            end
            pendingRefresh.hasBags = nil
            return false
        end
        return true
    end

    ns.RegisterEvent("BAG_UPDATE_DELAYED", function()
        if coveredUnlocks() then pendingRefresh = nil end
        ns.Tracker.RefreshBagSpace()
        local settled = false
        if merchant.awaitingSale then
            local s = merchant.settleSales(false)
            settled = s > 0
        end
        for guid, receipt in pairs(opened) do
            opened[guid] = finishConsumption(receipt, 1)
        end
        if pendingDrop then pendingDrop = finishConsumption(pendingDrop, pendingDrop.item.stackCount) end
        if BA.PrunePendingVendor() then ns.Disenchant.Scan() end
        BA.ScanHudActions()
        reconcileCombineRestore()
        if merchant.open then
            local curSeq = ID.IsSnapshotFresh() and ID.SnapshotSeq and ID.SnapshotSeq() or nil
            if settled or merchant.awaitingSale or not curSeq or merchant.lastSeq ~= curSeq then
                BA.RefreshMerchantButton()
            end
        end
    end)
    -- Lock and item-cache events can settle *after* the last delayed bag
    -- event. Coalesce bursts, and never retry a click from a callback.
    local function refreshActions()
        ns.Disenchant.Scan(false)
        BA.ScanHudActions()
    end
    local function refreshActionsNow()
        ns.Disenchant.Scan(true)
        BA.ScanHudActions()
    end
    local function refreshMerchantActions()
        refreshActions()
        BA.RefreshMerchantButton()
    end
    local function refreshMerchantActionsNow()
        refreshActionsNow()
        BA.RefreshMerchantButton()
    end
    local function onBagReady(incremental, live)
        invalidateCombineCache()
        merchant.lastSeq = nil
        if merchant.open then
            if hasSessionContext() then
                ID.WithBagScan(live and refreshMerchantActionsNow or refreshMerchantActions, incremental)
            else
                ID.Refresh(incremental)
                BA.RefreshMerchantButton()
            end
        elseif hasSessionContext() then
            ID.WithBagScan(live and refreshActionsNow or refreshActions, incremental)
        end
        reconcileCombineRestore()
    end
    local function retryActions()
        if not pendingRefresh then return end
        local req = pendingRefresh
        pendingRefresh = nil
        if merchant.awaitingSale then merchant.settleSales(false) end
        if req.retry then
            onBagReady(false, req.actionsOnly)
        elseif req.hasBags then
            onBagReady(true, req.actionsOnly)
        elseif req.actionsOnly then
            if merchant.open then
                refreshMerchantActionsNow()
            elseif hasSessionContext() then
                refreshActionsNow()
            end
            reconcileCombineRestore()
        end
    end
    local function queueRefresh(event, bag, slot)
        if not pendingRefresh then
            if not merchant.open and not merchant.awaitingSale and not hasSessionContext() then return end
            pendingRefresh = {}
            C_Timer.After(0, retryActions)
        end
        if event == "ITEM_UNLOCKED" and ns.PlainNum(slot) and ns.PlainNum(bag) then
            pendingRefresh[bag] = true
            pendingRefresh.hasBags = true
        elseif event == "ITEM_DATA" then
            pendingRefresh.actionsOnly = true
        else
            pendingRefresh.retry = true
        end
    end
    ns.On("SESSION_ITEMS_CHANGED", function(reason)
        if reason ~= "materials" then return onDataChanged(reason) end
        if merchant.open then
            ns.Disenchant.Scan()
            onDataChanged(reason)
        elseif ID.HasApproved() then
            queueRefresh()
        end
    end)
    ns.RegisterEvent("ITEM_LOCKED", function(_, bag, slot)
        if not merchant.awaitingSale or not ns.PlainNum(bag) or not ns.PlainNum(slot) then return end
        local item = merchant.awaitingSale[ID.GUID(bag, slot)]
        if item and item.bag == bag and item.slot == slot then item.sawLock = true end
    end)
    ns.RegisterEvent("ITEM_UNLOCKED", queueRefresh)
    ns.RegisterEvent("PLAYER_EQUIPMENT_CHANGED", function()
        invalidateCombineCache()
        merchant.lastSeq = nil
        reconcileCombineRestore()
        if hasSessionContext() then
            -- Reconcile the equipped GUID before rebuilding the merchant list.
            if ns.Tracker.GetSessionCombineRecipes() then ID.Refresh() end
            BA.ScanHudActions(true)
            if merchant.open then BA.RefreshMerchantButton() end
        end
        snapshotEquippedWeapons()
    end)
    ns.RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
        if not ns.PlainStr(unit) or unit ~= "player" or not ns.PlainNum(spellID) then return end
        armCombineRestore(nil, spellID)
    end)
    ns.RegisterEvent("EQUIPMENT_SETS_CHANGED", queueRefresh)
    ns.RegisterEvent("BAG_UPDATE_COOLDOWN", function()
        if not actions.combineCand or not actions.combineCand.equipSlot or inCombat() then return end
        if BA.refreshCombineStage(actions.combineCand) then ns.Emit("BAG_ACTIONS_UPDATED") end
    end)
    local function itemData(_, id, success)
        if not ns.PlainNum(id) or not ns.Plain(success) or not success then return end
        if waitingCombineItems[id] then
            waitingCombineItems[id] = nil
            candidates.waitingItems[id] = nil
            queueRefresh()
            return
        end
        if merchant.open then
            if ID.WaitingFor(id) and hasSessionContext() then
                queueRefresh()
            elseif candidates.waitingItems[id] then
                candidates.waitingItems[id] = nil
                BA.RefreshMerchantButton()
            end
        elseif hasSessionContext() and ID.WaitingFor(id) then
            queueRefresh()
        elseif hasSessionContext() and ID.HasApprovedID(id) then
            queueRefresh("ITEM_DATA")
        end
    end
    ns.RegisterEvent("ITEM_DATA_LOAD_RESULT", itemData)
    ns.RegisterEvent("GET_ITEM_INFO_RECEIVED", itemData)
    ns.RegisterEvent("MERCHANT_SHOW", function()
        invalidateCombineCache()
        merchant.lastSeq = nil
        ns.Disenchant.Scan()
        merchant.StartVisit()
        BA.PrunePendingVendor()
        BA.RefreshMerchantButton()
    end)
    ns.RegisterEvent("MERCHANT_CLOSED", function()
        invalidateCombineCache()
        merchant.lastSeq = nil
        if merchant.awaitingSale then merchant.settleSales(false) end
        merchant.closeMerchant()
        reconcileCombineRestore()
    end)
    local function onPayment()
        if not merchant.awaitingSale then return end
        merchant.settleSales(false)
        if merchant.open and not merchant.awaitingSale then BA.RefreshMerchantButton() end
    end
    ns.RegisterEvent("PLAYER_MONEY", onPayment)
    ns.RegisterEvent("UPDATE_INVENTORY_DURABILITY", function()
        if merchant.awaitingSale then
            merchant.settleSales(false)
            if merchant.open and not merchant.awaitingSale then BA.RefreshMerchantButton() end
        elseif merchant.open then
            BA.RefreshMerchantButton()
        end
    end)
    ns.RegisterEvent("PLAYER_LEAVING_WORLD", function()
        foreignLootOpen = false
        readyOpen = nil
        merchant.ClearSales()
    end)
    ns.RegisterEvent("UI_ERROR_MESSAGE", function(_, errType, errMsg)
        if not actions.pendingOpen then return end
        local msg = ns.PlainStr(errMsg) and errMsg or (ns.PlainStr(errType) and errType or nil)
        if not msg then return end
        local age = ns.Now() - (actions.pendingOpen.at or 0)
        if age < 0 or age > 3 then
            actions.pendingOpen = nil
            return
        end
        if isLockedErrorMsg(msg) then
            local key = actions.pendingOpen.item.key
            actions.pendingOpen = nil
            BA.SkipOpen(key)
        end
    end)
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
        if merchant.open then BA.RefreshMerchantButton() end
    end)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function() onBagReady(true) end)
end)

BA.inCombat = inCombat
