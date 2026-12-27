local _, ns = ...
local Window, UI = ns.Window, ns.UI
local C = UI.COLOR
local CAP = Window.Layout.CAP
local HEAD_H = Window.Layout.HEAD_H
local KPI_CELL_W = Window.Layout.KPI_CELL_W
local LOWER_H = Window.Layout.LOWER_H
local PAD = Window.Layout.PAD
local RIGHT_W = Window.Layout.RIGHT_W
local ROW_Y = Window.Layout.ROW_Y
local hideTip = Window.Layout.hideTip
local kpiCard = Window.Layout.kpiCard
local kpiPanel = Window.Layout.kpiPanel
local pageTitle = Window.Layout.pageTitle
local sectionCard = Window.Layout.sectionCard

local statsBuf = {}

function Window.Pages.session(parent)
    local L = ns.L
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)
    local confirmNewUntil = 0
    local confirmBest, confirmBestUntil
    local runsMode = "recent"
    local recentOffset = 0
    local sc = {}
    local UPPER_KPI_NET = ns.Upper(L.KPI_NET)
    local UPPER_KPI_SESSION = ns.Upper(L.KPI_SESSION)
    local UPPER_LOCKOUTS = ns.Upper(L.LOCKOUTS_LABEL)

    local heading = pageTitle(p, L.TAB_SESSION)
    local function syncRouteLink(run)
        if not (run and run.key and run.name) then
            if p.routeLink and p.routeLink:IsShown() then p.routeLink:Hide() end
            return
        end
        local link = p.routeLink
        if not link then
            link = CreateFrame("Button", nil, p)
            p.routeLink = link
            link:SetPoint("LEFT", heading, "RIGHT", 14, 1)
            link:SetHeight(26)
            local label = UI.Text(link, 13, C.text2, "strong")
            label:SetPoint("LEFT", 4, 0)
            label:SetJustifyH("LEFT")
            label:SetWordWrap(false)
            link.label = label
            local arrow = UI.Unsnap(link:CreateTexture(nil, "ARTWORK"))
            arrow:SetSize(14, 14)
            arrow:SetPoint("RIGHT", -2, 0)
            ns.Media.SetIcon(arrow, "chevron-right")
            UI.Tint(arrow, C.text3)
            link:SetScript("OnEnter", function(self)
                UI.Tint(arrow, C.white)
                label:SetTextColor(1, 1, 1)
                local tip = _G.GameTooltip
                if not tip then return end
                tip:SetOwner(self, UI.TipAnchor(self))
                tip:ClearLines()
                UI.TipHeader(tip, self.name, C.gold)
                UI.TipHint(tip, L.TIP_KEY_LCLICK, L.ROUTE_COMPARE)
                tip:Show()
            end)
            link:SetScript("OnLeave", function()
                UI.Tint(arrow, C.text3)
                label:SetTextColor(C.text2[1], C.text2[2], C.text2[3])
                hideTip()
            end)
            link:SetScript("OnClick", function()
                hideTip()
                if ns.db.run then Window.ShowRoutes(ns.db.run, true) end
            end)
        end
        if link.name ~= run.name then
            link.name = run.name
            ns.Media.SetText(link.label, ns.Instances.ShortName(run.name))
            local width = math.min(200, UI.TextWidth(link.label, 200))
            link.label:SetWidth(width)
            link:SetWidth(width + 24)
        end
        if not link:IsShown() then link:Show() end
    end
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
            box.dot = UI.Disc(box, 6)
            box.dot:SetPoint("BOTTOMLEFT", 14, 12)
            UI.Tint(box.dot, C.textDim, 1)
            box.sub:ClearAllPoints()
            box.sub:SetPoint("LEFT", box.dot, "RIGHT", 6, 0)
            box.sub:SetWidth(KPI_CELL_W - 34)
        end
        p.kpis[i] = box
    end

    Window.BuildSessionLoot(p)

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

    ns.On("SESSION_RELEASED", function()
        statsBuf, sc = {}, {}
        confirmSession, confirmNewUntil = nil, 0
    end)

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
        r.number = UI.Text(r, 12, C.text3, "num")
        r.number:SetPoint("LEFT", 3, 0)
        r.number:SetText(("%02d"):format(i))
        r.track = r:CreateTexture(nil, "BACKGROUND")
        r.track:SetSize(56, 2)
        r.track:SetPoint("BOTTOMRIGHT", -7, 0)
        UI.SetColor(r.track, C.edge)
        r.fill = r:CreateTexture(nil, "ARTWORK")
        r.fill:SetPoint("LEFT", r.track, "LEFT", 0, 0)
        r.fill:SetHeight(2)
        r.name = UI.Text(r, 13, C.text, "body")
        r.name:SetPoint("LEFT", 26, 0)
        r.name:SetWidth(slotW - 96)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)
        r.timer = UI.Text(r, 13, C.text2, "num")
        r.timer:SetPoint("RIGHT", -7, 2)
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
    local function moveRuns(step)
        local maxOff = math.max(0, (sc.runsCount or 0) - #p.pbRows)
        if maxOff == 0 then return end
        local nextOff = math.max(0, math.min(maxOff, recentOffset + step))
        if nextOff ~= recentOffset then
            confirmBest = nil
            recentOffset = nextOff
            p:RefreshRuns(ns.Now())
        end
    end
    pbBox:SetScript("OnMouseWheel", function(_, delta)
        if ns.PlainNum(delta) then moveRuns(delta > 0 and -1 or 1) end
    end)

    function p.SetRunsView(mode)
        runsMode = mode == "recent" and "recent" or "best"
        recentOffset, confirmBest = 0, nil
        p:RefreshRuns(ns.Now())
    end
    p.runsSeg = UI.Segmented(pbBox, 150, 24, {
        { value = "best",   label = L.RUNS_TAB_BEST },
        { value = "recent", label = L.RUNS_TAB_RECENT },
    }, function() return runsMode end, p.SetRunsView)
    p.runsSeg:SetPoint("TOPRIGHT", 0, 0)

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
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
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
        r.gold:SetWordWrap(false)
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
        end, true, r)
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
                UI.TipHint(tip, L.TIP_KEY_RCLICK, L.ROUTE_COMPARE)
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
                UI.TipHint(tip, L.TIP_KEY_LCLICK, L.ROUTE_COMPARE)
                tip:Show()
            end
        end
        r:SetScript("OnEnter", rowTip)
        UI.RowClick(r, r, function(self, button)
            local rec = self._recent or self._best
            if rec and (self._best or button == "RightButton") then
                hideTip()
                Window.ShowRoutes(rec, true)
                return
            end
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
        function r:SyncTip()
            local tip = _G.GameTooltip
            if not tip then return end
            if tip:IsOwned(self) then
                if self:IsShown() then rowTip(self) else hideTip() end
            elseif tip:IsOwned(self.del) then
                if self._best then bestTip(self.del) else hideTip() end
            end
        end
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

    local function updateVisit(r, slot, now, full, force)
        local left, inside = ns.Lockouts.TimeLeft(slot, now)
        if not force and r._lastLeft == left and r._inside == inside then return end
        local changed = force or r._inside ~= inside
        r._lastLeft, r._inside = left, inside
        r.timer:SetText(inside and L.VISIT_ACTIVE or ns.FormatDuration(left))
        local width = math.floor(56 * math.min(1, left / ns.LOCKOUT_WINDOW) + 0.5)
        if width ~= r._lastFw then
            r._lastFw = width
            if width > 0 then r.fill:SetWidth(width) end
            r.fill:SetShown(width > 0)
        end
        if changed then
            UI.SetColor(r.fill, inside and C.ok or (full and C.ember or C.gold), 0.9)
            local ink = inside and C.okText or C.text2
            r.timer:SetTextColor(ink[1], ink[2], ink[3], 1)
        end
    end

    local function fitRunValues(history)
        local column = 72
        for i, row in ipairs(p.pbRows) do
            local rec = history[recentOffset + i]
            if not rec then break end
            local amount, color
            if (rec.copper or 0) > 0 or rec.measured then
                amount, color = ns.RunReview.Amount(rec), UI.MoneyColorNum(rec.copper or 0, false)
            elseif rec.isNewPB then
                amount, color = L.SHARE_PB_TAG, C.okText
            elseif ns.PlainNum(rec.delta) and rec.delta ~= 0 then
                amount = ns.FormatDelta(rec.delta)
                color = rec.delta < 0 and C.okText or C.amber
            else
                amount, color = "–", C.textDim
            end
            ns.Media.SetText(row.gold, amount)
            row.gold:SetTextColor(color[1], color[2], color[3], 1)
            column = math.max(column, UI.TextWidth(row.gold) + 2)
        end
        return column
    end

    function p:RefreshRuns(now)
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
                local column = fitRunValues(hist)
                for i = 1, #p.pbRows do
                    local r = p.pbRows[i]
                    local rec = hist[recentOffset + i]
                    if r._best or r._recent ~= rec then UI.RebindRow(r) end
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
                        r.gold:SetWidth(column)
                        r.gold:Show()
                        r.best:ClearAllPoints()
                        r.best:SetPoint("RIGHT", r.gold, "LEFT", -6, 0)
                        ns.Media.SetText(r.best, ns.FormatDuration(rec.duration))
                        local title = ns.Instances.ShortName(rec.name) or "Instance"
                        local status = ns.Routes.Status(rec)
                        if status == "skip" then title = "× " .. title end
                        local room = slotW - 28 - 6 - UI.TextWidth(r.best) - 6 - column - 4
                        if r._title ~= title or r._room ~= room then
                            r._title, r._room = title, room
                            ns.Media.SetFont(r.name, 13, "body")
                            ns.Media.SetText(r.name, title)
                            if UI.TextWidth(r.name) > room then
                                ns.Media.SetFont(r.name, 12, "body")
                            end
                        end
                        local out = status == "short" or status == "skip"
                        local tc = out and C.text3 or rec.isNewPB and C.okText or C.text
                        r.best:SetTextColor(tc[1], tc[2], tc[3], 1)
                    else
                        r:Hide()
                    end
                    r:SyncTip()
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
                    if r._recent or r._best ~= rec then UI.RebindRow(r) end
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
                        r.del:SetPalette(C.stone2, 0, C.edge, C.emberRim, armed and C.emberRim or C.text3, C.emberRim, 0)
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
                    r:SyncTip()
                end
            end
        end
        local lastRunOffset = math.max(0, sc.runsCount - #p.pbRows)
        if lastRunOffset > 0 and not p.runPager then
            p.runPager = UI.PageSteps(pbBox, moveRuns, #p.pbRows, 156)
        end
        if p.runPager then p.runPager:Sync(recentOffset, lastRunOffset) end
        p.runsSeg:Sync()
    end

    function p:ResetWidths()
        if self.routeLink then self.routeLink.name = nil end
        self.lootBox:ResetWidths()
        for _, row in ipairs(self.pbRows) do row._title = nil end
        sc.pbMode = nil
    end

    -- Loot and clock updates share the same rows. Always recheck the actual
    -- visits and reset permission, even when their count did not change.
    local function syncVisits(now, knownInside, incremental)
        local slots, count, _, nextIn, denied = ns.Lockouts.GetSlots(now)
        local n = #slots
        local rebuild = not incremental or not sc.valid or count ~= sc.lockCount
            or n ~= sc.lockLen or denied ~= sc.denied
        if rebuild then
            sc.lockCount, sc.lockLen, sc.denied = count, n, denied
            p.lockHead:SetText(("%s  %d/%d"):format(UPPER_LOCKOUTS, count, CAP))
            local lc = (count >= CAP and C.emberRim) or (count >= CAP - 1 and C.amber) or C.text3
            p.lockHead:SetTextColor(lc[1], lc[2], lc[3], 1)
            p.lockCount:SetTextColor(lc[1], lc[2], lc[3], 1)
            p.visitsEmpty:SetShown(n == 0)
            if n == 0 then p.visitsEmpty:SetText(denied and L.TIP_LOCKOUT_SERVER or L.VISITS_EMPTY) end
            for i = 1, CAP do
                local r = p.slotRows[i]
                local missing = n > 0 and denied and i == n + 1
                r:SetShown(i <= n or missing)
                if i <= n then
                    r.track:Show()
                    r.name:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
                elseif missing then
                    r._lastLeft, r._lastFw = nil, nil
                    r.track:Hide()
                    r.fill:Hide()
                    r.name:SetText(L.SLOT_UNKNOWN)
                    r.name:SetTextColor(C.text3[1], C.text3[2], C.text3[3], 1)
                    r.timer:SetText("--:--")
                    r.timer:SetTextColor(C.textDim[1], C.textDim[2], C.textDim[3], 1)
                end
            end
        end
        local offset = math.max(0, n - CAP)
        for i = 1, n - offset do
            local r, slot = p.slotRows[i], slots[offset + i]
            local name = slot.name or L.SLOT_UNKNOWN
            if rebuild or name ~= r._visitName then
                r._visitName = name
                ns.Media.SetText(r.name, name)
            end
            updateVisit(r, slot, now, count >= CAP, rebuild)
        end
        local nextSec = (count >= CAP and ns.PlainNum(nextIn)) and math.floor(nextIn + 0.5) or nil
        if rebuild or nextSec ~= sc.lockNextSec then
            sc.lockNextSec = nextSec
            p.lockCount:SetText(ns.Lockouts.StartText(count, nextIn))
        end
        local canR = ns.Lockouts.CanReset(false, count, nextIn, knownInside)
        if rebuild or canR ~= sc.canReset then
            sc.canReset = canR
            p.resetBtn:SetSoftDisabled(not canR)
            p.resetBtn:SetAction(canR and "reset" or "lock", L.RESET_BTN)
        end
    end

    local function tickSession(now, knownInside)
        if sc.valid
            and not (confirmNewUntil > 0 and now >= confirmNewUntil)
            and not (confirmBest and now >= confirmBestUntil) then
            local running, elapsed, gph, netGph, gross, net, hasData, ahEst, autoPause = ns.Tracker.GetLiveRates(now)
            if running == sc.running and autoPause == sc.autoPause
                and gross == sc.gross and net == sc.net and ahEst == sc.ahEst then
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
                    sc.unit = L.GPH_SUFFIX .. (ahEst > 0 and "*" or "")
                end
                if shownGph ~= sc.shownGph then
                    sc.shownGph = shownGph
                    local gphKey = UI.GphDisplayKey(shownGph)
                    if gphKey ~= sc.gphKey then
                        sc.gphKey = gphKey
                        local gphStr = UI.TickGPH(shownGph, gphKey)
                        if gphStr ~= sc.gphStr then
                            sc.gphStr = gphStr
                            p.kpis[1]:SetAmount(gphStr, sc.unit)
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
                syncVisits(now, knownInside, true)
                return true
            end
        end
        return false
    end

    function p:Refresh(clockOnly, nowArg, knownInside, changedItem)
        local now = nowArg or ns.Now()
        if clockOnly and tickSession(now, knownInside) then return end
        syncRouteLink(ns.db.run)
        local stats = ns.Tracker.FillStats and ns.Tracker.FillStats(statsBuf, now) or ns.Tracker.GetStats(now)
        local useNet = ns.db.prices.deductRepairs or ns.db.prices.deductConsumables
        local shownGph = useNet and stats.netGph or stats.gph
        local gg = (ns.db and ns.db.hud and ns.db.hud.goldGoal) or 0

        -- KPI 1: GPH + rate/goal subline (currency-graded color: gold >= 1g, silver < 1g, copper < 1s)
        local gphKey = UI.GphDisplayKey(shownGph)
        sc.early = stats.elapsed < 60
        local gphStr = sc.early and "–" or UI.TickGPH(shownGph, gphKey)
        local star = stats.ahEstCopper > 0 and "*" or ""
        sc.unit = sc.early and "" or L.GPH_SUFFIX .. star
        p.kpis[1]:SetAmount(gphStr, sc.unit)
        local gphCol = (shownGph ~= 0) and UI.MoneyColorNum(shownGph, true) or C.textDim
        p.kpis[1].val:SetTextColor(gphCol[1], gphCol[2], gphCol[3], 1)
        if gg > 0 then
            local goalCopper = gg * 10000
            local earned = useNet and stats.net or stats.gross
            local pct = UI.GoalPercent(earned, goalCopper, true)
            p.kpis[1].sub:SetText(L.KPI_GOAL_SUB:format(ns.FormatGoal(gg), pct > 999 and ">999" or pct))
            local gc = pct >= 100 and C.okText or C.text2
            p.kpis[1].sub:SetTextColor(gc[1], gc[2], gc[3], 1)
            UI.PaintGoal(p.goalFill, RIGHT_W - 2, earned, goalCopper)
        else
            p.kpis[1].sub:SetText(useNet and L.KPI_NET_RATE or L.KPI_GROSS_RATE)
            p.kpis[1].sub:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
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
        local subCol = stats.pendingCount > 0 and C.amber or C.text2
        p.kpis[3].sub:SetTextColor(subCol[1], subCol[2], subCol[3], 1)

        -- KPI 4: Active time + status dot
        p.kpis[4].val:SetText(UI.TickDuration(stats.elapsed, true))
        local isPaused = (not stats.running) and (stats.hasData or stats.autoPauseReason ~= nil)
        if stats.running then
            UI.Tint(p.kpis[4].dot, C.ok, 1)
            p.kpis[4].sub:SetText(L.STATUS_ACTIVE)
            p.kpis[4].sub:SetTextColor(C.okText[1], C.okText[2], C.okText[3], 1)
        elseif isPaused then
            UI.Tint(p.kpis[4].dot, C.amber, 1)
            local pTxt = UI.PauseLabel(stats.autoPauseReason)
            p.kpis[4].sub:SetText(pTxt)
            p.kpis[4].sub:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
        else
            UI.Tint(p.kpis[4].dot, C.textDim, 1)
            p.kpis[4].sub:SetText(L.READY)
            p.kpis[4].sub:SetTextColor(C.text2[1], C.text2[2], C.text2[3], 1)
        end

        syncVisits(now, knownInside, changedItem)

        sc.valid = true
        sc.running, sc.hasData, sc.autoPause = stats.running, stats.hasData, stats.autoPauseReason
        sc.elapsed, sc.gross, sc.net, sc.ahEst = stats.elapsed, stats.gross, stats.net, stats.ahEstCopper
        sc.shownGph, sc.gphKey, sc.gphStr, sc.gphCol = shownGph, gphKey, gphStr, gphCol

        if not (eb.HasFocus and eb:HasFocus()) then
            local value = gg > 0 and tostring(gg) or ""
            if eb:GetText() ~= value then eb:SetText(value) end
        end
        syncHint()

        if confirmSession ~= ns.db.session or now >= confirmNewUntil then confirmSession, confirmNewUntil = nil, 0 end
        UI.StylePlayback(p.playBtn, stats.running, isPaused, false)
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

        p.lootBox:Refresh(stats.running, isPaused, clockOnly, changedItem)
        p:RefreshRuns(now)
    end
    return p
end
