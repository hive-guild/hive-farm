-- BagActions.lua: Smart session vendor-sell button on MerchantFrame (12-slot buyback cap)
-- and priority-ordered context bag action (Drop Junk > Disenchant > Open Container) for WoW Forever 16001.
-- Load-time silent: creates zero frames and registers zero events until LOGIN_DATA / MERCHANT_SHOW.
local _, ns = ...

local BA = {}
ns.BagActions = BA

local MAX_SELL_BATCH = 12
local LOW_BAG_THRESHOLD = 2

local MERCHANT_ICON_FALLBACK = "Interface\\Icons\\INV_Misc_Coin_01"
local OPEN_ICON_FALLBACK = "Interface\\Icons\\INV_Box_01"
local JUNK_ICON_FALLBACK = "Interface\\Icons\\INV_Misc_Bag_08"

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
local soldDuringMerchantVisit = false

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

local function getItemClassInfo(itemLink, itemID)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if type(fn) ~= "function" then return nil, nil end
    local ok, _, _, _, _, _, classID, subClassID = pcall(fn, itemLink or itemID)
    if ok then
        return ns.PlainNum(classID) and classID or nil, ns.PlainNum(subClassID) and subClassID or nil
    end
    return nil, nil
end

local function getItemClassID(itemLink, itemID)
    local cid = getItemClassInfo(itemLink, itemID)
    return cid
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
local function getPendingVendor(create)
    if not ns.db then return nil end
    if type(ns.db.pendingVendor) ~= "table" then
        if not create then return nil end
        ns.db.pendingVendor = {}
    end
    local ck = ns.CharKey()
    local tbl = ns.db.pendingVendor[ck]
    if type(tbl) ~= "table" then
        if not create then return nil end
        tbl = {}
        ns.db.pendingVendor[ck] = tbl
    end
    return tbl
end

local function cursorBusy()
    if type(CursorHasItem) == "function" then
        local ok, has = pcall(CursorHasItem)
        if ok and has then return true end
    end
    return false
end

function BA.PrunePendingVendor()
    local pv = getPendingVendor(false)
    if not pv or not next(pv) then return end
    if cursorBusy() then return end
    if not C_Container or type(C_Container.GetContainerNumSlots) ~= "function"
        or type(C_Container.GetContainerItemInfo) ~= "function" then
        return
    end

    local inBags = {}
    local maxBag = tonumber(NUM_BAG_SLOTS) or 4
    for bag = 0, maxBag do
        local okN, numSlots = pcall(C_Container.GetContainerNumSlots, bag)
        if okN and ns.PlainNum(numSlots) and numSlots > 0 then
            for slot = 1, numSlots do
                local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if okI and type(info) == "table" and ns.PlainNum(info.itemID) then
                    local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
                    local key = itemKey(link, info.itemID)
                    local entry = key and pv[key] or nil
                    if entry then
                        local prot = entry.protectedSlots and entry.protectedSlots[bag .. ":" .. slot]
                        if not prot then
                            inBags[key] = (inBags[key] or 0) + stackOf(info)
                        end
                    end
                end
            end
        end
    end

    for key, entry in pairs(pv) do
        local avail = inBags[key] or 0
        if avail <= 0 then
            pv[key] = nil
        elseif type(entry) ~= "table" or not ns.PlainNum(entry.count) or entry.count <= 0 then
            pv[key] = nil
        elseif entry.count > avail then
            entry.count = avail
        end
    end
