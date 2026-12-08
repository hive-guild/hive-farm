-- BagActions.lua: Smart session vendor-sell button on MerchantFrame (12-slot buyback cap)
-- and priority-ordered context bag action (Drop Junk > Disenchant > Open Container) for WoW Forever 16001.
-- Load-time silent: creates zero frames and registers zero events until LOGIN_DATA / MERCHANT_SHOW.
local _, ns = ...

local BA = {}
ns.BagActions = BA

local MAX_SELL_BATCH = 12
local LOW_BAG_THRESHOLD = 2

local OPEN_THEME = {
    bg = { 0.08, 0.16, 0.23 },
    bgAlpha = 0.96,
    hoverBg = { 0.11, 0.22, 0.32 },
    border = { 0.30, 0.64, 1.00 },
    borderAlpha = 0.92,
    hoverBorder = { 0.50, 0.78, 1.00 },
    icon = "open",
    icoCol = { 0.52, 0.82, 1.00 },
    textCol = { 0.84, 0.94, 1.00 },
}

local merchantOpen = false
local merchantBtn = nil
local merchantQueue = {}
local merchantTotal = 0
local merchantBatchCount = 0
local merchantBatchValue = 0

local cheapestJunk = nil
local scannedLowBags = false
local openQueue = {}
local openCount = 0
local lastHudSig = ""
local pendingOpen = nil
local scanTooltip = nil

local function inCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown()
end

local function itemKey(link, itemID)
    if ns.Tracker and ns.Tracker.ItemKey then
        return ns.Tracker.ItemKey(link, itemID)
    end
    return link or tostring(itemID)
end

local function getItemClassID(itemLink, itemID)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if type(fn) ~= "function" then return nil end
    local ok, _, _, _, _, _, classID = pcall(fn, itemLink or itemID)
    if ok and ns.PlainNum(classID) then return classID end
    return nil
end

local function getSkipOpenMap()
    if not ns.db or type(ns.db.session) ~= "table" then return nil end
    if type(ns.db.session.skipOpen) ~= "table" then
        ns.db.session.skipOpen = {}
    end
    return ns.db.session.skipOpen
end

local function isSafeGray(meta, classID)
    return meta ~= nil and meta.quality == 0 and meta.bindType ~= 4 and classID ~= 12
end

