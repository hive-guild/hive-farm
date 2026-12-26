-- Window.lua: Slim, calm 4-tab HIVE Farm window (Session / Stats / Prices / HUD), in the look of
-- HIVE Guild Tools and HIVE Combat: big page titles, small caps over plain boxes, no icons beside headings.
-- Pages are built on first use. All settings apply immediately.
local _, ns = ...

local Window = {}
ns.Window = Window

local UI = ns.UI
local C = UI.COLOR
local CAP = ns.FOREVER_CAP or 5

local frame, body, pages, tabButtons, winDeBtn, statusPill, shareBtn
local activeTab = "session"
local built = false
local PLAY_HOVER_WIN = { 0.118, 0.302, 0.204 }
local statsBuf = {}

local SOURCE_NAMES = {
    tsm = "SRC_TSM",
    auctionator = "SRC_AUCTIONATOR",
    naowh = "SRC_NAOWH",
    goldwright = "SRC_GOLDWRIGHT",
    ahdb = "SRC_AHDB",
    auctioneer = "SRC_AUCTIONEER",
    aux = "SRC_AUX",
    vendor = "SRC_VENDOR",
}

-- Window geometry. The body lies between the 53px topbar and the 29px footer.
local WIN_W, WIN_H = 752, 596
local BODY_H = WIN_H - 82
local PAD = 16
local CONTENT_W = WIN_W - PAD * 2
local PAGE_Y = 56 -- content starts below the page title
local KPI_CELL_W = math.floor(CONTENT_W / 4)
local LEFT_W = 408
local RIGHT_W = CONTENT_W - LEFT_W - 16
local KPI_H = 72
local ROW_Y = -(PAGE_Y + KPI_H + 14)
local LOWER_H = BODY_H + ROW_Y - PAD
local HEAD_H = 28 -- a card's caption line, above its box

-- Two columns of settings
local SET_GAP = 16
local SET_LX, SET_LW = PAD, (CONTENT_W - SET_GAP) / 2
local SET_RX, SET_RW = PAD + SET_LW + SET_GAP, SET_LW

local function hideTip()
    if _G.GameTooltip then _G.GameTooltip:Hide() end
end

local function ensureWinDeBtn()
    if winDeBtn then return winDeBtn end
    if type(InCombatLockdown) == "function" and InCombatLockdown() then return nil end
    if ns.Disenchant and ns.Disenchant.CreateSecureButton then
        winDeBtn = ns.Disenchant.CreateSecureButton("HIVEFarmWinDisenchantBtn", 104, 26)
    end
    return winDeBtn
end

local function pageTitle(parent, text)
    local fs = UI.Text(parent, 28, C.text, "title")
    fs:SetPoint("TOPLEFT", PAD, -13)
    fs:SetText((ns.Upper(text)))
    return fs
end

-- Four numbers in one box, a hairline between them.
local function kpiPanel(parent)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(CONTENT_W, KPI_H)
    box:SetPoint("TOPLEFT", PAD, -PAGE_Y)
    UI.Panel(box)
    return box
end

local function kpiCard(parent, i, title, valCol)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(KPI_CELL_W, KPI_H)
    box:SetPoint("TOPLEFT", (i - 1) * KPI_CELL_W, 0)
    if i > 1 then
        local sep = box:CreateTexture(nil, "ARTWORK")
        sep:SetPoint("TOPLEFT", 0, -12)
        sep:SetPoint("BOTTOMLEFT", 0, 12)
        sep:SetWidth(1)
        UI.SetColor(sep, C.edge, 0.70)
    end
    box.lbl = UI.Caption(box, title)
    box.lbl:SetPoint("TOPLEFT", 14, -10)
    box.lbl:SetWidth(KPI_CELL_W - 22)

    box.val = UI.Text(box, 22, valCol, "num")
    box.val:SetPoint("TOPLEFT", 14, -24)

    box.sub = UI.Text(box, 12, C.text3, "body")
    box.sub:SetPoint("BOTTOMLEFT", 14, 8)
    box.sub:SetWidth(KPI_CELL_W - 22)
    box.sub:SetJustifyH("LEFT")
    box.sub:SetWordWrap(false)
    return box
end

-- Caption line with room for a choice on the right, the box below it.
local function sectionCard(parent, w, h, title)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(w, h)
    UI.Panel(box, HEAD_H)
    box.head = UI.Caption(box, title)
    box.head:SetPoint("TOPLEFT", 0, -9)
    return box
end

-- The recent list shares a single line with both a timer and a gold value.
-- Leave names in the history and in the hover text exactly as the client sent them.
local shortRunNames = {
    ["Die Schwarzschlundfeste"] = "Schwarzschlundfeste",
    ["Der Tempel von Atal'Hakkar"] = "Versunkener Tempel",
    ["The Temple of Atal'Hakkar"] = "Sunken Temple",
    ["Excavation Site: Wetlands"] = "Excavation Site",
    ["Ausgrabungsstätte: Sumpfland"] = "Ausgrabungsstätte",
}

