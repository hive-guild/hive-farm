-- Only the visible page needs item widgets. Sorting and paging are local
-- to this list and never reposition an unrelated secure action.
local _, ns = ...
local Window, UI, C = ns.Window, ns.UI, ns.UI.COLOR
local layout = Window.Layout
local LEFT_W, LOWER_H = layout.LEFT_W, layout.LOWER_H
local PAD, ROW_Y, HEAD_H = layout.PAD, layout.ROW_Y, layout.HEAD_H
local sectionCard, hideTip = layout.sectionCard, layout.hideTip
local LOOT_ROWS = 10

function Window.BuildSessionLoot(p)
    local L = ns.L
    local fullSrcMap = ns.LootTip.SourceNames()
    local lootOffset, sortedCount, lootSeen = 0, nil, 0
    local lootBox = sectionCard(p, LEFT_W, LOWER_H, L.SEC_LOOT)
    lootBox:SetPoint("TOPLEFT", PAD, ROW_Y)
    lootBox:EnableMouse(true)
    if lootBox.EnableMouseWheel then lootBox:EnableMouseWheel(true) end
    local newestFirst = false
    local function sessionItems()
        if newestFirst then return ns.Tracker.GetLatestItems() end
        return ns.Tracker.GetSortedItems()
    end
    p.lootSortBtn = UI.LootSortButton(lootBox, true, function(latest)
        ns.ItemRules.HidePopover()
        newestFirst, lootOffset = latest, 0
        lootBox:Refresh()
    end)
    p.lootSortBtn:SetPoint("LEFT", lootBox.head, "RIGHT", 6, 0)
    local function moveLoot(step)
        local nItems = sortedCount or #sessionItems()
        local maxOff = math.max(0, nItems - LOOT_ROWS)
        local nextOff = math.max(0, math.min(maxOff, lootOffset + step))
        if nextOff ~= lootOffset then
            ns.ItemRules.HidePopover()
            lootOffset = nextOff
            lootBox:Refresh()
        end
    end
    lootBox:SetScript("OnMouseWheel", function(_, delta)
        if ns.PlainNum(delta) then moveLoot(delta > 0 and -1 or 1) end
    end)
    p.lootBox = lootBox

    p.lootEmpty = UI.Hint(lootBox, 14, C.text2)
    p.lootEmpty:SetPoint("CENTER", 0, -HEAD_H / 2 - 30)
    p.lootEmpty:SetWidth(LEFT_W - 60)
    p.lootEmpty:SetJustifyH("CENTER")
    p.lootEmpty:SetText(L.NO_LOOT_YET)

    -- What a click does to this item. Shown in its tooltip only.
    local function lootHints(it)
        local entryRule = ns.Prices.GetEntryRule(it)
        local permanent = entryRule ~= nil and entryRule.mode == "vendor" and entryRule.sell
        local meta = it and ns.Prices.GetItemMeta(it.link, it.id) or nil
        local unsellable = meta ~= nil and not ns.Prices.CanUseSellRule(meta, it and it.id)
        local clampedClear = entryRule ~= nil and entryRule.mode == "vendor" and not permanent and unsellable
        local hasAnyRule = entryRule ~= nil
        local sold = it and it.soldCount == it.count and it.count > 0
        local action = not hasAnyRule and not sold and (it and it.forcedVendor and L.TIP_ACT_VENDOR_AUTO or L.TIP_ACT_VENDOR_SESSION)
        local rule = permanent and L.TIP_ACT_VENDOR_CLEAR
            or (clampedClear and L.TIP_ACT_VENDOR_RULE_CLEAR)
            or (unsellable and L.TIP_ACT_VENDOR_RULE)
            or (sold and L.TIP_ACT_VENDOR_FUTURE or L.TIP_ACT_VENDOR_PERM)
        if it and it.ambiguousVariant then rule = L.TIP_RULE_UNCLEAR end
        return action, rule, permanent, entryRule
    end
    p.LootHints = lootHints

    p.lootRows = {}
    ns.On("SESSION_RELEASED", function()
        lootOffset, sortedCount, lootSeen = 0, nil, 0
        for _, row in ipairs(p.lootRows) do
            row._entry = nil
            UI.RebindRow(row)
        end
    end)
    local function showLootTip(self)
        UI.SetColor(self.hl, C.stone2, 0.95)
        local action, rule, permanent, entryRule = lootHints(self._entry)
        local tip = _G.GameTooltip
        if tip and self._entry then
            local it = self._entry
            tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
            tip:ClearLines()
            if it.link and tip.SetHyperlink then
                pcall(tip.SetHyperlink, tip, it.link)
            else
                tip:SetText(it.name or "Item")
            end
            UI.TipSpacer(tip)
            UI.TipHeader(tip, L.TIP_VALUATION, C.gold, self._tipSrc or self._badgeTxt or L.SRC_CHIP_VND, self._badgeCol or C.text3)
            if self._isRuneProxy then
                tip:AddLine(L.TIP_DEMONIC_RUNE_PROXY, C.text2[1], C.text2[2], C.text2[3], true)
            end
            local character = ns.Tracker.LootCharacter(it)
            if character then UI.TipRow(tip, L.LOOTED_BY, character) end
            if (it.soldCount or 0) > 0 then
                UI.TipRow(tip, L.MERCHANT_SOLD:format(it.soldCount), ns.FormatGold(it.soldCopper, true), C.text2, C.okText)
            end
            local cand = ns.Disenchant.GetCandidate(it.key)
            if cand then
                UI.TipRow(tip, L.DE_BTN_NAME,
                    ("+%s (%s / %s)"):format(
                        ns.FormatGold(cand.gain, true),
                        ns.FormatGold(cand.deValue, true),
                        ns.FormatGold(cand.altValue, true)
                    ), C.arcane, C.arcane)
            end
            if permanent then
                tip:AddLine(L.TIP_PERM_VENDOR_ACTIVE, C.amber[1], C.amber[2], C.amber[3], true)
            elseif entryRule and entryRule.mode == "vendor" then
                tip:AddLine(L.TIP_VENDOR_RULE_ACTIVE, C.gold[1], C.gold[2], C.gold[3], true)
            elseif entryRule and entryRule.mode == "market" then
                tip:AddLine(L.TIP_MARKET_RULE_ACTIVE, C.sky[1], C.sky[2], C.sky[3], true)
            elseif entryRule and entryRule.mode == "custom" then
                local note = (entryRule.copper or 0) == 0 and L.TIP_IGNORE_RULE_ACTIVE or L.TIP_CUSTOM_RULE_ACTIVE
                local nc = (entryRule.copper or 0) == 0 and C.text2 or C.sky
                tip:AddLine(note, nc[1], nc[2], nc[3], true)
            elseif action then
                tip:AddLine(L.TIP_VENDOR_SCOPE, C.text2[1], C.text2[2], C.text2[3], true)
            end
            UI.TipSpacer(tip)
            if action then UI.TipHint(tip, L.TIP_KEY_LCLICK, action) end
            UI.TipHint(tip, L.TIP_KEY_SHIFT, rule)
            UI.TipHint(tip, L.TIP_KEY_RCLICK, L.TIP_ACT_PRICE_MENU)
            tip:Show()
        end
    end

    local function leaveRow(self)
        UI.SetColor(self.hl, C.stone2, 0)
        hideTip()
    end

    local function clickRow(self, btn)
        local item = self._entry
        if not item or ns.db.session.items[item.key] ~= item or item.count <= 0 then return end
        if btn == "RightButton" then
            if ns.ItemRules and ns.ItemRules.ShowEntry then
                ns.ItemRules.ShowEntry(self, self._entry, false)
            end
        elseif type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
            local _, err = ns.Tracker.ToggleVendorOverride(self._entry.key, self._entry.id)
            if err and ns.Print then
                local msg = err == "loading" and L.MSG_PRICE_RULE_LOADING
                    or err == "ambiguous" and L.TIP_RULE_UNCLEAR
                    or nil
                if msg then ns.Print(msg) end
            end
        elseif (self._entry.soldCount or 0) < self._entry.count and not ns.Prices.GetEntryRule(self._entry) then
            ns.Tracker.ToggleForceVendorItem(self._entry.key)
        end
    end

    local function buildRow(i)
        local r = CreateFrame("Button", nil, lootBox)
        r:SetSize(LEFT_W - 2, 32)
        r:SetPoint("TOPLEFT", 1, -HEAD_H - 5 - (i - 1) * 32)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        r.hl:SetAllPoints(r)
        UI.SetColor(r.hl, C.stone2, 0)

        r.icon = UI.ItemIcon(r, 20)
        r.icon:SetPoint("LEFT", 10, 0)

        r.val = UI.Text(r, 13, C.goldCoin, "num")
        r.val:SetPoint("RIGHT", -10, 0)
        r.val:SetWidth(72)
        r.val:SetJustifyH("RIGHT")
        r.val:SetWordWrap(false)

        r.src = UI.Text(r, 12, C.text3, "strong")
        r.src:SetSize(64, 18)
        r.src:SetPoint("RIGHT", r.val, "LEFT", -6, 0)
        r.src:SetJustifyH("CENTER")
        r.src:SetWordWrap(false)

        r.qty = UI.Text(r, 13, C.text3, "num")
        r.qty:SetWidth(36)
        r.qty:SetJustifyH("LEFT")
        r.qty:SetWordWrap(false)

        r.name = UI.Text(r, 13, C.text, "body")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
        r.name:SetJustifyH("LEFT")
        r.name:SetHeight(30)
        r.name:SetWordWrap(true)
        if r.name.SetMaxLines then r.name:SetMaxLines(2) end

        r.ShowLootTip = showLootTip
        r:SetScript("OnEnter", showLootTip)
        r:SetScript("OnLeave", leaveRow)
        UI.RowClick(r, r, clickRow)
        p.lootRows[i] = r
    end

    p.lootCount = UI.Text(lootBox, 12, C.text3, "body")
    p.lootCount:SetPoint("TOPRIGHT", 0, -8)

    -- Align the sources and amounts over the visible page. Measure only
    -- changed prices long enough to outgrow the normal 72px column.
    local function fitValues(items)
        local column = 72
        for i = 1, LOOT_ROWS do
            local entry = items[lootOffset + i]
            if not entry then break end
            local row = p.lootRows[i]
            local total = entry.totalValue or 0
            local pending = entry.pendingQualityCheck and true or false
            if row._cVal ~= total or row._cPend ~= pending then
                local amount = pending and "–" or ns.FormatGold(total, true)
                ns.Media.SetText(row.val, amount)
                row._valueWidth = #amount >= 9 and UI.TextWidth(row.val) + 2 or 72
            end
            if row._valueWidth > column then column = row._valueWidth end
        end
        return column
    end

    local function fitLootName(row, name, count, column)
        if row._column ~= column then
            row._column = column
            row.val:SetWidth(column)
        end
        local hasQty, qtyWidth = count > 1, 0
        row.qty:SetShown(hasQty)
        if hasQty then
            ns.Media.SetText(row.qty, "×" .. count)
            qtyWidth = count >= 1000 and math.max(36, UI.TextWidth(row.qty) + 1) or 36
            row.qty:SetWidth(qtyWidth)
        end
        local room = math.max(60, LEFT_W - 40 - 5 - 64 - 6 - column - 10 - (hasQty and qtyWidth + 6 or 0))
        if row._name == name and row._room == room then return end
        row._name, row._room = name, room
        row.name:SetWidth(room)
        ns.Media.SetFont(row.name, 13, "body")
        ns.Media.SetText(row.name, name)
        local width = UI.TextWidth(row.name, room)
        if width > room then
            ns.Media.SetFont(row.name, 12, "body")
            width = UI.TextWidth(row.name, room)
        end
        if hasQty then
            row.qty:ClearAllPoints()
            row.qty:SetPoint("LEFT", row.name, "LEFT", math.min(room, width) + 7, 0)
        end
    end

    local function priceBadge(it, mode, sell, copper)
        local src, vnd, ah = it.source or "VND", L.SRC_CHIP_VND, L.SRC_CHIP_AH
        if it.pendingQualityCheck then return "…", L.PRICE_PENDING, C.amber end
        if it.soldCount == it.count and it.count > 0 then return L.SRC_CHIP_SOLD, vnd, C.okText end
        if mode == "custom" or mode == "vendor" then return UI.RuleLabel(mode, sell, copper) end
        local name = fullSrcMap[src] or ah
        if mode == "market" then
            if src == "VND" then return ah .. "?", L.RULE_MARKET_MISSING, C.amber end
            local suffix = it.stale and "!" or ""
            return ah .. suffix, L.RULE_MODE_MARKET .. " · " .. name .. suffix, it.stale and C.amber or C.sky
        end
        local base = type(src) == "string" and src:match("^(.-)%-DE$")
        if base then
            local tip = fullSrcMap[base] and (L.DE_BTN_NAME .. " · " .. fullSrcMap[base]) or L.DE_BTN_NAME
            return L.SRC_CHIP_DE, tip, C.arcane
        end
        if it.forcedVendor then return vnd, L.TIP_VENDOR_FIXED, C.gold end
        if src == "VND" then return vnd, vnd, C.text3 end
        local rune = it.id == ns.Prices.DEMONIC_RUNE_ID
        if rune then name = L.DARK_RUNE_NAME .. " · " .. name end
        if it.stale then return ah .. "!", name .. "!", C.amber, rune end
        return ah, name, C.text2, rune
    end

    local function syncRow(r, it, column, hasRules)
        local prevEntry = r._entry
        if prevEntry ~= it then UI.RebindRow(r) end
        r._entry = it
        local ruleMode, ruleSell, ruleCop
        if hasRules then ruleMode, ruleSell, ruleCop = ns.Prices.EntryRuleFields(it) end
        local rawSrc = it.source or "VND"
        local totalV = it.totalValue or 0
        local cnt = it.count or 0
        local soldCnt = it.soldCount or 0
        local pend = it.pendingQualityCheck and true or false
        local stale = it.stale and true or false
        local forced = it.forcedVendor and true or false
        local q = it.quality or 1
        local ico = it.icon or 134400
        local name = it.name or "?"
        local unchanged = r:IsShown() and prevEntry == it and r._column == column and r._cCnt == cnt and r._cVal == totalV
            and r._cSrc == rawSrc and r._cStale == stale and r._cForced == forced
            and r._cSold == soldCnt and r._cPend == pend and r._cQual == q and r._cIcon == ico
            and r._cName == name and r._cRMode == ruleMode and r._cRSell == ruleSell and r._cRCop == ruleCop
        if unchanged then return end
        r._cCnt, r._cVal, r._cSrc, r._cStale, r._cForced = cnt, totalV, rawSrc, stale, forced
        r._cSold, r._cPend, r._cQual, r._cIcon, r._cName = soldCnt, pend, q, ico, name
        r._cRMode, r._cRSell, r._cRCop = ruleMode, ruleSell, ruleCop
        r:Show()
        ns.Media.SetTex(r.icon, ico)
        if q >= 2 then
            local rr, rg, rb = UI.QualityColor(q)
            r.icon.keyline:SetColorTexture(rr, rg, rb, 0.65)
        else
            r.icon.keyline:SetColorTexture(0, 0, 0, 0.90)
        end

        fitLootName(r, name, cnt, column)
        local qr, qg, qb = UI.QualityTextColor(q)
        r.name:SetTextColor(qr, qg, qb, 1)

        r._badgeTxt, r._tipSrc, r._badgeCol, r._isRuneProxy = priceBadge(it, ruleMode, ruleSell, ruleCop)
        local isIgnored = ruleMode == "custom" and (ruleCop or 0) == 0
        local color = r._badgeCol
        r.src:SetTextColor(color[1], color[2], color[3], 1)
        r.src:SetText(r._badgeTxt)

        local vc = isIgnored and C.textDim or UI.MoneyColorNum(totalV, false)
        r.val:SetTextColor(vc[1], vc[2], vc[3], 1)
        if _G.GameTooltip and _G.GameTooltip:IsOwned(r) then r:ShowLootTip() end
    end

    function lootBox:ResetWidths()
        for _, row in ipairs(p.lootRows) do row._room, row._cVal = nil, nil end
        p.lootSortBtn.latest = nil
    end

    function lootBox:Refresh(running, isPaused, clockOnly, changed)
        if clockOnly and sortedCount ~= nil then return end
        local items = sessionItems()
        p.lootSortBtn:SetShown(#items > 1)
        if #items > 1 then p.lootSortBtn:Sync(newestFirst) end
        local empty = (#items == 0)
        p.lootEmpty:SetShown(empty)
        if empty then
            if not p.chest then p.chest = UI.EmptyArt(lootBox, p.lootEmpty, 60, 8) end
            ns.Media.SetText(p.lootEmpty, running and L.LOOT_WAIT or (isPaused and L.LOOT_PAUSED or L.NO_LOOT_YET))
        end
        if p.chest then p.chest:SetShown(empty) end
        local maxLootOff = math.max(0, #items - LOOT_ROWS)
        -- A requested page change wins over the previous anchor.
        if lootOffset > 0 and self.first == lootOffset and maxLootOff > 0 then
            lootOffset = UI.HoldLootPosition(items, p.lootRows, "_entry", lootOffset, lootSeen)
        end
        lootSeen = ns.db.session and ns.db.session.dropSerial or 0
        if lootOffset > maxLootOff then lootOffset = maxLootOff end
        if lootOffset < 0 then lootOffset = 0 end
        if maxLootOff > 0 and not p.pager then
            p.pager = UI.PageSteps(lootBox, moveLoot, LOOT_ROWS)
        end
        if p.pager and (p._maxOff ~= maxLootOff or p._offset ~= lootOffset) then
            p._maxOff, p._offset = maxLootOff, lootOffset
            p.pager:Sync(lootOffset, maxLootOff)
            p.lootCount:ClearAllPoints()
            p.lootCount:SetPoint("TOPRIGHT", maxLootOff > 0 and -54 or 0, -8)
        end
        if sortedCount ~= #items or self.first ~= lootOffset then
            sortedCount, self.first = #items, lootOffset
            if #items == 0 then
                p.lootCount:SetText("")
            elseif #items > LOOT_ROWS then
                local firstI = lootOffset + 1
                local lastI = math.min(#items, lootOffset + LOOT_ROWS)
                p.lootCount:SetText((L.LOOT_RANGE_FMT or "%d–%d / %d"):format(firstI, lastI, #items))
            elseif #items == 1 then
                p.lootCount:SetText(L.LOOT_ENTRY)
            else
                p.lootCount:SetText(L.LOOT_ENTRIES:format(#items))
            end
        end

        for i = #p.lootRows + 1, math.min(LOOT_ROWS, #items) do buildRow(i) end
        local column = fitValues(items)
        local hasRules = ns.Prices.HasItemRules()
        -- A loot event names its one changed stack. Reordering still refreshes
        -- every displaced row. Pricing, sales and explicit refreshes recheck all.
        for i = 1, #p.lootRows do
            local r = p.lootRows[i]
            local it = items[lootOffset + i]
            if it then
                if not changed or r._entry ~= it or it == changed or r._column ~= column then
                    syncRow(r, it, column, hasRules)
                end
            elseif r._entry or r:IsShown() then
                r._entry = nil
                r._cCnt = nil
                if _G.GameTooltip and _G.GameTooltip:IsOwned(r) then hideTip() end
                if r:IsShown() then r:Hide() end
            end
        end
    end
end
