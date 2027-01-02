-- Loot valuation is shared across characters. Permission to act on an item is not.
-- Only a newly observed GUID paired with a matching loot receipt grants permission.
local _, ns = ...
local ID = {}
ns.LootIdentity = ID
-- Includes the separate reagent bag in Forever. Free general bag slots are
-- still counted separately by Tracker, since gear cannot go in that bag.
ID.LastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS

local session, approved, ready, equipmentReady, leavingWorld, restoring, settling
local matchQueued, transferReady, legacyOwner
local incompleteAt, retryBatch, stableBags
local snapshotDepth, snapshotSeq, snapshotFresh, snapshotComplete = 0, 0, false, false
local review = {}
local location
local function wipeTable(t)
    for k in pairs(t) do t[k] = nil end
    return t
end
local cache = {
    bagsA = {}, bagsB = {},
    gapsA = {}, gapsB = {},
    decreased = {},
    approvedByID = {}, approvedByIDDirty = true, approvedVer = 0,
    dirtyBags = {}, sawBagUpdate = false, allDirty = true, hasBaseline = false,
    bagRows = {}, bagRowCount = {}, bagSlots = {}, bagFree = {}, bagType = {},
    bagLocked = {}, bagHasLoot = {}, bagHasGray = {},
    scanSlots = {}, scanFree = {}, scanType = {}, scanClean = {},
    hasBagLoot = false, hasBagGray = false,
    regFree = nil, regTotal = nil,
}
local function markApprovedDirty(idsDirty)
    cache.approvedVer = cache.approvedVer + 1
    if idsDirty then cache.approvedByIDDirty = true end
end
local known, fresh, receipts, bags = {}, {}, {}, cache.bagsA
local contexts = {}
-- Never let a slot with an unreadable identity turn an old copy into fresh loot.
-- Hold back its entire item type through the first complete snapshot.
local uncertain, wornGaps, deferred, returning = cache.gapsA, {}, {}, {}
local MATCH_SECONDS = 2

local function readGUID(bag, slot)
    -- C_Item reads the location synchronously. Reuse it across a bag scan.
    if not location then location = ItemLocation:CreateEmpty() end
    if bag ~= nil then
        location:SetBagAndSlot(bag, slot)
    else
        location:SetEquipmentSlot(slot)
        local exists = C_Item.DoesItemExist(location)
        if ns.IsSecret(exists) then return end
        if exists == false then return false end
        if not exists then return end
    end
    local guid = C_Item.GetItemGUID(location)
    if ns.PlainStr(guid) and guid ~= "" then return guid end
end

function ID.GUID(bag, slot)
    local ok, guid = pcall(readGUID, bag, slot)
    if ok then return guid end
end

function ID.Readable(info)
    return type(info) == "table" and not ns.IsSecret(info) and ns.PlainNum(info.itemID)
        and ns.PlainNum(info.stackCount) and info.stackCount > 0
        and not ns.IsSecret(info.isLocked) and not ns.IsSecret(info.isBound)
        and not ns.IsSecret(info.hasLoot) and not ns.IsSecret(info.hasNoValue)
        and not ns.IsSecret(info.hyperlink)
end

function ID.QuestProtected(bag, slot)
    local ok, q = pcall(C_Container.GetContainerItemQuestInfo, bag, slot)
    if not ok or ns.IsSecret(q) or type(q) ~= "table" or ns.IsSecret(q.isQuestItem)
        or ns.IsSecret(q.questID) or ns.IsSecret(q.isActive) then return true end
    return q.isQuestItem ~= false or q.isActive or (q.questID or 0) > 0
end

-- A saved outfit or a modification made after looting is an explicit sign
-- that the player is using this piece, even if its item GUID did not change.
function ID.LinkEnhanced(link, requireDetails)
    if not ns.Tracker.HasGearVariant(link) then return true end
    local upgrades = link:match("|Hitem:%d+:([%d]*:[%d]*:[%d]*:[%d]*:[%d]*):")
    return (requireDetails and not upgrades) or (upgrades ~= nil and upgrades:find("[^0:]") ~= nil)
end

function ID.GearProtected(bag, slot, link, requireDetails)
    if ID.LinkEnhanced(link, requireDetails) then return true end
    local ok, inSet = pcall(C_Container.GetContainerItemEquipmentSetInfo, bag, slot)
    return not ok or ns.IsSecret(inSet) or inSet ~= false
end

function ID.Blocked(allowMerchant)
    for context in pairs(contexts) do
        if not allowMerchant or context ~= "MERCHANT_SHOW" then return true end
    end
    return false
end

function ID.CursorBusy()
    local cursor = CursorHasItem and CursorHasItem()
    local spell = SpellIsTargeting and SpellIsTargeting()
    return ns.IsSecret(cursor) or ns.IsSecret(spell) or cursor or spell
end

-- Never infer identity from a slot, link, name, or a previously accumulated loot count.
function ID.Record(guid, key, count)
    local record = not leavingWorld and equipmentReady and ready and session == ns.db.session and approved and approved[guid]
    local row = record and bags[guid]
    if row and not uncertain[row.id] and not deferred[row.id] and row.key == key and row.count == count
        and type(record) == "table" and record.key == key and record.count == count and session.items[key] then
        -- Pricing can change while the slot is locked or before the bag event.
        -- Only inherit evidence to withhold an action, never to authorize one.
        local entry = session.items[key]
        if entry.hadQuote then record.hadQuote = entry.hadQuote end
        if entry.hadDE then record.hadDE = true end
        return record
    end
end

function ID.Owns(guid, key, count)
    return ID.Record(guid, key, count) ~= nil
end

function ID.BeginSnapshotScope()
    snapshotDepth = snapshotDepth + 1
end

function ID.EndSnapshotScope()
    if snapshotDepth > 0 then snapshotDepth = snapshotDepth - 1 end
    if snapshotDepth == 0 then
        snapshotFresh = false
        snapshotComplete = false
    end
end

-- Timers and button handlers run outside Core's protected event dispatch.
-- Do not leave a snapshot marked as current when a callback fails.
local function refreshAndRun(fn, fromBagEvent)
    ID.Refresh(fromBagEvent)
    fn()
end

function ID.WithBagScan(fn, fromBagEvent)
    ID.BeginSnapshotScope()
    local ok, err = pcall(refreshAndRun, fn, fromBagEvent)
    ID.EndSnapshotScope()
    if not ok then error(err, 0) end
end

function ID.HasCurrentBagScan()
    return snapshotFresh and ready and equipmentReady and not leavingWorld and session == ns.db.session
end

function ID.IsSnapshotFresh()
    return snapshotComplete and ID.HasCurrentBagScan()
end

-- A lock notification can precede both the bag event and the actual
-- unlock. An inherited row from another bag is not confirmation.
function ID.SawUnlock(bag)
    return ID.IsSnapshotFresh() and cache.scanClean[bag] == false and not cache.bagLocked[bag]
end

function ID.IsRowFresh(row)
    return snapshotFresh and row ~= nil and row.seq == snapshotSeq
end

function ID.HasApproved()
    return not leavingWorld and equipmentReady and ready and session == ns.db.session
        and approved ~= nil and next(approved) ~= nil
end

function ID.ApprovedRows()
    if not ID.HasApproved() then return nil, nil end
    return approved, bags