local function stackOf(info)
    if info and ns.PlainNum(info.stackCount) and info.stackCount > 0 then
        return math.floor(info.stackCount)
    end
    return 1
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
-- #1 Smart Session Vendor Sell (strict rules + 12-slot buyback safety net)
-- ---------------------------------------------------------------------------
function BA.ScanMerchant()
    local cands = {}
    local totalVal = 0
    local batchVal = 0

    if not C_Container or type(C_Container.GetContainerNumSlots) ~= "function"
        or type(C_Container.GetContainerItemInfo) ~= "function" then
        merchantQueue, merchantTotal, merchantBatchCount, merchantBatchValue = cands, 0, 0, 0
        return cands, 0, 0, 0
    end

    local session = ns.db and ns.db.session
    local sessionItems = type(session) == "table" and session.items or nil
    local baseline = type(session) == "table" and type(session.baselineSlots) == "table" and session.baselineSlots or nil
    local vendorOverrides = ns.db and ns.db.prices and type(ns.db.prices.vendorOverrides) == "table"
        and ns.db.prices.vendorOverrides or nil
    local usedPerKey = {}
    local maxBag = tonumber(NUM_BAG_SLOTS) or 4

    for bag = 0, maxBag do
        local okN, numSlots = pcall(C_Container.GetContainerNumSlots, bag)
        if okN and ns.PlainNum(numSlots) and numSlots > 0 then
            for slot = 1, numSlots do
                local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if okI and type(info) == "table" and ns.PlainNum(info.itemID) and not info.isLocked then
                    local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
                    local meta = ns.Prices and ns.Prices.GetItemMeta and ns.Prices.GetItemMeta(link, info.itemID)
                    local classID = getItemClassID(link, info.itemID)
                    local sellPrice = meta and meta.sellPrice or 0

                    if meta and sellPrice > 0 and meta.bindType ~= 4 and classID ~= 12 then
                        local count = stackOf(info)
                        local key = itemKey(link, info.itemID)
                        local eligible = false
                        local isGray = (meta.quality == 0)

                        if isGray then
                            -- Rule 1: Gray junk is always sellable (even if not in session.items)
                            eligible = true
                        elseif meta.quality > 0 and meta.quality < 4 and type(sessionItems) == "table" then
                            -- Rule 2: Strictly session-looted VND/forced/override items (never Epics, never baseline/merged, never DE)
                            local sessEntry = key and sessionItems[key] or nil
                            local isBaselineSlot = baseline and (baseline[bag .. ":" .. slot] == key)
                            if sessEntry and not isBaselineSlot then
                                local allowed = sessEntry.count or 0
                                local used = usedPerKey[key] or 0
                                local hasOverride = (vendorOverrides ~= nil and vendorOverrides[info.itemID] == true)
                                local isEquippable = (classID == 2 or classID == 4)
                                local isRareBoE = (meta.quality == 3) and (meta.bindType ~= 1) and (not info.isBound)
                                -- Non-gear is only auto-sold via persistent Shift-click (vendorOverrides).
                                -- Gear with stale AH fallback or Rare BoEs are never auto-sold unless explicitly marked.
                                local autoGearVendor = isEquippable and (sessEntry.source == "VND")
                                    and (not sessEntry.stale) and (not isRareBoE)
                                local isVendor = hasOverride
                                    or (isEquippable and sessEntry.forcedVendor == true)
                                    or autoGearVendor
                                local isDE = ns.Disenchant and ns.Disenchant.GetCandidate
                                    and (ns.Disenchant.GetCandidate(key) ~= nil)
                                if isVendor and not isDE and count <= (allowed - used) then
                                    usedPerKey[key] = used + count
                                    eligible = true
                                end
                            end
                        end

                        if eligible then
                            local val = sellPrice * count
                            cands[#cands + 1] = {
                                bag = bag,
                                slot = slot,
                                key = key,
                                link = link,
                                id = info.itemID,
                                name = meta.name or ("Item #" .. tostring(info.itemID)),
                                quality = meta.quality,
                                icon = meta.icon or 134400,
                                stackCount = count,
                                unitPrice = sellPrice,
                                totalValue = val,
                                isGray = isGray,
                            }
                            totalVal = totalVal + val
                        end
                    end
                end
            end
        end
    end

    if #cands > 1 then
        table.sort(cands, function(a, b)
            if a.isGray ~= b.isGray then return a.isGray end
            if a.totalValue ~= b.totalValue then return a.totalValue > b.totalValue end
            if a.bag ~= b.bag then return a.bag < b.bag end
            return a.slot < b.slot
        end)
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

function BA.GetMerchantQueue()
    return merchantQueue, merchantTotal, merchantBatchCount, merchantBatchValue
end

function BA.IsMerchantOpen()
    return merchantOpen
end