end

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
    local pendingTbl = getPendingVendor(false)
    local usedSession = {}
    local usedPending = {}
    local maxBag = tonumber(NUM_BAG_SLOTS) or 4

    for bag = 0, maxBag do
        local okN, numSlots = pcall(C_Container.GetContainerNumSlots, bag)
        if okN and ns.PlainNum(numSlots) and numSlots > 0 then
            for slot = 1, numSlots do
                local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if okI and type(info) == "table" and ns.PlainNum(info.itemID) and not info.isLocked then
                    local link = ns.PlainStr(info.hyperlink) and info.hyperlink or nil
                    local meta = ns.Prices and ns.Prices.GetItemMeta and ns.Prices.GetItemMeta(link, info.itemID)
                    local classID, subClassID = getItemClassInfo(link, info.itemID)
                    if not classID and meta then classID = meta.classID end
                    if subClassID == nil and meta then subClassID = meta.subClassID end
                    local sellPrice = meta and meta.sellPrice or 0

                    if meta and sellPrice > 0 and meta.bindType ~= 4 and classID ~= 12 then
                        local count = stackOf(info)
                        local key = itemKey(link, info.itemID)
                        local slotKey = bag .. ":" .. slot
                        local eligible = false
                        local fromSession = false
                        local fromPending = false
                        local isGray = (meta.quality == 0)
                        local isBoP = (meta.bindType == 1) or (info.isBound == true)

                        if isGray then
                            -- Rule 1: Gray junk is always sellable (even if not in session.items)
                            eligible = true
                        elseif meta.quality > 0 and meta.quality < 4 then
                            local isDE = ns.Disenchant and ns.Disenchant.GetCandidate
                                and (ns.Disenchant.GetCandidate(key) ~= nil)
                            -- Rule 2: Active session vendor drops (never Epics, never baseline/merged, never DE)
                            if type(sessionItems) == "table" then
                                local sessEntry = key and sessionItems[key] or nil
                                local isBaselineSlot = baseline and (baseline[slotKey] == key)
                                if sessEntry and not isBaselineSlot then
                                    local allowed = sessEntry.count or 0
                                    local used = usedSession[key] or 0
                                    local hasOverride = (vendorOverrides ~= nil and vendorOverrides[info.itemID] == true)
                                    local isEquippable = (classID == 2 or classID == 4)
                                    local isRareBoE = (meta.quality == 3) and (not isBoP)
                                    local isEnchanter = ns.Disenchant and ns.Disenchant.IsEnchanter
                                        and ns.Disenchant.IsEnchanter()
                                    local nonEnchanterBoPDE = isBoP and (not isEnchanter)
                                        and (sessEntry.source == "ATR-DE" or sessEntry.source == "TSM-DE")
                                    -- Gear with stale AH fallback or Rare BoEs are never auto-sold unless explicitly marked.
                                    -- Non-Enchanters can neither trade nor DE BoP gear, so session BoP gear is always sellable.
                                    local autoGearVendor = isEquippable
                                        and (sessEntry.source == "VND" or nonEnchanterBoPDE)
                                        and (not sessEntry.stale) and (not isRareBoE)
                                    -- Non-gear: common/uncommon/rare non-BoP recipes (classID 9, quality <= 3) and white/green Misc->Junk
                                    -- (classID 15, subClassID 0, quality <= 2) are only auto-sold when a FRESH AH price explicitly
                                    -- confirms they are at or negligibly above vendor floor (never on missing/stale scans or Epics/Trade Goods).
                                    local eligibleNonGear = ((classID == 9) and (meta.quality <= 3))
                                        or ((classID == 15) and (subClassID == 0) and (meta.quality <= 2))
                                    local confirmedAHVendor = (not isEquippable) and (not isBoP)
                                        and eligibleNonGear and (not info.hasLoot)
                                        and (sessEntry.source == "VND") and (not sessEntry.stale)
                                        and ns.Prices and ns.Prices.IsConfirmedVendor
                                        and ns.Prices.IsConfirmedVendor(link, info.itemID)
                                    local isVendor = hasOverride
                                        or (isEquippable and sessEntry.forcedVendor == true)
                                        or autoGearVendor
                                        or confirmedAHVendor
                                    if isVendor and not isDE and count <= (allowed - used) then
                                        usedSession[key] = used + count
                                        eligible = true
                                        fromSession = true
                                    end
                                end
                            end

                            -- Rule 3: Saved vendor drops from ended farm sessions (stays queued until sold or gone)
                            if not eligible and pendingTbl and key then
                                local pvEntry = pendingTbl[key]
                                if type(pvEntry) == "table" and ns.PlainNum(pvEntry.count) and pvEntry.count > 0 then
                                    local isProt = pvEntry.protectedSlots and pvEntry.protectedSlots[slotKey]
                                    local usedP = usedPending[key] or 0
                                    if not isProt and not isDE and count <= (pvEntry.count - usedP) then
                                        usedPending[key] = usedP + count
                                        eligible = true
                                        fromPending = true
                                    end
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
                                isBoP = isBoP,
                                fromSession = fromSession,
                                fromPending = fromPending,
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

