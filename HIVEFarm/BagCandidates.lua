local _, ns = ...
local BA, ID = ns.BagActions, ns.LootIdentity
local merchant, candidates = BA.Merchant, BA.Candidates
local itemKey = ns.Tracker.LootKey
-- ---------------------------------------------------------------------------
-- #1 Smart Session Vendor Sell (strict rules + 12-slot buyback safety net
--    + per-char pendingVendor persistence for farmed loot after session ends)
-- ---------------------------------------------------------------------------
function candidates.getPendingVendor(create, owner)
    if not ns.db then return nil end
    if type(ns.db.pendingVendor) ~= "table" then
        if not create then return nil end
        ns.db.pendingVendor = {}
    end
    local ck = owner or ns.CharKey()
    local tbl = ns.db.pendingVendor[ck]
    if type(tbl) ~= "table" then
        if not create then return nil end
        tbl = {}
        ns.db.pendingVendor[ck] = tbl
    end
    return tbl
end

function candidates.wornSword(guid, id)
    if not ns.Tracker.IsCombineInput(id) then return end
    local unknown
    for slot = 16, 17 do
        local worn = ID.GUID(nil, slot)
        if worn == guid then return slot end
        -- A bag event can precede PLAYER_EQUIPMENT_CHANGED. Only false
        -- means an empty slot. A nil GUID leaves the move unresolved.
        if worn == nil then unknown = true end
    end
    return nil, unknown
end

-- Saved receipts are vetoes only. Re-read the exact GUID and variant
-- before pricing. A missing or moving piece must wait for reconciliation.
function candidates.swordLinks(pieces)
    local links, rows = {}, ID.BagRows()
    if ID.IsSnapshotFresh() then
        for guid, id in pairs(pieces) do
            local row = rows[guid]
            if row then
                if row.id ~= id or row.count ~= 1 or row.locked or not row.readable then return end
                links[guid] = row.link
            end
        end
        return links
    end

    -- Ready has no active bag ledger. A click can also beat a bag event.
    -- Check every copy before using any price, including duplicate GUIDs.
    local active = ns.Tracker.HasSessionContext()
    for bag = 0, ID.LastBag do
        local slots = ID.BagSize(bag)
        if not slots then return end
        local empty = 0
        for slot = 1, slots do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if ns.IsSecret(info) then return end
            if not info then
                empty = empty + 1
            elseif not ns.PlainNum(info.itemID) or ns.Tracker.IsCombineInput(info.itemID) then
                if not ID.Readable(info) then return end
                local guid = ID.GUID(bag, slot)
                if not guid then return end
                if pieces[guid] then
                    local row = rows[guid]
                    if links[guid] or info.itemID ~= pieces[guid] or info.stackCount ~= 1 or info.isLocked
                        or not ns.PlainStr(info.hyperlink) then return end
                    if active and (not row or row.bag ~= bag or row.slot ~= slot or row.link ~= info.hyperlink) then return end
                    links[guid] = info.hyperlink
                end
            end
        end
        if slots > 0 then
            local free = C_Container.GetContainerNumFreeSlots(bag)
            if not ns.PlainNum(free) or free ~= empty then return end
        end
    end
    return links
end

local function swordMayRemain(guid, id)
    local slot, unknown = candidates.wornSword(guid, id)
    if slot or unknown or not ID.EquipmentReady(id) then return true end
    if ID.IsSnapshotFresh() then return false end
    -- Ready has no session snapshot to distinguish a gap from a removal.
    local ok, links = pcall(candidates.swordLinks, { [guid] = id })
    return not ok or not links or links[guid] ~= nil
end

-- Pending sales belong to individual item GUIDs, never to a future copy of the same item.
function BA.PrunePendingVendor()
    local pv = candidates.getPendingVendor(false)
    if not pv or not next(pv) or ID.CursorBusy() then return end
    local fresh = ID.IsSnapshotFresh()
    local bagRows = fresh and ID.BagRows() or nil
    local removedSword
    for guid, entry in pairs(pv) do
        if type(entry) ~= "table" or not entry.key or entry.guid ~= guid then
            pv[guid] = nil -- Legacy slot/count entries have no proof of ownership.
        else
            local row = bagRows and bagRows[guid]
            if not (row and ID.IsRowFresh(row) and row.count == entry.stackCount)
                and not ID.SameStack(guid, entry.stackCount) then
                -- A missing GUID in a partial scan cannot authorize a sale
                -- or prove that its partner is now safe to sell.
                if ns.Tracker.IsCombineInput(entry.id) and swordMayRemain(guid, entry.id) then
                    entry.pairOnly = true
                else
                    if ns.Tracker.IsCombineInput(entry.id) then removedSword = true end
                    pv[guid] = nil
                end
            end
        end
    end
    return removedSword
