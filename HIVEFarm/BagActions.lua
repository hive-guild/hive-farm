-- BagActions.lua: Smart session vendor-sell button on MerchantFrame (12-slot buyback cap)
-- and priority-ordered context bag action (Drop Junk > Disenchant > Open Container) for WoW Forever 16001.
-- Load-time silent: creates zero frames and registers zero events until LOGIN_DATA / MERCHANT_SHOW.
local _, ns = ...

local ID = ns.LootIdentity
local BA = {}
ns.BagActions = BA

local MAX_SELL_BATCH = 12
local LOW_BAG_THRESHOLD = 2

local MERCHANT_ICON_FALLBACK = "Interface\\Icons\\INV_Misc_Coin_01"
local OPEN_ICON_FALLBACK = "Interface\\Icons\\INV_Box_01"
local JUNK_ICON_FALLBACK = "Interface\\Icons\\INV_Misc_Bag_08"
local COMBINE_ICON_FALLBACK = "Interface\\Icons\\INV_Sword_18"

local SWORD_CLASSES = {
    WARRIOR = true,
    PALADIN = true,
    HUNTER = true,
    ROGUE = true,
    MAGE = true,
    WARLOCK = true,
}

local COMBINE_THEME = {
    bg = { 0.165, 0.125, 0.047 },      -- warm obsidian gold tint
    bgAlpha = 0.56,
    hoverBg = { 0.220, 0.165, 0.063 },
    border = { 1.000, 0.812, 0.329 },  -- #ffcf54 (HIVE gold, hover only)
    borderAlpha = 0,
    hoverBorder = { 1.000, 0.863, 0.490 },
    hoverBorderAlpha = 0.78,
    accentBar = { 1.000, 0.812, 0.329 },
    blizzIcon = COMBINE_ICON_FALLBACK,
    icoCol = { 1.000, 0.812, 0.329 },
    textCol = { 0.933, 0.941, 0.953 }, -- #eef0f3
}

local OPEN_THEME = {
    bg = { 0.071, 0.129, 0.188 },      -- #122130 (skyBg, subtle flat tint without boxed border)
    bgAlpha = 0.50,
    hoverBg = { 0.102, 0.188, 0.278 }, -- #1a3047
    border = { 0.302, 0.639, 1.000 },  -- #4da3ff (sky, shown on hover only)
    borderAlpha = 0,
    hoverBorder = { 0.502, 0.761, 1.000 },
    hoverBorderAlpha = 0.72,
    accentBar = { 0.302, 0.639, 1.000 },
    icon = "open",
    blizzIcon = OPEN_ICON_FALLBACK,
    icoCol = { 0.520, 0.820, 1.000 },
    textCol = { 0.933, 0.941, 0.953 }, -- #eef0f3
}

local merchantOpen = false
local merchantBtn = nil
local merchantQueue = {}
local merchantTotal = 0
local merchantBatchCount = 0
local merchantBatchValue = 0
local lastMerchantSessionCtx = nil
local soldThisVisit, awaitingSale, saleClosed = 0, nil, false
local unlockQueued = false
local forReview, selected, reviewPanel = {}, {}

local cheapestJunk = nil
local scannedLowBags = false
local openQueue = {}
local openCount = 0
local combineCand = nil
local waitingCombineItems = {}
local lastHudSig = ""
local pendingOpen, pendingDrop
local opened = {}
local scanTooltip = nil

local function inCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown()
end

local itemKey = ns.Tracker.LootKey

local function byBagSlot(a, b)
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end

local function sortMerchantCands(a, b)
    if a.isGray ~= b.isGray then return a.isGray end
    -- Later batches push the earliest sales out of the 12 buyback slots.
    if a.totalValue ~= b.totalValue then return a.totalValue < b.totalValue end
    return byBagSlot(a, b)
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

local function isSafeGray(meta, classID)
    return meta ~= nil and meta.quality == 0 and meta.bindType ~= 4 and classID ~= nil and classID ~= 12
end

local function stackOf(info)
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

local function freeSlots()
    if ns.Tracker and ns.Tracker.GetFreeBagSlots then
        local n = ns.Tracker.GetFreeBagSlots()
        if ns.PlainNum(n) then return n end
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- #1 Smart Session Vendor Sell (strict rules + 12-slot buyback safety net
--    + per-char pendingVendor persistence for farmed loot after session ends)
-- ---------------------------------------------------------------------------
local function getPendingVendor(create, owner)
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

-- Pending sales belong to individual item GUIDs, never to a future copy of the same item.
function BA.PrunePendingVendor()
    local pv = getPendingVendor(false)
    if not pv or not next(pv) or ID.CursorBusy() then return end
    local fresh = ID.IsSnapshotFresh()
    local bagRows = fresh and ID.BagRows() or nil
    for guid, entry in pairs(pv) do
        if type(entry) ~= "table" or not entry.key or entry.guid ~= guid then
            pv[guid] = nil -- Legacy slot/count entries have no proof of ownership.
        else
            local row = bagRows and bagRows[guid]
            if not (row and ID.IsRowFresh(row) and row.count == entry.stackCount)
                and not ID.SameStack(guid, entry.stackCount) then
                pv[guid] = nil
            end
        end
    end
end

-- Match the decision to the current price, not to the valuation when the item
-- dropped. A fresh quote can move either way while the player is farming.
local function holdForValue(link, id, meta, bound, record, entry, refreshedQuotes)
    local gear = meta.classID == 2 or meta.classID == 4
    if bound and not gear then return "protected" end
    local qKey = link or id
    local doRefresh = not refreshedQuotes or not refreshedQuotes[qKey]
    if refreshedQuotes and doRefresh then refreshedQuotes[qKey] = true end
    local q = ns.Prices.GetQuote(link, id, doRefresh, refreshedQuotes)
    local live = q and q.meta
    if not live or not live.saleDataReady or live.sellPrice ~= meta.sellPrice then return "waiting" end
    ns.Prices.RememberQuotes(record, q)
    local reviewPrice
    if not bound then
        if q.stale then return "unknown" end
        if q.saleValue > meta.sellPrice then return "better" end
        -- A current quote below the vendor threshold counts for all tradeable
        -- classes. An outage must never downgrade a prior quote into a sale.
        if not q.hasQuote then
            if record.hadQuote then return "unknown" end
            -- Missing listings need consent for this visit. A material
            -- estimate can still rule out a green item before it is shown.
            local common = meta.quality == 1 and (meta.classID == 0 or meta.classID == 15)
            local equipment = gear and (meta.quality == 1 or meta.quality == 2)
            if not (common or equipment) or not entry or not merchantOpen then return "unknown" end
            reviewPrice = true
        end
    end
    if gear and meta.quality >= 2 and ns.Disenchant.IsEnchanter() then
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

local waitingItems = {}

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
    if not merchantOpen or meta.bindType ~= 1 or info.isBound ~= true or info.stackCount ~= 1
        or (meta.classID ~= 2 and meta.classID ~= 4) or (meta.quality ~= 2 and meta.quality ~= 3) then return false end
    local candidate, recoveredRun = ID.CanReview(guid, key, info.itemID)
    return candidate and (recoveredRun or matchesRun(entry, key))
end

local function checkSlot(bag, slot, info, session, saved, used, copies, refreshedQuotes, combineHold, combineWaiting)
    local link, id = info.hyperlink, info.itemID
    local key = itemKey(link, id)
    local entry = session.items and session.items[key]
    if entry then copies[key] = (copies[key] or 0) + info.stackCount end
    -- Only grey items are relevant if this character has no matching receipt.
    local nonGray = ns.PlainNum(info.quality) and info.quality > 0
    if not entry and not saved and nonGray then return end
    local guid = ID.GUID(bag, slot)
    local pending = guid and saved and saved[guid]
    if not entry and not pending and nonGray then return end
    local meta = ns.Prices.GetItemMeta(link, id)
    if not meta or not meta.saleDataReady then
        if merchantOpen then waitingItems[id] = true end
        if entry or pending or (ns.PlainNum(info.quality) and info.quality == 0) then return nil, "waiting" end
        return
    end
    local gray = meta.quality == 0
    if not gray and not entry and not pending then return end
    if not guid or info.isLocked then return nil, "waiting" end
    local count = stackOf(info)
    local owned = entry and ID.Record(guid, key, count)
    if pending and (pending.key ~= ns.Tracker.ItemKey(link, id) or pending.guid ~= guid or pending.id ~= id
        or pending.stackCount ~= count or not ID.EquipmentReady(id)) then pending = nil end
    local manualReview = not gray and not owned and not pending and "bound" or nil
    if manualReview and not reviewable(info, meta, entry, key, guid) then return nil, "unmatched" end
    if meta.sellPrice <= 0 or meta.quality >= 4 or meta.bindType == 4 or meta.classID == 12
        or (meta.bindType == 2 and info.isBound) or info.hasLoot or info.hasNoValue or ID.QuestProtected(bag, slot) then
        return nil, "protected"
    end
    local bound = meta.bindType == 1 or info.isBound == true
    local gear = meta.classID == 2 or meta.classID == 4
    if gear and ID.GearProtected(bag, slot, link, manualReview) then return nil, "protected" end
    if not gray then
        if session.skipDE and session.skipDE[key] then return nil, "protected" end
        if (owned or manualReview) and (entry.pendingQualityCheck or count > ID.LootedCount(entry) - (used[key] or 0)) then
            return nil, "waiting"
        end
        -- The previous session stored the canonical variant on this exact GUID.
        local manual = ns.Prices.IsVendorOverride(id, pending and pending.key or key)
        if not manual or manualReview then
            if pending and pending.manual then return nil, "protected" end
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
    return {
        guid = guid, bag = bag, slot = slot, key = key, link = link, id = id,
        name = meta.name or ("Item #" .. tostring(id)), quality = meta.quality, icon = meta.icon or 134400,
        stackCount = count, unitPrice = meta.sellPrice, totalValue = meta.sellPrice * count,
        isGray = gray, isBoP = bound, fromSession = owned and true or false, fromPending = pending ~= nil,
        manualReview = manualReview, gear = gear,
    }
end

local held = {}
local function sameOffer(a, b)
    return a and b and a.guid == b.guid and a.link == b.link and a.key == b.key
        and a.totalValue == b.totalValue and a.stackCount == b.stackCount
        and a.bag == b.bag and a.slot == b.slot and a.manualReview == b.manualReview
        and a.isBoP == b.isBoP
end

