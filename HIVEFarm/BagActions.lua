-- Merchant sale preview and contextual HUD actions for WoW Forever 16001.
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
local COMBINE_ICON_FALLBACK = 135350 -- Sul'thraze the Lasher (9372), INV_Sword_40

local SWORD_CLASSES = {
    WARRIOR = true,
    PALADIN = true,
    HUNTER = true,
    ROGUE = true,
    MAGE = true,
    WARLOCK = true,
}

-- One calm button for every bag action (Disenchant.lua). Only "ready to combine" is green:
-- the swords wait half a minute for that moment.
local function plainTheme(over)
    local th = {}
    for k, v in pairs(ns.Disenchant.THEME) do th[k] = v end
    th.useSpellIcon = nil
    for k, v in pairs(over) do th[k] = v end
    return th
end

local COMBINE_THEMES = {
    equip = plainTheme({ blizzIcon = COMBINE_ICON_FALLBACK }),
    cooldown = plainTheme({
        blizzIcon = COMBINE_ICON_FALLBACK,
        textCol = { 0.745, 0.773, 0.816 }, -- #bec5d0 (subdued while ticking down)
        hoverTextCol = { 0.745, 0.773, 0.816 },
    }),
    ready = plainTheme({
        bg = { 0.090, 0.265, 0.170 },      -- rich HIVE emerald well: ready to combine now
        bgAlpha = 0.86,
        hoverBg = { 0.130, 0.355, 0.228 },
        border = { 0.227, 0.816, 0.471 },  -- #3ad078 (visible resting rim)
        borderAlpha = 0.78,
        hoverBorder = { 0.620, 0.945, 0.755 },
        hoverBorderAlpha = 0.98,
        blizzIcon = COMBINE_ICON_FALLBACK,
        textCol = { 0.620, 0.945, 0.755 }, -- #9ef1c1 (distinct in obsidian & frameless)
        hoverTextCol = { 1.000, 1.000, 1.000 },
        framelessHoverCol = { 0.780, 0.980, 0.860 },
    }),
}

local OPEN_THEME = plainTheme({ icon = "open", blizzIcon = OPEN_ICON_FALLBACK })

local merchantOpen = false
local merchantBtn = nil
local merchantQueue = {}
local merchantTotal = 0
local merchantBatchCount = 0
local merchantBatchValue = 0
local lastMerchantSessionCtx = nil
local soldThisVisit, awaitingSale, saleClosed = 0, nil, false
local saleBalance, saleTimer
local unlockQueued = false
local forReview, selected, reviewPanel = {}, {}

local cheapestJunk = nil
local junkRuleSkipped = false
local scannedLowBags = false
local openQueue = {}
local openCount = 0
local combineCand = nil
local combinePaused = false
local waitingCombineItems = {}
local combineSwap = { slots = { 16, 17 }, last = {}, pending = nil, lastTryAt = nil }
local pendingOpen, pendingDrop
local opened = {}
local scanTooltip = nil
local opt = {
    combineSeq = nil,
    combineRefresh = false,
    combineBest = nil,
    combineHold = nil,
    combineWait = nil,
    lastMerchantSeq = nil,
    openCands = {},
    openUsed = {},
    cdSig = {},
    cdVal = {},
    sigInit = false,
    lowBags = false,
    jBag = -1, jSlot = -1, jVal = -1, jGuid = "",
    cRes = -1, cStage = "", cRem = -1, cGuid = "", cBag = -1, cSlot = -1, cGain = 0,
    oCount = 0, oGuid = "", oBag = -1, oSlot = -1, oIcon = "",
}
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

local function isSafeGray(meta, bag, slot, link)
    if not meta or not meta.saleDataReady or meta.quality ~= 0 or meta.bindType == 4 or meta.classID == 12 then
        return false
    end
    return (meta.classID ~= 2 and meta.classID ~= 4) or not ID.GearProtected(bag, slot, link, true)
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

local function wornSword(guid, id)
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
local function swordLinks(pieces)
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
    local slot, unknown = wornSword(guid, id)
    if slot or unknown or not ID.EquipmentReady(id) then return true end
    if ID.IsSnapshotFresh() then return false end
    -- Ready has no session snapshot to distinguish a gap from a removal.
    local ok, links = pcall(swordLinks, { [guid] = id })
    return not ok or not links or links[guid] ~= nil
end

