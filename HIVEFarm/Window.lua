-- Window.lua: Slim, calm 4-tab HIVE Farm window (Session / Stats / Prices / HUD).
-- Fixed 620x444 size, zero bloated sub-menus, every control applies live without /reload.
local _, ns = ...

local Window = {}
ns.Window = Window

local UI = ns.UI
local C = UI.COLOR
local CAP = ns.FOREVER_CAP or 5

local frame, pages, tabButtons, winDeBtn
local activeTab = "session"
local built = false

local SOURCE_NAMES = {
    tsm = "SRC_TSM",
    auctionator = "SRC_AUCTIONATOR",
    auctioneer = "SRC_AUCTIONEER",
    aux = "SRC_AUX",
    vendor = "SRC_VENDOR",
}

local function buildSessionTab(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    -- 4 KPI cards across top
    p.kpis = {}
    local kpiTitles = { L.KPI_GPH, L.KPI_TOTAL, L.KPI_NET, L.KPI_TIME }
    local cardW = 140
    for i = 1, 4 do
        local box = CreateFrame("Frame", nil, p)
        box:SetSize(cardW, 56)
        box:SetPoint("TOPLEFT", 16 + (i - 1) * (cardW + 9), -14)
        UI.Slab(box, C.stone, 1, C.edge)
        box.lbl = UI.Text(box, 12, C.text3, "caps")
        box.lbl:SetPoint("TOPLEFT", 10, -8)
        box.lbl:SetText(ns.Upper(kpiTitles[i]))
        box.val = UI.Text(box, 18, i == 1 and C.gold or (i == 3 and C.ok or C.text), "num")
        box.val:SetPoint("TOPLEFT", 10, -26)
        p.kpis[i] = box
    end

    -- Left: Looted Items list
    local lootBox = CreateFrame("Frame", nil, p)
    lootBox:SetSize(336, 268)
    lootBox:SetPoint("TOPLEFT", 16, -82)
    UI.Slab(lootBox, C.stone, 1, C.edge)

    local lootHead = UI.Text(lootBox, 12, C.text2, "caps")
    lootHead:SetPoint("TOPLEFT", 12, -10)
    lootHead:SetText(ns.Upper(L.SEC_LOOT))

    p.newBtn = UI.Button(lootBox, 58, 22, L.BTN_NEW_SHORT, "ghost", function()
        ns.Tracker.ResetSession(false)
        ns.Print(L.MSG_SESSION_RESET)
    end)
    p.newBtn:SetPoint("TOPRIGHT", -10, -7)

    p.playBtn = UI.Button(lootBox, 62, 22, L.BTN_START, "stone", function()
        ns.Tracker.TogglePause()
    end)
    p.playBtn:SetPoint("RIGHT", p.newBtn, "LEFT", -5, 0)

    -- Non-secure slot for UIParent-parented 1-click Disenchant overlay (zero combat taint)
    p.deSlot = CreateFrame("Frame", nil, lootBox)
    p.deSlot:SetSize(68, 22)
    p.deSlot:SetPoint("RIGHT", p.playBtn, "LEFT", -5, 0)
    p.deSlot:Hide()

    p.lootEmpty = UI.Text(lootBox, 12, C.text3)
    p.lootEmpty:SetPoint("CENTER", 0, -6)
    p.lootEmpty:SetText(L.NO_LOOT_YET)

    p.lootRows = {}
    for i = 1, 9 do
        local r = CreateFrame("Button", nil, lootBox)
        r:SetSize(312, 22)
        r:SetPoint("TOPLEFT", 12, -38 - (i - 1) * 24)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.hl = r:CreateTexture(nil, "BACKGROUND")
        r.hl:SetAllPoints(r)
        UI.SetColor(r.hl, C.stone2, 0)

        r.icon = UI.Unsnap(r:CreateTexture(nil, "ARTWORK"))
        r.icon:SetSize(18, 18)
        r.icon:SetPoint("LEFT", 0, 0)

        r.name = UI.Text(r, 12, C.text)
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 7, 0)
        r.name:SetWidth(175)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)

        r.src = UI.Text(r, 12, C.text3, "caps")
        r.src:SetPoint("RIGHT", -72, 0)

        r.val = UI.Text(r, 13, C.goldCoin, "num")
        r.val:SetPoint("RIGHT", 0, 0)

        r:SetScript("OnEnter", function(self)
            UI.SetColor(self.hl, C.stone2, 0.9)
            if _G.GameTooltip and self._entry then
                _G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                if self._entry.link and _G.GameTooltip.SetHyperlink then
                    pcall(_G.GameTooltip.SetHyperlink, _G.GameTooltip, self._entry.link)
                else
                    _G.GameTooltip:SetText(self._entry.name or "Item")
                end
                local cand = ns.Disenchant.GetCandidate(self._entry.key)
                if cand then
                    _G.GameTooltip:AddLine(" ")
                    _G.GameTooltip:AddLine(L.DE_TIP_ROW:format(
                        ns.FormatGold(cand.gain, true),
                        ns.FormatGold(cand.deValue, true),
                        ns.FormatGold(cand.altValue, true)
                    ), 0.80, 0.58, 1.0, true)
                end
                _G.GameTooltip:AddLine(" ")
                _G.GameTooltip:AddLine(L.TIP_REMOVE_ITEM, C.text3[1], C.text3[2], C.text3[3], true)
                _G.GameTooltip:Show()
            end
        end)
        r:SetScript("OnLeave", function(self)
            UI.SetColor(self.hl, C.stone2, 0)
            if _G.GameTooltip then _G.GameTooltip:Hide() end
        end)
        r:SetScript("OnClick", function(self, btn)
            if not self._entry then return end
            if btn == "RightButton" then
                ns.Tracker.RemoveItem(self._entry.key)
            else
                ns.Tracker.ForceVendorItem(self._entry.key)
            end
        end)
        p.lootRows[i] = r
    end

    -- Right Top: 5/h Lockouts + 1-Click Reset
    local lockBox = CreateFrame("Frame", nil, p)
    lockBox:SetSize(242, 160)
    lockBox:SetPoint("TOPRIGHT", -16, -82)
    UI.Slab(lockBox, C.stone, 1, C.edge)

    p.lockHead = UI.Text(lockBox, 12, C.text2, "caps")
    p.lockHead:SetPoint("TOPLEFT", 10, -9)

    p.slotRows = {}
    for i = 1, CAP do
        local r = CreateFrame("Frame", nil, lockBox)
        r:SetSize(222, 18)
        r:SetPoint("TOPLEFT", 10, -28 - (i - 1) * 20)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(r)
        UI.SetColor(r.bg, C.night, 0.9)
        r.bar = r:CreateTexture(nil, "ARTWORK")
        r.bar:SetSize(2, 18)
        r.bar:SetPoint("LEFT", 0, 0)
        r.name = UI.Text(r, 12, C.text, "body")
        r.name:SetPoint("LEFT", 7, 0)
        r.name:SetWidth(152)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)
        r.timer = UI.Text(r, 12, C.text2, "num")
        r.timer:SetPoint("RIGHT", -5, 0)
        p.slotRows[i] = r
    end

    p.resetBtn = UI.ActionButton(lockBox, 222, 24, "reset", L.RESET_BTN, "stone", function()
        ns.Lockouts.TriggerReset(false)
    end)
    p.resetBtn:SetPoint("BOTTOMLEFT", 10, 7)
    p.resetBtn:SetPalette({ 0.20, 0.10, 0.13 }, C.emberSol, C.emberSol, C.emberRim, C.text)
    p.resetBtn:HookScript("OnEnter", function(self) ns.Lockouts.ResetTooltip(self) end)
    p.resetBtn:HookScript("OnLeave", function() if _G.GameTooltip then _G.GameTooltip:Hide() end end)

    -- Right Bottom: Instance Best Run Times (PB)
    local pbBox = CreateFrame("Frame", nil, p)
    pbBox:SetSize(242, 98)
    pbBox:SetPoint("TOPRIGHT", -16, -252)
    UI.Slab(pbBox, C.stone, 1, C.edge)

    local pbHead = UI.Text(pbBox, 12, C.text2, "caps")
    pbHead:SetPoint("TOPLEFT", 10, -9)
    pbHead:SetText(ns.Upper(L.SEC_BEST_RUNS))

    p.pbEmpty = UI.Text(pbBox, 12, C.text3, "body")
    p.pbEmpty:SetPoint("CENTER", 0, -6)
    p.pbEmpty:SetWidth(216)
    p.pbEmpty:SetText(L.NO_RUNS_YET)

    p.pbRows = {}
    for i = 1, 3 do
        local r = CreateFrame("Frame", nil, pbBox)
        r:SetSize(222, 20)
        r:SetPoint("TOPLEFT", 10, -28 - (i - 1) * 22)
        r.name = UI.Text(r, 12, C.text, "body")
        r.name:SetPoint("LEFT", 0, 0)
        r.name:SetWidth(120)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)
        r.best = UI.Text(r, 12, C.gold, "num")
        r.best:SetPoint("RIGHT", -24, 0)
        r.del = UI.IconButton(r, 18, "close", C.text3, C.emberRim, function()
            if r._key then ns.Tracker.ClearBestRun(r._key) end
        end)
        r.del:SetPoint("RIGHT", 0, 0)
        p.pbRows[i] = r
    end

    function p:Refresh()
        local now = ns.Now()
        local stats = ns.Tracker.GetStats(now)
        p.kpis[1].val:SetText(ns.FormatGold(ns.db.prices.deductRepairs and stats.netGph or stats.gph, true))
        p.kpis[2].val:SetText(ns.FormatGold(stats.gross, true))
        p.kpis[3].val:SetText(ns.FormatGold(stats.net, true))
        p.kpis[4].val:SetText(ns.FormatDuration(stats.elapsed, true))
        p.playBtn:SetLabel(stats.running and L.BTN_PAUSE or (stats.hasData and L.BTN_RESUME or L.BTN_START))
        local deQ = ns.Disenchant.GetQueue()
        local inC = type(InCombatLockdown) == "function" and InCombatLockdown()
        local showDE = frame and frame:IsShown() and activeTab == "session" and (#deQ > 0) and not inC
        p.deSlot:SetShown(showDE)
        if winDeBtn then
            if showDE then
                winDeBtn:SetLabelText(L.DE_SHORT:format(#deQ))
                ns.Disenchant.SyncSecureOverlay(winDeBtn, p.deSlot, true, "DIALOG")
            else
                ns.Disenchant.HideSecureOverlay(winDeBtn)
            end
        end

        local items = ns.Tracker.GetSortedItems()
        p.lootEmpty:SetShown(#items == 0)
        for i = 1, #p.lootRows do
            local r = p.lootRows[i]
            local it = items[i]
            r._entry = it
            if it then
                r:Show()
                r.icon:SetTexture(it.icon or 134400)
                local qty = (it.count and it.count > 1) and (" x" .. it.count) or ""
                r.name:SetText((it.name or "?") .. qty)
                local qr, qg, qb = UI.QualityColor(it.quality)
                r.name:SetTextColor(qr, qg, qb, 1)
                local cand = ns.Disenchant.GetCandidate(it.key)
                if cand then
                    r.src:SetText("DE")
                    r.src:SetTextColor(0.80, 0.58, 1.0, 1)
                else
                    r.src:SetText((it.source or "VND") .. (it.stale and "!" or ""))
                    r.src:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
                end
                r.val:SetText(ns.FormatGold(it.totalValue or 0, true))
            else
                r:Hide()
            end
        end

        local slots, lockCount = ns.Lockouts.GetSlots(now)
        p.lockHead:SetText(("%s (%d/%d)"):format(ns.Upper(L.SEC_LOCKOUTS), lockCount, CAP))
        for i = 1, CAP do
            local r = p.slotRows[i]
            local s = slots[i]
            if s then
                local left = math.max(0, ns.LOCKOUT_WINDOW - (now - s.time))
                UI.SetColor(r.bar, lockCount >= CAP and C.ember or C.gold, 1)
                r.name:SetText(s.name or "Instance")
                r.name:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
                r.timer:SetText(ns.FormatDuration(left))
            else
                UI.SetColor(r.bar, C.edge, 0.7)
                r.name:SetText(L.OPEN_SLOT)
                r.name:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
                r.timer:SetText("--:--")
            end
        end
        local canR, reason, nextIn = ns.Lockouts.CanReset(false)
        p.resetBtn:SetSoftDisabled(not canR)
        if not canR and reason == "capped" then
            p.resetBtn:SetAction("reset", L.RESET_LOCKED:format(ns.FormatDuration(nextIn or 0)))
        else
            p.resetBtn:SetAction("reset", L.RESET_BTN)
        end

        local runs = ns.Tracker.GetBestRuns()
        p.pbEmpty:SetShown(#runs == 0)
        for i = 1, #p.pbRows do
            local r = p.pbRows[i]
            local rec = runs[i]
            r._key = rec and rec.key or nil
            if rec then
                r:Show()
                r.name:SetText(rec.name or "Instance")
                r.best:SetText(ns.FormatDuration(rec.bestSec))
            else
                r:Hide()
            end
        end
    end
    return p
end

local function buildStatsTab(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local instancesOnly = false
    local confirmClearUntil = 0

    -- 4 KPI cards matching Session tab grid, with crisp 2px top color accents
    p.kpis = {}
    local kpiDefs = {
        { title = L.STATS_TOTAL,     valCol = C.gold,   barCol = C.gold },
        { title = L.STATS_CONFIRMED, valCol = C.okText, barCol = C.ok },
        { title = L.STATS_AH_EST,    valCol = C.amber,  barCol = C.amber },
        { title = L.STATS_TIME,      valCol = C.text,   barCol = C.edge2 },
    }
    local cardW = 140
    for i = 1, 4 do
        local def = kpiDefs[i]
        local box = CreateFrame("Frame", nil, p)
        box:SetSize(cardW, 56)
        box:SetPoint("TOPLEFT", 16 + (i - 1) * (cardW + 9), -14)
        UI.Slab(box, C.stone, 1, C.edge)
        local topBar = box:CreateTexture(nil, "ARTWORK")
        topBar:SetPoint("TOPLEFT", 1, -1)
        topBar:SetPoint("TOPRIGHT", -1, -1)
        topBar:SetHeight(2)
        UI.SetColor(topBar, def.barCol, 0.9)
        box.lbl = UI.Text(box, 12, C.text3, "caps")
        box.lbl:SetPoint("TOPLEFT", 10, -7)
        box.lbl:SetText(ns.Upper(def.title))
        box.val = UI.Text(box, i == 4 and 15 or 17, def.valCol, "num")
        box.val:SetPoint("TOPLEFT", 10, i == 4 and -22 or -26)
        if i == 4 then
            box.sub = UI.Text(box, 12, C.goldCoin, "num")
            box.sub:SetPoint("BOTTOMLEFT", 10, 5)
        end
        p.kpis[i] = box
    end

    -- Breakdown card by Instance & Zone (588x268)
    local zBox = CreateFrame("Frame", nil, p)
    zBox:SetSize(588, 268)
    zBox:SetPoint("TOPLEFT", 16, -82)
    UI.Slab(zBox, C.stone, 1, C.edge)
    UI.AddSheen(zBox, 24)

    local head = UI.Text(zBox, 12, C.text2, "caps")
    head:SetPoint("TOPLEFT", 12, -11)
    head:SetText(ns.Upper(L.STATS_BY_ZONE))

    p.clearBtn = UI.ActionButton(zBox, 82, 22, "clear", L.STATS_RESET, "stone", function()
        local now = ns.Now()
        if now >= confirmClearUntil then
            confirmClearUntil = now + 4
            p:Refresh()
            return
        end
        confirmClearUntil = 0
        ns.Tracker.ResetLifetime()
        ns.Print(L.MSG_STATS_CLEARED)
    end)
    p.clearBtn:SetPoint("TOPRIGHT", -10, -7)

    p.filterSeg = UI.Segmented(zBox, 152, 22, {
        { value = false, label = L.STATS_ALL },
        { value = true,  label = L.STATS_INST_ONLY },
    }, function() return instancesOnly end, function(v)
        instancesOnly = v
        p:Refresh()
    end)
    p.filterSeg:SetPoint("RIGHT", p.clearBtn, "LEFT", -8, 0)

    local div = zBox:CreateTexture(nil, "ARTWORK")
    div:SetPoint("TOPLEFT", 10, -35)
    div:SetPoint("TOPRIGHT", -10, -35)
    div:SetHeight(1)
    UI.SetColor(div, C.edge, 0.85)

    p.empty = UI.Text(zBox, 13, C.text3, "body")
    p.empty:SetPoint("CENTER", 0, -4)
    p.empty:SetText(L.STATS_EMPTY)

    local BAR_W = 148
    p.rows = {}
    for i = 1, 6 do
        local r = CreateFrame("Button", nil, zBox)
        r:SetSize(566, 30)
        r:SetPoint("TOPLEFT", 11, -42 - (i - 1) * 32)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(r)
        UI.SetColor(r.bg, C.night, (i % 2 == 1) and 0.65 or 0.38)
        r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        r.hl:SetAllPoints(r)
        UI.SetColor(r.hl, C.stone3, 0)

        -- Framed crisp vector icon badge (Dungeon portal vs Open-World globe)
        r.badge = CreateFrame("Frame", nil, r)
        r.badge:SetSize(22, 22)
        r.badge:SetPoint("LEFT", 6, 0)
        r.badgeBg = r.badge:CreateTexture(nil, "BACKGROUND")
        r.badgeBg:SetAllPoints(r.badge)
        UI.SetColor(r.badgeBg, C.void, 0.95)
        r.badgeBorder = UI.Border(r.badge, C.edge2, 0.9)
        r.ico = UI.Unsnap(r.badge:CreateTexture(nil, "ARTWORK"))
        r.ico:SetSize(14, 14)
        r.ico:SetPoint("CENTER", 0, 0)

        r.name = UI.Text(r, 13, C.text, "strong")
        r.name:SetPoint("LEFT", r.badge, "RIGHT", 9, 0)
        r.name:SetWidth(164)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)

        r.meta = UI.Text(r, 12, C.text3, "caps")
        r.meta:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
        r.meta:SetWidth(64)
        r.meta:SetJustifyH("LEFT")

        -- Two-tone stacked bar: Emerald (Safe gold) + Gold (AH/DE estimate*)
        r.bar = CreateFrame("Frame", nil, r)
        r.bar:SetSize(BAR_W, 8)
        r.bar:SetPoint("LEFT", r.meta, "RIGHT", 8, 0)
        local barBg = r.bar:CreateTexture(nil, "BACKGROUND")
        barBg:SetAllPoints(r.bar)
        UI.SetColor(barBg, C.void, 0.95)
        UI.Border(r.bar, C.edge, 0.9)
        r.fillSafe = r.bar:CreateTexture(nil, "ARTWORK")
        r.fillSafe:SetPoint("TOPLEFT", 1, -1)
        r.fillSafe:SetHeight(6)
        UI.SetColor(r.fillSafe, C.ok, 0.95)
        r.fillAH = r.bar:CreateTexture(nil, "ARTWORK")
        r.fillAH:SetHeight(6)
        UI.SetColor(r.fillAH, C.gold, 0.95)

        r.pct = UI.Text(r, 12, C.text3, "num")
        r.pct:SetPoint("RIGHT", -96, 0)
        r.pct:SetWidth(38)
        r.pct:SetJustifyH("RIGHT")

        r.val = UI.Text(r, 13, C.gold, "num")
        r.val:SetPoint("RIGHT", -8, 0)
        r.val:SetWidth(84)
        r.val:SetJustifyH("RIGHT")

        r:SetScript("OnEnter", function(self)
            UI.SetColor(self.hl, C.stone3, 0.7)
            local z = self._zone
            if _G.GameTooltip and z then
                _G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                _G.GameTooltip:ClearLines()
                local tag = z.isInstance and L.STATS_TAG_INST or L.STATS_TAG_WORLD
                _G.GameTooltip:AddLine(("%s (%s)"):format(z.name, tag), C.gold[1], C.gold[2], C.gold[3])
                _G.GameTooltip:AddLine(L.STATS_TIP_RAW:format(
                    ns.FormatGold(z.rawCopper, true),
                    ns.FormatGold(z.vendorCopper, true)
                ), C.okText[1], C.okText[2], C.okText[3])
                if (z.ahEstCopper or 0) > 0 then
                    _G.GameTooltip:AddLine(L.STATS_TIP_AH:format(
                        ns.FormatGold(z.ahEstCopper, true)
                    ), C.amber[1], C.amber[2], C.amber[3])
                end
                if self._sharePct then
                    _G.GameTooltip:AddLine(L.STATS_TIP_SHARE:format(self._sharePct),
                        C.text2[1], C.text2[2], C.text2[3])
                end
                if (z.runs or 0) > 0 then
                    _G.GameTooltip:AddLine(L.STATS_RUNS_FMT:format(z.runs),
                        C.text3[1], C.text3[2], C.text3[3])
                end
                _G.GameTooltip:Show()
            end
        end)
        r:SetScript("OnLeave", function(self)
            UI.SetColor(self.hl, C.stone3, 0)
            if _G.GameTooltip then _G.GameTooltip:Hide() end
        end)
        p.rows[i] = r
    end

    -- Honest legend + asterisk footnote at bottom of card
    local footDiv = zBox:CreateTexture(nil, "ARTWORK")
    footDiv:SetPoint("BOTTOMLEFT", 10, 26)
    footDiv:SetPoint("BOTTOMRIGHT", -10, 26)
    footDiv:SetHeight(1)
    UI.SetColor(footDiv, C.edge, 0.7)

    local dotSafe = zBox:CreateTexture(nil, "ARTWORK")
    dotSafe:SetSize(7, 7)
    dotSafe:SetPoint("BOTTOMLEFT", 12, 10)
    UI.SetColor(dotSafe, C.ok, 1)

    local dotAH = zBox:CreateTexture(nil, "ARTWORK")
    dotAH:SetSize(7, 7)
    dotAH:SetPoint("LEFT", dotSafe, "RIGHT", 6, 0)
    UI.SetColor(dotAH, C.gold, 1)

    local footnote = UI.Text(zBox, 12, C.text3, "body")
    footnote:SetPoint("LEFT", dotAH, "RIGHT", 8, 0)
    footnote:SetText(L.STATS_FOOTNOTE)

    function p:Refresh()
        local now = ns.Now()
        if confirmClearUntil > 0 and now >= confirmClearUntil then
            confirmClearUntil = 0
        end
        if now < confirmClearUntil then
            p.clearBtn:SetAction("clear", L.STATS_RESET_CONFIRM)
            p.clearBtn:SetPalette(C.emberSol, C.ember, C.emberRim, C.emberRim, C.white)
        else
            p.clearBtn:SetAction("clear", L.STATS_RESET)
            p.clearBtn:SetPalette(C.stone2, C.stone3, C.edge2, C.text3, C.text2)
        end

        local st = ns.Tracker.GetLifetimeStats(now, instancesOnly)
        local star = st.hasAH and "*" or ""
        p.kpis[1].val:SetText(ns.FormatGold(st.total, true) .. star)
        p.kpis[2].val:SetText(ns.FormatGold(st.confirmed, true))
        p.kpis[3].val:SetText(ns.FormatGold(st.ahEstCopper, true) .. (st.ahEstCopper > 0 and "*" or ""))
        p.kpis[4].val:SetText(ns.FormatDuration(st.elapsed, true))
        if p.kpis[4].sub then
            p.kpis[4].sub:SetText(st.avgGph > 0 and L.STATS_AVG_GPH:format(ns.FormatGold(st.avgGph, true)) or "")
        end

        local zones = st.zones or {}
        p.empty:SetShown(#zones == 0)
        local maxZone = (zones[1] and zones[1].total > 0) and zones[1].total or 1
        local sumZone = 0
        for i = 1, #zones do sumZone = sumZone + (zones[i].total or 0) end
        local innerW = BAR_W - 2

        for i = 1, #p.rows do
            local r = p.rows[i]
            local z = zones[i]
            r._zone = z
            if z then
                r:Show()
                if z.isInstance then
                    r.ico:SetTexture(ns.Media.Icon("dungeon"))
                    r.ico:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
                    r.badgeBorder:SetColor(C.itemEdge, 0.95)
                else
                    r.ico:SetTexture(ns.Media.Icon("world"))
                    r.ico:SetVertexColor(C.sky[1], C.sky[2], C.sky[3], 0.9)
                    r.badgeBorder:SetColor(C.edge2, 0.9)
                end
                r.name:SetText(z.name or "?")
                if (z.runs or 0) > 0 then
                    r.meta:SetText(L.STATS_RUNS_FMT:format(z.runs))
                else
                    r.meta:SetText(z.isInstance and L.STATS_TAG_INST or L.STATS_TAG_WORLD)
                end

                local safeW = math.floor(innerW * (z.confirmed / maxZone) + 0.5)
                local ahW = math.floor(innerW * (z.ahEstCopper / maxZone) + 0.5)
                if safeW + ahW > innerW then ahW = math.max(0, innerW - safeW) end
                if safeW > 0 then
                    r.fillSafe:Show()
                    r.fillSafe:SetWidth(safeW)
                else
                    r.fillSafe:Hide()
                end
                if ahW > 0 then
                    r.fillAH:Show()
                    r.fillAH:ClearAllPoints()
                    r.fillAH:SetPoint("TOPLEFT", r.bar, "TOPLEFT", 1 + safeW, -1)
                    r.fillAH:SetWidth(ahW)
                else
                    r.fillAH:Hide()
                end

                local share = (sumZone > 0) and math.floor(z.total * 100 / sumZone + 0.5) or 0
                r._sharePct = share
                r.pct:SetText(share > 0 and (share .. "%") or "")
                r.val:SetText(ns.FormatGold(z.total, true) .. ((z.ahEstCopper or 0) > 0 and "*" or ""))
            else
                r:Hide()
            end
        end
        p.filterSeg:Sync()
    end
    return p
end

local function buildPricesTab(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    -- Left column: Price source priority order
    local head = UI.Text(p, 12, C.text3, "caps")
    head:SetPoint("TOPLEFT", 18, -16)
    head:SetText(ns.Upper(L.SEC_PRICE_ORDER))

    local hint = UI.Text(p, 12, C.text2, "body")
    hint:SetPoint("TOPLEFT", 18, -32)
    hint:SetWidth(274)
    hint:SetJustifyH("LEFT")
    hint:SetText(L.PRICE_HINT)

    p.srcRows = {}
    for i = 1, 5 do
        local r = CreateFrame("Frame", nil, p)
        r:SetSize(276, 40)
        r:SetPoint("TOPLEFT", 18, -68 - (i - 1) * 46)
        UI.Slab(r, C.stone, 1, C.edge)

        r.rank = UI.Text(r, 12, C.text3, "num")
        r.rank:SetPoint("LEFT", 10, 0)
        r.dot = r:CreateTexture(nil, "ARTWORK")
        r.dot:SetSize(7, 7)
        r.dot:SetPoint("LEFT", 26, 0)
        r.name = UI.Text(r, 13, C.text, "strong")
        r.name:SetPoint("TOPLEFT", 40, -5)
        r.status = UI.Text(r, 12, C.text3, "body")
        r.status:SetPoint("TOPLEFT", 40, -21)

        r.downBtn = UI.Button(r, 20, 20, "v", "ghost", function()
            ns.Prices.MovePriority(i, 1)
            p:Refresh()
        end)
        r.downBtn:SetPoint("RIGHT", -8, 0)

        r.upBtn = UI.Button(r, 20, 20, "^", "ghost", function()
            ns.Prices.MovePriority(i, -1)
            p:Refresh()
        end)
        r.upBtn:SetPoint("RIGHT", r.downBtn, "LEFT", -4, 0)

        r.onBtn = UI.Button(r, 34, 20, "ON", "ghost", function()
            if r._key and r._key ~= "vendor" then
                ns.Prices.SetEnabled(r._key, ns.db.prices.enabled[r._key] == false)
                p:Refresh()
            end
        end)
        r.onBtn:SetPoint("RIGHT", r.upBtn, "LEFT", -6, 0)

        p.srcRows[i] = r
    end

    -- Right column: Clean price rules
    local rx = 314
    local rw = 286

    local tsmLbl = UI.Text(p, 12, C.text3, "caps")
    tsmLbl:SetPoint("TOPLEFT", rx, -16)
    tsmLbl:SetText(ns.Upper(L.OPT_TSM_SOURCE))

    p.tsmSeg = UI.Segmented(p, rw, 26, {
        { value = "DBMinBuyout", label = "MinBuyout" },
        { value = "DBMarket", label = "DBMarket" },
        { value = "DBRegionSaleAvg", label = "RegionSale" },
    }, function() return ns.db.prices.tsmSource end, function(v)
        ns.db.prices.tsmSource = v
        ns.Prices.InvalidateCache()
        ns.Emit("PRICES_UPDATED")
    end)
    p.tsmSeg:SetPoint("TOPLEFT", rx, -34)

    p.tAH = UI.Toggle(p, rw, L.OPT_AH_CUT, L.OPT_AH_CUT_SUB,
        function() return ns.db.prices.deductAHCut end,
        function(v)
            ns.db.prices.deductAHCut = v
            ns.Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end)
    p.tAH:SetPoint("TOPLEFT", rx, -74)

    p.tRep = UI.Toggle(p, rw, L.OPT_REPAIRS, L.OPT_REPAIRS_SUB,
        function() return ns.db.prices.deductRepairs end,
        function(v)
            ns.db.prices.deductRepairs = v
            ns.Emit("TRACKER_UPDATED")
        end)
    p.tRep:SetPoint("TOPLEFT", rx, -122)

    p.tBoP = UI.Toggle(p, rw, L.OPT_BOP_DE, L.OPT_BOP_DE_SUB,
        function() return ns.db.prices.bopUseDisenchant end,
        function(v)
            ns.db.prices.bopUseDisenchant = v
            ns.Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end)
    p.tBoP:SetPoint("TOPLEFT", rx, -170)

    local qLbl = UI.Text(p, 12, C.text3, "caps")
    qLbl:SetPoint("TOPLEFT", rx, -224)
    qLbl:SetText(ns.Upper(L.OPT_MIN_QUALITY))

    p.qSeg = UI.Segmented(p, rw, 26, {
        { value = 0, label = L.QUALITY_0 },
        { value = 1, label = L.QUALITY_1 },
        { value = 2, label = L.QUALITY_2 },
        { value = 3, label = L.QUALITY_3 },
    }, function() return ns.db.prices.minQuality end, function(v)
        ns.db.prices.minQuality = v
    end)
    p.qSeg:SetPoint("TOPLEFT", rx, -242)

    function p:Refresh()
        local prio = ns.db.prices.priority
        for i = 1, 5 do
            local r = p.srcRows[i]
            local key = prio[i]
            r._key = key
            local avail = ns.Prices.IsAvailable(key)
            local on = (key == "vendor") or (ns.db.prices.enabled[key] ~= false)
            r.rank:SetText(tostring(i))
            r.name:SetText(L[SOURCE_NAMES[key]] or key)
            if key == "vendor" then
                UI.SetColor(r.dot, C.gold, 1)
                r.status:SetText(L.STATUS_FALLBACK)
                r.onBtn:Hide()
            else
                UI.SetColor(r.dot, avail and C.ok or C.edge2, 1)
                r.status:SetText(avail and L.STATUS_READY or L.STATUS_MISSING)
                r.onBtn:Show()
                r.onBtn:SetLabel(on and "ON" or "OFF")
                r.onBtn:SetSoftDisabled(not on)
            end
            r:SetAlpha(on and 1 or 0.55)
        end
        p.tsmSeg:Sync()
        p.tAH:Sync()
        p.tRep:Sync()
        p.tBoP:Sync()
        p.qSeg:Sync()
    end
    return p
end

local function buildHudTab(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local function changed() ns.Emit("HUD_CHANGED") end

    -- Left column: Mode, Scale, Opacity, Behavior
    local lx, lw = 18, 276
    local mLbl = UI.Text(p, 12, C.text3, "caps")
    mLbl:SetPoint("TOPLEFT", lx, -16)
    mLbl:SetText(ns.Upper(L.SEC_HUD_MODE))

    p.modeSeg = UI.Segmented(p, lw, 28, {
        { value = "compact", label = L.MODE_COMPACT },
        { value = "micro", label = L.MODE_MICRO },
    }, function() return ns.db.hud.mode end, function(v)
        ns.HUD.SetMode(v)
    end)
    p.modeSeg:SetPoint("TOPLEFT", lx, -34)

    p.scaleSl = UI.Slider(p, lw, L.OPT_SCALE, 0.70, 1.50, 0.05,
        function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end,
        function() return ns.db.hud.scale end,
        function(v) ns.db.hud.scale = v; changed() end)
    p.scaleSl:SetPoint("TOPLEFT", lx, -76)

    p.alphaSl = UI.Slider(p, lw, L.OPT_OPACITY, 0.0, 1.0, 0.05,
        function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end,
        function() return ns.db.hud.bgAlpha end,
        function(v) ns.db.hud.bgAlpha = v; changed() end)
    p.alphaSl:SetPoint("TOPLEFT", lx, -124)

    p.tFrame = UI.Toggle(p, lw, L.OPT_FRAMELESS, nil,
        function() return ns.db.hud.frameless end,
        function(v) ns.db.hud.frameless = v; changed() end)
    p.tFrame:SetPoint("TOPLEFT", lx, -174)

    p.tLock = UI.Toggle(p, lw, L.OPT_LOCK_HUD, nil,
        function() return ns.db.hud.locked end,
        function(v) ns.db.hud.locked = v; changed() end)
    p.tLock:SetPoint("TOPLEFT", lx, -206)

    p.tClick = UI.Toggle(p, lw, L.OPT_COMBAT_CLICK, L.OPT_COMBAT_CLICK_SUB,
        function() return ns.db.hud.clickThroughCombat end,
        function(v) ns.db.hud.clickThroughCombat = v; changed() end)
    p.tClick:SetPoint("TOPLEFT", lx, -238)

    p.tMini = UI.Toggle(p, lw, L.OPT_MINIMAP, nil,
        function() return ns.db.minimap.show end,
        function(v)
            ns.db.minimap.show = v
            if ns.MinimapButton then ns.MinimapButton.Refresh() end
        end)
    p.tMini:SetPoint("TOPLEFT", lx, -288)

    -- Right column: Modular HUD Parts
    local rx, rw = 318, 282
    local pLbl = UI.Text(p, 12, C.text3, "caps")
    pLbl:SetPoint("TOPLEFT", rx, -16)
    pLbl:SetText(ns.Upper(L.SEC_HUD_PARTS))

    local parts = {
        { key = "showSessionTotal", label = L.PART_TOTAL },
        { key = "showSplit",        label = L.PART_SPLIT },
        { key = "showRunTimer",     label = L.PART_RUN },
        { key = "showResetBtn",     label = L.PART_RESET },
        { key = "showDisenchant",   label = L.PART_DE },
        { key = "showLootTicker",   label = L.PART_LOOT },
    }
    p.partToggles = {}
    for i = 1, #parts do
        local def = parts[i]
        local t = UI.Toggle(p, rw, def.label, nil,
            function() return ns.db.hud[def.key] end,
            function(v) ns.db.hud[def.key] = v; changed() end)
        t:SetPoint("TOPLEFT", rx, -36 - (i - 1) * 28)
        p.partToggles[i] = t
    end

    local lLbl = UI.Text(p, 12, C.text2, "strong")
    lLbl:SetPoint("TOPLEFT", rx, -210)
    lLbl:SetText(L.PART_LOCKOUTS)

    p.lockSeg = UI.Segmented(p, rw, 24, {
        { value = "auto",   label = L.LOCK_AUTO },
        { value = "always", label = L.LOCK_ALWAYS },
        { value = "off",    label = L.LOCK_OFF },
    }, function() return ns.db.hud.lockoutDisplay end, function(v)
        ns.db.hud.lockoutDisplay = v
        changed()
    end)
    p.lockSeg:SetPoint("TOPLEFT", rx, -228)

    p.tDrop = UI.Toggle(p, rw, L.PART_DROP_ALERT, nil,
        function() return ns.db.hud.dropAlert end,
        function(v) ns.db.hud.dropAlert = v; changed() end)
    p.tDrop:SetPoint("TOPLEFT", rx, -264)

    p.dropSeg = UI.Segmented(p, rw, 24, {
        { value = 10,  label = "10g" },
        { value = 20,  label = "20g" },
        { value = 50,  label = "50g" },
        { value = 100, label = "100g" },
    }, function() return ns.db.hud.dropAlertGold end, function(v)
        ns.db.hud.dropAlertGold = v
        changed()
    end)
    p.dropSeg:SetPoint("TOPLEFT", rx, -292)

    function p:Refresh()
        p.modeSeg:Sync()
        p.scaleSl:Sync()
        p.alphaSl:Sync()
        p.tFrame:Sync()
        p.tLock:Sync()
        p.tClick:Sync()
        p.tMini:Sync()
        p.lockSeg:Sync()
        p.tDrop:Sync()
        p.dropSeg:Sync()
        for i = 1, #p.partToggles do p.partToggles[i]:Sync() end
    end
    return p
end

function Window.SelectTab(id)
    if not built or not pages[id] then return end
    activeTab = id
    if id ~= "session" and winDeBtn then
        ns.Disenchant.HideSecureOverlay(winDeBtn)
    end
    for k, page in pairs(pages) do
        local on = (k == id)
        page:SetShown(on)
        local btn = tabButtons[k]
        if btn then
            btn.line:SetShown(on)
            if on then
                btn.fs:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
            else
                btn.fs:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
            end
        end
    end
    if pages[id].Refresh then pages[id]:Refresh() end
end

local function build()
    if built or type(CreateFrame) ~= "function" then return end
    local L = ns.L
    frame = CreateFrame("Frame", "HIVEFarmWindow", UIParent)
    frame:SetSize(620, 444)
    frame:SetPoint("CENTER", 0, 20)
    frame:SetFrameStrata("DIALOG")
    frame:Hide()
    UI.Slab(frame, C.night, 0.97, C.edge)
    UI.OuterKeyline(frame, 0.85)
    UI.MakeDraggable(frame, nil, function()
        Window.Refresh()
    end, function()
        if winDeBtn then ns.Disenchant.HideSecureOverlay(winDeBtn) end
    end)
    frame:HookScript("OnHide", function()
        if winDeBtn then ns.Disenchant.HideSecureOverlay(winDeBtn) end
    end)

    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "HIVEFarmWindow")
    end

    -- Topbar
    local top = CreateFrame("Frame", nil, frame)
    top:SetPoint("TOPLEFT", 1, -1)
    top:SetPoint("TOPRIGHT", -1, -1)
    top:SetHeight(44)
    local topBg = top:CreateTexture(nil, "BACKGROUND")
    topBg:SetAllPoints(top)
    UI.SetColor(topBg, C.void, 1)
    local topDiv = top:CreateTexture(nil, "ARTWORK")
    topDiv:SetPoint("BOTTOMLEFT", 0, 0)
    topDiv:SetPoint("BOTTOMRIGHT", 0, 0)
    topDiv:SetHeight(1)
    UI.SetColor(topDiv, C.edge, 1)

    local icon = UI.Unsnap(top:CreateTexture(nil, "ARTWORK"))
    icon:SetSize(26, 26)
    icon:SetPoint("LEFT", 12, 0)
    icon:SetTexture(ns.Media.ICON)

    local wm = UI.Unsnap(top:CreateTexture(nil, "ARTWORK"))
    wm:SetSize(math.floor(15 * ns.Media.WORDMARK_RATIO), 15)
    wm:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    wm:SetTexture(ns.Media.WORDMARK)
    wm:SetTexCoord(unpack(ns.Media.WORDMARK_COORDS))

    local sub = UI.Text(top, 12, C.text3, "caps")
    sub:SetPoint("LEFT", wm, "RIGHT", 7, 0)
    sub:SetText(L.ADDON_SUB)

    local close = UI.IconButton(top, 26, "close", C.text2, C.emberRim, function() frame:Hide() end, true)
    close:SetPoint("RIGHT", -10, 0)

    -- 4 clean tabs (Session / Stats / Prices / HUD)
    tabButtons = {}
    local tabDefs = {
        { id = "session", label = L.TAB_SESSION },
        { id = "stats",   label = L.TAB_STATS },
        { id = "prices",  label = L.TAB_PRICES },
        { id = "hud",     label = L.TAB_HUD },
    }
    for i = 1, #tabDefs do
        local def = tabDefs[i]
        local b = CreateFrame("Button", nil, top)
        b:SetSize(82, 44)
        b:SetPoint("LEFT", 186 + (i - 1) * 86, 0)
        b.fs = UI.Text(b, 13, C.text2, "strong")
        b.fs:SetPoint("CENTER", 0, 0)
        b.fs:SetText(def.label)
        b.line = b:CreateTexture(nil, "ARTWORK")
        b.line:SetPoint("BOTTOMLEFT", 4, 0)
        b.line:SetPoint("BOTTOMRIGHT", -4, 0)
        b.line:SetHeight(2)
        UI.SetColor(b.line, C.ember, 1)
        b.line:Hide()
        b:SetScript("OnClick", function() Window.SelectTab(def.id) end)
        tabButtons[def.id] = b
    end

    -- Content container
    local body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", 0, -45)
    body:SetPoint("BOTTOMRIGHT", 0, 26)

    pages = {
        session = buildSessionTab(body),
        stats   = buildStatsTab(body),
        prices  = buildPricesTab(body),
        hud     = buildHudTab(body),
    }

    -- Footer
    local foot = CreateFrame("Frame", nil, frame)
    foot:SetPoint("BOTTOMLEFT", 1, 1)
    foot:SetPoint("BOTTOMRIGHT", -1, 1)
    foot:SetHeight(25)
    local footBg = foot:CreateTexture(nil, "BACKGROUND")
    footBg:SetAllPoints(foot)
    UI.SetColor(footBg, C.void, 1)
    local footTxt = UI.Text(foot, 12, C.text3, "body")
    footTxt:SetPoint("LEFT", 14, 0)
    footTxt:SetText("HIVE Farm " .. ns.VERSION .. " · WoW Forever")

    winDeBtn = ns.Disenchant.CreateSecureButton("HIVEFarmWinDisenchantBtn", 68, 22)
    built = true
    Window.SelectTab(activeTab)
end

function Window.Show(tab)
    if not built then build() end
    if not frame then return end
    frame:Show()
    Window.SelectTab(tab or activeTab)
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

function Window.Refresh()
    if not built or not frame then return end
    if not frame:IsShown() then
        if winDeBtn then ns.Disenchant.HideSecureOverlay(winDeBtn) end
        return
    end
    if pages[activeTab] and pages[activeTab].Refresh then
        pages[activeTab]:Refresh()
    end
end

ns.On("LOGIN_UI", function()
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function() Window.Refresh() end)
end)

ns.On("TRACKER_UPDATED", function() Window.Refresh() end)
ns.On("LOCKOUTS_CHANGED", function() Window.Refresh() end)
ns.On("DISENCHANT_UPDATED", function() Window.Refresh() end)
ns.On("PRICES_UPDATED", function() Window.Refresh() end)
ns.On("HUD_CHANGED", function() Window.Refresh() end)
