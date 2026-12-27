local _, ns = ...
local Window, UI = ns.Window, ns.UI
local C = UI.COLOR
local PAGE_Y = Window.Layout.PAGE_Y
local SET_LW = Window.Layout.SET_LW
local SET_LX = Window.Layout.SET_LX
local SET_RW = Window.Layout.SET_RW
local SET_RX = Window.Layout.SET_RX
local WIN_W = Window.Layout.WIN_W
local hideTip = Window.Layout.hideTip
local pageTitle = Window.Layout.pageTitle

local SOURCE_NAMES = {
    tsm = "SRC_TSM",
    auctionator = "SRC_AUCTIONATOR",
    naowh = "SRC_NAOWH",
    goldwright = "SRC_GOLDWRIGHT",
    ahdb = "SRC_AHDB",
    auctioneer = "SRC_AUCTIONEER",
    aux = "SRC_AUX",
    bbb = "SRC_BBB",
    vendor = "SRC_VENDOR",
}

function Window.Pages.prices(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local sView = CreateFrame("Frame", nil, p)
    sView:SetAllPoints(p)
    p.settingsView = sView
    local viewMode = "settings"

    function p.SetView(mode)
        if mode == "rules" and not p.rulesView then
            p.rulesView = ns.ItemRules.BuildManager(p, WIN_W)
        end
        ns.ItemRules.HidePopover()
        viewMode = mode
        p.sections:Sync()
        sView:SetShown(viewMode == "settings")
        if p.rulesView then p.rulesView:SetShown(viewMode == "rules") end
        p:Refresh()
    end

    p.OpenDetail = p.SetView
    function p.Back()
        if viewMode == "rules" then p.SetView("settings") end
    end
    local title = pageTitle(p, L.TAB_PRICES)
    p.sections = UI.Segmented(p, 268, 28, {
        { value = "settings", label = L.PRICE_SOURCES },
        { value = "rules", label = L.RULES_BTN },
    }, function() return viewMode end, p.SetView)
    p.sections:SetPoint("LEFT", title, "RIGHT", 20, 1)

    local LX, LW = SET_LX, SET_LW
    local RX, RW = SET_RX, SET_RW

    -- Left: the installed sources in the order they are asked. What is not installed takes one line below.
    local ROW_H = 30
    local srcCount = 1
    local srcBox = CreateFrame("Frame", nil, sView)
    srcBox:SetPoint("TOPLEFT", LX, -PAGE_Y - 20)
    srcBox:SetSize(LW, ROW_H)
    UI.Panel(srcBox)
    p.srcBox = srcBox
    local srcHead = UI.Caption(sView, L.SEC_PRICE_ORDER)
    srcHead:SetPoint("BOTTOMLEFT", srcBox, "TOPLEFT", 0, 6)

    local dragFrom, dragTarget = nil, nil

    local dragGhost, dropLine
    local function buildDragPreview()
        dropLine = srcBox:CreateTexture(nil, "OVERLAY")
        dropLine:SetSize(LW, 2)
        UI.SetColor(dropLine, C.gold, 1)
        dropLine:Hide()

        dragGhost = CreateFrame("Frame", nil, sView)
        dragGhost:SetSize(LW, ROW_H)
        if dragGhost.SetFrameLevel and p.GetFrameLevel then
            dragGhost:SetFrameLevel((p:GetFrameLevel() or 10) + 20)
        end
        UI.Slab(dragGhost, C.stone2, 0.96, C.gold)
        dragGhost.rank = UI.Text(dragGhost, 13, C.gold, "num")
        dragGhost.rank:SetPoint("LEFT", 26, 0)
        dragGhost.name = UI.Text(dragGhost, 13, C.white, "body")
        dragGhost.name:SetPoint("LEFT", 44, 0)
        dragGhost:Hide()
    end

    local function updateDragPreview(cursorY)
        if not dragFrom then return end
        local topY = (srcBox.GetTop and srcBox:GetTop()) or nil
        local relY
        if ns.PlainNum(cursorY) and ns.PlainNum(topY) and topY > 0 then
            relY = topY - cursorY
        else
            relY = (dragFrom - 0.5) * ROW_H
        end
        local clampedY = math.max(0, math.min((srcCount - 1) * ROW_H, relY - ROW_H / 2))
        dragGhost:ClearAllPoints()
        dragGhost:SetPoint("TOPLEFT", srcBox, "TOPLEFT", 0, -math.floor(clampedY + 0.5))

        local target = math.max(1, math.min(srcCount, math.floor(relY / ROW_H) + 1))
        dragTarget = target
        if target ~= dragFrom then
            dropLine:ClearAllPoints()
            dropLine:SetPoint("TOPLEFT", 0, 1 - (target < dragFrom and target - 1 or target) * ROW_H)
            dropLine:Show()
        else
            dropLine:Hide()
        end
    end

    -- Rows count only what is installed. The saved order keeps the others in place.
    local function moveSource(from, to)
        local a, b = p.srcRows[from], p.srcRows[to]
        if from == to or to < 1 or to > srcCount or not a or not b then return end
        ns.Prices.MovePriorityTo(a._prio, b._prio)
    end

    local function cancelDrag()
        if not dragFrom then return end
        p.srcRows[dragFrom]:SetAlpha(1)
        dragFrom, dragTarget = nil, nil
        p:SetScript("OnUpdate", nil)
        dragGhost:Hide()
        dropLine:Hide()
    end

    local function finishDrag()
        if not dragFrom then return end
        local fromIdx, toIdx = dragFrom, dragTarget or dragFrom
        cancelDrag()
        if fromIdx == toIdx then p:Refresh() else moveSource(fromIdx, toIdx) end
    end

    local function dragTick()
        if not dragFrom then return end
        local mouseDownFn = _G.IsMouseButtonDown
        if type(mouseDownFn) == "function" and not mouseDownFn("LeftButton") then
            finishDrag()
            return
        end
        local cy
        if type(GetCursorPosition) == "function" then
            local _, rawY = GetCursorPosition()
            local scale = (p.GetEffectiveScale and p:GetEffectiveScale()) or 1
            if not ns.PlainNum(scale) or scale <= 0 then scale = 1 end
            if ns.PlainNum(rawY) then cy = rawY / scale end
        end
        updateDragPreview(cy)
    end

    local function startDrag(idx)
        local r = p.srcRows[idx]
        if not r or not r._key then return end
        if not dragGhost then buildDragPreview() end
        dragFrom = idx
        dragTarget = idx
        dragGhost.rank:SetText(tostring(idx))
        dragGhost.name:SetText(r.name:GetText() or "")
        r:SetAlpha(0.35)
        dragGhost:Show()
        p:SetScript("OnUpdate", dragTick)
        dragTick()
    end

    p:HookScript("OnHide", cancelDrag)
    sView:SetScript("OnHide", cancelDrag)
    p._updateDragPreview = updateDragPreview

    p.srcRows = {}
    local function sourceRow(i)
        if p.srcRows[i] then return p.srcRows[i] end
        local r = CreateFrame("Frame", nil, srcBox)
        r:SetSize(LW - 2, ROW_H)
        r:SetPoint("TOPLEFT", 1, -(i - 1) * ROW_H)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(r)
        UI.SetColor(r.bg, C.stone2, 0)
        if i > 1 then
            local sep = r:CreateTexture(nil, "ARTWORK")
            sep:SetPoint("TOPLEFT", UI.BOX_PAD, 0)
            sep:SetPoint("TOPRIGHT", -UI.BOX_PAD, 0)
            sep:SetHeight(1)
            UI.SetColor(sep, C.edge, 0.70)
        end
        r:EnableMouse(true)
        r:RegisterForDrag("LeftButton")

        r.grip = UI.Unsnap(r:CreateTexture(nil, "ARTWORK"))
        r.grip:SetSize(16, 16)
        r.grip:SetPoint("LEFT", 6, 0)
        ns.Media.SetIcon(r.grip, "grip")

        r.rank = UI.Text(r, 13, C.text3, "num")
        r.rank:SetPoint("LEFT", 26, 0)
        r.name = UI.Text(r, 13, C.text, "body")
        r.name:SetPoint("LEFT", 44, 0)
        r.name:SetWidth(170)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)

        -- Keep the click alternative visible, even before the first drag.
        local function hover(on)
            UI.Tint(r.grip, on and C.text2 or C.textDim)
            UI.SetColor(r.bg, C.stone2, on and not dragFrom and 0.55 or 0)
            r.upBtn:SetAlpha(on and 1 or 0.80)
            r.downBtn:SetAlpha(on and 1 or 0.80)
        end
        local function enter(self)
            hover(true)
            local tip = _G.GameTooltip
            if not tip or dragFrom then return end
            tip:SetOwner(self, UI.TipAnchor(self))
            tip:ClearLines()
            UI.TipHeader(tip, r.name:GetText(), C.gold)
            local hint = r._belowVendor and L.PRICE_BELOW_VENDOR or r._key == "vendor" and L.PRICE_VENDOR_HINT or L.PRICE_HINT
            tip:AddLine(hint, C.text2[1], C.text2[2], C.text2[3], true)
            tip:Show()
        end
        local function leave() hover(false); hideTip() end
        r:SetScript("OnEnter", enter)
        r:SetScript("OnLeave", leave)
        r:SetScript("OnDragStart", function() hideTip(); startDrag(i) end)
        r:SetScript("OnDragStop", finishDrag)

        r.downBtn = UI.IconButton(r, 22, "chevron-down", C.text2, C.white, function()
            moveSource(i, i + 1)
        end, true, srcBox)
        r.upBtn = UI.IconButton(r, 22, "chevron-up", C.text2, C.white, function()
            moveSource(i, i - 1)
        end, true, srcBox)
        for _, b in ipairs({ r.upBtn, r.downBtn }) do
            b:HookScript("OnEnter", function() hover(true) end)
            b:HookScript("OnLeave", function() hover(false) end)
        end

        local sw = UI.Switch(r,
            function()
                return r._key and (r._key == "vendor" or ns.db.prices.enabled[r._key] ~= false)
            end,
            function(v)
                if r._key and r._key ~= "vendor" then
                    ns.Prices.SetEnabled(r._key, v)
                end
            end, srcBox)
        sw:SetPoint("RIGHT", -UI.BOX_PAD, 0)
        sw:HookScript("OnEnter", function(self)
            if r._belowVendor then enter(self) else hover(true) end
        end)
        sw:HookScript("OnLeave", leave)
        r.onBtn = sw
        r.downBtn:SetPoint("RIGHT", -UI.BOX_PAD - 38, 0)
        r.upBtn:SetPoint("RIGHT", r.downBtn, "LEFT", -2, 0)
        hover(false)

        p.srcRows[i] = r
        return r
    end

    local expanded = false
    p.missingBtn = UI.ActionButton(sView, 184, 24, "chevron-down", "", "ghost", function()
        expanded = not expanded
        p:Refresh()
    end)
    p.missingBtn:SetPoint("TOPLEFT", srcBox, "BOTTOMLEFT", 0, -6)
    p.missing = UI.Text(sView, 12, C.text3, "body")
    p.missing:SetPoint("TOPLEFT", p.missingBtn, "BOTTOMLEFT", 0, -5)
    p.missing:SetWidth(LW)
    p.missing:SetJustifyH("LEFT")
    p.missing:SetWordWrap(true)

    -- Only offer a TSM price while the search can reach it.
    local tsmLbl = UI.Caption(sView, L.OPT_TSM_SOURCE)
    p.tsmLbl = tsmLbl
    p.tsmHint = UI.Text(sView, 12, C.amber, "body")
    p.tsmHint:SetPoint("RIGHT", tsmLbl, "LEFT", LW, 0)
    p.tsmHint:SetJustifyH("RIGHT")
    p.tsmHint:SetText(L.TSM_SOURCE_UNAVAILABLE)

    local tsmOptions = {
        { value = "DBMinBuyout",     label = "MinBuyout",  tipKey = "TIP_TSM_MINBUYOUT" },
        { value = "DBMarket",        label = "DBMarket",   tipKey = "TIP_TSM_MARKET" },
        { value = "DBRegionSaleAvg", label = "RegionSale", tipKey = "TIP_TSM_REGION" },
        { value = "AHDBMinBuyout",   label = "AHDBMin",    tipKey = "TIP_TSM_AHDB" },
    }
    p.tsmSeg = UI.Segmented(sView, LW, 28, tsmOptions, function() return ns.db.prices.tsmSource end, function(v)
        ns.db.prices.tsmSource = v
        ns.Prices.InvalidateCache()
        ns.Emit("PRICES_UPDATED")
    end)
    p.tsmSeg:SetPoint("TOPLEFT", tsmLbl, "BOTTOMLEFT", 0, -6)
    for i, button in ipairs(p.tsmSeg.buttons) do
        local option = tsmOptions[i]
        button:HookScript("OnEnter", function(self)
            local tip = _G.GameTooltip
            if not tip then return end
            tip:SetOwner(self, UI.TipAnchor(self))
            tip:ClearLines()
            UI.TipHeader(tip, L.OPT_TSM_SOURCE, C.gold, option.value, C.text)
            tip:AddLine(L[option.tipKey], C.text2[1], C.text2[2], C.text2[3], true)
            if not ns.Prices.IsTSMSourceValid(option.value) then
                UI.TipSpacer(tip)
                tip:AddLine(L.TIP_TSM_SOURCE_UNAVAILABLE, C.amber[1], C.amber[2], C.amber[3], true)
            end
            tip:Show()
        end)
        button:HookScript("OnLeave", hideTip)
    end

    -- Right: what is taken off, how loot is valued
    local costs = UI.Box(sView, RX, -PAGE_Y, RW, L.SEC_COSTS_FEES)
    p.tAH = costs:Add(UI.Toggle(costs, costs.inner, L.OPT_AH_CUT, nil,
        function() return ns.db.prices.deductAHCut end,
        function(v)
            ns.db.prices.deductAHCut = v
            ns.Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end))
    p.tRep = costs:Add(UI.Toggle(costs, costs.inner, L.OPT_REPAIRS, nil,
        function() return ns.db.prices.deductRepairs end,
        function(v)
            ns.db.prices.deductRepairs = v
            ns.Emit("TRACKER_UPDATED")
        end))
    p.tCons = costs:Add(UI.Toggle(costs, costs.inner, L.OPT_CONSUMABLES, nil,
        function() return ns.db.prices.deductConsumables end,
        function(v)
            ns.db.prices.deductConsumables = v
            if v and ns.Tracker and ns.Tracker.SnapshotConsumables then
                ns.Tracker.SnapshotConsumables()
            end
            ns.Emit("TRACKER_UPDATED")
        end))

    local value = UI.Box(sView, RX, -PAGE_Y - 20 - costs.used - 18, RW, L.SEC_VALUATION_FILTER)
    p.tBoP = value:Add(UI.Toggle(value, value.inner, L.OPT_BOP_DE, L.OPT_BOP_DE_SUB,
        function() return ns.db.prices.bopUseDisenchant end,
        function(v)
            ns.db.prices.bopUseDisenchant = v
            ns.Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end))
    p.tTrashBoE = value:Add(UI.Toggle(value, value.inner, L.OPT_TRASH_BOE, L.OPT_TRASH_BOE_SUB,
        function() return ns.db.prices.protectTrashBoE ~= false end,
        function(v)
            ns.db.prices.protectTrashBoE = v
            ns.Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end))

    local belowValue = -PAGE_Y - 40 - costs.used - 18 - value.used - 18
    local profitLbl = UI.Caption(sView, L.OPT_MIN_PROFIT)
    profitLbl:SetPoint("TOPLEFT", RX, belowValue)

    local margins = {
        { value = 0,  label = "0%" },
        { value = 5,  label = "5%" },
        { value = 10, label = "10%" },
        { value = 20, label = "20%" },
        { value = 30, label = "30%" },
    }
    p.profitSeg = UI.Segmented(sView, RW, 28, margins, ns.Prices.GetMinProfitPct, function(v)
        ns.db.prices.deMinMarginPct = v
        ns.Prices.InvalidateCache()
        ns.Emit("PRICES_UPDATED")
    end)
    p.profitSeg:SetPoint("TOPLEFT", RX, belowValue - 20)
    for i, button in ipairs(p.profitSeg.buttons) do
        local option = margins[i]
        button:HookScript("OnEnter", function(self)
            local tip = _G.GameTooltip
            if not tip then return end
            tip:SetOwner(self, UI.TipAnchor(self))
            tip:ClearLines()
            UI.TipHeader(tip, L.OPT_MIN_PROFIT, C.gold, option.label, C.text)
            tip:AddLine(L.OPT_MIN_PROFIT_TIP, C.text2[1], C.text2[2], C.text2[3], true)
            UI.TipSpacer(tip)
            local example = ns.db.prices.deductAHCut and L.OPT_MIN_PROFIT_CUT or L.OPT_MIN_PROFIT_NO_CUT
            local listing = ns.Prices.MinAuctionPrice(1000, option.value)
            tip:AddLine(example:format(ns.FormatGold(listing)), C.text[1], C.text[2], C.text[3], true)
            tip:Show()
        end)
        button:HookScript("OnLeave", hideTip)
    end

    local qLbl = UI.Caption(sView, L.OPT_MIN_QUALITY)

    p.qSeg = UI.Segmented(sView, LW, 28, {
        { value = 0, label = L.QUALITY_0, dotColor = UI.QUALITY[0] },
        { value = 1, label = L.QUALITY_1, dotColor = UI.QUALITY[1] },
        { value = 2, label = L.QUALITY_2, dotColor = UI.QUALITY[2] },
        { value = 3, label = L.QUALITY_3, dotColor = UI.QUALITY[3] },
    }, function() return ns.db.prices.minQuality end, function(v)
        ns.db.prices.minQuality = v
    end)
    p.qSeg:SetPoint("TOPLEFT", qLbl, "BOTTOMLEFT", 0, -6)

    local missing = {}
    local lastExpanded
    local lastSrcCount, lastMissStr, lastTsmActive = nil, nil, nil

    function p:Refresh()
        if viewMode == "rules" and p.rulesView then
            p.rulesView:Refresh()
        end
        local ruleCount = viewMode == "rules" and p.rulesView.count or ns.Prices.CountItemRules()
        if p._ruleCount ~= ruleCount then
            p._ruleCount = ruleCount
            p.sections.buttons[2].fs:SetText(ruleCount > 0 and L.RULES_BTN_FMT:format(ruleCount) or L.RULES_BTN)
        end

        if viewMode == "rules" then return end
        local prio = ns.db.prices.priority
        local vendor, tsmActive = nil, false
        for i = #missing, 1, -1 do missing[i] = nil end
        srcCount = 0
        for i = 1, #prio do
            local key = prio[i]
            if ns.Prices.IsInstalled(key) then
                srcCount = srcCount + 1
                local r = sourceRow(srcCount)
                local on = key == "vendor" or ns.db.prices.enabled[key] ~= false
                -- A newly loaded addon can change which source is under the pointer.
                if r._key ~= key or r._prio ~= i then
                    if dragFrom then cancelDrag() end
                    UI.RebindRow(srcBox)
                end
                r._key, r._prio, r._belowVendor = key, i, vendor ~= nil
                if key == "vendor" then vendor = r end
                if key == "tsm" then tsmActive = on and not r._belowVendor end
                r.rank:SetText(r._belowVendor and "" or tostring(srcCount))
                r.name:SetText(L[SOURCE_NAMES[key]] or key)
                local nc = on and not r._belowVendor and C.text or C.text3
                r.name:SetTextColor(nc[1], nc[2], nc[3], 1)
                r:SetAlpha(dragFrom == srcCount and 0.35 or 1)
                r.onBtn:SetShown(key ~= "vendor")
                r.onBtn:Sync(r._belowVendor)
                r:Show()
            else
                missing[#missing + 1] = L[SOURCE_NAMES[key]] or key
            end
        end
        for i = srcCount + 1, #p.srcRows do
            if p.srcRows[i]._key then
                if dragFrom then cancelDrag() end
                UI.RebindRow(srcBox)
            end
            p.srcRows[i]._key, p.srcRows[i]._prio, p.srcRows[i]._belowVendor = nil, nil, nil
            p.srcRows[i]:Hide()
        end
        for i = 1, srcCount do
            p.srcRows[i].upBtn:SetShown(i > 1)
            p.srcRows[i].downBtn:SetShown(i < srcCount)
            p.srcRows[i].grip:SetShown(srcCount > 1)
        end
        if vendor and vendor ~= p.srcRows[srcCount] then
            if not p.vendorStop then
                p.vendorStop = UI.Text(srcBox, 12, C.gold, "strong")
                p.vendorStop:SetText(L.PRICE_STOP)
            end
            p.vendorStop:ClearAllPoints()
            p.vendorStop:SetPoint("RIGHT", vendor.upBtn, "LEFT", -8, 0)
            p.vendorStop:Show()
        elseif p.vendorStop then
            p.vendorStop:Hide()
        end
        local missStr = #missing > 0 and table.concat(missing, ", ") or ""
        p.tsmHint:SetShown(tsmActive and not ns.Prices.IsTSMSourceValid(ns.db.prices.tsmSource))
        p.tsmSeg:Sync()

        if expanded ~= lastExpanded or srcCount ~= lastSrcCount or missStr ~= lastMissStr or tsmActive ~= lastTsmActive then
            lastSrcCount, lastMissStr, lastTsmActive = srcCount, missStr, tsmActive
            srcBox:SetHeight(srcCount * ROW_H)
            lastExpanded = expanded
            p.missingBtn:SetShown(missStr ~= "")
            p.missingBtn:SetAction(expanded and "chevron-up" or "chevron-down", L.PRICE_HIDE:format(#missing))
            p.missing:SetShown(expanded and missStr ~= "")
            p.missing:SetText(missStr)
            p.tsmLbl:SetShown(tsmActive)
            p.tsmSeg:SetShown(tsmActive)

            -- Below the sources everything moves up with them
            local y = -PAGE_Y - 20 - srcCount * ROW_H
            if missStr ~= "" then y = y - 30 end
            if expanded and missStr ~= "" then
                -- The client may not have measured a fresh text yet: never less than its width asks for.
                local h = p.missing.GetStringHeight and p.missing:GetStringHeight() or 0
                local w = p.missing.GetUnboundedStringWidth and p.missing:GetUnboundedStringWidth() or 0
                local lines = ns.PlainNum(w) and math.ceil(w * 1.05 / LW) or 1
                y = y - 8 - math.max(15 * math.max(1, lines), ns.PlainNum(h) and math.ceil(h) or 0)
            end
            if tsmActive then
                tsmLbl:ClearAllPoints()
                tsmLbl:SetPoint("TOPLEFT", LX, y - 18)
                y = y - 66
            end
            qLbl:ClearAllPoints()
            qLbl:SetPoint("TOPLEFT", LX, y - 18)
        end

        p.tAH:Sync()
        p.tRep:Sync()
        p.tCons:Sync()
        p.tBoP:Sync()
        p.tTrashBoE:Sync()
        p.profitSeg:Sync()
        p.qSeg:Sync()
    end
    return p
end

function Window.Pages.hud(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)
    local function changed() ns.Emit("HUD_CHANGED") end
    local LX, LW = SET_LX, SET_LW
    local RX, RW = SET_RX, SET_RW

    pageTitle(p, L.SETTINGS)
    p.tShow = UI.Toggle(p, 140, L.HUD_VISIBLE, nil, function() return ns.db.hud.shown end,
        function(v) ns.HUD.SetShown(v) end, 28)
    p.tShow:SetPoint("TOPRIGHT", -Window.Layout.PAD - UI.BOX_PAD, -14)

    local function groupBelow(previous, caption)
        local group = UI.Box(p, 0, 0, previous:GetWidth(), caption)
        group:ClearAllPoints()
        group:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -38)
        return group
    end

    local look = UI.Box(p, LX, -PAGE_Y, LW, L.SEC_HUD_MODE)
    p.modeSeg = UI.Segmented(look, look.inner, 28, {
        { value = "compact", label = L.MODE_COMPACT, icon = "tile" },
        { value = "micro", label = L.MODE_MICRO, icon = "micro" },
    }, function() return ns.db.hud.mode end, function(v)
        ns.HUD.SetMode(v)
    end)
    look:Add(p.modeSeg, 44)

    p.scaleSl = UI.PercentSlider(look, look.inner, L.OPT_SCALE, 70, 150, 100,
        function() return ns.db.hud.scale end,
        function(v) ns.db.hud.scale = v; changed() end,
        function(v) return (v < 90 and L.SCALE_SMALL or "%d%%"):format(v) end)
    look:Add(p.scaleSl, 50)

    p.alphaSl = UI.PercentSlider(look, look.inner, L.OPT_OPACITY, 0, 100, 90,
        function() return ns.db.hud.bgAlpha end,
        function(v) ns.db.hud.bgAlpha = v; changed() end)
    look:Add(p.alphaSl, 50)

    p.tFrame = look:Add(UI.Toggle(look, look.inner, L.OPT_FRAMELESS, nil,
        function() return ns.db.hud.frameless end,
        function(v) ns.db.hud.frameless = v; changed() end))

    local session = groupBelow(look, L.TAB_SESSION)
    p.tAutoStart = session:Add(UI.Toggle(session, session.inner, L.OPT_AUTO_START, nil,
        function() return ns.db.hud.autoStart == true end,
        function(v) ns.db.hud.autoStart = v; changed() end))
    p.tAutoStart.tip = L.OPT_AUTO_START_TIP
    p.tAutoPause = session:Add(UI.Toggle(session, session.inner, L.OPT_AUTO_PAUSE, nil,
        function() return ns.db.hud.autoPauseIdle end,
        function(v)
            ns.db.hud.autoPauseIdle = v
            if ns.Tracker and ns.Tracker.CheckIdleAutoPause then
                ns.Tracker.CheckIdleAutoPause()
            end
            changed()
        end))
    p.tAutoPause.tip = L.OPT_AUTO_PAUSE_TIP

    local behave = groupBelow(session, L.SEC_HUD_BEHAVIOR)
    p.tClick = behave:Add(UI.Toggle(behave, behave.inner, L.OPT_COMBAT_CLICK, nil,
        function() return ns.db.hud.clickThroughCombat end,
        function(v) ns.db.hud.clickThroughCombat = v; changed() end))
    p.tClick.tip = L.OPT_COMBAT_CLICK_TIP
    p.tLock = behave:Add(UI.Toggle(behave, behave.inner, L.OPT_LOCK_HUD, nil,
        function() return ns.db.hud.locked end,
        function(v) ns.db.hud.locked = v; changed() end))
    p.tMini = behave:Add(UI.Toggle(behave, behave.inner, L.OPT_MINIMAP, nil,
        function() return ns.db.minimap.show end,
        function(v)
            ns.db.minimap.show = v
            if ns.MinimapButton then ns.MinimapButton.Refresh() end
        end))

    local shown = UI.Box(p, RX, -PAGE_Y, RW, L.SEC_HUD_PARTS)
    local parts = {
        { key = "showSessionTotal", label = L.PART_TOTAL },
        { key = "showSplit",        label = L.PART_SPLIT, tileOnly = true },
        { key = "showLootTicker",   label = L.PART_LOOT,  tileOnly = true },
        { key = "showRunTimer",     label = L.PART_RUN },
        { key = "showResetBtn",     label = L.PART_RESET },
        { key = "showDisenchant",   label = L.PART_DE },
        { key = "showBagActions",   label = L.PART_BAG_ACTIONS },
    }
    p.partToggles = {}
    p.partDefs = parts
    for i = 1, #parts do
        local def = parts[i]
        p.partToggles[i] = shown:Add(UI.Toggle(shown, shown.inner, def.label, nil,
            function() return ns.db.hud[def.key] end,
            function(v) ns.db.hud[def.key] = v; changed() end))
        if def.key == "showLootTicker" then
            local sortRow = shown:Add(UI.Row(shown, shown.inner, L.PART_LOOT_SORT, 40))
            p.sortRow = sortRow
            p.sortSeg = UI.Segmented(sortRow, 162, 26, {
                { value = "value",  label = L.SORT_VALUE },
                { value = "latest", label = L.SORT_LATEST },
            }, function() return ns.db.hud.lootSort end, function(v)
                ns.db.hud.lootSort = v
                changed()
            end)
            p.sortSeg:SetPoint("RIGHT", 0, 0)
        end
    end
    local lockRow = shown:Add(UI.Row(shown, shown.inner, L.PART_LOCKOUTS, 40))
    p.lockSeg = UI.Segmented(lockRow, 162, 26, {
        { value = "auto",   label = L.LOCK_AUTO },
        { value = "always", label = L.LOCK_ALWAYS },
        { value = "off",    label = L.LOCK_OFF },
    }, function() return ns.db.hud.lockoutDisplay end, function(v)
        ns.db.hud.lockoutDisplay = v
        changed()
    end)
    p.lockSeg:SetPoint("RIGHT", 0, 0)

    local drops = groupBelow(shown, L.SEC_HUD_INSTANCES_ALERTS)
    p.tDrop = drops:Add(UI.Toggle(drops, drops.inner, L.PART_DROP_ALERT, nil,
        function() return ns.db.hud.dropAlert end,
        function(v) ns.db.hud.dropAlert = v; changed() end))
    local dropRow = drops:Add(UI.Row(drops, drops.inner, L.PART_DROP_FROM, 40))
    p.dropRow = dropRow
    p.dropSeg = UI.Segmented(dropRow, 184, 26, {
        { value = 10,  label = "10g" },
        { value = 20,  label = "20g" },
        { value = 50,  label = "50g" },
        { value = 100, label = "100g" },
    }, function() return ns.db.hud.dropAlertGold end, function(v)
        ns.db.hud.dropAlertGold = v
        changed()
    end)
    p.dropSeg:SetPoint("RIGHT", 0, 0)

    local lastMicro, lastFrame, lastLoot, lastDrop
    function p:Refresh()
        local isMicro = (ns.db.hud.mode == "micro")
        local isFrameless = ns.db.hud.frameless and true or false
        local loot, drop = ns.db.hud.showLootTicker, ns.db.hud.dropAlert
        if lastMicro ~= isMicro or lastFrame ~= isFrameless or lastLoot ~= loot or lastDrop ~= drop then
            lastMicro, lastFrame, lastLoot, lastDrop = isMicro, isFrameless, loot, drop
            p.alphaSl:SetShown(not isFrameless)
            for i, def in ipairs(parts) do
                p.partToggles[i]:SetShown(not def.tileOnly or not isMicro)
            end
            p.sortRow:SetShown(not isMicro and loot)
            dropRow:SetShown(drop)
            look:Reflow()
            shown:Reflow()
            drops:Reflow()
        end
        p.tShow:Sync()
        p.modeSeg:Sync()
        p.scaleSl:Sync()
        p.alphaSl:SetSoftDisabled(isFrameless, L.OPT_OPACITY_FRAMELESS)
        p.tFrame:Sync()
        p.tLock:Sync()
        p.tClick:Sync()
        p.tMini:Sync()
        p.tAutoPause:Sync()
        p.tAutoStart:Sync()
        for i = 1, #p.partToggles do
            local t = p.partToggles[i]
            if p.partDefs[i].tileOnly then
                t:SetSoftDisabled(isMicro)
                t:SetNote(isMicro and L.TILE_ONLY or nil)
            end
            t:Sync()
        end
        p.sortSeg:SetSoftDisabled(isMicro or not ns.db.hud.showLootTicker)
        p.lockSeg:Sync()
        p.tDrop:Sync()
        p.dropSeg:SetSoftDisabled(not ns.db.hud.dropAlert)
    end
    return p
end