local function buildSessionTab(parent)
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
    p.deSlot:SetSize(104, 26)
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
            if not self._entry or (session and (session ~= ns.db.session or item ~= self._entry)) then return end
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
        local _, received, unsold, shownCosts = UI.FitTiles(stats.receivedCopper, stats.unsoldCopper, costs, whole, 0)
        p.kpis[2].lbl:SetText(costs > 0 and UPPER_KPI_NET or UPPER_KPI_SESSION)
        p.kpis[2].val:SetText(ns.FormatGold(stats.net, true) .. star)
        local amountCol = stats.net ~= 0 and UI.MoneyColorNum(stats.net, false) or C.textDim
        p.kpis[2].val:SetTextColor(amountCol[1], amountCol[2], amountCol[3], 1)
        if costs > 0 then
            p.kpis[2].sub:SetText(L.KPI_COSTS_SUB:format(
                shownCosts == 0 and ns.FormatGold(costs, true) or UI.PartText(shownCosts, whole)))
        else
            p.kpis[2].sub:SetText(L.STATS_SORT_SAFE .. " " .. ns.FormatGold(stats.confirmed, true))
        end

        p.kpis[3].val:SetText(UI.PartText(received, whole))
        if stats.pendingCount > 0 then
            p.kpis[3].sub:SetText(L.PRICE_PENDING .. " · " .. stats.pendingCount)
        elseif stats.unvaluedSalesCopper > 0 then
            p.kpis[3].sub:SetText(L.GOLD_EXCLUDED_SHORT:format(ns.FormatGold(stats.unvaluedSalesCopper, true)))
        else
            p.kpis[3].sub:SetText(L.GOLD_UNSOLD_SHORT:format(UI.PartText(unsold, whole)) .. star)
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
        local showDE = frame and frame:IsShown() and activeTab == "session" and (#deQ > 0) and not inC
        p.deSlot:SetShown(showDE)
        local wBtn = showDE and ensureWinDeBtn() or winDeBtn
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
                        elseif stale then
                            local isRuneProxy = it.id == ns.Prices.DEMONIC_RUNE_ID and rawSrc ~= "VND"
                            r._isRuneProxy = isRuneProxy
                            local srcTip = (fullSrcMap[rawSrc] or ahChip) .. "!"
                            if isRuneProxy then srcTip = L.DARK_RUNE_NAME .. " · " .. srcTip end
                            r._badgeTxt, r._tipSrc, r._badgeCol = ahChip .. "!", srcTip, C.amber
                            UI.SetColor(r.srcBg, C.amberBg, 0.95)
                            r.src:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
                        elseif rawSrc == "VND" then
                            r._badgeTxt, r._tipSrc, r._badgeCol = vndChip, vndChip, C.text3
                            UI.SetColor(r.srcBg, C.stone2, 0.45)
                            r.src:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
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
                        local status = ns.Routes.Status(rec)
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

local function buildStatsTab(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local view, spotView = "all", "all" -- "all" | "inst" (spots) | "log" (finished sessions)
    -- Sessions run from new to old and compare by rate. Keep the order picked
    -- for the spots so it is still there on the way back.
    local sortBy, spotSort = "total", "total"
    local confirmClearUntil = 0
    local confirmSpotKey = nil
    local confirmSpotUntil = 0
    local statsOffset = 0
    local UPPER_KPI_NET = ns.Upper(L.KPI_NET)
    local UPPER_STATS_TOTAL = ns.Upper(L.STATS_TOTAL)
    local UPPER_SESSIONS_HEAD = ns.Upper(L.SESSIONS_HEAD)
    local UPPER_STATS_BY_ZONE = ns.Upper(L.STATS_BY_ZONE)
    local stc = {}
    p:SetScript("OnHide", function() confirmSpotKey, confirmClearUntil, confirmSpotUntil = nil, 0, 0 end)

    pageTitle(p, L.TAB_STATS)
    local strip = kpiPanel(p)
    p.kpis = {}
    local kpiDefs = {
        { L.STATS_TOTAL,     C.gold },
        { L.STATS_CONFIRMED, C.okText },
        { L.STATS_AH_EST,    C.text },
        { L.STATS_TIME,      C.text },
    }
    for i = 1, 4 do
        p.kpis[i] = kpiCard(strip, i, kpiDefs[i][1], kpiDefs[i][2])
    end

    -- Seven rows, more with the mouse wheel
    local zBox = sectionCard(p, CONTENT_W, LOWER_H, L.STATS_BY_ZONE)
    zBox:SetPoint("TOPLEFT", PAD, ROW_Y)
    zBox:EnableMouse(true)
    if zBox.EnableMouseWheel then zBox:EnableMouseWheel(true) end
    zBox:SetScript("OnMouseWheel", function(_, delta)
        local nZones = (stc.snap and stc.snap.zones and #stc.snap.zones)
            or 0
        local maxOff = math.max(0, nZones - #p.rows)
        if maxOff == 0 then return end
        local step = (ns.PlainNum(delta) and delta > 0) and -1 or 1
        local nextOff = math.max(0, math.min(maxOff, statsOffset + step))
        if nextOff ~= statsOffset then
            statsOffset = nextOff
            p:Refresh()
        end
    end)

    p.clearBtn = UI.ActionButton(p, 92, 26, "clear", L.STATS_RESET, "stone", function()
        local now = ns.Now()
        local hasData
        if view == "log" then
            hasData = #ns.db.sessionLog > 0
        else
            local st = ns.Tracker.GetLifetimeStats(now, false, "total")
            hasData = (#(st.zones or {}) > 0) or ((st.total or 0) > 0) or ((st.elapsed or 0) > 0)
        end
        if not hasData and now >= confirmClearUntil then return end
        if now >= confirmClearUntil then
            confirmClearUntil = now + 4
            p:Refresh()
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(4.1, function() if p:IsShown() then p:Refresh() end end)
            end
            return
        end
        confirmClearUntil = 0
        if view == "log" then
            ns.RunReview.ClearSessions()
            ns.Print(L.SESSIONS_CLEARED)
        else
            ns.Tracker.ResetLifetime()
            ns.Print(L.MSG_STATS_CLEARED)
        end
    end)
    p.clearBtn:SetPoint("TOPRIGHT", -PAD, -15)

    -- A pending confirmation belongs to the list it was given for.
    function p.SetView(v)
        statsOffset, confirmClearUntil, confirmSpotKey = 0, 0, nil
        view = v
        if v ~= "log" then spotView = v end
        sortBy = v == "log" and "gph" or spotSort
        p.viewSeg:Sync()
        p.filterSeg:Sync()
        p:Refresh()
    end
    -- Two lists of their own. The filter and the order below belong to the spots.
    p.viewSeg = UI.Segmented(p, 176, 26, {
        { value = "spots", label = L.STATS_SPOTS },
        { value = "log",   label = L.STATS_SESSIONS },
    }, function() return view == "log" and "log" or "spots" end, function(v)
        p.SetView(v == "log" and "log" or spotView)
    end)
    p.viewSeg:SetPoint("RIGHT", p.clearBtn, "LEFT", -8, 0)

    p.filterSeg = UI.Segmented(zBox, 150, 24, {
        { value = "all",  label = L.STATS_ALL },
        { value = "inst", label = L.STATS_INST_ONLY },
    }, function() return view end, p.SetView)
    p.filterSeg:SetPoint("TOPRIGHT", 0, 0)

    p.sortSeg = UI.Segmented(zBox, 202, 24, {
        { value = "total",   label = L.STATS_SORT_TOTAL },
        { value = "gph",     label = L.STATS_SORT_GPH },
        { value = "safeGph", label = L.STATS_SORT_SAFE },
    }, function() return sortBy end, function(v)
        statsOffset = 0
        sortBy, spotSort = v, v
        p:Refresh()
    end)
    p.sortSeg:SetPoint("RIGHT", p.filterSeg, "LEFT", -8, 0)

    -- The heading supplies the unit so the numbers leave room for long spot names.
    local BAR_W, ROW_W = 114, CONTENT_W - 2
    local function heading(label, offset)
        local fs = UI.Text(zBox, 12, C.text3, "body")
        if offset < 0 then fs:SetPoint("RIGHT", zBox, "TOPRIGHT", offset, -HEAD_H - 16)
        else fs:SetPoint("LEFT", zBox, "TOPLEFT", offset, -HEAD_H - 16) end
        fs:SetText(label)
        return fs
    end
    local colSplit = heading(L.STATS_COL_SPLIT, 270)
    local colTotal = heading(L.STATS_COL_TOTAL, -26)
    p.colHeads = {
        heading(L.STATS_COL_SPOT, 10), heading(L.STATS_COL_RUNS, 229), colSplit,
        heading(L.STATS_COL_TYPICAL, -225), heading(L.STATS_COL_RATE, -126), colTotal,
    }

    p.empty = UI.Hint(zBox, 14, C.text2)
    p.empty:SetPoint("CENTER", 0, -4)
    p.empty:SetText(L.STATS_EMPTY)

    p.rows = {}
    for i = 1, 7 do
        local r = CreateFrame("Button", nil, zBox)
        r:SetSize(ROW_W, 36)
        r:SetPoint("TOPLEFT", 1, -HEAD_H - 28 - (i - 1) * 37)
        if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        r.hl:SetAllPoints(r)
        UI.SetColor(r.hl, C.stone3, 0)

        -- 24x24 boss / open-world icon badge (separate non-TRILINEAR vs vector textures, no wrapper frame)
        r.badgeBg = r:CreateTexture(nil, "BACKGROUND", nil, 2)
        r.badgeBg:SetSize(26, 26)
        r.badgeBg:SetPoint("LEFT", 9, 0)
        UI.SetColor(r.badgeBg, C.void, 0.95)
        r.badgeBorder = UI.RectBorder(r, r.badgeBg, C.edge2, 0.90)

        r.zoneIco = UI.Unsnap(r:CreateTexture(nil, "ARTWORK"))
        r.zoneIco:SetSize(24, 24)
        r.zoneIco:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.zoneIco:SetPoint("CENTER", r.badgeBg, "CENTER", 0, 0)
        r.zoneIco:Hide()

        r.vecIco = UI.Unsnap(r:CreateTexture(nil, "ARTWORK"))
        r.vecIco:SetSize(14, 14)
        r.vecIco:SetPoint("CENTER", r.badgeBg, "CENTER", 0, 0)
        r.ico = r.vecIco

        r.name = UI.Text(r, 13, C.text, "strong")
        r.name:SetPoint("LEFT", r.badgeBg, "RIGHT", 9, 0)
        r.name:SetWidth(180)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(true)
        if r.name.SetMaxLines then r.name:SetMaxLines(2) end

        r.when = UI.Text(r, 12, C.text3, "body")
        r.when:SetPoint("BOTTOMLEFT", r.badgeBg, "BOTTOMRIGHT", 9, -2)
        r.when:SetWidth(180)
        r.when:SetJustifyH("LEFT")
        r.when:SetWordWrap(false)

        r.meta = UI.Text(r, 12, C.text3, "body")
        r.meta:SetPoint("LEFT", r, "LEFT", 225, 0)
        r.meta:SetWidth(40)
        r.meta:SetJustifyH("CENTER")

        -- Borderless two-tone stacked bar: Emerald (Safe) + Gold (AH/DE*), no wrapper frame
        r.barBg = r:CreateTexture(nil, "BACKGROUND", nil, 2)
        r.barBg:SetSize(BAR_W, 6)
        r.barBg:SetPoint("LEFT", r, "LEFT", 270, 0)
        UI.SetColor(r.barBg, C.void, 0.78)
        r.fillSafe = r:CreateTexture(nil, "ARTWORK")
        r.fillSafe:SetPoint("TOPLEFT", r.barBg, "TOPLEFT", 0, 0)
        r.fillSafe:SetHeight(6)
        UI.SetColor(r.fillSafe, C.ok, 0.95)
        r.fillAH = r:CreateTexture(nil, "ARTWORK")
        r.fillAH:SetHeight(6)
        UI.SetColor(r.fillAH, C.gold, 0.95)

        r.typical = UI.Text(r, 13, C.text2, "num")
        r.typical:SetPoint("RIGHT", -225, 0)
        r.typical:SetWidth(102)
        r.typical:SetJustifyH("RIGHT")
        r.typical:SetWordWrap(false)

        r.gph = UI.Text(r, 13, C.text2, "num")
        r.gph:SetPoint("RIGHT", -126, 0)
        r.gph:SetWidth(90)
        r.gph:SetJustifyH("RIGHT")

        r.val = UI.Text(r, 13, C.gold, "num")
        r.val:SetPoint("RIGHT", -26, 0)
        r.val:SetWidth(92)
        r.val:SetJustifyH("RIGHT")

        -- A spot is identified by its key, a finished session by its record.
        local function rowID()
            return r._zone and (r._zone.log or r._zone.key)
        end
        local function isArmed()
            local id = rowID()
            return id ~= nil and confirmSpotKey == id and ns.Now() < confirmSpotUntil
        end
        local function requestRemoveSpot()
            local id, now = rowID(), ns.Now()
            if not id then return end
            if isArmed() then
                confirmSpotKey = nil
                confirmSpotUntil = 0
                hideTip()
                if r._zone.log then
                    ns.RunReview.RemoveSession(id)
                else
                    ns.Tracker.RemoveLifetimeZone(id)
                end
                return
            end
            confirmSpotKey = id
            confirmSpotUntil = now + 4
            p:Refresh()
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(4.1, function() if p:IsShown() then p:Refresh() end end)
            end
        end

        r.del = UI.IconButton(r, 18, "close", C.edge2, C.emberRim, requestRemoveSpot, true)
        r.del:SetPoint("RIGHT", -4, 0)
        -- Seven crosses compete with the numbers. Show the one under the pointer.
        function r:ShowDelete(hover)
            self.del:SetAlpha((hover or isArmed()) and 1 or 0)
        end
        r:ShowDelete(false)
        r.del:HookScript("OnEnter", function(self)
            r:ShowDelete(true)
            UI.SetColor(r.hl, C.stone3, 0.72)
            local tip = _G.GameTooltip
            if not tip then return end
            tip:SetOwner(self, UI.TipAnchor(self))
            tip:ClearLines()
            local isConf = isArmed()
            local what = r._zone and r._zone.log and L.SESSIONS_REMOVE or L.TIP_CLEAR_SPOT
            UI.TipHeader(tip, isConf and L.BTN_CONFIRM or what, isConf and C.emberRim or C.text)
            if isConf then
                tip:AddLine(L.TIP_CLEAR_SPOT_CONFIRM, C.text2[1], C.text2[2], C.text2[3], true)
            end
            tip:Show()
        end)
        r.del:HookScript("OnLeave", function()
            local isConf = isArmed()
            r:ShowDelete(false)
            UI.SetColor(r.hl, isConf and C.emberBg or C.stone3, isConf and 0.65 or 0)
            hideTip()
        end)

        r:SetScript("OnClick", function(self, btn)
            if btn == "RightButton" then
                requestRemoveSpot()
            elseif self._zone and self._zone.log and type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
                ns.Tracker.ShareSummary(nil, "log", self._zone.log)
            end
        end)

        local function showSessionTip(self, z, tip)
            local rec = z.log
            tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
            tip:ClearLines()
            local zTex = ns.Media.ZoneIcon(z.name, z.key)
            UI.TipHeader(tip, z.name, C.gold, ns.RunReview.When(rec.at), C.text3, zTex, zTex ~= nil)
            UI.AddBreakdown(tip, z, true)
            if (rec.pending or 0) > 0 then
                UI.TipRow(tip, L.PRICE_OPEN, tostring(rec.pending), C.text2, C.amber)
            end
            UI.TipSpacer(tip)
            UI.TipRow(tip, L.KPI_TIME, ns.FormatDuration(rec.elapsed, true), C.text2, C.text)
            if rec.spots and #rec.spots > 1 then
                for _, spot in ipairs(rec.spots) do
                    UI.TipRow(tip, spot.name, ns.FormatDuration(spot.sec, true), C.text3, C.text2)
                end
            end
            if rec.char then UI.TipRow(tip, L.RUN_TIP_CHAR, rec.char, C.text2, C.text2) end
            UI.TipSpacer(tip)
            tip:AddLine(L.SESSIONS_PRICES, C.text3[1], C.text3[2], C.text3[3], true)
            local chan = ns.Tracker.ShareChannelLabel(ns.Tracker.ResolveShareChannel(nil))
            UI.TipHint(tip, L.TIP_KEY_SHIFT, ("%s (%s)"):format(L.SESSIONS_SHARE, chan))
            UI.TipHint(tip, L.TIP_KEY_RCLICK, L.SESSIONS_REMOVE)
            tip:Show()
        end

        r:SetScript("OnEnter", function(self)
            self:ShowDelete(true)
            UI.SetColor(self.hl, C.stone3, 0.72)
            local z = self._zone
            local tip = _G.GameTooltip
            if tip and z and z.log then
                showSessionTip(self, z, tip)
            elseif tip and z then
                tip:SetOwner(self, UI.TipAnchor(self, "SIDE"))
                tip:ClearLines()
                local tag = z.isInstance and L.STATS_TAG_INST or L.STATS_TAG_WORLD
                local zTex = ns.Media.ZoneIcon(z.name, z.key)
                UI.TipHeader(tip, z.name, C.gold, tag, z.isInstance and C.goldCoin or C.sky, zTex, zTex ~= nil)
                UI.TipRow(tip, L.STATS_TIP_RAW_LBL, ns.FormatGold(z.rawCopper, true), C.text2, C.okText)
                UI.TipRow(tip, L.STATS_TIP_VENDOR_LBL, ns.FormatGold(z.vendorCopper, true), C.text2, C.okText)
                if (z.ahEstCopper or 0) > 0 then
                    UI.TipRow(tip, L.STATS_TIP_AH_LBL, ns.FormatGold(z.ahEstCopper, true), C.text2, C.amber)
                end
                if (z.elapsed or 0) > 0 then
                    UI.TipSpacer(tip)
                    UI.TipRow(tip, L.STATS_TIP_TIME_LBL, ns.FormatDuration(z.elapsed, true), C.text2, C.text)
                end
                if z.elapsed >= 60 then
                    UI.TipRow(tip, L.STATS_TIP_SAFE_GPH_LBL,
                        ns.FormatGPH(z.safeGph or 0) .. L.GPH_UNIT_SHORT, C.text2, C.okText)
                    local star = (z.ahEstCopper or 0) > 0 and "*" or ""
                    UI.TipRow(tip, L.STATS_TIP_TOTAL_GPH_LBL .. star,
                        ns.FormatGPH(z.gph or 0) .. L.GPH_UNIT_SHORT, C.text2, UI.MoneyColor(z.gph or 0, true))
                end
                if self._sharePct then
                    UI.TipRow(tip, L.STATS_TIP_SHARE_LBL, ("%d%%"):format(self._sharePct), C.text2, C.text)
                end
                if (z.runs or 0) > 0 then
                    UI.TipSpacer(tip)
                    if z.isInstance and z.avgPerRun and z.measuredRuns > 0 then
                        local avgTime = z.avgRunSec and ns.FormatDuration(z.avgRunSec) or "--:--"
                        UI.TipRow(tip, L.STATS_TIP_RUNS_LBL,
                            ("%d · Ø %s · Ø %s"):format(z.measuredRuns, ns.FormatGold(z.avgPerRun or 0, true), avgTime),
                            C.text2, C.text)
                        ns.RunReview.AddTypical(tip, z.key:match("^inst:(.*)$"), true)
                        if z.elapsed >= 60 and z.capGph then
                            UI.TipRow(tip, L.STATS_TIP_CAP5_LBL,
                                ns.FormatGPH(z.capGph) .. L.GPH_UNIT_SHORT, C.text2, C.sky)
                        end
                    else
                        UI.TipRow(tip, L.STATS_TIP_RUNS_LBL,
                            z.runs == 1 and L.STATS_RUN_ONE or L.STATS_RUNS_FMT:format(z.runs), C.text2, C.text)
                    end
                end
                if z.isInstance then
                    tip:AddLine(L.TIP_TYPICAL, C.text3[1], C.text3[2], C.text3[3], true)
                end
                UI.TipSpacer(tip)
                UI.TipHint(tip, L.TIP_KEY_RCLICK, L.TIP_ACT_REMOVE_SPOT)
                tip:Show()
            end
        end)
        r:SetScript("OnLeave", function(self)
            self:ShowDelete(false)
            UI.SetColor(self.hl, C.stone3, 0)
            hideTip()
        end)
        p.rows[i] = r
    end

    -- Legend under the rows
    local dotSafe = zBox:CreateTexture(nil, "ARTWORK")
    dotSafe:SetSize(8, 8)
    dotSafe:SetPoint("BOTTOMLEFT", 10, 13)
    UI.SetColor(dotSafe, C.ok, 1)
    local lblSafe = UI.Text(zBox, 12, C.text2, "body")
    lblSafe:SetPoint("LEFT", dotSafe, "RIGHT", 6, 0)
    lblSafe:SetText(L.STATS_LEGEND_SAFE)

    local dotAH = zBox:CreateTexture(nil, "ARTWORK")
    dotAH:SetSize(8, 8)
    dotAH:SetPoint("LEFT", lblSafe, "RIGHT", 14, 0)
    UI.SetColor(dotAH, C.gold, 1)
    local lblAH = UI.Text(zBox, 12, C.text2, "body")
    lblAH:SetPoint("LEFT", dotAH, "RIGHT", 6, 0)
    lblAH:SetText(L.STATS_LEGEND_AH)

    local footnote = UI.Text(zBox, 12, C.text3, "body")
    p.footnote = footnote
    footnote:SetPoint("RIGHT", zBox, "BOTTOMRIGHT", -10, 17)
    footnote:SetJustifyH("RIGHT")

    local function updateRowBars(r, z, maxMetric)
        local safeMetric, ahMetric
        if sortBy == "gph" then
            safeMetric = math.max(0, z.safeGph or 0)
            ahMetric = math.max(0, (z.gph or 0) - safeMetric)
        elseif sortBy == "safeGph" then
            safeMetric = z.safeGph or 0
            ahMetric = 0
        else
            safeMetric = z.confirmed or 0
            ahMetric = z.ahEstCopper or 0
        end
        local safeW = math.floor(BAR_W * (safeMetric / maxMetric) + 0.5)
        local ahW = math.floor(BAR_W * (ahMetric / maxMetric) + 0.5)
        if safeW > BAR_W then safeW = BAR_W end
        if safeW + ahW > BAR_W then ahW = math.max(0, BAR_W - safeW) end
        if safeW ~= r._lastSafeW then
            r._lastSafeW = safeW
            if safeW > 0 then
                r.fillSafe:Show()
                r.fillSafe:SetWidth(safeW)
            else
                r.fillSafe:Hide()
            end
        end
        if ahW ~= r._lastAhW or (ahW > 0 and safeW ~= r._lastAhOff) then
            r._lastAhW = ahW
            r._lastAhOff = safeW
            if ahW > 0 then
                r.fillAH:Show()
                r.fillAH:ClearAllPoints()
                r.fillAH:SetPoint("TOPLEFT", r.barBg, "TOPLEFT", safeW, 0)
                r.fillAH:SetWidth(ahW)
            else
                r.fillAH:Hide()
            end
        end
    end

    local function tickStats(now)
        if not stc.valid or not stc.snap then return false end
        if (confirmClearUntil > 0 and now >= confirmClearUntil)
            or (confirmSpotKey and now >= confirmSpotUntil) then
            return false
        end
        local s = ns.db and ns.db.session
        local running = (type(s) == "table" and s.running == true)
        local activeKey = (running and s.activeZoneKey) or nil
        if running ~= stc.running or activeKey ~= stc.activeKey
            or (s and (s.rawCopper ~= stc.rawCopper or s.itemCopper ~= stc.itemCopper
                or s.repairCopper ~= stc.repairCopper or s.consumableCopper ~= stc.consumableCopper)) then
            return false
        end
        if not running then return true end

        local dt = math.max(0, now - stc.snapAt)
        local st = stc.snap
        local elapsed = stc.baseElapsed + dt
        if elapsed == stc.lastElapsed then return true end
        if stc.lastElapsed == 0 then return false end -- The reset button becomes available.
        stc.lastElapsed = elapsed

        p.kpis[4].val:SetText(UI.TickDuration(elapsed, true))
        local avgGph = (elapsed >= 60) and math.floor((st.total or 0) * 3600 / math.max(60, elapsed) + 0.5) or 0
        if avgGph ~= stc.lastAvgGph then
            stc.lastAvgGph = avgGph
            local avgKey = UI.GphDisplayKey(avgGph)
            if avgKey ~= stc.lastAvgKey then
                stc.lastAvgKey = avgKey
                local avgStr = avgGph ~= 0 and L.STATS_AVG_GPH:format(UI.TickGPH(avgGph, avgKey)) or ""
                if avgStr ~= stc.lastAvgGphStr then
                    stc.lastAvgGphStr = avgStr
                    p.kpis[4].sub:SetText(avgStr)
                end
                local avgCol = (avgGph ~= 0) and UI.MoneyColorNum(avgGph, false) or C.text3
                if avgCol ~= stc.lastAvgCol then
                    stc.lastAvgCol = avgCol
                    p.kpis[4].sub:SetTextColor(avgCol[1], avgCol[2], avgCol[3], 1)
                end
            end
        end

        local idx = stc.activeIdx
        local zones = st.zones
        local az = idx and zones[idx]
        if az then
            local zEl = (az._baseElapsed or 0) + dt
            local firstSecond = az.elapsed < 60 and zEl >= 60
            az.elapsed = zEl
            local denom = zEl >= 60 and zEl or 60
            az.gph = (az.total > 0 and zEl >= 60) and math.floor(az.total * 3600 / denom + 0.5) or 0
            az.safeGph = (az.confirmed > 0 and zEl >= 60) and math.floor(az.confirmed * 3600 / denom + 0.5) or 0
            if sortBy ~= "total" and ns.Tracker.ZoneMoved(zones, idx, sortBy) then return false end
            local rowIdx = idx - statsOffset
            if rowIdx >= 1 and rowIdx <= #p.rows then
                local r = p.rows[rowIdx]
                local shownGph = (sortBy == "safeGph") and (az.safeGph or 0) or (az.gph or 0)
                if firstSecond or shownGph ~= r._lastShownGph then
                    r._lastShownGph = shownGph
                    local gKey = UI.GphDisplayKey(shownGph)
                    if firstSecond or gKey ~= r._lastGphKey then
                        r._lastGphKey = gKey
                        local gStr = zEl >= 60 and (UI.TickGPH(shownGph, gKey) .. L.GPH_UNIT_SHORT) or "--"
                        if gStr ~= r._lastGphStr then
                            r._lastGphStr = gStr
                            r.gph:SetText(gStr)
                        end
                        local gCol = (sortBy == "safeGph") and C.okText
                            or (shownGph > 0 and UI.MoneyColorNum(shownGph, sortBy == "gph") or C.text3)
                        if gCol ~= r._lastGphCol then
                            r._lastGphCol = gCol
                            r.gph:SetTextColor(gCol[1], gCol[2], gCol[3], 1)
                        end
                    end
                end
            end
            if sortBy == "gph" or sortBy == "safeGph" then
                local topMetric = zones[1] and (zones[1][sortBy] or 0) or 0
                local maxMetric = (topMetric > 0) and topMetric or 1
                if idx == 1 then
                    for i = 1, #p.rows do
                        local r = p.rows[i]
                        if r._zone then updateRowBars(r, r._zone, maxMetric) end
                    end
                elseif rowIdx >= 1 and rowIdx <= #p.rows then
                    updateRowBars(p.rows[rowIdx], az, maxMetric)
                end
            end
        end
        return true
    end

    function p:Refresh(clockOnly, nowArg)
        local now = nowArg or ns.Now()
        if clockOnly and tickStats(now) then return end
        if confirmClearUntil > 0 and now >= confirmClearUntil then
            confirmClearUntil = 0
        end
        if confirmSpotKey and now >= confirmSpotUntil then
            confirmSpotKey = nil
            confirmSpotUntil = 0
        end

        local isLog = view == "log"
        local st = ns.Tracker.GetLifetimeStats(now, view == "inst", sortBy)
        local spotCount = #st.zones
        if isLog then st.zones = ns.RunReview.SessionRows() end
        local zones = st.zones
        local hasAny = #zones > 0 or not isLog and ((st.total or 0) > 0 or (st.elapsed or 0) > 0)

        if now < confirmClearUntil then
            p.clearBtn:SetSoftDisabled(false)
            p.clearBtn:SetAction("clear", L.STATS_RESET_CONFIRM)
            p.clearBtn:SetPalette(C.emberSol, C.emberHover, C.emberRim, C.emberRim, C.white, C.white, 0.90)
        else
            p.clearBtn:SetAction("clear", L.STATS_RESET)
            p.clearBtn:SetPalette(C.stone2, C.stone3, C.edge2, C.text3, C.text2, C.text3, 0.70)
            p.clearBtn:SetSoftDisabled(not hasAny)
        end

        -- Safe + AH/DE always adds up to Total, less the costs named under it.
        -- One tile without silver means all of them go without.
        local wholeStats = math.max(math.abs(st.total or 0), st.confirmed or 0, st.ahEstCopper or 0, st.costs or 0) >= 10000000
        local dispTotal, dispSafe, dispAH, costs = UI.FitTiles(st.confirmed, st.ahEstCopper, st.costs, wholeStats, 0.5)

        p.kpis[1].val:SetText(UI.PartText(dispTotal, wholeStats))
        p.kpis[1].lbl:SetText(st.costs > 0 and UPPER_KPI_NET or UPPER_STATS_TOTAL)
        local totCol = (st.total ~= 0) and UI.MoneyColorNum(st.total, true) or C.textDim
        p.kpis[1].val:SetTextColor(totCol[1], totCol[2], totCol[3], 1)
        local spotSub = (spotCount == 0 and "") or (spotCount == 1 and L.STATS_SPOT_ONE or L.STATS_SPOTS_FMT:format(spotCount))
        if st.costs > 0 then
            -- Costs that round away at this size are still named with what they were.
            spotSub = L.STATS_COSTS_NOTE:format(costs == 0 and ns.FormatGold(st.costs, true) or UI.PartText(costs, wholeStats))
        end
        p.kpis[1].sub:SetText(spotSub)

        p.kpis[2].val:SetText(UI.PartText(dispSafe, wholeStats))
        local safePct = (st.gross > 0) and math.floor(st.confirmed * 100 / st.gross + 0.5) or 0
        p.kpis[2].sub:SetText(st.gross > 0 and L.STATS_SHARE_SUB:format(safePct) or "")

        p.kpis[3].val:SetText(UI.PartText(dispAH, wholeStats))
        local ahCol = (st.ahEstCopper > 0) and UI.MoneyColorNum(st.ahEstCopper, false) or C.textDim
        p.kpis[3].val:SetTextColor(ahCol[1], ahCol[2], ahCol[3], 1)
        local ahPct = 100 - safePct
        -- Same place as in the Session tab, so the costs above stay readable.
        p.kpis[3].sub:SetText(st.pendingCount > 0 and (L.PRICE_PENDING .. " · " .. st.pendingCount)
            or (st.gross > 0 and L.STATS_SHARE_SUB:format(ahPct) or ""))

        p.kpis[4].val:SetText(UI.TickDuration(st.elapsed, true))
        local avgKey = UI.GphDisplayKey(st.avgGph)
        local avgStr = st.avgGph ~= 0 and L.STATS_AVG_GPH:format(UI.TickGPH(st.avgGph, avgKey)) or ""
        p.kpis[4].sub:SetText(avgStr)
        local avgCol = (st.avgGph ~= 0) and UI.MoneyColorNum(st.avgGph, false) or C.text3
        p.kpis[4].sub:SetTextColor(avgCol[1], avgCol[2], avgCol[3], 1)

        p.empty:SetShown(#zones == 0)
        p.empty:SetText(isLog and L.SESSIONS_EMPTY or L.STATS_EMPTY)
        for i = 1, #p.colHeads do p.colHeads[i]:SetShown(#zones > 0) end
        zBox.head:SetText(isLog and UPPER_SESSIONS_HEAD or UPPER_STATS_BY_ZONE)
        p.colHeads[1]:SetText(isLog and L.SESSION_LABEL or L.STATS_COL_SPOT)
        p.colHeads[4]:SetText(isLog and L.GOLD_RECEIVED or L.STATS_COL_TYPICAL)
        p.sortSeg:SetShown(not isLog)
        p.filterSeg:SetShown(not isLog)

        local safeOnly = sortBy == "safeGph"
        local valueHeading = L.STATS_COL_TOTAL
        if isLog and (ns.db.prices.deductRepairs or ns.db.prices.deductConsumables) then
            valueHeading = L.NET_VALUE
        elseif not isLog and st.costs > 0 then
            valueHeading = L.STATS_BEFORE_COSTS
        end
        colTotal:SetText(safeOnly and L.STATS_SORT_SAFE or valueHeading)
        colSplit:SetText(safeOnly and L.STATS_CONFIRMED or L.STATS_COL_SPLIT)
        local topMetric = zones[1] and (zones[1][sortBy] or 0) or 0
        if isLog then
            local best
            for i = 1, #zones do
                -- Half a minute with one lucky drop is not a record.
                if (zones[i].log.pending or 0) == 0 and zones[i].elapsed >= 600 and (not best or zones[i].gph > best.gph) then best = zones[i] end
                topMetric = math.max(topMetric, zones[i].gph, zones[i].safeGph)
            end
            footnote:SetText(best and best.gph > 0 and #zones > 1
                and L.SESSIONS_BEST:format(ns.FormatGPH(best.gph) .. L.GPH_UNIT_SHORT, best.name) or "")
        else
            footnote:SetText("")
        end
        local maxMetric = (topMetric > 0) and topMetric or 1
        local sumZone = 0
        for i = 1, #zones do sumZone = sumZone + (safeOnly and zones[i].confirmed or zones[i].total) end

        local maxStatsOff = math.max(0, #zones - #p.rows)
        if statsOffset > maxStatsOff then statsOffset = maxStatsOff end
        if statsOffset < 0 then statsOffset = 0 end

        local sess = ns.db and ns.db.session
        local running = (type(sess) == "table" and sess.running == true)
        local activeKey = (running and sess.activeZoneKey) or nil
        local activeIdx = nil
        if activeKey and not isLog then
            for i = 1, #zones do
                if zones[i].key == activeKey then
                    activeIdx = i
                    zones[i]._baseElapsed = zones[i].elapsed or 0
                    break
                end
            end
        end

        for i = 1, #p.rows do
            local r = p.rows[i]
            local z = zones[statsOffset + i]
            r._zone = z
            if z then
                r:Show()
                if ns.Media.SetZone(r.zoneIco, z.name, z.key) then
                    r.zoneIco:SetVertexColor(1, 1, 1, 1)
                    r.zoneIco:Show()
                    r.vecIco:Hide()
                    r.ico = r.zoneIco
                    r.badgeBorder:SetColor(z.isInstance and C.itemEdge or C.edge2, 0.95)
                elseif z.isInstance then
                    ns.Media.SetTex(r.vecIco, ns.Media.Icon("dungeon"))
                    r.vecIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
                    r.vecIco:Show()
                    r.zoneIco:Hide()
                    r.ico = r.vecIco
                    r.badgeBorder:SetColor(C.itemEdge, 0.95)
                else
                    ns.Media.SetTex(r.vecIco, ns.Media.Icon("world"))
                    r.vecIco:SetVertexColor(C.sky[1], C.sky[2], C.sky[3], 0.90)
                    r.vecIco:Show()
                    r.zoneIco:Hide()
                    r.ico = r.vecIco
                    r.badgeBorder:SetColor(C.edge2, 0.90)
                end
                if r._isLogAnchor ~= isLog then
                    r._isLogAnchor = isLog
                    r.name:ClearAllPoints()
                    if isLog then
                        r.name:SetPoint("TOPLEFT", r.badgeBg, "TOPRIGHT", 9, 2)
                    else
                        r.name:SetPoint("LEFT", r.badgeBg, "RIGHT", 9, 0)
                    end
                    r.when:SetShown(isLog)
                    r.name:SetWordWrap(not isLog)
                end
                if isLog then
                    local duration = z.elapsed < 60 and ns.FormatDuration(z.elapsed) or ns.FormatMinutes(math.floor(z.elapsed / 60 + 0.5))
                    r.when:SetText(ns.RunReview.When(z.log.at) .. " · " .. duration)
                end
                r.name:SetText(z.name or "?")
                if (z.runs or 0) > 0 then
                    r.meta:SetText(tostring(z.runs))
                else
                    r.meta:SetText(z.isInstance and L.STATS_TAG_INST or L.STATS_TAG_WORLD)
                end

                r._lastSafeW, r._lastAhW, r._lastAhOff = nil, nil, nil
                updateRowBars(r, z, maxMetric)

                local sample = not isLog and z.isInstance and ns.RunReview.Typical(z.key:match("^inst:(.*)$"))
                local typical, sampleCol = "–", C.textDim
                if sample and sample.typical then
                    local val = safeOnly and sample.confirmed or sample.typical
                    typical = ns.FormatGold(val, true) .. (val > sample.confirmed and "*" or "")
                    sampleCol = safeOnly and C.okText or C.text
                elseif sample then
                    typical = L.RUN_SAMPLE:format(sample.n)
                    sampleCol = C.text3
                end
                if isLog then
                    typical, sampleCol = ns.FormatGold(z.log.received or 0, true), C.okText
                end
                r.typical:SetText(typical)
                r.typical:SetTextColor(sampleCol[1], sampleCol[2], sampleCol[3], 1)
                local total = safeOnly and z.confirmed or z.total
                local share = (sumZone > 0) and math.floor(total * 100 / sumZone + 0.5) or 0
                r._sharePct = share
                local shownGph = (sortBy == "safeGph") and (z.safeGph or 0) or (z.gph or 0)
                local gKey = UI.GphDisplayKey(shownGph)
                local gStr = z.elapsed >= 60 and (UI.TickGPH(shownGph, gKey) .. L.GPH_UNIT_SHORT) or "--"
                if isLog and (z.log.pending or 0) > 0 then gStr = L.PRICE_OPEN end
                r.gph:SetText(gStr)
                local gCol = (sortBy == "safeGph") and C.okText
                    or (shownGph > 0 and UI.MoneyColorNum(shownGph, sortBy == "gph") or C.text3)
                r.gph:SetTextColor(gCol[1], gCol[2], gCol[3], 1)
                r._lastShownGph, r._lastGphKey, r._lastGphStr, r._lastGphCol = shownGph, gKey, gStr, gCol
                local vCol = safeOnly and C.okText or (total > 0 and UI.MoneyColorNum(total, sortBy == "total") or C.text3)
                r.val:SetTextColor(vCol[1], vCol[2], vCol[3], 1)
                r.val:SetText(ns.FormatGold(total, true))
                local isSpotConf = (confirmSpotKey == (z.log or z.key)) and (now < confirmSpotUntil)
                r:ShowDelete((r.IsMouseOver and r:IsMouseOver()) or false)
                UI.SetColor(r.hl, isSpotConf and C.emberBg or C.stone3, isSpotConf and 0.65 or 0)
                r.del:SetPalette(C.stone2, 0, C.edge, C.emberRim, isSpotConf and C.emberRim or C.edge2, C.emberRim, 0)
            else
                r._lastShownGph, r._lastGphKey, r._lastGphStr, r._lastGphCol = nil, nil, nil, nil
                r:Hide()
            end
        end
        stc.valid = true
        stc.snap = st
        stc.snapAt = now
        stc.baseElapsed = st.elapsed
        stc.lastElapsed = st.elapsed
        stc.lastAvgGph = st.avgGph
        stc.lastAvgKey = avgKey
        stc.lastAvgGphStr = avgStr
        stc.lastAvgCol = avgCol
        stc.running = running
        stc.activeKey = activeKey
        stc.activeIdx = activeIdx
        stc.rawCopper = sess and sess.rawCopper
        stc.itemCopper = sess and sess.itemCopper
        stc.repairCopper = sess and sess.repairCopper
        stc.consumableCopper = sess and sess.consumableCopper
        p.sortSeg:Sync()
        p.viewSeg:Sync()
        p.filterSeg:Sync()
    end
    return p
end

local function buildPricesTab(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local sView = CreateFrame("Frame", nil, p)
    sView:SetAllPoints(p)
    p.settingsView = sView
    local viewMode = "settings"

    p.rulesView = ns.ItemRules and ns.ItemRules.BuildManager and ns.ItemRules.BuildManager(p, WIN_W, function()
        p.SetView("settings")
    end) or nil

    function p.SetView(mode)
        viewMode = (mode == "rules" and p.rulesView) and "rules" or "settings"
        sView:SetShown(viewMode == "settings")
        if p.rulesView then p.rulesView:SetShown(viewMode == "rules") end
        p:Refresh()
    end

    pageTitle(sView, L.TAB_PRICES)

    local LX, LW = SET_LX, SET_LW
    local RX, RW = SET_RX, SET_RW

    -- Left: the installed sources in the order they are asked. What is not installed takes one line below.
    local NUM_SRC = 8
    local ROW_H = UI.ROW_H
    local srcCount = 1
    local srcBox = CreateFrame("Frame", nil, sView)
    srcBox:SetPoint("TOPLEFT", LX, -PAGE_Y - 20)
    srcBox:SetSize(LW, ROW_H)
    UI.Panel(srcBox)
    p.srcBox = srcBox
    local srcHead = UI.Caption(sView, L.SEC_PRICE_ORDER)
    srcHead:SetPoint("BOTTOMLEFT", srcBox, "TOPLEFT", 0, 6)

    local dragFrom, dragTarget = nil, nil

    local dropLine = srcBox:CreateTexture(nil, "OVERLAY")
    dropLine:SetSize(LW, 2)
    UI.SetColor(dropLine, C.gold, 1)
    dropLine:Hide()

    local dragGhost = CreateFrame("Frame", nil, sView)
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
        local prev = p.srcRows[dragFrom]
        dragFrom, dragTarget = nil, nil
        p:SetScript("OnUpdate", nil)
        dragGhost:Hide()
        dropLine:Hide()
        if prev then p:Refresh() end
    end

    local function finishDrag()
        if not dragFrom then return end
        local fromIdx, toIdx = dragFrom, dragTarget or dragFrom
        dragFrom, dragTarget = nil, nil
        p:SetScript("OnUpdate", nil)
        dragGhost:Hide()
        dropLine:Hide()
        moveSource(fromIdx, toIdx)
        p:Refresh()
    end

    local function startDrag(idx)
        local r = p.srcRows[idx]
        if not r or not r._key then return end
        dragFrom = idx
        dragTarget = idx
        dragGhost.rank:SetText(tostring(idx))
        dragGhost.name:SetText(r.name:GetText() or "")
        r:SetAlpha(0.35)
        dragGhost:Show()
        local function tick()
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
        tick()
        p:SetScript("OnUpdate", tick)
    end

    p:HookScript("OnHide", cancelDrag)
    p._updateDragPreview = updateDragPreview

    p.srcRows = {}
    for i = 1, NUM_SRC do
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

        -- Six dots: this row can be dragged
        r.gripDots = {}
        for col = 0, 1 do
            for row = 0, 2 do
                local d = r:CreateTexture(nil, "ARTWORK")
                d:SetSize(2, 2)
                d:SetPoint("LEFT", r, "LEFT", 11 + col * 4, (1 - row) * 4)
                UI.SetColor(d, C.edge2, 0.90)
                r.gripDots[#r.gripDots + 1] = d
            end
        end

        r.rank = UI.Text(r, 13, C.text3, "num")
        r.rank:SetPoint("LEFT", 26, 0)
        r.name = UI.Text(r, 13, C.text, "body")
        r.name:SetPoint("LEFT", 44, 0)
        r.name:SetWidth(170)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)

        -- The arrows do the same as dragging. They show under the pointer.
        local function hover(on)
            for g = 1, #r.gripDots do UI.SetColor(r.gripDots[g], on and C.text2 or C.edge2, on and 1 or 0.90) end
            UI.SetColor(r.bg, C.stone2, on and not dragFrom and 0.55 or 0)
            r.upBtn:SetAlpha(on and 1 or 0)
            r.downBtn:SetAlpha(on and 1 or 0)
        end
        local function enter(self)
            hover(true)
            local tip = _G.GameTooltip
            if not tip or dragFrom then return end
            tip:SetOwner(self, UI.TipAnchor(self))
            tip:ClearLines()
            UI.TipHeader(tip, r.name:GetText(), C.gold)
            tip:AddLine(L.PRICE_HINT, C.text2[1], C.text2[2], C.text2[3], true)
            tip:Show()
        end
        local function leave() hover(false); hideTip() end
        r:SetScript("OnEnter", enter)
        r:SetScript("OnLeave", leave)
        r:SetScript("OnDragStart", function() hideTip(); startDrag(i) end)
        r:SetScript("OnDragStop", finishDrag)

        r.downBtn = UI.IconButton(r, 22, "chevron-down", C.text2, C.white, function()
            moveSource(i, i + 1)
            p:Refresh()
        end, true)
        r.upBtn = UI.IconButton(r, 22, "chevron-up", C.text2, C.white, function()
            moveSource(i, i - 1)
            p:Refresh()
        end, true)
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
                    p:Refresh()
                end
            end)
        sw:SetPoint("RIGHT", -UI.BOX_PAD, 0)
        sw:HookScript("OnEnter", function() hover(true) end)
        sw:HookScript("OnLeave", function() hover(false) end)
        r.onBtn = sw
        r.downBtn:SetPoint("RIGHT", -UI.BOX_PAD - 38, 0)
        r.upBtn:SetPoint("RIGHT", r.downBtn, "LEFT", -2, 0)
        hover(false)

        p.srcRows[i] = r
    end

    p.missing = UI.Text(sView, 12, C.text3, "body")
    p.missing:SetPoint("TOPLEFT", srcBox, "BOTTOMLEFT", 0, -8)
    p.missing:SetWidth(LW)
    p.missing:SetJustifyH("LEFT")
    p.missing:SetWordWrap(true)

    -- TSM's own price source: only while TSM is installed and switched on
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
        p:Refresh()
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

    -- Own prices per item live on a page of their own
    p.rulesHead = UI.Caption(sView, L.SEC_ITEM_RULES)
    p.rulesBtn = UI.Button(sView, LW, UI.ROW_H, L.RULES_BTN, "stone", function()
        p.SetView("rules")
    end)
    p.rulesBtn:SetPoint("TOPLEFT", p.rulesHead, "BOTTOMLEFT", 0, -6)
    p.rulesBtn:SetShown(p.rulesView ~= nil)
    p.rulesHead:SetShown(p.rulesView ~= nil)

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
    qLbl:SetPoint("TOPLEFT", RX, belowValue - 66)

    p.qSeg = UI.Segmented(sView, RW, 28, {
        { value = 0, label = L.QUALITY_0, dotColor = UI.QUALITY[0] },
        { value = 1, label = L.QUALITY_1, dotColor = UI.QUALITY[1] },
        { value = 2, label = L.QUALITY_2, dotColor = UI.QUALITY[2] },
        { value = 3, label = L.QUALITY_3, dotColor = UI.QUALITY[3] },
    }, function() return ns.db.prices.minQuality end, function(v)
        ns.db.prices.minQuality = v
    end)
    p.qSeg:SetPoint("TOPLEFT", RX, belowValue - 86)

    local missing = {}
    local lastSrcCount, lastMissStr, lastTsmActive = nil, nil, nil

    function p:Refresh()
        if viewMode == "rules" and p.rulesView then
            p.rulesView:Refresh()
            return
        end
        local ruleCount = ns.Prices.CountItemRules()
        if p._ruleCount ~= ruleCount then
            p._ruleCount = ruleCount
            p.rulesBtn.label:SetText(ruleCount > 0 and L.RULES_BTN_FMT:format(ruleCount) or L.RULES_BTN)
        end

        local prio = ns.db.prices.priority
        for i = #missing, 1, -1 do missing[i] = nil end
        srcCount = 0
        for i = 1, #prio do
            local key = prio[i]
            if ns.Prices.IsInstalled(key) then
                srcCount = srcCount + 1
                local r = p.srcRows[srcCount]
                local on = key == "vendor" or ns.db.prices.enabled[key] ~= false
                r._key, r._prio = key, i
                r.rank:SetText(tostring(srcCount))
                r.name:SetText(L[SOURCE_NAMES[key]] or key)
                local nc = on and C.text or C.text3
                r.name:SetTextColor(nc[1], nc[2], nc[3], 1)
                r:SetAlpha(1)
                r.onBtn:SetShown(key ~= "vendor")
                r.onBtn:Sync()
                r:Show()
            else
                missing[#missing + 1] = L[SOURCE_NAMES[key]] or key
            end
        end
        for i = srcCount + 1, NUM_SRC do
            p.srcRows[i]._key = nil
            p.srcRows[i]:Hide()
        end
        for i = 1, srcCount do
            p.srcRows[i].upBtn:SetSoftDisabled(i == 1)
            p.srcRows[i].downBtn:SetSoftDisabled(i == srcCount)
        end
        local missStr = #missing > 0 and L.PRICE_MISSING:format(table.concat(missing, ", ")) or ""
        local tsmActive = ns.Prices.IsAvailable("tsm") and (ns.db.prices.enabled.tsm ~= false)
        p.tsmHint:SetShown(tsmActive and not ns.Prices.IsTSMSourceValid(ns.db.prices.tsmSource))
        p.tsmSeg:Sync()

        if srcCount ~= lastSrcCount or missStr ~= lastMissStr or tsmActive ~= lastTsmActive then
            lastSrcCount, lastMissStr, lastTsmActive = srcCount, missStr, tsmActive
            srcBox:SetHeight(srcCount * ROW_H)
            p.missing:SetShown(missStr ~= "")
            p.missing:SetText(missStr)
            p.tsmLbl:SetShown(tsmActive)
            p.tsmSeg:SetShown(tsmActive)

            -- Below the sources everything moves up with them
            local y = -PAGE_Y - 20 - srcCount * ROW_H
            if missStr ~= "" then
                -- The client may not have measured a fresh text yet: never less than its width asks for.
                local h = p.missing.GetStringHeight and p.missing:GetStringHeight() or 0
                local w = p.missing.GetUnboundedStringWidth and p.missing:GetUnboundedStringWidth() or 0
                local lines = ns.PlainNum(w) and math.ceil(w * 1.05 / LW) or 1
                y = y - 8 - math.max(15 * math.max(1, lines), ns.PlainNum(h) and math.ceil(h) or 0)
            end
            if tsmActive then
                tsmLbl:ClearAllPoints()
                tsmLbl:SetPoint("TOPLEFT", LX, y - 18)
                y = y - 18 - 20 - 28
            end
            p.rulesHead:ClearAllPoints()
            p.rulesHead:SetPoint("TOPLEFT", LX, y - 18)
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

local function buildHudTab(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)
    local function changed() ns.Emit("HUD_CHANGED") end
    local LX, LW = SET_LX, SET_LW
    local RX, RW = SET_RX, SET_RW

    -- The page's own switch stands beside its title
    local title = pageTitle(p, L.TAB_HUD)
    p.tShow = UI.Switch(p, function() return ns.db.hud.shown end, function(v) ns.HUD.SetShown(v) end)
    p.tShow:SetPoint("LEFT", title, "RIGHT", 14, 0)

    local look = UI.Box(p, LX, -PAGE_Y, LW, L.SEC_HUD_MODE)
    p.modeSeg = UI.Segmented(look, look.inner, 28, {
        { value = "compact", label = L.MODE_COMPACT },
        { value = "micro", label = L.MODE_MICRO },
    }, function() return ns.db.hud.mode end, function(v)
        ns.HUD.SetMode(v)
    end)
    look:Add(p.modeSeg, 44)

    p.scaleSl = UI.Slider(look, look.inner, L.OPT_SCALE, 0.70, 1.50, 0.05,
        function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end,
        function() return ns.db.hud.scale end,
        function(v) ns.db.hud.scale = v; changed() end, 1.0)
    look:Add(p.scaleSl, 50)

    p.alphaSl = UI.Slider(look, look.inner, L.OPT_OPACITY, 0.0, 1.0, 0.05,
        function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end,
        function() return ns.db.hud.bgAlpha end,
        function(v) ns.db.hud.bgAlpha = v; changed() end)
    look:Add(p.alphaSl, 50)

    p.tFrame = look:Add(UI.Toggle(look, look.inner, L.OPT_FRAMELESS, nil,
        function() return ns.db.hud.frameless end,
        function(v) ns.db.hud.frameless = v; changed() end))

    local behave = UI.Box(p, LX, -PAGE_Y - 20 - look.used - 18, LW, L.SEC_HUD_BEHAVIOR)
    p.tAutoStart = behave:Add(UI.Toggle(behave, behave.inner, L.OPT_AUTO_START, nil,
        function() return ns.db.hud.autoStart == true end,
        function(v) ns.db.hud.autoStart = v; changed() end))
    p.tAutoStart.tip = L.OPT_AUTO_START_TIP
    p.tAutoPause = behave:Add(UI.Toggle(behave, behave.inner, L.OPT_AUTO_PAUSE, nil,
        function() return ns.db.hud.autoPauseIdle end,
        function(v)
            ns.db.hud.autoPauseIdle = v
            if ns.Tracker and ns.Tracker.CheckIdleAutoPause then
                ns.Tracker.CheckIdleAutoPause()
            end
            changed()
        end))
    p.tAutoPause.tip = L.OPT_AUTO_PAUSE_TIP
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

    local drops = UI.Box(p, RX, -PAGE_Y - 20 - shown.used - 18, RW, L.SEC_HUD_INSTANCES_ALERTS)
    p.tDrop = drops:Add(UI.Toggle(drops, drops.inner, L.PART_DROP_ALERT, nil,
        function() return ns.db.hud.dropAlert end,
        function(v) ns.db.hud.dropAlert = v; changed() end))
    local dropRow = drops:Add(UI.Row(drops, drops.inner, L.PART_DROP_FROM, 40))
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

    function p:Refresh()
        local isMicro = (ns.db.hud.mode == "micro")
        local isFrameless = ns.db.hud.frameless and true or false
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
        p.sortSeg:Sync()
        p.lockSeg:Sync()
        p.tDrop:Sync()
        p.dropSeg:SetSoftDisabled(not ns.db.hud.dropAlert)
        p.dropSeg:Sync()
    end
    return p
end

local function refreshStatusPill(clockOnly, now)
    if not statusPill or not ns.Tracker then return end
    -- Hide redundant live GPH pill on Session tab (already shown prominently in KPI 1 & KPI 4);
    -- on other tabs prefix clearly with "Live ·" so it never clashes with lifetime Avg g/h.
    if activeTab == "session" then
        if clockOnly and statusPill._tab == "session" then return end
        statusPill._tab = "session"
        statusPill:Hide()
        if shareBtn then
            local dis = not (ns.Tracker.CanShare and ns.Tracker.CanShare())
            if shareBtn._disabled ~= dis or not shareBtn:IsShown() then
                shareBtn._disabled = dis
                if shareBtn.Paint then shareBtn:Paint(shareBtn._hovered) end
            end
            shareBtn:Show()
        end
        return
    end
    if shareBtn and shareBtn:IsShown() then shareBtn:Hide() end
    if not statusPill:IsShown() then statusPill:Show() end
    local L = ns.L
    local running, elapsed, gph, netGph, _, _, hasData, ahEst, autoPause = ns.Tracker.GetLiveRates(now)
    local useNet = ns.db and ns.db.prices and (ns.db.prices.deductRepairs or ns.db.prices.deductConsumables)
    local state = running and "run" or ((hasData or autoPause ~= nil) and "pause" or "ready")
    local tabChanged = statusPill._tab ~= activeTab
    statusPill._tab = activeTab
    if state == "run" then
        local pillGph = useNet and netGph or gph
        local hasAH = ahEst > 0
        local pillKey = elapsed >= 60 and UI.GphDisplayKey(pillGph) or false
        if clockOnly and not tabChanged and statusPill._state == "run"
            and pillKey and statusPill._gphKey == pillKey and statusPill._hasAH == hasAH then
            statusPill._gph = pillGph
            return
        end
        local rateStr = not pillKey and UI.TickDuration(elapsed, false) or UI.TickGPH(pillGph, pillKey) .. L.GPH_UNIT_SHORT .. (hasAH and "*" or "")
        if clockOnly and not tabChanged and statusPill._state == "run" and statusPill._rateStr == rateStr then
            statusPill._gph, statusPill._gphKey = pillGph, pillKey
            return
        end
        if statusPill._state ~= "run" then
            UI.SetColor(statusPill.dot, C.ok, 1)
        end
        statusPill._state, statusPill._gph, statusPill._gphKey, statusPill._hasAH, statusPill._rateStr =
            "run", pillGph, pillKey, hasAH, rateStr
        statusPill.fs:SetText((L.STATUS_LIVE_PILL or "Live · %s"):format(rateStr))
        local pc = (pillGph ~= 0) and UI.MoneyColorNum(pillGph, true) or C.text2
        if statusPill._col ~= pc then
            statusPill._col = pc
            statusPill.fs:SetTextColor(pc[1], pc[2], pc[3], 1)
        end
    else
        if clockOnly and not tabChanged and statusPill._state == state then return end
        statusPill._state, statusPill._gph, statusPill._gphKey, statusPill._hasAH, statusPill._rateStr =
            state, nil, nil, nil, nil
        if state == "pause" then
            UI.SetColor(statusPill.dot, C.amber, 1)
            statusPill.fs:SetText(L.PAUSED)
            statusPill._col = C.amber
            statusPill.fs:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
        else
            UI.SetColor(statusPill.dot, C.textDim, 1)
            statusPill.fs:SetText(L.READY)
            statusPill._col = C.text3
            statusPill.fs:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
        end
    end
    local tw = statusPill.fs.GetStringWidth and statusPill.fs:GetStringWidth() or 0
    if not ns.PlainNum(tw) or tw <= 0 then
        tw = #(statusPill.fs:GetText() or "") * 6.5
    end
    local pillW = math.max(66, math.min(132, math.ceil(tw) + 26))
    if statusPill._w ~= pillW then
        statusPill._w = pillW
        statusPill:SetWidth(pillW)
    end
end

local pageBuilders = { session = buildSessionTab, stats = buildStatsTab, prices = buildPricesTab, hud = buildHudTab }

function Window.SelectTab(id)
    if not built or not pageBuilders[id] then return end
    if ns.ItemRules then ns.ItemRules.HidePopover() end
    if not pages[id] then pages[id] = pageBuilders[id](body) end
    activeTab = id
    if id ~= "session" and winDeBtn then
        ns.Disenchant.HideSecureOverlay(winDeBtn)
    end
    for k, btn in pairs(tabButtons) do
        local on = (k == id)
        if pages[k] then pages[k]:SetShown(on) end
        if btn then
            btn.line:SetShown(on)
            btn._active = on
            if on then
                UI.SetColor(btn.hover, C.stone2, 0)
                btn.fs:SetTextColor(C.white[1], C.white[2], C.white[3], 1)
            else
                btn.fs:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
            end
        end
    end
    refreshStatusPill()
    if pages[id].Refresh then pages[id]:Refresh() end
end

local function build()
    if built or type(CreateFrame) ~= "function" then return end
    local L = ns.L
    frame = CreateFrame("Frame", "HIVEFarmWindow", UIParent)
    frame:SetSize(WIN_W, WIN_H)
    frame:SetPoint("CENTER", 0, 20)
    frame:SetFrameStrata("DIALOG")
    frame:Hide()
    UI.Slab(frame, C.void, 0.98, C.edge)
    UI.OuterKeyline(frame, 0.85)
    UI.MakeDraggable(frame, nil, function()
        Window.Refresh()
    end, function()
        if winDeBtn then ns.Disenchant.HideSecureOverlay(winDeBtn) end
    end)
    frame:HookScript("OnHide", function()
        if ns.ItemRules then ns.ItemRules.HidePopover() end
        if pages and pages[activeTab] then pages[activeTab]:Hide() end
        if winDeBtn then ns.Disenchant.HideSecureOverlay(winDeBtn) end
    end)

    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "HIVEFarmWindow")
    end

    -- Topbar: mark with the written name, the four pages, live rate or Share, close
    local top = CreateFrame("Frame", nil, frame)
    top:SetPoint("TOPLEFT", 1, -1)
    top:SetPoint("TOPRIGHT", -1, -1)
    top:SetHeight(52)
    local topDiv = top:CreateTexture(nil, "ARTWORK")
    topDiv:SetPoint("BOTTOMLEFT", 0, 0)
    topDiv:SetPoint("BOTTOMRIGHT", 0, 0)
    topDiv:SetHeight(1)
    UI.SetColor(topDiv, C.edge, 1)

    local icon = UI.Unsnap(top:CreateTexture(nil, "ARTWORK"))
    icon:SetPoint("LEFT", PAD - 2, 0)
    local wm = UI.Unsnap(top:CreateTexture(nil, "ARTWORK"))
    wm:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -2)
    ns.Media.SetHeader(top, icon, wm, "window")
    local sub = UI.Text(top, 16, C.gold, "title")
    sub:SetPoint("TOPLEFT", wm, "BOTTOMLEFT", 0, -2)
    sub:SetText(L.ADDON_SUB)

    local close = UI.IconButton(top, 26, "close", C.text2, C.emberRim, function() frame:Hide() end, true)
    close:SetPoint("RIGHT", -10, 0)

    -- Clickable live status pill right before Close (toggles Start / Pause)
    statusPill = CreateFrame("Button", nil, top)
    statusPill:SetSize(84, 22)
    statusPill:SetPoint("RIGHT", close, "LEFT", -8, 0)
    statusPill.bg = statusPill:CreateTexture(nil, "BACKGROUND")
    statusPill.bg:SetAllPoints(statusPill)
    UI.SetColor(statusPill.bg, C.stone, 0.65)
    statusPill.border = UI.Border(statusPill, C.edge, 0.55)
    statusPill.dot = statusPill:CreateTexture(nil, "ARTWORK")
    statusPill.dot:SetSize(6, 6)
    statusPill.dot:SetPoint("LEFT", 8, 0)
    UI.SetColor(statusPill.dot, C.textDim, 1)
    statusPill.fs = UI.Text(statusPill, 12, C.text3, "num")
    statusPill.fs:SetPoint("LEFT", statusPill.dot, "RIGHT", 6, 0)
    statusPill:SetScript("OnClick", function()
        if ns.Tracker then ns.Tracker.TogglePause() end
    end)
    statusPill:SetScript("OnEnter", function(self)
        UI.SetColor(self.bg, C.stone2, 0.90)
        self.border:SetColor(C.edge2, 0.90)
        local tip = _G.GameTooltip
        if not tip then return end
        local st = ns.Tracker and ns.Tracker.GetStats()
        local isPaused = st and (not st.running) and (st.hasData or st.autoPauseReason ~= nil)
        tip:SetOwner(self, UI.TipAnchor(self))
        tip:ClearLines()
        UI.TipHeader(tip, L.SESSION_LABEL, C.gold,
            st and st.running and L.STATUS_ACTIVE or (isPaused and L.PAUSED or L.READY),
            st and st.running and C.okText or (isPaused and C.amber or C.text3))
        if st and st.hasData then
            UI.TipRow(tip, st.deductedCosts > 0 and L.KPI_NET or L.KPI_SESSION,
                ns.FormatGold(st.net, true) .. (st.ahEstCopper > 0 and "*" or ""), C.text2, UI.MoneyColor(st.net, false))
            if (st.demonicRuneCopper or 0) > 0 then
                UI.TipRow(tip, L.TIP_DEMONIC_RUNE_INCL:format(st.demonicRuneCount or 0), ns.FormatGold(st.demonicRuneCopper, true), C.text3, C.goldCoin)
            end
            UI.TipRow(tip, L.KPI_TIME, ns.FormatDuration(st.elapsed, true), C.text2, C.text)
            UI.TipSpacer(tip)
        end
        UI.TipHint(tip, L.TIP_KEY_LCLICK, (st and st.running) and L.BTN_PAUSE or (isPaused and L.BTN_RESUME or L.BTN_START))
        tip:Show()
    end)
    statusPill:SetScript("OnLeave", function(self)
        UI.SetColor(self.bg, C.stone, 0.65)
        self.border:SetColor(C.edge, 0.55)
        hideTip()
    end)
    frame.statusPill = statusPill

    -- Calm borderless ghost Share button shown in topbar on Session tab (replaces hidden statusPill slot)
    shareBtn = CreateFrame("Button", nil, top)
    shareBtn:SetHeight(22)
    shareBtn:SetPoint("RIGHT", close, "LEFT", -8, 0)
    if shareBtn.RegisterForClicks then shareBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    shareBtn.bg = shareBtn:CreateTexture(nil, "BACKGROUND")
    shareBtn.bg:SetAllPoints(shareBtn)
    UI.SetColor(shareBtn.bg, C.stone2, 0)
    shareBtn.border = UI.Border(shareBtn, C.edge2, 0)
    shareBtn.fs = UI.Text(shareBtn, 12, C.text2, "strong")
    shareBtn.fs:SetPoint("CENTER", 0, 0)
    shareBtn.fs:SetText(L.BTN_SHARE)
    local sw = shareBtn.fs.GetStringWidth and shareBtn.fs:GetStringWidth() or 0
    if not ns.PlainNum(sw) or sw <= 0 then sw = #tostring(L.BTN_SHARE or "Share") * 7 end
    shareBtn:SetWidth(math.max(58, math.ceil(sw) + 20))
    shareBtn._disabled = false
    shareBtn._hovered = false

    function shareBtn:Paint(hover)
        if self._disabled then
            UI.SetColor(self.bg, C.stone2, 0)
            self.border:SetColor(C.edge, 0)
            self.fs:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
        elseif hover then
            UI.SetColor(self.bg, C.stone2, 0.85)
            self.border:SetColor(C.edge2, 0.80)
            self.fs:SetTextColor(C.white[1], C.white[2], C.white[3], 1)
        else
            UI.SetColor(self.bg, C.stone2, 0)
            self.border:SetColor(C.edge, 0)
            self.fs:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
        end
    end
    shareBtn:Paint(false)

    shareBtn:SetScript("OnClick", function(self, btn)
        if self._disabled then return end
        local shift = type(IsShiftKeyDown) == "function" and IsShiftKeyDown()
        local chan = shift and "guild" or nil
        local kind = (btn == "RightButton") and "run" or "session"
        if kind == "session" and not ns.Tracker.FormatShareText("session") then
            kind = "run"
        end
        ns.Tracker.ShareSummary(chan, kind)
    end)
    shareBtn:SetScript("OnEnter", function(self)
        self._hovered = true
        self:Paint(true)
        local tip = _G.GameTooltip
        if not tip then return end
        local chan = ns.Tracker.ResolveShareChannel(nil)
        local chanTxt = ns.Tracker.ShareChannelLabel(chan)
        local sessTxt = ns.Tracker.FormatShareText("session")
        local runTxt = ns.Tracker.FormatShareText("run")
        tip:SetOwner(self, UI.TipAnchor(self))
        tip:ClearLines()
        UI.TipHeader(tip, L.SHARE_TIP_TITLE, C.gold, chanTxt, chan and C.okText or C.text3)
        if sessTxt or runTxt then
            tip:AddLine(sessTxt or runTxt, C.text[1], C.text[2], C.text[3], true)
            UI.TipSpacer(tip)
            if sessTxt then
                UI.TipHint(tip, L.TIP_KEY_LCLICK, L.SHARE_ACT_SESSION)
            elseif runTxt then
                UI.TipHint(tip, L.TIP_KEY_LCLICK, L.SHARE_ACT_RUN)
            end
            UI.TipHint(tip, L.TIP_KEY_SHIFT, L.SHARE_ACT_GUILD)
            if sessTxt and runTxt then
                UI.TipHint(tip, L.TIP_KEY_RCLICK, L.SHARE_ACT_RUN)
            end
        else
            tip:AddLine(L.SHARE_TIP_EMPTY, C.text3[1], C.text3[2], C.text3[3], true)
        end
        tip:Show()
    end)
    shareBtn:SetScript("OnLeave", function(self)
        self._hovered = false
        self:Paint(false)
        hideTip()
    end)
    shareBtn:SetScript("OnHide", function(self)
        self._hovered = false
        self:Paint(false)
        hideTip()
    end)
    frame.shareBtn = shareBtn

    -- 4 clean text-only tabs (Session / Stats / Prices / HUD)
    tabButtons = {}
    local tabDefs = {
        { id = "session", label = L.TAB_SESSION },
        { id = "stats",   label = L.TAB_STATS },
        { id = "prices",  label = L.TAB_PRICES },
        { id = "hud",     label = L.TAB_HUD },
    }
    local tabX = 138
    for i = 1, #tabDefs do
        local def = tabDefs[i]
        local b = CreateFrame("Button", nil, top)
        b.fs = UI.Text(b, 13, C.text2, "strong")
        b.fs:SetPoint("CENTER", 0, 1)
        b.fs:SetText(def.label)
        local tw = b.fs.GetStringWidth and b.fs:GetStringWidth() or 0
        if not ns.PlainNum(tw) or tw <= 0 then tw = #tostring(def.label) * 7 end
        local bw = math.max(64, math.ceil(tw) + 28)
        b:SetSize(bw, 52)
        b:SetPoint("LEFT", tabX, 0)
        tabX = tabX + bw + 2

        b.hover = b:CreateTexture(nil, "BACKGROUND", nil, 1)
        b.hover:SetPoint("TOPLEFT", 2, -5)
        b.hover:SetPoint("BOTTOMRIGHT", -2, 2)
        UI.SetColor(b.hover, C.stone2, 0)

        b.line = b:CreateTexture(nil, "ARTWORK")
        b.line:SetPoint("BOTTOMLEFT", 8, 0)
        b.line:SetPoint("BOTTOMRIGHT", -8, 0)
        b.line:SetHeight(2)
        UI.SetColor(b.line, C.ember, 1)
        b.line:Hide()

        b:SetScript("OnClick", function() Window.SelectTab(def.id) end)
        b:SetScript("OnEnter", function(self)
            if not self._active then
                UI.SetColor(self.hover, C.stone2, 0.65)
                self.fs:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
            end
        end)
        b:SetScript("OnLeave", function(self)
            UI.SetColor(self.hover, C.stone2, 0)
            if not self._active then
                self.fs:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
            end
        end)
        tabButtons[def.id] = b
    end

    -- Content container
    body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", 0, -53)
    body:SetPoint("BOTTOMRIGHT", 0, 29)

    pages = {}

    -- Footer: version, command, tour
    local foot = CreateFrame("Frame", nil, frame)
    foot:SetPoint("BOTTOMLEFT", 1, 1)
    foot:SetPoint("BOTTOMRIGHT", -1, 1)
    foot:SetHeight(28)
    local footDiv = foot:CreateTexture(nil, "ARTWORK")
    footDiv:SetPoint("TOPLEFT", 0, 0)
    footDiv:SetPoint("TOPRIGHT", 0, 0)
    footDiv:SetHeight(1)
    UI.SetColor(footDiv, C.edge, 0.80)

    local footTxt = UI.Text(foot, 12, C.text3, "body")
    footTxt:SetPoint("LEFT", PAD - 1, 0)
    footTxt:SetText(ns.VERSION .. " · /hf")

    local tourBtn = CreateFrame("Button", nil, foot)
    tourBtn:SetSize(64, 22)
    tourBtn:SetPoint("RIGHT", -10, 0)
    tourBtn.bg = tourBtn:CreateTexture(nil, "BACKGROUND")
    tourBtn.bg:SetAllPoints(tourBtn)
    UI.SetColor(tourBtn.bg, C.stone2, 0)
    tourBtn.fs = UI.Text(tourBtn, 12, C.text3, "strong")
    tourBtn.fs:SetPoint("CENTER", 0, 0)
    tourBtn.fs:SetText(L.BTN_TOUR)
    tourBtn:SetScript("OnEnter", function(self)
        UI.SetColor(self.bg, C.stone2, 0.78)
        self.fs:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
    end)
    tourBtn:SetScript("OnLeave", function(self)
        UI.SetColor(self.bg, C.stone2, 0)
        self.fs:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
    end)
    tourBtn:SetScript("OnClick", function()
        if ns.Tour and ns.Tour.Show then ns.Tour.Show() end
    end)
    frame.tourBtn = tourBtn

    built = true
end

function Window.Show(tab)
    if ns.ItemRules and ns.ItemRules.HidePopover then ns.ItemRules.HidePopover() end
    if not built then build() end
    if not frame then return end
    frame:Show()
    Window.SelectTab(pageBuilders[tab] and tab or activeTab)
end

function Window.ShowItemRules()
    Window.Show("prices")
    if pages and pages.prices and pages.prices.SetView then
        pages.prices.SetView("rules")
    end
end

function Window.RequestNew()
    Window.Show("session")
    if pages and pages.session then pages.session:RequestNew() end
end

function Window.Toggle(tab)
    if not built then build() end
    if not frame then return end
    if frame:IsShown() and (not tab or tab == activeTab) then
        frame:Hide()
    else
        Window.Show(tab)
    end
end

function Window.SetRunsView(mode)
    if not built or not pages or not pages.session or not pages.session.SetRunsView then return end
    pages.session.SetRunsView(mode)
end

function Window.Refresh(clockOnly, now, knownInside)
    if not built or not frame or not frame:IsShown() then return end
    local t = now or ns.Now()
    refreshStatusPill(clockOnly, t)
    if clockOnly and activeTab ~= "session" and activeTab ~= "stats" then return end
    if pages[activeTab] then pages[activeTab]:Refresh(clockOnly, t, knownInside) end
end

local function refreshIfTabs(t1, t2, pillOnlyOther)
    if not built or not frame or not frame:IsShown() then return end
    if activeTab == t1 or (t2 and activeTab == t2) then
        Window.Refresh()
    elseif pillOnlyOther then
        refreshStatusPill(false, ns.Now())
    end
end

ns.On("LOGIN_UI", function()
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function() refreshIfTabs("session") end)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function() refreshIfTabs("session") end)
end)

ns.On("TRACKER_UPDATED", function() refreshIfTabs("session", "stats", true) end)
ns.On("LOCKOUTS_CHANGED", function() refreshIfTabs("session") end)
ns.On("FONTS_CHANGED", function() Window.Refresh() end)
ns.On("DISENCHANT_UPDATED", function() refreshIfTabs("session") end)
ns.On("PRICES_UPDATED", function()
    if not built or not frame or not frame:IsShown() then return end
    if activeTab == "hud" then
        refreshStatusPill(false, ns.Now())
    else
        Window.Refresh()
    end
end)
ns.On("HUD_CHANGED", function() refreshIfTabs("hud", "session", true) end)