function BA.ShowMerchantTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local C = ns.UI and ns.UI.COLOR
    if not tip or not owner or not L or not C then return end
    tip:SetOwner(owner, "ANCHOR_TOP")
    tip:ClearLines()
    tip:AddLine(L.MERCHANT_SELL_TIP_TITLE, C.gold[1], C.gold[2], C.gold[3])
    if inCombat() then
        tip:AddLine(L.MERCHANT_SELL_TIP_COMBAT, C.amber[1], C.amber[2], C.amber[3], true)
    elseif merchantBatchCount > 0 then
        local shown = math.min(merchantBatchCount, 10)
        for i = 1, shown do
            local c = merchantQueue[i]
            local qr, qg, qb = ns.UI.QualityColor(c.quality)
            local qty = (c.stackCount and c.stackCount > 1) and (" x" .. c.stackCount) or ""
            if tip.AddDoubleLine then
                tip:AddDoubleLine(
                    (c.name or "Item") .. qty,
                    ns.FormatGold(c.totalValue, true),
                    qr, qg, qb, C.goldCoin[1], C.goldCoin[2], C.goldCoin[3]
                )
            else
                tip:AddLine((c.name or "Item") .. qty .. " · " .. ns.FormatGold(c.totalValue, true), qr, qg, qb)
            end
        end
        if merchantBatchCount > shown then
            tip:AddLine(L.MERCHANT_SELL_TIP_MORE:format(merchantBatchCount - shown), C.text3[1], C.text3[2], C.text3[3])
        end
        tip:AddLine(L.MERCHANT_SELL_TIP_TOTAL:format(
            merchantBatchCount, ns.FormatGold(merchantBatchValue, true)
        ), C.text[1], C.text[2], C.text[3])
        if #merchantQueue > MAX_SELL_BATCH then
            tip:AddLine(L.MERCHANT_SELL_TIP_CAP:format(#merchantQueue - MAX_SELL_BATCH), C.amber[1], C.amber[2], C.amber[3], true)
        end
    end
    tip:Show()
end

local function paintMerchantBtn(btn, hover)
    local UI = ns.UI
    local C = UI.COLOR
    if btn._disabled then
        UI.SetColor(btn.bg, C.void, 0.85)
        btn.border:SetColor(C.edge, 0.65)
        btn.label:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 0.55)
        btn.ico:SetAlpha(0.45)
    else
        UI.SetColor(btn.bg, hover and C.stone3 or C.night, hover and 0.98 or 0.95)
        btn.border:SetColor(hover and C.gold or C.itemEdge, hover and 1 or 0.90)
        local tc = hover and C.white or C.gold
        btn.label:SetTextColor(tc[1], tc[2], tc[3], 1)
        btn.ico:SetAlpha(1)
    end
end

local function ensureMerchantButton()
    if merchantBtn then return merchantBtn end
    local mf = _G.MerchantFrame
    if not mf or type(CreateFrame) ~= "function" then return nil end

    local UI = ns.UI
    local C = UI.COLOR
    local w, h = 332, 26
    local btn = CreateFrame("Button", "HIVEFarmMerchantSellBtn", mf)
    btn:SetSize(w, h)
    btn:SetPoint("BOTTOMLEFT", mf, "TOPLEFT", 2, 4)
    btn:SetFrameStrata("HIGH")
    btn:Hide()

    btn.keyline = UI.OuterKeyline(btn, 0.85)
    btn.bg = btn:CreateTexture(nil, "BACKGROUND")
    btn.bg:SetAllPoints(btn)
    btn.sheen = UI.AddSheen(btn, 14)
    btn.border = UI.Border(btn, C.itemEdge, 0.90)

    btn.ico = UI.Unsnap(btn:CreateTexture(nil, "ARTWORK"))
    btn.ico:SetSize(16, 16)
    ns.Media.SetIcon(btn.ico, "coins")
    btn.ico:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)

    btn.label = UI.Text(btn, 12, C.gold, "strong")
    btn._width = w
    btn._disabled = false

    function btn:SetLabelText(text)
        local t = text or ""
        self.label:SetText(t)
        local rawW = self.label.GetStringWidth and self.label:GetStringWidth() or 0
        local estW = (rawW and rawW > 0) and rawW or (#t * 6.5)
        local tw = math.max(20, math.ceil(estW))
        local total = 16 + 7 + tw
        local startX = math.max(8, math.floor(((self._width or w) - total) / 2))
        self.ico:ClearAllPoints()
        self.ico:SetPoint("LEFT", self, "LEFT", startX, 0)
        self.label:ClearAllPoints()
        self.label:SetPoint("LEFT", self.ico, "RIGHT", 7, 0)
    end

    function btn:SetSoftDisabled(dis)
        self._disabled = dis and true or false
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
    btn:SetScript("OnClick", function()
        BA.SellBatch()
    end)

    if mf.HookScript then
        mf:HookScript("OnHide", function()
            merchantOpen = false
            btn:Hide()
        end)
    end

    merchantBtn = btn
    return btn
end

function BA.RefreshMerchantButton()
    if not merchantOpen then
        if merchantBtn then merchantBtn:Hide() end
        return false
    end
    local _, _, batchCount, batchVal = BA.ScanMerchant()
    if batchCount <= 0 then
        if merchantBtn then merchantBtn:Hide() end
        return false
    end
    local btn = ensureMerchantButton()
    if not btn then return false end
    local L = ns.L
    btn:SetLabelText(L.MERCHANT_SELL_BTN:format(batchCount, ns.FormatGold(batchVal, true)))
    btn:SetSoftDisabled(inCombat())
    btn:Show()
    return true
end

function BA.SellBatch()
    if inCombat() or not merchantOpen then return 0, 0 end
    if not C_Container or type(C_Container.UseContainerItem) ~= "function" then
        return 0, 0
    end
    local cands = BA.ScanMerchant()
    local limit = math.min(#cands, MAX_SELL_BATCH)
    local sold, soldValue = 0, 0
    for i = 1, limit do
        local c = cands[i]
        local ok = pcall(C_Container.UseContainerItem, c.bag, c.slot)
        if ok then
            sold = sold + 1
            soldValue = soldValue + (c.totalValue or 0)
        end
    end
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
    local best = nil
    if not C_Container or type(C_Container.GetContainerNumSlots) ~= "function"
        or type(C_Container.GetContainerItemInfo) ~= "function" then
        cheapestJunk = nil
        return nil
    end

    local maxBag = tonumber(NUM_BAG_SLOTS) or 4
    for bag = 0, maxBag do
        local okN, numSlots = pcall(C_Container.GetContainerNumSlots, bag)
        if okN and ns.PlainNum(numSlots) and numSlots > 0 then
            for slot = 1, numSlots do
                local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if okI and type(info) == "table" and ns.PlainNum(info.itemID) and not info.isLocked then
                    local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
                    local meta = ns.Prices and ns.Prices.GetItemMeta and ns.Prices.GetItemMeta(link, info.itemID)
                    local classID = getItemClassID(link, info.itemID)
                    if isSafeGray(meta, classID) then
                        local count = stackOf(info)
                        local unitPrice = meta.sellPrice or 0
                        local totalVal = unitPrice * count
                        if not best or totalVal < best.totalValue then
                            best = {
                                bag = bag,
                                slot = slot,
                                id = info.itemID,
                                link = link,
                                name = meta.name or ("Item #" .. tostring(info.itemID)),
                                quality = 0,
                                stackCount = count,
                                unitPrice = unitPrice,
                                totalValue = totalVal,
                            }
                        end
                    end
                end
            end
        end
    end

    cheapestJunk = best
    return best
end

function BA.GetCheapestJunk()
    return cheapestJunk
end

function BA.DropJunk(cand)
    if inCombat() then return false, "combat" end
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
    if not okI or type(info) ~= "table" or not ns.PlainNum(info.itemID) or info.isLocked then
        BA.ScanHudActions()
        return false, "changed"
    end
    if ns.PlainNum(target.id) and info.itemID ~= target.id then
        BA.ScanHudActions()
        return false, "changed"
    end
    local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
    local meta = ns.Prices and ns.Prices.GetItemMeta and ns.Prices.GetItemMeta(link, info.itemID)
    local classID = getItemClassID(link, info.itemID)
    if not isSafeGray(meta, classID) then
        BA.ScanHudActions()
        return false, "unsafe"
    end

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
    local C = ns.UI and ns.UI.COLOR
    if not tip or not owner or not L or not C then return end
    tip:SetOwner(owner, "ANCHOR_TOP")
    tip:ClearLines()
    tip:AddLine(L.JUNK_TIP_TITLE, C.amber[1], C.amber[2], C.amber[3])
    if inCombat() then
        tip:AddLine(L.JUNK_TIP_COMBAT, C.amber[1], C.amber[2], C.amber[3], true)
    elseif cheapestJunk then
        local qr, qg, qb = ns.UI.QualityColor(0)
        local qty = (cheapestJunk.stackCount and cheapestJunk.stackCount > 1) and (" x" .. cheapestJunk.stackCount) or ""
        tip:AddLine(L.JUNK_TIP_ITEM:format((cheapestJunk.name or "Item") .. qty, ns.FormatGold(cheapestJunk.totalValue or 0, true)), qr, qg, qb)
        tip:AddLine(L.JUNK_TIP_CLICK, C.text3[1], C.text3[2], C.text3[3], true)
    end
    tip:Show()
end

function BA.ScanOpenables()
    local q = {}
    local total = 0

    local session = ns.db and ns.db.session
    local sessionItems = type(session) == "table" and session.items or nil
    if type(sessionItems) ~= "table"
        or not next(sessionItems)
        or not C_Container
        or type(C_Container.GetContainerNumSlots) ~= "function"
        or type(C_Container.GetContainerItemInfo) ~= "function" then
        openQueue, openCount = q, 0
        return q, 0
    end

    local skips = getSkipOpenMap() or {}
    local baseline = type(session.baselineSlots) == "table" and session.baselineSlots or nil
    local usedPerKey = {}
    local maxBag = tonumber(NUM_BAG_SLOTS) or 4

    for bag = 0, maxBag do
        local okN, numSlots = pcall(C_Container.GetContainerNumSlots, bag)
        if okN and ns.PlainNum(numSlots) and numSlots > 0 then
            for slot = 1, numSlots do
                local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if okI and type(info) == "table" and ns.PlainNum(info.itemID)
                    and not info.isLocked and info.hasLoot == true then
                    local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
                    local key = itemKey(link, info.itemID)
                    local sessEntry = key and sessionItems[key] or nil
                    local isBaselineSlot = baseline and (baseline[bag .. ":" .. slot] == key)
                    local allowed = sessEntry and (sessEntry.count or 0) or 0
                    local used = usedPerKey[key] or 0
                    local count = stackOf(info)

                    if sessEntry and not isBaselineSlot and not skips[key]
                        and count <= (allowed - used) and not isContainerLocked(bag, slot) then
                        local meta = ns.Prices and ns.Prices.GetItemMeta and ns.Prices.GetItemMeta(link, info.itemID)
                        usedPerKey[key] = used + count
                        total = total + count
                        q[#q + 1] = {
                            bag = bag,
                            slot = slot,
                            key = key,
                            link = link,
                            id = info.itemID,
                            name = (meta and meta.name) or sessEntry.name or ("Item #" .. tostring(info.itemID)),
                            quality = (meta and meta.quality) or sessEntry.quality or 1,
                            icon = (meta and meta.icon) or sessEntry.icon or 134400,
                            stackCount = count,
                        }
                    end
                end
            end
        end
    end

    openQueue = q
    openCount = total
    return q, total
end

function BA.GetOpenQueue()
    return openQueue, openCount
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
    local C = ns.UI and ns.UI.COLOR
    local cand = openQueue[1]
    if not tip or not owner or not L or not C then return end
    tip:SetOwner(owner, "ANCHOR_TOP")
    tip:ClearLines()
    tip:AddLine(L.OPEN_TIP_TITLE, C.sky[1], C.sky[2], C.sky[3])
    if inCombat() then
        tip:AddLine(L.OPEN_TIP_COMBAT, C.amber[1], C.amber[2], C.amber[3], true)
    elseif cand then
        local qr, qg, qb = ns.UI.QualityColor(cand.quality)
        tip:AddLine(L.DE_TIP_NEXT:format(cand.name or "Item"), qr, qg, qb)
        if openCount > 1 then
            tip:AddLine(L.OPEN_TIP_COUNT:format(openCount), C.text2[1], C.text2[2], C.text2[3])
        end
        tip:AddLine(L.OPEN_TIP_CLICK, C.text3[1], C.text3[2], C.text3[3], true)
    end
    tip:Show()
end

local function hudSignature(lowBags)
    local j = lowBags and cheapestJunk or nil
    local o = openQueue[1]
    if not j and not o then return "" end
    return ("%s|%d:%d:%d|%d:%s:%d:%d"):format(
        lowBags and "1" or "0",
        j and j.bag or -1, j and j.slot or -1, j and j.totalValue or -1,
        openCount, o and o.key or "", o and o.bag or -1, o and o.slot or -1
    )
end

function BA.ScanHudActions()
    local free = freeSlots()
    local lowBags = (free ~= nil and free <= LOW_BAG_THRESHOLD)
    if lowBags then
        BA.ScanJunk()
        scannedLowBags = true
    else
        cheapestJunk = nil
        scannedLowBags = false
    end
    BA.ScanOpenables()

    local sig = hudSignature(lowBags)
    if sig ~= lastHudSig then
        lastHudSig = sig
        ns.Emit("BAG_ACTIONS_UPDATED")
    end
end

function BA.GetHudAction()
    local hudCfg = ns.db and ns.db.hud
    local allowBagActions = not hudCfg or (hudCfg.showBagActions ~= false)
    local allowDE = not hudCfg or (hudCfg.showDisenchant ~= false)

    -- Priority 1: Drop cheapest gray junk when free bag slots <= 2
    if allowBagActions then
        local free = freeSlots()
        if free ~= nil and free <= LOW_BAG_THRESHOLD then
            if not scannedLowBags then
                BA.ScanJunk()
                scannedLowBags = true
            end
            if cheapestJunk then
                return {
                    kind = "junk",
                    item = cheapestJunk,
                }
            end
        end
    end

    -- Priority 2: 1-Click Disenchant (Enchanter with profitable session gear)
    if allowDE and ns.Disenchant and ns.Disenchant.GetQueue then
        local deQ, deGain = ns.Disenchant.GetQueue()
        if #deQ > 0 then
            return {
                kind = "disenchant",
                item = deQ[1],
                count = #deQ,
                gain = deGain,
            }
        end
    end

    -- Priority 3: Open session-looted containers (clams, bags, lockboxes with hasLoot == true)
    local nextOpen = allowBagActions and openQueue[1] or nil
    if nextOpen and openCount > 0 then
        local L = ns.L
        return {
            kind = "open",
            item = nextOpen,
            count = openCount,
            spec = {
                mode = "open",
                macro = ("/use %d %d"):format(nextOpen.bag, nextOpen.slot),
                targetKey = nextOpen.key,
                label = L.HUD_OPEN_BTN:format(openCount),
                theme = OPEN_THEME,
                onLeftClick = function(btn)
                    if btn and btn._targetKey then
                        pendingOpen = { key = btn._targetKey, at = ns.Now() }
                    end
                end,
                onRightClick = BA.SkipNextOpen,
                onTooltip = BA.ShowOpenTooltip,
            },
        }
    end

    return nil
end

local function onDataChanged()
    BA.ScanHudActions()
    if merchantOpen then
        BA.RefreshMerchantButton()
    end
end

ns.On("SESSION_ITEMS_CHANGED", onDataChanged)
ns.On("PRICES_UPDATED", onDataChanged)
ns.On("DISENCHANT_UPDATED", onDataChanged)

ns.On("LOGIN_DATA", function()
    ns.RegisterEvent("PLAYER_ENTERING_WORLD", function()
        BA.ScanHudActions()
    end)
    ns.RegisterEvent("BAG_UPDATE_DELAYED", function()
        BA.ScanHudActions()
        if merchantOpen then
            BA.RefreshMerchantButton()
        end
    end)
    ns.RegisterEvent("MERCHANT_SHOW", function()
        merchantOpen = true
        BA.RefreshMerchantButton()
    end)
    ns.RegisterEvent("MERCHANT_CLOSED", function()
        merchantOpen = false
        if merchantBtn then merchantBtn:Hide() end
    end)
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
            local key = pendingOpen.key
            pendingOpen = nil
            BA.SkipOpen(key)
        end
    end)
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
        if merchantOpen then BA.RefreshMerchantButton() end
    end)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
        if merchantOpen then BA.RefreshMerchantButton() end
    end)
end)