function BA.ScanMerchant(ignoreCombineHold)
    local cands, used, copies, possible = {}, {}, {}, {}
    local totalVal, batchVal = 0, 0
    held, waitingItems, forReview = {}, {}, {}
    local session = ns.db and ns.db.session
    local saved = getPendingVendor(false)
    if saved and not next(saved) then saved = nil end
    if C_Container and session then
        local combineHold, combineWaiting = nil, nil
        if not ignoreCombineHold then
            combineHold, combineWaiting = BA.GetCombineHold(true)
        end
        local refreshedQuotes = {}
        for bag = 0, ID.LastBag do
            local ok, slots = pcall(C_Container.GetContainerNumSlots, bag)
            if ok and ns.PlainNum(slots) then
                for slot = 1, slots do
                    local got, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                    if got and ID.Readable(info) then
                        local candidate, reason = checkSlot(bag, slot, info, session, saved, used, copies, refreshedQuotes, combineHold, combineWaiting)
                        if candidate and candidate.manualReview then
                            possible[#possible + 1] = candidate
                        elseif candidate then
                            cands[#cands + 1] = candidate
                            totalVal = totalVal + candidate.totalValue
                        elseif reason then
                            held[reason] = (held[reason] or 0) + 1
                        end
                    elseif not got or ns.IsSecret(info) or info then
                        held.waiting = (held.waiting or 0) + 1
                    end
                end
            else
                held.waiting = (held.waiting or 0) + 1
            end
        end
    end

    -- Check quantities after seeing every bag. Never guess which identical
    -- copy is the player's own if there are more than were looted.
    local validPicks = {}
    for _, c in ipairs(possible) do
        local pick = selected[c.guid]
        if c.manualReview == "bound" and copies[c.key] > ID.ReviewLimit(session.items[c.key]) then
            held.unmatched = (held.unmatched or 0) + 1
        elseif pick and pick.session == session and sameOffer(pick.item, c) then
            validPicks[c.guid] = pick
            cands[#cands + 1] = c
            totalVal = totalVal + c.totalValue
        else
            forReview[#forReview + 1] = c
        end
    end
    selected = validPicks

    if #cands > 1 then
        table.sort(cands, sortMerchantCands)
    end

    local batchCount = math.min(#cands, MAX_SELL_BATCH)
    for i = 1, batchCount do
        batchVal = batchVal + cands[i].totalValue
    end

    merchantQueue = cands
    merchantTotal = totalVal
    merchantBatchCount = batchCount
    merchantBatchValue = batchVal
    return cands, totalVal, batchCount, batchVal
end

-- The character pressing New cannot see the other characters' bags.
-- Carry only exact receipts still present at logout. They are never a
-- sale by themselves: the owner must pass the usual live checks again.
local function carryOffer(s, owner, guid, row)
    local entry = type(row) == "table" and s.items[row.key]
    if not entry or entry.pendingQualityCheck or (s.skipDE and s.skipDE[row.key])
        or not ns.PlainNum(entry.quality) or entry.quality <= 0 or entry.quality >= 4
        or (entry.vendorPrice or 0) <= 0 or not ns.PlainNum(row.count)
        or row.count <= 0 or row.count > ID.LootedCount(entry) then return end
    local variant = ns.Tracker.ItemKey(entry.link, entry.id)
    if not variant or variant ~= (entry.variantKey or row.key) then return end
    local manual = ns.Prices.IsVendorOverride(entry.id, variant)
    -- Either a live offer or an updated vendor valuation can preserve
    -- the receipt. Only fresh prices on the owner can release it for sale.
    local eligible = entry.source == "VND" and not entry.stale
    if entry.forcedVendor then eligible = entry.autoVendor end
    if not manual and not row.vendorOffer and not eligible then return end
    getPendingVendor(true, owner)[guid] = {
        guid = guid, key = variant, id = entry.id, stackCount = row.count, manual = manual,
        hadQuote = row.hadQuote or entry.hadQuote, hadDE = row.hadDE or entry.hadDE,
    }
end

local function persistOfflineOffers(s)
    if not s.carried or not s.lootGuids then return end
    local current = ns.CharKey()
    for owner, records in pairs(s.lootGuids) do
        local carried = owner ~= current and s.carried[owner]
        if type(carried) == "table" and type(records) == "table" and not (s.upgradeReview and s.upgradeReview[owner]) then
            for guid, row in pairs(records) do
                if carried[guid] then carryOffer(s, owner, guid, row) end
            end
        end
    end
end

-- Called right before Tracker.ResetSession clears session.items so farmed vendor loot
-- (including dungeon BoP Blues) stays queued on the merchant Sell button after the session ends.
function BA.PersistSessionVendorLoot()
    persistOfflineOffers(ns.db.session)
    -- Reset may precede the delayed bag event for the final drop.
    ID.WithBagScan(ns.Disenchant.Scan)
    local cands = BA.ScanMerchant(true)
    local added = 0
    for i = 1, #cands do
        local c = cands[i]
        if c.fromSession and not c.isGray and not c.manualReview then
            local pv = getPendingVendor(true)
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
    BA.PrunePendingVendor()
    return added
end

function BA.GetMerchantQueue()
    return merchantQueue, merchantTotal, merchantBatchCount, merchantBatchValue
end

local function hasSessionContext()
    local s = ns.db and ns.db.session
    if type(s) ~= "table" then return false end
    if s.running == true or s.startedAt ~= nil then return true end
    return type(s.items) == "table" and next(s.items) ~= nil
end

local holdLabels = {
    { "better", "MERCHANT_BETTER" }, { "noComparison", "MERCHANT_NO_COMPARISON" },
    { "unknown", "MERCHANT_UNKNOWN" },
    { "protected", "MERCHANT_PROTECTED" }, { "unmatched", "MERCHANT_UNMATCHED" },
    { "waiting", "MERCHANT_WAITING" },
}

local function reviewText()
    local bound, price
    for _, item in ipairs(forReview) do
        if item.manualReview == "bound" then bound = true else price = true end
    end
    local L = ns.L
    if price and bound then return L.MERCHANT_REVIEW_MIX, L.MERCHANT_MIX_NOTE end
    if price then return L.MERCHANT_REVIEW_PRICE, L.MERCHANT_PRICE_NOTE end
    return L.MERCHANT_REVIEW, L.MERCHANT_REVIEW_NOTE
end

local function hasUnpricedGear()
    for i = 1, merchantBatchCount do
        local item = merchantQueue[i]
        if item.gear and item.manualReview == "price" then return true end
    end
end

function BA.ShowMerchantTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    if not tip or not owner or not L or not C then return end
    local chatIcon = (ns.Media and ns.Media.CHAT_ICON) or "Interface\\AddOns\\HIVEFarm\\Media\\Brand\\icon-64"
    local rightTag, rightCol
    if merchantBatchCount > 0 then
        if #merchantQueue > MAX_SELL_BATCH then
            rightTag = ("%d / %d"):format(merchantBatchCount, #merchantQueue)
            rightCol = C.amber
        else
            rightTag = ("%d×"):format(merchantBatchCount)
            rightCol = C.text2
        end
    end
    tip:SetOwner(owner, UI.TipAnchor(owner))
    tip:ClearLines()
    local reviewLabel, reviewNote = reviewText()
    UI.TipHeader(tip, owner._review and reviewLabel or L.MERCHANT_SELL_BTN, C.gold, rightTag, rightCol, chatIcon, false)
    if inCombat() then
        tip:AddLine(L.MERCHANT_SELL_TIP_COMBAT, C.amber[1], C.amber[2], C.amber[3], true)
    elseif awaitingSale then
        tip:AddLine(L.MERCHANT_PENDING, C.text2[1], C.text2[2], C.text2[3], true)
    elseif owner._review then
        tip:AddLine(reviewNote, C.amber[1], C.amber[2], C.amber[3], true)
        tip:AddLine(L.MERCHANT_REVIEW_HINT, C.text2[1], C.text2[2], C.text2[3], true)
    elseif merchantBatchCount > 0 then
        local rareBoPCount, chosen = 0, 0
        for i = 1, merchantBatchCount do
            local c = merchantQueue[i]
            if c.manualReview then chosen = chosen + 1 end
            local qr, qg, qb = UI.QualityTextColor(c.quality)
            local qty = (c.stackCount and c.stackCount > 1) and (" " .. c.stackCount .. "×") or ""
            local bopTag = (c.isBoP and (c.quality or 0) >= 2) and " |cff9ca6b8(BoP)|r" or ""
            if c.isBoP and c.quality == 3 then
                rareBoPCount = rareBoPCount + 1
            end
            local itemLeft = UI.TipIcon(c.icon or 134400, true) .. (c.name or "Item") .. qty .. bopTag
            UI.TipRow(tip, itemLeft, ns.FormatGold(c.totalValue, true), { qr, qg, qb }, UI.MoneyColor(c.totalValue, false))
        end
        if chosen > 0 then UI.TipRow(tip, L.MERCHANT_CHOSEN, tostring(chosen), C.amber, C.text) end
        if hasUnpricedGear() then tip:AddLine(L.MERCHANT_NO_AH_WARN, C.amber[1], C.amber[2], C.amber[3], true) end
        if rareBoPCount > 0 then
            UI.TipSpacer(tip)
            local warn = (rareBoPCount == 1) and L.MERCHANT_SELL_TIP_BOP_ONE
                or L.MERCHANT_SELL_TIP_BOP_FMT:format(rareBoPCount)
            tip:AddLine(warn, C.amber[1], C.amber[2], C.amber[3], true)
        end
        UI.TipSpacer(tip)
        UI.TipRow(
            tip,
            (L.TIP_MERCHANT_THIS_CLICK or "This click (%d)"):format(merchantBatchCount),
            "+" .. ns.FormatGold(merchantBatchValue, true),
            C.text,
            UI.MoneyColor(merchantBatchValue, true)
        )
        if #merchantQueue > MAX_SELL_BATCH then
            UI.TipRow(
                tip,
                L.TIP_MERCHANT_BUYBACK or "Buyback cap",
                (L.TIP_MERCHANT_MORE_READY or "%d more ready"):format(#merchantQueue - MAX_SELL_BATCH),
                C.amber,
                C.text2
            )
        end
        UI.TipSpacer(tip)
        UI.TipHint(tip, L.TIP_KEY_LCLICK or "Left-click", L.TIP_ACT_SELL_BATCH or "Sell this batch")
    elseif hasSessionContext() or soldThisVisit > 0 or next(held) then
        if not next(held) then tip:AddLine(L.MERCHANT_SELL_TIP_EMPTY, C.text2[1], C.text2[2], C.text2[3], true) end
    else
        tip:AddLine(L.MERCHANT_SELL_TIP_NO_SESSION, C.text2[1], C.text2[2], C.text2[3], true)
    end
    if soldThisVisit > 0 or next(held) then UI.TipSpacer(tip) end
    if soldThisVisit > 0 then
        UI.TipRow(tip, L.MERCHANT_COMPLETED, tostring(soldThisVisit), C.text2, C.okText)
    end
    if not awaitingSale then
        if #forReview > 0 then UI.TipRow(tip, reviewLabel, tostring(#forReview), C.text2, C.amber) end
        for i = 1, #holdLabels do
            local row = holdLabels[i]
            if held[row[1]] then UI.TipRow(tip, L[row[2]], tostring(held[row[1]]), C.text2, C.text) end
        end
        if held.unknown and hasSessionContext() then
            tip:AddLine(L.MERCHANT_TIP_MARK, C.text2[1], C.text2[2], C.text2[3], true)
        end
    end
    tip:Show()
end

local function paintMerchantBtn(btn, hover)
    local UI = ns.UI
    local C = UI.COLOR
    if btn._disabled then
        local isDone = btn._isDone
        local isCombatHold = btn._isCombatHold
        UI.SetColor(btn.bg, C.void, hover and 0.92 or (isDone and 0.88 or 0.86))
        UI.SetColor(btn.valueDiv, C.edge, 0.35)
        if isCombatHold then
            btn.border:SetColor(C.amber, 0.65)
        elseif isDone then
            btn.border:SetColor(C.ok, 0.58)
        else
            btn.border:SetColor(C.edge, hover and 0.82 or 0.58)
        end
        btn.label:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
        btn.count:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], isCombatHold and 0.75 or 1)
        if isDone then
            btn.value:SetTextColor(C.okText[1], C.okText[2], C.okText[3], 0.82)
            if btn.doneDot then btn.doneDot:Show() end
        else
            btn.value:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
            if btn.doneDot then btn.doneDot:Hide() end
        end
        btn.ico:SetAlpha(hover and 0.58 or (isDone and 0.50 or 0.42))
        if btn.ico.keyline then btn.ico.keyline:SetAlpha(0.45) end
    else
        UI.SetColor(btn.bg, hover and C.stone2 or C.night, hover and 0.98 or 0.96)
        UI.SetColor(btn.valueDiv, C.edge2, hover and 0.85 or 0.55)
        btn.border:SetColor(hover and C.gold or C.edge2, hover and 0.98 or 0.88)
        local tc = btn._unpriced and C.amber or (hover and C.white or C.text)
        btn.label:SetTextColor(tc[1], tc[2], tc[3], 1)
        local cc = btn._hasMore and C.amber or (hover and C.text or C.text2)
        btn.count:SetTextColor(cc[1], cc[2], cc[3], 1)
        local vc = btn._valCol or C.gold
        btn.value:SetTextColor(vc[1], vc[2], vc[3], 1)
        if btn.doneDot then btn.doneDot:Hide() end
        btn.ico:SetAlpha(1)
        if btn.ico.keyline then btn.ico.keyline:SetAlpha(0.9) end
    end
end

-- Built only when a player asks to inspect old boss loot or unpriced drops.
-- The switches grant no rights outside this merchant visit. Applying a list
-- only changes the preview. Selling still requires the regular hardware click.
local function reviewUnchanged(panel)
    if panel.session ~= ns.db.session or #panel.items ~= #forReview then return false end
    for i, old in ipairs(panel.items) do
        if not sameOffer(old, forReview[i]) then return false end
    end
    return true
end

local function showReview()
    if inCombat() or not merchantOpen or ID.Blocked(true) or awaitingSale or ID.CursorBusy() then return end
    BA.ScanMerchant()
    if merchantBatchCount > 0 or #forReview == 0 then BA.RefreshMerchantButton(); return end
    if not reviewPanel then
        local UI, C, L = ns.UI, ns.UI.COLOR, ns.L
        local p = CreateFrame("Frame", "HIVEFarmMerchantReview", merchantBtn)
        reviewPanel = p
        p:Hide()
        p:SetFrameStrata("DIALOG")
        p:SetSize(338, 396)
        p:SetPoint("TOPLEFT", merchantBtn, "BOTTOMLEFT", 0, -4)
        p:SetClampedToScreen(true)
        p:EnableMouse(true)
        UI.Slab(p, C.night, 1, C.edge2)
        UI.AddSheen(p, 26)
        local title = UI.Text(p, 15, C.text, "strong")
        title:SetPoint("TOPLEFT", p, "TOPLEFT", 14, -12)
        title:SetText(L.MERCHANT_PICKED_VALUE)
        local close = UI.IconButton(p, 24, "close", C.text2, C.white, function() p:Hide() end, true)
        close:SetPoint("TOPRIGHT", p, "TOPRIGHT", -8, -8)
        local total = UI.Text(p, 14, C.gold, "num")
        total:SetPoint("RIGHT", close, "LEFT", -10, 0)
        local note = UI.Text(p, 12, C.text2, "body")
        note:SetPoint("TOPLEFT", p, "TOPLEFT", 14, -37)
        note:SetWidth(310)
        note:SetJustifyH("LEFT")
        note:SetWordWrap(true)
        p.note = note
        local perPage = 8
        local revision = 0
        local label = UI.Text(p, 12, C.text2, "num")
        label:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 49, 18)
        label:SetWidth(46)
        label:SetJustifyH("CENTER")
        local function page(delta)
            if _G.GameTooltip then _G.GameTooltip:Hide() end
            local to = math.max(1, math.min(math.ceil(#p.items / perPage), p.page + delta))
            if to ~= p.page then revision = revision + 1 end
            p.page = to
            p:Refresh()
        end
        local once = UI.Text(p, 12, C.text3, "body")
        once:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 15, 18)
        once:SetText(L.MERCHANT_THIS_VISIT)
        p.prev = UI.IconButton(p, 26, "chevron-up", C.text2, C.white, function() page(-1) end)
        p.next = UI.IconButton(p, 26, "chevron-down", C.text2, C.white, function() page(1) end)
        p.prev:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 14, 12)
        p.next:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 104, 12)
        p:EnableMouseWheel(true)
        p:SetScript("OnMouseWheel", function(_, delta) page(delta > 0 and -1 or 1) end)
        p.apply = UI.Button(p, 176, 28, "", "emerald", function()
            if not p:IsShown() or inCombat() or not merchantOpen or ID.Blocked(true) or ID.CursorBusy() then return end
            BA.ScanMerchant()
            if merchantBatchCount > 0 or not reviewUnchanged(p) then p:Hide(); BA.RefreshMerchantButton(); return end
            for guid, c in pairs(p.picks) do
                selected[guid] = { item = c, session = p.session }
            end
            p:Hide()
            BA.RefreshMerchantButton()
        end)
        p.apply:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -14, 11)
        p.rows = {}
        for i = 1, perPage do
            local row = CreateFrame("Button", nil, p)
            p.rows[i] = row
            row:SetSize(314, 35)
            row:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -79 - (i - 1) * 37)
            row.bg = row:CreateTexture(nil, "BACKGROUND")
            row.bg:SetAllPoints(row)
            row.icon = UI.ItemIcon(row, 20)
            row.icon:SetPoint("LEFT", row, "LEFT", 5, 0)
            row.name = UI.Text(row, 12, C.text, "strong")
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
            row.name:SetSize(163, 32)
            row.name:SetWordWrap(true)
            row.name:SetJustifyH("LEFT")
            row.price = UI.Text(row, 12, C.gold, "num")
            row.price:SetPoint("RIGHT", row, "RIGHT", -49, 0)
            local function checked() return row.item and p.picks[row.item.guid] ~= nil end
            local pressed, version
            local function remember()
                pressed, version = row.item, revision
            end
            local function choose(on)
                local c = row.item
                local moved = version and (version ~= revision or pressed ~= c)
                pressed, version = nil, nil
                if moved or not c or not p:IsShown() or inCombat() then return end
                if not ID.Live(c) then p:Hide(); BA.RefreshMerchantButton(); return end
                p.picks[c.guid] = on and c or nil
                p:Refresh()
            end
            row.toggle = UI.Switch(row, checked, choose)
            row.toggle:SetPoint("RIGHT", row, "RIGHT", -5, 0)
            row.toggle:SetScript("OnMouseDown", remember)
            row:SetScript("OnMouseDown", remember)
            row:SetScript("OnClick", function() choose(not checked()) end)
            row:SetScript("OnEnter", function()
                local tip, c = _G.GameTooltip, row.item
                if not c or not tip or not ID.Live(c) then return end
                tip:SetOwner(row, UI.TipAnchor(row))
                tip:ClearLines()
                if tip.SetBagItem then tip:SetBagItem(c.bag, c.slot) else tip:SetHyperlink(c.link) end
                tip:Show()
            end)
            row:SetScript("OnLeave", function()
                if _G.GameTooltip and _G.GameTooltip:IsOwned(row) then _G.GameTooltip:Hide() end
            end)
        end
        function p:Refresh()
            local pages = math.ceil(#self.items / perPage)
            label:SetText(("%d / %d"):format(self.page, pages))
            label:SetShown(pages > 1)
            self.prev:SetShown(pages > 1)
            self.next:SetShown(pages > 1)
            once:SetShown(pages == 1)
            self.prev:SetSoftDisabled(self.page == 1)
            self.next:SetSoftDisabled(self.page >= pages)
            local count, value = 0, 0
            for _, c in pairs(self.picks) do count, value = count + 1, value + c.totalValue end
            total:SetText(ns.FormatGold(value, true))
            self.apply:SetSoftDisabled(count == 0)
            self.apply.label:SetText(L.MERCHANT_ADD:format(count))
            -- Balance pages so nine drops become five and four, keeping the
            -- controls fixed under the mouse when paging through a long list.
            local start = math.ceil((self.page - 1) * #self.items / pages)
            local last = math.ceil(self.page * #self.items / pages)
            self:SetHeight(132 + math.ceil(#self.items / pages) * 37)
            for i, row in ipairs(self.rows) do
                local c = start + i <= last and self.items[start + i] or nil
                row.item = c
                if c then
                    ns.Media.SetTex(row.icon, c.icon)
                    row.name:SetText(c.stackCount > 1 and (c.stackCount .. "× " .. c.name) or c.name)
                    row.name:SetTextColor(UI.QualityTextColor(c.quality))
                    row.price:SetText(ns.FormatGold(c.totalValue, true))
                    UI.SetColor(row.bg, self.picks[c.guid] and C.okBg or C.stone, 0.85)
                    row.toggle:Sync()
                end
                row:SetShown(c ~= nil)
            end
        end
        p:SetScript("OnHide", function()
            revision = revision + 1
            p.items, p.picks, p.session = nil, nil, nil
            for _, row in ipairs(p.rows) do
                row.item = nil
                if _G.GameTooltip and _G.GameTooltip:IsOwned(row) then _G.GameTooltip:Hide() end
            end
        end)
        table.insert(UISpecialFrames, "HIVEFarmMerchantReview")
    end
    if _G.GameTooltip then _G.GameTooltip:Hide() end
    reviewPanel.items, reviewPanel.picks, reviewPanel.page, reviewPanel.session = forReview, {}, 1, ns.db.session
    local _, note = reviewText()
    reviewPanel.note:SetText(note)
    reviewPanel:Refresh()
    reviewPanel:Show()
end
-- A merchant may close before the final bag notification arrives. Keep
-- listening for that click only, without carrying its counter or selections
-- into a subsequent visit.
local function closeMerchant()
    merchantOpen, saleClosed = false, true
    soldThisVisit, selected = 0, {}
    if merchantBtn then merchantBtn:Hide() end
end

local function ensureMerchantButton()
    if merchantBtn then return merchantBtn end
    local mf = _G.MerchantFrame
    if not mf or type(CreateFrame) ~= "function" then return nil end

    local UI = ns.UI
    local C = UI.COLOR
    local w, h = 338, 34
    local btn = CreateFrame("Button", "HIVEFarmMerchantSellBtn", mf)
    btn:SetSize(w, h)
    btn:SetPoint("BOTTOMLEFT", mf, "TOPLEFT", 0, 4)
    btn:SetPoint("BOTTOMRIGHT", mf, "TOPRIGHT", 0, 4)
    btn:SetFrameStrata("HIGH")
    if mf.GetFrameLevel and btn.SetFrameLevel then
        btn:SetFrameLevel((mf:GetFrameLevel() or 10) + 10)
    end
    if btn.SetClampedToScreen then btn:SetClampedToScreen(true) end
    btn:Hide()

    btn.keyline = UI.OuterKeyline(btn, 0.90)
    btn.bg = btn:CreateTexture(nil, "BACKGROUND")
    btn.bg:SetAllPoints(btn)
    btn.sheen = UI.AddSheen(btn, 18)

    btn.border = UI.Border(btn, C.edge2, 0.88)

    -- Left: single clean full-color WoW coin icon + action label (calm flat obsidian strip without heavy topbar chrome)
    btn.ico = UI.ItemIcon(btn, 18)
    btn.ico:SetPoint("LEFT", btn, "LEFT", 10, 0)
    ns.Media.SetTex(btn.ico, (ns.Media and ns.Media.ICON_MERCHANT) or MERCHANT_ICON_FALLBACK)
    btn.ico:SetVertexColor(1, 1, 1, 1)

    -- Right: single subtle divider + count tag + bold payout (flat obsidian surface, zero nested inner box)
    btn.value = UI.Text(btn, 13, C.gold, "num")
    btn.value:SetPoint("RIGHT", btn, "RIGHT", -10, 0)
    btn.value:SetJustifyH("RIGHT")

    btn.doneDot = btn:CreateTexture(nil, "ARTWORK")
    btn.doneDot:SetSize(5, 5)
    btn.doneDot:SetPoint("RIGHT", btn.value, "LEFT", -5, 0)
    UI.SetColor(btn.doneDot, C.ok, 1)
    btn.doneDot:Hide()

    btn.count = UI.Text(btn, 12, C.text2, "num")
    btn.count:SetPoint("RIGHT", btn.value, "LEFT", -7, 0)
    btn.count:SetJustifyH("RIGHT")

    btn.valueDiv = UI.VRule(btn, 16)
    btn.valueDiv:SetPoint("RIGHT", btn.count, "LEFT", -9, 0)

    btn.label = UI.Text(btn, 12, C.text, "strong")
    btn.label:SetPoint("LEFT", btn.ico, "RIGHT", 7, 0)
    btn.label:SetPoint("RIGHT", btn.valueDiv, "LEFT", -8, 0)
    btn.label:SetJustifyH("LEFT")
    btn.label:SetWordWrap(false)

    btn._width = w
    btn._disabled = false
    btn._hasMore = false
    btn._isDone = false
    btn._isCombatHold = false
    btn._valCol = C.gold

    function btn:SetOffer(labelText, countNum, valueText, hasMore, totalQueued, batchCopper)
        local lt = labelText or ""
        local n = tonumber(countNum) or 0
        local tot = tonumber(totalQueued) or n
        local ct = (hasMore and tot > n) and ("%d/%d"):format(n, tot) or ("%d×"):format(n)
        local vt = "+" .. (valueText or "0g")
        self._hasMore = hasMore and true or false
        self._isDone = false
        self._isCombatHold = false
        self._valCol = UI.MoneyColor(batchCopper or 0, true)
        self.label:SetText(lt)
        self.count:SetText(ct)
        self.count:Show()
        self.value:SetText(vt)
        ns.Media.SetFont(self.value, 13, "num")
        self.valueDiv:ClearAllPoints()
        self.valueDiv:SetPoint("RIGHT", self.count, "LEFT", -9, 0)
        paintMerchantBtn(self, false)
    end

    function btn:SetEmpty(labelText, statusText, isDone)
        local lt = labelText or ""
        local st = statusText or ""
        self._hasMore = false
        self._isDone = isDone and true or false
        self._valCol = C.gold
        self._isCombatHold = false
        self.label:SetText(lt)
        self.count:SetText("")
        self.count:Hide()
        self.value:SetText(st)
        ns.Media.SetFont(self.value, 12, "strong")
        self.valueDiv:ClearAllPoints()
        if self._isDone then
            self.valueDiv:SetPoint("RIGHT", self.doneDot, "LEFT", -8, 0)
        else
            self.valueDiv:SetPoint("RIGHT", self.value, "LEFT", -9, 0)
        end
        paintMerchantBtn(self, false)
    end

    function btn:SetSoftDisabled(dis, combatHold)
        self._disabled = dis and true or false
        self._isCombatHold = (dis and combatHold) and true or false
        paintMerchantBtn(self, false)
    end

    paintMerchantBtn(btn, false)
    btn:SetScript("OnEnter", function(self)
        paintMerchantBtn(self, true)
        BA.ShowMerchantTooltip(self)
    end)
    btn:SetScript("OnLeave", function(self)
        paintMerchantBtn(self, false)
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)
    btn:SetScript("OnMouseDown", function(self)
        self._pressedOffer, self._pressedCount = self._offer, self._offerCount
        self._pressedReview = self._review
    end)
    btn:SetScript("OnClick", function(self)
        local offer, count = self._pressedOffer, self._pressedCount
        self._pressedOffer, self._pressedCount = nil, nil
        local changed = self._pressedReview ~= nil and self._pressedReview ~= self._review
        self._pressedReview = nil
        if changed or self._disabled then return end
        if reviewPanel and reviewPanel:IsShown() then reviewPanel:Hide(); return end
        if self._review then showReview() else BA.SellBatch(offer, count) end
    end)
    btn:HookScript("OnHide", function(self)
        self._offer, self._offerCount, self._pressedOffer, self._pressedCount = nil, nil, nil, nil
        self._pressedReview, selected = nil, {}
        if reviewPanel then reviewPanel:Hide() end
        if _G.GameTooltip and _G.GameTooltip:IsOwned(self) then _G.GameTooltip:Hide() end
    end)

    if mf.HookScript then
        mf:HookScript("OnHide", closeMerchant)
    end

    merchantBtn = btn
    return btn
end

local function movedFromOffer(item)
    local loc = C_Item.GetItemLocation(item.guid)
    if not ns.Plain(loc) or not loc then return end
    if not loc:IsBagAndSlot() then return true end
    local bag, slot = loc:GetBagAndSlot()
    return ns.PlainNum(bag) and ns.PlainNum(slot) and (bag ~= item.bag or slot ~= item.slot)
end

-- An unrelated bag event can precede the server's first response. A
-- confirmed move or a lock and release of this stack retires that click.
local function saleRejected(item)
    local guid = ID.GUID(item.bag, item.slot)
    if not guid then
        local ok, moved = pcall(movedFromOffer, item)
        return ok and moved
    end
    if guid ~= item.guid then return true end
    local ok, info = pcall(C_Container.GetContainerItemInfo, item.bag, item.slot)
    if not ok or not ID.Readable(info) then return false end
    if info.itemID ~= item.id or info.stackCount ~= item.stackCount then return true end
    if info.isLocked then item.sawLock = true
    elseif item.sawLock then return true end
end

-- Only the cost comparison needs to see outstanding stack identities.
function BA.GetPendingSales()
    return awaitingSale
end

local function settleSales(recovery)
    if not awaitingSale then return end
    local changed
    for guid, item in pairs(awaitingSale) do
        if ID.Consumed(item, item.stackCount) then
            ID.Sold(guid)
            changed = ns.Tracker.ConfirmSale(item) or changed
            if not saleClosed then soldThisVisit = soldThisVisit + 1 end
            awaitingSale[guid] = nil
        elseif saleRejected(item) or (recovery and not item.sawLock) then
            awaitingSale[guid] = nil
        end
    end
    if not next(awaitingSale) then awaitingSale = nil end
    if changed then ns.Tracker.RefreshSales() end
end

function BA.RefreshMerchantButton()
    if not merchantOpen then
        lastMerchantSessionCtx = nil
        if merchantBtn then merchantBtn:Hide() end
        return false
    end
    settleSales(false)
    local _, _, batchCount, batchVal = BA.ScanMerchant()
    local btn = ensureMerchantButton()
    if not btn then return false end
    local L = ns.L
    btn._offer, btn._offerCount = merchantQueue, batchCount
    btn._unpriced = not awaitingSale and hasUnpricedGear()
    btn._review = batchCount == 0 and not awaitingSale and #forReview > 0
    if reviewPanel and reviewPanel:IsShown() and (not btn._review or inCombat() or not reviewUnchanged(reviewPanel)) then
        reviewPanel:Hide()
    end
    if _G.GameTooltip and _G.GameTooltip:IsOwned(btn) then BA.ShowMerchantTooltip(btn) end
    local hasSess = hasSessionContext()
    lastMerchantSessionCtx = hasSess
    if btn._review then
        btn:SetEmpty(reviewText(), L.MERCHANT_UNCERTAIN:format(#forReview), false)
        btn:SetSoftDisabled(inCombat(), true)
        btn:Show()
        return false
    end
    if batchCount <= 0 or awaitingSale then
        local kept = (held.better or 0) + (held.noComparison or 0) + (held.unknown or 0)
            + (held.protected or 0) + (held.unmatched or 0)
        local label = L.MERCHANT_SELL_BTN
        local status, done
        if awaitingSale or held.waiting then
            status = L.MERCHANT_CHECKING
            if soldThisVisit > 0 then label = L.MERCHANT_SOLD:format(soldThisVisit) end
        elseif soldThisVisit > 0 then
            status, done = L.MERCHANT_SOLD:format(soldThisVisit), true
            if kept > 0 then label = L.MERCHANT_KEPT:format(kept) end
        elseif kept > 0 then
            status = L.MERCHANT_KEPT:format(kept)
        else
            status = hasSess and L.MERCHANT_NO_SALE or L.MERCHANT_SELL_EMPTY_IDLE
        end
        btn:SetEmpty(label, status, done)
        btn:SetSoftDisabled(true, false)
        btn:Show()
        return false
    end
    btn:SetOffer(
        btn._unpriced and L.MERCHANT_NO_AH or (soldThisVisit > 0 and L.MERCHANT_NEXT or L.MERCHANT_SELL_BTN),
        batchCount,
        ns.FormatGold(batchVal, true),
        #merchantQueue > MAX_SELL_BATCH,
        #merchantQueue,
        batchVal
    )
    btn:SetSoftDisabled(inCombat(), true)
    btn:Show()
    return true
end

function BA.SellBatch(pressedOffer, pressedCount)
    if reviewPanel and reviewPanel:IsShown() then return 0, 0 end
    if inCombat() or not merchantOpen or awaitingSale then return 0, 0 end
    if not C_Container or type(C_Container.UseContainerItem) ~= "function" then
        return 0, 0
    end
    if ID.Blocked(true) or ID.CursorBusy() then return 0, 0 end
    local preview = pressedOffer or (merchantBtn and merchantBtn._offer) or merchantQueue
    local limit = pressedCount or (merchantBtn and merchantBtn._offerCount) or merchantBatchCount
    local cands = BA.ScanMerchant()
    if limit ~= merchantBatchCount then
        BA.RefreshMerchantButton()
        return 0, 0
    end
    for i = 1, limit do
        local before, now = preview[i], cands[i]
        if not sameOffer(before, now) then
            BA.RefreshMerchantButton()
            return 0, 0
        end
    end
    local sold, soldValue = 0, 0
    local submitted, changed
    for i = 1, limit do
        local c = cands[i]
        if not merchantOpen or inCombat() or ID.Blocked(true) or ID.CursorBusy() then break end
        local info = ID.Live(c)
        if not info or info.hasLoot or info.hasNoValue or ID.QuestProtected(c.bag, c.slot) then break end
        if c.manualReview == "bound" and info.isBound ~= true then break end
        if c.manualReview == "price" and info.isBound then break end
        if c.gear and (info.hyperlink ~= c.link or ID.GearProtected(c.bag, c.slot, info.hyperlink, c.manualReview)) then break end
        if c.fromSession or c.manualReview == "bound" then c.entry = ns.db.session.items[c.key] end
        if c.fromSession then
            c.origin = ID.Origin(c)
            if not c.origin then break end
        end
        local ok = pcall(C_Container.UseContainerItem, c.bag, c.slot)
        if ok and ID.Consumed(c, c.stackCount) then
            ID.Sold(c.guid)
            changed = ns.Tracker.ConfirmSale(c) or changed
            sold = sold + 1
            soldValue = soldValue + c.totalValue
        elseif ok then
            submitted = submitted or {}
            submitted[c.guid] = c
        end
    end
    BA.PrunePendingVendor()
    soldThisVisit = soldThisVisit + sold
    if submitted and merchantOpen then
        awaitingSale, saleClosed = submitted, false
        -- Release unanswered clicks once. A locked stack still belongs to
        -- the server request, even if the merchant has since closed. Its
        -- normal bag/unlock events settle it without a second sale.
        C_Timer.After(1.5, function()
            if awaitingSale == submitted then
                settleSales(true)
                if merchantOpen then BA.RefreshMerchantButton() end
            end
        end)
    end
    if ns.Tracker and ns.Tracker.RefreshBagSpace then
        ns.Tracker.RefreshBagSpace()
    end
    if changed then ns.Tracker.RefreshSales() end
    BA.RefreshMerchantButton()
    BA.ScanHudActions()
    return sold, soldValue
end

-- ---------------------------------------------------------------------------
-- #6 Context Bag Actions (Prio 1: Drop Junk > Prio 2: Disenchant > Prio 3: Open)
-- ---------------------------------------------------------------------------
local function considerJunkSlot(best, bag, slot, info, knownGuid, knownKey)
    if not info or not ID.Readable(info) or info.isLocked or info.hasLoot then return best end
    if ns.PlainNum(info.quality) and info.quality ~= 0 then return best end
    local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
    local meta = ns.Prices and ns.Prices.GetItemMeta and ns.Prices.GetItemMeta(link, info.itemID)
    if not isSafeGray(meta, meta and meta.classID) then return best end
    local guid = not ID.QuestProtected(bag, slot) and (knownGuid or ID.GUID(bag, slot))
    if not guid then return best end
    local count = stackOf(info)
    local unitPrice = meta.sellPrice or 0
    local totalVal = unitPrice * count
    if not best or totalVal < best.totalValue
        or (totalVal == best.totalValue and (bag < best.bag or (bag == best.bag and slot < best.slot))) then
        return {
            guid = guid, key = knownKey or itemKey(link, info.itemID),
            bag = bag,
            slot = slot,
            id = info.itemID,
            link = link,
            name = meta.name or ("Item #" .. tostring(info.itemID)),
            quality = 0,
            icon = resolveItemIcon(info, meta, nil, (ns.Media and ns.Media.ICON_JUNK) or JUNK_ICON_FALLBACK),
            stackCount = count,
            unitPrice = unitPrice,
            totalValue = totalVal,
        }
    end
    return best
end

function BA.ScanJunk()
    local best = nil
    if not C_Container or type(C_Container.GetContainerNumSlots) ~= "function"
        or type(C_Container.GetContainerItemInfo) ~= "function" then
        cheapestJunk = nil
        return nil
    end

    local maxBag = tonumber(NUM_BAG_SLOTS) or 4
    if ID.IsSnapshotFresh() and (ID.LastBag or 4) >= maxBag then
        for guid, row in pairs(ID.BagRows()) do
            if ID.IsRowFresh(row) and row.bag and row.bag <= maxBag then
                best = considerJunkSlot(best, row.bag, row.slot, row.info, guid, row.key)
            end
        end
    else
        for bag = 0, maxBag do
            local okN, numSlots = pcall(C_Container.GetContainerNumSlots, bag)
            if okN and ns.PlainNum(numSlots) and numSlots > 0 then
                for slot = 1, numSlots do
                    local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                    if okI and info then
                        best = considerJunkSlot(best, bag, slot, info)
                    end
                end
            end
        end
    end

    cheapestJunk = best
    return best
end

local function finishConsumption(pending, amount)
    if not pending or pending.session ~= ns.db.session then return end
    local now = ns.Now()
    if pending.closedAt and now - pending.closedAt > 10 then return end
    if pending.expires and not pending.credited and (pending.closedAt or now) > pending.expires then return end
    if pending.entry and pending.entry ~= pending.session.items[pending.item.key] then return end
    if not pending.success or ID.CursorBusy() or not ID.Consumed(pending.item, amount) then return pending end
    -- A pause after receiving the contents cannot make the empty shell valuable again.
    if pending.origin and (pending.credited or (pending.running and pending.session.running)
        or pending.session.autoPauseReason == "resting") then
        ns.Tracker.DecrementItem(pending.item.key, amount, pending.origin)
    end
end

function BA.DropJunk(cand)
    if inCombat() then return false, "combat" end
    if ID.Blocked() or ID.CursorBusy() then return false, "cursor" end
    if type(CursorHasItem) == "function" then
        local okC, has = pcall(CursorHasItem)
        if not okC or has then return false, "cursor" end
    end
    local target = cand or cheapestJunk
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
    if not ID.Live(target) or info.hasLoot or ID.QuestProtected(target.bag, target.slot) then
        BA.ScanHudActions()
        return false, "changed"
    end
    local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
    local meta = ns.Prices and ns.Prices.GetItemMeta and ns.Prices.GetItemMeta(link, info.itemID)
    if not isSafeGray(meta, meta and meta.classID) then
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
    local free = freeSlots()
    local freeTag = free and L.BAGS_LOW:format(free) or nil
    local jIco = (cheapestJunk and cheapestJunk.icon) or (ns.Media and ns.Media.ICON_JUNK) or JUNK_ICON_FALLBACK
    tip:SetOwner(owner, UI.TipAnchor(owner))
    tip:ClearLines()
    UI.TipHeader(tip, L.JUNK_TIP_TITLE, C.amber, freeTag, C.emberRim, jIco, true)
    if inCombat() then
        tip:AddLine(L.JUNK_TIP_COMBAT, C.amber[1], C.amber[2], C.amber[3], true)
    elseif cheapestJunk then
        local qr, qg, qb = UI.QualityTextColor(0)
        local qty = (cheapestJunk.stackCount and cheapestJunk.stackCount > 1) and (" " .. cheapestJunk.stackCount .. "×") or ""
        local val = cheapestJunk.totalValue or 0
        UI.TipRow(tip, UI.TipIcon(jIco, true) .. (cheapestJunk.name or "Item") .. qty, ns.FormatGold(val, true), { qr, qg, qb }, UI.MoneyColor(val, false))
        tip:AddLine(owner._confirmJunk and L.JUNK_TIP_ARMED or L.JUNK_TIP_CLICK, C.text2[1], C.text2[2], C.text2[3], true)
        UI.TipSpacer(tip)
        UI.TipHint(tip, L.TIP_KEY_LCLICK or "Left-click", owner._confirmJunk and L.TIP_ACT_DELETE_JUNK or L.TIP_ACT_CHECK_JUNK)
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
        or type(C_Container.GetContainerItemInfo) ~= "function" then
        if #openQueue > 0 or openCount ~= 0 then
            openQueue, openCount = {}, 0
        end
        return openQueue, 0
    end

    local skips = getSkipOpenMap() or {}
    local approvedMap, bagRows = ID.ApprovedRows()
    local candidates = {}
    for guid in pairs(approvedMap) do
        local row = bagRows[guid]
        local info = row and row.info
        if row and row.bag and info and not ns.IsSecret(info.hasLoot) and info.hasLoot == true then
            local key = row.key
            local sessEntry = key and sessionItems[key]
            -- A visible clam can return before the bags can match its contents.
            if sessEntry and not skips[key] and not ID.Loading(guid) and ID.Owns(guid, key, row.count) then
                candidates[#candidates + 1] = row
            end
        end
    end

    if #candidates == 0 then
        if #openQueue > 0 or openCount ~= 0 then
            openQueue, openCount = {}, 0
        end
        return openQueue, 0
    end

    if #candidates > 1 then
        table.sort(candidates, byBagSlot)
    end

    local q = {}
    local total = 0
    local usedPerKey = {}
    for i = 1, #candidates do
        local row = candidates[i]
        local bag, slot, guid = row.bag, row.slot, row.guid
        local info
        if ID.IsRowFresh(row) then
            info = row.info
        else
            local okI, liveInfo = pcall(C_Container.GetContainerItemInfo, bag, slot)
            if okI and ID.GUID(bag, slot) == guid then
                info = liveInfo
            end
        end
        if info and ID.Readable(info) and not info.isLocked and info.hasLoot == true then
            local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
            local key = (link == row.link and info.itemID == row.id) and row.key or itemKey(link, info.itemID)
            local sessEntry = key and sessionItems[key] or nil
            local allowed = ID.LootedCount(sessEntry)
            local used = usedPerKey[key] or 0
            local count = stackOf(info)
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
                    icon = resolveItemIcon(info, meta, sessEntry, (ns.Media and ns.Media.ICON_OPEN) or OPEN_ICON_FALLBACK),
                    stackCount = count,
                }
            end
        end
    end

    openQueue = q
    openCount = total
    return q, total
end

function BA.CanOpen(item, info)
    -- LOOT_OPENED identifies an item window but carries no item GUID.
    -- Keep the first click until that window arrives or its claim expires.
    if pendingOpen and ns.Now() - pendingOpen.at <= 3 then return false end
    return openQueue[1] and openQueue[1].guid == item.guid and not ID.Loading(item.guid) and info.hasLoot == true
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
    local nextItem = openQueue[1]
    if nextItem and nextItem.key then
        BA.SkipOpen(nextItem.key)
    end
end

function BA.ShowOpenTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    local cand = openQueue[1]
    if not tip or not owner or not L or not C then return end
    local rightTag = (openCount > 0) and ((openCount == 1 and (L.LOOT_COUNT_ONE or "1 item")) or (L.LOOT_COUNT_FMT or "%d items"):format(openCount)) or nil
    local openIco = (cand and cand.icon) or (ns.Media and ns.Media.ICON_OPEN) or OPEN_ICON_FALLBACK
    tip:SetOwner(owner, UI.TipAnchor(owner))
    tip:ClearLines()
    UI.TipHeader(tip, L.OPEN_TIP_TITLE, C.sky, rightTag, C.text2, openIco, true)
    if inCombat() then
        tip:AddLine(L.OPEN_TIP_COMBAT, C.amber[1], C.amber[2], C.amber[3], true)
    elseif cand then
        local qr, qg, qb = UI.QualityTextColor(cand.quality)
        local qty = (cand.stackCount and cand.stackCount > 1) and (" " .. cand.stackCount .. "×") or ""
        tip:AddLine(UI.TipIcon(openIco, true) .. (cand.name or "Item") .. qty, qr, qg, qb)
        if openCount > 1 then
            tip:AddLine(L.OPEN_TIP_COUNT:format(openCount), C.text2[1], C.text2[2], C.text2[3])
        end
        UI.TipSpacer(tip)
        UI.TipHint(tip, L.TIP_KEY_LCLICK or "Left-click", L.TIP_ACT_OPEN or "Open container")
        UI.TipHint(tip, L.TIP_KEY_RCLICK or "Right-click", L.TIP_ACT_SKIP or "Skip item")
    end
    tip:Show()
end

local function getEquipCooldownRem(equipSlot)
    if not ns.PlainNum(equipSlot) or type(GetInventoryItemCooldown) ~= "function" then return 0 end
    local ok, startTime, duration = pcall(GetInventoryItemCooldown, "player", equipSlot)
    if not ok or not ns.PlainNum(startTime) or not ns.PlainNum(duration) or startTime <= 0 or duration <= 0 then
        return 0
    end
    local now = type(GetTime) == "function" and GetTime() or nil
    if not ns.PlainNum(now) then return 0 end
    local rem = (startTime + duration) - now
    if rem <= 0.05 then return 0 end
    return math.ceil(rem)
end

local function hasInventoryItem(itemID)
    if not ns.PlainNum(itemID) then return false end
    if C_Container and type(C_Container.GetContainerItemInfo) == "function" then
        for bag = 0, ID.LastBag do
            local slots = ID.BagSize(bag)
            if not ns.PlainNum(slots) then return nil end
            for slot = 1, slots do
                local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if not okI or ns.IsSecret(info) then return nil end
                if info then
                    if not ID.Readable(info) then
                        local okID, cid = pcall(C_Container.GetContainerItemID, bag, slot)
                        if not okID or not ns.PlainNum(cid) or cid == itemID then return nil end
                    elseif info.itemID == itemID then
                        return true
                    end
                end
            end
        end
    end
    if type(GetInventoryItemID) == "function" then
        local firstSlot = tonumber(INVSLOT_FIRST_EQUIPPED) or 1
        local lastSlot = tonumber(INVSLOT_LAST_EQUIPPED) or 19
        for slot = firstSlot, lastSlot do
            local okE, eqID = pcall(GetInventoryItemID, "player", slot)
            if not okE or ns.IsSecret(eqID) then return nil end
            if eqID == itemID then return true end
        end
    end
    return false
end

local function equippedLink(slot)
    if type(GetInventoryItemLink) ~= "function" then return nil end
    local ok, link = pcall(GetInventoryItemLink, "player", slot)
    if ok and ns.PlainStr(link) then return link end
end

local function findEquippedItem(itemID, slots)
    if type(GetInventoryItemID) ~= "function" or type(slots) ~= "table" then return nil, nil end
    for i = 1, #slots do
        local slot = slots[i]
        local okE, eqID = pcall(GetInventoryItemID, "player", slot)
        if okE and eqID == itemID then
            local guid = ID.GUID(nil, slot)
            if guid and ID.IsCombineEquipped(guid) then
                local eqLink = equippedLink(slot)
                if eqLink and not ID.LinkEnhanced(eqLink) then
                    return slot, guid
                end
            end
        end
    end
    return nil, nil
end

local function findApprovedBagItem(itemID)
    if not ID.HasApproved() or not C_Container or type(C_Container.GetContainerItemInfo) ~= "function" then return nil end
    local approvedMap, bagRows = ID.ApprovedRows()
    local rows = {}
    for guid in pairs(approvedMap) do
        local row = bagRows[guid]
        if row and row.bag and row.id == itemID and row.count == 1 and not ID.Loading(guid)
            and ID.Owns(guid, row.key, 1) then
            rows[#rows + 1] = row
        end
    end
    if #rows == 0 then return nil end
    if #rows > 1 then table.sort(rows, byBagSlot) end
    for i = 1, #rows do
        local row = rows[i]
        local info
        if ID.IsRowFresh(row) then
            info = row.info
        else
            local okI, liveInfo = pcall(C_Container.GetContainerItemInfo, row.bag, row.slot)
            if okI and ID.GUID(row.bag, row.slot) == row.guid then info = liveInfo end
        end
        if info and ID.Readable(info) and not info.isLocked and not info.hasLoot
            and info.itemID == itemID and stackOf(info) == 1
            and not ID.QuestProtected(row.bag, row.slot)
            and not ID.GearProtected(row.bag, row.slot, info.hyperlink) then
            return {
                guid = row.guid,
                bag = row.bag,
                slot = row.slot,
                key = row.key,
                link = info.hyperlink,
                id = itemID,
                stackCount = 1,
            }
        end
    end
    return nil
end

-- Verify that every physical copy of a combine ingredient across bags and equipment
-- is an unmodified, session-approved copy (plus the one verified equipped slot for
-- recipe.useItemID when already equipped), so WoW can never consume worn, enchanted,
-- equipment-set or pre-existing gear alongside a fresh session drop.
local function allCopiesApproved(itemID, minNeeded, allowEquipSlot, allowEquipGuid)
    if not ns.PlainNum(itemID) or not C_Container or type(C_Container.GetContainerItemInfo) ~= "function" then
        return false
    end
    local clean = 0
    if type(GetInventoryItemID) == "function" then
        local firstSlot = tonumber(INVSLOT_FIRST_EQUIPPED) or 1
        local lastSlot = tonumber(INVSLOT_LAST_EQUIPPED) or 19
        for slot = firstSlot, lastSlot do
            local okE, eqID = pcall(GetInventoryItemID, "player", slot)
            if not okE or ns.IsSecret(eqID) then return false end
            if eqID == itemID then
                if allowEquipSlot and slot == allowEquipSlot and allowEquipGuid
                    and ID.GUID(nil, slot) == allowEquipGuid and ID.IsCombineEquipped(allowEquipGuid) then
                    local eqLink = equippedLink(slot)
                    if not eqLink or ID.LinkEnhanced(eqLink) then return false end
                    clean = clean + 1
                else
                    return false
                end
            end
        end
    end
    for bag = 0, ID.LastBag do
        local slots = ID.BagSize(bag)
        if not ns.PlainNum(slots) then return false end
        for slot = 1, slots do
            local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
            if not okI or ns.IsSecret(info) then return false end
            if info then
                if not ID.Readable(info) then
                    local okID, cid = pcall(C_Container.GetContainerItemID, bag, slot)
                    if not okID or not ns.PlainNum(cid) or cid == itemID then return false end
                elseif info.itemID == itemID then
                    local guid = ID.GUID(bag, slot)
                    local count = stackOf(info)
                    local key = itemKey(info.hyperlink, itemID)
                    if not guid or count ~= 1 or info.isLocked or info.hasLoot or ID.Loading(guid)
                        or not ID.Owns(guid, key, 1)
                        or ID.QuestProtected(bag, slot)
                        or ID.GearProtected(bag, slot, info.hyperlink) then
                        return false
                    end
                    clean = clean + 1
                end
            end
        end
    end
    return clean >= (minNeeded or 1)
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

local function evaluateCombine(allowPaused)
    local session = ns.db and ns.db.session
    local recipes = ns.Tracker and ns.Tracker.GetCombineRecipes and ns.Tracker.GetCombineRecipes()
    if type(session) ~= "table" or type(session.items) ~= "table" or not next(session.items) or not recipes then
        return nil, nil, nil
    end
    if not allowPaused and not ns.Tracker.CanProcessLoot() then
        return nil, nil, nil
    end
    if allowPaused and not hasSessionContext() then
        return nil, nil, nil
    end

    local skips = session.skipCombine
    local isEnchanter = ns.Disenchant and ns.Disenchant.IsEnchanter and ns.Disenchant.IsEnchanter() or false
    local best, holdCounts, waitingCounts = nil, nil, nil
    if not allowPaused then waitingCombineItems = {} end

    for resultID, recipe in pairs(recipes) do
        if (not skips or not skips[resultID]) and combineEligible(recipe) then
            local matches = ns.Tracker.MatchCombineSessionInputs(recipe)
            if matches then
                local alreadyHas = recipe.uniqueResult and hasInventoryItem(resultID)
                if alreadyHas == false or not recipe.uniqueResult then
                    -- Verify physical session-owned, unmodified inputs before valuing or holding.
                    local eqSlot, eqGuid = findEquippedItem(recipe.useItemID, recipe.equipSlots)
                    local bagUse = (not eqSlot) and findApprovedBagItem(recipe.useItemID) or nil
                    local allPresent = ((eqSlot ~= nil and eqGuid ~= nil) or (bagUse ~= nil))
                        and allCopiesApproved(recipe.useItemID, 1, eqSlot, eqGuid)
                    if allPresent then
                        for i = 1, #matches do
                            local m = matches[i]
                            if m.id ~= recipe.useItemID and not allCopiesApproved(m.id, m.qty or 1) then
                                allPresent = false
                                break
                            end
                        end
                    end
                    if allPresent then
                        local sulMeta = ns.Prices.GetItemMeta(nil, resultID)
                        local useMeta = ns.Prices.GetItemMeta(bagUse and bagUse.link or nil, recipe.useItemID)
                        local missingMeta = not sulMeta or not sulMeta.saleDataReady
                        if missingMeta then waitingCombineItems[resultID] = true end
                        local partsVal, unsafeDE = 0, false
                        if not missingMeta then
                            for i = 1, #matches do
                                local m = matches[i]
                                local entry = session.items[m.key]
                                local q = ns.Prices.GetQuote(entry and entry.link or nil, m.id)
                                if not q or not q.meta or not q.meta.saleDataReady then
                                    waitingCombineItems[m.id] = true
                                    missingMeta = true
                                    break
                                end
                                local single = q.value or 0
                                if isEnchanter then
                                    if q.deStatus ~= nil or (not q.deValue and entry and entry.hadDE) then
                                        unsafeDE = true
                                        break
                                    end
                                    if q.deValue and q.deValue > single then single = q.deValue end
                                end
                                partsVal = partsVal + single * (m.qty or 1)
                            end
                        end
                        if missingMeta then
                            waitingCounts = waitingCounts or {}
                            for i = 1, #matches do
                                local m = matches[i]
                                waitingCounts[m.id] = (waitingCounts[m.id] or 0) + (m.qty or 1)
                            end
                        elseif not unsafeDE then
                            local sulVal = ns.Prices.Evaluate(sulMeta.link, resultID)
                            local gain = sulVal - partsVal
                            if gain > 0 then
                                holdCounts = holdCounts or {}
                                for i = 1, #matches do
                                    local m = matches[i]
                                    holdCounts[m.id] = (holdCounts[m.id] or 0) + (m.qty or 1)
                                end
                                local useName = (useMeta and useMeta.name) or ("Item #" .. tostring(recipe.useItemID))
                                local cand
                                if eqSlot and eqGuid then
                                    local cdRem = getEquipCooldownRem(eqSlot)
                                    cand = {
                                        recipe = recipe,
                                        resultID = resultID,
                                        name = sulMeta.name or ("Item #" .. tostring(resultID)),
                                        useName = useName,
                                        quality = sulMeta.quality or 4,
                                        icon = sulMeta.icon or COMBINE_ICON_FALLBACK,
                                        gain = gain,
                                        resultValue = sulVal,
                                        partsValue = partsVal,
                                        stage = (cdRem > 0) and "cooldown" or "ready",
                                        cooldownRem = cdRem,
                                        id = recipe.useItemID,
                                        guid = eqGuid,
                                        key = "equip:" .. tostring(recipe.useItemID) .. ":" .. tostring(eqSlot),
                                        bag = nil,
                                        slot = eqSlot,
                                        equipSlot = eqSlot,
                                        stackCount = 1,
                                    }
                                elseif bagUse then
                                    cand = {
                                        recipe = recipe,
                                        resultID = resultID,
                                        name = sulMeta.name or ("Item #" .. tostring(resultID)),
                                        useName = useName,
                                        quality = sulMeta.quality or 4,
                                        icon = sulMeta.icon or COMBINE_ICON_FALLBACK,
                                        gain = gain,
                                        resultValue = sulVal,
                                        partsValue = partsVal,
                                        stage = "equip",
                                        cooldownRem = 0,
                                        id = bagUse.id,
                                        guid = bagUse.guid,
                                        key = bagUse.key,
                                        link = bagUse.link,
                                        bag = bagUse.bag,
                                        slot = bagUse.slot,
                                        equipSlot = nil,
                                        stackCount = 1,
                                    }
                                end
                                if cand and (not best or cand.gain > best.gain
                                    or (cand.gain == best.gain and cand.resultID < best.resultID)) then
                                    best = cand
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return best, holdCounts, waitingCounts
end

function BA.GetCombineHold(allowPaused)
    local _, holdCounts, waitingCounts = evaluateCombine(allowPaused and true or false)
    return holdCounts, waitingCounts
end

function BA.ScanCombine()
    local best = evaluateCombine(false)
    combineCand = best
    return best
end

function BA.CanCombine(item)
    if not item or not combineCand or item.guid ~= combineCand.guid or item.stage ~= combineCand.stage then
        return false
    end
    if item.stage == "cooldown" then return false end
    local recipe = item.recipe
    if not recipe or not ns.Tracker.MatchCombineSessionInputs(recipe) then return false end
    if recipe.uniqueResult and hasInventoryItem(recipe.resultID) ~= false then return false end
    for i = 1, #recipe.inputs do
        local compID = recipe.inputs[i].id
        if compID ~= recipe.useItemID and not allCopiesApproved(compID, recipe.inputs[i].qty or 1) then return false end
    end
    if item.stage == "equip" then
        if not allCopiesApproved(item.id, 1) or not ID.Owns(item.guid, item.key, 1) then return false end
        local info = ID.Live(item)
        if not info or info.hasLoot or ID.QuestProtected(item.bag, item.slot)
            or ID.GearProtected(item.bag, item.slot, info.hyperlink) then
            return false
        end
        return true
    end
    if item.stage == "ready" then
        if not ns.PlainNum(item.equipSlot) or type(GetInventoryItemID) ~= "function" then return false end
        if not allCopiesApproved(item.id, 1, item.equipSlot, item.guid) then return false end
        return getEquipCooldownRem(item.equipSlot) <= 0
    end
    return false
end

function BA.SkipCombine(resultID)
    local id = resultID or (combineCand and combineCand.resultID)
    if not id then return end
    local skips = getSkipCombineMap()
    if skips then
        skips[id] = true
        if ns.Disenchant and ns.Disenchant.Scan then ns.Disenchant.Scan() end
        BA.ScanHudActions(true, true)
    end
end

function BA.HasCombineCooldown()
    if not combineCand or combineCand.stage ~= "cooldown" then return false end
    if combineCand.equipSlot then
        local rem = getEquipCooldownRem(combineCand.equipSlot)
        combineCand.cooldownRem = rem
        combineCand.stage = (rem > 0) and "cooldown" or "ready"
    end
    return combineCand.stage == "cooldown"
end

function BA.GetCombineTickSig()
    if not combineCand then return "" end
    if combineCand.equipSlot then
        local rem = getEquipCooldownRem(combineCand.equipSlot)
        combineCand.cooldownRem = rem
        combineCand.stage = (rem > 0) and "cooldown" or "ready"
    end
    return combineCand.stage .. ":" .. tostring(combineCand.cooldownRem or 0)
end

function BA.ShowCombineTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    local cand = combineCand
    if not tip or not owner or not L or not C then return end
    local ico = (cand and cand.icon) or COMBINE_ICON_FALLBACK
    local rightTag = (cand and cand.gain and cand.gain > 0) and ("+" .. ns.FormatGold(cand.gain, true)) or nil
    local anchor = UI.TipAnchor(owner)
    tip:SetOwner(owner, anchor, 0, (anchor == "ANCHOR_BOTTOM") and -4 or 4)
    tip:ClearLines()
    UI.TipHeader(tip, L.COMBINE_TIP_TITLE or "Combine for more gold", C.gold, rightTag, UI.MoneyColor(cand and cand.gain or 0, true), ico, true)
    if inCombat() then
        tip:AddLine(L.COMBINE_TIP_COMBAT or "Finish combat before combining.", C.amber[1], C.amber[2], C.amber[3], true)
    elseif cand then
        local qr, qg, qb = UI.QualityTextColor(cand.quality or 4)
        local resName = cand.name or "Item"
        local useName = cand.useName or "Item"
        UI.TipRow(tip, UI.TipIcon(ico, true) .. resName, ns.FormatGold(cand.resultValue or 0, true), { qr, qg, qb }, C.gold)
        UI.TipRow(tip, L.COMBINE_TIP_PARTS or "Individual parts", ns.FormatGold(cand.partsValue or 0, true), C.text2, C.text2)
        UI.TipSpacer(tip)
        if cand.stage == "equip" then
            tip:AddLine((L.COMBINE_TIP_EQUIP or "Equips %s."):format(useName), C.text2[1], C.text2[2], C.text2[3], true)
            UI.TipSpacer(tip)
            UI.TipHint(tip, L.TIP_KEY_LCLICK or "Left-click", L.COMBINE_ACT_EQUIP or "Equip sword")
        elseif cand.stage == "cooldown" then
            local sec = cand.cooldownRem or 0
            tip:AddLine((L.COMBINE_TIP_COOLDOWN or "Equip cooldown: %ds left for %s."):format(sec, resName), C.amber[1], C.amber[2], C.amber[3], true)
            UI.TipSpacer(tip)
            UI.TipHint(tip, L.COMBINE_KEY_WAIT or "Cooldown", (L.COMBINE_ACT_WAIT or "Ready in %ds"):format(sec))
        else
            tip:AddLine((L.COMBINE_TIP_READY or "%s ready to forge %s."):format(useName, resName), C.okText[1], C.okText[2], C.okText[3], true)
            UI.TipSpacer(tip)
            UI.TipHint(tip, L.TIP_KEY_LCLICK or "Left-click", L.COMBINE_ACT_COMBINE or "Combine swords")
        end
        UI.TipHint(tip, L.TIP_KEY_SKIP_DE or "× / Right-click", L.COMBINE_ACT_SKIP or "Skip combine")
    end
    tip:Show()
end

function BA.ShowCombineSkipTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    local cand = combineCand
    if not tip or not owner or not L or not C then return end
    local anchor = UI.TipAnchor(owner)
    tip:SetOwner(owner, anchor, 0, (anchor == "ANCHOR_BOTTOM") and -4 or 4)
    tip:ClearLines()
    UI.TipHeader(tip, L.COMBINE_SKIP_TIP_TITLE or "Skip combine", C.emberRim)
    if cand then
        local qr, qg, qb = UI.QualityTextColor(cand.quality or 4)
        UI.TipRow(tip, UI.TipIcon(cand.icon or COMBINE_ICON_FALLBACK, true) .. (cand.name or "Item"),
            "+" .. ns.FormatGold(cand.gain or 0, true), { qr, qg, qb }, UI.MoneyColor(cand.gain or 0, true))
    end
    tip:AddLine(L.COMBINE_SKIP_TIP_BODY or "Hides this combine prompt for this session and releases the swords for vendor sell.",
        C.text2[1], C.text2[2], C.text2[3], true)
    tip:Show()
end

local function hudSignature(lowBags)
    local j = lowBags and cheapestJunk or nil
    local c = combineCand
    local o = openQueue[1]
    if not j and not c and not o then return "" end
    return ("%s|%d:%d:%d:%s|%d:%s:%d:%s:%d:%d|%d:%s:%d:%d:%s"):format(
        lowBags and "1" or "0",
        j and j.bag or -1, j and j.slot or -1, j and j.totalValue or -1, tostring(j and j.guid or ""),
        c and c.resultID or -1, c and c.stage or "", c and c.cooldownRem or -1,
        tostring(c and c.guid or ""), c and c.bag or -1, c and c.slot or -1,
        openCount, o and o.guid or "", o and o.bag or -1, o and o.slot or -1, tostring(o and o.icon or "")
    )
end

function BA.ScanHudActions(openablesOnly, forceRefresh)
    local free = freeSlots()
    local lowBags = (free ~= nil and free <= LOW_BAG_THRESHOLD)
    if not openablesOnly then
        if lowBags then
            BA.ScanJunk()
            scannedLowBags = true
        else
            cheapestJunk = nil
            scannedLowBags = false
        end
    elseif not lowBags then
        cheapestJunk = nil
        scannedLowBags = false
    end
    BA.ScanCombine()
    BA.ScanOpenables()

    local sig = hudSignature(lowBags)
    if forceRefresh or sig ~= lastHudSig then
        lastHudSig = sig
        ns.Emit("BAG_ACTIONS_UPDATED")
    end
end

local function onOpenLeftClick(btn)
    local item = (btn and btn._target) or openQueue[1]
    if not item then return end
    local s = ns.db.session
    pendingOpen = { item = item, at = ns.Now(), session = s, running = s.running,
        entry = s.items[item.key], origin = ID.Origin(item) }
end

local junkAct = { kind = "junk" }
local deAct = { kind = "disenchant" }
local combineSpec = {
    mode = "combine",
    theme = COMBINE_THEME,
    onLeftClick = function() end,
    onRightClick = function() BA.SkipCombine() end,
    onSkip = function() BA.SkipCombine() end,
    onTooltip = BA.ShowCombineTooltip,
    onSkipTooltip = BA.ShowCombineSkipTooltip,
}
local combineAct = { kind = "combine", spec = combineSpec }
local openSpec = {
    mode = "open",
    theme = OPEN_THEME,
    onLeftClick = onOpenLeftClick,
    onRightClick = BA.SkipNextOpen,
    onTooltip = BA.ShowOpenTooltip,
}
local openAct = { kind = "open", spec = openSpec }
local lastOpenBag, lastOpenSlot, lastOpenCount

local function buildCombineAction(hudCfg)
    local cand = combineCand
    if not cand then return nil end
    if cand.equipSlot then
        local rem = getEquipCooldownRem(cand.equipSlot)
        cand.cooldownRem = rem
        cand.stage = (rem > 0) and "cooldown" or "ready"
    end
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    combineSpec.target = cand
    combineSpec.icon = cand.icon or COMBINE_ICON_FALLBACK
    combineSpec.frameless = hudCfg and hudCfg.frameless and true or false
    combineSpec.countText = nil
    if cand.stage == "equip" then
        combineSpec.label = L.HUD_COMBINE_EQUIP or "Equip sword"
        combineSpec.valText = "+" .. ns.FormatGold(cand.gain or 0, true)
        combineSpec.valCol = UI and UI.MoneyColor(cand.gain or 0, true) or nil
        combineSpec.macro = ("/use %d %d"):format(cand.bag, cand.slot)
        combineSpec.disabled = false
    elseif cand.stage == "cooldown" then
        combineSpec.label = L.HUD_COMBINE_NAME or "Combine"
        combineSpec.valText = ("%ds"):format(cand.cooldownRem or 0)
        combineSpec.valCol = C and C.amber or nil
        combineSpec.macro = nil
        combineSpec.disabled = true
    else
        combineSpec.label = L.HUD_COMBINE_NAME or "Combine"
        combineSpec.valText = "+" .. ns.FormatGold(cand.gain or 0, true)
        combineSpec.valCol = UI and UI.MoneyColor(cand.gain or 0, true) or nil
        combineSpec.macro = ("/use %d"):format(cand.equipSlot)
        combineSpec.disabled = false
    end
    combineAct.item = cand
    return combineAct
end

function BA.GetHudAction()
    if ID.Blocked() then return nil end
    local hudCfg = ns.db and ns.db.hud
    local allowBagActions = not hudCfg or (hudCfg.showBagActions ~= false)
    local allowDE = not hudCfg or (hudCfg.showDisenchant ~= false)
    local canProcess = ns.Tracker.CanProcessLoot()

    -- Keep an in-progress combine (already equipped: 30s cooldown or ready to forge) visible
    -- even when bags hit <= 2 free slots at the final boss, and combining frees a bag slot.
    if allowBagActions and canProcess and combineCand and combineCand.equipSlot then
        return buildCombineAction(hudCfg)
    end

    -- Priority 1: Drop cheapest gray junk when free bag slots <= 2
    if allowBagActions then
        local free = freeSlots()
        if free ~= nil and free <= LOW_BAG_THRESHOLD then
            if not scannedLowBags then
                BA.ScanJunk()
                scannedLowBags = true
            end
            if cheapestJunk then
                junkAct.item = cheapestJunk
                return junkAct
            end
        end
    end

    if not canProcess then return nil end

    -- Priority 2: Combine session drops into a higher-value item (Equip stage)
    if allowBagActions and combineCand then
        return buildCombineAction(hudCfg)
    end

    -- Priority 3: 1-Click Disenchant (Enchanter with profitable session gear)
    if allowDE and ns.Disenchant and ns.Disenchant.GetQueue then
        local deQ, deGain = ns.Disenchant.GetQueue()
        if #deQ > 0 then
            deAct.item = deQ[1]
            deAct.count = #deQ
            deAct.gain = deGain
            return deAct
        end
    end

    -- Priority 3: Open session-looted containers (clams, bags, lockboxes with hasLoot == true)
    local nextOpen = allowBagActions and openQueue[1] or nil
    if nextOpen and openCount > 0 then
        local L = ns.L
        if lastOpenBag ~= nextOpen.bag or lastOpenSlot ~= nextOpen.slot then
            lastOpenBag, lastOpenSlot = nextOpen.bag, nextOpen.slot
            openSpec.macro = ("/use %d %d"):format(nextOpen.bag, nextOpen.slot)
        end
        if lastOpenCount ~= openCount then
            lastOpenCount = openCount
            openSpec.countText = ("%d×"):format(openCount)
        end
        openSpec.target = nextOpen
        openSpec.label = L.HUD_OPEN_NAME or "Open"
        openSpec.icon = nextOpen.icon or (ns.Media and ns.Media.ICON_OPEN) or OPEN_ICON_FALLBACK
        openSpec.frameless = hudCfg and hudCfg.frameless and true or false
        openAct.item = nextOpen
        openAct.count = openCount
        return openAct
    end

    return nil
end

local function onDataChanged()
    if pendingOpen and pendingOpen.session ~= ns.db.session then pendingOpen = nil end
    for guid, receipt in pairs(opened) do
        if receipt.session ~= ns.db.session then opened[guid] = nil end
    end
    if pendingDrop and pendingDrop.session ~= ns.db.session then pendingDrop = nil end
    BA.ScanHudActions(true)
    if merchantOpen then
        BA.RefreshMerchantButton()
    end
end

ns.On("SESSION_ITEMS_CHANGED", onDataChanged)
ns.On("PRICES_UPDATED", function()
    if combineCand then
        BA.ScanHudActions(true)
    elseif hasSessionContext() and ns.Tracker and ns.Tracker.CanProcessLoot and ns.Tracker.CanProcessLoot() then
        local recipes = ns.Tracker.GetCombineRecipes and ns.Tracker.GetCombineRecipes()
        if recipes then
            for _, recipe in pairs(recipes) do
                if ns.Tracker.MatchCombineSessionInputs(recipe) then
                    BA.ScanHudActions(true)
                    break
                end
            end
        end
    end
    if merchantOpen then BA.RefreshMerchantButton() end
end)
-- The HUD reads the DE queue directly. A changed queue does not change
-- which containers can be opened or how much space is left in the bags.
ns.On("DISENCHANT_UPDATED", function()
    if merchantOpen then BA.RefreshMerchantButton() end
end)
ns.On("TRACKER_UPDATED", function()
    if not merchantOpen then return end
    if hasSessionContext() ~= lastMerchantSessionCtx then
        BA.RefreshMerchantButton()
    end
end)

ns.On("LOGIN_DATA", function()
    ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
        BA.PrunePendingVendor()
        BA.ScanHudActions()
    end)
    ns.RegisterEvent("LOOT_OPENED", function(_, autoLoot, fromItem)
        if pendingOpen and ns.Plain(fromItem) and fromItem == true and ns.Tracker.ContainerOpened(pendingOpen, autoLoot) then
            -- A second container can be opened while the first is still
            -- locked. Its loot window and the earlier bag update are independent.
            local receipt = pendingOpen
            pendingOpen = nil
            receipt.success = true
            opened[receipt.item.guid] = finishConsumption(receipt, 1)
        end
    end)
    ns.RegisterEvent("BAG_UPDATE_DELAYED", function()
        if awaitingSale then settleSales(false) end
        for guid, receipt in pairs(opened) do
            opened[guid] = finishConsumption(receipt, 1)
        end
        if pendingDrop then pendingDrop = finishConsumption(pendingDrop, pendingDrop.item.stackCount) end
        BA.PrunePendingVendor()
        BA.ScanHudActions()
        if merchantOpen then
            BA.RefreshMerchantButton()
        end
    end)
    -- Lock and item-cache events can settle *after* the last delayed bag
    -- event. Coalesce bursts, and never retry a click from a callback.
    local function refreshActions()
        ns.Disenchant.Scan()
        BA.ScanHudActions()
    end
    local function onBagReady()
        if merchantOpen then
            if hasSessionContext() then
                ID.WithBagScan(function()
                    refreshActions()
                    BA.RefreshMerchantButton()
                end)
            else
                ID.Refresh()
                BA.RefreshMerchantButton()
            end
        elseif hasSessionContext() then
            ID.WithBagScan(refreshActions)
        end
    end
    local function queueRefresh()
        if unlockQueued or (not merchantOpen and not awaitingSale and not hasSessionContext()) then return end
        unlockQueued = true
        C_Timer.After(0, function()
            unlockQueued = false
            if awaitingSale then settleSales(false) end
            onBagReady()
        end)
    end
    ns.RegisterEvent("ITEM_LOCKED", function(_, bag, slot)
        if not awaitingSale or not ns.PlainNum(bag) or not ns.PlainNum(slot) then return end
        local item = awaitingSale[ID.GUID(bag, slot)]
        if item and item.bag == bag and item.slot == slot then item.sawLock = true end
    end)
    ns.RegisterEvent("ITEM_UNLOCKED", queueRefresh)
    ns.RegisterEvent("PLAYER_EQUIPMENT_CHANGED", function()
        if hasSessionContext() then
            BA.ScanHudActions(true)
            if merchantOpen then BA.RefreshMerchantButton() end
        end
    end)
    ns.RegisterEvent("BAG_UPDATE_COOLDOWN", function()
        if not combineCand or not combineCand.equipSlot or inCombat() then return end
        local rem = getEquipCooldownRem(combineCand.equipSlot)
        local nextStage = (rem > 0) and "cooldown" or "ready"
        if rem ~= combineCand.cooldownRem or nextStage ~= combineCand.stage then
            combineCand.cooldownRem = rem
            combineCand.stage = nextStage
            ns.Emit("BAG_ACTIONS_UPDATED")
        end
    end)
    local function itemData(_, id, success)
        if not ns.PlainNum(id) or not ns.Plain(success) or not success then return end
        if waitingCombineItems[id] then
            waitingCombineItems[id] = nil
            waitingItems[id] = nil
            queueRefresh()
            return
        end
        if merchantOpen then
            if ID.WaitingFor(id) and hasSessionContext() then
                queueRefresh()
            elseif waitingItems[id] then
                waitingItems[id] = nil
                BA.RefreshMerchantButton()
            end
        elseif hasSessionContext() and (ID.WaitingFor(id) or ID.HasApprovedID(id)) then
            queueRefresh()
        end
    end
    ns.RegisterEvent("ITEM_DATA_LOAD_RESULT", itemData)
    ns.RegisterEvent("GET_ITEM_INFO_RECEIVED", itemData)
    ns.RegisterEvent("MERCHANT_SHOW", function()
        ns.Disenchant.Scan()
        merchantOpen = true
        selected = {}
        soldThisVisit = 0
        BA.PrunePendingVendor()
        BA.RefreshMerchantButton()
    end)
    ns.RegisterEvent("MERCHANT_CLOSED", closeMerchant)
    ns.RegisterEvent("PLAYER_LEAVING_WORLD", function() awaitingSale = nil end)
    ns.RegisterEvent("UI_ERROR_MESSAGE", function(_, errType, errMsg)
        if not pendingOpen then return end
        local msg = ns.PlainStr(errMsg) and errMsg or (ns.PlainStr(errType) and errType or nil)
        if not msg then return end
        local age = ns.Now() - (pendingOpen.at or 0)
        if age < 0 or age > 3 then
            pendingOpen = nil
            return
        end
        if isLockedErrorMsg(msg) then
            local key = pendingOpen.item.key
            pendingOpen = nil
            BA.SkipOpen(key)
        end
    end)
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
        if merchantOpen then BA.RefreshMerchantButton() end
    end)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", onBagReady)
end)
