local _, ns = ...
local Window, UI = ns.Window, ns.UI
local C = UI.COLOR
local CAP = Window.Layout.CAP
local HEAD_H = Window.Layout.HEAD_H
local KPI_CELL_W = Window.Layout.KPI_CELL_W
local LEFT_W = Window.Layout.LEFT_W
local LOWER_H = Window.Layout.LOWER_H
local PAD = Window.Layout.PAD
local RIGHT_W = Window.Layout.RIGHT_W
local ROW_Y = Window.Layout.ROW_Y
local hideTip = Window.Layout.hideTip
local kpiCard = Window.Layout.kpiCard
local kpiPanel = Window.Layout.kpiPanel
local pageTitle = Window.Layout.pageTitle
local sectionCard = Window.Layout.sectionCard

local PLAY_HOVER_WIN = { 0.118, 0.302, 0.204 }
local statsBuf = {}
-- The recent list shares a single line with both a timer and a gold value.
-- Leave names in the history and in the hover text exactly as the client sent them.
local shortRunNames = {
    ["Die Schwarzschlundfeste"] = "Schwarzschlundfeste",
    ["Der Tempel von Atal'Hakkar"] = "Versunkener Tempel",
    ["The Temple of Atal'Hakkar"] = "Sunken Temple",
    ["Excavation Site: Wetlands"] = "Excavation Site",
    ["Ausgrabungsstätte: Sumpfland"] = "Ausgrabungsstätte",
}

