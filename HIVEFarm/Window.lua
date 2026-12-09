-- Window.lua: Slim, calm 4-tab HIVE Farm window (Session / Stats / Prices / HUD).
-- Fixed 680x500 size, zero bloated sub-menus, every control applies live without /reload.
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

-- Window geometry (content area = WIN_H - 45 topbar - 26 footer)
local WIN_W, WIN_H = 680, 500
local PAD = 16
local CONTENT_W = WIN_W - PAD * 2
local KPI_GAP = 10
local KPI_W = math.floor((CONTENT_W - KPI_GAP * 3) / 4)
local LEFT_W = 364
local RIGHT_W = CONTENT_W - LEFT_W - 12
local KPI_H = 68
local ROW_Y = -(14 + KPI_H + 10) -- top of the card row under the KPIs
local LOWER_H = (WIN_H - 71) - 14 - KPI_H - 10 - PAD

local function hideTip()
    if _G.GameTooltip then _G.GameTooltip:Hide() end
end

-- KPI card: caps label, big number, 2px color accent on top (identical in Session & Stats)
local function kpiCard(parent, i, title, valCol, barCol, valSize)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(KPI_W, KPI_H)
    box:SetPoint("TOPLEFT", PAD + (i - 1) * (KPI_W + KPI_GAP), -14)
    UI.Slab(box, C.stone, 1, C.edge)
    local topBar = box:CreateTexture(nil, "ARTWORK")
    topBar:SetPoint("TOPLEFT", 1, -1)
    topBar:SetPoint("TOPRIGHT", -1, -1)
    topBar:SetHeight(2)
    UI.SetColor(topBar, barCol, 0.9)
    box.lbl = UI.Text(box, 12, C.text3, "caps")
    box.lbl:SetPoint("TOPLEFT", 12, -11)
    box.lbl:SetWidth(KPI_W - 20)
    box.lbl:SetJustifyH("LEFT")
    box.lbl:SetWordWrap(false)
    box.lbl:SetText(ns.Upper(title))
    box.val = UI.Text(box, valSize or 19, valCol, "num")
    box.val:SetPoint("TOPLEFT", 12, -30)
    return box
end

-- Section card with caps header + hairline under it; returns frame (content starts at y = -34)
local function sectionCard(parent, w, h, title)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(w, h)
    UI.Slab(box, C.stone, 1, C.edge)
    box.head = UI.Text(box, 12, C.text2, "caps")
    box.head:SetPoint("TOPLEFT", 12, -11)
    box.head:SetJustifyH("LEFT")
    box.head:SetWordWrap(false)
    if title then box.head:SetText(ns.Upper(title)) end
    local div = box:CreateTexture(nil, "ARTWORK")
    div:SetPoint("TOPLEFT", 12, -31)
    div:SetPoint("TOPRIGHT", -12, -31)
    div:SetHeight(1)
    UI.SetColor(div, C.edge, 0.85)
    return box
end