end

function ID.HasApprovedID(id)
    if not ID.HasApproved() or not ns.PlainNum(id) then return false end
    if cache.approvedByIDDirty then
        local map = wipeTable(cache.approvedByID)
        for guid in pairs(approved) do
            local row = bags[guid]
            if row and row.id then map[row.id] = true end
        end
        cache.approvedByIDDirty = false
    end
    return cache.approvedByID[id] == true
end

function ID.SnapshotSeq()
    return snapshotSeq
end

function ID.ApprovedVersion()
    return cache.approvedVer
end

function ID.HasBagLoot()
    if not ID.IsSnapshotFresh() then return true end
    return cache.hasBagLoot
end

function ID.HasBagGray()
    if not ID.IsSnapshotFresh() then return true end
    return cache.hasBagGray
end

function ID.RegularFreeSlots()
    if not ID.IsSnapshotFresh() or cache.regFree == nil then return nil end
    return cache.regFree, cache.regTotal
end

function ID.BagList(bag)
    return cache.bagRows[bag], cache.bagRowCount[bag] or 0
end

function ID.BagRows()
    return bags
end

-- A quality filter is a reporting preference, not proof that loot wasn't
-- picked up. Keep filtered units in the same receipt ledger, out of totals.
function ID.LootedCount(entry)
    if not entry then return 0 end
    return (entry.count or 0) + (entry.filteredCount or 0) - (entry.soldCount or 0)
end

-- A reviewed piece may predate the session. Its sale can only reduce the
-- remaining allowance for ambiguous copies, never the proven loot or GPH.
function ID.ReviewLimit(entry)
    return ID.LootedCount(entry) - (entry.reviewedSales or 0)
end

function ID.Filter(s, key)
    for _, records in pairs(s.lootGuids or {}) do
        for _, record in pairs(records) do
            if record.key == key then record.filtered, record.parts = record.count, nil end
        end
    end
    if s == session then
        if receipts[key] then receipts[key].filtered = true end
        markApprovedDirty(false)
    end
end

-- Capture before consumption. The bag event can remove the GUID before the
-- success event arrives. The record carries only facts about this one drop.
function ID.Origin(item)
    if ID.Owns(item.guid, item.key, item.stackCount) then return approved[item.guid] end
end

-- Only fill in a delayed map on existing evidence. Never create a receipt,
-- change its timestamp, or grant an item permission after the fact.
function ID.AssignMap(from, zone, run)
    local function assign(row)
        if row.run == from and not row.zone then row.zone, row.run = zone, run end
    end
    for _, receipt in pairs(receipts) do assign(receipt) end
    for _, record in pairs(approved or {}) do
        assign(record)
        if record.parts then
            for _, part in ipairs(record.parts) do assign(part) end
        end
    end
end

function ID.Trim(s, zone)
    for _, records in pairs(s.lootGuids or {}) do
        for _, record in pairs(records) do
            if not zone or record.zone == zone then record.trimmed = true end
            if record.parts then
                for _, part in ipairs(record.parts) do
                    if not zone or part.zone == zone then part.trimmed = true end
                end
            end
        end
    end
    for _, record in pairs(receipts) do
        if not zone or record.zone == zone then record.trimmed = true end
    end
end

local function sameStack(guid, count)
    local loc = C_Item.GetItemLocation(guid)
    if not ns.Plain(loc) then return end
    if not loc:IsBagAndSlot() then return false end
    local bag = loc:GetBagAndSlot()
    if not ns.PlainNum(bag) or bag < 0 or bag > ID.LastBag then return false end
    local n = C_Item.GetStackCount(loc)
    if ns.PlainNum(n) and n > 0 then return n == count end
end

function ID.SameStack(guid, count)
    local ok, match = pcall(sameStack, guid, count)
    if ok and match ~= nil then
        if not settling or not match then returning[guid] = nil end
        return match
    end
    -- Absence while loading suspends a saved sale. A positive mismatch,
    -- including a different stack size, revokes it straight away.
    return ID.Loading(guid)
end

-- A merchant buyback can reuse a GUID. It is the player's gear again.
function ID.Sold(guid)
    if approved and approved[guid] ~= nil then
        approved[guid] = nil
        markApprovedDirty(true)
    end
    review[guid], returning[guid], known[guid] = nil, nil, true
    local pending = ns.db.pendingVendor[ns.CharKey()]
    if pending then pending[guid] = nil end
end

function ID.EquipmentReady(id)
    return not leavingWorld and equipmentReady and not uncertain[id] and not deferred[id]
end

function ID.Loading(guid)
    return leavingWorld or settling ~= nil or returning[guid]
end

function ID.WaitingFor(id)
    return not ready or uncertain[id] or deferred[id] or wornGaps[id]
end

-- A saved session may have lost its matching records before an update or
-- during a loading screen. These copies can be *shown* for manual review.
-- They never grant ownership, not even after a selection at the merchant.
function ID.CanReview(guid, key, id)
    local row = ready and ID.EquipmentReady(id) and session == ns.db.session and bags[guid]
    if not row or row.key ~= key or row.count ~= 1 or approved[guid] then return end
    local candidate = review[guid]
    if type(candidate) == "table" and candidate.key == key then return true, candidate.run end
    return candidate == key
end

function ID.IsCombineEquipped(guid, key)
    if leavingWorld or not equipmentReady or session ~= ns.db.session or not session or not guid then return false end
    local map = session.combineEquipped and session.combineEquipped[ns.CharKey()]
    local rec = map and map[guid]
    return type(rec) == "table" and (not key or rec.key == key) and session.items and session.items[rec.key] ~= nil
end

-- Removing a row revokes permission for every copy of that item in this session.
-- Otherwise looting an identical replacement would reactivate the removed GUID.
function ID.Revoke(s, key)
    for _, records in pairs(s.lootGuids or {}) do
        for guid, record in pairs(records) do
            if record.key == key then records[guid] = nil end
        end
    end
    for _, records in pairs(s.combineEquipped or {}) do
        for guid, record in pairs(records) do
            if type(record) == "table" and record.key == key then records[guid] = nil end
        end
    end
    if s ~= session then return end
    markApprovedDirty(true)
    receipts[key] = nil
    for _, entries in pairs(s.lootReview or {}) do
        for guid, candidate in pairs(entries) do
            if candidate == key or (type(candidate) == "table" and candidate.key == key) then entries[guid] = nil end
        end
    end
    for guid, record in pairs(fresh) do
        if record.key == key then fresh[guid] = nil end
    end
end

function ID.Live(item)
    if not item or not item.guid then return end
    local ok, info = pcall(C_Container.GetContainerItemInfo, item.bag, item.slot)
    if not ok or not ID.Readable(info) or info.isLocked or info.itemID ~= item.id
        or not ns.PlainNum(info.stackCount) or info.stackCount ~= item.stackCount
        or ID.GUID(item.bag, item.slot) ~= item.guid then return end
    if ns.Tracker.LootKey(info.hyperlink, info.itemID) == item.key then return info end
end