function Window.Pages.session(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)
    local confirmNewUntil = 0
    local confirmBest, confirmBestUntil
    local lootOffset = 0
    local runsMode = "recent"
    local recentOffset = 0
    local sc = {}
    local fullSrcMap = ns.LootTip.SourceNames()
    local UPPER_KPI_NET = ns.Upper(L.KPI_NET)
    local UPPER_KPI_SESSION = ns.Upper(L.KPI_SESSION)
    local UPPER_LOCKOUTS = ns.Upper(L.LOCKOUTS_LABEL)

    pageTitle(p, L.TAB_SESSION)
    local strip = kpiPanel(p)
    p.kpis = {}
    local kpiDefs = {
        { L.KPI_GPH,   C.gold },
        { L.KPI_SESSION, C.text },
        { L.GOLD_RECEIVED, C.okText },
        { L.KPI_TIME,  C.text },
    }
    for i = 1, 4 do
        local box = kpiCard(strip, i, kpiDefs[i][1], kpiDefs[i][2])
        if i == 1 then
            box.unit = UI.Text(box, 13, C.text3, "strong")
            box.unit:SetPoint("BOTTOMLEFT", box.val, "BOTTOMRIGHT", 2, 2)
            box.unit:SetText(L.GPH_SUFFIX)
        end
        if i == 1 or i == 2 or i == 3 then
            box:EnableMouse(true)
            box:SetScript("OnEnter", function(self)
                local tip = _G.GameTooltip
                if not tip then return end
                local st = ns.Tracker.GetStats()
                tip:SetOwner(self, UI.TipAnchor(self))
                tip:ClearLines()
                if i ~= 3 then UI.TipHeader(tip, L.KPI_SESSION, C.gold) end
                UI.AddReceipts(tip, st)
                if i ~= 3 then
                    UI.TipSpacer(tip)
                    UI.AddBreakdown(tip, st, true, true)
                end
                if st.pendingCount > 0 then UI.TipRow(tip, L.PRICE_PENDING, tostring(st.pendingCount), C.text2, C.amber) end
                UI.TipSpacer(tip)
                tip:AddLine(i == 3 and L.TIP_RECEIVED or L.TIP_CONFIRMED, C.text2[1], C.text2[2], C.text2[3], true)
                if i == 3 and st.ahEstCopper > 0 then
                    tip:AddLine(L.STATS_FOOTNOTE, C.text3[1], C.text3[2], C.text3[3], true)
                end
                tip:Show()
            end)
            box:SetScript("OnLeave", hideTip)
        elseif i == 4 then
            box.dot = box:CreateTexture(nil, "ARTWORK")
            box.dot:SetSize(6, 6)
            box.dot:SetPoint("BOTTOMLEFT", 14, 12)
            UI.SetColor(box.dot, C.textDim, 1)
            box.sub:ClearAllPoints()
            box.sub:SetPoint("LEFT", box.dot, "RIGHT", 6, 0)
            box.sub:SetWidth(KPI_CELL_W - 34)
        end
        p.kpis[i] = box
    end

    -- Left: looted items, ten rows at a time
    local LOOT_ROWS = 10
    local lootBox = sectionCard(p, LEFT_W, LOWER_H, L.SEC_LOOT)
    lootBox:SetPoint("TOPLEFT", PAD, ROW_Y)
    lootBox:EnableMouse(true)
    if lootBox.EnableMouseWheel then lootBox:EnableMouseWheel(true) end
    lootBox:SetScript("OnMouseWheel", function(_, delta)
        local nItems = sc.sortedCount or #ns.Tracker.GetSortedItems()
        local maxOff = math.max(0, nItems - LOOT_ROWS)
        if maxOff == 0 then return end
        local step = (ns.PlainNum(delta) and delta > 0) and -1 or 1
        local nextOff = math.max(0, math.min(maxOff, lootOffset + step))
        if nextOff ~= lootOffset then
            lootOffset = nextOff
            p:Refresh()
        end
    end)
    p.lootBox = lootBox

    local function showWinNewTip(self)
        local tip = _G.GameTooltip
        if not tip then return end
        local now = ns.Now()
        local st = ns.Tracker.GetStats(now)
        tip:SetOwner(self, UI.TipAnchor(self))
        tip:ClearLines()
        UI.TipHeader(tip, L.BTN_NEW_SESSION, C.gold)
        if st.hasData then
            local star = (st.ahEstCopper or 0) > 0 and "*" or ""
            UI.TipRow(tip, L.TIP_NEW_CURRENT,
                ("%s%s · %s"):format(ns.FormatGold(st.net, true), star, ns.FormatDuration(st.elapsed, true)),
                C.text2, C.text)
            UI.TipSpacer(tip)
        end
        local confirm = now < confirmNewUntil
        tip:AddLine(confirm and L.TIP_NEW_CONFIRM or L.TIP_NEW_SESSION,
            confirm and C.emberRim[1] or C.text2[1],
            confirm and C.emberRim[2] or C.text2[2],
            confirm and C.emberRim[3] or C.text2[3], true)
        tip:Show()
    end

    local confirmSession
    function p:RequestNew()
        if not ns.Tracker.GetStats().hasData then return end
        confirmSession, confirmNewUntil = ns.db.session, ns.Now() + 4
        p:Refresh()
        C_Timer.After(4.1, function() if p:IsVisible() then p:Refresh() end end)
    end
    p:SetScript("OnHide", function()
        confirmSession, confirmNewUntil = nil, 0
        confirmBest = nil
    end)
    p.newBtn = UI.ActionButton(p, 86, 26, "plus", L.BTN_NEW_SHORT, "stone", function(self)
        if confirmSession ~= ns.db.session or ns.Now() >= confirmNewUntil then
            p:RequestNew()
            if _G.GameTooltip and _G.GameTooltip:IsOwned(self) then showWinNewTip(self) end
            return
        end
        confirmSession = nil
        confirmNewUntil = 0
        ns.Tracker.NewSession()
        if _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(self) then
            showWinNewTip(self)
        end
        ns.Print(L.MSG_SESSION_RESET)
    end)
    p.newBtn:SetPoint("TOPRIGHT", -PAD, -15)
    p.newBtn:HookScript("OnEnter", showWinNewTip)
    p.newBtn:HookScript("OnLeave", hideTip)

    p.playBtn = UI.ActionButton(p, 104, 26, "play", L.BTN_START, "stone", function()
        confirmNewUntil = 0
        ns.Tracker.TogglePause()
    end)
    p.playBtn:SetPoint("RIGHT", p.newBtn, "LEFT", -8, 0)

    -- Non-secure slot for UIParent-parented 1-click Disenchant overlay (zero combat taint)
    p.deSlot = CreateFrame("Frame", nil, p)
    p.deSlot:SetSize(Window.Layout.DE_WIDTH, 26)
    p.deSlot:SetPoint("RIGHT", p.playBtn, "LEFT", -8, 0)
    p.deSlot:Hide()

    p.lootEmpty = UI.Hint(lootBox, 14, C.text2)
    p.lootEmpty:SetPoint("CENTER", 0, -HEAD_H / 2)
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
        statsBuf, sc = {}, {}
        confirmSession, confirmNewUntil = nil, 0
        for _, row in ipairs(p.lootRows) do
            row._entry, row.pressedItem = nil, nil
            -- A release over a replacement row must still cancel the click.
            if row.pressedSession then row.pressedSession = false end
        end
    end)
    for i = 1, LOOT_ROWS do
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

        r.srcBg = r:CreateTexture(nil, "BACKGROUND", nil, 2)
        r.srcBg:SetSize(64, 18)
        r.srcBg:SetPoint("RIGHT", r.val, "LEFT", -6, 0)
        UI.SetColor(r.srcBg, C.stone2, 0)
        r.srcBorder = UI.RectBorder(r, r.srcBg, C.edge, 0)
        r.src = UI.Text(r, 12, C.text3, "caps")
        r.src:SetPoint("CENTER", r.srcBg, "CENTER", 0, 0)

        r.qty = UI.Text(r, 13, C.text3, "num")
        r.qty:SetPoint("RIGHT", r.srcBg, "LEFT", -6, 0)
        r.qty:SetWidth(36)
        r.qty:SetJustifyH("RIGHT")

        r.name = UI.Text(r, 13, C.text, "body")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
        r.name:SetPoint("RIGHT", r.srcBg, "LEFT", -6, 0)
        r.name:SetJustifyH("LEFT")
        r.name:SetHeight(30)
        r.name:SetWordWrap(true)
        if r.name.SetMaxLines then r.name:SetMaxLines(2) end

        function r:ShowLootTip()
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
        r:SetScript("OnEnter", r.ShowLootTip)
        r:SetScript("OnLeave", function(self)
            UI.SetColor(self.hl, C.stone2, 0)
            hideTip()
        end)
        r:SetScript("OnMouseDown", function(self)
            self.pressedItem, self.pressedSession = self._entry, ns.db.session
        end)
        r:SetScript("OnClick", function(self, btn)
            local item, session = self.pressedItem, self.pressedSession
            self.pressedItem, self.pressedSession = nil, nil
            if not self._entry or (session ~= nil and (session ~= ns.db.session or item ~= self._entry)) then return end
            if btn == "RightButton" then
                if ns.ItemRules and ns.ItemRules.ShowPopover then
                    ns.ItemRules.ShowPopover(self, {
                        id = self._entry.id,
                        key = self._entry.key,
                        link = self._entry.link,
                        name = self._entry.name,
                        quality = self._entry.quality,
                        icon = self._entry.icon,
                        vendorPrice = self._entry.vendorPrice,
                        ambiguousVariant = self._entry.ambiguousVariant,
                        entry = self._entry,
                        session = ns.db.session,
                    }, false)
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
        end)
        p.lootRows[i] = r
    end

    p.lootCount = UI.Text(lootBox, 12, C.text3, "body")
    p.lootCount:SetPoint("TOPRIGHT", 0, -8)

    -- Right Top: 5/h Lockouts + 1-Click Reset
    local LOCK_H, PB_H, GAP = 190, 108, 12
    local lockBox = sectionCard(p, RIGHT_W, LOCK_H)
    lockBox:SetPoint("TOPRIGHT", -PAD, ROW_Y)
    p.lockHead = lockBox.head
    lockBox:EnableMouse(true)
    lockBox:SetScript("OnEnter", function(self) ns.Lockouts.ShowLockoutTooltip(self) end)
    lockBox:SetScript("OnLeave", hideTip)

    -- Only when it matters: how long until a visit drops off, or that WoW refused.
    p.lockCount = UI.Text(lockBox, 12, C.text2, "num")
    p.lockCount:SetPoint("TOPRIGHT", 0, -8)

    local slotW = RIGHT_W - 16
    p.visitsEmpty = UI.Hint(lockBox)
    p.visitsEmpty:SetPoint("CENTER", lockBox, "CENTER", 0, 4)
    p.visitsEmpty:SetWidth(slotW - 32)
    p.visitsEmpty:SetJustifyH("CENTER")
    p.visitsEmpty:SetWordWrap(true)
    p.slotRows = {}
    for i = 1, CAP do
        local r = CreateFrame("Frame", nil, lockBox)
        r:SetSize(slotW, 21)
        r:SetPoint("TOPLEFT", 8, -HEAD_H - 7 - (i - 1) * 23)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(r)
        UI.SetColor(r.bg, C.stone, 0.65)
        r.fill = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        r.fill:SetPoint("TOPLEFT", 0, 0)
        r.fill:SetPoint("BOTTOMLEFT", 0, 0)
        r.fill:Hide()
        r.name = UI.Text(r, 13, C.text, "body")
        r.name:SetPoint("LEFT", 9, 0)
        r.name:SetWidth(slotW - 68)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)
        r.timer = UI.Text(r, 13, C.text2, "num")
        r.timer:SetPoint("RIGHT", -7, 0)
        p.slotRows[i] = r
    end

    p.resetBtn = UI.ActionButton(lockBox, slotW, 26, "reset", L.RESET_BTN, "stone", function()
        ns.Lockouts.TriggerReset(false)
    end)
    p.resetBtn:SetPoint("BOTTOMLEFT", 8, 8)
    p.resetBtn:SetPalette(C.stone2, C.stone3, C.edge2, C.text3, C.text, C.text2, 0.90)
    p.resetBtn:HookScript("OnEnter", function(self) ns.Lockouts.ResetTooltip(self) end)
    p.resetBtn:HookScript("OnLeave", hideTip)

    -- Right Middle: Runs (Best times | Recent runs) with 18x18 boss portraits
    local pbBox = sectionCard(p, RIGHT_W, PB_H, L.SEC_RUNS)
    pbBox:SetPoint("TOPRIGHT", -PAD, ROW_Y - LOCK_H - GAP)
    pbBox:EnableMouse(true)
    if pbBox.EnableMouseWheel then pbBox:EnableMouseWheel(true) end
    pbBox:SetScript("OnMouseWheel", function(_, delta)
        local nRuns = sc.runsCount or #(runsMode == "recent" and ns.Tracker.GetRunHistory() or ns.Tracker.GetBestRuns())
        local maxOff = math.max(0, nRuns - 3)
        if maxOff == 0 then return end
        local step = (ns.PlainNum(delta) and delta > 0) and -1 or 1
        local nextOff = math.max(0, math.min(maxOff, recentOffset + step))
        if nextOff ~= recentOffset then
            confirmBest = nil
            recentOffset = nextOff
            p:Refresh()
        end
    end)

    p.runsSeg = UI.Segmented(pbBox, 150, 24, {
        { value = "best",   label = L.RUNS_TAB_BEST },
        { value = "recent", label = L.RUNS_TAB_RECENT },
    }, function() return runsMode end, function(v)
        runsMode = (v == "recent") and "recent" or "best"
        recentOffset, confirmBest = 0, nil
        p:Refresh()
    end)
    p.runsSeg:SetPoint("TOPRIGHT", 0, 0)

    function p.SetRunsView(mode)
        runsMode = (mode == "recent") and "recent" or "best"
        recentOffset, confirmBest = 0, nil
        if p.runsSeg and p.runsSeg.Sync then p.runsSeg:Sync() end
        p:Refresh()
    end

    p.pbEmpty = UI.Hint(pbBox)
    p.pbEmpty:SetPoint("TOPLEFT", 10, -HEAD_H - 12)
    p.pbEmpty:SetWidth(slotW - 4)
    p.pbEmpty:SetJustifyH("LEFT")
    p.pbEmpty:SetText(L.NO_RUNS_YET)

    p.pbRows = {}
    for i = 1, 3 do
        local r = CreateFrame("Button", nil, pbBox)
        r:SetSize(slotW, 23)
        r:SetPoint("TOPLEFT", 8, -HEAD_H - 4 - (i - 1) * 24)
        r:EnableMouse(true)
        if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp") end
        r.hl = r:CreateTexture(nil, "BACKGROUND")
        r.hl:SetAllPoints(r)
        UI.SetColor(r.hl, C.stone2, 0)

        -- Separate non-TRILINEAR portrait texture vs addon vector fallback
        r.bossKey = r:CreateTexture(nil, "BORDER")
        r.bossKey:SetSize(20, 20)
        r.bossKey:SetPoint("LEFT", 2, 0)
        r.bossKey:SetColorTexture(0, 0, 0, 0.90)
        r.bossKey:Hide()

        r.bossIco = UI.Unsnap(r:CreateTexture(nil, "ARTWORK"))
        r.bossIco:SetSize(18, 18)
        r.bossIco:SetPoint("CENTER", r.bossKey, "CENTER", 0, 0)
        r.bossIco:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.bossIco:Hide()

        r.vecIco = UI.Unsnap(r:CreateTexture(nil, "ARTWORK"))
        r.vecIco:SetSize(12, 12)
        r.vecIco:SetPoint("CENTER", r.bossKey, "CENTER", 0, 0)
        ns.Media.SetIcon(r.vecIco, "dungeon")
        r.vecIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 0.95)
        r.vecIco:Hide()

        r.name = UI.Text(r, 13, C.text, "body")
        r.name:SetPoint("LEFT", r.bossKey, "RIGHT", 6, 0)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)

        r.gold = UI.Text(r, 13, C.goldCoin, "num")
        r.gold:SetPoint("RIGHT", -4, 0)
        r.gold:SetWidth(72)
        r.gold:SetJustifyH("RIGHT")
        r.gold:Hide()

        r.best = UI.Text(r, 13, C.gold, "num")
        r.best:SetPoint("RIGHT", -24, 0)
        r.name:SetPoint("RIGHT", r.best, "LEFT", -6, 0)

        local function bestTip(btn)
            local tip = _G.GameTooltip
            if not tip or not r._best then return end
            local armed = confirmBest == r._best and ns.Now() < confirmBestUntil
            tip:SetOwner(btn, UI.TipAnchor(btn))
            tip:ClearLines()
            UI.TipHeader(tip, armed and L.BTN_CONFIRM or L.TIP_CLEAR_BEST, armed and C.emberRim or C.text)
            tip:AddLine(ns.Routes.Title(r._best), C.gold[1], C.gold[2], C.gold[3])
            if armed then tip:AddLine(L.TIP_CLEAR_SPOT_CONFIRM, C.text2[1], C.text2[2], C.text2[3]) end
            tip:Show()
        end
        r.del = UI.IconButton(r, 18, "close", C.edge2, C.emberRim, function(btn)
            if not r._best then return end
            if confirmBest == r._best and ns.Now() < confirmBestUntil then
                confirmBest = nil
                hideTip()
                ns.Tracker.ClearBestRun(r._key, r._best)
                return
            end
            confirmBest, confirmBestUntil = r._best, ns.Now() + 4
            p:Refresh()
            bestTip(btn)
            C_Timer.After(4.1, function()
                if not p:IsVisible() or not confirmBest or ns.Now() < confirmBestUntil then return end
                confirmBest = nil
                p:Refresh()
                if _G.GameTooltip and _G.GameTooltip:IsOwned(btn) then bestTip(btn) end
            end)
        end, true)
        r.del:SetPoint("RIGHT", -2, 0)
        r.del:HookScript("OnEnter", function(self)
            UI.SetColor(r.hl, C.stone2, 0.75)
            bestTip(self)
        end)
        r.del:HookScript("OnLeave", function()
            local armed = confirmBest and confirmBest == r._best and ns.Now() < confirmBestUntil
            UI.SetColor(r.hl, C.emberBg, armed and 0.65 or 0)
            hideTip()
        end)
        local function rowTip(self)
            UI.SetColor(self.hl, C.stone2, 0.75)
            local tip = _G.GameTooltip
            if not tip then return end
            local rec = self._recent
            if rec then
                tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
                tip:ClearLines()
                local zTex = ns.Media.ZoneIcon(rec.name, rec.key)
                local rightTag = rec.isNewPB and L.NEW_PB or rec.char
                local rightCol = rec.isNewPB and C.okText or C.text3
                UI.TipHeader(tip, rec.name or "Instance", C.gold, rightTag, rightCol, zTex, zTex ~= nil)
                UI.TipRow(tip, L.RUN_TIP_DURATION, ns.FormatDuration(rec.duration), C.text2, C.text)
                local route = ns.Routes.Describe(rec)
                if route then tip:AddLine(L.RUN_ROUTE .. ": " .. route, C.text2[1], C.text2[2], C.text2[3], true) end
                local status = ns.Routes.Status(rec)
                if status == "short" or status == "skip" then
                    ns.Routes.AddStatus(tip, rec)
                elseif ns.PlainNum(rec.delta) then
                    local dCol = (rec.delta <= 0) and C.okText or C.amber
                    UI.TipRow(tip, L.RUN_TIP_DELTA, ns.FormatDelta(rec.delta), C.text2, dCol)
                elseif ns.PlainNum(rec.pb) then
                    UI.TipRow(tip, L.RUN_TIP_BEST, ns.FormatDuration(rec.pb), C.text2, C.gold)
                end
                ns.RunReview.AddValue(tip, rec)
                ns.RunReview.AddTypical(tip, rec.key)
                if rec.isNewPB and rec.char then
                    UI.TipRow(tip, L.RUN_TIP_CHAR, rec.char, C.text2, C.text2)
                end
                UI.TipSpacer(tip)
                if status then
                    UI.TipHint(tip, L.TIP_KEY_LCLICK, status == "skip" and L.RUN_UNSKIP or L.RUN_SKIP)
                end
                local chan = ns.Tracker.ResolveShareChannel(nil)
                local chanTxt = ns.Tracker.ShareChannelLabel(chan)
                UI.TipHint(tip, L.TIP_KEY_SHIFT, ("%s (%s)"):format(L.SHARE_ACT_THIS_RUN, chanTxt))
                tip:Show()
            elseif self._best then
                local b = self._best
                tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
                tip:ClearLines()
                local zTex = ns.Media.ZoneIcon(b.name, b.key)
                UI.TipHeader(tip, ns.Routes.Title(b), C.gold, nil, nil, zTex, zTex ~= nil)
                UI.TipRow(tip, L.RUN_TIP_BEST, ns.FormatDuration(b.bestSec), C.text2, C.gold)
                ns.RunReview.AddTypical(tip, b.key)
                if b.count and b.count > 0 and b.totalSec then
                    local avg = math.floor(b.totalSec / b.count + 0.5)
                    UI.TipRow(tip, L.TIP_RUN_AVG:format(b.count), ns.FormatDuration(avg), C.text2, C.text)
                end
                if b.provisional then tip:AddLine(L.RUN_PROVISIONAL, C.text3[1], C.text3[2], C.text3[3], true) end
                local names = ns.Routes.BossNames(b)
                if names then
                    UI.TipRow(tip, L.RUN_BOSSES, b.bosses, C.text2, C.text)
                    tip:AddLine(names, C.text3[1], C.text3[2], C.text3[3], true)
                end
                tip:Show()
            end
        end
        r:SetScript("OnEnter", rowTip)
        r:SetScript("OnClick", function(self)
            if not self._recent then return end
            local shift = type(IsShiftKeyDown) == "function" and IsShiftKeyDown()
            if shift then
                ns.Tracker.ShareSummary(nil, "run", self._recent)
            elseif ns.Tracker.ToggleRunSkipped(self._recent) then
                p:Refresh()
                rowTip(self)
            end
        end)
        r:SetScript("OnLeave", function(self)
            UI.SetColor(self.hl, C.stone2, 0)
            hideTip()
        end)
        p.pbRows[i] = r
    end

    -- Right bottom: gold goal (0 or empty turns it off), its progress along the lower edge
    local goalBox = CreateFrame("Frame", nil, p)
    goalBox:SetSize(RIGHT_W, LOWER_H - LOCK_H - PB_H - GAP * 2)
    goalBox:SetPoint("TOPRIGHT", -PAD, ROW_Y - LOCK_H - PB_H - GAP * 2)
    UI.Panel(goalBox)

    local goalFill = goalBox:CreateTexture(nil, "ARTWORK")
    goalFill:SetPoint("BOTTOMLEFT", 1, 1)
    goalFill:SetHeight(2)
    goalFill:Hide()
    p.goalFill = goalFill

    local goalLbl = UI.Text(goalBox, 13, C.text, "body")
    goalLbl:SetPoint("LEFT", 10, 0)
    goalLbl:SetText(L.GOLD_GOAL_LABEL)

    p.goalEta = UI.Text(goalBox, 12, C.text2, "num")
    p.goalEta:SetPoint("LEFT", goalLbl, "RIGHT", 10, 0)
    local goalMinutes
    local function syncGoalEta(total, gph)
        if (ns.db and ns.db.hud and ns.db.hud.goldGoal or 0) <= 0 then
            if goalMinutes ~= nil then
                goalMinutes = nil
                p.goalEta:SetText("")
            end
            return
        end
        local minutes = ns.GoalMinutes(total, gph)
        if minutes == goalMinutes then return end
        goalMinutes = minutes
        p.goalEta:SetText(minutes and "~" .. ns.FormatMinutes(minutes) or "")
    end

    local goalUnit = UI.Text(goalBox, 13, C.gold, "strong")
    goalUnit:SetPoint("RIGHT", -10, 0)
    goalUnit:SetText("g")

    local eb = CreateFrame("EditBox", "HIVEFarmGoldGoalInput", goalBox)
    eb:SetSize(84, 20)
    eb:SetPoint("RIGHT", goalUnit, "LEFT", -5, 0)
    if eb.SetAutoFocus then eb:SetAutoFocus(false) end
    if eb.SetNumeric then eb:SetNumeric(true) end
    if eb.SetMaxLetters then eb:SetMaxLetters(6) end
    if eb.SetTextInsets then eb:SetTextInsets(6, 7, 0, 0) end
    eb:SetJustifyH("RIGHT")
    ns.Media.SetFont(eb, 13, "num")
    eb:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
    local ebBg = eb:CreateTexture(nil, "BACKGROUND")
    ebBg:SetAllPoints(eb)
    UI.SetColor(ebBg, C.void, 0.95)
    local ebBorder = UI.Border(eb, C.edge2, 0.95)

    local ebHint = UI.Hint(eb, 12)
    ebHint:SetPoint("RIGHT", eb, "RIGHT", -7, 0)
    ebHint:SetText(L.GOAL_OFF)
    local function syncHint()
        local txt = eb.GetText and eb:GetText() or ""
        local focused = eb.HasFocus and eb:HasFocus()
        ebHint:SetShown((txt == nil or txt == "") and not focused)
    end

    local function commitGoal(self)
        local v = ns.SetGoldGoal(self:GetText())
        self:SetText(v > 0 and tostring(v) or "")
    end

    eb:SetScript("OnEditFocusGained", function()
        ebBorder:SetColor(C.gold, 0.95)
        ebHint:Hide()
    end)
    eb:SetScript("OnEditFocusLost", function(self)
        ebBorder:SetColor(C.edge2, 0.95)
        commitGoal(self)
        syncHint()
    end)
    eb:SetScript("OnEnterPressed", function(self)
        commitGoal(self)
        if self.ClearFocus then self:ClearFocus() end
    end)
    eb:SetScript("OnEscapePressed", function(self)
        local cur = (ns.db and ns.db.hud and ns.db.hud.goldGoal) or 0
        self:SetText(cur > 0 and tostring(cur) or "")
        if self.ClearFocus then self:ClearFocus() end
    end)
    eb:SetScript("OnEnter", function(self)
        if not (self.HasFocus and self:HasFocus()) then
            ebBorder:SetColor(C.text3, 0.95)
        end
        local tip = _G.GameTooltip
        if not tip then return end
        tip:SetOwner(self, UI.TipAnchor(self))
        tip:ClearLines()
        UI.TipHeader(tip, L.GOLD_GOAL_LABEL, C.gold)
        tip:AddLine(L.TIP_GOAL_INPUT, C.text2[1], C.text2[2], C.text2[3], true)
        tip:Show()
    end)
    eb:SetScript("OnLeave", function(self)
        if not (self.HasFocus and self:HasFocus()) then
            ebBorder:SetColor(C.edge2, 0.95)
        end
        hideTip()
    end)
    p.goalInput = eb
    p.goalHint = ebHint
    p.syncGoalHint = syncHint

    function p:Refresh(clockOnly, nowArg, knownInside)
        local now = nowArg or ns.Now()
        local fillMax = slotW

        if clockOnly and sc.valid
            and not (confirmNewUntil > 0 and now >= confirmNewUntil)
            and not (confirmBest and now >= confirmBestUntil) then
            local running, elapsed, gph, netGph, gross, net, hasData, ahEst, autoPause = ns.Tracker.GetLiveRates(now)
            local slots, lockCount, _, nextIn, denied = ns.Lockouts.GetSlots(now)
            if running == sc.running and autoPause == sc.autoPause
                and gross == sc.gross and net == sc.net and ahEst == sc.ahEst
                and lockCount == sc.lockCount and #slots == sc.lockLen and denied == sc.denied then
                if hasData ~= sc.hasData then
                    sc.hasData = hasData
                    if now >= confirmNewUntil then
                        p.newBtn:SetSoftDisabled(not hasData)
                    end
                end
                local useNet = ns.db.prices.deductRepairs or ns.db.prices.deductConsumables
                local shownGph = useNet and netGph or gph
                if sc.early and elapsed >= 60 then
                    sc.early, sc.shownGph, sc.gphKey = false, nil, nil
                    p.kpis[1].unit:SetText(L.GPH_SUFFIX .. (ahEst > 0 and "*" or ""))
                end
                if shownGph ~= sc.shownGph then
                    sc.shownGph = shownGph
                    local gphKey = UI.GphDisplayKey(shownGph)
                    if gphKey ~= sc.gphKey then
                        sc.gphKey = gphKey
                        local gphStr = UI.TickGPH(shownGph, gphKey)
                        if gphStr ~= sc.gphStr then
                            sc.gphStr = gphStr
                            p.kpis[1].val:SetText(gphStr)
                        end
                        local gphCol = (shownGph ~= 0) and UI.MoneyColorNum(shownGph, true) or C.textDim
                        if gphCol ~= sc.gphCol then
                            sc.gphCol = gphCol
                            p.kpis[1].val:SetTextColor(gphCol[1], gphCol[2], gphCol[3], 1)
                        end
                    end
                end
                if elapsed ~= sc.elapsed then
                    sc.elapsed = elapsed
                    p.kpis[4].val:SetText(UI.TickDuration(elapsed, true))
                    syncGoalEta(useNet and net or gross, shownGph)
                end
                if #slots > 0 then
                    local offset = math.max(0, #slots - CAP)
                    local count = math.min(CAP, #slots)
                    for i = 1, count do
                        local r = p.slotRows[i]
                        local s = slots[offset + i]
                        if s then
                            local left, inside = ns.Lockouts.TimeLeft(s, now)
                            if not inside then
                                if left ~= r._lastLeft then
                                    r._lastLeft = left
                                    r.timer:SetText(ns.FormatDuration(left))
                                end
                                local fw = math.floor(fillMax * math.max(0, math.min(1, left / ns.LOCKOUT_WINDOW)) + 0.5)
                                if fw ~= r._lastFw then
                                    r._lastFw = fw
                                    if fw > 0 then
                                        r.fill:SetWidth(fw)
                                        r.fill:Show()
                                    else
                                        r.fill:Hide()
                                    end
                                end
                            end
                        end
                    end
                end
                local nextSec = (lockCount >= CAP and ns.PlainNum(nextIn)) and math.floor(nextIn + 0.5) or nil
                if nextSec ~= sc.lockNextSec then
                    sc.lockNextSec = nextSec
                    p.lockCount:SetText(ns.Lockouts.StartText(lockCount, nextIn))
                end
                local canR = ns.Lockouts.CanReset(false, lockCount, nextIn, knownInside)
                if canR ~= sc.canReset then
                    sc.canReset = canR
                    p.resetBtn:SetSoftDisabled(not canR)
                    p.resetBtn:SetAction(canR and "reset" or "lock", L.RESET_BTN)
                end
                return
            end
        end

        local stats = ns.Tracker.FillStats and ns.Tracker.FillStats(statsBuf, now) or ns.Tracker.GetStats(now)
        local useNet = ns.db.prices.deductRepairs or ns.db.prices.deductConsumables
        local shownGph = useNet and stats.netGph or stats.gph
        local gg = (ns.db and ns.db.hud and ns.db.hud.goldGoal) or 0

        -- KPI 1: GPH + rate/goal subline (currency-graded color: gold >= 1g, silver < 1g, copper < 1s)
        local gphKey = UI.GphDisplayKey(shownGph)
        sc.early = stats.elapsed < 60
        local gphStr = sc.early and "–" or UI.TickGPH(shownGph, gphKey)
        p.kpis[1].val:SetText(gphStr)
        local star = stats.ahEstCopper > 0 and "*" or ""
        p.kpis[1].unit:SetText(sc.early and "" or L.GPH_SUFFIX .. star)
        local gphCol = (shownGph ~= 0) and UI.MoneyColorNum(shownGph, true) or C.textDim
        p.kpis[1].val:SetTextColor(gphCol[1], gphCol[2], gphCol[3], 1)
        if gg > 0 then
            local goalCopper = gg * 10000
            local earned = useNet and stats.net or stats.gross
            local pct = math.min(999, math.floor(math.max(0, earned) * 100 / goalCopper + 0.5))
            local goalStr = ns.FormatGPH(goalCopper):gsub("g$", "")
            p.kpis[1].sub:SetText(L.KPI_GOAL_SUB:format(goalStr, pct))
            local gc = pct >= 100 and C.okText or C.text3
            p.kpis[1].sub:SetTextColor(gc[1], gc[2], gc[3], 1)
            local fillW = math.floor((RIGHT_W - 2) * math.min(1, math.max(0, earned) / goalCopper) + 0.5)
            if fillW > 0 then
                p.goalFill:SetWidth(fillW)
                UI.SetColor(p.goalFill, pct >= 100 and C.ok or C.gold, 0.90)
                p.goalFill:Show()
            else
                p.goalFill:Hide()
            end
        else
            p.kpis[1].sub:SetText(useNet and L.KPI_NET_RATE or L.KPI_GROSS_RATE)
            p.kpis[1].sub:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
            p.goalFill:Hide()
        end
        syncGoalEta(useNet and stats.net or stats.gross, shownGph)

        -- Received + not sold - costs reads as the net value, also after shortening. Sales of
        -- filtered loot are received but not part of it, so the tile names them instead.
        local costs, whole = stats.deductedCosts, math.abs(stats.net) >= 1000000
        local _, received, unsold, shownCosts, precision = UI.FitTiles(stats.receivedCopper, stats.unsoldCopper, costs, whole)
        p.kpis[2].lbl:SetText(costs > 0 and UPPER_KPI_NET or UPPER_KPI_SESSION)
        p.kpis[2]:SetAmount((precision == "coins" and UI.PartText(stats.net, precision) or ns.FormatGold(stats.net, true)) .. star)
        local amountCol = stats.net ~= 0 and UI.MoneyColorNum(stats.net, false) or C.textDim
        p.kpis[2].val:SetTextColor(amountCol[1], amountCol[2], amountCol[3], 1)
        if costs > 0 then
            p.kpis[2].sub:SetText(L.KPI_COSTS_SUB:format(
                UI.PartText(shownCosts, precision)))
        else
            p.kpis[2].sub:SetText(L.STATS_SORT_SAFE .. " " .. ns.FormatGold(stats.confirmed, true))
        end

        p.kpis[3]:SetAmount(UI.PartText(received, precision))
        if stats.pendingCount > 0 then
            p.kpis[3].sub:SetText(L.PRICE_PENDING .. " · " .. stats.pendingCount)
        elseif stats.unvaluedSalesCopper > 0 then
            p.kpis[3].sub:SetText(L.GOLD_EXCLUDED_SHORT:format(ns.FormatGold(stats.unvaluedSalesCopper, true)))
        else
            p.kpis[3].sub:SetText(L.GOLD_UNSOLD_SHORT:format(UI.PartText(unsold, precision)) .. star)
        end
        local subCol = stats.pendingCount > 0 and C.amber or C.text3
        p.kpis[3].sub:SetTextColor(subCol[1], subCol[2], subCol[3], 1)

        -- KPI 4: Active time + status dot
        p.kpis[4].val:SetText(UI.TickDuration(stats.elapsed, true))
        local isPaused = (not stats.running) and (stats.hasData or stats.autoPauseReason ~= nil)
        if stats.running then
            UI.SetColor(p.kpis[4].dot, C.ok, 1)
            p.kpis[4].sub:SetText(L.STATUS_ACTIVE)
            p.kpis[4].sub:SetTextColor(C.okText[1], C.okText[2], C.okText[3], 1)
        elseif isPaused then
            UI.SetColor(p.kpis[4].dot, C.amber, 1)
            local pTxt = UI.PauseLabel(stats.autoPauseReason)
            p.kpis[4].sub:SetText(pTxt)
            p.kpis[4].sub:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
        else
            UI.SetColor(p.kpis[4].dot, C.textDim, 1)
            p.kpis[4].sub:SetText(L.READY)
            p.kpis[4].sub:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
        end

        local slots, lockCount, _, nextIn, denied = ns.Lockouts.GetSlots(now)
        p.lockHead:SetText(("%s  %d/%d"):format(UPPER_LOCKOUTS, lockCount, CAP))
        p.lockCount:SetText(ns.Lockouts.StartText(lockCount, nextIn))
        local lc = (lockCount >= CAP and C.emberRim) or (lockCount >= CAP - 1 and C.amber) or C.text3
        p.lockHead:SetTextColor(lc[1], lc[2], lc[3], 1)
        p.lockCount:SetTextColor(lc[1], lc[2], lc[3], 1)

        p.visitsEmpty:SetShown(#slots == 0)
        if #slots == 0 then
            p.visitsEmpty:SetText(denied and L.TIP_LOCKOUT_SERVER or L.VISITS_EMPTY)
            for i = 1, CAP do
                p.slotRows[i]:Hide()
            end
        else
            for i = 1, CAP do
                local r = p.slotRows[i]
                local s = slots[math.max(0, #slots - CAP) + i]
                local showRow = i <= #slots or (denied and i == #slots + 1)
                r:SetShown(showRow)
                if showRow and s then
                    local left, inside = ns.Lockouts.TimeLeft(s, now)
                    local pct = math.max(0, math.min(1, left / ns.LOCKOUT_WINDOW))
                    local barCol = lockCount >= CAP and C.ember or C.gold
                    UI.SetColor(r.bg, C.stone, 0.65)
                    local fw = math.floor(fillMax * pct + 0.5)
                    r._lastLeft, r._lastFw = left, fw
                    if fw > 0 then
                        r.fill:SetWidth(fw)
                        UI.SetColor(r.fill, barCol, 0.12)
                        r.fill:Show()
                    else
                        r.fill:Hide()
                    end
                    r.name:SetText(s.name or "Instance")
                    r.name:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
                    r.timer:SetText(inside and L.VISIT_ACTIVE or ns.FormatDuration(left))
                    r.timer:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
                elseif showRow then
                    r._lastLeft, r._lastFw = nil, nil
                    UI.SetColor(r.bg, C.stone, 0.25)
                    r.fill:Hide()
                    r.name:SetText(L.SLOT_UNKNOWN)
                    r.name:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
                    r.timer:SetText("--:--")
                    r.timer:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
                end
            end
        end

        local canR = ns.Lockouts.CanReset(false, lockCount, nextIn)
        p.resetBtn:SetSoftDisabled(not canR)
        p.resetBtn:SetAction(canR and "reset" or "lock", L.RESET_BTN)

        sc.valid = true
        sc.running, sc.hasData, sc.autoPause = stats.running, stats.hasData, stats.autoPauseReason
        sc.elapsed, sc.gross, sc.net, sc.ahEst = stats.elapsed, stats.gross, stats.net, stats.ahEstCopper
        sc.shownGph, sc.gphKey, sc.gphStr, sc.gphCol = shownGph, gphKey, gphStr, gphCol
        sc.lockCount, sc.lockLen, sc.denied, sc.canReset = lockCount, #slots, denied, canR
        sc.lockNextSec = (lockCount >= CAP and ns.PlainNum(nextIn)) and math.floor(nextIn + 0.5) or nil

        if p.goalInput and not (p.goalInput.HasFocus and p.goalInput:HasFocus()) then
            p.goalInput:SetText(gg > 0 and tostring(gg) or "")
        end
        if p.syncGoalHint then p.syncGoalHint() end

        if confirmSession ~= ns.db.session or now >= confirmNewUntil then confirmSession, confirmNewUntil = nil, 0 end
        if stats.running then
            p.playBtn:SetAction("pause", L.BTN_PAUSE)
            p.playBtn:SetPalette(C.stone2, C.stone3, C.edge2, C.gold, C.text, C.gold, 0.70)
        else
            p.playBtn:SetAction("play", isPaused and L.BTN_RESUME or L.BTN_START)
            p.playBtn:SetPalette(C.okBg, PLAY_HOVER_WIN, C.ok, C.okText, C.white, C.okText, 0.75)
        end
        if now < confirmNewUntil then
            p.newBtn:SetSoftDisabled(false)
            p.newBtn:SetAction("plus", L.BTN_CONFIRM)
            p.newBtn:SetPalette(C.emberSol, C.emberHover, C.emberRim, C.emberRim, C.white, C.white, 0.90)
        else
            p.newBtn:SetAction("plus", L.BTN_NEW_SHORT)
            p.newBtn:SetPalette(C.stone2, C.stone3, C.edge, C.edge2, C.text2, C.text3, 0.70)
            p.newBtn:SetSoftDisabled(not stats.hasData)
        end

        local deQ = ns.Disenchant.GetQueue()
        local inC = type(InCombatLockdown) == "function" and InCombatLockdown()
        local showDE = Window.SessionVisible() and (#deQ > 0) and not inC
        p.deSlot:SetShown(showDE)
        local wBtn = Window.SessionOverlay(showDE)
        if wBtn then
            if showDE then
                ns.Disenchant.SyncSecureOverlay(wBtn, p.deSlot, true, "DIALOG", L.DE_SHORT_NAME, ("%d×"):format(#deQ), C.text2)
            else
                ns.Disenchant.HideSecureOverlay(wBtn)
            end
        end

        if not clockOnly or sc.sortedCount == nil then
            local items = ns.Tracker.GetSortedItems()
            sc.sortedCount = #items
            local empty = (#items == 0)
            p.lootEmpty:SetShown(empty)
            if empty then p.lootEmpty:SetText(stats.running and L.LOOT_WAIT or (isPaused and L.LOOT_PAUSED or L.NO_LOOT_YET)) end
            local maxLootOff = math.max(0, #items - LOOT_ROWS)
            if lootOffset > maxLootOff then lootOffset = maxLootOff end
            if lootOffset < 0 then lootOffset = 0 end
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

            for i = 1, #p.lootRows do
                local r = p.lootRows[i]
                local it = items[lootOffset + i]
                local hover = _G.GameTooltip and _G.GameTooltip:IsOwned(r)
                local prevEntry = r._entry
                r._entry = it
                if it then
                    local entryRule = ns.Prices.GetEntryRule(it)
                    local ruleMode = entryRule and entryRule.mode or nil
                    local ruleSell = entryRule and entryRule.sell and true or false
                    local ruleCop = entryRule and entryRule.copper or nil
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
                    local unchanged = r:IsShown() and prevEntry == it and r._cCnt == cnt and r._cVal == totalV
                        and r._cSrc == rawSrc and r._cStale == stale and r._cForced == forced
                        and r._cSold == soldCnt and r._cPend == pend and r._cQual == q and r._cIcon == ico
                        and r._cName == name and r._cRMode == ruleMode and r._cRSell == ruleSell and r._cRCop == ruleCop
                    if not unchanged then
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

                        local hasQty = (cnt > 1)
                        r.qty:SetText(hasQty and (cnt .. "×") or "")
                        r.qty:SetShown(hasQty)
                        if r._anchorQty ~= hasQty then
                            r._anchorQty = hasQty
                            r.name:ClearAllPoints()
                            r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
                            r.name:SetPoint("RIGHT", hasQty and r.qty or r.srcBg, "LEFT", -5, 0)
                        end
                        if r._name ~= name or r._hasQty ~= hasQty then
                            r._name, r._hasQty = name, hasQty
                            r.name:SetText(name)
                            ns.Media.SetFont(r.name, 13, "body")
                            -- Two lines for long names, with room for quantity, source and value.
                            local available = LEFT_W - 40 - 5 - 64 - 6 - 72 - 10 - (hasQty and 42 or 0)
                            if r.name.GetUnboundedStringWidth and r.name:GetUnboundedStringWidth() > available then
                                ns.Media.SetFont(r.name, 12, "body")
                            end
                        end
                        local qr, qg, qb = UI.QualityTextColor(q)
                        r.name:SetTextColor(qr, qg, qb, 1)

                        local isPermVnd = ruleMode == "vendor" and ruleSell
                        local isDeSrc = (type(rawSrc) == "string" and rawSrc:find("%-DE$")) and true or false
                        local ahChip = L.SRC_CHIP_AH or "AH"
                        local deChip = L.SRC_CHIP_DE or "DE"
                        local vndChip = L.SRC_CHIP_VND or "Vendor"
                        -- Unified frameless flat-chip grammar for ALL sources (plain player-facing labels, full addon in tooltip)
                        r.srcBorder:SetColor(C.edge, 0)
                        r._isRuneProxy = false
                        local isIgnored = ruleMode == "custom" and (ruleCop or 0) == 0
                        if pend then
                            r._badgeTxt, r._tipSrc, r._badgeCol = "…", L.PRICE_PENDING, C.amber
                            UI.SetColor(r.srcBg, C.stone2, 0.45)
                            r.src:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
                        elseif soldCnt == cnt and cnt > 0 then
                            r._badgeTxt, r._tipSrc, r._badgeCol = L.SRC_CHIP_SOLD, vndChip, C.okText
                            UI.SetColor(r.srcBg, C.okBg, 0.95)
                            r.src:SetTextColor(C.okText[1], C.okText[2], C.okText[3], 1)
                        elseif ruleMode == "custom" then
                            if isIgnored then
                                r._badgeTxt, r._tipSrc, r._badgeCol = L.SRC_CHIP_IGNORED, L.RULE_MODE_IGNORE, C.textDim
                                UI.SetColor(r.srcBg, C.stone2, 0.45)
                                r.src:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
                            else
                                r._badgeTxt, r._tipSrc, r._badgeCol = L.SRC_CHIP_CUSTOM, L.RULE_MODE_CUSTOM, C.sky
                                UI.SetColor(r.srcBg, C.skyBg, 0.95)
                                r.src:SetTextColor(C.sky[1], C.sky[2], C.sky[3], 1)
                            end
                        elseif isPermVnd then
                            r._badgeTxt, r._tipSrc, r._badgeCol = L.SRC_CHIP_RULE, L.LOOT_RULE_PRICE, C.amber
                            UI.SetColor(r.srcBg, C.amberBg, 0.95)
                            r.src:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
                        elseif ruleMode == "vendor" then
                            r._badgeTxt, r._tipSrc, r._badgeCol = vndChip, L.RULE_MODE_VENDOR, C.gold
                            UI.SetColor(r.srcBg, C.stone2, 0.92)
                            r.srcBorder:SetColor(C.gold, 0.65)
                            r.src:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
                        elseif ruleMode == "market" then
                            if rawSrc == "VND" then
                                r._badgeTxt, r._tipSrc, r._badgeCol = ahChip .. "?", L.RULE_MARKET_MISSING, C.amber
                                UI.SetColor(r.srcBg, C.amberBg, 0.95)
                                r.src:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
                            else
                                local srcTip = L.RULE_MODE_MARKET .. " · " .. (fullSrcMap[rawSrc] or ahChip) .. (stale and "!" or "")
                                r._badgeTxt, r._tipSrc, r._badgeCol = ahChip .. (stale and "!" or ""), srcTip, stale and C.amber or C.sky
                                UI.SetColor(r.srcBg, stale and C.amberBg or C.skyBg, 0.95)
                                r.src:SetTextColor(r._badgeCol[1], r._badgeCol[2], r._badgeCol[3], 1)
                            end
                        elseif isDeSrc then
                            local deBase = isDeSrc and rawSrc:match("^(.-)%-DE$") or nil
                            local deTip = (deBase and fullSrcMap[deBase]) and (L.DE_BTN_NAME .. " · " .. fullSrcMap[deBase]) or L.DE_BTN_NAME
                            r._badgeTxt, r._tipSrc, r._badgeCol = deChip, deTip, C.arcane
                            UI.SetColor(r.srcBg, C.arcaneBg, 0.95)
                            r.src:SetTextColor(C.arcane[1], C.arcane[2], C.arcane[3], 1)
                        elseif forced then
                            r._badgeTxt, r._tipSrc, r._badgeCol = vndChip, L.TIP_VENDOR_FIXED, C.gold
                            UI.SetColor(r.srcBg, C.stone2, 0.92)
                            r.srcBorder:SetColor(C.gold, 0.65)
                            r.src:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
                        elseif rawSrc == "VND" then
                            -- The row counts the vendor price. An old auction quote must not label it AH.
                            r._badgeTxt, r._tipSrc, r._badgeCol = vndChip, vndChip, C.text3
                            UI.SetColor(r.srcBg, C.stone2, 0.45)
                            r.src:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
                        elseif stale then
                            local isRuneProxy = it.id == ns.Prices.DEMONIC_RUNE_ID
                            r._isRuneProxy = isRuneProxy
                            local srcTip = (fullSrcMap[rawSrc] or ahChip) .. "!"
                            if isRuneProxy then srcTip = L.DARK_RUNE_NAME .. " · " .. srcTip end
                            r._badgeTxt, r._tipSrc, r._badgeCol = ahChip .. "!", srcTip, C.amber
                            UI.SetColor(r.srcBg, C.amberBg, 0.95)
                            r.src:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
                        else
                            local isRuneProxy = it.id == ns.Prices.DEMONIC_RUNE_ID
                            r._isRuneProxy = isRuneProxy
                            local srcTip = fullSrcMap[rawSrc] or ahChip
                            if isRuneProxy then srcTip = L.DARK_RUNE_NAME .. " · " .. srcTip end
                            r._badgeTxt, r._tipSrc, r._badgeCol = ahChip, srcTip, C.text2
                            UI.SetColor(r.srcBg, C.stone2, 0.92)
                            r.src:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
                        end
                        r.src:SetText(r._badgeTxt)

                        local vc = isIgnored and C.textDim or UI.MoneyColorNum(totalV, false)
                        r.val:SetText(pend and "–" or ns.FormatGold(totalV, true))
                        r.val:SetTextColor(vc[1], vc[2], vc[3], 1)
                        if hover then r:ShowLootTip() end
                    end
                else
                    r._cCnt = nil
                    if hover then hideTip() end
                    if r:IsShown() then r:Hide() end
                end
            end
        end

        if runsMode == "recent" then
            local hist = ns.Tracker.GetRunHistory()
            local nHist = #hist
            sc.runsCount = nHist
            local maxOff = math.max(0, nHist - #p.pbRows)
            if recentOffset > maxOff then recentOffset = maxOff end
            if recentOffset < 0 then recentOffset = 0 end
            local r1, r2, r3 = hist[recentOffset + 1], hist[recentOffset + 2], hist[recentOffset + 3]
            local c1, c2, c3 = r1 and r1.copper, r2 and r2.copper, r3 and r3.copper
            local f1, f2, f3 = r1 and r1.confirmed, r2 and r2.confirmed, r3 and r3.confirmed
            local p1, p2, p3 = r1 and r1.pendingCount, r2 and r2.pendingCount, r3 and r3.pendingCount
            if sc.pbMode ~= "recent" or sc.pbRev ~= ns.Routes.rev or sc.pbCount ~= nHist or sc.pbOff ~= recentOffset
                or sc.pbR1 ~= r1 or sc.pbR2 ~= r2 or sc.pbR3 ~= r3
                or sc.pbC1 ~= c1 or sc.pbC2 ~= c2 or sc.pbC3 ~= c3
                or sc.pbF1 ~= f1 or sc.pbF2 ~= f2 or sc.pbF3 ~= f3
                or sc.pbP1 ~= p1 or sc.pbP2 ~= p2 or sc.pbP3 ~= p3 then
                sc.pbMode, sc.pbRev, sc.pbCount, sc.pbOff = "recent", ns.Routes.rev, nHist, recentOffset
                sc.pbR1, sc.pbR2, sc.pbR3 = r1, r2, r3
                sc.pbC1, sc.pbC2, sc.pbC3 = c1, c2, c3
                sc.pbF1, sc.pbF2, sc.pbF3 = f1, f2, f3
                sc.pbP1, sc.pbP2, sc.pbP3 = p1, p2, p3
                p.pbEmpty:SetText(L.NO_RECENT_RUNS)
                p.pbEmpty:SetShown(nHist == 0)
                for i = 1, #p.pbRows do
                    local r = p.pbRows[i]
                    local rec = hist[recentOffset + i]
                    r._key = nil
                    r._best = nil
                    r._recent = rec
                    if rec then
                        r:Show()
                        if ns.Media.SetZone(r.bossIco, rec.name, rec.key) then
                            r.bossKey:Show()
                            r.bossIco:Show()
                            r.vecIco:Hide()
                        else
                            r.bossKey:Hide()
                            r.bossIco:Hide()
                            r.vecIco:Show()
                        end
                        r.del:Hide()
                        UI.SetColor(r.hl, C.stone2, 0)
                        r.gold:Show()
                        local title = shortRunNames[rec.name] or rec.name or "Instance"
                        local status = ns.Routes.Status(rec)
                        if status == "skip" then title = "× " .. title end
                        if r._title ~= title then
                            r._title = title
                            r.name:SetText(title)
                            ns.Media.SetFont(r.name, 13, "body")
                            if r.name.GetUnboundedStringWidth and r.name:GetUnboundedStringWidth() > 127 then
                                ns.Media.SetFont(r.name, 12, "body")
                            end
                        end
                        r.best:ClearAllPoints()
                        r.best:SetPoint("RIGHT", r.gold, "LEFT", -6, 0)
                        r.best:SetText(ns.FormatDuration(rec.duration))
                        local out = status == "short" or status == "skip"
                        local tc = out and C.text3 or rec.isNewPB and C.okText or C.text
                        r.best:SetTextColor(tc[1], tc[2], tc[3], 1)
                        local cop = rec.copper or 0
                        if cop > 0 or rec.measured then
                            local gc = UI.MoneyColorNum(cop, false)
                            r.gold:SetText(ns.RunReview.Amount(rec))
                            r.gold:SetTextColor(gc[1], gc[2], gc[3], 1)
                        elseif rec.isNewPB then
                            r.gold:SetText(L.SHARE_PB_TAG or "PB")
                            r.gold:SetTextColor(C.okText[1], C.okText[2], C.okText[3], 1)
                        elseif ns.PlainNum(rec.delta) and rec.delta ~= 0 then
                            local dc = rec.delta < 0 and C.okText or C.amber
                            r.gold:SetText(ns.FormatDelta(rec.delta))
                            r.gold:SetTextColor(dc[1], dc[2], dc[3], 1)
                        else
                            r.gold:SetText("--")
                            r.gold:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
                        end
                    else
                        r:Hide()
                    end
                end
            end
        else
            local runs = ns.Tracker.GetBestRuns()
            local nRuns = #runs
            sc.runsCount = nRuns
            recentOffset = math.min(recentOffset, math.max(0, nRuns - #p.pbRows))
            local armedRec = (confirmBest and now < confirmBestUntil) and confirmBest or nil
            local r1, r2, r3 = runs[recentOffset + 1], runs[recentOffset + 2], runs[recentOffset + 3]
            local b1, b2, b3 = r1 and r1.bestSec, r2 and r2.bestSec, r3 and r3.bestSec
            if sc.pbMode ~= "best" or sc.pbCount ~= nRuns or sc.pbOff ~= recentOffset or sc.pbArmed ~= armedRec
                or sc.pbR1 ~= r1 or sc.pbR2 ~= r2 or sc.pbR3 ~= r3
                or sc.pbC1 ~= b1 or sc.pbC2 ~= b2 or sc.pbC3 ~= b3 then
                sc.pbMode, sc.pbCount, sc.pbOff, sc.pbArmed = "best", nRuns, recentOffset, armedRec
                sc.pbR1, sc.pbR2, sc.pbR3 = r1, r2, r3
                sc.pbC1, sc.pbC2, sc.pbC3 = b1, b2, b3
                p.pbEmpty:SetText(L.NO_RUNS_YET)
                p.pbEmpty:SetShown(nRuns == 0)
                for i = 1, #p.pbRows do
                    local r = p.pbRows[i]
                    local rec = runs[recentOffset + i]
                    r._key = rec and rec.key or nil
                    r._best = rec
                    r._recent = nil
                    if rec then
                        r:Show()
                        if ns.Media.SetZone(r.bossIco, rec.name, rec.key) then
                            r.bossKey:Show()
                            r.bossIco:Show()
                            r.vecIco:Hide()
                        else
                            r.bossKey:Hide()
                            r.bossIco:Hide()
                            r.vecIco:Show()
                        end
                        r.gold:Hide()
                        r.del:Show()
                        local armed = armedRec == rec
                        UI.SetColor(r.hl, C.emberBg, armed and 0.65 or 0)
                        r.del:SetPalette(C.stone2, 0, C.edge, C.emberRim, armed and C.emberRim or C.edge2, C.emberRim, 0)
                        if r._title then ns.Media.SetFont(r.name, 13, "body") end
                        r._title = nil
                        r.name:SetText(ns.Routes.Title(rec))
                        r.best:ClearAllPoints()
                        r.best:SetPoint("RIGHT", -24, 0)
                        r.best:SetText(armed and L.BTN_CONFIRM or ns.FormatDuration(rec.bestSec))
                        local col = armed and C.emberRim or C.gold
                        r.best:SetTextColor(col[1], col[2], col[3], 1)
                    else
                        r:Hide()
                    end
                end
            end
        end
        if p.runsSeg and p.runsSeg.Sync then p.runsSeg:Sync() end
    end
    return p
end