end

local function liveSellPrice(bag, slot, basePrice, gear)
    if gear == false or not C_Container or type(C_Container.GetContainerItemDurability) ~= "function" then
        return basePrice
    end
    local ok, dur, maxDur = pcall(C_Container.GetContainerItemDurability, bag, slot)
    if not ok or not ns.PlainNum(dur) or not ns.PlainNum(maxDur) or maxDur <= 0 or dur >= maxDur then
        return basePrice
    end
    if not C_TooltipInfo or type(C_TooltipInfo.GetBagItem) ~= "function" then
        return basePrice
    end
    local okT, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
    if not okT or ns.IsSecret(data) or type(data) ~= "table"
        or ns.IsSecret(data.lines) or type(data.lines) ~= "table" then
        return basePrice
    end
    local sellType = (_G.Enum and _G.Enum.TooltipDataLineType and _G.Enum.TooltipDataLineType.SellPrice) or 11
    for i = 1, #data.lines do
        local line = data.lines[i]
        if not ns.IsSecret(line) and type(line) == "table"
            and ns.PlainNum(line.type) and line.type == sellType
            and ns.PlainNum(line.price) and line.price >= 0 then
            return line.price
        end
    end
    return basePrice
end
candidates.liveSellPrice = liveSellPrice

function candidates.isRuleProtected(id, key)
    local p = ns.db and ns.db.prices
    if not p then return false end
    local ov, rl = p.vendorOverrides, p.itemRules
    if (type(ov) ~= "table" or not next(ov)) and (type(rl) ~= "table" or not next(rl)) then
        return false
    end
    local r = ns.Prices and ns.Prices.GetItemRule and ns.Prices.GetItemRule(id, key)
    if not r then return false end
    return r.mode == "market" or r.mode == "custom" or (r.mode == "vendor" and not r.sell)
end

-- Match the decision to the current price, not to the valuation when the item
-- dropped. A fresh quote can move either way while the player is farming.
local function holdForValue(link, id, meta, bound, record, entry, refreshedQuotes)
    local gear = meta.classID == 2 or meta.classID == 4
    local qKey = link or id
    local doRefresh = not refreshedQuotes or not refreshedQuotes[qKey]
    if refreshedQuotes and doRefresh then refreshedQuotes[qKey] = true end
    local q = ns.Prices.GetQuote(link, id, doRefresh, refreshedQuotes)
    local live = q and q.meta
    if not live or not live.saleDataReady or live.sellPrice ~= meta.sellPrice then return "waiting" end
    if q.priceRule == "market" or q.priceRule == "custom" or q.priceRule == "vendor" then return "protected" end
    ns.Prices.RememberQuotes(record, q)
    -- The row hands its evidence to every receipt, so it needs the latest.
    if entry then entry.hadQuote = record.hadQuote or entry.hadQuote end
    local reviewPrice
    if not bound then
        local old = q.stale or q.marketStale
        -- An old scan that already lost to the vendor settles recipes, materials
        -- and the like. Gear prices swing too much, and a higher old price still protects.
        if old and (gear or q.missingAuction or q.saleValue > meta.sellPrice or record.hadQuote == "high"
            or ns.Prices.OtherSourceHigher(link, id, meta.sellPrice, refreshedQuotes)) then return "unknown" end
        if q.saleValue > meta.sellPrice then return "better" end
        -- A current quote below the vendor threshold counts for all tradeable
        -- classes. An outage must never downgrade a prior quote into a sale.
        if not q.hasQuote and not old then
            if record.hadQuote then return "unknown" end
            -- Missing listings need consent for this visit. A material
            -- estimate can still rule out a green item before it is shown.
            local common = meta.quality == 1 and (meta.classID == 0 or meta.classID == 15)
            local equipment = gear and (meta.quality == 1 or meta.quality == 2)
            if not (common or equipment) or not entry or not merchant.open then return "unknown" end
            reviewPrice = true
        end
    end
    if gear and (meta.quality == 2 or meta.quality == 3) and ns.Disenchant.IsEnchanter() then
        local value, status = q.deValue, q.deStatus
        if bound and ns.Prices.IsVendorOverride(id, ns.Tracker.ItemKey(link, id)) then
            -- A rule for proven loot cannot bypass price checks in manual review.
            local estimate, _, state = ns.Prices.GetDisenchantValue(link, id, meta, refreshedQuotes)
            value, status = estimate, state
            if value then record.hadDE = true end
        end
        if status or (not value and record.hadDE) then return "unknown" end
        if ns.Prices.MeetsMinProfit(value, meta.sellPrice) then
            return reviewPrice and "noComparison" or "better"
        end
    end
    if reviewPrice then return "unlisted" end