-- A move is not a consumption. Only accept disappearance or the exact expected stack decrease.
function ID.Consumed(item, amount)
    local ok, loc = pcall(C_Item.GetItemLocation, item.guid)
    if not ok or ns.IsSecret(loc) then return false end
    if not loc then
        if amount ~= item.stackCount then return false end
        -- A transient location lookup failure is not a sale or consumption
        -- if the original stack is still sitting in its (often locked) slot.
        local read, slot = pcall(C_Container.GetContainerItemInfo, item.bag, item.slot)
        if not read or ns.IsSecret(slot) then return false end
        if not slot then return true end
        local guid = ID.GUID(item.bag, item.slot)
        return guid ~= nil and guid ~= item.guid
    end
    if amount >= item.stackCount or ID.GUID(item.bag, item.slot) ~= item.guid then return false end
    local got, info = pcall(C_Container.GetContainerItemInfo, item.bag, item.slot)
    return got and ID.Readable(info) and not info.isLocked
        and info.stackCount == item.stackCount - amount
end

local function itemType(key)
    return tonumber(key:match("^item:(%d+)"))
end

-- A loading screen can leave a previously approved GUID missing for more
-- than a second. Only a refresh or an explicit removal retires its receipt.
-- This is a reason to wait, never evidence for using an item.
function ID.HasCombineReceipt(id)
    if not session or session ~= ns.db.session then return false end
    for _, record in pairs(approved or {}) do
        if itemType(record.key) == id then return true end
    end
    local equipped = session.combineEquipped and session.combineEquipped[ns.CharKey()]
    if equipped then
        for _, record in pairs(equipped) do
            if type(record) == "table" and record.key and itemType(record.key) == id then return true end
        end
    end
    return false
end

local function equippedLink(slot)
    if type(GetInventoryItemLink) ~= "function" then return nil end
    local ok, link = pcall(GetInventoryItemLink, "player", slot)
    if ok and ns.PlainStr(link) then return link end
end

local function rememberEquippedCombine(char, guid, rec, slot)
    local eqLink = equippedLink(slot)
    if eqLink and ID.LinkEnhanced(eqLink) then return false end
    if type(session.combineEquipped) ~= "table" then session.combineEquipped = {} end
    if type(session.combineEquipped[char]) ~= "table" then session.combineEquipped[char] = {} end
    session.combineEquipped[char][guid] = {
        key = rec.key, count = rec.count, zone = rec.zone, run = rec.run,
        trimmed = rec.trimmed, filtered = rec.filtered, parts = rec.parts,
        hadQuote = rec.hadQuote, hadDE = rec.hadDE,
    }
    if not eqLink then
        local id = itemType(rec.key)
        if id then wornGaps[id], uncertain[id] = true, true end
    end
    return true
end

local function equippedSlotOf(guid)
    if not C_Item or type(C_Item.GetItemLocation) ~= "function" then return nil end
    local ok, loc = pcall(C_Item.GetItemLocation, guid)
    if not ok or not ns.Plain(loc) then return nil end
    if loc.IsBagAndSlot and loc:IsBagAndSlot() then return nil end
    if loc.IsEquipmentSlot and loc:IsEquipmentSlot() then
        local slot = loc.GetEquipmentSlot and loc:GetEquipmentSlot() or loc.slot
        if ns.PlainNum(slot) then return slot end
    elseif ns.PlainNum(loc.slot) then
        return loc.slot
    end
end

