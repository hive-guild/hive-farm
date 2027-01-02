local _, ns = ...
local BA, ID = ns.BagActions, ns.LootIdentity
local merchant, candidates = BA.Merchant, BA.Candidates
local MAX_SELL_BATCH = 12
local MERCHANT_ICON_FALLBACK = "Interface\\Icons\\INV_Misc_Coin_01"
merchant.open = false
local merchantBtn = nil
local merchantQueue = {}
local merchantTotal = 0
local merchantBatchCount = 0
local merchantBatchValue = 0

local soldThisVisit, saleClosed, visit = 0, false, 0
local saleBalance, saleTimer
local forReview, selected, reviewPanel = {}, {}
local function sortMerchantCands(a, b)
    if a.isGray ~= b.isGray then return a.isGray end
    -- Later batches push the earliest sales out of the 12 buyback slots.
    if a.totalValue ~= b.totalValue then return a.totalValue < b.totalValue end
    return BA.byBagSlot(a, b)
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
    held, candidates.waitingItems, forReview = {}, {}, {}
    local session = ns.db and ns.db.session
    local saved = candidates.getPendingVendor(false)
    if saved and not next(saved) then saved = nil end
    if C_Container and session then
        local combineHold, combineWaiting, pairHold = nil, nil, nil
        if not ignoreCombineHold then
            combineHold, combineWaiting, pairHold = BA.GetCombineHold(true, true)
        end
        local refreshedQuotes = {}
        local function consider(bag, slot, info, guid, key)
            local candidate, reason = candidates.checkSlot(bag, slot, info, session, saved, used, copies,
                refreshedQuotes, combineHold, combineWaiting, pairHold, guid, key)
            if candidate and candidate.manualReview then
                possible[#possible + 1] = candidate
            elseif candidate then
                cands[#cands + 1] = candidate
                totalVal = totalVal + candidate.totalValue
            elseif reason then
                held[reason] = (held[reason] or 0) + 1
            end
        end
        if ID.IsSnapshotFresh() and ID.BagList then
            for bag = 0, ID.LastBag do
                local rows, n = ID.BagList(bag)
                for i = 1, n do
                    local row = rows[i]
                    if ID.IsRowFresh(row) and row.readable then
                        consider(row.bag, row.slot, row.info, row.guid, row.key)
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
                            consider(bag, slot, info)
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
    if #forReview > 1 then
        table.sort(forReview, function(a, b)
            if a.manualReview ~= b.manualReview then return a.manualReview == "bound" end
            return BA.byBagSlot(a, b)
        end)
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

local function offerLine(tip, item)
    local UI = ns.UI
    local qr, qg, qb = UI.QualityTextColor(item.quality)
    local qty = item.stackCount and item.stackCount > 1 and (" ×" .. item.stackCount) or ""
    local bop = item.isBoP and (item.quality or 0) >= 2 and (" |cff9ca6b8(" .. ns.L.MERCHANT_BOP .. ")|r") or ""
    local label = UI.TipIcon(item.icon or 134400, true) .. (item.name or "Item") .. qty .. bop
    UI.TipRow(tip, label, ns.FormatGold(item.totalValue, true), { qr, qg, qb }, UI.MoneyColor(item.totalValue, false))
end

function BA.ShowMerchantTooltip(owner)
    local tip = _G.GameTooltip
    local L = ns.L
    local UI = ns.UI
    local C = UI and UI.COLOR
    if not tip or not owner or not L or not C then return end
    local chatIcon = (ns.Media and ns.Media.CHAT_ICON) or "Interface\\AddOns\\HIVEFarm\\Media\\Brand\\icon-64"
    local rightTag, rightCol
    if not merchant.awaitingSale and not owner._review and merchantBatchCount > 0 then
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
    if BA.inCombat() then
        tip:AddLine(L.TIP_COMBAT_LOCKED, C.amber[1], C.amber[2], C.amber[3], true)
    elseif merchant.awaitingSale then
        tip:AddLine(L.MERCHANT_PENDING, C.text2[1], C.text2[2], C.text2[3], true)
    elseif owner._review then
        tip:AddLine(reviewNote, C.amber[1], C.amber[2], C.amber[3], true)
        tip:AddLine(L.MERCHANT_REVIEW_HINT, C.text2[1], C.text2[2], C.text2[3], true)
    elseif merchantBatchCount > 0 then
        local rareBoPCount, chosen = 0, 0
        for i = 1, merchantBatchCount do
            local c = merchantQueue[i]
            if c.manualReview then chosen = chosen + 1 end
            offerLine(tip, c)
            if c.isBoP and (c.quality or 0) >= 3 then
                rareBoPCount = rareBoPCount + 1
            end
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
            L.TIP_MERCHANT_THIS_CLICK:format(merchantBatchCount),
            "+" .. ns.FormatGold(merchantBatchValue, true),
            C.text,
            UI.MoneyColor(merchantBatchValue, true)
        )
        if #merchantQueue > MAX_SELL_BATCH then
            UI.TipRow(
                tip,
                L.TIP_MERCHANT_BUYBACK,
                L.TIP_MERCHANT_MORE_READY:format(#merchantQueue - MAX_SELL_BATCH),
                C.amber,
                C.text2
            )
        end
        UI.TipSpacer(tip)
        UI.TipHint(tip, L.TIP_KEY_LCLICK, L.TIP_ACT_SELL_BATCH)
    elseif hasSessionContext() or soldThisVisit > 0 or next(held) then
        if not next(held) then tip:AddLine(L.MERCHANT_SELL_TIP_EMPTY, C.text2[1], C.text2[2], C.text2[3], true) end
    else
        tip:AddLine(L.MERCHANT_SELL_TIP_NO_SESSION, C.text2[1], C.text2[2], C.text2[3], true)
    end
    if soldThisVisit > 0 or (not merchant.awaitingSale and next(held)) then UI.TipSpacer(tip) end
    if soldThisVisit > 0 then
        UI.TipRow(tip, L.MERCHANT_COMPLETED, tostring(soldThisVisit), C.text2, C.okText)
    end
    if not merchant.awaitingSale then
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
    if BA.inCombat() or not merchant.open or ID.Blocked(true) or merchant.awaitingSale or ID.CursorBusy() then return end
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
        UI.Slab(p, C.void, 1, C.edge2)
        local title = UI.Text(p, 15, C.text, "strong")
        title:SetPoint("LEFT", p, "TOPLEFT", 14, -22)
        ns.Media.SetText(title, L.MERCHANT_REVIEW_TITLE)
        local close = UI.IconButton(p, 24, "close", C.text2, C.white, function() p:Hide() end, true)
        close:SetPoint("TOPRIGHT", p, "TOPRIGHT", -8, -10)
        local total = UI.Text(p, 20, C.gold, "num")
        total:SetPoint("RIGHT", close, "LEFT", -10, 0)
        p.total = total
        local note = UI.Hint(p, 12, C.text2)
        note:SetPoint("TOPLEFT", p, "TOPLEFT", 14, -39)
        note:SetWidth(310)
        note:SetJustifyH("LEFT")
        note:SetWordWrap(true)
        note:SetText(L.MERCHANT_PAGES_HINT)
        p.note = note
        local tipRow, added
        local function addReason(tip)
            if not tipRow or tip ~= _G.GameTooltip or not tip:IsOwned(tipRow) or BA.inCombat() then return end
            local c = tipRow.item
            if not c or not ID.Live(c) then return end
            local reason = c.manualReview == "bound" and L.MERCHANT_BOUND_REASON or L.MERCHANT_PRICE_REASON
            tip:AddLine(reason, C.amber[1], C.amber[2], C.amber[3], true)
            added = true
        end
        local processor = _G.TooltipDataProcessor
        local kind = _G.Enum and _G.Enum.TooltipDataType and _G.Enum.TooltipDataType.Item
        if processor and processor.AddTooltipPostCall and kind then processor.AddTooltipPostCall(kind, addReason) end
        local perPage = 8
        local revision = 0
        local label = UI.Text(p, 12, C.text2, "num")
        label:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 49, 18)
        label:SetWidth(46)
        label:SetJustifyH("CENTER")
        local function page(delta)
            tipRow = nil
            if _G.GameTooltip then _G.GameTooltip:Hide() end
            local to = math.max(1, math.min(math.ceil(#p.items / perPage), p.page + delta))
            if to ~= p.page then revision = revision + 1 end
            p.page = to
            p:Refresh()
        end
        p.prev = UI.IconButton(p, 26, "chevron-up", C.text2, C.white)
        p.next = UI.IconButton(p, 26, "chevron-down", C.text2, C.white)
        local pager = UI.BindPages(p.prev, p.next, page, 1)
        p.prev:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 14, 12)
        p.next:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 104, 12)
        p:EnableMouseWheel(true)
        p:SetScript("OnMouseWheel", function(_, delta) page(delta > 0 and -1 or 1) end)
        local applyPressed
        p.apply = UI.Button(p, 176, 28, "", "gold", function()
            local moved = applyPressed and applyPressed ~= revision
            applyPressed = nil
            if moved then return end
            if not p:IsShown() or BA.inCombat() or not merchant.open or ID.Blocked(true) or ID.CursorBusy() then return end
            BA.ScanMerchant()
            if merchantBatchCount > 0 or not reviewUnchanged(p) then p:Hide(); BA.RefreshMerchantButton(); return end
            for guid, c in pairs(p.picks) do
                selected[guid] = { item = c, session = p.session }
            end
            p:Hide()
            BA.RefreshMerchantButton()
        end)
        p.apply:HookScript("OnMouseDown", function() applyPressed = revision end)
        p.apply:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -14, 11)
        -- Show the first buyback-sized batch across all pages in offer order.
        -- This is only a preview. Applying it still rescans the bags.
        p.apply:HookScript("OnEnter", function(self)
            local tip = _G.GameTooltip
            if not tip or not p.picks or not next(p.picks) or BA.inCombat() then return end
            local picks = {}
            for _, item in pairs(p.picks) do picks[#picks + 1] = item end
            table.sort(picks, sortMerchantCands)
            local limit, sum = math.min(MAX_SELL_BATCH, #picks), 0
            for i = 1, limit do sum = sum + picks[i].totalValue end
            tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
            tip:ClearLines()
            local labelText = limit < #picks and L.MERCHANT_FIRST_STACKS:format(limit) or L.MERCHANT_CHOSEN
            UI.TipHeader(tip, labelText, C.text, ns.FormatGold(sum, true), UI.MoneyColor(sum, true))
            for i = 1, limit do offerLine(tip, picks[i]) end
            if limit < #picks then
                UI.TipRow(tip, L.TIP_MERCHANT_BUYBACK, L.TIP_MERCHANT_MORE_READY:format(#picks - limit), C.text2, C.amber)
                UI.TipRow(tip, L.MERCHANT_PICKED_VALUE, total:GetText(), C.text, C.gold)
            end
            UI.TipSpacer(tip)
            tip:AddLine(L.MERCHANT_REVIEW_HINT, C.text2[1], C.text2[2], C.text2[3], true)
            tip:Show()
        end)
        local function hideSelection()
            if _G.GameTooltip and _G.GameTooltip:IsOwned(p.apply) then _G.GameTooltip:Hide() end
        end
        p.apply:HookScript("OnLeave", hideSelection)
        local function groupAllPicked(reviewKind)
            local has = false
            for _, c in ipairs(p.items) do
                if c.manualReview == reviewKind then
                    has = true
                    if not p.picks[c.guid] then return false end
                end
            end
            return has
        end
        local function syncSelection()
            local count, value = 0, 0
            for _, c in pairs(p.picks) do count, value = count + 1, value + c.totalValue end
            local color = count > 0 and UI.MoneyColor(value, true) or C.text3
            local txt = ns.FormatGold(value, true)
            ns.Media.SetText(total, count > 0 and ("+" .. txt) or txt)
            total:SetTextColor(color[1], color[2], color[3], 1)
            p.apply:SetSoftDisabled(count == 0)
            ns.Media.SetText(p.apply.label, L.MERCHANT_ADD:format(count))
            for _, row in ipairs(p.rows or {}) do
                if row._groupKind and row.groupAll:IsShown() then
                    ns.Media.SetText(row.groupAll.fs, groupAllPicked(row._groupKind) and L.MERCHANT_NONE or L.MERCHANT_ALL)
                end
            end
        end
        local function paintChoice(row, picked)
            local bg = picked and (row.hover and C.edge or C.stone3) or (row.hover and C.stone2 or C.night)
            UI.SetColor(row.bg, bg, 1)
            row.toggle.ico:SetShown(picked)
            row.toggle:SetPalette(picked and C.emberSol or C.stone2, 1,
                picked and C.emberRim or C.edge2, C.white, C.white, C.white, 1)
        end
        local function toggleGroup(reviewKind)
            if not p:IsShown() or BA.inCombat() then return end
            local pickAll = not groupAllPicked(reviewKind)
            for _, c in ipairs(p.items) do
                if c.manualReview == reviewKind then
                    if not ID.Live(c) or not ns.BootyBay.Allows(c.bag, c.slot) then
                        p:Hide(); BA.RefreshMerchantButton(); return
                    end
                    p.picks[c.guid] = pickAll and c or nil
                end
            end
            revision = revision + 1
            p:Refresh()
        end
        p.rows = {}
        local function buildRow(i)
            local row = CreateFrame("Button", nil, p)
            p.rows[i] = row
            row:SetSize(314, 38)
            row.group = UI.Text(row, 13, C.amber, "strong")
            row.group:SetPoint("BOTTOMLEFT", row, "TOPLEFT", 0, 4)
            row.groupAll = CreateFrame("Button", nil, row)
            row.groupAll:SetSize(64, 18)
            row.groupAll:SetPoint("BOTTOMRIGHT", row, "TOPRIGHT", 0, 3)
            row.groupAll.fs = UI.Text(row.groupAll, 12, C.text2, "strong")
            row.groupAll.fs:SetPoint("RIGHT", 0, 0)
            row.groupAll:SetScript("OnEnter", function(self) self.fs:SetTextColor(C.white[1], C.white[2], C.white[3], 1) end)
            row.groupAll:SetScript("OnLeave", function(self) self.fs:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1) end)
            row.groupAll:SetScript("OnClick", function()
                if row._groupKind then toggleGroup(row._groupKind) end
            end)
            row.bg = row:CreateTexture(nil, "BACKGROUND")
            row.bg:SetAllPoints(row)
            row.icon = UI.ItemIcon(row, 22)
            row.icon:SetPoint("LEFT", row, "LEFT", 5, 0)
            row.name = UI.Text(row, 13, C.text, "body")
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
            row.name:SetHeight(34)
            if row.name.SetMaxLines then row.name:SetMaxLines(2) end
            row.name:SetWordWrap(true)
            row.name:SetJustifyH("LEFT")
            row.price = UI.Text(row, 13, C.gold, "num")
            row.price:SetPoint("RIGHT", row, "RIGHT", -35, 0)
            row.name:SetPoint("RIGHT", row.price, "LEFT", -8, 0)
            local function checked() return row.item and p.picks[row.item.guid] ~= nil end
            local version
            local function remember()
                row.pressed, version = row.item, revision
            end
            local function choose(on)
                local c = row.item
                local moved = version and (version ~= revision or row.pressed ~= c)
                row.pressed, version = nil, nil
                if moved or not c or not p:IsShown() or BA.inCombat() then return end
                if not ID.Live(c) or not ns.BootyBay.Allows(c.bag, c.slot) then p:Hide(); BA.RefreshMerchantButton(); return end
                p.picks[c.guid] = on and c or nil
                revision = revision + 1
                paintChoice(row, on)
                syncSelection()
            end
            row.toggle = UI.IconButton(row, 20, "check", C.white, C.white, function() choose(not checked()) end)
            row.toggle.ico:SetSize(16, 16)
            ns.Media.FitIcon(row.toggle.ico)
            row.toggle:SetPoint("RIGHT", row, "RIGHT", -5, 0)
            row.toggle:HookScript("OnMouseDown", remember)
            row:SetScript("OnMouseDown", remember)
            row:SetScript("OnClick", function() choose(not checked()) end)
            local function showReason()
                local tip, c = _G.GameTooltip, row.item
                if not c or not tip or not ID.Live(c) then return end
                row.hover = true
                paintChoice(row, checked())
                tipRow, added = row, false
                tip:SetOwner(row, UI.TipAnchor(row))
                tip:ClearLines()
                if tip.SetBagItem then tip:SetBagItem(c.bag, c.slot) else tip:SetHyperlink(c.link) end
                if not added then addReason(tip) end
                tip:Show()
            end
            row:SetScript("OnEnter", showReason)
            row.toggle:HookScript("OnEnter", showReason)
            local function hideReason()
                row.hover = nil
                if row.item and p.picks then paintChoice(row, checked()) end
                if tipRow == row then tipRow = nil end
                if _G.GameTooltip and _G.GameTooltip:IsOwned(row) then _G.GameTooltip:Hide() end
            end
            row:SetScript("OnLeave", hideReason)
            row.toggle:HookScript("OnLeave", hideReason)
        end
        function p:Refresh()
            local pages = math.ceil(#self.items / perPage)
            label:SetText(("%d / %d"):format(self.page, pages))
            label:SetShown(pages > 1)
            pager:Sync(self.page - 1, pages - 1)
            self.note:SetText(L.MERCHANT_PAGES_HINT)
            syncSelection()
            -- Balance pages so nine drops become five and four, keeping the
            -- controls fixed under the mouse when paging through a long list.
            local start = math.ceil((self.page - 1) * #self.items / pages)
            local last = math.ceil(self.page * #self.items / pages)
            local mixed = self.items[1].manualReview ~= self.items[#self.items].manualReview
            self:SetHeight(116 + math.ceil(#self.items / pages) * 40 + (mixed and 48 or 24))
            local y, previous = 63, nil
            for i = #self.rows + 1, last - start do buildRow(i) end
            for i, row in ipairs(self.rows) do
                local c = start + i <= last and self.items[start + i] or nil
                row.item = c
                if c then
                    local group = c.manualReview
                    local firstInGroup = group ~= previous
                    row._groupKind = firstInGroup and group or nil
                    row.group:SetShown(firstInGroup)
                    row.groupAll:SetShown(firstInGroup)
                    if firstInGroup then
                        row.group:SetText(group == "bound" and L.MERCHANT_BOUND_GROUP or L.MERCHANT_PRICE_GROUP)
                        ns.Media.SetText(row.groupAll.fs, groupAllPicked(group) and L.MERCHANT_NONE or L.MERCHANT_ALL)
                        y = y + 24
                    end
                    row:ClearAllPoints()
                    row:SetPoint("TOPLEFT", self, "TOPLEFT", 12, -y)
                    y, previous = y + 40, group
                    ns.Media.SetTex(row.icon, c.icon)
                    ns.Media.SetText(row.name, c.stackCount > 1 and (c.name .. " ×" .. c.stackCount) or c.name)
                    row.name:SetTextColor(UI.QualityTextColor(c.quality))
                    ns.Media.SetText(row.price, ns.FormatGold(c.totalValue, true))
                    local color = UI.MoneyColor(c.totalValue, false)
                    row.price:SetTextColor(color[1], color[2], color[3], 1)
                    paintChoice(row, self.picks[c.guid] ~= nil)
                end
                row:SetShown(c ~= nil)
            end
        end
        p:SetScript("OnHide", function()
            revision = revision + 1
            tipRow = nil
            hideSelection()
            p.items, p.picks, p.session = nil, nil, nil
            for _, row in ipairs(p.rows) do
                row.item, row.pressed, row.hover = nil, nil, nil
                if _G.GameTooltip and _G.GameTooltip:IsOwned(row) then _G.GameTooltip:Hide() end
            end
        end)
        table.insert(UISpecialFrames, "HIVEFarmMerchantReview")
    end
    if _G.GameTooltip then _G.GameTooltip:Hide() end
    reviewPanel.items, reviewPanel.picks, reviewPanel.page, reviewPanel.session = forReview, {}, 1, ns.db.session
    reviewPanel:Refresh()
    reviewPanel:Show()
end
-- A merchant may close before the final bag notification arrives. Keep
-- listening for that click only, without carrying its counter or selections
-- into a subsequent visit.
function merchant.closeMerchant()
    merchant.open, saleClosed = false, true
    soldThisVisit, selected, forReview = 0, {}, {}
    merchantQueue, merchantTotal, merchantBatchCount, merchantBatchValue = {}, 0, 0, 0
    if merchantBtn then merchantBtn:Hide() end
end

local function cancelMerchantPress(button)
    if button._pressedVisit ~= nil then button._pressedVisit = false end
    button._pressedOffer, button._pressedCount, button._pressedReview = nil, nil, nil
end

ns.On("SESSION_RELEASED", function()
    -- A pending stack can reappear in the next session of the same visit.
    if merchantBtn then cancelMerchantPress(merchantBtn) end
    if reviewPanel then reviewPanel:Hide() end
end)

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
        self._pressedVisit = not self._disabled and visit
        self._pressedOffer, self._pressedCount = self._offer, self._offerCount
        self._pressedReview = self._review
    end)
    btn:SetScript("OnClick", function(self)
        local offer, count = self._pressedOffer, self._pressedCount
        self._pressedOffer, self._pressedCount = nil, nil
        local changed = (self._pressedVisit ~= nil and self._pressedVisit ~= visit)
            or (self._pressedReview ~= nil and self._pressedReview ~= self._review)
        self._pressedReview, self._pressedVisit = nil, nil
        if changed or self._disabled then return end
        if reviewPanel and reviewPanel:IsShown() then reviewPanel:Hide(); return end
        if self._review then showReview() else BA.SellBatch(offer, count) end
    end)
    btn:HookScript("OnHide", function(self)
        -- A delayed release must not fall through to a newly visible offer.
        cancelMerchantPress(self)
        self._offer, self._offerCount, selected = nil, nil, {}
        if reviewPanel then reviewPanel:Hide() end
        if _G.GameTooltip and _G.GameTooltip:IsOwned(self) then _G.GameTooltip:Hide() end
    end)

    if mf.HookScript then
        mf:HookScript("OnHide", merchant.closeMerchant)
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

-- A move invalidates the offer. An unlock can arrive before the bag
-- change, so keep watching the original stack through the receipt window.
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
    elseif item.sawLock and not saleTimer then return true end
end

-- The cost comparison needs the identities of outstanding stacks.
function BA.GetPendingSales()
    return merchant.awaitingSale
end

-- Explain a blocked click. A missing receipt is not a confirmed failure.
local function sayUnsold(reason)
    ns.Print(ns.L["MERCHANT_UNSOLD_" .. reason])
    return 0, 0
end

function merchant.settleSales(recovery, newBatch)
    if not merchant.awaitingSale then return 0, 0 end
    local sold, due, changed = 0, 0
    for guid, item in pairs(merchant.awaitingSale) do
        item.departed = ID.Consumed(item, item.stackCount)
        if item.departed then
            due = due + item.totalValue
        elseif saleRejected(item) or (recovery and not item.sawLock) then
            merchant.awaitingSale[guid] = nil
        end
    end
    -- A stack can also disappear after a rejected click (e.g. bag sorting).
    -- Wait for the matching payment, in either event order. Old junk is
    -- part of the payment, but only confirmed session loot earns credit.
    local balance = due > 0 and ns.VendorReceipts.Balance()
    local paid = balance and ns.VendorReceipts.Paid(saleBalance, balance, due, not saleClosed)
    if due > 0 and (paid or recovery) then
        for guid, item in pairs(merchant.awaitingSale) do
            if item.departed then
                ID.Sold(guid)
                if paid then
                    changed = ns.Tracker.ConfirmSale(item) or changed
                    sold = sold + 1
                end
                merchant.awaitingSale[guid] = nil
            end
        end
        if paid then saleBalance = balance end
        if not saleClosed then soldThisVisit = soldThisVisit + sold end
    end
    if not next(merchant.awaitingSale) then
        merchant.awaitingSale, saleBalance, saleTimer = nil, nil, nil
    elseif not saleTimer and not recovery and (newBatch or (due > 0 and not paid)) then
        -- A locked stack can outlive the merchant. Only time out an
        -- unanswered click or a departure that never got paid.
        local batch = merchant.awaitingSale
        saleTimer = batch
        C_Timer.After(ns.VendorReceipts.WINDOW, function()
            if saleTimer ~= batch then return end
            saleTimer = nil
            merchant.settleSales(true)
            if merchant.open then BA.RefreshMerchantButton() end
        end)
    end
    if changed then ns.Tracker.RefreshSales() end
    return sold, paid and due or 0
end

function BA.RefreshMerchantButton()
    if not merchant.open then
        merchant.lastMerchantSessionCtx = nil
        merchant.lastSeq = nil
        if merchantBtn then merchantBtn:Hide() end
        return false
    end
    merchant.settleSales(false)
    local batchCount, batchVal = 0, 0
    if not merchant.awaitingSale then
        local _, _, c, v = BA.ScanMerchant()
        batchCount, batchVal = c, v
    end
    merchant.lastSeq = (ID.IsSnapshotFresh() and ID.SnapshotSeq and not merchant.awaitingSale) and ID.SnapshotSeq() or nil
    local btn = ensureMerchantButton()
    if not btn then return false end
    local L = ns.L
    btn._offer, btn._offerCount = not merchant.awaitingSale and merchantQueue or nil, batchCount
    btn._unpriced = not merchant.awaitingSale and hasUnpricedGear()
    btn._review = batchCount == 0 and not merchant.awaitingSale and #forReview > 0
    if reviewPanel and reviewPanel:IsShown() and (not btn._review or BA.inCombat() or not reviewUnchanged(reviewPanel)) then
        reviewPanel:Hide()
    end
    if _G.GameTooltip and _G.GameTooltip:IsOwned(btn) then BA.ShowMerchantTooltip(btn) end
    local hasSess = hasSessionContext()
    merchant.lastMerchantSessionCtx = hasSess
    if btn._review then
        btn:SetEmpty(reviewText(), L.MERCHANT_UNCERTAIN:format(#forReview), false)
        btn:SetSoftDisabled(BA.inCombat(), true)
        btn:Show()
        return false
    end
    if batchCount <= 0 or merchant.awaitingSale then
        local kept = (held.better or 0) + (held.noComparison or 0) + (held.unknown or 0)
            + (held.protected or 0) + (held.unmatched or 0)
        local label = L.MERCHANT_SELL_BTN
        local status, done
        if merchant.awaitingSale or held.waiting then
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
    btn:SetSoftDisabled(BA.inCombat(), true)
    btn:Show()
    return true
end

function BA.SellBatch(pressedOffer, pressedCount)
    if reviewPanel and reviewPanel:IsShown() then return 0, 0 end
    if BA.inCombat() or not merchant.open or merchant.awaitingSale then return 0, 0 end
    if not C_Container or type(C_Container.UseContainerItem) ~= "function" then
        return 0, 0
    end
    if ID.CursorBusy() then return sayUnsold("CURSOR") end
    if ID.Blocked(true) then return sayUnsold("WINDOW") end
    local sold, soldValue = 0, 0
    ID.WithBagScan(function()
        local preview = pressedOffer or (merchantBtn and merchantBtn._offer) or merchantQueue
        local limit = pressedCount or (merchantBtn and merchantBtn._offerCount) or merchantBatchCount
        local cands = BA.ScanMerchant()
        if limit ~= merchantBatchCount then
            BA.RefreshMerchantButton()
            sold, soldValue = sayUnsold("CHANGED")
            return
        end
        for i = 1, limit do
            local before, now = preview[i], cands[i]
            if not sameOffer(before, now) then
                BA.RefreshMerchantButton()
                sold, soldValue = sayUnsold("CHANGED")
                return
            end
        end
        local submitted, balance = nil, ns.VendorReceipts.Balance()
        for i = 1, limit do
            local c = cands[i]
            if not merchant.open or BA.inCombat() or ID.Blocked(true) or ID.CursorBusy() then break end
            local info = ID.Live(c)
            if not info or info.hasLoot or info.hasNoValue or ID.QuestProtected(c.bag, c.slot) then break end
            if (c.manualReview == "bound" or c.bopRecipe) and info.isBound ~= true then break end
            if c.manualReview == "price" and info.isBound then break end
            if c.gear and (info.hyperlink ~= c.link or ID.GearProtected(c.bag, c.slot, info.hyperlink, c.manualReview)) then break end
            if c.fromSession or c.manualReview == "bound" then c.entry = ns.db.session.items[c.key] end
            if c.fromSession then
                c.origin = ID.Origin(c)
                if not c.origin then break end
            end
            if not ns.BootyBay.Allows(c.bag, c.slot) then break end
            local ok = pcall(C_Container.UseContainerItem, c.bag, c.slot)
            if ok then
                submitted = submitted or {}
                submitted[c.guid] = c
            end
        end
        if submitted then
            merchant.awaitingSale, saleClosed, saleBalance = submitted, not merchant.open, balance
            sold, soldValue = merchant.settleSales(false, true)
            ID.Refresh()
        elseif limit > 0 then
            sayUnsold("CHANGED")
        end
        BA.PrunePendingVendor()
        if ns.Tracker and ns.Tracker.RefreshBagSpace then
            ns.Tracker.RefreshBagSpace()
        end
        BA.RefreshMerchantButton()
        BA.ScanHudActions()
    end)
    return sold, soldValue
end

function merchant.StartVisit()
    visit = visit + 1
    merchant.open, selected, soldThisVisit = true, {}, 0
end

function merchant.ClearSales()
    merchant.awaitingSale, saleBalance, saleTimer = nil, nil, nil
end