end

candidates.waitingItems = {}

-- 0.9.7 saved only a name on completed runs. The separate instance visit
-- must identify this character and realm unambiguously at the time of loot.
local function sameCharacter(run, owner, name, at)
    if run.owner then return run.owner == owner end
    if run.char ~= name or not ns.PlainNum(run.instanceID) or run.instanceID <= 0 then return false end
    local found, prefix = nil, name .. "-"
    for who, visit in pairs(ns.db.activeInstances) do
        local named = who == owner and ns.legacyCharacter or who
        if named:sub(1, #prefix) == prefix and visit.instanceID == run.instanceID
            and ns.PlainNum(visit.enteredAt) and visit.enteredAt <= at
            and ns.PlainNum(visit.exitedAt) and visit.exitedAt >= at then
            if found then return false end
            found = who
        end
    end
    return found == owner
end

local function matchesRun(entry, key)
    if not entry or not entry.zoneCounts or not ns.PlainNum(entry.lastAt)
        or not ns.PlainNum(ns.db.session.startedAt) or entry.lastAt < ns.db.session.startedAt then return false end
    local owner, name = ns.CharKey()
    local active = ns.db.run
    if active and active.owner == owner and active.items and active.items[key] then return true end
    for _, run in ipairs(ns.db.runHistory) do
        if run.key and entry.zoneCounts["inst:" .. run.key] and ns.PlainNum(run.at) and ns.PlainNum(run.duration)
            and entry.lastAt <= run.at and entry.lastAt >= run.at - run.duration
            and sameCharacter(run, owner, name, entry.lastAt) then return true end
    end
    return false
end

local function reviewable(info, meta, entry, key, guid)
    if not merchant.open or meta.bindType ~= 1 or info.isBound ~= true or info.stackCount ~= 1
        or (meta.classID ~= 2 and meta.classID ~= 4) or (meta.quality ~= 2 and meta.quality ~= 3) then return false end
    local candidate, recoveredRun = ID.CanReview(guid, key, info.itemID)
    return candidate and (recoveredRun or matchesRun(entry, key))
end

function candidates.checkSlot(bag, slot, info, session, saved, used, copies, refreshedQuotes, combineHold, combineWaiting, pairHold, knownGuid, knownKey)
    local link, id = info.hyperlink, info.itemID
    local key = knownKey or itemKey(link, id)
    local entry = session.items and session.items[key]
    if entry then copies[key] = (copies[key] or 0) + info.stackCount end
    -- Only grey items are relevant if this character has no matching receipt.
    local nonGray = ns.PlainNum(info.quality) and info.quality > 0
    if not entry and not saved and nonGray then return end
    local guid = knownGuid or ID.GUID(bag, slot)
    local pending = guid and saved and saved[guid]
    if pending and pending.pairOnly then return nil, "protected" end
    if not entry and not pending and nonGray then return end
    local meta = ns.Prices.GetItemMeta(link, id, refreshedQuotes)
    if not meta or not meta.saleDataReady then
        if merchant.open then candidates.waitingItems[id] = true end
        if entry or pending or (ns.PlainNum(info.quality) and info.quality == 0) then return nil, "waiting" end
        return
    end
    local gray = meta.quality == 0
    if not gray and not entry and not pending then return end
    if not guid or info.isLocked then return nil, "waiting" end
    if not ns.BootyBay.Allows(bag, slot) then return nil, "protected" end
    local count = BA.stackOf(info)
    local owned = entry and ID.Record(guid, key, count)
    if pending and (pending.key ~= ns.Tracker.ItemKey(link, id) or pending.guid ~= guid or pending.id ~= id
        or pending.stackCount ~= count or not ID.EquipmentReady(id)) then pending = nil end
    local manualReview = not gray and not owned and not pending and "bound" or nil
    if manualReview and not reviewable(info, meta, entry, key, guid) then return nil, "unmatched" end
    local combineResult = (owned or pending) and ns.Tracker.IsCombineResult and ns.Tracker.IsCombineResult(id)
    if meta.sellPrice <= 0 or (meta.quality >= 4 and not combineResult) or meta.bindType == 4 or meta.classID == 12
        or (meta.bindType == 2 and info.isBound) or info.hasLoot or info.hasNoValue or ID.QuestProtected(bag, slot) then
        return nil, "protected"
    end
    local bound = meta.bindType == 1 or info.isBound == true
    local gear = meta.classID == 2 or meta.classID == 4
    local bopRecipe = meta.classID == 9 and meta.bindType == 1 and info.isBound == true
    if gear and ID.GearProtected(bag, slot, link, manualReview) then return nil, "protected" end
    if gray and candidates.isRuleProtected(id, key) then return nil, "protected" end
    if not gray then
        if session.skipDE and session.skipDE[key] then return nil, "protected" end
        if (owned or manualReview) and (entry.pendingQualityCheck or count > ID.LootedCount(entry) - (used[key] or 0)) then
            return nil, "waiting"
        end
        -- The previous session stored the canonical variant on this exact GUID.
        local manual = ns.Prices.IsVendorOverride(id, pending and pending.key or key)
        if not manual or manualReview then
            if bound and not gear and not bopRecipe then return nil, "protected" end
            if pending and pending.manual then return nil, "protected" end
            if pairHold and pairHold[guid] then return nil, "protected" end
            if not pending and owned then
                if combineWaiting and combineWaiting[id] and combineWaiting[id] > 0 then
                    combineWaiting[id] = combineWaiting[id] - count
                    return nil, "waiting"
                end
                if combineHold and combineHold[id] and combineHold[id] > 0 then
                    combineHold[id] = combineHold[id] - count
                    return nil, "better"
                end
            end
            local reason = holdForValue(link, id, meta, bound, pending or owned or entry, owned and entry, refreshedQuotes)
            -- The owner's last comparison may be newer than the shared
            -- session price. A review pick applies to this visit only.
            if owned and not pending then owned.vendorOffer = reason == nil end
            if reason == "unlisted" then
                if gear and ID.GearProtected(bag, slot, link, true) then return nil, "protected" end
                manualReview = "price"
            elseif reason then return nil, reason end
        end
        if owned then used[key] = (used[key] or 0) + count end
    end
    local unitPrice = gear and liveSellPrice(bag, slot, meta.sellPrice, true) or meta.sellPrice
    if not unitPrice or unitPrice <= 0 then return nil, "protected" end
    return {
        guid = guid, bag = bag, slot = slot, key = key, link = link, id = id,
        name = meta.name or ("Item #" .. tostring(id)), quality = meta.quality, icon = meta.icon or 134400,
        stackCount = count, unitPrice = unitPrice, totalValue = unitPrice * count,
        isGray = gray, isBoP = bound, fromSession = owned and true or false, fromPending = pending ~= nil,
        manualReview = manualReview, gear = gear, bopRecipe = bopRecipe,
    }
end

-- The character pressing New cannot see the other characters' bags.
-- Carry only exact receipts still present at logout. They are never a
-- sale by themselves: the owner must pass the usual live checks again.
local function carryOffer(s, owner, guid, row)
    local entry = type(row) == "table" and s.items[row.key]
    local combineResult = entry and ns.Tracker.IsCombineResult and ns.Tracker.IsCombineResult(entry.id)
    if not entry or entry.pendingQualityCheck or (s.skipDE and s.skipDE[row.key])
        or not ns.PlainNum(entry.quality) or entry.quality <= 0 or (entry.quality >= 4 and not combineResult)
        or (entry.vendorPrice or 0) <= 0 or not ns.PlainNum(row.count)
        or row.count <= 0 or row.count > ID.LootedCount(entry) then return end
    local variant = ns.Tracker.ItemKey(entry.link, entry.id)
    if not variant or variant ~= (entry.variantKey or row.key) then return end
    local rule = ns.Prices.GetItemRule(entry.id, variant)
    if rule and (rule.mode == "market" or rule.mode == "custom" or (rule.mode == "vendor" and not rule.sell)) then return end
    local manual = ns.Prices.IsVendorOverride(entry.id, variant)
    -- Either a live offer or an updated vendor valuation can preserve
    -- the receipt. Only the owner's own price check can release it for sale.
    local eligible = ns.Prices.PrefersVendor(entry.source, entry.stale,
        entry.stale and ns.Prices.GetItemMeta(entry.link, entry.id))
    if entry.forcedVendor then eligible = entry.autoVendor end
    if not manual and not row.vendorOffer and not eligible then return end
    candidates.getPendingVendor(true, owner)[guid] = {
        guid = guid, key = variant, id = entry.id, stackCount = row.count, manual = manual,
        hadQuote = entry.hadQuote or row.hadQuote, hadDE = row.hadDE or entry.hadDE,
    }
end

-- A sword may be worth disenchanting on its own. Preserve its identity
-- for the pair comparison only. Never promote it to a saved sale.
local function rememberSword(s, owner, guid, record)
    local entry = s.items[record.key]
    if not entry or not ns.Tracker.IsCombineInput(entry.id) or record.count ~= 1
        or ID.LootedCount(entry) < 1 or not ns.Tracker.HasGearVariant(entry.link) then return end
    local saved = candidates.getPendingVendor(true, owner)
    if not saved[guid] then
        saved[guid] = {
            guid = guid, key = ns.Tracker.ItemKey(entry.link, entry.id), id = entry.id,
            stackCount = 1, pairOnly = true, hadDE = record.hadDE or entry.hadDE,
        }
    end
end

local function persistOfflineOffers(s)
    if not s.carried or not s.lootGuids then return end
    local current = ns.CharKey()
    for owner, records in pairs(s.lootGuids) do
        local carried = owner ~= current and s.carried[owner]
        if type(carried) == "table" and type(records) == "table" and not (s.upgradeReview and s.upgradeReview[owner]) then
            for guid, row in pairs(records) do
                if carried[guid] and type(row) == "table" then
                    carryOffer(s, owner, guid, row)
                    rememberSword(s, owner, guid, row)
                end
            end
        end
    end
end

-- Called right before Tracker.ResetSession clears session.items so farmed vendor loot
-- (including dungeon BoP Blues) stays queued on the merchant Sell button after the session ends.
function BA.PersistSessionVendorLoot()
    persistOfflineOffers(ns.db.session)
    -- Reset may precede the delayed bag event for the final drop.
    local added = 0
    ID.WithBagScan(function()
        ns.Disenchant.Scan()
        local cands = BA.ScanMerchant(true)
        for i = 1, #cands do
            local c = cands[i]
            if c.fromSession and not c.isGray and not c.manualReview then
                local pv = candidates.getPendingVendor(true)
                local record = ID.Origin(c)
                pv[c.guid] = {
                    guid = c.guid, key = ns.Tracker.ItemKey(c.link, c.id), id = c.id, stackCount = c.stackCount,
                    manual = ns.Prices.IsVendorOverride(c.id, c.key),
                    hadQuote = record and record.hadQuote,
                    hadDE = record and record.hadDE,
                }
                added = added + c.stackCount
            end
        end
        local s, owner = ns.db.session, ns.CharKey()
        for guid, record in pairs(s.lootGuids and s.lootGuids[owner] or {}) do
            rememberSword(s, owner, guid, record)
        end
        for guid, record in pairs(s.combineEquipped and s.combineEquipped[owner] or {}) do
            rememberSword(s, owner, guid, record)
        end
        BA.PrunePendingVendor()
    end)
    return added
end