-- Pending sales belong to individual item GUIDs, never to a future copy of the same item.
function BA.PrunePendingVendor()
    local pv = getPendingVendor(false)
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

local function isRuleProtected(id, key)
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
    if bound and not gear then return "protected" end
    local qKey = link or id
    local doRefresh = not refreshedQuotes or not refreshedQuotes[qKey]
    if refreshedQuotes and doRefresh then refreshedQuotes[qKey] = true end
    local q = ns.Prices.GetQuote(link, id, doRefresh, refreshedQuotes)
    local live = q and q.meta
    if not live or not live.saleDataReady or live.sellPrice ~= meta.sellPrice then return "waiting" end
    if q.priceRule == "market" or q.priceRule == "custom" or q.priceRule == "vendor" then return "protected" end
    ns.Prices.RememberQuotes(record, q)
    local reviewPrice
    if not bound then
        if q.stale or q.marketStale then return "unknown" end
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

local function checkSlot(bag, slot, info, session, saved, used, copies, refreshedQuotes, combineHold, combineWaiting, pairHold, knownGuid, knownKey)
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
    local combineResult = (owned or pending) and ns.Tracker.IsCombineResult and ns.Tracker.IsCombineResult(id)
    if meta.sellPrice <= 0 or (meta.quality >= 4 and not combineResult) or meta.bindType == 4 or meta.classID == 12
        or (meta.bindType == 2 and info.isBound) or info.hasLoot or info.hasNoValue or ID.QuestProtected(bag, slot) then
        return nil, "protected"
    end
    local bound = meta.bindType == 1 or info.isBound == true
    local gear = meta.classID == 2 or meta.classID == 4
    if gear and ID.GearProtected(bag, slot, link, manualReview) then return nil, "protected" end
    if gray and isRuleProtected(id, key) then return nil, "protected" end
    if not gray then
        if session.skipDE and session.skipDE[key] then return nil, "protected" end
        if (owned or manualReview) and (entry.pendingQualityCheck or count > ID.LootedCount(entry) - (used[key] or 0)) then
            return nil, "waiting"
        end
        -- The previous session stored the canonical variant on this exact GUID.
        local manual = ns.Prices.IsVendorOverride(id, pending and pending.key or key)
        if not manual or manualReview then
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
        local combineHold, combineWaiting, pairHold = nil, nil, nil
        if not ignoreCombineHold then
            combineHold, combineWaiting, pairHold = BA.GetCombineHold(true, true)
        end
        local refreshedQuotes = {}
        if ID.IsSnapshotFresh() and ID.BagList then
            for bag = 0, ID.LastBag do
                local rows, n = ID.BagList(bag)
                for i = 1, n do
                    local row = rows[i]
                    if ID.IsRowFresh(row) and row.readable then
                        local candidate, reason = checkSlot(row.bag, row.slot, row.info, session, saved, used,
                            copies, refreshedQuotes, combineHold, combineWaiting, pairHold, row.guid, row.key)
                        if candidate and candidate.manualReview then
                            possible[#possible + 1] = candidate
                        elseif candidate then
                            cands[#cands + 1] = candidate
                            totalVal = totalVal + candidate.totalValue
                        elseif reason then
                            held[reason] = (held[reason] or 0) + 1
                        end
                    else
                        held.waiting = (held.waiting or 0) + 1
                    end
                end
            end
        else
            local getSlots = C_Container.GetContainerNumSlots
            local getInfo = C_Container.GetContainerItemInfo
            for bag = 0, ID.LastBag do
                local ok, slots = pcall(getSlots, bag)
                if ok and ns.PlainNum(slots) then
                    for slot = 1, slots do
                        local got, info = pcall(getInfo, bag, slot)
                        if got and ID.Readable(info) then
                            local candidate, reason = checkSlot(bag, slot, info, session, saved, used, copies, refreshedQuotes, combineHold, combineWaiting, pairHold)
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
    -- the receipt. Only fresh prices on the owner can release it for sale.
    local eligible = entry.source == "VND" and not entry.stale
    if entry.forcedVendor then eligible = entry.autoVendor end
    if not manual and not row.vendorOffer and not eligible then return end
    getPendingVendor(true, owner)[guid] = {
        guid = guid, key = variant, id = entry.id, stackCount = row.count, manual = manual,
        hadQuote = row.hadQuote or entry.hadQuote, hadDE = row.hadDE or entry.hadDE,
    }
end

-- A sword may be worth disenchanting on its own. Preserve its identity
-- for the pair comparison only. Never promote it to a saved sale.
local function rememberSword(s, owner, guid, record)
    local entry = s.items[record.key]
    if not entry or not ns.Tracker.IsCombineInput(entry.id) or record.count ~= 1
        or ID.LootedCount(entry) < 1 or not ns.Tracker.HasGearVariant(entry.link) then return end
    local saved = getPendingVendor(true, owner)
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

function BA.GetMerchantQueue()
    return merchantQueue, merchantTotal, merchantBatchCount, merchantBatchValue
end

local hasSessionContext = ns.Tracker.HasSessionContext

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
            if c.isBoP and (c.quality or 0) >= 3 then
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
        local note = UI.Hint(p, 12, C.text2)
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
        local once = UI.Hint(p, 12)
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
                    UI.SetColor(row.bg, self.picks[c.guid] and C.stone3 or C.stone, 0.85)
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

-- The cost comparison needs the identities of outstanding stacks.
function BA.GetPendingSales()
    return awaitingSale
end

-- A click that sells nothing says why, instead of leaving the offer standing there as if nothing had happened.
local function sayUnsold(reason)
    ns.Print(ns.L["MERCHANT_UNSOLD_" .. reason])
    return 0, 0
end

local function settleSales(recovery, newBatch)
    if not awaitingSale then return 0, 0 end
    local sold, due, changed = 0, 0
    for guid, item in pairs(awaitingSale) do
        item.departed = ID.Consumed(item, item.stackCount)
        if item.departed then
            due = due + item.totalValue
            opt.clickSold = true
        elseif saleRejected(item) or (recovery and not item.sawLock) then
            awaitingSale[guid] = nil
        end
    end
    -- A stack can also disappear after a rejected click (e.g. bag sorting).
    -- Wait for the matching payment, in either event order. Old junk is
    -- part of the payment, but only confirmed session loot earns credit.
    local balance = due > 0 and ns.VendorReceipts.Balance()
    local paid = balance and ns.VendorReceipts.Paid(saleBalance, balance, due, not saleClosed)
    if due > 0 and (paid or recovery) then
        for guid, item in pairs(awaitingSale) do
            if item.departed then
                ID.Sold(guid)
                if paid then
                    changed = ns.Tracker.ConfirmSale(item) or changed
                    sold = sold + 1
                end
                awaitingSale[guid] = nil
            end
        end
        if paid then saleBalance = balance end
        if not saleClosed then soldThisVisit = soldThisVisit + sold end
    end
    if not next(awaitingSale) then
        awaitingSale, saleBalance, saleTimer = nil, nil, nil
        -- Only when the whole click is through: one stack can go long before the next one is refused.
        if not opt.clickSold and merchantOpen then sayUnsold("SERVER") end
    elseif not saleTimer and not recovery and (newBatch or (due > 0 and not paid)) then
        -- A locked stack can outlive the merchant. Only time out an
        -- unanswered click or a departure that never got paid.
        local batch = awaitingSale
        saleTimer = batch
        C_Timer.After(ns.VendorReceipts.WINDOW, function()
            if saleTimer ~= batch then return end
            saleTimer = nil
            settleSales(true)
            if merchantOpen then BA.RefreshMerchantButton() end
        end)
    end
    if changed then ns.Tracker.RefreshSales() end
    return sold, paid and due or 0
end

function BA.RefreshMerchantButton()
    if not merchantOpen then
        lastMerchantSessionCtx = nil
        opt.lastMerchantSeq = nil
        if merchantBtn then merchantBtn:Hide() end
        return false
    end
    settleSales(false)
    local _, _, batchCount, batchVal = BA.ScanMerchant()
    opt.lastMerchantSeq = (ID.IsSnapshotFresh() and ID.SnapshotSeq and not awaitingSale) and ID.SnapshotSeq() or nil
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
    if ID.CursorBusy() then return sayUnsold("CURSOR") end
    if ID.Blocked(true) then return sayUnsold("WINDOW") end
    local preview = pressedOffer or (merchantBtn and merchantBtn._offer) or merchantQueue
    local limit = pressedCount or (merchantBtn and merchantBtn._offerCount) or merchantBatchCount
    local cands = BA.ScanMerchant()
    if limit ~= merchantBatchCount then
        BA.RefreshMerchantButton()
        return sayUnsold("CHANGED")
    end
    for i = 1, limit do
        local before, now = preview[i], cands[i]
        if not sameOffer(before, now) then
            BA.RefreshMerchantButton()
            return sayUnsold("CHANGED")
        end
    end
    local submitted, balance = nil, ns.VendorReceipts.Balance()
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
        if ok then
            submitted = submitted or {}
            submitted[c.guid] = c
        end
    end
    local sold, soldValue = 0, 0
    if submitted then
        awaitingSale, saleClosed, saleBalance = submitted, not merchantOpen, balance
        opt.clickSold = nil
        sold, soldValue = settleSales(false, true)
    elseif limit > 0 then
        sayUnsold("CHANGED")
    end
    BA.PrunePendingVendor()
    if ns.Tracker and ns.Tracker.RefreshBagSpace then
        ns.Tracker.RefreshBagSpace()
    end
    BA.RefreshMerchantButton()
    BA.ScanHudActions()
    return sold, soldValue
end

-- ---------------------------------------------------------------------------
-- #6 Context Bag Actions (Prio 1: Drop Junk > Prio 2: Disenchant > Prio 3: Open)
-- ---------------------------------------------------------------------------
function BA.ScanJunk()
    junkRuleSkipped = false
    if not C_Container or type(C_Container.GetContainerNumSlots) ~= "function"
        or type(C_Container.GetContainerItemInfo) ~= "function" then
        cheapestJunk = nil
        return nil
    end

    local freshSnap = ID.IsSnapshotFresh()
    if freshSnap and ID.HasBagGray and not ID.HasBagGray() then
        cheapestJunk = nil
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
        local key = knownKey
        if hasRules then
            key = key or itemKey(link, info.itemID)
            if isRuleProtected(info.itemID, key) then
                junkRuleSkipped = true
                return
            end
        end
        local count = stackOf(info)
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
        cheapestJunk = {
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
        cheapestJunk = nil
    end
    return cheapestJunk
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
        or ns.Tracker.IsBetweenFarms(pending.session)) then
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
    if not isSafeGray(meta, target.bag, target.slot, link) then
        BA.ScanHudActions()
        return false, "unsafe"
    end
    if isRuleProtected(info.itemID, target.key or itemKey(link, info.itemID)) then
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
        or type(C_Container.GetContainerItemInfo) ~= "function"
        or (ID.IsSnapshotFresh() and ID.HasBagLoot and not ID.HasBagLoot()) then
        if #openQueue > 0 or openCount ~= 0 then
            openQueue, openCount = {}, 0
        end
        return openQueue, 0
    end

    local skips = getSkipOpenMap() or {}
    local approvedMap, bagRows = ID.ApprovedRows()
    local candidates = wipeTable(opt.openCands)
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
                    candidates[candCount] = row
                end
            end
        end
    end

    if candCount == 0 then
        if #openQueue > 0 or openCount ~= 0 then
            openQueue, openCount = {}, 0
        end
        return openQueue, 0
    end

    if candCount > 1 then
        table.sort(candidates, byBagSlot)
    end

    local q = {}
    local total = 0
    local usedPerKey = wipeTable(opt.openUsed)
    local getInfo = C_Container.GetContainerItemInfo
    for i = 1, candCount do
        local row = candidates[i]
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
        if info and readable and not locked and hasLoot then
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
    wipeTable(candidates)
    wipeTable(usedPerKey)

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
    if not ns.PlainNum(equipSlot) or type(GetInventoryItemCooldown) ~= "function" then return end
    local ok, startTime, duration, _, onGCD = pcall(GetInventoryItemCooldown, "player", equipSlot)
    if not ok or ns.IsSecret(onGCD) or not ns.PlainNum(startTime) or not ns.PlainNum(duration) then return end
    if onGCD == true or duration == 0 then return 0 end
    if startTime < 0 or duration < 0 then return end
    local now = type(GetTime) == "function" and GetTime() or nil
    if not ns.PlainNum(now) then return end
    return math.max(0, math.ceil(startTime + duration - now))
end

local function refreshCombineStage(item)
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
        and result.icon or COMBINE_ICON_FALLBACK
    weapon.gain, weapon.resultValue, weapon.partsValue = total - parts, total, parts
    refreshCombineStage(weapon)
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
    if seq and opt.combineSeq == seq and (not refresh or opt.combineRefresh) then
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
            local valid, links = pcall(swordLinks, pieces)
            if not valid or not links then return pieces end
            local total = resultValue(resultID, refresh)
            if not total then return pieces end
            local values = {}
            -- With several receipts, keep the possible pairs out of both
            -- queues. Never let a slot order or an unverified spare decide.
            for guid, id in pairs(pieces) do
                local link = links[guid]
                local slot = not link and wornSword(guid, id)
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
    return holdCounts, waitingCounts, BA.GetSavedPairHold(getPendingVendor(false), refresh)
end

local function readEquippedSlot(slot)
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
    local p = combineSwap.pending
    local recentClick = p and (ns.Now() - p.at) <= 5
    for i = 1, #combineSwap.slots do
        local slot = combineSwap.slots[i]
        local cur = readEquippedSlot(slot)
        if cur == nil then
            if not recentClick then
                -- A two-hander can leave before the sword shows up in the other hand.
                if slot == 16 and combineSwap.last[16] then
                    combineSwap.left16, combineSwap.left16At = combineSwap.last[16], ns.Now()
                end
                combineSwap.last[slot] = nil
            end
        elseif type(cur) == "table" and not ns.Tracker.IsCombineUseItem(cur.id) then
            combineSwap.last[slot] = cur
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
    combineSwap.lastTryAt = nil
    local s = ns.db and ns.db.session
    if type(s) == "table" and type(s.combineRestore) == "table" then
        s.combineRestore[ns.CharKey()] = nil
        if not next(s.combineRestore) then s.combineRestore = nil end
    end
end

-- What the hand next to the restored weapon holds: a GUID, "" for nothing and
-- the sword about to be used up, or nil while the client can't read it.
local function otherHand(restore)
    local cur = readEquippedSlot(restore.slot == 16 and 17 or 16)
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
    local p = combineSwap.pending
    if p and p.useGuid == cand.guid and (ns.Now() - p.at) <= 15 then
        prev = p.slots and p.slots[cand.equipSlot]
        combineSwap.pending = nil
    end
    if type(prev) ~= "table" then
        prev = combineSwap.last[cand.equipSlot]
    end
    -- Dual-wielding a 2H weapon in slot 16 and dragging Jang'thraze into off-hand (slot 17)
    -- moves the 2H from slot 16 to bags while leaving slot 16 empty.
    if type(prev) ~= "table" and cand.equipSlot == 17 then
        local prev16 = combineSwap.last[16]
        if not prev16 and combineSwap.left16 and ns.Now() - combineSwap.left16At <= 5 then prev16 = combineSwap.left16 end
        if type(prev16) == "table" and prev16.guid and prev16.guid ~= cand.guid
            and not ns.Tracker.IsCombineUseItem(prev16.id) and readEquippedSlot(16) == nil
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
    local useCur = readEquippedSlot(useSlot)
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
    local cur = (useSlot == restore.slot) and useCur or readEquippedSlot(restore.slot)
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
    if combineSwap.lastTryAt and (mono - combineSwap.lastTryAt) < 0.4 then return false end
    local bag, slot, wait = findRestoreBagSlot(restore.prev)
    if not bag then
        if not wait and restore.armedAt and (now - restore.armedAt) >= 2 then
            clearCombineRestore()
        end
        return false
    end
    if (restore.attempts or 0) >= 3 then
        clearCombineRestore()
        return false
    end
    restore.attempts = (restore.attempts or 0) + 1
    combineSwap.lastTryAt = mono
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
    elseif C_Item and type(C_Item.EquipItemByName) == "function" and restore.prev.link then
        ok = pcall(C_Item.EquipItemByName, restore.prev.link, restore.slot)
    end
    if ok then
        local after = readEquippedSlot(restore.slot)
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
        combineSwap.lastTryAt = nil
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
    local cur = readEquippedSlot(restore.useSlot or restore.slot)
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
    combineCand = best
    if best and best.equipSlot then
        trackCombineRestore(best)
    elseif ns.Tracker and ns.Tracker.GetSessionCombineRecipes and ns.Tracker.GetSessionCombineRecipes() then
        snapshotEquippedWeapons()
    end
    return best
end

function BA.CanCombine(item)
    if not item or not combineCand or item.stage == "cooldown" or inCombat()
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
    local id = resultID or (combineCand and combineCand.resultID)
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
    if not combineCand or combineCand.stage ~= "cooldown" then return false end
    refreshCombineStage(combineCand)
    return combineCand.stage == "cooldown"
end

function BA.GetCombineTickSig()
    if not combineCand then return "" end
    if not combineCand.equipSlot then
        combineCand.stage, combineCand.cooldownRem = "equip", 0
        return "equip:0"
    end
    refreshCombineStage(combineCand)
    if combineCand.stage == "ready" then return "ready:0" end
    local rem = combineCand.cooldownRem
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
        elseif cand.stage == "cooldown" and not cand.cooldownRem then
            tip:AddLine(L.COMBINE_TIP_CHECK, C.amber[1], C.amber[2], C.amber[3], true)
        elseif cand.stage == "cooldown" then
            local sec = cand.cooldownRem
            tip:AddLine((L.COMBINE_TIP_COOLDOWN or "Equip cooldown: %ds left for %s."):format(sec, resName), C.amber[1], C.amber[2], C.amber[3], true)
            UI.TipSpacer(tip)
            UI.TipHint(tip, L.COMBINE_KEY_WAIT or "Cooldown", (L.COMBINE_ACT_WAIT or "Ready in %ds"):format(sec))
        else
            local restore = getCombineRestore()
            local prevName = restore and restore.useGuid == cand.guid and restore.prev and restore.prev.name
            if prevName and L.COMBINE_TIP_READY_RESTORE then
                tip:AddLine(L.COMBINE_TIP_READY_RESTORE:format(useName, resName, prevName), C.okText[1], C.okText[2], C.okText[3], true)
            else
                tip:AddLine((L.COMBINE_TIP_READY or "%s ready to forge %s."):format(useName, resName), C.okText[1], C.okText[2], C.okText[3], true)
            end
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

local function hudSigChanged(lowBags)
    local j = lowBags and cheapestJunk or nil
    local c = combineCand
    local o = openQueue[1]
    local lb = lowBags and true or false
    local jBag = j and j.bag or -1
    local jSlot = j and j.slot or -1
    local jVal = j and j.totalValue or -1
    local jGuid = j and j.guid or ""
    local cRes = c and c.resultID or -1
    local cStage = c and c.stage or ""
    local cRem = c and c.cooldownRem or -1
    local cGuid = c and c.guid or ""
    local cBag = c and c.bag or -1
    local cSlot = c and c.slot or -1
    local cGain = c and c.gain or 0
    local oCount = openCount
    local oGuid = o and o.guid or ""
    local oBag = o and o.bag or -1
    local oSlot = o and o.slot or -1
    local oIcon = o and o.icon or ""
    local empty = not j and not c and not o
    if empty then
        if not opt.sigInit then return false end
        opt.sigInit = false
        return true
    end
    if opt.sigInit and opt.lowBags == lb
        and opt.jBag == jBag and opt.jSlot == jSlot and opt.jVal == jVal and opt.jGuid == jGuid
        and opt.cRes == cRes and opt.cStage == cStage and opt.cRem == cRem and opt.cGuid == cGuid
        and opt.cBag == cBag and opt.cSlot == cSlot and opt.cGain == cGain
        and opt.oCount == oCount and opt.oGuid == oGuid and opt.oBag == oBag and opt.oSlot == oSlot
        and opt.oIcon == oIcon then
        return false
    end
    opt.sigInit = true
    opt.lowBags = lb
    opt.jBag, opt.jSlot, opt.jVal, opt.jGuid = jBag, jSlot, jVal, jGuid
    opt.cRes, opt.cStage, opt.cRem, opt.cGuid = cRes, cStage, cRem, cGuid
    opt.cBag, opt.cSlot, opt.cGain = cBag, cSlot, cGain
    opt.oCount, opt.oGuid, opt.oBag, opt.oSlot, opt.oIcon = oCount, oGuid, oBag, oSlot, oIcon
    return true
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

    if hudSigChanged(lowBags) or forceRefresh then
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

local function onCombineLeftClick(btn)
    local item = (btn and btn._target) or combineCand
    if not item or item.stage ~= "equip" then return end
    local slots = {}
    for i = 1, #combineSwap.slots do
        local s = combineSwap.slots[i]
        local cur = readEquippedSlot(s)
        if type(cur) == "table" and not ns.Tracker.IsCombineUseItem(cur.id) then
            slots[s] = cur
            combineSwap.last[s] = cur
        elseif cur == false and type(combineSwap.last[s]) == "table" then
            slots[s] = combineSwap.last[s]
        end
    end
    combineSwap.pending = {
        session = ns.db and ns.db.session or nil,
        resultID = item.resultID,
        useGuid = item.guid,
        useID = item.id,
        at = ns.Now(),
        slots = slots,
    }
end

local junkAct = { kind = "junk" }
local deAct = { kind = "disenchant" }
local combineSpec = {
    mode = "combine",
    theme = COMBINE_THEMES.equip,
    onLeftClick = onCombineLeftClick,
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
    refreshCombineStage(cand)
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    combineSpec.target = cand
    combineSpec.icon = cand.icon or COMBINE_ICON_FALLBACK
    combineSpec.frameless = hudCfg and hudCfg.frameless and true or false
    combineSpec.countText = nil
    if cand.stage == "equip" then
        combineSpec.theme = COMBINE_THEMES.equip
        combineSpec.label = L.HUD_COMBINE_EQUIP or "Equip sword"
        combineSpec.valText = "+" .. ns.FormatGold(cand.gain or 0, true)
        combineSpec.valCol = UI and UI.MoneyColor(cand.gain or 0, true) or nil
        combineSpec.macro = ("/use %d %d"):format(cand.bag, cand.slot)
        combineSpec.disabled = false
    elseif cand.stage == "cooldown" then
        combineSpec.theme = COMBINE_THEMES.cooldown
        combineSpec.label = L.HUD_COMBINE_NAME or "Combine"
        local rem = cand.cooldownRem
        if rem then
            local vt = opt.cdVal[rem]
            if not vt then vt = rem .. "s"; opt.cdVal[rem] = vt end
            combineSpec.valText = vt
        else
            combineSpec.valText = "…"
        end
        combineSpec.valCol = C and C.amber or nil
        combineSpec.macro = nil
        combineSpec.disabled = true
    else
        combineSpec.theme = COMBINE_THEMES.ready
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
    if ID.Blocked() or (ns.db and ns.db.run and ns.db.run.corpsePaused) then return nil end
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

    -- Priority 4: Open session-looted containers (clams, bags, lockboxes with hasLoot == true)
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
    invalidateCombineCache()
    opt.lastMerchantSeq = nil
    if pendingOpen and pendingOpen.session ~= ns.db.session then pendingOpen = nil end
    for guid, receipt in pairs(opened) do
        if receipt.session ~= ns.db.session then opened[guid] = nil end
    end
    if pendingDrop and pendingDrop.session ~= ns.db.session then pendingDrop = nil end
    if combineSwap.pending and ns.db and ns.db.session and combineSwap.pending.session ~= ns.db.session then
        combineSwap.pending = nil
    end
    BA.ScanHudActions(true)
    if merchantOpen then
        BA.RefreshMerchantButton()
    end
end

ns.On("SESSION_ITEMS_CHANGED", onDataChanged)
ns.On("PRICES_UPDATED", function()
    invalidateCombineCache()
    opt.lastMerchantSeq = nil
    if (cheapestJunk and isRuleProtected(cheapestJunk.id, cheapestJunk.key))
        or (junkRuleSkipped and scannedLowBags) then
        BA.ScanJunk()
        scannedLowBags = true
        ns.Emit("BAG_CONTEXT_CHANGED")
    end
    if combineCand then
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
    if merchantOpen then BA.RefreshMerchantButton() end
end)
-- The HUD reads the DE queue directly. A changed queue does not change
-- which containers can be opened or how much space is left in the bags.
ns.On("DISENCHANT_UPDATED", function()
    if merchantOpen then BA.RefreshMerchantButton() end
end)
ns.On("TRACKER_UPDATED", function()
    if combinePaused and ns.Tracker.CanProcessLoot() then BA.ScanCombine() end
    if not merchantOpen then return end
    if hasSessionContext() ~= lastMerchantSessionCtx then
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
        invalidateCombineCache()
        opt.lastMerchantSeq = nil
        snapshotEquippedWeapons()
        reconcileCombineRestore()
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
        local settled = false
        if awaitingSale then
            local s = settleSales(false)
            settled = s > 0
        end
        for guid, receipt in pairs(opened) do
            opened[guid] = finishConsumption(receipt, 1)
        end
        if pendingDrop then pendingDrop = finishConsumption(pendingDrop, pendingDrop.item.stackCount) end
        if BA.PrunePendingVendor() then ns.Disenchant.Scan() end
        BA.ScanHudActions()
        reconcileCombineRestore()
        if merchantOpen then
            local curSeq = ID.IsSnapshotFresh() and ID.SnapshotSeq and ID.SnapshotSeq() or nil
            if settled or awaitingSale or not curSeq or opt.lastMerchantSeq ~= curSeq then
                BA.RefreshMerchantButton()
            end
        end
    end)
    -- Lock and item-cache events can settle *after* the last delayed bag
    -- event. Coalesce bursts, and never retry a click from a callback.
    local function refreshActions()
        ns.Disenchant.Scan()
        BA.ScanHudActions()
    end
    local function refreshActionsLive()
        ns.Disenchant.Scan(true)
        BA.ScanHudActions()
    end
    local function refreshMerchantActions()
        refreshActions()
        BA.RefreshMerchantButton()
    end
    local function refreshMerchantActionsLive()
        refreshActionsLive()
        BA.RefreshMerchantButton()
    end
    local function onBagReady(refreshDE)
        invalidateCombineCache()
        opt.lastMerchantSeq = nil
        if merchantOpen then
            if hasSessionContext() then
                ID.WithBagScan(refreshDE and refreshMerchantActionsLive or refreshMerchantActions)
            else
                ID.Refresh()
                BA.RefreshMerchantButton()
            end
        elseif hasSessionContext() then
            ID.WithBagScan(refreshDE and refreshActionsLive or refreshActions)
        end
        reconcileCombineRestore()
    end
    local function queueRefresh()
        if unlockQueued or (not merchantOpen and not awaitingSale and not hasSessionContext()) then return end
        unlockQueued = true
        C_Timer.After(0, function()
            unlockQueued = false
            if awaitingSale then settleSales(false) end
            onBagReady(false)
        end)
    end
    ns.RegisterEvent("ITEM_LOCKED", function(_, bag, slot)
        if not awaitingSale or not ns.PlainNum(bag) or not ns.PlainNum(slot) then return end
        local item = awaitingSale[ID.GUID(bag, slot)]
        if item and item.bag == bag and item.slot == slot then item.sawLock = true end
    end)
    ns.RegisterEvent("ITEM_UNLOCKED", queueRefresh)
    ns.RegisterEvent("PLAYER_EQUIPMENT_CHANGED", function()
        invalidateCombineCache()
        opt.lastMerchantSeq = nil
        reconcileCombineRestore()
        if hasSessionContext() then
            -- Reconcile the equipped GUID before rebuilding the merchant list.
            if ns.Tracker.GetSessionCombineRecipes() then ID.Refresh() end
            BA.ScanHudActions(true)
            if merchantOpen then BA.RefreshMerchantButton() end
        end
        snapshotEquippedWeapons()
    end)
    ns.RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
        if not ns.PlainStr(unit) or unit ~= "player" or not ns.PlainNum(spellID) then return end
        armCombineRestore(nil, spellID)
    end)
    ns.RegisterEvent("EQUIPMENT_SETS_CHANGED", queueRefresh)
    ns.RegisterEvent("BAG_UPDATE_COOLDOWN", function()
        if not combineCand or not combineCand.equipSlot or inCombat() then return end
        if refreshCombineStage(combineCand) then ns.Emit("BAG_ACTIONS_UPDATED") end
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
        invalidateCombineCache()
        opt.lastMerchantSeq = nil
        ns.Disenchant.Scan()
        merchantOpen = true
        selected = {}
        soldThisVisit = 0
        BA.PrunePendingVendor()
        BA.RefreshMerchantButton()
    end)
    ns.RegisterEvent("MERCHANT_CLOSED", function()
        invalidateCombineCache()
        opt.lastMerchantSeq = nil
        closeMerchant()
        reconcileCombineRestore()
    end)
    local function onPayment()
        if not awaitingSale then return end
        settleSales(false)
        if merchantOpen and not awaitingSale then BA.RefreshMerchantButton() end
    end
    ns.RegisterEvent("PLAYER_MONEY", onPayment)
    ns.RegisterEvent("UPDATE_INVENTORY_DURABILITY", onPayment)
    ns.RegisterEvent("PLAYER_LEAVING_WORLD", function() awaitingSale, saleBalance, saleTimer = nil, nil, nil end)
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
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function() onBagReady(true) end)
end)