-- Called right before Tracker.ResetSession clears session.items so farmed vendor loot
-- (including dungeon BoP Blues) stays queued on the merchant Sell button after the session ends.
function BA.PersistSessionVendorLoot()
    local cands = BA.ScanMerchant()
    local session = ns.db and ns.db.session
    local baseline = type(session) == "table" and type(session.baselineSlots) == "table" and session.baselineSlots or nil
    local pendingSlots = {}
    for i = 1, #cands do
        if cands[i].fromPending then
            pendingSlots[cands[i].bag .. ":" .. cands[i].slot] = true
        end
    end
    local added = 0
    local pv = nil
    for i = 1, #cands do
        local c = cands[i]
        if c.fromSession and not c.isGray and c.key then
            pv = pv or getPendingVendor(true)
            if pv then
                local entry = pv[c.key]
                if type(entry) ~= "table" then
                    entry = { count = 0, id = c.id, protectedSlots = {} }
                    pv[c.key] = entry
                end
                entry.count = (entry.count or 0) + (c.stackCount or 1)
                if baseline then
                    if type(entry.protectedSlots) ~= "table" then entry.protectedSlots = {} end
                    for slotKey, baseKey in pairs(baseline) do
                        if baseKey == c.key and not pendingSlots[slotKey] then
                            entry.protectedSlots[slotKey] = true
                        end
                    end
                end
                added = added + (c.stackCount or 1)
            end
        end
    end
    BA.PrunePendingVendor()
    return added
end

function BA.GetMerchantQueue()
    return merchantQueue, merchantTotal, merchantBatchCount, merchantBatchValue
end

function BA.IsMerchantOpen()
    return merchantOpen
end

local function hasSessionContext()
    local s = ns.db and ns.db.session
    if type(s) ~= "table" then return false end
    if s.running == true or s.startedAt ~= nil then return true end
    return type(s.items) == "table" and next(s.items) ~= nil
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
    UI.TipHeader(tip, L.MERCHANT_SELL_BTN, C.gold, rightTag, rightCol, chatIcon, false)
    if inCombat() then
        tip:AddLine(L.MERCHANT_SELL_TIP_COMBAT, C.amber[1], C.amber[2], C.amber[3], true)
    elseif merchantBatchCount > 0 then
        local shown = math.min(merchantBatchCount, MAX_SELL_BATCH)
        local rareBoPCount = 0
        for i = 1, shown do
            local c = merchantQueue[i]
            local qr, qg, qb = UI.QualityTextColor(c.quality)
            local qty = (c.stackCount and c.stackCount > 1) and (" " .. c.stackCount .. "×") or ""
            local bopTag = (c.isBoP and (c.quality or 0) >= 2) and " |cff9ca6b8(BoP)|r" or ""
            if c.isBoP and c.quality == 3 then
                rareBoPCount = rareBoPCount + 1
            end
            local itemLeft = UI.TipIcon(c.icon or 134400, true) .. (c.name or "Item") .. qty .. bopTag
            UI.TipRow(tip, itemLeft, ns.FormatGold(c.totalValue, true), { qr, qg, qb }, UI.MoneyColor(c.totalValue, false))
        end
        if merchantBatchCount > shown then
            tip:AddLine(L.MERCHANT_SELL_TIP_MORE:format(merchantBatchCount - shown), C.text3[1], C.text3[2], C.text3[3])
        end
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
    elseif hasSessionContext() or soldDuringMerchantVisit then
        tip:AddLine(L.MERCHANT_SELL_TIP_EMPTY, C.okText[1], C.okText[2], C.okText[3], true)
    else
        tip:AddLine(L.MERCHANT_SELL_TIP_NO_SESSION, C.text2[1], C.text2[2], C.text2[3], true)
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
        local tc = hover and C.white or C.text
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
    btn:SetScript("OnClick", function()
        BA.SellBatch()
    end)

    if mf.HookScript then
        mf:HookScript("OnHide", function()
            merchantOpen = false
            soldDuringMerchantVisit = false
            btn:Hide()
        end)
    end

    merchantBtn = btn
    return btn