-- Most stacks have one origin. Keep a breakdown only if new loot joins
-- a proven stack from a different run, zone or period of the statistics.
-- These quantities are for accounting only, never for authorising a sale.
local function mergedParts(previous, receipt, count)
    if not previous then return end
    local parts = previous.parts
    if not parts then
        if previous.zone == receipt.zone and previous.run == receipt.run
            and previous.trimmed == receipt.trimmed then return end
        local n = previous.count - (previous.filtered or 0)
        if n == 0 then return end
        parts = { { count = n, zone = previous.zone, run = previous.run, trimmed = previous.trimmed } }
    end
    -- A new receipt has a boolean filter, an existing stack a unit count.
    if not receipt.filtered or receipt.filtered == 0 then
        local last = parts[#parts]
        if last and last.zone == receipt.zone and last.run == receipt.run and last.trimmed == receipt.trimmed then
            last.count = last.count + count
        else
            parts[#parts + 1] = { count = count, zone = receipt.zone, run = receipt.run, trimmed = receipt.trimmed }
        end
    end
    return parts
end

local function reconcile(key, now)
    local receipt = receipts[key]
    if not receipt then return end
    if now - receipt.at > MATCH_SECONDS then receipts[key] = nil; return end
    if deferred[itemType(key)] then return end
    local count = 0
    for _, entry in pairs(fresh) do
        if entry.key == key and now - entry.at <= MATCH_SECONDS then count = count + entry.count end
    end
    -- Several new identical items are safe only if the receipts account for all of them.
    if count ~= receipt.count then return end
    for guid, entry in pairs(fresh) do
        if entry.key == key and now - entry.at <= MATCH_SECONDS then
            -- A deposit into an old stack consumes its own receipt. Otherwise
            -- splitting off old units moments later could claim that receipt.
            if not entry.mixed then
                review[guid] = nil
                approved[guid] = {
                    key = key, count = (entry.base or 0) + entry.count,
                    filtered = (entry.filtered or 0) + (receipt.filtered and entry.count or 0),
                    zone = receipt.zone, run = receipt.run, trimmed = receipt.trimmed,
                    parts = mergedParts(entry.previous, receipt, entry.count),
                    hadQuote = receipt.hadQuote or entry.hadQuote, hadDE = receipt.hadDE or entry.hadDE,
                }
                markApprovedDirty(true)
            end
            fresh[guid] = nil
        end
    end
    receipts[key] = nil
    return true
end

-- Shared by the receipt scan and the consumables fallback. Zero slots
-- on an equipped bag means loading (nil), an unsafe read returns false.
function ID.BagSize(bag)
    local slots = C_Container.GetContainerNumSlots(bag)
    if not ns.PlainNum(slots) or slots < 0 then return false end
    if slots > 0 then return slots end
    if bag == 0 then return nil end
    if C_Container.ContainerIDToInventoryID and GetInventoryItemID then
        local slot = C_Container.ContainerIDToInventoryID(bag)
        if ns.IsSecret(slot) then return false end
        if ns.PlainNum(slot) then
            local equipped = GetInventoryItemID("player", slot)
            if ns.IsSecret(equipped) then return false end
            if equipped and equipped ~= 0 then return nil end
        end
    end
    return 0
end

-- Read the whole snapshot before admitting anything. In particular a duplicate
-- or unreadable copy can occur *after* a perfectly readable one in another bag.
local function snapshot(current, gaps, seq, useIncremental)
    local growing
    local getInfo = C_Container.GetContainerItemInfo
    local getFree = C_Container.GetContainerNumFreeSlots
    local getItemID = C_Container.GetContainerItemID
    local getGUID = C_Item.GetItemGUID
    if not location then location = ItemLocation:CreateEmpty() end
    local loc = location
    local lastBag = ID.LastBag
    local maxRegBag = tonumber(NUM_BAG_SLOTS) or 4
    local scanSlots, scanFree, scanType, scanClean = cache.scanSlots, cache.scanFree, cache.scanType, cache.scanClean
    local dirtyBags = cache.dirtyBags

    for bag = 0, lastBag do
        local slots = ID.BagSize(bag)
        if not slots then return slots end
        local free, bType = 0, 0
        if slots > 0 then
            free, bType = getFree(bag)
            if not ns.PlainNum(free) then return false end
            bType = ns.PlainNum(bType) and bType or 0
        end
        local clean = useIncremental and not dirtyBags[bag] and not cache.bagLocked[bag]
            and cache.bagSlots[bag] == slots and cache.bagFree[bag] == free and cache.bagType[bag] == bType
        scanSlots[bag], scanFree[bag], scanType[bag], scanClean[bag] = slots, free, bType, clean
        if clean then
            local rows, n = cache.bagRows[bag], cache.bagRowCount[bag] or 0
            for i = 1, n do
                local row = rows[i]
                row.nextKey, row.nextCount = row.key, row.count
                row.nextBag, row.nextSlot, row.nextLink = row.bag, row.slot, row.link
                row.nextInfo, row.nextSeq = row.info, seq
                row.nextReadable, row.nextLocked, row.nextBound = row.readable, row.locked, row.bound
                row.nextHasLoot, row.nextQuality = row.hasLoot, row.quality
                current[row.guid] = row
            end
        end
    end

    for bag = 0, lastBag do
        if not scanClean[bag] then
            local slots = scanSlots[bag]
            local rows = cache.bagRows[bag]
            if not rows then rows = {}; cache.bagRows[bag] = rows end
            local rowCount, empty = 0, 0
            local hasLocked, hasLoot, hasGray = false, false, false
            for slot = 1, slots do
                local ok, info = pcall(getInfo, bag, slot)
                local infoSecret = ok and ns.IsSecret(info)
                if not ok or infoSecret or info ~= nil then
                    local readable = ok and not infoSecret and type(info) == "table"
                    local id = readable and info.itemID
                    if not ns.PlainNum(id) or id <= 0 then
                        id = getItemID(bag, slot)
                        if not ns.PlainNum(id) or id <= 0 then
                            if readable and not ns.IsSecret(id) and not ns.IsSecret(info.itemID) then return nil end
                            return false
                        end
                    end
                    loc:SetBagAndSlot(bag, slot)
                    local okG, rawGuid = pcall(getGUID, loc)
                    local guid = (okG and ns.PlainStr(rawGuid) and rawGuid ~= "") and rawGuid or nil
                    if not guid or current[guid] or not readable or not ns.PlainNum(info.stackCount)
                        or info.stackCount <= 0 or not ns.PlainStr(info.hyperlink) then
                        gaps[id] = true
                        if guid and current[guid] then gaps[current[guid].id] = true end
                    else
                        local row = bags[guid] or {}
                        local link = info.hyperlink
                        local nextKey = (row.link == link and row.id == id and row.key)
                            or ns.Tracker.LootKey(link, id)
                        if row.count and info.stackCount > row.count and approved[guid] and not receipts[nextKey] then
                            growing = growing or {}
                            growing[nextKey] = guid
                        end
                        local secLock = ns.IsSecret(info.isLocked)
                        local secBound = ns.IsSecret(info.isBound)
                        local secLoot = ns.IsSecret(info.hasLoot)
                        local secNoVal = ns.IsSecret(info.hasNoValue)
                        local fullReadable = ns.PlainNum(info.itemID) and not secLock and not secBound and not secLoot and not secNoVal
                        local locked = (not secLock and info.isLocked == true) or false
                        local bound = (not secBound and info.isBound == true) or false
                        local lootable = (not secLoot and info.hasLoot == true) or false
                        local qual = ns.PlainNum(info.quality) and info.quality or nil
                        row.guid, row.id = guid, id
                        row.nextKey, row.nextCount = nextKey, info.stackCount
                        row.nextBag, row.nextSlot, row.nextLink = bag, slot, link
                        row.nextInfo, row.nextSeq = info, seq
                        row.nextReadable, row.nextLocked, row.nextBound = fullReadable, locked, bound
                        row.nextHasLoot, row.nextQuality = lootable, qual
                        if legacyOwner then row.bound = bound end
                        current[guid] = row
                        rowCount = rowCount + 1
                        rows[rowCount] = row
                        if locked or not fullReadable then hasLocked = true end
                        if lootable or not fullReadable then hasLoot = true end
                        if bag <= maxRegBag and (qual == 0 or qual == nil) then hasGray = true end
                    end
                else
                    empty = empty + 1
                end
            end
            -- During loading a bag can report occupied slots before it can return
            -- their contents. An incomplete read must never retire persisted GUIDs.
            if slots > 0 and scanFree[bag] ~= empty then return nil end
            local prevCount = cache.bagRowCount[bag] or 0
            for i = rowCount + 1, prevCount do rows[i] = nil end
            cache.bagRowCount[bag] = rowCount
            cache.bagSlots[bag] = slots
            cache.bagFree[bag] = scanFree[bag]
            cache.bagType[bag] = scanType[bag]
            cache.bagLocked[bag] = hasLocked
            cache.bagHasLoot[bag] = hasLoot
            cache.bagHasGray[bag] = hasGray
        end
    end

    local anyLoot, anyGray = false, false
    local regFree, regTotal, sawReg = 0, 0, false
    for bag = 0, lastBag do
        if cache.bagHasLoot[bag] then anyLoot = true end
        if bag <= maxRegBag then
            if cache.bagHasGray[bag] then anyGray = true end
            local s = scanSlots[bag]
            if s > 0 and scanType[bag] == 0 then
                sawReg = true
                regFree = regFree + scanFree[bag]
                regTotal = regTotal + s
            end
        end
    end
    cache.hasBagLoot = anyLoot
    cache.hasBagGray = anyGray
    cache.regFree = sawReg and regFree or nil
    cache.regTotal = sawReg and regTotal or nil
    return true, growing
end

-- Sorting can fill a partial stack from several smaller ones. Only move
-- existing receipts between the same GUIDs. A new copy, old stock, two
-- growing targets or a change in the total leaves the increase unproven.
local function combineStacks(current, key, target)
    local dest = current[target]
    if not dest or dest.key ~= key or not ID.Readable(dest.nextInfo) or dest.nextInfo.hasLoot then return end
    for _, row in pairs(fresh) do if row.key == key then return end end
    for guid, row in pairs(current) do
        if row.nextKey == key and (not bags[guid] or row.key ~= key or not ID.Readable(row.nextInfo)
            or row.nextInfo.hasLoot or (guid ~= target and row.nextCount > row.count)) then return end
    end
    local needed = dest.nextCount - dest.count
    for guid, row in pairs(bags) do
        if row.key == key then
            local record = ID.Record(guid, key, row.count)
            if not record or returning[guid] or (current[guid] and row.nextKey ~= key)
                or (record.filtered or 0) > 0 then return end
            if guid ~= target then
                local moved = row.count - (current[guid] and row.nextCount or 0)
                if moved > 0 and record.parts then return end
                needed = needed - moved
            end
        end
    end
    if needed ~= 0 then return end
    local meta = ns.Prices.GetItemMeta(dest.nextLink, dest.id)
    if not meta or not meta.saleDataReady or meta.classID == 2 or meta.classID == 4 then return end

    -- Keep the original runs and any evidence of better prices. The
    -- normal pass below shortens or removes the contributing stacks.
    local record = approved[target]
    for guid, row in pairs(bags) do
        if row.key == key and guid ~= target then
            local moved = row.count - (current[guid] and row.nextCount or 0)
            if moved > 0 then
                local donor = approved[guid]
                record.parts = mergedParts(record, donor, moved)
                record.count = record.count + moved
                record.hadQuote = donor.hadQuote == "high" and "high" or record.hadQuote or donor.hadQuote
                record.hadDE = record.hadDE or donor.hadDE
                markApprovedDirty(false)
            end
        end
    end
end

local function awaited(key, rollOnly)
    local receipt = receipts[key]
    return (receipt and (not rollOnly or receipt.roll)) or ns.Tracker.AwaitingLoot(session, key, rollOnly)
end

-- Preserve only an outstanding dungeon roll across a merchant visit or
-- portal. An ordinary receipt, a purchase or a withdrawal cannot follow.
local function keepRollMatches()
    if not session or not approved or ID.Blocked(true) or ID.CursorBusy() then
        fresh, receipts = {}, {}
        return
    end
    local now = GetTime()
    for key, row in pairs(receipts) do
        if not row.roll or now - row.at > MATCH_SECONDS then receipts[key] = nil end
    end
    for guid, row in pairs(fresh) do
        if now - row.at > MATCH_SECONDS or not awaited(row.key, true) then fresh[guid] = nil end
    end
end

-- Some builds keyed both characters by a name and a blank realm. Adopt
-- an ambiguous ledger only when this bag contains the exact soulbound
-- item it recorded. Never transfer authority to another copy by item ID.
local function recoverLedger(current, gaps)
    if not legacyOwner or not next(current) or next(gaps) or next(uncertain) or not equipmentReady
        or ID.Blocked(true) or ID.CursorBusy() then return end
    local source = session.lootGuids[legacyOwner]
    local identified = source == approved
    if not identified then
        for guid, row in pairs(current) do
            local record = source[guid]
            if record and row.bound and record.key == row.nextKey and row.nextCount == 1
                and record.count == 1 and session.items[record.key] then
                approved[guid], source[guid] = record, nil
                markApprovedDirty(true)
                identified = true
            end
        end
    end
    if not identified then return end

    -- The early RC could save an empty review list after losing receipts.
    -- Its dungeon rows can justify asking about matching single pieces
    -- once, never a normal sale or a disenchant. Check live binding, sets,
    -- enhancements, quantity and price again at the merchant.
    local limit = session.upgradeReview[legacyOwner]
    local evidence = {}
    for _, row in ipairs(session.recent) do
        if row.run and row.run > 0 and row.run <= limit and row.zone and row.zone:match("^inst:%d+$")
            and row.at and row.at >= session.startedAt and (row.qty or 1) > (row.soldCount or 0) then
            local entry = session.items[row.key]
            if entry and entry.zoneCounts and entry.zoneCounts[row.zone] and ID.ReviewLimit(entry) > 0 then
                evidence[row.key] = row.run
            end
        end
    end
    for guid, row in pairs(current) do
        local key = row.nextKey
        if not approved[guid] and row.bound and row.nextCount == 1 and evidence[key] then
            -- A normal named ledger still needs the character's own run.
            -- Only a recovered collision needs the archived receipt itself.
            review[guid] = source == approved and key or { key = key, run = evidence[key] }
        end
    end
    session.upgradeReview[legacyOwner] = nil
    if not next(session.upgradeReview) then session.upgradeReview = nil end
    legacyOwner = nil
end

local function canResumeSnapshot(now)
    return incompleteAt and now - incompleteAt <= MATCH_SECONDS and session.running
        and not ID.Blocked() and not ID.CursorBusy()
end

local function observe(fromBagEvent)
    local wasStable = stableBags
    stableBags = nil
    local current = wipeTable(bags == cache.bagsA and cache.bagsB or cache.bagsA)
    local gaps = wipeTable(uncertain == cache.gapsA and cache.gapsB or cache.gapsA)
    local decreased = wipeTable(cache.decreased)
    for id in pairs(wornGaps) do gaps[id] = true end
    local useIncremental = fromBagEvent == true and cache.sawBagUpdate and not cache.allDirty
        and cache.hasBaseline and ready and equipmentReady and not restoring and not settling
        and not legacyOwner and not incompleteAt and not next(gaps) and not next(uncertain) and not next(deferred)
    snapshotSeq = snapshotSeq + 1
    local complete, growing = snapshot(current, gaps, snapshotSeq, useIncremental)
    if not complete then
        cache.allDirty = true
        return complete
    end
    local now = GetTime()
    local rollOnly = settling or contexts.MERCHANT_SHOW
    local restricted = rollOnly or not session.running
    local blocked, busy = ID.Blocked(true), ID.CursorBusy()
    local clear = equipmentReady and not restoring and not rollOnly and not incompleteAt
        and not next(gaps) and not next(uncertain) and not next(deferred) and not blocked and not busy
    if growing and clear and wasStable and ready then
        for key, target in pairs(growing) do combineStacks(current, key, target) end
    end
    local admit = (ready or transferReady or canResumeSnapshot(now)) and not restoring
        and not blocked and not busy
        -- During a manual pause both sources below are closed except
        -- for the materials from a verified cast started before pausing.
        and (not restricted or next(receipts) or ns.Tracker.AwaitingLoot(session, nil, rollOnly))
    -- If the previous inventory was known, a locked, half-loaded drop may
    -- finish arriving on ITEM_UNLOCKED. Keep that type's last complete view
    -- for the normal receipt window. Never do this for an unknown baseline.
    for id, at in pairs(deferred) do
        if not admit or now - at > MATCH_SECONDS then uncertain[id] = true end
        if not gaps[id] or uncertain[id] then deferred[id] = nil end
    end
    for id in pairs(gaps) do
        if admit and not uncertain[id] and not wornGaps[id] then
            deferred[id], gaps[id] = deferred[id] or now, nil
        end
    end
    if next(deferred) then
        for guid, row in pairs(current) do
            if deferred[row.id] then current[guid] = nil end
        end
        for guid, row in pairs(bags) do
            if deferred[row.id] then
                row.nextKey, row.nextCount = row.key, row.count
                row.nextBag, row.nextSlot, row.nextLink = row.bag, row.slot, row.link
                row.nextInfo, row.nextSeq = row.info, row.seq
                row.nextReadable, row.nextLocked, row.nextBound = row.readable, row.locked, row.bound
                row.nextHasLoot, row.nextQuality = row.hasLoot, row.quality
                current[guid] = row
            end
        end
    end
    local upgrade = legacyOwner ~= nil
    if upgrade then recoverLedger(current, gaps) end
    local combineMap = session.combineEquipped and session.combineEquipped[ns.CharKey()]
    local restoredCounts = restoring and {} or nil
    local approvedChanged, approvedIdsDirty = false, false
    for guid, row in pairs(current) do
        local count, key = row.nextCount, row.nextKey
        if restoredCounts then restoredCounts[key] = (restoredCounts[key] or 0) + count end
        local record = approved[guid]
        if not record and combineMap and combineMap[guid] then
            if not gaps[row.id] and not deferred[row.id] then
                local saved = combineMap[guid]
                combineMap[guid] = nil
                if type(saved) == "table" and count == 1 and saved.key == key and session.items[key]
                    and not ID.QuestProtected(row.nextBag, row.nextSlot)
                    and not ID.GearProtected(row.nextBag, row.nextSlot, row.nextLink) then
                    approved[guid] = saved
                    record = saved
                    approvedIdsDirty = true
                end
            end
        end
        local previous = bags[guid]
        if previous and (previous.key ~= key or previous.count > count) then
            decreased[previous.key] = true
            review[guid] = nil
        end
        if gaps[row.id] or uncertain[row.id] then
            -- A location may become readable one field at a time during
            -- login. Only an exact, previously proven stack can survive that
            -- gap. A quantity change must never rehabilitate a mixed stack.
            if not (record and record.count == count and record.key == key) then
                if approved[guid] ~= nil then approved[guid] = nil; approvedIdsDirty = true end
            end
            fresh[guid] = nil
        elseif record then
            review[guid] = nil
            if record.key ~= key or (ID.Loading(guid) and record.count ~= count) then
                approved[guid] = nil
                approvedIdsDirty = true
            elseif count > record.count then
                -- Suspend the entire stack until a receipt proves every
                -- additional unit. An old stack can never be the base.
                approved[guid] = nil
                approvedIdsDirty = true
                if admit and (not restricted or awaited(key, rollOnly)) then
                    fresh[guid] = {
                        key = key, base = record.count, count = count - record.count, at = now,
                        filtered = record.filtered, previous = record,
                        hadQuote = record.hadQuote, hadDE = record.hadDE,
                    }
                end
            else
                if record.parts and count < record.count then
                    local remaining = math.max(0, count - (record.filtered or 0))
                    for i, part in ipairs(record.parts) do
                        local used = math.min(part.count, remaining)
                        if used == 0 then record.parts[i] = nil else part.count = used end
                        remaining = remaining - used
                    end
                end
                if record.count ~= count then approvedChanged = true end
                record.count = count
                if record.filtered then record.filtered = math.min(count, record.filtered) end
            end
        elseif admit and not known[guid] and (not restricted or awaited(key, rollOnly)) then
            fresh[guid] = { key = key, count = count, at = now }
        elseif fresh[guid] then
            local waiting = fresh[guid]
            local added = count - (waiting.base or 0)
            if waiting.key ~= key or added < waiting.count then
                fresh[guid] = nil
            else
                waiting.count = added
            end
        elseif admit and previous and previous.key == key and count > previous.count
            and (not restricted or awaited(key, rollOnly)) then
            fresh[guid] = { key = key, base = previous.count, count = count - previous.count, at = now, mixed = true }
        elseif restoring and not upgrade and not review[guid] and not known[guid] and count == 1 and session.items[key] then
            review[guid] = key
        end
        if approved[guid] and (row.key ~= key or row.count ~= count or row.bag ~= row.nextBag or row.slot ~= row.nextSlot
            or row.link ~= row.nextLink or row.locked ~= row.nextLocked or row.bound ~= row.nextBound
            or row.hasLoot ~= row.nextHasLoot or row.readable ~= row.nextReadable) then
            approvedChanged = true
        end
        known[guid] = true
        if not settling and not gaps[row.id] and not deferred[row.id] then returning[guid] = nil end
        row.key, row.count = key, count
        row.bag, row.slot, row.link = row.nextBag, row.nextSlot, row.nextLink
        row.info, row.seq = row.nextInfo, row.nextSeq
        row.readable, row.locked, row.bound = row.nextReadable, row.nextLocked, row.nextBound
        row.hasLoot, row.quality = row.nextHasLoot, row.nextQuality
    end
    if next(gaps) or next(uncertain) then
        for key in pairs(receipts) do
            local id = itemType(key)
            if gaps[id] or uncertain[id] then receipts[key] = nil end
        end
    end
    uncertain = gaps
    snapshotComplete = (not next(gaps)) and (not next(deferred))
    if restoredCounts then
        for guid, candidate in pairs(review) do
            local key = type(candidate) == "table" and candidate.key or candidate
            local entry = session.items[key]
            if not entry or (restoredCounts[key] or 0) > ID.ReviewLimit(entry) then review[guid] = nil end
        end
    end
    -- Moving units out of a stack can never prove a new drop. A pure
    -- consolidation has already kept its existing receipts above.
    -- Scan the previous bag contents only, never every past drop of a long farm.
    for guid, previous in pairs(bags) do
        if not current[guid] then decreased[previous.key] = true end
    end
    bags = current
    for key in pairs(decreased) do receipts[key] = nil end
    for guid, entry in pairs(fresh) do
        if not admit or not current[guid] or decreased[entry.key] or now - entry.at > MATCH_SECONDS
            or (restricted and not awaited(entry.key, rollOnly)) then fresh[guid] = nil end
    end
    local matched
    if admit then
        for key in pairs(receipts) do
            if reconcile(key, now) then matched = true end
        end
    else
        receipts = {}
    end
    if not busy then
        if next(approved) then
            local char = ns.CharKey()
            for guid, record in pairs(approved) do
                if not current[guid] then
                    local id = itemType(record.key)
                    local keep = gaps[id] and (record.count == 1 or ID.Loading(guid))
                    if not keep and not ID.SameStack(guid, record.count) then
                        if ns.Tracker and ns.Tracker.IsCombineUseItem and ns.Tracker.IsCombineUseItem(id) then
                            local eqSlot = equippedSlotOf(guid)
                            if eqSlot then
                                rememberEquippedCombine(char, guid, record, eqSlot)
                                combineMap = session.combineEquipped and session.combineEquipped[char]
                            end
                        end
                        approved[guid] = nil
                        approvedIdsDirty = true
                    end
                end
            end
        end
        if not settling then
            for guid in pairs(review) do
                if not current[guid] and not returning[guid] then review[guid] = nil end
            end
        end
        if combineMap then
            for guid, rec in pairs(combineMap) do
                local id = type(rec) == "table" and rec.key and itemType(rec.key) or nil
                local waiting = id and (gaps[id] or deferred[id] or uncertain[id])
                if not current[guid] and not waiting and not ID.Loading(guid) then
                    local okLoc, loc = pcall(C_Item.GetItemLocation, guid)
                    if okLoc and not ns.IsSecret(loc) and (not loc or (loc.IsBagAndSlot and loc:IsBagAndSlot())) then
                        combineMap[guid] = nil
                    end
                end
            end
        end
    end
    if approvedIdsDirty then
        markApprovedDirty(true)
    elseif approvedChanged then
        markApprovedDirty(false)
    end
    if snapshotComplete and not restoring and not settling and not legacyOwner then
        wipeTable(cache.dirtyBags)
        cache.sawBagUpdate = false
        cache.allDirty = false
        cache.hasBaseline = true
    else
        cache.allDirty = true
        cache.hasBaseline = false
    end
    stableBags = clear
    return true, matched
end

local function wornID(slot)
    return C_Item.GetItemID(ItemLocation:CreateFromEquipmentSlot(slot))
end

-- Wearing either sword revokes its sale permanently. Keep the receipt
-- only as a veto for its partner, also when the equipped GUID is loading.
local function revokeEquippedSale(pending, guid)
    local record = pending[guid]
    if type(record) == "table" and ns.Tracker.IsCombineInput(record.id) then record.pairOnly = true
    else pending[guid] = nil end
end

local function protectEquipped()
    local char = ns.CharKey()
    local pending = ns.db.pendingVendor[char]
    local combineMap = session and session.combineEquipped and session.combineEquipped[char]
    wornGaps = {}
    if not approved and not (pending and next(pending)) and not (combineMap and next(combineMap)) then return true end
    for slot = INVSLOT_FIRST_EQUIPPED, INVSLOT_LAST_EQUIPPED do
        local guid = ID.GUID(nil, slot)
        if guid == nil then
            local ok, id = pcall(wornID, slot)
            if not ok or not ns.PlainNum(id) or id <= 0 then return false end
            wornGaps[id], uncertain[id] = true, true
            for key, record in pairs(approved or {}) do
                if itemType(record.key) == id then approved[key] = nil; markApprovedDirty(true) end
            end
            for key, record in pairs(pending or {}) do
                if record.id == id then revokeEquippedSale(pending, key) end
            end
        elseif guid then
            local rec = approved and approved[guid]
            if rec and ns.Tracker and ns.Tracker.IsCombineUseItem and ns.Tracker.IsCombineUseItem(itemType(rec.key)) then
                rememberEquippedCombine(char, guid, rec, slot)
                combineMap = session.combineEquipped and session.combineEquipped[char]
            elseif combineMap and combineMap[guid] then
                local eqLink = equippedLink(slot)
                if not eqLink then
                    local ok, id = pcall(wornID, slot)
                    if ok and ns.PlainNum(id) and id > 0 then wornGaps[id], uncertain[id] = true, true end
                elseif ID.LinkEnhanced(eqLink) then
                    combineMap[guid] = nil
                end
            end
            known[guid], fresh[guid] = true, nil
            review[guid] = nil
            if approved and approved[guid] ~= nil then approved[guid] = nil; markApprovedDirty(true) end
            if legacyOwner then session.lootGuids[legacyOwner][guid] = nil end
            if pending and pending[guid] then revokeEquippedSale(pending, guid) end
        end
    end
    return true
end

function ID.Refresh(fromBagEvent)
    snapshotFresh, snapshotComplete = false, false
    if not fromBagEvent then cache.allDirty = true end
    if leavingWorld then return end
    local prevReady, prevEquip = ready, equipmentReady
    if not equipmentReady or next(wornGaps) then equipmentReady = protectEquipped() end
    if not session or session ~= ns.db.session or not approved then
        if prevEquip ~= equipmentReady then markApprovedDirty(false) end
        return
    end
    local ok, complete, matched = pcall(observe, fromBagEvent)
    if ok and complete == nil and equipmentReady and not leavingWorld and not settling and not restoring
        and not next(uncertain) and not next(wornGaps) and session.running and not ID.Blocked() and not ID.CursorBusy()
        and (ready or canResumeSnapshot(GetTime())) then
        -- Keep the last complete baseline briefly, without authorizing a
        -- single action on the partial snapshot. A retry cannot extend it.
        incompleteAt, ready = incompleteAt or GetTime(), false
        cache.allDirty = true
        if prevReady ~= ready or prevEquip ~= equipmentReady then markApprovedDirty(false) end
        return
    end
    incompleteAt = nil
    ready = equipmentReady and ok and complete
    if prevReady ~= ready or prevEquip ~= equipmentReady then markApprovedDirty(false) end
    if ready then
        snapshotFresh = snapshotDepth > 0
        return matched
    end
    cache.allDirty = true
    if transferReady and equipmentReady and ok then keepRollMatches()
    else fresh, receipts, transferReady = {}, {}, nil end
end

local function finishSettling()
    restoring, settling, transferReady, legacyOwner = nil, nil, nil, nil
    for guid, row in pairs(bags) do
        if ready and not uncertain[row.id] then returning[guid] = nil end
    end
    markApprovedDirty(false)
    ns.Emit("SESSION_ITEMS_CHANGED")
end

-- A loading screen can temporarily empty an entire bag. Suspend missing
-- stacks until they actually return, even if loading takes several seconds.
-- Returning a saved GUID never grants permission to an identical replacement.
local function settleBags()
    local token = {}
    settling = token
    for guid in pairs(approved or {}) do returning[guid] = true end
    for guid, entry in pairs(ns.db.pendingVendor[ns.CharKey()] or {}) do
        if type(entry) == "table" then returning[guid] = true end
    end
    for guid in pairs(review) do returning[guid] = true end
    C_Timer.After(1, function()
        if token ~= settling or leavingWorld then return end
        ID.WithBagScan(finishSettling)
    end)
end

function ID.Start(s, fromWorld)
    matchQueued, transferReady, legacyOwner, stableBags = nil, nil, nil, nil
    incompleteAt, retryBatch, snapshotFresh, snapshotComplete = nil, nil, false, false
    session, approved, ready, restoring, settling = s, nil, false, nil, nil
    bags = wipeTable(cache.bagsA)
    wipeTable(cache.bagsB)
    uncertain = wipeTable(cache.gapsA)
    wipeTable(cache.gapsB)
    wipeTable(cache.dirtyBags)
    wipeTable(cache.bagRowCount)
    wipeTable(cache.bagSlots)
    cache.sawBagUpdate, cache.allDirty, cache.hasBaseline = false, true, false
    cache.hasBagLoot, cache.hasBagGray = false, false
    cache.regFree, cache.regTotal = nil, nil
    markApprovedDirty(true)
    known, fresh, receipts = {}, {}, {}
    wornGaps, review, deferred, returning = {}, {}, {}, {}
    local char = ns.CharKey()
    if s and (s.running or s.startedAt) then
        if type(s.lootGuids) ~= "table" then s.lootGuids = {} end
        if not s.ledgerRevision then
            s.ledgerRevision = 2
            for who, records in pairs(s.lootGuids) do
                if s.startedAt and s.lootSerial and type(records) == "table" and s.lootReview and s.lootReview[who] then
                    s.upgradeReview = s.upgradeReview or {}
                    s.upgradeReview[who] = s.lootSerial
                end
            end
        end
        if s.upgradeReview then
            local owner = s.upgradeReview[char] and char or ns.legacyCharacter
            if not s.upgradeReview[owner] and ns.legacyCharacter then
                local _, name = ns.CharKey()
                owner = name .. "-"
            end
            if s.upgradeReview[owner] and s.lootGuids[owner] then legacyOwner = owner end
        end
        if type(s.lootGuids[char]) ~= "table" then s.lootGuids[char] = {} end
        approved = s.lootGuids[char]
        -- Negative evidence only. A late-loading old copy cannot claim the
        -- next drop's receipt, even when it first appears after the timer.
        if type(s.carried) ~= "table" then s.carried = {} end
        if type(s.carried[char]) == "table" then
            for guid in pairs(s.carried[char]) do known[guid] = true end
        end
        -- Migrate only the pre-fix session. A later relog must never offer a
        -- previously worn or surplus copy after a verified one was sold.
        if type(s.lootReview) ~= "table" then s.lootReview = {} end
        restoring = (legacyOwner or s.lootReview[char] == nil) and next(s.items) ~= nil
        if type(s.lootReview[char]) ~= "table" then s.lootReview[char] = {} end
        review = s.lootReview[char]
    end
    if restoring or (fromWorld and (approved or next(ns.db.pendingVendor[char] or {}))) then settleBags() end
    equipmentReady = false
    ID.Refresh()
end

-- Most drops are matched by the next BAG_UPDATE_DELAYED. Only a receipt
-- still outstanding after that burst merits a second look. Never retry
-- an action, never poll, and never cross a session or inventory context.
local function recheck(batch, last)
    if retryBatch ~= batch then return end
    retryBatch = nil
    if batch ~= receipts or not next(batch) or leavingWorld or settling or session ~= ns.db.session
        or ID.Blocked() or ID.CursorBusy() then return end
    if ID.Refresh() then ns.Emit("SESSION_ITEMS_CHANGED") end
    if not last and batch == receipts and next(batch) then
        retryBatch = batch
        C_Timer.After(0.8, function() recheck(batch, true) end)
    end
end

function ID.Pause(automatic)
    if not session or not approved then return end
    -- Behind a loading screen only an outstanding roll is left, and its clock starts once the bags can update again.
    if automatic and leavingWorld then return end
    if ready and next(receipts) then ID.Refresh() end
    incompleteAt, retryBatch = nil, nil
    if automatic then keepRollMatches() else fresh, receipts = {}, {} end
end

function ID.OnLoot(s, key, qty, zone, run, filtered, followup)
    local roll = followup and followup.roll
    if session ~= s or restoring or ID.Blocked(roll) or ID.CursorBusy()
        or (next(uncertain) and uncertain[itemType(key)]) then return end
    if (leavingWorld or settling or (not ready and not canResumeSnapshot(GetTime())))
        and not (roll and transferReady) then return end
    if not s.running and not ns.Tracker.IsBetweenFarms(s) and not (followup and (followup.disenchant or followup.combine)) then return end
    local now = GetTime()
    local prev = receipts[key]
    if prev and now - prev.at <= MATCH_SECONDS then
        if prev.zone ~= zone or prev.run ~= run or prev.trimmed or prev.filtered ~= filtered or prev.roll ~= roll then
            receipts[key] = nil -- indistinguishable sources while changing zones
            return
        end
        qty = qty + prev.count
    end
    local entry = s.items[key]
    receipts[key] = {
        count = qty, at = now, zone = zone, run = run, filtered = filtered, roll = roll,
        hadQuote = entry and entry.hadQuote, hadDE = entry and entry.hadDE,
    }
    -- If the bags arrived first, all ten lines from one chest can match
    -- independently. Rebuild the action buttons once, on the last line or
    -- next frame. The permissions themselves always change synchronously.
    if not ready or not reconcile(key, now) then
        if not leavingWorld and not settling and retryBatch ~= receipts then
            local batch = receipts
            retryBatch = batch
            C_Timer.After(0.2, function() recheck(batch) end)
        end
        return
    end
    if not next(fresh) then matchQueued = nil; return true end
    if not matchQueued then
        matchQueued = s
        C_Timer.After(0, function()
            if matchQueued ~= s then return end
            matchQueued = nil
            if session == s and not leavingWorld then ns.Emit("SESSION_ITEMS_CHANGED") end
        end)
    end
end

local function context(open, active)
    cache.allDirty = true
    if active and open == "MERCHANT_SHOW" then
        -- The last bag notification can trail the conversation with the vendor.
        ID.Refresh()
    end
    -- Take the closing snapshot while receipts are still blocked: a mail,
    -- trade or bank withdrawal may not have sent its delayed bag event yet.
    contexts[open] = true
    incompleteAt, retryBatch = nil, nil
    if open == "MERCHANT_SHOW" then keepRollMatches() else fresh, receipts = {}, {} end
    if not active then
        pcall(ID.Refresh)
        contexts[open] = nil
    end
    markApprovedDirty(false)
    ns.Emit("BAG_CONTEXT_CHANGED", active)
end

ns.On("LOGIN_DATA", function()
    ns.RegisterEvent("PLAYER_LOGOUT", function()
        if not approved or session ~= ns.db.session then return end
        if next(receipts) then ID.Refresh() end
        local carried = {}
        for guid in pairs(bags) do carried[guid] = true end
        for slot = INVSLOT_FIRST_EQUIPPED, INVSLOT_LAST_EQUIPPED do
            local guid = ID.GUID(nil, slot)
            if guid then carried[guid] = true end
        end
        session.carried[ns.CharKey()] = carried
    end)
    ns.RegisterEvent("PLAYER_LEAVING_WORLD", function()
        if next(receipts) then ID.Refresh() end
        transferReady = ready and equipmentReady and not restoring
        leavingWorld = true
        cache.allDirty = true
        contexts = {}
        incompleteAt, retryBatch = nil, nil
        if transferReady then keepRollMatches() else fresh, receipts = {}, {} end
    end)
    ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
        local loading = leavingWorld
        leavingWorld = nil
        cache.allDirty = true
        if session ~= ns.db.session then
            ID.Start(ns.db.session, true)
        else
            if loading and (approved or next(ns.db.pendingVendor[ns.CharKey()] or {})) then
                -- The bag cannot update during the loading screen. Resume
                -- the short pairing window only for the retained roll.
                if transferReady then
                    local now = GetTime()
                    for _, row in pairs(receipts) do row.at = now end
                    for _, row in pairs(fresh) do row.at = now end
                end
                settleBags()
            end
            ID.Refresh()
        end
    end)
    ns.RegisterEvent("LOADING_SCREEN_DISABLED", function()
        cache.allDirty = true
        if (settling or not ready) and approved then
            ID.Refresh()
            ns.Emit("SESSION_ITEMS_CHANGED")
        end
    end)
    ns.RegisterEvent("BAG_UPDATE", function(_, bagID)
        if ns.PlainNum(bagID) then
            cache.sawBagUpdate = true
            if bagID >= 0 and bagID <= ID.LastBag then
                cache.dirtyBags[bagID] = true
            end
        else
            cache.allDirty = true
        end
    end)
    local function markBagLockDirty(_, bag, slot)
        if slot == nil and ns.PlainNum(bag) then return end
        if ns.PlainNum(bag) and bag >= 0 and bag <= ID.LastBag then
            cache.sawBagUpdate = true
            cache.dirtyBags[bag] = true
        else
            cache.allDirty = true
        end
    end
    ns.RegisterEvent("ITEM_LOCKED", markBagLockDirty)
    ns.RegisterEvent("ITEM_UNLOCKED", markBagLockDirty)
    ns.RegisterEvent("ITEM_LOCK_CHANGED", markBagLockDirty)
    local function markAllDirty() cache.allDirty = true end
    ns.RegisterEvent("BAG_CONTAINER_UPDATE", markAllDirty)
    ns.RegisterEvent("BAG_CLOSED", markAllDirty)
    ns.RegisterEvent("EQUIPMENT_SETS_CHANGED", function()
        cache.allDirty = true
        markApprovedDirty(false)
    end)
    ns.RegisterEvent("BAG_UPDATE_DELAYED", function() ID.Refresh(true) end)
    ns.RegisterEvent("PLAYER_EQUIPMENT_CHANGED", function()
        cache.allDirty = true
        if incompleteAt then incompleteAt, retryBatch, fresh, receipts = nil, nil, {}, {} end
        equipmentReady = protectEquipped()
        if not equipmentReady then ready = false end
        markApprovedDirty(false)
    end)
    for open, close in pairs(ns.BagContexts) do
        ns.RegisterEvent(open, function() context(open, true) end)
        ns.RegisterEvent(close, function() context(open, false) end)
    end
end)