local function buildSessionTab(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)
    local confirmNewUntil = 0

    -- 4 KPI cards across top
    p.kpis = {}
    local kpiDefs = {
        { L.KPI_GPH,   C.gold,   C.gold },
        { L.KPI_TOTAL, C.text,   C.edge2 },
        { L.KPI_NET,   C.okText, C.ok },
        { L.KPI_TIME,  C.text,   C.edge2 },
    }
    for i = 1, 4 do
        local box = kpiCard(p, i, kpiDefs[i][1], kpiDefs[i][2], kpiDefs[i][3])
        if i == 3 then
            box:EnableMouse(true)
            box:SetScript("OnEnter", function(self)
                local tip = _G.GameTooltip
                if not tip then return end
                local st = ns.Tracker.GetStats()
                tip:SetOwner(self, "ANCHOR_TOP")
                tip:ClearLines()
                tip:AddLine(L.KPI_NET, C.gold[1], C.gold[2], C.gold[3])
                tip:AddLine(L.TIP_GROSS_FMT:format(ns.FormatGold(st.gross, true)), C.text2[1], C.text2[2], C.text2[3])
                tip:AddLine(L.TIP_COSTS_FMT:format(
                    ns.FormatGold(st.repairCopper or 0, true),
                    ns.FormatGold(st.consumableCopper or 0, true)
                ), C.amber[1], C.amber[2], C.amber[3])
                tip:AddLine(L.TIP_NET_FMT:format(ns.FormatGold(st.net, true)), C.okText[1], C.okText[2], C.okText[3])
                tip:Show()
            end)
            box:SetScript("OnLeave", hideTip)
        end
        p.kpis[i] = box
    end

    -- Left: Looted Items list (11 rows)
    local LOOT_ROWS = 11
    local lootBox = sectionCard(p, LEFT_W, LOWER_H, L.SEC_LOOT)
    lootBox:SetPoint("TOPLEFT", PAD, ROW_Y)

    p.newBtn = UI.ActionButton(lootBox, 76, 22, "clear", L.BTN_NEW_SHORT, "stone", function()
        local now = ns.Now()
        local st = ns.Tracker.GetStats(now)
        if st.hasData and now >= confirmNewUntil then
            confirmNewUntil = now + 4
            p:Refresh()
            -- Calm auto-revert of "Sure?" even while the 1s ticker idles
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(4.1, function() if p:IsShown() then p:Refresh() end end)
            end
            return
        end
        confirmNewUntil = 0
        ns.Tracker.ResetSession(false)
        ns.Print(L.MSG_SESSION_RESET)
    end)
    p.newBtn:SetPoint("TOPRIGHT", -8, -6)
    p.newBtn:HookScript("OnEnter", function(self)
        local tip = _G.GameTooltip
        if not tip then return end
        tip:SetOwner(self, "ANCHOR_TOP")
        tip:ClearLines()
        tip:AddLine(L.BTN_NEW_SESSION, C.gold[1], C.gold[2], C.gold[3])
        tip:AddLine((ns.Now() < confirmNewUntil) and L.TIP_NEW_CONFIRM or L.TIP_NEW_SESSION,
            C.text2[1], C.text2[2], C.text2[3], true)
        tip:Show()
    end)
    p.newBtn:HookScript("OnLeave", hideTip)

    p.playBtn = UI.ActionButton(lootBox, 82, 22, "play", L.BTN_START, "stone", function()
        confirmNewUntil = 0
        ns.Tracker.TogglePause()
    end)
    p.playBtn:SetPoint("RIGHT", p.newBtn, "LEFT", -6, 0)

    -- Non-secure slot for UIParent-parented 1-click Disenchant overlay (zero combat taint)
    p.deSlot = CreateFrame("Frame", nil, lootBox)
    p.deSlot:SetSize(74, 22)
    p.deSlot:SetPoint("RIGHT", p.playBtn, "LEFT", -6, 0)
    p.deSlot:Hide()

    p.lootEmpty = UI.Text(lootBox, 13, C.text3, "body")
    p.lootEmpty:SetPoint("CENTER", 0, -12)
    p.lootEmpty:SetWidth(LEFT_W - 60)
    p.lootEmpty:SetText(L.NO_LOOT_YET)

    p.lootRows = {}
    for i = 1, LOOT_ROWS do
        local r = CreateFrame("Button", nil, lootBox)
        r:SetSize(LEFT_W - 16, 24)
        r:SetPoint("TOPLEFT", 8, -37 - (i - 1) * 25)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.hl = r:CreateTexture(nil, "BACKGROUND")
        r.hl:SetAllPoints(r)
        UI.SetColor(r.hl, C.stone2, 0)

        r.icon = UI.ItemIcon(r, 18)
        r.icon:SetPoint("LEFT", 5, 0)

        r.name = UI.Text(r, 12, C.text, "body")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
        r.name:SetWidth(200)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)

        r.src = UI.Text(r, 12, C.text3, "caps")
        r.src:SetPoint("RIGHT", -78, 0)
        r.src:SetWidth(40)
        r.src:SetJustifyH("RIGHT")

        r.val = UI.Text(r, 13, C.goldCoin, "num")
        r.val:SetPoint("RIGHT", -6, 0)
        r.val:SetWidth(70)
        r.val:SetJustifyH("RIGHT")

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
                if ns.Prices.IsVendorOverride and ns.Prices.IsVendorOverride(self._entry.id) then
                    _G.GameTooltip:AddLine(" ")
                    _G.GameTooltip:AddLine(L.TIP_PERM_VENDOR_ACTIVE, C.amber[1], C.amber[2], C.amber[3], true)
                end
                _G.GameTooltip:AddLine(" ")
                _G.GameTooltip:AddLine(L.TIP_REMOVE_ITEM, C.text3[1], C.text3[2], C.text3[3], true)
                _G.GameTooltip:Show()
            end
        end)
        r:SetScript("OnLeave", function(self)
            UI.SetColor(self.hl, C.stone2, 0)
            hideTip()
        end)
        r:SetScript("OnClick", function(self, btn)
            if not self._entry then return end
            if btn == "RightButton" then
                ns.Tracker.RemoveItem(self._entry.key)
            elseif type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
                ns.Tracker.ToggleVendorOverride(self._entry.key, self._entry.id)
            else
                ns.Tracker.ToggleForceVendorItem(self._entry.key)
            end
        end)
        p.lootRows[i] = r
    end

    -- Right Top: 5/h Lockouts + 1-Click Reset
    local LOCK_H, PB_H, GAP = 176, 96, 8
    local lockBox = sectionCard(p, RIGHT_W, LOCK_H, nil)
    lockBox:SetPoint("TOPRIGHT", -PAD, ROW_Y)
    p.lockHead = lockBox.head
    p.lockCount = UI.Text(lockBox, 12, C.text2, "num")
    p.lockCount:SetPoint("TOPRIGHT", -12, -11)

    local slotW = RIGHT_W - 24
    p.slotRows = {}
    for i = 1, CAP do
        local r = CreateFrame("Frame", nil, lockBox)
        r:SetSize(slotW, 19)
        r:SetPoint("TOPLEFT", 12, -38 - (i - 1) * 21)
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints(r)
        UI.SetColor(r.bg, C.night, 0.9)
        r.bar = r:CreateTexture(nil, "ARTWORK")
        r.bar:SetSize(2, 19)
        r.bar:SetPoint("LEFT", 0, 0)
        r.name = UI.Text(r, 12, C.text, "body")
        r.name:SetPoint("LEFT", 9, 0)
        r.name:SetWidth(slotW - 70)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)
        r.timer = UI.Text(r, 12, C.text2, "num")
        r.timer:SetPoint("RIGHT", -7, 0)
        p.slotRows[i] = r
    end

    p.resetBtn = UI.ActionButton(lockBox, slotW, 24, "reset", L.RESET_BTN, "stone", function()
        ns.Lockouts.TriggerReset(false)
    end)
    p.resetBtn:SetPoint("BOTTOMLEFT", 12, 8)
    p.resetBtn:SetPalette({ 0.20, 0.10, 0.13 }, C.emberSol, C.emberSol, C.emberRim, C.text)
    p.resetBtn:HookScript("OnEnter", function(self) ns.Lockouts.ResetTooltip(self) end)
    p.resetBtn:HookScript("OnLeave", hideTip)

    -- Right Middle: Instance Best Run Times (PB)
    local pbBox = sectionCard(p, RIGHT_W, PB_H, L.SEC_BEST_RUNS)
    pbBox:SetPoint("TOPRIGHT", -PAD, ROW_Y - LOCK_H - GAP)

    p.pbEmpty = UI.Text(pbBox, 12, C.text3, "body")
    p.pbEmpty:SetPoint("TOPLEFT", 12, -42)
    p.pbEmpty:SetWidth(slotW)
    p.pbEmpty:SetJustifyH("LEFT")
    p.pbEmpty:SetText(L.NO_RUNS_YET)

    p.pbRows = {}
    for i = 1, 3 do
        local r = CreateFrame("Frame", nil, pbBox)
        r:SetSize(slotW, 19)
        r:SetPoint("TOPLEFT", 12, -37 - (i - 1) * 19)
        r.name = UI.Text(r, 12, C.text, "body")
        r.name:SetPoint("LEFT", 0, 0)
        r.name:SetWidth(slotW - 100)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)
        r.best = UI.Text(r, 12, C.gold, "num")
        r.best:SetPoint("RIGHT", -28, 0)
        r.del = UI.IconButton(r, 20, "close", C.text3, C.emberRim, function()
            if r._key then ns.Tracker.ClearBestRun(r._key) end
        end, true)
        r.del:SetPoint("RIGHT", 2, 0)
        r.del:HookScript("OnEnter", function(self)
            local tip = _G.GameTooltip
            if not tip then return end
            tip:SetOwner(self, "ANCHOR_TOP")
            tip:ClearLines()
            tip:AddLine(L.TIP_CLEAR_BEST, C.text2[1], C.text2[2], C.text2[3])
            tip:Show()
        end)
        r.del:HookScript("OnLeave", hideTip)
        p.pbRows[i] = r
    end

    -- Right Bottom: Compact Gold Goal input (0 / empty = off)
    local goalBox = CreateFrame("Frame", nil, p)
    goalBox:SetSize(RIGHT_W, LOWER_H - LOCK_H - PB_H - GAP * 2)
    goalBox:SetPoint("TOPRIGHT", -PAD, ROW_Y - LOCK_H - PB_H - GAP * 2)
    UI.Slab(goalBox, C.stone, 1, C.edge)

    local goalIco = UI.Unsnap(goalBox:CreateTexture(nil, "ARTWORK"))
    goalIco:SetSize(14, 14)
    goalIco:SetPoint("LEFT", 12, 0)
    ns.Media.SetIcon(goalIco, "target")
    goalIco:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)

    local goalLbl = UI.Text(goalBox, 12, C.text2, "caps")
    goalLbl:SetPoint("LEFT", goalIco, "RIGHT", 8, 0)
    goalLbl:SetText(ns.Upper(L.GOLD_GOAL_LABEL))

    local goalUnit = UI.Text(goalBox, 13, C.gold, "strong")
    goalUnit:SetPoint("RIGHT", -12, 0)
    goalUnit:SetText("g")

    local eb = CreateFrame("EditBox", "HIVEFarmGoldGoalInput", goalBox)
    eb:SetSize(84, 22)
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

    -- Quiet placeholder ("off") while empty and unfocused
    local ebHint = UI.Text(eb, 12, C.text3, "body")
    ebHint:SetPoint("RIGHT", eb, "RIGHT", -7, 0)
    ebHint:SetText(L.GOAL_OFF)
    local function syncHint()
        local txt = eb.GetText and eb:GetText() or ""
        local focused = eb.HasFocus and eb:HasFocus()
        ebHint:SetShown((txt == nil or txt == "") and not focused)
    end

    local function commitGoal(self)
        local raw = self:GetText() or ""
        local v = math.floor((tonumber(raw) or 0) + 0.5)
        v = math.max(0, math.min(100000, v))
        local prev = ns.db.hud.goldGoal or 0
        ns.db.hud.goldGoal = v
        if ns.db.session and (v == 0 or v > prev) then
            ns.db.session.goalAlerted = false
        end
        self:SetText(v > 0 and tostring(v) or "")
        ns.Emit("HUD_CHANGED")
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
        local tip = _G.GameTooltip
        if not tip then return end
        tip:SetOwner(self, "ANCHOR_TOP")
        tip:ClearLines()
        tip:AddLine(L.GOLD_GOAL_LABEL, C.gold[1], C.gold[2], C.gold[3])
        tip:AddLine(L.TIP_GOAL_INPUT, C.text2[1], C.text2[2], C.text2[3], true)
        tip:Show()
    end)
    eb:SetScript("OnLeave", hideTip)
    p.goalInput = eb
    p.goalHint = ebHint
    p.syncGoalHint = syncHint

    function p:Refresh()
        local now = ns.Now()
        local stats = ns.Tracker.GetStats(now)
        local useNet = ns.db.prices.deductRepairs or ns.db.prices.deductConsumables
        p.kpis[1].val:SetText(ns.FormatGPH(useNet and stats.netGph or stats.gph) .. " " .. L.GPH_SUFFIX)
        p.kpis[2].val:SetText(ns.FormatGold(stats.gross, true))
        p.kpis[3].val:SetText(ns.FormatGold(stats.net, true))
        p.kpis[4].val:SetText(ns.FormatDuration(stats.elapsed, true))
        if p.goalInput and not (p.goalInput.HasFocus and p.goalInput:HasFocus()) then
            local gg = (ns.db and ns.db.hud and ns.db.hud.goldGoal) or 0
            p.goalInput:SetText(gg > 0 and tostring(gg) or "")
        end
        if p.syncGoalHint then p.syncGoalHint() end
        if confirmNewUntil > 0 and now >= confirmNewUntil then confirmNewUntil = 0 end
        if stats.running then
            p.playBtn:SetAction("pause", L.BTN_PAUSE)
            p.playBtn:SetPalette(C.stone2, C.stone3, C.edge2, C.gold, C.text, C.gold, 0.65)
        else
            p.playBtn:SetAction("play", stats.hasData and L.BTN_RESUME or L.BTN_START)
            p.playBtn:SetPalette({ 0.08, 0.19, 0.13 }, { 0.11, 0.25, 0.18 }, C.ok, C.okText, C.okText, C.okText, 0.60)
        end
        if now < confirmNewUntil then
            p.newBtn:SetAction("clear", L.BTN_CONFIRM)
            p.newBtn:SetPalette(C.emberSol, C.ember, C.emberRim, C.emberRim, C.white, C.white, 0.90)
        else
            p.newBtn:SetAction("clear", L.BTN_NEW_SHORT)
            p.newBtn:SetPalette(C.stone2, C.stone3, C.edge, C.edge2, C.text2, C.text3, 0.65)
        end
        local deQ = ns.Disenchant.GetQueue()
        local inC = type(InCombatLockdown) == "function" and InCombatLockdown()
        local showDE = frame and frame:IsShown() and activeTab == "session" and (#deQ > 0) and not inC
        p.deSlot:SetShown(showDE)
        if winDeBtn then
            if showDE then
                ns.Disenchant.SyncSecureOverlay(winDeBtn, p.deSlot, true, "DIALOG", L.DE_SHORT:format(#deQ))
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
                ns.Media.SetTex(r.icon, it.icon or 134400)
                local qty = (it.count and it.count > 1) and (" x" .. it.count) or ""
                r.name:SetText((it.name or "?") .. qty)
                local qr, qg, qb = UI.QualityTextColor(it.quality)
                r.name:SetTextColor(qr, qg, qb, 1)
                local cand = ns.Disenchant.GetCandidate(it.key)
                local isPermVnd = ns.Prices.IsVendorOverride and ns.Prices.IsVendorOverride(it.id)
                if cand then
                    r.src:SetText("DE")
                    r.src:SetTextColor(0.80, 0.58, 1.0, 1)
                elseif isPermVnd then
                    r.src:SetText("VND*")
                    r.src:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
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
        p.lockHead:SetText(ns.Upper(L.SEC_LOCKOUTS))
        p.lockCount:SetText(("%d/%d"):format(lockCount, CAP))
        local lc = (lockCount >= CAP and C.emberRim) or (lockCount >= CAP - 1 and C.amber) or C.text2
        p.lockCount:SetTextColor(lc[1], lc[2], lc[3], 1)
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
    local sortBy = "total"
    local confirmClearUntil = 0

    -- 4 KPI cards matching Session tab grid, with crisp 2px top color accents
    p.kpis = {}
    local kpiDefs = {
        { L.STATS_TOTAL,     C.gold,   C.gold },
        { L.STATS_CONFIRMED, C.okText, C.ok },
        { L.STATS_AH_EST,    C.amber,  C.amber },
        { L.STATS_TIME,      C.text,   C.edge2 },
    }
    for i = 1, 4 do
        -- Card 4 stacks time + average rate, so its number is one step smaller to stay inside the card
        local box = kpiCard(p, i, kpiDefs[i][1], kpiDefs[i][2], kpiDefs[i][3], i == 4 and 16 or nil)
        if i == 4 then
            box.val:ClearAllPoints()
            box.val:SetPoint("TOPLEFT", 12, -29)
            box.sub = UI.Text(box, 12, C.goldCoin, "num")
            box.sub:SetPoint("BOTTOMLEFT", 12, 8)
        end
        p.kpis[i] = box
    end

    -- Breakdown card by Instance & Zone (588x268)
    local zBox = sectionCard(p, CONTENT_W, LOWER_H, L.STATS_BY_ZONE)
    zBox:SetPoint("TOPLEFT", PAD, ROW_Y)
    zBox.head:SetWidth(200)

    p.clearBtn = UI.ActionButton(zBox, 84, 22, "clear", L.STATS_RESET, "stone", function()
        local now = ns.Now()
        if now >= confirmClearUntil then
            confirmClearUntil = now + 4
            p:Refresh()
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(4.1, function() if p:IsShown() then p:Refresh() end end)
            end
            return
        end
        confirmClearUntil = 0
        ns.Tracker.ResetLifetime()
        ns.Print(L.MSG_STATS_CLEARED)
    end)
    p.clearBtn:SetPoint("TOPRIGHT", -8, -5)

    p.filterSeg = UI.Segmented(zBox, 150, 22, {
        { value = false, label = L.STATS_ALL },
        { value = true,  label = L.STATS_INST_ONLY },
    }, function() return instancesOnly end, function(v)
        instancesOnly = v
        p:Refresh()
    end)
    p.filterSeg:SetPoint("RIGHT", p.clearBtn, "LEFT", -8, 0)

    p.sortSeg = UI.Segmented(zBox, 200, 22, {
        { value = "total",   label = L.STATS_SORT_TOTAL },
        { value = "gph",     label = L.STATS_SORT_GPH },
        { value = "safeGph", label = L.STATS_SORT_SAFE },
    }, function() return sortBy end, function(v)
        sortBy = v
        p:Refresh()
    end)
    p.sortSeg:SetPoint("RIGHT", p.filterSeg, "LEFT", -8, 0)

    p.empty = UI.Text(zBox, 13, C.text3, "body")
    p.empty:SetPoint("CENTER", 0, -4)
    p.empty:SetText(L.STATS_EMPTY)

    local BAR_W = 130
    local ROW_W = CONTENT_W - 24
    p.rows = {}
    for i = 1, 7 do
        local r = CreateFrame("Button", nil, zBox)
        r:SetSize(ROW_W, 32)
        r:SetPoint("TOPLEFT", 12, -38 - (i - 1) * 34)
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
        r.zoneIco = UI.Unsnap(r.badge:CreateTexture(nil, "ARTWORK"))
        r.zoneIco:SetSize(20, 20)
        r.zoneIco:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.zoneIco:SetPoint("CENTER", 0, 0)
        r.zoneIco:Hide()

        r.vecIco = UI.Unsnap(r.badge:CreateTexture(nil, "ARTWORK"))
        r.vecIco:SetSize(14, 14)
        r.vecIco:SetPoint("CENTER", 0, 0)
        r.ico = r.vecIco

        r.name = UI.Text(r, 13, C.text, "strong")
        r.name:SetPoint("LEFT", r.badge, "RIGHT", 9, 0)
        r.name:SetWidth(172)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)

        r.meta = UI.Text(r, 12, C.text3, "caps")
        r.meta:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
        r.meta:SetWidth(58)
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

        r.gph = UI.Text(r, 12, C.text2, "num")
        r.gph:SetPoint("RIGHT", -112, 0)
        r.gph:SetWidth(90)
        r.gph:SetJustifyH("RIGHT")

        r.val = UI.Text(r, 13, C.gold, "num")
        r.val:SetPoint("RIGHT", -10, 0)
        r.val:SetWidth(96)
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
                if (z.elapsed or 0) > 0 then
                    _G.GameTooltip:AddLine(L.STATS_TIP_TIME:format(
                        ns.FormatDuration(z.elapsed, true)
                    ), C.text2[1], C.text2[2], C.text2[3])
                    local star = (z.ahEstCopper or 0) > 0 and "*" or ""
                    _G.GameTooltip:AddLine(L.STATS_TIP_GPH:format(
                        ns.FormatGold(z.safeGph or 0, true),
                        star,
                        ns.FormatGold(z.gph or 0, true)
                    ), C.goldCoin[1], C.goldCoin[2], C.goldCoin[3])
                end
                if self._sharePct then
                    _G.GameTooltip:AddLine(L.STATS_TIP_SHARE:format(self._sharePct),
                        C.text2[1], C.text2[2], C.text2[3])
                end
                if (z.runs or 0) > 0 then
                    if z.isInstance then
                        local avgTime = z.avgRunSec and ns.FormatDuration(z.avgRunSec) or "--:--"
                        _G.GameTooltip:AddLine(L.STATS_TIP_RUNS:format(
                            z.runs,
                            ns.FormatGold(z.avgPerRun or 0, true),
                            avgTime
                        ), C.text3[1], C.text3[2], C.text3[3])
                        if z.capGph then
                            _G.GameTooltip:AddLine(L.STATS_TIP_CAP5:format(
                                ns.FormatGold(z.capGph, true)
                            ), C.sky[1], C.sky[2], C.sky[3])
                        end
                    else
                        _G.GameTooltip:AddLine(z.runs == 1 and L.STATS_RUN_ONE or L.STATS_RUNS_FMT:format(z.runs),
                            C.text3[1], C.text3[2], C.text3[3])
                    end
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
    footDiv:SetPoint("BOTTOMLEFT", 12, 28)
    footDiv:SetPoint("BOTTOMRIGHT", -12, 28)
    footDiv:SetHeight(1)
    UI.SetColor(footDiv, C.edge, 0.7)

    -- Legend: each swatch is labelled, then the honest asterisk note
    local dotSafe = zBox:CreateTexture(nil, "ARTWORK")
    dotSafe:SetSize(8, 8)
    dotSafe:SetPoint("BOTTOMLEFT", 14, 11)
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
    footnote:SetPoint("BOTTOMRIGHT", -14, 9)
    footnote:SetJustifyH("RIGHT")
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

        local st = ns.Tracker.GetLifetimeStats(now, instancesOnly, sortBy)
        local star = st.hasAH and "*" or ""
        p.kpis[1].val:SetText(ns.FormatGold(st.total, true) .. star)
        p.kpis[2].val:SetText(ns.FormatGold(st.confirmed, true))
        p.kpis[3].val:SetText(ns.FormatGold(st.ahEstCopper, true) .. (st.ahEstCopper > 0 and "*" or ""))
        p.kpis[4].val:SetText(ns.FormatDuration(st.elapsed, true))
        if p.kpis[4].sub then
            p.kpis[4].sub:SetText(st.avgGph > 0 and L.STATS_AVG_GPH:format(ns.FormatGPH(st.avgGph)) or "")
        end

        local zones = st.zones or {}
        p.empty:SetShown(#zones == 0)
        local topMetric = zones[1] and (zones[1][sortBy] or 0) or 0
        local maxMetric = (topMetric > 0) and topMetric or 1
        local sumZone = 0
        for i = 1, #zones do sumZone = sumZone + (zones[i].total or 0) end
        local innerW = BAR_W - 2

        for i = 1, #p.rows do
            local r = p.rows[i]
            local z = zones[i]
            r._zone = z
            if z then
                r:Show()
                local zoneTex = ns.Media.ZoneIcon and ns.Media.ZoneIcon(z.name) or nil
                if zoneTex then
                    ns.Media.SetTex(r.zoneIco, zoneTex)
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
                    r.vecIco:SetVertexColor(C.sky[1], C.sky[2], C.sky[3], 0.9)
                    r.vecIco:Show()
                    r.zoneIco:Hide()
                    r.ico = r.vecIco
                    r.badgeBorder:SetColor(C.edge2, 0.9)
                end
                r.name:SetText(z.name or "?")
                if (z.runs or 0) > 0 then
                    r.meta:SetText(z.runs == 1 and L.STATS_RUN_ONE or L.STATS_RUNS_FMT:format(z.runs))
                else
                    r.meta:SetText(z.isInstance and L.STATS_TAG_INST or L.STATS_TAG_WORLD)
                end

                local safeMetric, ahMetric
                if sortBy == "gph" then
                    safeMetric = z.safeGph or 0
                    ahMetric = math.max(0, (z.gph or 0) - safeMetric)
                elseif sortBy == "safeGph" then
                    safeMetric = z.safeGph or 0
                    ahMetric = 0
                else
                    safeMetric = z.confirmed or 0
                    ahMetric = z.ahEstCopper or 0
                end
                local safeW = math.floor(innerW * (safeMetric / maxMetric) + 0.5)
                local ahW = math.floor(innerW * (ahMetric / maxMetric) + 0.5)
                if safeW > innerW then safeW = innerW end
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
                local shownGph = (sortBy == "safeGph") and (z.safeGph or 0) or (z.gph or 0)
                r.gph:SetText(shownGph > 0 and (ns.FormatGPH(shownGph) .. "/h") or "--")
                local gCol = (sortBy == "safeGph") and C.okText or ((sortBy == "gph") and C.gold or C.text2)
                r.gph:SetTextColor(gCol[1], gCol[2], gCol[3], 1)
                local vCol = (sortBy == "total") and C.gold or C.text2
                r.val:SetTextColor(vCol[1], vCol[2], vCol[3], 1)
                r.val:SetText(ns.FormatGold(z.total, true) .. ((z.ahEstCopper or 0) > 0 and "*" or ""))
            else
                r:Hide()
            end
        end
        p.sortSeg:Sync()
        p.filterSeg:Sync()
    end
    return p
end

local function buildPricesTab(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    -- Left column: Price source priority order
    local LX, LW = PAD, 300
    local RX, RW = PAD + 300 + 24, CONTENT_W - 300 - 24
    local head = UI.Text(p, 12, C.text3, "caps")
    head:SetPoint("TOPLEFT", LX, -16)
    head:SetText(ns.Upper(L.SEC_PRICE_ORDER))

    local hint = UI.Text(p, 12, C.text2, "body")
    hint:SetPoint("TOPLEFT", LX, -34)
    hint:SetWidth(LW)
    hint:SetJustifyH("LEFT")
    hint:SetText(L.PRICE_HINT)

    p.srcRows = {}
    for i = 1, 5 do
        local r = CreateFrame("Frame", nil, p)
        r:SetSize(LW, 44)
        r:SetPoint("TOPLEFT", LX, -74 - (i - 1) * 50)
        UI.Slab(r, C.stone, 1, C.edge)

        r.rank = UI.Text(r, 13, C.text3, "num")
        r.rank:SetPoint("LEFT", 12, 0)
        r.dot = r:CreateTexture(nil, "ARTWORK")
        r.dot:SetSize(8, 8)
        r.dot:SetPoint("LEFT", 28, 0)
        r.name = UI.Text(r, 13, C.text, "strong")
        r.name:SetPoint("TOPLEFT", 46, -7)
        r.status = UI.Text(r, 12, C.text3, "body")
        r.status:SetPoint("TOPLEFT", 46, -24)

        r.downBtn = UI.IconButton(r, 24, "chevron-down", C.text2, C.white, function()
            ns.Prices.MovePriority(i, 1)
            p:Refresh()
        end, true)
        r.downBtn:SetPoint("RIGHT", -6, 0)

        r.upBtn = UI.IconButton(r, 24, "chevron-up", C.text2, C.white, function()
            ns.Prices.MovePriority(i, -1)
            p:Refresh()
        end, true)
        r.upBtn:SetPoint("RIGHT", r.downBtn, "LEFT", -2, 0)

        -- Same switch language as every other on/off in the window (no ON/OFF text buttons)
        local sw = CreateFrame("Button", nil, r)
        sw:SetSize(32, 16)
        sw:SetPoint("RIGHT", r.upBtn, "LEFT", -10, 0)
        sw.bg = sw:CreateTexture(nil, "BACKGROUND")
        sw.bg:SetAllPoints(sw)
        sw.border = UI.Border(sw, C.edge2, 1)
        sw.knob = sw:CreateTexture(nil, "ARTWORK")
        sw.knob:SetSize(10, 10)
        function sw:SetOn(on)
            self._on = on and true or false
            UI.SetColor(self.bg, on and C.emberSol or C.void, 1)
            self.border:SetColor(on and C.emberRim or C.edge2, 1)
            self.knob:ClearAllPoints()
            if on then
                self.knob:SetPoint("RIGHT", self, "RIGHT", -3, 0)
                UI.SetColor(self.knob, C.white, 1)
            else
                self.knob:SetPoint("LEFT", self, "LEFT", 3, 0)
                UI.SetColor(self.knob, C.text3, 1)
            end
        end
        sw:SetScript("OnEnter", function(self)
            if not self._on then self.border:SetColor(C.text3, 1); UI.SetColor(self.knob, C.text2, 1) end
        end)
        sw:SetScript("OnLeave", function(self) self:SetOn(self._on) end)
        sw:SetScript("OnClick", function()
            if r._key and r._key ~= "vendor" then
                ns.Prices.SetEnabled(r._key, ns.db.prices.enabled[r._key] == false)
                p:Refresh()
            end
        end)
        r.onBtn = sw

        p.srcRows[i] = r
    end

    -- Right column: Clean price rules
    local rx, rw = RX, RW

    local tsmLbl = UI.Text(p, 12, C.text3, "caps")
    tsmLbl:SetPoint("TOPLEFT", rx, -16)
    tsmLbl:SetText(ns.Upper(L.OPT_TSM_SOURCE))

    p.tsmSeg = UI.Segmented(p, rw, 24, {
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
    p.tRep:SetPoint("TOPLEFT", rx, -130)

    p.tCons = UI.Toggle(p, rw, L.OPT_CONSUMABLES, L.OPT_CONSUMABLES_SUB,
        function() return ns.db.prices.deductConsumables end,
        function(v)
            ns.db.prices.deductConsumables = v
            if v and ns.Tracker and ns.Tracker.SnapshotConsumables then
                ns.Tracker.SnapshotConsumables()
            end
            ns.Emit("TRACKER_UPDATED")
        end)
    p.tCons:SetPoint("TOPLEFT", rx, -186)

    p.tBoP = UI.Toggle(p, rw, L.OPT_BOP_DE, L.OPT_BOP_DE_SUB,
        function() return ns.db.prices.bopUseDisenchant end,
        function(v)
            ns.db.prices.bopUseDisenchant = v
            ns.Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end)
    p.tBoP:SetPoint("TOPLEFT", rx, -242)

    p.tTrashBoE = UI.Toggle(p, rw, L.OPT_TRASH_BOE, L.OPT_TRASH_BOE_SUB,
        function() return ns.db.prices.protectTrashBoE ~= false end,
        function(v)
            ns.db.prices.protectTrashBoE = v
            ns.Prices.InvalidateCache()
            ns.Emit("PRICES_UPDATED")
        end)
    p.tTrashBoE:SetPoint("TOPLEFT", rx, -298)

    local qLbl = UI.Text(p, 12, C.text3, "caps")
    qLbl:SetPoint("TOPLEFT", rx, -360)
    qLbl:SetText(ns.Upper(L.OPT_MIN_QUALITY))

    p.qSeg = UI.Segmented(p, rw, 26, {
        { value = 0, label = L.QUALITY_0 },
        { value = 1, label = L.QUALITY_1 },
        { value = 2, label = L.QUALITY_2 },
        { value = 3, label = L.QUALITY_3 },
    }, function() return ns.db.prices.minQuality end, function(v)
        ns.db.prices.minQuality = v
    end)
    p.qSeg:SetPoint("TOPLEFT", rx, -378)

    function p:Refresh()
        local prio = ns.db.prices.priority
        for i = 1, 5 do
            local r = p.srcRows[i]
            local key = prio[i]
            r._key = key
            -- list ends: the move that would do nothing is visibly dimmed
            r.upBtn:SetSoftDisabled(i == 1)
            r.downBtn:SetSoftDisabled(i == #prio)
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
                r.onBtn:SetOn(on)
            end
            r:SetAlpha(on and 1 or 0.55)
        end
        p.tsmSeg:Sync()
        p.tAH:Sync()
        p.tRep:Sync()
        p.tCons:Sync()
        p.tBoP:Sync()
        p.tTrashBoE:Sync()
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
    local lx, lw = PAD, 300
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
    p.scaleSl:SetPoint("TOPLEFT", lx, -80)

    p.alphaSl = UI.Slider(p, lw, L.OPT_OPACITY, 0.0, 1.0, 0.05,
        function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end,
        function() return ns.db.hud.bgAlpha end,
        function(v) ns.db.hud.bgAlpha = v; changed() end)
    p.alphaSl:SetPoint("TOPLEFT", lx, -130)

    p.tFrame = UI.Toggle(p, lw, L.OPT_FRAMELESS, nil,
        function() return ns.db.hud.frameless end,
        function(v) ns.db.hud.frameless = v; changed() end)
    p.tFrame:SetPoint("TOPLEFT", lx, -184)

    p.tLock = UI.Toggle(p, lw, L.OPT_LOCK_HUD, nil,
        function() return ns.db.hud.locked end,
        function(v) ns.db.hud.locked = v; changed() end)
    p.tLock:SetPoint("TOPLEFT", lx, -214)

    p.tClick = UI.Toggle(p, lw, L.OPT_COMBAT_CLICK, L.OPT_COMBAT_CLICK_SUB,
        function() return ns.db.hud.clickThroughCombat end,
        function(v) ns.db.hud.clickThroughCombat = v; changed() end)
    p.tClick:SetPoint("TOPLEFT", lx, -246)

    p.tMini = UI.Toggle(p, lw, L.OPT_MINIMAP, nil,
        function() return ns.db.minimap.show end,
        function(v)
            ns.db.minimap.show = v
            if ns.MinimapButton then ns.MinimapButton.Refresh() end
        end)
    p.tMini:SetPoint("TOPLEFT", lx, -300)

    p.tAutoPause = UI.Toggle(p, lw, L.OPT_AUTO_PAUSE, nil,
        function() return ns.db.hud.autoPauseIdle end,
        function(v)
            ns.db.hud.autoPauseIdle = v
            if ns.Tracker and ns.Tracker.CheckIdleAutoPause then
                ns.Tracker.CheckIdleAutoPause()
            end
            changed()
        end)
    p.tAutoPause:SetPoint("TOPLEFT", lx, -330)

    -- Right column: Modular HUD Parts
    local rx, rw = PAD + 300 + 24, CONTENT_W - 300 - 24
    local pLbl = UI.Text(p, 12, C.text3, "caps")
    pLbl:SetPoint("TOPLEFT", rx, -16)
    pLbl:SetText(ns.Upper(L.SEC_HUD_PARTS))

    local parts = {
        { key = "showSessionTotal", label = L.PART_TOTAL },
        { key = "showSplit",        label = L.PART_SPLIT },
        { key = "showRunTimer",     label = L.PART_RUN },
        { key = "showResetBtn",     label = L.PART_RESET },
        { key = "showDisenchant",   label = L.PART_DE },
        { key = "showBagActions",   label = L.PART_BAG_ACTIONS },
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

    local lLbl = UI.Text(p, 12, C.text3, "caps")
    lLbl:SetPoint("TOPLEFT", rx, -244)
    lLbl:SetText(ns.Upper(L.PART_LOCKOUTS))

    p.lockSeg = UI.Segmented(p, rw, 24, {
        { value = "auto",   label = L.LOCK_AUTO },
        { value = "always", label = L.LOCK_ALWAYS },
        { value = "off",    label = L.LOCK_OFF },
    }, function() return ns.db.hud.lockoutDisplay end, function(v)
        ns.db.hud.lockoutDisplay = v
        changed()
    end)
    p.lockSeg:SetPoint("TOPLEFT", rx, -262)

    p.tDrop = UI.Toggle(p, rw, L.PART_DROP_ALERT, nil,
        function() return ns.db.hud.dropAlert end,
        function(v) ns.db.hud.dropAlert = v; changed() end)
    p.tDrop:SetPoint("TOPLEFT", rx, -300)

    p.dropSeg = UI.Segmented(p, rw, 24, {
        { value = 10,  label = "10g" },
        { value = 20,  label = "20g" },
        { value = 50,  label = "50g" },
        { value = 100, label = "100g" },
    }, function() return ns.db.hud.dropAlertGold end, function(v)
        ns.db.hud.dropAlertGold = v
        changed()
    end)
    p.dropSeg:SetPoint("TOPLEFT", rx, -330)

    function p:Refresh()
        p.modeSeg:Sync()
        p.scaleSl:Sync()
        p.alphaSl:Sync()
        p.tFrame:Sync()
        p.tLock:Sync()
        p.tClick:Sync()
        p.tMini:Sync()
        p.tAutoPause:Sync()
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
            btn._active = on
            if on then
                btn.fs:SetTextColor(C.white[1], C.white[2], C.white[3], 1)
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
    frame:SetSize(WIN_W, WIN_H)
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
    ns.Media.SetTex(icon, ns.Media.ICON)

    local wm = UI.Unsnap(top:CreateTexture(nil, "ARTWORK"))
    wm:SetSize(math.floor(15 * ns.Media.WORDMARK_RATIO + 0.5), 15)
    wm:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    ns.Media.SetTex(wm, ns.Media.WORDMARK)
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
    -- Tabs size to their label (+ generous hit area), start after the brand block
    local tabX = 200
    for i = 1, #tabDefs do
        local def = tabDefs[i]
        local b = CreateFrame("Button", nil, top)
        b.fs = UI.Text(b, 13, C.text2, "strong")
        b.fs:SetPoint("CENTER", 0, 1)
        b.fs:SetText(def.label)
        local tw = b.fs.GetStringWidth and b.fs:GetStringWidth() or 0
        if not ns.PlainNum(tw) or tw <= 0 then tw = #tostring(def.label) * 7 end
        local bw = math.max(64, math.ceil(tw) + 28)
        b:SetSize(bw, 44)
        b:SetPoint("LEFT", tabX, 0)
        tabX = tabX + bw + 2
        b.hover = b:CreateTexture(nil, "BACKGROUND")
        b.hover:SetPoint("TOPLEFT", 2, -6)
        b.hover:SetPoint("BOTTOMRIGHT", -2, 4)
        UI.SetColor(b.hover, C.stone2, 0)
        b.line = b:CreateTexture(nil, "ARTWORK")
        b.line:SetPoint("BOTTOMLEFT", 10, 0)
        b.line:SetPoint("BOTTOMRIGHT", -10, 0)
        b.line:SetHeight(2)
        UI.SetColor(b.line, C.ember, 1)
        b.line:Hide()
        b:SetScript("OnClick", function() Window.SelectTab(def.id) end)
        b:SetScript("OnEnter", function(self)
            if not self._active then
                UI.SetColor(self.hover, C.stone2, 0.7)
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

    local tourBtn = CreateFrame("Button", nil, foot)
    tourBtn:SetSize(88, 20)
    tourBtn:SetPoint("RIGHT", -10, 0)
    tourBtn.bg = tourBtn:CreateTexture(nil, "BACKGROUND")
    tourBtn.bg:SetAllPoints(tourBtn)
    UI.SetColor(tourBtn.bg, C.stone2, 0)
    tourBtn.fs = UI.Text(tourBtn, 12, C.text3, "body")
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
        if ns.Tour and ns.Tour.Show then ns.Tour.Show(1) end
    end)
    frame.tourBtn = tourBtn

    winDeBtn = ns.Disenchant.CreateSecureButton("HIVEFarmWinDisenchantBtn", 74, 22)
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