end

function BA.RefreshMerchantButton()
    if not merchantOpen then
        lastMerchantSessionCtx = nil
        if merchantBtn then merchantBtn:Hide() end
        return false
    end
    local _, _, batchCount, batchVal = BA.ScanMerchant()
    local btn = ensureMerchantButton()
    if not btn then return false end
    local L = ns.L
    local hasSess = hasSessionContext()
    lastMerchantSessionCtx = hasSess
    if batchCount <= 0 then
        local isDone = hasSess or soldDuringMerchantVisit
        local status = isDone and L.MERCHANT_SELL_EMPTY_DONE or L.MERCHANT_SELL_EMPTY_IDLE
        btn:SetEmpty(L.MERCHANT_SELL_BTN, status, isDone)
        btn:SetSoftDisabled(true, false)
        btn:Show()
        return false
    end
    btn:SetOffer(
        L.MERCHANT_SELL_BTN,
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

function BA.SellBatch()
    if inCombat() or not merchantOpen then return 0, 0 end
    if not C_Container or type(C_Container.UseContainerItem) ~= "function" then
        return 0, 0
    end
    local cands = BA.ScanMerchant()
    local limit = math.min(#cands, MAX_SELL_BATCH)
    local pv = getPendingVendor(false)
    local sold, soldValue = 0, 0
    for i = 1, limit do
        local c = cands[i]
        local ok = pcall(C_Container.UseContainerItem, c.bag, c.slot)
        if ok then
            sold = sold + 1
            soldValue = soldValue + (c.totalValue or 0)
            if c.fromPending and pv and c.key and type(pv[c.key]) == "table" then
                pv[c.key].count = (pv[c.key].count or 0) - (c.stackCount or 1)
                if pv[c.key].count <= 0 then
                    pv[c.key] = nil
                end
            end
        end
    end
    if sold > 0 then
        soldDuringMerchantVisit = true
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
                                icon = resolveItemIcon(info, meta, nil, (ns.Media and ns.Media.ICON_JUNK) or JUNK_ICON_FALLBACK),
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
        tip:AddLine(L.JUNK_TIP_CLICK, C.text2[1], C.text2[2], C.text2[3], true)
        UI.TipSpacer(tip)
        UI.TipHint(tip, L.TIP_KEY_LCLICK or "Left-click", L.TIP_ACT_DELETE_JUNK or "Delete gray stack")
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
                            icon = resolveItemIcon(info, meta, sessEntry, (ns.Media and ns.Media.ICON_OPEN) or OPEN_ICON_FALLBACK),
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

local function hudSignature(lowBags)
    local j = lowBags and cheapestJunk or nil
    local o = openQueue[1]
    if not j and not o then return "" end
    return ("%s|%d:%d:%d:%s|%d:%s:%d:%d:%s"):format(
        lowBags and "1" or "0",
        j and j.bag or -1, j and j.slot or -1, j and j.totalValue or -1, tostring(j and j.icon or ""),
        openCount, o and o.key or "", o and o.bag or -1, o and o.slot or -1, tostring(o and o.icon or "")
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
                label = L.HUD_OPEN_NAME or "Open",
                countText = ("%d×"):format(openCount),
                icon = nextOpen.icon or (ns.Media and ns.Media.ICON_OPEN) or OPEN_ICON_FALLBACK,
                theme = OPEN_THEME,
                frameless = hudCfg and hudCfg.frameless and true or false,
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
    ns.RegisterEvent("BAG_UPDATE_DELAYED", function()
        BA.PrunePendingVendor()
        BA.ScanHudActions()
        if merchantOpen then
            BA.RefreshMerchantButton()
        end
    end)
    ns.RegisterEvent("MERCHANT_SHOW", function()
        merchantOpen = true
        soldDuringMerchantVisit = false
        BA.PrunePendingVendor()
        BA.RefreshMerchantButton()
    end)
    ns.RegisterEvent("MERCHANT_CLOSED", function()
        merchantOpen = false
        soldDuringMerchantVisit = false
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
